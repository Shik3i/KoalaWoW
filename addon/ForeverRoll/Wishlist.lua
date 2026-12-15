local _, Addon = ...

-- C14: the wish list of the character. The player's own data, like the debt book: it is not part of the history, so no
-- limit, no prune, no "clear history" and no profile switch touches it. Removing an entry can be undone.
-- Nothing here rolls: a hit only marks the card (golden border, tone, top place); the click stays with the player.
local tinsert, ipairs, pairs, tostring, tonumber, type = table.insert, ipairs, pairs, tostring, tonumber, type
local sort = table.sort

local Wishlist = {}
Addon.Wishlist = Wishlist

local MAX_ENTRIES = 200

-- the table of the active character; nil as long as the character is not known
function Wishlist:Mine(create)
    Addon:EnsureDB()
    local key = Addon:GetCharKey()
    if not key then return nil end
    local t = ForeverRollDB.wishlist[key]
    if type(t) ~= "table" and create then
        t = {}
        ForeverRollDB.wishlist[key] = t
    end
    return type(t) == "table" and t or nil
end

function Wishlist:Has(itemID)
    itemID = tonumber(itemID)
    if not itemID then return false end
    local t = self:Mine()
    return t ~= nil and t[itemID] ~= nil
end

-- Forever Leveling BiS (its documented API, version 6 and up): the items the player starred on any list they see. Read at
-- the moment of a roll, never copied or saved (its terms). Items an alt put on an account list are left out: the golden
-- card is for the items of this character. Every answer of another addon is checked, nothing here can raise an error.
local function LevelingBiSHas(itemID)
    local api = _G.ForeverLevelingBiS_API
    if type(api) ~= "table" or (tonumber(api.version) or 1) < 6 or type(api.GetWishLists) ~= "function" then return false end
    local ok, lists = pcall(api.GetWishLists)
    if not ok or type(lists) ~= "table" then return false end
    for _, list in ipairs(lists) do
        if type(list) == "table" and type(list.items) == "table" then
            for _, item in ipairs(list.items) do
                if type(item) == "table" and tonumber(item.id) == itemID and item.by == nil then return true end
            end
        end
    end
    return false
end

-- "OWN" (the list of this addon), "LEVELING_BIS" or nil. Only for rolls: switched off = no hit.
function Wishlist:WishSource(itemID)
    itemID = tonumber(itemID)
    local cfg = Addon:GetConfig()
    if not itemID or not cfg.wishlistEnabled then return nil end
    if self:Has(itemID) then return "OWN" end
    if cfg.wishFromLevelingBiS and LevelingBiSHas(itemID) then return "LEVELING_BIS" end
    return nil
end

function Wishlist:IsWished(itemID)
    return self:WishSource(itemID) ~= nil
end

function Wishlist:Count()
    local n = 0
    for _ in pairs(self:Mine() or {}) do n = n + 1 end
    return n
end

-- newest first
function Wishlist:List()
    local list = {}
    for _, e in pairs(self:Mine() or {}) do list[#list + 1] = e end
    sort(list, function(a, b)
        if (a.addedAt or 0) ~= (b.addedAt or 0) then return (a.addedAt or 0) > (b.addedAt or 0) end
        return (a.id or 0) > (b.id or 0)
    end)
    return list
end

function Wishlist:Refresh()
    if Addon.HistoryUI and Addon.HistoryUI.Refresh then Addon.HistoryUI:Refresh() end
end

-- link: an item link. Returns "ADDED" | "REMOVED" | nil (not an item / list full / character unknown)
function Wishlist:Toggle(link)
    local id = Addon:GetItemIDFromLink(link)
    if not id then return nil end
    if self:Has(id) then
        self:Remove(id)
        return "REMOVED"
    end
    local t = self:Mine(true)
    if not t or self:Count() >= MAX_ENTRIES then return nil end
    local name = Addon:GetItemData(link)
    t[id] = { id = id, name = name or ("item:" .. id), link = link, addedAt = (time and time()) or 0 }
    self:Refresh()
    return "ADDED"
end

-- ---------------------------------------------------------------------------------------------------
-- text import: item links, item strings, Wowhead addresses and plain ID lists (nothing is saved before Apply)
-- ---------------------------------------------------------------------------------------------------
local MAX_ITEM_ID = 999999
local MAX_SHOWN = 5

-- does the client know this ID? (the static item table of the client, no cache needed). Without that API everything passes.
local function KnownItem(id)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not get then return true end
    local ok, got = pcall(get, "item:" .. id)
    return ok and type(got) == "number"
end

-- every ID of a text, in order and once. A chat box doubles every "|" it is given, so only the "item:" part is searched
-- ("item:12345" in links and item strings, "item=12345" in Wowhead addresses). A bare number counts only on a line that
-- holds nothing else but numbers and separators, so "+12 Stamina" or "Level 60" of a pasted guide are never taken.
-- Returns { ids = {...}, dup = n, names = {...} } (names: lines with a [name] and no ID, which cannot be looked up).
function Wishlist:ParseText(text)
    local out, seen = { ids = {}, dup = 0, names = {} }, {}
    local function add(n)
        n = tonumber(n)
        if not n then return end
        if seen[n] then
            out.dup = out.dup + 1
        else
            seen[n] = true
            out.ids[#out.ids + 1] = n
        end
    end
    for line in tostring(text or ""):gmatch("[^\r\n]+") do
        local found = false
        for n in line:gmatch("item[:=](%d+)") do
            found = true
            add(n)
        end
        if not found then
            if line:match("^[%d%s,;]+$") then
                for n in line:gmatch("%d+") do add(n) end
            else
                local name = line:match("%[([^%]]+)%]")
                if name and #out.names < 50 then out.names[#out.names + 1] = name end
            end
        end
    end
    return out
end

-- what an import would do: { new = {ids}, known = n, dup = n, invalid = {ids}, names = {...}, over = n, room = n }
function Wishlist:PlanImport(text)
    local parsed = self:ParseText(text)
    local plan = { new = {}, known = 0, dup = parsed.dup, invalid = {}, names = parsed.names, over = 0 }
    local room = MAX_ENTRIES - self:Count()
    plan.room = math.max(room, 0)
    for _, id in ipairs(parsed.ids) do
        if id < 1 or id > MAX_ITEM_ID or not KnownItem(id) then
            plan.invalid[#plan.invalid + 1] = id
        elseif self:Has(id) then
            plan.known = plan.known + 1
        elseif #plan.new < plan.room then
            plan.new[#plan.new + 1] = id
        else
            plan.over = plan.over + 1
        end
    end
    return plan
end

-- the link and the name once the client has them (an ID from a text has none at first); true when something was filled in
function Wishlist:Resolve(entry)
    if type(entry) ~= "table" or not entry.id then return false end
    if entry.link and entry.link:find("|H", 1, true) then return false end
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get then return false end
    local name, link = get("item:" .. entry.id)
    if type(name) == "string" and type(link) == "string" and link:find("|H", 1, true) then
        entry.name, entry.link = name, link
        return true
    end
    if C_Item and C_Item.RequestLoadItemDataByID and not self.requested[entry.id] then
        self.requested[entry.id] = true
        pcall(C_Item.RequestLoadItemDataByID, entry.id)
    end
    return false
end
Wishlist.requested = {}

-- puts the new items of a plan on the list as one step (one undo takes all of them back). Returns the number added.
function Wishlist:ApplyImport(plan)
    if not plan or #plan.new == 0 then return 0 end
    local t = self:Mine(true)
    if not t then return 0 end
    local now, entries = (time and time()) or 0, {}
    for i, id in ipairs(plan.new) do
        if not t[id] and self:Count() < MAX_ENTRIES then
            -- the first of a paste is the newest, so the list reads in the order of the text
            local entry = { id = id, name = "item:" .. id, addedAt = now + (#plan.new - i) / 1000 }
            t[id] = entry
            self:Resolve(entry)
            entries[#entries + 1] = entry
        end
    end
    if #entries > 0 and Addon.History then
        Addon.History:PushOp({ kind = "WISH_IMPORT", charKey = Addon:GetCharKey(), entries = entries })
    end
    self:Refresh()
    return #entries
end

-- undo of an import (called by History:Undo): takes back exactly what it added, unless the entry was replaced since
function Wishlist:UndoImport(charKey, entries)
    Addon:EnsureDB()
    local t = charKey and ForeverRollDB.wishlist[charKey]
    if type(t) ~= "table" then return end
    for _, e in ipairs(entries or {}) do
        if t[e.id] == e then t[e.id] = nil end
    end
end

-- the lines of the preview, also used by /fr wish import
function Wishlist:ImportSummary(plan)
    local L = function(...) return Addon:L(...) end
    local lines = { L("WISH_IMP_SUM", #plan.new, plan.known + plan.dup, #plan.invalid + #plan.names) }
    if plan.over > 0 then lines[#lines + 1] = "|cfffbbf24" .. L("WISH_IMP_FULL", plan.over, MAX_ENTRIES) .. "|r" end
    local shown = {}
    for _, id in ipairs(plan.invalid) do
        if #shown < MAX_SHOWN then shown[#shown + 1] = tostring(id) end
    end
    for _, name in ipairs(plan.names) do
        if #shown < MAX_SHOWN then shown[#shown + 1] = "[" .. name .. "]" end
    end
    local rest = #plan.invalid + #plan.names - #shown
    if #shown > 0 then
        lines[#lines + 1] = L("WISH_IMP_BAD", table.concat(shown, ", ") .. (rest > 0 and (" +" .. rest) or ""))
    end
    return table.concat(lines, "\n")
end

function Wishlist:Remove(itemID)
    local t = self:Mine()
    local entry = t and t[tonumber(itemID)]
    if not entry then return false end
    t[entry.id] = nil
    if Addon.History then Addon.History:PushOp({ kind = "WISH", charKey = Addon:GetCharKey(), entry = entry }) end
    self:Refresh()
    return true
end

-- undo of a removal (called by History:Undo)
function Wishlist:Restore(charKey, entry)
    Addon:EnsureDB()
    if not charKey or not entry or not entry.id then return end
    local t = ForeverRollDB.wishlist[charKey]
    if type(t) ~= "table" then
        t = {}
        ForeverRollDB.wishlist[charKey] = t
    end
    t[entry.id] = entry
end

function Wishlist:Describe(entry)
    if entry.id and not (entry.link and entry.link:find("|H", 1, true)) then self:Resolve(entry) end
    return (entry.link and tostring(entry.link):match("%[(.-)%]")) or entry.name or ("item:" .. tostring(entry.id))
end

-- /fr wish [item link]: with a link the item is added or removed, without one the list is printed; /fr wish import: the text import
function Wishlist:Slash(arg)
    arg = arg or ""
    local imp = arg:match("^%s*[Ii][Mm][Pp][Oo][Rr][Tt]%s*(.*)$") -- before the link branch: "import" opens the window
    if imp then
        if Addon.HistoryUI and Addon.HistoryUI.ShowWishImport then Addon.HistoryUI:ShowWishImport(imp) end
        return
    end
    local link = arg:match("|H(item:[^|]+)|h")
    if link then
        local full = arg:match("(|c%x+|Hitem:.-|h%[.-%]|h|r)") or arg:match("(|cn[%w_]+:|Hitem:.-|h%[.-%]|h|r)") or arg:match("(|Hitem:.-|h%[.-%]|h)") or link
        local name = full:match("%[(.-)%]") or tostring(Addon:GetItemIDFromLink(link))
        local result = self:Toggle(full)
        if result == "ADDED" then
            Addon:Print(Addon:L("WISH_ADDED", name))
        elseif result == "REMOVED" then
            Addon:Print(Addon:L("WISH_REMOVED_UNDO", name))
        else
            Addon:Print(Addon:L("WISH_ERR"))
        end
        return
    end
    local list = self:List()
    if #list == 0 then
        Addon:Print(Addon:L("WISH_EMPTY"))
        return
    end
    for _, e in ipairs(list) do Addon:Print(e.link or self:Describe(e)) end
end
