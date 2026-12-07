local _, Addon = ...

local tinsert, tremove, sort = table.insert, table.remove, table.sort
local pairs, ipairs, tostring, tonumber = pairs, ipairs, tostring, tonumber
local strlower, strfind = string.lower, string.find
local time = time

local History = {
    activeRunId = nil,
    recentWonLinks = {},
}
Addon.History = History

local function Now()
    return time and time() or 0
end

local function MakeRunId(instanceName, instanceID, startedAt)
    return tostring(instanceID or 0) .. "_" .. tostring(startedAt or Now()) .. "_" .. tostring(instanceName or "World")
end

function History:UpdateRunRoster(run)
    if not run then
        return
    end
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
                local name = UnitName(unit)
                local _, classFile = UnitClass(unit)
                if name then
                    roster[Addon:NormalizePlayerKey(name)] = classFile or "WARRIOR"
                end
            end
        end
    end
    local pName = Addon:GetPlayerName()
    local _, pClass = UnitClass and UnitClass("player")
    local pKey = Addon:NormalizePlayerKey(pName)
    if pKey ~= "" and not roster[pKey] then
        roster[pKey] = pClass or "WARRIOR"
    end
    run.roster = roster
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

function History:EnsureActiveRun()
    Addon:EnsureDB()
    local inInstance, instanceType = false, "none"
    if IsInInstance then
        inInstance, instanceType = IsInInstance()
    end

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

    local now = Now()
    local existing = self:FindRunById(self.activeRunId)
    if existing and existing.instanceID == instanceID and existing.instanceName == instanceName then
        -- Reuse if updated within last 90 minutes
        if (now - (existing.updatedAt or existing.startedAt or 0)) < 5400 then
            existing.updatedAt = now
            self:UpdateRunRoster(existing)
            return existing
        end
    end

    -- Check top run to avoid duplicating on /reload
    local top = ForeverRollDB.runs[1]
    if top and top.instanceID == instanceID and top.instanceName == instanceName and (now - (top.updatedAt or 0)) < 3600 then
        self.activeRunId = top.id
        top.updatedAt = now
        self:UpdateRunRoster(top)
        return top
    end

    local newRun = {
        id = MakeRunId(instanceName, instanceID, now),
        instanceName = instanceName,
        instanceType = instanceType or "none",
        difficultyName = difficultyName,
        instanceID = instanceID,
        startedAt = now,
        updatedAt = now,
        lastBoss = nil,
        roster = {},
        items = {},
    }
    self:UpdateRunRoster(newRun)
    tinsert(ForeverRollDB.runs, 1, newRun)
    self.activeRunId = newRun.id
    self:PruneHistory()
    return newRun
end

function History:OnZoneOrInstanceChanged()
    self:EnsureActiveRun()
end

function History:OnEncounterEnd(encounterName, success)
    local run = self:EnsureActiveRun()
    if run and encounterName and encounterName ~= "" then
        run.lastBoss = encounterName
        run.updatedAt = Now()
    end
end

function History:FindClassInActiveRun(playerName)
    local key = Addon:NormalizePlayerKey(playerName)
    local run = self:FindRunById(self.activeRunId)
    if run and run.roster and key ~= "" and run.roster[key] then
        return run.roster[key]
    end
    if Addon:IsLocalPlayer(playerName) and UnitClass then
        local _, cf = UnitClass("player")
        return cf
    end
    return nil
end

function History:RecordItemRoll(session)
    if not session or not session.itemLink then
        return
    end
    local run = self:EnsureActiveRun()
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

    local entry = {
        id = session.id or tostring(Now()) .. "_" .. tostring(session.itemID or 0),
        timestamp = session.settledAt or session.startedAt or Now(),
        boss = session.boss or run.lastBoss,
        itemLink = session.itemLink,
        itemName = session.itemName or session.itemLink,
        itemID = session.itemID or Addon:GetItemIDFromLink(session.itemLink),
        texture = session.texture,
        quality = session.quality or 1,
        outcome = session.outcome or "WON", -- WON | ALL_PASSED | CANCELLED
        winner = session.winner,
        winnerClass = session.winnerClass or (session.winner and self:FindClassInActiveRun(session.winner)) or nil,
        winType = session.winType,
        winRoll = session.winRoll,
        participants = participantsCopy,
    }

    tinsert(run.items, 1, entry)
    run.updatedAt = Now()

    if session.winner then
        self.recentWonLinks[session.itemLink] = Now()
    end

    if Addon.HistoryUI and Addon.HistoryUI.Refresh then
        Addon.HistoryUI:Refresh()
    end
end

function History:RecordDirectLoot(playerName, itemLink, itemName, quality, texture, count)
    local cfg = Addon:GetConfig()
    if not cfg.trackDirectLoot then
        return
    end
    if (quality or 1) < (cfg.minDirectLootQuality or 2) then
        return
    end

    -- Deduplicate against recently won rolled items (within 15s)
    local now = Now()
    local wonAt = self.recentWonLinks[itemLink]
    if wonAt and (now - wonAt) < 15 then
        return
    end

    local run = self:EnsureActiveRun()
    local cleanPlayer = Addon:StripRealm(playerName or Addon:GetPlayerName())
    local entry = {
        id = "direct_" .. tostring(now) .. "_" .. tostring(Addon:GetItemIDFromLink(itemLink) or 0),
        timestamp = now,
        boss = run.lastBoss,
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

    tinsert(run.items, 1, entry)
    run.updatedAt = now

    if Addon.HistoryUI and Addon.HistoryUI.Refresh then
        Addon.HistoryUI:Refresh()
    end
end

function History:RecordCustomRollSession(session)
    if not session then
        return
    end
    Addon:EnsureDB()

    -- Avoid duplicate insertion if already stored
    for _, existing in ipairs(ForeverRollDB.customRolls) do
        if existing.id == session.id then
            existing.updatedAt = Now()
            existing.rolls = {}
            for _, r in ipairs(session.rolls or {}) do
                tinsert(existing.rolls, {
                    player = r.player,
                    classFile = r.classFile or self:FindClassInActiveRun(r.player),
                    value = r.value,
                    minVal = r.minVal,
                    maxVal = r.maxVal,
                    timestamp = r.timestamp,
                })
            end
            existing.winner = session.winner
            existing.loser = session.loser
            existing.finished = session.finished
            if Addon.HistoryUI and Addon.HistoryUI.Refresh then
                Addon.HistoryUI:Refresh()
            end
            return
        end
    end

    local copy = {
        id = session.id,
        kind = session.kind or "CUSTOM", -- CUSTOM | DEATHROLL
        minVal = session.minVal or 1,
        maxVal = session.maxVal or 100,
        startedAt = session.startedAt or Now(),
        updatedAt = Now(),
        winner = session.winner,
        loser = session.loser,
        finished = session.finished and true or false,
        rolls = {},
    }
    for _, r in ipairs(session.rolls or {}) do
        tinsert(copy.rolls, {
            player = r.player,
            classFile = r.classFile or self:FindClassInActiveRun(r.player),
            value = r.value,
            minVal = r.minVal,
            maxVal = r.maxVal,
            timestamp = r.timestamp,
        })
    end

    tinsert(ForeverRollDB.customRolls, 1, copy)
    self:PruneHistory()

    if Addon.HistoryUI and Addon.HistoryUI.Refresh then
        Addon.HistoryUI:Refresh()
    end
end

function History:PruneHistory()
    Addon:EnsureDB()
    local cfg = Addon:GetConfig()
    local maxRuns = cfg.maxRuns or 150
    while #ForeverRollDB.runs > maxRuns do
        tremove(ForeverRollDB.runs)
    end
    local maxCustom = cfg.maxCustomRolls or 500
    while #ForeverRollDB.customRolls > maxCustom do
        tremove(ForeverRollDB.customRolls)
    end
end

function History:ClearHistory()
    Addon:EnsureDB()
    ForeverRollDB.runs = {}
    ForeverRollDB.customRolls = {}
    self.activeRunId = nil
    self.recentWonLinks = {}
    if Addon.HistoryUI and Addon.HistoryUI.Refresh then
        Addon.HistoryUI:Refresh()
    end
end

function History:GetStats()
    Addon:EnsureDB()
    local me = Addon:GetPlayerName()
    local totalRuns = #ForeverRollDB.runs
    local totalItems = 0
    local myWins = 0
    local rollSum = 0
    local rollCount = 0
    local crit100 = 0
    local fail1 = 0
    local drWins = 0
    local drLosses = 0

    for _, run in ipairs(ForeverRollDB.runs) do
        for _, item in ipairs(run.items or {}) do
            totalItems = totalItems + 1
            if item.outcome == "WON" and Addon:IsLocalPlayer(item.winner) then
                myWins = myWins + 1
            end
            for _, p in ipairs(item.participants or {}) do
                if Addon:IsLocalPlayer(p.name) and p.rollValue then
                    rollSum = rollSum + p.rollValue
                    rollCount = rollCount + 1
                    if p.rollValue == 100 then crit100 = crit100 + 1 end
                    if p.rollValue == 1 then fail1 = fail1 + 1 end
                end
            end
        end
    end

    for _, cr in ipairs(ForeverRollDB.customRolls) do
        if cr.kind == "DEATHROLL" and cr.finished then
            if Addon:IsLocalPlayer(cr.winner) then drWins = drWins + 1 end
            if Addon:IsLocalPlayer(cr.loser) then drLosses = drLosses + 1 end
        end
        for _, r in ipairs(cr.rolls or {}) do
            if Addon:IsLocalPlayer(r.player) and r.value then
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
    }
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
        local hay = strlower((item.itemName or "") .. " " .. (item.winner or "") .. " " .. (item.boss or ""))
        if not strfind(hay, searchLower, 1, true) then
            return false
        end
    end
    return true
end
