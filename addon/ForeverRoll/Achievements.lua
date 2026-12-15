local _, Addon = ...

-- C8: achievements with a friendly sense of gallows humour. What is checked is the saved history and nothing else:
-- the own, real, decided results (no simulation, no cancelled roll, no deleted entry, no guess). The unlocked state is
-- the character's own data like the wish list: it lives in ForeverRollDB.achievements[<name>-<realm>] and no limit, no
-- prune, no "clear history", no undo and no settings reset touches it.
--   * nothing here encourages gambling: no stakes, no gold, no debts, no number of Deathrolls
--   * an unlock happens exactly once per character. The date is the one of the entry that triggered it.
--   * history that exists when a character first logs in (or when an update adds achievements) is entered silently
--   * counting achievements keep the ids of the entries they counted (at most `goal` of them): a trimmed or deleted
--     history cannot make them unreachable, and an entry that is recorded again, undone or reloaded counts only once
--   * a result is only used when it has stayed unchanged for SETTLE_SECONDS: a late result, a corrected winner or a guess
--     that is replaced by the real line restarts the wait (RecordItemRoll rewrites the entry in place). An unlock can
--     never be taken back, so a result must be final before it counts.
--   * every check runs under pcall; a broken one is reported once per session and never disturbs a roll or the history
--   * the toasts are collected while the player fights or has a roll open and shown afterwards (see AchievementsUI)
local type, pairs, ipairs, tostring, tonumber, pcall = type, pairs, ipairs, tostring, tonumber, pcall
local strlower = string.lower
local sort, tinsert, tremove = table.sort, table.insert, table.remove
local max, min = math.max, math.min

local Ach = { queue = {}, dirty = {}, failed = {} }
Addon.Achievements = Ach

local VERSION = 1             -- the highest `since` of the list: a character that was scanned for less is scanned again
local SETTLE_SECONDS = 20     -- a result must stay unchanged this long before it counts
local RETRY_SECONDS = 5       -- the own name is not readable yet / a result is not settled yet
local TOAST_SECONDS = 6       -- how long one toast stays
local TOAST_GAP = 0.6         -- pause between two toasts
local POLL_SECONDS = 2        -- while toasts wait: how often "busy" is asked again
local SUMMARY_FROM = 4        -- this many at once: one summary instead of a row of toasts
local DIRTY_MAX_AGE = 600     -- a result that could not be evaluated for this long (no identity) is dropped

local function Now() return time and time() or 0 end
local function Clock() return GetTime and GetTime() or 0 end

-- ---------------------------------------------------------------------------------------------------
-- who is who. Names are compared as full names: on Forever a bare first name is nobody, because several
-- characters share it; on Era the realm is cut off like everywhere else.
-- ---------------------------------------------------------------------------------------------------
local function Canon(name)
    if type(name) ~= "string" or name == "" then return "" end
    local key = strlower(Addon:StripRealm(name))
    if Addon.GetSurnameSeparator() then key = key:gsub("%-", " ") end
    return key
end

local function IsFull(key)
    return key ~= "" and (not Addon.GetSurnameSeparator() or key:find(" ", 1, true) ~= nil)
end

-- key of the character (like the wish list: name-realm) and its comparable name; nil while the client does not tell
-- the full name yet. Nothing is ever saved under a name that may still change.
local function Identity()
    local name = Addon:GetUnitNameSafe("player")
    if type(name) ~= "string" or name == "" or name == UNKNOWNOBJECT or name == "Unknown" then return nil end
    local myKey = Canon(name)
    if not IsFull(myKey) then return nil end
    local realm = GetRealmName and GetRealmName() or ""
    if type(realm) ~= "string" then realm = "" end
    return name .. "-" .. realm, myKey
end

local function Num(v)
    if type(v) == "number" and v == v then return v end
    return nil
end

local ROLLED = { NEED = true, GREED = true, DE = true }

local function IsSimulated(t)
    return t.isSimulated or (type(t.id) == "string" and t.id:sub(1, 4) == "sim_")
end

-- ---------------------------------------------------------------------------------------------------
-- the list. item(c): c.e entry, c.run, c.mine (the own participant), c.won, c.v (own roll value or nil)
--                roll(r): one own first roll of a free /roll 1-100
--                chain(c): c.cr, c.first (the own first roll of a finished chain), c.last (its last roll)
-- ---------------------------------------------------------------------------------------------------
local DEFS = {
    { id = "CLOSE_CALL", since = 1,
      -- a 99 that lost to a roll of the same kind (Need against Need, ...) that was 99 or 100: a higher Need over a Greed
      -- 99 is a lost category, not a near miss
      item = function(c)
          local e, m = c.e, c.mine
          if e.outcome ~= "WON" or c.won or not m or c.v ~= 99 then return false end
          local wr = Num(e.winRoll)
          return wr ~= nil and wr >= 99 and Canon(e.winner) ~= "" and e.winType == m.rollType
      end },
    { id = "GREED_GOOD", since = 1, goal = 10,
      item = function(c) return c.won and c.mine ~= nil and c.mine.rollType == "GREED" end },
    { id = "SOULMATES", since = 1,
      -- the same number as another player in the same roll; a bare first name never counts as "another" (it could be me)
      item = function(c)
          if not c.v then return false end
          for _, p in ipairs(c.e.participants) do
              if type(p) == "table" and p ~= c.mine and ROLLED[p.rollType] and p.rollValue == c.v then
                  local k = Canon(p.name)
                  if IsFull(k) and k ~= c.myKey then return true end
              end
          end
          return false
      end },
    { id = "SUDDEN_DEATH", since = 1,
      -- the first move of the player in a finished Deathroll chain is a 1 and ends it
      chain = function(c)
          local r = c.first
          return r ~= nil and r == c.last and r.value == 1 and r.minVal == 1 and (Num(r.maxVal) or 0) >= 10
      end },
    { id = "ROLL_100", since = 1,
      item = function(c) return c.v == 100 end,
      roll = function(r) return r.value == 100 end },
    { id = "ROLL_1", since = 1,
      item = function(c) return c.v == 1 end,
      roll = function(r) return r.value == 1 end },
    { id = "FIRST_WIN", since = 1,
      item = function(c) return c.won end },
    { id = "NEED_FIVE", since = 1, goal = 5,
      item = function(c) return c.won and c.mine ~= nil and c.mine.rollType == "NEED" end },
    { id = "DE_WIN", since = 1,
      item = function(c) return c.won and c.mine ~= nil and c.mine.rollType == "DE" end },
    { id = "EPIC_WIN", since = 1,
      item = function(c) return c.won and (Num(c.e.quality) or 0) >= 4 end },
    { id = "LOW_WIN", since = 1,
      item = function(c) return c.won and c.v ~= nil and c.v <= 10 end },
    { id = "PASS_TEN", since = 1, goal = 10,
      item = function(c) return c.mine ~= nil and c.mine.rollType == "PASS" end },
    { id = "RAID_WIN", since = 1,
      item = function(c) return c.won and type(c.run) == "table" and c.run.instanceType == "raid" end },
}
Ach.DEFS = DEFS
Ach.VERSION = VERSION
Ach.SETTLE_SECONDS = SETTLE_SECONDS

local BY_ID = {}
for _, d in ipairs(DEFS) do BY_ID[d.id] = d end
Ach.BY_ID = BY_ID

function Ach:NameOf(id) return Addon:L("ACH_" .. tostring(id) .. "_N") end
function Ach:TextOf(id) return Addon:L("ACH_" .. tostring(id) .. "_D") end

-- ---------------------------------------------------------------------------------------------------
-- the saved state
-- ---------------------------------------------------------------------------------------------------
local function Root()
    Addon:EnsureDB()
    if Addon.dbFromNewerVersion then return nil end -- written by a newer addon: read as it is, never rewritten
    if type(ForeverRollDB.achievements) ~= "table" then ForeverRollDB.achievements = {} end
    return ForeverRollDB.achievements
end

local function Normalize(store)
    if type(store.got) ~= "table" then store.got = {} end
    if type(store.prog) ~= "table" then store.prog = {} end
    return store
end

local function Count(set)
    local n = 0
    if type(set) == "table" then for _ in pairs(set) do n = n + 1 end end
    return n
end

local SCAN_TRIES = 3
local scanTries = {} -- per character key, this session only (never saved)

-- the store of the character that plays now (created on first use), its key and its comparable name.
-- nil while the identity is not certain. Old history is entered here, once per list version.
function Ach:Ready()
    if not Addon.dbMigrated then return nil end -- the runs of an old database are not claimed by their characters yet
    local key, myKey = Identity()
    if not key then return nil end
    local root = Root()
    if not root then return nil end
    local store = root[key]
    if type(store) ~= "table" then
        store = {}
        root[key] = store
    end
    Normalize(store)
    -- The mark is only set when the scan really ran through: a scan that broke halfway through leaves the rest of the
    -- runs unscanned, and marking it would lose them forever. It is tried again, but only a few times per session (a
    -- broken client must not throw on every event); the next login looks again.
    if (tonumber(store.scan) or 0) < VERSION then
        local tries = scanTries[key] or 0
        if tries < SCAN_TRIES then
            scanTries[key] = tries + 1
            local ok, err = pcall(self.Scan, self, store, myKey)
            if ok then
                store.scan = VERSION
                scanTries[key] = nil
            else
                self:Fail("SCAN", err)
            end
        end
    end
    return store, key, myKey
end

function Ach:Fail(id, err)
    if self.failed[id] then return end
    self.failed[id] = true
    local d = BY_ID[id]
    Addon:Print(Addon:L("ACH_ERR", d and self:NameOf(id) or tostring(id), tostring(err):sub(1, 140)))
end

-- the own first roll is the one that counts; a repeated roll of a /roll group is marked `ignored`
local function EntryStamp(e, run)
    return Num(e.timestamp) or Num(run and (run.updatedAt or run.startedAt)) or Now()
end

function Ach:Grant(store, def, ts, silent)
    if store.got[def.id] then return false end
    store.got[def.id] = Num(ts) or Now()
    store.prog[def.id] = nil -- the counted ids are not needed any more
    if not silent then self:Queue(def.id) end
    return true
end

-- a counting achievement: the entry is counted once (by its id), the goal unlocks it
local function CountEntry(store, def, entryId)
    local set = store.prog[def.id]
    if type(set) ~= "table" then set = {} store.prog[def.id] = set end
    set[entryId] = true
    return Count(set) >= def.goal
end

-- ---------------------------------------------------------------------------------------------------
-- evaluation
-- ---------------------------------------------------------------------------------------------------
local function Pending(store, defs, field)
    local list = {}
    for _, d in ipairs(defs or DEFS) do
        if d[field] and not store.got[d.id] then list[#list + 1] = d end
    end
    return list
end

-- one saved loot roll. silent: no toast (history that is entered afterwards)
function Ach:EvalItem(store, e, run, silent, myKey, defs)
    if type(e) ~= "table" or e.deleted or e.inferred or IsSimulated(e) or type(e.participants) ~= "table" then return end
    if e.outcome ~= "WON" and e.outcome ~= "ALL_PASSED" then return end -- cancelled, open, or something unknown
    local list = Pending(store, defs, "item")
    if #list == 0 then return end
    local c = { e = e, run = run, myKey = myKey }
    for _, p in ipairs(e.participants) do
        if type(p) == "table" and Canon(p.name) == myKey then
            if c.mine and (c.mine.rollType ~= p.rollType or c.mine.rollValue ~= p.rollValue) then
                c.mine, c.ambiguous = nil, true -- two different records for "me": do not guess
                break
            end
            c.mine = c.mine or p
        end
    end
    if c.ambiguous then c.mine = nil end
    if c.mine and ROLLED[c.mine.rollType] then
        local v = Num(c.mine.rollValue)
        if v and v >= 1 and v <= 100 then c.v = v end
    end
    c.won = e.outcome == "WON" and not c.ambiguous and Canon(e.winner) == myKey
    local entryId = e.id ~= nil and tostring(e.id) or nil
    local ts = EntryStamp(e, run)
    for _, d in ipairs(list) do
        local ok, hit = pcall(d.item, c)
        if not ok then
            self:Fail(d.id, hit)
        elseif hit then
            if not d.goal then
                self:Grant(store, d, ts, silent)
            elseif entryId and CountEntry(store, d, entryId) then
                self:Grant(store, d, ts, silent)
            end
        end
    end
end

-- one saved /roll group or Deathroll chain. Only what the character itself rolled; a raid roll is no free roll.
function Ach:EvalCustom(store, cr, myKey, silent, defs)
    if type(cr) ~= "table" or type(cr.rolls) ~= "table" or IsSimulated(cr) then return end
    if cr.kind == "CUSTOM" then
        local list = Pending(store, defs, "roll")
        if #list == 0 then return end
        local ts
        for _, r in ipairs(cr.rolls) do
            if type(r) == "table" and not r.ignored and not r.tie and r.minVal == 1 and r.maxVal == 100 and Num(r.value)
                and Canon(r.player) == myKey then
                ts = ts or Num(r.timestamp) or Num(cr.startedAt) or Now()
                for _, d in ipairs(list) do
                    local ok, hit = pcall(d.roll, r)
                    if not ok then self:Fail(d.id, hit) elseif hit then self:Grant(store, d, Num(r.timestamp) or ts, silent) end
                end
                break -- the first roll of the player is the one that counts
            end
        end
    elseif cr.kind == "DEATHROLL" then
        if not cr.finished or cr.aborted then return end
        local list = Pending(store, defs, "chain")
        if #list == 0 then return end
        local c = { cr = cr }
        for _, r in ipairs(cr.rolls) do
            if type(r) == "table" and Canon(r.player) == myKey then c.first = r break end
        end
        c.last = cr.rolls[#cr.rolls]
        if not c.first then return end
        for _, d in ipairs(list) do
            local ok, hit = pcall(d.chain, c)
            if not ok then self:Fail(d.id, hit) elseif hit then self:Grant(store, d, Num(c.first.timestamp) or Num(cr.startedAt), silent) end
        end
    end
end

-- history that exists already: silently, oldest first, so that the date is the one of the entry that triggered it.
-- Only runs and rolls that name this character as their recorder are used; one without `char` is nobody's.
function Ach:Scan(store, myKey)
    local from = tonumber(store.scan) or 0
    local defs = {}
    for _, d in ipairs(DEFS) do
        if d.since > from and not store.got[d.id] then defs[#defs + 1] = d end
    end
    if #defs == 0 then return end
    local db = ForeverRollDB
    for i = #db.runs, 1, -1 do
        local run = db.runs[i]
        if type(run) == "table" and type(run.items) == "table" and Canon(run.char) == myKey then
            for j = #run.items, 1, -1 do
                local e = run.items[j]
                if type(e) == "table" and not self.dirty[e] then self:EvalItem(store, e, run, true, myKey, defs) end
            end
        end
    end
    for i = #db.customRolls, 1, -1 do
        local cr = db.customRolls[i]
        if type(cr) == "table" and Canon(cr.char) == myKey and not self.dirty[cr] then self:EvalCustom(store, cr, myKey, true, defs) end
    end
end

-- ---------------------------------------------------------------------------------------------------
-- what the history reports
-- ---------------------------------------------------------------------------------------------------
-- an entry was saved or changed: it is evaluated once it has stayed as it is. Costs one table write per call.
function Ach:OnItemEntry(entry, run)
    if type(entry) ~= "table" then return end
    self.dirty[entry] = { at = Clock(), run = run }
    if C_Timer and C_Timer.After then
        self:ScheduleSweep(SETTLE_SECONDS + 0.5)
    else
        self:Sweep(true)
    end
end

-- a /roll group or a chain was saved or changed: the own roll is a fact, nothing to wait for
function Ach:OnCustomRoll(cr)
    if type(cr) ~= "table" or (cr.kind ~= "CUSTOM" and cr.kind ~= "DEATHROLL") then return end
    if cr.kind == "DEATHROLL" and (not cr.finished or cr.aborted) then return end
    local store, _, myKey = self:Ready()
    if store then
        self:EvalCustom(store, cr, myKey, false)
    else
        self.dirty[cr] = { at = Clock(), custom = true }
        self:ScheduleSweep(RETRY_SECONDS)
    end
end

function Ach:ScheduleSweep(delay)
    if self.sweepPending or not (C_Timer and C_Timer.After) then return end
    self.sweepPending = true
    C_Timer.After(delay, function()
        Ach.sweepPending = nil
        Ach:Sweep()
    end)
end

function Ach:Sweep(now, silent)
    local ok, err = pcall(self.SweepInner, self, now, silent)
    if not ok then self:Fail("SWEEP", err) end
end

function Ach:SweepInner(now, silent)
    if next(self.dirty) == nil then return end
    local store, _, myKey = self:Ready()
    local clock = Clock()
    local wait
    for obj, rec in pairs(self.dirty) do
        if obj.deleted then
            self.dirty[obj] = nil
        elseif not store then
            if clock - rec.at > DIRTY_MAX_AGE then self.dirty[obj] = nil else wait = RETRY_SECONDS end
        elseif rec.custom then
            self.dirty[obj] = nil
            self:EvalCustom(store, obj, myKey, silent)
        else
            local left = SETTLE_SECONDS - (clock - rec.at)
            if now or left <= 0 then
                self.dirty[obj] = nil
                self:EvalItem(store, obj, rec.run, silent, myKey)
            else
                wait = wait and min(wait, left) or left
            end
        end
    end
    if wait then self:ScheduleSweep(max(wait, 1)) end
end

-- logging out or /reload: what still waits is as final as it will ever be (the session that could correct it is gone),
-- and the next login does not read the old history again
function Ach:OnLogout()
    self:Sweep(true, true)
end

-- the first look after logging in: identity, old history; retried while the client does not know the full name
function Ach:OnEnterWorld()
    self.inCombat = nil
    local store = self:Ready()
    if not store and not Addon.dbFromNewerVersion and C_Timer and C_Timer.After then
        self.identityTries = (self.identityTries or 0) + 1
        if self.identityTries <= 40 and not self.identityPending then
            self.identityPending = true
            C_Timer.After(RETRY_SECONDS, function()
                Ach.identityPending = nil
                -- the migration waits for the own name too: it is asked again (it does nothing when it is done)
                pcall(Addon.MigrateDB, Addon)
                if not Ach:Ready() then Ach:OnEnterWorld() end
            end)
        end
    end
end

-- ---------------------------------------------------------------------------------------------------
-- reading (overview window)
-- ---------------------------------------------------------------------------------------------------
-- the key of the character that plays now, or nil
function Ach:CurrentKey()
    return (Identity())
end

function Ach:Chars()
    local list = {}
    local db = ForeverRollDB
    if type(db) == "table" and type(db.achievements) == "table" then
        for key, store in pairs(db.achievements) do
            if type(key) == "string" and type(store) == "table" then list[#list + 1] = key end
        end
    end
    sort(list)
    return list
end

-- display name of a store key: "Name" without a realm, "Name (Realm)" with one
function Ach:CharLabel(key)
    local name, realm = tostring(key):match("^([^%-]*)%-(.*)$") -- names have no hyphen, realms may (Azjol-Nerub)
    if not name then return tostring(key) end
    if realm == "" then return name end
    return name .. " (" .. realm .. ")"
end

-- { { def, at (unlock date or nil), n, goal }, ... } for the store of a character
function Ach:Rows(charKey)
    local db = ForeverRollDB
    local store = type(db) == "table" and type(db.achievements) == "table" and db.achievements[charKey]
    if type(store) ~= "table" then store = nil end
    local got = store and type(store.got) == "table" and store.got or {}
    local prog = store and type(store.prog) == "table" and store.prog or {}
    local rows = {}
    for _, d in ipairs(DEFS) do
        local at = Num(got[d.id])
        rows[#rows + 1] = { def = d, at = at, goal = d.goal, n = d.goal and (at and d.goal or Count(prog[d.id])) or nil }
    end
    return rows
end

function Ach:CountUnlocked(charKey)
    local n = 0
    for _, r in ipairs(self:Rows(charKey)) do if r.at then n = n + 1 end end
    return n, #DEFS
end

-- ---------------------------------------------------------------------------------------------------
-- toasts: collected, shown one after the other (or as one summary) when nothing needs the player's hands
-- ---------------------------------------------------------------------------------------------------
-- fighting, a roll that waits for an answer (also one of Blizzard's own frames), a running Deathroll chain
function Ach:Busy()
    local inCombat = self.inCombat
    if inCombat == nil then inCombat = InCombatLockdown and InCombatLockdown() or false end
    if inCombat then return true end
    local engine = Addon.RollEngine
    if engine then
        if engine.HasOpenRolls and engine:HasOpenRolls() then return true end
        local timeout = (Addon:GetConfig().deathrollTimeoutSec or 90) + 1
        for _, dr in ipairs(engine.activeDeathrolls or {}) do
            if not dr.finished and not dr.aborted and (Now() - (dr.updatedAt or dr.startedAt or 0)) <= timeout then return true end
        end
    end
    if GetActiveLootRollIDs then
        local ok, ids = pcall(GetActiveLootRollIDs)
        if ok and type(ids) == "table" and #ids > 0 then return true end
    end
    return false
end

function Ach:ToastsWanted()
    local cfg = Addon:GetConfig()
    return cfg.enabled and cfg.showAchievements and true or false
end

function Ach:Queue(id)
    if not self:ToastsWanted() then return end -- switched off: unlocked all the same, silently
    for _, q in ipairs(self.queue) do if q == id then return end end
    for _, q in ipairs(self.showing and self.showing.ids or {}) do if q == id then return end end
    self.queue[#self.queue + 1] = id
    self:Pump()
end

function Ach:SchedulePump(delay)
    if self.pumpPending or not (C_Timer and C_Timer.After) then return end
    self.pumpPending = true
    C_Timer.After(delay or POLL_SECONDS, function()
        Ach.pumpPending = nil
        Ach:Pump()
    end)
end

function Ach:Pump()
    if not self:ToastsWanted() then
        self.queue = {}
        self:Interrupt(true)
        return
    end
    if self.showing or #self.queue == 0 then return end
    if self:Busy() then
        self:SchedulePump(POLL_SECONDS)
        return
    end
    local ids, summary
    if #self.queue >= SUMMARY_FROM then
        ids, summary = self.queue, true
        self.queue = {}
    else
        ids = { tremove(self.queue, 1) }
    end
    self.toastToken = (self.toastToken or 0) + 1
    local token = self.toastToken
    self.showing = { ids = ids, summary = summary, token = token }
    if Addon.AchievementsUI then
        local ok, err = pcall(Addon.AchievementsUI.ShowToast, Addon.AchievementsUI, ids, summary)
        if not ok then self:Fail("TOAST", err) end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(TOAST_SECONDS, function() Ach:EndToast(token) end)
    else
        self:EndToast(token)
    end
end

function Ach:EndToast(token)
    local s = self.showing
    if not s or s.token ~= token then return end
    self.showing = nil
    if Addon.AchievementsUI then pcall(Addon.AchievementsUI.HideToast, Addon.AchievementsUI) end
    if #self.queue > 0 then self:SchedulePump(TOAST_GAP) end
end

-- a roll opened, a fight began, a chain started: a toast that is showing makes room and waits for its turn again
function Ach:Interrupt(drop)
    local s = self.showing
    if not s then return end
    self.showing = nil
    if Addon.AchievementsUI then pcall(Addon.AchievementsUI.HideToast, Addon.AchievementsUI) end
    if not drop then
        for i = #s.ids, 1, -1 do tinsert(self.queue, 1, s.ids[i]) end
        if #self.queue > 0 then self:SchedulePump(POLL_SECONDS) end
    end
end

function Ach:OnCombat(inCombat)
    self.inCombat = inCombat and true or false
    if inCombat then self:Interrupt() elseif #self.queue > 0 then self:SchedulePump(1) end
end

-- called when the setting changes
function Ach:OnOptionChanged()
    if not self:ToastsWanted() then
        self.queue = {}
        self:Interrupt(true)
    end
end
