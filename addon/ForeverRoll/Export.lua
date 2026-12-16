local addonName, Addon = ...

-- C17a: the loot history as CSV text in a window with the text preselected. Nothing is sent anywhere: the player
-- copies it. The text contains other players' names, so there is an option that replaces every name.
local Export = {}
Addon.Export = Export

local tostring, type, ipairs, pairs, tconcat = tostring, type, ipairs, pairs, table.concat
local format = string.format

local COLUMNS = { "run_start", "instance", "difficulty", "boss", "item_id", "item_name", "quality", "outcome",
    "winner", "win_type", "win_roll", "participants", "recorded_by", "roster" }

-- a cell: numbers as they are; text gets quotes when needed and is defused when a spreadsheet would read it as a
-- formula (first character = + - @, or a tab / carriage return)
function Export.Cell(v)
    if v == nil then return "" end
    if type(v) == "number" then return tostring(v) end
    if type(v) == "boolean" then return v and "true" or "false" end
    local s = tostring(v)
    local first = s:sub(1, 1)
    if first == "=" or first == "+" or first == "-" or first == "@" or first == "\t" or first == "\r" then
        s = "'" .. s
    end
    if s:find('[",;\r\n]') or s:find("^%s") or s:find("%s$") then
        s = '"' .. s:gsub('"', '""') .. '"'
    end
    return s
end

local function Row(cells)
    -- cells may be nil (no boss, no difficulty): walk by position, not with ipairs
    local out = {}
    for i = 1, #COLUMNS do out[i] = Export.Cell(cells[i]) end
    return tconcat(out, ",")
end

-- every name goes through one mapper: the same player gets the same "Player N" everywhere in the file
local function NewNamer(anonymize)
    local map, n = {}, 0
    return function(name)
        if name == nil or name == "" then return "" end
        if not anonymize then return name end
        local key = Addon:NormalizePlayerKey(name)
        if key == "" then key = tostring(name) end
        if not map[key] then
            n = n + 1
            map[key] = Addon:L("EXPORT_PLAYER", n)
        end
        return map[key]
    end
end

-- runs: a list of runs (default: all). opts.anonymize replaces every player name.
function Export:BuildCSV(runs, opts)
    opts = opts or {}
    local name = NewNamer(opts.anonymize)
    if runs == nil then
        Addon:EnsureDB()
        runs = ForeverRollDB.runs
    end
    local lines = { Row(COLUMNS) }
    for _, run in ipairs(runs) do
        local roster = {}
        for member in pairs(run.roster or {}) do -- full lower-case name -> class
            roster[#roster + 1] = member
        end
        table.sort(roster)
        for i, member in ipairs(roster) do roster[i] = name(member) end
        local rosterText = tconcat(roster, ";")
        for _, item in ipairs(run.items or {}) do
            local parts = {}
            for _, p in ipairs(item.participants or {}) do
                parts[#parts + 1] = format("%s:%s:%s", name(p.name), tostring(p.rollType or "?"), tostring(p.rollValue or ""))
            end
            lines[#lines + 1] = Row({
                Addon:FormatTimestamp(run.startedAt), run.instanceName, run.difficultyName, item.boss,
                item.itemID, item.itemName, item.quality, item.outcome, name(item.winner), item.winType, item.winRoll,
                tconcat(parts, ";"), name(run.char), rosterText,
            })
        end
    end
    return tconcat(lines, "\n")
end

function Export:Refresh()
    local f = self.frame
    if not f then return end
    local runs
    if self.selectedOnly and Addon.HistoryUI and Addon.HistoryUI.selectedRunId then
        local run = Addon.History:FindRunById(Addon.HistoryUI.selectedRunId)
        runs = run and { run } or {}
    end
    local text = self:BuildCSV(runs, { anonymize = self.anonymize })
    f.edit:SetText(text)
    f.edit:SetFocus()
    f.edit:HighlightText()
end

function Export:Show()
    if not self.frame then self:Build() end
    self.frame:Show()
    self:Refresh()
end

function Export:Build()
    local f = CreateFrame("Frame", "ForeverRollExportFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(560, 400)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", tile = false, edgeSize = 1 })
        f:SetBackdropColor(0.05, 0.07, 0.11, 0.97)
        f:SetBackdropBorderColor(0.24, 0.34, 0.48, 0.95)
    end
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText(Addon:L("EXPORT_TITLE"))
    f.title = title

    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", 14, -34)
    hint:SetPoint("RIGHT", -14, 0)
    hint:SetJustifyH("LEFT")
    hint:SetText(Addon:L("EXPORT_HINT"))
    f.hint = hint

    local anon = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    anon:SetPoint("TOPLEFT", 10, -60)
    anon:SetScript("OnClick", function(btn)
        Export.anonymize = btn:GetChecked() and true or false
        Export:Refresh()
    end)
    local anonLbl = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    anonLbl:SetPoint("LEFT", anon, "RIGHT", 2, 0)
    anonLbl:SetText(Addon:L("EXPORT_ANON"))
    f.anon = anon

    local sel = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    sel:SetPoint("TOPLEFT", 280, -60)
    sel:SetScript("OnClick", function(btn)
        Export.selectedOnly = btn:GetChecked() and true or false
        Export:Refresh()
    end)
    local selLbl = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    selLbl:SetPoint("LEFT", sel, "RIGHT", 2, 0)
    selLbl:SetText(Addon:L("EXPORT_SELECTED"))
    f.sel = sel

    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 14, -92)
    scroll:SetPoint("BOTTOMRIGHT", -34, 44)
    local edit = CreateFrame("EditBox", nil, scroll)
    Addon:RegisterFocusBox(edit)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
    edit:SetWidth(500)
    if edit.SetMaxLetters then edit:SetMaxLetters(0) end
    edit:SetScript("OnEscapePressed", function() f:Hide() end)
    scroll:SetScrollChild(edit)
    f.edit = edit

    local close = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    close:SetSize(100, 24)
    close:SetPoint("BOTTOMRIGHT", -14, 12)
    close:SetText(Addon:L("EXPORT_CLOSE"))
    close:SetScript("OnClick", function() f:Hide() end)
    f.close = close

    if UISpecialFrames then table.insert(UISpecialFrames, "ForeverRollExportFrame") end
    f:Hide()
    self.frame = f
end
