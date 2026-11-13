local _, Addon = ...

local format, ipairs, tostring, tonumber = string.format, ipairs, tostring, tonumber

local ConfigUI = {
    frame = nil,
    titleText = nil,
    sectionHeaders = {},
    controls = {},
    cycleControls = {},
    whitelistControls = {},
    actionButtons = {},
    statsText = nil,
}
Addon.ConfigUI = ConfigUI

local function NotifyVisualRefresh()
    if Addon.TooltipAndUI then
        if Addon.TooltipAndUI.InvalidateCache then
            Addon.TooltipAndUI:InvalidateCache()
        end
        if Addon.TooltipAndUI.RefreshAuctionBarStyle then
            Addon.TooltipAndUI:RefreshAuctionBarStyle()
        end
    end
end

local function CreateSectionHeader(parent, x, y, titleKey)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    fs.titleKey = titleKey
    fs:SetText("|cfff5c542" .. Addon:L(titleKey) .. "|r")
    ConfigUI.sectionHeaders[#ConfigUI.sectionHeaders + 1] = fs
    return fs
end

local function CreateConfigCheckbox(parent, x, y, labelKey, configKey, tooltipKey, onChanged)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    cb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)

    local lbl = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    lbl:SetText(Addon:L(labelKey))
    cb.labelText = lbl
    cb.labelKey = labelKey
    cb.tooltipKey = tooltipKey
    cb.configKey = configKey

    cb:SetScript("OnClick", function(btn)
        if not ForeverAHProfitDB or not ForeverAHProfitDB.config then
            return
        end
        ForeverAHProfitDB.config[configKey] = btn:GetChecked() and true or false
        NotifyVisualRefresh()
        if onChanged then
            onChanged(ForeverAHProfitDB.config[configKey])
        end
    end)

    if tooltipKey then
        cb:SetScript("OnEnter", function(self)
            if GameTooltip and GameTooltip.SetOwner then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(Addon:L(self.labelKey), 1, 0.82, 0.25)
                GameTooltip:AddLine(Addon:L(self.tooltipKey), 0.9, 0.92, 0.96, true)
                GameTooltip:Show()
            end
        end)
        cb:SetScript("OnLeave", function()
            if GameTooltip and GameTooltip.Hide then
                GameTooltip:Hide()
            end
        end)
    end

    ConfigUI.controls[#ConfigUI.controls + 1] = cb
    return cb
end

local function CreateCycleButton(parent, x, y, width, prefixKey, configKey, options, formatter)
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(width, 22)
    btn:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    btn.prefixKey = prefixKey
    btn.configKey = configKey
    btn.options = options
    btn.formatter = formatter

    btn:SetScript("OnClick", function()
        if not ForeverAHProfitDB or not ForeverAHProfitDB.config then
            return
        end
        local cur = ForeverAHProfitDB.config[configKey]
        local opts = btn.options
        local nextIdx = 1
        for i, v in ipairs(opts) do
            if v == cur then
                nextIdx = (i % #opts) + 1
                break
            end
        end
        ForeverAHProfitDB.config[configKey] = opts[nextIdx]
        NotifyVisualRefresh()
        ConfigUI:Refresh()
    end)

    ConfigUI.cycleControls[#ConfigUI.cycleControls + 1] = btn
    return btn
end

function ConfigUI:RefreshStatsOnly()
    if not self.statsText or not ForeverAHProfitDB then
        return
    end
    local stats = ForeverAHProfitDB.clamStats or {}
    local inBags = Addon.AutoClam and Addon.AutoClam:CountClamsInBags() or 0
    self.statsText:SetText(Addon:L(
        "CFG_CLAM_STATS",
        inBags,
        stats.totalOpened or 0,
        stats.totalPearls or 0
    ))
end

function ConfigUI:Refresh()
    if not self.frame or not ForeverAHProfitDB or not ForeverAHProfitDB.config then
        return
    end
    local cfg = ForeverAHProfitDB.config

    if self.titleText then
        self.titleText:SetText(Addon:L("CFG_TITLE"))
    end

    for _, hdr in ipairs(self.sectionHeaders) do
        hdr:SetText("|cfff5c542" .. Addon:L(hdr.titleKey) .. "|r")
    end

    for _, cb in ipairs(self.controls) do
        cb:SetChecked(cfg[cb.configKey] == true)
        if cb.labelText and cb.labelKey then
            cb.labelText:SetText(Addon:L(cb.labelKey))
        end
    end

    for _, wcb in ipairs(self.whitelistControls) do
        local wl = cfg.clamWhitelist or {}
        wcb:SetChecked(wl[wcb.clamItemID] == true)
        if wcb.labelText then
            local clamName = Addon.GetLocalizedClamName and Addon:GetLocalizedClamName(wcb.clamItemID) or ("Item #" .. wcb.clamItemID)
            wcb.labelText:SetText(format("%s (#%d)", clamName, wcb.clamItemID))
        end
    end

    for _, btn in ipairs(self.cycleControls) do
        if btn.configKey == "locale" and Addon.SupportedLocales then
            btn.options = Addon.SupportedLocales
        end
        local val = cfg[btn.configKey]
        local txt = btn.formatter and btn.formatter(val) or tostring(val)
        btn:SetText(Addon:L(btn.prefixKey) .. ": " .. txt)
    end

    for _, abtn in ipairs(self.actionButtons) do
        abtn:SetText(Addon:L(abtn.labelKey))
    end

    self:RefreshStatsOnly()
end

function ConfigUI:BuildFrame()
    if self.frame then
        return self.frame
    end

    local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    f:SetSize(670, 565)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)

    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true,
            tileSize = 16,
            edgeSize = 14,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropColor(0.05, 0.08, 0.12, 0.96)
        f:SetBackdropBorderColor(0.96, 0.77, 0.26, 0.75)
    end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -14)
    title:SetText(Addon:L("CFG_TITLE"))
    self.titleText = title

    local langBtn = CreateCycleButton(
        f, 470, -11, 155,
        "CFG_LANG_BTN",
        "locale",
        Addon.SupportedLocales or { "AUTO", "enUS", "deDE" },
        function(v)
            if v == "AUTO" then return Addon:L("LANG_AUTO") end
            if v == "deDE" then return Addon:L("LANG_DE") end
            if v == "enUS" then return Addon:L("LANG_EN") end
            return tostring(v)
        end
    )
    langBtn:ClearAllPoints()
    langBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -38, -11)

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    -- ================= LEFT COLUMN: AUTO-CLAM & ENGINE =================
    CreateSectionHeader(f, 16, -46, "CFG_SEC_CLAM")

    CreateConfigCheckbox(
        f, 16, -68,
        "CFG_CLAM_ENABLE",
        "autoOpenClams",
        "CFG_CLAM_ENABLE_TT",
        function(enabled)
            if enabled and Addon.AutoClam then
                Addon.AutoClam:ScheduleScan(0.15)
            end
        end
    )
    CreateConfigCheckbox(
        f, 16, -90,
        "CFG_CLAM_AUTOLOOT",
        "clamAutoLootContents",
        "CFG_CLAM_AUTOLOOT_TT"
    )
    CreateConfigCheckbox(
        f, 16, -112,
        "CFG_CLAM_COMBAT",
        "clamPauseInCombat",
        "CFG_CLAM_COMBAT_TT"
    )
    CreateConfigCheckbox(
        f, 16, -134,
        "CFG_CLAM_PEARLS",
        "clamAnnounceValuableDrops",
        "CFG_CLAM_PEARLS_TT"
    )
    CreateConfigCheckbox(
        f, 16, -156,
        "CFG_CLAM_VERBOSE",
        "clamAnnounceOpen",
        "CFG_CLAM_VERBOSE_TT"
    )

    CreateCycleButton(f, 18, -184, 150, "CFG_CLAM_MIN_SLOTS", "clamMinFreeSlots", { 0, 1, 2, 3 }, function(v)
        return tostring(v or 1)
    end)

    local openNowBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    openNowBtn:SetSize(145, 22)
    openNowBtn:SetPoint("LEFT", f, "TOPLEFT", 174, -195)
    openNowBtn.labelKey = "CFG_OPEN_CLAMS_NOW"
    openNowBtn:SetText(Addon:L("CFG_OPEN_CLAMS_NOW"))
    openNowBtn:SetScript("OnClick", function()
        if Addon.AutoClam then
            Addon.AutoClam:ScanAndOpenNext(true)
        end
    end)
    self.actionButtons[#self.actionButtons + 1] = openNowBtn

    local statsText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    statsText:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -214)
    self.statsText = statsText

    CreateSectionHeader(f, 16, -236, "CFG_SEC_WHITELIST")
    local clamIDs = { 5523, 5524, 7973, 15874, 24476 }
    for idx, itemID in ipairs(clamIDs) do
        local wcb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        wcb:SetSize(20, 20)
        wcb:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -256 - ((idx - 1) * 20))
        wcb.clamItemID = itemID
        local wlbl = wcb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        wlbl:SetPoint("LEFT", wcb, "RIGHT", 4, 0)
        wcb.labelText = wlbl
        local cname = Addon.GetLocalizedClamName and Addon:GetLocalizedClamName(itemID) or ("Item #" .. itemID)
        wlbl:SetText(format("%s (#%d)", cname, itemID))
        wcb:SetScript("OnClick", function(btn)
            if ForeverAHProfitDB and ForeverAHProfitDB.config then
                ForeverAHProfitDB.config.clamWhitelist[itemID] = btn:GetChecked() and true or false
            end
        end)
        self.whitelistControls[#self.whitelistControls + 1] = wcb
    end

    -- ================= SECTION 2: FINANCIAL ENGINE =================
    CreateSectionHeader(f, 16, -372, "CFG_SEC_ENGINE")

    CreateCycleButton(f, 18, -396, 142, "CFG_REP_DISCOUNT", "repDiscountPct", { 0, 10, 15, 20 }, function(v)
        return tostring(v or 10) .. "%"
    end)
    CreateCycleButton(f, 166, -396, 142, "CFG_AH_CUT", "ahCutPct", { 5, 15 }, function(v)
        return tostring(v or 5) .. "%"
    end)
    CreateCycleButton(f, 18, -424, 142, "CFG_DEP_MODE", "depositMode", { "manual", "classic_formula" }, function(v)
        return v == "classic_formula" and Addon:L("DEP_MODE_CLASSIC") or Addon:L("DEP_MODE_MANUAL")
    end)
    CreateCycleButton(f, 166, -424, 142, "CFG_TARGET_ROI", "targetRoiPct", { 15, 25, 50, 100 }, function(v)
        return tostring(v or 25) .. "%"
    end)
    CreateCycleButton(f, 18, -452, 142, "CFG_RISK_PERIODS", "riskPeriods", { 0, 1, 2, 3, 4, 5 }, function(v)
        return Addon:L("CFG_RISK_PERIODS_VAL", v or 1)
    end)
    CreateCycleButton(f, 166, -452, 142, "CFG_MIN_DEPOSIT", "minAuctionDeposit", { 10, 50, 100, 200 }, function(v)
        return Addon:FormatCopper(v or 100)
    end)
    CreateConfigCheckbox(
        f, 16, -480,
        "CFG_CHAT_ARBITRAGE",
        "chatAlertsArbitrage",
        "CFG_CHAT_ARBITRAGE_TT"
    )

    -- ================= RIGHT COLUMN: TOOLTIP & AH BAR UI/UX =================
    CreateSectionHeader(f, 344, -46, "CFG_SEC_TOOLTIP")

    CreateConfigCheckbox(f, 344, -68, "CFG_TT_ENABLE", "tooltipEnabled")
    CreateConfigCheckbox(f, 344, -90, "CFG_TT_COMPACT", "tooltipCompactMode", "CFG_TT_COMPACT_TT")
    CreateCycleButton(f, 348, -116, 200, "CFG_TT_MOD", "tooltipModifier", { "NONE", "SHIFT", "ALT", "CTRL" }, function(v)
        return v == "NONE" and Addon:L("MOD_NONE") or tostring(v)
    end)

    CreateConfigCheckbox(f, 344, -144, "CFG_TT_VERDICT", "tooltipShowVerdict")
    CreateConfigCheckbox(f, 344, -166, "CFG_TT_VENDOR_SELL", "tooltipShowVendorSell")
    CreateConfigCheckbox(f, 344, -188, "CFG_TT_VENDOR_BUY", "tooltipShowVendorBuy")
    CreateConfigCheckbox(f, 344, -210, "CFG_TT_VENDOR_SRC", "tooltipShowVendorSource")
    CreateConfigCheckbox(f, 344, -232, "CFG_TT_AH_BUYOUT", "tooltipShowAHBuyout")
    CreateConfigCheckbox(f, 344, -254, "CFG_TT_NET_PROFIT", "tooltipShowNetProfit")
    CreateConfigCheckbox(f, 344, -276, "CFG_TT_BREAK_EVEN", "tooltipShowBreakEven")
    CreateConfigCheckbox(f, 344, -298, "CFG_TT_TARGET_PRICE", "tooltipShowTargetPrice")
    CreateConfigCheckbox(f, 344, -320, "CFG_TT_DEPOSIT", "tooltipShowDeposit")
    CreateConfigCheckbox(f, 344, -342, "CFG_TT_ALERTS", "tooltipShowMarketAlerts")

    CreateSectionHeader(f, 344, -372, "CFG_SEC_BAR")
    CreateConfigCheckbox(f, 344, -394, "CFG_BAR_SHOW", "ahBarEnabled")
    CreateConfigCheckbox(f, 514, -394, "CFG_BAR_LOCK", "ahBarLocked")
    CreateConfigCheckbox(f, 344, -416, "CFG_BAR_ADVISOR", "ahShowSellAdvisor")
    CreateConfigCheckbox(f, 514, -416, "CFG_BAR_CLAM_BTN", "ahShowClamButton")

    CreateCycleButton(f, 348, -444, 148, "CFG_BAR_SCALE", "ahBarScale", { 0.85, 1.0, 1.15, 1.3 }, function(v)
        return format("%.0f%%", (tonumber(v) or 1.0) * 100)
    end)
    CreateCycleButton(f, 502, -444, 148, "CFG_BAR_ALPHA", "ahBarAlpha", { 0.6, 0.8, 0.95, 1.0 }, function(v)
        return format("%.0f%%", (tonumber(v) or 0.95) * 100)
    end)
    CreateConfigCheckbox(f, 344, -474, "CFG_BAR_SCAN_BTN", "ahShowScanButton")

    -- Bottom Utility Action Row
    local resetPosBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    resetPosBtn:SetSize(165, 24)
    resetPosBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 18, 16)
    resetPosBtn.labelKey = "CFG_RESET_BAR_POS"
    resetPosBtn:SetText(Addon:L("CFG_RESET_BAR_POS"))
    resetPosBtn:SetScript("OnClick", function()
        if ForeverAHProfitDB and ForeverAHProfitDB.config then
            ForeverAHProfitDB.config.ahBarPoint = nil
            NotifyVisualRefresh()
            Addon:Print(Addon:L("MSG_BAR_POS_RESET"))
        end
    end)
    self.actionButtons[#self.actionButtons + 1] = resetPosBtn

    local defaultsBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    defaultsBtn:SetSize(175, 24)
    defaultsBtn:SetPoint("LEFT", resetPosBtn, "RIGHT", 8, 0)
    defaultsBtn.labelKey = "CFG_RESET_DEFAULTS"
    defaultsBtn:SetText(Addon:L("CFG_RESET_DEFAULTS"))
    defaultsBtn:SetScript("OnClick", function()
        Addon:ResetConfigToDefaults()
        Addon:Print(Addon:L("MSG_DEFAULTS_RESET"))
    end)
    self.actionButtons[#self.actionButtons + 1] = defaultsBtn

    local doneBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    doneBtn:SetSize(110, 24)
    doneBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 16)
    doneBtn.labelKey = "CFG_CLOSE"
    doneBtn:SetText(Addon:L("CFG_CLOSE"))
    doneBtn:SetScript("OnClick", function() f:Hide() end)
    self.actionButtons[#self.actionButtons + 1] = doneBtn

    f:Hide()
    self.frame = f
    return f
end

function ConfigUI:Show()
    local f = self:BuildFrame()
    self:Refresh()
    f:Show()
end

function ConfigUI:Hide()
    if self.frame then
        self.frame:Hide()
    end
end

function ConfigUI:Toggle()
    local f = self:BuildFrame()
    if f:IsShown() then
        f:Hide()
    else
        self:Refresh()
        f:Show()
    end
end
