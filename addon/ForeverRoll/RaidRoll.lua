local _, Addon = ...

-- C10: the raid roll. /fr raid [item] [seconds] opens ONE round: /roll 1-100 is Main spec, /roll 1-99 is Off spec.
--   * Main spec beats Off spec whatever the numbers are; the first roll of every player counts (also when the same
--     player rolls in the other spec afterwards), every other roll is shown and marked, but does not count
--   * only members of the group count (the own character included); other ranges (1-50 ...) are not part of the round
--   * rolls after the end are marked as too late; a tie at the top (inside one spec) is settled by the tied players
--     only, with the tie-break logic of the /roll groups (RollEngine.ResolveGroup)
--   * the announcement and the result go into the group chat only on a click of the button on the card (GroupChat)
--   * while the round runs, rolls in the two ranges belong to it: duels cannot start with such a limit meanwhile
--   * C12: an item that came as a link with an id and is on the soft reserve list limits the round to the players who
--     reserved it. The list is taken once, when the round starts (s.sr); other rolls are shown and marked "not reserved"
--   * C11: a finished round with a winner goes onto the award list (MasterLoot.lua); the master looter's card may offer "give to <winner>"
-- The round ends by a timer of its own (never by the card), so closing or hiding the card changes nothing in the count.
local ipairs, type, tostring, tonumber = ipairs, type, tostring, tonumber
local tinsert, sort, concat = table.insert, table.sort, table.concat
local floor, ceil, max = math.floor, math.ceil, math.max
local strlower = string.lower

local RaidRoll = { active = nil }
Addon.RaidRoll = RaidRoll

local DEFAULT_SECONDS, MIN_SECONDS, MAX_SECONDS = 15, 5, 120
local LATE_GRACE = 8       -- seconds after the end in which a roll in the two ranges is still marked as too late
local MAX_ITEM_BYTES = 80  -- an item text typed in
local MAX_LINK_BYTES = 200
local MAIN_MAX, OFF_MAX = 100, 99
local SPECS = { "MAIN", "OFF" } -- the order is the rank: Main spec first
RaidRoll.DEFAULT_SECONDS, RaidRoll.MIN_SECONDS, RaidRoll.MAX_SECONDS = DEFAULT_SECONDS, MIN_SECONDS, MAX_SECONDS
RaidRoll.TOP_ROWS = 5

local function Now() return time and time() or 0 end
local function GT() return GetTime and GetTime() or 0 end

-- ---------------------------------------------------------------------------------------------------
-- who is a player: the identity of a chat line and of a group member
-- ---------------------------------------------------------------------------------------------------
-- Forever: the full name. Era: the name and the realm when it is another one than the own, so that "Mira" and
-- "Mira-Razorfen" are two players. The chat writes a realm without blanks, the unit functions may not.
local function RealmKey(name, realm)
    realm = type(realm) == "string" and realm:gsub("%s", "") or ""
    local own = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or ""
    if realm == "" or strlower(realm) == strlower((tostring(own):gsub("%s", ""))) then return Addon:NormalizePlayerKey(name) end
    return strlower(name .. "-" .. realm)
end

local function IdentityKey(name, full)
    if Addon.GetSurnameSeparator() or type(full) ~= "string" then return Addon:NormalizePlayerKey(name) end
    return RealmKey(name, full:match("%-(.+)$"))
end

local function UnitKey(unit)
    if not (UnitExists and UnitExists(unit)) then return nil end
    if Addon.GetSurnameSeparator() then
        local full = Addon:GetUnitNameSafe(unit)
        return full and Addon:NormalizePlayerKey(full) or nil
    end
    local name, realm = UnitName(unit)
    name, realm = Addon.SafeRead(name), Addon.SafeRead(realm)
    if type(name) ~= "string" or name == "" then return nil end
    return RealmKey(name, realm)
end

RaidRoll.UnitKey = UnitKey -- the soft reserve list names group members with the same key a roll gets

local function GroupHas(key)
    if key == "" then return false end
    if UnitKey("player") == key then return true end
    if IsInRaid and IsInRaid() then
        for i = 1, 40 do
            if UnitKey("raid" .. i) == key then return true end
        end
    else
        for i = 1, 4 do
            if UnitKey("party" .. i) == key then return true end
        end
    end
    return false
end

-- C9b: the tournament names its players with the same keys
RaidRoll.IdentityKey, RaidRoll.RealmKey, RaidRoll.GroupHas = IdentityKey, RealmKey, GroupHas

local function Keyed(r) return r.key end

local function HasRolled(s, key)
    for _, r in ipairs(s.rolls) do
        if r.key == key then return true end
    end
    return false
end

local function Contains(list, value)
    for _, v in ipairs(list or {}) do
        if v == value then return true end
    end
    return false
end

local function SpecLabel(spec)
    return Addon:L(spec == "OFF" and "RAID_SPEC_OFF" or "RAID_SPEC_MAIN")
end

-- ---------------------------------------------------------------------------------------------------
-- the state of a round
-- ---------------------------------------------------------------------------------------------------
function RaidRoll:IsOpen(s)
    return s ~= nil and (s.phase == "RUNNING" or s.phase == "TIEBREAK")
end

-- a duel or a chain that would roll in the limit of a running raid roll cannot take part meanwhile
function RaidRoll:BlocksLimit(limit)
    return self:IsOpen(self.active) and (limit == MAIN_MAX or limit == OFF_MAX) or false
end

local function ParseItem(text)
    text = strtrim(text or "")
    if text == "" then return nil, nil, false end
    if text:find("|", 1, true) then
        -- only exactly one whole item link; every other |-sequence would end up broken in the chat
        local link = text:match("^(|c%x%x%x%x%x%x%x%x|Hitem:[^|]+|h%[[^%]|]+%]|h|r)$")
            or text:match("^(|cn[%w_]+:|Hitem:[^|]+|h%[[^%]|]+%]|h|r)$") -- Forever: the quality colour by name (|cnIQ4:)
            or text:match("^(|Hitem:[^|]+|h%[[^%]|]+%]|h)$")
        if not link or #link > MAX_LINK_BYTES then return nil, nil, true end
        return link, link:match("%[(.-)%]"), false
    end
    if #text > MAX_ITEM_BYTES or text:find("%c") then return nil, nil, true end
    return nil, text, false
end

-- returns true, session | false, reason ("OFF" | "BUSY" | "SECONDS" | "ITEM" | "DUEL"), the running session
function RaidRoll:Start(itemText, seconds)
    if not Addon:IsContextAllowed() then return false, "OFF" end
    local cur = self.active
    if self:IsOpen(cur) then return false, "BUSY", cur end
    seconds = seconds or DEFAULT_SECONDS
    if type(seconds) ~= "number" or seconds ~= floor(seconds) or seconds < MIN_SECONDS or seconds > MAX_SECONDS then
        return false, "SECONDS"
    end
    local link, name, bad = ParseItem(itemText)
    if bad then return false, "ITEM" end
    for _, dr in ipairs(Addon.RollEngine and Addon.RollEngine.activeDeathrolls or {}) do
        local limit = dr.nextMax or dr.maxVal
        if (dr.duel or dr.pairKeys) and not dr.finished and (limit == MAIN_MAX or limit == OFF_MAX) then return false, "DUEL" end
    end

    -- C12: frozen now; a later import, a change of the group or of the list does not change this round
    local sr = Addon.SoftRes and Addon.SoftRes:Freeze(link and Addon:GetItemIDFromLink(link) or nil)
    local s = {
        id = Addon:NextId("raid"),
        kind = "RAID",
        minVal = 1,
        maxVal = MAIN_MAX,
        itemLink = link,
        itemName = name,
        seconds = seconds,
        startedAt = Now(),
        endsAtGT = GT() + seconds,
        phase = "RUNNING",
        finished = false,
        hadGroup = (IsInGroup and IsInGroup()) and true or false,
        endToken = 0,
        rolls = {},
        sr = sr,
    }
    self.active = s
    if C_Timer and C_Timer.After then
        C_Timer.After(seconds, function() RaidRoll:OnTimer(s, 0) end)
    end
    if Addon.RollStageUI then Addon.RollStageUI:ShowCard(s) end
    return true, s
end

function RaidRoll:OnTimer(s, token)
    if s.phase == "RUNNING" and s.endToken == token then
        self:End(s, "TIMER")
    end
end

-- who has won, who is in the tie-break: Main spec decides as soon as one Main roll counts, then Off spec
function RaidRoll:Evaluate(s)
    s.winner, s.winnerKey, s.winnerRoll, s.winSpec, s.winValue, s.tie = nil, nil, nil, nil, nil, nil
    for _, spec in ipairs(SPECS) do
        local list, any = {}, false
        for _, r in ipairs(s.rolls) do
            if r.spec == spec then
                list[#list + 1] = r
                if not r.ignored and not r.tie then any = true end
            end
        end
        if any then
            local winner, tie, winnerRoll = Addon.RollEngine.ResolveGroup({ rolls = list }, Keyed)
            s.winSpec = spec
            if winner and winnerRoll then
                s.winner, s.winnerKey, s.winnerRoll = winnerRoll.player, winnerRoll.key, winnerRoll
                for _, r in ipairs(list) do
                    if r.key == winnerRoll.key and not r.ignored and not r.tie then s.winValue = r.value break end
                end
            end
            if tie then tie.spec = spec s.tie = tie end
            return
        end
    end
end

local function Close(s)
    s.phase = "ENDED"
    s.finished = true
    s.tieToken = (s.tieToken or 0) + 1 -- a tie-break timer that is still on its way does nothing any more
    s.endedGT = GT()
end

function RaidRoll:ArmTie(s)
    s.tieToken = (s.tieToken or 0) + 1
    local token = s.tieToken
    if C_Timer and C_Timer.After then
        C_Timer.After(Addon:GetConfig().customRollWindow or 20, function()
            if s.phase == "TIEBREAK" and s.tieToken == token then
                RaidRoll:Finish(s)
            end
        end)
    end
end

-- the tie-break ran out of time (or was stopped): the tie stays what it is
function RaidRoll:Finish(s)
    if s.phase ~= "TIEBREAK" then return end
    Close(s)
    self:Changed(s, nil, true)
end

-- after the end of the countdown and after every tie-break roll
local function Settle(self, s)
    self:Evaluate(s)
    if s.tie and #s.tie.pending > 0 then
        s.phase = "TIEBREAK"
        self:ArmTie(s)
    else
        Close(s)
    end
end

-- reason: TIMER | STOP | LEFT. Returns false when there was nothing to end.
function RaidRoll:End(s, reason)
    if not s then return false end
    if s.phase == "RUNNING" then
        s.endToken = s.endToken + 1 -- the countdown timer is void from here on
        s.endedAt, s.endReason = Now(), reason
        Settle(self, s)
    elseif s.phase == "TIEBREAK" then
        s.endReason = reason
        Close(s)
    else
        return false
    end
    self:Changed(s, nil, true) -- the final state of the round goes into the history
    return true
end

function RaidRoll:Stop()
    local s = self.active
    if not self:IsOpen(s) then return false end
    return self:End(s, "STOP")
end

-- leaving the group ends the round with what it has (a round started alone is not bound to a group)
function RaidRoll:OnGroupChanged()
    local s = self.active
    if not s or not self:IsOpen(s) then return end
    if s.hadGroup and not (IsInGroup and IsInGroup()) then
        self:End(s, "LEFT")
        return
    end
    if Addon.RollStageUI then Addon.RollStageUI:UpdateCard(s, nil) end -- the button depends on the group
end

-- The result of a round is in the history and the card: one place for both. The history is written on a change of the
-- round (a tie-break, the end) and on the own roll only; every other line of a 40 player round would copy the whole list
-- into the SavedVariables, rebuild the rivals and the history window, per roll.
function RaidRoll:Changed(s, animate, record)
    if record and #s.rolls > 0 and Addon.History then
        Addon.History:RecordCustomRollSession(s)
    end
    -- C11: a round that ended with a winner goes onto the award list, its card may offer "give to <winner>"
    if s.finished and Addon.MasterLoot then Addon.MasterLoot:OnRaidEnded(s) end
    if Addon.RollStageUI then
        Addon.RollStageUI:UpdateCard(s, animate)
        if s.finished and not s.hideScheduled then
            s.hideScheduled = true
            Addon.RollStageUI:ScheduleAutoHide(s.id)
        end
    end
end

-- /reload and logout take the running round with them: what the history still holds as running is closed
function RaidRoll:Initialize()
    if type(ForeverRollDB) ~= "table" or type(ForeverRollDB.customRolls) ~= "table" then return end
    for _, cr in ipairs(ForeverRollDB.customRolls) do
        if type(cr) == "table" and cr.kind == "RAID" and not cr.finished then
            cr.finished, cr.aborted = true, true
        end
    end
end

-- ---------------------------------------------------------------------------------------------------
-- one roll of the chat. priority = true: rolls that must not be taken away by a duel or Deathroll chain (every roll of a
-- member while the countdown runs, a roll of a tied player in the tie-break); false: what came late, after the chains.
-- Returns true when the round took the roll (nothing else counts it then).
-- ---------------------------------------------------------------------------------------------------
function RaidRoll:OnRoll(priority, player, full, value, minVal, maxVal, classFile, isOwn)
    local s = self.active
    if not s or minVal ~= 1 or (maxVal ~= MAIN_MAX and maxVal ~= OFF_MAX) then return false end
    local key = IdentityKey(player, full)
    -- Era: the same name on another realm is somebody else
    if isOwn and not Addon.GetSurnameSeparator() then isOwn = key == UnitKey("player") end
    if not (isOwn or GroupHas(key)) then return false end
    local roll = {
        player = player, full = full, key = key, classFile = classFile, own = isOwn or nil, value = value, minVal = minVal, maxVal = maxVal,
        timestamp = Now(), spec = maxVal == MAIN_MAX and "MAIN" or "OFF",
    }
    local phase = s.phase
    local tieRoll = false
    if phase == "RUNNING" then
        if not priority then return false end
        if GT() >= s.endsAtGT then
            roll.late, roll.ignored = true, true -- the countdown is over, its timer has not been handled yet
        elseif HasRolled(s, key) then
            roll.ignored = true
        end
    elseif phase == "TIEBREAK" then
        if s.tie and s.tie.spec == roll.spec and Contains(s.tie.pendingKeys, key) then
            if not priority then return false end
            roll.tie, tieRoll = s.tie.round, true
        else
            if priority then return false end
            roll.ignored = true
            roll.late = not HasRolled(s, key) or nil -- somebody who already took part only repeats
        end
    elseif not priority and GT() <= (s.endedGT or 0) + LATE_GRACE then
        roll.late, roll.ignored = true, true
    else
        return false
    end

    -- C12: with a reservation only the players who reserved the item count; everybody else is marked, with a reason of its own
    if s.sr and s.sr.state == "APPLIED" and not tieRoll and not s.sr.keys[key]
        and not (phase == "RUNNING" and Addon.SoftRes:LateMatch(s.sr, key)) then
        roll.noRes, roll.ignored, roll.late = true, true, nil
    end

    tinsert(s.rolls, roll)
    if not roll.ignored then
        if value == maxVal and maxVal >= 100 then
            Addon:PlayRollSound("CRIT100", isOwn)
        elseif value == 1 then
            Addon:PlayRollSound("FAIL1", isOwn)
        end
    end
    if tieRoll then Settle(self, s) end
    -- own roll, a phase change (the tie-break, the end) or a roll that came after the end: those go into the history
    local record = isOwn or s.phase ~= phase or s.finished
    self:Changed(s, (isOwn and not roll.ignored) and value or nil, record)
    return true
end

-- ---------------------------------------------------------------------------------------------------
-- what a card and a chat message say (pure data from the round)
-- ---------------------------------------------------------------------------------------------------
-- one row per player: the roll that counts (or the first one when it came too late) and what else the player rolled
function RaidRoll:Rows(s)
    local byKey, rows = {}, {}
    local nMain, nOff = 0, 0
    for idx, r in ipairs(s.rolls) do
        local row = byKey[r.key]
        if not row then
            if r.tie then
                row = nil -- a tie-break roll always follows a counted roll
            else
                row = { key = r.key, player = r.player, full = r.full, classFile = r.classFile, spec = r.spec, value = r.value, late = r.late, noRes = r.noRes, extra = 0, idx = idx }
                byKey[r.key] = row
                rows[#rows + 1] = row
                if not r.late and not r.noRes then
                    if r.spec == "MAIN" then nMain = nMain + 1 else nOff = nOff + 1 end
                end
            end
        elseif r.tie then
            row.tie = r.value
        elseif r.ignored then
            row.extra = row.extra + 1
        end
    end
    local winnerKey = s.winnerKey
    sort(rows, function(a, b)
        local aOut, bOut = (a.late or a.noRes) and 1 or 0, (b.late or b.noRes) and 1 or 0
        if aOut ~= bOut then return aOut < bOut end
        if a.spec ~= b.spec then return a.spec == "MAIN" end
        local aw, bw = a.key == winnerKey, b.key == winnerKey
        if aw ~= bw then return aw end
        if a.value ~= b.value then return a.value > b.value end
        return a.idx < b.idx
    end)
    return rows, nMain, nOff
end

-- the counted roll of the local player (for the die on the card)
function RaidRoll:MyRoll(s)
    for _, r in ipairs(s.rolls or {}) do
        if not r.ignored and not r.tie and r.own then return r end
    end
    return nil
end

-- the realm behind a name, only when two players of the round share the name (Era); r: a roll or a row
local function RealmTail(s, r)
    if Addon.GetSurnameSeparator() or type(r.full) ~= "string" then return "" end
    local realm = r.full:match("(%-.+)$")
    if not realm then return "" end
    for _, o in ipairs(s.rolls) do
        if o.key ~= r.key and o.player == r.player then return realm end
    end
    return ""
end

local function NameOf(s, r) return Addon:StripRealm(r.player) .. RealmTail(s, r) end

local function TieNames(s, sep)
    local names = {}
    for i, r in ipairs(s.tie and s.tie.rolls or {}) do names[i] = NameOf(s, r) end
    return concat(names, sep)
end

local SPEC_COLOR = { MAIN = "|cff38bdf8", OFF = "|cfffbbf24" }

function RaidRoll:LineText(row, s)
    local text = Addon:FormatPlayerName(row.player, row.classFile) .. RealmTail(s, row) .. " - " .. (SPEC_COLOR[row.spec] or "|cffcbd5e1")
        .. SpecLabel(row.spec) .. " " .. tostring(row.value) .. "|r"
    -- the winner first: on a narrow card the end of the line is cut
    if s.winnerKey and row.key == s.winnerKey then text = text .. " |cff34d399[" .. Addon:L("ROLL_WINNER") .. "]|r" end
    if row.tie then text = text .. " |cff94a3b8(" .. Addon:L("ROLL_TAG_TIE") .. " " .. tostring(row.tie) .. ")|r" end
    if row.late then text = text .. " |cff94a3b8[" .. Addon:L("RAID_TAG_LATE") .. "]|r" end
    if row.noRes then text = text .. " |cfffbbf24[" .. Addon:L("SR_TAG_NORES") .. "]|r" end
    if row.extra > 0 then text = text .. " |cff94a3b8(" .. Addon:L("RAID_EXTRA", row.extra) .. ")|r" end
    return text
end

function RaidRoll:Title(s, withTime)
    local text = "|cffff9a3d" .. Addon:L("RAID_TITLE") .. "|r"
    if withTime and s.phase == "RUNNING" then
        text = text .. " |cfffbbf24" .. max(0, ceil(s.endsAtGT - GT())) .. " s|r"
    end
    text = text .. ": " .. (s.itemName or Addon:L("RAID_ITEM_NONE"))
    if s.sr and s.sr.state == "APPLIED" then text = text .. " |cff34d399[" .. Addon:L("SR_TAG_HIST") .. "]|r" end
    return text
end

-- C12: what the card says about the reservation of this round (nil: nothing to say), coloured
function RaidRoll:ReserveLine(s)
    local sr = s.sr
    if not sr then return nil end
    local SR = Addon.SoftRes
    if sr.state == "APPLIED" then
        return "|cff34d399" .. Addon:L("SR_RAID_APPLIED", SR.NameList(sr.names, 44)) .. "|r"
    elseif sr.state == "NOBODY" then
        return "|cfffbbf24" .. Addon:L("SR_RAID_NOBODY") .. "|r"
    elseif sr.state == "AMBIG" then
        return "|cfffbbf24" .. Addon:L("SR_RAID_AMBIG", SR.NameList(sr.ambiguous or {}, 20)) .. "|r"
    end
    return "|cff94a3b8" .. Addon:L("SR_RAID_NOLINK") .. "|r"
end

function RaidRoll:SubText(s)
    local _, nMain, nOff = self:Rows(s)
    if s.phase == "RUNNING" then
        return "|cfffbbf24" .. Addon:L("RAID_SUB_RUN", max(0, ceil(s.endsAtGT - GT())), nMain, nOff) .. "|r"
    elseif s.phase == "TIEBREAK" and s.tie then
        return "|cfffbbf24" .. Addon:L("ROLL_TIEBREAK_VS", TieNames(s, " vs ")) .. "|r"
    end
    local text
    if s.winner then
        text = "|cff34d399" .. Addon:L("RAID_SUB_WON", NameOf(s, s.winnerRoll), SpecLabel(s.winSpec)) .. "|r"
    elseif s.tie then
        text = "|cfffbbf24" .. Addon:L("RAID_SUB_TIE_OPEN") .. "|r"
    else
        local others = false -- C12: somebody rolled, but nobody who had reserved the item
        for _, r in ipairs(s.rolls) do if r.noRes then others = true break end end
        text = "|cff94a3b8" .. Addon:L(others and "SR_RAID_NONE" or "RAID_SUB_NOBODY") .. "|r"
    end
    if s.endReason == "STOP" then
        text = text .. " |cff94a3b8(" .. Addon:L("RAID_SUB_STOPPED") .. ")|r"
    elseif s.endReason == "LEFT" then
        text = text .. " |cff94a3b8(" .. Addon:L("RAID_SUB_LEFT") .. ")|r"
    end
    return text
end

-- ---------------------------------------------------------------------------------------------------
-- the button: the announcement while it runs, the result afterwards; one message per click
-- ---------------------------------------------------------------------------------------------------
-- the suffix of the label (RAID_BTN_<key>) and whether the click does anything
function RaidRoll:ButtonState(s)
    local GC = Addon.GroupChat
    if s.phase == "RUNNING" then
        if s.announced then return "ANNOUNCED", false end
        local st = GC:State(false)
        return st == "OK" and "ANNOUNCE" or st, st == "OK"
    elseif s.phase == "TIEBREAK" then
        -- the tied players may not run the addon: they can be called, once per round of the tie-break
        if not s.tie or s.tieAnnounced == s.tie.round then return "WAIT", false end
        local st = GC:State(false)
        return st == "OK" and "TIE" or st, st == "OK"
    end
    if s.resultPosted then return "POSTED", false end
    if not s.winner and not s.tie then return "NORESULT", false end
    local st = GC:State(false)
    return st == "OK" and "RESULT" or st, st == "OK"
end

local function ItemText(s)
    return s.itemLink or s.itemName or Addon:L("RAID_ITEM_NONE")
end

function RaidRoll:AnnounceText(s)
    local text = Addon:L("RAID_CHAT_ANNOUNCE", ItemText(s), max(0, ceil(s.endsAtGT - GT())))
    -- C12: who may roll, as far as it fits into the one message
    if s.sr and s.sr.state == "APPLIED" then
        text = text .. Addon.SoftRes.ChatSuffix(s.sr.names, Addon.GroupChat.MAX_BYTES - #text)
    end
    return text
end

function RaidRoll:TieText(s)
    local GC = Addon.GroupChat
    local limit = s.tie.spec == "OFF" and OFF_MAX or MAIN_MAX
    return GC.CutBytes(Addon:L("RAID_CHAT_TIEBREAK", ItemText(s), limit, TieNames(s, ", ")), GC.MAX_BYTES)
end

function RaidRoll:ResultText(s)
    local GC = Addon.GroupChat
    local rows = self:Rows(s)
    local item = ItemText(s)
    local head
    if s.winner then
        head = Addon:L("RAID_CHAT_WON", item, NameOf(s, s.winnerRoll), tostring(s.winValue or "?"), SpecLabel(s.winSpec))
    else
        head = Addon:L("RAID_CHAT_TIE", item, TieNames(s, ", "), SpecLabel(s.winSpec))
    end
    -- the next places as long as they fit into one message
    local text, shown, total = head, 0, 0
    for _, row in ipairs(s.winner and rows or {}) do
        if not row.late and not row.noRes and row.key ~= s.winnerKey then
            total = total + 1
            if shown < RaidRoll.TOP_ROWS - 1 then
                local piece = NameOf(s, row) .. " " .. SpecLabel(row.spec) .. " " .. tostring(row.value)
                local try = text .. (shown == 0 and " " or ", ") .. piece
                if #try <= GC.MAX_BYTES - 8 then
                    text, shown = try, shown + 1
                end
            end
        end
    end
    if total > shown then text = text .. " +" .. (total - shown) end
    return GC.CutBytes(text, GC.MAX_BYTES)
end

-- exactly one message per click; called from the button's OnClick and nowhere else
function RaidRoll:Post(s)
    if not s or s.kind ~= "RAID" then return false end
    local _, enabled = self:ButtonState(s)
    if not enabled then return false end
    if s.phase == "TIEBREAK" then
        local before = s.tieAnnounced
        s.tieAnnounced = s.tie.round
        if Addon.GroupChat:Send(self:TieText(s), true) then return true end
        s.tieAnnounced = before
        return false
    end
    local isResult = s.phase == "ENDED"
    -- the flag first: a second click can never produce a second message
    if isResult then s.resultPosted = true else s.announced = true end
    local sent = Addon.GroupChat:Send(isResult and self:ResultText(s) or self:AnnounceText(s), true)
    if not sent then
        if isResult then s.resultPosted = nil else s.announced = nil end
        return false
    end
    return true
end

-- ---------------------------------------------------------------------------------------------------
-- /fr raid [item link or text] [seconds]   |   /fr raid stop
-- ---------------------------------------------------------------------------------------------------
function RaidRoll:Slash(arg)
    arg = strtrim(arg or "")
    if arg == "" then
        Addon:Print(Addon:L("HELP_RAID"))
        return
    end
    if strlower(arg) == "stop" then
        Addon:Print(Addon:L(self:Stop() and "RAID_STOPPED" or "RAID_STOP_NONE"))
        return
    end
    local head, last = arg:match("^(.-)%s*(%S+)$")
    local seconds
    if last and last:find("^[%d%.%+%-]+$") and last:find("%d") then
        local n = tonumber(last)
        if not n or n ~= floor(n) or n < MIN_SECONDS or n > MAX_SECONDS then
            Addon:Print(Addon:L("RAID_ERR_SECONDS", MIN_SECONDS, MAX_SECONDS))
            return
        end
        seconds, arg = floor(n), head
    end
    local ok, s, cur = self:Start(arg, seconds)
    if ok then
        Addon:Print(Addon:L("RAID_STARTED", s.itemName or Addon:L("RAID_ITEM_NONE"), s.seconds))
        local line = self:ReserveLine(s) -- C12: the reservation of this round, also where the card has no room for it
        if line then
            Addon:Print((line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
            if Addon.SoftRes then Addon.SoftRes:WarnIfOld() end
        end
    elseif s == "BUSY" then
        Addon:Print(Addon:L("RAID_ERR_BUSY", cur and max(0, ceil(cur.endsAtGT - GT())) or 0))
    else
        Addon:Print(Addon:L("RAID_ERR_" .. tostring(s), MIN_SECONDS, MAX_SECONDS))
    end
end
