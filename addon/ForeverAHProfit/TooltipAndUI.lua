local _, Addon = ...

local floor, max, format, strlower = math.floor, math.max, string.format, string.lower
local pairs = pairs
local time = time

local TooltipAndUI = {
    cache = {},
    dbVersion = 1,
    ahBar = nil,
}
Addon.TooltipAndUI = TooltipAndUI

-- Single pre-allocated scratch table for zero-GC tooltip evaluation
local scratchEval = {}

function TooltipAndUI:InvalidateCache()
    -- Increment version instead of wiping/reallocating per-item cache tables
    self.dbVersion = self.dbVersion + 1
end

local function RenderTooltipLines(tooltip, itemID, stackCount)
    if not itemID or not ForeverAHProfitDB then
        return
    end

    local qty = (stackCount and stackCount > 0) and stackCount or 1
    local renderKey = itemID .. ":" .. qty
    if tooltip.__fahRenderedKey == renderKey then
        return
    end
    tooltip.__fahRenderedKey = renderKey

    local cached = TooltipAndUI.cache[itemID]
    if not cached then
        cached = {}
        TooltipAndUI.cache[itemID] = cached
    end

    if cached.dbVersion ~= TooltipAndUI.dbVersion or cached.stackCount ~= qty then
        local infoName, maxStack, sellPrice
        if GetItemInfo then
            local name, _, _, _, _, _, _, stackMax, _, _, itemSell = GetItemInfo(itemID)
            infoName = name
            maxStack = stackMax
            sellPrice = itemSell
        end
        if not infoName and Addon.pendingItemInfo then
            Addon.pendingItemInfo[itemID] = true
        end

        Addon.Calculator:EvaluateTooltipItem(itemID, qty, sellPrice or 0, maxStack or 1, scratchEval)
        cached.dbVersion = TooltipAndUI.dbVersion
        cached.stackCount = qty
        cached.isZeroCost = scratchEval.isZeroCost
        cached.vendorSell = scratchEval.vendorSell
        cached.vendorBuyBase = scratchEval.vendorBuyBase
        cached.effectiveVendorBuy = scratchEval.effectiveVendorBuy
        cached.vendorSource = scratchEval.vendorSource
        cached.isLimitedVendor = scratchEval.isLimitedVendor
        cached.verifiedLive = scratchEval.verifiedLive
        cached.ahMinBuyout = scratchEval.ahMinBuyout
        cached.numListings = scratchEval.numListings
        cached.isStale = scratchEval.isStale
        cached.ageSeconds = scratchEval.ageSeconds
        cached.isLowLiquidity = scratchEval.isLowLiquidity
        cached.isBaitPrice = scratchEval.isBaitPrice
        cached.baitDiscountPct = scratchEval.baitDiscountPct
        cached.netProfitUnit0 = scratchEval.netProfitUnit0
        cached.roiPct0 = scratchEval.roiPct0
        cached.unitBreakEven1 = scratchEval.unitBreakEven1
        cached.verdict = scratchEval.verdict
        cached.vr = scratchEval.vr
        cached.vg = scratchEval.vg
        cached.vb = scratchEval.vb
    end

    tooltip:AddLine(" ")
    tooltip:AddDoubleLine(
        "|cfff5c542Forever AH Profit|r",
        format("[%s]", cached.verdict),
        1, 0.82, 0.25,
        cached.vr, cached.vg, cached.vb
    )

    if cached.vendorSell > 0 then
        tooltip:AddDoubleLine("Vendor Sell:", Addon:FormatCopper(cached.vendorSell), 0.75, 0.78, 0.85, 1, 1, 1)
    end
    if cached.effectiveVendorBuy > 0 then
        local repPct = ForeverAHProfitDB.config.repDiscountPct or 0
        tooltip:AddDoubleLine(
            format("Vendor Buy (Base / -%d%% Rep):", repPct),
            format("%s / %s", Addon:FormatCopper(cached.vendorBuyBase), Addon:FormatCopper(cached.effectiveVendorBuy)),
            0.75, 0.78, 0.85,
            0.4, 0.85, 1
        )
        if cached.vendorSource then
            local supplyLabel = cached.isLimitedVendor and "LIMITED SUPPLY" or "Unlimited"
            local trustTag = cached.verifiedLive and "|cff10b981[LIVE VERIFIED]|r" or "|cfff5c542[STATIC DB]|r"
            tooltip:AddLine(
                format("|cff94a3b8Source:|r [%s — %s] %s", supplyLabel, cached.vendorSource, trustTag),
                0.75, 0.85, 0.95, true
            )
        end
    end
    if cached.ahMinBuyout > 0 then
        local ahLabel = "AH Min Buyout:"
        if cached.isStale then
            ahLabel = "AH Min Buyout |cfff43f5e[STALE >2h]|r:"
        elseif cached.ageSeconds and cached.ageSeconds > 1800 then
            ahLabel = "AH Min Buyout |cfff59e0b[Aging]|r:"
        end
        tooltip:AddDoubleLine(ahLabel, Addon:FormatCopper(cached.ahMinBuyout), 0.75, 0.78, 0.85, 1, 1, 1)
        local pr, pg, pb = 0.06, 0.73, 0.51
        if cached.netProfitUnit0 < 0 then
            pr, pg, pb = 0.96, 0.25, 0.37
        end
        local roiText = cached.isZeroCost
            and (cached.netProfitUnit0 > 0 and "Pure Farm" or "0.0% ROI")
            or format("%.1f%% ROI", cached.roiPct0)
        tooltip:AddDoubleLine(
            format("Net Profit (%d%% cut):", ForeverAHProfitDB.config.ahCutPct or 5),
            format("%s (%s)", Addon:FormatCopper(cached.netProfitUnit0), roiText),
            0.75, 0.78, 0.85,
            pr, pg, pb
        )
        if cached.unitBreakEven1 > 0 then
            tooltip:AddDoubleLine(
                "1x-Risk Break-Even:",
                Addon:FormatCopper(cached.unitBreakEven1),
                0.75, 0.78, 0.85,
                0.96, 0.62, 0.04
            )
        end
        if cached.isLowLiquidity then
            tooltip:AddLine("|cfff59e0b[LOW LIQUIDITY: Only 1 listing!]|r", 0.96, 0.62, 0.04)
        end
        if cached.isBaitPrice then
            tooltip:AddLine(
                format("|cfff43f5e[SNIPE / BAIT ALERT: -%d%% vs 2nd/Med]|r", cached.baitDiscountPct),
                0.96, 0.25, 0.37
            )
        end
    end
    tooltip:Show()
end

local function OnTooltipSetItem(tooltip)
    if not tooltip or not tooltip.GetItem then
        return
    end
    local _, link = tooltip:GetItem()
    local itemID = Addon:GetItemIDFromLink(link)
    if itemID then
        RenderTooltipLines(tooltip, itemID, 1)
    end
end

local function OnTooltipCleared(tooltip)
    if tooltip then
        tooltip.__fahRenderedKey = nil
    end
end

function TooltipAndUI:Init()
    if TooltipDataProcessor and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip)
            OnTooltipSetItem(tooltip)
        end)
    else
        if GameTooltip and GameTooltip.HookScript then
            GameTooltip:HookScript("OnTooltipSetItem", OnTooltipSetItem)
            GameTooltip:HookScript("OnTooltipCleared", OnTooltipCleared)
        end
        if ItemRefTooltip and ItemRefTooltip.HookScript then
            ItemRefTooltip:HookScript("OnTooltipSetItem", OnTooltipSetItem)
            ItemRefTooltip:HookScript("OnTooltipCleared", OnTooltipCleared)
        end
    end
    if GameTooltip and GameTooltip.HookScript and TooltipDataProcessor then
        GameTooltip:HookScript("OnTooltipCleared", OnTooltipCleared)
    end
end

function TooltipAndUI:UpdateScanProgress(current, total, finished, aborted)
    if not self.ahBar or not self.ahBar.statusText then
        return
    end
    if aborted then
        self.ahBar.statusText:SetText("Scan aborted (AH closed)")
        return
    end
    if finished then
        self.ahBar.statusText:SetText(format("Scan complete (%d auctions)", total))
        return
    end
    self.ahBar.statusText:SetText(format("Scanning: %d / %d...", current, total))
end

function TooltipAndUI:OnAuctionHouseClosed()
    if self.ahBar then
        self.ahBar:Hide()
    end
end

local function ResolveSellSlotItemID(itemName)
    if not itemName or itemName == "" then
        return nil
    end
    if GetItemInfo then
        local _, link = GetItemInfo(itemName)
        local id = Addon:GetItemIDFromLink(link)
        if id then
            return id
        end
    end
    local needle = strlower(itemName)
    if Addon.StaticVendorDB then
        for id, v in pairs(Addon.StaticVendorDB) do
            if (v.name and strlower(v.name) == needle) or (v.nameDE and strlower(v.nameDE) == needle) then
                return id
            end
        end
    end
    return nil
end

-- Exact In-Game Deposit Hook (NEW_AUCTION_UPDATE): captures server deposit via CalculateAuctionDeposit()
-- and updates the non-intrusive Live Sell Advisor strip on the AH window.
function TooltipAndUI:OnNewAuctionUpdate()
    if not GetAuctionSellItemInfo then
        return
    end

    local name, _, count, _, _, _, _, _, _, buyoutPrice, itemID = GetAuctionSellItemInfo()
    if not name or name == "" then
        if self.sellAdvisorText then
            self.sellAdvisorText:SetText("Place an item in the Auction sell slot for live deposit & break-even advice.")
        end
        return
    end

    local stackQty = max(1, count or 1)
    local runTime = (AuctionFrameAuctions and AuctionFrameAuctions.duration) or 1
    local exactDeposit = 0
    if CalculateAuctionDeposit then
        exactDeposit = CalculateAuctionDeposit(runTime, stackQty) or 0
    end
    local observedUnitDeposit = (exactDeposit > 0) and floor(exactDeposit / stackQty) or 0

    local resolvedID = itemID or ResolveSellSlotItemID(name)
    local vendorInfo = resolvedID and Addon.VendorData and Addon.VendorData:GetVendorInfo(resolvedID) or nil
    local baseCost = vendorInfo and vendorInfo.baseCost or 0

    if resolvedID and ForeverAHProfitDB and ForeverAHProfitDB.items and exactDeposit > 0 then
        local ahEntry = ForeverAHProfitDB.items[resolvedID]
        if not ahEntry then
            ahEntry = {
                name = name,
                minBuyout = 0,
                medianPrice = 0,
                numListings = 0,
                lastSeenTimestamp = 0,
                vendorSell = vendorInfo and vendorInfo.vendorSell or 0,
                maxStackSize = vendorInfo and vendorInfo.maxStackSize or stackQty,
            }
            ForeverAHProfitDB.items[resolvedID] = ahEntry
        end
        ahEntry.observedStackDeposit = exactDeposit
        ahEntry.depositUnit = max(1, observedUnitDeposit)
        ahEntry.verifiedLive = true
        self:InvalidateCache()
    end

    local cfg = (ForeverAHProfitDB and ForeverAHProfitDB.config) or {}
    local ahData = (resolvedID and ForeverAHProfitDB and ForeverAHProfitDB.items) and ForeverAHProfitDB.items[resolvedID] or nil
    local refUnitPrice = (buyoutPrice and buyoutPrice > 0)
        and floor(buyoutPrice / stackQty)
        or (ahData and ahData.minBuyout or 0)

    local batch = Addon.Calculator:CalculateBatch({
        baseCost = baseCost,
        vendorSell = vendorInfo and vendorInfo.vendorSell or (ahData and ahData.vendorSell or 0),
        repDiscountPct = baseCost > 0 and (cfg.repDiscountPct or 10) or 0,
        totalQuantity = stackQty,
        maxStackSize = stackQty,
        targetPostingSize = stackQty,
        unitBuyoutPrice = refUnitPrice,
        ahCutPct = cfg.ahCutPct or 5,
        depositUnitCost = observedUnitDeposit > 0 and observedUnitDeposit or (cfg.minAuctionDeposit or 100),
        minAuctionDeposit = max(exactDeposit, cfg.minAuctionDeposit or 100),
        durationMultiplier = 1,
        riskPeriods = 1,
    })

    if self.sellAdvisorText then
        self.sellAdvisorText:SetText(format(
            "Sell Slot (%dx): Exact Deposit %s | Floor (0x): %s | Safe (1x): %s | Net: %s (%.1f%% ROI)",
            stackQty,
            Addon:FormatCopper(exactDeposit > 0 and exactDeposit or batch.upfrontDeposit),
            Addon:FormatCopper(batch.unitBreakEven0),
            Addon:FormatCopper(batch.unitBreakEvenR),
            Addon:FormatCopper(batch.netProfit0),
            batch.roiPct0
        ))
    end
end

function TooltipAndUI:AttachAuctionBar()
    if self.ahBar then
        self.ahBar:Show()
        local cd = Addon.Scanner and Addon.Scanner:GetCooldownRemaining() or 0
        if cd > 0 then
            self.ahBar.statusText:SetText(format("GetAll CD: %dm %02ds", floor(cd / 60), cd % 60))
        else
            self.ahBar.statusText:SetText("Ready (ToS-Safe Coroutine Scanner)")
        end
        self:OnNewAuctionUpdate()
        return
    end

    local parent = AuctionFrame or AuctionHouseFrame
    if not parent then
        return
    end

    local bar = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    bar:SetSize(520, 48)
    bar:SetPoint("BOTTOMRIGHT", parent, "TOPRIGHT", 0, 4)

    local scanBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    scanBtn:SetSize(110, 22)
    scanBtn:SetPoint("TOPLEFT", bar, "TOPLEFT", 6, -4)
    scanBtn:SetText("Full AH Scan")
    -- Strictly hardware-event driven (OnClick) for Blizzard ToS compliance
    scanBtn:SetScript("OnClick", function()
        if Addon.Scanner then
            Addon.Scanner:RequestFullScan()
        end
    end)

    local statusText = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    statusText:SetPoint("LEFT", scanBtn, "RIGHT", 10, 0)
    statusText:SetText("Ready (ToS-Safe Coroutine Scanner)")

    local sellAdvisorText = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sellAdvisorText:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 8, 5)
    sellAdvisorText:SetText("Place an item in the Auction sell slot for live deposit & break-even advice.")

    bar.scanBtn = scanBtn
    bar.statusText = statusText
    bar.sellAdvisorText = sellAdvisorText
    self.sellAdvisorText = sellAdvisorText
    self.ahBar = bar
end
