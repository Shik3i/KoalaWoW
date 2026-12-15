local _, Addon = ...

-- C11: the award list and the master looter's help.
--   * AWARD list: an entry "item -> player (roll, spec, reserved)" is kept in the history (/roll tab, kind AWARD) when the
--     local player is leader or master looter and a raid roll (C10) ends with a winner, or a normal loot roll has a winner
--   * master looter help: with the loot window open the card of the raid roll offers "give to <winner>". Never automatic:
--     one click opens OUR confirmation (item, full name), a second click on "Give" calls GiveMasterLoot, exactly once.
--     The slot is looked up again at every step (the loot window changes whenever another item is given), the winner
--     must be in GetMasterLootCandidate(slot) and in the group. The outcome is read from LOOT_SLOT_CLEARED / the error
--     message; an award that did not go through is listed as "not given".
--   * nothing here talks to the group chat: the announcement of the result is the button of the raid card (GroupChat)
-- Where the client has no master loot functions the module stays silent (the list still works).
local ipairs, type, tostring, tonumber, pcall, pairs = ipairs, type, tostring, tonumber, pcall, pairs
local tinsert, concat = table.insert, table.concat
local format = string.format

local MasterLoot = { open = false, pending = nil, request = nil, raid = nil }
Addon.MasterLoot = MasterLoot

local RESULT_WAIT = 5        -- seconds the game gets to answer after GiveMasterLoot
local ERROR_WAIT = 1         -- after an error message: the slot still holds the item a moment later -> it was the answer
local MAX_CANDIDATES = 40    -- MAX_RAID_MEMBERS
local LIST_HOURS = 8         -- /fr ml: the awards of this session (the last hours)
local LIST_LINES = 15
MasterLoot.LIST_HOURS = LIST_HOURS

local function Now() return time and time() or 0 end
local BACKDROP_TPL = BackdropTemplateMixin and "BackdropTemplate" or nil

-- ---------------------------------------------------------------------------------------------------
-- what the client can do (names checked in the Blizzard sources of both clients: LootFrame / GroupLootFrame,
-- PartyInfoDocumentation: C_PartyInfo.GetLootMethod() -> method, masterLootPartyID, masterLooterRaidID)
-- ---------------------------------------------------------------------------------------------------
function MasterLoot:Supported()
    return type(GiveMasterLoot) == "function" and type(GetMasterLootCandidate) == "function"
        and type(GetNumLootItems) == "function" and type(GetLootSlotLink) == "function"
        and type(LootSlotHasItem) == "function" and true or false
end

local function MasterMethod()
    return (Enum and Enum.LootMethod and Enum.LootMethod.Masterlooter) or 2
end

-- the loot method is "master looter" and the local player is the master looter
function MasterLoot:IsMaster()
    if not (C_PartyInfo and type(C_PartyInfo.GetLootMethod) == "function" and type(IsMasterLooter) == "function") then return false end
    local ok, method = pcall(C_PartyInfo.GetLootMethod)
    if not ok or (method ~= MasterMethod() and method ~= "master") then return false end
    local ok2, me = pcall(IsMasterLooter)
    return ok2 and me and true or false
end

function MasterLoot:IsLeader()
    return (IsInGroup and IsInGroup() and UnitIsGroupLeader and UnitIsGroupLeader("player")) and true or false
end

-- ---------------------------------------------------------------------------------------------------
-- items and names
-- ---------------------------------------------------------------------------------------------------
-- the item and its suffix: the same item with another random suffix is another item; everything else in a link
-- (level, upgrade data) differs from one viewer to the next and says nothing here
local function ItemKey(link)
    if type(link) ~= "string" then return nil end
    local id = link:match("item:(%d+)")
    if not id then return nil end
    local suffix = link:match("item:%d+:[^:|]*:[^:|]*:[^:|]*:[^:|]*:[^:|]*:(%-?%d*)")
    return id .. ":" .. (tonumber(suffix) or 0)
end
MasterLoot.ItemKey = ItemKey

-- the same key a roll of the chat gets (RaidRoll): Forever the full name, Era "name-realm" for other realms
local function CandidateKey(name)
    return Addon.RaidRoll.IdentityKey(Addon:StripRealm(name), name)
end

-- the first slot that holds the item, and how many slots hold it. Looked up again on every call, never remembered.
function MasterLoot:FindSlot(link)
    local want = ItemKey(link)
    if not want or not self:Supported() then return nil, 0 end
    local okN, n = pcall(GetNumLootItems)
    n = okN and tonumber(n) or 0
    local first, count = nil, 0
    for slot = 1, n do
        local okH, has = pcall(LootSlotHasItem, slot)
        if okH and has then
            local okL, l = pcall(GetLootSlotLink, slot)
            if okL and ItemKey(Addon.SafeRead(l)) == want then
                first = first or slot
                count = count + 1
            end
        end
    end
    return first, count
end

-- does this very slot still hold the item?
function MasterLoot:SlotHolds(slot, key)
    local okH, has = pcall(LootSlotHasItem, slot)
    if not (okH and has) then return false end
    local okL, l = pcall(GetLootSlotLink, slot)
    return okL and ItemKey(Addon.SafeRead(l)) == key
end

-- the index of the player in the candidate list of the slot (nil: not a candidate, or two candidates with this key)
function MasterLoot:FindCandidate(slot, key)
    local index, name, found = nil, nil, 0
    for i = 1, MAX_CANDIDATES do
        local ok, cand = pcall(GetMasterLootCandidate, slot, i)
        cand = ok and Addon.SafeRead(cand) or nil
        if type(cand) == "string" and cand ~= "" and CandidateKey(cand) == key then
            index, name, found = index or i, name or cand, found + 1
        end
    end
    return index, name, found
end

-- ---------------------------------------------------------------------------------------------------
-- can this raid round be given to its winner right now? One place for the card and for the clicks.
-- Returns { show, ok, why, slot, index, name, count }; `show` false: the card says nothing about it at all
-- ---------------------------------------------------------------------------------------------------
local function Winner(s)
    return s and s.kind == "RAID" and s.finished and s.winner and s.winnerKey and s.endReason ~= "STOP" and s.endReason ~= "LEFT"
end

function MasterLoot:Evaluate(s)
    local r = { show = false, ok = false }
    if not Addon:GetConfig().masterLootHelp or not Winner(s) or not self:Supported() or not self:IsMaster() then return r end
    r.show = true
    local entry = s.award
    if self.pending then r.why = "BUSY" return r end
    if self.request and self.request.s == s then r.why = "BUSY" return r end
    if entry and entry.state == "GIVEN" then r.why = "DONE" return r end
    if not s.itemLink then r.why = "NOLINK" return r end
    local okN, n = pcall(GetNumLootItems)
    if not self.open or not okN or (tonumber(n) or 0) <= 0 then r.why = "CLOSED" return r end
    if not Addon.RaidRoll.GroupHas(s.winnerKey) then r.why = "LEFT" return r end
    local slot, count = self:FindSlot(s.itemLink)
    if not slot then r.why = "NOITEM" return r end
    local index, name, found = self:FindCandidate(slot, s.winnerKey)
    if found > 1 then r.why = "AMBIG" return r end
    if not index then r.why = "NOCAND" return r end
    r.ok, r.slot, r.index, r.name, r.count = true, slot, index, name, count
    return r
end

-- label and enabled state of the button of the card: nil when there is none
function MasterLoot:CardButton(s)
    local st = self:Evaluate(s)
    if not st.show then return nil end
    if st.ok then return Addon:L("ML_BTN_GIVE", st.name), true, st end
    return Addon:L("ML_BTN_" .. st.why), false, st
end

-- ---------------------------------------------------------------------------------------------------
-- the entries of the list
-- ---------------------------------------------------------------------------------------------------
-- changed: an entry of the list changed (its state); otherwise only the card and the window are drawn again
local function Refresh(self, changed)
    local s = self.raid
    if s and Addon.RollStageUI and Addon.RollStageUI.UpdateCard then pcall(Addon.RollStageUI.UpdateCard, Addon.RollStageUI, s, nil) end
    if Addon.History then Addon.History:AwardChanged(changed) end
end

local function Leading(self)
    return IsInGroup and IsInGroup() and (self:IsMaster() or self:IsLeader()) and true or false
end

-- a raid roll ended (RaidRoll:Changed): the card keeps its button, the list gets its entry. Aborted rounds (stopped, left)
-- and rounds without a winner leave nothing behind.
function MasterLoot:OnRaidEnded(s)
    if not s or s.kind ~= "RAID" or not s.finished then return end
    self.raid = s
    if s.awardNoted or not Addon:GetConfig().masterLootHelp or not Winner(s) or not Addon.History then return end
    if not Leading(self) then return end
    s.awardNoted = true
    local w = s.winnerRoll or {}
    s.award = Addon.History:RecordAward({
        id = "award:" .. tostring(s.id), source = "RAID", raidId = s.id, state = "OPEN",
        itemLink = s.itemLink, itemName = s.itemName, itemID = s.itemLink and Addon:GetItemIDFromLink(s.itemLink) or nil,
        winner = Addon:StripRealm(w.player or s.winner), winnerFull = w.full or w.player, winnerKey = s.winnerKey,
        rollValue = s.winValue, spec = s.winSpec,
        reserved = (s.sr and s.sr.state == "APPLIED") and true or nil,
    })
end

-- a normal loot roll has a winner (History:RecordItemRoll): the game distributes the item, the list notes who got it
local noted = {}
function MasterLoot:OnItemEntry(item)
    if not item or not item.id or not Addon:GetConfig().masterLootHelp or not Addon.History then return end
    local id = "award:" .. tostring(item.id)
    -- only the master looter: under group loot the game hands the item out, the item history has it already, and every
    -- dungeon leader would fill the /roll tab (whose limit Deathrolls and /roll groups share) with copies
    if noted[id] or not (IsInGroup and IsInGroup() and self:IsMaster()) then return end
    noted[id] = true -- a deleted entry does not come back with a late update of the roll
    Addon.History:RecordAward({
        id = id, source = "ITEM", state = "ROLL",
        itemLink = item.itemLink, itemName = item.itemName, itemID = item.itemID,
        winner = Addon:StripRealm(item.winner), winnerFull = item.winner, winnerKey = Addon:NormalizePlayerKey(item.winner),
        rollValue = item.winRoll, rollType = item.winType,
    })
end

-- text of an entry: item, who, roll, spec, reserved, state
function MasterLoot.StateText(a)
    local st = a.state or "OPEN"
    local text = Addon:L("ML_ST_" .. st)
    if st == "FAILED" and a.reason then
        local why = a.reason:match("^ERROR:(.*)$")
        text = text .. ": " .. (why and Addon:L("ML_WHY_ERROR", why) or Addon:L("ML_WHY_" .. a.reason))
    end
    return text
end

local function RollText(a)
    local parts = {}
    if a.spec then parts[#parts + 1] = Addon:L(a.spec == "OFF" and "RAID_SPEC_OFF" or "RAID_SPEC_MAIN") end
    if a.rollType == "NEED" or a.rollType == "GREED" or a.rollType == "DE" then parts[#parts + 1] = Addon:L("ROLL_" .. a.rollType) end
    if a.rollValue then parts[#parts + 1] = tostring(a.rollValue) end
    if a.reserved then parts[#parts + 1] = Addon:L("ML_TAG_RES") end
    return concat(parts, " ")
end

function MasterLoot.Describe(a)
    local roll = RollText(a)
    return (a.itemLink or a.itemName or "?") .. " -> " .. tostring(a.winnerFull or a.winner or "?") .. (roll ~= "" and (" (" .. roll .. ")") or "")
end

function MasterLoot.Lines(a)
    local when = date and date("%d.%m.%Y %H:%M", a.startedAt or 0) or ""
    return {
        MasterLoot.Describe(a),
        when .. "  |  " .. MasterLoot.StateText(a),
    }
end

-- /fr ml: the awards of this session (last hours), newest first
function MasterLoot:ShowList()
    Addon:EnsureDB()
    local limit = Now() - LIST_HOURS * 3600
    local list = {}
    for _, cr in ipairs(ForeverRollDB.customRolls) do
        if cr.kind == "AWARD" and (cr.startedAt or 0) >= limit then list[#list + 1] = cr end
    end
    if #list == 0 then Addon:Print(Addon:L("ML_LIST_EMPTY", LIST_HOURS)) return end
    Addon:Print(Addon:L("ML_LIST_HEADER", LIST_HOURS, #list))
    for i = 1, math.min(#list, LIST_LINES) do
        local a = list[i]
        Addon:Print((date and date("%H:%M", a.startedAt or 0) or "") .. "  " .. MasterLoot.Describe(a) .. "  [" .. MasterLoot.StateText(a) .. "]")
    end
    if #list > LIST_LINES then Addon:Print(Addon:L("ML_LIST_MORE", #list - LIST_LINES)) end
end

-- ---------------------------------------------------------------------------------------------------
-- the click: our confirmation, then exactly one GiveMasterLoot
-- ---------------------------------------------------------------------------------------------------
local function Give(slot, index) -- THE call of the addon
    return pcall(GiveMasterLoot, slot, index)
end

local function BuildDialog()
    local f = CreateFrame("Frame", "ForeverRollAwardConfirm", UIParent, BACKDROP_TPL)
    f:SetSize(400, 150)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    if f.SetToplevel then f:SetToplevel(true) end
    if f.EnableMouse then f:EnableMouse(true) end
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", tile = false, edgeSize = 1 })
        f:SetBackdropColor(0.04, 0.06, 0.10, 0.97)
        f:SetBackdropBorderColor(0.97, 0.44, 0.44, 0.9)
    end
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.text:SetPoint("TOPLEFT", 16, -16)
    f.text:SetPoint("RIGHT", -16, 0)
    f.text:SetJustifyH("LEFT")
    f.text:SetJustifyV("TOP")
    f.yes = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.yes:SetSize(150, 24)
    f.yes:SetPoint("BOTTOMLEFT", 16, 14)
    f.yes:SetScript("OnClick", function() MasterLoot:Confirm() end)
    f.no = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.no:SetSize(150, 24)
    f.no:SetPoint("BOTTOMRIGHT", -16, 14)
    f.no:SetScript("OnClick", function() f:Hide() end)
    -- Escape, the cancel button and closing by anything else all end here: nothing is given
    f:SetScript("OnHide", function() MasterLoot:OnDialogHidden() end)
    if UISpecialFrames then tinsert(UISpecialFrames, "ForeverRollAwardConfirm") end
    f:Hide()
    return f
end

function MasterLoot:Dialog()
    if not self.frame then self.frame = BuildDialog() end
    return self.frame
end

-- the click on the button of the card (or on nothing else): opens the question; never gives anything itself
function MasterLoot:OnGiveClick(s)
    if self.pending or self.request then return false end
    local st = self:Evaluate(s)
    if not st.show then return false end
    if not st.ok then
        Addon:Print(Addon:L("ML_REFUSED", Addon:L("ML_BTN_" .. st.why)))
        Refresh(self)
        return false
    end
    local f = self:Dialog()
    self.request = { s = s, name = st.name, itemKey = ItemKey(s.itemLink), used = false }
    local text = Addon:L("ML_CONFIRM", s.itemLink, st.name)
    if st.count > 1 then text = text .. "\n\n" .. Addon:L("ML_CONFIRM_MULTI", st.count) end
    f.text:SetText(text)
    f.yes:SetText(Addon:L("ML_CONFIRM_YES"))
    f.no:SetText(Addon:L("ML_CONFIRM_NO"))
    f:Show()
    Refresh(self)
    return true
end

function MasterLoot:OnDialogHidden()
    local req = self.request
    if req and not req.used then
        self.request = nil
        Addon:Print(Addon:L("ML_CANCELLED"))
        Refresh(self)
    end
end

-- the second click ("Give"): looks everything up once more, then asks the game once
function MasterLoot:Confirm()
    local req = self.request
    if not req or req.used then return false end -- a double click: the first one counted
    req.used = true
    if self.frame then self.frame:Hide() end
    local s = req.s
    self.request = nil
    local st = self:Evaluate(s)
    if not st.ok then
        Addon:Print(Addon:L("ML_REFUSED", Addon:L("ML_BTN_" .. (st.why or "CLOSED"))))
        Refresh(self)
        return false
    end
    -- the question named this item and this player: when the window has changed meanwhile, nothing is given
    if st.name ~= req.name or ItemKey(s.itemLink) ~= req.itemKey then
        Addon:Print(Addon:L("ML_CHANGED"))
        Refresh(self)
        return false
    end
    local w = s.winnerRoll or {}
    local entry = Addon.History:RecordAward({
        id = "award:" .. tostring(s.id), source = "RAID", raidId = s.id, state = "PENDING",
        itemLink = s.itemLink, itemName = s.itemName, itemID = Addon:GetItemIDFromLink(s.itemLink),
        winner = Addon:StripRealm(w.player or s.winner), winnerFull = st.name, winnerKey = s.winnerKey,
        rollValue = s.winValue, spec = s.winSpec, reserved = (s.sr and s.sr.state == "APPLIED") and true or nil,
        multi = st.count > 1 and st.count or nil, clear = { reason = true, multi = st.count <= 1 },
    })
    s.award, s.awardNoted = entry, true
    self.token = (self.token or 0) + 1
    self.pending = { s = s, entry = entry, slot = st.slot, itemKey = req.itemKey, name = st.name, token = self.token }
    Addon:Print(Addon:L("ML_GIVING", s.itemLink, st.name))
    local ok, err = Give(st.slot, st.index)
    if not ok then
        self:Resolve(self.token, false, "ERROR:" .. tostring(err))
        return false
    end
    local token = self.token
    if C_Timer and C_Timer.After then C_Timer.After(RESULT_WAIT, function() MasterLoot:OnTimeout(token) end) end
    Refresh(self)
    return true
end

-- ok: the game took the item out of the slot; otherwise the reason ("ERROR:<text>" | "TIMEOUT" | "UNCLEAR")
function MasterLoot:Resolve(token, ok, reason)
    local p = self.pending
    if not p or p.token ~= token then return end
    self.pending = nil
    local e = p.entry
    if ok then
        e.state, e.givenAt, e.reason = "GIVEN", Now(), nil
        Addon:Print(Addon:L("ML_GIVEN", p.s.itemLink or p.s.itemName or "?", p.name))
    else
        e.state, e.reason = "FAILED", reason
        local why = reason:match("^ERROR:(.*)$")
        Addon:Print(Addon:L("ML_FAILED", p.s.itemLink or p.s.itemName or "?", p.name, why and Addon:L("ML_WHY_ERROR", why) or Addon:L("ML_WHY_" .. reason)))
    end
    Refresh(self, true)
end

function MasterLoot:OnTimeout(token)
    local p = self.pending
    if not p or p.token ~= token then return end
    -- the item is still in its slot: the game said no (with its message, or none came); gone without a sign: unclear
    local still = self.open and self:SlotHolds(p.slot, p.itemKey)
    self:Resolve(token, false, still and (p.error and ("ERROR:" .. p.error) or "TIMEOUT") or "UNCLEAR")
end

-- ---------------------------------------------------------------------------------------------------
-- events: the loot window, the result of an award, the group
-- ---------------------------------------------------------------------------------------------------
local EVENTS = { "LOOT_OPENED", "LOOT_CLOSED", "LOOT_SLOT_CLEARED", "LOOT_SLOT_CHANGED", "UI_ERROR_MESSAGE",
    "OPEN_MASTER_LOOT_LIST", "UPDATE_MASTER_LOOT_LIST", "PARTY_LOOT_METHOD_CHANGED", "PARTY_LEADER_CHANGED" }

function MasterLoot:OnEvent(event, a1, a2)
    -- the card and the history are redrawn only when the event changed something: the client sends UI_ERROR_MESSAGE
    -- for everything (a spell out of range, the bags full), and most of them mean nothing for an award
    local changed = true
    if event == "LOOT_OPENED" then
        self.open = true
    elseif event == "LOOT_CLOSED" then
        self.open = false
        if self.request and self.frame then self.frame:Hide() end -- the question is about a window that is gone
    elseif event == "LOOT_SLOT_CLEARED" then
        local p = self.pending
        if p and a1 == p.slot then self:Resolve(p.token, true) return end
    elseif event == "UI_ERROR_MESSAGE" then
        local p = self.pending
        if not p then return end -- the game says such things all the time (combat): without an award on its way it is no news
        local msg = Addon.SafeRead(a2)
        changed = false
        if type(msg) == "string" and msg ~= "" then
            -- the message need not be about the award (a spell, the bags): it decides nothing yet. A LOOT_SLOT_CLEARED
            -- meanwhile means the item went out; still in its slot a moment later, the message was the answer
            if p.error ~= msg then
                p.error = msg
                changed = true
            end
            if not p.errorCheck and C_Timer and C_Timer.After then
                p.errorCheck = true
                local token = p.token
                C_Timer.After(ERROR_WAIT, function() MasterLoot:OnTimeout(token) end)
            end
        end
    end
    if changed then Refresh(self) end
end

function MasterLoot:OnGroupChanged()
    Refresh(self)
end

function MasterLoot:Initialize()
    self.open = false
    -- an award that was on its way when the game was reloaded: nobody knows how it ended
    if type(ForeverRollDB) == "table" and type(ForeverRollDB.customRolls) == "table" then
        for _, cr in ipairs(ForeverRollDB.customRolls) do
            if type(cr) == "table" and cr.kind == "AWARD" and cr.state == "PENDING" then cr.state, cr.reason = "FAILED", "RELOAD" end
        end
    end
    if not self.eventFrame and CreateFrame then
        local f = CreateFrame("Frame")
        for _, ev in ipairs(EVENTS) do pcall(f.RegisterEvent, f, ev) end
        f:SetScript("OnEvent", function(_, event, a1, a2) MasterLoot:OnEvent(event, a1, a2) end)
        self.eventFrame = f
    end
end
