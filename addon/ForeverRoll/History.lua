local _, Addon = ...

local tinsert, tremove, sort = table.insert, table.remove, table.sort
local pairs, ipairs, tostring, tonumber = pairs, ipairs, tostring, tonumber
local strlower, strfind = string.lower, string.find
local time = time

local History = {
    active = nil, -- current run (in memory until its first entry is saved)
    recentWonLinks = {},
}
Addon.History = History

local function Now()
    return time and time() or 0
end

local function MakeRunId(instanceName, instanceID, startedAt)
    return tostring(instanceID or 0) .. "_" .. tostring(startedAt or Now()) .. "_" .. tostring(instanceName or "World")
end

-- classes of the current group, independent of any run
function History:RefreshRosterCache()
    local roster = {}
    local numMembers = GetNumGroupMembers and GetNumGroupMembers() or 0
    if numMembers > 0 then
        local prefix = (IsInRaid and IsInRaid()) and "raid" or "party"
        for i = 1, numMembers do
            local unit = prefix .. i
            if prefix == "party" and i == numMembers and not (UnitExists and UnitExists(unit)) then
                unit = "player"
            end
            if UnitExists and UnitExists(unit) then
                local name = Addon:GetUnitNameSafe(unit)
                if name then
                    roster[Addon:NormalizePlayerKey(name)] = Addon:GetUnitClassFile(unit) or "WARRIOR"
                end
            end
        end
    end
    local pKey = Addon:NormalizePlayerKey(Addon:GetPlayerName())
    if pKey ~= "" and not roster[pKey] then
        roster[pKey] = Addon:GetUnitClassFile("player") or "WARRIOR"
    end
    self.rosterCache = roster
    return roster
end

-- members only join a run's roster, they are never removed (their loot stays in the run)
function History:UpdateRunRoster(run)
    if not run then
        return
    end
    local current = self:RefreshRosterCache()
    run.roster = run.roster or {}
    for key, class in pairs(current) do
        if run.roster[key] == nil then self.version = (self.version or 0) + 1 end -- C19: the player statistics are stale
        run.roster[key] = class
    end
end

function History:FindRunById(runId)
    if not runId or not ForeverRollDB or not ForeverRollDB.runs then
        return nil
    end
    for _, run in ipairs(ForeverRollDB.runs) do
        if run.id == runId then
            return run
        end
    end
    return nil
end

-- A run lives in memory until its first entry is saved; empty runs never reach the SavedVariables.
local RUN_CONTINUE_SECONDS = 2 * 3600

local function RosterOverlapOK(run, current)
    local saved, nSaved, nCurrent, common = run.roster or {}, 0, 0, 0
    for _ in pairs(saved) do nSaved = nSaved + 1 end
    for key in pairs(current) do
        nCurrent = nCurrent + 1
        if saved[key] then common = common + 1 end
    end
    if nSaved == 0 or nCurrent == 0 then
        return true
    end
    return common / nSaved >= 0.5 or common / nCurrent >= 0.5
end

function History:GetActiveRun()
    return self.active
end

function History:CommitRun(run)
    if not run or run.committed then
        return
    end
    Addon:EnsureDB()
    run.committed = true
    tinsert(ForeverRollDB.runs, 1, run)
    self:PruneHistory()
end

-- Finds or opens the run for the current place. Returns nil in the open world unless that is logged.
function History:EnsureActiveRun()
    Addon:EnsureDB()
    local inInstance, instanceType = false, "none"
    if IsInInstance then
        inInstance, instanceType = IsInInstance()
    end
    local cfg = Addon:GetConfig()
    local current = self:RefreshRosterCache()
    local now = Now()

    local instanceName = Addon:L("HIST_OPEN_WORLD")
    local difficultyName = ""
    local instanceID = 0
    if inInstance and GetInstanceInfo then
        local name, instType, _, diffName, _, _, _, instID = GetInstanceInfo()
        if name and name ~= "" then
            instanceName = name
        end
        instanceType = instType or instanceType
        difficultyName = diffName or ""
        instanceID = instID or 0
    end
    local isWorld = instanceID == 0
    if isWorld and not cfg.logOpenWorld then
        return nil -- the last instance run stays remembered for a quick re-entry (ghost run, short trip outside)
    end

    local function continues(run)
        return run and not run.ended and run.instanceID == instanceID and run.instanceName == instanceName
            and (now - (run.updatedAt or run.startedAt or 0)) < (isWorld and 5400 or RUN_CONTINUE_SECONDS)
            and RosterOverlapOK(run, current)
    end

    local run = self.active
    if not continues(run) then
        run = nil
        local top = ForeverRollDB.runs[1]
        if continues(top) then
            run = top
            top.committed = true
        end
    end
    if run then
        self.active = run
        run.updatedAt = now
        self:UpdateRunRoster(run)
        return run
    end

    local newRun = {
        id = MakeRunId(instanceName, instanceID, now),
        instanceName = instanceName,
        instanceType = instanceType or "none",
        difficultyName = difficultyName,
        instanceID = instanceID,
        startedAt = now,
        updatedAt = now,
        char = Addon:GetPlayerName(),
        roster = {},
        items = {},
    }
    self:UpdateRunRoster(newRun)
    self.active = newRun
    return newRun
end

function History:OnZoneOrInstanceChanged()
    local run = self:EnsureActiveRun()
    if Addon.Recap then Addon.Recap:OnZone(run) end -- C4
end

-- "<instance> has been reset": a run of that instance ends, the next entry starts a new one
function History:OnInstanceReset(instanceName)
    if type(instanceName) ~= "string" or instanceName == "" then
        return
    end
    local run = self.active
    if run and run.instanceID ~= 0 and run.instanceName == instanceName then
        run.ended = true
        self.active = nil
    end
    local top = ForeverRollDB and ForeverRollDB.runs and ForeverRollDB.runs[1]
    if top and top.instanceID ~= 0 and top.instanceName == instanceName then
        top.ended = true
    end
end

-- Only a kill names the boss, and only for a few minutes or until the next fight starts
local BOSS_MEMORY_SECONDS = 180

function History:OnEncounterEnd(encounterName, success)
    if not success then
        return
    end
    if type(encounterName) == "string" and encounterName ~= "" then
        self.lastBoss = encounterName
        self.lastBossAt = Now()
    end
end

function History:OnCombatStart()
    self.lastBoss = nil
    self.lastBossAt = nil
end

function History:GetCurrentBoss()
    if self.lastBoss and (Now() - (self.lastBossAt or 0)) <= BOSS_MEMORY_SECONDS then
        return self.lastBoss
    end
    return nil
end

function History:FindClassInActiveRun(playerName)
    local key = Addon:NormalizePlayerKey(playerName)
    if key ~= "" then
        local cached = self.rosterCache and self.rosterCache[key]
        if cached then
            return cached
        end
        local run = self.active
        if run and run.roster and run.roster[key] then
            return run.roster[key]
        end
    end
    if Addon:IsLocalPlayer(playerName) then
        return Addon:GetUnitClassFile("player")
    end
    return nil
end

-- Stores the result of an item roll; a later correction of the same roll updates its entry in place
function History:RecordItemRoll(session)
    if not session or not session.itemLink or session.isSimulated then
        return
    end
    local participantsCopy = {}
    for _, p in ipairs(session.participants or {}) do
        tinsert(participantsCopy, {
            name = p.name,
            classFile = p.classFile or self:FindClassInActiveRun(p.name),
            rollType = p.rollType,
            rollValue = p.rollValue,
            isWinner = p.isWinner and true or false,
        })
    end

    local fresh = {
        id = session.id or tostring(Now()) .. "_" .. tostring(session.itemID or 0),
        timestamp = session.settledAt or session.startedAt or Now(),
        boss = session.boss,
        itemLink = session.itemLink,
        itemName = session.itemName or session.itemLink,
        itemID = session.itemID or Addon:GetItemIDFromLink(session.itemLink),
        texture = session.texture,
        quality = session.quality or 1,
        outcome = session.outcome or "WON", -- WON | ALL_PASSED | CANCELLED
        inferred = session.inferred and true or nil, -- guessed after the roll timer, not read from a result line
        winner = session.winner,
        winnerClass = session.winnerClass or (session.winner and self:FindClassInActiveRun(session.winner)) or nil,
        winType = session.winType,
        winRoll = session.winRoll,
        participants = participantsCopy,
    }

    local entry = session.historyEntry
    local entryRun = session.run -- C8: the achievements want the place of the entry (raid or not)
    if entry then
        local pinned, deleted = entry.pinned, entry.deleted -- the player's marks survive a late result
        for key in pairs(entry) do
            entry[key] = nil
        end
        for key, value in pairs(fresh) do
            entry[key] = value
        end
        entry.pinned, entry.deleted = pinned, deleted
    else
        local run = session.run
        if not run or (run.committed and self:FindRunById(run.id) ~= run) then -- none known, or deleted meanwhile
            run = self:EnsureActiveRun()
        end
        if not run then
            return -- open world, not logged
        end
        entryRun = run
        entry = fresh
        session.historyEntry = entry
        tinsert(run.items, 1, entry)
        run.updatedAt = Now()
        self:CommitRun(run)
    end

    self:IndexEntry(session, entry)
    self.version = (self.version or 0) + 1
    -- C8: a check that fails must never disturb the history; the module reports it itself
    if Addon.Achievements then pcall(Addon.Achievements.OnItemEntry, Addon.Achievements, entry, entryRun) end

    if session.winner then
        self.recentWonLinks[session.itemLink] = Now()
    end
    -- C11: the leader / master looter keeps a list of who got what (a failing check never disturbs the history)
    if entry.outcome == "WON" and entry.winner and Addon.MasterLoot then
        pcall(Addon.MasterLoot.OnItemEntry, Addon.MasterLoot, entry)
    end

    if Addon.HistoryUI and Addon.HistoryUI.Refresh then
        Addon.HistoryUI:Refresh()
    end
end

-- returns true when the item was saved (the party counters follow that)
function History:RecordDirectLoot(playerName, itemLink, itemName, quality, texture, count)
    local cfg = Addon:GetConfig()
    if not cfg.trackDirectLoot then
        return false
    end
    if (quality or 1) < (cfg.minDirectLootQuality or 2) then
        return false
    end

    -- Deduplicate against recently won rolled items (within 15s)
    local now = Now()
    local wonAt = self.recentWonLinks[itemLink]
    if wonAt and (now - wonAt) < 15 then
        return false
    end

    local run = self:EnsureActiveRun()
    local cleanPlayer = Addon:StripRealm(playerName or Addon:GetPlayerName())
    local entry = {
        id = Addon:NextId("direct"),
        timestamp = now,
        boss = self:GetCurrentBoss(),
        itemLink = itemLink,
        itemName = itemName or itemLink,
        itemID = Addon:GetItemIDFromLink(itemLink),
        texture = texture,
        quality = quality or 1,
        count = count or 1,
        outcome = "DIRECT_LOOT",
        winner = cleanPlayer,
        winnerClass = self:FindClassInActiveRun(cleanPlayer),
        winType = "DIRECT",
        winRoll = nil,
        participants = {},
    }

    if run then
        tinsert(run.items, 1, entry)
        run.updatedAt = now
        self:CommitRun(run)
        self.version = (self.version or 0) + 1 -- C18: the drop table is stale
    end

    if Addon.HistoryUI and Addon.HistoryUI.Refresh then
        Addon.HistoryUI:Refresh()
    end
    return true
end

-- the stored copy of one roll; spec / late / key belong to the raid roll (C10), old entries simply do not have them
local function CopyRoll(self, r)
    return {
        player = r.player,
        classFile = r.classFile or self:FindClassInActiveRun(r.player),
        value = r.value,
        minVal = r.minVal,
        maxVal = r.maxVal,
        timestamp = r.timestamp,
        full = r.full, tie = r.tie, ignored = r.ignored,
        spec = r.spec, late = r.late, key = r.key, noRes = r.noRes,
    }
end

-- what only a raid roll has: item, length, who won in which spec, how it ended
local function CopyRaidFields(dst, src)
    if src.kind ~= "RAID" then return end
    dst.itemLink, dst.itemName, dst.seconds = src.itemLink, src.itemName, src.seconds
    dst.winnerKey, dst.winSpec, dst.winValue, dst.endReason = src.winnerKey, src.winSpec, src.winValue, src.endReason
    dst.tied = src.tie and not src.winner or nil
    -- C12: whether a reservation limited the round, and for whom (the state and the names; never the list itself)
    local sr = src.sr
    if sr then
        local names, amb = {}, {}
        for i, n in ipairs(sr.names or {}) do if i <= 40 then names[i] = n end end
        for i, n in ipairs(sr.ambiguous or {}) do if i <= 10 then amb[i] = n end end
        dst.sr = { state = sr.state, itemID = sr.itemID, names = names, ambiguous = amb }
    end
end

function History:RecordCustomRollSession(session)
    if not session or session.isSimulated then
        return
    end
    Addon:EnsureDB()

    -- Avoid duplicate insertion if already stored
    for _, existing in ipairs(ForeverRollDB.customRolls) do
        if existing.id == session.id then
            existing.updatedAt = Now()
            existing.rolls = {}
            for _, r in ipairs(session.rolls or {}) do
                tinsert(existing.rolls, CopyRoll(self, r))
            end
            self:InvalidateRivals()
            existing.winner = session.winner
            existing.loser = session.loser
            existing.finished = session.finished
            existing.aborted = session.aborted
            CopyRaidFields(existing, session)
            if Addon.Achievements then pcall(Addon.Achievements.OnCustomRoll, Addon.Achievements, existing) end -- C8
            if Addon.HistoryUI and Addon.HistoryUI.Refresh then
                Addon.HistoryUI:Refresh()
            end
            return
        end
    end

    local copy = {
        id = session.id,
        kind = session.kind or "CUSTOM", -- CUSTOM | DEATHROLL | RAID
        minVal = session.minVal or 1,
        maxVal = session.maxVal or 100,
        startedAt = session.startedAt or Now(),
        updatedAt = Now(),
        winner = session.winner,
        loser = session.loser,
        finished = session.finished and true or false,
        aborted = session.aborted and true or nil,
        duel = session.duel or nil, opponent = session.opponent, bet = session.bet,
        char = Addon:GetPlayerName(),
        rolls = {},
    }
    for _, r in ipairs(session.rolls or {}) do
        tinsert(copy.rolls, CopyRoll(self, r))
    end
    CopyRaidFields(copy, session)

    tinsert(ForeverRollDB.customRolls, 1, copy)
    self:InvalidateRivals()
    self:PruneHistory()
    if Addon.Achievements then pcall(Addon.Achievements.OnCustomRoll, Addon.Achievements, copy) end -- C8

    if Addon.HistoryUI and Addon.HistoryUI.Refresh then
        Addon.HistoryUI:Refresh()
    end
end

-- C9b: the compact entry of a tournament in the /roll tab: who took part, the bracket, the winner. The duels themselves are
-- stored as Deathrolls like every other one (that is what the rivals count); this entry carries no rolls, no stake and
-- nothing the achievements or the statistics read. Once per tournament; a second call replaces the entry.
function History:RecordTournament(t)
    if type(t) ~= "table" or type(t.players) ~= "table" then return end
    Addon:EnsureDB()
    local names, rounds = {}, {}
    for i, p in ipairs(t.players) do names[i] = p.label or p.name end
    for r, ms in ipairs(t.rounds or {}) do
        rounds[r] = {}
        for i, m in ipairs(ms) do rounds[r][i] = { a = m.a, b = m.b, winner = m.winner, how = m.how } end
    end
    local champ = t.ended == "DONE" and t.champion and t.players[t.champion] or nil
    local entry = {
        id = t.id,
        kind = "TOURNAMENT",
        minVal = 1,
        maxVal = t.limit or 100,
        startedAt = t.startedAt or Now(),
        updatedAt = Now(),
        finished = true,
        aborted = t.ended ~= "DONE" or nil,
        winner = champ and champ.name or nil,
        char = t.char or Addon:GetPlayerName(),
        rolls = {},
        tournament = { players = names, rounds = rounds, champion = t.champion, limit = t.limit, ended = t.ended },
    }
    for i, existing in ipairs(ForeverRollDB.customRolls) do
        if existing.id == entry.id then
            ForeverRollDB.customRolls[i] = entry
            self.version = (self.version or 0) + 1 -- 6d: the people view is stale
            if Addon.HistoryUI and Addon.HistoryUI.Refresh then Addon.HistoryUI:Refresh() end
            return
        end
    end
    tinsert(ForeverRollDB.customRolls, 1, entry)
    self.version = (self.version or 0) + 1
    self:PruneHistory()
    if Addon.HistoryUI and Addon.HistoryUI.Refresh then Addon.HistoryUI:Refresh() end
end

-- C11: the award list. One compact entry per decided / given item in the /roll tab (kind AWARD, like the tournament: no
-- rolls, no stake, nothing the statistics or the achievements read). `a` carries the fields; a second call with the same
-- id updates the entry (the state goes OPEN -> PENDING -> GIVEN | FAILED). Returns the stored entry.
local AWARD_FIELDS = { "itemLink", "itemName", "itemID", "winner", "winnerFull", "winnerKey", "rollValue", "spec", "rollType",
    "reserved", "source", "raidId", "state", "reason", "givenAt", "multi" }
function History:RecordAward(a)
    if type(a) ~= "table" or not a.id then return nil end
    Addon:EnsureDB()
    local now = Now()
    local entry
    for _, existing in ipairs(ForeverRollDB.customRolls) do
        if existing.id == a.id and existing.kind == "AWARD" then entry = existing break end
    end
    local fresh = not entry
    if fresh then
        entry = { id = a.id, kind = "AWARD", minVal = 1, maxVal = 100, startedAt = now, finished = true, char = Addon:GetPlayerName(), rolls = {} }
    end
    entry.updatedAt = now
    for _, k in ipairs(AWARD_FIELDS) do
        if a[k] ~= nil or a.clear and a.clear[k] then entry[k] = a[k] end
    end
    if fresh then
        tinsert(ForeverRollDB.customRolls, 1, entry)
        self:PruneHistory()
    end
    self.version = (self.version or 0) + 1 -- 6d: the people view is stale
    if Addon.HistoryUI and Addon.HistoryUI.Refresh then Addon.HistoryUI:Refresh() end
    return entry
end

-- the entry changed (state, reason): the list shows it
function History:AwardChanged(changed)
    if changed then self.version = (self.version or 0) + 1 end -- 6d: only a real change makes the cached views stale
    if Addon.HistoryUI and Addon.HistoryUI.Refresh then Addon.HistoryUI:Refresh() end
end

-- ---------------------------------------------------------------------------------------------------
-- Pins, deletion and retention (F9, F10, E18). This is the player's own data: nothing is removed without a way
-- back. Every removal (also the automatic ones) goes onto an undo stack that lives until logout.
-- ---------------------------------------------------------------------------------------------------
local UNDO_LIMIT = 20
local isOwnerFn -- set below, next to isOwner
History.undoStack = {}

local function PushUndo(self, op)
    op.at = (GetTime and GetTime()) or 0
    tinsert(self.undoStack, op)
    while #self.undoStack > UNDO_LIMIT do
        tremove(self.undoStack, 1)
    end
end

-- entries of a removed run carry the flag too, so a result that arrives later does not touch the item index
local function MarkRuns(runs, flag)
    for _, run in ipairs(runs or {}) do
        for _, item in ipairs(run.items or {}) do item.deleted = flag end
    end
end

local function RefreshUI()
    if Addon.HistoryUI and Addon.HistoryUI.Refresh then
        Addon.HistoryUI:Refresh()
    end
end

function History:CanUndo()
    return #self.undoStack > 0
end

function History:UndoAge()
    local op = self.undoStack[#self.undoStack]
    if not op then return nil end
    return ((GetTime and GetTime()) or 0) - op.at
end

-- A run is safe from automatic removal when it is pinned, holds a pinned entry, or (setting) an epic win of the owner.
-- A run an undo of a prune brought back is held for the rest of the session only: the next login may take it again,
-- a permanent pin would make it immortal.
History.sessionHolds = setmetatable({}, { __mode = "k" })
function History:IsRunProtected(run)
    if run.pinned or self.sessionHolds[run] then return true end
    local keepEpic = Addon:GetConfig().keepEpicWins
    for _, item in ipairs(run.items or {}) do
        if item.pinned then return true end
        if keepEpic and (item.quality or 0) >= 4 and item.outcome == "WON" and isOwnerFn(run.char, item.winner) then
            return true
        end
    end
    return false
end

function History:PruneHistory()
    Addon:EnsureDB()
    local cfg = Addon:GetConfig()
    local runs = ForeverRollDB.runs
    local maxRuns = cfg.maxRuns or 150
    local removed = {}
    -- by count, but never a protected run or the one being recorded: the oldest other one goes
    local i = #runs
    while #runs > maxRuns and i >= 1 do
        if runs[i] == self.active or self:IsRunProtected(runs[i]) then
            i = i - 1
        else
            removed[#removed + 1] = tremove(runs, i)
            i = math.min(i, #runs)
        end
    end
    local byCount = #removed
    -- by age (E18, off by default)
    local days = tonumber(cfg.retainDays) or 0
    if days > 0 and time then
        local limit = Now() - days * 86400
        for j = #runs, 1, -1 do
            local run = runs[j]
            if (run.updatedAt or run.startedAt or 0) < limit and run ~= self.active and not self:IsRunProtected(run) then
                tremove(runs, j)
                removed[#removed + 1] = run
            end
        end
    end
    if #removed > 0 then
        self.itemIndex = nil
        self:InvalidateRivals()
        MarkRuns(removed, true)
        PushUndo(self, { kind = "PRUNE", runs = removed })
        if #removed > byCount then
            Addon:Print(Addon:L("HIST_PRUNED", #removed - byCount))
        end
    end
    -- the /roll entries follow the same rule: every removal goes onto the undo stack (one op for all of them, and
    -- one invalidation - the rivals used to be rebuilt once per removed entry)
    local maxCustom = cfg.maxCustomRolls or 500
    local removedCustom = {}
    while #ForeverRollDB.customRolls > maxCustom do
        local entry = tremove(ForeverRollDB.customRolls)
        removedCustom[#removedCustom + 1] = { entry = entry, index = #ForeverRollDB.customRolls + 1 }
    end
    if #removedCustom > 0 then
        self:InvalidateRivals()
        self.version = (self.version or 0) + 1
        PushUndo(self, { kind = "CUSTOM_PRUNE", entries = removedCustom })
    end
end

function History:ClearHistory()
    Addon:EnsureDB()
    if #ForeverRollDB.runs > 0 or #ForeverRollDB.customRolls > 0 then
        MarkRuns(ForeverRollDB.runs, true)
        PushUndo(self, { kind = "CLEAR", runs = ForeverRollDB.runs, customRolls = ForeverRollDB.customRolls })
    end
    ForeverRollDB.runs = {}
    ForeverRollDB.customRolls = {}
    self:InvalidateRivals()
    self.itemIndex = nil
    self.active = nil
    self.recentWonLinks = {}
    RefreshUI()
end

-- pins: a pinned run or entry is exempt from every automatic removal. Unpinning also lets go of the hold an undo put
-- on the run, so the player decides when a run may go again.
function History:SetRunPinned(run, pinned)
    if not run then return end
    run.pinned = pinned and true or nil
    if not run.pinned then self.sessionHolds[run] = nil end
    RefreshUI()
end

function History:SetEntryPinned(entry, pinned)
    if not entry then return end
    entry.pinned = pinned and true or nil
    RefreshUI()
end

function History:DeleteEntry(run, entry)
    if not run or not entry then return false end
    for i, item in ipairs(run.items or {}) do
        if item == entry then
            tremove(run.items, i)
            -- a result that arrives later still updates this entry (session.historyEntry) but it stays removed
            entry.deleted = true
            PushUndo(self, { kind = "ENTRY", runId = run.id, entry = entry, index = i })
            self.itemIndex = nil
            self:InvalidateRivals()
            RefreshUI()
            return true
        end
    end
    return false
end

function History:DeleteRun(run)
    if not run then return false end
    for i, r in ipairs(ForeverRollDB.runs) do
        if r == run then
            tremove(ForeverRollDB.runs, i)
            if self.active == run then
                self.active = nil -- later entries open a new run instead of vanishing into this one
            end
            MarkRuns({ run }, true)
            PushUndo(self, { kind = "RUN", run = run, index = i })
            self.itemIndex = nil
            self:InvalidateRivals()
            RefreshUI()
            return true
        end
    end
    return false
end

-- C9b: a tournament entry of the /roll tab can be deleted; undo brings it back where it was
function History:DeleteTournament(entry)
    if not entry or entry.kind ~= "TOURNAMENT" then return false end
    for i, cr in ipairs(ForeverRollDB.customRolls) do
        if cr == entry then
            tremove(ForeverRollDB.customRolls, i)
            PushUndo(self, { kind = "TOURNAMENT", entry = entry, index = i })
            self.version = (self.version or 0) + 1
            RefreshUI()
            return true
        end
    end
    return false
end

-- C11: an entry of the award list can be deleted; undo brings it back where it was. An award that is being given right now
-- (PENDING) stays: its result is still on its way.
function History:DeleteAward(entry)
    if not entry or entry.kind ~= "AWARD" or entry.state == "PENDING" then return false end
    for i, cr in ipairs(ForeverRollDB.customRolls) do
        if cr == entry then
            tremove(ForeverRollDB.customRolls, i)
            PushUndo(self, { kind = "AWARD", entry = entry, index = i })
            self.version = (self.version or 0) + 1
            RefreshUI()
            return true
        end
    end
    return false
end

-- brings back the last removal. Returns the kind that was restored, or nil.
function History:Undo()
    Addon:EnsureDB()
    local op = tremove(self.undoStack)
    if not op then return nil end
    local runs = ForeverRollDB.runs
    if op.kind == "ENTRY" then
        local run = self:FindRunById(op.runId)
        if not run then
            -- the run itself is gone: the entry would be lost again, so the undo is refused and kept
            tinsert(self.undoStack, op)
            return nil
        end
        op.entry.deleted = nil
        tinsert(run.items, math.min(op.index, #run.items + 1), op.entry)
    elseif op.kind == "RUN" then
        MarkRuns({ op.run }, nil)
        tinsert(runs, math.min(op.index, #runs + 1), op.run)
    elseif op.kind == "PRUNE" then
        MarkRuns(op.runs, nil)
        for _, run in ipairs(op.runs) do
            self.sessionHolds[run] = true -- otherwise the next cleanup of this session would take it away again
            tinsert(runs, run)
        end
        table.sort(runs, function(a, b) return (a.startedAt or 0) > (b.startedAt or 0) end)
    elseif op.kind == "CUSTOM_PRUNE" then
        -- the /roll entries of a cleanup come back where they were (the oldest ones last, in their old order)
        for _, e in ipairs(op.entries) do
            tinsert(ForeverRollDB.customRolls, math.min(e.index, #ForeverRollDB.customRolls + 1), e.entry)
        end
        self.version = (self.version or 0) + 1
    elseif op.kind == "TOURNAMENT" or op.kind == "AWARD" then
        tinsert(ForeverRollDB.customRolls, math.min(op.index, #ForeverRollDB.customRolls + 1), op.entry)
    elseif op.kind == "DEBT" then
        -- C6: a deleted debt comes back where it was
        table.insert(ForeverRollDB.ledger, math.min(op.index, #ForeverRollDB.ledger + 1), op.entry)
    elseif op.kind == "DEBT_STATE" then
        op.entry.settledAt = op.before
    elseif op.kind == "WISH" then
        Addon.Wishlist:Restore(op.charKey, op.entry) -- C14
    elseif op.kind == "WISH_IMPORT" then
        Addon.Wishlist:UndoImport(op.charKey, op.entries) -- an import takes back all of its items at once
    elseif op.kind == "NOTE" then
        Addon.Notes:Restore(op.key, op.entry) -- C19
    elseif op.kind == "SR" then
        Addon.SoftRes:Restore(op.old) -- C12: the list as it was before the import / deletion
    elseif op.kind == "CLEAR" then
        -- what was recorded since stays on top, the old runs follow
        MarkRuns(op.runs, nil)
        for _, run in ipairs(op.runs) do tinsert(runs, run) end
        for _, cr in ipairs(op.customRolls or {}) do tinsert(ForeverRollDB.customRolls, cr) end
    end
    self.itemIndex = nil
    self:InvalidateRivals()
    RefreshUI()
    return op.kind
end

-- C6: the ledger shares the undo stack of the history
function History:PushOp(op)
    PushUndo(self, op)
end

-- every run knows the character that recorded it, so the numbers are right account-wide
local function isOwner(ownerChar, name)
    if not name or name == "" then return false end
    if not ownerChar then return Addon:IsLocalPlayer(name) end
    return Addon:NormalizePlayerKey(name) == Addon:NormalizePlayerKey(ownerChar)
end

isOwnerFn = isOwner
History.IsOwner = isOwner -- C18: the drop table asks the same question

local LUCK_MIN_ROLLS = 20
local TIER = { NEED = 3, GREED = 2, DE = 1 }

-- C1: what an item was worth to the owner in chances. nil when the owner did not roll for it.
-- Everybody who chose the highest tier has the same chance, a lower choice has none.
local function ItemChance(item, ownerChar)
    local mine
    local top, atTop = 0, 0
    for _, p in ipairs(item.participants or {}) do
        local t = TIER[p.rollType]
        if t then
            if t > top then top, atTop = t, 1 elseif t == top then atTop = atTop + 1 end
            if isOwner(ownerChar, p.name) then mine = t end
        end
    end
    if not mine then return nil end
    return (mine == top) and (1 / atTop) or 0
end

function History:GetStats()
    Addon:EnsureDB()
    local totalRuns = #ForeverRollDB.runs
    local totalItems = 0
    local myWins = 0
    local rollSum = 0
    local rollCount = 0
    local crit100 = 0
    local fail1 = 0
    local drWins = 0
    local drLosses = 0
    local luckRolls, luckExpected, luckWins = 0, 0, 0

    for _, run in ipairs(ForeverRollDB.runs) do
        for _, item in ipairs(run.items or {}) do
            totalItems = totalItems + 1
            if not item.inferred and (item.outcome == "WON" or item.outcome == "ALL_PASSED") then
                local chance = ItemChance(item, run.char)
                if chance then
                    luckRolls = luckRolls + 1
                    luckExpected = luckExpected + chance
                    if item.outcome == "WON" and isOwner(run.char, item.winner) then
                        luckWins = luckWins + 1
                    end
                end
            end
            if item.outcome == "WON" and isOwner(run.char, item.winner) then
                myWins = myWins + 1
            end
            for _, p in ipairs(item.participants or {}) do
                if isOwner(run.char, p.name) and p.rollValue then
                    rollSum = rollSum + p.rollValue
                    rollCount = rollCount + 1
                    if p.rollValue == 100 then crit100 = crit100 + 1 end
                    if p.rollValue == 1 then fail1 = fail1 + 1 end
                end
            end
        end
    end

    -- the opening roll of a Deathroll is stored in its /roll group and in the chain: count each roll once
    local seenRolls = {}
    for _, cr in ipairs(ForeverRollDB.customRolls) do
        if cr.kind == "DEATHROLL" and cr.finished then
            if isOwner(cr.char, cr.winner) then drWins = drWins + 1 end
            if isOwner(cr.char, cr.loser) then drLosses = drLosses + 1 end
        end
        -- a raid roll (C10) is a decision about one item, not a sample of free /roll: it stays out of the numbers
        for _, r in ipairs(cr.kind ~= "RAID" and cr.rolls or {}) do
            local rollKey = tostring(r.player) .. "|" .. tostring(r.timestamp) .. "|" .. tostring(r.value) .. "|" .. tostring(r.minVal) .. "-" .. tostring(r.maxVal)
            local isNew = not seenRolls[rollKey]
            seenRolls[rollKey] = true
            if isNew and isOwner(cr.char, r.player) and r.value then
                if r.minVal == 1 and r.maxVal == 100 then
                    rollSum = rollSum + r.value
                    rollCount = rollCount + 1
                end
                if r.value == r.maxVal and r.maxVal >= 100 then crit100 = crit100 + 1 end
                if r.value == 1 then fail1 = fail1 + 1 end
            end
        end
    end

    return {
        totalRuns = totalRuns,
        totalItems = totalItems,
        myWins = myWins,
        avgRoll = rollCount > 0 and (rollSum / rollCount) or 0,
        crit100 = crit100,
        fail1 = fail1,
        drWins = drWins,
        drLosses = drLosses,
        luckRolls = luckRolls,
        luckWins = luckWins,
        luckExpected = luckExpected,
        -- +45 means 45 % more wins than the chances predicted; nil while there is too little data
        luckPercent = (luckRolls >= LUCK_MIN_ROLLS and luckExpected > 0) and ((luckWins - luckExpected) / luckExpected * 100) or nil,
    }
end

-- ---------------------------------------------------------------------------------------------------
-- C2: per item "seen / rolled / got". Built once from the runs, then kept up to date entry by entry.
-- ---------------------------------------------------------------------------------------------------
local function EntryContribution(entry, ownerChar)
    local rolled = 0
    for _, p in ipairs(entry.participants or {}) do
        if TIER[p.rollType] and isOwner(ownerChar, p.name) then rolled = 1 break end
    end
    local won = (entry.outcome == "WON" and isOwner(ownerChar, entry.winner)) and 1 or 0
    return { 1, rolled, won }
end

local function ItemIDOf(entry)
    return entry.itemID or Addon:GetItemIDFromLink(entry.itemLink)
end

function History:BuildItemIndex()
    Addon:EnsureDB()
    local idx = {}
    for _, run in ipairs(ForeverRollDB.runs) do
        for _, item in ipairs(run.items or {}) do
            if item.outcome == "WON" or item.outcome == "ALL_PASSED" then
                local id = ItemIDOf(item)
                if id then
                    local c = EntryContribution(item, run.char)
                    local e = idx[id]
                    if not e then e = { seen = 0, rolled = 0, won = 0 } idx[id] = e end
                    e.seen, e.rolled, e.won = e.seen + c[1], e.rolled + c[2], e.won + c[3]
                end
            end
        end
    end
    self.itemIndex = idx
    return idx
end

function History:InvalidateItemIndex()
    self.itemIndex = nil
end

-- what an item has been so far; the index is built on first use, never per frame
function History:GetItemStat(itemID)
    if not itemID then return nil end
    local idx = self.itemIndex or self:BuildItemIndex()
    return idx[itemID]
end

-- a session's entry was saved or changed: apply the difference to what it contributed before
function History:IndexEntry(session, entry)
    if not session or entry.deleted or not (entry.outcome == "WON" or entry.outcome == "ALL_PASSED") then return end
    local id = ItemIDOf(entry)
    if not id then return end
    local idx = self.itemIndex
    local c = EntryContribution(entry, nil)
    if not idx then
        session.idxCounted = c -- the entry is saved: the next build of the index includes it
        return
    end
    local prev = session.idxCounted or { 0, 0, 0 }
    local e = idx[id]
    if not e then e = { seen = 0, rolled = 0, won = 0 } idx[id] = e end
    e.seen, e.rolled, e.won = e.seen + c[1] - prev[1], e.rolled + c[2] - prev[2], e.won + c[3] - prev[3]
    session.idxCounted = c
end

-- today (since local midnight): wins, rolls the player took part in (Need/Greed/Disenchant)
function History:GetTodayStats()
    local out = { wins = 0, rolls = 0 }
    if not date or not time then return out end
    local t = date("*t")
    local midnight = time({ year = t.year, month = t.month, day = t.day, hour = 0 })
    for _, run in ipairs((ForeverRollDB and ForeverRollDB.runs) or {}) do
        if (run.updatedAt or run.startedAt or 0) < midnight then break end
        for _, item in ipairs(run.items or {}) do
            if (item.timestamp or 0) >= midnight and (item.outcome == "WON" or item.outcome == "ALL_PASSED") then
                local c = EntryContribution(item, run.char)
                out.rolls = out.rolls + c[2]
                out.wins = out.wins + c[3]
            end
        end
    end
    return out
end

-- D5: the characters that recorded something (menu of the statistics filter)
function History:ListChars()
    local seen, list = {}, {}
    local function add(name)
        if type(name) ~= "string" or name == "" then return end
        local key = Addon:NormalizePlayerKey(name)
        if not seen[key] then seen[key] = true list[#list + 1] = name end
    end
    for _, run in ipairs((ForeverRollDB and ForeverRollDB.runs) or {}) do add(run.char) end
    for _, cr in ipairs((ForeverRollDB and ForeverRollDB.customRolls) or {}) do add(cr.char) end
    table.sort(list)
    return list
end

local function Bucket(v, lo, hi)
    -- ten equal parts of the range, the top value belongs to the last one
    local i = math.floor((v - lo) / (hi - lo + 1) * 10) + 1
    if i < 1 then i = 1 elseif i > 10 then i = 10 end
    return i
end

-- D5: statistics for a character (nil = all) and a period (days, 0/nil = everything), loot and /roll apart.
-- GetStats() stays as it was; this only adds.
function History:GetStatsEx(opts)
    opts = opts or {}
    Addon:EnsureDB()
    local charKey = opts.char and Addon:NormalizePlayerKey(opts.char) or nil
    local since = (tonumber(opts.days) or 0) > 0 and (Now() - opts.days * 86400) or nil
    local function charOk(char)
        return not charKey or (char and Addon:NormalizePlayerKey(char) == charKey)
    end
    local loot = { items = 0, rolls = 0, wins = 0, rollSum = 0, rollCount = 0, crit100 = 0, fail1 = 0, buckets = {}, bestStreak = 0,
        luckRolls = 0, luckWins = 0, luckExpected = 0 }
    for i = 1, 10 do loot.buckets[i] = 0 end
    local mine = {}
    for _, run in ipairs(ForeverRollDB.runs) do
        if charOk(run.char) then
            for _, item in ipairs(run.items or {}) do
                if not since or (item.timestamp or 0) >= since then
                    if item.outcome == "WON" or item.outcome == "ALL_PASSED" then
                        loot.items = loot.items + 1
                        local rolled = false
                        for _, p in ipairs(item.participants or {}) do
                            if TIER[p.rollType] and isOwner(run.char, p.name) then rolled = true end
                            if isOwner(run.char, p.name) and p.rollValue then
                                loot.rollSum = loot.rollSum + p.rollValue
                                loot.rollCount = loot.rollCount + 1
                                loot.buckets[Bucket(p.rollValue, 1, 100)] = loot.buckets[Bucket(p.rollValue, 1, 100)] + 1
                                if p.rollValue == 100 then loot.crit100 = loot.crit100 + 1 end
                                if p.rollValue == 1 then loot.fail1 = loot.fail1 + 1 end
                            end
                        end
                        local won = item.outcome == "WON" and isOwner(run.char, item.winner)
                        if rolled then
                            loot.rolls = loot.rolls + 1
                            mine[#mine + 1] = { t = item.timestamp or 0, won = won }
                        end
                        if won then loot.wins = loot.wins + 1 end
                        if not item.inferred then
                            local chance = ItemChance(item, run.char)
                            if chance then
                                loot.luckRolls = loot.luckRolls + 1
                                loot.luckExpected = loot.luckExpected + chance
                                if won then loot.luckWins = loot.luckWins + 1 end
                            end
                        end
                    end
                end
            end
        end
    end
    table.sort(mine, function(x, y) return x.t < y.t end)
    local streak = 0
    for _, e in ipairs(mine) do
        streak = e.won and (streak + 1) or 0
        if streak > loot.bestStreak then loot.bestStreak = streak end
    end
    loot.avg = loot.rollCount > 0 and (loot.rollSum / loot.rollCount) or 0
    loot.luckPercent = (loot.luckRolls >= LUCK_MIN_ROLLS and loot.luckExpected > 0)
        and ((loot.luckWins - loot.luckExpected) / loot.luckExpected * 100) or nil

    local custom = { rolls = 0, rollSum = 0, rollCount = 0, crit100 = 0, fail1 = 0, drWins = 0, drLosses = 0, buckets = {} }
    for i = 1, 10 do custom.buckets[i] = 0 end
    local seenRolls = {}
    for _, cr in ipairs(ForeverRollDB.customRolls) do
        if charOk(cr.char) and (not since or (cr.startedAt or 0) >= since) then
            if cr.kind == "DEATHROLL" and cr.finished then
                if isOwner(cr.char, cr.winner) then custom.drWins = custom.drWins + 1 end
                if isOwner(cr.char, cr.loser) then custom.drLosses = custom.drLosses + 1 end
            end
            for _, r in ipairs(cr.kind ~= "RAID" and cr.rolls or {}) do
                local key = tostring(r.player) .. "|" .. tostring(r.timestamp) .. "|" .. tostring(r.value) .. "|" .. tostring(r.minVal) .. "-" .. tostring(r.maxVal)
                if not seenRolls[key] then
                    seenRolls[key] = true
                    if isOwner(cr.char, r.player) and r.value then
                        custom.rolls = custom.rolls + 1
                        if r.value == 1 then custom.fail1 = custom.fail1 + 1 end
                        if r.value == r.maxVal and r.maxVal >= 100 then custom.crit100 = custom.crit100 + 1 end
                        if r.minVal == 1 and r.maxVal == 100 then
                            custom.rollSum = custom.rollSum + r.value
                            custom.rollCount = custom.rollCount + 1
                            local b = Bucket(r.value, 1, 100)
                            custom.buckets[b] = custom.buckets[b] + 1
                        end
                    end
                end
            end
        end
    end
    custom.avg = custom.rollCount > 0 and (custom.rollSum / custom.rollCount) or 0
    return { loot = loot, custom = custom }
end

-- The search box folds every item it looks at: name, winner and boss were lowered again on every keystroke, up to
-- 500 runs deep. The folded line is kept per item until the history changes (History.version).
local foldCache, foldVersion = {}, nil
function History:FoldedItem(item)
    if foldVersion ~= self.version then
        foldCache, foldVersion = {}, self.version
    end
    local hay = foldCache[item]
    if not hay then
        hay = strlower((item.itemName or "") .. " " .. (item.winner or "") .. " " .. (item.boss or ""))
        foldCache[item] = hay
    end
    return hay
end

function History:ItemMatchesFilter(item, searchLower, qualityFilter, typeFilter)
    if qualityFilter and qualityFilter >= 0 and (item.quality or 1) ~= qualityFilter then
        return false
    end
    if typeFilter and typeFilter ~= "ALL" then
        if typeFilter == "DIRECT" and item.outcome ~= "DIRECT_LOOT" then
            return false
        elseif typeFilter == "NEED" and item.winType ~= "NEED" then
            return false
        elseif typeFilter == "GREED" and item.winType ~= "GREED" then
            return false
        elseif typeFilter == "DE" and item.winType ~= "DE" then
            return false
        elseif typeFilter == "PASSED" and item.outcome ~= "ALL_PASSED" then
            return false
        end
    end
    if searchLower and searchLower ~= "" then
        local hay = self:FoldedItem(item)
        if not strfind(hay, searchLower, 1, true) then
            return false
        end
    end
    return true
end

-- ---------------------------------------------------------------------------------------------------
-- C7: rivals. The record against every opponent of the own Deathrolls, built from the stored sessions once and kept
-- until the sessions change (record, prune, clear, undo). Opponents are told apart by their full name: both names
-- on Forever, name and realm on Era. Every character of the player is counted on its own (run.char / cr.char).
-- ---------------------------------------------------------------------------------------------------
function History:InvalidateRivals()
    self.rivalCache = nil
    self.version = (self.version or 0) + 1 -- C19: statistics per player are built again when asked for
end

-- the identity of a player in a stored roll: the full name as the chat gave it when that carried a realm
local function RivalKey(name, full)
    local k = Addon:NormalizePlayerKey(name)
    if full and not Addon.GetSurnameSeparator() and full:find("-", 1, true) then
        k = strlower(full)
    end
    return k
end
History.RivalKey = RivalKey

local function FullOf(cr, name)
    for _, r in ipairs(cr.rolls or {}) do
        if r.player == name and r.full then return r.full end
    end
    return nil
end

-- M8: a Deathroll season is a calendar month, "2026-12"; nil/"ALL" = all time
function History.MonthKey(ts)
    if not date or type(ts) ~= "number" or ts <= 0 then return nil end
    return date("%Y-%m", ts)
end

function History.SeasonKey(which)
    local now = History.MonthKey(Now())
    if which == "MONTH" then return now end
    if which == "LAST" and now then
        local y, m = now:match("^(%d+)%-(%d+)$")
        y, m = tonumber(y), tonumber(m) - 1
        if m < 1 then y, m = y - 1, 12 end
        return string.format("%04d-%02d", y, m)
    end
    return nil
end

function History:GetRivals(ownerChar, season)
    Addon:EnsureDB()
    if season == "ALL" then season = nil end
    local list = ForeverRollDB.customRolls
    local sig = #list .. ":" .. tostring(list[1] and list[1].id) .. ":" .. tostring(list[#list] and list[#list].id)
    if not self.rivalCache or self.rivalSig ~= sig then
        self.rivalCache, self.rivalSig = {}, sig
    end
    local ownerKey = Addon:NormalizePlayerKey(ownerChar or Addon:GetPlayerName())
    local cacheKey = ownerKey .. "|" .. (season or "ALL")
    local cached = self.rivalCache[cacheKey]
    if cached then return cached end
    local games = {}
    for _, cr in ipairs(list) do
        if cr.kind == "DEATHROLL" and cr.finished and not cr.aborted and cr.winner and cr.loser then
            local owner = cr.char and Addon:NormalizePlayerKey(cr.char) or ownerKey -- old sessions: the names decide
            if owner == ownerKey and (not season or History.MonthKey(cr.startedAt) == season) then
                local won = Addon:NormalizePlayerKey(cr.winner) == ownerKey
                local lost = Addon:NormalizePlayerKey(cr.loser) == ownerKey
                if won ~= lost then
                    local other = won and cr.loser or cr.winner
                    games[#games + 1] = { key = RivalKey(other, FullOf(cr, other)), name = other, won = won, at = cr.startedAt or 0 }
                end
            end
        end
    end
    table.sort(games, function(a, b) return a.at < b.at end)
    local byKey, order = {}, {}
    for _, g in ipairs(games) do
        local r = byKey[g.key]
        if not r then
            r = { name = g.name, wins = 0, losses = 0, streak = 0 }
            byKey[g.key] = r
            order[#order + 1] = r
        end
        if g.won then
            r.wins = r.wins + 1
            r.streak = r.streak > 0 and (r.streak + 1) or 1
        else
            r.losses = r.losses + 1
            r.streak = r.streak < 0 and (r.streak - 1) or -1
        end
    end
    table.sort(order, function(a, b)
        if a.wins + a.losses ~= b.wins + b.losses then return a.wins + a.losses > b.wins + b.losses end
        return a.name < b.name
    end)
    cached = { byKey = byKey, list = order }
    self.rivalCache[cacheKey] = cached
    return cached
end

function History:GetRivalRecord(name, full, ownerChar, season)
    return self:GetRivals(ownerChar, season).byKey[RivalKey(name, full)]
end

-- M2: every own character side by side (days: 0/nil = everything); newest activity first
function History:GetAltOverview(days)
    Addon:EnsureDB()
    local since = (tonumber(days) or 0) > 0 and (Now() - days * 86400) or nil
    local out = {}
    for _, char in ipairs(self:ListChars()) do
        local key = Addon:NormalizePlayerKey(char)
        local runs, last = 0, 0
        for _, run in ipairs(ForeverRollDB.runs) do
            if type(run.char) == "string" and Addon:NormalizePlayerKey(run.char) == key then
                local at = tonumber(run.updatedAt) or tonumber(run.startedAt) or 0
                if not since or at >= since then
                    runs = runs + 1
                    if at > last then last = at end
                end
            end
        end
        for _, cr in ipairs(ForeverRollDB.customRolls) do
            if type(cr.char) == "string" and Addon:NormalizePlayerKey(cr.char) == key then
                local at = tonumber(cr.startedAt) or 0
                if (not since or at >= since) and at > last then last = at end
            end
        end
        local s = self:GetStatsEx({ char = char, days = days })
        out[#out + 1] = { name = char, runs = runs, last = last, rolls = s.loot.rolls, wins = s.loot.wins,
            luck = s.loot.luckPercent, drWins = s.custom.drWins, drLosses = s.custom.drLosses }
    end
    table.sort(out, function(a, b)
        if a.last ~= b.last then return a.last > b.last end
        return a.name < b.name
    end)
    return out
end

Addon.Rivals = {}

-- the line on a Deathroll card: "Against Torben: 7-4, 3 wins in a row"; nil without games or when switched off
function Addon.Rivals:CardLine(session)
    if not Addon:GetConfig().showRivalLine then return nil end
    local opp, full
    if session.duel or session.localIn then
        opp = session.opponent
    else
        local playing = false
        for _, r in ipairs(session.rolls or {}) do
            if Addon:IsLocalPlayer(r.player) then playing = true elseif not opp then opp, full = r.player, r.full end
        end
        if not playing then return nil end -- other people's game
    end
    if not opp then return nil end
    for _, r in ipairs(session.rolls or {}) do
        if r.player == opp and r.full then full = r.full end
    end
    local rec = Addon.History:GetRivalRecord(opp, full, Addon:GetPlayerName())
    if not rec then return nil end
    local text = Addon:L("RIVAL_RECORD", Addon:DisplayName(rec.name), rec.wins, rec.losses)
    if rec.streak >= 2 then
        text = text .. ", " .. Addon:L("RIVAL_STREAK_WIN", rec.streak)
    elseif rec.streak <= -2 then
        text = text .. ", " .. Addon:L("RIVAL_STREAK_LOSS", -rec.streak)
    end
    -- M8: the record of this month next to the all-time one (only when they differ)
    local month = Addon.History.SeasonKey("MONTH")
    local mrec = month and Addon.History:GetRivalRecord(opp, full, Addon:GetPlayerName(), month)
    if mrec and mrec.wins + mrec.losses < rec.wins + rec.losses then
        text = text .. " (" .. Addon:L("RIVAL_SEASON_SHORT", mrec.wins, mrec.losses) .. ")"
    end
    return text
end
