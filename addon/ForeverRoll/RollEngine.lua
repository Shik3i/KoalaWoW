local _, Addon = ...

local tinsert, tremove, sort = table.insert, table.remove, table.sort
local pairs, ipairs, tonumber, tostring, type, pcall = pairs, ipairs, tonumber, tostring, type, pcall
local gsub, match, find, format = string.gsub, string.match, string.find, string.format
local time = time
local SafeRead = Addon.SafeRead

local RollEngine = {
    activeItemRolls = {},      -- [rollID] = session
    recentItemSessions = {},   -- ring list for matching late CHAT_MSG_LOOT lines
    activeCustomGroups = {},   -- active /roll comparison groups
    activeDeathrolls = {},     -- active Deathroll chains
    simCounter = 0,
}
Addon.RollEngine = RollEngine

-- Convert Blizzard GlobalString (including positional %1$s / %2$d) into a Lua pattern + capture order.
-- kinds[pos] tells whether argument `pos` is a number ("d") or a string ("s"); idPos is the argument
-- holding the |HlootHistory:%d| id, which is not a roll value; literal is the fixed text length, used
-- to try the most specific pattern first.
local function CompileGlobalString(globalStr)
    if not globalStr or globalStr == "" then
        return nil
    end

    local captureOrder = {}
    local kinds = {}
    local placeholderIdx = 0
    local temp = globalStr

    -- Replace positional placeholders like %1$s, %2$d first, then plain %s, %d
    temp = gsub(temp, "%%(%d+)%$([sd])", function(pos, kind)
        placeholderIdx = placeholderIdx + 1
        captureOrder[placeholderIdx] = tonumber(pos)
        kinds[tonumber(pos)] = kind
        return kind == "d" and "\001D\002" or "\001S\002"
    end)

    temp = gsub(temp, "%%([sd])", function(kind)
        placeholderIdx = placeholderIdx + 1
        captureOrder[placeholderIdx] = placeholderIdx
        kinds[placeholderIdx] = kind
        return kind == "d" and "\001D\002" or "\001S\002"
    end)

    local literal = #gsub(temp, "\001[DS]\002", "")

    -- Escape Lua pattern magic characters
    temp = gsub(temp, "([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")

    -- Restore capture groups
    temp = gsub(temp, "\001D\002", "(%%d+)")
    temp = gsub(temp, "\001S\002", "(.-)")

    return {
        pattern = "^" .. temp .. "$",
        order = captureOrder,
        kinds = kinds,
        literal = literal,
        idPos = globalStr:sub(1, 16) == "|HlootHistory:%d" and captureOrder[1] or nil,
    }
end

local function MatchCompiled(compiled, text)
    if not compiled or type(text) ~= "string" then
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

-- Sort the captures of a matched loot line by what they are, not by where they stand:
-- the clients and languages order player, item and roll differently.
local function ReadCaptures(compiled, m)
    local cap = {}
    for pos = 1, #compiled.order do
        local raw = m[pos]
        if pos == compiled.idPos then
            cap.lootID = tonumber(raw)
        elseif compiled.kinds[pos] == "d" then
            cap.roll = cap.roll or tonumber(raw)
        elseif type(raw) == "string" and find(raw, "|Hitem:", 1, true) then
            cap.item = cap.item or raw
        elseif type(raw) == "string" and raw ~= "" then
            -- strings without their own prefix may still carry the |HlootHistory| link in front of the name
            cap.player = cap.player or gsub(raw, "^|HlootHistory:%d+|h.-|h:%s*", "")
        end
    end
    return cap
end

local PATTERNS = { LINES = {} }

local function InitPatterns()
    PATTERNS.RANDOM_ROLL = CompileGlobalString(RANDOM_ROLL_RESULT)

    local lines = {}
    local function add(gs, kind, rollType, selfPlayer)
        -- the pre-1.15 "|Hitem:%d:%d:%d:%d" strings never appear in chat
        if not gs or gs == "" or find(gs, "|Hitem:%d", 1, true) then
            return
        end
        local compiled = CompileGlobalString(gs)
        if compiled then
            tinsert(lines, { compiled = compiled, kind = kind, rollType = rollType, selfPlayer = selfPlayer, index = #lines })
        end
    end

    -- Selection announcements
    add(LOOT_ROLL_NEED, "CHOICE", "NEED", false)
    add(LOOT_ROLL_NEED_SELF, "CHOICE", "NEED", true)
    add(LOOT_ROLL_NEED_SELF_OFF_SPEC, "CHOICE", "NEED", true)
    add(LOOT_ROLL_GREED, "CHOICE", "GREED", false)
    add(LOOT_ROLL_GREED_SELF, "CHOICE", "GREED", true)
    add(LOOT_ROLL_DISENCHANT, "CHOICE", "DE", false)
    add(LOOT_ROLL_DISENCHANT_SELF, "CHOICE", "DE", true)
    add(LOOT_ROLL_PASSED, "CHOICE", "PASS", false)
    add(LOOT_ROLL_PASSED_SELF, "CHOICE", "PASS", true)
    add(LOOT_ROLL_PASSED_AUTO, "CHOICE", "PASS", false)
    add(LOOT_ROLL_PASSED_AUTO_FEMALE, "CHOICE", "PASS", false)
    add(LOOT_ROLL_PASSED_SELF_AUTO, "CHOICE", "PASS", true)

    -- Rolled number announcements
    add(LOOT_ROLL_ROLLED_NEED, "ROLLED", "NEED", false)
    add(LOOT_ROLL_ROLLED_NEED_SELF, "ROLLED", "NEED", true)
    add(LOOT_ROLL_ROLLED_GREED, "ROLLED", "GREED", false)
    add(LOOT_ROLL_ROLLED_GREED_SELF, "ROLLED", "GREED", true)
    add(LOOT_ROLL_ROLLED_DE, "ROLLED", "DE", false)
    add(LOOT_ROLL_ROLLED_DE_SELF, "ROLLED", "DE", true)

    -- Winner announcements
    add(LOOT_ROLL_WON, "WON", nil, false)
    add(LOOT_ROLL_YOU_WON, "WON", nil, true)
    add(LOOT_ROLL_WON_NO_SPAM_NEED, "WON", "NEED", false)
    add(LOOT_ROLL_WON_NO_SPAM_NEED_OFF_SPEC, "WON", "NEED", false)
    add(LOOT_ROLL_WON_NO_SPAM_GREED, "WON", "GREED", false)
    add(LOOT_ROLL_WON_NO_SPAM_DE, "WON", "DE", false)
    add(LOOT_ROLL_YOU_WON_NO_SPAM_NEED, "WON", "NEED", true)
    add(LOOT_ROLL_YOU_WON_NO_SPAM_NEED_OFF_SPEC, "WON", "NEED", true)
    add(LOOT_ROLL_YOU_WON_NO_SPAM_GREED, "WON", "GREED", true)
    add(LOOT_ROLL_YOU_WON_NO_SPAM_DE, "WON", "DE", true)

    add(LOOT_ROLL_ALL_PASSED, "ALL_PASSED")

    -- Most specific first: "You won: %s" before "%s won: %s" (which would read "You" as a player), and
    -- "%s won: %s |cff(Need - %d)|r" before the plain "%s won: %s" that would swallow the roll
    sort(lines, function(a, b)
        if a.compiled.literal ~= b.compiled.literal then
            return a.compiled.literal > b.compiled.literal
        end
        return a.index < b.index
    end)
    PATTERNS.LINES = lines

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
        Addon:PlayRollSound("ROLL", true)
        if Addon.RollStageUI then
            Addon.RollStageUI:UpdateCard(session, p.rollValue)
        end
        return
    end

    if RollOnLoot then
        RollOnLoot(rollID, rollChoice)
        Addon:PlayRollSound("ROLL", true)
    end
end

-- Settles a roll. `inferred` marks a guess made without a result line; a real result may replace it
-- later (an "all passed" guess can turn into a win, a guessed winner into the real one).
function RollEngine:SettleItemSession(session, outcome, winnerName, winType, winRoll, inferred)
    if not session then
        return
    end
    if session.settled then
        local replacesGuess = session.inferred and not inferred
        local passedToWon = session.outcome == "ALL_PASSED" and outcome == "WON"
        if not (replacesGuess or passedToWon) then
            return
        end
    end
    session.settled = true
    session.settledAt = Now()
    session.outcome = outcome or "WON"
    session.inferred = inferred and true or nil

    for _, p in ipairs(session.participants) do
        p.isWinner = false
    end
    session.winner, session.winnerClass, session.winType, session.winRoll = nil, nil, nil, nil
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

    local isMyWin = Addon:IsLocalPlayer(session.winner)
    if isMyWin and not session.winSoundPlayed then
        session.winSoundPlayed = true
        Addon:PlayRollSound("WIN", true)
    end

    -- The card comes first: an error in history or badges must not leave it showing a pending roll.
    -- An own win always gets a card, also when the card was pushed off the stage meanwhile.
    if Addon.RollStageUI then
        if isMyWin then
            Addon.RollStageUI:ShowCard(session, session.winRoll)
        else
            Addon.RollStageUI:UpdateCard(session, nil)
        end
        Addon.RollStageUI:ScheduleAutoHide(session.id)
    end

    if Addon.History then
        session.recordedInHistory = true
        Addon.History:RecordItemRoll(session)
    end
    if Addon.PartyTracker then
        Addon.PartyTracker:RecordItemRollResult(session)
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

-- open (unsettled) real rolls, how many a card covers, how many were handed back to Blizzard
function RollEngine:CountOpenRolls()
    local open, covered, handed = 0, 0, 0
    for rollID, session in pairs(self.activeItemRolls) do
        if not session.settled and not session.isSimulated then
            open = open + 1
            if session.handedToBlizzard then
                handed = handed + 1
            elseif self:IsRollCovered(rollID) then
                covered = covered + 1
            end
        end
    end
    return open, covered, handed
end

-- best candidate by choice (Need > Greed > Disenchant), then by roll
local ROLL_PRIORITY = { NEED = 3, GREED = 2, DE = 1, PASS = 0 }
local function FindBestParticipant(session)
    local best = nil
    for _, p in ipairs(session.participants or {}) do
        local prio = ROLL_PRIORITY[p.rollType] or 0
        if prio > 0 then
            if not best or prio > ROLL_PRIORITY[best.rollType]
                or (prio == ROLL_PRIORITY[best.rollType] and (p.rollValue or 0) > (best.rollValue or 0)) then
                best = p
            end
        end
    end
    return best
end

function RollEngine:OnStartLootRoll(rollID, rollTime)
    if type(rollID) ~= "number" then
        return
    end
    if type(rollTime) ~= "number" then
        rollTime = nil
    end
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
        boss = Addon.History and Addon.History:GetCurrentBoss() or nil,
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

    -- Safe fallback cleanup only well after the roll timer expires; what it saves is a guess
    if C_Timer and C_Timer.After then
        C_Timer.After((session.rollTime or 60) + 20, function()
            if not session.settled then
                local best = FindBestParticipant(session)
                if best then
                    self:SettleItemSession(session, "WON", best.name, best.rollType, best.rollValue, true)
                else
                    self:SettleItemSession(session, "ALL_PASSED", nil, nil, nil, true)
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
    local session = rollID and self.activeItemRolls[rollID]
    if not session then
        return
    end
    session.localRolled = true
    if Addon.RollStageUI then
        Addon.RollStageUI:UpdateCard(session, nil)
    end
end

-- The BoP / disenchant confirmation only appears after the player chose Need, Greed or Disenchant.
-- The popup is closed too: Blizzard shows it either way and no roll frame may be left to close it.
function RollEngine:OnConfirmLootRoll(rollID, rollType)
    if type(rollID) ~= "number" or not Addon:GetConfig().autoConfirmBoP or not ConfirmLootRoll then
        return
    end
    ConfirmLootRoll(rollID, rollType)
    if StaticPopup_Hide then
        StaticPopup_Hide("CONFIRM_LOOT_ROLL", rollID)
        if C_Timer and C_Timer.After then
            -- Blizzard's own handler may run after ours and open the popup then
            C_Timer.After(0, function() StaticPopup_Hide("CONFIRM_LOOT_ROLL", rollID) end)
        end
    end
end

function RollEngine:HandleLootLine(entry, cap)
    local isSelf = entry.selfPlayer
    local player = isSelf and Addon:GetPlayerName() or cap.player

    if entry.kind == "ALL_PASSED" then
        local session = FindSessionByItemLink(cap.item)
        if session then
            self:SettleItemSession(session, "ALL_PASSED", nil, nil, nil)
        end
    elseif entry.kind == "WON" then
        local session = FindSessionByItemLink(cap.item)
        if session and player then
            self:SettleItemSession(session, "WON", player, entry.rollType, cap.roll)
        end
    elseif entry.kind == "ROLLED" then
        local session = FindSessionByItemLink(cap.item)
        if session and player then
            local p = FindOrAddParticipant(session, player)
            p.rollType = entry.rollType
            p.rollValue = cap.roll
            local isMe = Addon:IsLocalPlayer(player)
            if isMe then
                session.localRolled = true
            end
            if cap.roll == 100 then Addon:PlayRollSound("CRIT100", isMe) end
            if cap.roll == 1 then Addon:PlayRollSound("FAIL1", isMe) end
            if Addon.RollStageUI then
                Addon.RollStageUI:UpdateCard(session, isMe and cap.roll or nil)
            end
        end
    elseif entry.kind == "CHOICE" then
        local session = FindSessionByItemLink(cap.item)
        if session and player then
            local p = FindOrAddParticipant(session, player)
            p.rollType = entry.rollType
            if Addon:IsLocalPlayer(player) then
                session.localRolled = true
            end
            if Addon.RollStageUI then
                Addon.RollStageUI:UpdateCard(session, nil)
            end
        end
    end
end

function RollEngine:OnChatMsgLoot(msg)
    msg = SafeRead(msg)
    if type(msg) ~= "string" or not Addon:IsContextAllowed() then
        return
    end

    -- Roll announcements: the first (most specific) matching pattern decides
    for _, entry in ipairs(PATTERNS.LINES) do
        local m = MatchCompiled(entry.compiled, msg)
        if m then
            self:HandleLootLine(entry, ReadCaptures(entry.compiled, m))
            return
        end
    end

    -- Direct loot (for dungeon history)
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
                local itemName, quality, texture = Addon:GetItemData(itemLink)
                local saved = Addon.History:RecordDirectLoot(player, itemLink, itemName or itemLink, quality or 1, texture, count)
                if saved and Addon.PartyTracker then
                    Addon.PartyTracker:RecordDirectLoot(player)
                end
                return
            end
        end
    end
end

-- Only the two players of a chain take turns: nobody answers their own roll, nobody else joins in
local function CanContinueDeathroll(dr, player)
    local key = Addon:NormalizePlayerKey(player)
    local last = dr.rolls[#dr.rolls]
    if last and Addon:NormalizePlayerKey(last.player) == key then
        return false
    end
    local first = dr.rolls[1] and Addon:NormalizePlayerKey(dr.rolls[1].player)
    for _, r in ipairs(dr.rolls) do
        local k = Addon:NormalizePlayerKey(r.player)
        if k ~= first then
            return key == first or key == k -- the second duelist is known
        end
    end
    return true
end

-- A chain nobody continues ends as aborted instead of staying on the stage forever
local function ScheduleDeathrollTimeout(dr)
    if not C_Timer or not C_Timer.After then
        return
    end
    local token = (dr.timeoutToken or 0) + 1
    dr.timeoutToken = token
    C_Timer.After((Addon:GetConfig().deathrollTimeoutSec or 90) + 1, function()
        if dr.timeoutToken ~= token or dr.finished then
            return
        end
        dr.finished = true
        dr.aborted = true
        if Addon.History then
            Addon.History:RecordCustomRollSession(dr)
        end
        if Addon.RollStageUI then
            Addon.RollStageUI:UpdateCard(dr, nil)
            Addon.RollStageUI:ScheduleAutoHide(dr.id)
        end
    end)
end

function RollEngine:OnChatMsgSystem(msg)
    msg = SafeRead(msg)
    if type(msg) ~= "string" or not Addon:IsContextAllowed() or not PATTERNS.RANDOM_ROLL then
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
    local isOwn = Addon:IsLocalPlayer(player)

    -- Check if this continues an active Deathroll chain (minVal == 1 and maxVal == lastValue)
    if cfg.showDeathrolls and minVal == 1 then
        for i = #self.activeDeathrolls, 1, -1 do
            local dr = self.activeDeathrolls[i]
            if not dr.finished and (now - (dr.updatedAt or 0)) <= (cfg.deathrollTimeoutSec or 90) and dr.nextMax == maxVal and CanContinueDeathroll(dr, player) then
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
                    Addon:PlayRollSound("FAIL1", isOwn)
                    if Addon.RollStageUI then
                        Addon.RollStageUI:ScheduleAutoHide(dr.id)
                    end
                else
                    ScheduleDeathrollTimeout(dr)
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

    -- A roll can open a Deathroll if it narrows the range (a roll of the full maximum gives the next
    -- player nothing to answer: /roll 100 after a 100 is a group roll, not a duel)
    if cfg.showDeathrolls and minVal == 1 and maxVal >= 20 and value > 1 and value < maxVal then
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
        Addon:PlayRollSound("CRIT100", isOwn)
    elseif value == 1 then
        Addon:PlayRollSound("FAIL1", isOwn)
    end

    if Addon.History then
        Addon.History:RecordCustomRollSession(targetGroup)
    end
    if cfg.showCustomRolls and Addon.RollStageUI then
        local animVal = isOwn and value or nil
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
    local myClass = Addon:GetUnitClassFile("player")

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
            local best = FindBestParticipant(session)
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
    local myClass = Addon:GetUnitClassFile("player")
    local v1 = math.random(1, 100)
    local v2 = math.random(1, 100)
    local session = {
        id = "sim_custom_" .. tostring(Now()) .. "_" .. tostring(self.simCounter),
        kind = "CUSTOM",
        isSimulated = true,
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
    local myClass = Addon:GetUnitClassFile("player")
    local r1 = math.random(120, 650)
    local r2 = math.random(15, r1)
    local r3 = math.random(2, r2)
    local session = {
        id = "sim_dr_" .. tostring(Now()) .. "_" .. tostring(self.simCounter),
        kind = "DEATHROLL",
        isSimulated = true,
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
    -- Forever confirms disenchant rolls with their own event; Era has no such event
    pcall(eventFrame.RegisterEvent, eventFrame, "CONFIRM_DISENCHANT_ROLL")

    eventFrame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, arg4, arg5)
        -- values the client hides from addons must never be compared or matched
        arg1, arg2, arg3, arg4, arg5 = SafeRead(arg1), SafeRead(arg2), SafeRead(arg3), SafeRead(arg4), SafeRead(arg5)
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
            if Addon.RollStageUI then Addon.RollStageUI:SetCombatState(nil) end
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
        elseif event == "CONFIRM_LOOT_ROLL" or event == "CONFIRM_DISENCHANT_ROLL" then
            RollEngine:OnConfirmLootRoll(arg1, arg2)
        elseif event == "CHAT_MSG_LOOT" then
            RollEngine:OnChatMsgLoot(arg1)
        elseif event == "CHAT_MSG_SYSTEM" then
            RollEngine:OnChatMsgSystem(arg1)
        elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
            -- InCombatLockdown() still reports false while PLAYER_REGEN_DISABLED fires: take the state from the event
            if Addon.History and event == "PLAYER_REGEN_DISABLED" then
                Addon.History:OnCombatStart()
            end
            if Addon.RollStageUI then
                Addon.RollStageUI:SetCombatState(event == "PLAYER_REGEN_DISABLED")
            end
        end
    end)
end
