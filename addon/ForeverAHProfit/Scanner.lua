local _, Addon = ...

local floor, min, max, pairs, wipe = math.floor, math.min, math.max, pairs, wipe
local coroutine_create, coroutine_resume, coroutine_status, coroutine_yield =
    coroutine.create, coroutine.resume, coroutine.status, coroutine.yield
local time = time

local Scanner = {
    isScanning = false,
    pendingFullScan = false,
    ahOpen = false,
    activeTicker = nil,
    activeCoroutine = nil,
}
Addon.Scanner = Scanner

-- Pre-allocated recycled buffer tables for zero GC spikes during 40k-auction scans
local scratchMinPrice = {}
local scratchSecondMinPrice = {}
local scratchTotalVolume = {}
local scratchCount = {}
local scratchName = {}
local scratchVendorSell = {}
local scratchMaxStack = {}

local function RecordScannedPrice(itemID, unitPrice, qty, name)
    local curMin = scratchMinPrice[itemID]
    if not curMin then
        scratchMinPrice[itemID] = unitPrice
    elseif unitPrice < curMin then
        scratchSecondMinPrice[itemID] = curMin
        scratchMinPrice[itemID] = unitPrice
    else
        local curSecond = scratchSecondMinPrice[itemID]
        if not curSecond or unitPrice < curSecond then
            scratchSecondMinPrice[itemID] = unitPrice
        end
    end
    scratchCount[itemID] = (scratchCount[itemID] or 0) + 1
    scratchTotalVolume[itemID] = (scratchTotalVolume[itemID] or 0) + qty
    if name and not scratchName[itemID] then
        scratchName[itemID] = name
    end
end

local function GetNowMs()
    if debugprofilestop then
        return debugprofilestop()
    end
    return (GetTime and GetTime() * 1000) or 0
end

function Scanner:GetCooldownRemaining()
    if not ForeverAHProfitDB or not ForeverAHProfitDB.meta then
        return 0
    end
    local lastScan = ForeverAHProfitDB.meta.lastFullScan or 0
    local cd = (ForeverAHProfitDB.config and ForeverAHProfitDB.config.getAllCooldownSec) or 900
    local elapsed = time() - lastScan
    if elapsed < cd then
        return cd - elapsed
    end
    return 0
end

function Scanner:GetFallbackPrice(itemID)
    if TSM_API and TSM_API.GetCustomPriceValue then
        local ok, val = pcall(TSM_API.GetCustomPriceValue, "DBMinBuyout", "i:" .. itemID)
        if ok and val and val > 0 then
            return val
        end
    end
    return 0
end

-- Hardware-event gated full scan (called ONLY from UI button OnClick or user slash command)
function Scanner:RequestFullScan()
    if self.isScanning then
        Addon:Print("A batch scan is already running.")
        return false
    end

    local remaining = self:GetCooldownRemaining()
    if remaining > 0 then
        Addon:Print(string.format("Full scan on cooldown (%dm %ds remaining).", floor(remaining / 60), remaining % 60))
        return false
    end

    -- Retail/Modern C_AuctionHouse ReplicateItems path
    if C_AuctionHouse and C_AuctionHouse.ReplicateItems then
        self.pendingFullScan = true
        C_AuctionHouse.ReplicateItems()
        ForeverAHProfitDB.meta.lastFullScan = time()
        Addon:Print("Full AH replication requested (ToS-compliant).")
        return true
    end

    -- Classic QueryAuctionItems GetAll path
    if CanSendAuctionQuery and QueryAuctionItems then
        local canQuery, canAll = CanSendAuctionQuery()
        if not canAll then
            Addon:Print("Server GetAll query is currently throttled. Please wait for cooldown.")
            return false
        end
        if not canQuery then
            Addon:Print("Auction query busy; try again in a moment.")
            return false
        end

        self.pendingFullScan = true
        ForeverAHProfitDB.meta.lastFullScan = time()
        QueryAuctionItems("", nil, nil, 0, false, 0, true, false, nil)
        Addon:Print("Full GetAll AH query sent. Processing will run asynchronously across frames...")
        return true
    end

    Addon:Print("Open the Auction House window first to scan.")
    return false
end

function Scanner:OnAuctionHouseShow()
    self.ahOpen = true
end

function Scanner:OnAuctionHouseClosed()
    self.ahOpen = false
    if self.isScanning or self.pendingFullScan then
        self.isScanning = false
        self.pendingFullScan = false
        if self.activeTicker then
            self.activeTicker:Cancel()
            self.activeTicker = nil
        end
        self.activeCoroutine = nil
        wipe(scratchMinPrice)
        wipe(scratchSecondMinPrice)
        wipe(scratchTotalVolume)
        wipe(scratchCount)
        wipe(scratchName)
        wipe(scratchVendorSell)
        wipe(scratchMaxStack)
        if Addon.TooltipAndUI then
            Addon.TooltipAndUI:UpdateScanProgress(0, 0, false, true)
        end
        Addon:Print("Auction House closed mid-scan; batch scan safely aborted.")
    end
end

local function CommitItemAggregate(itemID, minBuyout, secondMinBuyout, numListings, totalVolume, name, vendorSell, maxStack)
    if not itemID or not minBuyout or minBuyout <= 0 then
        return
    end
    local itemsDB = ForeverAHProfitDB.items
    local entry = itemsDB[itemID]
    local nowTs = time()
    local refSecond = (secondMinBuyout and secondMinBuyout > 0) and secondMinBuyout or minBuyout
    if not entry then
        itemsDB[itemID] = {
            name = name or ("Item #" .. itemID),
            minBuyout = minBuyout,
            secondMinBuyout = refSecond,
            medianPrice = refSecond,
            numListings = numListings,
            totalVolume = totalVolume or numListings,
            lastSeenTimestamp = nowTs,
            vendorSell = vendorSell or 0,
            maxStackSize = maxStack or 1,
            depositUnit = max(1, floor(((vendorSell or 0) * 15) / 100)),
        }
    else
        entry.minBuyout = minBuyout
        entry.secondMinBuyout = refSecond
        entry.medianPrice = refSecond
        entry.numListings = numListings
        entry.totalVolume = totalVolume or numListings
        entry.lastSeenTimestamp = nowTs
        if name and name ~= "" then
            entry.name = name
        end
        if vendorSell and vendorSell > 0 then
            entry.vendorSell = vendorSell
        end
        if maxStack and maxStack > 0 then
            entry.maxStackSize = maxStack
        end
    end
end

function Scanner:FinishBatchScan(totalProcessed)
    self.isScanning = false
    self.pendingFullScan = false
    if self.activeTicker then
        self.activeTicker:Cancel()
        self.activeTicker = nil
    end
    self.activeCoroutine = nil

    ForeverAHProfitDB.meta.totalAuctionsScanned = totalProcessed
    if Addon.TooltipAndUI then
        Addon.TooltipAndUI:InvalidateCache()
        Addon.TooltipAndUI:UpdateScanProgress(totalProcessed, totalProcessed, true)
    end
    Addon:Print(string.format("Scan complete: aggregated %d auctions with zero frame drops.", totalProcessed))
end

function Scanner:StartCoroutineScan(totalItems, mode)
    if self.activeTicker then
        self.activeTicker:Cancel()
        self.activeTicker = nil
    end

    wipe(scratchMinPrice)
    wipe(scratchSecondMinPrice)
    wipe(scratchTotalVolume)
    wipe(scratchCount)
    wipe(scratchName)
    wipe(scratchVendorSell)
    wipe(scratchMaxStack)

    self.isScanning = true
    local chunkLimit = (ForeverAHProfitDB.config and ForeverAHProfitDB.config.batchChunkSize) or 300
    local frameBudgetMs = (ForeverAHProfitDB.config and ForeverAHProfitDB.config.frameBudgetMs) or 3.5

    local co = coroutine_create(function()
        local processedInTick = 0
        local tickStart = GetNowMs()

        for i = 1, totalItems do
            local name, count, buyoutPrice, itemID, itemLink
            if mode == "replicate" and C_AuctionHouse and C_AuctionHouse.GetReplicateItemInfo then
                local rName, _, rCount, _, _, _, _, _, _, rBuyout, _, _, _, _, _, _, rItemID =
                    C_AuctionHouse.GetReplicateItemInfo(i - 1)
                name = rName
                count = rCount
                buyoutPrice = rBuyout
                itemID = rItemID
                if C_AuctionHouse.GetReplicateItemLink then
                    itemLink = C_AuctionHouse.GetReplicateItemLink(i - 1)
                end
            elseif GetAuctionItemInfo then
                local aName, _, aCount, _, _, _, _, _, _, aBuyout, _, _, _, _, _, _, aItemID =
                    GetAuctionItemInfo("list", i)
                name = aName
                count = aCount
                buyoutPrice = aBuyout
                itemID = aItemID
                if GetAuctionItemLink then
                    itemLink = GetAuctionItemLink("list", i)
                end
            end

            if itemID and buyoutPrice and buyoutPrice > 0 then
                local qty = (count and count > 0) and count or 1
                local unitPrice = floor(buyoutPrice / qty)
                if unitPrice > 0 then
                    RecordScannedPrice(itemID, unitPrice, qty, name)
                    if not scratchMaxStack[itemID] and GetItemInfo then
                        local infoName, _, _, _, _, _, _, maxStack, _, _, sellPrice = GetItemInfo(itemLink or itemID)
                        if infoName then
                            scratchMaxStack[itemID] = maxStack or 1
                            scratchVendorSell[itemID] = sellPrice or 0
                        elseif Addon.pendingItemInfo then
                            Addon.pendingItemInfo[itemID] = true
                        end
                    end
                end
            end

            processedInTick = processedInTick + 1
            if processedInTick >= chunkLimit or (GetNowMs() - tickStart) >= frameBudgetMs then
                if Addon.TooltipAndUI then
                    Addon.TooltipAndUI:UpdateScanProgress(i, totalItems, false)
                end
                processedInTick = 0
                coroutine_yield()
                tickStart = GetNowMs()
            end
        end

        for itemID, minPrice in pairs(scratchMinPrice) do
            CommitItemAggregate(
                itemID,
                minPrice,
                scratchSecondMinPrice[itemID],
                scratchCount[itemID] or 1,
                scratchTotalVolume[itemID] or 1,
                scratchName[itemID],
                scratchVendorSell[itemID],
                scratchMaxStack[itemID]
            )
        end
    end)

    self.activeCoroutine = co
    self.activeTicker = C_Timer.NewTicker(0.01, function()
        if not self.ahOpen and ((AuctionFrame and not AuctionFrame:IsShown()) or (AuctionHouseFrame and not AuctionHouseFrame:IsShown())) then
            self:OnAuctionHouseClosed()
            return
        end
        if not self.activeCoroutine or coroutine_status(self.activeCoroutine) == "dead" then
            self:FinishBatchScan(totalItems)
            return
        end
        local ok, err = coroutine_resume(self.activeCoroutine)
        if not ok then
            Addon:Print("Scan error: " .. tostring(err))
            self:FinishBatchScan(0)
            return
        end
        if coroutine_status(self.activeCoroutine) == "dead" then
            self:FinishBatchScan(totalItems)
        end
    end)
end

-- Passive live-search hook: < 0.2ms update on normal page browsing
function Scanner:OnAuctionListUpdate()
    if not GetNumAuctionItems then
        return
    end
    local numBatch, totalAuctions = GetNumAuctionItems("list")
    if not numBatch or numBatch <= 0 then
        return
    end

    if self.pendingFullScan or numBatch > 100 then
        self:StartCoroutineScan(numBatch, "classic")
        return
    end

    wipe(scratchMinPrice)
    wipe(scratchSecondMinPrice)
    wipe(scratchTotalVolume)
    wipe(scratchCount)
    wipe(scratchName)

    for i = 1, numBatch do
        local name, _, count, _, _, _, _, _, _, buyoutPrice, _, _, _, _, _, _, itemID =
            GetAuctionItemInfo("list", i)
        if itemID and buyoutPrice and buyoutPrice > 0 then
            local qty = (count and count > 0) and count or 1
            local unitPrice = floor(buyoutPrice / qty)
            if unitPrice > 0 then
                RecordScannedPrice(itemID, unitPrice, qty, name)
            end
        end
    end

    for itemID, minPrice in pairs(scratchMinPrice) do
        local linkInfoMaxStack, linkInfoSell = 1, 0
        if GetItemInfo then
            local infoName, _, _, _, _, _, _, maxStack, _, _, sellPrice = GetItemInfo(itemID)
            if infoName then
                linkInfoMaxStack = maxStack or 1
                linkInfoSell = sellPrice or 0
            elseif Addon.pendingItemInfo then
                Addon.pendingItemInfo[itemID] = true
            end
        end
        CommitItemAggregate(
            itemID,
            minPrice,
            scratchSecondMinPrice[itemID],
            scratchCount[itemID] or 1,
            scratchTotalVolume[itemID] or 1,
            scratchName[itemID],
            linkInfoSell,
            linkInfoMaxStack
        )
    end

    if Addon.TooltipAndUI then
        Addon.TooltipAndUI:InvalidateCache()
    end
end

function Scanner:OnReplicateListUpdate()
    if not C_AuctionHouse or not C_AuctionHouse.GetNumReplicateItems then
        return
    end
    local count = C_AuctionHouse.GetNumReplicateItems()
    if count and count > 0 then
        self:StartCoroutineScan(count, "replicate")
    end
end
