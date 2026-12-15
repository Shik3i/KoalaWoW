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
    return (entry.link and tostring(entry.link):match("%[(.-)%]")) or entry.name or ("item:" .. tostring(entry.id))
end

-- /fr wish [item link]: with a link the item is added or removed, without one the list is printed
function Wishlist:Slash(arg)
    arg = arg or ""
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
