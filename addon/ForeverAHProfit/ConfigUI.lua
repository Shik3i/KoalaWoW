local _, Addon = ...

local floor, format, pairs, ipairs = math.floor, string.format, pairs, ipairs

local ConfigUI = {
    frame = nil,
    controls = {},
    cycleControls = {},
    whitelistControls = {},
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

local function CreateSectionHeader(parent, x, y, title)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    fs:SetText("|cfff5c542" .. title .. "|r")
    return fs
end

local function CreateConfigCheckbox(parent, x, y, labelText, configKey, tooltipText, onChanged)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    cb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)

    local lbl = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    lbl:SetText(labelText)
    cb.labelText = lbl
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

    if tooltipText then
        cb:SetScript("OnEnter", function(self)
            if GameTooltip and GameTooltip.SetOwner then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(labelText, 1, 0.82, 0.25)
                GameTooltip:AddLine(tooltipText, 0.9, 0.92, 0.96, true)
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

local function CreateCycleButton(parent, x, y, width, prefix, configKey, options, formatter)
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(width, 22)
    btn:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    btn.prefix = prefix
    btn.configKey = configKey
    btn.options = options
    btn.formatter = formatter

    btn:SetScript("OnClick", function(self)
        if not ForeverAHProfitDB or not ForeverAHProfitDB.config then
            return
        end
        local cur = ForeverAHProfitDB.config[configKey]
        local nextIdx = 1
        for i, v in ipairs(options) do
            if v == cur then
                nextIdx = (i % #options) + 1
                break
            end
        end
        ForeverAHProfitDB.config[configKey] = options[nextIdx]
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
    self.statsText:SetText(format(
        "|cff94a3b8Clams In Bags:|r %d   |   |cff94a3b8Opened Total:|r %d   |   |cff10b981Pearls Looted:|r %d",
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

    for _, cb in ipairs(self.controls) do
        cb:SetChecked(cfg[cb.configKey] == true)
    end

    for _, wcb in ipairs(self.whitelistControls) do
        local wl = cfg.clamWhitelist or {}
        wcb:SetChecked(wl[wcb.clamItemID] == true)
    end

    for _, btn in ipairs(self.cycleControls) do
        local val = cfg[btn.configKey]
        local txt = btn.formatter and btn.formatter(val) or tostring(val)
        btn:SetText(btn.prefix .. ": " .. txt)
    end

    self:RefreshStatsOnly()
end

function ConfigUI:BuildFrame()
    if self.frame then
        return self.frame
    end

    local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    f:SetSize(640, 560)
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
    title:SetText("|cfff5c542Forever AH Profit|r — Customization & Auto-Clam Control Center")

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    -- ================= LEFT COLUMN: AUTO-CLAM & ENGINE =================
    CreateSectionHeader(f, 16, -46, "1. Auto-Clam Opener (ToS-Compliant, Default ON)")

    CreateConfigCheckbox(
        f, 16, -68,
        "Enable Auto-Clam Opener (ON by default)",
        "autoOpenClams",
        "Automatically opens whitelisted clams via UseContainerItem after looting.",
        function(enabled)
            if enabled and Addon.AutoClam then
                Addon.AutoClam:ScheduleScan(0.15)
            end
        end
    )
    CreateConfigCheckbox(
        f, 16, -90,
        "Auto-loot opened clam meat & pearls",
        "clamAutoLootContents",
        "Automatically loots clam contents even without holding auto-loot modifier."
    )
    CreateConfigCheckbox(
        f, 16, -112,
        "Pause opening during combat lockdown",
        "clamPauseInCombat",
        "Waits safely until combat ends before opening clams in your bags."
    )
    CreateConfigCheckbox(
        f, 16, -134,
        "Announce valuable Pearl drops in chat",
        "clamAnnounceValuableDrops",
        "Prints a highlighted alert with known AH price when a Pearl drops."
    )
    CreateConfigCheckbox(
        f, 16, -156,
        "Verbose chat log on each clam opened",
        "clamAnnounceOpen",
        "Prints a chat line each time a clam is opened."
    )

    CreateCycleButton(f, 18, -184, 150, "Min Free Slots", "clamMinFreeSlots", { 0, 1, 2, 3 }, function(v)
        return tostring(v or 1)
    end)

    local openNowBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    openNowBtn:SetSize(130, 22)
    openNowBtn:SetPoint("LEFT", f, "TOPLEFT", 174, -195)
    openNowBtn:SetText("Open Clams Now")
    openNowBtn:SetScript("OnClick", function()
        if Addon.AutoClam then
            Addon.AutoClam:ScanAndOpenNext(true)
        end
    end)

    local statsText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    statsText:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -214)
    self.statsText = statsText

    CreateSectionHeader(f, 16, -236, "Clam Whitelist Filter")
    local clamList = {
        { 5523, "Small Barnacled Clam (#5523)" },
        { 5524, "Thick-shelled Clam (#5524)" },
        { 7973, "Big-mouth Clam (#7973)" },
        { 15874, "Soft-shelled Clam (#15874)" },
        { 24476, "Jaggal Clam (#24476)" },
    }
    for idx, entry in ipairs(clamList) do
        local wcb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        wcb:SetSize(20, 20)
        wcb:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -256 - ((idx - 1) * 20))
        wcb.clamItemID = entry[1]
        local wlbl = wcb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        wlbl:SetPoint("LEFT", wcb, "RIGHT", 4, 0)
        wlbl:SetText(entry[2])
        wcb:SetScript("OnClick", function(btn)
            if ForeverAHProfitDB and ForeverAHProfitDB.config then
                ForeverAHProfitDB.config.clamWhitelist[entry[1]] = btn:GetChecked() and true or false
            end
        end)
        self.whitelistControls[#self.whitelistControls + 1] = wcb
    end

    -- ================= SECTION 2: FINANCIAL ENGINE =================
    CreateSectionHeader(f, 16, -372, "2. Profit, Reputation & Deposit Risk Engine")

    CreateCycleButton(f, 18, -396, 138, "Rep Discount", "repDiscountPct", { 0, 10, 15, 20 }, function(v)
        return tostring(v or 10) .. "%"
    end)
    CreateCycleButton(f, 162, -396, 138, "AH Cut", "ahCutPct", { 5, 15 }, function(v)
        return tostring(v or 5) .. "%"
    end)
    CreateCycleButton(f, 18, -424, 138, "Deposit Mode", "depositMode", { "manual", "classic_formula" }, function(v)
        return v == "classic_formula" and "Classic 15%" or "Manual/Custom"
    end)
    CreateCycleButton(f, 162, -424, 138, "Target ROI", "targetRoiPct", { 15, 25, 50, 100 }, function(v)
        return tostring(v or 25) .. "%"
    end)
    CreateCycleButton(f, 18, -452, 138, "Risk Periods", "riskPeriods", { 0, 1, 2, 3, 4, 5 }, function(v)
        return tostring(v or 1) .. "x Exp"
    end)
    CreateConfigCheckbox(
        f, 162, -452,
        "Vendor Arbitrage Chat Alerts",
        "chatAlertsArbitrage",
        "Prints profitable vendor deals in chat when opening merchants."
    )

    -- ================= RIGHT COLUMN: TOOLTIP & AH BAR UI/UX =================
    CreateSectionHeader(f, 332, -46, "3. Tooltip UI/UX Customization")

    CreateConfigCheckbox(f, 332, -68, "Enable Profit Tooltips", "tooltipEnabled")
    CreateConfigCheckbox(f, 332, -90, "Compact 1-Line Tooltip Mode", "tooltipCompactMode", "Shows Verdict, AH Price, Net Profit, and 1x Break-Even on a single clean line.")
    CreateCycleButton(f, 336, -116, 190, "Modifier Key", "tooltipModifier", { "NONE", "SHIFT", "ALT", "CTRL" })

    CreateConfigCheckbox(f, 332, -144, "Show Verdict Header Tag", "tooltipShowVerdict")
    CreateConfigCheckbox(f, 332, -166, "Show Vendor Sell Price", "tooltipShowVendorSell")
    CreateConfigCheckbox(f, 332, -188, "Show NPC Vendor Buy Cost", "tooltipShowVendorBuy")
    CreateConfigCheckbox(f, 332, -210, "Show NPC Source & Trust Badge", "tooltipShowVendorSource")
    CreateConfigCheckbox(f, 332, -232, "Show AH Min Buyout & Scan Age", "tooltipShowAHBuyout")
    CreateConfigCheckbox(f, 332, -254, "Show Net Profit & ROI %", "tooltipShowNetProfit")
    CreateConfigCheckbox(f, 332, -276, "Show 1x-Risk Break-Even", "tooltipShowBreakEven")
    CreateConfigCheckbox(f, 332, -298, "Show Target ROI Price", "tooltipShowTargetPrice")
    CreateConfigCheckbox(f, 332, -320, "Show Estimated Stack Deposit", "tooltipShowDeposit")
    CreateConfigCheckbox(f, 332, -342, "Show Low-Liquidity / Bait Alerts", "tooltipShowMarketAlerts")

    CreateSectionHeader(f, 332, -372, "4. AH Overlay Bar UI/UX Customization")
    CreateConfigCheckbox(f, 332, -394, "Show Auction House Bar", "ahBarEnabled")
    CreateConfigCheckbox(f, 496, -394, "Lock Dragging", "ahBarLocked")
    CreateConfigCheckbox(f, 332, -416, "Show Live Sell Advisor Strip", "ahShowSellAdvisor")
    CreateConfigCheckbox(f, 496, -416, "Clam Toggle Btn", "ahShowClamButton")

    CreateCycleButton(f, 336, -444, 140, "Bar Scale", "ahBarScale", { 0.85, 1.0, 1.15, 1.3 }, function(v)
        return format("%.0f%%", (tonumber(v) or 1.0) * 100)
    end)
    CreateCycleButton(f, 482, -444, 140, "Opacity", "ahBarAlpha", { 0.6, 0.8, 0.95, 1.0 }, function(v)
        return format("%.0f%%", (tonumber(v) or 0.95) * 100)
    end)

    -- Bottom Utility Action Row
    local resetPosBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    resetPosBtn:SetSize(145, 24)
    resetPosBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 18, 16)
    resetPosBtn:SetText("Reset AH Bar Position")
    resetPosBtn:SetScript("OnClick", function()
        if ForeverAHProfitDB and ForeverAHProfitDB.config then
            ForeverAHProfitDB.config.ahBarPoint = nil
            NotifyVisualRefresh()
            Addon:Print("AH Overlay Bar position reset.")
        end
    end)

    local defaultsBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    defaultsBtn:SetSize(145, 24)
    defaultsBtn:SetPoint("LEFT", resetPosBtn, "RIGHT", 8, 0)
    defaultsBtn:SetText("Reset All Defaults")
    defaultsBtn:SetScript("OnClick", function()
        Addon:ResetConfigToDefaults()
        Addon:Print("All settings reset to defaults (Auto-Clam: ON).")
    end)

    local doneBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    doneBtn:SetSize(110, 24)
    doneBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 16)
    doneBtn:SetText("Close")
    doneBtn:SetScript("OnClick", function() f:Hide() end)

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
