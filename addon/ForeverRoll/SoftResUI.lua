local _, Addon = ...

-- C12: the window of the soft reserve list. Two pages: "Import" (paste, preview, apply) and "List" (what is saved: by item,
-- with a search, the age of the list, delete with undo). Nothing is saved before "Apply"; closing the window (X, Escape)
-- throws away what was pasted. Nothing here rolls, passes or writes into a chat.
local ipairs, type, tostring = ipairs, type, tostring
local concat = table.concat
local ceil, max, min, floor = math.ceil, math.max, math.min, math.floor
local format = string.format

local SoftResUI = { page = "IMPORT", offset = 0, needle = "" }
Addon.SoftResUI = SoftResUI

local BACKDROP_TPL = BackdropTemplateMixin and "BackdropTemplate" or nil
local LIST_ROWS, ROW_H = 6, 46
local DISARM_SECONDS = 10

local function SR() return Addon.SoftRes end

local function TextWidth(btn)
    local fs = btn.GetFontString and btn:GetFontString()
    local w = fs and fs.GetStringWidth and fs:GetStringWidth()
    if type(w) ~= "number" and btn.GetTextWidth then w = btn:GetTextWidth() end
    if type(w) ~= "number" and btn.GetStringWidth then w = btn:GetStringWidth() end
    return type(w) == "number" and w or 0
end

-- the label always fits: the button is as wide as its text needs (and at least minW)
local function SetLabel(btn, text, minW)
    btn:SetText(text)
    btn:SetWidth(max(minW or 80, ceil(TextWidth(btn)) + 20))
end

local function MakeButton(parent, minW, key)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(minW, 24)
    b.minW, b.labelKey = minW, key
    SetLabel(b, Addon:L(key), minW)
    return b
end

-- ---------------------------------------------------------------------------------------------------
-- the report of the preview
-- ---------------------------------------------------------------------------------------------------
local function ReasonText(n)
    local key = "SR_REJ_" .. tostring(n.key)
    if n.key == "DUP" then return Addon:L(key, n.a or "", n.b or "") end
    return Addon:L(key, n.a or "")
end

-- summary (two short lines) and details (group, notes, every row that was not taken over)
function SoftResUI:BuildReport(p)
    local L = function(...) return Addon:L(...) end
    if not p then return L("SR_PRE_EMPTY"), "" end
    local head
    if p.err and p.err ~= "NOROWS" then
        return "|cfff87171" .. L("SR_ERR_" .. p.err, p.errA or 0, p.errB or 0) .. "|r", ""
    end
    head = L("SR_PRE_SUMMARY", p.records, p.accepted, p.dups, p.rejected)
    if p.err == "NOROWS" then
        head = "|cfff87171" .. L("SR_ERR_NOROWS") .. "|r\n" .. head
    else
        head = head .. "\n" .. L("SR_PRE_COUNTS", p.itemCount, p.playerCount)
    end
    local lines = {}
    if p.ok then
        local names = SR().PlayerNames(p.items)
        local inGroup, absent, ambiguous = SR():MatchNames(names)
        lines[#lines + 1] = L("SR_PRE_GROUP", inGroup, absent, #ambiguous)
        if #ambiguous > 0 then lines[#lines + 1] = "|cfffbbf24" .. L("SR_PRE_AMBIG", concat(ambiguous, ", ")) .. "|r" end
    end
    if p.blanks > 0 then lines[#lines + 1] = L("SR_PRE_BLANK", p.blanks) end
    if p.cut > 0 then lines[#lines + 1] = L("SR_PRE_CUT", p.cut) end
    if #p.notTaken > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = L("SR_PRE_LINES")
        for _, n in ipairs(p.notTaken) do
            lines[#lines + 1] = L("SR_LINE", n.line, ReasonText(n))
        end
    end
    return head, concat(lines, "\n")
end

function SoftResUI:RenderPreview()
    if not self.frame then return end
    local p = self.parsed
    local head, details = self:BuildReport(p)
    if self.armed and p and p.ok then
        local at = SR():ImportedAt()
        local items = SR():Counts()
        head = "|cfffbbf24" .. Addon:L("SR_REPLACE_WARN", at and Addon:FormatTimestamp(at) or "?", items) .. "|r"
    end
    self.summary:SetText(head)
    self.reportText = details
    self.settingReport = true
    self.report:SetText(details)
    self.settingReport = false
    local can = p ~= nil and p.ok == true
    self.applyBtn:SetEnabled(can)
    SetLabel(self.applyBtn, Addon:L(self.armed and "SR_BTN_REPLACE" or "SR_BTN_APPLY"), 130)
end

-- the pasted text changed (typing, pasting, "Escape" clears it through the window closing)
function SoftResUI:OnInput()
    if not self.edit or self.settingInput then return end
    local text = self.edit:GetText() or ""
    if text == self.lastText then return end
    self.lastText = text
    self.armed = false
    self.armToken = (self.armToken or 0) + 1
    if text == "" or not text:find("%S") then self.parsed = nil else self.parsed = SR().Parse(text) end
    self:RenderPreview()
end

-- what was pasted is gone (window closed, or taken over)
function SoftResUI:Discard()
    self.parsed, self.lastText, self.armed = nil, nil, false
    self.armToken = (self.armToken or 0) + 1
    if self.edit then
        self.settingInput = true
        self.edit:SetText("")
        self.settingInput = false
        self:RenderPreview()
    end
end

-- the replacing click: the first one only says what would happen, the second one does it
function SoftResUI:OnApply()
    local p = self.parsed
    if not p or not p.ok then return end
    -- the second click of a double click is not an answer to the warning
    if self.armed and GetTime and GetTime() - (self.armedAt or 0) < 0.5 then return end
    if SR():Has() and not self.armed then
        self.armed = true
        self.armedAt = GetTime and GetTime() or 0
        self.armToken = (self.armToken or 0) + 1
        local token = self.armToken
        if C_Timer and C_Timer.After then
            C_Timer.After(DISARM_SECONDS, function()
                if SoftResUI.armToken == token and SoftResUI.armed then
                    SoftResUI.armed = false
                    SoftResUI:RenderPreview()
                end
            end)
        end
        self:RenderPreview()
        return
    end
    if SR():Apply(p) then
        local items, res = SR():Counts()
        Addon:Print(Addon:L("SR_APPLIED", res, items))
        self:Discard()
        self:SetPage("LIST")
    end
end

-- ---------------------------------------------------------------------------------------------------
-- the list page
-- ---------------------------------------------------------------------------------------------------
local STATUS_COLOR = { OK = "|cff34d399", AMBIG = "|cfffbbf24", ABSENT = "|cff94a3b8" }

local function RowTip(row)
    local e = row.entry
    if not e or not GameTooltip or not GameTooltip.SetOwner then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(tostring(e.name) .. " (" .. tostring(e.id) .. ")", 0.20, 0.84, 0.56)
    for i, r in ipairs(e.res) do
        if i > 40 then
            GameTooltip:AddLine("+" .. (#e.res - 40), 0.58, 0.64, 0.72)
            break
        end
        local key = r.status == "OK" and "SR_ST_OK" or (r.status == "AMBIG" and "SR_ST_AMBIG" or "SR_ST_ABSENT")
        GameTooltip:AddLine(r.name .. " - " .. Addon:L(key), 0.9, 0.92, 0.96)
    end
    GameTooltip:Show()
end

local function RowTipHide()
    if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
end

-- the delete button of a row: the stored key of the row (the item id), never the shown name
local function RowDelete(btn)
    local row = btn:GetParent()
    local id = row and row.itemID
    if not id then return end
    if SR():RemoveItem(id) then Addon:Print(Addon:L("SR_ITEM_REMOVED_UNDO")) end
end

local function ResetRow(row)
    row.itemID, row.entry = nil, nil
    row.title:SetText("")
    row.sub:SetText("")
    row:Hide()
end

function SoftResUI:RefreshList()
    local sr = SR()
    local d = sr:Has()
    local rows = d and sr:BuildList(self.needle) or {}
    self.listData = rows
    local lines = {}
    if not d then
        lines[1] = Addon:L("SR_LIST_EMPTY")
    else
        local items, res = sr:Counts()
        local at = sr:ImportedAt()
        local when = at and Addon:FormatTimestamp(at) or "?"
        local ago = (at and Addon.Notes and Addon.Notes:AgoText(at)) or "?"
        lines[1] = Addon:L("SR_LIST_INFO", when, ago, items, res)
        local names = sr.PlayerNames(ForeverRollDB.softres.items)
        local inGroup, absent, ambiguous = sr:MatchNames(names)
        local second = Addon:L("SR_PRE_GROUP", inGroup, absent, #ambiguous)
        if #ambiguous > 0 then second = second .. "  |cfffbbf24" .. Addon:L("SR_PRE_AMBIG", sr.NameList(ambiguous, 60)) .. "|r" end
        lines[2] = second
        if sr:IsOld() then lines[#lines + 1] = "|cfffbbf24" .. Addon:L("SR_LIST_OLD") .. "|r" end
    end
    self.info:SetText(concat(lines, "\n"))

    local total = #rows
    local maxOff = max(0, total - LIST_ROWS)
    self.offset = max(0, min(self.offset or 0, maxOff))
    for slot = 1, LIST_ROWS do
        local row = self.listRows[slot]
        local e = rows[self.offset + slot]
        ResetRow(row)
        if e then
            row.itemID, row.entry = e.id, e
            row.title:SetText("|cffffd24d" .. e.name .. "|r  |cff94a3b8(" .. e.id .. ")|r")
            local parts = {}
            for i, r in ipairs(e.res) do
                parts[i] = (STATUS_COLOR[r.status] or "") .. r.name .. (r.status == "AMBIG" and " ?" or "") .. "|r"
            end
            row.sub:SetText(concat(parts, ", "))
            row:Show()
        end
    end
    if d and total == 0 then self.noMatch:Show() else self.noMatch:Hide() end
    self.settingBar = true
    self.bar:SetMinMaxValues(0, max(1, maxOff))
    self.bar:SetValue(self.offset)
    self.settingBar = false
    if maxOff > 0 then self.bar:Show() else self.bar:Hide() end
    self.clearBtn:SetEnabled(d and true or false)
end

function SoftResUI:Refresh()
    if not self.frame or not self.frame:IsShown() then return end
    if self.undoBtn then
        if Addon.History and Addon.History:CanUndo() then self.undoBtn:Show() else self.undoBtn:Hide() end
    end
    if self.page == "LIST" then self:RefreshList() else self:RenderPreview() end
end

function SoftResUI:SetPage(page)
    self.page = page == "LIST" and "LIST" or "IMPORT"
    if not self.frame then return end
    local imp = self.page == "IMPORT"
    if imp then self.impPage:Show() self.lstPage:Hide() else self.impPage:Hide() self.lstPage:Show() end
    if imp then self.applyBtn:Show() self.discardBtn:Show() self.newBtn:Hide() self.clearBtn:Hide()
    else self.applyBtn:Hide() self.discardBtn:Hide() self.newBtn:Show() self.clearBtn:Show() end
    local function paint(btn, active, key)
        local label = Addon:L(key)
        btn:SetText(active and ("|cff34d399" .. label .. "|r") or label)
        if active and btn.LockHighlight then btn:LockHighlight() elseif btn.UnlockHighlight then btn:UnlockHighlight() end
    end
    paint(self.tabImport, imp, "SR_TAB_IMPORT")
    paint(self.tabList, not imp, "SR_TAB_LIST")
    self:Refresh()
end

function SoftResUI:Show(page)
    if not self.frame then self:Build() end
    self.frame:Show()
    self:SetPage(page or self.page)
    if self.page == "IMPORT" and self.edit and self.edit.SetFocus then self.edit:SetFocus() end
end

function SoftResUI:RefreshLocale()
    if not self.frame then return end
    self:SetStaticTexts()
    self:SetPage(self.page)
end

function SoftResUI:SetStaticTexts()
    self.title:SetText("|cff34d399" .. Addon:L("SR_TITLE") .. "|r")
    self.hint:SetText(Addon:L("SR_HINT"))
    self.searchLbl:SetText(Addon:L("SR_SEARCH"))
    self.noMatch:SetText(Addon:L("SR_NO_MATCH"))
    SetLabel(self.discardBtn, Addon:L("SR_BTN_DISCARD"), 110)
    SetLabel(self.newBtn, Addon:L("SR_BTN_NEW"), 130)
    SetLabel(self.clearBtn, Addon:L("SR_BTN_CLEAR"), 130)
    SetLabel(self.undoBtn, Addon:L("HIST_UNDO"), 210)
end

-- ---------------------------------------------------------------------------------------------------
-- building (once, when the window is opened for the first time)
-- ---------------------------------------------------------------------------------------------------
local function MultiLine(scroll, width, readOnly)
    local edit = CreateFrame("EditBox", nil, scroll)
    Addon:RegisterFocusBox(edit)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
    edit:SetWidth(width)
    scroll:SetScrollChild(edit)
    return edit
end

function SoftResUI:Build()
    local f = CreateFrame("Frame", "ForeverRollSoftResFrame", UIParent, BACKDROP_TPL)
    f:SetSize(640, 480)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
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
    -- closing it in any way (X, Escape, the button) throws the pasted text away
    f:SetScript("OnHide", function()
        Addon:DropFocus(f) -- the import box must not keep the keyboard
        SoftResUI:Discard()
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    f:Hide()
    self.frame = f
    if UISpecialFrames then table.insert(UISpecialFrames, "ForeverRollSoftResFrame") end

    self.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    self.title:SetPoint("TOPLEFT", 16, -14)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    close:SetScript("OnClick", function() f:Hide() end)
    self.closeX = close

    -- pages and undo
    self.tabImport = MakeButton(f, 110, "SR_TAB_IMPORT")
    self.tabImport:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -44)
    self.tabImport:SetScript("OnClick", function() SoftResUI:SetPage("IMPORT") end)
    self.tabList = MakeButton(f, 110, "SR_TAB_LIST")
    self.tabList:SetPoint("LEFT", self.tabImport, "RIGHT", 6, 0)
    self.tabList:SetScript("OnClick", function() SoftResUI:SetPage("LIST") end)
    self.undoBtn = MakeButton(f, 210, "HIST_UNDO")
    self.undoBtn:SetPoint("LEFT", self.tabList, "RIGHT", 12, 0)
    self.undoBtn:SetScript("OnClick", function()
        if Addon.History and Addon.History:Undo() then Addon:Print(Addon:L("HIST_UNDONE")) else Addon:Print(Addon:L("HIST_UNDO_NONE")) end
    end)
    self.undoBtn:Hide()

    -- import page
    local imp = CreateFrame("Frame", nil, f)
    imp:SetPoint("TOPLEFT", 16, -76)
    imp:SetSize(608, 346)
    self.impPage = imp
    self.hint = imp:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    self.hint:SetPoint("TOPLEFT", 0, 0)
    self.hint:SetWidth(600)
    self.hint:SetHeight(42)
    self.hint:SetJustifyH("LEFT")
    self.hint:SetJustifyV("TOP")

    local inScroll = CreateFrame("ScrollFrame", nil, imp, "UIPanelScrollFrameTemplate")
    inScroll:SetPoint("TOPLEFT", 0, -48)
    inScroll:SetSize(580, 112)
    local edit = MultiLine(inScroll, 560)
    if edit.SetMaxBytes then edit:SetMaxBytes(SR().MAX_BYTES * 2) end -- a paste beyond the limit still arrives, and is refused with a message
    edit:SetScript("OnTextChanged", function() SoftResUI:OnInput() end)
    edit:SetScript("OnEscapePressed", function() f:Hide() end)
    self.edit, self.inScroll = edit, inScroll

    self.summary = imp:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    self.summary:SetPoint("TOPLEFT", 0, -168)
    self.summary:SetWidth(600)
    self.summary:SetHeight(34)
    self.summary:SetJustifyH("LEFT")
    self.summary:SetJustifyV("TOP")

    local repScroll = CreateFrame("ScrollFrame", nil, imp, "UIPanelScrollFrameTemplate")
    repScroll:SetPoint("TOPLEFT", 0, -206)
    repScroll:SetSize(580, 134)
    local report = MultiLine(repScroll, 560)
    -- selectable and copyable, but not editable: what is typed into it is taken back
    report:SetScript("OnTextChanged", function(box)
        if SoftResUI.settingReport then return end
        SoftResUI.settingReport = true
        box:SetText(SoftResUI.reportText or "")
        SoftResUI.settingReport = false
    end)
    report:SetScript("OnEscapePressed", function() f:Hide() end)
    self.report, self.repScroll = report, repScroll

    -- list page
    local lst = CreateFrame("Frame", nil, f)
    lst:SetPoint("TOPLEFT", 16, -76)
    lst:SetSize(608, 346)
    self.lstPage = lst
    self.info = lst:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    self.info:SetPoint("TOPLEFT", 0, 0)
    self.info:SetWidth(600)
    self.info:SetHeight(42)
    self.info:SetJustifyH("LEFT")
    self.info:SetJustifyV("TOP")
    self.searchLbl = lst:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    self.searchLbl:SetPoint("TOPLEFT", 0, -52)
    local search = CreateFrame("EditBox", nil, lst)
    Addon:RegisterFocusBox(search)
    search:SetSize(240, 20)
    search:SetPoint("TOPLEFT", 90, -48)
    search:SetAutoFocus(false)
    search:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
    if search.SetMaxLetters then search:SetMaxLetters(60) end
    search:SetScript("OnTextChanged", function(box)
        SoftResUI.needle = box:GetText() or ""
        SoftResUI.offset = 0
        SoftResUI:Refresh()
    end)
    search:SetScript("OnEscapePressed", function() f:Hide() end)
    self.search = search

    self.listRows = {}
    for slot = 1, LIST_ROWS do
        local row = CreateFrame("Frame", nil, lst, BACKDROP_TPL)
        row:SetSize(576, ROW_H - 4)
        row:SetPoint("TOPLEFT", 0, -76 - (slot - 1) * ROW_H)
        row:EnableMouse(true)
        if row.SetBackdrop then
            row:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", tile = false, edgeSize = 1 })
            row:SetBackdropColor(0.07, 0.09, 0.14, 0.90)
            row:SetBackdropBorderColor(0.20, 0.28, 0.38, 0.85)
        end
        row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        row.title:SetPoint("TOPLEFT", 8, -5)
        row.title:SetWidth(510)
        row.title:SetHeight(14)
        row.title:SetJustifyH("LEFT")
        row.title:SetWordWrap(false)
        row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.sub:SetPoint("TOPLEFT", 8, -20)
        row.sub:SetWidth(510)
        row.sub:SetHeight(20)
        row.sub:SetJustifyH("LEFT")
        row.sub:SetJustifyV("TOP")
        local del = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        del:SetSize(24, 24)
        del:SetPoint("TOPRIGHT", -8, -8)
        del:SetText("X")
        del:SetScript("OnClick", RowDelete)
        row.del = del
        row:SetScript("OnEnter", RowTip)
        row:SetScript("OnLeave", RowTipHide)
        row:Hide()
        self.listRows[slot] = row
    end
    self.noMatch = lst:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    self.noMatch:SetPoint("TOPLEFT", 8, -90)
    self.noMatch:Hide()
    local bar = CreateFrame("Slider", nil, lst)
    bar:SetOrientation("VERTICAL")
    bar:SetSize(12, LIST_ROWS * ROW_H - 4)
    bar:SetPoint("TOPLEFT", 588, -76)
    bar:SetMinMaxValues(0, 1)
    bar:SetValueStep(1)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(bar)
    bg:SetColorTexture(0.1, 0.13, 0.19, 0.8)
    local thumb = bar:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(12, 28)
    thumb:SetColorTexture(0.24, 0.34, 0.48, 1)
    bar:SetThumbTexture(thumb)
    bar:SetScript("OnValueChanged", function(_, value)
        if SoftResUI.settingBar then return end
        SoftResUI.offset = floor(value + 0.5)
        SoftResUI:RefreshList()
    end)
    bar:Hide()
    self.bar = bar
    lst:EnableMouseWheel(true)
    lst:SetScript("OnMouseWheel", function(_, delta)
        SoftResUI.offset = (SoftResUI.offset or 0) - delta
        SoftResUI:RefreshList()
    end)

    -- buttons at the bottom; the ones of the other page are hidden
    self.applyBtn = MakeButton(f, 130, "SR_BTN_APPLY")
    self.applyBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 14)
    self.applyBtn:SetScript("OnClick", function() SoftResUI:OnApply() end)
    self.discardBtn = MakeButton(f, 110, "SR_BTN_DISCARD")
    self.discardBtn:SetPoint("LEFT", self.applyBtn, "RIGHT", 8, 0)
    self.discardBtn:SetScript("OnClick", function() f:Hide() end)
    self.newBtn = MakeButton(f, 130, "SR_BTN_NEW")
    self.newBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 14)
    self.newBtn:SetScript("OnClick", function() SoftResUI:SetPage("IMPORT") end)
    self.clearBtn = MakeButton(f, 130, "SR_BTN_CLEAR")
    self.clearBtn:SetPoint("LEFT", self.newBtn, "RIGHT", 8, 0)
    self.clearBtn:SetScript("OnClick", function()
        if SR():Clear() then Addon:Print(Addon:L("SR_CLEARED_UNDO")) end
    end)
    self.newBtn:Hide()
    self.clearBtn:Hide()
    self:SetStaticTexts()
end
