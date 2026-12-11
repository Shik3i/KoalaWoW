local _, Addon = ...

local tinsert, ipairs, tostring = table.insert, ipairs, tostring
local strlower, format = string.lower, string.format
local max, ceil = math.max, math.ceil

local HistoryUI = {
    frame = nil,
    activeTab = "RUNS", -- RUNS | CUSTOM | STATS
    selectedRunId = nil,
    selectedCustomId = nil,
    searchText = "",
    qualityFilter = -1, -- -1 = ALL
    typeFilter = "ALL", -- ALL | NEED | GREED | DE | PASSED | DIRECT
    leftRows = {},
    rightRows = {},
}
Addon.HistoryUI = HistoryUI

local BACKDROP_TPL = BackdropTemplateMixin and "BackdropTemplate" or nil

local ROLL_TAG_COLORS = {
    NEED = "|cff38bdf8",
    GREED = "|cfffbbf24",
    DE = "|cffc084fc",
    PASS = "|cff94a3b8",
    DIRECT = "|cff34d399",
}

local function GetRollLabel(rollType)
    if rollType == "NEED" then return Addon:L("ROLL_NEED")
    elseif rollType == "GREED" then return Addon:L("ROLL_GREED")
    elseif rollType == "DE" then return Addon:L("ROLL_DE")
    elseif rollType == "PASS" then return Addon:L("ROLL_PASS")
    elseif rollType == "DIRECT" then return Addon:L("ROLL_DIRECT_LOOT")
    elseif rollType == "PASSED" then return Addon:L("ROLL_ALL_PASSED")
    end
    return "?"
end

local function GetTypeFilterLabel(t)
    if t == "ALL" then return Addon:L("HIST_ALL_TYPES") end
    return GetRollLabel(t)
end

-- right click on a run (left list) or an entry (right list): pin / delete. A small own popup instead of the
-- Blizzard dropdown (no taint, same on both clients). Delete can be undone.
local function MenuClose()
    local m = HistoryUI.menu
    if m then
        m:Hide()
        m.catcher:Hide()
    end
end

local function MenuPick(btn)
    local fn = btn.action
    MenuClose()
    if fn then fn() end
end

function HistoryUI:ShowMenu(owner, items)
    if not self.menu then
        local catcher = CreateFrame("Button", nil, UIParent)
        catcher:SetAllPoints(UIParent)
        catcher:SetFrameStrata("FULLSCREEN")
        catcher:SetScript("OnClick", MenuClose)
        catcher:Hide()
        local m = CreateFrame("Frame", nil, UIParent, BACKDROP_TPL)
        m:SetSize(160, 8 + 3 * 24)
        m:SetFrameStrata("FULLSCREEN_DIALOG")
        if m.SetBackdrop then
            m:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", tile = false, edgeSize = 1 })
            m:SetBackdropColor(0.05, 0.07, 0.11, 0.98)
            m:SetBackdropBorderColor(0.24, 0.34, 0.48, 0.95)
        end
        m.catcher = catcher
        m.buttons = {}
        for i = 1, 3 do
            local b = CreateFrame("Button", nil, m, "UIPanelButtonTemplate")
            b:SetSize(148, 22)
            b:SetPoint("TOPLEFT", 6, -4 - (i - 1) * 24)
            b:SetScript("OnClick", MenuPick)
            m.buttons[i] = b
        end
        m:Hide()
        self.menu = m
    end
    local m = self.menu
    for i, b in ipairs(m.buttons) do
        local it = items[i]
        if it then
            b:SetText(it.label)
            b.action = it.action
            b:Show()
        else
            b.action = nil
            b:Hide()
        end
    end
    m:SetHeight(8 + #items * 24)
    m:ClearAllPoints()
    local x, y = 0, 0
    if GetCursorPosition then
        x, y = GetCursorPosition()
    end
    local scale = (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
    m:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (x or 0) / scale, (y or 0) / scale)
    m.catcher:Show()
    m:Show()
end

local function RunMenu(run)
    HistoryUI:ShowMenu(nil, {
        { label = Addon:L(run.pinned and "HIST_UNPIN" or "HIST_PIN"), action = function() Addon.History:SetRunPinned(run, not run.pinned) end },
        { label = Addon:L("HIST_DELETE_RUN"), action = function() Addon.History:DeleteRun(run) Addon:Print(Addon:L("HIST_DELETED_UNDO")) end },
    })
end

local function EntryMenu(run, entry)
    HistoryUI:ShowMenu(nil, {
        { label = Addon:L(entry.pinned and "HIST_UNPIN" or "HIST_PIN"), action = function() Addon.History:SetEntryPinned(entry, not entry.pinned) end },
        { label = Addon:L("HIST_DELETE_ENTRY"), action = function() Addon.History:DeleteEntry(run, entry) Addon:Print(Addon:L("HIST_DELETED_UNDO")) end },
    })
end

local function LeftRowMouseUp(row, button)
    if button == "RightButton" and row.run then RunMenu(row.run) end
end

local function RightRowMouseUp(row, button)
    if button == "RightButton" and row.entry and row.run then EntryMenu(row.run, row.entry) end
end

function HistoryUI:Toggle()
    if not self.frame then self:Initialize() end
    if self.frame:IsShown() then
        self.frame:Hide()
    else
        self.frame:Show() -- Refresh does nothing while the frame is hidden
        self:Refresh()
    end
end

function HistoryUI:ClearPool(pool)
    for _, row in ipairs(pool) do
        row.run, row.entry = nil, nil -- a reused row must not act on what it showed before
        row:Hide()
    end
end

function HistoryUI:GetOrCreateLeftRow(idx)
    if self.leftRows[idx] then
        return self.leftRows[idx]
    end
    local btn = CreateFrame("Button", nil, self.leftContent, BACKDROP_TPL)
    btn:SetSize(212, 44)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:SetScript("OnMouseUp", LeftRowMouseUp)
    if btn.SetBackdrop then
        btn:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            tile = false, edgeSize = 1,
        })
    end
    local t1 = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    t1:SetPoint("TOPLEFT", 8, -6)
    t1:SetPoint("RIGHT", -8, 0)
    t1:SetJustifyH("LEFT")
    t1:SetWordWrap(false)
    btn.title = t1

    local t2 = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t2:SetPoint("TOPLEFT", t1, "BOTTOMLEFT", 0, -3)
    t2:SetPoint("RIGHT", -8, 0)
    t2:SetJustifyH("LEFT")
    t2:SetWordWrap(false)
    btn.sub = t2

    self.leftRows[idx] = btn
    return btn
end

function HistoryUI:GetOrCreateRightRow(idx)
    if self.rightRows[idx] then
        return self.rightRows[idx]
    end
    local row = CreateFrame("Frame", nil, self.rightContent, BACKDROP_TPL)
    row:SetSize(418, 64)
    row:EnableMouse(true)
    row:SetScript("OnMouseUp", RightRowMouseUp)
    if row.SetBackdrop then
        row:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            tile = false, edgeSize = 1,
        })
    end

    local iconBtn = CreateFrame("Button", nil, row)
    iconBtn:SetSize(32, 32)
    iconBtn:SetPoint("TOPLEFT", 8, -8)
    local tex = iconBtn:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints(iconBtn)
    iconBtn.tex = tex
    iconBtn:SetScript("OnEnter", function(self)
        if self.itemLink and GameTooltip and GameTooltip.SetOwner then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetHyperlink, GameTooltip, self.itemLink)
            GameTooltip:Show()
        end
    end)
    iconBtn:SetScript("OnLeave", function()
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    iconBtn:SetScript("OnClick", function(self)
        if self.itemLink and HandleModifiedItemClick then
            HandleModifiedItemClick(self.itemLink)
        end
    end)
    row.iconBtn = iconBtn

    local title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", iconBtn, "TOPRIGHT", 8, 0)
    title:SetPoint("RIGHT", -8, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    row.title = title

    local meta = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    meta:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
    meta:SetPoint("RIGHT", -8, 0)
    meta:SetJustifyH("LEFT")
    meta:SetWordWrap(false)
    row.meta = meta

    local details = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    details:SetPoint("TOPLEFT", iconBtn, "BOTTOMLEFT", 0, -6)
    details:SetPoint("RIGHT", -8, 0)
    details:SetJustifyH("LEFT")
    details:SetWordWrap(true)
    row.details = details

    self.rightRows[idx] = row
    return row
end

function HistoryUI:Refresh()
    if not self.frame or not self.frame:IsShown() then return end
    Addon:EnsureDB()
    if self.undoBtn then
        if Addon.History:CanUndo() then
            self.undoBtn:SetText(Addon:L("HIST_UNDO"))
            self.undoBtn:Show()
        else
            self.undoBtn:Hide()
        end
    end

    self:ClearPool(self.leftRows)
    self:ClearPool(self.rightRows)
    self.statsPanel:Hide()
    self.leftScroll:Show()
    self.rightScroll:Show()
    self.filterBar:Show()

    if self.activeTab == "STATS" then
        self.leftScroll:Hide()
        self.rightScroll:Hide()
        self.filterBar:Hide()
        self:RenderStats()
        return
    end

    if self.activeTab == "RUNS" then
        self:RenderRunsTab()
    else
        self:RenderCustomTab()
    end
end

function HistoryUI:RenderRunsTab()
    local runs = ForeverRollDB.runs or {}
    if #runs == 0 then
        self.emptyText:SetText(Addon:L("HIST_NO_RUNS"))
        self.emptyText:Show()
        return
    end

    if not self.selectedRunId or not Addon.History:FindRunById(self.selectedRunId) then
        self.selectedRunId = runs[1].id
    end

    local y = -4
    for i, run in ipairs(runs) do
        local row = self:GetOrCreateLeftRow(i)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", self.leftContent, "TOPLEFT", 2, y)
        y = y - 48

        local isSel = (run.id == self.selectedRunId)
        if row.SetBackdropColor then
            row:SetBackdropColor(isSel and 0.12 or 0.07, isSel and 0.24 or 0.09, isSel and 0.34 or 0.14, 0.92)
            row:SetBackdropBorderColor(isSel and 0.22 or 0.18, isSel and 0.74 or 0.24, isSel and 0.97 or 0.32, 0.90)
        end

        row.run = run
        row.title:SetText((run.pinned and ("|cffffd24d" .. Addon:L("HIST_PINNED_TAG") .. "|r ") or "") .. (run.instanceName or Addon:L("HIST_OPEN_WORLD")))
        local value = ""
        if Addon.PriceSource then
            local sum, priced = Addon.PriceSource:RunValue(run)
            if priced > 0 then
                value = "  |  |cffffd24d" .. Addon:L("PRICE_APPROX", Addon.PriceSource:Format(sum) or "?") .. "|r"
            end
        end
        row.sub:SetText(format("%s  |  %s%s", Addon:FormatTimestamp(run.startedAt), Addon:L("HIST_RUN_ITEMS", #(run.items or {})), value))
        row:SetScript("OnClick", function()
            self.selectedRunId = run.id
            self:Refresh()
        end)
        row:Show()
    end
    self.leftContent:SetHeight(max(320, -y + 10))

    local selectedRun = Addon.History:FindRunById(self.selectedRunId)
    if not selectedRun then
        self.emptyText:SetText(Addon:L("HIST_SELECT_RUN"))
        self.emptyText:Show()
        return
    end

    local searchLower = strlower(self.searchText or "")
    local ry = -4
    local shown = 0
    for _, item in ipairs(selectedRun.items or {}) do
        if Addon.History:ItemMatchesFilter(item, searchLower, self.qualityFilter, self.typeFilter) then
            shown = shown + 1
            local row = self:GetOrCreateRightRow(shown)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", self.rightContent, "TOPLEFT", 2, ry)

            row.iconBtn:Show()
            row.iconBtn.tex:SetTexture(item.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
            row.iconBtn.itemLink = item.itemLink

            row.title:ClearAllPoints()
            row.title:SetPoint("TOPLEFT", row.iconBtn, "TOPRIGHT", 8, 0)
            row.title:SetPoint("RIGHT", -8, 0)

            local qr, qg, qb = Addon:GetQualityColor(item.quality)
            row.title:SetText(item.itemName or item.itemLink or "Item")
            row.title:SetTextColor(qr, qg, qb, 1)

            local outcomeStr = ""
            if item.outcome == "ALL_PASSED" then
                outcomeStr = "|cff94a3b8" .. Addon:L("ROLL_ALL_PASSED") .. "|r"
            elseif item.outcome == "DIRECT_LOOT" then
                outcomeStr = "|cff34d399" .. Addon:L("ROLL_DIRECT_LOOT") .. ": " .. Addon:FormatPlayerName(item.winner, item.winnerClass) .. "|r"
            elseif item.winner then
                local rLbl = GetRollLabel(item.winType)
                local wRoll = item.winRoll and (" (" .. tostring(item.winRoll) .. ")") or ""
                outcomeStr = "|cff34d399" .. Addon:L("ROLL_WON_BY", Addon:FormatPlayerName(item.winner, item.winnerClass), rLbl .. wRoll) .. "|r"
            end
            if item.inferred then
                outcomeStr = outcomeStr .. " |cff94a3b8(" .. Addon:L("HIST_INFERRED") .. ")|r"
            end
            local bossName = item.boss
            if not bossName and (selectedRun.instanceID or 0) ~= 0 then
                bossName = Addon:L("HIST_BOSS_UNKNOWN")
            end
            local bossTag = bossName and (" |cff94a3b8[" .. bossName .. "]|r") or ""
            row.meta:SetText(outcomeStr .. bossTag)

            local parts = {}
            for _, p in ipairs(item.participants or {}) do
                local tc = ROLL_TAG_COLORS[p.rollType] or "|cffcbd5e1"
                local val = p.rollValue and (" " .. tostring(p.rollValue)) or ""
                tinsert(parts, Addon:FormatPlayerName(p.name, p.classFile) .. " " .. tc .. GetRollLabel(p.rollType) .. val .. "|r")
            end

            local rowH = 52
            if #parts > 0 then
                row.details:SetText("|cff94a3b8" .. Addon:L("HIST_PARTICIPANTS") .. "|r " .. table.concat(parts, "  |  "))
                row.details:Show()
                rowH = 62 + max(12, ceil(row.details:GetStringHeight() or 12))
            else
                row.details:Hide()
            end

            if row.SetBackdropColor then
                row:SetBackdropColor(0.07, 0.09, 0.14, 0.90)
                row:SetBackdropBorderColor(0.20, 0.28, 0.38, 0.85)
            end
            row:SetHeight(rowH)
            row.entry, row.run = item, selectedRun
            if item.pinned then
                row.title:SetText("|cffffd24d" .. Addon:L("HIST_PINNED_TAG") .. "|r " .. (row.title:GetText() or ""))
            end
            row:Show()
            ry = ry - (rowH + 6)
        end
    end

    if shown == 0 then
        local anyItems = #(selectedRun.items or {}) > 0
        self.emptyText:SetText(Addon:L(anyItems and "HIST_NO_MATCH" or "HIST_RUN_EMPTY"))
        self.emptyText:Show()
    else
        self.emptyText:Hide()
    end
    self.rightContent:SetHeight(max(320, -ry + 10))
end

function HistoryUI:RenderCustomTab()
    local list = ForeverRollDB.customRolls or {}
    if #list == 0 then
        self.emptyText:SetText(Addon:L("HIST_NO_CUSTOM"))
        self.emptyText:Show()
        return
    end

    if not self.selectedCustomId then
        self.selectedCustomId = list[1].id
    end

    local selected = nil
    local y = -4
    for i, cr in ipairs(list) do
        if cr.id == self.selectedCustomId then selected = cr end
        local row = self:GetOrCreateLeftRow(i)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", self.leftContent, "TOPLEFT", 2, y)
        y = y - 48

        local isSel = (cr.id == self.selectedCustomId)
        if row.SetBackdropColor then
            row:SetBackdropColor(isSel and 0.12 or 0.07, isSel and 0.24 or 0.09, isSel and 0.34 or 0.14, 0.92)
            row:SetBackdropBorderColor(isSel and 0.22 or 0.18, isSel and 0.74 or 0.24, isSel and 0.97 or 0.32, 0.90)
        end

        local kindLabel = (cr.kind == "DEATHROLL") and ("|cfff87171" .. Addon:L("ROLL_DEATHROLL") .. "|r") or ("|cff38bdf8" .. Addon:L("ROLL_CUSTOM") .. "|r")
        local abortedTag = cr.aborted and (" |cff94a3b8[" .. Addon:L("HIST_ABORTED") .. "]|r") or ""
        row.title:SetText(format("%s (%d-%d)", kindLabel, cr.minVal or 1, cr.maxVal or 100) .. abortedTag)
        row.run = nil
        row.sub:SetText(format("%s  |  %s", Addon:FormatTimestamp(cr.startedAt), Addon:L("HIST_ROLLS_COUNT", #(cr.rolls or {}))))
        row:SetScript("OnClick", function()
            self.selectedCustomId = cr.id
            self:Refresh()
        end)
        row:Show()
    end
    self.leftContent:SetHeight(max(320, -y + 10))

    if not selected then selected = list[1] end
    self.emptyText:Hide()

    local ry = -4
    for i, r in ipairs(selected.rolls or {}) do
        local row = self:GetOrCreateRightRow(i)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", self.rightContent, "TOPLEFT", 2, ry)
        row.iconBtn:Hide()
        row.details:Hide()

        row.title:ClearAllPoints()
        row.title:SetPoint("TOPLEFT", 10, -8)
        row.title:SetPoint("RIGHT", -10, 0)
        row.title:SetText(format("#%d  %s - |cffffffff%d|r (%d-%d)", i, Addon:FormatPlayerName(r.player, r.classFile), r.value, r.minVal, r.maxVal))
        row.title:SetTextColor(1, 1, 1, 1)

        local tag = ""
        if selected.kind == "DEATHROLL" and r.value == 1 then
            tag = "|cfff87171" .. Addon:L("ROLL_LOST_DEATHROLL", Addon:StripRealm(r.player)) .. "|r"
        elseif selected.winner == r.player then
            tag = "|cff34d399" .. Addon:L("ROLL_WINNER") .. "|r"
        end
        row.meta:SetText(tag .. "   " .. Addon:FormatTimestamp(r.timestamp))

        if row.SetBackdropColor then
            row:SetBackdropColor(0.07, 0.09, 0.14, 0.90)
            row:SetBackdropBorderColor(0.20, 0.28, 0.38, 0.85)
        end
        row:SetHeight(46)
        row:Show()
        ry = ry - 52
    end
    self.rightContent:SetHeight(max(320, -ry + 10))
end

function HistoryUI:RenderStats()
    self.emptyText:Hide()
    self.statsPanel:Show()
    local s = Addon.History:GetStats()
    local lines = {
        "|cff34d399" .. Addon:L("HIST_STATS_TITLE") .. "|r",
        "",
        Addon:L("HIST_STAT_RUNS") .. ":  |cffffffff" .. tostring(s.totalRuns) .. "|r",
        Addon:L("HIST_STAT_ITEMS") .. ":  |cffffffff" .. tostring(s.totalItems) .. "|r",
        Addon:L("HIST_STAT_WINS") .. ":  |cff34d399" .. tostring(s.myWins) .. "|r",
        Addon:L("HIST_STAT_AVG_ROLL") .. ":  |cff38bdf8" .. format("%.1f", s.avgRoll) .. "|r",
        Addon:L("HIST_STAT_CRIT100") .. ":  |cfffbbf24" .. tostring(s.crit100) .. "|r",
        Addon:L("HIST_STAT_FAIL1") .. ":  |cfff87171" .. tostring(s.fail1) .. "|r",
        Addon:L("HIST_STAT_DEATHROLL") .. ":  |cff34d399" .. tostring(s.drWins) .. "|r / |cfff87171" .. tostring(s.drLosses) .. "|r",
    }
    if s.luckPercent then
        local color = s.luckPercent >= 0 and "|cff34d399" or "|cfff87171"
        lines[#lines + 1] = Addon:L("HIST_STAT_LUCK") .. ":  " .. color
            .. Addon:L("HIST_LUCK_VALUE", s.luckWins, s.luckExpected, format("%+.0f%%", s.luckPercent)) .. "|r"
    else
        lines[#lines + 1] = Addon:L("HIST_STAT_LUCK") .. ":  |cff94a3b8"
            .. Addon:L("HIST_LUCK_FEW", s.luckRolls or 0, 20) .. "|r"
    end
    self.statsText:SetText(table.concat(lines, "\n"))
end

function HistoryUI:Initialize()
    if self.frame then return end

    local f = CreateFrame("Frame", "ForeverRollHistoryFrame", UIParent, BACKDROP_TPL)
    f:SetSize(700, 460)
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
        tinsert(UISpecialFrames, "ForeverRollHistoryFrame")
    end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -14)
    title:SetText("|cff34d399" .. Addon:L("HIST_TITLE") .. "|r")
    self.titleText = title

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)

    -- Tabs
    local function MakeTab(x, text, tabKey)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(145, 24)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", x, -44)
        b:SetText(text)
        b:SetScript("OnClick", function()
            self.activeTab = tabKey
            self:Refresh()
        end)
        return b
    end
    self.tabRuns = MakeTab(16, Addon:L("HIST_TAB_RUNS"), "RUNS")
    self.tabCustom = MakeTab(166, Addon:L("HIST_TAB_CUSTOM"), "CUSTOM")
    self.tabStats = MakeTab(316, Addon:L("HIST_TAB_STATS"), "STATS")

    local undoBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    undoBtn:SetSize(210, 24)
    undoBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 474, -44)
    undoBtn:SetScript("OnClick", function()
        if not Addon.History:Undo() then Addon:Print(Addon:L("HIST_UNDO_NONE")) end
    end)
    undoBtn:Hide()
    self.undoBtn = undoBtn

    local exportBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    exportBtn:SetSize(100, 22)
    exportBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -50, -10)
    exportBtn:SetText(Addon:L("BTN_EXPORT"))
    exportBtn:SetScript("OnClick", function()
        if Addon.Export then Addon.Export:Show() end
    end)
    self.exportBtn = exportBtn

    -- Filter bar
    local filterBar = CreateFrame("Frame", nil, f)
    filterBar:SetSize(668, 28)
    filterBar:SetPoint("TOPLEFT", 16, -74)
    self.filterBar = filterBar

    local searchLbl = filterBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    searchLbl:SetPoint("LEFT", 0, 0)
    searchLbl:SetText(Addon:L("HIST_SEARCH"))
    self.searchLbl = searchLbl

    local searchBox = CreateFrame("EditBox", nil, filterBar, "InputBoxTemplate")
    searchBox:SetSize(180, 22)
    searchBox:SetPoint("LEFT", searchLbl, "RIGHT", 8, 0)
    searchBox:SetAutoFocus(false)
    searchBox:SetScript("OnTextChanged", function(eb)
        self.searchText = eb:GetText() or ""
        self:Refresh()
    end)

    local qualBtn = CreateFrame("Button", nil, filterBar, "UIPanelButtonTemplate")
    qualBtn:SetSize(145, 22)
    qualBtn:SetPoint("LEFT", searchBox, "RIGHT", 10, 0)
    qualBtn:SetText(Addon:L("HIST_ALL_QUALITIES"))
    self.qualBtn = qualBtn
    local qualOpts = { -1, 2, 3, 4 }
    qualBtn:SetScript("OnClick", function(btn)
        local nextIdx = 1
        for i, v in ipairs(qualOpts) do
            if v == self.qualityFilter then nextIdx = (i % #qualOpts) + 1 break end
        end
        self.qualityFilter = qualOpts[nextIdx]
        btn:SetText(self.qualityFilter == -1 and Addon:L("HIST_ALL_QUALITIES") or Addon:L("QUALITY_" .. tostring(self.qualityFilter)))
        self:Refresh()
    end)

    local typeBtn = CreateFrame("Button", nil, filterBar, "UIPanelButtonTemplate")
    typeBtn:SetSize(125, 22)
    typeBtn:SetPoint("LEFT", qualBtn, "RIGHT", 8, 0)
    typeBtn:SetText(Addon:L("HIST_ALL_TYPES"))
    self.typeBtn = typeBtn
    local typeOpts = { "ALL", "NEED", "GREED", "DE", "PASSED", "DIRECT" }
    typeBtn:SetScript("OnClick", function(btn)
        local nextIdx = 1
        for i, v in ipairs(typeOpts) do
            if v == self.typeFilter then nextIdx = (i % #typeOpts) + 1 break end
        end
        self.typeFilter = typeOpts[nextIdx]
        btn:SetText(GetTypeFilterLabel(self.typeFilter))
        self:Refresh()
    end)

    -- Left ScrollFrame
    local leftScroll = CreateFrame("ScrollFrame", "ForeverRollHistLeftScroll", f, "UIPanelScrollFrameTemplate")
    leftScroll:SetSize(218, 336)
    leftScroll:SetPoint("TOPLEFT", 16, -108)
    local leftContent = CreateFrame("Frame", nil, leftScroll)
    leftContent:SetSize(218, 336)
    leftScroll:SetScrollChild(leftContent)
    self.leftScroll = leftScroll
    self.leftContent = leftContent

    -- Right ScrollFrame
    local rightScroll = CreateFrame("ScrollFrame", "ForeverRollHistRightScroll", f, "UIPanelScrollFrameTemplate")
    rightScroll:SetSize(422, 336)
    rightScroll:SetPoint("TOPLEFT", 252, -108)
    local rightContent = CreateFrame("Frame", nil, rightScroll)
    rightContent:SetSize(422, 336)
    rightScroll:SetScrollChild(rightContent)
    self.rightScroll = rightScroll
    self.rightContent = rightContent

    local emptyText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    emptyText:SetPoint("CENTER", rightScroll, "CENTER", 0, 0)
    emptyText:SetWidth(360)
    emptyText:Hide()
    self.emptyText = emptyText

    -- Stats Panel
    local statsPanel = CreateFrame("Frame", nil, f)
    statsPanel:SetPoint("TOPLEFT", 24, -108)
    statsPanel:SetSize(640, 320)
    statsPanel:Hide()
    local statsText = statsPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    statsText:SetPoint("TOPLEFT", 12, -12)
    statsText:SetJustifyH("LEFT")
    statsText:SetSpacing(6)
    self.statsPanel = statsPanel
    self.statsText = statsText

    self.frame = f
end

function HistoryUI:RefreshLocale()
    if not self.frame then return end
    self.titleText:SetText("|cff34d399" .. Addon:L("HIST_TITLE") .. "|r")
    self.tabRuns:SetText(Addon:L("HIST_TAB_RUNS"))
    self.tabCustom:SetText(Addon:L("HIST_TAB_CUSTOM"))
    self.tabStats:SetText(Addon:L("HIST_TAB_STATS"))
    self.searchLbl:SetText(Addon:L("HIST_SEARCH"))
    self.qualBtn:SetText(self.qualityFilter == -1 and Addon:L("HIST_ALL_QUALITIES") or Addon:L("QUALITY_" .. tostring(self.qualityFilter)))
    self.typeBtn:SetText(GetTypeFilterLabel(self.typeFilter))
    self:Refresh()
end
