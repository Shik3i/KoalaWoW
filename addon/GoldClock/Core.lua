local addonName, GC = ...

-- GoldClock: what you pick up, in money and items, per session and with a stopwatch.
-- Model: a tracker remembers your bags when it starts (base). An item counts as picked up when you have more of it
-- than at the start; money counts when it rises. Vendor, trade, mail, bank and auction windows do not count: while
-- one is open (and while a tracker is paused) the tracker holds still, and what changed meanwhile is taken into its
-- base afterwards. Selling a picked-up item therefore never counts twice. Nothing is ever done for the player.

local type, tonumber, pairs, ipairs, pcall, floor, format = type, tonumber, pairs, ipairs, pcall, math.floor, string.format
local tsort = table.sort

local RELOAD_SECONDS = 300 -- a login this soon after the last save continues the session (a /reload)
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
function GC:Money(copper)
    copper = floor(tonumber(copper) or 0)
    local neg = copper < 0
    if neg then copper = -copper end
    local g, s, c = floor(copper / 10000), floor(copper % 10000 / 100), copper % 100
    local text
    if g >= 1000 then
        text = format("%d|cffffd24dg|r", g)
    elseif g > 0 then
        text = format("%d|cffffd24dg|r %02d|cffc7c7cfs|r %02d|cffeda55fc|r", g, s, c)
    elseif s > 0 then
        text = format("%d|cffc7c7cfs|r %02d|cffeda55fc|r", s, c)
    else
        text = format("%d|cffeda55fc|r", c)
    end
    return neg and ("-" .. text) or text
end

function GC:Duration(sec)
    sec = floor(tonumber(sec) or 0)
    return format("%d:%02d:%02d", floor(sec / 3600), floor(sec % 3600 / 60), sec % 60)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- saved data
-- ---------------------------------------------------------------------------------------------------------------------
local DEFAULTS = { shown = true, locked = false, expanded = false, view = "SESSION" }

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
    local key = self:CharKey()
    if type(db.chars[key]) ~= "table" then db.chars[key] = {} end
    self.db, self.char = db, db.chars[key]
end

local function NewTracker(running, counts, now)
    local base = {}
    for id, n in pairs(counts or {}) do base[id] = n end
    return { elapsed = 0, since = running and now or nil, money = 0, questMoney = 0, base = base }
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
function GC:Elapsed(t)
    if not t then return 0 end
    local e = t.elapsed
    if t.since then e = e + math.max(0, self:Now() - t.since) end
    return e
end

function GC:StartWatch()
    local t = self:Tracker("watch")
    if t and t.since then return false end
    self:Change(function()
        if not t then
            self.char.watch = NewTracker(true, self:ScanBags(), self:Now())
        else
            t.since = self:Now()
        end
    end)
    return true
end

function GC:PauseWatch()
    local t = self:Tracker("watch")
    if not t or not t.since then return false end
    self:Change(function()
        t.elapsed = self:Elapsed(t)
        t.since = nil
    end)
    return true
end

function GC:ResetWatch()
    self.char.watch = nil
    if self.UI then self.UI:Refresh() end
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
        end
    end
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
    local r = { money = 0, lootMoney = 0, questMoney = 0, items = {}, itemValue = 0, noValue = 0, total = 0, elapsed = 0,
        perHour = 0, running = false }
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
            r.items[#r.items + 1] = e
            if unit then r.itemValue = r.itemValue + e.value else r.noValue = r.noValue + 1 end
        end
    end
    tsort(r.items, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.id < b.id
    end)
    r.total = r.money + r.itemValue
    if r.elapsed >= 60 then r.perHour = floor(r.total * 3600 / r.elapsed + 0.5) end
    return r
end

function GC:Report(which)
    which = which or self.db.view == "SESSION" and "session" or "watch"
    local r = self:Result(which)
    local title = which == "session" and self:L("TITLE_SESSION") or self:L("TITLE_WATCH")
    self:Print(self:L("REPORT_HEAD", title, self:Money(r.total), self:Duration(r.elapsed), self:Money(r.perHour)))
    self:Print(self:L("REPORT_MONEY", self:Money(r.lootMoney), self:Money(r.questMoney)))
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
    end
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
    for _, which in ipairs(self.TRACKERS) do
        local t = self.char[which]
        if t and t.since then
            t.elapsed = self:Elapsed(t)
            t.since = now
        end
    end
    self.char.savedAt = now
end

function GC:OnBags()
    local counts = self:ScanBags()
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
    "GET_ITEM_INFO_RECEIVED", "QUEST_COMPLETE", "QUEST_FINISHED", "QUEST_TURNED_IN" }) do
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
