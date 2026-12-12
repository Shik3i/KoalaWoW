local _, Addon = ...

-- C18: the personal drop table. What the player's own saved runs showed per instance, boss and item. It is an
-- observation of those runs and nothing else: no percentages, no claim about the game. Everything is computed from
-- the stored history; nothing is written to the SavedVariables. The index is built when the table is first asked for
-- and kept until the history changes (History.version moves on every record, deletion, undo, prune and clear).
local ipairs, pairs, type, tostring, tonumber = ipairs, pairs, type, tostring, tonumber
local strlower, strfind = string.lower, string.find
local sort = table.sort

local Drops = { cache = { by = {} }, builds = 0 }
Addon.Drops = Drops

-- a line of direct loot this close to a rolled drop of the same item is that drop's loot message, not a second drop
local MERGE_SECONDS = 120

local COUNTED = { WON = true, ALL_PASSED = true, DIRECT_LOOT = true }

local function ItemIDOf(item)
    local id = tonumber(item.itemID)
    if id then return id end
    if type(item.itemLink) == "string" then return Addon:GetItemIDFromLink(item.itemLink) end
    return nil
end

local function IsSimulated(item)
    return item.isSimulated or (type(item.id) == "string" and item.id:sub(1, 4) == "sim_")
end

-- Instances are told apart by their ID (names depend on the client language) and by difficulty (only the name of it
-- is stored). The open world is one group, a run without any ID is grouped by the name it carries.
local function GroupOf(run)
    local id = run.instanceID
    local diff = type(run.difficultyName) == "string" and run.difficultyName or ""
    if type(id) == "number" and id > 0 then return "i" .. id .. "|" .. diff, "INSTANCE", id, diff end
    if id == 0 then return "world", "WORLD", 0, "" end
    local name = type(run.instanceName) == "string" and run.instanceName or ""
    if name ~= "" then return "n|" .. name, "NAMED", nil, "" end
    return "?", "UNKNOWN", nil, ""
end

local function NewGroup(key, kind, id, diff)
    return { key = key, kind = kind, instanceID = id, difficulty = diff, runs = 0, drops = 0, mine = 0, last = -1,
        bosses = {}, bossBy = {}, itemCount = 0 }
end

local function BossOf(g, kind, name)
    local key = kind == "BOSS" and ("b|" .. name) or ("\1" .. kind)
    local b = g.bossBy[key]
    if not b then
        b = { key = key, kind = kind, name = name, items = {}, itemBy = {}, drops = 0, last = 0 }
        g.bossBy[key] = b
        g.bosses[#g.bosses + 1] = b
    end
    return b
end

local function AddUnits(b, id, entry, units, got, at)
    local it = b.itemBy[id]
    if not it then
        it = { itemID = id, seen = 0, mine = 0, last = -1 }
        b.itemBy[id] = it
        b.items[#b.items + 1] = it
    end
    it.seen = it.seen + units
    it.mine = it.mine + got
    b.drops = b.drops + units
    if at > b.last then b.last = at end
    if at > it.last then -- the newest entry names the item (language, link, icon)
        it.last = at
        local name = type(entry.itemName) == "string" and entry.itemName ~= "" and entry.itemName
            or (type(entry.itemLink) == "string" and entry.itemLink:match("%[(.-)%]")) or ("item:" .. id)
        it.name, it.lname = name, strlower(name)
        it.link = type(entry.itemLink) == "string" and entry.itemLink or nil
        it.texture = entry.texture
        it.quality = tonumber(entry.quality) or 1
    end
end

-- the drops of one run: { id, boss (or nil), entry, got } for rolled items and { id, direct = true, units, ... } for loot
-- nobody rolled for. Every real drop is one row however many players rolled; a direct line that belongs to a rolled
-- drop (same item, close in time, same player) is not a second one.
local function RunDrops(run, owner)
    local rolled, directs = {}, {}
    if type(run.items) ~= "table" then return rolled end
    for i, item in ipairs(run.items) do
        if type(item) == "table" and not item.deleted and COUNTED[item.outcome] and not IsSimulated(item) then
            local id = ItemIDOf(item)
            if id then
                local at = tonumber(item.timestamp) or tonumber(run.updatedAt) or tonumber(run.startedAt) or 0
                local rec = { id = id, entry = item, at = at, order = i }
                if item.outcome == "DIRECT_LOOT" then directs[#directs + 1] = rec else rolled[#rolled + 1] = rec end
            end
        end
    end
    sort(directs, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.order < b.order end)
    local claimed = {}
    local out = {}
    for _, d in ipairs(directs) do
        local units = tonumber(d.entry.count) or 1
        if units < 1 then units = 1 end
        local best, bestDt, bestExact -- the roll this player won comes before one nobody won, however close that is
        for _, r in ipairs(rolled) do
            if r.id == d.id and not claimed[r] then
                local dt = r.at > d.at and (r.at - d.at) or (d.at - r.at)
                local known = r.entry.winner and d.entry.winner
                local exact = known and Addon:NormalizePlayerKey(r.entry.winner) == Addon:NormalizePlayerKey(d.entry.winner) or false
                if dt <= MERGE_SECONDS and (exact or not known)
                    and (not best or (exact and not bestExact) or (exact == bestExact and dt < bestDt)) then
                    best, bestDt, bestExact = r, dt, exact
                end
            end
        end
        if best then
            claimed[best] = d
            units = units - 1
        end
        if units > 0 then
            out[#out + 1] = { id = d.id, direct = true, entry = d.entry, at = d.at, units = units,
                got = owner(d.entry.winner) and units or 0 }
        end
    end
    for _, r in ipairs(rolled) do
        local e = r.entry
        local got = (e.outcome == "WON" and owner(e.winner)) or (claimed[r] and owner(claimed[r].entry.winner)) or false
        local boss = type(e.boss) == "string" and e.boss ~= "" and e.boss or nil
        out[#out + 1] = { id = r.id, boss = boss, entry = e, at = r.at, units = 1, got = got and 1 or 0 }
    end
    return out
end

local function Build(self, charKey)
    Addon:EnsureDB()
    self.builds = self.builds + 1
    local groups, byKey = {}, {}
    for _, run in ipairs(ForeverRollDB.runs) do
        if type(run) == "table" and (charKey == "" or (type(run.char) == "string" and Addon:NormalizePlayerKey(run.char) == charKey)) then
            local ownerChar = run.char
            local list = RunDrops(run, function(name)
                return Addon.History.IsOwner(ownerChar, name)
            end)
            if #list > 0 then
                local key, kind, id, diff = GroupOf(run)
                local g = byKey[key]
                if not g then
                    g = NewGroup(key, kind, id, diff)
                    byKey[key] = g
                    groups[#groups + 1] = g
                end
                local at = tonumber(run.updatedAt) or tonumber(run.startedAt) or 0
                g.runs = g.runs + 1
                if at > g.last then
                    g.last = at
                    g.name = type(run.instanceName) == "string" and run.instanceName ~= "" and run.instanceName or g.name
                end
                for _, d in ipairs(list) do
                    local b = d.direct and BossOf(g, "DIRECT") or (d.boss and BossOf(g, "BOSS", d.boss) or BossOf(g, "NONE"))
                    AddUnits(b, d.id, d.entry, d.units, d.got, d.at)
                    g.drops, g.mine = g.drops + d.units, g.mine + d.got
                end
            end
        end
    end
    local diffs = {}
    for _, g in ipairs(groups) do
        if g.kind == "INSTANCE" then diffs[g.instanceID] = (diffs[g.instanceID] or 0) + 1 end
    end
    local RANK = { BOSS = 1, NONE = 2, DIRECT = 3 }
    for _, g in ipairs(groups) do
        g.multiDiff = g.kind == "INSTANCE" and diffs[g.instanceID] > 1
        for _, b in ipairs(g.bosses) do
            sort(b.items, function(x, y)
                if x.seen ~= y.seen then return x.seen > y.seen end
                if x.lname ~= y.lname then return x.lname < y.lname end
                return x.itemID < y.itemID
            end)
            g.itemCount = g.itemCount + #b.items
        end
        sort(g.bosses, function(x, y)
            if RANK[x.kind] ~= RANK[y.kind] then return RANK[x.kind] < RANK[y.kind] end
            if x.last ~= y.last then return x.last > y.last end
            return (x.name or "") < (y.name or "")
        end)
    end
    sort(groups, function(x, y)
        if x.last ~= y.last then return x.last > y.last end
        return x.key < y.key
    end)
    return { groups = groups, byKey = byKey }
end

-- Q5: where an item dropped, over all characters: { seen, mine, group, boss } of the place it was seen most. nil = never.
function Drops:Where(itemID)
    itemID = tonumber(itemID)
    if not itemID then return nil end
    local idx = self:Get(nil)
    if not idx.where then
        local w = {}
        for _, g in ipairs(idx.groups) do
            for _, b in ipairs(g.bosses) do
                for _, it in ipairs(b.items) do
                    local x = w[it.itemID]
                    if not x then
                        x = { seen = 0, mine = 0, best = 0 }
                        w[it.itemID] = x
                    end
                    x.seen, x.mine = x.seen + it.seen, x.mine + it.mine
                    if it.seen > x.best then x.best, x.group, x.boss = it.seen, g, b end
                end
            end
        end
        idx.where = w
    end
    return idx.where[itemID]
end

function Drops:WhereText(itemID)
    local w = self:Where(itemID)
    if not w then return Addon:L("WISH_NOT_SEEN") end
    local place = self:GroupName(w.group)
    if w.boss and w.boss.kind == "BOSS" then place = place .. " - " .. self:BossName(w.boss) end
    return Addon:L("WISH_WHERE", place, w.seen, w.mine)
end

-- the index for all characters (char = nil) or one; built once per state of the history
function Drops:Get(char)
    Addon:EnsureDB()
    local runs = ForeverRollDB.runs
    local version = Addon.History and Addon.History.version or 0
    local c = self.cache
    if c.version ~= version or c.runs ~= runs or c.n ~= #runs then
        c = { version = version, runs = runs, n = #runs, by = {} }
        self.cache = c
    end
    local charKey = (type(char) == "string" and char ~= "") and Addon:NormalizePlayerKey(char) or ""
    local idx = c.by[charKey]
    if not idx then
        idx = Build(self, charKey)
        c.by[charKey] = idx
    end
    return idx
end

function Drops:GroupName(g)
    local name
    if g.kind == "WORLD" then
        name = Addon:L("HIST_OPEN_WORLD")
    elseif g.name and g.name ~= "" then
        name = g.name
    else
        name = Addon:L("DROPS_UNKNOWN_PLACE")
    end
    if g.multiDiff and g.difficulty ~= "" then name = name .. " (" .. g.difficulty .. ")" end
    return name
end

function Drops:BossName(b)
    if b.kind == "NONE" then return Addon:L("DROPS_BOSS_NONE") end
    if b.kind == "DIRECT" then return Addon:L("DROPS_DIRECT") end
    return b.name
end

-- what a search text (lower case) and a quality (-1 = any) leave of one group: { { boss = b, items = { ... } } }, n
-- The name of the instance or of a boss that matches keeps everything below it.
function Drops:Visible(g, needle, quality)
    needle = needle or ""
    local filterQ = type(quality) == "number" and quality >= 0
    local groupHit = needle ~= "" and strfind(strlower(self:GroupName(g)), needle, 1, true) ~= nil
    local out, count = {}, 0
    for _, b in ipairs(g.bosses) do
        local bossHit = groupHit or (needle ~= "" and strfind(strlower(self:BossName(b)), needle, 1, true) ~= nil)
        local items
        for _, it in ipairs(b.items) do
            if (not filterQ or it.quality == quality) and (needle == "" or bossHit or strfind(it.lname, needle, 1, true)) then
                items = items or {}
                items[#items + 1] = it
            end
        end
        if items then
            out[#out + 1] = { boss = b, items = items }
            count = count + #items
        end
    end
    return out, count
end

function Drops:CountVisible(g, needle, quality)
    if (needle or "") == "" and not (type(quality) == "number" and quality >= 0) then return g.itemCount end
    local _, n = self:Visible(g, needle, quality)
    return n
end
