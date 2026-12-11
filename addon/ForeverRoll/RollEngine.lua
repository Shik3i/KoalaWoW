local _, Addon = ...

local tinsert, tremove, sort = table.insert, table.remove, table.sort
local pairs, ipairs, tonumber, tostring, type = pairs, ipairs, tonumber, tostring, type
local gsub, match, format = string.gsub, string.match, string.format
local time = time

local RollEngine = {
    activeItemRolls = {},      -- [rollID] = session
    recentItemSessions = {},   -- ring list for matching late CHAT_MSG_LOOT lines
    activeCustomGroups = {},   -- active /roll comparison groups
    activeDeathrolls = {},     -- active Deathroll chains
    simCounter = 0,
}
Addon.RollEngine = RollEngine

-- Convert Blizzard GlobalString (including positional %1$s / %2$d) into a Lua pattern + capture order
local function CompileGlobalString(globalStr)
    if not globalStr or globalStr == "" then
        return nil
    end

    local captureOrder = {}
    local placeholderIdx = 0
    local temp = globalStr

    -- Replace positional placeholders like %1$s, %2$d first, then plain %s, %d
    temp = gsub(temp, "%%(%d+)%$([sd])", function(pos, kind)
        placeholderIdx = placeholderIdx + 1
        captureOrder[placeholderIdx] = tonumber(pos)
        return kind == "d" and "\001D\002" or "\001S\002"
    end)

    temp = gsub(temp, "%%([sd])", function(kind)
        placeholderIdx = placeholderIdx + 1
        captureOrder[placeholderIdx] = placeholderIdx
        return kind == "d" and "\001D\002" or "\001S\002"
    end)

    -- Escape Lua pattern magic characters
    temp = gsub(temp, "([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")

    -- Restore capture groups
    temp = gsub(temp, "\001D\002", "(%%d+)")
    temp = gsub(temp, "\001S\002", "(.-)")

    return {
        pattern = "^" .. temp .. "$",
        order = captureOrder,
    }
end

local function MatchCompiled(compiled, text)
    if not compiled or not text then
        return nil
    end
    local raw = { match(text, compiled.pattern) }
    if #raw == 0 then
        return nil
    end
    local ordered = {}
    for i, targetPos in ipairs(compiled.order) do
        ordered[targetPos] = raw[i]
    end
    return ordered
end

local PATTERNS = {}

local function InitPatterns()
    PATTERNS.RANDOM_ROLL = CompileGlobalString(RANDOM_ROLL_RESULT)

    -- Selection announcements
    PATTERNS.CHOICES = {
        { gs = LOOT_ROLL_NEED, rollType = "NEED", selfPlayer = false },
        { gs = LOOT_ROLL_NEED_SELF, rollType = "NEED", selfPlayer = true },
        { gs = LOOT_ROLL_GREED, rollType = "GREED", selfPlayer = false },
        { gs = LOOT_ROLL_GREED_SELF, rollType = "GREED", selfPlayer = true },
        { gs = LOOT_ROLL_DISENCHANT, rollType = "DE", selfPlayer = false },
        { gs = LOOT_ROLL_DISENCHANT_SELF, rollType = "DE", selfPlayer = true },
        { gs = LOOT_ROLL_PASSED, rollType = "PASS", selfPlayer = false },
        { gs = LOOT_ROLL_PASSED_SELF, rollType = "PASS", selfPlayer = true },
        { gs = LOOT_ROLL_PASSED_AUTO, rollType = "PASS", selfPlayer = false },
        { gs = LOOT_ROLL_PASSED_AUTO_FEMALE, rollType = "PASS", selfPlayer = false },
        { gs = LOOT_ROLL_PASSED_SELF_AUTO, rollType = "PASS", selfPlayer = true },
    }
    for _, entry in ipairs(PATTERNS.CHOICES) do
        entry.compiled = CompileGlobalString(entry.gs)
    end

    -- Rolled number announcements (player + item + roll OR roll + item + player)
    PATTERNS.ROLLED = {
        { gs = LOOT_ROLL_ROLLED_NEED, rollType = "NEED", selfPlayer = false },
        { gs = LOOT_ROLL_ROLLED_NEED_SELF, rollType = "NEED", selfPlayer = true },
        { gs = LOOT_ROLL_ROLLED_GREED, rollType = "GREED", selfPlayer = false },
        { gs = LOOT_ROLL_ROLLED_GREED_SELF, rollType = "GREED", selfPlayer = true },
        { gs = LOOT_ROLL_ROLLED_DE, rollType = "DE", selfPlayer = false },
        { gs = LOOT_ROLL_ROLLED_DE_SELF, rollType = "DE", selfPlayer = true },
    }
    for _, entry in ipairs(PATTERNS.ROLLED) do
        entry.compiled = CompileGlobalString(entry.gs)
    end

    -- Winner announcements
    PATTERNS.WON = {
        { gs = LOOT_ROLL_WON, selfPlayer = false },
        { gs = LOOT_ROLL_YOU_WON, selfPlayer = true },
        { gs = LOOT_ROLL_WON_NO_SPAM_NEED, rollType = "NEED", selfPlayer = false },
        { gs = LOOT_ROLL_WON_NO_SPAM_GREED, rollType = "GREED", selfPlayer = false },
        { gs = LOOT_ROLL_WON_NO_SPAM_DE, rollType = "DE", selfPlayer = false },
        { gs = LOOT_ROLL_YOU_WON_NO_SPAM_NEED, rollType = "NEED", selfPlayer = true },
        { gs = LOOT_ROLL_YOU_WON_NO_SPAM_GREED, rollType = "GREED", selfPlayer = true },
        { gs = LOOT_ROLL_YOU_WON_NO_SPAM_DE, rollType = "DE", selfPlayer = true },
    }
    for _, entry in ipairs(PATTERNS.WON) do
        entry.compiled = CompileGlobalString(entry.gs)
    end

    PATTERNS.ALL_PASSED = CompileGlobalString(LOOT_ROLL_ALL_PASSED)

    PATTERNS.DIRECT_LOOT = {
        { gs = LOOT_ITEM_SELF_MULTIPLE, selfPlayer = true, multi = true },
        { gs = LOOT_ITEM_SELF, selfPlayer = true, multi = false },
        { gs = LOOT_ITEM_MULTIPLE, selfPlayer = false, multi = true },
        { gs = LOOT_ITEM, selfPlayer = false, multi = false },
    }
    for _, entry in ipairs(PATTERNS.DIRECT_LOOT) do
        entry.compiled = CompileGlobalString(entry.gs)
    end
end

local function Now()
    return time and time() or 0
end

local function FindOrAddParticipant(session, playerName)
    local clean = Addon:StripRealm(playerName)
    local key = Addon:NormalizePlayerKey(clean)
    for _, p in ipairs(session.participants) do
        if Addon:NormalizePlayerKey(p.name) == key then
            if #clean > #(p.name or "") then
                p.name = clean
            end
            return p
        end
    end
    local p = {
        name = clean,
        classFile = Addon.History and Addon.History:FindClassInActiveRun(clean) or nil,
        rollType = nil,
        rollValue = nil,
        isWinner = false,
    }
    tinsert(session.participants, p)
    return p
end

local function FindSessionByItemLink(itemLink)
    if not itemLink then
        return nil
    end
    local targetID = Addon:GetItemIDFromLink(itemLink)

    -- Prefer active non-settled session first
    for _, session in pairs(RollEngine.activeItemRolls) do
        if not session.settled and (session.itemLink == itemLink or (targetID and session.itemID == targetID)) then
            return session
        end
    end
    -- Fallback to recent sessions (for late chat messages)
    for i = #RollEngine.recentItemSessions, 1, -1 do
        local s = RollEngine.recentItemSessions[i]
        if s.itemLink == itemLink or (targetID and s.itemID == targetID) then
            if (Now() - (s.startedAt or 0)) < 180 then
                return s
            end
        end
    end
    return nil
end

function RollEngine:CastLootRoll(rollID, rollChoice)
    if not rollID then
        return
    end
    local session = self.activeItemRolls[rollID]
    if session and session.isSimulated then
        -- Handle simulated click
        local me = Addon:GetPlayerName()
        local p = FindOrAddParticipant(session, me)
        local map = { [1] = "NEED", [2] = "GREED", [3] = "DE", [0] = "PASS" }
        p.rollType = map[rollChoice] or "PASS"
        if p.rollType ~= "PASS" then
            p.rollValue = math.random(1, 100)
        end
        session.localRolled = true
        Addon:PlayRollSound("ROLL")
        if Addon.RollStageUI then
            Addon.RollStageUI:UpdateCard(session, p.rollValue)
        end
        return
    end

    if RollOnLoot then
        RollOnLoot(rollID, rollChoice)
        Addon:PlayRollSound("ROLL")
    end
end

function RollEngine:SettleItemSession(session, outcome, winnerName, winType, winRoll)
    if not session then
        return
    end
    if session.settled and not (session.outcome == "ALL_PASSED" and outcome == "WON") then
        return
    end
    session.settled = true
    session.settledAt = Now()
    session.outcome = outcome or "WON"

    if winnerName then
        local cleanWinner = Addon:StripRealm(winnerName)
        session.winner = cleanWinner
        session.winnerClass = Addon.History and Addon.History:FindClassInActiveRun(cleanWinner) or nil
        local p = FindOrAddParticipant(session, cleanWinner)
        p.isWinner = true
        if winType then p.rollType = winType end
        if winRoll then p.rollValue = winRoll end
        session.winType = p.rollType or winType
        session.winRoll = p.rollValue or winRoll
    end

    if session.rollID and self.activeItemRolls[session.rollID] == session then
        self.activeItemRolls[session.rollID] = nil
    end

    if Addon.History and not session.recordedInHistory then
        session.recordedInHistory = true
        Addon.History:RecordItemRoll(session)
    end
    if Addon.PartyTracker and not session.recordedInParty then
        session.recordedInParty = true
        Addon.PartyTracker:RecordItemRollResult(session)
    end

    local isMyWin = Addon:IsLocalPlayer(session.winner)
    if isMyWin then
        Addon:PlayRollSound("WIN")
    end

    if Addon.RollStageUI then
        Addon.RollStageUI:UpdateCard(session, isMyWin and session.winRoll or nil)
        Addon.RollStageUI:ScheduleAutoHide(session.id)
    end
end

function RollEngine:FindSessionByRollID(rollID)
    if not rollID then
        return nil
    end
    for i = #self.recentItemSessions, 1, -1 do
        local session = self.recentItemSessions[i]
        if session.rollID == rollID and not session.isSimulated then
            return session
        end
    end
    return nil
end

-- A roll is covered while a card offers its buttons, or once the local player has chosen there
function RollEngine:IsRollCovered(rollID)
    local session = self:FindSessionByRollID(rollID)
    if not session or session.handedToBlizzard then
        return false
    end
    if session.localRolled then
        return true
    end
    return Addon.RollStageUI and Addon.RollStageUI:OffersRollButtons(session.id) or false
end

function RollEngine:OnStartLootRoll(rollID, rollTime)
    local cfg = Addon:GetConfig()
    if not Addon:IsContextAllowed() or not cfg.showItemRolls then
        return
    end

    local texture, name, count, quality, bop, canNeed, canGreed, canDisenchant, reasonNeed, reasonGreed, reasonDisenchant
    if GetLootRollItemInfo then
        texture, name, count, quality, bop, canNeed, canGreed, canDisenchant, reasonNeed, reasonGreed, reasonDisenchant = GetLootRollItemInfo(rollID)
    end
    local itemLink = GetLootRollItemLink and GetLootRollItemLink(rollID) or nil

    local session = {
        id = "item_" .. tostring(rollID) .. "_" .. tostring(Now()),
        kind = "ITEM",
        rollID = rollID,
        rollTime = (rollTime or 60000) / 1000,
        startedAt = Now(),
        expiresAt = (GetTime and GetTime() or 0) + ((rollTime or 60000) / 1000),
        itemLink = itemLink or ("[" .. (name or "Item") .. "]"),
        itemName = name or "Unknown Item",
        itemID = Addon:GetItemIDFromLink(itemLink),
        texture = texture or "Interface\\Icons\\INV_Misc_QuestionMark",
        count = count or 1,
        quality = quality or 1,
        bop = bop,
        canNeed = canNeed,
        canGreed = canGreed,
        canDisenchant = canDisenchant,
        reasonNeed = reasonNeed,
        reasonGreed = reasonGreed,
        reasonDisenchant = reasonDisenchant,
        localRolled = false,
        settled = false,
        participants = {},
    }

    self.activeItemRolls[rollID] = session
    tinsert(self.recentItemSessions, session)
    while #self.recentItemSessions > 25 do
        tremove(self.recentItemSessions, 1)
    end

    if Addon.RollStageUI then
        Addon.RollStageUI:ShowCard(session)
    end

    -- Safe fallback cleanup only well after the roll timer expires
    if C_Timer and C_Timer.After then
        C_Timer.After((session.rollTime or 60) + 20, function()
            if not session.settled then
                local prio = { NEED = 3, GREED = 2, DE = 1, PASS = 0 }
                local best = nil
                for _, p in ipairs(session.participants or {}) do
                    if (prio[p.rollType] or 0) > 0 then
                        if not best or (prio[p.rollType] > prio[best.rollType]) or (prio[p.rollType] == prio[best.rollType] and (p.rollValue or 0) > (best.rollValue or 0)) then
                            best = p
                        end
                    end
                end
                if best then
                    self:SettleItemSession(session, "WON", best.name, best.rollType, best.rollValue)
                else
                    self:SettleItemSession(session, "ALL_PASSED", nil, nil, nil)
                end
            end
            if self.activeItemRolls[rollID] == session then
                self.activeItemRolls[rollID] = nil
            end
        end)
    end
end

function RollEngine:OnCancelLootRoll(rollID)
    -- CANCEL_LOOT_ROLL fires as soon as the LOCAL player chooses Need/Greed/Pass;
    -- do NOT mark the whole group as ALL_PASSED here!
    local session = self.activeItemRolls[rollID]
    if not session then
        return
    end
    session.localRolled = true
    if Addon.RollStageUI then
        Addon.RollStageUI:UpdateCard(session, nil)
    end
end

function RollEngine:OnChatMsgLoot(msg)
    if not msg or not Addon:IsContextAllowed() then
        return
    end

    -- 1. Check All Passed
    if PATTERNS.ALL_PASSED then
        local m = MatchCompiled(PATTERNS.ALL_PASSED, msg)
        if m and m[1] then
            local session = FindSessionByItemLink(m[1])
            if session then
                self:SettleItemSession(session, "ALL_PASSED", nil, nil, nil)
                return
            end
        end
    end

    -- 2. Check Won announcements
    for _, entry in ipairs(PATTERNS.WON) do
        local m = MatchCompiled(entry.compiled, msg)
        if m then
            local winner, itemLink, winRoll
            for _, rawVal in ipairs(m) do
                local val = type(rawVal) == "string" and gsub(rawVal, "|HlootHistory:.-|h.-|h", "") or rawVal
                local num = tonumber(val)
                if num then
                    -- Guard 1..100 so |HlootHistory:<id>|h (e.g. 47332353) never overwrites the real roll
                    if num >= 1 and num <= 100 and not winRoll then
                        winRoll = num
                    end
                elseif type(val) == "string" and match(val, "|Hitem:") then
                    itemLink = val
                elseif not entry.selfPlayer and not winner and type(val) == "string" and val ~= "" then
                    winner = val
                end
            end
            if entry.selfPlayer then
                winner = Addon:GetPlayerName()
            end
            local session = FindSessionByItemLink(itemLink)
            if session then
                self:SettleItemSession(session, "WON", winner, entry.rollType, winRoll)
                return
            end
        end
    end

    -- 3. Check Rolled numbers (e.g., "Need Roll - 84 for [Item] by Player")
    for _, entry in ipairs(PATTERNS.ROLLED) do
        local m = MatchCompiled(entry.compiled, msg)
        if m then
            -- Determine which capture is number (1..100), itemLink, player
            local rollVal, itemLink, player
            for _, rawVal in ipairs(m) do
                local val = type(rawVal) == "string" and gsub(rawVal, "|HlootHistory:.-|h.-|h", "") or rawVal
                local num = tonumber(val)
                if num then
                    if num >= 1 and num <= 100 and not rollVal then
                        rollVal = num
                    end
                elseif type(val) == "string" and match(val, "|Hitem:") then
                    itemLink = val
                elseif type(val) == "string" and val ~= "" and not player then
                    player = val
                end
            end
            if entry.selfPlayer then
                player = Addon:GetPlayerName()
            end
            local session = FindSessionByItemLink(itemLink)
            if session and player then
                local p = FindOrAddParticipant(session, player)
                p.rollType = entry.rollType
                p.rollValue = rollVal
                local isMe = Addon:IsLocalPlayer(player)
                if isMe then
                    session.localRolled = true
                end
                if rollVal == 100 then Addon:PlayRollSound("CRIT100") end
                if rollVal == 1 then Addon:PlayRollSound("FAIL1") end
                if Addon.RollStageUI then
                    Addon.RollStageUI:UpdateCard(session, isMe and rollVal or nil)
                end
                return
            end
        end
    end

    -- 4. Check Choice announcements (Need / Greed / DE / Pass selected)
    for _, entry in ipairs(PATTERNS.CHOICES) do
        local m = MatchCompiled(entry.compiled, msg)
        if m then
            local player, itemLink
            if entry.selfPlayer then
                player = Addon:GetPlayerName()
                itemLink = m[1]
            else
                player = m[1]
                itemLink = m[2]
            end
            local session = FindSessionByItemLink(itemLink)
            if session and player then
                local p = FindOrAddParticipant(session, player)
                p.rollType = entry.rollType
                if Addon:IsLocalPlayer(player) then
                    session.localRolled = true
                end
                if Addon.RollStageUI then
                    Addon.RollStageUI:UpdateCard(session, nil)
                end
                return
            end
        end
    end

    -- 5. Check Direct Loot (for dungeon history)
    for _, entry in ipairs(PATTERNS.DIRECT_LOOT) do
        local m = MatchCompiled(entry.compiled, msg)
        if m then
            local player, itemLink, count
            if entry.selfPlayer then
                player = Addon:GetPlayerName()
                itemLink = m[1]
                count = entry.multi and tonumber(m[2]) or 1
            else
                player = m[1]
                itemLink = m[2]
                count = entry.multi and tonumber(m[3]) or 1
            end
            if itemLink and Addon.History then
                local itemName, _, quality, _, _, _, _, _, _, texture = GetItemInfo and GetItemInfo(itemLink)
                Addon.History:RecordDirectLoot(player, itemLink, itemName or itemLink, quality or 1, texture, count)
                if Addon.PartyTracker then
                    Addon.PartyTracker:RecordDirectLoot(player)
                end
                return
            end
        end
    end
end

function RollEngine:OnChatMsgSystem(msg)
    if not msg or not Addon:IsContextAllowed() or not PATTERNS.RANDOM_ROLL then
        return
    end
    local m = MatchCompiled(PATTERNS.RANDOM_ROLL, msg)
    if not m or #m < 4 then
        return
    end

    local player = Addon:StripRealm(m[1])
    local value = tonumber(m[2])
    local minVal = tonumber(m[3])
    local maxVal = tonumber(m[4])
    if not player or not value or not minVal or not maxVal then
        return
    end

    local cfg = Addon:GetConfig()
    local now = Now()
    local classFile = Addon.History and Addon.History:FindClassInActiveRun(player) or nil

    -- Check if this continues an active Deathroll chain (minVal == 1 and maxVal == lastValue)
    if cfg.showDeathrolls and minVal == 1 then
        for i = #self.activeDeathrolls, 1, -1 do
            local dr = self.activeDeathrolls[i]
            if not dr.finished and (now - (dr.updatedAt or 0)) <= (cfg.deathrollTimeoutSec or 90) and dr.nextMax == maxVal then
                dr.updatedAt = now
                tinsert(dr.rolls, {
                    player = player,
                    classFile = classFile,
                    value = value,
                    minVal = minVal,
                    maxVal = maxVal,
                    timestamp = now,
                })
                dr.nextMax = value
                if value == 1 then
                    dr.finished = true
                    dr.loser = player
                    -- Winner is the previous roller if available
                    if #dr.rolls >= 2 then
                        dr.winner = dr.rolls[#dr.rolls - 1].player
                    end
                    Addon:PlayRollSound("FAIL1")
                    if Addon.RollStageUI then
                        Addon.RollStageUI:ScheduleAutoHide(dr.id)
                    end
                end
                if Addon.History then
                    Addon.History:RecordCustomRollSession(dr)
                end
                if Addon.RollStageUI then
                    Addon.RollStageUI:ShowCard(dr, value)
                end
                return
            end
        end
    end

    -- Check if a new Deathroll could start (e.g., maxVal > 100 or a 1-1000 roll, or any 1..N > 1 where next roll matches)
    -- Also group standard /roll (e.g. 1-100) within 20 seconds
    if not cfg.showCustomRolls and not cfg.showDeathrolls then
        return
    end

    local targetGroup = nil
    for i = #self.activeCustomGroups, 1, -1 do
        local g = self.activeCustomGroups[i]
        if not g.finished and g.minVal == minVal and g.maxVal == maxVal and (now - (g.updatedAt or 0)) <= 20 then
            targetGroup = g
            break
        end
    end

    if not targetGroup then
        targetGroup = {
            id = "custom_" .. tostring(now) .. "_" .. tostring(math.random(1000, 9999)),
            kind = "CUSTOM",
            minVal = minVal,
            maxVal = maxVal,
            startedAt = now,
            updatedAt = now,
            finished = false,
            rolls = {},
        }
        tinsert(self.activeCustomGroups, targetGroup)
        while #self.activeCustomGroups > 15 do
            tremove(self.activeCustomGroups, 1)
        end
    end

    targetGroup.updatedAt = now
    tinsert(targetGroup.rolls, {
        player = player,
        classFile = classFile,
        value = value,
        minVal = minVal,
        maxVal = maxVal,
        timestamp = now,
    })

    -- Track highest roller as current leader
    local best = targetGroup.rolls[1]
    for _, r in ipairs(targetGroup.rolls) do
        if r.value > best.value then
            best = r
        end
    end
    targetGroup.winner = best and best.player or nil

    -- Also register as potential Deathroll seed if minVal == 1 and value > 1 and maxVal >= 20
    if cfg.showDeathrolls and minVal == 1 and maxVal >= 20 and value > 1 then
        local drSeed = {
            id = "dr_" .. tostring(now) .. "_" .. tostring(math.random(1000, 9999)),
            kind = "DEATHROLL",
            minVal = 1,
            maxVal = maxVal,
            nextMax = value,
            startedAt = now,
            updatedAt = now,
            finished = false,
            rolls = {
                {
                    player = player,
                    classFile = classFile,
                    value = value,
                    minVal = minVal,
                    maxVal = maxVal,
                    timestamp = now,
                },
            },
        }
        tinsert(self.activeDeathrolls, drSeed)
        while #self.activeDeathrolls > 10 do
            tremove(self.activeDeathrolls, 1)
        end
    end

    if value == maxVal and maxVal >= 100 then
        Addon:PlayRollSound("CRIT100")
    elseif value == 1 then
        Addon:PlayRollSound("FAIL1")
    end

    if Addon.History then
        Addon.History:RecordCustomRollSession(targetGroup)
    end
    if cfg.showCustomRolls and Addon.RollStageUI then
        local animVal = Addon:IsLocalPlayer(player) and value or nil
        Addon.RollStageUI:ShowCard(targetGroup, animVal)
        Addon.RollStageUI:ScheduleAutoHide(targetGroup.id)
    end
end

-- Solo Simulators for testing layout, animations & history
function RollEngine:SimulateItemRoll()
    self.simCounter = self.simCounter + 1
    local simID = 900000 + self.simCounter
    local sampleItems = {
        { name = "Hand of Justice", link = "|cffa335ee|Hitem:11815::::::::60:::::::|h[Hand of Justice]|h|r", quality = 4, tex = "Interface\\Icons\\INV_Jewelry_Talisman_01" },
        { name = "Truestrike Shoulders", link = "|cff0070dd|Hitem:12927::::::::60:::::::|h[Truestrike Shoulders]|h|r", quality = 3, tex = "Interface\\Icons\\INV_Shoulder_10" },
        { name = "Felcloth Gloves", link = "|cff1eff00|Hitem:18407::::::::60:::::::|h[Felcloth Gloves]|h|r", quality = 2, tex = "Interface\\Icons\\INV_Gauntlets_19" },
    }
    local pick = sampleItems[((self.simCounter - 1) % #sampleItems) + 1]
    local me = Addon:GetPlayerName()
    local _, myClass = UnitClass and UnitClass("player")

    local session = {
        id = "sim_item_" .. tostring(simID),
        kind = "ITEM",
        rollID = simID,
        isSimulated = true,
        rollTime = 20,
        startedAt = Now(),
        expiresAt = (GetTime and GetTime() or 0) + 20,
        itemLink = pick.link,
        itemName = pick.name,
        itemID = Addon:GetItemIDFromLink(pick.link),
        texture = pick.tex,
        count = 1,
        quality = pick.quality,
        canNeed = true,
        canGreed = true,
        canDisenchant = true,
        localRolled = false,
        settled = false,
        participants = {
            { name = "Tharok", classFile = "WARRIOR", rollType = "NEED", rollValue = math.random(40, 88), isWinner = false },
            { name = "Lyra", classFile = "PRIEST", rollType = "GREED", rollValue = math.random(20, 95), isWinner = false },
            { name = "Kaelen", classFile = "MAGE", rollType = "PASS", rollValue = nil, isWinner = false },
        },
    }

    self.activeItemRolls[simID] = session

    if Addon.RollStageUI then
        Addon.RollStageUI:ShowCard(session, session.participants[1].rollValue)
    end

    if C_Timer and C_Timer.After then
        C_Timer.After(2.8, function()
            if session.settled then return end
            -- Include player if they haven't clicked yet
            if not session.localRolled then
                tinsert(session.participants, {
                    name = me,
                    classFile = myClass or "PALADIN",
                    rollType = "NEED",
                    rollValue = math.random(75, 100),
                    isWinner = false,
                })
                session.localRolled = true
            end
            -- Pick highest NEED, else GREED, else DE
            local prio = { NEED = 3, GREED = 2, DE = 1, PASS = 0 }
            local best = nil
            for _, p in ipairs(session.participants) do
                if (prio[p.rollType] or 0) > 0 then
                    if not best or (prio[p.rollType] > prio[best.rollType]) or (prio[p.rollType] == prio[best.rollType] and (p.rollValue or 0) > (best.rollValue or 0)) then
                        best = p
                    end
                end
            end
            if best then
                self:SettleItemSession(session, "WON", best.name, best.rollType, best.rollValue)
            else
                self:SettleItemSession(session, "ALL_PASSED", nil, nil, nil)
            end
        end)
    end
end

function RollEngine:SimulateCustomRoll()
    self.simCounter = self.simCounter + 1
    local me = Addon:GetPlayerName()
    local _, myClass = UnitClass and UnitClass("player")
    local v1 = math.random(1, 100)
    local v2 = math.random(1, 100)
    local session = {
        id = "sim_custom_" .. tostring(Now()) .. "_" .. tostring(self.simCounter),
        kind = "CUSTOM",
        minVal = 1,
        maxVal = 100,
        startedAt = Now(),
        updatedAt = Now(),
        finished = true,
        rolls = {
            { player = me, classFile = myClass or "WARRIOR", value = v1, minVal = 1, maxVal = 100, timestamp = Now() },
            { player = "Brog", classFile = "SHAMAN", value = v2, minVal = 1, maxVal = 100, timestamp = Now() },
        },
    }
    session.winner = v1 >= v2 and me or "Brog"
    if Addon.History then Addon.History:RecordCustomRollSession(session) end
    if Addon.RollStageUI then
        Addon.RollStageUI:ShowCard(session, v1)
        Addon.RollStageUI:ScheduleAutoHide(session.id)
    end
end

function RollEngine:SimulateDeathroll()
    self.simCounter = self.simCounter + 1
    local me = Addon:GetPlayerName()
    local _, myClass = UnitClass and UnitClass("player")
    local r1 = math.random(120, 650)
    local r2 = math.random(15, r1)
    local r3 = math.random(2, r2)
    local session = {
        id = "sim_dr_" .. tostring(Now()) .. "_" .. tostring(self.simCounter),
        kind = "DEATHROLL",
        minVal = 1,
        maxVal = 1000,
        nextMax = 1,
        startedAt = Now(),
        updatedAt = Now(),
        finished = true,
        winner = me,
        loser = "Vexx",
        rolls = {
            { player = me, classFile = myClass or "ROGUE", value = r1, minVal = 1, maxVal = 1000, timestamp = Now() },
            { player = "Vexx", classFile = "WARLOCK", value = r2, minVal = 1, maxVal = r1, timestamp = Now() },
            { player = me, classFile = myClass or "ROGUE", value = r3, minVal = 1, maxVal = r2, timestamp = Now() },
            { player = "Vexx", classFile = "WARLOCK", value = 1, minVal = 1, maxVal = r3, timestamp = Now() },
        },
    }
    if Addon.History then Addon.History:RecordCustomRollSession(session) end
    if Addon.RollStageUI then
        Addon.RollStageUI:ShowCard(session, 1)
        Addon.RollStageUI:ScheduleAutoHide(session.id)
    end
end

-- Event frame
local eventFrame = CreateFrame and CreateFrame("Frame")
if eventFrame then
    eventFrame:RegisterEvent("ADDON_LOADED")
    eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    eventFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
    eventFrame:RegisterEvent("ENCOUNTER_END")
    eventFrame:RegisterEvent("START_LOOT_ROLL")
    eventFrame:RegisterEvent("CANCEL_LOOT_ROLL")
    eventFrame:RegisterEvent("CONFIRM_LOOT_ROLL")
    eventFrame:RegisterEvent("CHAT_MSG_LOOT")
    eventFrame:RegisterEvent("CHAT_MSG_SYSTEM")
    eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
    eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")

    eventFrame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, arg4, arg5)
        if event == "ADDON_LOADED" and arg1 == Addon.name then
            Addon:EnsureDB()
            InitPatterns()
            Addon:ApplyBlizzardRollFrameVisibility()
            if Addon.History then Addon.History:EnsureActiveRun() end
            if Addon.PartyTracker then Addon.PartyTracker:Initialize() end
            if Addon.RollStageUI then Addon.RollStageUI:Initialize() end
            if Addon.HistoryUI then Addon.HistoryUI:Initialize() end
            if Addon.ConfigUI then Addon.ConfigUI:Initialize() end
        elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
            Addon:ApplyBlizzardRollFrameVisibility()
            if Addon.History then Addon.History:OnZoneOrInstanceChanged() end
            if Addon.PartyTracker then Addon.PartyTracker:OnGroupRosterUpdate() end
        elseif event == "GROUP_ROSTER_UPDATE" then
            Addon:ApplyBlizzardRollFrameVisibility()
            if Addon.History then
                local run = Addon.History:EnsureActiveRun()
                Addon.History:UpdateRunRoster(run)
            end
            if Addon.PartyTracker then Addon.PartyTracker:OnGroupRosterUpdate() end
        elseif event == "ENCOUNTER_END" then
            if Addon.History then
                Addon.History:OnEncounterEnd(arg2, arg5 == 1)
            end
        elseif event == "START_LOOT_ROLL" then
            RollEngine:OnStartLootRoll(arg1, arg2)
        elseif event == "CANCEL_LOOT_ROLL" then
            RollEngine:OnCancelLootRoll(arg1)
        elseif event == "CONFIRM_LOOT_ROLL" then
            if Addon:GetConfig().autoConfirmBoP and ConfirmLootRoll then
                ConfirmLootRoll(arg1, arg2)
            end
        elseif event == "CHAT_MSG_LOOT" then
            RollEngine:OnChatMsgLoot(arg1)
        elseif event == "CHAT_MSG_SYSTEM" then
            RollEngine:OnChatMsgSystem(arg1)
        elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
            if Addon.RollStageUI then
                Addon.RollStageUI:UpdateCombatVisibility()
            end
        end
    end)
end
