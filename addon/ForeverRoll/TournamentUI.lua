local _, Addon = ...

-- C9b: the window of the Deathroll tournament (/fr tournament). Setup: who takes part, the start value, the pairing. Then: the
-- bracket, the current duel and the leader's buttons (announce, restart the duel, let a player advance, cancel). Closing the
-- window (X, Escape) changes nothing: the tournament goes on and the window opens again with /fr tournament.
-- Nothing here rolls, passes or writes into a chat by itself: a button's click does one thing. The window sits in a low strata
-- and by default left of the roll stage, so it never covers a loot roll.
local ipairs, type, tostring = ipairs, type, tostring
local ceil, max, min, floor = math.ceil, math.max, math.min, math.floor

local TournamentUI = {}
Addon.TournamentUI = TournamentUI
local UI = TournamentUI

local BACKDROP_TPL = BackdropTemplateMixin and "BackdropTemplate" or nil
local W, H = 480, 500
local ROWS, ROW_H = 8, 22
local DISARM_SECONDS = 10

local function T() return Addon.Tournament end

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

local function MakeButton(parent, minW)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(minW, 24)
    b.minW = minW
    return b
end

-- a name shortened for a button (never inside a multi-byte character)
local function Short(name, n)
    name = tostring(name or "?")
    if #name <= n then return name end
    return Addon.GroupChat.CutBytes(name, n - 1) .. "."
end

-- ---------------------------------------------------------------------------------------------------
-- the pages
-- ---------------------------------------------------------------------------------------------------
local function Msg(self, key, ...)
    self.msg:SetText(key and ("|cfffbbf24" .. Addon:L(key, ...) .. "|r") or "")
end

local function ErrorText(self, why)
    local T_ = T()
    Msg(self, "TOUR_ERR_" .. tostring(why), T_.MIN_LIMIT, T_.MAX_LIMIT)
end

function UI:RefreshSetup()
    local s = T():EnsureSetup()
    local list = s.list
    self.hint:SetText(Addon:L("TOUR_HINT_SETUP"))
    self.count:SetText(Addon:L("TOUR_COUNT", T().SelectedCount(s), T().MAX_PLAYERS))
    local maxOff = max(0, #list - ROWS)
    s.offset = max(0, min(s.offset or 0, maxOff))
    for slot = 1, ROWS do
        local row = self.rows[slot]
        local e = list[s.offset + slot]
        row.index = nil
        if e then
            row.index = s.offset + slot
            local color = e.classFile and ("|cff" .. Addon:GetClassColorHex(e.classFile)) or "|cffe2e8f0"
            local tag = ""
            if e.key == T().MyKey() then tag = " |cff94a3b8" .. Addon:L("TOUR_TAG_YOU") .. "|r"
            elseif e.ext then tag = " |cff94a3b8" .. Addon:L("TOUR_TAG_OUT") .. "|r" end
            row.text:SetText((e.selected and "|cff34d399[x]|r " or "|cff94a3b8[ ]|r ") .. color .. (e.label or e.name) .. "|r" .. tag)
            row:Show()
        else
            row.text:SetText("")
            row:Hide()
        end
    end
    self.settingBar = true
    self.bar:SetMinMaxValues(0, max(1, maxOff))
    self.bar:SetValue(s.offset)
    self.settingBar = false
    if maxOff > 0 then self.bar:Show() else self.bar:Hide() end
    SetLabel(self.addBtn, Addon:L("TOUR_BTN_ADD"), 70)
    self.nameLbl:SetText(Addon:L("TOUR_NAME_LABEL"))
    self.limitLbl:SetText(Addon:L("TOUR_LIMIT_LABEL"))
    local shown = s.limit and tostring(s.limit) or nil
    if shown and self.limitEdit:GetText() ~= shown and not self.limitEdit:HasFocus() then
        self.settingLimit = true
        self.limitEdit:SetText(shown)
        self.settingLimit = false
    end
    SetLabel(self.pairBtn, Addon:L(s.pairing == "ORDER" and "TOUR_PAIR_ORDER" or "TOUR_PAIR_RANDOM"), 150)
    SetLabel(self.goBtn, Addon:L("TOUR_BTN_GO"), 150)
    self.goBtn:SetEnabled(T().SelectedCount(s) >= T().MIN_PLAYERS and s.limit ~= nil)
end

-- the decision buttons of the leader: the first click arms, the second one (within ten seconds) does it
local function Arm(self, kind)
    local t = T().active
    local m, r, i = T():CurrentMatch(t)
    local id = t.id .. ":" .. tostring(r) .. "." .. tostring(i) .. "." .. tostring(m and m.restarts or 0)
    local a = self.armed
    if a and a.kind == kind and a.id == id and GetTime() - a.at >= 0.5 then
        self.armed = nil
        return true
    end
    if a and a.kind == kind and a.id == id then return false end -- the second click of a double click is no answer
    self.armed = { kind = kind, id = id, at = GetTime() }
    local token = (self.armToken or 0) + 1
    self.armToken = token
    if C_Timer and C_Timer.After then
        C_Timer.After(DISARM_SECONDS, function()
            if UI.armToken == token and UI.armed then
                UI.armed = nil
                UI:Refresh()
            end
        end)
    end
    self:Refresh()
    return false
end

local function Disarm(self)
    self.armed = nil
    self.armToken = (self.armToken or 0) + 1
end

local function IsArmed(self, kind) return self.armed and self.armed.kind == kind end

function UI:RefreshRun()
    local t = T().active
    local Tn = T()
    local finished = t.finished
    local lines = Tn:StatusLines(t)
    self.status:SetText(table.concat(lines, "\n"))
    local _, r, m = Tn:CurrentMatch(t)
    self.tree:SetText(table.concat(Tn.TreeLines(t, r, m, not finished), "\n"))

    -- the announcement button
    local suffix, enabled = Tn:ButtonState()
    SetLabel(self.annBtn, Addon:L("TOUR_BTN_" .. suffix), 150)
    self.annBtn:SetEnabled(enabled)

    local cur = Tn:CurrentMatch(t)
    local live = not finished and cur ~= nil
    -- restart / begin
    if live and t.cur then
        SetLabel(self.restartBtn, Addon:L("TOUR_BTN_RESTART"), 150)
        self.restartBtn:Show()
    elseif live then
        SetLabel(self.restartBtn, Addon:L("TOUR_BTN_BEGIN"), 150)
        self.restartBtn:Show()
    else
        self.restartBtn:Hide()
    end
    self.restartBtn.begin = live and not t.cur or nil
    -- the walkovers
    for side = 1, 2 do
        local btn = self.woBtn[side]
        if live and cur.b then
            local name = Short(t.players[side == 1 and cur.a or cur.b].label, 14)
            local sure = IsArmed(self, "WO" .. side)
            SetLabel(btn, Addon:L(sure and "TOUR_BTN_WO_SURE" or "TOUR_BTN_WO", name), 200)
            btn:Show()
        else
            btn:Hide()
        end
    end
    if finished then
        self.abortBtn:Hide()
        SetLabel(self.newBtn, Addon:L("TOUR_BTN_NEW"), 150)
        self.newBtn:Show()
    else
        SetLabel(self.abortBtn, Addon:L(IsArmed(self, "ABORT") and "TOUR_BTN_ABORT_SURE" or "TOUR_BTN_ABORT"), 150)
        self.abortBtn:Show()
        self.newBtn:Hide()
    end
end

function UI:Refresh()
    if not self.frame or not self.frame:IsShown() then return end
    self.title:SetText("|cff34d399" .. Addon:L("TOUR_TITLE") .. "|r")
    if T().active then
        self.setupPage:Hide()
        self.runPage:Show()
        self:RefreshRun()
    else
        Disarm(self)
        self.runPage:Hide()
        self.setupPage:Show()
        self:RefreshSetup()
    end
end

-- ---------------------------------------------------------------------------------------------------
-- clicks
-- ---------------------------------------------------------------------------------------------------
function UI:OnAdd()
    local text = self.nameEdit:GetText() or ""
    if strtrim(text) == "" then return end
    local ok, why = T():AddName(text)
    if ok then
        self.nameEdit:SetText("")
        Msg(self, nil)
        local s = T().setup
        s.offset = max(0, #s.list - ROWS) -- the new name is at the end of the list
    else
        ErrorText(self, why)
    end
    self:Refresh()
end

function UI:OnStart()
    local ok, why = T():Start()
    if ok then
        Msg(self, nil)
        Addon:Print(Addon:L("TOUR_STARTED", #T().active.players, T().active.limit))
    else
        ErrorText(self, why)
    end
    self:Refresh()
end

function UI:OnLimitChanged()
    if self.settingLimit then return end
    local ok = T():SetLimit(self.limitEdit:GetText() or "")
    if ok then Msg(self, nil) else ErrorText(self, "LIMIT") end
    self.goBtn:SetEnabled(ok and T().SelectedCount(T().setup) >= T().MIN_PLAYERS)
end

function UI:OnRowClick(row)
    if not row.index then return end
    local ok, why = T():Toggle(row.index)
    if ok then Msg(self, nil) else ErrorText(self, why) end
    self:Refresh()
end

function UI:OnRestart()
    if self.restartBtn.begin then T():BeginMatch() else T():Restart() end
end

function UI:OnWalkover(side)
    if Arm(self, "WO" .. side) then T():Walkover(side) end
end

function UI:OnAbort()
    if Arm(self, "ABORT") then
        T():Abort()
        Addon:Print(Addon:L("TOUR_STOPPED"))
    end
end

-- ---------------------------------------------------------------------------------------------------
-- the frame (built once, when it is opened for the first time)
-- ---------------------------------------------------------------------------------------------------
function UI:SavePosition()
    local point, _, relPoint, x, y = self.frame:GetPoint(1)
    Addon:GetConfig().tournamentPoint = { point = point or "CENTER", relPoint = relPoint or "CENTER", x = floor((x or 0) + 0.5), y = floor((y or 0) + 0.5) }
end

-- The default place is left of the middle, but never so far left that the window leaves a narrow screen (1024x768 used to
-- push 40% of it out of sight, and the place is persisted). A stored place is clamped by the frame itself.
function UI:ApplyPosition()
    local p = Addon:GetConfig().tournamentPoint
    self.frame:ClearAllPoints()
    if type(p) == "table" and p.point then
        self.frame:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
    else
        local screen = (UIParent and UIParent.GetWidth and UIParent:GetWidth()) or 1920
        local x = min(470, max(0, floor(screen / 2) - floor(W / 2) - 16))
        self.frame:SetPoint("CENTER", UIParent, "CENTER", -x, 0)
    end
end

local function FontLine(parent, template, x, y, w, h)
    local fs = parent:CreateFontString(nil, "OVERLAY", template)
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetWidth(w)
    if h then fs:SetHeight(h) end
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    return fs
end

local function RowClick(row) UI:OnRowClick(row) end

function UI:Build()
    local f = CreateFrame("Frame", "ForeverRollTournamentFrame", UIParent, BACKDROP_TPL)
    f:SetSize(W, H)
    f:SetFrameStrata("LOW")
    f:SetMovable(true)
    f:SetClampedToScreen(true) -- a dragged or stored place never leaves the screen
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(frame)
        frame:StopMovingOrSizing()
        UI:SavePosition()
    end)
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
    f:Hide()
    self.frame = f
    if UISpecialFrames then table.insert(UISpecialFrames, "ForeverRollTournamentFrame") end
    self:ApplyPosition()

    self.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    self.title:SetPoint("TOPLEFT", 16, -14)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    close:SetScript("OnClick", function() f:Hide() end) -- the tournament goes on
    self.closeX = close

    -- setup page
    local sp = CreateFrame("Frame", nil, f)
    sp:SetPoint("TOPLEFT", 16, -44)
    sp:SetSize(W - 32, H - 60)
    self.setupPage = sp
    self.hint = FontLine(sp, "GameFontHighlightSmall", 0, 0, 440, 40)
    self.count = FontLine(sp, "GameFontNormal", 0, -46, 440, 16)
    self.rows = {}
    for slot = 1, ROWS do
        local row = CreateFrame("Button", nil, sp)
        row:SetSize(408, ROW_H - 2)
        row:SetPoint("TOPLEFT", 0, -66 - (slot - 1) * ROW_H)
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.text:SetPoint("LEFT", 4, 0)
        row.text:SetWidth(400)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row:SetScript("OnClick", RowClick)
        row:Hide()
        self.rows[slot] = row
    end
    local bar = CreateFrame("Slider", nil, sp)
    bar:SetOrientation("VERTICAL")
    bar:SetSize(12, ROWS * ROW_H - 2)
    bar:SetPoint("TOPLEFT", 418, -66)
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
        if UI.settingBar then return end
        local s = T().setup
        if s then s.offset = floor(value + 0.5) UI:RefreshSetup() end
    end)
    bar:Hide()
    self.bar = bar
    sp:EnableMouseWheel(true)
    sp:SetScript("OnMouseWheel", function(_, delta)
        local s = T().setup
        if s then s.offset = (s.offset or 0) - delta UI:RefreshSetup() end
    end)

    self.nameLbl = FontLine(sp, "GameFontHighlightSmall", 0, -254, 146, 16)
    local nameEdit = CreateFrame("EditBox", nil, sp, "InputBoxTemplate")
    Addon:RegisterFocusBox(nameEdit)
    nameEdit:SetSize(190, 22)
    nameEdit:SetPoint("TOPLEFT", 152, -248)
    nameEdit:SetAutoFocus(false)
    if nameEdit.SetMaxLetters then nameEdit:SetMaxLetters(40) end
    nameEdit:SetScript("OnEnterPressed", function() UI:OnAdd() end)
    nameEdit:SetScript("OnEscapePressed", function(box) box:ClearFocus() end)
    self.nameEdit = nameEdit
    self.addBtn = MakeButton(sp, 70)
    self.addBtn:SetPoint("TOPLEFT", 350, -247)
    self.addBtn:SetScript("OnClick", function() UI:OnAdd() end)

    self.limitLbl = FontLine(sp, "GameFontHighlightSmall", 0, -290, 146, 16)
    local limitEdit = CreateFrame("EditBox", nil, sp, "InputBoxTemplate")
    Addon:RegisterFocusBox(limitEdit)
    limitEdit:SetSize(80, 22)
    limitEdit:SetPoint("TOPLEFT", 152, -284)
    limitEdit:SetAutoFocus(false)
    if limitEdit.SetMaxLetters then limitEdit:SetMaxLetters(7) end
    limitEdit:SetScript("OnTextChanged", function() UI:OnLimitChanged() end)
    limitEdit:SetScript("OnEnterPressed", function(box) box:ClearFocus() end)
    limitEdit:SetScript("OnEscapePressed", function(box) box:ClearFocus() end)
    self.limitEdit = limitEdit
    self.pairBtn = MakeButton(sp, 150)
    self.pairBtn:SetPoint("TOPLEFT", 244, -283)
    self.pairBtn:SetScript("OnClick", function()
        T():SetPairing(T().setup.pairing == "ORDER" and "RANDOM" or "ORDER")
        UI:Refresh()
    end)

    self.msg = FontLine(sp, "GameFontNormalSmall", 0, -320, 440, 32)
    self.goBtn = MakeButton(sp, 150)
    self.goBtn:SetPoint("TOPLEFT", 0, -366)
    self.goBtn:SetScript("OnClick", function() UI:OnStart() end)

    -- running page
    local rp = CreateFrame("Frame", nil, f)
    rp:SetPoint("TOPLEFT", 16, -44)
    rp:SetSize(W - 32, H - 60)
    self.runPage = rp
    self.status = FontLine(rp, "GameFontNormal", 0, 0, 440, 56)
    self.tree = FontLine(rp, "GameFontHighlightSmall", 0, -62, 440, 240)
    self.tree:SetWordWrap(false)
    self.annBtn = MakeButton(rp, 150)
    self.annBtn:SetPoint("TOPLEFT", 0, -310)
    self.annBtn:SetScript("OnClick", function()
        T():Post() -- one message, only on this click
        UI:Refresh()
    end)
    self.restartBtn = MakeButton(rp, 150)
    self.restartBtn:SetPoint("LEFT", self.annBtn, "RIGHT", 8, 0)
    self.restartBtn:SetScript("OnClick", function() UI:OnRestart() end)
    self.woBtn = {}
    for side = 1, 2 do
        local b = MakeButton(rp, 200)
        b:SetPoint("TOPLEFT", 0, -310 - side * 30)
        b:SetScript("OnClick", function() UI:OnWalkover(side) end)
        self.woBtn[side] = b
    end
    self.abortBtn = MakeButton(rp, 150)
    self.abortBtn:SetPoint("TOPLEFT", 0, -400)
    self.abortBtn:SetScript("OnClick", function() UI:OnAbort() end)
    self.newBtn = MakeButton(rp, 150)
    self.newBtn:SetPoint("TOPLEFT", 0, -400)
    self.newBtn:SetScript("OnClick", function() T():Dismiss() UI:Refresh() end)
    rp:Hide()
end

function UI:Show()
    if not self.frame then self:Build() end
    self.frame:Show()
    self:Refresh()
end

function UI:Toggle()
    if self.frame and self.frame:IsShown() then self.frame:Hide() else self:Show() end
end

function UI:RefreshLocale()
    if self.frame then self:Refresh() end
end
