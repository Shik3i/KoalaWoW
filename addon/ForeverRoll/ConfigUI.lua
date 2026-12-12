local _, Addon = ...

local tinsert, ipairs, tostring = table.insert, ipairs, tostring
local format = string.format

local ConfigUI = {
    frame = nil,
    titleText = nil,
    activeTab = 1,
    tabs = {},
    tabKeys = { "TAB_BEHAVIOR", "TAB_APPEARANCE", "TAB_POSITION", "TAB_HISTORY", "TAB_ADVANCED", "TAB_LOOK" },
    panels = {},
    headers = {},
    controls = {},
    actionButtons = {},
    clearConfirmArmed = false,
    resetConfirmArmed = false,
    deleteConfirmArmed = false,
}
Addon.ConfigUI = ConfigUI

local BACKDROP_TPL = BackdropTemplateMixin and "BackdropTemplate" or nil

local function AttachTooltip(widget, labelKey, tooltipKey)
    if not tooltipKey then return end
    widget:SetScript("OnEnter", function(self)
        if GameTooltip and GameTooltip.SetOwner then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(Addon:L(labelKey), 0.20, 0.84, 0.56)
            GameTooltip:AddLine(Addon:L(tooltipKey), 0.9, 0.92, 0.96, true)
            GameTooltip:Show()
        end
    end)
    widget:SetScript("OnLeave", function()
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
end

function ConfigUI:Toggle()
    if not self.frame then self:Initialize() end
    if self.frame:IsShown() then
        self.frame:Hide()
    else
        self:Refresh()
        self.frame:Show()
    end
end

-- the active tab is highlighted and its label coloured
function ConfigUI:UpdateTabs()
    for i, key in ipairs(self.tabKeys) do
        local btn = self.tabs[i]
        if btn then
            local active = i == self.activeTab
            if active and btn.LockHighlight then btn:LockHighlight() elseif btn.UnlockHighlight then btn:UnlockHighlight() end
            btn.active = active
            local label = Addon:L(key)
            btn:SetText(active and ("|cff34d399" .. label .. "|r") or label)
        end
    end
end

-- two-click buttons fall back when the tab changes
function ConfigUI:DisarmAll()
    self.clearConfirmArmed, self.resetConfirmArmed, self.deleteConfirmArmed = false, false, false
    for _, ab in ipairs(self.actionButtons) do
        if ab.armKey then ab.btn:SetText(Addon:L(ab.labelKey)) end
    end
end

function ConfigUI:SelectTab(idx)
    self.activeTab = idx
    self:DisarmAll()
    for i, panel in ipairs(self.panels) do
        if i == idx then panel:Show() else panel:Hide() end
    end
    self:UpdateTabs()
    self:Refresh()
end

-- "contextModes.RAID" -> the table holding the value and the field name (a plain key resolves to the config itself)
function ConfigUI.ResolvePath(cfg, key)
    local a, b = key:match("^(.-)%.(.+)$")
    if a then
        if type(cfg[a]) ~= "table" then cfg[a] = {} end
        return cfg[a], b
    end
    return cfg, key
end

function ConfigUI:Refresh()
    if not self.frame then return end
    local cfg = Addon:GetConfig()
    -- SetValue fires OnValueChanged, which must not write the step-snapped value back into the config
    self.refreshing = true
    for _, ctrl in ipairs(self.controls) do
        if ctrl.kind == "CHECK" then
            ctrl.widget:SetChecked(cfg[ctrl.key] and true or false)
        elseif ctrl.kind == "CYCLE" then
            local holder, field = ConfigUI.ResolvePath(cfg, ctrl.key)
            local val = holder[field]
            local label = ctrl.formatter and ctrl.formatter(val) or tostring(val)
            ctrl.widget:SetText(Addon:L(ctrl.prefixKey) .. ": " .. label)
        elseif ctrl.kind == "PROFILE" then
            ctrl.widget:SetText(Addon:L("CFG_PROFILE") .. ": " .. Addon:GetProfileName())
            if ctrl.deleteBtn then
                ctrl.deleteDisabled = Addon:GetProfileName() == Addon.DEFAULT_PROFILE
                ConfigUI.SetEnabled(ctrl.deleteBtn, not ctrl.deleteDisabled)
            end
        elseif ctrl.kind == "SLIDER" then
            local val = cfg[ctrl.key] or ctrl.minVal
            ctrl.widget:SetValue(val)
            ctrl.valueText:SetText(ctrl.formatter and ctrl.formatter(val) or tostring(val))
        end
    end
    self.refreshing = false
    self:ApplyDependencies(cfg)
    self:RefreshPreview()
end

-- an option that only matters while another one is on is greyed out (a leading "!" means: while it is off)
function ConfigUI.SetEnabled(widget, on)
    if not widget then return end
    widget.frDisabled = not on
    if on then
        if widget.Enable then widget:Enable() end
    else
        if widget.Disable then widget:Disable() end
    end
    if widget.SetAlpha then widget:SetAlpha(on and 1 or 0.45) end
end

local function DepOn(cfg, dep)
    if not dep then return true end
    local inverse = dep:sub(1, 1) == "!"
    local v = cfg[inverse and dep:sub(2) or dep] and true or false
    if inverse then return not v end
    return v
end

function ConfigUI:ApplyDependencies(cfg)
    for _, ctrl in ipairs(self.controls) do
        if ctrl.dep then
            local on = DepOn(cfg, ctrl.dep)
            ctrl.disabled = not on
            ConfigUI.SetEnabled(ctrl.widget, on)
            if ctrl.label and ctrl.label.SetAlpha then ctrl.label:SetAlpha(on and 1 or 0.45) end
            if ctrl.title and ctrl.title.SetAlpha then ctrl.title:SetAlpha(on and 1 or 0.45) end
            if ctrl.valueText and ctrl.valueText.SetAlpha then ctrl.valueText:SetAlpha(on and 1 or 0.45) end
        end
    end
    for _, ab in ipairs(self.actionButtons) do
        if ab.dep then
            ab.disabled = not DepOn(cfg, ab.dep)
            ConfigUI.SetEnabled(ab.btn, not ab.disabled)
        end
    end
end

function ConfigUI:RefreshLocale()
    if not self.frame then return end
    self.titleText:SetText("|cff34d399" .. Addon:L("ADDON_TITLE") .. "|r - " .. Addon:L("ADDON_SUBTITLE"))
    self:UpdateTabs()
    for _, h in ipairs(self.headers) do
        h.fs:SetText("|cff34d399" .. Addon:L(h.key) .. "|r")
    end
    for _, ctrl in ipairs(self.controls) do
        if ctrl.kind == "CHECK" and ctrl.label then
            ctrl.label:SetText(Addon:L(ctrl.labelKey))
        elseif ctrl.kind == "SLIDER" and ctrl.title then
            ctrl.title:SetText(Addon:L(ctrl.labelKey))
        end
    end
    for _, ab in ipairs(self.actionButtons) do
        ab.btn:SetText(Addon:L(ab.labelKey))
    end
    self:Refresh()
end

-- a two-click button returns to its normal label after five seconds
local armTokens = {} -- one per button, so arming a second one does not keep the first one armed
function ConfigUI:DisarmLater(flag, btn, labelKey)
    armTokens[flag] = (armTokens[flag] or 0) + 1
    local token = armTokens[flag]
    if C_Timer and C_Timer.After then
        C_Timer.After(5.0, function()
            if token == armTokens[flag] and ConfigUI[flag] then
                ConfigUI[flag] = false
                btn:SetText(Addon:L(labelKey))
            end
        end)
    end
end

local function AddHeader(parent, x, y, key)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetText("|cff34d399" .. Addon:L(key) .. "|r")
    tinsert(ConfigUI.headers, { fs = fs, key = key })
    return fs
end

local function AddCheckbox(parent, x, y, labelKey, configKey, tooltipKey, onChanged)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    cb:SetPoint("TOPLEFT", x, y)

    local lbl = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    lbl:SetText(Addon:L(labelKey))

    cb:SetScript("OnClick", function(btn)
        local cfg = Addon:GetConfig()
        if btn.frDisabled then btn:SetChecked(cfg[configKey] and true or false) return end
        cfg[configKey] = btn:GetChecked() and true or false
        ConfigUI:ApplyDependencies(cfg)
        if onChanged then onChanged(cfg[configKey]) end
    end)

    AttachTooltip(cb, labelKey, tooltipKey or (labelKey .. "_TT"))

    tinsert(ConfigUI.controls, {
        kind = "CHECK",
        key = configKey,
        labelKey = labelKey,
        label = lbl,
        widget = cb,
    })
    return cb
end

local function AddCycleButton(parent, x, y, width, prefixKey, configKey, options, formatter, onChanged, tooltipKey)
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(width, 24)
    btn:SetPoint("TOPLEFT", x, y)

    local function Apply(value)
        local holder, field = ConfigUI.ResolvePath(Addon:GetConfig(), configKey)
        holder[field] = value
        ConfigUI:Refresh()
        if onChanged then onChanged(value) end
    end
    -- D7: three or more choices open a selection menu; two choices simply switch
    btn:SetScript("OnClick", function()
        if btn.frDisabled then return end
        local holder, field = ConfigUI.ResolvePath(Addon:GetConfig(), configKey)
        local cur = holder[field]
        local list = type(options) == "function" and options() or options
        if #list >= 3 and Addon.ChoiceMenu then
            local items = {}
            for _, v in ipairs(list) do
                items[#items + 1] = { label = formatter and formatter(v) or tostring(v), value = v, current = (v == cur) }
            end
            Addon.ChoiceMenu:Show(btn, items, function(item) Apply(item.value) end)
            return
        end
        local nextIdx = 1
        for i, v in ipairs(list) do
            if v == cur then
                nextIdx = (i % #list) + 1
                break
            end
        end
        Apply(list[nextIdx])
    end)

    AttachTooltip(btn, prefixKey, tooltipKey or (prefixKey .. "_TT"))

    tinsert(ConfigUI.controls, {
        kind = "CYCLE",
        key = configKey,
        prefixKey = prefixKey,
        formatter = formatter,
        widget = btn,
    })
    return btn
end

-- E1/D7: profiles. The button opens a menu of all profiles; "New" copies the current settings under a free name,
-- "Delete" removes the current profile (two clicks) and sends the characters that used it back to Default.
local function FreeProfileName()
    local taken = {}
    for _, n in ipairs(Addon:ListProfiles()) do taken[n] = true end
    local i = 1
    while taken[Addon:L("PROFILE_NEW_NAME", i)] do i = i + 1 end
    return Addon:L("PROFILE_NEW_NAME", i)
end

local AddActionButton
local function AddProfileControls(parent, x, y)
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(270, 24)
    btn:SetPoint("TOPLEFT", x, y)
    btn:SetScript("OnClick", function()
        local cur, items = Addon:GetProfileName(), {}
        for _, n in ipairs(Addon:ListProfiles()) do
            items[#items + 1] = { label = n, value = n, current = (n == cur) }
        end
        Addon.ChoiceMenu:Show(btn, items, function(item) Addon:SetProfile(item.value) end)
    end)
    AttachTooltip(btn, "CFG_PROFILE", "CFG_PROFILE_TT")

    local newBtn = AddActionButton(parent, x, y - 30, 130, "BTN_PROFILE_NEW", function()
        local name = FreeProfileName()
        if Addon:SetProfile(name, true) then Addon:Print(Addon:L("MSG_PROFILE_CREATED", name)) end
    end)
    local delBtn = AddActionButton(parent, x + 140, y - 30, 130, "BTN_PROFILE_DELETE", function(b)
        if Addon:GetProfileName() == Addon.DEFAULT_PROFILE then return end
        if not ConfigUI.deleteConfirmArmed then
            ConfigUI.deleteConfirmArmed = true
            b:SetText("|cfff87171" .. Addon:L("BTN_PROFILE_DELETE_CONFIRM") .. "|r")
            ConfigUI:DisarmLater("deleteConfirmArmed", b, "BTN_PROFILE_DELETE")
            return
        end
        ConfigUI.deleteConfirmArmed = false
        b:SetText(Addon:L("BTN_PROFILE_DELETE"))
        local name = Addon:GetProfileName()
        if Addon:DeleteProfile(name) then Addon:Print(Addon:L("MSG_PROFILE_DELETED", name)) end
    end)
    ConfigUI.actionButtons[#ConfigUI.actionButtons].armKey = "deleteConfirmArmed"
    tinsert(ConfigUI.controls, { kind = "PROFILE", widget = btn, deleteBtn = delBtn, newBtn = newBtn })
end

-- Cross-version custom Slider (works identically on 11503 and 16001)
local function AddSlider(parent, x, y, width, labelKey, configKey, minVal, maxVal, step, formatter, onChanged, tooltipKey)
    local title = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    title:SetPoint("TOPLEFT", x, y)
    title:SetText(Addon:L(labelKey))

    local valTxt = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    valTxt:SetPoint("TOPLEFT", x + width - 52, y)
    valTxt:SetWidth(52)
    valTxt:SetJustifyH("RIGHT")

    local sl = CreateFrame("Slider", nil, parent, BACKDROP_TPL)
    sl:SetSize(width, 14)
    sl:SetPoint("TOPLEFT", x, y - 16)
    sl:SetOrientation("HORIZONTAL")
    sl:SetMinMaxValues(minVal, maxVal)
    sl:SetValueStep(step)
    if sl.SetObeyStepOnDrag then
        sl:SetObeyStepOnDrag(true)
    end
    if sl.SetBackdrop then
        sl:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            tile = false, edgeSize = 1,
        })
        sl:SetBackdropColor(0.08, 0.11, 0.17, 0.95)
        sl:SetBackdropBorderColor(0.24, 0.34, 0.48, 0.85)
    end

    local thumb = sl:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(12, 18)
    thumb:SetColorTexture(0.20, 0.84, 0.56, 0.95)
    sl:SetThumbTexture(thumb)

    sl:SetScript("OnValueChanged", function(_, value)
        if ConfigUI.refreshing then
            return
        end
        local rounded = math.floor((value / step) + 0.5) * step
        local cfg = Addon:GetConfig()
        cfg[configKey] = rounded
        valTxt:SetText(formatter and formatter(rounded) or tostring(rounded))
        if onChanged then onChanged(rounded) end
    end)

    AttachTooltip(sl, labelKey, tooltipKey or (labelKey .. "_TT"))

    tinsert(ConfigUI.controls, {
        kind = "SLIDER",
        key = configKey,
        labelKey = labelKey,
        title = title,
        minVal = minVal,
        formatter = formatter,
        widget = sl,
        valueText = valTxt,
    })
    return sl
end

AddActionButton = function(parent, x, y, width, labelKey, onClick)
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(width, 24)
    btn:SetPoint("TOPLEFT", x, y)
    btn:SetText(Addon:L(labelKey))
    btn:SetScript("OnClick", function(b)
        if b.frDisabled then return end
        onClick(b)
    end)
    tinsert(ConfigUI.actionButtons, { btn = btn, labelKey = labelKey })
    return btn
end

-- D7: a preview of the card in the current look. Plain frames inside the options panel: no roll, no history entry,
-- no counter, nothing on the roll stage, and it can never lie over a real roll.
function ConfigUI:BuildPreview(parent)
    local pv = CreateFrame("Frame", nil, parent, BACKDROP_TPL)
    pv:SetSize(240, 58)
    pv:SetPoint("TOPLEFT", 260, -196)
    if pv.SetBackdrop then
        pv:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", tile = false, edgeSize = 1 })
    end
    pv.icon = pv:CreateTexture(nil, "ARTWORK")
    pv.icon:SetSize(32, 32)
    pv.icon:SetPoint("LEFT", 8, 0)
    pv.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    pv.title = pv:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pv.title:SetPoint("TOPLEFT", pv.icon, "TOPRIGHT", 8, 2)
    pv.title:SetPoint("RIGHT", -8, 0)
    pv.title:SetJustifyH("LEFT")
    pv.title:SetWordWrap(false)
    pv.line = pv:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pv.line:SetPoint("TOPLEFT", pv.title, "BOTTOMLEFT", 0, -4)
    pv.line:SetPoint("RIGHT", -8, 0)
    pv.line:SetJustifyH("LEFT")
    pv.line:SetWordWrap(false)
    self.preview = pv
end

function ConfigUI:RefreshPreview()
    local pv = self.preview
    if not pv then return end
    local cfg = Addon:GetConfig()
    local theme = Addon:GetTheme()
    if pv.SetBackdropColor then
        pv:SetBackdropColor(theme.winBg[1], theme.winBg[2], theme.winBg[3], cfg.alpha or 0.95)
        pv:SetBackdropBorderColor(theme.winBorder[1], theme.winBorder[2], theme.winBorder[3], 0.95)
    end
    pv.title:SetText(Addon:L("CFG_PREVIEW_ITEM"))
    pv.title:SetTextColor(0.64, 0.21, 0.93, 1)
    pv.line:SetText("|cff" .. (theme.inkHex or theme.accentHex) .. Addon:L("CFG_PREVIEW_WIN", 87) .. "|r")
    if Addon.ApplyFont then
        Addon:ApplyFont(pv.title)
        Addon:ApplyFont(pv.line)
    end
end

function ConfigUI:Initialize()
    if self.frame then return end

    local f = CreateFrame("Frame", "ForeverRollConfigFrame", UIParent, BACKDROP_TPL)
    f:SetSize(640, 480)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetScript("OnHide", function()
        ConfigUI:DisarmAll()
        if Addon.ChoiceMenu then Addon.ChoiceMenu.Close() end
    end)
    f:Hide()

    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropColor(0.05, 0.07, 0.11, 0.96)
        f:SetBackdropBorderColor(0.24, 0.34, 0.48, 0.95)
    end

    if UISpecialFrames then
        tinsert(UISpecialFrames, "ForeverRollConfigFrame")
    end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -14)
    title:SetText("|cff34d399" .. Addon:L("ADDON_TITLE") .. "|r - " .. Addon:L("ADDON_SUBTITLE"))
    self.titleText = title

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)

    for i, key in ipairs(self.tabKeys) do
        local tabBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        tabBtn:SetSize(100, 24)
        tabBtn:SetPoint("TOPLEFT", 16 + (i - 1) * 102, -44)
        tabBtn:SetText(Addon:L(key))
        tabBtn:SetScript("OnClick", function() self:SelectTab(i) end)
        self.tabs[i] = tabBtn

        local panel = CreateFrame("Frame", nil, f)
        panel:SetPoint("TOPLEFT", 16, -78)
        panel:SetSize(608, 386)
        panel:Hide()
        self.panels[i] = panel
    end

    local applyStage = function()
        if Addon.RollStageUI then Addon.RollStageUI:ApplyLayout() end
    end
    -- 6b: skin, animations and border: what is running ends, the dice and cards take the new look at once
    local applyLook = function()
        if Addon.RollStageUI then Addon.RollStageUI:ApplyLook() end
    end
    local refreshParty = function()
        if Addon.PartyTracker then Addon.PartyTracker:RefreshAll() end
    end

    -- TAB 1: Behavior
    local p1 = self.panels[1]
    AddHeader(p1, 0, 0, "SEC_GENERAL")
    AddCheckbox(p1, 0, -22, "CFG_ENABLED", "enabled", "CFG_ENABLED_TT", function()
        Addon:ApplyBlizzardRollFrameVisibility()
    end)
    AddCheckbox(p1, 0, -46, "CFG_REPLACE_BLIZZ", "replaceBlizzardRollFrames", "CFG_REPLACE_BLIZZ_TT", function()
        Addon:ApplyBlizzardRollFrameVisibility()
        applyStage()
    end)
    AddCheckbox(p1, 0, -70, "CFG_AUTOCONFIRM_BOP", "autoConfirmBoP", "CFG_AUTOCONFIRM_BOP_TT")
    AddCheckbox(p1, 0, -94, "CFG_HIDE_COMBAT", "hideInCombat", "CFG_HIDE_COMBAT_TT", function()
        if Addon.RollStageUI then Addon.RollStageUI:UpdateCombatVisibility() end
    end)

    AddHeader(p1, 0, -128, "SEC_TRACKING")
    AddCheckbox(p1, 0, -150, "CFG_SHOW_ITEM_ROLLS", "showItemRolls", nil, function()
        Addon:ApplyBlizzardRollFrameVisibility()
    end)
    AddCheckbox(p1, 0, -174, "CFG_SHOW_CUSTOM_ROLLS", "showCustomRolls")
    AddCheckbox(p1, 0, -198, "CFG_SHOW_DEATHROLLS", "showDeathrolls")
    AddCheckbox(p1, 0, -222, "CFG_TRACK_DIRECT_LOOT", "trackDirectLoot")
    AddCheckbox(p1, 0, -246, "CFG_LOG_OPEN_WORLD", "logOpenWorld", "CFG_LOG_OPEN_WORLD_TT")
    AddCheckbox(p1, 270, -166, "CFG_SHOW_RIVAL_LINE", "showRivalLine")
    AddCheckbox(p1, 270, -214, "CFG_MASTERLOOT", "masterLootHelp", "CFG_MASTERLOOT_TT") -- C11
    AddCheckbox(p1, 270, -190, "CFG_SHOW_ACH", "showAchievements", "CFG_SHOW_ACH_TT", function()
        if Addon.Achievements then Addon.Achievements:OnOptionChanged() end
    end)
    AddCheckbox(p1, 270, -142, "CFG_YIELD_FLAREUI", "yieldRollsToFlareUI", "CFG_YIELD_FLAREUI_TT", function()
        Addon:GetConfig().flareUIAsked = true
        Addon:ApplyBlizzardRollFrameVisibility()
        if Addon.RollStageUI and Addon.RollStageUI.RefreshCards then Addon.RollStageUI:RefreshCards() end
        -- whoever hands the rolls to FlareUI here must find the way back as well
        if Addon:GetConfig().yieldRollsToFlareUI then Addon:Print(Addon:L("FLARE_BACK_HINT")) end
    end)

    AddCycleButton(p1, 0, -274, 380, "CFG_MIN_QUALITY", "minDirectLootQuality", { 0, 1, 2, 3, 4 }, function(v)
        return Addon:L("QUALITY_" .. tostring(v))
    end)

    AddSlider(p1, 0, -312, 240, "CFG_AUTOHIDE_SEC", "autoHideSeconds", 0, 60, 2, function(v)
        return v == 0 and Addon:L("CFG_VALUE_OFF") or (tostring(v) .. "s")
    end)
    AddSlider(p1, 260, -312, 240, "CFG_DEATHROLL_TIMEOUT", "deathrollTimeoutSec", 30, 300, 15, function(v)
        return tostring(v) .. "s"
    end)

    -- Sounds on right column of Tab 1
    AddHeader(p1, 270, 0, "SEC_SOUNDS")
    AddCheckbox(p1, 270, -22, "CFG_SOUND_ENABLED", "soundEnabled")
    AddCheckbox(p1, 270, -46, "CFG_SOUND_WIN", "soundOnWin")
    AddCheckbox(p1, 270, -70, "CFG_SOUND_CRIT100", "soundOnCrit100")
    AddCheckbox(p1, 270, -94, "CFG_SOUND_FAIL1", "soundOnFail1")
    AddCheckbox(p1, 270, -118, "CFG_SOUND_OWN_ONLY", "soundOwnOnly", "CFG_SOUND_OWN_ONLY_TT")

    -- TAB 2: Appearance
    local p2 = self.panels[2]
    AddHeader(p2, 0, 0, "SEC_STYLE")
    AddCycleButton(p2, 0, -24, 245, "CFG_THEME", "theme", { "MIDNIGHT", "CLASSIC_GOLD", "ARCANE", "EMERALD", "LIGHT", "MINIMAL", "CLASS", "CUSTOM" }, function(v)
        return Addon:L("THEME_" .. tostring(v))
    end, applyStage)
    AddCycleButton(p2, 260, -24, 245, "CFG_GROW_DIR", "growDirection", { "DOWN", "UP" }, function(v)
        return Addon:L("GROW_" .. tostring(v))
    end, applyStage)

    AddSlider(p2, 0, -64, 240, "CFG_SCALE", "scale", 0.70, 1.50, 0.05, function(v) return format("%.2fx", v) end, applyStage)
    AddSlider(p2, 260, -64, 240, "CFG_ALPHA", "alpha", 0.40, 1.00, 0.05, function(v) return format("%d%%", math.floor(v * 100 + 0.5)) end, applyStage)
    AddSlider(p2, 0, -112, 240, "CFG_CARD_WIDTH", "cardWidth", 280, 480, 10, function(v) return tostring(v) .. "px" end, applyStage)
    AddSlider(p2, 260, -112, 240, "CFG_MAX_CARDS", "maxVisibleCards", 1, 8, 1, function(v) return tostring(v) end, applyStage)

    AddCheckbox(p2, 0, -158, "CFG_COMPACT", "compactMode", nil, applyStage)

    AddHeader(p2, 0, -196, "SEC_ANIM")
    AddSlider(p2, 0, -220, 240, "CFG_ANIM_DUR", "animDuration", 0.20, 2.50, 0.05, function(v) return format("%.2fs", v) end)
    AddCheckbox(p2, 0, -264, "CFG_DIE_SPIN", "showDieSpin")
    AddCheckbox(p2, 0, -288, "CFG_GLOW", "showGlowEffects")
    AddCheckbox(p2, 260, -264, "CFG_CLASS_COLORS", "showClassColors", nil, applyStage)
    AddCheckbox(p2, 260, -288, "CFG_PARTICIPANTS", "showParticipantList", nil, applyStage)
    AddCycleButton(p2, 0, -322, 245, "CFG_BORDER", "cardBorder", Addon.Look.BORDERS, function(v)
        return Addon:L("BORDER_" .. Addon.Look.Norm(Addon.Look.BORDERS, v, "TOOLTIP"))
    end, applyLook)

    -- TAB 3: Position & Tests
    local p3 = self.panels[3]
    AddHeader(p3, 0, 0, "SEC_POS")
    AddCheckbox(p3, 0, -22, "CFG_STAGE_LOCKED", "stageLocked", nil, applyStage)
    AddActionButton(p3, 300, -22, 220, "BTN_MOVE_STAGE", function() if Addon.RollStageUI then Addon.RollStageUI:SetMoveMode(true) end end)
    AddCheckbox(p3, 0, -46, "CFG_MINIMAP_BTN", "minimapButtonEnabled", nil, function()
        if Addon.RollStageUI then Addon.RollStageUI:UpdateMinimapButton() end
    end)

    AddActionButton(p3, 0, -82, 90, "BTN_NUDGE_LEFT", function() if Addon.RollStageUI then Addon.RollStageUI:NudgePosition(-10, 0) end end)
    AddActionButton(p3, 96, -82, 90, "BTN_NUDGE_RIGHT", function() if Addon.RollStageUI then Addon.RollStageUI:NudgePosition(10, 0) end end)
    AddActionButton(p3, 192, -82, 90, "BTN_NUDGE_UP", function() if Addon.RollStageUI then Addon.RollStageUI:NudgePosition(0, 10) end end)
    AddActionButton(p3, 288, -82, 90, "BTN_NUDGE_DOWN", function() if Addon.RollStageUI then Addon.RollStageUI:NudgePosition(0, -10) end end)
    AddActionButton(p3, 384, -82, 220, "BTN_RESET_POS", function()
        Addon:GetConfig().stagePoint = nil
        applyStage()
        Addon:Print(Addon:L("STAGE_POS_RESET"))
    end)

    AddHeader(p3, 0, -132, "SEC_TESTS")
    AddActionButton(p3, 0, -158, 165, "BTN_TEST_ITEM", function() if Addon.RollEngine then Addon.RollEngine:SimulateItemRoll() end end)
    AddActionButton(p3, 175, -158, 165, "BTN_TEST_CUSTOM", function() if Addon.RollEngine then Addon.RollEngine:SimulateCustomRoll() end end)
    AddActionButton(p3, 350, -158, 165, "BTN_TEST_DEATHROLL", function() if Addon.RollEngine then Addon.RollEngine:SimulateDeathroll() end end)
    AddActionButton(p3, 0, -194, 200, "BTN_OPEN_HISTORY", function() if Addon.HistoryUI then Addon.HistoryUI:Toggle() end end)

    AddHeader(p3, 0, -234, "SEC_PARTY_COUNTERS")
    AddCheckbox(p3, 0, -256, "CFG_SHOW_PARTY_COUNTERS", "showPartyCounters", nil, refreshParty)
    AddCheckbox(p3, 270, -256, "CFG_SHOW_OWN_BALANCE", "showOwnBalance", "CFG_SHOW_OWN_BALANCE_TT", refreshParty)
    AddCycleButton(p3, 0, -286, 200, "CFG_PARTY_SIDE", "partyCounterSide", { "RIGHT", "LEFT" }, function(v)
        return Addon:L("SIDE_" .. tostring(v))
    end, refreshParty)
    AddActionButton(p3, 212, -286, 230, "BTN_RESET_PARTY", function()
        if Addon.PartyTracker then Addon.PartyTracker:ResetSession(true) end
    end)
    AddSlider(p3, 0, -322, 240, "CFG_PARTY_OFFSET_X", "partyCounterOffsetX", -120, 120, 2, function(v) return tostring(v) .. "px" end, refreshParty)
    AddSlider(p3, 260, -322, 240, "CFG_PARTY_OFFSET_Y", "partyCounterOffsetY", -60, 60, 2, function(v) return tostring(v) .. "px" end, refreshParty)
    AddCheckbox(p3, 0, -354, "CFG_RAID_TOOLTIP", "raidTooltip", "CFG_RAID_TOOLTIP_TT")
    AddCheckbox(p3, 270, -354, "CFG_PARTY_TOOLTIP", "partyTooltip", "CFG_PARTY_TOOLTIP_TT")

    -- TAB 4: History & Profile
    local p4 = self.panels[4]
    AddHeader(p4, 0, 0, "SEC_LOCALE")
    AddCycleButton(p4, 0, -24, 245, "CFG_LOCALE", "locale", { "AUTO", "deDE", "enUS" }, function(v)
        if v == "deDE" then return Addon:L("LOCALE_DE")
        elseif v == "enUS" then return Addon:L("LOCALE_EN")
        end
        return Addon:L("LOCALE_AUTO")
    end, function()
        ConfigUI:RefreshLocale()
        if Addon.HistoryUI and Addon.HistoryUI.RefreshLocale then Addon.HistoryUI:RefreshLocale() end
        if Addon.RollStageUI and Addon.RollStageUI.RefreshLocale then Addon.RollStageUI:RefreshLocale() end
        if Addon.PartyTracker and Addon.PartyTracker.RefreshLocale then Addon.PartyTracker:RefreshLocale() end
        if Addon.SoftResUI and Addon.SoftResUI.RefreshLocale then Addon.SoftResUI:RefreshLocale() end
        if Addon.TournamentUI and Addon.TournamentUI.RefreshLocale then Addon.TournamentUI:RefreshLocale() end
        if Addon.AchievementsUI and Addon.AchievementsUI.RefreshLocale then Addon.AchievementsUI:RefreshLocale() end
    end)

    AddSlider(p4, 0, -68, 240, "CFG_MAX_RUNS", "maxRuns", 25, 500, 25, function(v) return tostring(v) end)
    AddSlider(p4, 260, -68, 240, "CFG_MAX_CUSTOM", "maxCustomRolls", 50, 1000, 50, function(v) return tostring(v) end)

    AddSlider(p4, 0, -210, 240, "CFG_RETAIN_DAYS", "retainDays", 0, 365, 15, function(v)
        return v == 0 and Addon:L("CFG_VALUE_OFF") or Addon:L("CFG_DAYS", v)
    end)
    AddCheckbox(p4, 260, -216, "CFG_KEEP_EPIC", "keepEpicWins", "CFG_KEEP_EPIC_TT")

    AddActionButton(p4, 0, -130, 195, "BTN_PRUNE_NOW", function()
        if Addon.History then Addon.History:PruneHistory() end
        Addon:Print(Addon:L("MSG_HISTORY_PRUNED"))
    end)

    local clearBtn = AddActionButton(p4, 205, -130, 195, "BTN_CLEAR_HISTORY", function(btn)
        if not ConfigUI.clearConfirmArmed then
            ConfigUI.clearConfirmArmed = true
            btn:SetText("|cfff87171" .. Addon:L("BTN_CLEAR_CONFIRM") .. "|r")
            ConfigUI:DisarmLater("clearConfirmArmed", btn, "BTN_CLEAR_HISTORY")
            return
        end
        ConfigUI.clearConfirmArmed = false
        btn:SetText(Addon:L("BTN_CLEAR_HISTORY"))
        if Addon.History then Addon.History:ClearHistory() end
        Addon:Print(Addon:L("MSG_HISTORY_CLEARED"))
    end)
    ConfigUI.clearBtn = clearBtn
    ConfigUI.actionButtons[#ConfigUI.actionButtons].armKey = "clearConfirmArmed"

    -- D7: resetting all settings takes two clicks, like clearing the history
    local resetBtn = AddActionButton(p4, 0, -166, 220, "BTN_RESET_DEFAULTS", function(btn)
        if not ConfigUI.resetConfirmArmed then
            ConfigUI.resetConfirmArmed = true
            btn:SetText("|cfff87171" .. Addon:L("BTN_RESET_CONFIRM") .. "|r")
            ConfigUI:DisarmLater("resetConfirmArmed", btn, "BTN_RESET_DEFAULTS")
            return
        end
        ConfigUI.resetConfirmArmed = false
        btn:SetText(Addon:L("BTN_RESET_DEFAULTS"))
        Addon:ResetConfigToDefaults()
    end)
    ConfigUI.resetBtn = resetBtn
    ConfigUI.actionButtons[#ConfigUI.actionButtons].armKey = "resetConfirmArmed"

    -- hints and lists (C14, C15, F3, C3, C4, F11, C19): the new options of this part
    local redrawCards = function()
        if Addon.RollStageUI then Addon.RollStageUI:RefreshLocale() end
    end
    AddHeader(p4, 0, -258, "SEC_HINTS")
    AddCheckbox(p4, 0, -280, "CFG_WISHLIST", "wishlistEnabled", "CFG_WISHLIST_TT")
    AddCheckbox(p4, 0, -304, "CFG_UPGRADE_HINT", "showUpgradeHint", "CFG_UPGRADE_HINT_TT")
    AddCheckbox(p4, 0, -328, "CFG_PASS_HINTS", "passHints", "CFG_PASS_HINTS_TT")
    AddCheckbox(p4, 0, -352, "CFG_CLASS_HINTS", "classHints", "CFG_CLASS_HINTS_TT", redrawCards)
    AddCheckbox(p4, 300, -280, "CFG_SHOW_RECAP", "showRecap", "CFG_SHOW_RECAP_TT")
    AddCheckbox(p4, 300, -304, "CFG_PLAYER_TOOLTIPS", "playerTooltips", "CFG_PLAYER_TOOLTIPS_TT", redrawCards)
    AddCheckbox(p4, 300, -328, "CFG_JOIN_HINT", "groupJoinHint", "CFG_JOIN_HINT_TT")
    AddCheckbox(p4, 300, -352, "CFG_SR_SHOW", "softResShow", "CFG_SR_SHOW_TT", redrawCards)
    AddActionButton(p4, 240, -166, 230, "BTN_SR_OPEN", function()
        if Addon.SoftResUI then Addon.SoftResUI:Show("IMPORT") end
    end)

    -- TAB 5: Advanced (motion, buttons, badges, times, tones)
    local p5 = self.panels[5]
    AddHeader(p5, 0, 0, "SEC_MOTION")
    AddCheckbox(p5, 0, -22, "CFG_REDUCED_MOTION", "reducedMotion", "CFG_REDUCED_MOTION_TT", function()
        if Addon.RollStageUI then Addon.RollStageUI:ApplyMotionSetting() end
    end)
    AddCycleButton(p5, 0, -50, 270, "CFG_DE_BUTTON", "showDisenchantButton", { "AUTO", "ALWAYS", "NEVER" }, function(v)
        return Addon:L("DEBTN_" .. tostring(v))
    end, applyStage)
    AddCycleButton(p5, 0, -82, 270, "CFG_BADGE_STYLE", "badgeStyle", { "WINS_ROLLS", "WINS", "PERCENT" }, function(v)
        return Addon:L("BADGE_" .. tostring(v))
    end, refreshParty)
    AddCheckbox(p5, 0, -114, "CFG_SHOW_PASS_ALL", "showPassAllButton", "CFG_SHOW_PASS_ALL_TT", function()
        if Addon.RollStageUI then Addon.RollStageUI:UpdatePassAllButton() end
    end)

    AddHeader(p5, 0, -150, "SEC_TIMES")
    AddSlider(p5, 0, -174, 270, "CFG_AUTOHIDE_LOST", "autoHideLost", 0, 60, 1, function(v)
        return v == 0 and Addon:L("CFG_VALUE_OFF") or (tostring(v) .. "s")
    end)
    AddSlider(p5, 300, -174, 270, "CFG_AUTOHIDE_PASSED", "autoHideAllPassed", 0, 60, 1, function(v)
        return v == 0 and Addon:L("CFG_VALUE_OFF") or (tostring(v) .. "s")
    end)
    AddSlider(p5, 0, -222, 270, "CFG_DEATHROLL_MIN", "deathrollMinMax", 20, 1000, 10, function(v) return tostring(v) end)
    AddSlider(p5, 300, -222, 270, "CFG_CUSTOM_WINDOW", "customRollWindow", 5, 60, 5, function(v) return tostring(v) .. "s" end)

    AddHeader(p5, 0, -270, "SEC_PROFILE")
    AddProfileControls(p5, 0, -294)

    AddHeader(p5, 300, 0, "SEC_TONES")
    AddCheckbox(p5, 300, -22, "CFG_SOUND_NEWROLL", "soundNewRoll", "CFG_SOUND_NEWROLL_TT")
    AddCheckbox(p5, 300, -46, "CFG_SOUND_WARN", "soundWarn", "CFG_SOUND_WARN_TT")
    AddCycleButton(p5, 300, -74, 270, "CFG_SOUND_CHANNEL", "soundChannel", { "SFX", "Master" }, function(v)
        return Addon:L("CHANNEL_" .. tostring(v))
    end)
    AddCheckbox(p5, 300, -114, "CFG_FLASH_TASKBAR", "flashTaskbar", "CFG_FLASH_TASKBAR_TT")
    AddCheckbox(p5, 300, -138, "CFG_SHOW_PRICE", "showItemPrice", "CFG_SHOW_PRICE_TT", function()
        if Addon.PriceSource then Addon.PriceSource:Invalidate() end
        if Addon.RollStageUI then Addon.RollStageUI:RefreshLocale() end
    end)

    -- TAB 6: Look (font, colors, tones per event)
    local p6 = self.panels[6]
    AddHeader(p6, 0, 0, "SEC_FONT")
    AddSlider(p6, 0, -26, 270, "CFG_FONT_SCALE", "fontScale", 80, 140, 10, function(v) return tostring(v) .. "%" end, function()
        if Addon.RollStageUI then Addon.RollStageUI:RefreshLocale() end
    end)
    AddCycleButton(p6, 0, -74, 270, "CFG_FONT_FACE", "fontFace", function() return Addon:ListFontFaces() end, function(v)
        return v == "DEFAULT" and Addon:L("FONT_DEFAULT") or tostring(v)
    end, function()
        if Addon.RollStageUI then Addon.RollStageUI:RefreshLocale() end
    end)
    AddActionButton(p6, 0, -144, 270, "BTN_PICK_ACCENT", function()
        if not Addon:PickAccent() then Addon:Print(Addon:L("MSG_NO_PICKER")) end
    end)
    AddCheckbox(p6, 0, -112, "CFG_COLORBLIND", "colorblind", "CFG_COLORBLIND_TT", function() Addon:ApplyColorMode() end)
    AddActionButton(p6, 0, -336, 300, "BTN_LOOK_PREVIEW", function()
        if Addon.RollStageUI then Addon.RollStageUI:ShowLookPreview() end
    end)
    AddCycleButton(p6, 300, -240, 300, "CFG_DICE_SKIN", "diceSkin", Addon.Look.DICE_SKINS, function(v)
        return Addon:L("DICESKIN_" .. Addon.Look.Norm(Addon.Look.DICE_SKINS, v, "CLASSIC"))
    end, applyLook)
    AddCycleButton(p6, 300, -268, 300, "CFG_ROLL_ANIM", "rollAnimation", Addon.Look.ROLL_ANIMS, function(v)
        return Addon:L("ROLLANIM_" .. Addon.Look.Norm(Addon.Look.ROLL_ANIMS, v, "SPIN"))
    end, applyLook)
    AddCycleButton(p6, 300, -296, 300, "CFG_WIN_ANIM", "winAnimation", Addon.Look.WIN_ANIMS, function(v)
        return Addon:L("WINANIM_" .. Addon.Look.Norm(Addon.Look.WIN_ANIMS, v, "GLOW"))
    end, applyLook)
    AddCheckbox(p6, 300, -324, "CFG_WIN_OTHERS", "winEffectOthers", "CFG_WIN_OTHERS_TT")

    AddHeader(p6, 0, -190, "SEC_CONTEXT")
    for i, ctx in ipairs({ "WORLD", "DUNGEON", "RAID" }) do
        AddCycleButton(p6, 0, -212 - (i - 1) * 28, 270, "CTX_" .. ctx, "contextModes." .. ctx, { "FULL", "COMPACT", "BLIZZARD", "OFF" }, function(v)
            return Addon:L("CTX_MODE_" .. tostring(v))
        end, function() Addon:ApplyBlizzardRollFrameVisibility() end, "CFG_CONTEXT_TT")
    end
    AddCycleButton(p6, 0, -296, 300, "CFG_CARD_QUALITY", "minCardQuality", { 0, 1, 2, 3, 4 }, function(v)
        return Addon:L("QUALITY_" .. tostring(v))
    end)

    AddHeader(p6, 300, 0, "SEC_SOUND_CHOICE")
    for i, kind in ipairs({ "NEWROLL", "WARN", "ROLL", "WIN", "CRIT100", "FAIL1", "WISH" }) do
        local y = -26 - (i - 1) * 30
        AddCycleButton(p6, 300, y, 224, "SND_" .. kind, "soundChoices." .. kind, Addon.SOUND_CHOICES, function(v)
            return Addon:L("SNDCHOICE_" .. tostring(v))
        end, function() Addon:TestSound(kind) end, "CFG_SOUND_CHOICE_TT")
        AddActionButton(p6, 528, y, 72, "BTN_TEST_SOUND", function() Addon:TestSound(kind) end)
        ConfigUI.actionButtons[#ConfigUI.actionButtons].dep = "soundEnabled"
    end

    -- options that only matter while another one is on
    local DEPS = {
        soundOnWin = "soundEnabled", soundOnCrit100 = "soundEnabled", soundOnFail1 = "soundEnabled", soundOwnOnly = "soundEnabled",
        soundNewRoll = "soundEnabled", soundWarn = "soundEnabled", soundChannel = "soundEnabled",
        partyCounterSide = "showPartyCounters",
        partyCounterOffsetX = "showPartyCounters", partyCounterOffsetY = "showPartyCounters",
        deathrollTimeoutSec = "showDeathrolls", deathrollMinMax = "showDeathrolls", customRollWindow = "showCustomRolls",
        animDuration = "!reducedMotion", showDieSpin = "!reducedMotion",
        rollAnimation = "!reducedMotion", winAnimation = "!reducedMotion",
    }
    for _, ctrl in ipairs(self.controls) do
        ctrl.dep = DEPS[ctrl.key]
        if type(ctrl.key) == "string" and ctrl.key:find("^soundChoices%.") then ctrl.dep = "soundEnabled" end
    end

    self:BuildPreview(self.panels[2])
    self.frame = f
    self:SelectTab(1)
end
