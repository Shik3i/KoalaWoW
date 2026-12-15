local _, Addon = ...

local format, ipairs, tostring = string.format, ipairs, tostring

local ConfigUI = {
    frame = nil,
    hud = nil,
    titleText = nil,
    taglineText = nil,
    sectionHeaders = {},
    controls = {},
    cycleControls = {},
    whitelistControls = {},
    actionButtons = {},
    statsText = nil,
}
Addon.ConfigUI = ConfigUI

local function CreateSectionHeader(parent, x, y, titleKey)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    fs.titleKey = titleKey
    fs:SetText("|cff38bdf8" .. Addon:L(titleKey) .. "|r")
    ConfigUI.sectionHeaders[#ConfigUI.sectionHeaders + 1] = fs
    return fs
end

local function CreateCheckbox(parent, x, y, labelKey, configKey, tooltipKey, onChanged)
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
        if not ShutTheClamUpDB or not ShutTheClamUpDB.config then
            return
        end
        ShutTheClamUpDB.config[configKey] = btn:GetChecked() and true or false
        ConfigUI:UpdateHUD()
        if onChanged then
            onChanged(ShutTheClamUpDB.config[configKey])
        end
    end)

    -- the label is a font string and takes no mouse input: without a hit area over it, only the 22x22 box
    -- would switch the option
    local hit = CreateFrame("Button", nil, parent)
    hit:SetPoint("LEFT", cb, "RIGHT", 0, 0)
    hit:SetSize(250, 22)
    hit:SetScript("OnClick", function() cb:Click() end)
    if tooltipKey then
        hit:SetScript("OnEnter", function() cb:GetScript("OnEnter")(cb) end)
        hit:SetScript("OnLeave", function() cb:GetScript("OnLeave")(cb) end)
    end

    if tooltipKey then
        cb:SetScript("OnEnter", function(self)
            if GameTooltip and GameTooltip.SetOwner then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(Addon:L(self.labelKey), 0.22, 0.74, 0.97)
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
        if not ShutTheClamUpDB or not ShutTheClamUpDB.config then
            return
        end
        local cur = ShutTheClamUpDB.config[configKey]
        local opts = btn.options
        local nextIdx = 1
        for i, v in ipairs(opts) do
            if v == cur then
                nextIdx = (i % #opts) + 1
                break
            end
        end
        ShutTheClamUpDB.config[configKey] = opts[nextIdx]
        ConfigUI:UpdateHUD()
        ConfigUI:Refresh()
    end)

    ConfigUI.cycleControls[#ConfigUI.cycleControls + 1] = btn
    return btn
end

-- ================= DRAGGABLE MINI-HUD WIDGET =================
function ConfigUI:UpdateHUD()
    if not self.hud or not ShutTheClamUpDB or not ShutTheClamUpDB.config then
        return
    end
    local cfg = ShutTheClamUpDB.config
    -- the count costs a whole bag sweep: do it only when the HUD is actually visible
    if not cfg.hudEnabled then
        self.hud:Hide()
        return
    end
    local stats = ShutTheClamUpDB.stats or {}
    local inBags = Addon.AutoClam and Addon.AutoClam:CountClamsInBags() or 0

    if cfg.hudHideWhenEmpty and inBags == 0 then
        self.hud:Hide()
        return
    end
    self.hud:Show()
    self.hud:SetScale(cfg.hudScale or 1.0)
    self.hud:SetAlpha(math.max(0.8, tonumber(cfg.hudAlpha) or 0.92)) -- below 0.8 the text stops being readable
    self.hud:SetMovable(not cfg.hudLocked)

    if type(cfg.hudPoint) == "table" and cfg.hudPoint[1] then
        self.hud:ClearAllPoints()
        self.hud:SetPoint(
            cfg.hudPoint[1],
            UIParent,
            cfg.hudPoint[2] or "CENTER",
            cfg.hudPoint[3] or 0,
            cfg.hudPoint[4] or 0
        )
    else
        self.hud:ClearAllPoints()
        self.hud:SetPoint("TOP", UIParent, "TOP", 0, -90)
    end
    if self.hud.SetClampedToScreen then
        self.hud:SetClampedToScreen(true) -- a HUD dragged off the screen could not be dragged back
    end

    local statusTag = cfg.enabled and ("|cff10b981" .. Addon:L("ON") .. "|r") or ("|cfff43f5e" .. Addon:L("OFF") .. "|r")
    if cfg.autoOpen then
        statusTag = statusTag .. "|cfff59e0b · " .. Addon:L("AUTO_TAG") .. "|r"
    end
    if self.hud.label then
        self.hud.label:SetText(Addon:L("HUD_LABEL", inBags, stats.totalPearls or 0, statusTag))
    end
end

function ConfigUI:BuildHUD()
    if self.hud then
        self:UpdateHUD()
        return self.hud
    end

    local hud = CreateFrame("Button", nil, UIParent, "BackdropTemplate")
    hud:SetSize(218, 28)
    hud:SetPoint("TOP", UIParent, "TOP", 0, -90)
    hud:SetFrameStrata("MEDIUM")
    hud:SetMovable(true)
    hud:EnableMouse(true)
    if hud.SetClampedToScreen then
        hud:SetClampedToScreen(true)
    end
    hud:RegisterForDrag("LeftButton")
    hud:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    if hud.SetBackdrop then
        hud:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true,
            tileSize = 16,
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        hud:SetBackdropColor(0.05, 0.09, 0.14, 0.92)
        hud:SetBackdropBorderColor(0.22, 0.74, 0.97, 0.75)
    end

    local label = hud:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("CENTER", hud, "CENTER", 0, 0)
    hud.label = label

    hud:SetScript("OnDragStart", function(frame)
        local cfg = ShutTheClamUpDB and ShutTheClamUpDB.config
        if cfg and not cfg.hudLocked then
            frame:StartMoving()
        end
    end)
    hud:SetScript("OnDragStop", function(frame)
        frame:StopMovingOrSizing()
        local point, _, relPoint, x, y = frame:GetPoint()
        if ShutTheClamUpDB and ShutTheClamUpDB.config and point then
            ShutTheClamUpDB.config.hudPoint = { point, relPoint, math.floor(x + 0.5), math.floor(y + 0.5) }
        end
    end)
    hud:SetScript("OnClick", function(_, button)
        if not ShutTheClamUpDB or not ShutTheClamUpDB.config then
            return
        end
        if button == "RightButton" then
            ConfigUI:Toggle()
            return
        end
        if IsShiftKeyDown and IsShiftKeyDown() then
            ShutTheClamUpDB.config.enabled = not ShutTheClamUpDB.config.enabled
            Addon:Print(ShutTheClamUpDB.config.enabled and Addon:L("MSG_ENABLED") or Addon:L("MSG_DISABLED"))
            ConfigUI:UpdateHUD()
            ConfigUI:Refresh()
            return
        end
        -- one click opens one clam; a click with nothing to open never flips the engine
        if Addon.AutoClam then
            Addon.AutoClam:ScanAndOpenNext(true)
        end
    end)
    hud:SetScript("OnEnter", function(self)
        if GameTooltip and GameTooltip.SetOwner then
            local p = Addon:GetPersonaInfo()
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText(p.title, 0.22, 0.74, 0.97)
            GameTooltip:AddLine(p.tagline, 0.75, 0.82, 0.90, true)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(Addon:L("HUD_TT_HINT_1"), 0.9, 0.92, 0.96)
            GameTooltip:AddLine(Addon:L("HUD_TT_HINT_2"), 0.9, 0.92, 0.96)
            GameTooltip:AddLine(Addon:L("HUD_TT_HINT_3"), 0.9, 0.92, 0.96)
            GameTooltip:Show()
        end
    end)
    hud:SetScript("OnLeave", function()
        if GameTooltip and GameTooltip.Hide then
            GameTooltip:Hide()
        end
    end)

    self.hud = hud
    self:UpdateHUD()
    return hud
end

-- ================= CUSTOMIZATION CONTROL WINDOW =================
function ConfigUI:RefreshStatsOnly()
    if not self.statsText or not ShutTheClamUpDB then
        return
    end
    local stats = ShutTheClamUpDB.stats or {}
    local inBags = Addon.AutoClam and Addon.AutoClam:CountClamsInBags() or 0
    self.statsText:SetText(Addon:L(
        "CFG_STATS",
        inBags,
        stats.totalOpened or 0,
        stats.totalPearls or 0
    ))
end

function ConfigUI:Refresh()
    if not self.frame or not ShutTheClamUpDB or not ShutTheClamUpDB.config then
        return
    end
    local cfg = ShutTheClamUpDB.config
    local p = Addon:GetPersonaInfo()

    if self.titleText then
        self.titleText:SetText(Addon:L("CFG_TITLE", p.title))
    end
    if self.taglineText then
        self.taglineText:SetText("|cff94a3b8" .. p.tagline .. "|r")
    end

    for _, hdr in ipairs(self.sectionHeaders) do
        hdr:SetText("|cff38bdf8" .. Addon:L(hdr.titleKey) .. "|r")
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
            local clamName = Addon:GetLocalizedClamName(wcb.clamItemID)
            wcb.labelText:SetText(format("%s (#%d)", clamName, wcb.clamItemID))
        end
    end

    for _, btn in ipairs(self.cycleControls) do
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
    f:SetSize(610, 430)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    if f.SetClampedToScreen then
        f:SetClampedToScreen(true) -- a window dragged off the screen could not be reached again
    end
    f:EnableKeyboard(true)
    f:SetScript("OnKeyDown", function(frame, key)
        -- Escape closes it, like every other window
        if key == "ESCAPE" then
            frame:Hide()
        end
    end)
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
        f:SetBackdropBorderColor(0.22, 0.74, 0.97, 0.80)
    end

    local p = Addon:GetPersonaInfo()

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -12)
    title:SetText(Addon:L("CFG_TITLE", p.title))
    self.titleText = title

    local tagline = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tagline:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -32)
    tagline:SetText("|cff94a3b8" .. p.tagline .. "|r")
    self.taglineText = tagline

    local langBtn = CreateCycleButton(
        f, 410, -10, 155,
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
    langBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -36, -10)

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    -- ================= LEFT COLUMN: ENGINE & STATS =================
    CreateSectionHeader(f, 16, -56, "CFG_SEC_AUTO")

    CreateCheckbox(f, 16, -78, "CFG_ENABLE", "enabled", "CFG_ENABLE_TT", function(enabled)
        if enabled and Addon.AutoClam and ShutTheClamUpDB.config.autoOpen then
            Addon.AutoClam:ScheduleScan(0.15)
        end
    end)
    CreateCheckbox(f, 16, -100, "CFG_AUTO_OPEN", "autoOpen", "CFG_AUTO_OPEN_TT", function(on)
        if on then
            Addon.AutoClam.opens = 0
            Addon.AutoClam:ScheduleScan(0.2)
        end
    end)
    CreateCycleButton(f, 18, -122, 190, "CFG_AUTO_LIMIT", "autoOpenLimit", { 10, 25, 40, 100 }, function(v)
        return tostring(tonumber(v) or 40)
    end)
    CreateCheckbox(f, 16, -146, "CFG_AUTOLOOT", "autoLootContents", "CFG_AUTOLOOT_TT")
    CreateCheckbox(f, 16, -168, "CFG_PEARLS", "announcePearls", "CFG_PEARLS_TT")
    CreateCheckbox(f, 16, -190, "CFG_VERBOSE", "announceOpen", "CFG_VERBOSE_TT")
    CreateCheckbox(f, 16, -212, "CFG_PUNS", "punMode", "CFG_PUNS_TT")
    CreateCheckbox(f, 16, -234, "CFG_SOUND", "soundOnPearl", "CFG_SOUND_TT")

    CreateCycleButton(f, 18, -262, 190, "CFG_MIN_SLOTS", "minFreeSlots", { 0, 1, 2, 3, 4 }, function(v)
        return tostring(v or 1)
    end)

    local shuckBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    shuckBtn:SetSize(155, 22)
    shuckBtn:SetPoint("LEFT", f, "TOPLEFT", 218, -273)
    shuckBtn.labelKey = "CFG_SHUCK_NOW"
    shuckBtn:SetText(Addon:L("CFG_SHUCK_NOW"))
    shuckBtn:SetScript("OnClick", function()
        if Addon.AutoClam then
            Addon.AutoClam:ScanAndOpenNext(true)
        end
    end)
    self.actionButtons[#self.actionButtons + 1] = shuckBtn

    CreateCycleButton(
        f, 18, -292, 386,
        "CFG_PERSONA_BTN",
        "persona",
        Addon.SupportedPersonas or { "STCU", "SILENCE", "CLAMSLAM", "CLAMAGEDDON", "MOTHER", "SHUCK" },
        function(v)
            local loc = Addon:IsGerman() and "deDE" or "enUS"
            local entry = Addon.Personas and Addon.Personas[v]
            return (entry and entry[loc] and entry[loc].title) or tostring(v)
        end
    )

    local statsText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    statsText:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -326)
    self.statsText = statsText

    -- ================= RIGHT COLUMN: WHITELIST & MINI-HUD UI/UX =================
    CreateSectionHeader(f, 336, -56, "CFG_SEC_WHITELIST")
    -- one list for everything: the catalogue is the source of the whitelist default as well
    local clamIDs = {}
    for itemID in pairs(Addon.CLAM_CATALOG or {}) do
        clamIDs[#clamIDs + 1] = itemID
    end
    table.sort(clamIDs)
    for idx, itemID in ipairs(clamIDs) do
        local wcb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        wcb:SetSize(20, 20)
        wcb:SetPoint("TOPLEFT", f, "TOPLEFT", 336, -78 - ((idx - 1) * 20))
        wcb.clamItemID = itemID
        local wlbl = wcb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        wlbl:SetPoint("LEFT", wcb, "RIGHT", 4, 0)
        wcb.labelText = wlbl
        wlbl:SetText(format("%s (#%d)", Addon:GetLocalizedClamName(itemID), itemID))
        wcb:SetScript("OnClick", function(btn)
            if ShutTheClamUpDB and ShutTheClamUpDB.config then
                ShutTheClamUpDB.config.clamWhitelist[itemID] = btn:GetChecked() and true or false
                ConfigUI:UpdateHUD()
                ConfigUI:RefreshStatsOnly()
            end
        end)
        self.whitelistControls[#self.whitelistControls + 1] = wcb
    end

    CreateSectionHeader(f, 336, -196, "CFG_SEC_HUD")
    CreateCheckbox(f, 336, -218, "CFG_HUD_SHOW", "hudEnabled", "CFG_HUD_SHOW_TT")
    CreateCheckbox(f, 336, -240, "CFG_HUD_LOCK", "hudLocked", "CFG_HUD_LOCK_TT")
    CreateCheckbox(f, 336, -262, "CFG_HUD_HIDE_EMPTY", "hudHideWhenEmpty", "CFG_HUD_HIDE_EMPTY_TT")

    CreateCycleButton(f, 340, -292, 124, "CFG_HUD_SCALE", "hudScale", { 0.85, 1.0, 1.15, 1.3 }, function(v)
        return format("%.0f%%", (tonumber(v) or 1.0) * 100)
    end)
    CreateCycleButton(f, 470, -292, 124, "CFG_HUD_ALPHA", "hudAlpha", { 0.6, 0.8, 0.92, 1.0 }, function(v)
        return format("%.0f%%", (tonumber(v) or 0.92) * 100)
    end)

    -- Bottom Action Row
    local resetHudBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    resetHudBtn:SetSize(165, 24)
    resetHudBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 18, 16)
    resetHudBtn.labelKey = "CFG_HUD_RESET_POS"
    resetHudBtn:SetText(Addon:L("CFG_HUD_RESET_POS"))
    resetHudBtn:SetScript("OnClick", function()
        if ShutTheClamUpDB and ShutTheClamUpDB.config then
            ShutTheClamUpDB.config.hudPoint = nil
            ConfigUI:UpdateHUD()
            Addon:Print(Addon:L("MSG_HUD_POS_RESET"))
        end
    end)
    self.actionButtons[#self.actionButtons + 1] = resetHudBtn

    local defaultsBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    defaultsBtn:SetSize(175, 24)
    defaultsBtn:SetPoint("LEFT", resetHudBtn, "RIGHT", 8, 0)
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
    self:Refresh()
    return f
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
