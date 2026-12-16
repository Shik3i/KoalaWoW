local _, Addon = ...

local tinsert, ipairs, tostring, pairs = table.insert, ipairs, tostring, pairs
local strlower, format = string.lower, string.format
local max, min, ceil, floor, abs = math.max, math.min, math.ceil, math.floor, math.abs

-- D4: the lists are virtual. A fixed handful of rows is reused and bound to whatever is in view; the data is
-- filtered once per change (not per frame), scrolling only re-binds the rows. Every row is reset completely
-- when it is bound, so a click always acts on what the row shows now.
local HistoryUI = {
    frame = nil,
    activeTab = "RUNS", -- RUNS | CUSTOM | STATS | DEBTS | WISH | DROPS | PEOPLE
    selectedRunId = nil,
    selectedCustomId = nil,
    searchText = "",
    qualityFilter = -1, -- -1 = ALL
    typeFilter = "ALL", -- ALL | NEED | GREED | DE | PASSED | DIRECT
    customKind = "ALL", -- ALL | CUSTOM | DEATHROLL | RAID (own filter of the /roll tab)
    statsChar = nil,    -- nil = all characters
    statsDays = 0,      -- 0 = everything
    statsAlts = false,  -- M2: the characters side by side instead of the charts
    statsSeason = "ALL", -- M8: ALL | MONTH | LAST (the Deathroll rivals)
    dropsChar = nil,    -- C18: nil = all characters
    selectedDropKey = nil,
    peopleFilter = "ALL", -- 6d: ALL | GUILD | FRIENDS | GROUP
    peopleSort = "ROLLS", -- ROLLS | WINS | LUCK | LAST | NAME
    selectedPersonKey = nil,
    leftRows = {},
    rightRows = {},
    leftY = 0,          -- scroll positions in pixels
    rightY = 0,
    leftList = {},      -- what the left list shows: { run = ..., hits = n } or { cr = ... }
    rightList = {},     -- what the right list shows: items (RUNS) or rolls (CUSTOM)
    rightTop = {},      -- top edge (pixels from the top) of every right entry
    rightH = {},
    rightTotal = 4,
}
Addon.HistoryUI = HistoryUI

local BACKDROP_TPL = BackdropTemplateMixin and "BackdropTemplate" or nil

local LEFT_H, LEFT_VIEW_H, LEFT_POOL = 48, 336, 9
local RIGHT_VIEW_H, RIGHT_POOL = 336, 8
local DROP_HEAD_H, DROP_ITEM_H, DROP_POOL = 26, 44, 12 -- the drop table has slimmer rows: a few more of them fit the view
local CUSTOM_ROW_H = 52
local PEOPLE_ROW_H, PEOPLE_POOL = 60, 14 -- 6d: a person takes three lines on the left; the details are slim rows
local PEOPLE_H_SUM, PEOPLE_H_TEXT, PEOPLE_H_HEAD, PEOPLE_H_ITEM = 48, 22, 26, 44

-- the height of a row of the left list (the people view has three lines per row)
local function LeftH()
    return HistoryUI.activeTab == "PEOPLE" and PEOPLE_ROW_H or LEFT_H
end
local SEARCH_DELAY = 0.2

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

-- ---------------------------------------------------------------------------------------------------
-- right click menu (own popup: no Blizzard dropdown, no taint, the same on both clients)
-- ---------------------------------------------------------------------------------------------------
-- a button is as wide as its label needs (never narrower than minW)
local function FitButton(btn, minW)
    local fs = btn.GetFontString and btn:GetFontString()
    local w = fs and fs.GetStringWidth and fs:GetStringWidth()
    if type(w) == "number" then btn:SetWidth(max(minW, ceil(w) + 16)) end
end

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
        m:SetClampedToScreen(true)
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

-- ---------------------------------------------------------------------------------------------------
-- rows
-- ---------------------------------------------------------------------------------------------------
-- C6: settle / reopen / delete a debt (delete can be undone)
local function DebtMenu(debt)
    HistoryUI:ShowMenu(nil, {
        { label = Addon:L(debt.settledAt and "DEBT_REOPEN" or "DEBT_SETTLE"), action = function() Addon.Ledger:Settle(debt, not debt.settledAt) end },
        { label = Addon:L("DEBT_DELETE"), action = function() Addon.Ledger:Delete(debt) Addon:Print(Addon:L("HIST_DELETED_UNDO")) end },
    })
end

-- C14 / C19: remove an entry of the wish list or a note (undo brings it back); nothing else happens by itself
local function WishMenu(wish)
    HistoryUI:ShowMenu(nil, {
        { label = Addon:L("WISH_REMOVE"), action = function() Addon.Wishlist:Remove(wish.id) Addon:Print(Addon:L("HIST_DELETED_UNDO")) end },
    })
end

local function NoteMenu(note)
    HistoryUI:ShowMenu(nil, {
        { label = Addon:L("NOTE_DELETE"), action = function() Addon.Notes:Delete(note.key) Addon:Print(Addon:L("HIST_DELETED_UNDO")) end },
    })
end

-- C9b: a tournament entry can be deleted (undo brings it back)
local function TournamentMenu(cr)
    HistoryUI:ShowMenu(nil, {
        { label = Addon:L("TOUR_HIST_DELETE"), action = function() Addon.History:DeleteTournament(cr) Addon:Print(Addon:L("HIST_DELETED_UNDO")) end },
    })
end

-- C11: an entry of the award list can be deleted (undo brings it back); one that is being given right now stays
local function AwardMenu(cr)
    HistoryUI:ShowMenu(nil, {
        { label = Addon:L("ML_HIST_DELETE"), action = function()
            if Addon.History:DeleteAward(cr) then Addon:Print(Addon:L("HIST_DELETED_UNDO")) end
        end },
    })
end

local function LeftRowMouseUp(row, button)
    if button ~= "RightButton" then return end
    if row.run then RunMenu(row.run) elseif row.debt then DebtMenu(row.debt)
    elseif row.wish then WishMenu(row.wish) elseif row.note then NoteMenu(row.note)
    elseif row.cr and row.cr.kind == "TOURNAMENT" then TournamentMenu(row.cr)
    elseif row.cr and row.cr.kind == "AWARD" then AwardMenu(row.cr) end
end

local function RightRowMouseUp(row, button)
    if button == "RightButton" and row.entry and row.run then EntryMenu(row.run, row.entry) end
    if button == "LeftButton" and row.personRow then HistoryUI:PersonRowClick(row, row.personRow) end
end

-- a click selects what the row shows right now (the row is bound again at every scroll step and refresh)
local function LeftRowClick(row)
    if row.run then
        HistoryUI.selectedRunId = row.run.id
        HistoryUI.rightY = 0
        HistoryUI:Refresh()
    elseif row.cr then
        HistoryUI.selectedCustomId = row.cr.id
        HistoryUI.rightY = 0
        HistoryUI:Refresh()
    elseif row.debt then
        HistoryUI.selectedDebtId = row.debt.id
        HistoryUI:Refresh()
    elseif row.drop then
        HistoryUI.selectedDropKey = row.drop.key
        HistoryUI.rightY = 0
        HistoryUI:Refresh()
    elseif row.person then
        HistoryUI.selectedPersonKey = row.person.key
        HistoryUI.rightY = 0
        HistoryUI:Refresh()
    elseif row.wish then
        HistoryUI.selectedListKey = "w" .. tostring(row.wish.id)
        HistoryUI:Refresh()
    elseif row.note then
        HistoryUI.selectedListKey = "n" .. tostring(row.note.key)
        HistoryUI:Refresh()
    end
end

local function ResetRow(row)
    row.run, row.entry, row.cr, row.roll, row.index, row.debt = nil, nil, nil, nil, nil, nil
    row.wish, row.note = nil, nil
    row.drop, row.dropRow = nil, nil
    row.person, row.personRow = nil, nil
    if row.sub2 then row.sub2:SetText("") end
    if row.iconBtn then row.iconBtn.itemLink = nil end
    row:Hide()
end

function HistoryUI:ClearPool(pool)
    for _, row in ipairs(pool) do ResetRow(row) end
end

function HistoryUI:GetOrCreateLeftRow(idx)
    if self.leftRows[idx] then
        return self.leftRows[idx]
    end
    local btn = CreateFrame("Button", nil, self.leftView, BACKDROP_TPL)
    btn:SetSize(206, 44)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:SetScript("OnMouseUp", LeftRowMouseUp)
    btn:SetScript("OnClick", LeftRowClick)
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

    -- 6d: the people view writes a third line
    local t3 = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t3:SetPoint("TOPLEFT", t2, "BOTTOMLEFT", 0, -3)
    t3:SetPoint("RIGHT", -8, 0)
    t3:SetJustifyH("LEFT")
    t3:SetWordWrap(false)
    btn.sub2 = t3

    btn:Hide()
    self.leftRows[idx] = btn
    return btn
end

local function ItemTooltip(self)
    if self.itemLink and GameTooltip and GameTooltip.SetOwner then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        pcall(GameTooltip.SetHyperlink, GameTooltip, self.itemLink)
        GameTooltip:Show()
    end
end

local function HideTooltip()
    if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
end

local function ItemIconClick(self)
    if not self.itemLink then return end
    if IsAltKeyDown and IsAltKeyDown() and Addon.Wishlist then
        -- C14: Alt-click on an item of the history puts it on the wish list or takes it off
        local result = Addon.Wishlist:Toggle(self.itemLink)
        local name = tostring(self.itemLink)
        if result == "ADDED" then Addon:Print(Addon:L("WISH_ADDED", name))
        elseif result == "REMOVED" then Addon:Print(Addon:L("WISH_REMOVED_UNDO", name))
        else Addon:Print(Addon:L("WISH_ERR")) end
        return
    end
    if HandleModifiedItemClick then
        HandleModifiedItemClick(self.itemLink)
    end
end

function HistoryUI:GetOrCreateRightRow(idx)
    if self.rightRows[idx] then
        return self.rightRows[idx]
    end
    local row = CreateFrame("Frame", nil, self.rightView, BACKDROP_TPL)
    row:SetSize(404, 64)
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
    iconBtn:SetScript("OnEnter", ItemTooltip)
    iconBtn:SetScript("OnLeave", HideTooltip)
    iconBtn:SetScript("OnClick", ItemIconClick)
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

    row:Hide()
    self.rightRows[idx] = row
    return row
end

-- ---------------------------------------------------------------------------------------------------
-- "Today, 02:51" instead of the bare date
-- ---------------------------------------------------------------------------------------------------
function HistoryUI.FormatWhen(ts)
    if not ts or ts == 0 then return "" end
    if not date or not time then return tostring(ts) end
    local t0 = time()
    local d, now = date("*t", ts), date("*t", t0)
    local clock = date("%H:%M", ts)
    if d.year == now.year and d.yday == now.yday then
        return Addon:L("HIST_TODAY", clock)
    end
    local yesterday = date("*t", t0 - 86400)
    if d.year == yesterday.year and d.yday == yesterday.yday then
        return Addon:L("HIST_YESTERDAY", clock)
    end
    return date("%Y-%m-%d %H:%M", ts)
end

local function RosterSize(run)
    local n = 0
    for _ in pairs(run.roster or {}) do n = n + 1 end
    return n
end

local function RunSubText(run, hits)
    local parts = { HistoryUI.FormatWhen(run.startedAt) }
    local minutes = floor(max(0, (run.updatedAt or run.startedAt or 0) - (run.startedAt or 0)) / 60)
    if minutes > 0 then parts[#parts + 1] = Addon:L("HIST_DURATION", minutes) end
    local size = RosterSize(run)
    if size > 1 then parts[#parts + 1] = Addon:L("HIST_GROUP_SIZE", size) end
    parts[#parts + 1] = Addon:L("HIST_RUN_ITEMS", #(run.items or {}))
    if hits then parts[#parts + 1] = "|cff34d399" .. Addon:L("HIST_HITS", hits) .. "|r" end
    local text = table.concat(parts, "  |  ")
    if Addon.PriceSource then
        local sum, priced = Addon.PriceSource:RunValue(run)
        if priced > 0 then
            text = text .. "  |  |cffffd24d" .. Addon:L("PRICE_APPROX", Addon.PriceSource:Format(sum) or "?") .. "|r"
        end
    end
    return text
end

-- ---------------------------------------------------------------------------------------------------
-- data: filtered once per change
-- ---------------------------------------------------------------------------------------------------
local function ItemHeight(item)
    local n = #(item.participants or {})
    if n == 0 then return 52 end
    -- the text wraps inside the row; its length is estimated on the safe side (388 pixels per line)
    local chars = 14
    for _, p in ipairs(item.participants) do
        chars = chars + #tostring(p.name or "") + #GetRollLabel(p.rollType) + 10
    end
    return 50 + 13 * ceil(chars * 5.6 / 388)
end

function HistoryUI:HasItemFilter()
    return (self.searchText or "") ~= "" or (self.qualityFilter or -1) >= 0 or (self.typeFilter or "ALL") ~= "ALL"
end

-- runs with their hit counts; with a filter only the runs that have a match, over ALL runs (not only the selected one)
function HistoryUI:BuildRunList()
    local list = {}
    local needle = strlower(self.searchText or "")
    local filtering = self:HasItemFilter()
    for _, run in ipairs(ForeverRollDB.runs or {}) do
        if not filtering then
            list[#list + 1] = { run = run }
        else
            local nameHit = needle ~= "" and strlower(run.instanceName or ""):find(needle, 1, true) ~= nil
            local hits = 0
            for _, item in ipairs(run.items or {}) do
                if Addon.History:ItemMatchesFilter(item, nameHit and "" or needle, self.qualityFilter, self.typeFilter) then
                    hits = hits + 1
                end
            end
            if hits > 0 then list[#list + 1] = { run = run, hits = hits } end
        end
    end
    self.leftList = list
end

function HistoryUI:BuildItemList(run)
    local list, top, heights = {}, {}, {}
    local needle = strlower(self.searchText or "")
    local nameHit = needle ~= "" and run and strlower(run.instanceName or ""):find(needle, 1, true) ~= nil
    local y = 4
    for _, item in ipairs(run and run.items or {}) do
        if Addon.History:ItemMatchesFilter(item, nameHit and "" or needle, self.qualityFilter, self.typeFilter) then
            local h = ItemHeight(item)
            list[#list + 1] = item
            top[#list] = y
            heights[#list] = h
            y = y + h + 6
        end
    end
    self.rightList, self.rightTop, self.rightH, self.rightTotal = list, top, heights, y
end

function HistoryUI:BuildCustomLists()
    local needle = strlower(self.searchText or "")
    local list = {}
    for _, cr in ipairs(ForeverRollDB.customRolls or {}) do
        local kindOk = self.customKind == "ALL" or cr.kind == self.customKind or (self.customKind == "RAID" and cr.kind == "AWARD") or (self.customKind == "CUSTOM" and cr.kind ~= "DEATHROLL" and cr.kind ~= "RAID" and cr.kind ~= "TOURNAMENT" and cr.kind ~= "AWARD")
        local nameOk = needle == ""
        if kindOk and not nameOk then
            for _, r in ipairs(cr.rolls or {}) do
                if strlower(tostring(r.player or "")):find(needle, 1, true) then nameOk = true break end
            end
            -- C11: an award is found by the winner and the item
            if cr.kind == "AWARD" and (strlower(tostring(cr.winnerFull or cr.winner or "")):find(needle, 1, true) or strlower(tostring(cr.itemName or "")):find(needle, 1, true)) then nameOk = true end
            -- C9b: a tournament is found by the names of its players
            for _, name in ipairs(cr.kind == "TOURNAMENT" and cr.tournament and cr.tournament.players or {}) do
                if strlower(tostring(name)):find(needle, 1, true) then nameOk = true break end
            end
        end
        if kindOk and nameOk then list[#list + 1] = { cr = cr } end
    end
    self.leftList = list
end

-- C18: instances on the left (with the number of items the search and quality leave), the selected one on the right as
-- boss headers with their items. The index itself is cached in Addon.Drops; this only filters it.
function HistoryUI:BuildDropLists()
    local needle = strlower(self.searchText or "")
    local filtering = needle ~= "" or (self.qualityFilter or -1) >= 0
    local list = {}
    for _, g in ipairs(Addon.Drops:Get(self.dropsChar).groups) do
        local n = Addon.Drops:CountVisible(g, needle, self.qualityFilter)
        if n > 0 then list[#list + 1] = { drop = g, hits = filtering and n or nil } end
    end
    self.leftList = list
end

function HistoryUI:BuildDropRows(g)
    local list, top, heights = {}, {}, {}
    local y = 4
    local blocks = Addon.Drops:Visible(g, strlower(self.searchText or ""), self.qualityFilter)
    for _, block in ipairs(blocks) do
        list[#list + 1] = { head = block.boss }
        top[#list], heights[#list] = y, DROP_HEAD_H
        y = y + DROP_HEAD_H + 4
        for _, it in ipairs(block.items) do
            list[#list + 1] = { item = it }
            top[#list], heights[#list] = y, DROP_ITEM_H
            y = y + DROP_ITEM_H + 4
        end
    end
    self.rightList, self.rightTop, self.rightH, self.rightTotal = list, top, heights, y
end

-- ---------------------------------------------------------------------------------------------------
-- binding the visible window
-- ---------------------------------------------------------------------------------------------------
local function SetRowColors(row, selected)
    if row.SetBackdropColor then
        row:SetBackdropColor(selected and 0.12 or 0.07, selected and 0.24 or 0.09, selected and 0.34 or 0.14, 0.92)
        row:SetBackdropBorderColor(selected and 0.22 or 0.18, selected and 0.74 or 0.24, selected and 0.97 or 0.32, 0.90)
    end
end

function HistoryUI:BindLeftWindow()
    local list = self.leftList
    local rowH = LeftH()
    local total = #list * rowH + 8
    local maxY = max(0, total - LEFT_VIEW_H)
    self.leftY = max(0, min(self.leftY or 0, maxY))
    local first = floor(self.leftY / rowH) + 1
    for slot = 1, LEFT_POOL do
        local row = self:GetOrCreateLeftRow(slot)
        local i = first + slot - 1
        local e = list[i]
        ResetRow(row)
        if e then
            row.index = i
            row:SetHeight(rowH - 4)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", self.leftView, "TOPLEFT", 2, -(4 + (i - 1) * rowH - self.leftY))
            if e.person then
                self:BindPersonRow(row, e.person)
            elseif e.run then
                local run = e.run
                row.run = run
                SetRowColors(row, run.id == self.selectedRunId)
                row.title:SetText((run.pinned and ("|cffffd24d" .. Addon:L("HIST_PINNED_TAG") .. "|r ") or "") .. (run.instanceName or Addon:L("HIST_OPEN_WORLD")))
                row.sub:SetText(RunSubText(run, e.hits))
            elseif e.drop then
                local g = e.drop
                row.drop = g
                SetRowColors(row, g.key == self.selectedDropKey)
                row.title:SetText(Addon.Drops:GroupName(g))
                row.sub:SetText(Addon:L(g.runs == 1 and "DROPS_RUNS_1" or "DROPS_RUNS_N", g.runs) .. "  |  " .. HistoryUI.FormatWhen(g.last)
                    .. (e.hits and ("  |  |cff34d399" .. Addon:L("HIST_HITS", e.hits) .. "|r") or ""))
            elseif e.wish then
                row.wish = e.wish
                SetRowColors(row, self.selectedListKey == "w" .. tostring(e.wish.id))
                row.title:SetText("|cffffd24d" .. Addon.Wishlist:Describe(e.wish) .. "|r")
                row.sub:SetText(Addon:L("LIST_WISH") .. "  |  " .. HistoryUI.FormatWhen(e.wish.addedAt)
                    .. (Addon.Drops and Addon.Drops.WhereText and ("  |  " .. Addon.Drops:WhereText(e.wish.id)) or "")) -- Q5
            elseif e.note then
                row.note = e.note
                SetRowColors(row, self.selectedListKey == "n" .. tostring(e.note.key))
                row.title:SetText("|cff93c5fd" .. tostring(e.note.entry.name or "?") .. "|r")
                row.sub:SetText(Addon:L("LIST_NOTE") .. "  |  " .. HistoryUI.FormatWhen(e.note.entry.createdAt))
            elseif e.debt then
                local d = e.debt
                row.debt = d
                SetRowColors(row, d.id == self.selectedDebtId)
                local color = d.settledAt and "|cff94a3b8" or (d.dir == "I_OWE" and "|cfff87171" or "|cff34d399")
                row.title:SetText(color .. Addon.Ledger:Describe(d) .. "|r")
                row.sub:SetText(HistoryUI.FormatWhen(d.createdAt) .. (d.settledAt and ("  |  " .. Addon:L("DEBT_SETTLED")) or "") .. (d.char and ("  |  " .. d.char) or ""))
            else
                local cr = e.cr
                row.cr = cr
                SetRowColors(row, cr.id == self.selectedCustomId)
                local kindLabel = (cr.kind == "DEATHROLL") and ("|cfff87171" .. Addon:L("ROLL_DEATHROLL") .. "|r") or ("|cff38bdf8" .. Addon:L("ROLL_CUSTOM") .. "|r")
                local abortedTag = cr.aborted and (" |cff94a3b8[" .. Addon:L("HIST_ABORTED") .. "]|r") or ""
                if cr.kind == "TOURNAMENT" then
                    -- C9b: a tournament: the players, and who won
                    local tn = cr.tournament or {}
                    row.title:SetText("|cffa78bfa" .. Addon:L("TOUR_HIST_TITLE", #(tn.players or {})) .. "|r" .. abortedTag)
                elseif cr.kind == "AWARD" then
                    -- C11: the item and who got it
                    row.title:SetText("|cff34d399" .. Addon:L("ML_HIST_TITLE", tostring(cr.itemName or cr.itemLink or "?"), tostring(cr.winnerFull or cr.winner or "?")) .. "|r")
                elseif cr.kind == "RAID" then
                    -- C10: the item and the ranges of the two specs
                    row.title:SetText("|cffff9a3d" .. Addon:L("RAID_TITLE") .. "|r " .. tostring(cr.itemName or Addon:L("RAID_ITEM_NONE")) .. abortedTag)
                else
                    row.title:SetText(format("%s (%d-%d)", kindLabel, cr.minVal or 1, cr.maxVal or 100) .. abortedTag)
                end
                local res = (cr.kind == "RAID" and type(cr.sr) == "table" and cr.sr.state == "APPLIED") and ("  |  " .. Addon:L("SR_TAG_HIST")) or ""
                if cr.kind == "TOURNAMENT" then
                    row.sub:SetText(HistoryUI.FormatWhen(cr.startedAt) .. (cr.winner and ("  |  " .. Addon:L("TOUR_HIST_WON", cr.winner)) or ""))
                elseif cr.kind == "AWARD" then
                    row.sub:SetText(HistoryUI.FormatWhen(cr.startedAt) .. "  |  " .. Addon.MasterLoot.StateText(cr))
                else
                    row.sub:SetText(format("%s  |  %s", HistoryUI.FormatWhen(cr.startedAt), Addon:L("HIST_ROLLS_COUNT", #(cr.rolls or {}))) .. res)
                end
            end
            row:Show()
        end
    end
    self:UpdateScrollbar(self.leftBar, total, LEFT_VIEW_H, self.leftY)
end

local function BindItemRow(row, item, run, h)
    row.entry, row.run = item, run
    row:SetHeight(h)
    row.iconBtn:Show()
    row.iconBtn.tex:SetTexture(item.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
    row.iconBtn.itemLink = item.itemLink

    row.title:ClearAllPoints()
    row.title:SetPoint("TOPLEFT", row.iconBtn, "TOPRIGHT", 8, 0)
    row.title:SetPoint("RIGHT", -8, 0)
    local qr, qg, qb = Addon:GetQualityColor(item.quality)
    row.title:SetText((item.pinned and ("|cffffd24d" .. Addon:L("HIST_PINNED_TAG") .. "|r ") or "") .. (item.itemName or item.itemLink or "Item"))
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
    if not bossName and (run.instanceID or 0) ~= 0 then
        bossName = Addon:L("HIST_BOSS_UNKNOWN")
    end
    row.meta:SetText(outcomeStr .. (bossName and (" |cff94a3b8[" .. bossName .. "]|r") or ""))

    local parts = {}
    for _, p in ipairs(item.participants or {}) do
        local tc = ROLL_TAG_COLORS[p.rollType] or "|cffcbd5e1"
        local val = p.rollValue and (" " .. tostring(p.rollValue)) or ""
        parts[#parts + 1] = Addon:FormatPlayerName(p.name, p.classFile) .. " " .. tc .. GetRollLabel(p.rollType) .. val .. "|r"
    end
    if #parts > 0 then
        row.details:SetText("|cff94a3b8" .. Addon:L("HIST_PARTICIPANTS") .. "|r " .. table.concat(parts, "  |  "))
        row.details:Show()
    else
        row.details:Hide()
    end
    if row.SetBackdropColor then
        row:SetBackdropColor(0.07, 0.09, 0.14, 0.90)
        row:SetBackdropBorderColor(0.20, 0.28, 0.38, 0.85)
    end
end

-- C9b: a line of the bracket of a tournament entry
local function BindTournamentRow(row, line)
    row:SetHeight(CUSTOM_ROW_H - 6)
    row.iconBtn:Hide()
    row.iconBtn.itemLink = nil
    row.details:Hide()
    row.title:ClearAllPoints()
    row.title:SetPoint("TOPLEFT", 10, -8)
    row.title:SetPoint("RIGHT", -10, 0)
    row.title:SetText(line)
    row.title:SetTextColor(1, 1, 1, 1)
    row.meta:SetText("")
    if row.SetBackdropColor then
        row:SetBackdropColor(0.07, 0.09, 0.14, 0.90)
        row:SetBackdropBorderColor(0.20, 0.28, 0.38, 0.85)
    end
end

local function BindRollRow(row, cr, r, i)
    row.roll = r
    row:SetHeight(CUSTOM_ROW_H - 6)
    row.iconBtn:Hide()
    row.iconBtn.itemLink = nil
    row.details:Hide()
    row.title:ClearAllPoints()
    row.title:SetPoint("TOPLEFT", 10, -8)
    row.title:SetPoint("RIGHT", -10, 0)
    row.title:SetText(format("#%d  %s - |cffffffff%d|r (%d-%d)", i, Addon:FormatPlayerName(r.player, r.classFile), r.value, r.minVal, r.maxVal))
    row.title:SetTextColor(1, 1, 1, 1)
    local tag = ""
    local isWinner = cr.winner == r.player
    if cr.kind == "RAID" then
        -- C10: the winner is a player of one spec (not every roll of the same name), and every roll says which spec it was
        isWinner = cr.winnerKey ~= nil and r.key == cr.winnerKey and not r.ignored and not r.tie
        tag = "|cff94a3b8" .. Addon:L(r.spec == "OFF" and "RAID_SPEC_OFF" or "RAID_SPEC_MAIN") .. "|r "
    end
    if cr.kind == "DEATHROLL" and r.value == 1 then
        tag = "|cfff87171" .. Addon:L("ROLL_LOST_DEATHROLL", Addon:DisplayName(r.player)) .. "|r"
    elseif isWinner then
        tag = tag .. "|cff34d399" .. Addon:L("ROLL_WINNER") .. "|r"
    end
    if r.tie or r.ignored then
        local why = r.tie and "ROLL_TAG_TIE" or (r.noRes and "SR_TAG_NORES" or (r.late and "RAID_TAG_LATE" or "ROLL_TAG_IGNORED"))
        tag = tag .. (tag ~= "" and " " or "") .. "|cff94a3b8" .. Addon:L(why) .. "|r"
    end
    row.meta:SetText(tag .. "   " .. Addon:FormatTimestamp(r.timestamp))
    if row.SetBackdropColor then
        row:SetBackdropColor(0.07, 0.09, 0.14, 0.90)
        row:SetBackdropBorderColor(0.20, 0.28, 0.38, 0.85)
    end
end

-- C18: a boss header or an item of the drop table. Every part of the row is set here: the pool is shared with the
-- other tabs, so nothing may be left from (or left for) a row of another kind.
local function BindDropRow(row, data, h)
    row.dropRow = data
    row:SetHeight(h)
    row.details:Hide()
    row.title:ClearAllPoints()
    if data.head then
        local b = data.head
        row.iconBtn:Hide()
        row.iconBtn.itemLink = nil
        row.title:SetPoint("TOPLEFT", 10, -6)
        row.title:SetPoint("RIGHT", -10, 0)
        local color = b.kind == "BOSS" and "|cffffd24d" or "|cff94a3b8"
        row.title:SetText(color .. Addon.Drops:BossName(b) .. "|r  |cff94a3b8(" .. Addon:L("DROPS_BOSS_COUNT", b.drops) .. ")|r")
        row.title:SetTextColor(1, 1, 1, 1)
        row.meta:SetText("")
        if row.SetBackdropColor then
            row:SetBackdropColor(0.10, 0.13, 0.20, 0.90)
            row:SetBackdropBorderColor(0.24, 0.34, 0.48, 0.85)
        end
        return
    end
    local it = data.item
    row.iconBtn:Show()
    row.iconBtn.tex:SetTexture(it.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
    row.iconBtn.itemLink = it.link
    row.title:SetPoint("TOPLEFT", row.iconBtn, "TOPRIGHT", 8, 0)
    row.title:SetPoint("RIGHT", -8, 0)
    row.title:SetText(it.name)
    row.title:SetTextColor(Addon:GetQualityColor(it.quality))
    row.meta:SetText("|cff34d399" .. Addon:L("DROPS_ITEM_LINE", it.seen, it.mine) .. "|r")
    if row.SetBackdropColor then
        row:SetBackdropColor(0.07, 0.09, 0.14, 0.90)
        row:SetBackdropBorderColor(0.20, 0.28, 0.38, 0.85)
    end
end

-- 6d: a person of the left list: name (class colour) and when last seen, the rolls, items, Deathroll record and debt
function HistoryUI:BindPersonRow(row, p)
    local People = Addon.People
    row.person = p
    SetRowColors(row, p.key == self.selectedPersonKey)
    local ago = Addon.Notes:AgoText(p.last)
    row.title:SetText(People:Label(p) .. (ago and ("  |cff94a3b8" .. ago .. "|r") or ""))
    row.sub:SetText(Addon:L("PEOPLE_ROW_ROLLS", p.shared, p.wins, p.need, p.greed))
    local parts = { Addon:L("PEOPLE_ROW_ITEMS", #p.won) }
    local rw, rl = People:Rival(p)
    if rw + rl > 0 then parts[#parts + 1] = Addon:L("PEOPLE_ROW_DR", rw, rl) end
    local _, net = People:Debts(p)
    if net ~= 0 then
        parts[#parts + 1] = (net > 0 and "|cff34d399" or "|cfff87171") .. Addon:L("PEOPLE_ROW_DEBT", (net > 0 and "+" or "-") .. Addon:FormatMoney(abs(net))) .. "|r"
    end
    if self.peopleSort == "LUCK" then parts[#parts + 1] = Addon:L("PEOPLE_ROW_LUCK", format("%+.1f", p.luck)) end
    row.sub2:SetText(table.concat(parts, "  |  "))
end

-- a row of the details of a person; every part is set here (the pool is shared with the other tabs)
function HistoryUI:BindPeopleRow(row, d, h)
    row.personRow = d
    row:SetHeight(h)
    row.details:Hide()
    row.title:ClearAllPoints()
    if d.icon then
        row.iconBtn:Show()
        row.iconBtn.tex:SetTexture(d.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
        row.iconBtn.itemLink = d.link
        row.title:SetPoint("TOPLEFT", row.iconBtn, "TOPRIGHT", 8, 0)
        row.title:SetPoint("RIGHT", -8, 0)
        row.title:SetText(d.text)
        row.title:SetTextColor(Addon:GetQualityColor(d.quality))
    else
        row.iconBtn:Hide()
        row.iconBtn.itemLink = nil
        row.title:SetPoint("TOPLEFT", 10, (d.kind == "text" or d.kind == "run") and -4 or -6)
        row.title:SetPoint("RIGHT", -10, 0)
        row.title:SetText(d.kind == "head" and ("|cffffd24d" .. d.text .. "|r") or d.text)
        row.title:SetTextColor(1, 1, 1, 1)
    end
    row.meta:SetText(d.meta or "")
    if row.SetBackdropColor then
        if d.kind == "head" or d.kind == "note" then
            row:SetBackdropColor(0.10, 0.13, 0.20, 0.90)
            row:SetBackdropBorderColor(0.24, 0.34, 0.48, 0.85)
        else
            row:SetBackdropColor(0.07, 0.09, 0.14, 0.90)
            row:SetBackdropBorderColor(0.20, 0.28, 0.38, 0.85)
        end
    end
end

-- a click on a detail row: the note opens for writing, a shared run opens in the run tab
function HistoryUI:PersonRowClick(row, d)
    if d.kind == "note" then
        self:EditNote(row, d.p)
    elseif d.kind == "run" and d.run and d.run.id then
        self.selectedRunId = d.run.id
        self.activeTab, self.searchText, self.qualityFilter, self.typeFilter = "RUNS", "", -1, "ALL"
        self.pendingSearch = ""
        self.searchBox:SetText("")
        self.leftY, self.rightY = 0, 0
        self:Refresh()
    end
end

-- the box alone: the person being written about and the text stay, so a redraw can put the same box back
function HistoryUI:HideNoteBox()
    local nb = self.noteBox
    if not nb then return end
    nb.person = nil -- losing the focus now must not save anything
    if nb:IsShown() then nb:Hide() end
end

function HistoryUI:CloseNote()
    self.noteKey = nil
    self.noteDraft = nil
    self:HideNoteBox()
end

function HistoryUI:EditNote(row, p, draft)
    local nb = self.noteBox
    if not nb or not p then return end
    local note = Addon.Notes:Get(Addon.People:NoteName(p))
    nb.person = p
    self.noteKey = p.key or Addon.People:NoteName(p)
    self.noteDraft = nil
    nb:ClearAllPoints()
    nb:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -2)
    nb:SetWidth(row:GetWidth() - 16)
    nb:SetText(draft or (note and tostring(note.text or "") or ""))
    nb:Show()
    nb:SetFocus()
end

-- 6d: a redraw (a row of the list changed, another player's roll came in) must not throw away what is being written:
-- the text is kept aside with the key of the person and the box is put back on its row afterwards
function HistoryUI:StashNote()
    local nb = self.noteBox
    if not (nb and self.noteKey) then
        self:HideNoteBox()
        return
    end
    if nb:IsShown() and nb.person then self.noteDraft = nb:GetText() or "" end
    self:HideNoteBox()
end

function HistoryUI:RestoreNote()
    local key, draft = self.noteKey, self.noteDraft
    if not key then return end
    for _, row in ipairs(self.rightRows or {}) do
        local d = row.personRow
        if d and d.kind == "note" and d.p and row:IsShown() then
            if (d.p.key or Addon.People:NoteName(d.p)) == key then
                self:EditNote(row, d.p, draft)
                return
            end
        end
    end
end

-- Enter: the note is saved with the notes function that /fr note uses (an empty text deletes it; undo brings it back)
function HistoryUI:SaveNote()
    local nb = self.noteBox
    local p = nb and nb.person
    if not p then return end
    local name = Addon.People:NoteName(p)
    local text = nb:GetText() or ""
    local had = Addon.Notes:Get(name) ~= nil
    self:CloseNote()
    if text:gsub("%s", "") == "" and not had then return end
    local result = Addon.Notes:Set(name, text)
    if result == "SET" then Addon:Print(Addon:L("NOTE_SAVED", name))
    elseif result == "DELETED" then Addon:Print(Addon:L("NOTE_DELETED_UNDO", name))
    else Addon:Print(Addon:L("NOTE_ERR")) end
end

function HistoryUI:BindRightWindow()
    local total = (self.rightTotal or 4) + 6
    local maxY = max(0, total - RIGHT_VIEW_H)
    self.rightY = max(0, min(self.rightY or 0, maxY))
    local list, top, heights = self.rightList, self.rightTop, self.rightH
    -- first entry whose bottom edge is below the top of the view
    local first = 1
    while first < #list and top[first] + heights[first] <= self.rightY do first = first + 1 end
    local run = self.rightRun
    local cr = self.rightCustom
    local drops = self.activeTab == "DROPS"
    local people = self.activeTab == "PEOPLE"
    self:StashNote() -- 6d: a note being written belongs to the row it was opened on, and comes back with it
    for slot = 1, people and PEOPLE_POOL or (drops and DROP_POOL or RIGHT_POOL) do
        local row = self:GetOrCreateRightRow(slot)
        local i = first + slot - 1
        local data = list[i]
        ResetRow(row)
        if data then
            row.index = i
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", self.rightView, "TOPLEFT", 2, -(top[i] - self.rightY))
            if people then
                self:BindPeopleRow(row, data, heights[i])
            elseif drops then
                BindDropRow(row, data, heights[i])
            elseif cr and (cr.kind == "TOURNAMENT" or cr.kind == "AWARD") then
                BindTournamentRow(row, data)
            elseif cr then
                BindRollRow(row, cr, data, i)
            else
                BindItemRow(row, data, run, heights[i])
            end
            row:Show()
        end
    end
    self:UpdateScrollbar(self.rightBar, total, RIGHT_VIEW_H, self.rightY)
    self:RestoreNote()
end

-- ---------------------------------------------------------------------------------------------------
-- scrolling: mouse wheel and a small bar, no Blizzard ScrollFrame
-- ---------------------------------------------------------------------------------------------------
function HistoryUI:UpdateScrollbar(bar, total, viewH, y)
    if not bar then return end
    local maxY = max(0, total - viewH)
    self.settingBar = true
    bar:SetMinMaxValues(0, max(1, maxY))
    bar:SetValue(y)
    self.settingBar = false
    if maxY > 0 then bar:Show() else bar:Hide() end
end

local function LeftWheel(_, delta)
    HistoryUI.leftY = (HistoryUI.leftY or 0) - delta * LeftH() * 2
    HistoryUI:BindLeftWindow()
end

local function RightWheel(_, delta)
    HistoryUI.rightY = (HistoryUI.rightY or 0) - delta * 40
    HistoryUI:BindRightWindow()
end

local function BarChanged(bar, value)
    if HistoryUI.settingBar then return end
    if bar.which == "left" then
        HistoryUI.leftY = value
        HistoryUI:BindLeftWindow()
    else
        HistoryUI.rightY = value
        HistoryUI:BindRightWindow()
    end
end

local function MakeScrollbar(parent, which, x, height)
    local bar = CreateFrame("Slider", nil, parent)
    bar:SetOrientation("VERTICAL")
    bar:SetSize(12, height)
    bar:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -108)
    bar:SetMinMaxValues(0, 1)
    bar:SetValueStep(1)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(bar)
    bg:SetColorTexture(0.1, 0.13, 0.19, 0.8)
    local thumb = bar:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(12, 28)
    thumb:SetColorTexture(0.24, 0.34, 0.48, 1)
    bar:SetThumbTexture(thumb)
    bar.which = which
    bar:SetScript("OnValueChanged", BarChanged)
    bar:Hide()
    return bar
end

-- ---------------------------------------------------------------------------------------------------
-- refresh
-- ---------------------------------------------------------------------------------------------------
-- /fr drops: opens the window on a given tab (never closes it)
function HistoryUI:ShowTab(tab)
    if not self.frame then self:Initialize() end
    self.activeTab = tab
    self.leftY, self.rightY = 0, 0
    self.frame:Show()
    self:Refresh()
end

-- /fr people [name]: opens the people view; a name searches for that person (and selects it when it is the only one)
function HistoryUI:ShowPeople(arg)
    if not self.frame then self:Initialize() end
    arg = (arg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    self.activeTab = "PEOPLE"
    self.leftY, self.rightY = 0, 0
    if arg ~= "" then
        self.peopleFilter = "ALL"
        self.searchText, self.pendingSearch = arg, arg
        self.searchBox:SetText(arg)
        local list = Addon.People:List("ALL", self.peopleSort, arg)
        if #list == 1 then
            self.selectedPersonKey = list[1].key
        else
            local key = Addon:NormalizePlayerKey(arg)
            for _, p in ipairs(list) do
                if p.key == key or p.lname == strlower(arg) then self.selectedPersonKey = p.key break end
            end
        end
    end
    self.frame:Show()
    self:Refresh()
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

local TAB_KEYS = {
    { "tabRuns", "RUNS", "HIST_TAB_RUNS" }, { "tabCustom", "CUSTOM", "HIST_TAB_CUSTOM" }, { "tabStats", "STATS", "HIST_TAB_STATS" },
    { "tabDebts", "DEBTS", "HIST_TAB_DEBTS" }, { "tabWish", "WISH", "HIST_TAB_WISH" }, { "tabDrops", "DROPS", "HIST_TAB_DROPS" },
    { "tabPeople", "PEOPLE", "HIST_TAB_PEOPLE" },
}
local TAB_GAP, TAB_PAD, TAB_X0, TAB_RIGHT = 1, 8, 16, 684

-- 6d: seven tabs. Every tab is as wide as its text needs (so both languages fit), one pixel between them, and the undo
-- button takes the rest (the longest German text of it needs 176 pixels).
local function TextWidth(btn)
    local fs = btn.GetFontString and btn:GetFontString()
    local w = fs and fs.GetStringWidth and fs:GetStringWidth()
    if type(w) ~= "number" and btn.GetStringWidth then w = btn:GetStringWidth() end
    return type(w) == "number" and w or 0
end

-- a button as wide as its text (where the client gives no font string to measure, the button's own width is estimated)
local function FitText(btn, minW)
    btn:SetWidth(max(minW, ceil(TextWidth(btn)) + 16))
end

function HistoryUI:LayoutTabs()
    local x = TAB_X0
    for _, t in ipairs(TAB_KEYS) do
        local btn = self[t[1]]
        local w = max(40, ceil(TextWidth(btn)) + TAB_PAD)
        btn:SetWidth(w)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", self.frame, "TOPLEFT", x, -44)
        x = x + w + TAB_GAP
    end
    local ux = x + 1
    self.undoBtn:SetWidth(max(80, TAB_RIGHT - ux))
    self.undoBtn:ClearAllPoints()
    self.undoBtn:SetPoint("TOPLEFT", self.frame, "TOPLEFT", ux, -44)
end

-- the active tab is highlighted (and its label coloured, so it also reads on clients without LockHighlight)
function HistoryUI:UpdateTabs()
    local sig = {}
    for _, t in ipairs(TAB_KEYS) do
        local btn = self[t[1]]
        local active = t[2] == self.activeTab
        if active and btn.LockHighlight then btn:LockHighlight() elseif btn.UnlockHighlight then btn:UnlockHighlight() end
        btn.active = active
        local label = Addon:L(t[3])
        btn:SetText(active and ("|cff34d399" .. label .. "|r") or label)
        sig[#sig + 1] = label
    end
    sig = table.concat(sig, "\1")
    if sig ~= self.tabSig then -- the widths follow the texts (language change), not every refresh
        self.tabSig = sig
        self:LayoutTabs()
    end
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
    self:UpdateTabs()
    if self.activeTab == "PEOPLE" then self:StashNote() else self:CloseNote() end
    if self.wishBtn then
        if self.activeTab == "WISH" then self.wishBtn:Show() else self.wishBtn:Hide() end
    end

    self:ClearPool(self.leftRows)
    self:ClearPool(self.rightRows)
    self.statsPanel:Hide()
    self.emptyText:Hide()
    self.dropsNote:Hide()

    if self.activeTab == "STATS" then
        self.leftView:Hide()
        self.rightView:Hide()
        self.leftBar:Hide()
        self.rightBar:Hide()
        self.filterBar:Hide()
        self:RenderStats()
        return
    end
    if self.activeTab == "WISH" then
        self.rightView:Hide()
        self.rightBar:Hide()
        self.filterBar:Hide()
        self.leftView:Show()
        self:RenderWishTab()
        return
    end
    if self.activeTab == "DEBTS" then
        self.rightView:Hide()
        self.rightBar:Hide()
        self.filterBar:Hide()
        self.leftView:Show()
        self:RenderDebtsTab()
        return
    end
    self.leftView:Show()
    self.rightView:Show()
    self.filterBar:Show()
    -- the filters that make sense in this tab
    local custom = self.activeTab == "CUSTOM"
    local drops = self.activeTab == "DROPS"
    local people = self.activeTab == "PEOPLE"
    if custom then self.qualBtn:Hide() else self.qualBtn:Show() end
    if people then
        -- 6d: the quality button is the filter (everyone, guild, friends, group), the third one the sort order
        self.qualBtn:SetText(Addon:L("PEOPLE_FILTER_" .. self.peopleFilter))
    elseif not custom then
        self.qualBtn:SetText(self.qualityFilter == -1 and Addon:L("HIST_ALL_QUALITIES") or Addon:L("QUALITY_" .. tostring(self.qualityFilter)))
    end
    self.typeBtn:SetWidth(125)
    if people then
        self.typeBtn:SetText(Addon:L("PEOPLE_SORT", Addon:L("PEOPLE_SORT_" .. self.peopleSort)))
        FitText(self.typeBtn, 125)
    elseif custom then
        local kindKey = ({ DEATHROLL = "ROLL_DEATHROLL", RAID = "RAID_TITLE", TOURNAMENT = "TOUR_HIST_KIND" })[self.customKind] or "ROLL_CUSTOM"
        self.typeBtn:SetText(self.customKind == "ALL" and Addon:L("HIST_ALL_TYPES") or Addon:L(kindKey))
    elseif drops then
        -- the third filter of the drop table is the character (as in the statistics), not the kind of roll
        self.typeBtn:SetText(self.dropsChar or Addon:L("HIST_ALL_CHARS"))
        FitButton(self.typeBtn, 125)
    else
        self.typeBtn:SetText(GetTypeFilterLabel(self.typeFilter))
    end

    if custom then
        self:RenderCustomTab()
    elseif drops then
        self:RenderDropsTab()
    elseif people then
        self:RenderPeopleTab()
    else
        self:RenderRunsTab()
    end
end

local function EmptyBoth(self, textKey)
    self.leftList, self.rightList, self.rightTotal = {}, {}, 4
    self:BindLeftWindow()
    self:BindRightWindow()
    self.emptyText:SetText(Addon:L(textKey))
    self.emptyText:Show()
end

-- C14 / C19: the wish list of this character and the notes about players (own data, nothing here is removed by itself)
function HistoryUI:RenderWishTab()
    local list = {}
    for _, w in ipairs(Addon.Wishlist:List()) do list[#list + 1] = { wish = w } end
    for _, n in ipairs(Addon.Notes:List()) do list[#list + 1] = { note = n } end
    self.leftList, self.rightList, self.rightTotal = list, {}, 4
    self.rightRun, self.rightCustom = nil, nil
    self:BindLeftWindow()
    self:BindRightWindow()
    self.emptyText:ClearAllPoints()
    self.emptyText:SetPoint("CENTER", self.rightView, "CENTER", 0, 0)
    local text = Addon:L(#list == 0 and "LIST_EMPTY" or "LIST_HINT")
    for _, e in ipairs(list) do
        if e.wish and self.selectedListKey == "w" .. tostring(e.wish.id) then
            text = (e.wish.link or Addon.Wishlist:Describe(e.wish)) .. "\n\n" .. text
            break
        elseif e.note and self.selectedListKey == "n" .. tostring(e.note.key) then
            text = tostring(e.note.entry.name or "?") .. ": " .. tostring(e.note.entry.text or "") .. "\n\n" .. text
            break
        end
    end
    self.emptyText:SetText(text)
    self.emptyText:Show()
end

-- C6: the debt book: open debts first, settled ones after them; nothing here is removed by itself
function HistoryUI:RenderDebtsTab()
    local list = {}
    for _, d in ipairs(Addon.Ledger:All()) do if not d.settledAt then list[#list + 1] = { debt = d } end end
    for _, d in ipairs(Addon.Ledger:All()) do if d.settledAt then list[#list + 1] = { debt = d } end end
    self.leftList, self.rightList, self.rightTotal = list, {}, 4
    self.rightRun, self.rightCustom = nil, nil
    self:BindLeftWindow()
    self:BindRightWindow()
    self.emptyText:ClearAllPoints()
    self.emptyText:SetPoint("CENTER", self.rightView, "CENTER", 0, 0)
    local text = Addon:L(#list == 0 and "DEBT_EMPTY" or "DEBT_HINT")
    for _, e in ipairs(list) do
        -- the list is narrow: the selected debt is written out here
        if e.debt.id == self.selectedDebtId then text = Addon.Ledger:Describe(e.debt) .. "\n\n" .. text break end
    end
    self.emptyText:SetText(text)
    self.emptyText:Show()
end

function HistoryUI:RenderRunsTab()
    local runs = ForeverRollDB.runs or {}
    self.rightCustom = nil
    self.rightRun = nil
    if #runs == 0 then return EmptyBoth(self, "HIST_NO_RUNS") end
    self:BuildRunList()
    if #self.leftList == 0 then return EmptyBoth(self, "HIST_NO_MATCH") end
    local selectedVisible = false
    for _, e in ipairs(self.leftList) do
        if e.run.id == self.selectedRunId then selectedVisible = true break end
    end
    if not selectedVisible then
        self.selectedRunId = self.leftList[1].run.id
        self.rightY = 0
    end
    local selectedRun = Addon.History:FindRunById(self.selectedRunId)
    self.rightRun = selectedRun
    self:BuildItemList(selectedRun)
    self:BindLeftWindow()
    self:BindRightWindow()
    if #self.rightList == 0 then
        local anyItems = selectedRun and #(selectedRun.items or {}) > 0
        self.emptyText:SetText(Addon:L(anyItems and "HIST_NO_MATCH" or "HIST_RUN_EMPTY"))
        self.emptyText:Show()
    end
end

-- C18: the personal drop table (own observation of the saved runs; the note below the lists says so)
function HistoryUI:RenderDropsTab()
    self.rightRun, self.rightCustom = nil, nil
    self.dropsNote:SetText(Addon:L("DROPS_NOTE"))
    self.dropsNote:Show()
    local idx = Addon.Drops:Get(self.dropsChar)
    if #idx.groups == 0 then return EmptyBoth(self, self.dropsChar and "HIST_NO_MATCH" or "DROPS_EMPTY") end
    self:BuildDropLists()
    if #self.leftList == 0 then return EmptyBoth(self, "HIST_NO_MATCH") end
    local selected
    for _, e in ipairs(self.leftList) do
        if e.drop.key == self.selectedDropKey then selected = e.drop break end
    end
    if not selected then
        selected = self.leftList[1].drop
        self.selectedDropKey = selected.key
        self.rightY = 0
    end
    self:BuildDropRows(selected)
    self:BindLeftWindow()
    self:BindRightWindow()
end

-- ---------------------------------------------------------------------------------------------------
-- 6d: the people view. The aggregation lives in Addon.People (built once per state of the history); this only filters,
-- sorts and shows it.
-- ---------------------------------------------------------------------------------------------------
local PEOPLE_STATUS = {
    NOGUILD = "PEOPLE_NOGUILD", LOADING = "PEOPLE_GUILD_LOADING", EMPTY = "PEOPLE_NOFRIENDS",
    NOGROUP = "PEOPLE_NOGROUP", UNAVAILABLE = "PEOPLE_UNAVAILABLE",
}

function HistoryUI:RenderPeopleTab()
    self.rightRun, self.rightCustom = nil, nil
    local People = Addon.People
    self.dropsNote:SetText(Addon:L("PEOPLE_NOTE"))
    self.dropsNote:Show()
    People:Prepare(self.peopleFilter) -- guild and friend lists are asked for (not more often than every 20 seconds)
    if #People:Get().list == 0 then return EmptyBoth(self, "PEOPLE_EMPTY") end
    local people, status = People:List(self.peopleFilter, self.peopleSort, self.searchText)
    if status ~= "OK" then return EmptyBoth(self, PEOPLE_STATUS[status] or "PEOPLE_UNAVAILABLE") end
    if #people == 0 then return EmptyBoth(self, "HIST_NO_MATCH") end
    local list, selected = {}, nil
    for i, p in ipairs(people) do
        list[i] = p.entry
        if p.key == self.selectedPersonKey then selected = p end
    end
    self.leftList = list
    if not selected then
        selected = people[1]
        self.selectedPersonKey = selected.key
        self.rightY = 0
    end
    self:BuildPeopleRows(selected)
    self:BindLeftWindow()
    self:BindRightWindow()
end

-- the detail rows of one person: summary, Deathroll record, debts, note, then the lists
function HistoryUI:BuildPeopleRows(p)
    local People = Addon.People
    local d = People:Detail(p)
    local list, top, heights, y = {}, {}, {}, 4
    local function add(row, h)
        list[#list + 1] = row
        top[#list], heights[#list] = y, h
        y = y + h + 4
    end
    local function text(s) add({ kind = "text", text = s }, PEOPLE_H_TEXT) end
    local function head(s) add({ kind = "head", text = s }, PEOPLE_H_HEAD) end
    local short = Addon:DisplayName(People:Name(p))
    add({ kind = "sum", text = People:Label(p), meta = Addon:L("PEOPLE_SUM", p.shared, p.wins, p.need, p.greed, p.de) }, PEOPLE_H_SUM)
    text(Addon:L("PEOPLE_LUCK", format("%+.1f", p.luck), p.wins, p.expected))
    local ago = Addon.Notes:AgoText(p.last)
    text(Addon:L("PEOPLE_LAST", HistoryUI.FormatWhen(p.last) .. (ago and ("  |cff94a3b8(" .. ago .. ")|r") or "")))
    local rw, rl, streak = People:Rival(p)
    if rw + rl > 0 then
        local line = Addon:L("RIVAL_RECORD", short, rw, rl)
        if streak and streak >= 2 then line = line .. ", " .. Addon:L("RIVAL_STREAK_WIN", streak)
        elseif streak and streak <= -2 then line = line .. ", " .. Addon:L("RIVAL_STREAK_LOSS", -streak) end
        text("|cfff87171" .. line .. "|r")
    end
    local debts, _, ambiguous = People:Debts(p)
    for _, e in ipairs(debts) do text((e.dir == "I_OWE" and "|cfff87171" or "|cff34d399") .. Addon.Ledger:Describe(e) .. "|r") end
    if ambiguous then text("|cff94a3b8" .. Addon:L("PEOPLE_DEBT_AMBIG") .. "|r") end
    local note = Addon.Notes:Get(People:NoteName(p))
    add({ kind = "note", p = p, text = note and ("|cff93c5fd" .. Addon:L("PEOPLE_NOTE_EDIT", tostring(note.text or "")) .. "|r") or ("|cff94a3b8" .. Addon:L("PEOPLE_NOTE_ADD") .. "|r") }, PEOPLE_H_HEAD)
    if #d.won > 0 then
        head(Addon:L("PEOPLE_H_ITEMS", d.wonN))
        for _, it in ipairs(d.won) do
            local tag = it.tag and (" |cff94a3b8[" .. Addon:L(it.tag == "AWARD" and "PEOPLE_TAG_AWARD" or "PEOPLE_TAG_RAID") .. "]|r") or ""
            add({ kind = "item", icon = true, link = it.link, texture = it.texture, quality = it.quality, text = it.name, meta = HistoryUI.FormatWhen(it.at) .. tag }, PEOPLE_H_ITEM)
        end
    end
    if d.runN > 0 then
        head(Addon:L("PEOPLE_H_RUNS", d.runN))
        for _, r in ipairs(d.runs) do
            local run = r.run
            text((run.instanceName or Addon:L("HIST_OPEN_WORLD")) .. "  |cff94a3b8" .. HistoryUI.FormatWhen(run.startedAt) .. "|r")
            list[#list].kind, list[#list].run = "run", run
        end
    end
    if d.gameN > 0 then
        head(Addon:L("PEOPLE_H_DR", d.gameN))
        for _, g in ipairs(d.games) do
            local res = g.won and ("|cff34d399" .. Addon:L("PEOPLE_DR_WON")) or ("|cfff87171" .. Addon:L("PEOPLE_DR_LOST"))
            local bet = (tonumber(g.cr.bet) or 0) > 0 and ("  |  " .. Addon:FormatMoney(g.cr.bet)) or ""
            text(HistoryUI.FormatWhen(g.at) .. "  |  " .. res .. "|r  |  1-" .. tostring(g.cr.maxVal or "?") .. bet)
        end
    end
    if d.vsN > 0 then
        head(Addon:L("PEOPLE_H_VS", d.vsN))
        for _, v in ipairs(d.vs) do
            local result = v.winner == "THEY" and Addon:L("PEOPLE_THEY_WON", short) or (v.winner == "YOU" and Addon:L("PEOPLE_YOU_WON") or Addon:L("PEOPLE_OTHER_WON"))
            local meta = Addon:L("PEOPLE_YOU") .. " " .. tostring(v.mine or "-") .. "  |  " .. short .. " " .. tostring(v.theirs or "-")
                .. (v.tier and (" (" .. GetRollLabel(v.tier) .. ")") or "") .. "  |  " .. result
            if v.item then
                add({ kind = "vs", icon = true, link = v.item.itemLink, texture = v.item.texture, quality = v.item.quality,
                    text = v.item.itemName or v.item.itemLink or "?", meta = meta }, PEOPLE_H_ITEM)
            else
                local cr = v.cr
                local title
                if cr.kind == "TOURNAMENT" then title = Addon:L("PEOPLE_VS_TOURNAMENT")
                elseif cr.kind == "RAID" then title = Addon:L("RAID_TITLE") .. " " .. tostring(cr.itemName or Addon:L("RAID_ITEM_NONE"))
                else title = format("%s (%d-%d)", Addon:L("ROLL_CUSTOM"), cr.minVal or 1, cr.maxVal or 100) end
                add({ kind = "vs", text = title .. "  |cff94a3b8" .. HistoryUI.FormatWhen(v.at) .. "|r", meta = meta }, PEOPLE_H_ITEM)
            end
        end
    end
    self.rightList, self.rightTop, self.rightH, self.rightTotal = list, top, heights, y
end

function HistoryUI:RenderCustomTab()
    local all = ForeverRollDB.customRolls or {}
    self.rightRun = nil
    self.rightCustom = nil
    if #all == 0 then return EmptyBoth(self, "HIST_NO_CUSTOM") end
    self:BuildCustomLists()
    if #self.leftList == 0 then return EmptyBoth(self, "HIST_NO_MATCH") end
    local selected
    for _, e in ipairs(self.leftList) do
        if e.cr.id == self.selectedCustomId then selected = e.cr break end
    end
    if not selected then
        selected = self.leftList[1].cr
        self.selectedCustomId = selected.id
        self.rightY = 0
    end
    local list, top, heights, y = {}, {}, {}, 4
    local entries = selected.rolls or {}
    if selected.kind == "AWARD" then
        entries = Addon.MasterLoot.Lines(selected) -- C11: what was given to whom, when, and how it ended
    end
    if selected.kind == "TOURNAMENT" and type(selected.tournament) == "table" then
        -- C9b: the bracket as lines (the same text as in the window), then the winner
        local tn = selected.tournament
        entries = Addon.Tournament.TreeLines({ players = tn.players or {}, rounds = tn.rounds or {} }, 0, 0, false)
        if selected.winner then entries[#entries + 1] = "|cff34d399" .. Addon:L("TOUR_HIST_WON", selected.winner) .. "|r" end
    end
    for _, r in ipairs(entries) do
        list[#list + 1] = r
        top[#list] = y
        heights[#list] = CUSTOM_ROW_H - 6
        y = y + CUSTOM_ROW_H
    end
    self.rightList, self.rightTop, self.rightH, self.rightTotal = list, top, heights, y
    self.rightCustom = selected
    self:BindLeftWindow()
    self:BindRightWindow()
end

-- ---------------------------------------------------------------------------------------------------
-- D5: statistics: tiles, ten bars for the distribution of the rolls, filters, loot and /roll apart
-- ---------------------------------------------------------------------------------------------------
local BAR_MAX_H = 56

local function Tile(parent, x, y, w)
    local t = CreateFrame("Frame", nil, parent, BACKDROP_TPL)
    t:SetSize(w, 52)
    t:SetPoint("TOPLEFT", x, y)
    if t.SetBackdrop then
        t:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", tile = false, edgeSize = 1 })
        t:SetBackdropColor(0.07, 0.09, 0.14, 0.9)
        t:SetBackdropBorderColor(0.20, 0.28, 0.38, 0.85)
    end
    t.value = t:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    t.value:SetPoint("TOP", 0, -8)
    t.label = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t.label:SetPoint("BOTTOM", 0, 6)
    t.label:SetWidth(w - 8)
    t.label:SetWordWrap(false)
    return t
end

local function BarChart(parent, x, y)
    local chart = CreateFrame("Frame", nil, parent)
    chart:SetSize(300, BAR_MAX_H + 16)
    chart:SetPoint("TOPLEFT", x, y)
    chart.bars = {}
    for i = 1, 10 do
        local bar = chart:CreateTexture(nil, "ARTWORK")
        bar:SetColorTexture(0.22, 0.74, 0.97, 0.9)
        bar:SetSize(24, 1)
        bar:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", 16 + (i - 1) * 28, 14)
        chart.bars[i] = bar
        local lbl = chart:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        lbl:SetPoint("TOP", bar, "BOTTOM", 0, -1)
        lbl:SetText(tostring((i - 1) * 10 + 1))
    end
    return chart
end

local function SetBars(chart, buckets)
    local top = 1
    for i = 1, 10 do top = max(top, buckets[i] or 0) end
    for i = 1, 10 do
        local v = buckets[i] or 0
        chart.bars[i]:SetHeight(max(1, floor(v / top * BAR_MAX_H)))
        chart.bars[i].count = v
    end
end

function HistoryUI:BuildStatsPanel(f)
    local p = CreateFrame("Frame", nil, f)
    p:SetPoint("TOPLEFT", 16, -76)
    p:SetSize(668, 372)
    p:Hide()

    local charBtn = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    charBtn:SetSize(220, 22)
    charBtn:SetPoint("TOPLEFT", 0, 0)
    charBtn:SetScript("OnClick", function(btn)
        local items = { { label = Addon:L("HIST_ALL_CHARS"), value = false } }
        for _, c in ipairs(Addon.History:ListChars()) do items[#items + 1] = { label = c, value = c } end
        Addon.ChoiceMenu:Show(btn, items, function(item)
            HistoryUI.statsChar = item.value or nil
            HistoryUI:Refresh()
        end)
    end)
    p.charBtn = charBtn

    local periodBtn = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    periodBtn:SetSize(160, 22)
    periodBtn:SetPoint("LEFT", charBtn, "RIGHT", 8, 0)
    periodBtn:SetScript("OnClick", function(btn)
        Addon.ChoiceMenu:Show(btn, {
            { label = Addon:L("HIST_PERIOD_ALL"), value = 0 },
            { label = Addon:L("HIST_PERIOD_7"), value = 7 },
            { label = Addon:L("HIST_PERIOD_30"), value = 30 },
        }, function(item)
            HistoryUI.statsDays = item.value
            HistoryUI:Refresh()
        end)
    end)
    p.periodBtn = periodBtn

    -- M2: all own characters side by side
    local altBtn = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    altBtn:SetSize(170, 22)
    altBtn:SetPoint("LEFT", periodBtn, "RIGHT", 8, 0)
    altBtn:SetScript("OnClick", function()
        HistoryUI.statsAlts = not HistoryUI.statsAlts
        HistoryUI:Refresh()
    end)
    p.altBtn = altBtn
    p.altText = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    p.altText:SetPoint("TOPLEFT", 0, -38)
    p.altText:SetWidth(668)
    p.altText:SetJustifyH("LEFT")
    p.altText:SetJustifyV("TOP")
    p.altText:SetSpacing(6)
    p.altText:Hide()

    p.lootHeader = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    p.lootHeader:SetPoint("TOPLEFT", 0, -34)
    p.tiles = {
        wins = Tile(p, 0, -54, 150), rolls = Tile(p, 158, -54, 150), luck = Tile(p, 316, -54, 170), streak = Tile(p, 494, -54, 150),
    }
    p.lootChart = BarChart(p, 0, -118)
    p.lootText = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    p.lootText:SetPoint("TOPLEFT", 320, -124)
    p.lootText:SetJustifyH("LEFT")
    p.lootText:SetSpacing(4)

    p.customHeader = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    p.customHeader:SetPoint("TOPLEFT", 0, -210)
    p.customChart = BarChart(p, 0, -232)
    p.customText = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    p.customText:SetPoint("TOPLEFT", 320, -238)
    p.customText:SetJustifyH("LEFT")
    p.customText:SetSpacing(4)

    p.rivalText = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    p.rivalText:SetPoint("TOPLEFT", 0, -306)
    p.rivalText:SetJustifyH("LEFT")
    -- M8: which Deathroll season the rivals show
    local seasonBtn = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    seasonBtn:SetSize(220, 20)
    seasonBtn:SetPoint("TOPLEFT", 440, -302)
    seasonBtn:SetScript("OnClick", function(btn)
        Addon.ChoiceMenu:Show(btn, {
            { label = Addon:L("SEASON_ALL"), value = "ALL" },
            { label = Addon:L("SEASON_MONTH"), value = "MONTH" },
            { label = Addon:L("SEASON_LAST"), value = "LAST" },
        }, function(item)
            HistoryUI.statsSeason = item.value
            HistoryUI:Refresh()
        end)
    end)
    p.seasonBtn = seasonBtn
    -- what the alt view hides
    p.mainParts = { p.lootHeader, p.tiles.wins, p.tiles.rolls, p.tiles.luck, p.tiles.streak, p.lootChart, p.lootText,
        p.customHeader, p.customChart, p.customText, p.rivalText, seasonBtn }
    p.totalText = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    p.totalText:SetPoint("BOTTOMLEFT", 0, 0)
    p.totalText:SetJustifyH("LEFT")
    return p
end

local function ShowIf(f, on) if on then f:Show() else f:Hide() end end

function HistoryUI:RenderStats()
    local p = self.statsPanel
    p:Show()
    local s = Addon.History:GetStatsEx({ char = self.statsChar, days = self.statsDays })
    local loot, custom = s.loot, s.custom
    p.charBtn:SetText(Addon:L("HIST_STATS_CHAR", self.statsChar or Addon:L("HIST_ALL_CHARS")))
    p.periodBtn:SetText(Addon:L(self.statsDays == 7 and "HIST_PERIOD_7" or self.statsDays == 30 and "HIST_PERIOD_30" or "HIST_PERIOD_ALL"))
    p.altBtn:SetText(Addon:L(self.statsAlts and "HIST_ALTS_BACK" or "HIST_ALTS"))
    ShowIf(p.charBtn, not self.statsAlts)
    for _, part in ipairs(p.mainParts) do ShowIf(part, not self.statsAlts) end
    ShowIf(p.altText, self.statsAlts)
    if self.statsAlts then
        self:RenderAlts(p)
        self.emptyText:Hide()
        return
    end
    p.lootHeader:SetText("|cff34d399" .. Addon:L("HIST_STATS_LOOT") .. "|r")
    p.customHeader:SetText("|cff38bdf8" .. Addon:L("HIST_STATS_ROLLS") .. "|r")

    p.tiles.wins.value:SetText(tostring(loot.wins))
    p.tiles.wins.label:SetText(Addon:L("HIST_TILE_WINS"))
    p.tiles.rolls.value:SetText(tostring(loot.rolls))
    p.tiles.rolls.label:SetText(Addon:L("HIST_TILE_ROLLS"))
    if loot.luckPercent then
        p.tiles.luck.value:SetText((loot.luckPercent >= 0 and "|cff34d399" or "|cfff87171") .. format("%+.0f%%", loot.luckPercent) .. "|r")
    else
        p.tiles.luck.value:SetText("|cff94a3b8-|r")
    end
    p.tiles.luck.label:SetText(Addon:L("HIST_STAT_LUCK"))
    p.tiles.streak.value:SetText(tostring(loot.bestStreak))
    p.tiles.streak.label:SetText(Addon:L("HIST_TILE_STREAK"))

    SetBars(p.lootChart, loot.buckets)
    p.lootText:SetText(table.concat({
        Addon:L("HIST_STAT_AVG_ROLL") .. ":  |cff38bdf8" .. format("%.1f", loot.avg) .. "|r",
        Addon:L("HIST_STAT_CRIT100") .. ":  |cfffbbf24" .. loot.crit100 .. "|r",
        Addon:L("HIST_STAT_FAIL1") .. ":  |cfff87171" .. loot.fail1 .. "|r",
        loot.luckPercent and (Addon:L("HIST_LUCK_VALUE", loot.luckWins, loot.luckExpected, format("%+.0f%%", loot.luckPercent)))
            or ("|cff94a3b8" .. Addon:L("HIST_LUCK_FEW", loot.luckRolls, 20) .. "|r"),
    }, "\n"))

    SetBars(p.customChart, custom.buckets)
    p.customText:SetText(table.concat({
        Addon:L("HIST_TILE_ROLLS") .. ":  |cffffffff" .. custom.rolls .. "|r",
        Addon:L("HIST_STAT_AVG_ROLL") .. ":  |cff38bdf8" .. format("%.1f", custom.avg) .. "|r",
        Addon:L("HIST_STAT_DEATHROLL") .. ":  |cff34d399" .. custom.drWins .. "|r / |cfff87171" .. custom.drLosses .. "|r",
    }, "\n"))

    -- C7: the three most played rivals
    local lines = {}
    local season = Addon.History.SeasonKey(self.statsSeason)
    p.seasonBtn:SetText(Addon:L("SEASON_BTN", Addon:L(self.statsSeason == "MONTH" and "SEASON_MONTH" or self.statsSeason == "LAST" and "SEASON_LAST" or "SEASON_ALL")))
    for i, r in ipairs(Addon.History:GetRivals(self.statsChar, season).list) do
        if i > 3 then break end
        local line = Addon:L("RIVAL_RECORD", Addon:DisplayName(r.name), r.wins, r.losses)
        if r.streak >= 2 then line = line .. ", " .. Addon:L("RIVAL_STREAK_WIN", r.streak)
        elseif r.streak <= -2 then line = line .. ", " .. Addon:L("RIVAL_STREAK_LOSS", -r.streak) end
        lines[#lines + 1] = line
    end
    p.rivalText:SetText(#lines > 0 and ("|cff38bdf8" .. Addon:L("RIVAL_TITLE") .. "|r\n" .. table.concat(lines, "\n")) or "")
    local g = Addon.History:GetStats()
    p.totalText:SetText(Addon:L("HIST_STAT_RUNS") .. ": " .. g.totalRuns .. "   " .. Addon:L("HIST_STAT_ITEMS") .. ": " .. g.totalItems)
    self.emptyText:Hide()
end

-- M2: one line per own character
function HistoryUI:RenderAlts(p)
    local list = Addon.History:GetAltOverview(self.statsDays)
    local lines = { "|cff34d399" .. Addon:L("HIST_ALTS_TITLE") .. "|r" }
    for i, a in ipairs(list) do
        if i > 12 then
            lines[#lines + 1] = "|cff94a3b8" .. Addon:L("HIST_ALTS_MORE", #list - 12) .. "|r"
            break
        end
        local luck = a.luck and ((a.luck >= 0 and "|cff34d399" or "|cfff87171") .. format("%+.0f%%", a.luck) .. "|r") or "|cff94a3b8-|r"
        lines[#lines + 1] = Addon:L("HIST_ALTS_LINE", "|cffffffff" .. Addon:StripRealm(a.name) .. "|r", a.runs, a.rolls, a.wins, luck,
            a.drWins, a.drLosses, a.last > 0 and HistoryUI.FormatWhen(a.last) or "-")
    end
    if #list == 0 then lines[#lines + 1] = "|cff94a3b8" .. Addon:L("HIST_ALTS_NONE") .. "|r" end
    p.altText:SetText(table.concat(lines, "\n"))
end

-- ---------------------------------------------------------------------------------------------------
-- build (only on the first open)
-- ---------------------------------------------------------------------------------------------------
function HistoryUI:Initialize()
    if self.frame then return end

    local f = CreateFrame("Frame", "ForeverRollHistoryFrame", UIParent, BACKDROP_TPL)
    f:SetSize(700, 460)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:SetClampedToScreen(true) -- dragged or stored: the window never leaves the screen
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetScript("OnHide", function()
        Addon:DropFocus(f) -- a search box that keeps the keyboard swallows every key
        MenuClose()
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
        tinsert(UISpecialFrames, "ForeverRollHistoryFrame")
    end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -14)
    title:SetText("|cff34d399" .. Addon:L("HIST_TITLE") .. "|r")
    self.titleText = title

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)

    local function MakeTab(x, w, text, tabKey)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(w, 24)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", x, -44)
        b:SetText(text)
        b:SetScript("OnClick", function()
            self.activeTab = tabKey
            self.leftY, self.rightY = 0, 0
            self:Refresh()
        end)
        return b
    end
    -- seven tabs: the widths follow the texts (LayoutTabs), one pixel between them, the undo button takes the rest
    self.tabRuns = MakeTab(16, 98, Addon:L("HIST_TAB_RUNS"), "RUNS")
    self.tabCustom = MakeTab(116, 84, Addon:L("HIST_TAB_CUSTOM"), "CUSTOM")
    self.tabStats = MakeTab(202, 88, Addon:L("HIST_TAB_STATS"), "STATS")
    self.tabDebts = MakeTab(292, 66, Addon:L("HIST_TAB_DEBTS"), "DEBTS")
    self.tabWish = MakeTab(360, 74, Addon:L("HIST_TAB_WISH"), "WISH")
    self.tabDrops = MakeTab(436, 48, Addon:L("HIST_TAB_DROPS"), "DROPS")
    self.tabPeople = MakeTab(486, 66, Addon:L("HIST_TAB_PEOPLE"), "PEOPLE")

    local undoBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    undoBtn:SetSize(196, 24)
    undoBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 488, -44)
    undoBtn:SetScript("OnClick", function()
        if not Addon.History:Undo() then Addon:Print(Addon:L("HIST_UNDO_NONE")) end
    end)
    undoBtn:Hide()
    self.undoBtn = undoBtn
    self.frame = f -- LayoutTabs anchors to it
    self:LayoutTabs()

    local exportBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    exportBtn:SetSize(100, 22)
    exportBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -50, -10)
    exportBtn:SetText(Addon:L("BTN_EXPORT"))
    exportBtn:SetScript("OnClick", function()
        if Addon.Export then Addon.Export:Show() end
    end)
    self.exportBtn = exportBtn

    -- C12: the soft reserve window (its own window; this is only a way in)
    local srBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    srBtn:SetSize(100, 22)
    srBtn:SetPoint("RIGHT", exportBtn, "LEFT", -6, 0)
    srBtn:SetText(Addon:L("BTN_SR"))
    FitButton(srBtn, 100)
    srBtn:SetScript("OnClick", function()
        if Addon.SoftResUI then Addon.SoftResUI:Show("IMPORT") end
    end)
    self.srBtn = srBtn

    -- the text import of the wish list: a way in, shown on the wish tab only
    local wishBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    wishBtn:SetSize(100, 22)
    wishBtn:SetPoint("RIGHT", srBtn, "LEFT", -6, 0)
    wishBtn:SetText(Addon:L("BTN_WISH_IMPORT"))
    FitButton(wishBtn, 100)
    wishBtn:SetScript("OnClick", function() HistoryUI:ShowWishImport() end)
    wishBtn:Hide()
    self.wishBtn = wishBtn

    local filterBar = CreateFrame("Frame", nil, f)
    filterBar:SetSize(668, 28)
    filterBar:SetPoint("TOPLEFT", 16, -74)
    filterBar:SetFrameLevel((f:GetFrameLevel() or 1) + 20) -- above rows that are scrolled halfway out of the list
    self.filterBar = filterBar

    local searchLbl = filterBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    searchLbl:SetPoint("LEFT", 0, 0)
    searchLbl:SetText(Addon:L("HIST_SEARCH"))
    self.searchLbl = searchLbl

    local searchBox = CreateFrame("EditBox", nil, filterBar, "InputBoxTemplate")
    Addon:RegisterFocusBox(searchBox)
    searchBox:SetSize(180, 22)
    searchBox:SetPoint("LEFT", searchLbl, "RIGHT", 8, 0)
    searchBox:SetAutoFocus(false)
    searchBox:SetScript("OnTextChanged", function(eb)
        -- every key press only notes the text; the lists are rebuilt once the typing has paused (D4)
        self.pendingSearch = eb:GetText() or ""
        self.searchToken = (self.searchToken or 0) + 1
        local token = self.searchToken
        if C_Timer and C_Timer.After then
            C_Timer.After(SEARCH_DELAY, function()
                if token == self.searchToken then
                    self.searchText = self.pendingSearch
                    self.leftY, self.rightY = 0, 0
                    self:Refresh()
                end
            end)
        else
            self.searchText = self.pendingSearch
            self:Refresh()
        end
    end)
    self.searchBox = searchBox

    local qualBtn = CreateFrame("Button", nil, filterBar, "UIPanelButtonTemplate")
    qualBtn:SetSize(145, 22)
    qualBtn:SetPoint("LEFT", searchBox, "RIGHT", 10, 0)
    qualBtn:SetText(Addon:L("HIST_ALL_QUALITIES"))
    self.qualBtn = qualBtn
    local qualOpts = { -1, 2, 3, 4 }
    qualBtn:SetScript("OnClick", function(btn)
        if self.activeTab == "PEOPLE" then
            -- 6d: everyone > guild > friends > current group
            local opts = Addon.People.FILTERS
            local nextIdx = 1
            for i, v in ipairs(opts) do
                if v == self.peopleFilter then nextIdx = (i % #opts) + 1 break end
            end
            self.peopleFilter = opts[nextIdx]
            self.leftY, self.rightY = 0, 0
            self:Refresh()
            return
        end
        local nextIdx = 1
        for i, v in ipairs(qualOpts) do
            if v == self.qualityFilter then nextIdx = (i % #qualOpts) + 1 break end
        end
        self.qualityFilter = qualOpts[nextIdx]
        btn:SetText(self.qualityFilter == -1 and Addon:L("HIST_ALL_QUALITIES") or Addon:L("QUALITY_" .. tostring(self.qualityFilter)))
        self.leftY, self.rightY = 0, 0
        self:Refresh()
    end)

    local typeBtn = CreateFrame("Button", nil, filterBar, "UIPanelButtonTemplate")
    typeBtn:SetSize(125, 22)
    typeBtn:SetPoint("LEFT", qualBtn, "RIGHT", 8, 0)
    typeBtn:SetText(Addon:L("HIST_ALL_TYPES"))
    self.typeBtn = typeBtn
    local typeOpts = { "ALL", "NEED", "GREED", "DE", "PASSED", "DIRECT" }
    local kindOpts = { "ALL", "CUSTOM", "DEATHROLL", "RAID", "TOURNAMENT" }
    typeBtn:SetScript("OnClick", function(btn)
        if self.activeTab == "PEOPLE" then
            -- 6d: the sort order, one after the other
            local opts = Addon.People.SORTS
            local nextIdx = 1
            for i, v in ipairs(opts) do
                if v == self.peopleSort then nextIdx = (i % #opts) + 1 break end
            end
            self.peopleSort = opts[nextIdx]
            self.leftY, self.rightY = 0, 0
            self:Refresh()
            return
        end
        if self.activeTab == "DROPS" then
            -- C18: pick a character, like in the statistics
            local items = { { label = Addon:L("HIST_ALL_CHARS"), value = false } }
            for _, c in ipairs(Addon.History:ListChars()) do items[#items + 1] = { label = c, value = c } end
            Addon.ChoiceMenu:Show(btn, items, function(item)
                self.dropsChar = item.value or nil
                self.leftY, self.rightY = 0, 0
                self:Refresh()
            end)
            return
        end
        local opts, cur = typeOpts, self.typeFilter
        if self.activeTab == "CUSTOM" then opts, cur = kindOpts, self.customKind end
        local nextIdx = 1
        for i, v in ipairs(opts) do
            if v == cur then nextIdx = (i % #opts) + 1 break end
        end
        if self.activeTab == "CUSTOM" then self.customKind = opts[nextIdx] else self.typeFilter = opts[nextIdx] end
        self.leftY, self.rightY = 0, 0
        self:Refresh()
    end)

    -- the two lists: a clipped view with a few reused rows, a bar and the mouse wheel
    local leftView = CreateFrame("Frame", nil, f)
    leftView:SetSize(218, LEFT_VIEW_H)
    leftView:SetPoint("TOPLEFT", 16, -108)
    if leftView.SetClipsChildren then leftView:SetClipsChildren(true) end
    leftView:EnableMouseWheel(true)
    leftView:SetScript("OnMouseWheel", LeftWheel)
    self.leftView = leftView

    local rightView = CreateFrame("Frame", nil, f)
    rightView:SetSize(412, RIGHT_VIEW_H)
    rightView:SetPoint("TOPLEFT", 252, -108)
    if rightView.SetClipsChildren then rightView:SetClipsChildren(true) end
    rightView:EnableMouseWheel(true)
    rightView:SetScript("OnMouseWheel", RightWheel)
    self.rightView = rightView

    self.leftBar = MakeScrollbar(f, "left", 236, LEFT_VIEW_H)
    self.rightBar = MakeScrollbar(f, "right", 668, RIGHT_VIEW_H)

    -- 6d: the note of a person is written in place of its row (one box, reused)
    local noteBox = CreateFrame("EditBox", nil, rightView, "InputBoxTemplate")
    Addon:RegisterFocusBox(noteBox)
    noteBox:SetSize(380, 22)
    noteBox:SetAutoFocus(false)
    noteBox:SetMaxLetters(120)
    noteBox:SetFrameLevel((rightView:GetFrameLevel() or 1) + 30)
    noteBox:SetScript("OnEnterPressed", function() self:SaveNote() end)
    noteBox:SetScript("OnEscapePressed", function() self:CloseNote() end)
    -- clicking beside the box is a finished note, not a discarded one (Enter, Escape and the X still decide)
    noteBox:SetScript("OnEditFocusLost", function(eb) if eb.person then self:SaveNote() end end)
    noteBox:Hide()
    self.noteBox = noteBox

    local emptyText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    emptyText:SetPoint("CENTER", rightView, "CENTER", 0, 0)
    emptyText:SetWidth(360)
    emptyText:Hide()
    self.emptyText = emptyText

    -- C18: says what the drop table is (shown only there)
    local dropsNote = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    dropsNote:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 4)
    dropsNote:SetWidth(668)
    dropsNote:SetJustifyH("LEFT")
    dropsNote:SetWordWrap(false)
    dropsNote:Hide()
    self.dropsNote = dropsNote

    self.statsPanel = self:BuildStatsPanel(f)
    self.frame = f
end

-- the text import of the wish list: one box, the preview below, nothing is saved before "Add". Built when first opened.
function HistoryUI:RefreshWishImport()
    local f = self.wishImport
    if not f then return end
    local plan = Addon.Wishlist:PlanImport(f.edit:GetText())
    f.plan = plan
    local empty = (f.edit:GetText() or ""):match("^%s*$") ~= nil
    f.summary:SetText(empty and Addon:L("WISH_IMP_HINT") or Addon.Wishlist:ImportSummary(plan))
    if #plan.new > 0 then f.apply:Enable() else f.apply:Disable() end
end

function HistoryUI:ShowWishImport(text)
    if not self.wishImport then
        local f = CreateFrame("Frame", "ForeverRollWishImportFrame", UIParent, BACKDROP_TPL)
        f:SetSize(520, 330)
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
        f:Hide()
        if UISpecialFrames then table.insert(UISpecialFrames, "ForeverRollWishImportFrame") end
        f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        f.title:SetPoint("TOPLEFT", 16, -14)
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -6, -6)
        close:SetScript("OnClick", function() f:Hide() end)
        f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.hint:SetPoint("TOPLEFT", 16, -42)
        f.hint:SetWidth(488)
        f.hint:SetHeight(44)
        f.hint:SetJustifyH("LEFT")
        f.hint:SetJustifyV("TOP")
        local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 16, -92)
        scroll:SetSize(468, 110)
        local edit = CreateFrame("EditBox", nil, scroll)
        Addon:RegisterFocusBox(edit)
        edit:SetMultiLine(true)
        edit:SetAutoFocus(false)
        edit:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
        edit:SetWidth(448)
        if edit.SetMaxBytes then edit:SetMaxBytes(64 * 1024) end
        scroll:SetScrollChild(edit)
        edit:SetScript("OnTextChanged", function() HistoryUI:RefreshWishImport() end)
        edit:SetScript("OnEscapePressed", function() f:Hide() end)
        f.edit = edit
        f.summary = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        f.summary:SetPoint("TOPLEFT", 16, -210)
        f.summary:SetWidth(488)
        f.summary:SetHeight(70)
        f.summary:SetJustifyH("LEFT")
        f.summary:SetJustifyV("TOP")
        f.apply = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        f.apply:SetSize(150, 24)
        f.apply:SetPoint("BOTTOMLEFT", 16, 16)
        f.apply:SetScript("OnClick", function()
            local n = Addon.Wishlist:ApplyImport(f.plan)
            Addon:Print(Addon:L("WISH_IMP_DONE", n))
            f:Hide()
        end)
        f.close = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        f.close:SetSize(110, 24)
        f.close:SetPoint("LEFT", f.apply, "RIGHT", 8, 0)
        f.close:SetScript("OnClick", function() f:Hide() end)
        -- closing it in any way throws the text away
        f:SetScript("OnHide", function() edit:SetText("") edit:ClearFocus() end)
        self.wishImport = f
    end
    local f = self.wishImport
    f.title:SetText("|cff34d399" .. Addon:L("WISH_IMP_TITLE") .. "|r")
    f.hint:SetText(Addon:L("WISH_IMP_TEXT"))
    f.apply:SetText(Addon:L("WISH_IMP_APPLY"))
    FitButton(f.apply, 150)
    f.close:SetText(Addon:L("WISH_IMP_CLOSE"))
    f:Show()
    f.edit:SetText(type(text) == "string" and text or "")
    self:RefreshWishImport()
    f.edit:SetFocus()
end

function HistoryUI:RefreshLocale()
    if not self.frame then return end
    self.titleText:SetText("|cff34d399" .. Addon:L("HIST_TITLE") .. "|r")
    self.searchLbl:SetText(Addon:L("HIST_SEARCH"))
    self.qualBtn:SetText(self.qualityFilter == -1 and Addon:L("HIST_ALL_QUALITIES") or Addon:L("QUALITY_" .. tostring(self.qualityFilter)))
    self.exportBtn:SetText(Addon:L("BTN_EXPORT"))
    self.srBtn:SetText(Addon:L("BTN_SR"))
    FitButton(self.srBtn, 100)
    self.wishBtn:SetText(Addon:L("BTN_WISH_IMPORT"))
    FitButton(self.wishBtn, 100)
    self:Refresh()
end
