local addonName, GC = ...

-- GoldClock: what you pick up, in money and items, per session and with a stopwatch.
-- Model: a tracker remembers your bags when it starts (base). An item counts as picked up when you have more of it
-- than at the start; money counts when it rises. Vendor, trade, mail, bank and auction windows do not count: while
-- one is open (and while a tracker is paused) the tracker holds still, and what changed meanwhile is taken into its
-- base afterwards. Selling a picked-up item therefore never counts twice. Nothing is ever done for the player.

local type, tonumber, pairs, ipairs, pcall, floor, format = type, tonumber, pairs, ipairs, pcall, math.floor, string.format
local tsort = table.sort

local RELOAD_SECONDS = 300 -- a login this soon after the last save continues the session (a /reload)
local IDLE_SECONDS = 300 -- optional idle pause: after this long without a pickup the stopwatch stands still
local HISTORY_MAX = 200
local PRICE_SECONDS = 60
local MAX_COPPER = 100000 * 10000

GC.TRACKERS = { "session", "watch" }

local function Safe(v)
    if canaccessvalue and not canaccessvalue(v) then
        return nil
    end
    return v
end
GC.Safe = Safe

local function Sane(v)
    v = tonumber(Safe(v))
    if not v or v ~= v or v <= 0 or v > MAX_COPPER then return nil end
    return floor(v + 0.5)
end

function GC:Now()
    return time and time() or 0
end

function GC:Print(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cffffd24dGoldClock|r: " .. tostring(msg))
    end
end

-- "12g 05s 30c"; whole gold above 1000g
-- how money looks: coin symbols, plain letters or coloured letters; silver and copper can be left out
GC.COIN_STYLES = { "ICON", "PLAIN", "COLOR" }
local COIN_COLOR = { g = "|cffffd24d", s = "|cffc7c7cf", c = "|cffeda55f" }
local COIN_ICON = { g = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t", s = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t",
    c = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t" }
local UNITS = { "g", "s", "c" }

local function Coin(style, v, unit, pad)
    local num = pad and format("%02d", v) or tostring(v)
    if style == "ICON" then return num .. COIN_ICON[unit] end
    if style == "PLAIN" then return num .. unit end
    return num .. COIN_COLOR[unit] .. unit .. "|r"
end

function GC:Money(copper)
    copper = floor(tonumber(copper) or 0)
    local neg = copper < 0
    if neg then copper = -copper end
    local db = self.db
    local style = db and db.coins or "COLOR"
    local showSilver = not db or db.showSilver ~= false
    local showCopper = showSilver and (not db or db.showCopper ~= false)
    local v = { floor(copper / 10000), floor(copper % 10000 / 100), copper % 100 }
    -- from the largest unit there is down to the smallest one shown; a small amount still shows its own unit
    local top = v[1] > 0 and 1 or v[2] > 0 and 2 or 3
    local low = v[1] >= 1000 and 1 or math.max(top, showCopper and 3 or showSilver and 2 or 1)
    local parts = {}
    for u = top, low do parts[#parts + 1] = Coin(style, v[u], UNITS[u], u > top) end
    local text = table.concat(parts, " ")
    return neg and ("-" .. text) or text
end

function GC:Duration(sec)
    sec = floor(tonumber(sec) or 0)
    return format("%d:%02d:%02d", floor(sec / 3600), floor(sec % 3600 / 60), sec % 60)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- saved data
-- ---------------------------------------------------------------------------------------------------------------------
local DEFAULTS = { shown = true, locked = false, expanded = false, view = "SESSION", idlePause = false, coins = "COLOR",
    showSilver = true, showCopper = true }

function GC:CharKey()
    local name, realm = UnitName and UnitName("player")
    name, realm = Safe(name), Safe(realm)
    if type(realm) ~= "string" or realm == "" then
        realm = GetRealmName and Safe(GetRealmName()) or ""
    end
    return tostring(name or "?") .. "-" .. tostring(realm or "")
end

function GC:InitDB()
    if type(GoldClockDB) ~= "table" then GoldClockDB = {} end
    local db = GoldClockDB
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = v end
    end
    if type(db.chars) ~= "table" then db.chars = {} end
    if type(db.history) ~= "table" then db.history = {} end
    if db.goal ~= nil and (type(db.goal) ~= "number" or db.goal <= 0) then db.goal = nil end
    local key = self:CharKey()
    if type(db.chars[key]) ~= "table" then db.chars[key] = {} end
    self.db, self.char = db, db.chars[key]
end

local function ZoneName()
    local z = (GetRealZoneText and Safe(GetRealZoneText())) or (GetZoneText and Safe(GetZoneText()))
    if type(z) ~= "string" or z == "" then z = "?" end
    return z
end
GC.ZoneName = ZoneName

local function NewTracker(running, counts, now)
    local base = {}
    for id, n in pairs(counts or {}) do base[id] = n end
    return { elapsed = 0, since = running and now or nil, money = 0, questMoney = 0, base = base, startedAt = now,
        lastPick = now, idle = 0, gainSum = 0, zones = {}, zone = ZoneName(), zoneMark = 0 }
end

local function ValidTracker(t)
    return type(t) == "table" and type(t.base) == "table" and type(t.elapsed) == "number" and type(t.money) == "number"
end

function GC:Tracker(which)
    return self.char and self.char[which]
end

-- ---------------------------------------------------------------------------------------------------------------------
-- bags
-- ---------------------------------------------------------------------------------------------------------------------
local function SlotInfo(bag, slot)
    local C = C_Container
    if C and C.GetContainerItemInfo then
        local ok, info = pcall(C.GetContainerItemInfo, bag, slot)
        info = ok and Safe(info) or nil
        if type(info) ~= "table" then return nil end
        return tonumber(Safe(info.itemID)), tonumber(Safe(info.stackCount)), Safe(info.isBound) == true
    end
    if GetContainerItemInfo then
        local ok, _, count, _, _, _, _, _, _, _, id, bound = pcall(GetContainerItemInfo, bag, slot)
        if not ok then return nil end
        return tonumber(Safe(id)), tonumber(Safe(count)), Safe(bound) == true
    end
    return nil
end

local function NumSlots(bag)
    local fn = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    if not fn then return 0 end
    local ok, n = pcall(fn, bag)
    return ok and tonumber(Safe(n)) or 0
end

-- items ever seen soulbound in this session: a picked-up bound item that left the bags keeps its vendor price
GC.boundSeen = {}

-- itemID -> count over the backpack and the bags (the reagent bag too where the client has one)
function GC:ScanBags()
    local counts, bound = {}, {}
    local seen = self.boundSeen
    local last = (tonumber(NUM_BAG_SLOTS) or 4) + (tonumber(NUM_REAGENTBAG_SLOTS) or 0)
    for bag = 0, last do
        for slot = 1, NumSlots(bag) do
            local id, n, isBound = SlotInfo(bag, slot)
            if id and n and n > 0 then
                counts[id] = (counts[id] or 0) + n
                if bound[id] == nil or not isBound then bound[id] = isBound end
            end
        end
    end
    for id, b in pairs(bound) do
        if b then seen[id] = true end
    end
    self.counts, self.bound = counts, bound
    return counts
end

function GC:Counts()
    return self.counts or self:ScanBags()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- holding still: paused trackers and open vendor / trade / mail / bank / auction windows
-- ---------------------------------------------------------------------------------------------------------------------
GC.busy = {}

function GC:IsBusy()
    return next(self.busy) ~= nil
end

function GC:IsFrozen(t)
    return not t.since or self:IsBusy()
end

-- what changed between two bag states goes into the base: it was not picked up. The base may go below zero: a
-- picked-up item sold at a vendor or put into the bank stays picked up.
local function Absorb(t, from, to)
    local ids = {}
    for id in pairs(from) do ids[id] = true end
    for id in pairs(to) do ids[id] = true end
    for id in pairs(ids) do
        local d = (to[id] or 0) - (from[id] or 0)
        if d ~= 0 then
            local b = (t.base[id] or 0) + d
            t.base[id] = b ~= 0 and b or nil
        end
    end
end

local function Copy(counts)
    local o = {}
    for id, n in pairs(counts) do o[id] = n end
    return o
end

-- runs fn and keeps every tracker's hold in step with its frozen state
function GC:Change(fn)
    local before = {}
    for _, w in ipairs(self.TRACKERS) do
        local t = self:Tracker(w)
        if t then before[w] = self:IsFrozen(t) end
    end
    fn()
    local counts = self:ScanBags()
    for _, w in ipairs(self.TRACKERS) do
        local t = self:Tracker(w)
        if t then
            local now = self:IsFrozen(t)
            local was = before[w]
            if was == nil then was = now end
            if now and not was then
                t.hold = Copy(counts)
            elseif was and not now then
                if type(t.hold) == "table" then Absorb(t, t.hold, counts) end
                t.hold = nil
            elseif now and type(t.hold) ~= "table" then
                t.hold = Copy(counts)
            end
        end
    end
    if self.UI then self.UI:Refresh() end
end

function GC:SetBusy(kind, on)
    self:Change(function()
        self.busy[kind] = on or nil
    end)
    if not on and GetMoney then self.lastMoney = tonumber(Safe(GetMoney())) end -- what changed meanwhile was not picked up
end

-- ---------------------------------------------------------------------------------------------------------------------
-- trackers
-- ---------------------------------------------------------------------------------------------------------------------
-- the clock time a tracker ran
function GC:RawElapsed(t)
    if not t then return 0 end
    local e = t.elapsed
    if t.since then e = e + math.max(0, self:Now() - t.since) end
    return e
end

-- the optional idle pause (stopwatch only): time after IDLE_SECONDS without a pickup does not count, until the
-- next pickup. Nothing is held still: the next pickup counts as usual.
function GC:IdleOn(t)
    return self.db and self.db.idlePause and t ~= nil and t == self:Tracker("watch") or false
end

function GC:IdleNow(t)
    if not self:IdleOn(t) or not t.since or type(t.lastPick) ~= "number" then return 0 end
    return math.max(0, self:Now() - t.lastPick - IDLE_SECONDS)
end

function GC:IsIdle(t)
    return self:IdleNow(t) > 0
end

-- the time that counts: idle time once left out stays out, also after the option is switched off
function GC:Elapsed(t)
    if not t then return 0 end
    local e = self:RawElapsed(t) - (tonumber(t.idle) or 0) - self:IdleNow(t)
    return math.max(0, e)
end

-- a pickup: money or an item more than before
function GC:Picked(t)
    if not t or not t.since then return end
    local now = self:Now()
    if self:IdleOn(t) and type(t.lastPick) == "number" then
        t.idle = (tonumber(t.idle) or 0) + math.max(0, now - t.lastPick - IDLE_SECONDS)
    end
    t.lastPick = now
end

function GC:SetIdlePause(on)
    local t = self:Tracker("watch")
    if t and t.since then
        if on then
            t.lastPick = self:Now()
        else
            t.idle = (tonumber(t.idle) or 0) + self:IdleNow(t) -- the idle time so far stays out
        end
    end
    self.db.idlePause = on and true or false
    if self.UI then self.UI:Refresh() end
end

local function GainSum(t, counts)
    local sum = 0
    for id, n in pairs(counts) do
        local d = n - (t.base[id] or 0)
        if d > 0 then sum = sum + d end
    end
    return sum
end

-- ---------------------------------------------------------------------------------------------------------------------
-- zones of a stopwatch run: its active time is booked on the zone it was spent in
-- ---------------------------------------------------------------------------------------------------------------------
function GC:MarkZone(t)
    if not t then return end
    if type(t.zones) ~= "table" then t.zones = {} end
    local e = self:Elapsed(t)
    local d = e - (tonumber(t.zoneMark) or 0)
    local z = type(t.zone) == "string" and t.zone or ZoneName()
    if d > 0 then t.zones[z] = (t.zones[z] or 0) + d end
    t.zone, t.zoneMark = ZoneName(), e
end

local function MainZone(t)
    local best, secs = nil, -1
    for z, s in pairs(type(t.zones) == "table" and t.zones or {}) do
        if s > secs or (s == secs and z < best) then best, secs = z, s end
    end
    return best or ZoneName()
end

function GC:StartWatch()
    local t = self:Tracker("watch")
    if t and t.since then return false end
    self:Change(function()
        if not t then
            self.char.watch = NewTracker(true, self:ScanBags(), self:Now())
        else
            t.since = self:Now()
            t.lastPick = t.since -- a pause is no idle time
            t.zone = ZoneName()
        end
    end)
    return true
end

function GC:PauseWatch()
    local t = self:Tracker("watch")
    if not t or not t.since then return false end
    self:Change(function()
        self:MarkZone(t)
        t.idle = (tonumber(t.idle) or 0) + self:IdleNow(t)
        t.elapsed = self:RawElapsed(t)
        t.since = nil
    end)
    return true
end

-- ends the stopwatch run; a run of at least a minute with something picked up goes into the history
function GC:ResetWatch()
    local t = self:Tracker("watch")
    local entry
    if t then
        self:MarkZone(t)
        local r = self:Result("watch")
        if r.elapsed >= 60 and r.total > 0 then
            local name = self:CharKey():match("^(.-)%-[^%-]*$") or self:CharKey()
            entry = { at = tonumber(t.startedAt) or self:Now(), char = name, zone = MainZone(t), secs = floor(r.elapsed),
                total = r.total, perHour = r.perHour, loot = r.lootMoney, quest = r.questMoney, items = r.itemValue,
                junk = r.junkValue }
            local h = self.db.history
            h[#h + 1] = entry
            while #h > HISTORY_MAX do table.remove(h, 1) end
        end
    end
    self.char.watch = nil
    if self.UI then self.UI:Refresh() end
    return entry
end

function GC:ClearHistory()
    self.db.history = {}
    if self.UI then self.UI:Refresh() end
end

-- the zones by their average gold per hour over all runs there (a run counts for its main zone)
function GC:BestZones(n)
    local by, list = {}, {}
    for _, e in ipairs(self.db.history) do
        if type(e) == "table" and type(e.zone) == "string" and tonumber(e.secs) and tonumber(e.total) then
            local z = by[e.zone]
            if not z then
                z = { zone = e.zone, runs = 0, secs = 0, total = 0, best = 0 }
                by[e.zone] = z
                list[#list + 1] = z
            end
            z.runs, z.secs, z.total = z.runs + 1, z.secs + e.secs, z.total + e.total
            z.best = math.max(z.best, tonumber(e.perHour) or 0)
        end
    end
    for _, z in ipairs(list) do z.perHour = z.secs > 0 and floor(z.total * 3600 / z.secs + 0.5) or 0 end
    tsort(list, function(a, b)
        if a.perHour ~= b.perHour then return a.perHour > b.perHour end
        return a.zone < b.zone
    end)
    while n and #list > n do table.remove(list) end
    return list
end

function GC:RecentRuns(n)
    local out, h = {}, self.db.history
    for i = #h, math.max(1, #h - (n or #h) + 1), -1 do out[#out + 1] = h[i] end
    return out
end

-- ---------------------------------------------------------------------------------------------------------------------
-- a goal: "100g", "50g 20s", "1000" (whole gold); nil when nothing readable
-- ---------------------------------------------------------------------------------------------------------------------
function GC.ParseMoney(text)
    text = string.lower(tostring(text or "")):gsub(",", ".")
    local total, any = 0, false
    for num, unit in text:gmatch("(%d+%.?%d*)%s*([gsck]?)") do
        local v = tonumber(num)
        if v then
            any = true
            if unit == "s" then total = total + v * 100
            elseif unit == "c" or unit == "k" then total = total + v
            else total = total + v * 10000 end -- "g" or a plain number: gold
        end
    end
    if not any or total <= 0 or total > MAX_COPPER then return nil end
    return floor(total + 0.5)
end

-- says once per run when the goal of the shown session or stopwatch is reached
function GC:CheckGoal()
    local goal = self.db and self.db.goal
    if not goal then return false end
    local which = self.db.view == "WATCH" and "watch" or "session"
    local t = self:Tracker(which)
    if not t or t.goalHit == goal then return false end
    if self:Result(which).total >= goal then
        t.goalHit = goal
        self:Print(self:L("GOAL_DONE", self:Money(goal)))
        return true
    end
    return false
end

function GC:SetGoal(copper)
    self.db.goal = copper
    for _, w in ipairs(self.TRACKERS) do
        local t = self:Tracker(w)
        if t then t.goalHit = nil end
    end
    if self.UI then self.UI:Refresh() end
end

-- progress towards the goal: share 0..1, seconds left at the current rate (nil when unknown), reached
function GC:GoalProgress(r)
    local goal = self.db.goal
    if not goal then return nil end
    local share = math.min(1, r.total / goal)
    local left
    if r.total < goal and r.perHour > 0 then left = floor((goal - r.total) * 3600 / r.perHour + 0.5) end
    return share, left, r.total >= goal
end

function GC:ResetSession()
    self.char.session = NewTracker(true, self:ScanBags(), self:Now())
    if self:IsBusy() then self.char.session.hold = Copy(self.counts) end
    if self.UI then self.UI:Refresh() end
end

-- money that comes with a quest reward: from the reward window until a moment after it closed or the quest was
-- turned in (the client sends the money and these events in no fixed order)
GC.quest = { open = false, untilT = 0 }

local function Clock()
    return GetTime and GetTime() or 0
end

function GC:IsQuestMoney()
    return self.quest.open or Clock() <= self.quest.untilT
end

function GC:OnQuest(event)
    if event == "QUEST_COMPLETE" then
        self.quest.open = true
    else -- QUEST_FINISHED, QUEST_TURNED_IN
        if event == "QUEST_FINISHED" then self.quest.open = false end
        self.quest.untilT = Clock() + 1
    end
end

function GC:OnMoney()
    if not GetMoney then return end
    local now = tonumber(Safe(GetMoney()))
    local before = self.lastMoney
    self.lastMoney = now
    if not now or type(before) ~= "number" then return end
    local delta = now - before
    if delta <= 0 or self:IsBusy() then return end
    for _, w in ipairs(self.TRACKERS) do
        local t = self:Tracker(w)
        if t and t.since then
            t.money = t.money + delta
            if self:IsQuestMoney() then t.questMoney = (tonumber(t.questMoney) or 0) + delta end
            self:Picked(t)
        end
    end
    self:CheckGoal()
    if self.UI then self.UI:RequestRefresh() end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- prices: the vendor price or an auction price, whichever is higher (no auction price for soulbound items)
-- ---------------------------------------------------------------------------------------------------------------------
local priceCache = {}

local function ItemInfo(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get then return nil end
    local ok, name, link, quality, _, _, _, _, _, _, icon, sell = pcall(get, id)
    if not ok then return nil end
    return Safe(name), Safe(link), Safe(quality), Safe(icon), Safe(sell)
end
GC.ItemInfo = ItemInfo

local AUCTION_SOURCES = {
    function(id) -- Auctionator
        local api = _G.Auctionator
        local v1 = type(api) == "table" and type(api.API) == "table" and api.API.v1
        if type(v1) ~= "table" or type(v1.GetAuctionPriceByItemID) ~= "function" then return nil end
        local ok, p = pcall(v1.GetAuctionPriceByItemID, addonName, id)
        return ok and Sane(p) or nil
    end,
    function(id) -- TradeSkillMaster
        local api = _G.TSM_API
        if type(api) ~= "table" or type(api.GetCustomPriceValue) ~= "function" then return nil end
        local ok, p = pcall(api.GetCustomPriceValue, "DBMinBuyout", "i:" .. id)
        return ok and Sane(p) or nil
    end,
    function(id) -- Auctioneer
        local auc = _G.AucAdvanced
        local api = type(auc) == "table" and auc.API
        if type(api) ~= "table" or type(api.GetMarketValue) ~= "function" then return nil end
        local _, link = ItemInfo(id)
        local ok, p = pcall(api.GetMarketValue, link or ("item:" .. id))
        return ok and Sane(p) or nil
    end,
}

function GC:AuctionPrice(id)
    for _, src in ipairs(AUCTION_SOURCES) do
        local ok, p = pcall(src, id)
        if ok and p then return p end
    end
    return nil
end

-- copper per piece and its source ("VENDOR" / "AUCTION"); nil when the item has no known value
function GC:UnitValue(id, isBound)
    local now = self:Now()
    local key = id .. (isBound and "b" or "")
    local hit = priceCache[key]
    if hit and now - hit.at < PRICE_SECONDS then return hit.value, hit.source end
    local _, _, _, _, sell = ItemInfo(id)
    local vendor = Sane(sell)
    if sell == nil then
        -- not cached yet: GET_ITEM_INFO_RECEIVED for this item refreshes (other items' answers are ignored)
        if not self.pendingInfo[id] and C_Item and C_Item.RequestLoadItemDataByID then
            pcall(C_Item.RequestLoadItemDataByID, id)
        end
        self.pendingInfo[id] = true
    end
    local auction = not isBound and self:AuctionPrice(id) or nil
    local value, source
    if auction and (not vendor or auction > vendor) then
        value, source = auction, "AUCTION"
    elseif vendor then
        value, source = vendor, "VENDOR"
    end
    if sell ~= nil then priceCache[key] = { at = now, value = value, source = source } end
    return value, source
end

GC.pendingInfo = {}

function GC:InvalidatePrices(id)
    if id then
        priceCache[id] = nil
        priceCache[id .. "b"] = nil
    else
        priceCache = {}
    end
end

-- an answer of the item cache: only one we asked for matters (an auction scan of another addon sends thousands)
function GC:OnItemInfo(id)
    id = tonumber(Safe(id))
    if not id or not self.pendingInfo[id] then return false end
    self.pendingInfo[id] = nil
    self:InvalidatePrices(id)
    if self.UI then self.UI:RequestRefresh() end
    return true
end

-- ---------------------------------------------------------------------------------------------------------------------
-- the result of a tracker: money, items (most valuable first), totals, per hour
-- ---------------------------------------------------------------------------------------------------------------------
function GC:Result(which)
    local t = self:Tracker(which)
    local r = { money = 0, lootMoney = 0, questMoney = 0, items = {}, itemValue = 0, junk = {}, junkValue = 0,
        junkCount = 0, noValue = 0, total = 0, elapsed = 0, perHour = 0, running = false }
    if not t then return r end
    r.money, r.elapsed, r.running = t.money, self:Elapsed(t), t.since ~= nil
    r.questMoney = math.min(r.money, tonumber(t.questMoney) or 0)
    r.lootMoney = r.money - r.questMoney
    local counts = (self:IsFrozen(t) and type(t.hold) == "table") and t.hold or self:Counts()
    local bound, seen = self.bound or {}, self.boundSeen
    local ids = {}
    for id in pairs(counts) do ids[id] = true end
    for id, b in pairs(t.base) do if b < 0 then ids[id] = true end end
    for id in pairs(ids) do
        local d = (counts[id] or 0) - (t.base[id] or 0)
        if d > 0 then
            local unit, source = self:UnitValue(id, bound[id] or (bound[id] == nil and seen[id]) or false)
            local name, link, quality, icon = ItemInfo(id)
            local e = { id = id, count = d, unit = unit, value = (unit or 0) * d, source = source,
                name = name or ("item:" .. id), link = link, quality = quality, icon = icon }
            if quality == 0 then
                -- junk (grey items): only worth their vendor price, shown together
                r.junk[#r.junk + 1] = e
                r.junkValue, r.junkCount = r.junkValue + e.value, r.junkCount + d
            else
                r.items[#r.items + 1] = e
                if unit then r.itemValue = r.itemValue + e.value else r.noValue = r.noValue + 1 end
            end
        end
    end
    tsort(r.items, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.id < b.id
    end)
    tsort(r.junk, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.id < b.id
    end)
    r.total = r.money + r.itemValue + r.junkValue
    if r.elapsed >= 60 then r.perHour = floor(r.total * 3600 / r.elapsed + 0.5) end
    return r
end

function GC:Report(which)
    which = which or self.db.view == "SESSION" and "session" or "watch"
    local r = self:Result(which)
    local title = which == "session" and self:L("TITLE_SESSION") or self:L("TITLE_WATCH")
    self:Print(self:L("REPORT_HEAD", title, self:Money(r.total), self:Duration(r.elapsed), self:Money(r.perHour)))
    self:Print(self:L("REPORT_MONEY", self:Money(r.lootMoney), self:Money(r.questMoney)))
    if r.junkCount > 0 then self:Print(self:L("REPORT_JUNK", r.junkCount, self:Money(r.junkValue))) end
    for i, e in ipairs(r.items) do
        if i > 20 then
            self:Print(self:L("MORE", #r.items - 20))
            break
        end
        local src = e.source == "AUCTION" and self:L("SRC_AUCTION") or e.source == "VENDOR" and self:L("SRC_VENDOR") or "-"
        self:Print(self:L("REPORT_ITEM", e.link or e.name, e.count, self:Money(e.value), e.unit and self:Money(e.unit) or "-", src))
    end
    return r
end

-- ---------------------------------------------------------------------------------------------------------------------
-- login, logout, events
-- ---------------------------------------------------------------------------------------------------------------------
function GC:OnEnterWorld()
    if self.started then return end
    self.started = true
    local now = self:Now()
    local counts = self:ScanBags()
    local c = self.char
    local saved = tonumber(c.savedAt)
    local reload = saved and now - saved >= 0 and now - saved <= RELOAD_SECONDS
    if not (reload and ValidTracker(c.session)) then
        c.session = NewTracker(true, counts, now)
        -- empty bags at the login are bags the client has not handed out yet: the first bag update is the start
        if next(counts) == nil then self.baseAtFirstBags = now end
    elseif c.session.since and saved then
        -- the seconds of the reload itself count; an old "since" is turned into elapsed time
        c.session.elapsed = c.session.elapsed + math.max(0, saved - c.session.since) + (now - saved)
        c.session.since = now
    end
    if c.watch ~= nil and not ValidTracker(c.watch) then c.watch = nil end
    local w = c.watch
    if w and w.since then
        -- the stopwatch does not run while you are logged out
        local stop = saved or now
        w.elapsed = w.elapsed + math.max(0, stop - w.since)
        w.since = now
        if type(w.lastPick) == "number" then w.lastPick = w.lastPick + math.max(0, now - stop) end
    end
    if w then w.zone = ZoneName() end
    for _, which in ipairs(self.TRACKERS) do
        local t = c[which]
        if t and t.since then t.hold = nil end
    end
    self.lastMoney = GetMoney and tonumber(Safe(GetMoney())) or nil
    c.savedAt = now
    -- saved once a minute as well, so that a crash loses little
    local function Tick()
        self:Save()
        if C_Timer and C_Timer.After then C_Timer.After(60, Tick) end
    end
    if C_Timer and C_Timer.After then C_Timer.After(60, Tick) end
    if self.UI then self.UI:Init() end
end

function GC:Save()
    if not self.char then return end
    local now = self:Now()
    local w = self.char.watch
    if w and w.since then self:MarkZone(w) end
    for _, which in ipairs(self.TRACKERS) do
        local t = self.char[which]
        if t and t.since then
            t.elapsed = self:RawElapsed(t)
            t.since = now
        end
    end
    self.char.savedAt = now
end

function GC:OnBags()
    local counts = self:ScanBags()
    for _, w in ipairs(self.TRACKERS) do
        local t = self:Tracker(w)
        if t and not self:IsFrozen(t) then
            local g = GainSum(t, counts)
            if g > (tonumber(t.gainSum) or 0) then self:Picked(t) end
            t.gainSum = g
        end
    end
    self:CheckGoal()
    if self.baseAtFirstBags then
        local t = self.char.session
        if next(counts) ~= nil and t and self:Now() - self.baseAtFirstBags <= 60 then
            t.base = Copy(counts)
        end
        if next(counts) ~= nil or self:Now() - self.baseAtFirstBags > 60 then self.baseAtFirstBags = nil end
    end
    if self.UI then self.UI:RequestRefresh() end
end

function GC:ClearBusy()
    if not self:IsBusy() then return end
    self:Change(function() self.busy = {} end)
    if GetMoney then self.lastMoney = tonumber(Safe(GetMoney())) end
end

-- windows in which bags and money change without anything being picked up; a profession window too (what you
-- craft was not picked up)
local BUSY_ON = {
    MERCHANT_SHOW = "MERCHANT", TRADE_SHOW = "TRADE", MAIL_SHOW = "MAIL", BANKFRAME_OPENED = "BANK",
    AUCTION_HOUSE_SHOW = "AUCTION", GUILDBANKFRAME_OPENED = "GUILDBANK", TRADE_SKILL_SHOW = "PROFESSION",
    CRAFT_SHOW = "CRAFT",
}
local BUSY_OFF = {
    MERCHANT_CLOSED = "MERCHANT", TRADE_CLOSED = "TRADE", MAIL_CLOSED = "MAIL", BANKFRAME_CLOSED = "BANK",
    AUCTION_HOUSE_CLOSED = "AUCTION", GUILDBANKFRAME_CLOSED = "GUILDBANK", TRADE_SKILL_CLOSE = "PROFESSION",
    CRAFT_CLOSE = "CRAFT",
}

local ev = CreateFrame("Frame")
GC.eventFrame = ev
local QUEST_EVENTS = { QUEST_COMPLETE = true, QUEST_FINISHED = true, QUEST_TURNED_IN = true }
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "PLAYER_MONEY", "BAG_UPDATE_DELAYED",
    "GET_ITEM_INFO_RECEIVED", "QUEST_COMPLETE", "QUEST_FINISHED", "QUEST_TURNED_IN", "ZONE_CHANGED_NEW_AREA" }) do
    pcall(ev.RegisterEvent, ev, e)
end
for e in pairs(BUSY_ON) do pcall(ev.RegisterEvent, ev, e) end
for e in pairs(BUSY_OFF) do pcall(ev.RegisterEvent, ev, e) end

ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == addonName then GC:InitDB() end
    elseif not GC.char then
        return
    elseif event == "PLAYER_ENTERING_WORLD" then
        if GC.started then
            GC:ClearBusy() -- a loading screen closes every window, even when its closing event got lost
            GC:MarkZone(GC:Tracker("watch"))
        else
            GC:OnEnterWorld()
        end
    elseif not GC.started then
        return
    elseif event == "PLAYER_MONEY" then
        GC:OnMoney()
    elseif event == "BAG_UPDATE_DELAYED" then
        GC:OnBags()
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        GC:OnItemInfo(arg1)
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        local t = GC:Tracker("watch")
        if t and t.since then GC:MarkZone(t) end
    elseif QUEST_EVENTS[event] then
        GC:OnQuest(event)
    elseif event == "PLAYER_LOGOUT" then
        GC:Save()
    elseif BUSY_ON[event] then
        GC:SetBusy(BUSY_ON[event], true)
    elseif BUSY_OFF[event] then
        GC:SetBusy(BUSY_OFF[event], false)
    end
end)
