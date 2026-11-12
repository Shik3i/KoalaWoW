local _, Addon = ...

local format, wipe = string.format, wipe

local TooltipAndUI = {
    cache = {},
    ahBar = nil,
}
Addon.TooltipAndUI = TooltipAndUI

-- Single pre-allocated scratch table for zero-GC tooltip rendering
local scratchEval = {}

function TooltipAndUI:InvalidateCache()
    wipe(self.cache)
end

local function RenderTooltipLines(tooltip, itemID, stackCount)
    if not itemID or not ForeverAHProfitDB then
        return
    end

    local cached = TooltipAndUI.cache[itemID]
    if not cached then
        local _, _, _, _, _, _, _, maxStack, _, _, sellPrice = GetItemInfo(itemID)
        Addon.Calculator:EvaluateTooltipItem(itemID, stackCount or 1, sellPrice or 0, maxStack or 1, scratchEval)
        cached = {
            vendorSell = scratchEval.vendorSell,
            effectiveVendorBuy = scratchEval.effectiveVendorBuy,
            ahMinBuyout = scratchEval.ahMinBuyout,
            netProfitUnit0 = scratchEval.netProfitUnit0,
            roiPct0 = scratchEval.roiPct0,
            unitBreakEven1 = scratchEval.unitBreakEven1,
            verdict = scratchEval.verdict,
            vr = scratchEval.vr,
            vg = scratchEval.vg,
            vb = scratchEval.vb,
        }
        TooltipAndUI.cache[itemID] = cached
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
        tooltip:AddDoubleLine(
            format("Vendor Buy (-%d%% Rep):", ForeverAHProfitDB.config.repDiscountPct or 0),
            Addon:FormatCopper(cached.effectiveVendorBuy),
            0.75, 0.78, 0.85,
            0.4, 0.85, 1
        )
    end
    if cached.ahMinBuyout > 0 then
        tooltip:AddDoubleLine("AH Min Buyout:", Addon:FormatCopper(cached.ahMinBuyout), 0.75, 0.78, 0.85, 1, 1, 1)
        local pr, pg, pb = 0.06, 0.73, 0.51
        if cached.netProfitUnit0 < 0 then
            pr, pg, pb = 0.96, 0.25, 0.37
        end
        tooltip:AddDoubleLine(
            format("Net Profit (%d%% cut):", ForeverAHProfitDB.config.ahCutPct or 5),
            format("%s (%.1f%% ROI)", Addon:FormatCopper(cached.netProfitUnit0), cached.roiPct0),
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

function TooltipAndUI:Init()
    if TooltipDataProcessor and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip)
            OnTooltipSetItem(tooltip)
        end)
    else
        if GameTooltip and GameTooltip.HookScript then
            GameTooltip:HookScript("OnTooltipSetItem", OnTooltipSetItem)
        end
        if ItemRefTooltip and ItemRefTooltip.HookScript then
            ItemRefTooltip:HookScript("OnTooltipSetItem", OnTooltipSetItem)
        end
    end
end

function TooltipAndUI:UpdateScanProgress(current, total, finished)
    if not self.ahBar or not self.ahBar.statusText then
        return
    end
    if finished then
        self.ahBar.statusText:SetText(format("Scan complete (%d auctions)", total))
        return
    end
    self.ahBar.statusText:SetText(format("Scanning: %d / %d...", current, total))
end

function TooltipAndUI:AttachAuctionBar()
    if self.ahBar then
        self.ahBar:Show()
        local cd = Addon.Scanner and Addon.Scanner:GetCooldownRemaining() or 0
        if cd > 0 then
            self.ahBar.statusText:SetText(format("GetAll CD: %dm %02ds", math.floor(cd / 60), cd % 60))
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
