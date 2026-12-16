local _, Addon = ...

local tinsert, tremove, sort, concat = table.insert, table.remove, table.sort, table.concat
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

-- The last roll events with the reason behind them ("/fr trace"). A card that does not appear cannot be explained by
-- guessing, and the switches that decide it are read at the moment of the roll.
RollEngine.trace = {}
local TRACE_MAX = 60
function RollEngine:Trace(text)
    local t = self.trace
    t[#t + 1] = (GetTime and format("%6.1f  ", GetTime()) or "") .. tostring(text)
    while #t > TRACE_MAX do
        tremove(t, 1)
    end
end

function RollEngine:ClearTrace()
    self.trace = {}
end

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
    -- there is no event for an instance reset: the client only says it in the system chat
    PATTERNS.INSTANCE_RESET = CompileGlobalString(INSTANCE_RESET_SUCCESS)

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

local function FindSessionByItemLink(itemLink, lootID)
    if not itemLink then
        return nil
    end
    local targetID = Addon:GetItemIDFromLink(itemLink)

    -- Era: the |HlootHistory:rollID| link names the roll exactly (two identical items stay apart).
    -- On Forever the number is the encounter id and says nothing about the roll.
    if lootID and Addon.LootSource and not Addon.LootSource:IsForever() then
        for i = #RollEngine.recentItemSessions, 1, -1 do
            local s = RollEngine.recentItemSessions[i]
            if s.rollID == lootID and not s.isSimulated and (s.itemLink == itemLink or (targetID and s.itemID == targetID))
                and (Now() - (s.startedAt or 0)) < 180 then
                return s
            end
        end
    end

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
        session.myChoice = p.rollType
        Addon:PlayRollSound("ROLL", true)
        if Addon.RollStageUI then
            Addon.RollStageUI:UpdateCard(session, p.rollValue)
        end
        return
    end

    if RollOnLoot then
        if session then
            session.myChoice = ({ [1] = "NEED", [2] = "GREED", [3] = "DE", [0] = "PASS" })[rollChoice]
        end
        RollOnLoot(rollID, rollChoice)
        Addon:PlayRollSound("ROLL", true)
    end
end

-- what history and badges were last built from: a change means the entry and the counters are stale
local function ParticipantSignature(session)
    local parts = {}
    for i, p in ipairs(session.participants or {}) do
        parts[i] = (p.name or "") .. ":" .. tostring(p.rollType) .. ":" .. tostring(p.rollValue) .. ":" .. (p.isWinner and "w" or "")
    end
    sort(parts)
    return concat(parts, "|") .. "#" .. tostring(session.winner) .. tostring(session.outcome)
end

-- A settled roll got new participant data (late chat lines, the history API after the WON line).
-- History entry, counters and card follow; no sound, no second settle, nothing is counted twice
-- (RecordItemRoll overwrites its entry, RecordItemRollResult takes back its earlier contribution).
function RollEngine:RefreshSettled(session)
    if not session or not session.settled or session.isSimulated then
        return
    end
    local sig = ParticipantSignature(session)
    if sig == session.recordedSig then
        return
    end
    session.recordedSig = sig
    if Addon.RollStageUI then
        Addon.RollStageUI:UpdateCard(session, nil)
    end
    if Addon.History then
        Addon.History:RecordItemRoll(session)
    end
    if Addon.PartyTracker then
        Addon.PartyTracker:RecordItemRollResult(session)
    end
end

-- Settles a roll. `inferred` marks a guess made without a result line; a real result may replace it
-- later (an "all passed" guess can turn into a win, a guessed winner into the real one).
-- `fromAPI`: the result comes from the loot history API. It wins over chat lines (also over a guess)
-- and an identical result that arrives twice changes nothing.
function RollEngine:SettleItemSession(session, outcome, winnerName, winType, winRoll, inferred, fromAPI)
    if not session then
        return
    end
    if not session.settled then
        self:Trace(format("settle %s -> %s (%s)", tostring(session.id), tostring(outcome),
            fromAPI and "loot history" or (inferred and "guess" or "chat line")))
    end
    if session.settled then
        if session.settledByAPI and not fromAPI then
            self:RefreshSettled(session)
            return
        end
        local replacesGuess = session.inferred and not inferred
        local passedToWon = session.outcome == "ALL_PASSED" and outcome == "WON"
        local apiDiffers = false
        if fromAPI then
            local sameWinner = (session.winner == nil and winnerName == nil)
                or (session.winner ~= nil and winnerName ~= nil and Addon:NormalizePlayerKey(session.winner) == Addon:NormalizePlayerKey(winnerName))
            apiDiffers = session.inferred or session.outcome ~= (outcome or "WON") or not sameWinner
                or (winRoll ~= nil and session.winRoll ~= winRoll)
            if not apiDiffers then
                session.settledByAPI = true
            end
        end
        if not (replacesGuess or passedToWon or apiDiffers) then
            self:RefreshSettled(session)
            return
        end
    end
    session.settledByAPI = fromAPI and true or nil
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
        if Addon.Speech then Addon.Speech:Win(session) end -- Q9 (off by default)
    elseif not isMyWin and session.winner and not session.winSoundPlayed and Addon:GetConfig().winEffectOthers then
        session.winSoundPlayed = true -- 6b: the option "also for the wins of others" has the tone as well (default: only yours)
        Addon:PlayRollSound("WIN", false)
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
    session.recordedSig = ParticipantSignature(session)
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

-- ids of the open (unsettled) real rolls, ascending
function RollEngine:ListOpenRolls()
    local ids = {}
    for rollID, session in pairs(self.activeItemRolls) do
        if not session.settled and not session.isSimulated then
            ids[#ids + 1] = rollID
        end
    end
    sort(ids)
    return ids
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

-- rollTime: milliseconds left; totalTime (only when a roll is picked up again after /reload): full duration
function RollEngine:OnStartLootRoll(rollID, rollTime, totalTime)
    if type(rollID) ~= "number" then
        return
    end
    if type(rollTime) ~= "number" then
        rollTime = nil
    end
    if type(totalTime) ~= "number" or totalTime < (rollTime or 0) then
        totalTime = rollTime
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
        rollTime = (totalTime or 60000) / 1000,
        startedAt = Now(),
        expiresAt = (GetTime and GetTime() or 0) + ((rollTime or 60000) / 1000),
        restored = totalTime ~= nil and totalTime ~= rollTime or nil,
        itemLink = itemLink or ("[" .. (name or "Item") .. "]"),
        itemName = name or "Unknown Item",
        itemID = Addon:GetItemIDFromLink(itemLink),
        texture = texture or "Interface\\Icons\\INV_Misc_QuestionMark",
        count = count or 1,
        quality = quality or 1,
        qualityKnown = quality ~= nil or nil, -- F3: a guess of "1" is no reason to suggest Pass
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

    -- E2/E3: how this roll is shown is decided once, when it opens; a later change of the setting affects new
    -- rolls only, so an open roll never loses the way to answer it
    local mode = Addon:GetContextMode()
    session.ctxMode = mode
    session.noCard = mode == "BLIZZARD" or nil
    session.compactRow = (mode == "COMPACT" or (session.quality or 1) < (cfg.minCardQuality or 0)) or nil

    -- C14: an item of the wish list always gets a full card (never a slim row) and the top place; C15 / F3: hints
    session.wishSource = (not session.isSimulated and session.itemID and Addon.Wishlist and Addon.Wishlist:WishSource(session.itemID)) or nil
    session.wish = session.wishSource and true or nil
    if session.wish and not session.noCard then session.compactRow = nil end
    if Addon.ItemRules then Addon.ItemRules:Evaluate(session) end
    -- C12: who reserved the item is a hint on the card. When the player is one of them the card is a full one (like the
    -- wish list); without a card (Blizzard mode, another addon's window) the chat says it, only to the player
    local srInfo = (not session.isSimulated and session.itemID and Addon.SoftRes) and Addon.SoftRes:CardInfo(session.itemID) or nil
    if srInfo and srInfo.own and not session.noCard then session.compactRow = nil end

    -- the result belongs to the run the item dropped in, also when the player has left the instance by then
    session.run = Addon.History and Addon.History:EnsureActiveRun() or nil

    self.activeItemRolls[rollID] = session
    tinsert(self.recentItemSessions, session)
    while #self.recentItemSessions > 25 do
        tremove(self.recentItemSessions, 1)
    end

    if Addon.RollStageUI then
        Addon.RollStageUI:ShowCard(session)
    end
    -- why a card is on screen or not, with the switches read right now
    self:Trace(format("roll %s item %s \"%s\" ctx=%s mode=%s %s card=%s blizzard=%s", tostring(rollID),
        tostring(session.itemID), tostring(session.itemName), tostring(Addon:GetContext()), tostring(mode),
        session.noCard and "noCard" or (session.compactRow and "row" or "full"),
        (Addon.RollStageUI and Addon.RollStageUI:OffersRollButtons(session.id)) and "yes" or "no",
        tostring(Addon:ShouldReplaceBlizzardRollFrames())))
    if srInfo then
        Addon.SoftRes:WarnIfOld()
        if srInfo.own and not session.restored and (session.noCard or Addon:ItemCardsSuppressed()) then
            Addon:Print(Addon:L("SR_HINT_NOCARD", session.itemLink))
        end
    end
    if session.wish then
        if not session.restored then
            Addon:PlayRollSound("WISH", true) -- its own tone instead of the "new roll" tone
            -- no card here (Blizzard mode, another addon's window): a hint in the chat window, only for the player
            if session.noCard or Addon:ItemCardsSuppressed() then
                Addon:Print(Addon:L("WISH_HINT", session.itemLink))
            end
        end
    else
        -- an epic or legendary item has a tone of its own, under the same switch as the "new roll" tone
        local epic = (session.quality or 1) >= 4 and Addon:GetConfig().soundNewRoll and not session.restored
        Addon:PlayRollSound(epic and "EPICDROP" or "NEWROLL", true)
    end
    Addon:FlashTaskbar()

    -- Safe fallback cleanup only well after the roll timer expires; what it saves is a guess
    if C_Timer and C_Timer.After then
        C_Timer.After(((rollTime or 60000) / 1000) + 20, function()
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

-- After /reload the client still lists the running rolls and Blizzard reopens its frames, but no
-- START_LOOT_ROLL comes again. Rolls this addon already knows (also decided ones) are left alone, so a
-- normal zone change adds nothing.
function RollEngine:RecoverOpenRolls()
    if not GetActiveLootRollIDs then
        return
    end
    local ok, ids = pcall(GetActiveLootRollIDs)
    if not ok or type(ids) ~= "table" then
        return
    end
    local restored = false
    for _, id in ipairs(ids) do
        id = SafeRead(id)
        if type(id) == "number" and not self.activeItemRolls[id] and not self:FindSessionByRollID(id) then
            local left = GetLootRollTimeLeft and GetLootRollTimeLeft(id)
            if type(left) == "number" and left > 0 then
                local total = C_Loot and C_Loot.GetLootRollDuration and C_Loot.GetLootRollDuration(id)
                -- Era has no duration call: assume the longest usual roll time, never less than what is left
                if type(total) ~= "number" then
                    total = math.max(left, 60000)
                end
                self:OnStartLootRoll(id, left, total)
                restored = true
            end
        end
    end
    if restored and Addon.LootSource then
        Addon.LootSource:Rescan() -- the history knows whether the player already chose
    end
end

-- D2: the own Need roll is known right after the click. The die starts to roll at once instead of at the
-- end of the roll; chat and history lines that report the same value change nothing afterwards.
function RollEngine:OnMainSpecNeedRoll(rollID, roll)
    if type(rollID) ~= "number" or type(roll) ~= "number" then
        return
    end
    local session = self:FindSessionByRollID(rollID)
    if not session or session.isSimulated or session.settled then
        return
    end
    local me = Addon:GetPlayerName()
    local isNew, _, p = self:ApplyRoll(session, me, "NEED", roll)
    session.localRolled = true
    session.myChoice = "NEED"
    if Addon.RollStageUI then
        Addon.RollStageUI:UpdateCard(session, isNew and roll or nil)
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

-- Records one player's roll; returns true when the value is new (sounds and the die animation follow that,
-- so a chat line and the history API reporting the same roll act once).
function RollEngine:ApplyRoll(session, player, rollType, value)
    local p = FindOrAddParticipant(session, player)
    local isNew = value ~= nil and p.rollValue ~= value
    if rollType then p.rollType = rollType end
    if value ~= nil then p.rollValue = value end
    local isMe = Addon:IsLocalPlayer(player)
    if isMe then
        session.localRolled = true
    end
    if isNew then
        if value == 100 then Addon:PlayRollSound("CRIT100", isMe) end
        if value == 1 then Addon:PlayRollSound("FAIL1", isMe) end
    end
    return isNew, isMe, p
end

-- A chat line names an item, not a roll. On Forever the loot id is the encounter id, so two rolls for the same item in
-- the same window cannot be told apart by it — and a line that lands on the wrong one either settles it or marks it as
-- "you already chose", which takes the Need/Greed/Pass buttons off a roll the player could still answer. Such a line is
-- dropped instead: the loot history API binds each drop to its own session, so nothing is lost by staying quiet here.
local function AmbiguousLine(itemLink, lootID)
    if lootID and Addon.LootSource and not Addon.LootSource:IsForever() then
        return false -- the loot id names the roll exactly
    end
    local targetID = Addon:GetItemIDFromLink(itemLink)
    if not targetID and not itemLink then
        return false
    end
    local n = 0
    for _, s in pairs(RollEngine.activeItemRolls) do
        if not s.settled and not s.isSimulated and (s.itemLink == itemLink or (targetID and s.itemID == targetID)) then
            n = n + 1
            if n > 1 then
                return true
            end
        end
    end
    return false
end

function RollEngine:HandleLootLine(entry, cap)
    local isSelf = entry.selfPlayer
    local player = isSelf and Addon:GetPlayerName() or cap.player

    -- Only the lines that would mark *me* as done are dropped: such a line keeps the Blizzard frame muted and takes the
    -- buttons off the card, so a wrong one locks the player out of a roll they could still answer. A result line that
    -- lands on the wrong roll only settles it early — that session releases its Blizzard frame again, the player can
    -- still roll, and the history keeps the entry the drops table needs.
    if isSelf and (entry.kind == "CHOICE" or entry.kind == "ROLLED") and AmbiguousLine(cap.item, cap.lootID) then
        self:Trace(format("line dropped (%s): two rolls for the same item are open, cannot tell them apart",
            tostring(entry.kind)))
        return
    end

    if entry.kind == "ALL_PASSED" then
        local session = FindSessionByItemLink(cap.item, cap.lootID)
        if session then
            self:SettleItemSession(session, "ALL_PASSED", nil, nil, nil)
        end
    elseif entry.kind == "WON" then
        local session = FindSessionByItemLink(cap.item, cap.lootID)
        if session and player then
            self:SettleItemSession(session, "WON", player, entry.rollType, cap.roll)
        end
    elseif entry.kind == "ROLLED" then
        local session = FindSessionByItemLink(cap.item, cap.lootID)
        if session and player then
            local isNew, isMe = self:ApplyRoll(session, player, entry.rollType, cap.roll)
            if session.settled then
                self:RefreshSettled(session)
            elseif Addon.RollStageUI then
                Addon.RollStageUI:UpdateCard(session, (isMe and isNew) and cap.roll or nil)
            end
        end
    elseif entry.kind == "CHOICE" then
        local session = FindSessionByItemLink(cap.item, cap.lootID)
        if session and player then
            local p = FindOrAddParticipant(session, player)
            p.rollType = entry.rollType
            if Addon:IsLocalPlayer(player) then
                session.localRolled = true
            end
            if session.settled then
                self:RefreshSettled(session)
            elseif Addon.RollStageUI then
                Addon.RollStageUI:UpdateCard(session, nil)
            end
        end
    end
end

-- Result of a roll as the loot history API reports it. entries: { name, class, rollType, roll, isWinner }.
-- The API has priority over chat lines; applying the same data again changes nothing.
function RollEngine:ApplyHistoryResult(session, entries, done, allPassed)
    if not session or session.isSimulated then
        return
    end
    local winnerEntry, animate = nil, nil
    for _, e in ipairs(entries) do
        if e.name and e.name ~= "" and (e.rollType or e.roll) then
            local isNew, isMe, p = self:ApplyRoll(session, e.name, e.rollType, e.roll)
            if e.class and not p.classFile then p.classFile = e.class end
            if isMe and isNew and not session.settled then animate = e.roll end
        end
        if e.isWinner then winnerEntry = e end
    end
    if winnerEntry then
        self:SettleItemSession(session, "WON", winnerEntry.name, winnerEntry.rollType, winnerEntry.roll, nil, true)
    elseif done and allPassed then
        self:SettleItemSession(session, "ALL_PASSED", nil, nil, nil, nil, true)
    elseif session.settled then
        self:RefreshSettled(session)
    elseif Addon.RollStageUI then
        Addon.RollStageUI:UpdateCard(session, animate)
    end
end

function RollEngine:HasOpenRolls()
    for _, session in pairs(self.activeItemRolls) do
        if not session.settled and not session.isSimulated then
            return true
        end
    end
    return false
end

function RollEngine:OnChatMsgLoot(msg)
    msg = SafeRead(msg)
    if type(msg) ~= "string" then
        return
    end
    -- a roll that was opened here still gets its result when the player has left or switched the place off meanwhile
    local allowed = Addon:IsContextAllowed()
    if not allowed and not self:HasOpenRolls() then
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

    if not allowed then
        return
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

-- C9a: who won a /roll group. The highest roll wins; when several players share it, only those players roll again
-- (a tie-break round, repeated while it ties) and nobody else counts. Returns the winner's name, or nil and the open
-- tie-break { round, players, pending, pendingKeys } while somebody still has to roll. The winner's roll is the third
-- value. keyOf (optional) names a roll's player: the raid roll (C10) tells same-named players of two realms apart.
function RollEngine.ResolveGroup(group, keyOf)
    local rolls = group.rolls or {}
    local function key(r) return keyOf and keyOf(r) or Addon:NormalizePlayerKey(r.player) end
    local bestVal
    for _, r in ipairs(rolls) do
        if not r.tie and not r.ignored and (not bestVal or r.value > bestVal) then bestVal = r.value end
    end
    if not bestVal then return nil end
    local contenders, seen = {}, {}
    for _, r in ipairs(rolls) do
        if not r.tie and not r.ignored and r.value == bestVal and not seen[key(r)] then
            seen[key(r)] = true
            contenders[#contenders + 1] = r
        end
    end
    local round = 0
    while #contenders >= 2 do
        round = round + 1
        local inSet = {}
        for _, c in ipairs(contenders) do inSet[key(c)] = true end
        local got, top = {}, nil
        for _, r in ipairs(rolls) do
            if r.tie == round and not r.ignored and inSet[key(r)] and not got[key(r)] then
                got[key(r)] = r
                if not top or r.value > top then top = r.value end
            end
        end
        local players, pending, pendingKeys = {}, {}, {}
        for _, c in ipairs(contenders) do
            players[#players + 1] = c.player
            if not got[key(c)] then
                pending[#pending + 1] = c.player
                pendingKeys[#pendingKeys + 1] = key(c)
            end
        end
        if #pending > 0 then
            return nil, { round = round, players = players, pending = pending, pendingKeys = pendingKeys, rolls = contenders }
        end
        local nextRound = {}
        for _, c in ipairs(contenders) do
            if got[key(c)].value == top then nextRound[#nextRound + 1] = got[key(c)] end
        end
        contenders = nextRound
    end
    return contenders[1] and contenders[1].player or nil, nil, contenders[1]
end

-- C5: the duel's two players, nobody else
local function DuelKeys(dr)
    return Addon:NormalizePlayerKey(Addon:GetPlayerName()), Addon:NormalizePlayerKey(dr.opponent or "")
end

function RollEngine:IsMyDuelTurn(dr)
    if not dr or not (dr.duel or dr.localIn) or dr.finished or dr.aborted then return false end
    local last = dr.rolls[#dr.rolls]
    if not last then return true end
    return not Addon:IsLocalPlayer(last.player)
end

-- Only the two players of a chain take turns: nobody answers their own roll, nobody else joins in
local function CanContinueDeathroll(dr, player, full)
    -- C9b: a tournament duel: exactly its two players (told apart like the raid roll does), one after the other
    if dr.pairKeys then
        local id = Addon.RaidRoll.IdentityKey(player, full)
        if id ~= dr.pairKeys[1] and id ~= dr.pairKeys[2] then return false end
        local lastRoll = dr.rolls[#dr.rolls]
        return not (lastRoll and Addon.RaidRoll.IdentityKey(lastRoll.player, lastRoll.full) == id)
    end
    local key = Addon:NormalizePlayerKey(player)
    if dr.duel then
        local me, op = DuelKeys(dr)
        -- Forever: only the first name was typed. The first player with that name who answers is the opponent.
        if Addon.GetSurnameSeparator() and not op:find(" ", 1, true) and key ~= me and key:match("^%S+") == op then
            dr.opponent, op = player, key
        end
        if key ~= me and key ~= op then return false end
        local lastRoll = dr.rolls[#dr.rolls]
        return not (lastRoll and Addon:NormalizePlayerKey(lastRoll.player) == key)
    end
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
-- the list of chains is short; a running duel is never pushed out by other people's rolls
local function TrimDeathrolls(list)
    local i = 1
    while #list > 10 and i <= #list do
        if (list[i].duel or list[i].pairKeys) and not list[i].finished then i = i + 1 else tremove(list, i) end
    end
end

local function ScheduleDeathrollTimeout(dr)
    if not C_Timer or not C_Timer.After then
        return
    end
    local token = (dr.timeoutToken or 0) + 1
    dr.timeoutToken = token
    C_Timer.After((dr.timeoutSec or Addon:GetConfig().deathrollTimeoutSec or 90) + 1, function()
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
        if dr.tourney and Addon.Tournament then Addon.Tournament:OnChainTimeout(dr) end -- C9b: the leader decides
    end)
end

function RollEngine:OnChatMsgSystem(msg)
    msg = SafeRead(msg)
    if type(msg) ~= "string" then
        return
    end
    if PATTERNS.INSTANCE_RESET then
        local reset = MatchCompiled(PATTERNS.INSTANCE_RESET, msg)
        if reset and reset[1] then
            if Addon.History then Addon.History:OnInstanceReset(reset[1]) end
            return
        end
    end
    -- a raid roll that runs is counted to its end, also when the place the player is in now is switched off
    local raid, allowed = Addon.RaidRoll, Addon:IsContextAllowed()
    if not (allowed or (raid and raid:IsOpen(raid.active))) or not PATTERNS.RANDOM_ROLL then
        return
    end
    local m = MatchCompiled(PATTERNS.RANDOM_ROLL, msg)
    if not m or #m < 4 then
        return
    end

    local player = Addon:StripRealm(m[1])
    local fullName = m[1]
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

    -- C10: while a raid roll runs, the rolls of the group in its two ranges belong to it and to nothing else. A chain with
    -- the same limit cannot take them (RaidRoll keeps duels with such a limit from starting meanwhile).
    if raid and raid:OnRoll(true, player, fullName, value, minVal, maxVal, classFile, isOwn) then
        return
    end
    if not allowed then
        if raid then raid:OnRoll(false, player, fullName, value, minVal, maxVal, classFile, isOwn) end
        return
    end

    -- Check if this continues an active Deathroll chain (minVal == 1 and maxVal == lastValue)
    if cfg.showDeathrolls and minVal == 1 then
        -- a duel is asked first: its two players' rolls belong to it even when another chain has the same limit
        -- (C9b: a tournament duel is asked with them: it has exactly two players as well)
        local order = {}
        for i = #self.activeDeathrolls, 1, -1 do
            local c = self.activeDeathrolls[i]
            if c.duel or c.pairKeys then order[#order + 1] = c end
        end
        for i = #self.activeDeathrolls, 1, -1 do
            local c = self.activeDeathrolls[i]
            if not (c.duel or c.pairKeys) then order[#order + 1] = c end
        end
        for _, dr in ipairs(order) do
            if not dr.finished and (now - (dr.updatedAt or 0)) <= (dr.timeoutSec or cfg.deathrollTimeoutSec or 90) and dr.nextMax == maxVal and CanContinueDeathroll(dr, player, fullName) then
                dr.updatedAt = now
                tinsert(dr.rolls, {
                    player = player,
                    full = fullName,
                    classFile = classFile,
                    value = value,
                    minVal = minVal,
                    maxVal = maxVal,
                    timestamp = now,
                })
                dr.nextMax = value
                if isOwn then dr.rollPendingUntil = nil end
                if value == 1 then
                    dr.finished = true
                    dr.loser = player
                    -- Winner is the previous roller if available
                    if #dr.rolls >= 2 then
                        dr.winner = dr.rolls[#dr.rolls - 1].player
                    elseif dr.duel then
                        dr.winner = Addon:IsLocalPlayer(player) and dr.opponent or Addon:GetPlayerName()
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
                if dr.tourney and Addon.Tournament then Addon.Tournament:OnChain(dr) end -- C9b: the duel of a tournament
                return
            end
        end
    end

    -- C10: rolls that came too late for a raid roll are marked there and nowhere else (a chain had its turn above)
    if raid and raid:OnRoll(false, player, fullName, value, minVal, maxVal, classFile, isOwn) then
        return
    end

    -- Also group standard /roll (e.g. 1-100) within 20 seconds
    if not cfg.showCustomRolls and not cfg.showDeathrolls then
        return
    end

    -- A /roll group is over when its round is over: a repeated roll of a player who already rolled in a group of at least
    -- two players (and who is not one of the tied players answering a tie-break) opens the next round instead of joining
    -- the old group. Without that the old group stayed open for the whole window, so every roll of the second round
    -- joined it and was marked "ignored".
    local window = cfg.customRollWindow or 20
    local playerKey = Addon:NormalizePlayerKey(player)
    for i = #self.activeCustomGroups, 1, -1 do
        local g = self.activeCustomGroups[i]
        if not g.finished and (now - (g.updatedAt or 0)) > window then
            tremove(self.activeCustomGroups, i) -- out of its window: that round is over and takes no more rolls
        end
    end
    local targetGroup, openTie, tieRoll = nil, nil, false
    for i = #self.activeCustomGroups, 1, -1 do
        local g = self.activeCustomGroups[i]
        if not g.finished and g.minVal == minVal and g.maxVal == maxVal then
            local _, tie = RollEngine.ResolveGroup(g)
            local already, others = false, false
            for _, r in ipairs(g.rolls) do
                if Addon:NormalizePlayerKey(r.player) == playerKey then already = true else others = true end
            end
            if tie then
                for _, p in ipairs(tie.pending) do
                    if Addon:NormalizePlayerKey(p) == playerKey then tieRoll = true break end
                end
            end
            -- while a tie-break runs the group takes every roll (the tied players answer, everybody else is marked).
            -- A repeat in a round of at least two players is the start of the next round; a player who rolls twice in a
            -- round nobody else joined yet is still the repeated roll it always was.
            if tie or not (already and others) then
                targetGroup, openTie = g, tie
            else
                g.finished = true -- that round is over and nothing is left to answer: a new one starts here
                tremove(self.activeCustomGroups, i)
            end
            break
        end
    end

    if not targetGroup then
        targetGroup = {
            id = Addon:NextId("custom"),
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
    -- the first roll of every player counts. Rolling again counts only as a tie-break roll of a tied player (C9a);
    -- every other repeated roll is kept and shown, but ignored
    local newRoll = {
        player = player,
        full = fullName,
        classFile = classFile,
        value = value,
        minVal = minVal,
        maxVal = maxVal,
        timestamp = now,
    }
    if tieRoll then
        newRoll.tie = openTie.round
    else
        for _, r in ipairs(targetGroup.rolls) do
            if Addon:NormalizePlayerKey(r.player) == playerKey then newRoll.ignored = true break end
        end
    end
    tinsert(targetGroup.rolls, newRoll)
    targetGroup.winner, targetGroup.tie = RollEngine.ResolveGroup(targetGroup)

    -- A roll can open a Deathroll if it narrows the range (a roll of the full maximum gives the next
    -- player nothing to answer: /roll 100 after a 100 is a group roll, not a duel)
    if cfg.showDeathrolls and minVal == 1 and maxVal >= (cfg.deathrollMinMax or 100) and value > 1 and value < maxVal then
        local drSeed = {
            id = Addon:NextId("dr"),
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
                    full = fullName,
                    classFile = classFile,
                    value = value,
                    minVal = minVal,
                    maxVal = maxVal,
                    timestamp = now,
                },
            },
        }
        tinsert(self.activeDeathrolls, drSeed)
        TrimDeathrolls(self.activeDeathrolls)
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

-- ---------------------------------------------------------------------------------------------------
-- C5: duel. /fr duel [max] [stake] [name]: a Deathroll between you and one named player. The card has a
-- button "Roll 1-N" that rolls exactly when it is your turn. The stake is a note between the two players only.
-- ---------------------------------------------------------------------------------------------------
function RollEngine:StartDuel(maxVal, stake, opponent)
    maxVal = math.floor(tonumber(maxVal) or 0)
    if maxVal < 2 or maxVal > 1000000 then return false, "RANGE" end
    if type(opponent) ~= "string" or opponent == "" then return false, "NONAME" end
    opponent = Addon:StripRealm(opponent)
    if Addon:IsLocalPlayer(opponent) then return false, "SELF" end
    if not Addon:GetConfig().showDeathrolls then return false, "OFF" end
    for _, dr in ipairs(self.activeDeathrolls) do
        if dr.duel and not dr.finished then return false, "BUSY" end
    end
    if Addon.RaidRoll and Addon.RaidRoll:BlocksLimit(maxVal) then return false, "RAID" end
    local now = Now()
    local dr = {
        id = Addon:NextId("dr"),
        kind = "DEATHROLL",
        duel = true,
        opponent = opponent,
        bet = math.floor(tonumber(stake) or 0),
        minVal = 1,
        maxVal = maxVal,
        nextMax = maxVal,
        startedAt = now,
        updatedAt = now,
        finished = false,
        rolls = {},
    }
    tinsert(self.activeDeathrolls, dr)
    TrimDeathrolls(self.activeDeathrolls)
    ScheduleDeathrollTimeout(dr)
    if Addon.RollStageUI then Addon.RollStageUI:ShowCard(dr, nil) end
    return true
end

-- C9b: the chain of the tournament's current duel. The tournament decides about its end, never a closed card.
function RollEngine:AddChain(dr)
    tinsert(self.activeDeathrolls, dr)
    TrimDeathrolls(self.activeDeathrolls)
    ScheduleDeathrollTimeout(dr)
    if Addon.RollStageUI then Addon.RollStageUI:ShowCard(dr, nil) end
end

function RollEngine:FindChain(id)
    for _, dr in ipairs(self.activeDeathrolls) do
        if dr.id == id then return dr end
    end
    return nil
end

-- the leader's decision (restart, walkover, end of the tournament): the chain ends without a result
function RollEngine:EndChain(dr)
    if not dr or dr.finished then return end
    dr.finished, dr.aborted = true, true
    dr.timeoutToken = (dr.timeoutToken or 0) + 1
    if #dr.rolls > 0 and Addon.History then Addon.History:RecordCustomRollSession(dr) end
    if Addon.RollStageUI then
        Addon.RollStageUI:UpdateCard(dr, nil)
        Addon.RollStageUI:ScheduleAutoHide(dr.id)
    end
end

-- closing the card of a running duel ends it without a result
function RollEngine:CancelDuel(dr)
    if not dr or not dr.duel or dr.finished then return end
    dr.finished, dr.aborted = true, true
    if #dr.rolls > 0 and Addon.History then Addon.History:RecordCustomRollSession(dr) end
end

-- the button: exactly one RandomRoll per click, only on your turn, with the current upper limit. Called from the
-- button's OnClick and nowhere else.
function RollEngine:DuelRoll(dr)
    if not dr or not (dr.duel or dr.localIn) or not self:IsMyDuelTurn(dr) then return false end
    if dr.rollPendingUntil and GetTime() < dr.rollPendingUntil then return false end
    local limit = dr.nextMax or dr.maxVal
    if not RandomRoll or limit < 2 then return false end
    -- C10: a /roll 1-100 or 1-99 now would be a roll of the raid round, not of the duel
    if Addon.RaidRoll and Addon.RaidRoll:BlocksLimit(limit) then
        Addon:Print(Addon:L("DUEL_ERR_RAID"))
        return false
    end
    dr.rollPendingUntil = GetTime() + 3 -- the answer in the chat frees the button again (or three seconds)
    RandomRoll(1, limit)
    return true
end

-- Solo Simulators for testing layout, animations & history
-- forceWin (the look preview): the player's roll beats the others'. Nothing is ever rolled for real here:
-- no RandomRoll, no chat, no history entry (isSimulated).
function RollEngine:SimulateItemRoll(forceWin)
    self.simCounter = self.simCounter + 1
    local simID = 900000 + self.simCounter
    local sampleItems = {
        { name = "Hand of Justice", link = "|cffa335ee|Hitem:11815::::::::60:::::::|h[Hand of Justice]|h|r", quality = 4, tex = "Interface\\Icons\\INV_Jewelry_Talisman_01" },
        { name = "Truestrike Shoulders", link = "|cff0070dd|Hitem:12927::::::::60:::::::|h[Truestrike Shoulders]|h|r", quality = 3, tex = "Interface\\Icons\\INV_Shoulder_10" },
        { name = "Felcloth Gloves", link = "|cff1eff00|Hitem:18407::::::::60:::::::|h[Felcloth Gloves]|h|r", quality = 2, tex = "Interface\\Icons\\INV_Gauntlets_19" },
    }
    -- the preview shows the epic one, so that its word and light can be seen
    local pick = forceWin and sampleItems[1] or sampleItems[((self.simCounter - 1) % #sampleItems) + 1]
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
            { name = "Tharok", classFile = "WARRIOR", rollType = "NEED", rollValue = forceWin and math.random(30, 70) or math.random(40, 88), isWinner = false },
            { name = "Lyra", classFile = "PRIEST", rollType = "GREED", rollValue = forceWin and math.random(20, 65) or math.random(20, 95), isWinner = false },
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
                    rollValue = forceWin and math.random(80, 99) or math.random(75, 100),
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
    return session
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
    eventFrame:RegisterEvent("PLAYER_LOGIN")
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
    eventFrame:RegisterEvent("PLAYER_LOGOUT")
    -- C15: item data that was requested has arrived (both events exist in both clients)
    pcall(eventFrame.RegisterEvent, eventFrame, "GET_ITEM_INFO_RECEIVED")
    pcall(eventFrame.RegisterEvent, eventFrame, "ITEM_DATA_LOAD_RESULT")
    -- Forever confirms disenchant rolls with their own event; Era has no such event
    pcall(eventFrame.RegisterEvent, eventFrame, "CONFIRM_DISENCHANT_ROLL")
    -- Forever hands over the own Need roll right after the click (rollID, roll, isWinning); Era has no such event
    pcall(eventFrame.RegisterEvent, eventFrame, "MAIN_SPEC_NEED_ROLL")

    eventFrame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, arg4, arg5)
        -- values the client hides from addons must never be compared or matched
        arg1, arg2, arg3, arg4, arg5 = SafeRead(arg1), SafeRead(arg2), SafeRead(arg3), SafeRead(arg4), SafeRead(arg5)
        if event == "ADDON_LOADED" and arg1 == Addon.name then
            Addon:EnsureDB()
            Addon:RebuildRosterIndex()
            Addon:MigrateDB() -- postponed to PLAYER_LOGIN while the own name is not available yet
            InitPatterns()
            Addon:ApplyBlizzardRollFrameVisibility()
            if Addon.History then Addon.History:EnsureActiveRun() end
            if Addon.RaidRoll then Addon.RaidRoll:Initialize() end
            if Addon.MasterLoot then Addon.MasterLoot:Initialize() end -- C11: the loot window and the result of an award
            if Addon.Tournament then Addon.Tournament:Initialize() end -- C9b: a tournament that runs survives the /reload
            if Addon.PartyTracker then Addon.PartyTracker:Initialize() end
            if Addon.RollStageUI then Addon.RollStageUI:Initialize() end
            -- D7: the options and the history window are built when they are opened for the first time
            if Addon.LootSource then Addon.LootSource:Initialize() end
        elseif event == "ADDON_LOADED" then
            -- 6a: Blizzard's Edit Mode may come after ours; its open/close is only observed
            if arg1 == "Blizzard_EditMode" and Addon.EditMode then Addon.EditMode:Watch() end
        elseif event == "PLAYER_LOGIN" then
            Addon:RebuildRosterIndex()
            Addon:MigrateDB()
        elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
            Addon:RebuildRosterIndex()
            Addon:MigrateDB()
            Addon:ApplyBlizzardRollFrameVisibility()
            if Addon.History then Addon.History:OnZoneOrInstanceChanged() end
            if Addon.PartyTracker then Addon.PartyTracker:OnGroupRosterUpdate() end
            if Addon.Notes then Addon.Notes:OnRosterUpdate() end
            if Addon.RollStageUI then Addon.RollStageUI:SetCombatState(nil) end
            if Addon.EditMode then Addon.EditMode:Watch() end
            RollEngine:RecoverOpenRolls()
            if Addon.Tournament then Addon.Tournament:OnEnterWorld() end -- C9b: its current duel is taken up again
            if Addon.MaybeAskRollOwner then Addon:MaybeAskRollOwner() end
            if Addon.Achievements then Addon.Achievements:OnEnterWorld() end -- C8: old history is entered silently
        elseif event == "PLAYER_LOGOUT" then
            if Addon.Achievements then Addon.Achievements:OnLogout() end -- C8: also sent by /reload
        elseif event == "GROUP_ROSTER_UPDATE" then
            Addon:RebuildRosterIndex()
            Addon:ApplyBlizzardRollFrameVisibility()
            if Addon.History then
                Addon.History:UpdateRunRoster(Addon.History:EnsureActiveRun())
            end
            if Addon.PartyTracker then Addon.PartyTracker:OnGroupRosterUpdate() end
            if Addon.Notes then Addon.Notes:OnRosterUpdate() end
            if Addon.RaidRoll then Addon.RaidRoll:OnGroupChanged() end
            if Addon.MasterLoot then Addon.MasterLoot:OnGroupChanged() end -- C11: the winner may have left
            if Addon.Tournament then Addon.Tournament:OnGroupChanged() end -- C9b
            if Addon.SoftRes then Addon.SoftRes:OnGroupChanged() end -- C12: the names are matched against the new group
        elseif event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" then
            if Addon.ItemRules and type(arg1) == "number" then Addon.ItemRules:OnItemInfo(arg1) end
        elseif event == "ENCOUNTER_END" then
            if Addon.History then
                Addon.History:OnEncounterEnd(arg2, arg5 == 1)
            end
        elseif event == "START_LOOT_ROLL" then
            if Addon.Achievements then Addon.Achievements:Interrupt() end -- C8: a toast makes room for the roll
            RollEngine:OnStartLootRoll(arg1, arg2)
        elseif event == "CANCEL_LOOT_ROLL" then
            RollEngine:OnCancelLootRoll(arg1)
        elseif event == "MAIN_SPEC_NEED_ROLL" then
            RollEngine:OnMainSpecNeedRoll(arg1, arg2)
        elseif event == "CONFIRM_LOOT_ROLL" or event == "CONFIRM_DISENCHANT_ROLL" then
            RollEngine:OnConfirmLootRoll(arg1, arg2)
        elseif event == "CHAT_MSG_LOOT" then
            RollEngine:OnChatMsgLoot(arg1)
        elseif event == "CHAT_MSG_SYSTEM" then
            RollEngine:OnChatMsgSystem(arg1)
        elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
            -- InCombatLockdown() still reports false while PLAYER_REGEN_DISABLED fires: take the state from the event
            if event == "PLAYER_REGEN_DISABLED" then
                -- a text field that still holds the keyboard would swallow every key of the fight: abilities, movement,
                -- everything. Give it back before anything else happens.
                if Addon.DropFocusAll then Addon:DropFocusAll() end
            end
            if Addon.History and event == "PLAYER_REGEN_DISABLED" then
                Addon.History:OnCombatStart()
            end
            if Addon.RollStageUI then
                Addon.RollStageUI:SetCombatState(event == "PLAYER_REGEN_DISABLED")
            end
            if Addon.Achievements then Addon.Achievements:OnCombat(event == "PLAYER_REGEN_DISABLED") end -- C8: toasts wait
        end
    end)
end
