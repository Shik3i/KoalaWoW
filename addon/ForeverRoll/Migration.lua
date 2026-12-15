local _, Addon = ...

-- SavedVariables schema. ForeverRollDB.schemaVersion is the authority (the old config.schemaVersion
-- field is ignored). A database written by a newer addon version is never touched or migrated back.
--   v1 -> v2: backup in backupV1, simulator entries removed, "You/Euch/Ihr" winners attributed where the
--             data leave no doubt, empty runs removed, runs carry the recording character (`char`).
-- The backup is dropped after BACKUP_KEEP_LOGINS further logins.

local CURRENT_SCHEMA = 2
local BACKUP_KEEP_LOGINS = 5
local PRONOUNS = { ["you"] = true, ["euch"] = true, ["ihr"] = true, ["du"] = true }

local type, pairs, ipairs, tostring, strlower = type, pairs, ipairs, tostring, string.lower
local time = time

Addon.SCHEMA_VERSION = CURRENT_SCHEMA

local function DeepCopy(v, seen)
    if type(v) ~= "table" then
        return v
    end
    seen = seen or {}
    if seen[v] then
        return seen[v]
    end
    local out = {}
    seen[v] = out
    for k, x in pairs(v) do
        out[DeepCopy(k, seen)] = DeepCopy(x, seen)
    end
    return out
end

local function IsPronoun(name)
    return type(name) == "string" and PRONOUNS[strlower(name)] == true
end

local function IsSimulated(entry)
    return type(entry) == "table" and type(entry.id) == "string" and entry.id:sub(1, 4) == "sim_"
end

local function FirstWord(key)
    return key:match("^(%S+)") or key
end

local function NameKey(name)
    return Addon:NormalizePlayerKey(name)
end

-- all distinct full-name keys (more than one word) that occur as participant or winner in a run
local function FullNamesOfRun(run)
    local set = {}
    local function add(name)
        if type(name) == "string" and not IsPronoun(name) then
            local key = NameKey(name)
            if key ~= "" then
                set[key] = true
            end
        end
    end
    for _, item in ipairs(run.items or {}) do
        add(item.winner)
        for _, p in ipairs(item.participants or {}) do
            add(p.name)
        end
    end
    return set
end

-- v1 rosters used the lower-cased FIRST word as key (and always contained the recording character).
-- Decides whether the run is the current character's: my first name is in the roster and no other full
-- name with the same first name took part. Anything else is ambiguous: nothing is changed.
local function RunBelongsToMe(run, meKey, meFirst)
    local roster = run.roster or {}
    if not (roster[meFirst] or roster[meKey]) then
        return false
    end
    for key in pairs(FullNamesOfRun(run)) do
        if key ~= meKey and FirstWord(key) == meFirst then
            return false
        end
    end
    return true
end

-- one-word roster keys become full-name keys where exactly one full name of the run fits
local function RewriteRosterKeys(run, meKey, meFirst, isMine)
    local roster = run.roster
    if type(roster) ~= "table" then
        return
    end
    local names = FullNamesOfRun(run)
    local byFirst = {}
    for key in pairs(names) do
        if key:find("%s") then
            local first = FirstWord(key)
            byFirst[first] = byFirst[first] or {}
            byFirst[first][#byFirst[first] + 1] = key
        end
    end
    local renames = {}
    for key, class in pairs(roster) do
        if not key:find("%s") then
            local target
            if isMine and key == meFirst then
                target = meKey
            elseif key == meFirst then
                target = nil -- my first name in a run that is not clearly mine: stays ambiguous
            elseif byFirst[key] and #byFirst[key] == 1 then
                target = byFirst[key][1]
            end
            if target and target ~= key then
                renames[#renames + 1] = { key, target, class }
            end
        end
    end
    for _, r in ipairs(renames) do
        roster[r[1]] = nil
        roster[r[2]] = roster[r[2]] or r[3]
    end
end

-- In a run of the current character every You/Euch/Ihr belongs to this character: merged into the own
-- participant entry of that roll, or (without one) that entry is renamed.
local function AttributePronouns(run, me, meKey)
    for _, item in ipairs(run.items or {}) do
        local mine
        for _, p in ipairs(item.participants or {}) do
            if not IsPronoun(p.name) and NameKey(p.name) == meKey then
                mine = p
                break
            end
        end
        for i = #(item.participants or {}), 1, -1 do
            local p = item.participants[i]
            if IsPronoun(p.name) then
                if mine then
                    mine.rollType = mine.rollType or p.rollType
                    mine.rollValue = mine.rollValue or p.rollValue
                    mine.isWinner = mine.isWinner or p.isWinner
                    mine.classFile = mine.classFile or p.classFile
                    table.remove(item.participants, i)
                else
                    p.name = me
                    mine = p
                end
            end
        end
        if IsPronoun(item.winner) then
            item.winner = me
            if not mine then
                mine = { name = me, isWinner = true }
                item.participants = item.participants or {}
                table.insert(item.participants, mine)
            end
            mine.isWinner = true
            item.winnerClass = item.winnerClass or mine.classFile
        end
    end
end

-- Old runs without a recording character: the ones that are clearly the current character's become its
-- own. Runs on every login, because one database holds the runs of all characters of the account and
-- only the character itself can recognise its runs. Runs written since v2 always carry `char`.
function Addon:ClaimOldRuns()
    local me = self:GetPlayerName()
    local meKey = NameKey(me)
    local meFirst = FirstWord(meKey)
    for _, run in ipairs(ForeverRollDB.runs) do
        if not run.char then
            local mine = RunBelongsToMe(run, meKey, meFirst)
            RewriteRosterKeys(run, meKey, meFirst, mine)
            if mine then
                run.char = me
                AttributePronouns(run, me, meKey)
            end
        end
    end
end

function Addon:MigrateToV2()
    for i = #ForeverRollDB.customRolls, 1, -1 do
        if IsSimulated(ForeverRollDB.customRolls[i]) then
            table.remove(ForeverRollDB.customRolls, i)
        end
    end
    for i = #ForeverRollDB.runs, 1, -1 do
        local run = ForeverRollDB.runs[i]
        local items = run.items or {}
        for j = #items, 1, -1 do
            if IsSimulated(items[j]) then
                table.remove(items, j)
            end
        end
        if #items == 0 then
            table.remove(ForeverRollDB.runs, i)
        end
    end
    self:ClaimOldRuns()
end

-- The own name must be readable (not nil, not "Unknown") before v1 data can be attributed
local function OwnNameKnown()
    local name = Addon:GetUnitNameSafe("player")
    if type(name) ~= "string" or name == "" then
        return false
    end
    return name ~= (UNKNOWNOBJECT or "Unknown") and name ~= "Unknown"
end

-- one damaged entry must not abort the whole login: the ladder runs guarded and every stored element is checked
local function Sanitize(db)
    if type(db.runs) ~= "table" then db.runs = {} end
    if type(db.customRolls) ~= "table" then db.customRolls = {} end
    for i = #db.runs, 1, -1 do
        if type(db.runs[i]) ~= "table" then table.remove(db.runs, i) end
    end
    for i = #db.customRolls, 1, -1 do
        if type(db.customRolls[i]) ~= "table" then table.remove(db.customRolls, i) end
    end
end

-- Called once per login after EnsureDB. Safe to call again: nothing changes the second time.
function Addon:MigrateDB()
    if self.dbMigrated then
        return
    end
    self:EnsureDB()
    local db = ForeverRollDB
    Sanitize(db)
    local version = tonumber(db.schemaVersion)
    if (not version or version <= CURRENT_SCHEMA) and (#db.runs > 0 or #db.customRolls > 0) and not OwnNameKnown() then
        return -- too early (name not available yet): retried at PLAYER_LOGIN / PLAYER_ENTERING_WORLD, nothing marked
    end

    if version and version > CURRENT_SCHEMA then
        self.dbMigrated = true
        self.dbFromNewerVersion = true -- written by a newer addon: read it as is, never rewrite it
        return
    end

    if not version or version < CURRENT_SCHEMA then
        if #db.runs == 0 and #db.customRolls == 0 then
            db.schemaVersion = CURRENT_SCHEMA -- fresh database (or one whose history is empty): nothing to migrate
            self.dbMigrated = true
            return
        end
        db.backupV1 = db.backupV1 or {
            runs = DeepCopy(db.runs),
            customRolls = DeepCopy(db.customRolls),
            createdAt = time and time() or 0,
            logins = 0,
        }
        local ok, err = pcall(function()
            self:RebuildRosterIndex()
            self:MigrateToV2()
        end)
        if not ok then
            -- the database stays as it is and is tried again at the next login (nothing is marked as done)
            if self.Print then self:Print(self:L("MIG_FAILED", tostring(err):sub(1, 120))) end
            return
        end
        db.schemaVersion = CURRENT_SCHEMA
        self.dbMigrated = true
        return
    end

    self.dbMigrated = true
    local ok = pcall(function()
        self:RebuildRosterIndex()
        self:ClaimOldRuns() -- old runs of a character that logs in for the first time since the migration
    end)
    if not ok then
        self.dbMigrated = false -- a damaged run must not stop the rest of the login; try again next time
    end

    -- current schema: count logins and drop an old backup
    local backup = db.backupV1
    if type(backup) == "table" then
        backup.logins = (tonumber(backup.logins) or 0) + 1
        if backup.logins >= BACKUP_KEEP_LOGINS then
            db.backupV1 = nil
        end
    end
end
