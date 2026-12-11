local _, Addon = ...

-- C19 / F11: what is known about a player, and the player's own notes. Only local; nothing is shared, sent or ranked.
-- Notes are the player's own data like the debt book: not part of the history, never removed by itself, deletable
-- (with undo). Statistics come from the stored runs, built once and kept until the data changes (never per frame).
local ipairs, pairs, type, tostring, tonumber = ipairs, pairs, type, tostring, tonumber
local floor = math.floor
local strlower = string.lower
local tinsert = table.insert

local Notes = { hinted = {}, known = nil }
Addon.Notes = Notes

local MAX_NOTES = 500
local MAX_TEXT = 120

local function Clean(text, maxLen)
    text = tostring(text or ""):gsub("[%c|]", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if #text <= maxLen then return text end
    return (text:sub(1, maxLen):gsub("[\194-\244][\128-\191]*$", "")) -- never half of an umlaut
end

-- name of a group member as it identifies the player: on Era with the realm when it is another one
local function UnitFull(unit)
    if not UnitExists or not UnitExists(unit) then return nil end
    local name = Addon:GetUnitNameSafe(unit)
    if name and not Addon.GetSurnameSeparator() then
        local _, realm = UnitName(unit)
        realm = Addon.SafeRead(realm)
        if type(realm) == "string" and realm ~= "" then name = name .. "-" .. realm:gsub("%s", "") end
    end
    return name
end

-- Era: rolls carry names without the realm; a member of the current group from another realm gets it back, so
-- that two players of the same name do not share a note
local function Resolve(name)
    if Addon.GetSurnameSeparator() or name:find("-", 1, true) then return name end
    local lower = strlower(name)
    local raid = IsInRaid and IsInRaid()
    for i = 1, raid and 40 or 4 do
        local full = UnitFull((raid and "raid" or "party") .. i)
        if full and strlower(Addon:StripRealm(full)) == lower then return full end
    end
    return name
end

-- the identity of a player: the full name (Forever: first and last name, Era: name and realm when it is known)
function Notes.Key(name)
    if type(name) ~= "string" or name == "" then return "" end
    name = Resolve(name)
    return Addon.History.RivalKey(name, name)
end
local Key = Notes.Key

function Notes:All()
    Addon:EnsureDB()
    return ForeverRollDB.notes
end

function Notes:Get(name)
    local k = Key(name)
    return k ~= "" and self:All()[k] or nil
end

function Notes:Refresh()
    if Addon.HistoryUI and Addon.HistoryUI.Refresh then Addon.HistoryUI:Refresh() end
end

function Notes:Delete(key)
    local old = self:All()[key]
    if not old then return nil end
    self:All()[key] = nil
    if Addon.History then Addon.History:PushOp({ kind = "NOTE", key = key, entry = old }) end
    self:Refresh()
    return "DELETED"
end

-- text = nil or empty deletes the note (the deletion can be undone). Returns "SET" | "DELETED" | nil.
function Notes:Set(name, text)
    local k = Key(name)
    if k == "" or Addon:IsLocalPlayer(name) then return nil end
    local all = self:All()
    text = Clean(text, MAX_TEXT)
    local old = all[k]
    if text == "" then
        return self:Delete(k)
    end
    if not old then
        local n = 0
        for _ in pairs(all) do n = n + 1 end
        if n >= MAX_NOTES then return nil end
    end
    -- overwriting a note keeps the old text for the undo, too
    if old and Addon.History then Addon.History:PushOp({ kind = "NOTE", key = k, entry = old }) end
    all[k] = { name = Resolve(name), text = text, createdAt = (old and old.createdAt) or ((time and time()) or 0) }
    self:Refresh()
    return "SET"
end

function Notes:Restore(key, entry)
    if key and entry then self:All()[key] = entry end
end

function Notes:List()
    local list = {}
    for k, e in pairs(self:All()) do list[#list + 1] = { key = k, entry = e } end
    table.sort(list, function(a, b) return (a.entry.name or "") < (b.entry.name or "") end)
    return list
end

-- ---------------------------------------------------------------------------------------------------
-- statistics per player, built from the stored runs
-- ---------------------------------------------------------------------------------------------------
local ROLLED = { NEED = true, GREED = true, DE = true }

function Notes:BuildIndex()
    Addon:EnsureDB()
    local byRoster, byPart = {}, {}
    local me = Addon:NormalizePlayerKey(Addon:GetPlayerName())
    local active = Addon.History and Addon.History.active
    for _, run in ipairs(ForeverRollDB.runs) do
        local at = run.updatedAt or run.startedAt or 0
        -- the run that is going on is not a shared past: everybody who joins now is in its roster
        for rk in pairs(run ~= active and run.roster or {}) do
            if rk ~= me then
                local e = byRoster[rk]
                if not e then e = { runs = 0, last = 0 } byRoster[rk] = e end
                e.runs = e.runs + 1
                if at > e.last then e.last = at end
            end
        end
        for _, item in ipairs(run.items or {}) do
            if not item.deleted then
                for _, p in ipairs(item.participants or {}) do
                    local k = Addon:NormalizePlayerKey(p.name)
                    if k ~= "" then
                        local e = byPart[k]
                        if not e then e = { rolls = 0, wins = 0 } byPart[k] = e end
                        if ROLLED[p.rollType] then e.rolls = e.rolls + 1 end
                        if p.isWinner then e.wins = e.wins + 1 end
                    end
                end
            end
        end
    end
    self.index = { byRoster = byRoster, byPart = byPart }
    self.indexVersion, self.indexActive = Addon.History and Addon.History.version or 0, active
    return self.index
end

function Notes:GetIndex()
    local v = Addon.History and Addon.History.version or 0
    if not self.index or self.indexVersion ~= v or self.indexActive ~= (Addon.History and Addon.History.active) then return self:BuildIndex() end
    return self.index
end

-- { runs, last, rolls, wins, duels = { wins, losses }, note } for a player; nil for the local player
function Notes:GetInfo(name)
    if type(name) ~= "string" or name == "" or Addon:IsLocalPlayer(name) then return nil end
    local idx = self:GetIndex()
    local roster = idx.byRoster[Addon:NormalizePlayerKey(name)]
    local part = idx.byPart[Addon:NormalizePlayerKey(name)]
    local full = Resolve(name)
    local rival = Addon.History and Addon.History:GetRivalRecord(full, full, Addon:GetPlayerName()) or nil
    local note = self:Get(name)
    return {
        runs = roster and roster.runs or 0,
        last = roster and roster.last or nil,
        rolls = part and part.rolls or 0,
        wins = part and part.wins or 0,
        duelWins = rival and rival.wins or 0,
        duelLosses = rival and rival.losses or 0,
        note = note and note.text or nil,
    }
end

function Notes:AgoText(at)
    if not at or at <= 0 or not time then return nil end
    local days = floor(math.max(0, time() - at) / 86400)
    if days < 1 then return Addon:L("AGO_TODAY") end
    if days == 1 then return Addon:L("AGO_YESTERDAY") end
    if days < 14 then return Addon:L("AGO_DAYS", days) end
    if days < 60 then return Addon:L("AGO_WEEKS", floor(days / 7)) end
    return Addon:L("AGO_MONTHS", floor(days / 30))
end

-- tooltip lines for a participant (name already colored by the caller); no line is invented
function Notes:TooltipLines(name)
    local info = self:GetInfo(name)
    if not info then return nil end
    local lines = {}
    if info.runs > 0 then
        local ago = self:AgoText(info.last)
        lines[#lines + 1] = Addon:L("PTIP_RUNS", info.runs) .. (ago and (", " .. Addon:L("PTIP_LAST", ago)) or "")
    end
    if info.rolls > 0 then lines[#lines + 1] = Addon:L("PTIP_ROLLS", info.rolls, info.wins) end
    if info.duelWins + info.duelLosses > 0 then lines[#lines + 1] = Addon:L("PTIP_DUELS", info.duelWins, info.duelLosses) end
    if info.note then lines[#lines + 1] = Addon:L("PTIP_NOTE", info.note) end
    if #lines == 0 then lines[1] = Addon:L("PTIP_NONE") end
    return lines
end

-- ---------------------------------------------------------------------------------------------------
-- C19: "played with X before" when somebody joins the group: once per player and group, not in a raid
-- ---------------------------------------------------------------------------------------------------
local function GroupKeys()
    local keys = {}
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    for i = 1, 4 do
        local unit = "party" .. i
        if i < n then
            local name = UnitFull(unit)
            if name and not Addon:IsLocalPlayer(name) then keys[Key(name)] = name end
        end
    end
    return keys
end

function Notes:HintFor(name)
    local info = self:GetInfo(name)
    if not info or (info.runs == 0 and not info.note) then return nil end
    local text
    if info.runs > 0 then
        local ago = self:AgoText(info.last)
        text = Addon:L("JOIN_HINT_RUNS", Addon:StripRealm(name), info.runs, ago or "?")
    else
        text = Addon:L("JOIN_HINT_NOTE", Addon:StripRealm(name))
    end
    if info.note then text = text .. " " .. Addon:L("PTIP_NOTE", info.note) end
    return text
end

function Notes:OnRosterUpdate()
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if n == 0 then
        self.known, self.hinted, self.inGroup = {}, {}, false -- the next group is a new group
        return
    end
    if IsInRaid and IsInRaid() then
        self.inGroup = true
        self.known = self.known or {}
        return -- no hints in a raid
    end
    local current = GroupKeys()
    if self.known == nil then
        self.known, self.inGroup = current, true -- first look after a load or /reload: nothing is "new"
        for k in pairs(current) do self.hinted[k] = true end
        return
    end
    self.inGroup = true
    if not Addon:GetConfig().groupJoinHint then
        self.known = current
        return
    end
    for k, name in pairs(current) do
        if not self.known[k] and not self.hinted[k] then
            self.hinted[k] = true
            local text = self:HintFor(name)
            if text then Addon:Print(text) end
        end
    end
    self.known = current
end

-- /fr note <name> [text]: without text the note is shown, "-" deletes it
function Notes:Slash(arg)
    arg = arg or ""
    -- a name with a blank (Forever: first and last name) is written in quotes: /fr note "Koala Baer" text
    local name, text = arg:match('^%s*"([^"]+)"%s*(.-)%s*$')
    if not name then
        name, text = arg:match("^%s*(%S+)%s*(.-)%s*$")
        -- without quotes: a first and last name that is known (group, notes, history) is taken as a whole
        local last, rest = (text or ""):match("^(%S+)%s*(.-)$")
        if last and Addon.GetSurnameSeparator() then
            local both = name .. " " .. last
            local info = self:GetInfo(both)
            local known = info and (info.note or info.runs > 0 or info.rolls > 0)
            if not known then
                local k = Addon:NormalizePlayerKey(both)
                known = Addon.History and Addon.History:RefreshRosterCache()[k] ~= nil
            end
            if known then name, text = both, rest end
        end
    end
    if not name or name == "" then
        Addon:Print(Addon:L("HELP_NOTE"))
        return
    end
    if text == "" then
        local note = self:Get(name)
        Addon:Print(note and ((note.name or name) .. ": " .. note.text) or Addon:L("NOTE_NONE", name))
        return
    end
    if text == "-" then text = "" end
    local result = self:Set(name, text)
    if result == "SET" then
        Addon:Print(Addon:L("NOTE_SAVED", name))
    elseif result == "DELETED" then
        Addon:Print(Addon:L("NOTE_DELETED_UNDO", name))
    else
        Addon:Print(Addon:L("NOTE_ERR"))
    end
end
