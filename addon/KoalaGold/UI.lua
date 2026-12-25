local _, GC = ...

-- The window: a slim, flat panel. Tabs for session, stopwatch and history; gold per hour, time and total; three flat
-- buttons; an optional goal bar. The details add a donut chart (loot money, quest money, junk, the most valuable
-- items) with a legend, and a table of what was picked up with the value of one piece and the total, so that many
-- cheap items can be seen to beat one expensive item. The history lists the best zones and the recent runs.
-- Moved by dragging, sized by the grip at the bottom right: the width reflows everything, the height is the most the
-- details and the history may take (they grow and shrink with their content up to it). Shown and hidden by /goldclock.
local UI = {}
GC.UI = UI

local floor, cos, sin, pi, format = math.floor, math.cos, math.sin, math.pi, string.format
local WIDTH, ROW, MAX_ROWS = 280, 14, 12
local MIN_W, MAX_W, MAX_H = 260, 520, 900
local HEAD, HEAD_SHORT = 92, 72 -- with and without the status line
local GOAL_H = 22
local CHART_HEIGHT = 104
local NOTE_HEIGHT = 26
UI.MIN_W, UI.MAX_W, UI.MAX_H, UI.DEFAULT_W = MIN_W, MAX_W, MAX_H, WIDTH
local WHITE = "Interface\\Buttons\\WHITE8x8"
local BEST_ZONES, RECENT_RUNS = 5, 8

local ACCENT = { 1, 0.82, 0.30 }
-- loot money, quest money, junk, then the items by value, the rest in grey
local LOOT_COLOR = { 1.00, 0.82, 0.30 }
local QUEST_COLOR = { 0.98, 0.57, 0.24 }
local JUNK_COLOR = { 0.62, 0.62, 0.62 }
local ITEMS_COLOR = { 0.20, 0.83, 0.60 }
local EMPTY = { 0.20, 0.22, 0.27 }
local AUCTION_HEX = "|cff7dd3fc"
local GREY = "|cff94a3b8"
local LEGEND_ROWS = 4 -- the chart has four kinds: loot money, quest money, items, junk

-- the donut: rings of small squares, each coloured by the segment its angle falls into
local DOT = 5
local RINGS = { { 21, 36 }, { 26, 46 }, { 31, 54 }, { 36, 64 } }
local CHART_R = 38

local function Now()
    return GetTime and GetTime() or 0
end

local function Hex(c)
    return format("|cff%02x%02x%02x", floor(c[1] * 255), floor(c[2] * 255), floor(c[3] * 255))
end

local function Tooltip(owner, ...)
    if not GameTooltip then return end
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    for i = 1, select("#", ...) do
        local line = select(i, ...)
        if line == nil then
            -- skipped
        elseif i == 1 then GameTooltip:SetText(line, ACCENT[1], ACCENT[2], ACCENT[3]) else GameTooltip:AddLine(line, 0.9, 0.9, 0.9, true) end
    end
    GameTooltip:Show()
end

local function HideTooltip()
    if GameTooltip then GameTooltip:Hide() end
end

local function Text(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local function Solid(parent, layer, r, g, b, a)
    local t = parent:CreateTexture(nil, layer or "ARTWORK")
    t:SetColorTexture(r, g, b, a or 1)
    return t
end

-- a flat button: faint fill, accent on hover, text in the middle
local function FlatButton(parent, width, height, onClick, tooltip)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, height)
    b.bg = Solid(b, "BACKGROUND", 1, 1, 1, 0.06)
    b.bg:SetAllPoints(b)
    b.idleAlpha = 0.06
    b:SetNormalFontObject("GameFontHighlightSmall")
    b:SetHighlightFontObject("GameFontNormalSmall")
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        self.bg:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.20)
        if tooltip then Tooltip(self, tooltip()) end
    end)
    b:SetScript("OnLeave", function(self)
        self.bg:SetColorTexture(1, 1, 1, self.idleAlpha)
        HideTooltip()
    end)
    return b
end

local function Usable(b, on)
    if on then b:Enable() b:SetAlpha(1) else b:Disable() b:SetAlpha(0.35) end
    b.usable = on
end

-- only the buttons that do something are shown; they share the line
function UI:PlaceButtons(list)
    local key = #list .. ":" .. self.width .. ":" .. self.head
    for _, b in ipairs(list) do key = key .. (b == self.startBtn and "s" or b == self.resetBtn and "r" or "d") end
    if self.buttonsKey == key then return end
    self.buttonsKey = key
    local all = { self.startBtn, self.resetBtn, self.detailsBtn }
    for _, b in ipairs(all) do b:Hide() b.usable = false end
    local n = #list
    local bw = floor((self.width - 12 - 4 * (n - 1)) / n)
    for i, b in ipairs(list) do
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 6 + (i - 1) * (bw + 4), -(self.head - 24))
        b:SetWidth(bw)
        Usable(b, true)
        b:Show()
    end
end

function UI:Which()
    return GC:ViewTracker()
end

function UI:IsHistory()
    return GC.db.view == "HISTORY"
end

local TAB_TEXT = { SESSION = "TAB_SESSION", WATCH = "TAB_WATCH", INSTANCE = "TAB_INSTANCE", HISTORY = "TAB_HISTORY" }
local TAB_TT = { SESSION = "TT_SESSION", WATCH = "TT_WATCH", INSTANCE = "TT_INSTANCE" }

local function BuildTab(parent, view)
    local tab = FlatButton(parent, 74, 18, function()
        GC.db.view = view
        UI.settingsOpen = nil
        UI.resetArmed = nil
        UI:Refresh()
    end, function()
        return GC:L(TAB_TEXT[view]), TAB_TT[view] and GC:L(TAB_TT[view]) or nil, GC:L("TT_DRAG")
    end)
    tab.idleAlpha = 0
    tab.bg:SetColorTexture(1, 1, 1, 0)
    tab.line = Solid(tab, "OVERLAY", ACCENT[1], ACCENT[2], ACCENT[3], 1)
    tab.line:SetHeight(2)
    tab.line:SetPoint("BOTTOMLEFT", 6, 0)
    tab.line:SetPoint("BOTTOMRIGHT", -6, 0)
    tab:SetText(GC:L(TAB_TEXT[view]))
    tab.view = view
    return tab
end

function UI:BuildChart(body)
    local chart = CreateFrame("Frame", nil, body)
    chart:SetSize(CHART_R * 2 + DOT, CHART_R * 2 + DOT)
    chart:SetPoint("TOPLEFT", body, "TOPLEFT", 8, -2)
    self.chart = chart
    self.dots = {}
    for _, ring in ipairs(RINGS) do
        local radius, n = ring[1], ring[2]
        for i = 0, n - 1 do
            -- from the top, clockwise; the position along the circle is 0..1
            local pos = (i + 0.5) / n
            local angle = pi / 2 - pos * 2 * pi
            local dot = chart:CreateTexture(nil, "ARTWORK")
            dot:SetSize(DOT, DOT)
            dot:SetPoint("CENTER", chart, "CENTER", floor(cos(angle) * radius + 0.5), floor(sin(angle) * radius + 0.5))
            dot:SetColorTexture(EMPTY[1], EMPTY[2], EMPTY[3], 1)
            dot.c = EMPTY
            dot.pos = pos
            self.dots[#self.dots + 1] = dot
        end
    end
    chart:Hide()
    self.chartShown = false
    self.center = Text(chart, "GameFontHighlightSmall", "CENTER")
    self.center:SetPoint("CENTER", chart, "CENTER", 0, 0)
    self.center:SetWidth(34)

    self.legendRows = {}
    for i = 1, LEGEND_ROWS do
        local y = -(4 + (i - 1) * ROW)
        local sw = Solid(chart, "ARTWORK", 1, 1, 1, 1)
        sw:SetSize(8, 8)
        sw:SetPoint("TOPLEFT", body, "TOPLEFT", CHART_R * 2 + 22, y - 3)
        local label = Text(chart, "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", body, "TOPLEFT", CHART_R * 2 + 34, y)
        local pct = Text(chart, "GameFontHighlightSmall", "RIGHT")
        pct:SetPoint("TOPRIGHT", body, "TOPRIGHT", -10, y)
        pct:SetWidth(36)
        self.legendRows[i] = { swatch = sw, label = label, pct = pct }
    end
end

function UI:Build()
    if self.frame then return self.frame end
    local f = CreateFrame("Frame", "GoldClockFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    self.frame = f
    f:SetSize(self:Width(), HEAD)
    f:SetResizable(true)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 } })
        f:SetBackdropColor(0.035, 0.04, 0.055, 0.90)
        f:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.35)
    end
    f:SetScript("OnDragStart", function(frame)
        if not GC.db.locked then frame:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(frame)
        frame:StopMovingOrSizing()
        local point, _, relPoint, x, y = frame:GetPoint(1)
        GC.db.point = { point or "CENTER", relPoint or "CENTER", floor((x or 0) + 0.5), floor((y or 0) + 0.5) }
    end)
    f:SetScript("OnHide", function() UI:StopSizing() end)

    self.tabSession = BuildTab(f, "SESSION")
    self.tabWatch = BuildTab(f, "WATCH")
    self.tabInstance = BuildTab(f, "INSTANCE")
    self.tabHistory = BuildTab(f, "HISTORY")
    self.tabs = { self.tabSession, self.tabWatch, self.tabInstance, self.tabHistory }

    local close = FlatButton(f, 18, 18, function() UI:SetShown(false) end)
    close:SetPoint("TOPRIGHT", -6, -6)
    close.idleAlpha = 0
    close.bg:SetColorTexture(1, 1, 1, 0)
    close:SetText("x")
    self.closeBtn = close

    local gear = FlatButton(f, 18, 18, function() UI:ToggleSettings() end)
    gear:SetPoint("RIGHT", close, "LEFT", -2, 0)
    gear.idleAlpha = 0
    gear.bg:SetColorTexture(1, 1, 1, 0)
    gear.icon = gear:CreateTexture(nil, "ARTWORK")
    gear.icon:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
    gear.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    gear.icon:SetSize(12, 12)
    gear.icon:SetPoint("CENTER", gear, "CENTER", 0, 0)
    gear.icon:SetDesaturated(true)
    self.gearBtn = gear

    local sep = Solid(f, "ARTWORK", 1, 1, 1, 0.08)
    sep:SetHeight(1)
    sep:SetPoint("TOPLEFT", 6, -26)
    sep:SetPoint("TOPRIGHT", -6, -26)

    self.rate = Text(f, "GameFontNormalLarge")
    self.rate:SetPoint("TOPLEFT", 10, -32)

    self.sub = Text(f, "GameFontDisableSmall")
    self.sub:SetPoint("TOPLEFT", 10, -52)

    self.startBtn = FlatButton(f, 80, 18, function() UI:OnStart() end)
    self.resetBtn = FlatButton(f, 80, 18, function() UI:OnReset() end)
    self.detailsBtn = FlatButton(f, 80, 18, function() UI:ToggleDetails() end)
    self.head = HEAD

    -- the goal: a line and a thin bar under the buttons
    self.goalText = Text(f, "GameFontHighlightSmall")
    self.goalBg = Solid(f, "ARTWORK", 1, 1, 1, 0.08)
    self.goalBg:SetHeight(4)
    self.goalBar = Solid(f, "OVERLAY", ACCENT[1], ACCENT[2], ACCENT[3], 0.9)
    self.goalBar:SetSize(1, 4)
    self.goalBar:SetPoint("TOPLEFT", self.goalBg, "TOPLEFT", 0, 0)

    -- everything below the head hangs on the body, which moves down when the goal is shown
    local body = CreateFrame("Frame", nil, f)
    body:SetSize(self:Width(), 10)
    body:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -HEAD)
    self.body = body
    self:BuildChart(body)

    -- the table: what | each | total; rows are made when first needed
    self.rows = {}
    self:EnsureRows(MAX_ROWS + 4)
    self.note = body:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    self.note:SetJustifyH("LEFT")

    -- the grip: drag to size, right click for the default size
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(14, 14)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetFrameLevel((f.GetFrameLevel and f:GetFrameLevel() or 1) + 5)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:RegisterForClicks("RightButtonUp")
    grip:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" and not GC.db.locked then UI:StartSizing() end
    end)
    grip:SetScript("OnMouseUp", function() UI:StopSizing() end)
    grip:SetScript("OnClick", function() UI:ResetSize() end)
    self.grip = grip
    f:SetScript("OnSizeChanged", function(_, w) UI:OnSized(w) end)
    self:Layout(self:Width())
    self:PlaceRows(CHART_HEIGHT)

    -- one redraw per second for the clock, and at most one per frame for the events (a bag update, money, item data)
    local acc = 0
    f:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + (elapsed or 0)
        if acc >= 1 or UI.dirty then
            acc = 0
            UI:Refresh()
        end
    end)
    return f
end

function UI:EnsureRows(n)
    for i = #self.rows + 1, n do
        local left = Text(self.body, "GameFontHighlightSmall")
        local each = Text(self.body, "GameFontHighlightSmall", "RIGHT")
        local total = Text(self.body, "GameFontHighlightSmall", "RIGHT")
        left:Hide() each:Hide() total:Hide()
        self.rows[i] = { left = left, each = each, total = total }
        self.rowsW = nil -- placed on the next PlaceRows
    end
end

-- the rows start below the chart, or at the top of the body when there is none (the history)
function UI:PlaceRows(top)
    if self.rowsTop == top and self.rowsW == self.width then return end
    self.rowsTop, self.rowsW = top, self.width
    for i, row in ipairs(self.rows) do
        local y = -(top + (i - 1) * ROW)
        row.left:ClearAllPoints()
        row.left:SetPoint("TOPLEFT", self.body, "TOPLEFT", 10, y)
        row.each:ClearAllPoints()
        row.each:SetPoint("TOPRIGHT", self.body, "TOPRIGHT", -(10 + self.totalW + 4), y)
        row.each:SetWidth(self.eachW)
        row.total:ClearAllPoints()
        row.total:SetPoint("TOPRIGHT", self.body, "TOPRIGHT", -10, y)
        row.total:SetWidth(self.totalW)
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- size
-- ---------------------------------------------------------------------------------------------------------------------
local function Clamp(v, lo, hi)
    v = tonumber(v)
    if not v then return nil end
    return math.max(lo, math.min(hi, floor(v + 0.5)))
end

function UI:Width()
    return Clamp(GC.db and GC.db.width, MIN_W, MAX_W) or WIDTH
end

-- everything that depends on the width
function UI:Layout(w)
    w = Clamp(w, MIN_W, MAX_W) or WIDTH
    if self.width == w then return end
    self.width = w
    local inner = w - 20
    self.eachW = floor(w * 0.23)
    self.totalW = floor(w * 0.26)
    self.leftW = inner - self.eachW - self.totalW - 8
    self.inner = inner
    -- three tabs and the close button share the top line
    local tw = math.min(74, floor((w - 56) / #self.tabs) - 2)
    for i, tab in ipairs(self.tabs) do
        tab:SetWidth(tw)
        tab:ClearAllPoints()
        tab:SetPoint("TOPLEFT", 6 + (i - 1) * (tw + 2), -6)
    end
    self.rate:SetWidth(inner)
    self.sub:SetWidth(inner)
    self.buttonsKey = nil -- placed on the next refresh
    self.goalText:SetWidth(inner)
    self.goalBg:SetWidth(inner)
    if self.goalShare then self.goalBar:SetWidth(math.max(1, floor(inner * self.goalShare + 0.5))) end
    self.body:SetWidth(w)
    for _, row in ipairs(self.legendRows) do row.label:SetWidth(w - CHART_R * 2 - 78) end
    self.note:SetWidth(inner)
    if self.setButtons then
        for _, b in ipairs(self.setButtons) do b:SetWidth(inner) end
        self.setExample:SetWidth(inner)
        self.setHint:SetWidth(inner)
    end
    if self.rowsTop then self:PlaceRows(self.rowsTop) end
end

-- the details and the history may be sized in height too; the head alone only in width
function UI:SetBounds(minH, maxH)
    local f = self.frame
    if self.boundsMin == minH and self.boundsMax == maxH then return end
    self.boundsMin, self.boundsMax = minH, maxH
    if f.SetResizeBounds then
        f:SetResizeBounds(MIN_W, minH, MAX_W, maxH)
    else
        if f.SetMinResize then f:SetMinResize(MIN_W, minH) end
        if f.SetMaxResize then f:SetMaxResize(MAX_W, maxH) end
    end
end

function UI:StartSizing()
    self.sizing = true
    self.frame:StartSizing("BOTTOMRIGHT")
end

function UI:OnSized(w)
    self:Layout(w)
    if self.sizing then self:Refresh() end
end

local function SavePoint(frame)
    local point, _, relPoint, x, y = frame:GetPoint(1)
    GC.db.point = { point or "CENTER", relPoint or "CENTER", floor((x or 0) + 0.5), floor((y or 0) + 0.5) }
end

function UI:StopSizing()
    if not self.sizing then return end
    local f = self.frame
    f:StopMovingOrSizing()
    self.sizing = nil
    GC.db.width = Clamp(f:GetWidth(), MIN_W, MAX_W)
    if self.tall then GC.db.height = Clamp(f:GetHeight(), self.boundsMin or 60, MAX_H) end
    SavePoint(f)
    self:Layout(GC.db.width)
    self:Refresh()
end

function UI:ResetSize()
    GC.db.width, GC.db.height = nil, nil
    self.frame:SetWidth(WIDTH)
    self:Layout(WIDTH)
    self:Refresh()
end

function UI:Init()
    if not GC.db then return end
    local f = self:Build()
    f:ClearAllPoints()
    local p = GC.db.point
    if type(p) == "table" and type(p[1]) == "string" then
        f:SetPoint(p[1], UIParent, p[2] or p[1], tonumber(p[3]) or 0, tonumber(p[4]) or 0)
    else
        f:SetPoint("TOP", UIParent, "TOP", 0, -140)
    end
    if GC.db.shown then f:Show() else f:Hide() end
    self:Refresh()
end

function UI:SetShown(on)
    GC.db.shown = on and true or false
    if not self.frame then return end
    if on then
        self.frame:Show()
        self:Refresh()
    else
        self.frame:Hide()
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- settings: one flat button per setting, a click switches it on to the next value
-- ---------------------------------------------------------------------------------------------------------------------
local SET_BUTTON_H, SET_GAP = 18, 3
local SETTINGS_HEIGHT = 7 * (SET_BUTTON_H + SET_GAP) + 2 * ROW + 10

function UI:ToggleSettings()
    self.settingsOpen = not self.settingsOpen or nil
    self.resetArmed = nil
    self:Refresh()
end

function UI:CycleCoins()
    local list, cur = GC.COIN_STYLES, GC.db.coins
    local nxt = list[1]
    for i, s in ipairs(list) do
        if s == cur then nxt = list[i % #list + 1] end
    end
    GC.db.coins = nxt
    self:Refresh()
end

function UI:BuildSettings()
    if self.settingsFrame then return end
    local s = CreateFrame("Frame", nil, self.body)
    s:SetPoint("TOPLEFT", self.body, "TOPLEFT", 0, 0)
    s:SetSize(self.width, SETTINGS_HEIGHT)
    self.settingsFrame = s
    local actions = {
        function() UI:CycleCoins() end,
        function() GC.db.showSilver = not GC.db.showSilver UI:Refresh() end,
        function() GC.db.showCopper = not GC.db.showCopper UI:Refresh() end,
        function() GC:SetIdlePause(not GC.db.idlePause) end,
        function() GC.db.locked = not GC.db.locked UI:Refresh() end,
        function() GC.db.craft = (GC.db.craft == false) UI:Refresh() end,
        function() GC:SetTsmEnabled(not GC:TsmEnabled()) UI:Refresh() end,
    }
    self.setButtons = {}
    for i, fn in ipairs(actions) do
        local b = FlatButton(s, self.inner, SET_BUTTON_H, fn)
        b:SetPoint("TOPLEFT", s, "TOPLEFT", 10, -(4 + (i - 1) * (SET_BUTTON_H + SET_GAP)))
        self.setButtons[i] = b
    end
    local y = -(4 + #actions * (SET_BUTTON_H + SET_GAP) + 2)
    self.setExample = Text(s, "GameFontHighlightSmall")
    self.setExample:SetPoint("TOPLEFT", s, "TOPLEFT", 10, y)
    self.setExample:SetWidth(self.inner)
    self.setHint = Text(s, "GameFontDisableSmall")
    self.setHint:SetPoint("TOPLEFT", s, "TOPLEFT", 10, y - ROW)
    self.setHint:SetWidth(self.inner)
end

function UI:RenderSettings(open)
    if not open then
        if self.settingsFrame then self.settingsFrame:Hide() end
        return 0
    end
    self:BuildSettings()
    local db, b = GC.db, self.setButtons
    local function Line(key, value) return GC:L(key) .. ":  " .. Hex(ACCENT) .. value .. "|r" end
    b[1]:SetText(Line("SET_COINS", GC:L("COINS_" .. (db.coins or "COLOR"))))
    b[2]:SetText(Line("SET_SILVER", GC:L(db.showSilver ~= false and "SET_SHOWN" or "SET_HIDDEN")))
    local copperOn = db.showSilver ~= false and db.showCopper ~= false
    b[3]:SetText(Line("SET_COPPER", GC:L(copperOn and "SET_SHOWN" or "SET_HIDDEN")))
    Usable(b[3], db.showSilver ~= false) -- without silver there is no copper either
    b[4]:SetText(Line("SET_IDLE", GC:L(db.idlePause and "SET_ON" or "SET_OFF")))
    b[5]:SetText(Line("SET_LOCK", GC:L(db.locked and "SET_ON" or "SET_OFF")))
    b[6]:SetText(Line("SET_CRAFT", GC:L(db.craft ~= false and "SET_ON" or "SET_OFF")))
    b[7]:SetText(Line("SET_TSM", GC:L(GC:TsmEnabled() and "SET_ON" or "SET_OFF")))
    self.setExample:SetText(GC:L("SET_EXAMPLE", GC:Money(1234567) .. "   " .. GC:Money(4567) .. "   " .. GC:Money(89)))
    self.setHint:SetText(GC:L("SET_GOAL_HINT"))
    self.settingsFrame:Show()
    return SETTINGS_HEIGHT
end

function UI:ToggleDetails()
    self.settingsOpen = nil
    GC.db.expanded = not GC.db.expanded
    self:Refresh()
end

function UI:OnStart()
    if GC.db.view ~= "WATCH" then return end
    local t = GC:Tracker("watch")
    if t and t.since then GC:PauseWatch() else GC:StartWatch() end
end

-- throwing numbers away: the first click asks, the second within three seconds does it
function UI:OnReset()
    if not self.resetArmed or Now() > self.resetArmed then
        self.resetArmed = Now() + 3
        self:Refresh()
        return false
    end
    self.resetArmed = nil
    if self:IsHistory() then
        GC:ClearHistory()
        GC:Print(GC:L("HIST_CLEARED"))
    elseif self:Which() ~= "session" then
        UI.FinishRun(self:Which())
    else
        GC:ResetSession()
        GC:Print(GC:L("SESSION_RESET_DONE"))
    end
    return true
end

-- finishes the stopwatch or the instance run and says so; inside an instance a new run begins at once
function UI.FinishRun(which)
    local e = GC:FinishRun(which)
    if e then
        GC:Print(GC:L("RUN_SAVED", GC:Money(e.total), GC:Duration(e.secs), GC:Money(e.perHour), e.zone))
    else
        GC:Print(GC:L("RUN_TOO_SHORT"))
    end
    if which == "instance" then GC:CheckInstance() end
    return e
end

-- the parts of the chart: money, junk, the most valuable items, the rest; whole percent that add up to 100
function UI:Segments(r)
    local parts = {}
    if r.lootMoney > 0 then parts[#parts + 1] = { label = GC:L("LEGEND_LOOT"), value = r.lootMoney, color = LOOT_COLOR } end
    if r.questMoney > 0 then parts[#parts + 1] = { label = GC:L("LEGEND_QUEST"), value = r.questMoney, color = QUEST_COLOR } end
    -- where the gold came from, by kind: the single items are in the table below
    if r.itemValue > 0 then parts[#parts + 1] = { label = GC:L("LEGEND_ITEMS"), value = r.itemValue, color = ITEMS_COLOR, items = true } end
    if r.junkValue > 0 then parts[#parts + 1] = { label = GC:L("LEGEND_JUNK"), value = r.junkValue, color = JUNK_COLOR, junk = true } end
    local total = 0
    for _, p in ipairs(parts) do total = total + p.value end
    if total <= 0 then return {}, 0 end
    -- largest remainder: the shown percentages always add up to 100
    local sum, order = 0, {}
    for i, p in ipairs(parts) do
        local exact = p.value * 100 / total
        p.pct = floor(exact)
        p.frac = exact - p.pct
        p.share = p.value / total
        sum = sum + p.pct
        order[i] = p
    end
    table.sort(order, function(a, b) return a.frac > b.frac end)
    for i = 1, 100 - sum do order[i].pct = order[i].pct + 1 end
    local c = 0
    for _, p in ipairs(parts) do
        p.from = c
        c = c + p.share
        p.to = c
    end
    parts[#parts].to = 1
    return parts, total
end

function UI:RenderChart(r, visible)
    if not visible and not self.chartShown then return end -- closed and already empty: nothing to draw
    self.chartShown = visible
    local parts = visible and self:Segments(r) or {}
    self.segments = parts
    if visible then self.chart:Show() else self.chart:Hide() end
    for _, dot in ipairs(self.dots) do
        local seg
        for i, p in ipairs(parts) do
            if dot.pos < p.to then seg = i break end
        end
        local c = seg and parts[seg].color or EMPTY
        if dot.c ~= c then
            dot:SetColorTexture(c[1], c[2], c[3], 1)
            dot.c = c
        end
        dot.seg = seg or 0
    end
    self.center:SetText(visible and #parts > 0 and (GC:Money(r.total):gsub(" .*$", "")) or "")
    for i, row in ipairs(self.legendRows) do
        local p = parts[i]
        if visible and p then
            row.swatch:SetColorTexture(p.color[1], p.color[2], p.color[3], 1)
            row.label:SetText(p.label)
            row.pct:SetText(GC:L("SHARE", p.pct))
            row.swatch:Show() row.label:Show() row.pct:Show()
        else
            row.label:SetText("")
            row.pct:SetText("")
            row.swatch:Hide() row.label:Hide() row.pct:Hide()
        end
    end
end

-- events only mark the window; the next frame draws it once, however many events came
function UI:RequestRefresh()
    self.dirty = true
end

-- the table of a session or stopwatch: { what, each, total }; a line with only "what" spans the whole width.
-- At most cap lines before "+N more".
function UI:ResultLines(r, cap)
    cap = cap or MAX_ROWS
    local lines = {}
    if r.money == 0 and #r.items == 0 and #r.junk == 0 then
        lines[#lines + 1] = { GREY .. GC:L("NOTHING") .. "|r" }
        return lines, false
    end
    lines[#lines + 1] = { GREY .. GC:L("COL_ITEM") .. "|r", GREY .. GC:L("COL_EACH") .. "|r", GREY .. GC:L("COL_TOTAL") .. "|r", header = true }
    if r.lootMoney > 0 or r.questMoney == 0 then
        lines[#lines + 1] = { Hex(LOOT_COLOR) .. GC:L("LEGEND_LOOT") .. "|r", "", GC:Money(r.lootMoney), money = "LOOT" }
    end
    if r.questMoney > 0 then
        lines[#lines + 1] = { Hex(QUEST_COLOR) .. GC:L("LEGEND_QUEST") .. "|r", "", GC:Money(r.questMoney), money = "QUEST" }
    end
    if r.junkCount > 0 then
        lines[#lines + 1] = { Hex(JUNK_COLOR) .. GC:L("JUNK", r.junkCount) .. "|r", "", GC:Money(r.junkValue), junk = true }
    end
    local shown = 0
    for _, e in ipairs(r.items) do
        if #lines >= cap then break end
        shown = shown + 1
        local icon = e.icon and ("|T" .. tostring(e.icon) .. ":12:12:0:0:64:64:5:59:5:59|t ") or ""
        local auction = e.source == "AUCTION"
        local each = e.unit and ((auction and AUCTION_HEX or "") .. GC:Money(e.unit) .. (auction and "|r" or "")) or "|cff64748b-|r"
        lines[#lines + 1] = { icon .. GC:L("ITEM_LINE", e.link or e.name, e.count), each, e.unit and GC:Money(e.value) or "|cff64748b-|r", item = e }
    end
    if shown < #r.items then
        lines[#lines + 1] = { GREY .. GC:L("MORE", #r.items - shown) .. "|r" }
    end
    if r.noValue > 0 then
        lines[#lines + 1] = { GREY .. GC:L("NO_VALUE", r.noValue) .. "|r" }
    end
    return lines, #r.items > 0
end

-- room: how many lines fit (nil: the default of 5 zones and 8 runs)
function UI:HistoryLines(room)
    local lines = {}
    local nZones, nRuns = BEST_ZONES, RECENT_RUNS
    if room then
        nZones = math.max(1, math.min(BEST_ZONES, floor((room - 2) / 2)))
        nRuns = math.max(0, room - 2 - nZones)
    end
    local zones = GC:BestZones(nZones)
    if #zones == 0 then
        lines[1] = { GREY .. GC:L("HIST_EMPTY") .. "|r" }
        return lines
    end
    lines[#lines + 1] = { GREY .. GC:L("HIST_BEST") .. "|r", GREY .. GC:L("HIST_RUNS") .. "|r", GREY .. GC:L("HIST_AVG") .. "|r", header = true }
    for _, z in ipairs(zones) do
        lines[#lines + 1] = { z.zone, tostring(z.runs), Hex(ACCENT) .. GC:Money(z.perHour) .. "|r", zone = z }
    end
    if nRuns == 0 then return lines end
    lines[#lines + 1] = { GREY .. GC:L("HIST_RECENT") .. "|r", GREY .. GC:L("HIST_TIME") .. "|r", GREY .. "/ h|r", header = true }
    for _, e in ipairs(GC:RecentRuns(nRuns)) do
        -- a saved entry without a readable time still lists; date() raises on anything but a number
        local when, at = "", tonumber(e.at)
        if date and at then
            local ok, text = pcall(date, GC:L("DATE_FMT"), at)
            if ok and type(text) == "string" then when = text end
        end
        lines[#lines + 1] = { GREY .. when .. "|r  " .. tostring(e.zone), GC:Duration(e.secs), GC:Money(e.perHour), run = e }
    end
    return lines
end

function UI:RenderHead(r, which, history)
    for _, tab in ipairs(self.tabs) do
        local active = tab.view == GC.db.view or (tab.view == "SESSION" and not TAB_TEXT[GC.db.view])
        if active then tab.line:Show() else tab.line:Hide() end
        tab:SetText((active and Hex(ACCENT) or GREY) .. GC:L(TAB_TEXT[tab.view]) .. "|r")
    end
    local armed = self.resetArmed and Now() <= self.resetArmed
    if not armed then self.resetArmed = nil end
    local sure = "|cfff87171" .. GC:L("BTN_RESET_SURE") .. "|r"
    local sub, buttons
    if history then
        local zones = GC:BestZones(1)
        local best = zones[1]
        self.rate:SetText(best and (Hex(ACCENT) .. GC:L("PER_HOUR", GC:Money(best.perHour)) .. "|r  " .. GREY .. best.zone .. "|r") or (GREY .. "-|r"))
        local n, total, secs = 0, 0, 0
        for _, e in ipairs(GC.db.history) do
            -- one damaged entry (a hand-edited or half-written file) must not take the whole head down
            if type(e) == "table" then
                n, total, secs = n + 1, total + (tonumber(e.total) or 0), secs + (tonumber(e.secs) or 0)
            end
        end
        sub = n > 0 and GC:L("HIST_SUB", n, GC:Money(total), GC:Duration(secs)) or ""
        self.resetBtn:SetText(armed and sure or GC:L("BTN_CLEAR"))
        buttons = n > 0 and { self.resetBtn } or {}
    else
        -- the rate and the total on one line; below a minute a rate says nothing
        self.rate:SetText(Hex(ACCENT) .. GC:L("PER_HOUR", r.elapsed >= 60 and GC:Money(r.perHour) or "-") .. "|r"
            .. GREY .. "  ·  |r" .. GC:Money(r.total))
        -- the status line: the time only for the stopwatch and an instance run (a session's time is just how long
        -- you are online)
        local t = GC:Tracker(which)
        local parts = {}
        if which == "watch" then
            parts[1] = GC:Duration(r.elapsed)
            if t and not t.since then parts[#parts + 1] = GREY .. GC:L("PAUSED") .. "|r" end
            if t and GC:IsIdle(t) then parts[#parts + 1] = GREY .. GC:L("IDLE") .. "|r" end
        elseif which == "instance" then
            if t then
                parts[1] = tostring(t.name) .. GREY .. "  ·  |r" .. GC:Duration(r.elapsed)
                if not t.since then parts[#parts + 1] = GREY .. GC:L("INST_OUTSIDE") .. "|r" end
            else
                parts[1] = GREY .. GC:L("INST_NONE") .. "|r"
            end
        end
        if GC:IsBusy() then parts[#parts + 1] = "|cfff59e0b" .. GC:L("BUSY_SHORT") .. "|r" end
        sub = table.concat(parts, "  ")
        self.startBtn:SetText((which == "watch" and t and t.since) and GC:L("BTN_PAUSE") or GC:L("BTN_START"))
        self.resetBtn:SetText(armed and sure or (which == "session" and GC:L("BTN_RESET") or GC:L("BTN_FINISH")))
        self.detailsBtn:SetText(GC.db.expanded and GC:L("BTN_LESS") or GC:L("BTN_DETAILS"))
        if which == "watch" then
            buttons = { self.startBtn, self.resetBtn, self.detailsBtn }
        elseif which == "instance" and not t then
            buttons = {}
        else
            buttons = { self.resetBtn, self.detailsBtn }
        end
    end
    self.sub:SetText(sub)
    if sub ~= "" then self.sub:Show() else self.sub:Hide() end
    -- without a status line the buttons move up; without buttons the head ends below the rate
    if #buttons == 0 then
        self.head = sub ~= "" and HEAD - 22 or HEAD_SHORT - 22
    else
        self.head = sub ~= "" and HEAD or HEAD_SHORT
    end
    self:PlaceButtons(buttons)
end

-- the goal line and bar; returns the height they take
function UI:RenderGoal(r, history)
    local share, left, reached = nil, nil, nil
    if not history then share, left, reached = GC:GoalProgress(r) end
    if not share then
        self.goalText:Hide() self.goalBg:Hide() self.goalBar:Hide()
        self.goalShare = nil
        return 0
    end
    self.goalText:ClearAllPoints()
    self.goalText:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 10, -(self.head - 2))
    self.goalBg:ClearAllPoints()
    self.goalBg:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 10, -(self.head + 12))
    local text
    if reached then
        text = "|cff34d399" .. GC:L("GOAL_DONE", GC:Money(GC.db.goal)) .. "|r"
    else
        text = GC:L("GOAL_LINE", GC:Money(GC.db.goal), floor(share * 100))
        if left then text = text .. GREY .. GC:L("GOAL_LEFT", GC:Duration(left)) .. "|r" end
    end
    self.goalText:SetText(text)
    self.goalBar:SetWidth(math.max(1, floor(self.inner * share + 0.5)))
    self.goalShare = share
    self.goalText:Show() self.goalBg:Show() self.goalBar:Show()
    return GOAL_H
end

function UI:Refresh()
    local f = self.frame
    if not f or not GC.db or not f:IsShown() then return end
    self.dirty = nil
    self.refreshes = (self.refreshes or 0) + 1
    local history = self:IsHistory()
    local which = self:Which()
    -- the history tab draws its own lists and reads no total: valuing every item and sorting it twice once a second
    -- would be work for nothing
    local r = history and GC:Result("") or GC:Result(which)
    self.result = r
    self:RenderHead(r, which, history)
    local top = self.head + self:RenderGoal(r, history)
    if self.bodyTop ~= top then
        self.bodyTop = top
        self.body:ClearAllPoints()
        self.body:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -top)
    end

    local settings = self.settingsOpen and true or false
    if settings then history = false end
    local expanded = (GC.db.expanded and not history and not settings) and true or false
    self:RenderChart(r, expanded)
    local settingsHeight = self:RenderSettings(settings)
    if self.gearBtn then self.gearBtn.icon:SetDesaturated(not settings) end

    -- the most lines the height allows: the height being dragged, else the one saved, else the defaults
    local tall = history or expanded
    self.tall = tall
    local busy = not history and expanded and GC:IsBusy()
    local limit = self.sizing and f:GetHeight() or tonumber(GC.db.height)
    local room
    if tall and limit then
        local reserve = top + (history and 2 or CHART_HEIGHT) + 6
        if expanded and #r.items > 0 then reserve = reserve + NOTE_HEIGHT end
        room = math.max(3, floor((limit - reserve) / ROW))
    end
    local lines, note = {}, false
    if history then
        self:PlaceRows(2)
        lines = self:HistoryLines(room)
    elseif expanded then
        self:PlaceRows(CHART_HEIGHT)
        local cap = room and (room - 1 - (r.noValue > 0 and 1 or 0) - (busy and 1 or 0)) or MAX_ROWS
        lines, note = self:ResultLines(r, math.max(2, cap))
    end
    if busy then
        lines[#lines + 1] = { "|cfff59e0b" .. GC:L("BUSY") .. "|r" }
    end
    self:EnsureRows(#lines)
    self:PlaceRows(self.rowsTop or 2)
    for i, row in ipairs(self.rows) do
        local l = lines[i]
        if l then
            local wide = l[2] == nil and l[3] == nil
            row.left:SetWidth(wide and self.inner or self.leftW)
            row.left:SetText(l[1])
            row.each:SetText(l[2] or "")
            row.total:SetText(l[3] or "")
            row.left:Show() row.each:Show() row.total:Show()
        else
            row.left:SetText("")
            row.each:SetText("")
            row.total:SetText("")
            row.left:Hide() row.each:Hide() row.total:Hide()
        end
    end
    self.lines = lines
    local height = top
    if settings then
        height = top + settingsHeight
    elseif history then
        height = top + 2 + #lines * ROW + 6
    elseif expanded then
        height = top + CHART_HEIGHT + #lines * ROW + 6
    end
    if note then
        self.note:ClearAllPoints()
        self.note:SetPoint("TOPLEFT", self.body, "TOPLEFT", 10, -(height - top))
        self.note:SetText(GC:L("SRC_NOTE"))
        self.note:Show()
        height = height + NOTE_HEIGHT
    else
        self.note:Hide()
    end
    self.contentHeight = height
    if tall then
        self:SetBounds(top + (history and 2 or CHART_HEIGHT + NOTE_HEIGHT) + 3 * ROW + 6, MAX_H)
    else
        self:SetBounds(height, height) -- the head alone or the settings: only the width can be dragged
    end
    if self.grip then
        if GC.db.locked then self.grip:Hide() else self.grip:Show() end
    end
    if not self.sizing then f:SetHeight(height) end -- while dragging the mouse decides
end

-- ---------------------------------------------------------------------------------------------------------------------
-- /goldclock, /gclock
-- ---------------------------------------------------------------------------------------------------------------------
local function Slash(msg)
    if not GC.db or not GC.started then return end
    UI:Build()
    local raw = (tostring(msg or ""):gsub("^%s+", ""):gsub("%s+$", ""))
    local cmd, arg = raw:match("^(%S*)%s*(.-)$")
    cmd = string.lower(cmd or "")
    if cmd == "" then
        UI:SetShown(not GC.db.shown)
    elseif cmd == "show" then
        UI:SetShown(true)
    elseif cmd == "hide" then
        UI:SetShown(false)
    elseif cmd == "start" then
        GC.db.view = "WATCH"
        GC:StartWatch()
        UI:SetShown(true)
    elseif cmd == "pause" or cmd == "stop" then
        GC:PauseWatch()
    elseif cmd == "reset" then
        if UI:Which() ~= "session" and not UI:IsHistory() then
            UI.FinishRun(UI:Which())
        else
            GC:ResetSession()
            GC:Print(GC:L("SESSION_RESET_DONE"))
        end
    elseif cmd == "details" then
        UI:ToggleDetails()
    elseif cmd == "session" or cmd == "watch" or cmd == "instance" or cmd == "history" then
        GC.db.view = string.upper(cmd)
        UI:SetShown(true)
    elseif cmd == "goal" then
        local low = string.lower(arg or "")
        if low == "off" or low == "aus" or low == "0" then
            GC:SetGoal(nil)
            GC:Print(GC:L("GOAL_OFF"))
        else
            local copper = GC.ParseMoney(arg)
            if copper then
                GC:SetGoal(copper)
                GC:Print(GC:L("GOAL_SET", GC:Money(copper)))
            else
                GC:Print(GC:L("GOAL_USAGE"))
            end
        end
    elseif cmd == "idle" then
        local low = string.lower(arg or "")
        local on
        if low == "on" or low == "an" then on = true
        elseif low == "off" or low == "aus" then on = false
        else on = not GC.db.idlePause end
        GC:SetIdlePause(on)
        GC:Print(on and GC:L("IDLE_ON") or GC:L("IDLE_OFF"))
    elseif cmd == "settings" or cmd == "options" or cmd == "config" then
        UI.settingsOpen = true
        UI:SetShown(true)
        UI:Refresh()
    elseif cmd == "coins" then
        local low = string.lower(arg or "")
        local style = (low == "icon" or low == "icons" or low == "symbol" or low == "symbole") and "ICON"
            or (low == "letters" or low == "plain" or low == "buchstaben") and "PLAIN"
            or (low == "color" or low == "colour" or low == "farbig") and "COLOR"
        if style then GC.db.coins = style UI:Refresh() else UI:CycleCoins() end
        GC:Print(GC:L("COINS_SET", GC:L("COINS_" .. GC.db.coins)))
    elseif cmd == "silver" or cmd == "copper" then
        local key = cmd == "silver" and "showSilver" or "showCopper"
        GC.db[key] = not GC.db[key]
        UI:Refresh()
        GC:Print(GC:L(cmd == "silver" and "SET_SILVER" or "SET_COPPER") .. ": " .. GC:L(GC.db[key] and "SET_SHOWN" or "SET_HIDDEN"))
    elseif cmd == "lock" then
        GC.db.locked = true
        GC:Print(GC:L("LOCKED"))
    elseif cmd == "unlock" then
        GC.db.locked = false
        GC:Print(GC:L("UNLOCKED"))
    elseif cmd == "merchant" or cmd == "haendler" then
        local low = string.lower(arg or "")
        local on
        if low == "on" or low == "an" then on = true
        elseif low == "off" or low == "aus" then on = false
        else on = GC.db.merchantProfit == false end -- no argument: switch it
        GC.db.merchantProfit = on
        GC:Print(GC:L(on and "MERCHANT_ON" or "MERCHANT_OFF"))
    elseif cmd == "craft" then
        GC:CraftCommand(arg)
    elseif cmd == "tsm" then
        local low = string.lower(arg or "")
        local on
        if low == "on" or low == "an" then on = true
        elseif low == "off" or low == "aus" then on = false
        else on = not GC:TsmEnabled() end
        GC:SetTsmEnabled(on)
        GC:Print(GC:L(on and "CRAFT_TSM_ON" or "CRAFT_TSM_OFF"))
    elseif cmd == "report" then
        GC:Report()
    elseif cmd == "status" then
        GC:Status()
    else
        GC:Print(GC:L("SLASH_HELP"))
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- at a merchant: what an item it sells brings when bought here at its price and sold at the auction house, after the
-- house's cut. Read only: no price is changed, nothing is bought.
-- ---------------------------------------------------------------------------------------------------------------------
local MERCHANT_TTL = 20 -- seconds a looked-up price stays valid (the tooltip runs on every hover)
local MERCHANT_SOURCE = { TSM = "TSM", TSMAVG = "TSM", AUCTIONATOR = "Auctionator", AUCTIONEER = "Auctioneer" }
local MERCHANT_ACCENT, MERCHANT_GREEN, MERCHANT_RED = "|cffffd24d", "|cff4ade80", "|cfff87171"
-- the price of the merchant slot that holds this item, per piece: the modern client answers through C_MerchantFrame, the
-- classic one through GetMerchantItemInfo, and a slot sells a stack of `quantity` for `price`
local function MerchantSlotCost(id)
    local count = GetMerchantNumItems and tonumber(GetMerchantNumItems()) or 0
    for i = 1, count or 0 do
        local link = GetMerchantItemLink and GetMerchantItemLink(i)
        local slotId = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
        if slotId == id then
            local price, qty
            if _G.C_MerchantFrame and type(_G.C_MerchantFrame.GetItemInfo) == "function" then
                local ok, info = pcall(_G.C_MerchantFrame.GetItemInfo, i)
                if ok and type(info) == "table" then price, qty = info.price, info.quantity end
            end
            if not price and GetMerchantItemInfo then
                local ok, _, _, p, q = pcall(GetMerchantItemInfo, i)
                if ok then price, qty = p, q end
            end
            price, qty = tonumber(price), tonumber(qty) or 1
            if price and price > 0 then
                return floor(price / (qty > 0 and qty or 1))
            end
            return nil
        end
    end
    return nil
end

-- the price addon answer is the slow part, so that one is kept for a few seconds. The slot price is looked up every
-- time: two merchants sell the same item at different prices, and a cached purchase price would show the other
-- merchant's margin.
local marketCache, marketCacheCount = {}, 0
local MARKET_CACHE_MAX = 400

local function MarketValueCached(self, id, now)
    local hit = marketCache[id]
    if hit and now - hit.at < MERCHANT_TTL then return hit.price, hit.key end
    local price, key = self:MarketValue(id)
    if marketCacheCount >= MARKET_CACHE_MAX then
        marketCache, marketCacheCount = {}, 0
    end
    marketCacheCount = marketCacheCount + 1
    marketCache[id] = { at = now, price = price, key = key }
    return price, key
end

-- buy price here, sale price at the house less the cut, profit and the margin in percent; nil when the hovered item is
-- not something this merchant sells
function GC:MerchantProfit(id)
    id = tonumber(id)
    if not id or id <= 0 then return nil end
    if not (self.db and self.db.merchantProfit ~= false) then return nil end
    if not (_G.MerchantFrame and type(_G.MerchantFrame.IsShown) == "function" and _G.MerchantFrame:IsShown()) then
        return nil
    end
    local cost = MerchantSlotCost(id)
    if not cost then return nil end
    local now = GetTime and GetTime() or 0
    local auction, key = MarketValueCached(self, id, now)
    if not auction then return { cost = cost } end
    local cut = self:CraftCut()
    local net = auction - floor(auction * cut / 100)
    local profit = net - cost
    return { cost = cost, auction = auction, net = net, cut = cut, profit = profit,
        pct = floor(profit / cost * 100 + 0.5), key = key }
end

-- the three lines on the tooltip: what it costs, what the sale leaves after the cut, and the margin
function GC:MerchantTooltip(tip)
    if not tip or type(tip.GetItem) ~= "function" or type(tip.AddLine) ~= "function" then return false end
    local ok, _, link = pcall(tip.GetItem, tip)
    local id = ok and type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
    if not id then return false end
    local r = self:MerchantProfit(id)
    if not r then return false end
    tip:AddLine(" ")
    tip:AddLine(MERCHANT_ACCENT .. self:L("MERCHANT_TITLE") .. "|r", 1, 1, 1, false)
    tip:AddLine(GREY .. self:L("MERCHANT_BUY", self:Money(r.cost)) .. "|r", 1, 1, 1, false)
    if not r.net then
        tip:AddLine(GREY .. self:L("MERCHANT_NOPRICE") .. "|r", 1, 1, 1, true)
        return true
    end
    local src = MERCHANT_SOURCE[r.key] or r.key or "?"
    tip:AddLine(self:L("MERCHANT_NET", r.cut, self:Money(r.net), src), 1, 1, 1, true)
    if r.profit >= 0 then
        tip:AddLine(MERCHANT_GREEN .. self:L("MERCHANT_PROFIT", self:Money(r.profit), r.pct) .. "|r", 1, 1, 1, false)
    else
        tip:AddLine(MERCHANT_RED .. self:L("MERCHANT_LOSS", self:Money(-r.profit), -r.pct) .. "|r", 1, 1, 1, false)
    end
    return true
end

if GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", function(tip) GC:MerchantTooltip(tip) end)
end

SLASH_GOLDCLOCK1 = "/goldclock"
SLASH_GOLDCLOCK2 = "/gclock"
SlashCmdList["GOLDCLOCK"] = Slash
-- the addon is called Koala Gold now: the old slash stays, the new ones come along
SLASH_KOALAGOLD1 = "/koalagold"
SLASH_KOALAGOLD2 = "/kg"
SlashCmdList["KOALAGOLD"] = Slash
UI.Slash = Slash
