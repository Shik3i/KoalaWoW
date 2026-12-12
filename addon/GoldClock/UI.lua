local _, GC = ...

-- The window: a slim, flat panel. Tabs for session, stopwatch and history; gold per hour, time and total; three flat
-- buttons; an optional goal bar. The details add a donut chart (loot money, quest money, junk, the most valuable
-- items) with a legend, and a table of what was picked up with the value of one piece and the total, so that many
-- cheap items can be seen to beat one expensive item. The history lists the best zones and the recent runs.
-- Moved by dragging, shown and hidden by /goldclock.
local UI = {}
GC.UI = UI

local floor, cos, sin, pi, format = math.floor, math.cos, math.sin, math.pi, string.format
local WIDTH, ROW, MAX_ROWS = 280, 14, 12
local HEAD = 92
local GOAL_H = 22
local CHART_HEIGHT = 104
local EACH_W, TOTAL_W = 64, 72
local LEFT_W = WIDTH - 20 - EACH_W - TOTAL_W - 8
local NOTE_HEIGHT = 26
local WHITE = "Interface\\Buttons\\WHITE8x8"
local BEST_ZONES, RECENT_RUNS = 5, 8

local ACCENT = { 1, 0.82, 0.30 }
-- loot money, quest money, junk, then the items by value, the rest in grey
local LOOT_COLOR = { 1.00, 0.82, 0.30 }
local QUEST_COLOR = { 0.98, 0.57, 0.24 }
local JUNK_COLOR = { 0.62, 0.62, 0.62 }
local ITEM_COLORS = { { 0.20, 0.83, 0.60 }, { 0.38, 0.65, 0.98 }, { 0.65, 0.55, 0.98 }, { 0.96, 0.45, 0.71 } }
local REST = { 0.45, 0.52, 0.62 }
local EMPTY = { 0.20, 0.22, 0.27 }
local AUCTION_HEX = "|cff7dd3fc"
local GREY = "|cff94a3b8"
local LEGEND_ITEMS = 4 -- items of their own in the chart; the others are "rest"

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

function UI:Which()
    return GC.db.view == "WATCH" and "watch" or "session"
end

function UI:IsHistory()
    return GC.db.view == "HISTORY"
end

local TAB_TEXT = { SESSION = "TAB_SESSION", WATCH = "TAB_WATCH", HISTORY = "TAB_HISTORY" }
local TAB_TT = { SESSION = "TT_SESSION", WATCH = "TT_WATCH" }

local function BuildTab(parent, view, x)
    local tab = FlatButton(parent, 74, 18, function()
        GC.db.view = view
        UI.resetArmed = nil
        UI:Refresh()
    end, function()
        return GC:L(TAB_TEXT[view]), TAB_TT[view] and GC:L(TAB_TT[view]) or nil, GC:L("TT_DRAG")
    end)
    tab:SetPoint("TOPLEFT", x, -6)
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
    for i = 1, LEGEND_ITEMS + 4 do
        local y = -(4 + (i - 1) * ROW)
        local sw = Solid(chart, "ARTWORK", 1, 1, 1, 1)
        sw:SetSize(8, 8)
        sw:SetPoint("TOPLEFT", body, "TOPLEFT", CHART_R * 2 + 22, y - 3)
        local label = Text(chart, "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", body, "TOPLEFT", CHART_R * 2 + 34, y)
        label:SetWidth(WIDTH - CHART_R * 2 - 78)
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
    f:SetSize(WIDTH, HEAD)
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

    self.tabSession = BuildTab(f, "SESSION", 6)
    self.tabWatch = BuildTab(f, "WATCH", 82)
    self.tabHistory = BuildTab(f, "HISTORY", 158)
    self.tabs = { self.tabSession, self.tabWatch, self.tabHistory }

    local close = FlatButton(f, 18, 18, function() UI:SetShown(false) end)
    close:SetPoint("TOPRIGHT", -6, -6)
    close.idleAlpha = 0
    close.bg:SetColorTexture(1, 1, 1, 0)
    close:SetText("x")
    self.closeBtn = close

    local sep = Solid(f, "ARTWORK", 1, 1, 1, 0.08)
    sep:SetHeight(1)
    sep:SetPoint("TOPLEFT", 6, -26)
    sep:SetPoint("TOPRIGHT", -6, -26)

    self.rate = Text(f, "GameFontNormalLarge")
    self.rate:SetPoint("TOPLEFT", 10, -32)
    self.rate:SetWidth(WIDTH - 20)

    self.sub = Text(f, "GameFontDisableSmall")
    self.sub:SetPoint("TOPLEFT", 10, -52)
    self.sub:SetWidth(WIDTH - 20)

    local bw = floor((WIDTH - 12 - 8) / 3)
    self.startBtn = FlatButton(f, bw, 18, function() UI:OnStart() end)
    self.startBtn:SetPoint("TOPLEFT", 6, -68)
    self.resetBtn = FlatButton(f, bw, 18, function() UI:OnReset() end)
    self.resetBtn:SetPoint("LEFT", self.startBtn, "RIGHT", 4, 0)
    self.detailsBtn = FlatButton(f, bw, 18, function() UI:ToggleDetails() end)
    self.detailsBtn:SetPoint("LEFT", self.resetBtn, "RIGHT", 4, 0)

    -- the goal: a line and a thin bar under the buttons
    self.goalText = Text(f, "GameFontHighlightSmall")
    self.goalText:SetPoint("TOPLEFT", 10, -(HEAD - 2))
    self.goalText:SetWidth(WIDTH - 20)
    self.goalBg = Solid(f, "ARTWORK", 1, 1, 1, 0.08)
    self.goalBg:SetSize(WIDTH - 20, 4)
    self.goalBg:SetPoint("TOPLEFT", 10, -(HEAD + 12))
    self.goalBar = Solid(f, "OVERLAY", ACCENT[1], ACCENT[2], ACCENT[3], 0.9)
    self.goalBar:SetSize(1, 4)
    self.goalBar:SetPoint("TOPLEFT", self.goalBg, "TOPLEFT", 0, 0)

    -- everything below the head hangs on the body, which moves down when the goal is shown
    local body = CreateFrame("Frame", nil, f)
    body:SetSize(WIDTH, 10)
    body:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -HEAD)
    self.body = body
    self:BuildChart(body)

    -- the table: what | each | total
    self.rows = {}
    for i = 1, MAX_ROWS + 4 do
        local left = Text(body, "GameFontHighlightSmall")
        left:SetWidth(LEFT_W)
        local each = Text(body, "GameFontHighlightSmall", "RIGHT")
        each:SetWidth(EACH_W)
        local total = Text(body, "GameFontHighlightSmall", "RIGHT")
        total:SetWidth(TOTAL_W)
        self.rows[i] = { left = left, each = each, total = total }
    end
    self:PlaceRows(CHART_HEIGHT)
    self.note = body:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    self.note:SetJustifyH("LEFT")
    self.note:SetWidth(WIDTH - 20)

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

-- the rows start below the chart, or at the top of the body when there is none (the history)
function UI:PlaceRows(top)
    if self.rowsTop == top then return end
    self.rowsTop = top
    for i, row in ipairs(self.rows) do
        local y = -(top + (i - 1) * ROW)
        row.left:ClearAllPoints()
        row.left:SetPoint("TOPLEFT", self.body, "TOPLEFT", 10, y)
        row.each:ClearAllPoints()
        row.each:SetPoint("TOPRIGHT", self.body, "TOPRIGHT", -(10 + TOTAL_W + 4), y)
        row.total:ClearAllPoints()
        row.total:SetPoint("TOPRIGHT", self.body, "TOPRIGHT", -10, y)
    end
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

function UI:ToggleDetails()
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
    elseif self:Which() == "watch" then
        local e = GC:ResetWatch()
        if e then
            GC:Print(GC:L("RUN_SAVED", GC:Money(e.total), GC:Duration(e.secs), GC:Money(e.perHour), e.zone))
        else
            GC:Print(GC:L("RUN_TOO_SHORT"))
        end
    else
        GC:ResetSession()
        GC:Print(GC:L("SESSION_RESET_DONE"))
    end
    return true
end

-- the parts of the chart: money, junk, the most valuable items, the rest; whole percent that add up to 100
function UI:Segments(r)
    local parts = {}
    if r.lootMoney > 0 then parts[#parts + 1] = { label = GC:L("LEGEND_LOOT"), value = r.lootMoney, color = LOOT_COLOR } end
    if r.questMoney > 0 then parts[#parts + 1] = { label = GC:L("LEGEND_QUEST"), value = r.questMoney, color = QUEST_COLOR } end
    if r.junkValue > 0 then parts[#parts + 1] = { label = GC:L("LEGEND_JUNK"), value = r.junkValue, color = JUNK_COLOR, junk = true } end
    local rest, restCount, items = 0, 0, 0
    for _, e in ipairs(r.items) do
        if e.value > 0 then
            if items < LEGEND_ITEMS then
                items = items + 1
                parts[#parts + 1] = { label = e.name, value = e.value, id = e.id, color = ITEM_COLORS[items] }
            else
                rest, restCount = rest + e.value, restCount + 1
            end
        end
    end
    if rest > 0 then parts[#parts + 1] = { label = GC:L("LEGEND_REST", restCount), value = rest, rest = true, color = REST } end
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

-- the table of a session or stopwatch: { what, each, total }; a line with only "what" spans the whole width
function UI:ResultLines(r)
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
        if #lines >= MAX_ROWS then break end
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

function UI:HistoryLines()
    local lines = {}
    local zones = GC:BestZones(BEST_ZONES)
    if #zones == 0 then
        lines[1] = { GREY .. GC:L("HIST_EMPTY") .. "|r" }
        return lines
    end
    lines[#lines + 1] = { GREY .. GC:L("HIST_BEST") .. "|r", GREY .. GC:L("HIST_RUNS") .. "|r", GREY .. GC:L("HIST_AVG") .. "|r", header = true }
    for _, z in ipairs(zones) do
        lines[#lines + 1] = { z.zone, tostring(z.runs), Hex(ACCENT) .. GC:Money(z.perHour) .. "|r", zone = z }
    end
    lines[#lines + 1] = { GREY .. GC:L("HIST_RECENT") .. "|r", GREY .. GC:L("HIST_TIME") .. "|r", GREY .. "/ h|r", header = true }
    for _, e in ipairs(GC:RecentRuns(RECENT_RUNS)) do
        local when = date and date(GC:L("DATE_FMT"), e.at) or ""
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
    if history then
        local zones = GC:BestZones(1)
        local best = zones[1]
        self.rate:SetText(best and (Hex(ACCENT) .. GC:L("PER_HOUR", GC:Money(best.perHour)) .. "|r  " .. GREY .. best.zone .. "|r") or (GREY .. "-|r"))
        local n, total, secs = 0, 0, 0
        for _, e in ipairs(GC.db.history) do
            n, total, secs = n + 1, total + (tonumber(e.total) or 0), secs + (tonumber(e.secs) or 0)
        end
        self.sub:SetText(GC:L("HIST_SUB", n, GC:Money(total), GC:Duration(secs)))
        Usable(self.startBtn, false)
        self.startBtn:SetText(GC:L("BTN_START"))
        Usable(self.resetBtn, n > 0)
        self.resetBtn:SetText(armed and ("|cfff87171" .. GC:L("BTN_RESET_SURE") .. "|r") or GC:L("BTN_CLEAR"))
        Usable(self.detailsBtn, false)
        self.detailsBtn:SetText(GC:L("BTN_DETAILS"))
        return
    end
    -- below a minute a rate says nothing
    self.rate:SetText(Hex(ACCENT) .. GC:L("PER_HOUR", r.elapsed >= 60 and GC:Money(r.perHour) or "-") .. "|r")
    local sub = GC:L("TIME_TOTAL", GC:Duration(r.elapsed), GC:Money(r.total))
    local t = GC:Tracker(which)
    if which == "watch" and t and not t.since then sub = sub .. "  " .. GREY .. GC:L("PAUSED") .. "|r" end
    if t and GC:IsIdle(t) then sub = sub .. "  " .. GREY .. GC:L("IDLE") .. "|r" end
    if GC:IsBusy() then sub = sub .. "  |cfff59e0b" .. GC:L("BUSY_SHORT") .. "|r" end
    self.sub:SetText(sub)
    Usable(self.startBtn, which == "watch")
    self.startBtn:SetText((which == "watch" and t and t.since) and GC:L("BTN_PAUSE") or GC:L("BTN_START"))
    Usable(self.resetBtn, true)
    local label = which == "watch" and GC:L("BTN_FINISH") or GC:L("BTN_RESET")
    self.resetBtn:SetText(armed and ("|cfff87171" .. GC:L("BTN_RESET_SURE") .. "|r") or label)
    Usable(self.detailsBtn, true)
    self.detailsBtn:SetText(GC.db.expanded and GC:L("BTN_LESS") or GC:L("BTN_DETAILS"))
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
    local text
    if reached then
        text = "|cff34d399" .. GC:L("GOAL_DONE", GC:Money(GC.db.goal)) .. "|r"
    else
        text = GC:L("GOAL_LINE", GC:Money(GC.db.goal), floor(share * 100))
        if left then text = text .. GREY .. GC:L("GOAL_LEFT", GC:Duration(left)) .. "|r" end
    end
    self.goalText:SetText(text)
    self.goalBar:SetWidth(math.max(1, floor((WIDTH - 20) * share + 0.5)))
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
    local r = GC:Result(which)
    self.result = r
    self:RenderHead(r, which, history)
    local top = HEAD + self:RenderGoal(r, history)
    if self.bodyTop ~= top then
        self.bodyTop = top
        self.body:ClearAllPoints()
        self.body:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -top)
    end

    local expanded = (GC.db.expanded and not history) and true or false
    self:RenderChart(r, expanded)

    local lines, note = {}, false
    if history then
        self:PlaceRows(2)
        lines = self:HistoryLines()
    elseif expanded then
        self:PlaceRows(CHART_HEIGHT)
        lines, note = self:ResultLines(r)
    end
    if not history and GC:IsBusy() and expanded then
        lines[#lines + 1] = { "|cfff59e0b" .. GC:L("BUSY") .. "|r" }
    end
    for i, row in ipairs(self.rows) do
        local l = lines[i]
        if l then
            local wide = l[2] == nil and l[3] == nil
            row.left:SetWidth(wide and (WIDTH - 20) or LEFT_W)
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
    if history then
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
    f:SetHeight(height)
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
        if UI:Which() == "watch" and not UI:IsHistory() then
            local e = GC:ResetWatch()
            GC:Print(e and GC:L("RUN_SAVED", GC:Money(e.total), GC:Duration(e.secs), GC:Money(e.perHour), e.zone) or GC:L("RUN_TOO_SHORT"))
        else
            GC:ResetSession()
            GC:Print(GC:L("SESSION_RESET_DONE"))
        end
    elseif cmd == "details" then
        UI:ToggleDetails()
    elseif cmd == "session" or cmd == "watch" or cmd == "history" then
        GC.db.view = cmd == "watch" and "WATCH" or cmd == "history" and "HISTORY" or "SESSION"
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
    elseif cmd == "lock" then
        GC.db.locked = true
        GC:Print(GC:L("LOCKED"))
    elseif cmd == "unlock" then
        GC.db.locked = false
        GC:Print(GC:L("UNLOCKED"))
    elseif cmd == "report" then
        GC:Report()
    else
        GC:Print(GC:L("SLASH_HELP"))
    end
end

SLASH_GOLDCLOCK1 = "/goldclock"
SLASH_GOLDCLOCK2 = "/gclock"
SlashCmdList["GOLDCLOCK"] = Slash
UI.Slash = Slash
