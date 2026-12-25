local addonName, GC = ...

-- Koala Gold (folder KoalaGold, saved variables GoldClockDB): what you pick up, in money and items, per session and with a stopwatch.
-- Model: a tracker remembers your bags when it starts (base). An item counts as picked up when you have more of it
-- than at the start. Money counts only where it was picked up: while a loot window is open (and a moment after), with
-- a loot line in the chat ("You loot ...", "Your share of the loot ...") and at a quest. Money from a vendor, the mail,
-- a trade or the auction house never counts, whatever window events the client sends. Vendor, trade, mail, bank and
-- auction windows also hold the items still (while one is open, a moment after it closed, and while a tracker is
-- paused): what changed meanwhile is taken into the base. Selling a picked-up item therefore never counts twice.
-- Nothing is ever done for the player.

local type, tonumber, pairs, ipairs, pcall, floor, format = type, tonumber, pairs, ipairs, pcall, math.floor, string.format
local tsort = table.sort

local RELOAD_SECONDS = 300 -- a login this soon after the last save continues the session (a /reload)
local IDLE_SECONDS = 300 -- optional idle pause: after this long without a pickup the stopwatch stands still
local HISTORY_MAX = 200
local PRICE_SECONDS = 60
local MAX_COPPER = 100000 * 10000
local LOOT_GRACE = 2     -- the money of a loot may arrive just after the loot window closed
local CHAT_GRACE = 1.5   -- a loot line in the chat and its money arrive in either order
local CLOSE_GRACE = 1.5  -- the bags of a sale may change just after the vendor window closed

GC.TRACKERS = { "session", "watch", "instance" }
GC.VIEW_TRACKER = { SESSION = "session", WATCH = "watch", INSTANCE = "instance" }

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
        DEFAULT_CHAT_FRAME:AddMessage("|cffffd24dKoala Gold|r: " .. tostring(msg))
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
    showSilver = true, showCopper = true, merchantProfit = true }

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
    -- a schema version is the authority for later migrations (the price book is a positional array and will
    -- change one day); a database without one is the first layout
    if tonumber(db.schemaVersion) == nil then db.schemaVersion = 1 end
    if type(db.history) ~= "table" then db.history = {} end
    -- one damaged entry (a hand-edited file, a half-written one) must not break the window: drop it once here
    for i = #db.history, 1, -1 do
        if type(db.history[i]) ~= "table" then table.remove(db.history, i) end
    end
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

-- the tracker of the tab that is shown (the history shows none: then the session)
function GC:ViewTracker()
    return self.VIEW_TRACKER[self.db and self.db.view] or "session"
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

-- ends a stopwatch or instance run; a run of at least a minute with something picked up goes into the history
function GC:FinishRun(which)
    local t = self:Tracker(which)
    local entry
    if t then
        if which == "watch" then self:MarkZone(t) end
        local r = self:Result(which)
        if r.elapsed >= 60 and r.total > 0 then
            local name = self:CharKey():match("^(.-)%-[^%-]*$") or self:CharKey()
            entry = { at = tonumber(t.startedAt) or self:Now(), char = name, secs = floor(r.elapsed),
                zone = which == "instance" and type(t.name) == "string" and t.name or MainZone(t),
                kind = which == "instance" and "instance" or nil,
                total = r.total, perHour = r.perHour, loot = r.lootMoney, quest = r.questMoney, items = r.itemValue,
                junk = r.junkValue }
            local h = self.db.history
            h[#h + 1] = entry
            while #h > HISTORY_MAX do table.remove(h, 1) end
        end
    end
    self.char[which] = nil
    if self.UI then self.UI:Refresh() end
    return entry
end

function GC:ResetWatch()
    return self:FinishRun("watch")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- instance runs: start by themselves inside a dungeon or raid, stand still outside, and begin anew with a new
-- instance: another map, the "has been reset" message, or another instance number in the GUID of its creatures
-- ---------------------------------------------------------------------------------------------------------------------
local INSTANCE_KINDS = { party = true, raid = true, scenario = true }

function GC:CurrentInstance()
    if not IsInInstance or not GetInstanceInfo then return nil end
    local okIn, inside, kind = pcall(IsInInstance)
    if not okIn or Safe(inside) ~= true or not INSTANCE_KINDS[Safe(kind)] then return nil end
    local ok, name, _, _, _, _, _, _, map = pcall(GetInstanceInfo)
    if not ok then return nil end
    name, map = Safe(name), tonumber(Safe(map))
    if type(name) ~= "string" or name == "" then name = ZoneName() end
    return map or name, name
end

-- an instance run begins; the last one, if any, is finished
function GC:NewInstance(map, name, uid)
    local last = self:Tracker("instance") and self:FinishRun("instance")
    self:Change(function()
        local t = NewTracker(true, self:ScanBags(), self:Now())
        t.map, t.name, t.uid = map, name, uid
        self.char.instance = t
    end)
    self:Print(self:L("INST_NEW", name))
    if last then
        self:Print(self:L("RUN_SAVED", self:Money(last.total), self:Duration(last.secs), self:Money(last.perHour), last.zone))
    end
    if self.UI then self.UI:Refresh() end
end

function GC:CheckInstance()
    local map, name = self:CurrentInstance()
    local t = self:Tracker("instance")
    if map then
        if not t or t.map ~= map or t.resetSeen then
            self:NewInstance(map, name)
        elseif not t.since then
            self:Change(function()
                t.since = self:Now()
                t.lastPick = t.since
                t.outSince = nil
            end)
        else
            t.outSince = nil
        end
    elseif t and t.since then
        -- outside: the run stands still until you are back in it
        self:Change(function()
            t.elapsed = self:RawElapsed(t)
            t.since = nil
            t.outSince = self:Now()
        end)
    end
    if self.UI then self.UI:RequestRefresh() end
end

-- a run left for longer than this is finished by itself: otherwise the last dungeon of a night never reached the
-- history, because that only happened when the next instance started
local INSTANCE_FINISH_SECONDS = 600

function GC:CheckInstanceFinish()
    local t = self:Tracker("instance")
    if not t or t.since or not t.outSince then return false end
    if self:Now() - (tonumber(t.outSince) or 0) < INSTANCE_FINISH_SECONDS then return false end
    local entry = self:FinishRun("instance")
    if entry then
        self:Print(self:L("RUN_SAVED", self:Money(entry.total), self:Duration(entry.secs),
            self:Money(entry.perHour), entry.zone))
    end
    return entry ~= nil
end

-- the instance number in a creature's GUID: "Creature-0-server-map-instance-npc-spawn"
function GC:OnUnitSeen(unit)
    local t = self:Tracker("instance")
    if not t or not t.since or not UnitGUID then return end
    local ok, guid = pcall(UnitGUID, unit)
    guid = ok and Safe(guid) or nil
    if type(guid) ~= "string" then return end
    local kind, map, uid = guid:match("^(%a+)%-%d+%-%d+%-(%d+)%-(%d+)%-%d+%-%x+$")
    if (kind ~= "Creature" and kind ~= "Vehicle") or tonumber(map) ~= t.map then return end
    if not t.uid then
        t.uid = uid
    elseif t.uid ~= uid then
        self:NewInstance(t.map, t.name, uid)
    end
end

-- "%s has been reset." in the client's language
local resetPattern
function GC:OnSystemMessage(msg)
    local t = self:Tracker("instance")
    if not t or type(msg) ~= "string" or type(INSTANCE_RESET_SUCCESS) ~= "string" then return end
    if not resetPattern then
        resetPattern = "^" .. INSTANCE_RESET_SUCCESS:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)") .. "$"
    end
    local ok, name = pcall(string.match, msg, resetPattern)
    if ok and name == t.name then t.resetSeen = true end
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
    for i = #h, math.max(1, #h - (n or #h) + 1), -1 do
        local e = h[i]
        if type(e) == "table" then out[#out + 1] = e end
    end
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
local GOAL_SECONDS = 5 -- the full total values every item and sorts twice: at most this often
function GC:CheckGoal()
    local goal = self.db and self.db.goal
    if not goal then return false end
    local which = self:ViewTracker()
    local t = self:Tracker(which)
    if not t or t.goalHit == goal then return false end
    -- money is part of the total: when it already covers the goal the items need not be valued at all
    if (tonumber(t.money) or 0) < goal then
        local now = self:Now()
        if self.goalAt and now - self.goalAt < GOAL_SECONDS then return false end
        self.goalAt = now
        if self:Result(which).total < goal then return false end
    end
    t.goalHit = goal
    self:Print(self:L("GOAL_DONE", self:Money(goal)))
    return true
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
GC.loot = { open = false, untilT = 0 }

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

function GC:IsLootMoney()
    return self.loot.open or Clock() <= self.loot.untilT
end

function GC:OnLoot(event)
    if event == "LOOT_OPENED" or event == "LOOT_READY" then
        self.loot.open = true
    elseif event == "LOOT_CLOSED" then
        self.loot.open = false
        self.loot.untilT = Clock() + LOOT_GRACE
    end
end

function GC:Credit(delta, quest)
    for _, w in ipairs(self.TRACKERS) do
        local t = self:Tracker(w)
        if t and t.since then
            t.money = t.money + delta
            if quest then t.questMoney = (tonumber(t.questMoney) or 0) + delta end
            self:Picked(t)
        end
    end
    self:CheckGoal()
    if self.UI then self.UI:RequestRefresh() end
end

-- a rise of money counts only when it was picked up (loot, quest); anything else (a vendor, the mail, a trade, the
-- auction house, a refund) is left out. A rise without a reason waits a moment for a loot line in the chat.
function GC:OnMoney()
    if not GetMoney then return end
    local now = tonumber(Safe(GetMoney()))
    local before = self.lastMoney
    self.lastMoney = now
    if not now or type(before) ~= "number" then return end
    local delta = now - before
    self.lastDelta = delta
    if delta <= 0 then return end
    if self:IsQuestMoney() then
        self.lastReason = "QUEST"
        self:Credit(delta, true)
    elseif self:IsLootMoney() then
        self.lastReason = "LOOT"
        self:Credit(delta, false)
    else
        self.lastReason = "OTHER"
        self.pending = { delta = delta, t = Clock() }
    end
end

-- "You loot 5 Silver" / "Your share of the loot is ...": the money that came just before is loot, the money that comes
-- just after too
function GC:OnLootLine()
    local p = self.pending
    self.pending = nil
    if p and Clock() - p.t <= CHAT_GRACE and not self:IsBusy() then
        self.lastReason = "LOOT"
        self:Credit(p.delta, false)
    end
    self.loot.untilT = math.max(self.loot.untilT, Clock() + CHAT_GRACE)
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

local function AuctionatorPresent()
    local api = _G.Auctionator
    local v1 = type(api) == "table" and type(api.API) == "table" and api.API.v1
    return type(v1) == "table" and type(v1.GetAuctionPriceByItemID) == "function"
end

-- TSM is opt-out when Auctionator is present: smart default is pure Auctionator/live-AH.
-- If only TSM is installed (no Auctionator), it stays enabled automatically so the addon still prices items.
function GC:TsmEnabled()
    if self.db and self.db.useTSM ~= nil then
        return self.db.useTSM == true
    end
    if AuctionatorPresent() then
        return false
    end
    return true
end

function GC:SetTsmEnabled(on)
    if not self.db then return false end
    self.db.useTSM = on and true or false
    self:InvalidatePrices()
    local P = self.CraftPanel
    if P then
        P.top, P.topAt, P.topBudget, P.memo, P.memoAt, P.dirty = nil, nil, nil, nil, nil, true
    end
    return self.db.useTSM
end

function GC:AuctionatorEnabled()
    if self.db and self.db.useAuctionator ~= nil then
        return self.db.useAuctionator == true
    end
    return true
end

function GC:SetAuctionatorEnabled(on)
    if not self.db then return false end
    self.db.useAuctionator = on and true or false
    self:InvalidatePrices()
    local P = self.CraftPanel
    if P then
        P.top, P.topAt, P.topBudget, P.memo, P.memoAt, P.dirty = nil, nil, nil, nil, nil, true
    end
    return self.db.useAuctionator
end

-- the average sale price of TSM first (when enabled), then Auctioneer's market value, then Auctionator
local AUCTION_SOURCES = {
    function(id) -- TradeSkillMaster: average sale price
        if not GC:TsmEnabled() then return nil end
        local api = _G.TSM_API
        if type(api) ~= "table" or type(api.GetCustomPriceValue) ~= "function" then return nil end
        local ok, p = pcall(api.GetCustomPriceValue, "DBRegionSaleAvg", "i:" .. id)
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
    function(id) -- Auctionator
        local api = _G.Auctionator
        local v1 = type(api) == "table" and type(api.API) == "table" and api.API.v1
        if type(v1) ~= "table" or type(v1.GetAuctionPriceByItemID) ~= "function" then return nil end
        local ok, p = pcall(v1.GetAuctionPriceByItemID, addonName, id)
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

-- one key per item and bind state, always a string: writing and clearing have to meet (a number key would not)
local function PriceKey(id, isBound)
    return tostring(id) .. (isBound and "b" or "")
end

-- copper per piece and its source ("VENDOR" / "AUCTION"); nil when the item has no known value
function GC:UnitValue(id, isBound)
    local now = self:Now()
    local key = PriceKey(id, isBound)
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
        priceCache[PriceKey(id, false)] = nil
        priceCache[PriceKey(id, true)] = nil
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
    which = which or self:ViewTracker()
    local r = self:Result(which)
    local title = self:L(which == "session" and "TITLE_SESSION" or which == "watch" and "TITLE_WATCH" or "TITLE_INSTANCE")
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
        -- the seconds of the reload itself count; an old "since" is turned into elapsed time. A logout is not a
        -- reload: only the first minute of the gap counts, otherwise a short relog silently slowed the session's
        -- gold per hour down
        local gap = math.min(math.max(0, now - saved), 60)
        c.session.elapsed = c.session.elapsed + math.max(0, saved - c.session.since) + gap
        c.session.since = now
    end
    if c.watch ~= nil and not ValidTracker(c.watch) then c.watch = nil end
    if c.instance ~= nil and not ValidTracker(c.instance) then c.instance = nil end
    for _, k in ipairs({ "watch", "instance" }) do
        local x = c[k]
        if x and x.since then
            -- the stopwatch and an instance run do not run while you are logged out
            local stop = saved or now
            x.elapsed = x.elapsed + math.max(0, stop - x.since)
            x.since = now
            if type(x.lastPick) == "number" then x.lastPick = x.lastPick + math.max(0, now - stop) end
        end
    end
    local w = c.watch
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
        self:CheckInstanceFinish()
        if C_Timer and C_Timer.After then C_Timer.After(60, Tick) end
    end
    if C_Timer and C_Timer.After then C_Timer.After(60, Tick) end
    self:CheckInstance()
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

-- a window closed: the items hold still a moment longer, the bags of a sale often change only after the closing
function GC:CloseBusy(kind)
    if not self.busy[kind] then return end
    if not (C_Timer and C_Timer.After) then return self:SetBusy(kind, false) end
    local token = {}
    self.busy[kind] = token
    C_Timer.After(CLOSE_GRACE, function()
        if self.busy[kind] == token then self:SetBusy(kind, false) end
    end)
end

-- the newer clients open the windows through the interaction manager (the old events may be missing there)
local PIM_KIND = { [1] = "TRADE", [5] = "MERCHANT", [8] = "BANK", [10] = "GUILDBANK", [17] = "MAIL", [21] = "AUCTION" }
local function PimKind(kind)
    local E = Enum and Enum.PlayerInteractionType
    if type(E) == "table" then
        local map = { TradePartner = "TRADE", Merchant = "MERCHANT", Banker = "BANK", GuildBanker = "GUILDBANK",
            MailInfo = "MAIL", Auctioneer = "AUCTION" }
        for name, k in pairs(map) do
            if E[name] ~= nil and E[name] == kind then return k end
        end
        return nil
    end
    return PIM_KIND[kind]
end
GC.PimKind = PimKind

-- /goldclock status: what holds the items still and what the last money was taken for
function GC:Status()
    local open = {}
    for k in pairs(self.busy) do open[#open + 1] = k end
    tsort(open)
    self:Print(self:L("STATUS_BUSY", #open > 0 and table.concat(open, ", ") or self:L("STATUS_NONE")))
    if self.lastDelta then
        self:Print(self:L("STATUS_MONEY", self:Money(math.abs(self.lastDelta)), self:L("REASON_" .. (self.lastReason or "OTHER"))))
    end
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
local LOOT_EVENTS = { LOOT_OPENED = true, LOOT_READY = true, LOOT_CLOSED = true }
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "PLAYER_MONEY", "BAG_UPDATE_DELAYED",
    "GET_ITEM_INFO_RECEIVED", "QUEST_COMPLETE", "QUEST_FINISHED", "QUEST_TURNED_IN", "ZONE_CHANGED_NEW_AREA",
    "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED", "CHAT_MSG_SYSTEM", "LOOT_OPENED",
    "LOOT_READY", "LOOT_CLOSED", "CHAT_MSG_MONEY", "PLAYER_INTERACTION_MANAGER_FRAME_SHOW",
    "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" }) do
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
            GC:CheckInstance()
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
        GC:CheckInstance()
    elseif event == "PLAYER_TARGET_CHANGED" then
        GC:OnUnitSeen("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        GC:OnUnitSeen("mouseover")
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        if type(arg1) == "string" then GC:OnUnitSeen(arg1) end
    elseif event == "CHAT_MSG_SYSTEM" then
        GC:OnSystemMessage(arg1)
    elseif QUEST_EVENTS[event] then
        GC:OnQuest(event)
    elseif LOOT_EVENTS[event] then
        GC:OnLoot(event)
    elseif event == "CHAT_MSG_MONEY" then
        GC:OnLootLine()
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
        local k = PimKind(arg1)
        if k then GC:SetBusy(k, true) end
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        local k = PimKind(arg1)
        if k then GC:CloseBusy(k) end
    elseif event == "PLAYER_LOGOUT" then
        GC:Save()
    elseif BUSY_ON[event] then
        GC:SetBusy(BUSY_ON[event], true)
    elseif BUSY_OFF[event] then
        GC:CloseBusy(BUSY_OFF[event])
    end
end)
