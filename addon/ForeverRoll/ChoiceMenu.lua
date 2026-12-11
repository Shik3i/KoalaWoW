local _, Addon = ...

-- D7: one small selection menu for every "pick one of several" button (fonts, sounds, profiles, themes, ...).
-- Own popup instead of the Blizzard dropdown: no taint, identical on both clients. A click anywhere else closes it.
local ChoiceMenu = {}
Addon.ChoiceMenu = ChoiceMenu

local BACKDROP_TPL = BackdropTemplateMixin and "BackdropTemplate" or nil
local ROW_H, MAX_ROWS = 22, 14

local function Close()
    if ChoiceMenu.frame then
        ChoiceMenu.frame:Hide()
        ChoiceMenu.frame.catcher:Hide()
    end
end
ChoiceMenu.Close = Close

local function Pick(btn)
    local item, fn = btn.item, ChoiceMenu.onPick
    Close()
    if item and fn then fn(item) end
end

-- binds the visible part of the list to the buttons
local function Bind()
    local m, list = ChoiceMenu.frame, ChoiceMenu.list
    ChoiceMenu.first = math.max(1, math.min(ChoiceMenu.first, #list - MAX_ROWS + 1))
    for i, b in ipairs(m.buttons) do
        local it = list[ChoiceMenu.first + i - 1]
        b.item = it
        if it then
            b:SetText(it.current and ("|cff34d399" .. it.label .. "|r") or it.label)
            b:Show()
        else
            b:Hide()
        end
    end
end

local function Wheel(_, delta)
    ChoiceMenu.first = ChoiceMenu.first - delta * 3
    Bind()
end

local function Build()
    local catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN")
    catcher:SetScript("OnClick", Close)
    catcher:Hide()
    local m = CreateFrame("Frame", nil, UIParent, BACKDROP_TPL)
    m:SetFrameStrata("FULLSCREEN_DIALOG")
    if m.SetBackdrop then
        m:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", tile = false, edgeSize = 1 })
        m:SetBackdropColor(0.05, 0.07, 0.11, 0.98)
        m:SetBackdropBorderColor(0.24, 0.34, 0.48, 0.95)
    end
    m:SetClampedToScreen(true)
    m:EnableMouseWheel(true)
    m:SetScript("OnMouseWheel", Wheel)
    m.catcher = catcher
    m.buttons = {}
    for i = 1, MAX_ROWS do
        local b = CreateFrame("Button", nil, m, "UIPanelButtonTemplate")
        b:SetPoint("TOPLEFT", 4, -4 - (i - 1) * ROW_H)
        b:SetScript("OnClick", Pick)
        b:Hide()
        m.buttons[i] = b
    end
    m:Hide()
    ChoiceMenu.frame = m
end

-- items = { { label = "...", value = any, current = bool }, ... }; onPick(item) runs after the menu has closed.
-- More than MAX_ROWS entries: the mouse wheel scrolls; the menu opens where the current entry is.
function ChoiceMenu:Show(owner, items, onPick)
    if not self.frame then Build() end
    local m = self.frame
    local list, cur = {}, nil
    for i, it in ipairs(items or {}) do
        list[i] = it
        if it.current then cur = i end
    end
    self.list, self.first = list, cur and cur - 4 or 1
    Bind()
    -- wide enough for the longest entry, also the ones that are scrolled in later
    local width, probe = 160, m.buttons[1]
    local fs = probe:GetFontString()
    if fs and fs.GetStringWidth then
        for _, it in ipairs(list) do
            probe:SetText(it.label)
            width = math.max(width, fs:GetStringWidth() + 24)
        end
        Bind()
    end
    width = math.min(width, 320)
    for _, b in ipairs(m.buttons) do b:SetSize(width - 8, ROW_H - 2) end
    m:SetSize(width, 8 + math.min(#list, MAX_ROWS) * ROW_H)
    self.onPick = onPick
    m:ClearAllPoints()
    if owner then
        m:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
    else
        m:SetPoint("CENTER")
    end
    m.catcher:Show()
    m:Show()
end

function ChoiceMenu:IsShown()
    return self.frame and self.frame:IsShown() or false
end
