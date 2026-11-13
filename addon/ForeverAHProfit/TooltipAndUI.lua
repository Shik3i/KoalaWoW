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

local function IsTooltipModifierSatisfied(cfg)
    local mod = cfg.tooltipModifier or "NONE"
    if mod == "SHIFT" then
        return IsShiftKeyDown and IsShiftKeyDown() or false
    elseif mod == "ALT" then
        return IsAltKeyDown and IsAltKeyDown() or false
    elseif mod == "CTRL" then
        return IsControlKeyDown and IsControlKeyDown() or false
    end
    return true
end

local function RenderTooltipLines(tooltip, itemID, stackCount)
    if not itemID or not ForeverAHProfitDB then
        return
    end
    local cfg = ForeverAHProfitDB.config or {}
    if cfg.tooltipEnabled == false then
        return
    end
    if not IsTooltipModifierSatisfied(cfg) then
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
        cached.netBatch1 = scratchEval.netBatch1
        cached.roiPct0 = scratchEval.roiPct0
        cached.unitBreakEven1 = scratchEval.unitBreakEven1
        cached.unitTargetPrice1 = scratchEval.unitTargetPrice1
        cached.targetRoiPct = scratchEval.targetRoiPct
        cached.stackDeposit = scratchEval.stackDeposit
        cached.verdict = scratchEval.verdict
        cached.vr = scratchEval.vr
        cached.vg = scratchEval.vg
        cached.vb = scratchEval.vb
    end

    local verdictText = Addon.LocalizeVerdict and Addon:LocalizeVerdict(cached.verdict) or cached.verdict

    -- Compact 1-line mode
    if cfg.tooltipCompactMode then
        local parts = {}
        if cached.ahMinBuyout > 0 then
            parts[#parts + 1] = "AH " .. Addon:FormatCopper(cached.ahMinBuyout)
            local roiText = cached.isZeroCost and Addon:L("TT_COMPACT_FARM") or format("%.0f%%", cached.roiPct0)
            parts[#parts + 1] = format("Net %s (%s)", Addon:FormatCopper(cached.netProfitUnit0), roiText)
            if cached.unitBreakEven1 > 0 then
                parts[#parts + 1] = "1xBE " .. Addon:FormatCopper(cached.unitBreakEven1)
            end
        elseif cached.vendorSell > 0 then
            parts[#parts + 1] = Addon:L("TT_COMPACT_VENDOR", Addon:FormatCopper(cached.vendorSell))
        end
        tooltip:AddLine(" ")
        tooltip:AddDoubleLine(
            format("|cfff5c542Forever AH|r [%s]", verdictText),
            table.concat(parts, " | "),
            cached.vr, cached.vg, cached.vb,
            0.9, 0.92, 0.96
        )
        tooltip:Show()
        return
    end

    tooltip:AddLine(" ")
    if cfg.tooltipShowVerdict ~= false then
        tooltip:AddDoubleLine(
            "|cfff5c542Forever AH Profit|r",
            format("[%s]", verdictText),
            1, 0.82, 0.25,
            cached.vr, cached.vg, cached.vb
        )
    else
        tooltip:AddLine("|cfff5c542Forever AH Profit|r", 1, 0.82, 0.25)
    end

    if cfg.tooltipShowVendorSell ~= false and cached.vendorSell > 0 then
        tooltip:AddDoubleLine(Addon:L("TT_VENDOR_SELL"), Addon:FormatCopper(cached.vendorSell), 0.75, 0.78, 0.85, 1, 1, 1)
    end
    if cfg.tooltipShowVendorBuy ~= false and cached.effectiveVendorBuy > 0 then
        local repPct = cfg.repDiscountPct or 0
        tooltip:AddDoubleLine(
            Addon:L("TT_VENDOR_BUY", repPct),
            format("%s / %s", Addon:FormatCopper(cached.vendorBuyBase), Addon:FormatCopper(cached.effectiveVendorBuy)),
            0.75, 0.78, 0.85,
            0.4, 0.85, 1
        )
    end
    if cfg.tooltipShowVendorSource ~= false and cached.effectiveVendorBuy > 0 and cached.vendorSource then
        local supplyLabel = cached.isLimitedVendor and Addon:L("TT_LIMITED") or Addon:L("TT_UNLIMITED")
        local trustTag = cached.verifiedLive
            and ("|cff10b981[" .. Addon:L("TT_LIVE_VERIFIED") .. "]|r")
            or ("|cfff5c542[" .. Addon:L("TT_STATIC_DB") .. "]|r")
        tooltip:AddLine(
            format("|cff94a3b8%s|r [%s — %s] %s", Addon:L("TT_SOURCE"), supplyLabel, cached.vendorSource, trustTag),
            0.75, 0.85, 0.95, true
        )
    end
    if cached.ahMinBuyout > 0 then
        if cfg.tooltipShowAHBuyout ~= false then
            local ahLabel = Addon:L("TT_AH_BUYOUT")
            if cached.isStale then
                ahLabel = Addon:L("TT_AH_BUYOUT_STALE")
            elseif cached.ageSeconds and cached.ageSeconds > 1800 then
                ahLabel = Addon:L("TT_AH_BUYOUT_AGING")
            end
            tooltip:AddDoubleLine(ahLabel, Addon:FormatCopper(cached.ahMinBuyout), 0.75, 0.78, 0.85, 1, 1, 1)
        end
        if cfg.tooltipShowNetProfit ~= false then
            local pr, pg, pb = 0.06, 0.73, 0.51
            if cached.netProfitUnit0 < 0 then
                pr, pg, pb = 0.96, 0.25, 0.37
            end
            local roiText = cached.isZeroCost
                and (cached.netProfitUnit0 > 0 and Addon:L("TT_PURE_FARM") or "0.0% ROI")
                or format("%.1f%% ROI", cached.roiPct0)
            tooltip:AddDoubleLine(
                Addon:L("TT_NET_PROFIT", cfg.ahCutPct or 5),
                format("%s (%s)", Addon:FormatCopper(cached.netProfitUnit0), roiText),
                0.75, 0.78, 0.85,
                pr, pg, pb
            )
            if qty > 1 and cached.netBatch1 ~= nil then
                local sr, sg, sb = 0.06, 0.73, 0.51
                if cached.netBatch1 < 0 then
                    sr, sg, sb = 0.96, 0.25, 0.37
                end
                tooltip:AddDoubleLine(
                    Addon:L("TT_STACK_PROFIT", qty),
                    Addon:FormatCopper(cached.netBatch1),
                    0.75, 0.78, 0.85,
                    sr, sg, sb
                )
            end
        end
        if cfg.tooltipShowBreakEven ~= false and cached.unitBreakEven1 > 0 then
            tooltip:AddDoubleLine(
                Addon:L("TT_BREAK_EVEN_1X"),
                Addon:FormatCopper(cached.unitBreakEven1),
                0.75, 0.78, 0.85,
                0.96, 0.62, 0.04
            )
        end
        if cfg.tooltipShowTargetPrice ~= false and cached.unitTargetPrice1 and cached.unitTargetPrice1 > 0 then
            tooltip:AddDoubleLine(
                Addon:L("TT_TARGET_ROI_1X", cached.targetRoiPct or 25),
                Addon:FormatCopper(cached.unitTargetPrice1),
                0.75, 0.78, 0.85,
                0.22, 0.74, 0.97
            )
        end
        if cfg.tooltipShowDeposit ~= false and cached.stackDeposit and cached.stackDeposit > 0 then
            tooltip:AddDoubleLine(
                Addon:L("TT_EST_DEPOSIT", qty),
                Addon:FormatCopper(cached.stackDeposit),
                0.75, 0.78, 0.85,
                0.80, 0.84, 0.90
            )
        end
        if cfg.tooltipShowMarketAlerts ~= false then
            if cached.isLowLiquidity then
                tooltip:AddLine(Addon:L("TT_LOW_LIQUIDITY"), 0.96, 0.62, 0.04)
            end
            if cached.isBaitPrice then
                tooltip:AddLine(
                    Addon:L("TT_BAIT_ALERT", cached.baitDiscountPct),
                    0.96, 0.25, 0.37
                )
            end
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
        local qty = tooltip.__fahStackCount or 1
        RenderTooltipLines(tooltip, itemID, qty)
    end
end

local function OnTooltipCleared(tooltip)
    if tooltip then
        tooltip.__fahRenderedKey = nil
        tooltip.__fahStackCount = nil
    end
end

local function HookStackCountSources()
    if not hooksecurefunc or not GameTooltip then
        return
    end
    if GameTooltip.SetBagItem then
        hooksecurefunc(GameTooltip, "SetBagItem", function(tt, bag, slot)
            local count = 1
            if C_Container and C_Container.GetContainerItemInfo then
                local info = C_Container.GetContainerItemInfo(bag, slot)
                count = (info and info.stackCount) or 1
            elseif GetContainerItemInfo then
                local _, itemCount = GetContainerItemInfo(bag, slot)
                count = itemCount or 1
            end
            tt.__fahStackCount = max(1, count)
        end)
    end
    if GameTooltip.SetMerchantItem then
        hooksecurefunc(GameTooltip, "SetMerchantItem", function(tt, idx)
            if GetMerchantItemInfo then
                local _, _, _, quantity = GetMerchantItemInfo(idx)
                tt.__fahStackCount = max(1, quantity or 1)
            end
        end)
    end
    if GameTooltip.SetAuctionItem then
        hooksecurefunc(GameTooltip, "SetAuctionItem", function(tt, listType, idx)
            if GetAuctionItemInfo then
                local _, _, count = GetAuctionItemInfo(listType, idx)
                tt.__fahStackCount = max(1, count or 1)
            end
        end)
    end
end

function TooltipAndUI:Init()
    HookStackCountSources()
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
        self.ahBar.statusText:SetText(Addon:L("BAR_SCAN_ABORTED"))
        return
    end
    if finished then
        self.ahBar.statusText:SetText(Addon:L("BAR_SCAN_COMPLETE", total))
        return
    end
    self.ahBar.statusText:SetText(Addon:L("BAR_SCANNING", current, total))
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
            self.sellAdvisorText:SetText(Addon:L("BAR_SELL_EMPTY"))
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
        self.sellAdvisorText:SetText(Addon:L(
            "BAR_SELL_ADVISOR",
            stackQty,
            Addon:FormatCopper(exactDeposit > 0 and exactDeposit or batch.upfrontDeposit),
            Addon:FormatCopper(batch.unitBreakEven0),
            Addon:FormatCopper(batch.unitBreakEvenR),
            Addon:FormatCopper(batch.netProfit0),
            batch.roiPct0
        ))
    end
end

function TooltipAndUI:RefreshAuctionBarStyle()
    local cfg = ForeverAHProfitDB and ForeverAHProfitDB.config
    if not self.ahBar or not cfg then
        return
    end
    local bar = self.ahBar
    if cfg.ahBarEnabled == false then
        bar:Hide()
        return
    end

    local ahShown = (AuctionFrame and AuctionFrame.IsShown and AuctionFrame:IsShown())
        or (AuctionHouseFrame and AuctionHouseFrame.IsShown and AuctionHouseFrame:IsShown())
    if ahShown then
        bar:Show()
    end

    bar:SetScale(cfg.ahBarScale or 1.0)
    bar:SetAlpha(cfg.ahBarAlpha or 0.95)
    bar:SetMovable(not cfg.ahBarLocked)
    bar:EnableMouse(true)

    if cfg.ahBarPoint and type(cfg.ahBarPoint) == "table" and cfg.ahBarPoint[1] then
        bar:ClearAllPoints()
        bar:SetPoint(
            cfg.ahBarPoint[1],
            UIParent,
            cfg.ahBarPoint[2] or "CENTER",
            cfg.ahBarPoint[3] or 0,
            cfg.ahBarPoint[4] or 0
        )
    else
        local parent = AuctionFrame or AuctionHouseFrame
        if parent then
            bar:ClearAllPoints()
            bar:SetPoint("BOTTOMRIGHT", parent, "TOPRIGHT", 0, 4)
        end
    end

    if bar.scanBtn then
        bar.scanBtn:SetText(Addon:L("BAR_FULL_SCAN"))
        if cfg.ahShowScanButton ~= false then bar.scanBtn:Show() else bar.scanBtn:Hide() end
    end
    if bar.clamBtn then
        bar.clamBtn:SetText(cfg.autoOpenClams and Addon:L("BAR_CLAM_ON") or Addon:L("BAR_CLAM_OFF"))
        if cfg.ahShowClamButton ~= false then bar.clamBtn:Show() else bar.clamBtn:Hide() end
    end
    if bar.configBtn then
        bar.configBtn:SetText(Addon:L("BAR_CONFIG"))
        if cfg.ahShowConfigButton ~= false then bar.configBtn:Show() else bar.configBtn:Hide() end
    end
    if bar.statusText and not (Addon.Scanner and Addon.Scanner.isScanning) then
        local cd = Addon.Scanner and Addon.Scanner:GetCooldownRemaining() or 0
        if cd > 0 then
            bar.statusText:SetText(Addon:L("BAR_GETALL_CD", floor(cd / 60), cd % 60))
        else
            bar.statusText:SetText(Addon:L("BAR_READY"))
        end
    end
    if bar.sellAdvisorText then
        if cfg.ahShowSellAdvisor ~= false then
            bar.sellAdvisorText:Show()
            bar:SetHeight(52)
        else
            bar.sellAdvisorText:Hide()
            bar:SetHeight(30)
        end
    end
    self:OnNewAuctionUpdate()
end

function TooltipAndUI:AttachAuctionBar()
    local cfg = ForeverAHProfitDB and ForeverAHProfitDB.config or {}
    if self.ahBar then
        self:RefreshAuctionBarStyle()
        return
    end

    local parent = AuctionFrame or AuctionHouseFrame
    if not parent then
        return
    end

    local bar = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    bar:SetSize(560, 52)
    bar:SetPoint("BOTTOMRIGHT", parent, "TOPRIGHT", 0, 4)
    if bar.SetBackdrop then
        bar:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true,
            tileSize = 16,
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        bar:SetBackdropColor(0.07, 0.10, 0.14, 0.92)
        bar:SetBackdropBorderColor(0.96, 0.77, 0.26, 0.55)
    end

    bar:SetMovable(true)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function(frame)
        local c = ForeverAHProfitDB and ForeverAHProfitDB.config
        if c and not c.ahBarLocked then
            frame:StartMoving()
        end
    end)
    bar:SetScript("OnDragStop", function(frame)
        frame:StopMovingOrSizing()
        local point, _, relPoint, x, y = frame:GetPoint()
        if ForeverAHProfitDB and ForeverAHProfitDB.config and point then
            ForeverAHProfitDB.config.ahBarPoint = { point, relPoint, floor(x + 0.5), floor(y + 0.5) }
        end
    end)

    local scanBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    scanBtn:SetSize(102, 22)
    scanBtn:SetPoint("TOPLEFT", bar, "TOPLEFT", 6, -4)
    scanBtn:SetText(Addon:L("BAR_FULL_SCAN"))
    -- Strictly hardware-event driven (OnClick) for Blizzard ToS compliance
    scanBtn:SetScript("OnClick", function()
        if Addon.Scanner then
            Addon.Scanner:RequestFullScan()
        end
    end)

    local clamBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    clamBtn:SetSize(92, 22)
    clamBtn:SetPoint("LEFT", scanBtn, "RIGHT", 4, 0)
    clamBtn:SetText(cfg.autoOpenClams and Addon:L("BAR_CLAM_ON") or Addon:L("BAR_CLAM_OFF"))
    clamBtn:SetScript("OnClick", function()
        if ForeverAHProfitDB and ForeverAHProfitDB.config then
            ForeverAHProfitDB.config.autoOpenClams = not ForeverAHProfitDB.config.autoOpenClams
            TooltipAndUI:RefreshAuctionBarStyle()
            if Addon.ConfigUI and Addon.ConfigUI.Refresh then
                Addon.ConfigUI:Refresh()
            end
        end
    end)

    local configBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    configBtn:SetSize(72, 22)
    configBtn:SetPoint("LEFT", clamBtn, "RIGHT", 4, 0)
    configBtn:SetText(Addon:L("BAR_CONFIG"))
    configBtn:SetScript("OnClick", function()
        if Addon.ConfigUI and Addon.ConfigUI.Toggle then
            Addon.ConfigUI:Toggle()
        end
    end)

    local statusText = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    statusText:SetPoint("LEFT", configBtn, "RIGHT", 8, 0)
    statusText:SetText(Addon:L("BAR_READY"))

    local sellAdvisorText = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sellAdvisorText:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 8, 6)
    sellAdvisorText:SetText(Addon:L("BAR_SELL_EMPTY"))

    bar.scanBtn = scanBtn
    bar.clamBtn = clamBtn
    bar.configBtn = configBtn
    bar.statusText = statusText
    bar.sellAdvisorText = sellAdvisorText
    self.sellAdvisorText = sellAdvisorText
    self.ahBar = bar
    self:RefreshAuctionBarStyle()
end
