local _, Addon = ...

-- C15 / F3 / C3: what can be said about an item without guessing. Everything here is a local hint: nothing rolls,
-- passes or writes into a chat. Item data that is not loaded yet is requested and the answer comes later
-- (GET_ITEM_INFO_RECEIVED); until then there is simply no statement.
local type, tonumber, pairs, ipairs = type, tonumber, pairs, ipairs
local SafeRead = Addon.SafeRead

local ItemRules = { waiting = {} } -- waiting[itemID] = true while data was requested, false once the client has answered
Addon.ItemRules = ItemRules

-- equip location -> inventory slot(s) (the same ids in both clients)
local SLOT = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 },
    INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}
local TWO_HAND = { INVTYPE_2HWEAPON = true }
local WEAPON_LIKE = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_2HWEAPON = true }

-- armor pieces a class wears at all: classID 4 (armor), subClassID 1 cloth, 2 leather, 3 mail, 4 plate, 6 shield. A class
-- that is not listed gets no statement. Only rules that hold in every version of the game are in here.
local ARMOR_SLOTS = {
    INVTYPE_HEAD = true, INVTYPE_SHOULDER = true, INVTYPE_CHEST = true, INVTYPE_ROBE = true, INVTYPE_WAIST = true,
    INVTYPE_LEGS = true, INVTYPE_FEET = true, INVTYPE_WRIST = true, INVTYPE_HAND = true,
}
local ARMOR_OK = {
    MAGE = { [1] = true }, PRIEST = { [1] = true }, WARLOCK = { [1] = true },
    ROGUE = { [1] = true, [2] = true }, DRUID = { [1] = true, [2] = true },
    HUNTER = { [1] = true, [2] = true, [3] = true }, SHAMAN = { [1] = true, [2] = true, [3] = true, [6] = true },
    WARRIOR = { [1] = true, [2] = true, [3] = true, [4] = true, [6] = true },
    PALADIN = { [1] = true, [2] = true, [3] = true, [4] = true, [6] = true },
}
-- Era only: mail and plate come with level 40. The other client is not known well enough: no statement there.
local LEVEL_GATE = { WARRIOR = { [4] = 40 }, PALADIN = { [4] = 40 }, HUNTER = { [3] = 40 }, SHAMAN = { [3] = 40 } }

local function Instant(link)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not get or type(link) ~= "string" then return nil end
    local id, _, _, equipLoc, _, classID, subClassID = get(link)
    id, equipLoc, classID, subClassID = SafeRead(id), SafeRead(equipLoc), SafeRead(classID), SafeRead(subClassID)
    if type(id) ~= "number" then return nil end
    return id, equipLoc, classID, subClassID
end

-- the item level the client reports (with upgrades etc.); nil while the item is not loaded: the data is requested
local function Ilvl(link)
    local get = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
    if not get or type(link) ~= "string" then return nil end
    local ilvl = SafeRead(get(link))
    if type(ilvl) == "number" and ilvl > 0 then return ilvl end
    local id = Addon:GetItemIDFromLink(link)
    if id and ItemRules.waiting[id] == nil and C_Item and C_Item.RequestLoadItemDataByID then
        ItemRules.waiting[id] = true
        pcall(C_Item.RequestLoadItemDataByID, id)
    end
    return nil
end

local function EquippedLink(slot)
    if not GetInventoryItemLink then return nil end
    local link = SafeRead(GetInventoryItemLink("player", slot))
    return type(link) == "string" and link or nil
end

-- the comparison value of the equipped piece(s): the weaker one for rings and trinkets. Returns value, pending.
-- A one-hander is also compared with the off hand when a weapon is held there; an empty off hand is skipped.
local function EquippedValue(equipLoc, slots)
    local weakest, pending, counted = nil, false, 0
    for _, slot in ipairs(slots) do
        local link = EquippedLink(slot)
        local optional = equipLoc == "INVTYPE_WEAPON" and slot == 17
        if optional and link then
            local _, loc = Instant(link)
            if not WEAPON_LIKE[loc or ""] then link = nil end
        end
        if not link then
            if not optional then return nil, false end -- an empty slot is no comparison
        else
            local v = Ilvl(link)
            if not v then
                pending = true
            else
                counted = counted + 1
                if not weakest or v < weakest then weakest = v end
            end
        end
    end
    if pending then return nil, true end
    if counted == 0 then return nil, false end
    return weakest, false
end

-- C15: item level against what is worn. Returns delta (number), or nil, "PENDING" (data requested) / nil (no statement).
function ItemRules:Upgrade(link)
    local id, equipLoc = Instant(link)
    local slots = id and SLOT[equipLoc or ""]
    if not slots then return nil end
    if TWO_HAND[equipLoc] then
        -- a two-hander takes both hands: only comparable with a two-hander (or a lone main hand) that is worn now
        local off = EquippedLink(17)
        if off then return nil end
        local main = EquippedLink(16)
        if not main then return nil end
    elseif equipLoc == "INVTYPE_SHIELD" or equipLoc == "INVTYPE_HOLDABLE" or equipLoc == "INVTYPE_WEAPONOFFHAND" then
        local main = EquippedLink(16)
        local _, mainLoc = Instant(main)
        if mainLoc and TWO_HAND[mainLoc] then return nil end -- the other hand is busy with a two-hander
    elseif equipLoc == "INVTYPE_WEAPON" or equipLoc == "INVTYPE_WEAPONMAINHAND" then
        local _, mainLoc = Instant(EquippedLink(16))
        if mainLoc and TWO_HAND[mainLoc] then return nil end -- one hand for two: the numbers say nothing
    end
    local mine = Ilvl(link)
    if not mine then return nil, "PENDING" end
    local theirs, pending = EquippedValue(equipLoc, slots)
    if pending then return nil, "PENDING" end
    if not theirs then return nil end
    return mine - theirs
end

-- is a piece of armor something this class does not wear (nil = no statement)?
function ItemRules:ArmorUnusable(classFile, link, level)
    local row = ARMOR_OK[classFile or ""]
    if not row then return nil end
    local id, equipLoc, classID, subClassID = Instant(link)
    if not id or classID ~= 4 then return nil end
    local isShield = equipLoc == "INVTYPE_SHIELD" and subClassID == 6
    if not isShield and not ARMOR_SLOTS[equipLoc or ""] then return nil end
    if type(subClassID) ~= "number" or subClassID < 1 or subClassID > 6 or subClassID == 5 then return nil end
    if not row[subClassID] then return true end
    local gate = LEVEL_GATE[classFile]
    if gate and gate[subClassID] and level and not Addon.GetSurnameSeparator() and level < gate[subClassID] then
        return true
    end
    return false
end

-- Q4: "Already known" (recipes, pets, mounts, toys): read from the item tooltip. Cached per item once the tooltip
-- had more than its name line (an item that is not loaded yet is asked again later).
ItemRules.known = {}
local KNOWN_CLASSES = { [9] = true, [15] = true } -- recipe, miscellaneous (pets, mounts, toys)
local scanTip
local function TooltipLines(link)
    if C_TooltipInfo and C_TooltipInfo.GetHyperlink then
        local ok, data = pcall(C_TooltipInfo.GetHyperlink, link)
        if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
        local out = {}
        for i, l in ipairs(data.lines) do out[i] = SafeRead(l.leftText) end
        return out
    end
    if not CreateFrame then return nil end
    if not scanTip then
        scanTip = CreateFrame("GameTooltip", "ForeverRollScanTooltip", nil, "GameTooltipTemplate")
    end
    if not scanTip.SetHyperlink or not scanTip.NumLines then return nil end
    scanTip:SetOwner(WorldFrame or UIParent, "ANCHOR_NONE")
    scanTip:ClearLines()
    if not pcall(scanTip.SetHyperlink, scanTip, link) then return nil end
    local out = {}
    for i = 1, scanTip:NumLines() or 0 do
        local fs = _G["ForeverRollScanTooltipTextLeft" .. i]
        out[i] = fs and fs.GetText and SafeRead(fs:GetText()) or nil
    end
    scanTip:Hide()
    return out
end

function ItemRules:IsKnown(link)
    if type(link) ~= "string" or not ITEM_SPELL_KNOWN then return false end
    local id, _, classID = Instant(link)
    if not id or not KNOWN_CLASSES[classID] then return false end
    if self.known[id] ~= nil then return self.known[id] end
    local lines = TooltipLines(link)
    if not lines then return false end
    local known = false
    for _, t in ipairs(lines) do
        if t == ITEM_SPELL_KNOWN then known = true break end
    end
    if known or #lines > 1 then self.known[id] = known end
    return known
end

-- F3: why "Pass" is suggested for the local player (nil = no suggestion). Only a mark; nothing is chosen.
function ItemRules:PassReason(session)
    if not session then return nil end
    if session.qualityKnown and (session.quality or 1) <= 1 then return "LOW" end
    local class = Addon:GetUnitClassFile("player")
    local level = UnitLevel and SafeRead(UnitLevel("player")) or nil
    if class and session.itemLink and self:ArmorUnusable(class, session.itemLink, level) then return "CLASS" end
    if session.itemLink and self:IsKnown(session.itemLink) then return "KNOWN" end
    local id = session.itemID
    if id then
        for slot = 1, 19 do
            local link = EquippedLink(slot)
            if link and Addon:GetItemIDFromLink(link) == id then return "OWNED" end
        end
    end
    return nil
end

-- C3: a Need roll for a piece of armor the class never wears (only the rules that hold at every level)
function ItemRules:UnusualNeed(classFile, link)
    return self:ArmorUnusable(classFile, link, nil) == true
end

-- what a card shows about the item: computed once when the roll opens (and again when missing data arrives)
function ItemRules:Evaluate(session)
    if not session or session.kind ~= "ITEM" or session.isSimulated or not session.itemLink then return end
    local cfg = Addon:GetConfig()
    session.upgrade, session.upgradePending = nil, nil
    if cfg.showUpgradeHint then
        local delta, state = self:Upgrade(session.itemLink)
        session.upgrade = delta
        session.upgradePending = state == "PENDING" or nil
    end
    session.passReason = cfg.passHints and self:PassReason(session) or nil
end

-- the line at the card: "+6 item level over the worn piece"
function ItemRules:UpgradeText(delta)
    if type(delta) ~= "number" then return nil end
    local color = delta > 0 and "|cff34d399" or (delta < 0 and "|cfff87171" or "|cff94a3b8")
    local sign = delta > 0 and "+" or ""
    return color .. Addon:L("UPGRADE_LINE", sign .. tostring(delta)) .. "|r"
end

-- data arrived: sessions that waited for it are evaluated again
function ItemRules:OnItemInfo(itemID)
    if not itemID or not self.waiting[itemID] then return end
    self.waiting[itemID] = false -- asked once per session: data that cannot be loaded must not be requested in a loop
    local engine = Addon.RollEngine
    if not engine or not Addon.RollStageUI then return end
    for _, session in pairs(engine.activeItemRolls or {}) do
        if session.upgradePending and not session.settled then
            self:Evaluate(session)
            if session.upgrade ~= nil or not session.upgradePending then
                Addon.RollStageUI:UpdateCard(session, nil)
            end
        end
    end
end
