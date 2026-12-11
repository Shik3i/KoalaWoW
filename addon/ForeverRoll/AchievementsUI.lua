local _, Addon = ...

-- C8: what the player sees of the achievements. Two things, both small:
--   * the toast: one quiet frame, never clickable (no mouse at all), shown by Achievements when nothing needs the player's
--     hands. It sits on the side of the stage's anchor where no card ever grows (and above the "pass all" button), so it
--     never covers an open roll or its buttons. Its life is a timer of Achievements, not an OnUpdate of this frame: it ends
--     also while the UI is hidden (Alt+Z).
--   * the overview (/fr achievements): the character's achievements, unlocked ones with their date, locked ones with what it
--     takes (counting ones with their progress). A window of its own: the history window has no room for a seventh tab.
local ipairs, type, tostring = ipairs, type, tostring
local ceil, max, min = math.ceil, math.max, math.min

local AchievementsUI = { page = 1 }
Addon.AchievementsUI = AchievementsUI

local BACKDROP_TPL = BackdropTemplateMixin and "BackdropTemplate" or nil
local ROWS, ROW_H = 7, 46
local TOAST_W, TOAST_H = 400, 72
local TOAST_LIFT = 30 -- clear of the "pass all" button (20 high, 4 away from the anchor)

local function Ach() return Addon.Achievements end

local function DateText(ts)
    if date then return date("%Y-%m-%d", ts) end
    return tostring(ts)
end

-- ---------------------------------------------------------------------------------------------------
-- the toast
-- ---------------------------------------------------------------------------------------------------
function AchievementsUI:BuildToast()
    local t = CreateFrame("Frame", "ForeverRollAchievementToast", UIParent, BACKDROP_TPL)
    t:SetSize(TOAST_W, TOAST_H)
    t:SetFrameStrata("HIGH")
    t:SetClampedToScreen(true) -- a stage at the edge of the screen has no free side: rather over finished cards than unseen
    t:EnableMouse(false) -- nothing to click, nothing that catches a click meant for the game
    if t.SetBackdrop then
        t:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 14,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        t:SetBackdropColor(0.05, 0.07, 0.11, 0.92)
        t:SetBackdropBorderColor(0.20, 0.84, 0.56, 0.9)
    end
    t.head = t:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    t.head:SetPoint("TOPLEFT", 12, -9)
    t.head:SetWidth(TOAST_W - 24)
    t.head:SetJustifyH("LEFT")
    t.name = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t.name:SetPoint("TOPLEFT", 12, -25)
    t.name:SetWidth(TOAST_W - 24)
    t.name:SetJustifyH("LEFT")
    t.desc = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t.desc:SetPoint("TOPLEFT", 12, -43)
    t.desc:SetWidth(TOAST_W - 24)
    t.desc:SetHeight(26)
    t.desc:SetJustifyH("LEFT")
    t.desc:SetJustifyV("TOP")
    t:Hide()
    self.toast = t
    return t
end

-- above the stage when its cards grow downwards, below it when they grow upwards: the free side
function AchievementsUI:PlaceToast()
    local t = self.toast
    local stage = Addon.RollStageUI
    local anchor = stage and stage.anchor
    local cfg = Addon:GetConfig()
    t:ClearAllPoints()
    t:SetScale(cfg.scale or 1.0)
    if anchor then
        if (cfg.growDirection or "DOWN") == "UP" then
            t:SetPoint("TOP", anchor, "BOTTOM", 0, -TOAST_LIFT)
        else
            t:SetPoint("BOTTOM", anchor, "TOP", 0, TOAST_LIFT)
        end
    else
        t:SetPoint("CENTER", UIParent, "CENTER", 0, 200)
    end
end

function AchievementsUI:ShowToast(ids, summary)
    local t = self.toast or self:BuildToast()
    local A = Ach()
    if summary then
        t.head:SetText("|cff34d399" .. Addon:L("ACH_TOAST_MANY", #ids) .. "|r")
        t.name:SetText(Addon:L("ACH_TOAST_MANY_SUB"))
        t.desc:SetText("")
    else
        local id = ids[1]
        t.head:SetText("|cff34d399" .. Addon:L("ACH_TOAST_HEAD") .. "|r")
        t.name:SetText(A:NameOf(id))
        t.desc:SetText(A:TextOf(id))
    end
    self:PlaceToast()
    t:Show()
end

function AchievementsUI:HideToast()
    if self.toast then self.toast:Hide() end
end

-- ---------------------------------------------------------------------------------------------------
-- the overview
-- ---------------------------------------------------------------------------------------------------
-- the character that is shown: the chosen one, else the one that plays, else the first that has anything
function AchievementsUI:SelectedKey()
    local A = Ach()
    if self.char then return self.char end
    local key = A:CurrentKey()
    if key then return key end
    return A:Chars()[1]
end

function AchievementsUI:Pages()
    return max(1, ceil(#Ach().DEFS / ROWS))
end

function AchievementsUI:Refresh()
    local f = self.frame
    if not f or not f:IsShown() then return end
    local A = Ach()
    pcall(A.Ready, A) -- the character's old history is entered before it is read
    local key = self:SelectedKey()
    f.title:SetText("|cff34d399" .. Addon:L("ACH_TITLE") .. "|r")
    f.note:SetText(Addon:L("ACH_NOTE"))
    f.prevBtn:SetText(Addon:L("ACH_BTN_PREV"))
    f.nextBtn:SetText(Addon:L("ACH_BTN_NEXT"))
    if not key then
        f.charBtn:SetText(Addon:L("ACH_CHAR", "-"))
        f.count:SetText("")
        f.empty:SetText(Addon:L("ACH_NO_CHAR"))
        f.empty:Show()
        for _, row in ipairs(self.rows) do row:Hide() end
        f.pageText:SetText("")
        f.prevBtn:Hide() f.nextBtn:Hide()
        return
    end
    f.empty:Hide()
    f.charBtn:SetText(Addon:L("ACH_CHAR", A:CharLabel(key)))
    local unlocked, total = A:CountUnlocked(key)
    f.count:SetText(Addon:L("ACH_COUNT", unlocked, total))
    local pages = self:Pages()
    self.page = max(1, min(self.page or 1, pages))
    local rows = A:Rows(key)
    for i, row in ipairs(self.rows) do
        local r = rows[(self.page - 1) * ROWS + i]
        if r then
            local id = r.def.id
            row.name:SetText((r.at and "|cff34d399" or "|cff94a3b8") .. A:NameOf(id) .. "|r")
            row.desc:SetText(A:TextOf(id))
            if r.at then
                row.status:SetText("|cff34d399" .. Addon:L("ACH_UNLOCKED_ON", DateText(r.at)) .. "|r")
            elseif r.goal then
                row.status:SetText("|cff94a3b8" .. Addon:L("ACH_LOCKED_PROGRESS", r.n or 0, r.goal) .. "|r")
            else
                row.status:SetText("|cff94a3b8" .. Addon:L("ACH_LOCKED") .. "|r")
            end
            row:SetAlpha(r.at and 1 or 0.78)
            row:Show()
        else
            row:Hide()
        end
    end
    f.pageText:SetText(Addon:L("ACH_PAGE", self.page, pages))
    if pages > 1 then f.prevBtn:Show() f.nextBtn:Show() else f.prevBtn:Hide() f.nextBtn:Hide() end
    f.prevBtn:SetEnabled(self.page > 1)
    f.nextBtn:SetEnabled(self.page < pages)
end

function AchievementsUI:SetPage(page)
    self.page = max(1, min(page, self:Pages()))
    self:Refresh()
end

function AchievementsUI:Build()
    local f = CreateFrame("Frame", "ForeverRollAchievementsFrame", UIParent, BACKDROP_TPL)
    f:SetSize(640, 480)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropColor(0.05, 0.07, 0.11, 0.97)
        f:SetBackdropBorderColor(0.24, 0.34, 0.48, 0.95)
    end
    f:SetScript("OnHide", function()
        if Addon.ChoiceMenu then Addon.ChoiceMenu.Close() end
    end)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta) AchievementsUI:SetPage((AchievementsUI.page or 1) - delta) end)
    f:Hide()
    self.frame = f
    if UISpecialFrames then table.insert(UISpecialFrames, "ForeverRollAchievementsFrame") end -- Escape closes it

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", 16, -14)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    close:SetScript("OnClick", function() f:Hide() end)

    -- character switch like the one of the statistics
    local charBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    charBtn:SetSize(300, 22)
    charBtn:SetPoint("TOPLEFT", 16, -44)
    charBtn:SetScript("OnClick", function(btn)
        local A = Ach()
        local current = AchievementsUI:SelectedKey()
        local keys, seen = {}, {}
        for _, k in ipairs(A:Chars()) do keys[#keys + 1] = k seen[k] = true end
        local mine = A:CurrentKey()
        if mine and not seen[mine] then keys[#keys + 1] = mine end
        local items = {}
        for _, k in ipairs(keys) do items[#items + 1] = { label = A:CharLabel(k), value = k, current = k == current } end
        if #items == 0 then return end
        Addon.ChoiceMenu:Show(btn, items, function(item)
            AchievementsUI.char = item.value
            AchievementsUI.page = 1
            AchievementsUI:Refresh()
        end)
    end)
    f.charBtn = charBtn

    f.count = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.count:SetPoint("TOPRIGHT", -20, -48)
    f.count:SetWidth(280)
    f.count:SetJustifyH("RIGHT")

    self.rows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Frame", nil, f, BACKDROP_TPL)
        row:SetSize(608, ROW_H - 4)
        row:SetPoint("TOPLEFT", 16, -76 - (i - 1) * ROW_H)
        if row.SetBackdrop then
            row:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", tile = false, edgeSize = 1 })
            row:SetBackdropColor(0.07, 0.09, 0.14, 0.90)
            row:SetBackdropBorderColor(0.20, 0.28, 0.38, 0.85)
        end
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        row.name:SetPoint("TOPLEFT", 8, -5)
        row.name:SetWidth(360)
        row.name:SetHeight(16)
        row.name:SetJustifyH("LEFT")
        row.status = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.status:SetPoint("TOPRIGHT", -8, -6)
        row.status:SetWidth(220)
        row.status:SetHeight(14)
        row.status:SetJustifyH("RIGHT")
        row.desc = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.desc:SetPoint("TOPLEFT", 8, -22)
        row.desc:SetWidth(590)
        row.desc:SetHeight(18)
        row.desc:SetJustifyH("LEFT")
        row.desc:SetJustifyV("TOP")
        self.rows[i] = row
    end

    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.empty:SetPoint("TOPLEFT", 16, -90)
    f.empty:SetWidth(600)
    f.empty:SetHeight(60)
    f.empty:SetJustifyH("LEFT")
    f.empty:SetJustifyV("TOP")
    f.empty:Hide()

    local prev = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    prev:SetSize(110, 22)
    prev:SetPoint("TOPLEFT", 16, -406)
    prev:SetScript("OnClick", function() AchievementsUI:SetPage((AchievementsUI.page or 1) - 1) end)
    f.prevBtn = prev
    local nxt = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    nxt:SetSize(110, 22)
    nxt:SetPoint("TOPLEFT", 134, -406)
    nxt:SetScript("OnClick", function() AchievementsUI:SetPage((AchievementsUI.page or 1) + 1) end)
    f.nextBtn = nxt
    f.pageText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.pageText:SetPoint("LEFT", nxt, "RIGHT", 12, 0)
    f.pageText:SetWidth(200)
    f.pageText:SetJustifyH("LEFT")

    f.note = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.note:SetPoint("BOTTOMLEFT", 16, 14)
    f.note:SetWidth(608)
    f.note:SetHeight(30)
    f.note:SetJustifyH("LEFT")
    f.note:SetJustifyV("TOP")
    return f
end

function AchievementsUI:Toggle()
    if not self.frame then self:Build() end
    if self.frame:IsShown() then
        self.frame:Hide()
    else
        self.frame:Show()
        self:Refresh()
    end
end

function AchievementsUI:RefreshLocale()
    self:Refresh()
end
