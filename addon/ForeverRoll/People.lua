local _, Addon = ...

-- 6d: the people view. Everybody the player rolled with, built from the stored runs and rolls (items, /roll groups,
-- Deathrolls, raid rolls, tournaments). It is an observation of the saved history and nothing else: the numbers of the
-- other tabs, the achievements and the web cockpit are not touched. The aggregation is built once per state of the history
-- (History.version moves on every record, deletion, undo, prune and clear), never per frame. Guild, friends and group are
-- only a filter: their names are read when the filter is used, kept in memory, and never saved.
local ipairs, pairs, type, tostring, tonumber, pcall = ipairs, pairs, type, tostring, tonumber, pcall
local strlower, strfind, format = string.lower, string.find, string.format
local floor, abs = math.floor, math.abs
local sort = table.sort

local People = { cache = nil, builds = 0, sets = {}, dirty = { GUILD = true, FRIENDS = true }, asked = {}, stamp = 0 }
Addon.People = People

People.FILTERS = { "ALL", "GUILD", "FRIENDS", "GROUP" }
People.SORTS = { "ROLLS", "WINS", "LUCK", "LAST", "NAME" }

local ROLLED = { NEED = true, GREED = true, DE = true }
local TIER = { NEED = 3, GREED = 2, DE = 1 }
local MAX_WON, MAX_VS, MAX_RUNS, MAX_GAMES = 200, 150, 100, 100
local ASK_GAP = 20 -- seconds between two requests of a roster / friend list to the client
local AWARD_GAP = 900 -- an award this close to a won item of the same id is that item, not a second one

local function IsSimulated(item)
    return item.isSimulated or (type(item.id) == "string" and item.id:sub(1, 4) == "sim_")
end

-- identity of a name in a stored roll: the name, and on Era the realm when it is another one than the own
local function IdKey(name, full)
    local R = Addon.RaidRoll
    if R and R.IdentityKey then return R.IdentityKey(name, full) end
    return Addon:NormalizePlayerKey(name)
end

local function SafeStr(v)
    v = Addon.SafeRead(v)
    if type(v) == "string" and v ~= "" then return v end
    return nil
end

-- the characters of the player: whoever recorded something, and the one playing now. They are never "people".
local function OwnChars()
    local chars, seen = {}, {}
    local function add(name)
        local k = Addon:NormalizePlayerKey(name)
        if k ~= "" and not seen[k] then seen[k] = true chars[#chars + 1] = name end
    end
    add(Addon:GetPlayerName())
    for _, c in ipairs(Addon.History:ListChars()) do add(c) end
    return chars, seen
end

-- ---------------------------------------------------------------------------------------------------
-- the aggregation
-- ---------------------------------------------------------------------------------------------------
local function FullOf(cr, name)
    for _, r in ipairs(cr.rolls or {}) do
        if r.player == name and r.full then return r.full end
    end
    return nil
end

-- The hot loop (every participant of every stored item) avoids calls into the client's library (type, tonumber, string
-- functions): the data is read as it was written. Should a field of a damaged entry have the wrong type the quick pass
-- stops with an error and the same function runs again with `safe` set, which checks every value.
local SIM_FROM, SIM_TO = "sim_", "sim`"

local function Build(self, safe)
    Addon:EnsureDB()
    local chars, own = OwnChars()
    local byKey, list = {}, {}
    local keyMemo = {}
    local function KeyOf(name) -- false for a name that cannot be one
        if type(name) ~= "string" or name == "" then return false end
        local k = keyMemo[name]
        if k == nil then k = Addon:NormalizePlayerKey(name) keyMemo[name] = k end
        return k
    end
    local function Get(key, name, full, class, at)
        local p = byKey[key]
        if not p then
            p = { key = key, name = name, full = full, class = class, classAt = at, last = at, shared = 0, wins = 0,
                cnt = { 0, 0, 0 }, expected = 0, won = {}, refs = {}, nref = 0, itemN = 0, runSet = {}, runN = 0, games = {} }
            byKey[key] = p
            list[#list + 1] = p
            return p
        end
        if at > p.last then p.last = at end
        if class and at >= p.classAt then p.class, p.classAt = class, at end
        if name ~= p.name and #name > #p.name then p.name = name end
        if full and (not p.full or #full > #p.full) then p.full = full end
        return p
    end

    -- which run an item belongs to (the lists of a person hold items only)
    local runOf, withMe = {}, {}
    -- name as stored -> person, true for one of my characters, false for a name that cannot be one
    local pm = {}
    local function Resolve(name, class, at)
        local k = KeyOf(name)
        local p = false
        if k then
            if own[k] then p = true else p = byKey[k] or Get(k, name, nil, class, at) end
        end
        if type(name) == "string" then pm[name] = p end
        return p
    end
    local ps, ts = {}, {} -- scratch: person and tier of every participant of the item at hand
    local runs = ForeverRollDB.runs
    for ri = 1, #runs do
        local run = runs[ri]
        local items
        if not safe then items = run.items elseif type(run) == "table" and type(run.items) == "table" then items = run.items end
        if items then
            local runAt = run.updatedAt or run.startedAt or 0
            if safe then runAt = tonumber(runAt) or 0 end
            for ii = 1, #items do
                local item = items[ii]
                if safe and type(item) ~= "table" then item = { deleted = true } end
                local ok = not (item.deleted or item.isSimulated)
                if ok then
                    local id = item.id
                    if safe then ok = type(id) ~= "string" or id:sub(1, 4) ~= "sim_" else ok = not (id and id >= SIM_FROM and id < SIM_TO) end
                end
                if ok then
                    local at = item.timestamp or runAt
                    if safe then at = tonumber(at) or runAt end
                    local w = item.winner
                    local wp = false -- the winner: a person, true for me, false for nobody
                    if w and item.outcome == "WON" then
                        wp = pm[w]
                        if wp == nil then wp = Resolve(w, item.winnerClass, at) end
                    end
                    local winnerKey = wp ~= true and wp and wp.key
                    local parts = item.participants
                    local np = parts and #parts or 0
                    if safe and type(parts) ~= "table" then np = 0 end
                    if np > 0 then
                        runOf[item] = run
                        -- who rolled for it, and in which tier: everybody in the highest tier has the same chance
                        local mine, top, atTop = false, 0, 0
                        for i = 1, np do
                            local q = parts[i]
                            if safe and type(q) ~= "table" then q = {} end
                            local p = pm[q.name]
                            if p == nil then p = Resolve(q.name, q.classFile, at) end
                            local t = TIER[q.rollType]
                            if p == true then -- one of my characters
                                if t then mine = true end
                                p = false
                            elseif p and p.lastRun ~= run then
                                p.lastRun, p.runN, p.runSet[run] = run, p.runN + 1, true
                                Get(p.key, q.name, nil, q.classFile, at) -- last seen, class and name of this run
                            end
                            if t then
                                if t > top then top, atTop = t, 1 elseif t == top then atTop = atTop + 1 end
                            end
                            ps[i], ts[i] = p, t
                        end
                        if mine then
                            withMe[item] = true
                            local chance = 1 / atTop
                            for i = 1, np do
                                local t = ts[i]
                                if t then
                                    local p = ps[i]
                                    if p then
                                        local c = p.cnt
                                        c[t] = c[t] + 1
                                        if t == top then p.expected = p.expected + chance end
                                        if p.key == winnerKey then p.wins = p.wins + 1 end
                                    end
                                end
                            end
                        end
                    end
                    if winnerKey then
                        runOf[item] = run
                        if wp.lastRun ~= run then
                            wp.lastRun, wp.runN, wp.runSet[run] = run, wp.runN + 1, true
                            Get(winnerKey, w, nil, item.winnerClass, at)
                        end
                        wp.won[#wp.won + 1] = item
                    end
                end
            end
        end
    end

    local awards = {}
    for _, cr in ipairs(ForeverRollDB.customRolls) do
        if type(cr) == "table" and not cr.aborted then
            local kind = cr.kind or "CUSTOM"
            local at = tonumber(cr.updatedAt) or tonumber(cr.startedAt) or 0
            if kind == "AWARD" then
                if cr.state == "GIVEN" then awards[#awards + 1] = cr end
            elseif kind == "TOURNAMENT" then
                local tn = cr.tournament
                if type(tn) == "table" and type(tn.players) == "table" and #tn.players >= 2 then
                    local ents = {}
                    for _, label in ipairs(tn.players) do
                        if type(label) == "string" and label ~= "" then
                            local nm = Addon:StripRealm(label)
                            ents[#ents + 1] = { key = IdKey(nm, label), name = nm, full = label }
                        end
                    end
                    local winKey = (type(cr.winner) == "string" and cr.winner ~= "") and IdKey(Addon:StripRealm(cr.winner), cr.winner) or nil
                    for _, e in ipairs(ents) do
                        if e.key ~= "" and not own[e.key] then
                            local p = Get(e.key, e.name, e.full, nil, at)
                            p.shared = p.shared + 1
                            p.expected = p.expected + 1 / #ents
                            if e.key == winKey then p.wins = p.wins + 1 end
                            local n = p.nref + 1
                            p.nref, p.refs[n] = n, cr
                        end
                    end
                end
            elseif type(cr.rolls) == "table" then
                local seen, order, byName, mine = {}, {}, {}, false
                for _, r in ipairs(cr.rolls) do
                    if type(r) == "table" and type(r.player) == "string" and r.player ~= "" and not r.ignored then
                        local k = (type(r.key) == "string" and r.key ~= "") and r.key or IdKey(r.player, r.full)
                        if k ~= "" then
                            local e = seen[k]
                            if not e then
                                e = { key = k, name = r.player, class = r.classFile, at = tonumber(r.timestamp) or at }
                                seen[k] = e
                                order[#order + 1] = e
                                byName[r.player] = e
                            end
                            if r.full then e.full = r.full end
                            if own[k] then mine = true end
                        end
                    end
                end
                local deathroll, raid = kind == "DEATHROLL", kind == "RAID"
                local eligible = #order >= 2 and (mine or raid)
                if deathroll then
                    eligible = eligible and mine and cr.finished and cr.winner and cr.loser and true or false
                end
                if eligible then
                    local winKey
                    if type(cr.winnerKey) == "string" and cr.winnerKey ~= "" then
                        winKey = cr.winnerKey
                    elseif type(cr.winner) == "string" and cr.winner ~= "" then
                        winKey = IdKey(cr.winner, byName[cr.winner] and byName[cr.winner].full or FullOf(cr, cr.winner))
                    end
                    -- Deathroll: the opponent of the own character, with the key the rivals use
                    local other
                    if deathroll then
                        local wOwn = own[Addon:NormalizePlayerKey(cr.winner)] and true or false
                        local lOwn = own[Addon:NormalizePlayerKey(cr.loser)] and true or false
                        if wOwn ~= lOwn then other = wOwn and cr.loser or cr.winner end
                    end
                    for _, e in ipairs(order) do
                        if not own[e.key] then
                            local p = Get(e.key, e.name, e.full, e.class, e.at)
                            p.shared = p.shared + 1
                            p.expected = p.expected + (deathroll and 0.5 or 1 / #order)
                            if e.key == winKey then p.wins = p.wins + 1 end
                            if deathroll then
                                p.games[#p.games + 1] = cr
                                if other and e.name == other then
                                    p.rkeys = p.rkeys or {}
                                    p.rkeys[Addon.History.RivalKey(other, FullOf(cr, other))] = true
                                end
                            else
                                local n = p.nref + 1
                                p.nref, p.refs[n] = n, cr
                            end
                        end
                    end
                    if raid and winKey and winKey ~= "" and not own[winKey] and cr.itemLink then
                        local p = Get(winKey, cr.winner or "?", nil, nil, at)
                        p.won[#p.won + 1] = cr
                    end
                end
            end
        end
    end

    -- an award is one more item of its winner, unless the same item is there already (a roll of that moment)
    for _, cr in ipairs(awards) do
        local wk = (type(cr.winnerKey) == "string" and cr.winnerKey ~= "") and cr.winnerKey
            or IdKey(Addon:StripRealm(cr.winnerFull or cr.winner or ""), cr.winnerFull or cr.winner)
        local p = byKey[wk]
        if p and not own[wk] then
            local id = tonumber(cr.itemID) or Addon:GetItemIDFromLink(cr.itemLink)
            local when = tonumber(cr.givenAt) or tonumber(cr.startedAt) or 0
            local dup = false
            for i, w in ipairs(p.won) do
                local wid = tonumber(w.itemID) or Addon:GetItemIDFromLink(w.itemLink)
                local wat = tonumber(w.timestamp) or tonumber(w.givenAt) or tonumber(w.updatedAt) or tonumber(w.startedAt) or 0
                if id and wid == id and abs(wat - when) <= AWARD_GAP then dup = true break end
            end
            if not dup then
                p.won[#p.won + 1] = cr
            end
        end
    end

    local out, baseCount, firstCount = {}, {}, {}
    for _, p in ipairs(list) do
        local c = p.cnt
        p.need, p.greed, p.de = c[3], c[2], c[1]
        p.itemN = c[1] + c[2] + c[3] -- the items rolled with me (their list is made when the person is opened)
        p.shared = p.shared + p.itemN
        if p.shared > 0 then
            out[#out + 1] = p
            p.baseKey = Addon:NormalizePlayerKey(Addon:StripRealm(p.name))
            p.lname = strlower(self:Name(p))
            p.luck = floor((p.wins - p.expected) * 100 + 0.5) / 100
            p.entry = { person = p } -- what the list of the window shows (made once)
            baseCount[p.baseKey] = (baseCount[p.baseKey] or 0) + 1
            local first = p.key:match("^(%S+)") or p.key
            firstCount[first] = (firstCount[first] or 0) + 1
        end
    end
    return { list = out, byKey = byKey, own = own, chars = chars, baseCount = baseCount, firstCount = firstCount, runOf = runOf, withMe = withMe, keyMemo = keyMemo, baseMemo = {} }
end

-- the aggregation of the current state of the history
function People:Get()
    Addon:EnsureDB()
    local v = Addon.History and Addon.History.version or 0
    local runs, crs = ForeverRollDB.runs, ForeverRollDB.customRolls
    local c = self.cache
    if not c or c.version ~= v or c.runs ~= runs or c.crs ~= crs or c.n ~= #runs or c.m ~= #crs then
        local ok
        ok, c = pcall(function() return Build(self) end)
        if not ok then c = Build(self, true) end -- a damaged entry: the same pass again, with every value checked
        self.builds = (self.builds or 0) + 1
        c.version, c.runs, c.crs, c.n, c.m = v, runs, crs, #runs, #crs
        self.cache = c
    end
    return c
end

function People:Find(key)
    local c = self:Get()
    local p = c.byKey[key]
    if p and p.shared > 0 then return p end
    return nil
end

-- name as shown: Era writes the realm when it is another one than the own
function People:Name(p)
    if not Addon.GetSurnameSeparator() and p.full and p.key:find("-", 1, true) then return p.full end
    return p.name
end

function People:Label(p)
    local name = self:Name(p)
    if Addon:GetConfig().streamerMode then name = Addon:DisplayName(name) end -- Q6 (off: the name with its realm tail)
    if p.class and Addon:GetConfig().showClassColors then
        return "|cff" .. Addon:GetClassColorHex(p.class) .. name .. "|r"
    end
    return name
end

-- the name a note about this person is kept under (Era: with the realm when it is known)
function People:NoteName(p)
    if not Addon.GetSurnameSeparator() and p.full and p.key:find("-", 1, true) then return p.full end
    return p.name
end

-- ---------------------------------------------------------------------------------------------------
-- sorting: ties are broken by name and key, so the order never jumps
-- ---------------------------------------------------------------------------------------------------
local function ByName(a, b)
    if a.lname ~= b.lname then return a.lname < b.lname end
    return a.key < b.key
end

local function Desc(field)
    return function(a, b)
        local x, y = a[field], b[field]
        if x ~= y then return x > y end
        return ByName(a, b)
    end
end

local SORTERS = { ROLLS = Desc("shared"), WINS = Desc("wins"), LUCK = Desc("luck"), LAST = Desc("last"), NAME = ByName }

-- ---------------------------------------------------------------------------------------------------
-- filter sources (runtime only): guild, friends, group
-- ---------------------------------------------------------------------------------------------------
local function NewSet() return { keys = {}, first = {} } end

local function AddKey(set, key)
    if key == "" then return end
    set.keys[key] = (set.keys[key] or 0) + 1
    if key:find("%s") then
        local f = key:match("^(%S+)")
        set.first[f] = (set.first[f] or 0) + 1
    end
end

-- a name of the client's lists as the history spells it
local function ListKey(raw)
    if Addon.GetSurnameSeparator() then
        -- Forever: the name as it stands; a first name alone is not turned into a group member's full name here
        return (strlower(raw):gsub("%-", " "):gsub("^%s+", ""):gsub("%s+$", ""))
    end
    return IdKey(Addon:StripRealm(raw), raw)
end

function People:BuildGuild()
    local set = NewSet()
    if not (IsInGuild and IsInGuild()) then return set, "NOGUILD" end
    if type(GetNumGuildMembers) ~= "function" or type(GetGuildRosterInfo) ~= "function" then return set, "UNAVAILABLE" end
    local total = tonumber(Addon.SafeRead((GetNumGuildMembers()))) or 0
    if total <= 0 then return set, "LOADING" end -- the roster has not arrived yet (GUILD_ROSTER_UPDATE follows)
    for i = 1, total > 5000 and 5000 or total do
        local raw = SafeStr((GetGuildRosterInfo(i)))
        if raw then AddKey(set, ListKey(raw)) end
    end
    return set, "OK"
end

function People:BuildFriends()
    local set, any = NewSet(), false
    local FL = C_FriendList
    if FL and FL.GetNumFriends and FL.GetFriendInfoByIndex then
        any = true
        local n = tonumber(Addon.SafeRead(FL.GetNumFriends())) or 0
        for i = 1, n do
            local info = FL.GetFriendInfoByIndex(i)
            local raw = type(info) == "table" and SafeStr(info.name) or nil
            if raw then AddKey(set, ListKey(raw)) end
        end
    end
    -- Battle.net friends: only the name of the character they play right now, and only for this filter
    local BN = C_BattleNet
    if type(BNGetNumFriends) == "function" and BN and BN.GetFriendNumGameAccounts and BN.GetFriendGameAccountInfo then
        any = true
        local total = tonumber(Addon.SafeRead((BNGetNumFriends()))) or 0
        local era = not Addon.GetSurnameSeparator()
        for i = 1, total do
            local m = tonumber(BN.GetFriendNumGameAccounts(i)) or 0
            for j = 1, m do
                local ga = BN.GetFriendGameAccountInfo(i, j)
                if type(ga) == "table" and ga.clientProgram == "WoW" and ga.isOnline ~= false then
                    local same = true
                    -- Era: a friend in another version of the game has other characters
                    if era and type(WOW_PROJECT_ID) == "number" and type(ga.wowProjectID) == "number" then same = ga.wowProjectID == WOW_PROJECT_ID end
                    local nm, realm = SafeStr(ga.characterName), SafeStr(ga.realmName)
                    if same and nm then
                        local full = nm
                        if era and realm then full = nm .. "-" .. (realm:gsub("%s", "")) end
                        AddKey(set, ListKey(full))
                    end
                end
            end
        end
    end
    if not any then return set, "UNAVAILABLE" end
    if next(set.keys) == nil then return set, "EMPTY" end
    return set, "OK"
end

function People:BuildGroup()
    local set = NewSet()
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if n <= 1 then return set, "NOGROUP" end
    local R = Addon.RaidRoll
    local raid = IsInRaid and IsInRaid()
    for i = 1, raid and 40 or 4 do
        local k = R and R.UnitKey((raid and "raid" or "party") .. i)
        if k then AddKey(set, k) end
    end
    return set, "OK"
end

-- the set of a filter and why it may be empty: OK | NOGUILD | LOADING | EMPTY | NOGROUP | UNAVAILABLE
function People:SetFor(which)
    if which == "GROUP" then return self:BuildGroup() end
    local c = self.sets[which]
    if not c or self.dirty[which] or (c.status ~= "OK" and c.status ~= "EMPTY") then
        local set, status
        if which == "GUILD" then set, status = self:BuildGuild() else set, status = self:BuildFriends() end
        c = { set = set, status = status }
        self.sets[which] = c
        self.dirty[which] = false
        self.stamp = self.stamp + 1
    end
    return c.set, c.status
end

-- does a person belong to the names of a list? The same key as the history is used. Only on Forever, where a list may
-- carry a first name alone, a first name counts when it is unambiguous on BOTH sides; else nobody is guessed.
function People:InSet(p, set, idx)
    if set.keys[p.key] then return true end
    if not Addon.GetSurnameSeparator() then return false end
    if p.key:find("%s") then
        local first = p.key:match("^(%S+)")
        return set.keys[first] == 1 and (set.first[first] or 0) == 0 and idx.firstCount[first] == 1
    end
    return set.first[p.key] == 1 and set.keys[p.key] == nil and idx.firstCount[p.key] == 1
end

-- asks the client for fresh data of a list (never more often than every ASK_GAP seconds)
function People:Prepare(which)
    self:Init()
    if which ~= "GUILD" and which ~= "FRIENDS" then return end
    local now = GetTime and GetTime() or 0
    local last = self.asked[which]
    if last and now - last < ASK_GAP then return end
    if which == "GUILD" then
        if not (IsInGuild and IsInGuild()) then return end
        self.asked[which] = now
        local f = (C_GuildInfo and C_GuildInfo.GuildRoster) or GuildRoster
        if f then pcall(f) end
    else
        self.asked[which] = now
        local f = C_FriendList and C_FriendList.ShowFriends
        if f then pcall(f) end
    end
end

local EVENTS = {
    GUILD_ROSTER_UPDATE = "GUILD", PLAYER_GUILD_UPDATE = "GUILD",
    FRIENDLIST_UPDATE = "FRIENDS", BN_FRIEND_INFO_CHANGED = "FRIENDS", BN_FRIEND_ACCOUNT_ONLINE = "FRIENDS",
    BN_FRIEND_ACCOUNT_OFFLINE = "FRIENDS", BN_FRIEND_LIST_SIZE_CHANGED = "FRIENDS",
    GROUP_ROSTER_UPDATE = "GROUP",
}

function People:OnEvent(ev)
    local which = EVENTS[ev]
    if not which then return end
    if which ~= "GROUP" then self.dirty[which] = true end
    local ui = Addon.HistoryUI
    if ui and ui.activeTab == "PEOPLE" and ui.peopleFilter == which and ui.frame and ui.frame:IsShown() then
        self.token = (self.token or 0) + 1
        local token = self.token
        if C_Timer and C_Timer.After then
            C_Timer.After(0.3, function() if token == self.token then ui:Refresh() end end) -- one refresh for a burst of events
        else
            ui:Refresh()
        end
    end
end

-- the events are only listened to once the view was used; an event the client does not know is skipped
function People:Init()
    if self.frame or not CreateFrame then return end
    local f = CreateFrame("Frame")
    for ev in pairs(EVENTS) do pcall(f.RegisterEvent, f, ev) end
    f:SetScript("OnEvent", function(_, ev) People:OnEvent(ev) end)
    self.frame = f
end

-- the filtered and sorted list: list, status
function People:List(filter, sortKey, needle)
    local idx = self:Get()
    needle = strlower(needle or "")
    local set, status
    if filter and filter ~= "ALL" then
        set, status = self:SetFor(filter)
        if status ~= "OK" then return {}, status, idx end
    end
    local out = {}
    for _, p in ipairs(idx.list) do
        if (needle == "" or strfind(p.lname, needle, 1, true)) and (not set or self:InSet(p, set, idx)) then
            out[#out + 1] = p
        end
    end
    sort(out, SORTERS[sortKey] or SORTERS.ROLLS)
    return out, "OK", idx
end

-- ---------------------------------------------------------------------------------------------------
-- what is known about one person: Deathroll record (from the rivals), open debts
-- ---------------------------------------------------------------------------------------------------
-- wins, losses of the player against this person, summed over the own characters (the rivals count them one by one)
function People:Rival(p)
    if not p.rkeys then return 0, 0, nil end
    local idx = self:Get()
    local wins, losses, streak, records = 0, 0, nil, 0
    for _, c in ipairs(idx.chars) do
        local byKey = Addon.History:GetRivals(c).byKey
        for rk in pairs(p.rkeys) do
            local rec = byKey[rk]
            if rec then
                wins, losses, streak, records = wins + rec.wins, losses + rec.losses, rec.streak, records + 1
            end
        end
    end
    return wins, losses, records == 1 and streak or nil
end

-- open debts of this person: list, net (copper, + = they owe me), ambiguous (debts exist under a name that several share)
function People:Debts(p)
    local idx = self:Get()
    local list, net, ambiguous = {}, 0, false
    local forever = Addon.GetSurnameSeparator()
    local first = p.baseKey:match("^(%S+)") or p.baseKey
    for _, d in ipairs(Addon.Ledger:All()) do
        if not d.settledAt and type(d.who) == "string" then
            local kd = Addon:NormalizePlayerKey(d.who)
            local hit = false
            if kd == p.baseKey then
                if (idx.baseCount[kd] or 0) == 1 then hit = true else ambiguous = true end
            elseif forever and not kd:find("%s") and kd == first and p.baseKey:find("%s") and idx.firstCount[first] == 1 then
                hit = true -- "/fr debt Mira ..." for the one Mira Wald there is
            end
            if hit then
                list[#list + 1] = d
                net = net + (d.dir == "I_OWE" and -1 or 1) * (tonumber(d.amount) or 0)
            end
        end
    end
    return list, net, ambiguous
end

-- ---------------------------------------------------------------------------------------------------
-- details of one person (built when it is selected, kept until the history changes)
-- ---------------------------------------------------------------------------------------------------
local function TimeOf(src, run)
    return tonumber(src.timestamp) or tonumber(src.givenAt) or tonumber(src.updatedAt) or tonumber(src.startedAt)
        or (run and (tonumber(run.updatedAt) or tonumber(run.startedAt))) or 0
end

local function WonRecord(src, run)
    local link, name, texture, quality, tag = src.itemLink, src.itemName, nil, nil, nil
    if run then
        texture, quality = src.texture, src.quality
    else
        tag = src.kind
        local n, q, t = Addon:GetItemData(link)
        texture, quality, name = t, q, name or n
    end
    if type(name) ~= "string" or name == "" then name = type(link) == "string" and link:match("%[(.-)%]") or "?" end
    return { link = link, name = name, texture = texture, quality = tonumber(quality) or 1, at = TimeOf(src, run), tag = tag, run = run or nil }
end

-- keys of names, looked up once per name (the group lookup behind NormalizePlayerKey is not cheap)
local function MemoKey(memo, name, base)
    local k = memo[name]
    if k == nil then
        k = Addon:NormalizePlayerKey(base and Addon:StripRealm(name) or name)
        memo[name] = k
    end
    return k
end

local function WinnerOf(idx, p, winnerName)
    if type(winnerName) ~= "string" or winnerName == "" then return "OTHER" end
    local wk = MemoKey(idx.baseMemo, winnerName, true)
    local own = idx.own
    if wk == p.baseKey or wk == p.key then return "THEY" end
    if own[wk] then return "YOU" end
    return "OTHER"
end

local function ItemVs(idx, p, item, run)
    local mine, theirs, tier
    for _, q in ipairs(item.participants or {}) do
        if type(q) == "table" and type(q.name) == "string" then
            local k = MemoKey(idx.keyMemo, q.name)
            if idx.own[k] and TIER[q.rollType] then mine = q.rollValue
            elseif k == p.key then theirs, tier = q.rollValue, q.rollType end
        end
    end
    return { item = item, run = run, mine = mine, theirs = theirs, tier = tier, winner = WinnerOf(idx, p, item.winner), at = TimeOf(item, run) }
end

local function CrVs(idx, p, cr)
    local mine, theirs
    for _, r in ipairs(cr.rolls or {}) do
        if type(r) == "table" and type(r.player) == "string" and not r.ignored and tonumber(r.value) then
            local k = (type(r.key) == "string" and r.key ~= "") and r.key or IdKey(r.player, r.full)
            if idx.own[k] then if not mine or r.value > mine then mine = r.value end
            elseif k == p.key then if not theirs or r.value > theirs then theirs = r.value end end
        end
    end
    local who = "OTHER"
    if cr.kind == "TOURNAMENT" then
        who = WinnerOf(idx, p, cr.winner)
    elseif type(cr.winnerKey) == "string" and cr.winnerKey ~= "" then
        who = cr.winnerKey == p.key and "THEY" or (idx.own[cr.winnerKey] and "YOU" or "OTHER")
    else
        who = WinnerOf(idx, p, cr.winner)
    end
    return { cr = cr, mine = mine, theirs = theirs, winner = who, at = TimeOf(cr) }
end

local function NewestFirst(a, b) return a.at > b.at end

function People:Detail(p)
    if p.detail then return p.detail end
    local idx = self:Get()
    local d = { won = {}, vs = {}, runs = {}, games = {}, wonN = #p.won, vsN = p.nref + p.itemN }
    for i, src in ipairs(p.won) do d.won[i] = WonRecord(src, idx.runOf[src]) end
    sort(d.won, NewestFirst)
    for i = #d.won, MAX_WON + 1, -1 do d.won[i] = nil end
    -- the items rolled with me: found again (the build only counts them, which keeps it fast)
    for _, run in ipairs(ForeverRollDB.runs) do
        if p.runSet[run] and type(run.items) == "table" then
            for _, item in ipairs(run.items) do
                if idx.withMe[item] and idx.runOf[item] == run then
                    for _, q in ipairs(item.participants) do
                        if TIER[q.rollType] and type(q.name) == "string" and MemoKey(idx.keyMemo, q.name) == p.key then
                            d.vs[#d.vs + 1] = ItemVs(idx, p, item, run)
                            break
                        end
                    end
                end
            end
        end
    end
    for _, cr in ipairs(p.refs) do d.vs[#d.vs + 1] = CrVs(idx, p, cr) end
    sort(d.vs, NewestFirst)
    for i = #d.vs, MAX_VS + 1, -1 do d.vs[i] = nil end
    for _, run in ipairs(ForeverRollDB.runs) do
        if type(run) == "table" and (p.runSet[run] or (type(run.roster) == "table" and run.roster[p.key])) then
            d.runN = (d.runN or 0) + 1
            if #d.runs < MAX_RUNS then d.runs[#d.runs + 1] = { run = run, at = tonumber(run.startedAt) or 0 } end
        end
    end
    d.runN = d.runN or 0
    for _, cr in ipairs(p.games) do
        d.games[#d.games + 1] = { cr = cr, won = idx.own[Addon:NormalizePlayerKey(cr.winner)] and true or false, at = tonumber(cr.startedAt) or 0 }
    end
    sort(d.games, NewestFirst)
    d.gameN = #d.games
    for i = #d.games, MAX_GAMES + 1, -1 do d.games[i] = nil end
    p.detail = d
    return d
end
