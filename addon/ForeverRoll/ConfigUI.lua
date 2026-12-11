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

function ConfigUI:SelectTab(idx)
    self.activeTab = idx
    for i, panel in ipairs(self.panels) do
        if i == idx then panel:Show() else panel:Hide() end
    end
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
        elseif ctrl.kind == "SLIDER" then
            local val = cfg[ctrl.key] or ctrl.minVal
            ctrl.widget:SetValue(val)
            ctrl.valueText:SetText(ctrl.formatter and ctrl.formatter(val) or tostring(val))
        end
    end
    self.refreshing = false
end

function ConfigUI:RefreshLocale()
    if not self.frame then return end
    self.titleText:SetText("|cff34d399" .. Addon:L("ADDON_TITLE") .. "|r - " .. Addon:L("ADDON_SUBTITLE"))
    for i, key in ipairs(self.tabKeys) do
        if self.tabs[i] then
            self.tabs[i]:SetText(Addon:L(key))
        end
    end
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
        cfg[configKey] = btn:GetChecked() and true or false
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

    btn:SetScript("OnClick", function()
        local cfg = Addon:GetConfig()
        local holder, field = ConfigUI.ResolvePath(cfg, configKey)
        local cur = holder[field]
        local options = type(options) == "function" and options() or options
        local nextIdx = 1
        for i, v in ipairs(options) do
            if v == cur then
                nextIdx = (i % #options) + 1
                break
            end
        end
        holder[field] = options[nextIdx]
        ConfigUI:Refresh()
        if onChanged then onChanged(holder[field]) end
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

-- E1: profile switch (cycles through the profiles of this account; "new" copies the current settings)
local function AddProfileControls(parent, x, y)
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(270, 24)
    btn:SetPoint("TOPLEFT", x, y)
    btn:SetScript("OnClick", function()
        local list = Addon:ListProfiles()
        local cur, nextName = Addon:GetProfileName(), list[1]
        for i, n in ipairs(list) do
            if n == cur then nextName = list[(i % #list) + 1] break end
        end
        Addon:SetProfile(nextName)
    end)
    AttachTooltip(btn, "CFG_PROFILE", "CFG_PROFILE_TT")
    tinsert(ConfigUI.controls, { kind = "PROFILE", widget = btn })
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

local function AddActionButton(parent, x, y, width, labelKey, onClick)
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(width, 24)
    btn:SetPoint("TOPLEFT", x, y)
    btn:SetText(Addon:L(labelKey))
    btn:SetScript("OnClick", onClick)
    tinsert(ConfigUI.actionButtons, { btn = btn, labelKey = labelKey })
    return btn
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
    AddCheckbox(p1, 270, -142, "CFG_YIELD_FLAREUI", "yieldRollsToFlareUI", "CFG_YIELD_FLAREUI_TT", function()
        Addon:GetConfig().flareUIAsked = true
        Addon:ApplyBlizzardRollFrameVisibility()
    end)

    AddCycleButton(p1, 0, -252, 245, "CFG_MIN_QUALITY", "minDirectLootQuality", { 0, 1, 2, 3, 4 }, function(v)
        return Addon:L("QUALITY_" .. tostring(v))
    end)

    AddSlider(p1, 0, -290, 240, "CFG_AUTOHIDE_SEC", "autoHideSeconds", 0, 60, 2, function(v)
        return v == 0 and Addon:L("CFG_VALUE_OFF") or (tostring(v) .. "s")
    end)
    AddSlider(p1, 260, -290, 240, "CFG_DEATHROLL_TIMEOUT", "deathrollTimeoutSec", 30, 300, 15, function(v)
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
    AddCycleButton(p2, 0, -24, 245, "CFG_THEME", "theme", { "MIDNIGHT", "CLASSIC_GOLD", "ARCANE", "EMERALD" }, function(v)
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

    -- TAB 3: Position & Tests
    local p3 = self.panels[3]
    AddHeader(p3, 0, 0, "SEC_POS")
    AddCheckbox(p3, 0, -22, "CFG_STAGE_LOCKED", "stageLocked", nil, applyStage)
    AddCheckbox(p3, 0, -46, "CFG_MINIMAP_BTN", "minimapButtonEnabled", nil, function()
        if Addon.RollStageUI then Addon.RollStageUI:UpdateMinimapButton() end
    end)

    AddActionButton(p3, 0, -82, 90, "BTN_NUDGE_LEFT", function() if Addon.RollStageUI then Addon.RollStageUI:NudgePosition(-10, 0) end end)
    AddActionButton(p3, 96, -82, 90, "BTN_NUDGE_RIGHT", function() if Addon.RollStageUI then Addon.RollStageUI:NudgePosition(10, 0) end end)
    AddActionButton(p3, 192, -82, 90, "BTN_NUDGE_UP", function() if Addon.RollStageUI then Addon.RollStageUI:NudgePosition(0, 10) end end)
    AddActionButton(p3, 288, -82, 90, "BTN_NUDGE_DOWN", function() if Addon.RollStageUI then Addon.RollStageUI:NudgePosition(0, -10) end end)
    AddActionButton(p3, 384, -82, 130, "BTN_RESET_POS", function()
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
    AddCheckbox(p3, 270, -256, "CFG_SHOW_PLAYER_COUNTER", "showPlayerCounter", nil, refreshParty)
    AddCycleButton(p3, 0, -286, 200, "CFG_PARTY_SIDE", "partyCounterSide", { "RIGHT", "LEFT" }, function(v)
        return Addon:L("SIDE_" .. tostring(v))
    end, refreshParty)
    AddActionButton(p3, 212, -286, 210, "BTN_RESET_PARTY", function()
        if Addon.PartyTracker then Addon.PartyTracker:ResetSession(true) end
    end)
    AddSlider(p3, 0, -322, 240, "CFG_PARTY_OFFSET_X", "partyCounterOffsetX", -120, 120, 2, function(v) return tostring(v) .. "px" end, refreshParty)
    AddSlider(p3, 260, -322, 240, "CFG_PARTY_OFFSET_Y", "partyCounterOffsetY", -60, 60, 2, function(v) return tostring(v) .. "px" end, refreshParty)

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
    end)

    AddSlider(p4, 0, -68, 240, "CFG_MAX_RUNS", "maxRuns", 25, 500, 25, function(v) return tostring(v) end)
    AddSlider(p4, 260, -68, 240, "CFG_MAX_CUSTOM", "maxCustomRolls", 50, 1000, 50, function(v) return tostring(v) end)

    AddSlider(p4, 0, -176, 240, "CFG_RETAIN_DAYS", "retainDays", 0, 365, 15, function(v)
        return v == 0 and Addon:L("CFG_VALUE_OFF") or Addon:L("CFG_DAYS", v)
    end)
    AddCheckbox(p4, 260, -176, "CFG_KEEP_EPIC", "keepEpicWins", "CFG_KEEP_EPIC_TT")

    AddActionButton(p4, 0, -130, 170, "BTN_PRUNE_NOW", function()
        if Addon.History then Addon.History:PruneHistory() end
        Addon:Print(Addon:L("MSG_HISTORY_PRUNED"))
    end)

    local clearBtn = AddActionButton(p4, 180, -130, 195, "BTN_CLEAR_HISTORY", function(btn)
        if not ConfigUI.clearConfirmArmed then
            ConfigUI.clearConfirmArmed = true
            btn:SetText("|cfff87171" .. Addon:L("BTN_CLEAR_CONFIRM") .. "|r")
            if C_Timer and C_Timer.After then
                C_Timer.After(5.0, function()
                    if ConfigUI.clearConfirmArmed then
                        ConfigUI.clearConfirmArmed = false
                        btn:SetText(Addon:L("BTN_CLEAR_HISTORY"))
                    end
                end)
            end
            return
        end
        ConfigUI.clearConfirmArmed = false
        btn:SetText(Addon:L("BTN_CLEAR_HISTORY"))
        if Addon.History then Addon.History:ClearHistory() end
        Addon:Print(Addon:L("MSG_HISTORY_CLEARED"))
    end)
    ConfigUI.clearBtn = clearBtn

    AddActionButton(p4, 0, -166, 220, "BTN_RESET_DEFAULTS", function()
        Addon:ResetConfigToDefaults()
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

    AddHeader(p5, 300, -180, "SEC_CONTEXT")
    for i, ctx in ipairs({ "WORLD", "DUNGEON", "RAID" }) do
        AddCycleButton(p5, 300, -202 - (i - 1) * 28, 270, "CTX_" .. ctx, "contextModes." .. ctx, { "FULL", "COMPACT", "BLIZZARD", "OFF" }, function(v)
            return Addon:L("CTX_MODE_" .. tostring(v))
        end, function() Addon:ApplyBlizzardRollFrameVisibility() end, "CFG_CONTEXT_TT")
    end
    AddCycleButton(p5, 300, -290, 270, "CFG_CARD_QUALITY", "minCardQuality", { 0, 1, 2, 3, 4 }, function(v)
        return Addon:L("QUALITY_" .. tostring(v))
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
    AddCheckbox(p6, 0, -112, "CFG_COLORBLIND", "colorblind", "CFG_COLORBLIND_TT", function() Addon:ApplyColorMode() end)

    AddHeader(p6, 300, 0, "SEC_SOUND_CHOICE")
    for i, kind in ipairs({ "NEWROLL", "WARN", "ROLL", "WIN", "CRIT100", "FAIL1" }) do
        local y = -26 - (i - 1) * 30
        AddCycleButton(p6, 300, y, 210, "SND_" .. kind, "soundChoices." .. kind, Addon.SOUND_CHOICES, function(v)
            return Addon:L("SNDCHOICE_" .. tostring(v))
        end, function() Addon:TestSound(kind) end, "CFG_SOUND_CHOICE_TT")
        AddActionButton(p6, 516, y, 64, "BTN_TEST_SOUND", function() Addon:TestSound(kind) end)
    end

    self.frame = f
    self:SelectTab(1)
end
