local _, GC = ...

-- The window: a slim, flat panel. Tabs for session and stopwatch, gold per hour, time and total, three flat buttons.
-- The details add a donut chart (money against the most valuable items) with a legend and the list of items.
-- Moved by dragging, shown and hidden by /goldclock.
local UI = {}
GC.UI = UI

local floor, cos, sin, pi, format = math.floor, math.cos, math.sin, math.pi, string.format
local WIDTH, ROW, MAX_ROWS = 236, 14, 10
local TOP_HEIGHT = 92
local CHART_HEIGHT = 92
local WHITE = "Interface\\Buttons\\WHITE8x8"

local ACCENT = { 1, 0.82, 0.30 }
-- money first, then the items by value, the rest in grey
local COLORS = {
    { 1.00, 0.82, 0.30 }, { 0.20, 0.83, 0.60 }, { 0.38, 0.65, 0.98 }, { 0.65, 0.55, 0.98 },
    { 0.96, 0.45, 0.71 }, { 0.98, 0.57, 0.24 },
}
local REST = { 0.58, 0.64, 0.72 }
local EMPTY = { 0.20, 0.22, 0.27 }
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
        if i == 1 then GameTooltip:SetText(line, ACCENT[1], ACCENT[2], ACCENT[3]) else GameTooltip:AddLine(line, 0.9, 0.9, 0.9, true) end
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
    b:SetNormalFontObject("GameFontHighlightSmall")
    b:SetHighlightFontObject("GameFontNormalSmall")
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        self.bg:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.20)
        if tooltip then Tooltip(self, tooltip()) end
    end)
    b:SetScript("OnLeave", function(self)
        self.bg:SetColorTexture(1, 1, 1, 0.06)
        HideTooltip()
    end)
    return b
end

function UI:Which()
    return GC.db.view == "WATCH" and "watch" or "session"
end

local function BuildTab(parent, view, x)
    local tab = FlatButton(parent, 74, 18, function()
        GC.db.view = view
        UI.resetArmed = nil
        UI:Refresh()
    end, function()
        return view == "WATCH" and GC:L("TAB_WATCH") or GC:L("TAB_SESSION"),
            view == "WATCH" and GC:L("TT_WATCH") or GC:L("TT_SESSION"), GC:L("TT_DRAG")
    end)
    tab:SetPoint("TOPLEFT", x, -6)
    tab.bg:SetColorTexture(1, 1, 1, 0)
    tab:SetScript("OnLeave", function(self)
        self.bg:SetColorTexture(1, 1, 1, 0)
        HideTooltip()
    end)
    tab.line = Solid(tab, "OVERLAY", ACCENT[1], ACCENT[2], ACCENT[3], 1)
    tab.line:SetHeight(2)
    tab.line:SetPoint("BOTTOMLEFT", 6, 0)
    tab.line:SetPoint("BOTTOMRIGHT", -6, 0)
    tab:SetText(view == "WATCH" and GC:L("TAB_WATCH") or GC:L("TAB_SESSION"))
    tab.view = view
    return tab
end

function UI:BuildChart(f)
    local chart = CreateFrame("Frame", nil, f)
    chart:SetSize(CHART_R * 2 + DOT, CHART_R * 2 + DOT)
    chart:SetPoint("TOPLEFT", 8, -(TOP_HEIGHT + 2))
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
            dot.pos = pos
            self.dots[#self.dots + 1] = dot
        end
    end
    self.center = Text(chart, "GameFontHighlightSmall", "CENTER")
    self.center:SetPoint("CENTER", chart, "CENTER", 0, 0)
    self.center:SetWidth(34)

    self.legendRows = {}
    for i = 1, LEGEND_ITEMS + 2 do
        local y = -(TOP_HEIGHT + 4 + (i - 1) * ROW)
        local sw = Solid(f, "ARTWORK", 1, 1, 1, 1)
        sw:SetSize(8, 8)
        sw:SetPoint("TOPLEFT", CHART_R * 2 + 22, y - 3)
        local label = Text(f, "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", CHART_R * 2 + 34, y)
        label:SetWidth(WIDTH - CHART_R * 2 - 78)
        local pct = Text(f, "GameFontHighlightSmall", "RIGHT")
        pct:SetPoint("TOPRIGHT", -10, y)
        pct:SetWidth(36)
        self.legendRows[i] = { swatch = sw, label = label, pct = pct }
    end
end

function UI:Build()
    if self.frame then return self.frame end
    local f = CreateFrame("Frame", "GoldClockFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    self.frame = f
    f:SetSize(WIDTH, TOP_HEIGHT)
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

    local close = FlatButton(f, 18, 18, function() UI:SetShown(false) end)
    close:SetPoint("TOPRIGHT", -6, -6)
    close.bg:SetColorTexture(1, 1, 1, 0)
    close:SetScript("OnLeave", function(self) self.bg:SetColorTexture(1, 1, 1, 0) end)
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

    self:BuildChart(f)

    self.rows = {}
    for i = 1, MAX_ROWS + 3 do
        local y = -(TOP_HEIGHT + CHART_HEIGHT + (i - 1) * ROW)
        local left = Text(f, "GameFontHighlightSmall")
        left:SetPoint("TOPLEFT", 10, y)
        left:SetWidth(WIDTH - 112)
        local right = Text(f, "GameFontHighlightSmall", "RIGHT")
        right:SetPoint("TOPRIGHT", -10, y)
        right:SetWidth(98)
        self.rows[i] = { left = left, right = right }
    end

    local acc = 0
    f:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + (elapsed or 0)
        if acc >= 1 then
            acc = 0
            UI:Refresh()
        end
    end)
    return f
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

function UI:ToggleView()
    GC.db.view = GC.db.view == "WATCH" and "SESSION" or "WATCH"
    self.resetArmed = nil
    self:Refresh()
end

function UI:ToggleDetails()
    GC.db.expanded = not GC.db.expanded
    self:Refresh()
end

function UI:OnStart()
    if self:Which() ~= "watch" then return end
    local t = GC:Tracker("watch")
    if t and t.since then GC:PauseWatch() else GC:StartWatch() end
end

-- resetting throws numbers away: the first click asks, the second within three seconds does it
function UI:OnReset()
    if not self.resetArmed or Now() > self.resetArmed then
        self.resetArmed = Now() + 3
        self:Refresh()
        return false
    end
    self.resetArmed = nil
    if self:Which() == "watch" then
        GC:ResetWatch()
        GC:Print(GC:L("RESET_DONE"))
    else
        GC:ResetSession()
        GC:Print(GC:L("SESSION_RESET_DONE"))
    end
    return true
end

local function SourceText(source)
    if source == "AUCTION" then return GC:L("SRC_AUCTION") end
    if source == "VENDOR" then return GC:L("SRC_VENDOR") end
    return "-"
end

-- the parts of the chart: money, the most valuable items, the rest; shares in whole percent that add up to 100
function UI:Segments(r)
    local parts = {}
    if r.money > 0 then parts[#parts + 1] = { label = GC:L("LEGEND_MONEY"), value = r.money } end
    local rest, restCount = 0, 0
    for _, e in ipairs(r.items) do
        if e.value > 0 then
            if #parts < LEGEND_ITEMS + (r.money > 0 and 1 or 0) then
                parts[#parts + 1] = { label = e.name, value = e.value, id = e.id }
            else
                rest, restCount = rest + e.value, restCount + 1
            end
        end
    end
    if rest > 0 then parts[#parts + 1] = { label = GC:L("LEGEND_REST", restCount), value = rest, rest = true } end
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
    for i, p in ipairs(parts) do
        p.color = p.rest and REST or COLORS[(r.money > 0 and i or i + 1)] or REST
        p.from = c
        c = c + p.share
        p.to = c
    end
    parts[#parts].to = 1
    return parts, total
end

function UI:RenderChart(r, visible)
    local parts = visible and self:Segments(r) or {}
    self.segments = parts
    if visible then self.chart:Show() else self.chart:Hide() end
    for _, dot in ipairs(self.dots) do
        local seg
        for i, p in ipairs(parts) do
            if dot.pos < p.to then seg = i break end
        end
        local c = seg and parts[seg].color or EMPTY
        if dot.seg ~= seg or dot.seg == nil then
            dot:SetColorTexture(c[1], c[2], c[3], 1)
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

function UI:Refresh()
    local f = self.frame
    if not f or not GC.db or not f:IsShown() then return end
    local which = self:Which()
    local r = GC:Result(which)
    self.result = r
    for _, tab in ipairs({ self.tabSession, self.tabWatch }) do
        local active = tab.view == GC.db.view or (tab.view == "SESSION" and GC.db.view ~= "WATCH")
        if active then tab.line:Show() else tab.line:Hide() end
        tab:SetText((active and Hex(ACCENT) or "|cff94a3b8") .. (tab.view == "WATCH" and GC:L("TAB_WATCH") or GC:L("TAB_SESSION")) .. "|r")
    end
    self.rate:SetText(Hex(ACCENT) .. GC:L("PER_HOUR", GC:Money(r.perHour)) .. "|r")
    local sub = GC:L("TIME_TOTAL", GC:Duration(r.elapsed), GC:Money(r.total))
    local t = GC:Tracker(which)
    if which == "watch" and t and not t.since then sub = sub .. "  |cff94a3b8" .. GC:L("PAUSED") .. "|r" end
    if GC:IsBusy() then sub = sub .. "  |cfff59e0b" .. GC:L("BUSY_SHORT") .. "|r" end
    self.sub:SetText(sub)

    if which == "watch" then
        self.startBtn:Enable()
        self.startBtn:SetText((t and t.since) and GC:L("BTN_PAUSE") or GC:L("BTN_START"))
        self.startBtn:SetAlpha(1)
    else
        self.startBtn:Disable()
        self.startBtn:SetText(GC:L("BTN_START"))
        self.startBtn:SetAlpha(0.35)
    end
    self.startBtn.enabled = which == "watch"
    local armed = self.resetArmed and Now() <= self.resetArmed
    if not armed then self.resetArmed = nil end
    self.resetBtn:SetText(armed and ("|cfff87171" .. GC:L("BTN_RESET_SURE") .. "|r") or GC:L("BTN_RESET"))
    self.detailsBtn:SetText(GC.db.expanded and GC:L("BTN_LESS") or GC:L("BTN_DETAILS"))

    local expanded = GC.db.expanded and true or false
    self:RenderChart(r, expanded)

    local lines = {}
    if expanded then
        if r.money == 0 and #r.items == 0 then
            lines[#lines + 1] = { "|cff94a3b8" .. GC:L("NOTHING") .. "|r", "" }
        else
            lines[#lines + 1] = { Hex(COLORS[1]) .. GC:L("RAW_MONEY") .. "|r", GC:Money(r.money) }
            local shown = 0
            for _, e in ipairs(r.items) do
                if #lines >= MAX_ROWS then break end
                shown = shown + 1
                local icon = e.icon and ("|T" .. tostring(e.icon) .. ":12:12:0:0:64:64:5:59:5:59|t ") or ""
                local right = e.unit and (GC:Money(e.value) .. " |cff64748b" .. SourceText(e.source) .. "|r") or "|cff64748b-|r"
                lines[#lines + 1] = { icon .. GC:L("ITEM_LINE", e.link or e.name, e.count), right }
            end
            if shown < #r.items then
                lines[#lines + 1] = { "|cff94a3b8" .. GC:L("MORE", #r.items - shown) .. "|r", "" }
            end
            if r.noValue > 0 then
                lines[#lines + 1] = { "|cff94a3b8" .. GC:L("NO_VALUE", r.noValue) .. "|r", "" }
            end
        end
        if GC:IsBusy() then
            lines[#lines + 1] = { "|cfff59e0b" .. GC:L("BUSY") .. "|r", "" }
        end
    end
    for i, row in ipairs(self.rows) do
        local l = lines[i]
        if l then
            row.left:SetText(l[1])
            row.right:SetText(l[2])
            row.left:Show()
            row.right:Show()
        else
            row.left:SetText("")
            row.right:SetText("")
            row.left:Hide()
            row.right:Hide()
        end
    end
    self.lines = lines
    local height = TOP_HEIGHT
    if expanded then height = TOP_HEIGHT + CHART_HEIGHT + #lines * ROW + 6 end
    f:SetHeight(height)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- /goldclock, /gclock
-- ---------------------------------------------------------------------------------------------------------------------
local function Slash(msg)
    if not GC.db or not GC.started then return end
    UI:Build()
    local cmd = string.lower((tostring(msg or ""):gsub("^%s+", ""):gsub("%s+$", "")))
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
        if UI:Which() == "watch" then
            GC:ResetWatch()
            GC:Print(GC:L("RESET_DONE"))
        else
            GC:ResetSession()
            GC:Print(GC:L("SESSION_RESET_DONE"))
        end
    elseif cmd == "details" then
        UI:ToggleDetails()
    elseif cmd == "session" then
        GC.db.view = "SESSION"
        UI:Refresh()
    elseif cmd == "watch" then
        GC.db.view = "WATCH"
        UI:Refresh()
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
