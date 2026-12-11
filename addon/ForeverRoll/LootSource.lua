local _, Addon = ...

-- Reads roll results from the clients' loot history API and hands them to the RollEngine. The chat
-- lines stay as the fallback (and the only source of direct loot): whatever this adapter never
-- reports still works exactly as before, and data both sources report is applied only once.
--   Era:     LOOT_HISTORY_ROLL_CHANGED(itemIndex, playerIndex) / LOOT_HISTORY_ROLL_COMPLETE,
--            C_LootHistory.GetItem / GetPlayerInfo. The history entry names its rollID.
--   Forever: LOOT_HISTORY_UPDATE_DROP(encounterID, lootListKey) / LOOT_HISTORY_UPDATE_ENCOUNTER(encounterID),
--            C_LootHistory.GetSortedInfoForDrop / GetSortedDropsForEncounter. A drop has no rollID:
--            it is matched to a roll by its item. With several rolls of the same item the n-th unbound
--            roll (ascending rollID) is paired with the n-th unbound drop (ascending lootListKey). That
--            holds as long as the client numbers rolls and loot list in the same order; if it does not,
--            only identical items can swap their results.

local ipairs, pairs, type, tonumber, pcall, sort = ipairs, pairs, type, tonumber, pcall, table.sort
local time = time
local SafeRead = Addon.SafeRead

local LootSource = { bound = {} } -- bound["enc:key"] = session
Addon.LootSource = LootSource

function LootSource:IsForever()
    return C_LootHistory ~= nil and C_LootHistory.GetSortedInfoForDrop ~= nil
end

-- numeric enums as in the client documentation (LOOT_ROLL_TYPE_* / EncounterLootDropRollState)
local function EraRollType(t)
    t = tonumber(t)
    if t == (LOOT_ROLL_TYPE_NEED or 1) then return "NEED"
    elseif t == (LOOT_ROLL_TYPE_GREED or 2) then return "GREED"
    elseif t == (LOOT_ROLL_TYPE_DISENCHANT or 3) then return "DE"
    elseif t == (LOOT_ROLL_TYPE_PASS or 0) then return "PASS" end
    return nil
end

local function ForeverRollType(state)
    local e = Enum and Enum.EncounterLootDropRollState or {}
    if state == (e.NeedMainSpec or 0) or state == (e.NeedOffSpec or 1) then return "NEED"
    elseif state == (e.Greed or 3) then return "GREED"
    elseif state == (e.Pass or 5) then return "PASS" end
    return nil -- NoRoll (not chosen yet) and Transmog
end

local function Engine()
    return Addon.RollEngine
end

local function SessionsFor(itemID)
    local list = {}
    for _, s in ipairs(Engine().recentItemSessions) do
        if not s.isSimulated and s.itemID == itemID and (time() - (s.startedAt or 0)) < 180 then
            list[#list + 1] = s
        end
    end
    sort(list, function(a, b) return (a.rollID or 0) < (b.rollID or 0) end)
    return list
end

local function IsBound(session)
    for _, s in pairs(LootSource.bound) do
        if s == session then return true end
    end
    return false
end

-- A drop is identified by encounter, lootListKey AND startTime (the time base of startTime is unknown,
-- so it is only compared for equality, never against time()). The same boss killed twice in one session
-- repeats encounterID and can repeat the key: a binding is valid only for the same item, a session that
-- is still young, and (without a startTime) only while no newer roll of that item has opened.
local BIND_MAX_AGE = 900

local function DropId(encounterID, key, startTime)
    return encounterID .. ":" .. key .. ":" .. tostring(startTime or "")
end

local function BindingValid(session, itemID, startTime)
    if session.itemID ~= itemID then return false end
    if (time() - (session.startedAt or 0)) > BIND_MAX_AGE then return false end
    if startTime == nil then
        for _, s in ipairs(Engine().recentItemSessions) do
            if s ~= session and not s.isSimulated and s.itemID == itemID and (s.startedAt or 0) > (session.startedAt or 0) and not IsBound(s) then
                return false
            end
        end
    end
    return true
end

-- Forever: the session belonging to a drop (see the file header for the pairing rule).
-- Returns nil when the drop cannot be assigned with confidence: better no result than a wrong one.
function LootSource:SessionForDrop(encounterID, info)
    local itemID = Addon:GetItemIDFromLink(info.itemHyperlink)
    if not itemID then return nil end
    local id = DropId(encounterID, info.lootListKey, info.startTime)
    local known = self.bound[id]
    if known then
        if BindingValid(known, itemID, info.startTime) then
            return known
        end
        self.bound[id] = nil
    end
    local sessions = {}
    for _, s in ipairs(SessionsFor(itemID)) do
        if not IsBound(s) then sessions[#sessions + 1] = s end
    end
    if #sessions == 0 then return nil end
    local rank
    if C_LootHistory.GetSortedDropsForEncounter then
        local ok, drops = pcall(C_LootHistory.GetSortedDropsForEncounter, encounterID)
        if ok and type(drops) == "table" then
            local keys = {}
            for _, d in ipairs(drops) do
                local k = SafeRead(d.lootListKey)
                local st = SafeRead(d.startTime)
                if k and Addon:GetItemIDFromLink(SafeRead(d.itemHyperlink)) == itemID and not self.bound[DropId(encounterID, k, st)] then
                    keys[#keys + 1] = k
                end
            end
            sort(keys)
            for i, k in ipairs(keys) do
                if k == info.lootListKey then rank = i break end
            end
        end
    end
    rank = rank or 1
    local session = sessions[rank]
    if not session then return nil end
    self.bound[id] = session
    return session
end

function LootSource:ProcessForeverDrop(encounterID, info)
    if type(info) ~= "table" then return end
    local key = SafeRead(info.lootListKey)
    local link = SafeRead(info.itemHyperlink)
    if not key or not link then return end
    local session = self:SessionForDrop(encounterID, { lootListKey = key, itemHyperlink = link, startTime = SafeRead(info.startTime) })
    if not session then return end
    local entries = {}
    for _, r in ipairs(SafeRead(info.rollInfos) or {}) do
        local name = SafeRead(r.playerName)
        if name then
            entries[#entries + 1] = {
                name = Addon:StripRealm(name),
                class = SafeRead(r.playerClass),
                rollType = ForeverRollType(SafeRead(r.state)),
                roll = SafeRead(r.roll),
                isWinner = SafeRead(r.isWinner) and true or false,
            }
        end
    end
    local winner = SafeRead(info.winner)
    if winner then
        local wname = SafeRead(winner.playerName)
        for _, e in ipairs(entries) do
            if wname and e.name == Addon:StripRealm(wname) then e.isWinner = true end
        end
    end
    Engine():ApplyHistoryResult(session, entries, winner ~= nil or SafeRead(info.allPassed), SafeRead(info.allPassed) and true or false)
end

function LootSource:ProcessEraItem(index)
    -- Era only: Forever has no GetItem / GetPlayerInfo / GetNumItems
    if not C_LootHistory or not C_LootHistory.GetItem or not C_LootHistory.GetPlayerInfo then return end
    local rollID, _, numPlayers, isDone, winnerIdx, isMasterLoot = C_LootHistory.GetItem(index)
    rollID, numPlayers, isDone, winnerIdx, isMasterLoot = SafeRead(rollID), SafeRead(numPlayers), SafeRead(isDone), SafeRead(winnerIdx), SafeRead(isMasterLoot)
    if not rollID then return end
    local session = Engine():FindSessionByRollID(rollID)
    if not session then return end
    local entries = {}
    for j = 1, numPlayers or 0 do
        local name, class, rollType, roll, isWinner = C_LootHistory.GetPlayerInfo(index, j)
        name = SafeRead(name)
        if name then
            entries[#entries + 1] = {
                name = Addon:StripRealm(name),
                class = SafeRead(class),
                rollType = EraRollType(SafeRead(rollType)),
                roll = SafeRead(roll),
                isWinner = (SafeRead(isWinner) or j == winnerIdx) and true or false,
            }
        end
    end
    Engine():ApplyHistoryResult(session, entries, isDone and true or false, isDone and not winnerIdx and not isMasterLoot)
end

function LootSource:OnEvent(event, a1, a2)
    if not Engine() or not (Addon:IsContextAllowed() or Engine():HasOpenRolls()) then return end
    if event == "LOOT_HISTORY_UPDATE_DROP" then
        local enc, key = tonumber(a1), tonumber(a2)
        if enc and key then
            local info = C_LootHistory.GetSortedInfoForDrop(enc, key)
            self:ProcessForeverDrop(enc, info)
        end
    elseif event == "LOOT_HISTORY_UPDATE_ENCOUNTER" then
        local enc = tonumber(a1)
        if enc and C_LootHistory.GetSortedDropsForEncounter then
            for _, info in ipairs(C_LootHistory.GetSortedDropsForEncounter(enc) or {}) do
                self:ProcessForeverDrop(enc, info)
            end
        end
    elseif event == "LOOT_HISTORY_ROLL_CHANGED" then
        local idx = tonumber(a1)
        if idx then self:ProcessEraItem(idx) end
    elseif event == "LOOT_HISTORY_ROLL_COMPLETE" and C_LootHistory and C_LootHistory.GetNumItems then
        for i = 1, C_LootHistory.GetNumItems() do
            self:ProcessEraItem(i)
        end
    end
end

-- Reads everything the history holds (after /reload, to learn what the player already chose)
function LootSource:Rescan()
    if not C_LootHistory or not Engine() then return end
    if self:IsForever() then
        if C_LootHistory.GetAllEncounterInfos then
            for _, enc in ipairs(C_LootHistory.GetAllEncounterInfos() or {}) do
                local id = SafeRead(enc.encounterID)
                if id then self:OnEvent("LOOT_HISTORY_UPDATE_ENCOUNTER", id) end
            end
        end
    else
        self:OnEvent("LOOT_HISTORY_ROLL_COMPLETE")
    end
end

function LootSource:Initialize()
    if self.frame or not CreateFrame or not C_LootHistory then
        return
    end
    local frame = CreateFrame("Frame")
    -- the events of the other client do not exist here; a failed registration only means "not this client"
    local events = self:IsForever()
        and { "LOOT_HISTORY_UPDATE_DROP", "LOOT_HISTORY_UPDATE_ENCOUNTER" }
        or { "LOOT_HISTORY_ROLL_CHANGED", "LOOT_HISTORY_ROLL_COMPLETE" }
    for _, e in ipairs(events) do
        pcall(frame.RegisterEvent, frame, e)
    end
    frame:SetScript("OnEvent", function(_, event, a1, a2)
        LootSource:OnEvent(event, SafeRead(a1), SafeRead(a2))
    end)
    self.frame = frame
end
