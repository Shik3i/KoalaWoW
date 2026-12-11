local _, Addon = ...

-- C9b: the Deathroll tournament (knockout). The player opens it with /fr tournament, picks 2-16 people of the group (more by
-- name), the addon draws the bracket and starts the duels one after the other.
--   * every duel is an ordinary Deathroll chain of exactly its two players (the engine's chain logic): rolls of other players,
--     rolls with a wrong limit and rolls out of turn change nothing. The local player rolls through the duel button of the card
--     (RollEngine:DuelRoll), everybody else rolls themselves with /roll. Nothing here rolls or writes into a chat by itself.
--   * announcements (start, next duel, winner) go out only on a click, ONE message per click, through GroupChat
--   * no stakes, no pot, no debts, no achievements: a tournament is a game for fun
--   * when a duel stalls (nobody rolls, somebody leaves) the leader decides by button: restart the duel, let one player
--     advance without a fight (asked twice), or end the tournament. The addon never decides that on its own.
--   * the running tournament lives in ForeverRollDB.tournament and survives a /reload; one that got too old is closed
-- Names: the identity of a player is the key of the raid roll (Forever: the full name, Era: name and foreign realm), so two
-- players with the same first name (Forever) or the same name on two realms (Era) are never mixed up.
local ipairs, type, tostring, tonumber = ipairs, type, tostring, tonumber
local tinsert, tremove, concat = table.insert, table.remove, table.concat
local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local strlower = string.lower

local Tournament = { setup = nil, active = nil }
Addon.Tournament = Tournament
local T = Tournament

T.MIN_PLAYERS, T.MAX_PLAYERS = 2, 16
T.MIN_LIMIT, T.MAX_LIMIT, T.DEFAULT_LIMIT = 2, 1000000, 100
T.STALE_SECONDS = 6 * 3600 -- an unfinished tournament older than this is closed at the next login
local MIN_CHAIN_TIMEOUT = 120 -- seconds a duel waits for a roll before the leader is asked
local MAX_NAME_BYTES = 40

local function Now() return time and time() or 0 end
local function RR() return Addon.RaidRoll end
local function Engine() return Addon.RollEngine end
local function MyKey() return RR().UnitKey("player") end
T.MyKey = MyKey

local function Contains(list, v)
    for _, x in ipairs(list or {}) do
        if x == v then return true end
    end
    return false
end

-- ---------------------------------------------------------------------------------------------------
-- who can take part
-- ---------------------------------------------------------------------------------------------------
-- key, chat name, shown name (Era: with a foreign realm) and class of a unit
local function UnitInfo(unit)
    local key = RR().UnitKey(unit)
    if not key then return nil end
    local name = Addon:StripRealm(Addon:GetUnitNameSafe(unit) or "")
    if name == "" then return nil end
    local label = name
    if not Addon.GetSurnameSeparator() and key:find("-", 1, true) then
        local _, realm = UnitName(unit)
        realm = Addon.SafeRead(realm)
        if type(realm) == "string" and realm ~= "" then label = name .. "-" .. (realm:gsub("%s", "")) end
    end
    return key, name, label, Addon:GetUnitClassFile(unit)
end

-- the group, the own character first
function T:GroupMembers()
    local list, seen = {}, {}
    local function add(unit)
        local key, name, label, classFile = UnitInfo(unit)
        if key and not seen[key] then
            seen[key] = true
            list[#list + 1] = { key = key, name = name, label = label, classFile = classFile }
        end
    end
    add("player")
    if IsInRaid and IsInRaid() then
        for i = 1, 40 do add("raid" .. i) end
    elseif IsInGroup and IsInGroup() then
        for i = 1, 4 do add("party" .. i) end
    end
    return list
end

-- ---------------------------------------------------------------------------------------------------
-- the setup: a list of people with a tick, a start value and the kind of pairing (kept until the tournament starts)
-- ---------------------------------------------------------------------------------------------------
function T.ParseLimit(text)
    if type(text) == "number" then
        if text == floor(text) and text >= T.MIN_LIMIT and text <= T.MAX_LIMIT then return text end
        return nil
    end
    text = strtrim(tostring(text or ""))
    if not text:find("^%d+$") or #text > 7 then return nil end
    return T.ParseLimit(tonumber(text))
end

local function SelectedCount(s)
    local n = 0
    for _, e in ipairs(s.list) do
        if e.selected then n = n + 1 end
    end
    return n
end
T.SelectedCount = SelectedCount

function T:EnsureSetup()
    if not self.setup then
        local cfg = Addon:GetConfig()
        self.setup = {
            list = {},
            limit = T.ParseLimit(cfg.tournamentLimit) or T.DEFAULT_LIMIT,
            pairing = cfg.tournamentPairing == "ORDER" and "ORDER" or "RANDOM",
            offset = 0,
        }
        self:SyncSetup(true)
    end
    return self.setup
end

-- the group as it is now: people who are gone disappear, new people can be ticked; names typed in stay
function T:SyncSetup(initial)
    local s = self.setup
    if not s then return end
    local old = {}
    for _, e in ipairs(s.list) do old[e.key] = e end
    local list, count = {}, 0
    for _, m in ipairs(self:GroupMembers()) do
        local e = old[m.key]
        if e then
            e.name, e.label, e.classFile, e.ext = m.name, m.label, m.classFile, nil
        else
            e = m
            e.selected = initial and count < T.MAX_PLAYERS or false
        end
        if e.selected then count = count + 1 end
        list[#list + 1] = e
    end
    for _, e in ipairs(s.list) do
        if e.ext then list[#list + 1] = e end
    end
    s.list = list
    s.offset = max(0, min(s.offset or 0, max(0, #list - 8)))
end

function T:Toggle(index)
    local s = self:EnsureSetup()
    local e = s.list[index]
    if not e then return false end
    if not e.selected and SelectedCount(s) >= T.MAX_PLAYERS then return false, "FULL" end
    e.selected = not e.selected or nil
    return true
end

-- a name typed in: somebody of the group (by the key of the group member), or somebody outside of it
function T:AddName(text)
    local s = self:EnsureSetup()
    text = strtrim(tostring(text or ""))
    text = (text:gsub("%s+", " "))
    if text == "" or #text > MAX_NAME_BYTES or text:find("[%c|]") then return false, "NONAME" end
    local members = self:GroupMembers()
    local key, member, name, label
    if Addon.GetSurnameSeparator() then
        key = Addon:NormalizePlayerKey(text)
        if not key:find(" ", 1, true) then
            -- only a first name: it must name exactly one member
            local hits = {}
            for _, m in ipairs(members) do
                if m.key:match("^%S+") == key then hits[#hits + 1] = m end
            end
            if #hits > 1 then return false, "AMBIG" end
            if #hits == 0 then return false, "NEEDFULL" end
            member = hits[1]
        end
        key = member and member.key or key
        name = text
    else
        local nm, realm = text:match("^([^%-]+)%-(.+)$")
        key = RR().RealmKey(nm or text, realm)
        name = nm or text
        label = (nm and key:find("-", 1, true)) and (nm .. "-" .. realm) or name
    end
    for _, m in ipairs(members) do
        if m.key == key then member = m end
    end
    for _, e in ipairs(s.list) do
        if e.key == key then
            if e.selected then return false, "DUP" end
            if SelectedCount(s) >= T.MAX_PLAYERS then return false, "FULL" end
            e.selected = true
            return true
        end
    end
    if SelectedCount(s) >= T.MAX_PLAYERS then return false, "FULL" end
    local e
    if member then
        e = { key = member.key, name = member.name, label = member.label, classFile = member.classFile, selected = true }
    else
        e = { key = key, name = name, label = label or name, ext = true, selected = true }
    end
    tinsert(s.list, e)
    return true
end

function T:SetLimit(text)
    local n = T.ParseLimit(text)
    self:EnsureSetup().limit = n
    return n ~= nil
end

function T:SetPairing(p)
    self:EnsureSetup().pairing = p == "ORDER" and "ORDER" or "RANDOM"
end

-- ---------------------------------------------------------------------------------------------------
-- the bracket
-- ---------------------------------------------------------------------------------------------------
-- the addon's own random numbers: never a /roll
local function Shuffle(list)
    for i = #list, 2, -1 do
        local j = math.random(i)
        list[i], list[j] = list[j], list[i]
    end
end

-- the matches of one round for the players `ids` (in bracket order). With an odd number one player is free for this round:
-- the last one who has not been free before.
local function BuildRound(t, ids)
    local pool, matches, bye = {}, {}, nil
    for i, id in ipairs(ids) do pool[i] = id end
    if #pool % 2 == 1 then
        local pick = #pool
        for i = #pool, 1, -1 do
            if not Contains(t.byes, pool[i]) then pick = i break end
        end
        bye = tremove(pool, pick)
    end
    for i = 1, #pool, 2 do matches[#matches + 1] = { a = pool[i], b = pool[i + 1] } end
    if bye then
        tinsert(t.byes, bye)
        matches[#matches + 1] = { a = bye, winner = bye, how = "BYE" }
    end
    return matches
end

local function TotalRounds(n)
    local rounds, c = 0, n
    while c > 1 do c = ceil(c / 2) rounds = rounds + 1 end
    return rounds
end
T.TotalRounds = TotalRounds

function T:CurrentMatch(t)
    t = t or self.active
    local r = t and t.rounds and t.rounds[t.round]
    return r and r[t.m] or nil, t and t.round, t and t.m
end

-- the number of fights that were decided (a free pass is no fight)
local function Decided(t)
    local n = 0
    for _, r in ipairs(t.rounds) do
        for _, m in ipairs(r) do
            if m.winner and m.how ~= "BYE" then n = n + 1 end
        end
    end
    return n
end

function T:Changed()
    if Addon.TournamentUI and Addon.TournamentUI.Refresh then Addon.TournamentUI:Refresh() end
end

local function Finish(self, t, how)
    t.finished, t.ended, t.updatedAt, t.cur = true, how, Now(), nil
    if (how == "DONE" or Decided(t) > 0) and Addon.History then Addon.History:RecordTournament(t) end
    if how ~= "DONE" then
        if ForeverRollDB and ForeverRollDB.tournament == t then ForeverRollDB.tournament = nil end
        if self.active == t then self.active = nil end
    end
end

-- the next match that is not decided; the next round when the round is complete; the end with one player left
function T:Progress(t)
    while true do
        local r = t.rounds[t.round]
        for i, m in ipairs(r) do
            if not m.winner then
                t.m = i
                return
            end
        end
        local winners = {}
        for _, m in ipairs(r) do winners[#winners + 1] = m.winner end
        if #winners == 1 then
            t.champion = winners[1]
            Finish(self, t, "DONE")
            return
        end
        t.round = t.round + 1
        t.rounds[t.round] = BuildRound(t, winners)
    end
end

-- ---------------------------------------------------------------------------------------------------
-- the duel that is on: one chain of the engine
-- ---------------------------------------------------------------------------------------------------
function T:SpawnChain(t, m, saved)
    local a, b = t.players[m.a], t.players[m.b]
    local timeout = max(Addon:GetConfig().deathrollTimeoutSec or 90, MIN_CHAIN_TIMEOUT)
    local dr = {
        id = saved and saved.id or Addon:NextId("dr"),
        kind = "DEATHROLL",
        tourney = t.id,
        pairKeys = { a.key, b.key },
        timeoutSec = timeout,
        minVal = 1,
        maxVal = t.limit,
        nextMax = saved and saved.nextMax or t.limit,
        startedAt = saved and saved.startedAt or Now(),
        updatedAt = Now(),
        finished = false,
        rolls = {},
    }
    local me = MyKey()
    if me == a.key then
        dr.localIn, dr.opponent = true, b.name
    elseif me == b.key then
        dr.localIn, dr.opponent = true, a.name
    end
    for i, p in ipairs(saved and saved.rolls or {}) do
        dr.rolls[i] = { player = p.p, full = p.f, classFile = p.c, value = p.v, minVal = 1, maxVal = p.x, timestamp = p.ts }
    end
    t.cur = { id = dr.id, nextMax = dr.nextMax, startedAt = dr.startedAt, rolls = saved and saved.rolls or {} }
    Engine():AddChain(dr)
    return dr
end

-- ok | false, "NONE" | "OFF" | "RAID"
function T:StartMatch()
    local t = self.active
    if not t or t.finished or t.cur then return false, "NONE" end
    local m = self:CurrentMatch(t)
    if not m or m.winner then return false, "NONE" end
    if not Addon:IsContextAllowed() or not Addon:GetConfig().showDeathrolls then t.why = "OFF" return false, "OFF" end
    -- a raid roll in these ranges owns the group's rolls while it runs
    if RR() and RR():BlocksLimit(t.limit) then t.why = "RAID" return false, "RAID" end
    t.why = nil
    self:SpawnChain(t, m, nil)
    return true
end

-- the button "start duel", when it could not start by itself
function T:BeginMatch()
    local ok, why = self:StartMatch()
    self:Changed()
    return ok, why
end

-- a roll was taken by the chain of the current duel (called by the engine, also for the roll that ended it)
function T:OnChain(dr)
    local t = self.active
    if not (t and not t.finished and dr.tourney == t.id and t.cur and t.cur.id == dr.id) then return end
    t.updatedAt = Now()
    local snap = {}
    for i, r in ipairs(dr.rolls) do snap[i] = { p = r.player, f = r.full, v = r.value, x = r.maxVal, ts = r.timestamp, c = r.classFile } end
    t.cur.rolls, t.cur.nextMax, t.cur.stalled = snap, dr.nextMax, nil
    if dr.finished and not dr.aborted then
        local m = self:CurrentMatch(t)
        local last = dr.rolls[#dr.rolls]
        local loser = RR().IdentityKey(last.player, last.full)
        m.winner = (loser == t.players[m.a].key) and m.b or m.a
        m.how, m.rolls = "DUEL", #dr.rolls
        t.cur = nil
        self:Progress(t)
        if not t.finished then self:StartMatch() end
    end
    self:Changed()
end

-- nobody rolled in time: the duel is over for the engine, the leader decides what happens next
function T:OnChainTimeout(dr)
    local t = self.active
    if not (t and not t.finished and dr.tourney == t.id and t.cur and t.cur.id == dr.id) then return end
    t.cur.stalled = true
    self:Changed()
end

-- the chain of the current duel ends without a result
local function DropChain(t)
    local cur = t.cur
    if not cur then return end
    local dr = Engine():FindChain(cur.id)
    if dr then Engine():EndChain(dr) end
    t.cur = nil
end

function T:Restart()
    local t = self.active
    local m = t and not t.finished and self:CurrentMatch(t)
    if not m then return false end
    DropChain(t)
    m.restarts = (m.restarts or 0) + 1
    t.updatedAt = Now()
    local ok, why = self:StartMatch()
    self:Changed()
    return ok, why
end

-- side 1 or 2 of the current duel advances without a fight (the UI asks for a confirmation first)
function T:Walkover(side)
    local t = self.active
    local m = t and not t.finished and self:CurrentMatch(t)
    if not m or not m.b or (side ~= 1 and side ~= 2) then return false end
    DropChain(t)
    m.winner = side == 1 and m.a or m.b
    m.how = "WALKOVER"
    t.updatedAt = Now()
    self:Progress(t)
    if not t.finished then self:StartMatch() end
    self:Changed()
    return true
end

function T:Abort()
    local t = self.active
    if not t or t.finished then return false end
    DropChain(t)
    Finish(self, t, "ABORTED")
    self:Changed()
    return true
end

-- the finished tournament leaves the window
function T:Dismiss()
    local t = self.active
    if not t or not t.finished then return false end
    if ForeverRollDB and ForeverRollDB.tournament == t then ForeverRollDB.tournament = nil end
    self.active = nil
    self:Changed()
    return true
end

-- who of the current duel is not in the group any more (people outside of the group by choice are not checked)
function T:MissingNames(t)
    t = t or self.active
    local out = {}
    local m = t and not t.finished and t.cur and self:CurrentMatch(t)
    if not m or not m.b then return out end
    local me = MyKey()
    for _, idx in ipairs({ m.a, m.b }) do
        local p = t.players[idx]
        if p and not p.ext and p.key ~= me and not RR().GroupHas(p.key) then out[#out + 1] = p.label end
    end
    return out
end

-- ---------------------------------------------------------------------------------------------------
-- start, /reload, group
-- ---------------------------------------------------------------------------------------------------
-- ok, t | false, "BUSY" | "OFF" | "COUNT" | "LIMIT" | "RAID"
function T:Start()
    local s = self:EnsureSetup()
    if self.active and not self.active.finished then return false, "BUSY" end
    if not Addon:IsContextAllowed() or not Addon:GetConfig().showDeathrolls then return false, "OFF" end
    local picked = {}
    for _, e in ipairs(s.list) do
        if e.selected then picked[#picked + 1] = e end
    end
    if #picked < T.MIN_PLAYERS or #picked > T.MAX_PLAYERS then return false, "COUNT" end
    local limit = T.ParseLimit(s.limit)
    if not limit then return false, "LIMIT" end
    if RR() and RR():BlocksLimit(limit) then return false, "RAID" end
    Addon:EnsureDB()
    local t = {
        id = Addon:NextId("tour"),
        startedAt = Now(),
        updatedAt = Now(),
        limit = limit,
        pairing = s.pairing,
        char = Addon:GetPlayerName(),
        players = {},
        byes = {},
        rounds = {},
        round = 1,
        m = 1,
        posted = {},
    }
    local ids = {}
    for i, e in ipairs(picked) do
        t.players[i] = { key = e.key, name = e.name, label = e.label or e.name, classFile = e.classFile, ext = e.ext }
        ids[i] = i
    end
    if s.pairing ~= "ORDER" then Shuffle(ids) end
    t.rounds[1] = BuildRound(t, ids)
    ForeverRollDB.tournament = t
    self.active = t
    local cfg = Addon:GetConfig()
    cfg.tournamentLimit, cfg.tournamentPairing = limit, s.pairing
    self.setup = nil
    self:Progress(t)
    self:StartMatch()
    self:Changed()
    return true, t
end

local function Valid(t)
    if type(t) ~= "table" or type(t.id) ~= "string" or type(t.players) ~= "table" or type(t.rounds) ~= "table" then return false end
    if #t.players < 2 or #t.players > T.MAX_PLAYERS or type(t.round) ~= "number" or type(t.m) ~= "number" then return false end
    if type(t.rounds[t.round]) ~= "table" or type(t.limit) ~= "number" then return false end
    for _, p in ipairs(t.players) do
        if type(p) ~= "table" or type(p.key) ~= "string" then return false end
    end
    if type(t.byes) ~= "table" then t.byes = {} end
    if type(t.posted) ~= "table" then t.posted = {} end
    return true
end

-- login / /reload: the saved tournament comes back; one that is damaged or too old is closed
function T:Initialize()
    self.active = nil
    local t = type(ForeverRollDB) == "table" and ForeverRollDB.tournament or nil
    if t == nil then return end
    if not Valid(t) then
        ForeverRollDB.tournament = nil
        return
    end
    if t.finished then
        if Now() - (t.updatedAt or 0) > T.STALE_SECONDS then ForeverRollDB.tournament = nil else self.active = t end
        return
    end
    if Now() - (t.updatedAt or 0) > T.STALE_SECONDS then
        ForeverRollDB.tournament = nil
        t.finished, t.ended, t.cur = true, "STALE", nil
        if Decided(t) > 0 and Addon.History then pcall(Addon.History.RecordTournament, Addon.History, t) end
        self.staleClosed = true
        return
    end
    self.active = t
end

-- the roster and the engine are ready: the current duel is taken up again (its chain is gone after a /reload)
function T:OnEnterWorld()
    if self.staleClosed then
        self.staleClosed = nil
        Addon:Print(Addon:L("TOUR_STALE_CLOSED"))
    end
    local t = self.active
    if t and not t.finished then
        local m = self:CurrentMatch(t)
        if m and not m.winner then
            if t.cur then
                if not Engine():FindChain(t.cur.id) then self:SpawnChain(t, m, t.cur) end
            else
                self:StartMatch()
            end
        end
    end
    self:Changed()
end

function T:OnGroupChanged()
    if self.setup then self:SyncSetup(false) end
    self:Changed()
end

-- ---------------------------------------------------------------------------------------------------
-- what the window and the chat say
-- ---------------------------------------------------------------------------------------------------
local function L(...) return Addon:L(...) end
local function Lab(p) return type(p) == "table" and (p.label or p.name) or tostring(p or "?") end

-- "Round 2", "Semifinal", "Final": by the number of players in that round
function T.RoundName(data, r)
    local n = 0
    for _, m in ipairs(data.rounds[r] or {}) do
        n = n + (m.a and 1 or 0) + (m.b and 1 or 0)
    end
    if n == 2 then return L("TOUR_ROUND_FINAL") end
    if n == 4 then return L("TOUR_ROUND_SEMI") end
    return L("TOUR_ROUND_N", r)
end

-- the bracket as text lines; data: a running tournament or the copy in the history (players: tables or plain names)
function T.TreeLines(data, curRound, curMatch, running)
    local lines = {}
    for r, ms in ipairs(data.rounds) do
        lines[#lines + 1] = "|cffffd24d" .. T.RoundName(data, r) .. "|r"
        for i, m in ipairs(ms) do
            local a = Lab(data.players[m.a])
            local text
            if not m.b then
                text = a .. " - " .. L("TOUR_BYE")
                text = "|cff94a3b8" .. text .. "|r"
            else
                text = L("TOUR_VS", a, Lab(data.players[m.b]))
                if m.winner then
                    text = text .. "  >  |cff34d399" .. Lab(data.players[m.winner]) .. "|r"
                    if m.how == "WALKOVER" then text = text .. " |cff94a3b8(" .. L("TOUR_WALKOVER") .. ")|r" end
                elseif running and r == curRound and i == curMatch then
                    text = "|cfffbbf24* " .. text .. "|r"
                else
                    text = "|cffcbd5e1" .. text .. "|r"
                end
            end
            lines[#lines + 1] = "  " .. text
        end
    end
    local total = TotalRounds(#data.players)
    if running and curRound < total then
        lines[#lines + 1] = "|cff94a3b8" .. L("TOUR_TREE_MORE", total - curRound) .. "|r"
    end
    return lines
end

-- the lines above the bracket: the round, the duel, the state, what the leader has to decide
function T:StatusLines(t)
    t = t or self.active
    local lines = {}
    if not t then return lines end
    if t.finished then
        if t.ended == "DONE" then
            lines[1] = "|cff34d399" .. L("TOUR_CHAMPION", Lab(t.players[t.champion])) .. "|r"
        else
            lines[1] = "|cff94a3b8" .. L("TOUR_ENDED") .. "|r"
        end
        return lines
    end
    local m, r = self:CurrentMatch(t)
    if not m then return lines end
    local a, b = Lab(t.players[m.a]), Lab(t.players[m.b])
    lines[1] = "|cfffbbf24" .. T.RoundName(t, r) .. ": " .. L("TOUR_VS", a, b) .. "|r"
    local cur = t.cur
    if not cur then
        lines[2] = "|cff94a3b8" .. L(t.why == "RAID" and "TOUR_NOT_STARTED_RAID" or "TOUR_NOT_STARTED") .. "|r"
        return lines
    end
    local last = cur.rolls and cur.rolls[#cur.rolls]
    if cur.stalled then
        lines[2] = "|cfff87171" .. L("TOUR_STALLED") .. "|r"
    elseif last then
        lines[2] = L("TOUR_LAST_ROLL", Addon:StripRealm(last.p), last.v, cur.nextMax or t.limit)
    else
        lines[2] = L("TOUR_WAIT_FIRST", cur.nextMax or t.limit)
    end
    local gone = self:MissingNames(t)
    if #gone > 0 then lines[#lines + 1] = "|cfff87171" .. L("TOUR_MISSING", concat(gone, ", ")) .. "|r" end
    return lines
end

-- ---------------------------------------------------------------------------------------------------
-- announcements: only by a click, one message per click
-- ---------------------------------------------------------------------------------------------------
-- START | DUEL | WIN and the key that remembers that it was said; nil when there is nothing to say
function T:AnnounceInfo()
    local t = self.active
    if not t then return nil end
    if t.finished then
        if t.ended == "DONE" then return "WIN", "W" end
        return nil
    end
    local m = self:CurrentMatch(t)
    if not m or not m.b or not t.cur then return nil end
    return t.posted.S and "DUEL" or "START", "M" .. t.round .. "." .. t.m .. "." .. (m.restarts or 0)
end

-- the suffix of the label (TOUR_BTN_<x>) and whether a click does anything
function T:ButtonState()
    local t = self.active
    local kind, key = self:AnnounceInfo()
    if not kind then return "IDLE", false end
    if t.posted[key] then return "DONE", false end
    local st = Addon.GroupChat:State(false)
    return st == "OK" and kind or st, st == "OK"
end

function T:AnnounceText(kind)
    local t = self.active
    if not t then return nil end
    if kind == "WIN" then return L("TOUR_CHAT_WIN", Lab(t.players[t.champion])) end
    local m, r = self:CurrentMatch(t)
    if not m or not m.b then return nil end
    local limit = t.cur and t.cur.nextMax or t.limit
    local a, b = Lab(t.players[m.a]), Lab(t.players[m.b])
    if kind == "START" then return L("TOUR_CHAT_START", #t.players, t.limit, T.RoundName(t, r), a, b, limit) end
    return L("TOUR_CHAT_DUEL", T.RoundName(t, r), a, b, limit)
end

-- exactly one message per click; called from the button's OnClick and nowhere else
function T:Post()
    local t = self.active
    local kind, key = self:AnnounceInfo()
    if not kind or t.posted[key] then return false end
    local _, enabled = self:ButtonState()
    if not enabled then return false end
    local text = self:AnnounceText(kind)
    if not text then return false end
    -- the flags first: a second click can never produce a second message
    t.posted[key] = true
    if kind == "START" then t.posted.S = true end
    if not Addon.GroupChat:Send(text, false) then
        t.posted[key] = nil
        if kind == "START" then t.posted.S = nil end
        return false
    end
    self:Changed()
    return true
end

-- ---------------------------------------------------------------------------------------------------
-- /fr tournament | tour [start value] | add <name> | stop
-- ---------------------------------------------------------------------------------------------------
function T:Slash(arg)
    arg = strtrim(arg or "")
    local word, rest = arg:match("^(%S+)%s*(.*)$")
    word = word and strlower(word) or ""
    if word == "stop" or word == "abort" or word == "cancel" then
        Addon:Print(L(self:Abort() and "TOUR_STOPPED" or "TOUR_STOP_NONE"))
        return
    end
    local running = self.active and not self.active.finished
    if word == "add" and not running then
        local ok, why = self:AddName(rest)
        if not ok then Addon:Print(L("TOUR_ERR_" .. tostring(why))) end
    elseif word ~= "" and not running then
        local n = T.ParseLimit(arg)
        if n then self:EnsureSetup().limit = n else Addon:Print(L("TOUR_ERR_LIMIT", T.MIN_LIMIT, T.MAX_LIMIT)) end
    end
    if Addon.TournamentUI then Addon.TournamentUI:Show() end
end
