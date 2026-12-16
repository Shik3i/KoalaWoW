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

-- the cooldown is the server's, not ours: a scan that was aborted before a single auction arrived has not used it
function Scanner:ResetCooldown()
    if ForeverAHProfitDB and ForeverAHProfitDB.meta then
        ForeverAHProfitDB.meta.lastFullScan = nil
    end
end

-- the first batch that really arrived marks the cooldown; setting it when the query is sent locked the user out
-- for 15 minutes even when the auction house was closed again before any data came
function Scanner:MarkScanArrived()
    if ForeverAHProfitDB and ForeverAHProfitDB.meta then
        ForeverAHProfitDB.meta.lastFullScan = time()
    end
end

-- A full scan has to be requested. Both update events also fire for the auction house's own refreshes, so "data
-- arrived" only answers our query when we asked for one a moment ago. Without this gate REPLICATE_ITEM_LIST_UPDATE
-- started a new full scan right after the previous one finished — a 12 s scan, the next refresh, the next scan,
-- forever, while the window was open.
local PENDING_TIMEOUT = 15

function Scanner:BeginPendingRequest()
    self.pendingFullScan = true
    self.pendingSince = GetTime()
end

function Scanner:ConsumePendingRequest()
    if not self.pendingFullScan then
        return false
    end
    local since = self.pendingSince
    self.pendingFullScan = false
    self.pendingSince = nil
    if since and (GetTime() - since) > PENDING_TIMEOUT then
        return false -- the answer came long after the question: it belongs to a refresh, not to us
    end
    return true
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
        Addon:Print(Addon:L("SCAN_ALREADY_RUNNING"))
        return false
    end

    local remaining = self:GetCooldownRemaining()
    if remaining > 0 then
        Addon:Print(Addon:L("SCAN_ON_COOLDOWN", floor(remaining / 60), remaining % 60))
        return false
    end

    -- Retail/Modern C_AuctionHouse ReplicateItems path
    if C_AuctionHouse and C_AuctionHouse.ReplicateItems then
        self:BeginPendingRequest()
        C_AuctionHouse.ReplicateItems()
        Addon:Print(Addon:L("SCAN_REPLICATE_STARTED"))
        return true
    end

    -- Classic QueryAuctionItems GetAll path
    if CanSendAuctionQuery and QueryAuctionItems then
        local canQuery, canAll = CanSendAuctionQuery()
        if not canAll then
            Addon:Print(Addon:L("SCAN_GETALL_THROTTLED"))
            return false
        end
        if not canQuery then
            Addon:Print(Addon:L("SCAN_QUERY_BUSY"))
            return false
        end

        self:BeginPendingRequest()
        QueryAuctionItems("", nil, nil, 0, false, 0, true, false, nil)
        Addon:Print(Addon:L("SCAN_GETALL_STARTED"))
        return true
    end

    Addon:Print(Addon:L("SCAN_OPEN_AH_FIRST"))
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
        self.pendingSince = nil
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
        Addon:Print(Addon:L("SCAN_ABORTED_CLOSED"))
    end
end

local function CommitItemAggregate(itemID, minBuyout, secondMinBuyout, numListings, totalVolume, name, vendorSell,
    maxStack, fromFullScan)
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
    elseif not fromFullScan then
        -- a single browse page is not the market: it may lower the price and refresh the age, but its row count,
        -- its "second cheapest" and its volume say nothing about the market and must not replace a scan
        if not entry.minBuyout or minBuyout < entry.minBuyout then
            entry.minBuyout = minBuyout
        end
        entry.lastSeenTimestamp = nowTs
        if name and name ~= "" and entry.name == nil then
            entry.name = name
        end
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

function Scanner:FinishBatchScan(totalProcessed, marketTotal, mode)
    self.isScanning = false
    self.pendingFullScan = false
    self.pendingSince = nil
    -- the cooldown is the server's: a scan that committed no auction at all did not use it up
    if totalProcessed and totalProcessed > 0 then
        self:MarkScanArrived()
    end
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
    -- say what was actually read: on the classic auction house one browse page is one page, not the market
    if mode == "classic" and marketTotal and marketTotal > totalProcessed then
        Addon:Print(Addon:L("SCAN_PAGE_CHAT", totalProcessed, marketTotal))
    else
        Addon:Print(Addon:L("SCAN_COMPLETE_CHAT", totalProcessed))
    end
end

function Scanner:StartCoroutineScan(totalItems, mode, marketTotal)
    -- one scan at a time: a second call cancelled the running ticker and wiped the buffers the first one was still
    -- filling, so its aggregates were lost and the progress line jumped
    if self.isScanning then
        return
    end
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
                -- the modern client answers with a record table, not with the classic tuple; reading it as a tuple
                -- put itemID at position 17 where there is nothing (1-based index, like GetNumReplicateItems)
                local ok, info = pcall(C_AuctionHouse.GetReplicateItemInfo, i)
                info = ok and info or nil
                if type(info) == "table" then
                    itemID = tonumber(info.itemID)
                    name = info.itemName
                    count = tonumber(info.quantity)
                    local unit, total = tonumber(info.unitPrice), tonumber(info.totalPrice)
                    buyoutPrice = (unit and count and unit * count) or total
                    itemLink = info.itemLink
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
                    local get = Addon.GetItemInfo
                    if not scratchMaxStack[itemID] and get then
                        local infoName, _, _, _, _, _, _, maxStack, _, _, sellPrice = get(itemLink or itemID)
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
                scratchMaxStack[itemID],
                true -- a scan run, its counts and its second-cheapest are the market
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
            self:FinishBatchScan(totalItems, marketTotal, mode)
            return
        end
        local ok, err = coroutine_resume(self.activeCoroutine)
        if not ok then
            Addon:Print(Addon:L("SCAN_ERROR", tostring(err)))
            self:FinishBatchScan(0, marketTotal, mode)
            return
        end
        if coroutine_status(self.activeCoroutine) == "dead" then
            self:FinishBatchScan(totalItems, marketTotal, mode)
        end
    end)
end

-- Passive live-search hook: a browse page updates the price of what it shows, nothing more
function Scanner:OnAuctionListUpdate()
    if not GetNumAuctionItems then
        return
    end
    -- while a scan runs its buffers belong to it
    if self.isScanning then
        return
    end
    local numBatch, totalAuctions = GetNumAuctionItems("list")
    if not numBatch or numBatch <= 0 then
        return
    end

    if self:ConsumePendingRequest() then
        self:StartCoroutineScan(numBatch, "classic", totalAuctions)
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

    local get = Addon.GetItemInfo
    for itemID, minPrice in pairs(scratchMinPrice) do
        local linkInfoMaxStack, linkInfoSell = 1, 0
        if get then
            local infoName, _, _, _, _, _, _, maxStack, _, _, sellPrice = get(itemID)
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
            linkInfoMaxStack,
            false -- one page: price and age only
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
    if self.isScanning then
        return
    end
    local count = C_AuctionHouse.GetNumReplicateItems()
    if not count or count <= 0 then
        return
    end
    -- only a scan we asked for reads the whole replicate list. This event also fires for the auction house's own
    -- refresh, and starting a scan on it made the addon read the market again and again, forever.
    if not self:ConsumePendingRequest() then
        return
    end
    self:StartCoroutineScan(count, "replicate", count)
end
