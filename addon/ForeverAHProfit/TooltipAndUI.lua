local _, Addon = ...

local floor, format = math.floor, string.format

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
            local liveTag = cached.verifiedLive and " [Verified Live]" or ""
            tooltip:AddLine(
                format("|cff94a3b8Source:|r [%s — %s]%s", supplyLabel, cached.vendorSource, liveTag),
                0.75, 0.85, 0.95, true
            )
        end
    end
    if cached.ahMinBuyout > 0 then
        tooltip:AddDoubleLine("AH Min Buyout:", Addon:FormatCopper(cached.ahMinBuyout), 0.75, 0.78, 0.85, 1, 1, 1)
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

function TooltipAndUI:AttachAuctionBar()
    if self.ahBar then
        self.ahBar:Show()
        local cd = Addon.Scanner and Addon.Scanner:GetCooldownRemaining() or 0
        if cd > 0 then
            self.ahBar.statusText:SetText(format("GetAll CD: %dm %02ds", floor(cd / 60), cd % 60))
        else
            self.ahBar.statusText:SetText("Ready (ToS-Safe Coroutine Scanner)")
        end
        return
    end

    local parent = AuctionFrame or AuctionHouseFrame
    if not parent then
        return
    end

    local bar = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    bar:SetSize(360, 32)
    bar:SetPoint("BOTTOMRIGHT", parent, "TOPRIGHT", 0, 4)

    local scanBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    scanBtn:SetSize(110, 24)
    scanBtn:SetPoint("LEFT", bar, "LEFT", 6, 0)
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

    bar.scanBtn = scanBtn
    bar.statusText = statusText
    self.ahBar = bar
end
