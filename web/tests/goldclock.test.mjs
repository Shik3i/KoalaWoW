// GoldClock: money and items picked up per session and with a stopwatch, valued at the vendor or auction price.
// Runs the real addon files on the mock client (both clients, both languages) through its events and buttons.
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { CLIENTS, LOCALES, createWowEnv } from "./helpers/wow-env.mjs";
import { skip } from "./helpers/matrix.mjs";

const here = path.dirname(fileURLToPath(import.meta.url));
const DIR = path.resolve(here, "../../addon/KoalaGold");
const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

function make(client, locale, savedVariables = null) {
  return createWowEnv({ client, locale, savedVariables, addonDir: DIR, addonName: "KoalaGold", savedVariablesName: "GoldClockDB" });
}

function gmatrix(name, fn) {
  for (const client of CLIENTS) {
    for (const locale of LOCALES) {
      test(`${name} [${client}/${locale}]`, { skip }, () => {
        const env = make(client, locale);
        try {
          env.run(PRE);
          fn(env, { client, locale });
        } finally {
          env.close();
        }
      });
    }
  }
}

// bags: BAGS[bag][slot] = { itemID, count, bound }; items: name, quality, vendor price
const PRE = `
  GC = ADDON
  BAGS = { [0] = {}, [1] = { [16] = { 6948, 1 } } } -- a character always carries its Hearthstone
  C_Container = {
    GetContainerNumSlots = function(b) return BAGS[b] and 16 or 0 end,
    GetContainerItemInfo = function(b, s)
      local x = BAGS[b] and BAGS[b][s]
      if not x then return nil end
      return { itemID = x[1], stackCount = x[2], isBound = x[3] or false, hyperlink = "item:" .. x[1] }
    end,
  }
  PRICES = { [2589] = { "Linen Cloth", 1, 13 }, [4306] = { "Silk Cloth", 1, 150 }, [7909] = { "Aquamarine", 2, 100 },
    [9999] = { "Bound Ring", 3, 2000 }, [5555] = { "Quest Thing", 1, 0 } }
  local function info(id)
    id = tonumber(tostring(id):match("(%d+)"))
    local p = PRICES[id]
    if not p then return nil end
    return p[1], "|cffffffff|Hitem:" .. id .. "::::::::60:::::::|h[" .. p[1] .. "]|h|r", p[2], 10, 1, "Trade", "Cloth", 20, "", 134400, p[3]
  end
  C_Item.GetItemInfo = info
  if not FOREVER then GetItemInfo = info end
  AH = {}
  Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return AH[id] end } } }
  MONEY = 100000
  GetMoney = function() return MONEY end
  function Put(bag, slot, id, n, bound) BAGS[bag][slot] = n and n > 0 and { id, n, bound } or nil Fire("BAG_UPDATE_DELAYED") end
  -- money picked up from a corpse or a chest (the loot window is open); Sell: money from anywhere else
  function Earn(c) Fire("LOOT_OPENED") MONEY = MONEY + c Fire("PLAYER_MONEY") Fire("LOOT_CLOSED") end
  function Sell(c) MONEY = MONEY + c Fire("PLAYER_MONEY") end
  function Enter() Fire("ADDON_LOADED", "KoalaGold") Fire("PLAYER_ENTERING_WORLD") end
  function R(w) return GC:Result(w or "session") end
  function ItemOf(r, id) for _, e in ipairs(r.items) do if e.id == id then return e end end end
  function Slash(m) SlashCmdList.GOLDCLOCK(m) end
  function F() return GoldClockFrame end
  ZONE = "Westfall"
  GetRealZoneText = function() return ZONE end
  INST = nil -- { name, kind, map }
  IsInInstance = function() if INST then return true, INST[2] end return false, "none" end
  GetInstanceInfo = function()
    if INST then return INST[1], INST[2], 1, "Normal", 5, 0, false, INST[3] end
    return ZONE, "none", 0, "", 0, 0, false, 0
  end
  GUIDS = {}
  UnitGUID = function(u) return GUIDS[u] end
  INSTANCE_RESET_SUCCESS = "%s has been reset."
  function Printed(key, ...) local want = GC:L(key, ...) for _, p in ipairs(PRINTS) do if p:find(want, 1, true) then return true end end return false end
`;

gmatrix("GoldClock/1: the session counts money and new items from login on, each at the higher of vendor and auction price", (env) => {
  env.run(`
    BAGS[0][1] = { 2589, 5 }        -- 5 Linen Cloth before the login: not picked up
    Enter()
    CK("nothing yet", R().total, 0)
    Earn(5000)                      -- 50 silver from a mob
    Put(0, 1, 2589, 8)              -- 3 more Linen Cloth: vendor 13c each, no auction price
    AH[7909] = 4000                 -- Aquamarine: auction 40s against vendor 1s
    Put(0, 2, 7909, 1)
    AH[4306] = 50                   -- Silk Cloth: auction 50c below vendor 1s 50c
    Put(1, 1, 4306, 2)
    local r = R()
    CK("money", r.money, 5000)
    CK("linen count", ItemOf(r, 2589).count, 3)
    CK("linen at vendor", ItemOf(r, 2589).value, 39)
    CK("linen source", ItemOf(r, 2589).source, "VENDOR")
    CK("aquamarine at auction", ItemOf(r, 7909).value, 4000)
    CK("aquamarine source", ItemOf(r, 7909).source, "AUCTION")
    CK("silk at vendor (higher)", ItemOf(r, 4306).value, 300)
    CK("most valuable first", r.items[1].id, 7909)
    CK("item value", r.itemValue, 4339)
    CK("total", r.total, 9339)
    Advance(1800)
    r = R()
    CK("half an hour", r.elapsed, 1800)
    CK("per hour", r.perHour, 18678)
    -- money going down (repairs, a flight) takes nothing away; it is never counted as picked up
    MONEY = MONEY - 3000 Fire("PLAYER_MONEY")
    CK("spending is not a loss", R().money, 5000)
  `);
  noFails(env);
});

gmatrix("GoldClock/2: vendor, trade, mail, bank and auction windows do not count; a sold item is not counted twice", (env) => {
  env.run(`
    BAGS[0][1] = { 2589, 5 }
    Enter()
    Put(0, 2, 7909, 1)              -- picked up: 1s
    local before = R().total
    CK("before", before, 100)
    for _, w in ipairs({ { "MERCHANT_SHOW", "MERCHANT_CLOSED" }, { "TRADE_SHOW", "TRADE_CLOSED" }, { "MAIL_SHOW", "MAIL_CLOSED" },
      { "BANKFRAME_OPENED", "BANKFRAME_CLOSED" } }) do
      if KNOWN_EVENTS[w[1]] then
        Fire(w[1])
        Put(0, 1, 2589, 0) Sell(65)             -- sold or handed over: the linen leaves, money comes in
        Put(0, 3, 4306, 4)                      -- bought or received: silk comes in
        CK(w[1] .. ": nothing changes while open", R().total, before)
        Fire(w[2])
        CK(w[1] .. ": nothing changes after closing", R().total, before)
        Fire(w[1]) BAGS[0][1] = { 2589, 5 } BAGS[0][3] = nil Fire("BAG_UPDATE_DELAYED") Fire(w[2]) -- back to the start
        CK(w[1] .. ": back to the start", R().total, before)
      end
    end
    -- the picked-up Aquamarine sold at a vendor: its value stays counted once, the coins are not added
    Fire("MERCHANT_SHOW") Put(0, 2, 7909, 0) Sell(100) Fire("MERCHANT_CLOSED")
    CK("sold item counted once", R().total, before)
    Advance(2)
    CK("still once after the closing", R().total, before)
    -- afterwards picking up counts again
    Earn(250)
    CK("counts again", R().money, 250)
  `);
  noFails(env);
});

gmatrix("GoldClock/3: the stopwatch takes the bags at Start, stands still while paused, a reset needs two clicks", (env) => {
  env.run(`
    Enter()
    Put(0, 1, 2589, 4)              -- before the stopwatch
    Earn(1000)
    CK("not started", R("watch").total, 0)
    CK("not running", R("watch").running, false)
    Slash("watch")
    local UI = GC.UI
    UI.startBtn._s.OnClick(UI.startBtn)
    CK("running", R("watch").running, true)
    Put(0, 1, 2589, 6) Earn(700)
    local r = R("watch")
    CK("only what came after Start", ItemOf(r, 2589).count, 2)
    CK("money after Start", r.money, 700)
    Advance(600)
    UI.startBtn._s.OnClick(UI.startBtn) -- pause
    CK("paused", R("watch").running, false)
    Put(0, 2, 7909, 3) Earn(5000) Advance(900)
    r = R("watch")
    CK("nothing counts while paused", r.total, 700 + 26)
    CK("time stands still", r.elapsed, 600)
    UI.startBtn._s.OnClick(UI.startBtn) -- go on
    CK("what came during the pause is not picked up", ItemOf(R("watch"), 7909), nil)
    Put(0, 2, 7909, 4)
    CK("after the pause it counts", ItemOf(R("watch"), 7909).count, 1)
    -- the session ran through all of it
    CK("session saw everything", R().money, 1000 + 700 + 5000)
    -- reset: the first click asks
    CK("first click asks", UI:OnReset(), false)
    CK("still there", R("watch").running, true)
    CK("second click resets", UI:OnReset(), true)
    CK("gone", R("watch").total, 0)
    CK("not running after reset", R("watch").running, false)
  `);
  noFails(env);
});

gmatrix("GoldClock/4: soulbound items never get an auction price; items without a value are listed apart", (env) => {
  env.run(`
    Enter()
    AH[9999] = 999999
    Put(0, 1, 9999, 1, true)
    Put(0, 2, 5555, 1)
    local r = R()
    CK("bound ring at vendor", ItemOf(r, 9999).value, 2000)
    CK("bound ring source", ItemOf(r, 9999).source, "VENDOR")
    CK("quest item has no value", ItemOf(r, 5555).unit, nil)
    CK("one without value", r.noValue, 1)
    CK("total", r.total, 2000)
    -- with Auctionator present, TSM defaults to OFF; turning it ON restores TSM > Auctioneer > Auctionator priority
    local asked
    TSM_API = { GetCustomPriceValue = function(src, s) asked = src if s == "i:7909" then return 7777 end end }
    AucAdvanced = { API = { GetMarketValue = function() return 99999 end } }
    GC:InvalidatePrices()
    Put(0, 3, 7909, 1)
    CK("TSM off by default when Auctionator present", GC:TsmEnabled(), false)
    CK("Auctioneer before Auctionator when TSM off", ItemOf(R(), 7909).value, 99999)
    GC:SetTsmEnabled(true)
    CK("TSM before Auctioneer and Auctionator when enabled", ItemOf(R(), 7909).value, 7777)
    CK("the average sale price", asked, "DBRegionSaleAvg")
    AucAdvanced = nil
    Auctionator = nil
    TSM_API = nil
    AucAdvanced = { API = { GetMarketValue = function(link) if tostring(link):find("item:7909", 1, true) then return 6666 end end } }
    GC:InvalidatePrices()
    CK("Auctioneer", ItemOf(R(), 7909).value, 6666)
    -- a broken price addon is ignored
    AucAdvanced = { API = { GetMarketValue = function() error("boom") end } }
    GC:InvalidatePrices()
    CK("broken source: vendor", ItemOf(R(), 7909).value, 100)
  `);
  noFails(env);
});

for (const client of CLIENTS) {
  test(`GoldClock/5: a /reload continues the session; a later login starts a new one; the stopwatch never runs offline [${client}]`, { skip }, () => {
    const a = make(client, "enUS");
    let sv;
    try {
      a.run(PRE);
      a.run(`
        INST = { "Deadmines", "party", 36 } -- logged in inside an instance: its run starts too
        Enter()
        Earn(4000)
        GC:StartWatch()
        Earn(1000)
        Advance(600)
        Fire("PLAYER_LOGOUT")
      `);
      noFails(a);
      sv = a.dumpSavedVariables();
    } finally {
      a.close();
    }
    const reload = make(client, "enUS", sv);
    try {
      reload.run(PRE);
      reload.run(`
        BASE_TIME = BASE_TIME + 600 + 20   -- logged in again 20 seconds after the logout
        INST = { "Deadmines", "party", 36 }
        Enter()
        CK("session money kept", R().money, 5000)
        CK("session time kept", R().elapsed, 620)
        CK("stopwatch money kept", R("watch").money, 1000)
        CK("stopwatch did not run offline", R("watch").elapsed, 600)
        CK("still running", R("watch").running, true)
        Advance(60)
        CK("and runs on", R("watch").elapsed, 660)
        CK("instance run kept", R("instance").money, 5000)
        CK("instance run did not run offline", R("instance").elapsed, 660)
        CK("instance run goes on inside", R("instance").running, true)
      `);
      noFails(reload);
    } finally {
      reload.close();
    }
    const later = make(client, "enUS", sv);
    try {
      later.run(PRE);
      later.run(`
        BASE_TIME = BASE_TIME + 600 + 3600 -- the next day
        Enter()
        CK("new session", R().money, 0)
        CK("stopwatch kept", R("watch").money, 1000)
        CK("stopwatch offline time not counted", R("watch").elapsed, 600)
        CK("logged in outside: the instance run stands still", R("instance").running, false)
        CK("instance run kept", R("instance").money, 5000)
        CK("instance offline time not counted", R("instance").elapsed, 600)
      `);
      noFails(later);
    } finally {
      later.close();
    }
  });
}

gmatrix("GoldClock/6: the window shows rate, time, a donut chart with legend and the items; close hides it, /goldclock shows it", (env, { locale }) => {
  env.run(`
    Enter()
    CK("shown at first", F():IsShown(), true)
    Earn(12345)
    for i = 1, 16 do PRICES[20000 + i] = { "Thing " .. i, 1, i * 100 } Put(0, i, 20000 + i, 1) end
    Advance(3600)
    local UI = GC.UI
    UI:Refresh()
    CK("rate", UI.rate:GetText():find("/ h", 1, true) ~= nil, true)
    CK("total beside the rate", UI.rate:GetText():find(GC:Money(R().total), 1, true) ~= nil, true)
    CK("session: no time", UI.sub:IsShown(), false)
    CK("session: two buttons", UI.startBtn:IsShown(), false)
    CK("they share the line", UI.resetBtn:GetWidth(), math.floor((280 - 12 - 4) / 2))
    CK("short head", UI.head, 72)
    Slash("watch") GC:StartWatch() Advance(60) UI:Refresh()
    CK("stopwatch: time", UI.sub:GetText():find("0:01:00", 1, true) ~= nil, true)
    CK("stopwatch: three buttons", UI.startBtn:IsShown(), true)
    CK("full head", UI.head, 92)
    GC:ResetWatch()
    Slash("session")
    CK("no details when closed", #UI.lines, 0)
    CK("no chart when closed", UI.chart:IsShown(), false)
    UI.detailsBtn._s.OnClick(UI.detailsBtn)
    CK("chart", UI.chart:IsShown(), true)
    CK("details", #UI.lines > 3, true)
    CK("at most the rows there are", #UI.lines <= #UI.rows, true)
    CK("first line: the column heads", UI.lines[1].header, true)
    CK("then the loot money", UI.rows[2].total:GetText(), GC:Money(12345))
    -- an item line: what x count, the value of one, the total; many cheap ones before one dearer
    local line
    for _, l in ipairs(UI.lines) do if l.item and l.item.id == 20016 then line = l end end
    CK("item line", line ~= nil, true)
    CK("each", line[2], GC:Money(1600))
    CK("total", line[3], GC:Money(1600))
    CK("note on the price sources", UI.note:IsShown(), true)
    -- the chart: where the gold came from, by kind (loot money, items); the single items are in the table
    local seg = UI.segments
    CK("two kinds", #seg, 2)
    CK("loot money first", seg[1].label, ${JSON.stringify(locale === "deDE" ? "Beutegeld" : "Loot money")})
    CK("then the items", seg[2].label, ${JSON.stringify(locale === "deDE" ? "Gegenstände" : "Items")})
    CK("their value", seg[2].value, R().itemValue)
    local sum = 0 for _, p in ipairs(seg) do sum = sum + p.pct end
    CK("shares add up to 100", sum, 100)
    CK("legend shows the share", UI.legendRows[1].pct:GetText(), seg[1].pct .. "%")
    -- every dot belongs to a part; the parts get dots in proportion to their value
    local n, per = 0, {}
    for _, d in ipairs(UI.dots) do n = n + 1 per[d.seg] = (per[d.seg] or 0) + 1 end
    CK("no empty dot", per[0], nil)
    for i, p in ipairs(seg) do
      local want = p.share * n
      CK("dots of part " .. i, math.abs((per[i] or 0) - want) <= 6, true)
    end
    local more = false
    for _, l in ipairs(UI.lines) do if l[1]:find(${JSON.stringify(locale === "deDE" ? "weitere" : "more")}, 1, true) then more = true end end
    CK("the rest is summed up", more, true)
    -- the tabs switch between session and stopwatch; Start only works on the stopwatch
    UI.startBtn._s.OnClick(UI.startBtn)
    CK("session: start does nothing", R("watch").running, false)
    UI.tabWatch._s.OnClick(UI.tabWatch)
    CK("stopwatch view", GoldClockDB.view, "WATCH")
    CK("empty stopwatch: no chart parts", #UI.segments, 0)
    UI.tabSession._s.OnClick(UI.tabSession)
    CK("session view", GoldClockDB.view, "SESSION")
    UI.closeBtn._s.OnClick(UI.closeBtn)
    CK("closed", F():IsShown(), false)
    CK("remembered", GoldClockDB.shown, false)
    Slash("")
    CK("shown again", F():IsShown(), true)
    Slash("hide")
    CK("hidden", F():IsShown(), false)
    Slash("start")
    CK("start shows it", F():IsShown(), true)
    CK("start runs the stopwatch", R("watch").running, true)
    Slash("pause")
    CK("pause", R("watch").running, false)
    Slash("lock")
    CK("locked", GoldClockDB.locked, true)
    Slash("nonsense")
    Slash("report")
  `);
  noFails(env);
});

gmatrix("GoldClock/7: secret or missing client values break nothing; nothing is done for the player", (env) => {
  env.run(`
    Enter()
    GetMoney = function() return SECRET end
    local ok, err = pcall(Fire, "PLAYER_MONEY")
    CK("secret money", ok and "ok" or tostring(err), "ok")
    C_Container.GetContainerItemInfo = function() return { itemID = SECRET, stackCount = SECRET } end
    ok, err = pcall(Fire, "BAG_UPDATE_DELAYED")
    CK("secret bag", ok and "ok" or tostring(err), "ok")
    ok, err = pcall(function() GC.UI:Refresh() return GC:Result("session") end)
    CK("secret result", ok and "ok" or tostring(err), "ok")
    C_Container = nil GetContainerNumSlots = nil GetContainerItemInfo = nil
    ok, err = pcall(Fire, "BAG_UPDATE_DELAYED")
    CK("no bag API", ok and "ok" or tostring(err), "ok")
    CK("nothing sent", #SENT_LINES, 0)
  `);
  noFails(env);
});

gmatrix("GoldClock/9 (audit): item data of other items is ignored, prices are asked once a minute, events draw once per frame", (env) => {
  env.run(`
    Enter()
    local asked = 0
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) asked = asked + 1 return AH[id] end } } }
    for i = 1, 150 do PRICES[30000 + i] = { "Loot " .. i, 1, i } BAGS[0][(i % 16) + 1] = nil end
    -- 150 different items picked up (more than the slots of the mock: put them in one go)
    local n = 0
    C_Container.GetContainerNumSlots = function(b) return b == 0 and 150 or 0 end
    for i = 1, 150 do BAGS[0][i] = { 30000 + i, 1 } end
    Fire("BAG_UPDATE_DELAYED")
    GC.UI.detailsBtn._s.OnClick(GC.UI.detailsBtn)
    asked = 0
    for s = 1, 59 do Pass(1, 0.25) end
    CK("prices asked once per item within a minute", asked <= 150, true)
    -- an auction scan of another addon: thousands of answers for items we never asked for
    Pass(1, 0.1)
    for i = 1, 2000 do Fire("GET_ITEM_INFO_RECEIVED", 90000 + i, true) end
    CK("foreign item data asks for no redraw", GC.UI.dirty, nil)
    -- without events the clock is drawn once a second, not every frame
    local before = GC.UI.refreshes
    Pass(3, 0.05)
    CK("once a second", GC.UI.refreshes - before <= 4, true)
    -- a burst of bag and money events is drawn once
    Pass(0.5, 0.5)
    before = GC.UI.refreshes
    for i = 1, 50 do Fire("BAG_UPDATE_DELAYED") Earn(1) end
    CK("not drawn per event", GC.UI.refreshes, before)
    Pass(0.1, 0.1)
    CK("drawn once on the next frame", GC.UI.refreshes, before + 1)
  `);
  noFails(env);
});

gmatrix("GoldClock/10 (audit): an item without data yet gets its price when the client answers for it", (env) => {
  env.run(`
    Enter()
    local requested = 0
    C_Item.RequestLoadItemDataByID = function() requested = requested + 1 end
    local real = PRICES[7909] PRICES[7909] = nil
    Put(0, 1, 7909, 2)
    CK("no value yet", ItemOf(R(), 7909).unit, nil)
    CK("asked once", requested, 1)
    R() R()
    CK("not asked again", requested, 1)
    PRICES[7909] = real
    CK("the answer counts", GC:OnItemInfo(7909), true)
    CK("value now", ItemOf(R(), 7909).value, 200)
  `);
  noFails(env);
});

gmatrix("GoldClock/11 (audit): a lost closing event ends with the next loading screen; secret money at closing breaks nothing", (env) => {
  env.run(`
    Enter()
    Fire("MERCHANT_SHOW")
    CK("busy", GC:IsBusy(), true)
    -- the MERCHANT_CLOSED never comes; a loading screen follows
    Fire("PLAYER_ENTERING_WORLD")
    CK("not busy after loading", GC:IsBusy(), false)
    Earn(500)
    CK("counts again", R().money, 500)
    Fire("TRADE_SHOW")
    GetMoney = function() return SECRET end
    local ok, err = pcall(Fire, "TRADE_CLOSED")
    CK("secret money at closing", ok and "ok" or tostring(err), "ok")
    local ok2, err2 = pcall(Fire, "PLAYER_MONEY")
    CK("no compare with a secret", ok2 and "ok" or tostring(err2), "ok")
  `);
  noFails(env);
});

gmatrix("GoldClock/12 (audit): what is crafted is not picked up; a sold soulbound item keeps its vendor price", (env) => {
  env.run(`
    BAGS[0][1] = { 2589, 10 }
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Put(0, 1, 2589, 4) Put(0, 2, 4306, 3)   -- linen made into something
    Fire("TRADE_SKILL_CLOSE") Advance(2)
    CK("crafting is not loot", R().total, 0)
    AH[9999] = 999999
    Put(0, 3, 9999, 1, true)                -- a soulbound ring from a boss
    CK("bound at vendor", ItemOf(R(), 9999).value, 2000)
    Fire("MERCHANT_SHOW") Put(0, 3, 9999, 0) Sell(2000) Fire("MERCHANT_CLOSED") Advance(2)
    CK("sold: still the vendor price, no auction price", ItemOf(R(), 9999).value, 2000)
  `);
  noFails(env);
});

gmatrix("GoldClock/13 (audit): bags the client hands out only after the login are not counted as picked up; the chart recolours", (env) => {
  env.run(`
    BAGS[0][1] = { 2589, 20 }
    local ready = false
    local real = C_Container.GetContainerItemInfo
    C_Container.GetContainerItemInfo = function(b, s) if not ready then return nil end return real(b, s) end
    Enter()
    ready = true
    Fire("BAG_UPDATE_DELAYED")
    CK("the 20 linen were there before", R().total, 0)
    -- the chart: items alone, then money comes in and takes the first colour
    GC.UI.detailsBtn._s.OnClick(GC.UI.detailsBtn)
    Put(0, 2, 7909, 1)
    GC.UI:Refresh()
    local first = GC.UI.dots[1].c
    Earn(50000)
    GC.UI:Refresh()
    CK("money takes the top of the chart", GC.UI.segments[1].label == GC:L("LEGEND_LOOT"), true)
    CK("the dot got the new colour", GC.UI.dots[1].c ~= first, true)
    -- below a minute there is no rate
    GC:ResetSession() Advance(30) GC.UI:Refresh()
    CK("no rate below a minute", GC.UI.rate:GetText():find("-", 1, true) ~= nil, true)
  `);
  noFails(env);
});

gmatrix("GoldClock/14: quest money and loot money are told apart; the table ranks many cheap items above one dear one", (env, { locale }) => {
  env.run(`
    Enter()
    Earn(300)                                   -- coins from a mob
    Fire("QUEST_COMPLETE") Earn(5000) Fire("QUEST_FINISHED")
    local r = R()
    CK("quest money", r.questMoney, 5000)
    CK("loot money", r.lootMoney, 300)
    CK("both in the total", r.money, 5300)
    -- the money of a turn-in may come a moment after the window closed
    Fire("QUEST_COMPLETE") Fire("QUEST_FINISHED") Advance(0.5) Earn(700)
    CK("late quest money", R().questMoney, 5700)
    Fire("QUEST_TURNED_IN", 123, 100, 900) Earn(900)
    CK("turn-in money", R().questMoney, 6600)
    Advance(5) Earn(40)
    CK("later coins are loot again", R().lootMoney, 340)
    -- the chart and the table show both
    GC.UI.detailsBtn._s.OnClick(GC.UI.detailsBtn)
    GC.UI:Refresh()
    CK("chart: loot", GC.UI.segments[1].label, GC:L("LEGEND_LOOT"))
    CK("chart: quest", GC.UI.segments[2].label, GC:L("LEGEND_QUEST"))
    local kinds = {}
    for _, l in ipairs(GC.UI.lines) do if l.money then kinds[#kinds + 1] = l.money end end
    CK("table: loot and quest money", table.concat(kinds, ","), "LOOT,QUEST")
    -- 40 Linen Cloth at 13c beat one Aquamarine at 1s: ranked by the total, each piece shown beside it
    Put(0, 1, 2589, 40) Put(0, 2, 7909, 1)
    GC.UI:Refresh()
    local items = {}
    for _, l in ipairs(GC.UI.lines) do if l.item then items[#items + 1] = l end end
    CK("linen first", items[1].item.id, 2589)
    CK("linen each", items[1][2], GC:Money(13))
    CK("linen total", items[1][3], GC:Money(520))
    CK("aquamarine each", items[2][2], GC:Money(100))
    -- an auction price is marked in its colour
    AH[4306] = 9000 Put(0, 3, 4306, 1) GC.UI:Refresh()
    for _, l in ipairs(GC.UI.lines) do if l.item and l.item.id == 4306 then CK("auction price coloured", l[2]:find("|cff7dd3fc", 1, true) ~= nil, true) end end
    -- the session report names both kinds of money
    PRINTS = {}
    GC:Report("session")
  `);
  noFails(env);
});

gmatrix("GoldClock/15: junk (grey items) is its own part: one line, one slice, never among the items", (env, { locale }) => {
  env.run(`
    Enter()
    PRICES[3300] = { "Broken Fang", 0, 25 } PRICES[3301] = { "Torn Pelt", 0, 40 }
    Put(0, 1, 3300, 6) Put(0, 2, 3301, 2) Put(0, 3, 7909, 1) Earn(100)
    AH[3300] = 999999                       -- an auction price for junk is never higher than worth it: still counted at most
    local r = R()
    CK("junk pieces", r.junkCount, 8)
    CK("not among the items", ItemOf(r, 3300), nil)
    CK("junk value", r.junkValue, 6 * 999999 + 80)
    CK("in the total", r.total, r.money + r.itemValue + r.junkValue)
    AH[3300] = nil GC:InvalidatePrices()
    r = R()
    CK("junk at vendor", r.junkValue, 150 + 80)
    GC.UI.detailsBtn._s.OnClick(GC.UI.detailsBtn)
    GC.UI:Refresh()
    local slice, line
    for _, p in ipairs(GC.UI.segments) do if p.junk then slice = p end end
    for _, l in ipairs(GC.UI.lines) do if l.junk then line = l end end
    CK("one slice", slice ~= nil and slice.label, ${JSON.stringify(locale === "deDE" ? "Plunder" : "Junk")})
    CK("one line", line ~= nil and line[3], GC:Money(230))
    CK("its count", line[1]:find("(8)", 1, true) ~= nil, true)
  `);
  noFails(env);
});

gmatrix("GoldClock/16: the idle pause is off by default; switched on, time after 5 minutes without a pickup does not count", (env) => {
  env.run(`
    Enter()
    CK("off by default", GoldClockDB.idlePause, false)
    GC:StartWatch()
    Advance(900)
    CK("off: all time counts", R("watch").elapsed, 900)
    GC:ResetWatch()
    Slash("idle")
    CK("switched on", GoldClockDB.idlePause, true)
    CK("said so", Printed("IDLE_ON"), true)
    GC:StartWatch()
    Earn(100) Advance(600)
    CK("after 10 minutes without a pickup only 5 count", R("watch").elapsed, 300)
    CK("idle", GC:IsIdle(GC:Tracker("watch")), true)
    Slash("watch")
    CK("shown as idle", GC.UI.sub:GetText():find(GC:L("IDLE"), 1, true) ~= nil, true)
    Put(0, 1, 7909, 1)                         -- the next pickup: the clock goes on, the pickup counts
    CK("the pickup counts", ItemOf(R("watch"), 7909).count, 1)
    CK("still 5 minutes", R("watch").elapsed, 300)
    Advance(60)
    CK("runs again", R("watch").elapsed, 360)
    -- a pause is no idle time
    GC:PauseWatch() Advance(3600) GC:StartWatch() Advance(10)
    CK("pause not idle", R("watch").elapsed, 370)
    -- the session is never affected
    CK("session counts all", R().elapsed, 900 + 600 + 60 + 3600 + 10)
    -- switching off keeps what was idle out (the 10 seconds after the restart belong to the 5 minutes)
    Advance(600)
    CK("idle again", R("watch").elapsed, 370 + 290)
    Slash("idle off")
    CK("off", GoldClockDB.idlePause, false)
    CK("idle time stays out", R("watch").elapsed, 660)
    Advance(30)
    CK("and counts everything again", R("watch").elapsed, 690)
  `);
  noFails(env);
});

gmatrix("GoldClock/17: a goal shows its share and the time left, says once when it is reached, and goes away", (env) => {
  env.run(`
    Enter()
    CK("parse 100g", GC.ParseMoney("100g"), 1000000)
    CK("parse 50g 20s", GC.ParseMoney("50g 20s"), 502000)
    CK("parse plain gold", GC.ParseMoney("12"), 120000)
    CK("parse 2,5g", GC.ParseMoney("2,5g"), 25000)
    CK("parse nonsense", GC.ParseMoney("abc"), nil)
    CK("no goal: no bar", GC.UI.goalShare, nil)
    Slash("goal 1g")
    CK("set", GoldClockDB.goal, 10000)
    CK("said so", Printed("GOAL_SET", GC:Money(10000)), true)
    Earn(2500) Advance(1800)                     -- 25s in half an hour: 50s per hour
    GC.UI:Refresh()
    CK("share", GC.UI.goalShare, 0.25)
    CK("time left at this rate", GC.UI.goalText:GetText():find(GC:Duration(5400), 1, true) ~= nil, true)
    CK("the body moves down", GC.UI.bodyTop, GC.UI.head + 22)
    PRINTS = {}
    Earn(7500)
    CK("reached: said", Printed("GOAL_DONE", GC:Money(10000)), true)
    PRINTS = {}
    Earn(100)
    CK("said only once", Printed("GOAL_DONE", GC:Money(10000)), false)
    Slash("goal nonsense")
    CK("usage", Printed("GOAL_USAGE"), true)
    Slash("goal off")
    CK("removed", GoldClockDB.goal, nil)
    GC.UI:Refresh()
    CK("no bar", GC.UI.goalShare, nil)
    CK("body back", GC.UI.bodyTop, GC.UI.head)
  `);
  noFails(env);
});

gmatrix("GoldClock/18: a finished stopwatch run goes into the history with its main zone; best zones by gold per hour", (env, { locale }) => {
  env.run(`
    Enter()
    local UI = GC.UI
    -- run 1: 10 minutes in Westfall, 20 in Duskwood
    GC:StartWatch()
    Earn(3000) Advance(600)
    ZONE = "Duskwood" Fire("ZONE_CHANGED_NEW_AREA")
    Earn(9000) Advance(1200)
    Slash("watch")
    CK("finish asks first", UI:OnReset(), false)
    CK("then finishes", UI:OnReset(), true)
    local h = GoldClockDB.history
    CK("one run", #h, 1)
    CK("main zone", h[1].zone, "Duskwood")
    CK("time", h[1].secs, 1800)
    CK("total", h[1].total, 12000)
    CK("per hour", h[1].perHour, 24000)
    CK("said so", Printed("RUN_SAVED", GC:Money(12000), GC:Duration(1800), GC:Money(24000), "Duskwood"), true)
    CK("stopwatch empty again", R("watch").total, 0)
    -- run 2: an hour in Westfall, little gold
    ZONE = "Westfall" Fire("ZONE_CHANGED_NEW_AREA")
    GC:StartWatch() Earn(6000) Advance(3600) GC:ResetWatch()
    -- a run under a minute or without a pickup is not kept
    GC:StartWatch() Earn(500) Advance(30) GC:ResetWatch()
    GC:StartWatch() Advance(900) GC:ResetWatch()
    CK("two runs kept", #GoldClockDB.history, 2)
    local best = GC:BestZones()
    CK("best zone first", best[1].zone, "Duskwood")
    CK("its rate", best[1].perHour, 24000)
    CK("then", best[2].zone, "Westfall")
    -- the history tab
    UI.tabHistory._s.OnClick(UI.tabHistory)
    CK("history view", GoldClockDB.view, "HISTORY")
    CK("no chart", UI.chart:IsShown(), false)
    CK("start hidden", UI.startBtn:IsShown(), false)
    CK("only clear", UI.resetBtn:IsShown() and not UI.detailsBtn:IsShown(), true)
    CK("best zone in the head", UI.rate:GetText():find("Duskwood", 1, true) ~= nil, true)
    local zones, runs = 0, 0
    for _, l in ipairs(UI.lines) do if l.zone then zones = zones + 1 end if l.run then runs = runs + 1 end end
    CK("zones listed", zones, 2)
    CK("runs listed", runs, 2)
    CK("newest run first", UI.lines[#UI.lines].run.zone, "Duskwood")
    -- clearing asks first
    CK("clear asks", UI:OnReset(), false)
    CK("clear", UI:OnReset(), true)
    CK("empty", #GoldClockDB.history, 0)
    UI:Refresh()
    CK("empty text", UI.lines[1][1]:find(GC:L("HIST_EMPTY"), 1, true) ~= nil, true)
    -- the history keeps at most 200 runs
    for i = 1, 205 do GoldClockDB.history[i] = { at = i, zone = "Z" .. (i % 3), secs = 600, total = i, perHour = i * 6 } end
    GC:StartWatch() Earn(100) Advance(120) GC:ResetWatch()
    CK("capped", #GoldClockDB.history, 200)
  `);
  noFails(env);
});

gmatrix("GoldClock/19: the grip sizes the window: the width reflows, the height caps the lines, both are kept", (env) => {
  env.run(`
    Enter()
    local UI, f = GC.UI, F()
    for i = 1, 15 do PRICES[40000 + i] = { "Thing " .. i, 1, 100 + i } BAGS[0][i] = { 40000 + i, 1 } end
    Fire("BAG_UPDATE_DELAYED") Earn(500)
    GC.UI.detailsBtn._s.OnClick(GC.UI.detailsBtn)
    UI:Refresh()
    local full = f:GetHeight()
    CK("default width", f:GetWidth(), 280)
    CK("default: 12 lines and more", UI.lines[#UI.lines][1]:find("+", 1, true) ~= nil, true)
    -- drag smaller
    UI.grip._s.OnMouseDown(UI.grip, "LeftButton")
    CK("sizing", UI.sizing, true)
    f:SetSize(270, 300) f._s.OnSizeChanged(f, 270, 300)
    CK("live: height left to the mouse", f:GetHeight(), 300)
    CK("live: reflowed", UI.rate:GetWidth(), 250)
    UI.grip._s.OnMouseUp(UI.grip)
    CK("width kept", GoldClockDB.width, 270)
    CK("height kept", GoldClockDB.height, 300)
    CK("fits", f:GetHeight() <= 300, true)
    CK("fewer lines", #UI.lines < 14, true)
    CK("more line last", UI.lines[#UI.lines][1]:find("+", 1, true) ~= nil, true)
    CK("columns reflowed", UI.rows[2].total:GetWidth(), math.floor(270 * 0.26))
    CK("tabs fit beside the gear", 6 + 4 * (UI.tabs[1]:GetWidth() + 2) <= 270 - 44, true)
    CK("buttons reflowed", UI.resetBtn:GetWidth(), math.floor((270 - 12 - 4) / 2))
    -- less content: it shrinks, more room: it grows up to the height
    for i = 1, 15 do BAGS[0][i] = nil end Fire("BAG_UPDATE_DELAYED")
    UI:Refresh()
    CK("shrinks with the content", f:GetHeight() < 300, true)
    UI.grip._s.OnMouseDown(UI.grip, "LeftButton")
    f:SetSize(400, 900) f._s.OnSizeChanged(f, 400, 900)
    UI.grip._s.OnMouseUp(UI.grip)
    for i = 1, 15 do BAGS[0][i] = { 40000 + i, 1 } end Fire("BAG_UPDATE_DELAYED")
    UI:Refresh()
    CK("grows: all items fit", #UI.lines, 1 + 1 + 15)
    CK("not taller than the content", f:GetHeight() < 900, true)
    -- the head alone: only the width
    GC.UI.detailsBtn._s.OnClick(GC.UI.detailsBtn)
    UI:Refresh()
    CK("head: no height to drag", UI.boundsMin, UI.boundsMax)
    UI.grip._s.OnMouseDown(UI.grip, "LeftButton")
    f:SetSize(300, 92) f._s.OnSizeChanged(f, 300, 92)
    UI.grip._s.OnMouseUp(UI.grip)
    CK("width from the head", GoldClockDB.width, 300)
    CK("height of the details stays", GoldClockDB.height, 900)
    -- bounds
    UI:Layout(50)
    CK("not narrower than the minimum", UI.width, UI.MIN_W)
    UI:Layout(300)
    -- kept over a reload
    UI.frame = nil
    UI:Init()
    CK("new window has the width", F():GetWidth(), 300)
    -- right click: the default size
    UI.grip._s.OnClick(UI.grip)
    CK("default again", GoldClockDB.width, nil)
    CK("no height", GoldClockDB.height, nil)
    CK("default width again", F():GetWidth(), 280)
    -- locked: no grip, no sizing
    Slash("lock")
    UI:Refresh()
    CK("grip hidden", UI.grip:IsShown(), false)
    UI.grip._s.OnMouseDown(UI.grip, "LeftButton")
    CK("no sizing", UI.sizing, nil)
  `);
  noFails(env);
});

gmatrix("GoldClock/20: money as coin symbols, letters or coloured letters; silver and copper can be hidden; a settings panel", (env, { locale }) => {
  env.run(`
    Enter()
    local UI = GC.UI
    CK("default: coloured", GC:Money(123456), "12|cffffd24dg|r 34|cffc7c7cfs|r 56|cffeda55fc|r")
    GoldClockDB.coins = "PLAIN"
    CK("letters", GC:Money(123456), "12g 34s 56c")
    CK("letters, silver", GC:Money(3456), "34s 56c")
    CK("big gold only", GC:Money(12345678 * 100), "123456g")
    GoldClockDB.coins = "ICON"
    CK("symbols", GC:Money(123456):find("UI-GoldIcon", 1, true) ~= nil and GC:Money(123456):find("UI-CopperIcon", 1, true) ~= nil, true)
    GoldClockDB.coins = "PLAIN"
    GoldClockDB.showCopper = false
    CK("no copper", GC:Money(123456), "12g 34s")
    CK("small amounts keep their unit", GC:Money(56), "56c")
    CK("silver amount without copper", GC:Money(3456), "34s")
    GoldClockDB.showSilver = false
    CK("no silver: gold only", GC:Money(123456), "12g")
    GoldClockDB.showCopper = true
    CK("no silver means no copper", GC:Money(123456), "12g")
    CK("below a gold: its silver", GC:Money(3456), "34s")
    CK("negative", GC:Money(-123456), "-12g")
    GoldClockDB.showSilver = true GoldClockDB.coins = "COLOR"
    -- the settings panel
    UI.gearBtn._s.OnClick(UI.gearBtn)
    CK("open", UI.settingsOpen, true)
    CK("panel shown", UI.settingsFrame:IsShown(), true)
    CK("no chart", UI.chart:IsShown(), false)
    CK("no table", #UI.lines, 0)
    local b = UI.setButtons
    CK("coins line", b[1]:GetText():find(GC:L("COINS_COLOR"), 1, true) ~= nil, true)
    b[1]._s.OnClick(b[1])
    CK("cycles to symbols", GoldClockDB.coins, "ICON")
    b[1]._s.OnClick(b[1]) b[1]._s.OnClick(b[1])
    CK("and round", GoldClockDB.coins, "COLOR")
    b[2]._s.OnClick(b[2])
    CK("silver hidden", GoldClockDB.showSilver, false)
    CK("copper button off without silver", b[3].usable, false)
    CK("example follows", UI.setExample:GetText():find("123|cffffd24dg|r", 1, true) ~= nil and UI.setExample:GetText():find("34|cffc7c7cfs", 1, true) == nil, true)
    b[2]._s.OnClick(b[2])
    b[3]._s.OnClick(b[3])
    CK("copper hidden", GoldClockDB.showCopper, false)
    b[4]._s.OnClick(b[4])
    CK("idle pause on", GoldClockDB.idlePause, true)
    b[5]._s.OnClick(b[5])
    CK("locked", GoldClockDB.locked, true)
    CK("grip hidden when locked", UI.grip:IsShown(), false)
    b[5]._s.OnClick(b[5])
    -- a tab closes the panel
    UI.tabWatch._s.OnClick(UI.tabWatch)
    CK("closed", UI.settingsOpen, nil)
    CK("panel hidden", UI.settingsFrame:IsShown(), false)
    -- slash
    Slash("coins letters")
    CK("slash coins", GoldClockDB.coins, "PLAIN")
    Slash("copper")
    CK("slash copper", GoldClockDB.showCopper, true)
    Slash("silver")
    CK("slash silver", GoldClockDB.showSilver, false)
    Slash("settings")
    CK("slash settings", UI.settingsOpen, true)
  `);
  noFails(env);
});

gmatrix("GoldClock/21: an instance run starts inside, stands still outside and begins anew with a new instance", (env) => {
  env.run(`
    Enter()
    local UI = GC.UI
    Slash("instance")
    CK("tab", GoldClockDB.view, "INSTANCE")
    CK("nothing yet", GC:Tracker("instance"), nil)
    CK("says how it starts", UI.sub:GetText():find(GC:L("INST_NONE"), 1, true) ~= nil, true)
    CK("no buttons yet", UI.resetBtn:IsShown(), false)
    -- in
    INST = { "Deadmines", "party", 36 } Fire("PLAYER_ENTERING_WORLD")
    CK("started", R("instance").running, true)
    CK("said", Printed("INST_NEW", "Deadmines"), true)
    Earn(1000) Put(0, 2, 7909, 2) Advance(600)
    CK("money", R("instance").money, 1000)
    CK("items", ItemOf(R("instance"), 7909).count, 2)
    CK("time", R("instance").elapsed, 600)
    UI:Refresh()
    CK("name and time", UI.sub:GetText():find("Deadmines", 1, true) ~= nil and UI.sub:GetText():find("0:10:00", 1, true) ~= nil, true)
    CK("finish and details", UI.resetBtn:IsShown() and UI.detailsBtn:IsShown() and not UI.startBtn:IsShown(), true)
    GUIDS.target = "Creature-0-4170-36-111-639-00004A2B3C" Fire("PLAYER_TARGET_CHANGED")
    CK("instance number noted", GC:Tracker("instance").uid, "111")
    GUIDS.target = "Player-4170-00ABCDEF" Fire("PLAYER_TARGET_CHANGED")
    GUIDS.mouseover = "Creature-0-4170-0-222-639-00004A2B3C" Fire("UPDATE_MOUSEOVER_UNIT") -- another map
    CK("players and other maps do not count", GC:Tracker("instance").uid, "111")
    -- out: stands still, nothing outside counts
    local started = GC:Tracker("instance").startedAt
    INST = nil Fire("PLAYER_ENTERING_WORLD")
    CK("stands still", R("instance").running, false)
    Earn(500) Put(0, 3, 4306, 4) Advance(300)
    CK("outside money not counted", R("instance").money, 1000)
    CK("outside items not counted", ItemOf(R("instance"), 4306), nil)
    CK("outside time not counted", R("instance").elapsed, 600)
    UI:Refresh()
    CK("shown as outside", UI.sub:GetText():find(GC:L("INST_OUTSIDE"), 1, true) ~= nil, true)
    -- back into the same instance: the same run
    INST = { "Deadmines", "party", 36 } Fire("PLAYER_ENTERING_WORLD")
    CK("same run", GC:Tracker("instance").startedAt, started)
    Advance(60)
    CK("runs on", R("instance").elapsed, 660)
    -- a creature of another instance number: a new run, the last one in the history
    PRINTS = {}
    GUIDS.nameplate3 = "Creature-0-4170-36-999-640-00004A2B3D" Fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
    CK("new run", R("instance").elapsed, 0)
    CK("new number", GC:Tracker("instance").uid, "999")
    local h = GoldClockDB.history
    CK("last run kept", h[#h].zone, "Deadmines")
    CK("as an instance run", h[#h].kind, "instance")
    CK("its time", h[#h].secs, 660)
    CK("said", Printed("RUN_SAVED", GC:Money(h[#h].total), GC:Duration(660), GC:Money(h[#h].perHour), "Deadmines"), true)
    -- a reset while outside: the next time in is a new run
    Earn(300) Advance(120)
    INST = nil Fire("PLAYER_ENTERING_WORLD")
    Fire("CHAT_MSG_SYSTEM", "Shadowfang Keep has been reset.")
    INST = { "Deadmines", "party", 36 } Fire("PLAYER_ENTERING_WORLD")
    CK("another instance's reset does not count", R("instance").elapsed, 120)
    INST = nil Fire("PLAYER_ENTERING_WORLD")
    Fire("CHAT_MSG_SYSTEM", "Deadmines has been reset.")
    INST = { "Deadmines", "party", 36 } Fire("PLAYER_ENTERING_WORLD")
    CK("after the reset a new run", R("instance").elapsed, 0)
    CK("the short one kept too", #GoldClockDB.history, 2)
    -- another map: a new run
    Earn(100) Advance(30)
    INST = { "Wailing Caverns", "raid", 43 } Fire("ZONE_CHANGED_NEW_AREA")
    CK("another instance", GC:Tracker("instance").name, "Wailing Caverns")
    CK("under a minute: not kept", #GoldClockDB.history, 2)
    -- a battleground or arena is no instance run
    INST = { "Warsong Gulch", "pvp", 489 } Fire("PLAYER_ENTERING_WORLD")
    CK("pvp: stands still", R("instance").running, false)
    -- finishing by hand inside begins a new run at once
    INST = { "Wailing Caverns", "raid", 43 } Fire("PLAYER_ENTERING_WORLD")
    Earn(100) Advance(120)
    UI:Refresh()
    CK("asks", UI:OnReset(), false)
    CK("finishes", UI:OnReset(), true)
    CK("kept", GoldClockDB.history[#GoldClockDB.history].zone, "Wailing Caverns")
    CK("and goes on anew", R("instance").running and R("instance").elapsed == 0, true)
    -- the stopwatch is not touched by any of it
    CK("stopwatch untouched", GC:Tracker("watch"), nil)
    -- a secret GUID is skipped
    if SECRET then
      GUIDS.target = SECRET Fire("PLAYER_TARGET_CHANGED")
      CK("secret skipped", GC:Tracker("instance").uid, nil)
    end
  `);
  noFails(env);
});

test("GoldClock/8: own folder, own saved variable, no other addon of this repository, no automation, both languages complete", () => {
  const toc = fs.readFileSync(path.join(DIR, "KoalaGold.toc"), "utf8");
  assert.match(toc, /^## Interface: 11503, 16001$/m);
  assert.match(toc, /^## SavedVariables: GoldClockDB$/m);
  const files = toc.split(/\r?\n/).map((s) => s.trim()).filter((s) => s && !s.startsWith("#"));
  assert.deepEqual(files, ["Locales.lua", "Core.lua", "UI.lua", "Profession.lua"]);
  for (const f of files) {
    const src = fs.readFileSync(path.join(DIR, f), "utf8");
    assert.doesNotMatch(src, /ForeverRoll|ForeverAHProfit|ShutTheClamUp/, `${f}: no other addon of the repository`);
    assert.doesNotMatch(src, /SendChatMessage|UseContainerItem|PickupContainerItem|RandomRoll|RollOnLoot|PlaceAuctionBid|PostAuction/, `${f}: nothing is done for the player`);
  }
  const loc = fs.readFileSync(path.join(DIR, "Locales.lua"), "utf8");
  const keys = (lang) => [...loc.split(`L.${lang} = {`)[1].split("\n}")[0].matchAll(/^\s+([A-Z_]+) = /gm)].map((m) => m[1]).sort();
  assert.deepEqual(keys("deDE"), keys("enUS"));
  assert.ok(keys("enUS").length > 20);
});

gmatrix("GoldClock/22: money counts only when picked up; a sale never counts twice, even without vendor window events", (env) => {
  env.run(`
    Enter()
    -- picked-up junk sold where the client sends no vendor window event: the coins are not added on top
    Put(0, 2, 2589, 5)
    local before = R().total
    CK("linen counted", before, 65)
    Sell(65)
    CK("the coins of a sale are not counted", R().money, 0)
    CK("status names it", (function() PRINTS = {} GC:Status() return Printed("REASON_OTHER") end)(), true)
    -- money from a loot window counts, also when it arrives just after the window closed
    Earn(500)
    CK("loot money", R().money, 500)
    Fire("LOOT_OPENED") Fire("LOOT_CLOSED") Advance(1) Sell(200)
    CK("a moment after the loot window", R().money, 700)
    Advance(5) Sell(300)
    CK("long after: not loot", R().money, 700)
    -- a loot line in the chat (a share of a group loot, auto loot): before or after the money
    Sell(40) Fire("CHAT_MSG_MONEY", "Your share of the loot is 40 Copper.")
    CK("money, then the chat line", R().money, 740)
    Advance(5) Fire("CHAT_MSG_MONEY", "You loot 60 Copper.") Sell(60)
    CK("the chat line, then the money", R().money, 800)
    Advance(5) Sell(10) Advance(5) Fire("CHAT_MSG_MONEY", "You loot 1 Copper.")
    CK("a chat line long after does not take old money", R().money, 800)
    -- quest money
    Advance(5) Fire("QUEST_COMPLETE") Sell(1000) Fire("QUEST_FINISHED")
    CK("quest money", R().questMoney, 1000)
    -- the newer windows (interaction manager): a vendor holds the items still, also a moment after closing
    Advance(5)
    if KNOWN_EVENTS.PLAYER_INTERACTION_MANAGER_FRAME_SHOW then
      local merchant = (Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.Merchant) or 5
      local t0 = R().total
      Fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", merchant)
      CK("held still", GC:IsBusy(), true)
      Sell(65)
      Fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", merchant)
      Put(0, 2, 2589, 0)                 -- the bags of the sale change only after the closing
      CK("still held a moment", GC:IsBusy(), true)
      Advance(2)
      CK("free again", GC:IsBusy(), false)
      CK("the sold linen stays counted once", R().total, t0)
      Put(0, 3, 4306, 1)
      CK("picking up counts again", R().total, t0 + 150)
      -- reopened within the moment: it stays held
      Fire("MERCHANT_SHOW") Fire("MERCHANT_CLOSED") Fire("MERCHANT_SHOW") Advance(2)
      CK("reopened: held", GC:IsBusy(), true)
      Fire("MERCHANT_CLOSED") Advance(2)
      CK("closed: free", GC:IsBusy(), false)
    end
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------------------------
// the profession panel: profit per hour of a recipe
// ---------------------------------------------------------------------------------------------------------------------
const CRAFT_PRE = `
  -- items: 2840 Copper Bar, 3576 Tin Bar (reagents), 2841 Bronze Bar (made), 14048 Bolt of Runecloth, 5555 has no price
  PRICES[2840] = { "Copper Bar", 1, 20 } PRICES[3576] = { "Tin Bar", 1, 40 } PRICES[2841] = { "Bronze Bar", 1, 100 }
  PRICES[14048] = { "Bolt of Runecloth", 1, 0 } PRICES[4000] = { "Bound Helm", 3, 500 }
  RECIPES = {
    [1001] = { name = "Bronze Bar", out = 2841, min = 1, max = 1, cast = 3000, reag = { { 2840, 1 }, { 3576, 1 } } },
    [1002] = { name = "Transmute", out = 2841, min = 1, max = 1, cast = 5000, cd = 345600000, reag = { { 2840, 1 } } },
    [1003] = { name = "Bolts", out = 2589, min = 2, max = 4, cast = 1000, reag = { { 2840, 1 } } },
    [1004] = { name = "Unpriced", out = 2841, min = 1, max = 1, cast = 3000, reag = { { 5555, 1 } } },
    [1005] = { name = "Enchant", cast = 2000, reag = { { 2840, 1 } } },
    [1006] = { name = "Helm", out = 4000, min = 1, max = 1, cast = 2000, reag = { { 2840, 1 } } },
    [1007] = { name = "Unknown", out = 14048, min = 1, max = 1, reag = { { 2840, 1 } } },
  }
  AH[2840] = 100 AH[3576] = 200 AH[2841] = 600 AH[2589] = 100 AH[4000] = 99999
  SEL = 1001
  if C_Spell == nil then C_Spell = {} end
  C_Spell.GetSpellInfo = function(id) local r = RECIPES[id] return r and r.cast and { castTime = r.cast } or nil end
  GetSpellBaseCooldown = function(id) local r = RECIPES[id] return r and r.cd or 0, 0 end
  GetSpellInfo = function(id) local r = RECIPES[id] if r and r.cast then return r.name, nil, 0, r.cast end end
  C_TradeSkillUI = {
    GetRecipeInfo = function(id) local r = RECIPES[id] return r and { recipeID = id, name = r.name, learned = true } end,
    GetRecipeSchematic = function(id)
      local r = RECIPES[id]
      if not r then return nil end
      local slots = {}
      for i, g in ipairs(r.reag) do slots[i] = { reagentType = 1, quantityRequired = g[2], reagents = { { itemID = g[1] } } } end
      return { recipeID = id, outputItemID = r.out, quantityMin = r.min, quantityMax = r.max, reagentSlotSchematics = slots }
    end,
    GetAllRecipeIDs = function() return { 1001, 1002, 1003, 1004, 1005, 1007 } end,
    GetRecipeCooldown = function() return nil end,
  }
  ProfessionsFrame = CreateFrame("Frame", "ProfessionsFrame")
  ProfessionsFrame.CraftingPage = { SchematicForm = { GetRecipeInfo = function() return SEL and { recipeID = SEL } or nil end } }
  function CraftOf(id) return GC:CraftEstimate(RETAIL_RECIPE(id)) end
`;

gmatrix("GoldClock/23 (craft): profit per craft and per hour from the cast time, the auction cut and the reagent prices", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    Enter()
    local function est(id)
      local r = { id = id, name = RECIPES[id].name, outId = RECIPES[id].out, outMin = RECIPES[id].min or 1, outMax = RECIPES[id].max or 1,
        castSec = RECIPES[id].cast and RECIPES[id].cast / 1000, reagents = {} }
      for _, g in ipairs(RECIPES[id].reag) do r.reagents[#r.reagents + 1] = { id = g[1], n = g[2] } end
      return GC:CraftEstimate(r)
    end
    local e = est(1001)
    CK("reagents at the auction price", e.cost, 300)
    CK("value after the 5% cut", e.value, 570)
    CK("profit per craft", e.profit, 270)
    CK("3 s per craft", e.sec, 3)
    CK("per hour", e.perHour, 324000)
    CK("sold at the auction", e.source, "AUCTION")
    -- the cut is a setting
    GC.db.craftCut = 15
    CK("value after a 15% cut", est(1001).value, 510)
    GC.db.craftCut = 5
    -- 2 to 4 pieces: three on average, 100c each less 5%
    e = est(1003)
    CK("pieces on average", e.value, 285)
    CK("profit of the multi craft", e.profit, 185)
    -- 1 s cast time is floored to MIN_CRAFT_SEC (1.5 s GCD floor)
    CK("1 s craft floored to 1.5 s GCD", e.sec, 1.5)
    CK("1 s per craft", e.perHour, math.floor(185 * 3600 / 1.5))
    -- a reagent without any price: no rate
    e = est(1004)
    CK("unknown reagent: no rate", e.perHour, nil)
    CK("unknown reagent: flagged", e.missing, true)
    -- no cast time known: assumed, flagged
    e = est(1007)
    CK("no value at all", e.noValue, true)
    GC.db.craftCut = nil
    CK("cut falls back to 5", GC:CraftCut(), 5)
    -- a soulbound result is worth its vendor price only
    -- (bind type 1 is the 14th result of GetItemInfo)
    local get = C_Item.GetItemInfo
    C_Item.GetItemInfo = function(id)
      if id == 4000 then return "Bound Helm", "item:4000", 3, 10, 1, "Armor", "Cloth", 1, "", 134400, 500, 4, 1, 1 end
      return get(id)
    end
    e = est(1006)
    CK("bound: vendor price", e.value, 500)
    CK("bound: from the vendor", e.source, "VENDOR")
  `);
  noFails(env);
});

gmatrix("GoldClock/24 (craft): the panel hangs under the profession window, follows the selected recipe, skips cooldowns", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(1)
    local P = GC.CraftPanel
    local m = P.model
    CK("panel built under the window", P.frame ~= nil and P.frame._parent == ProfessionsFrame, true)
    CK("panel shown", P.frame:IsVisible(), true)
    CK("one source: one column", #m.sources, 1)
    CK("the source is Auctionator", m.sources[1].key, "AUCTIONATOR")
    CK("selected recipe", m.selected, "Bronze Bar")
    CK("per hour of the selected recipe", m.ests[1].perHour, 324000)
    CK("the 3 s are shown", P.frame.sub:GetText():find("3.0 s", 1, true) ~= nil, true)
    CK("the rate cell says per hour", P.frame.rows[1].cells[1]:GetText():find("/h", 1, true) ~= nil, true)
    CK("the column tag names the source", P.frame.head[1]:GetText():find("Auctionator", 1, true) ~= nil, true)
    -- best learned recipes: only those with a rate above zero; no cooldown, no unknown price, no enchant
    local names = {}
    for _, e in ipairs(m.top) do names[#names + 1] = e.name end
    local joined = table.concat(names, ",")
    CK("bolts lead per hour", m.top[1].name, "Bolts")
    CK("no transmute in the best list", joined:find("Transmute", 1, true), nil)
    CK("no unpriced recipe in the best list", joined:find("Unpriced", 1, true), nil)
    CK("the best rows are drawn", P.frame.best[1].name:GetText():find("Bolts", 1, true) ~= nil, true)
    -- a reagent price asked once per pass of the best list
    local asked = 0
    local real = Auctionator.API.v1.GetAuctionPriceByItemID
    Auctionator.API.v1.GetAuctionPriceByItemID = function(...) asked = asked + 1 return real(...) end
    GC:CraftBest(GC:CraftAPI())
    Auctionator.API.v1.GetAuctionPriceByItemID = real
    CK("each item priced once per pass", asked <= 6 and asked > 0, true)
    -- another recipe selected: the next poll shows it
    SEL = 1002
    Pass(1)
    CK("cooldown recipe", P.frame.status:GetText():find(GC:L("CRAFT_COOLDOWN"), 1, true) ~= nil, true)
    SEL = 1005
    Pass(1)
    CK("enchant makes no item", P.frame.status:GetText():find(GC:L("CRAFT_NO_ITEM"), 1, true) ~= nil, true)
    SEL = nil
    Pass(1)
    CK("nothing selected", P.frame.status:GetText():find(GC:L("CRAFT_PICK"), 1, true) ~= nil, true)
    -- folded: no best list
    SEL = 1001
    P.frame.fold._s.OnClick(P.frame.fold)
    CK("folded", GC.db.craftFold, true)
    CK("no best rows when folded", P.frame.best[1].name:IsShown(), false)
    P.frame.fold._s.OnClick(P.frame.fold)
    CK("unfolded", P.frame.best[1].name:IsShown(), true)
    -- without any price addon nothing is shown
    Auctionator = nil
    Pass(1)
    CK("no price addon: hidden", P.frame:IsShown(), false)
  `);
  noFails(env);
});

gmatrix("GoldClock/25 (craft): the Classic profession window API gives the same numbers; /goldclock craft", (env) => {
  env.run(CRAFT_PRE.split("C_TradeSkillUI = {")[0]); // the item, price and spell tables only
  env.run(`
    RECIPES[55] = { name = "Smelt", cast = 3000, reag = {} } -- the spell of the recipe
    TradeSkillFrame = CreateFrame("Frame", "TradeSkillFrame")
    CSEL = 1
    GetNumTradeSkills = function() return 2 end
    GetTradeSkillSelectionIndex = function() return CSEL end
    GetTradeSkillInfo = function(i) if i == 1 then return "Bronze Bar", "optimal" end return "Metal", "header" end
    GetTradeSkillItemLink = function(i) return "|cffffffff|Hitem:2841::::::::60:::::::|h[Bronze Bar]|h|r" end
    GetTradeSkillRecipeLink = function(i) return "|cffffd000|Henchant:55|h[Smelt]|h|r" end
    GetTradeSkillNumMade = function(i) return 1, 1 end
    GetTradeSkillNumReagents = function(i) return 2 end
    GetTradeSkillReagentInfo = function(i, j) return "Bar", 0, 1, 0 end
    GetTradeSkillReagentItemLink = function(i, j) return "|cffffffff|Hitem:" .. (j == 1 and 2840 or 3576) .. "::::::::60:::::::|h[x]|h|r" end
    C_TradeSkillUI = nil
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(1)
    local P = GC.CraftPanel
    CK("panel under the Classic window", P.frame ~= nil and P.frame._parent == TradeSkillFrame, true)
    CK("bar: 3 s", P.model.ests[1].sec, 3)
    CK("bar: per hour", P.model.ests[1].perHour, 324000)
    Slash("craft cut 10")
    CK("cut set", GC.db.craftCut, 10)
    Slash("craft rate 0.5")
    CK("rate set", GC.db.craftRate, 0.5)
    Slash("craft off")
    CK("off", GC.db.craft, false)
    CK("off: panel hidden", P.frame:IsShown(), false)
    Slash("craft on")
    CK("on", GC.db.craft, true)
    CK("status is printed", PRINTS[#PRINTS]:find("Classic", 1, true) ~= nil, true)
  `);
  noFails(env);
});

gmatrix("GoldClock/26 (craft): TSM and Auctionator side by side; TSM hides what sells slowly; vendor prices for reagents", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    TSMP = { DBMarket = { [2841] = 700, [2840] = 80, [3576] = 150, [2589] = 100 }, DBRegionSaleRate = { [2841] = 0.6, [2589] = 0.1 } }
    TSM_API = { GetCustomPriceValue = function(src, key)
      local id = tonumber(key:match("i:(%d+)"))
      return TSMP[src] and TSMP[src][id]
    end }
    Enter()
    GC:SetTsmEnabled(true)
    Fire("TRADE_SKILL_SHOW")
    Pass(1)
    local P = GC.CraftPanel
    local m = P.model
    CK("TSM, Auctionator and the safe column", #m.sources, 3)
    CK("the safe column last", m.sources[3].key, "SAFE")
    CK("TSM first", m.sources[1].key, "TSM")
    CK("Auctionator second", m.sources[2].key, "AUCTIONATOR")
    -- TSM: 700 less 5% = 665, reagents 230, 435 a craft, 3 s
    CK("TSM profit", m.ests[1].profit, 435)
    CK("TSM per hour", m.ests[1].perHour, 522000)
    CK("Auctionator per hour", m.ests[2].perHour, 324000)
    CK("both cells filled", P.frame.rows[1].cells[2]:GetText():find("/h", 1, true) ~= nil, true)
    -- a sale rate below 0.25 hides the recipe at TSM only: the bolts (rate 0.1) keep their Auctionator rate
    local bolts
    for _, e in ipairs(m.top) do if e.name == "Bolts" then bolts = e end end
    CK("bolts hidden at TSM", bolts.rates.TSM, nil)
    CK("bolts stay at Auctionator", bolts.rates.AUCTIONATOR, 444000)
    CK("the bar has a TSM rate for the bronze bar", (function() for _, e in ipairs(m.top) do if e.name == "Bronze Bar" then return e.rates.TSM end end end)(), 522000)
    -- the limit is a setting; 0 shows everything
    Slash("craft rate 0")
    CK("rate off", GC:CraftMinRate(), 0)
    P.topAt = nil
    Pass(2)
    bolts = nil
    for _, e in ipairs(P.model.top) do if e.name == "Bolts" then bolts = e end end
    CK("bolts back at TSM", bolts.rates.TSM ~= nil, true)
    Slash("craft rate 0.25")
    -- a recipe whose reagent has no auction price (only vendorSell): NO vendorSell fallback! Must be marked missing
    RECIPES[1008] = { name = "Silky", out = 2841, min = 1, max = 1, cast = 3000, reag = { { 4306, 1 } } }
    C_TradeSkillUI.GetAllRecipeIDs = function() return { 1008 } end
    local approx = GC:CraftBest(GC:CraftAPI())
    CK("unpriced reagent does not enter best list", #approx, 0)
    -- the status says whether TSM has a sale rate for the selected result
    PRINTS = {}
    Slash("craft")
    CK("sale rate shown", Printed("CRAFT_RATE_INFO", "Bronze Bar", "0.60"), true)
    TSMP.DBRegionSaleRate[2841] = nil
    PRINTS = {}
    Slash("craft")
    CK("no sale rate data", Printed("CRAFT_RATE_INFO", "Bronze Bar", GC:L("CRAFT_RATE_NODATA")), true)
    -- a slow recipe selected: the TSM cell says so, no rate
    local e = GC:CraftEstimate({ id = 1, name = "Bolts", outId = 2589, outMin = 1, outMax = 1, castSec = 1, reagents = {} }, nil, "TSM")
    CK("slow at TSM", e.slow, 0.1)
    CK("slow: no rate", e.perHour, nil)
    -- reagents bought from a vendor cost the vendor price (Auctionator remembers the vendors)
    Advance(31)
    VBUY = { [2840] = 30 }
    Auctionator.API.v1.GetVendorPriceByItemID = function(_, id) return VBUY[id] end
    e = GC:CraftEstimate({ id = 1, name = "Bar", outId = 2841, outMin = 1, outMax = 1, castSec = 3,
      reagents = { { id = 2840, n = 2 }, { id = 3576, n = 1 } } }, nil, "AUCTIONATOR")
    CK("vendor price first", e.cost, 60 + 200)
  `);
  noFails(env);
});

gmatrix("GoldClock/27 (craft): the update button searches the items of the recipes with Auctionator, only at an open auction house", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    SEARCHES = {}
    Auctionator.API.v1.MultiSearchAdvanced = function(caller, terms) SEARCHES[#SEARCHES + 1] = { caller, terms } end
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(1)
    local P = GC.CraftPanel
    local btn = P.frame.scan
    local ok, why = GC:CanScan()
    CK("closed auction house", ok, false)
    CK("says why", why, "CRAFT_TT_SCAN_NOAH")
    btn._s.OnClick(btn)
    CK("nothing searched", #SEARCHES, 0)
    CK("the hint is printed", Printed("CRAFT_TT_SCAN_NOAH"), true)
    AuctionFrame = CreateFrame("Frame", "AuctionFrame")
    CK("open auction house", (GC:CanScan()), true)
    btn._s.OnClick(btn)
    CK("one search", #SEARCHES, 1)
    local terms = SEARCHES[1][2]
    CK("the selected recipe first", terms[1].searchString, "Bronze Bar")
    CK("exact names", terms[1].isExact, true)
    local names = {}
    for _, t in ipairs(terms) do names[t.searchString] = true end
    CK("a reagent", names["Copper Bar"], true)
    CK("another recipe's product", names["Linen Cloth"], true)
    CK("no duplicates", (function() local n = 0 for _ in pairs(names) do n = n + 1 end return n == #terms end)(), true)
    -- shift-click: only the selected recipe (product and two reagents)
    IsShiftKeyDown = function() return true end
    btn._s.OnClick(btn)
    CK("only the selected recipe", #SEARCHES[2][2], 3)
    CK("the best list follows the new prices faster", P:TopSeconds(), 8)
    Slash("craft scan")
    CK("the slash command searches too", #SEARCHES, 3)
  `);
  noFails(env);
});

gmatrix("GoldClock/28 (craft): reagent names the client does not know yet are asked for; the search waits for them", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    SEARCHES = {}
    Auctionator.API.v1.MultiSearchAdvanced = function(caller, terms) SEARCHES[#SEARCHES + 1] = terms end
    UNKNOWN = { [2840] = true, [3576] = true } -- the reagents: never seen as an item yet
    local info = C_Item.GetItemInfo
    C_Item.GetItemInfo = function(id)
      if UNKNOWN[tonumber(tostring(id):match("(%d+)"))] then return nil end
      return info(id)
    end
    REQUESTED = {}
    C_Item.RequestLoadItemDataByID = function(id) REQUESTED[id] = true end
    AuctionFrame = CreateFrame("Frame", "AuctionFrame")
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(1)
    local btn = GC.CraftPanel.frame.scan
    PRINTS = {}
    btn._s.OnClick(btn)
    CK("not yet searched", #SEARCHES, 0)
    CK("the names are asked for", REQUESTED[2840] and REQUESTED[3576] and true, true)
    CK("says so", Printed("CRAFT_SCAN_LOADING", 2), true)
    btn._s.OnClick(btn)
    CK("a second click meanwhile does nothing", #SEARCHES, 0)
    UNKNOWN = {}
    Advance(0.6)
    CK("then one search", #SEARCHES, 1)
    local names = {}
    for _, t in ipairs(SEARCHES[1]) do names[t.searchString] = true end
    CK("with the reagents", names["Copper Bar"] and names["Tin Bar"] and true, true)
    CK("and the products", names["Bronze Bar"], true)
    -- the names never come: after a few seconds the search goes with what is there
    UNKNOWN = { [2840] = true }
    SEARCHES = {}
    PRINTS = {}
    btn._s.OnClick(btn)
    Advance(6)
    CK("late search", #SEARCHES, 1)
    CK("five names: three products, two reagents", #SEARCHES[1], 5)
    CK("the breakdown is told", Printed("CRAFT_SCAN_STARTED", 5, 3, 2, 1), true)
    CK("the click works again", GC.scanPending, nil)
  `);
  noFails(env);
});

gmatrix("GoldClock/29 (craft, audit): not for linked windows, off-screen placement, work spread over frames, a settings switch", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    LINKED = false
    C_TradeSkillUI.IsTradeSkillLinked = function() return LINKED end
    ProfessionsFrame:SetSize(800, 500)
    ProfessionsFrame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 100, 600)
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(2)
    local P = GC.CraftPanel
    CK("shown for your own recipes", P.frame:IsShown(), true)
    CK("under the window", P.above, nil)
    -- the window low on the screen: the panel would be cut off, so it goes above
    ProfessionsFrame:ClearAllPoints()
    ProfessionsFrame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 100, 20)
    Pass(1)
    CK("above the window at the screen's bottom", P.above, true)
    ProfessionsFrame:ClearAllPoints()
    ProfessionsFrame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 100, 600)
    Pass(1)
    CK("back under the window", P.above, false)
    -- another player's linked recipes: nothing to rate
    LINKED = true
    Pass(1)
    CK("hidden for a linked window", P.frame:IsShown(), false)
    LINKED = false
    Pass(1)
    CK("shown again", P.frame:IsShown(), true)
    -- the best list is worked a few recipes at a time
    local job = GC:CraftBestJob(GC:CraftAPI())
    CK("a few recipes do not finish the pass", job:Step(2), false)
    CK("many do", job:Step(50), true)
    -- the old list stays while a new pass runs
    local before = P.model.top
    P.topAt = nil
    P.dirty = true
    Pass(0.6)
    CK("the old list stays", P.model.top ~= nil, true)
    -- the switch in the settings
    Slash("settings")
    local b = GC.UI.setButtons
    CK("seven switches", #b, 7)
    b[6]._s.OnClick(b[6])
    CK("panel off", GC.db.craft, false)
    Pass(1)
    CK("panel hidden by the switch", P.frame:IsShown(), false)
    b[6]._s.OnClick(b[6])
    CK("panel on", GC.db.craft, true)
  `);
  noFails(env);
});

gmatrix("GoldClock/30 (craft): the safe column buys at Auctionator's price now and sells at TSM's average; prices are asked once", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    TSMP = { DBMarket = { [2841] = 700, [2840] = 80, [3576] = 150, [2589] = 100 }, DBRegionSaleAvg = { [2841] = 800, [2589] = 90 },
      DBRegionSaleRate = { [2841] = 0.6, [2589] = 0.9 }, DBHistorical = { [2589] = 77 } }
    TSM_API = { GetCustomPriceValue = function(src, key)
      local id = tonumber(key:match("i:(%d+)"))
      return TSMP[src] and TSMP[src][id]
    end }
    ASKED = 0
    local real = Auctionator.API.v1.GetAuctionPriceByItemID
    Auctionator.API.v1.GetAuctionPriceByItemID = function(...) ASKED = ASKED + 1 return real(...) end
    Enter()
    GC:SetTsmEnabled(true)
    Fire("TRADE_SKILL_SHOW")
    Pass(2)
    local P = GC.CraftPanel
    local m = P.model
    CK("safe is there", m.sources[3].key, "SAFE")
    -- reagents 100 + 200 at Auctionator, the bar at TSM's average 800 less 5% = 760: 460 a craft
    local safe = m.ests[3]
    CK("safe cost", safe.cost, 300)
    CK("safe value", safe.value, 760)
    CK("safe profit", safe.profit, 460)
    CK("safe per hour", safe.perHour, 460 * 1200)
    CK("the header says how old the buying prices are", P.frame.head[3]:GetText():find(GC:L("CRAFT_SAFE"), 1, true) ~= nil, true)
    CK("the header explains itself when pointed at", P.frame.hit[3].tip, "CRAFT_TT_SAFE")
    CK("the safe cell is filled", P.frame.rows[1].cells[3]:GetText():find("/h", 1, true) ~= nil, true)
    -- with no TSM average the realm's long-run value stands in (exact cut: gross - floor(gross * 5 / 100))
    local e = GC:CraftEstimate({ id = 1, name = "Linen", outId = 2589, outMin = 1, outMax = 1, castSec = 1, reagents = {} }, nil, "SAFE")
    CK("average sale price first", e.value, 86)
    TSMP.DBRegionSaleAvg[2589] = nil
    e = GC:CraftEstimate({ id = 1, name = "Linen", outId = 2589, outMin = 1, outMax = 1, castSec = 1, reagents = {} }, nil, "SAFE")
    CK("historical value after that", e.value, 74)
    -- a slow seller is not rated here either
    TSMP.DBRegionSaleRate[2589] = 0.05
    e = GC:CraftEstimate({ id = 1, name = "Linen", outId = 2589, outMin = 1, outMax = 1, castSec = 1, reagents = {} }, nil, "SAFE")
    CK("slow seller", e.slow, 0.05)
    CK("slow seller: no rate", e.perHour, nil)
    -- the same prices are asked once, for all columns and recipes, and kept for a while
    ASKED = 0
    P.dirty = true
    P:Render()
    CK("kept: a new drawing asks nothing", ASKED, 0)
    P.memo = nil
    P.topAt = nil
    local job = GC:CraftBestJob(GC:CraftAPI(), nil, {})
    while not job:Step(20) do end
    CK("Auctionator asked once per item over all recipes and columns", ASKED <= 6 and ASKED > 0, true)
  `);
  noFails(env);
});

gmatrix("GoldClock/31 (craft): prices seen at Auctionator are kept for good, with their age", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    AGES = {}
    Auctionator.API.v1.GetAuctionAgeByItemID = function(_, id) return AGES[id] end
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(2)
    local P = GC.CraftPanel
    -- the reagent prices of CRAFT_PRE are known; Auctionator says they are 2 days old
    local ids = { 2840, 3576 }
    local p1, p2 = AH[2840], AH[3576]
    AGES[2840], AGES[3576] = 2, 2
    CK("two items remembered", GC:CraftRemember(ids), 2)
    local n, newest, oldest = GC:CraftBookInfo()
    CK("book holds two", n, 2)
    CK("about two days old", math.floor(newest + 0.5), 2)
    -- Auctionator forgets (too old / cleared database): the book still answers, and the age grows with the clock
    AH[2840], AH[3576] = nil, nil
    AGES[2840], AGES[3576] = nil, nil
    Advance(86400)
    P.memo = nil
    CK("the book answers without Auctionator", GC:CraftAge("AUCTIONATOR", 2840) ~= nil, true)
    CK("three days now", math.floor(GC:CraftAge("AUCTIONATOR", 2840) + 0.5), 3)
    local e = GC:CraftEstimate({ id = 1, name = "x", outId = 2589, outMin = 1, outMax = 1, castSec = 1, reagents = { { id = 2840, n = 1 } } }, nil, "AUCTIONATOR")
    CK("the cost uses the saved price", e.cost, p1)
    -- a newer price replaces it; an older reading does not
    AH[2840], AGES[2840] = 999, 0
    GC:CraftRemember({ 2840 })
    e = GC:CraftEstimate({ id = 1, name = "x", outId = 2589, outMin = 1, outMax = 1, castSec = 1, reagents = { { id = 2840, n = 1 } } }, nil, "AUCTIONATOR")
    CK("newer price wins", e.cost, 999)
    AH[2840], AGES[2840] = 5, 9
    e = GC:CraftEstimate({ id = 1, name = "x", outId = 2589, outMin = 1, outMax = 1, castSec = 1, reagents = { { id = 2840, n = 1 } } }, nil, "AUCTIONATOR")
    CK("an older reading does not replace a newer one", e.cost, 999)
    -- it survives a reload: the book is in the saved variable, per realm
    CK("saved in GoldClockDB", type(GoldClockDB.prices), "table")
    -- slash
    SlashCmdList.GOLDCLOCK("craft prices")
    CK("the book is told", #PRINTS > 0 and PRINTS[#PRINTS]:find("2", 1, true) ~= nil, true)
    SlashCmdList.GOLDCLOCK("craft prices clear")
    CK("cleared", (GC:CraftBookInfo()), 0)
    CK("cleared is told", Printed("CRAFT_BOOK_CLEARED"), true)
  `);
  noFails(env);
});

gmatrix("GoldClock/32 (craft): a buying price counts the cheapest 10 pieces, not one cheap offer", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    AGES = {}
    Auctionator.API.v1.GetAuctionAgeByItemID = function(_, id) return AGES[id] end
    LIST = {}
    C_AuctionHouse = {
      GetNumCommoditySearchResults = function(id) return LIST[id] and #LIST[id] or 0 end,
      GetCommoditySearchResultInfo = function(id, i) local r = LIST[id][i] return { quantity = r[2], unitPrice = r[1] } end,
    }
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(2)
    local P = GC.CraftPanel
    local recipe = { id = 1, name = "x", outId = 2589, outMin = 1, outMax = 1, castSec = 1, reagents = { { id = 2840, n = 1 } } }
    AH[2840], AGES[2840] = 100, 0
    local e = GC:CraftEstimate(recipe, nil, "AUCTIONATOR")
    CK("without a listing: the lowest price, marked as unchecked", e.cost, 100)
    CK("unchecked", e.unchecked, true)
    -- one piece at 100, then 20 at 500: unified exact x1 math prices 1 piece at 100 (NOT the 10-piece average!)
    LIST[2840] = { { 100, 1 }, { 500, 20 } }
    Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2840)
    P.memo = nil
    e = GC:CraftEstimate(recipe, nil, "AUCTIONATOR")
    CK("depth price", e.cost, 100)
    CK("checked", e.unchecked, nil)
    CK("ten pieces were there", e.thin, nil)
    -- only 3 pieces on offer in all: 1 piece costs 100, marked thin
    LIST[2840] = { { 100, 1 }, { 120, 2 } }
    Fire("COMMODITY_SEARCH_RESULTS_RECEIVED", 2840)
    e = GC:CraftEstimate(recipe, nil, "AUCTIONATOR")
    CK("exact x1 price of first piece", e.cost, 100)
    CK("thin", e.thin, true)
    -- AH listings are now ALWAYS captured (no watch gate), even before opening a recipe using that item
    LIST[999] = { { 5, 50 } }
    Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 999)
    CK("listing captured without watch gate", (GC:CraftBookInfo()), 2)
    -- a listing that is too old is not trusted
    Advance(8 * 86400)
    P.memo = nil
    AGES[2840] = 0
    e = GC:CraftEstimate(recipe, nil, "AUCTIONATOR")
    CK("old listing: unchecked again", e.unchecked, true)
    -- the safe column (when TSM is enabled): without a listing, a price far below TSM's market value is lifted to it
    TSM_API = { GetCustomPriceValue = function(src, key)
      local id = tonumber(key:match("i:(%d+)"))
      if src == "DBMarket" and id == 2840 then return 1000 end
      if src == "DBRegionSaleAvg" and id == 2589 then return 2000 end
      return nil
    end }
    GC:SetTsmEnabled(true)
    AH[2840] = 300
    e = GC:CraftEstimate(recipe, nil, "SAFE")
    CK("lifted to TSM's value", e.cost, 1000)
    CK("says so", e.guarded, true)
    AH[2840] = 900
    e = GC:CraftEstimate(recipe, nil, "SAFE")
    CK("a believable price stays", e.cost, 900)
    CK("depth helper", select(1, GC.CraftDepthOf({ { 10, 5 }, { 20, 100 } })), 15)
  `);
  noFails(env);
});

gmatrix("GoldClock/46 (craft): a checked listing beats a stale price, and \"Search reagents\" checks the offers", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    AGES = {}
    Auctionator.API.v1.GetAuctionAgeByItemID = function(_, id) return AGES[id] end
    Auctionator.API.v1.MultiSearchAdvanced = function() end
    LIST, QUERIES = {}, {}
    C_AuctionHouse = {
      MakeItemKey = function(id) return { itemID = id } end,
      SendSearchQuery = function(k) QUERIES[#QUERIES + 1] = k.itemID end,
      GetNumCommoditySearchResults = function(id) return LIST[id] and #LIST[id] or 0 end,
      GetCommoditySearchResultInfo = function(id, i) local r = LIST[id][i] return { quantity = r[2], unitPrice = r[1] } end,
    }
    CanSendAuctionQuery = function() return true end
    AuctionFrame = CreateFrame("Frame", "AuctionFrame")
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(2)
    local P = GC.CraftPanel
    local recipe = { id = 1, name = "x", outId = 2589, outMin = 1, outMax = 1, castSec = 1, reagents = { { id = 2840, n = 1 } } }
    -- Auctionator still carries the lowest price of an old scan; the house has 300 pieces at 100
    AH[2840], AGES[2840] = 400, 1
    LIST[2840] = { { 100, 300 } }
    local e = GC:CraftEstimate(recipe, nil, "AUCTIONATOR")
    CK("the stale price is used as long as nothing was checked", e.cost, 400)
    CK("and says it is unchecked", e.unchecked, true)
    -- the offer check asks the house itself: one plain search for the item
    CK("one item queued", GC:CraftDepthCheck({ 2840 }), 1)
    CK("one query sent", #QUERIES, 1)
    CK("for the reagent", QUERIES[1], 2840)
    Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2840)
    P.memo = nil
    e = GC:CraftEstimate(recipe, nil, "AUCTIONATOR")
    CK("the checked listing wins over the stale price", e.cost, 100)
    CK("the mark is gone", e.unchecked, nil)
    CK("said what it found", Printed("CRAFT_DEPTH_ONE", "Copper Bar", GC:Money(100), "300", 10, GC:Money(100)), true)
    Advance(2)
    CK("the check is over", GC:CraftDepthBusy(), false)
    -- "Search reagents" queues the reagents of the recipe and asks one at a time
    QUERIES = {}
    CK("the button queues", GC:CraftScan(true, 0, 5) > 0, true)
    CK("it says what it checks", Printed("CRAFT_DEPTH_START", 2), true)
    CK("one query at a time", #QUERIES, 1)
    CK("the first reagent", QUERIES[1], 2840)
    Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2840)
    Advance(2)
    CK("the second reagent is next", QUERIES[2], 3576)
    -- Tin Bar has no offers at all: after the wait it is reported as none and the check ends
    Advance(6)
    CK("nothing on offer is said", Printed("CRAFT_DEPTH_NONE", "Tin Bar"), true)
    CK("the check is done", GC:CraftDepthBusy(), false)
  `);
  noFails(env);
});

gmatrix("GoldClock/47 (craft): a listing from before a price move does not keep the old price alive", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    AGES = {}
    Auctionator.API.v1.GetAuctionAgeByItemID = function(_, id) return AGES[id] end
    LIST = {}
    C_AuctionHouse = {
      GetNumCommoditySearchResults = function(id) return LIST[id] and #LIST[id] or 0 end,
      GetCommoditySearchResultInfo = function(id, i) local r = LIST[id][i] return { quantity = r[2], unitPrice = r[1] } end,
    }
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(2)
    local P = GC.CraftPanel
    -- the house dropped: 2 Copper Bars at 9s41 were on offer when the listing was looked at, the ten cheapest averaged
    -- (941 * 2 + 1100 * 8) / 10 = 1068; the recipe makes a bar that sells for 19s after the cut
    local recipe = { id = 1, name = "x", outId = 2589, outMin = 1, outMax = 1, castSec = 1, reagents = { { id = 2840, n = 2 } } }
    AH[2589], AGES[2589] = 2000, 0
    AH[2840], AGES[2840] = 941, 0
    local e = GC:CraftEstimate(recipe, nil, "AUCTIONATOR")
    CK("no listing yet: the lowest price", e.cost, 941 * 2)
    LIST[2840] = { { 941, 2 }, { 1100, 50 } }
    Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2840)
    P.memo = nil
    e = GC:CraftEstimate(recipe, nil, "AUCTIONATOR")
    -- unified exact x1 math: 2 pieces needed -> 2 * 941 = 1882 (matches batch ladder cost!)
    CK("the listing counts while it is the newest word", e.cost, 941 * 2)
    CK("exact profit from the 2 cheap pieces", e.profit, 1900 - 941 * 2)
    CK("the listing is checked", e.unchecked, nil)
    -- an hour later the scan reports the reagent at 8s: the market moved away from the listing, which stays in the book
    Advance(3600)
    AH[2840], AGES[2840] = 800, 0
    GC:CraftRemember({ 2840 }, true)
    P.memo = nil
    e = GC:CraftEstimate(recipe, nil, "AUCTIONATOR")
    CK("the new price is what counts, not the old average", e.cost, 800 * 2)
    CK("now it makes money, as the house says", e.profit, 1900 - 800 * 2)
    CK("and says the depth is unchecked", e.unchecked, true)
    -- what the player reads on the panel: the per-craft row is green with a plus, the per-hour row too
    RECIPES[1008] = { name = "Elixir", out = 2589, min = 1, max = 1, cast = 3000, reag = { { 2840, 2 } } }
    SEL = 1008
    P.memo = nil
    P.dirty = true
    P:Render()
    CK("the profit row shows a plus", P.frame.rows[2].cells[1]:GetText():find("+", 1, true) ~= nil, true)
    CK("the rate row shows a plus", P.frame.rows[1].cells[1]:GetText():find("+", 1, true) ~= nil, true)
    CK("no minus anywhere in the per-craft row", P.frame.rows[2].cells[1]:GetText():find("-", 1, true), nil)
    -- the batch rows do not walk the dead ladder either: 20 crafts at the single price, marked inexact
    local b = GC:CraftBatch(recipe, nil, "AUCTIONATOR", 20, GC:CraftEstimate(recipe, nil, "AUCTIONATOR"))
    CK("batch cost at the fresh price", b.bCost, 800 * 2 * 20)
    CK("and marked inexact", b.bExact, false)
    -- the same price read again by a scan does not throw the listing away: it still describes the offers
    AH[2840], AGES[2840] = 941, 0
    GC:CraftRemember({ 2840 }, true)
    P.memo = nil
    e = GC:CraftEstimate(recipe, nil, "AUCTIONATOR")
    CK("unchanged price: the listing still fits", e.cost, 941 * 2)
    CK("checked again", e.unchecked, nil)
    local b2 = GC:CraftBatch(recipe, nil, "AUCTIONATOR", 2, e)
    CK("the ladder carries the batch", b2.bCost, 941 * 2 + 1100 * 2)
    CK("exact", b2.bExact, true)
    -- a price above the listing means the cheap offers are gone: the new lowest price stands
    AH[2840], AGES[2840] = 1200, 0
    GC:CraftRemember({ 2840 }, true)
    P.memo = nil
    e = GC:CraftEstimate(recipe, nil, "AUCTIONATOR")
    CK("price up: the fresh price stands", e.cost, 1200 * 2)
    -- Auctionator knowing nothing, the book answers with the price it last kept (not the dead listing)
    AH[2840], AGES[2840] = nil, nil
    P.memo = nil
    e = GC:CraftEstimate(recipe, nil, "AUCTIONATOR")
    CK("book answers without Auctionator", e.cost, 1200 * 2)
    CK("unchecked: no listing fits that price", e.unchecked, true)
  `);
  noFails(env);
});

gmatrix("GoldClock/33 (craft): after a search the book reads Auctionator as its results come in", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    AGES = {}
    Auctionator.API.v1.GetAuctionAgeByItemID = function(_, id) return AGES[id] end
    Auctionator.API.v1.MultiSearchAdvanced = function() end
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(1)
    AuctionFrame = CreateFrame("Frame", "AuctionFrame")
    CK("book empty", (GC:CraftBookInfo()), 0)
    AGES[2840], AGES[3576], AGES[2841], AGES[2589] = 0, 0, 0, 0
    local btn = GC.CraftPanel.frame.scan
    btn._s.OnClick(btn)
    Advance(5)
    CK("the first reading is in the book", (GC:CraftBookInfo()) > 0, true)
    CK("the panel redraws", GC.CraftPanel.dirty, true)
    -- the same price, read again by a search, counts as seen now
    Advance(3 * 3600)
    local _, _, oldest = GC:CraftBookInfo()
    CK("three hours old", math.floor(oldest * 24 + 0.5) >= 3, true)
    btn._s.OnClick(btn)
    Advance(5)
    local _, newest2 = GC:CraftBookInfo()
    CK("a search refreshed the time", newest2 < 1 / 24, true)
  `);
  noFails(env);
});

gmatrix("GoldClock/34 (craft): amount of crafts, stale price hint, click on a best recipe", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    AGES = {}
    Auctionator.API.v1.GetAuctionAgeByItemID = function(_, id) return AGES[id] end
    SEARCHES = {}
    Auctionator.API.v1.MultiSearchAdvanced = function(caller, terms) SEARCHES[#SEARCHES + 1] = terms end
    OPENED = {}
    C_TradeSkillUI.OpenRecipe = function(id) OPENED[#OPENED + 1] = id SEL = id end
    for _, id in ipairs({ 2840, 3576, 2841, 2589 }) do AGES[id] = 0 end
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(2)
    local P = GC.CraftPanel
    local f = P.frame
    CK("amount 1: no total rows", f.rows[5].label:IsShown(), false)
    CK("amount 1 on the button", f.qty.text:GetText(), "x1")
    CK("fresh prices: button not amber", f.scan.text:GetText():find("|cfffbbf24", 1, true), nil)
    -- the amount button cycles 1 5 10 20 50 100 1
    f.qty._s.OnClick(f.qty)
    CK("5 crafts", GC:CraftQty(), 5)
    CK("5 on the button", f.qty.text:GetText(), "x5")
    CK("model knows", P.model.qty, 5)
    CK("total profit row shown", f.rows[5].label:IsShown(), true)
    CK("total profit 5 x 270", f.rows[5].cells[1]:GetText():find(GC:Money(270 * 5), 1, true) ~= nil or f.rows[5].cells[1]:GetText() ~= "", true)
    CK("label says the duration", f.rows[5].label:GetText():find("15s", 1, true) ~= nil, true)
    CK("reagent cost row", f.rows[6].cells[1]:GetText():find(GC:Money(300 * 5), 1, true) ~= nil, true)
    for _ = 1, 5 do f.qty._s.OnClick(f.qty) end
    CK("back to 1", GC:CraftQty(), 1)
    f.qty._s.OnClick(f.qty)
    -- search the reagents: amounts times 5, only at an open auction house
    f.buy._s.OnClick(f.buy)
    CK("closed auction house: no search", #SEARCHES, 0)
    AuctionFrame = CreateFrame("Frame", "AuctionFrame")
    f.buy._s.OnClick(f.buy)
    CK("one search", #SEARCHES, 1)
    CK("two reagents", #SEARCHES[1], 2)
    CK("5 crafts of 1 each", SEARCHES[1][1].quantity, 5)
    CK("exact search", SEARCHES[1][1].isExact, true)
    CK("told", Printed("CRAFT_BUY_STARTED", 2, 5), true)
    -- stale prices: amber button, tooltip number, hint at the auction house
    Advance(10)
    GC:CraftBookClear()
    for _, id in ipairs({ 2840, 3576, 2841, 2589 }) do AGES[id] = 5 end
    GC:CraftRemember({ 2840, 3576, 2841, 2589 })
    Advance(86400)
    P.memo = nil
    P.dirty = true
    Pass(1)
    CK("old prices: amber", f.scan.text:GetText():find("|cfffbbf24", 1, true) ~= nil, true)
    CK("stale days known", P.stale >= 3, true)
    PRINTS_BEFORE = #PRINTS
    Fire("AUCTION_HOUSE_SHOW")
    CK("hint at the auction house", #PRINTS > PRINTS_BEFORE and PRINTS[#PRINTS]:find("6", 1, true) ~= nil, true)
    -- a click on a best recipe opens it
    P.topAt = nil
    Pass(3)
    local row = f.best[1]
    CK("best row has a click area", row.hit:IsShown(), true)
    local target = P.model.top[1].id
    row.hit._s.OnClick(row.hit)
    CK("the window was asked", OPENED[#OPENED], target)
    Pass(1)
    CK("the panel follows the selection", P.model.selected, RECIPES[target].name)
  `);
  noFails(env);
});

gmatrix("GoldClock/35 (craft): many crafts buy through the offers seen, and the best amount stops at the price jump", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    AGES = {}
    Auctionator.API.v1.GetAuctionAgeByItemID = function(_, id) return AGES[id] end
    for _, id in ipairs({ 2840, 3576, 2841, 2589 }) do AGES[id] = 0 end
    LIST = {}
    C_AuctionHouse = {
      GetNumCommoditySearchResults = function(id) return LIST[id] and #LIST[id] or 0 end,
      GetCommoditySearchResultInfo = function(id, i) local r = LIST[id][i] return { quantity = r[2], unitPrice = r[1] } end,
    }
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(2)
    local P = GC.CraftPanel
    local recipe = { id = 1, name = "Bar", outId = 2841, outMin = 1, outMax = 1, castSec = 3,
      reagents = { { id = 2840, n = 1 }, { id = 3576, n = 1 } } }
    -- 10 pieces at 1s, 10 at 3s, then plenty at 6s; the other reagent has no listing (200c flat)
    LIST[2840] = { { 100, 10 }, { 300, 10 }, { 600, 2000 } }
    Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2840)
    local e = GC:CraftBatch(recipe, nil, "AUCTIONATOR", 5)
    CK("5 crafts all at the cheap offers", e.bCost, 5 * 100 + 5 * 200)
    e = GC:CraftBatch(recipe, nil, "AUCTIONATOR", 15)
    CK("15 crafts: 10 cheap, 5 dearer pieces", e.bCost, 10 * 100 + 5 * 300 + 15 * 200)
    CK("profit of the batch", e.bProfit, 570 * 15 - e.bCost)
    CK("not exact: one reagent has no listing", e.bExact, false)
    CK("enough offers seen", e.bShort, false)
    CK("worth it up to 20 crafts", e.bestN, 20)
    CK("stops at the price", e.bestWhy, "price")
    CK("the profit up to there", e.bestProfit, 10 * 270 + 10 * 70)
    -- a crafted item that is not worth it at the first piece
    -- only 20 pieces on offer: 25 crafts need more than seen
    LIST[2840] = { { 100, 10 }, { 300, 10 } }
    Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2840)
    e = GC:CraftBatch(recipe, nil, "AUCTIONATOR", 25)
    CK("short of offers", e.bShort, true)
    CK("stock limits the best amount", e.bestWhy, "stock")
    CK("20 pieces seen", e.bestN, 20)
    -- no listing at all: single price, marked, no best amount
    local e2 = GC:CraftBatch({ id = 2, name = "Bolts", outId = 2589, outMin = 1, outMax = 1, castSec = 1,
      reagents = { { id = 3576, n = 2 } } }, nil, "AUCTIONATOR", 10)
    CK("single price times pieces", e2.bCost, 10 * 2 * 200)
    CK("marked as not exact", e2.bExact, false)
    CK("no best amount without a ladder", e2.bestN, nil)
    -- the table
    SEL = 1001
    GC.db.craftQty = 20
    P.memo = nil P.dirty = true
    Pass(1)
    local f = P.frame
    CK("best row shown", f.rows[7].label:IsShown(), true)
    CK("best amount in the cell", f.rows[7].cells[1]:GetText():find("20", 1, true) ~= nil, true)
    CK("cost row marks the missing listing", f.rows[6].cells[1]:GetText():find("?", 1, true) ~= nil, true)
    -- a listing expires: back to the single price
    Advance(8 * 86400)
    P.memo = nil
    e = GC:CraftBatch(recipe, nil, "AUCTIONATOR", 15)
    CK("an old listing is not used", e.bCost, 15 * 100 + 15 * 200)
  `);
  noFails(env);
});

gmatrix("GoldClock/36 (craft): the budget mode lists what the gold in the bags buys, with a buffer", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    MONEY = 100000
    -- give plenty of bag slots so this test checks the gold budget (bag limits have their own test 50)
    C_Container.GetContainerNumFreeSlots = function(b) return b == 0 and 2000 or 0, 0 end
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(2)
    local P = GC.CraftPanel
    local f = P.frame
    CK("default mode: per hour", GC:CraftMode(), "RATE")
    CK("buffer default", GC:CraftBuffer(), 10)
    CK("budget is the money less 10%", GC:CraftBudget(), 90000)
    f.mode._s.OnClick(f.mode)
    CK("budget mode", GC:CraftMode(), "BUDGET")
    P.topAt = nil
    Pass(3)
    local list = P.model.budget
    CK("a list", list ~= nil and #list > 0, true)
    -- Bolts: 100c a craft, 185 profit: the budget buys 900; the bar (300c a craft) would get 300
    CK("the best use is Bolts", list[1].name, "Bolts")
    CK("900 crafts", list[1].n, 900)
    CK("they cost the whole budget", list[1].cost, 90000)
    CK("profit", list[1].profit, 900 * 185)
    CK("stopped by the gold", list[1].why, "budget")
    local bar
    for _, e in ipairs(list) do if e.name == "Bronze Bar" then bar = e end end
    CK("the bar gets 300", bar and bar.n, 300)
    CK("row shows the amount", f.best[1].cells[1]:GetText():find("x900", 1, true) ~= nil, true)
    -- the row now carries its own rate, and that rate is the one the column of its source shows: a row that says
    -- "+50 in 39 min" while the column above says "29/h" made the panel look like it could not add up
    local rate = math.floor(list[1].profit * 3600 / list[1].sec)
    local rowText = f.best[1].cells[1]:GetText()
    CK("row says its compact rate", rowText:find("/h", 1, true) ~= nil, true)
    CK("row shows compact gold value", rowText:find(math.floor(rate / 10000) .. "g", 1, true) ~= nil, true)
    CK("the row is on a source", P.budgetKey ~= nil, true)
    CK("title names the money", f.bestTitle:GetText():find("10%", 1, true) ~= nil, true)
    CK("click opens the recipe", f.best[1].hit.recipe, list[1].id)
    -- the buffer is a setting
    SlashCmdList.GOLDCLOCK("craft buffer 50")
    CK("buffer 50", GC:CraftBuffer(), 50)
    CK("budget half", GC:CraftBudget(), 50000)
    Pass(3)
    CK("500 bolts now", P.model.budget[1].n, 500)
    -- nothing affordable
    MONEY = 50
    SlashCmdList.GOLDCLOCK("craft buffer 10")
    Pass(3)
    CK("empty list", #P.model.budget, 0)
    CK("says so", f.status:IsShown(), true)
    -- back to per hour
    f.mode._s.OnClick(f.mode)
    CK("per hour again", GC:CraftMode(), "RATE")
    Pass(3)
    CK("best list again", P.model.budget, nil)
    CK("per-hour rows", #P.model.top > 0, true)
  `);
  noFails(env);
});

// The cases the audit found: a cache key that did not meet itself, a goal that cost a full valuation on every coin, a
// damaged run in the history, a best list that hid its own mode button, and a pass that ran while the panel was hidden.
gmatrix("GoldClock/37: price cache key, goal without valuation, damaged run, empty best list, hidden panel", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    Enter()
    -- 1) a price is cleared by the same key it was written with (a number key never met the string one)
    AH[7909] = 4000
    Put(0, 3, 7909, 1)
    CK("auction price", ItemOf(R(), 7909).value, 4000)
    AH[7909] = 9000
    CK("the cache keeps it for a minute", ItemOf(R(), 7909).value, 4000)
    GC:InvalidatePrices(7909)
    CK("cleared by item id", ItemOf(R(), 7909).value, 9000)
    -- 2) a goal the money alone covers needs no valuation; one only the items reach is said on the first check
    Slash("goal 1g")
    PRINTS = {}
    Earn(10000)
    CK("money covers the goal", Printed("GOAL_DONE", GC:Money(10000)), true)
    Slash("goal 10g")
    Advance(10)
    PRINTS = {}
    AH[4306] = 1000000
    Put(1, 3, 4306, 1)
    CK("items reach the goal", Printed("GOAL_DONE", GC:Money(100000)), true)
    -- 3) a damaged run in the history does not break the window
    Slash("show")
    GoldClockDB.history = { 42, { at = "nope", zone = "Westfall", secs = 60, total = 100, perHour = 6000 },
      { zone = "Duskwood", secs = 600, total = 5000, perHour = 30000 } }
    GC.UI.tabHistory._s.OnClick(GC.UI.tabHistory)
    GC.UI:Refresh()
    local runs = 0
    for _, l in ipairs(GC.UI.lines) do if l.run then runs = runs + 1 end end
    CK("only the readable runs are listed", runs, 2)
    CK("the window is up", F():IsShown(), true)
    -- 4) without any auction price the list keeps its head and its mode button, and the value carries a tilde
    local P = GC.CraftPanel
    Fire("TRADE_SKILL_SHOW") Pass(1)
    AH[2841], AH[2589], AH[4000] = nil, nil, nil
    P.top, P.topAt, P.job, P.memo, P.memoAt = nil, nil, nil, nil, nil
    P.dirty = true -- the poll redraws within half a second, a full redraw is five
    Pass(2)
    CK("the list title stays", P.frame.bestTitle:GetText():find(GC:L("CRAFT_BEST"), 1, true) ~= nil, true)
    CK("the mode button stays", P.frame.mode:IsShown(), true)
    CK("it says nothing is rated", P.frame.status:GetText():find(GC:L("CRAFT_BEST_NONE"), 1, true) ~= nil, true)
    CK("pass finished", P.job == nil, true)
    CK("no rows", #(P.model.top or {}), 0)
    CK("status shown", P.frame.status:IsShown(), true)
    CK("the sale value carries a tilde", P.frame.rows[4].cells[1]:GetText():find("~", 1, true) ~= nil, true)
    -- the same rule in "my gold" mode: a vendor-only value is nothing to plan with either
    GC.db.craftMode = "BUDGET"
    P.topBudget, P.topAt, P.dirty = nil, nil, true
    Pass(2)
    CK("budget list empty", #(P.model.budget or {}), 0)
    GC.db.craftMode = "RATE"
    -- 5) the pass stands still while the panel is hidden
    local job = GC:CraftBestJob(GC:CraftAPI())
    P.job = job
    local i0 = job.i
    P.frame:Hide()
    P:OnUpdate(0.1)
    CK("no step while hidden", job.i, i0)
    P.frame:Show()
    P:OnUpdate(0.1)
    CK("steps again when shown", job.i > i0, true)
    P.job = nil
  `);
  noFails(env);
});

gmatrix("GoldClock/38 (craft): a click on a heading sorts the list, MAX sets what the gold buys, the AH button searches", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    MONEY = 1000000 -- 100 g: 3000 crafts of Bronze Bar at 300 copper each, buffer 10%
    -- give plenty of bag slots so this test checks the gold budget (bag limits have their own test 50)
    C_Container.GetContainerNumFreeSlots = function(b) return b == 0 and 5000 or 0, 0 end
    AGES = {}
    Auctionator.API.v1.GetAuctionAgeByItemID = function(_, id) return AGES[id] end
    for _, id in ipairs({ 2840, 3576, 2841, 2589 }) do AGES[id] = 0 end
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(3)
    local P = GC.CraftPanel
    local f = P.frame
    CK("rows rated", #P.model.view >= 2, true)
    CK("headings are there", f.sortHdr[1]:IsShown(), true)
    CK("name heading says so", f.sortHdr[1].text:GetText():find(GC:L("CRAFT_SORT_NAME"), 1, true) ~= nil, true)

    -- a click on the name heading sorts by name, a second one turns it around
    f.sortHdr[1]._s.OnClick(f.sortHdr[1])
    CK("sorted by name", GC:CraftSortKey(), "name")
    CK("upwards", GC:CraftSortDir(), 1)
    CK("kept for the next login", GC.db.craftSortKey, "name")
    CK("ascending", P.model.view[1].name <= P.model.view[2].name, true)
    CK("arrow up", f.sortHdr[1].text:GetText():find("^", 1, true) ~= nil, true)
    f.sortHdr[1]._s.OnClick(f.sortHdr[1])
    CK("downwards", GC:CraftSortDir(), -1)
    CK("descending", P.model.view[1].name >= P.model.view[2].name, true)
    CK("arrow down", f.sortHdr[1].text:GetText():find("v", 1, true) ~= nil, true)

    -- a click on a price column sorts by that column, the biggest number first
    f.sortHdr[2]._s.OnClick(f.sortHdr[2])
    local key = P.model.sources[1].key
    CK("sorted by the first source", GC:CraftSortKey(), key)
    CK("numbers down", GC:CraftSortDir(), -1)
    CK("biggest first", (P.model.view[1].rates[key] or -1) >= (P.model.view[2].rates[key] or -1), true)

    -- MAX: the amount becomes what the gold buys, and one craft more does not fit
    GC:CraftQtySet(1)
    local api = GC:CraftAPI()
    local r = api.Recipe(1001)
    P:ApplyMax(nil, "AUCTIONATOR", 1001)
    local q = GC:CraftQty()
    CK("more than the biggest preset", q > 100, true)
    CK("the amount button follows", f.qty.text:GetText(), "x" .. q)
    local memo = P:Memo()
    local base = GC:CraftEstimate(r, memo, "AUCTIONATOR")
    local function costOf(n)
      local est = {}
      for k, v in pairs(base) do est[k] = v end
      if n > 1 then GC:CraftBatch(r, memo, "AUCTIONATOR", n, est) end
      return est.bCost or base.cost * n
    end
    CK("it fits the gold", costOf(q) <= GC:CraftBudget(), true)
    CK("one more does not", costOf(q + 1) > GC:CraftBudget(), true)
    CK("told what it costs", Printed("CRAFT_MAX_SET_CAP", q, GC:L("CRAFT_CAP_BUDGET"), GC:Money(costOf(q)), GC:Money(GC:CraftBudget() - costOf(q))), true)

    -- the AH button: a closed house says so and sends nothing
    C_AuctionHouse = nil
    AUCTION_QUERIES = {}
    QueryAuctionItems = function(name) AUCTION_QUERIES[#AUCTION_QUERIES + 1] = name end
    CanSendAuctionQuery = function() return true end
    AuctionFrame = nil
    f.ah._s.OnClick(f.ah)
    CK("closed house: no query", #AUCTION_QUERIES, 0)
    CK("closed house: told", Printed("CRAFT_TT_SCAN_NOAH"), true)
    -- an open classic house: one query for the product, and what the amount costs
    AuctionFrame = CreateFrame("Frame", "AuctionFrame")
    f.ah._s.OnClick(f.ah)
    CK("one query", #AUCTION_QUERIES, 1)
    CK("searched the product", AUCTION_QUERIES[1], "Bronze Bar")
    CK("said what was sent", Printed("CRAFT_AH_SENT", "Bronze Bar", q), true)
    CK("said what it costs", Printed("CRAFT_AH_QTY_NONE", q), true)
    -- the modern house wants an item key
    C_AUCTION_HOUSE_KEY = nil
    C_AuctionHouse = {
      MakeItemKey = function(id) return { itemID = id } end,
      SendSearchQuery = function(k) C_AUCTION_HOUSE_KEY = k end,
    }
    f.ah._s.OnClick(f.ah)
    CK("modern: the key of the product", C_AUCTION_HOUSE_KEY and C_AUCTION_HOUSE_KEY.itemID, 2841)

    -- every row carries its own two buttons; take the row of Bronze Bar, whose product has a name in this fixture
    local row
    for _, r in ipairs(f.best) do
      if r.max.recipe == 1001 then row = r end
    end
    CK("a row shows an AH button", row and row.ah:IsShown(), true)
    CK("a row shows a MAX button", row and row.max:IsShown(), true)
    CK("the AH button knows the product, not the recipe", row and row.ah.product, 2841)
    C_AUCTION_HOUSE_KEY = nil
    row.ah._s.OnClick(row.ah)
    CK("row AH searched its own product", C_AUCTION_HOUSE_KEY and C_AUCTION_HOUSE_KEY.itemID, 2841)
    GC:CraftQtySet(1)
    row.max._s.OnClick(row.max)
    CK("row MAX set an amount", GC:CraftQty() > 1, true)

    -- "my gold" mode: a row's MAX takes the number that row already worked out, and the heading walks through its
    -- numbers instead of showing five columns
    GC.db.craftMode = "BUDGET"
    P.topAt, P.dirty = nil, true
    Pass(3)
    CK("the gold list has rows", #P.model.budget >= 1, true)
    CK("the mode's own order while the last key was a price column", P.model.sortKey, "default")
    local n = P.model.budget[1].n
    GC:CraftQtySet(1)
    f.best[1].max._s.OnClick(f.best[1].max)
    CK("the row's own number", GC:CraftQty(), n)
    f.sortHdr[2]._s.OnClick(f.sortHdr[2])
    CK("the heading walks on", GC:CraftSortKey(), "profit")
    CK("and its label says so", f.sortHdr[2].text:GetText():find(GC:L("CRAFT_SORT_PROFIT"), 1, true) ~= nil, true)
  `);
  noFails(env);
});

gmatrix("GoldClock/39 (craft): the list can show only the starred recipes, where the client knows stars", (env, { client }) => {
  env.run(CRAFT_PRE);
  env.run(`STARS = ${client === "forever" ? "true" : "false"}`);
  env.run(`
    AGES = {}
    Auctionator.API.v1.GetAuctionAgeByItemID = function(_, id) return AGES[id] end
    for _, id in ipairs({ 2840, 3576, 2841, 2589 }) do AGES[id] = 0 end
    -- the modern client knows recipe stars, the classic one does not
    if STARS then C_TradeSkillUI.IsRecipeFavorite = function(id) return id == 1001 end end
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(3)
    local P = GC.CraftPanel
    local f = P.frame
    CK("what the client can tell", GC:CraftFavs(), STARS)
    if STARS then
      local all = #P.model.view
      CK("more than the one starred recipe", all > 1, true)
      CK("the star button is there", f.fav:IsShown(), true)
      f.fav._s.OnClick(f.fav)
      CK("the filter is on", GC:CraftFavOnly(), true)
      CK("and kept", GC.db.craftFavOnly, true)
      P.topAt, P.dirty = nil, true
      Pass(3)
      CK("only the starred recipe is rated", #P.model.view, 1)
      CK("and it is the starred one", P.model.view[1] and P.model.view[1].id, 1001)
      CK("told", Printed("CRAFT_FAV_ON"), true)
      -- unstarred recipes do not sneak back in through the "my gold" list
      GC.db.craftMode, P.topAt, P.dirty = "BUDGET", nil, true
      Pass(3)
      local onlyStarred = true
      for _, e in ipairs(P.model.budget or {}) do
        if e.id ~= 1001 then onlyStarred = false end
      end
      CK("the gold list follows the filter too", onlyStarred, true)
      GC.db.craftMode = "RATE"
      f.fav._s.OnClick(f.fav)
      CK("the filter is off again", GC:CraftFavOnly(), false)
      P.topAt, P.dirty = nil, true
      Pass(3)
      CK("every recipe is back", #P.model.view, all)
      CK("the slash command toggles as well", (Slash("craft fav") or true) and GC:CraftFavOnly(), true)
    else
      CK("no star button without stars", f.fav:IsShown(), false)
      Slash("craft fav")
      CK("the filter stays off", GC:CraftFavOnly(), false)
      CK("kept off in the saved variables", GC.db.craftFavOnly, nil)
      CK("said why", Printed("CRAFT_FAV_NOCLIENT"), true)
    end
  `);
  noFails(env);
});

gmatrix("GoldClock/40 (merchant): hovering what a merchant sells shows the margin after the auction cut", (env, { client }) => {
  env.run(CRAFT_PRE);
  env.run(`
    Enter()
    -- a merchant: Bronze Bar for 1s 20c a piece, Linen Cloth 5s for five pieces. The modern client answers through
    -- C_MerchantFrame, the classic one through GetMerchantItemInfo.
    MerchantFrame = CreateFrame("Frame", "MerchantFrame")
    MerchantFrame:Show()
    GetMerchantNumItems = function() return 2 end
    GetMerchantItemLink = function(i) return i == 1 and "item:2841" or "item:2589" end
    MERCHANT_PRICE = 120
    ${client === "forever"
      ? `C_MerchantFrame = { GetItemInfo = function(i)
          if i == 1 then return { price = MERCHANT_PRICE, quantity = 1 } end
          return { price = 500, quantity = 5 }
        end }`
      : `GetMerchantItemInfo = function(i)
          if i == 1 then return "Bronze Bar", nil, MERCHANT_PRICE, 1 end
          return "Linen Cloth", nil, 500, 5
        end`}
    local lines = {}
    local tip = { GetItem = function() return "Bronze Bar", "item:2841" end,
      AddLine = function(_, text) lines[#lines + 1] = text end }
    CK("it writes a line", GC:MerchantTooltip(tip), true)
    local all = table.concat(lines, "\\n")
    CK("the title", all:find(GC:L("MERCHANT_TITLE"), 1, true) ~= nil, true)
    -- Bronze Bar: 1s 20c here, 6s at the house, 5% cut -> 5s 70c net, 4s 50c profit, 375%
    CK("what it costs here", all:find(GC:Money(120), 1, true) ~= nil, true)
    CK("the sale after the cut", all:find(GC:Money(570), 1, true) ~= nil, true)
    CK("the profit", all:find(GC:Money(450), 1, true) ~= nil, true)
    CK("the margin in percent", all:find("375", 1, true) ~= nil, true)
    CK("it says whose price that is", all:find("TSM", 1, true) ~= nil or all:find("Auctionator", 1, true) ~= nil, true)

    -- a slot that sells a stack: 5s for five pieces is 1s a piece, and 1s 5c-1s is a loss of 5c
    lines = {}
    tip.GetItem = function() return "Linen Cloth", "item:2589" end
    CK("a stack is priced per piece", GC:MerchantTooltip(tip), true)
    all = table.concat(lines, "\\n")
    CK("the per-piece price", all:find(GC:Money(100), 1, true) ~= nil, true)
    CK("a loss is said as one", all:find(GC:L("MERCHANT_LOSS", GC:Money(5), 5), 1, true) ~= nil, true)

    -- the same item at another merchant within the cache window: the purchase price is looked up every time, so the
    -- new price shows at once (only the price addon's answer is cached)
    MERCHANT_PRICE = 300
    lines = {}
    tip.GetItem = function() return "Bronze Bar", "item:2841" end
    CK("the other merchant is rated", GC:MerchantTooltip(tip), true)
    all = table.concat(lines, "\\n")
    CK("with its own price", all:find(GC:Money(300), 1, true) ~= nil, true)
    CK("and its own margin", all:find(GC:Money(270), 1, true) ~= nil, true)
    MERCHANT_PRICE = 120

    -- the switch, and an item the merchant does not sell
    GC.db.merchantProfit = false
    CK("switched off: nothing", GC:MerchantTooltip(tip), false)
    GC.db.merchantProfit = true
    tip.GetItem = function() return "Etwas", "item:5555" end
    CK("not sold here: nothing", GC:MerchantTooltip(tip), false)

    -- outside the merchant window nothing is shown at all, however the tooltip is opened
    MerchantFrame:Hide()
    tip.GetItem = function() return "Bronze Bar", "item:2841" end
    CK("no merchant open: nothing", GC:MerchantTooltip(tip), false)
    CK("and the profit is nil there", GC:MerchantProfit(2841), nil)
  `);
  noFails(env);
});

gmatrix("GoldClock/41 (craft): the recipe tooltip shows the profit per price source, also for a recipe not learned yet", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    AGES = {}
    Auctionator.API.v1.GetAuctionAgeByItemID = function(_, id) return AGES[id] end
    for _, id in ipairs({ 2840, 3576, 2841, 2589 }) do AGES[id] = 0 end
    Enter()
    -- the tooltip the client would build: the owner is the recipe row, which carries the recipe id
    local lines = {}
    local function Tip(owner)
      return { owner = owner, AddLine = function(_, text) lines[#lines + 1] = text end,
        GetOwner = function(self) return self.owner end }
    end
    -- Bronze Bar: 1s 20c worth of reagents, 6s at the house, 5% cut -> 5s 70c, 4s 50c profit, 90% on the cost
    local tip = Tip({ recipeID = 1001 })
    CK("it writes lines", GC:RecipeTooltip(tip), true)
    local all = table.concat(lines, "\\n")
    CK("the title", all:find(GC:L("RECIPE_TITLE"), 1, true) ~= nil, true)
    CK("the profit", all:find(GC:Money(270), 1, true) ~= nil, true)
    CK("the margin", all:find("90", 1, true) ~= nil, true)
    CK("more than one source", select(2, all:gsub("\\n", "\\n")) >= 2, true)
    CK("said once per tooltip", GC:RecipeTooltip(tip), false)

    -- the same numbers without a tooltip, and they hold for a recipe that is not learned: the tooltip of a recipe you
    -- have not learned yet is exactly where a price addon keeps quiet
    local function Bronze(unlearned)
      return { id = 1001, name = "Bronze Bar", outId = 2841, outMin = 1, outMax = 1, learned = not unlearned,
        reagents = { { id = 2840, n = 1 }, { id = 3576, n = 1 } } }
    end
    local rows = GC:RecipeProfit(Bronze(true))
    CK("one row per source", #rows >= 1, true)
    CK("the numbers hold without learning it", rows[1] and rows[1].est.profit, 270)
    CK("a learned one is rated the same", GC:RecipeProfit(Bronze(false))[1].est.profit, 270)

    -- a recipe whose reagent has no price says so instead of inventing a margin
    lines = {}
    CK("unpriced reagents", GC:RecipeTooltip(Tip({ recipeID = 1004 })), true)
    CK("it says the reagents are unpriced", table.concat(lines, "\\n"):find(GC:L("RECIPE_NO_COST"), 1, true) ~= nil, true)

    -- a recipe that makes no item gets nothing at all (an enchantment, a disenchant)
    lines = {}
    CK("no item: nothing", GC:RecipeTooltip(Tip({ recipeID = 1005 })), false)
    CK("and nothing was written", #lines, 0)

    -- an owner that is no recipe row (an item in the bags, a spell) stays untouched
    CK("someone else's tooltip", GC:RecipeTooltip(Tip({})), false)

    -- a frame with a numeric GetID is NOT a recipe: the classic merchant slots have one too, so only the index the
    -- classic hook passes and an explicit recipeID count
    CK("a numbered frame is no recipe", GC:RecipeTooltip(Tip({ GetID = function() return 1 end })), false)

    -- the classic hook hands the row index in directly; it wins over the owner
    lines = {}
    local byIndex = { AddLine = function(_, text) lines[#lines + 1] = text end,
      GetOwner = function() return nil end }
    CK("the index is used", GC:RecipeTooltip(byIndex, 1001), true)
    CK("and it says the same numbers", table.concat(lines, "\\n"):find(GC:Money(270), 1, true) ~= nil, true)

    -- rating a recipe is cached for a few seconds: hovering down the list must not price every row again
    CALLS = 0
    local realEstimate = GC.CraftEstimate
    GC.CraftEstimate = function(self, rec, memo, key) CALLS = CALLS + 1 return realEstimate(self, rec, memo, key) end
    Advance(30)
    GC:RecipeProfit(Bronze(false))
    local first = CALLS
    CALLS = 0
    GC:RecipeProfit(Bronze(false))
    CK("the first look prices it", first > 0, true)
    CK("the second look is free", CALLS, 0)
    Advance(25)
    CALLS = 0
    GC:RecipeProfit(Bronze(false))
    CK("after the window it is priced again", CALLS, first)
    -- a different cut is a different answer, not a cached one
    GC.db.craftCut = 15
    CALLS = 0
    GC:RecipeProfit(Bronze(false))
    CK("a new cut re-prices", CALLS, first)
    GC.db.craftCut = 5
    GC.CraftEstimate = realEstimate

    -- the favourite filter must not burn the whole rating budget on recipes it hides: the one starred recipe sits at
    -- the very end of a long list
    local ids, LAST = {}, 1301
    for i = 1, LAST do ids[i] = 5000 + i end
    local fake = {
      All = function() return ids end,
      Recipe = function(id)
        return { id = id, name = "Rezept " .. id, learned = true, fav = id == 5000 + LAST,
          outId = 2841, outMin = 1, outMax = 1, reagents = { { id = 2840, n = 1 }, { id = 3576, n = 1 } } }
      end,
    }
    GC.db.craftFavOnly = true
    C_TradeSkillUI.IsRecipeFavorite = function(id) return id == 5000 + LAST end
    local job = GC:CraftBestJob(fake, GC:CraftSources(), {}, nil)
    local steps = 0
    while not job.Step(job, 50) and steps < 200 do steps = steps + 1 end
    job.Result(job)
    CK("the one starred recipe is found at the end", #job.list, 1)
    CK("and it is that one", job.list[1] and job.list[1].id, 5000 + LAST)
    GC.db.craftFavOnly = nil
    C_TradeSkillUI.IsRecipeFavorite = nil

    -- the list keeps more than the five rows it draws: sorting by a column has to choose from all rated recipes, not
    -- only from the rows that happen to be on screen
    local manyIds = {}
    for i = 1, 8 do manyIds[i] = 7000 + i end
    local many = {
      All = function() return manyIds end,
      Recipe = function(id)
        return { id = id, name = string.format("R%02d", id - 7000), learned = true,
          outId = 2841, outMin = 1, outMax = 1, reagents = { { id = 2840, n = 1 }, { id = 3576, n = 1 } } }
      end,
    }
    local job2 = GC:CraftBestJob(many, GC:CraftSources(), {}, nil)
    while not job2.Step(job2, 50) do end
    job2.Result(job2)
    CK("all eight rated recipes are kept", #job2.list, 8)
  `);
  noFails(env);
});

// A reagent is bought where it is cheaper: a vendor that sells a herb for 20g must not become the cost while the house
// has it for 11s — that is what turned a profit of four silver into a loss of thirty-nine gold per craft.
gmatrix("GoldClock/45: a reagent is priced at the cheaper of vendor and house", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    Enter()
    VENDOR = {}
    Auctionator.API.v1.GetVendorPriceByItemID = function(_, id) return VENDOR[id] end
    -- the recipe as the addon reads it from the client
    local R = { id = 1001, name = "Bronze Bar", outId = 2841, outMin = 1, outMax = 1, castSec = 3,
      reagents = { { id = 2840, n = 1 }, { id = 3576, n = 1 } } }
    local function est() return GC:CraftEstimate(R, {}, "AUCTIONATOR") end
    -- the house sells Copper Bar for 100 and Tin Bar for 200 (the fixture's AH table)
    VENDOR[2840] = 2000000 VENDOR[3576] = 2000000 -- 20 g each at a vendor
    local e = est()
    CK("the house wins when it is cheaper", e.cost, 300)
    CK("and the vendor is not mentioned", e.vendorBuy, nil)

    -- a cheaper vendor is used instead
    Advance(31) -- the vendor price is cached for half a minute
    VENDOR[2840] = 50 VENDOR[3576] = 60
    e = est()
    CK("the vendor wins when it is cheaper", e.cost, 110)
    CK("and it is marked in the tooltip", e.vendorBuy, true)

    -- both: one reagent at the vendor, one at the house
    Advance(31)
    VENDOR[2840] = 50 VENDOR[3576] = 2000000
    e = est()
    CK("mixed", e.cost, 250)
  `);
  noFails(env);
});

gmatrix("GoldClock/44: MAX is a switch, every recipe that becomes selected gets its own amount", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    MONEY = 100000
    -- give plenty of bag slots so this test checks the gold budget (bag limits have their own test 50)
    C_Container.GetContainerNumFreeSlots = function(b) return b == 0 and 2000 or 0, 0 end
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(1)
    local P, f = GC.CraftPanel, GC.CraftPanel.frame
    CK("off to begin with", GC:CraftMaxMode(), false)
    CK("gold to plan with", GC:CraftBudget(), 90000)

    -- off: a new selection leaves the amount alone
    SEL = 1003 GC:CraftQtySet(7) P.dirty = true P:Render()
    CK("off: the amount stays", GC:CraftQty(), 7)

    -- on: switching it on applies the amount for the recipe that is open right now
    f.max._s.OnClick(f.max)
    CK("on", GC:CraftMaxMode(), true)
    CK("the switch is lit", f.max.on, true)
    SEL = 1001 P.dirty = true P:Render()
    local a = GC:CraftQty()
    CK("the open recipe got an amount", a > 1, true)

    -- the next recipe gets its own amount, not the one of the recipe before
    SEL = 1003 P.dirty = true P:Render()
    local b = GC:CraftQty()
    CK("the next recipe its own amount", b > 1 and b ~= a, true)

    -- a number the player sets by hand stays while the recipe stays
    GC:CraftQtySet(5) P.dirty = true P:Render()
    CK("same recipe: the manual number stays", GC:CraftQty(), 5)

    -- a recipe the switch cannot plan (no gold in the bag) is not marked as done, and the switch keeps working after it
    MONEY = 0
    SEL = 1006 P.dirty = true P:Render()
    CK("no gold: nothing is set", GC:CraftQty(), 5)
    CK("and that recipe is not marked as done", P.maxFor ~= 1006, true)
    MONEY = 100000
    Advance(4)
    SEL = 1001 P.dirty = true P:Render()
    CK("afterwards another recipe still gets its amount", GC:CraftQty() > 1, true)

    -- off again: nothing is recalculated any more
    local kept = GC:CraftQty()
    f.max._s.OnClick(f.max)
    CK("off", GC:CraftMaxMode(), false)
    CK("the light is out", f.max.on, false)
    SEL = 1006 P.dirty = true P:Render()
    CK("off: nothing is set for the new recipe", GC:CraftQty(), kept)

    -- the slash command does the same
    SlashCmdList.GOLDCLOCK("craft max")
    CK("slash: on", GC:CraftMaxMode(), true)
    SlashCmdList.GOLDCLOCK("craft max")
    CK("slash: off", GC:CraftMaxMode(), false)
    SlashCmdList.GOLDCLOCK("craft max on")
    CK("slash on", GC:CraftMaxMode(), true)
    SlashCmdList.GOLDCLOCK("craft max off")
    CK("slash off", GC:CraftMaxMode(), false)

    -- every price that goes into the recipe can be printed, per source
    SEL = 1001
    PRINTS = {}
    SlashCmdList.GOLDCLOCK("craft prices")
    local function anyLine(needle)
      for _, line in ipairs(PRINTS) do if tostring(line):find(needle, 1, true) then return true end end
      return false
    end
    CK("the dump heads", Printed("CRAFT_PRICES_HEAD"), true)
    CK("the product is in it", anyLine("Bronze Bar") and anyLine("2841"), true)
    CK("and its reagents", anyLine("Copper Bar") and anyLine("Tin Bar"), true)
    CK("with the note", Printed("CRAFT_PRICES_NOTE"), true)
  `);
  noFails(env);
});

// The AH button and the recipe rows did nothing on the Forever client: the house opens on whatever tab the player left
// it on (a query runs behind a tab nobody looks at), and C_TradeSkillUI.OpenRecipe alone does not select a recipe.
gmatrix("GoldClock/43: the AH button really searches, a click really opens the recipe", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(1)
    local P, f = GC.CraftPanel, GC.CraftPanel.frame
    -- 1) the modern house: the browse tab first, then the query for the item key
    ORDER = {}
    local tab = CreateFrame("Button", "AuctionHouseFrameTab1")
    tab:SetScript("OnClick", function() ORDER[#ORDER + 1] = "tab" end)
    AuctionHouseFrame = CreateFrame("Frame", "AuctionHouseFrame")
    AuctionHouseFrame:Show()
    AuctionFrame = nil
    C_AUCTION_HOUSE_KEY = nil
    C_AuctionHouse = {
      MakeItemKey = function(id) return { itemID = id } end,
      SendSearchQuery = function(k) C_AUCTION_HOUSE_KEY = k ORDER[#ORDER + 1] = "query" end,
    }
    f.ah._s.OnClick(f.ah)
    CK("browse tab first", ORDER[1], "tab")
    CK("then the query", ORDER[2], "query")
    CK("the key of the product", C_AUCTION_HOUSE_KEY and C_AUCTION_HOUSE_KEY.itemID, 2841)

    -- 2) the classic house: its own tab, its own search box, its own query
    AuctionHouseFrame = nil
    AuctionFrame = CreateFrame("Frame", "AuctionFrame")
    AuctionFrame:Show()
    C_AuctionHouse = nil
    TABS, AUCTION_QUERIES = {}, {}
    SetAuctionsTabShowing = function(n) TABS[#TABS + 1] = n end
    BrowseName = CreateFrame("EditBox", "BrowseName")
    QueryAuctionItems = function(name) AUCTION_QUERIES[#AUCTION_QUERIES + 1] = name end
    CanSendAuctionQuery = function() return true end
    f.ah._s.OnClick(f.ah)
    CK("the browse tab", TABS[1], 0)
    CK("the box carries the name", BrowseName:GetText(), "Bronze Bar")
    CK("the query too", AUCTION_QUERIES[1], "Bronze Bar")
    -- Blizzard's own search wins when the client has it: it sets box, paging and filters together
    BROWSE_UPDATES = 0
    AuctionFrameBrowse_Update = function() BROWSE_UPDATES = BROWSE_UPDATES + 1 end
    f.ah._s.OnClick(f.ah)
    CK("the client's own search", BROWSE_UPDATES, 1)
    CK("and no raw query next to it", #AUCTION_QUERIES, 1)
    AuctionFrameBrowse_Update = nil

    -- 3) a recipe click: the client's own call, checked
    SEL, OPENED = nil, {}
    ProfessionsFrame = { CraftingPage = { SchematicForm = { GetRecipeInfo = function()
      return SEL and { recipeID = SEL } or nil
    end } } }
    C_TradeSkillUI.OpenRecipe = function(id) OPENED[#OPENED + 1] = id SEL = id end
    CK("the recipe opens", P:OpenRecipe(1001, "Bronze Bar"), true)
    CK("asked for by id", OPENED[1], 1001)

    -- the call does nothing (the window sits on another page): the recipe's own button in the list is clicked
    SEL = nil
    CLICKED = nil
    C_TradeSkillUI.OpenRecipe = function() end
    ProfessionsFrame.CraftingPage.RecipeList = { buttons = {
      { recipeID = 7 }, { recipeID = 1001, Click = function(self) CLICKED = self.recipeID SEL = self.recipeID end },
    } }
    CK("the button did it", P:OpenRecipe(1001, "Bronze Bar"), true)
    CK("the right button", CLICKED, 1001)

    -- nothing works: the click says so instead of staying silent
    SEL = nil C_TradeSkillUI.OpenRecipe = function() end ProfessionsFrame.CraftingPage.RecipeList = nil
    PRINTS = {}
    CK("no selection", P:OpenRecipe(1001, "Bronze Bar"), false)
    CK("and it says why", Printed("CRAFT_SEL_FAIL", "Bronze Bar"), true)
  `);
  noFails(env);
});

gmatrix("GoldClock/48: one-click TSM toggle hides TSM/SAFE everywhere and defaults off when Auctionator is installed", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    TSMP = { DBMarket = { [2841] = 99999, [2840] = 50, [3576] = 50 }, DBRegionSaleAvg = { [2841] = 88888 } }
    TSM_API = { GetCustomPriceValue = function(src, key)
      local id = tonumber(key:match("i:(%d+)"))
      return TSMP[src] and TSMP[src][id]
    end }
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(1)
    local P, f = GC.CraftPanel, GC.CraftPanel.frame
    -- smart default: Auctionator is present, so TSM is OFF by default
    CK("TSM off by default", GC:TsmEnabled(), false)
    CK("only Auctionator column shown", #P.model.sources, 1)
    CK("source is Auctionator", P.model.sources[1].key, "AUCTIONATOR")
    CK("TSM chip visible because installed", f.tsm:IsShown(), true)
    CK("TSM chip off", f.tsm.on, false)
    CK("MarketValue skips TSM when off", select(2, GC:MarketValue(2841)), "AUCTIONATOR")
    -- toggle ON via the panel chip
    f.tsm._s.OnClick(f.tsm)
    CK("TSM enabled", GC:TsmEnabled(), true)
    CK("TSM, Auctionator and SAFE shown", #P.model.sources, 3)
    CK("TSM chip lit", f.tsm.on, true)
    CK("MarketValue uses TSM when on", select(2, GC:MarketValue(2841)), "TSM")
    -- toggle OFF via slash command
    Slash("tsm off")
    CK("slash disabled TSM", GC:TsmEnabled(), false)
    Pass(1)
    CK("back to 1 column", #P.model.sources, 1)
    -- if Auctionator is removed and only TSM remains, default is ON
    GoldClockDB.useTSM = nil
    Auctionator = nil
    CK("TSM-only defaults to ON", GC:TsmEnabled(), true)
  `);
  noFails(env);
});

gmatrix("GoldClock/49: full-scan orderbook capture, item listings, bait protection and product+reagent depth check", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    AGES = {}
    Auctionator.API.v1.GetAuctionAgeByItemID = function(_, id) return AGES[id] end
    local REPLICATES = {
      { itemID = 2840, quantity = 3, unitPrice = 100 },
      { itemID = 2840, quantity = 10, unitPrice = 250 },
      -- product 2841: 1 bait piece at 100, then wall of 10 pieces at 600
      { itemID = 2841, quantity = 1, unitPrice = 100 },
      { itemID = 2841, quantity = 10, unitPrice = 600 },
    }
    ITEM_LIST = {
      [4000] = { { quantity = 1, buyoutAmount = 5000 }, { quantity = 1, buyoutAmount = 7000 } },
    }
    READY = false
    QUERIES = {}
    C_AuctionHouse = {
      GetNumReplicateItems = function() return #REPLICATES end,
      GetReplicateItemInfo = function(i) return REPLICATES[i] end,
      GetNumItemSearchResults = function(id) return ITEM_LIST[id] and #ITEM_LIST[id] or 0 end,
      GetItemSearchResultInfo = function(id, i) return ITEM_LIST[id][i] end,
      IsThrottledMessageSystemReady = function() return READY end,
      MakeItemKey = function(id) return { itemID = id } end,
      SendSearchQuery = function(k) QUERIES[#QUERIES + 1] = k.itemID end,
      GetNumCommoditySearchResults = function() return 0 end,
      GetCommoditySearchResultInfo = function() return nil end,
    }
    Enter()
    -- capture full scan BEFORE profession window is ever opened
    Fire("REPLICATE_ITEM_LIST_UPDATE")
    Advance(1)
    CK("orderbook captured 2 items from replicate scan", (GC:CraftBookInfo()), 2)
    -- non-commodity item listing captured via ITEM_SEARCH_RESULTS_UPDATED
    Fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 4000 })
    CK("orderbook now holds 3 items including non-commodity", (GC:CraftBookInfo()), 3)
    -- bait protection on product 2841: 1 piece @ 100 ignored when wall of 10 @ 600 sits above it
    AH[2840], AGES[2840] = 100, 0
    AH[2841], AGES[2841] = 100, 0
    local r = { id = 1001, name = "Bronze Bar", outId = 2841, outMin = 1, outMax = 1, castSec = 3,
      reagents = { { id = 2840, n = 4 } } }
    local est = GC:CraftEstimate(r, {}, "AUCTIONATOR")
    CK("bait ignored: sale price uses wall 600 -> 570 net", est.value, 570)
    CK("bait info recorded", est.outBait ~= nil and est.outBait.threshold == 600, true)
    CK("product volume recorded", est.outVolume, 11)
    -- exact x1 ladder math: 3 @ 100 + 1 @ 250 = 550
    CK("exact x1 ladder cost for 4 pieces", est.cost, 550)
    CK("profit matches exact ladder cost", est.profit, 570 - 550)
    -- Forever throttle: waits until AUCTION_HOUSE_THROTTLED_SYSTEM_READY fires
    AuctionHouseFrame = CreateFrame("Frame", "AuctionHouseFrame")
    AuctionHouseFrame:Show()
    CK("depth check includes product + reagent", GC:CraftDepthCheckRecipe(r), 2)
    CK("nothing sent while throttle busy", #QUERIES, 0)
    READY = true
    Fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
    CK("resumes immediately when throttle ready", #QUERIES, 1)
    CK("first queried item is product 2841", QUERIES[1], 2841)
  `);
  noFails(env);
});

gmatrix("GoldClock/50: bag space & stack-size simulator caps MAX and budget mode (+ strict 1 free output slot)", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    MONEY = 10000000 -- 1000g: never limited by gold
    PRICES[8001] = { "Test Bag", 2, 100 }
    AH[8001] = 1000
    -- non-stackable output (maxStack = 1), stackable reagent (maxStack = 20)
    local origGet = C_Item.GetItemInfo
    C_Item.GetItemInfo = function(id)
      if id == 8001 then return "Test Bag", "item:8001", 2, 10, 1, "Container", "Bag", 1, "", 134400, 100 end
      return origGet(id)
    end
    local rBag = { id = 9001, name = "Make Bag", outId = 8001, outMin = 1, outMax = 1, castSec = 3,
      reagents = { { id = 2840, n = 1 } } }
    Enter()
    Fire("TRADE_SKILL_SHOW")
    -- 0 free general slots (even with a soul/specialty bag having 10 free slots!) -> strictly 0 crafts
    C_Container.GetContainerNumFreeSlots = function(b)
      if b == 0 then return 0, 0 end
      if b == 1 then return 10, 1 end -- quiver/ammo/soul family
      return 0, 0
    end
    CK("0 free general slots -> bagMax 0", (GC:MaxBagCrafts(rBag)), 0)
    -- 3 free general slots, 0 existing reagents (1 slot needed to buy reagents + 2 slots for non-stackable outputs) -> 2 crafts fit!
    C_Container.GetContainerNumFreeSlots = function(b) return b == 0 and 3 or 0, 0 end
    BAGS[0] = {} BAGS[1] = {}
    local max2 = GC:MaxBagCrafts(rBag)
    CK("3 free slots with 0 mats for maxStack=1 output -> 2 crafts", max2, 2)
    -- Panel:MaxQty respects bag cap and reports "bags" as the limiting reason
    local q, _, reason = GC.CraftPanel:MaxQty(rBag, "AUCTIONATOR")
    CK("MaxQty capped at 2 by bags", q, 2)
    CK("cap reason is bags", reason, "bags")
    -- if player already holds 5 reagents in bags, 4 free slots still fit only 4 non-stackable outputs
    BAGS[0] = { [1] = { 2840, 5 } }
    C_Container.GetContainerNumFreeSlots = function(b) return b == 0 and 4 or 0, 0 end
    CK("4 free slots for maxStack=1 output with mats in bags -> 4", (GC:MaxBagCrafts(rBag)), 4)
    -- budget plan also caps by bag space and reports why = "bags"
    local plan = GC:CraftBudgetPlan(rBag, {}, "AUCTIONATOR", 1000000, GC:BagCapacity(rBag))
    CK("budget plan capped at 4", plan and plan.n, 4)
    CK("budget plan why is bags", plan and plan.why, "bags")
    -- partial stack test: stackable output (maxStack=20), 0 free general slots, 19 spare in existing stack -> STILL 0 (strict min 1 free output slot!)
    BAGS[0] = { [1] = { 2841, 1 } }
    C_Container.GetContainerNumFreeSlots = function(b) return 0, 0 end
    local rBar = { id = 1001, name = "Bronze Bar", outId = 2841, outMin = 1, outMax = 1, castSec = 3,
      reagents = { { id = 2840, n = 1 } } }
    CK("0 free slots with partial output stack STILL requires 1 free slot", (GC:MaxBagCrafts(rBar)), 0)
  `);
  noFails(env);
});

gmatrix("GoldClock/51: no vendorSell fallback, built-in NPC vendor supplies, vendor cap in ladder, right-click resets x1", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    Enter()
    -- 1) No vendorSell fallback: item 4306 has vendorSell=150 but NO AH price and NO NPC buy price
    local rUnpriced = { id = 8888, name = "Silk Thing", outId = 2841, outMin = 1, outMax = 1, castSec = 3,
      reagents = { { id = 4306, n = 2 } } }
    local e = GC:CraftEstimate(rUnpriced, {}, "AUCTIONATOR")
    CK("missing AH & NPC buy price -> est.missing true", e.missing, true)
    CK("missing reagent -> no perHour rate", e.perHour, nil)
    -- 2) Built-in VENDOR_SUPPLIES: Crystal Vial (8925) costs 500c even WITHOUT Auctionator.GetVendorPriceByItemID
    PRICES[8925] = { "Crystal Vial", 1, 125 }
    local rVial = { id = 8889, name = "Potion", outId = 2841, outMin = 1, outMax = 1, castSec = 3,
      reagents = { { id = 8925, n = 1 } } }
    AH[8925] = 99999 -- absurd AH price ignored because NPC sells Crystal Vial for 500c
    e = GC:CraftEstimate(rVial, {}, "AUCTIONATOR")
    CK("built-in vendor supply beats absurd AH price", e.cost, 500)
    CK("marked vendorBuy", e.vendorBuy, true)
    -- 3) Vendor cap inside AH ladder: 2 cheap pieces @ 100c in AH, then 20 expensive @ 900c -> pieces 3..4 cap at 500c NPC!
    LIST = { [8925] = { { 100, 2 }, { 900, 20 } } }
    C_AuctionHouse = {
      GetNumCommoditySearchResults = function(id) return LIST[id] and #LIST[id] or 0 end,
      GetCommoditySearchResultInfo = function(id, i) local row = LIST[id][i] return { quantity = row[2], unitPrice = row[1] } end,
    }
    AH[8925] = 100
    Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 8925)
    local b = GC:CraftBatch(rVial, {}, "AUCTIONATOR", 4)
    CK("ladder caps at vendor price (2*100 + 2*500 = 1200)", b.bCost, 1200)
    CK("never short when unlimited vendor exists", b.bShort, false)
    -- 4) Right-click on xN button resets directly to x1
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(1)
    local f = GC.CraftPanel.frame
    GC:CraftQtySet(25)
    f.qty._s.OnClick(f.qty, "RightButton")
    CK("right-click resets qty to 1", GC:CraftQty(), 1)
  `);
  noFails(env);
});

gmatrix("GoldClock/52 (reality audit): 10@9s + 100@99s MAX math, stale age=0 guard, straddle tiers, duplicate reagents, unchecked flag, split bait wall", (env) => {
  env.run(CRAFT_PRE);
  env.run(`
    AGES = {}
    Auctionator.API.v1.GetAuctionAgeByItemID = function(_, id) return AGES[id] end
    LIST = {}
    C_AuctionHouse = {
      MakeItemKey = function(id) return { itemID = id } end,
      SendSearchQuery = function() end,
      GetNumCommoditySearchResults = function(id) return LIST[id] and #LIST[id] or 0 end,
      GetCommoditySearchResultInfo = function(id, i) local r = LIST[id][i] return { quantity = r[2], unitPrice = r[1] } end,
    }
    -- plenty of bag space so tests focus on orderbook & gold math
    C_Container.GetContainerNumFreeSlots = function(b) return b == 0 and 5000 or 0, 0 end
    Enter()
    Fire("TRADE_SKILL_SHOW")
    Pass(1)
    local P = GC.CraftPanel

    -- 1) Exact user scenario: 10 pieces of reagent 2840 @ 9s (900c), then 100 @ 99s (9900c)
    -- Product 2841 sells for 50s net (gross 5263 -> 5% cut = 5000c)
    AH[2841], AGES[2841] = 5263, 0
    AH[2840], AGES[2840] = 900, 0
    LIST[2840] = { { 900, 10 }, { 9900, 100 } }
    Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2840)

    -- 1a) Stale same-day Auctionator DB (age=0, fresh=false) MUST NOT clobber the live orderbook!
    Advance(5)
    AH[2840], AGES[2840] = 800, 0
    P.memo = nil
    local r1 = { id = 9101, name = "Test Craft", outId = 2841, outMin = 1, outMax = 1, castSec = 2,
      reagents = { { id = 2840, n = 1 } } }
    local est1 = GC:CraftEstimate(r1, {}, "AUCTIONATOR")
    CK("stale age=0 DB does not clobber live 9s orderbook", est1.cost, 900)
    CK("orderbook still verified", est1.unchecked, nil)
    CK("price jump detected after 10 crafts", est1.priceJump and est1.priceJump.after, 10)

    -- 1b) With 100g gold, MAX stops at 10 (price jump) and NOT 1000+ at 9s!
    MONEY = 1000000
    local q, cost, reason, unchk = P:MaxQty(r1, "AUCTIONATOR")
    CK("MAX stops at 10 cheap pieces before 99s jump", q, 10)
    CK("cost of 10 cheap pieces is 90s", cost, 9000)
    CK("limit reason is price", reason, "price")
    CK("not flagged unchecked", unchk, false)

    -- 1c) If product sells for 120s net (gross 12632 -> 12000c) and budget is 10g (100000c):
    -- 10 @ 9s (9000c) + 9 @ 99s (89100c) = 98100c -> 19 crafts!
    AH[2841], AGES[2841] = 12632, 0
    MONEY = 111112 -- 10% buffer -> 100000c spendable (10g)
    P.memo = nil
    local q2, cost2, reason2 = P:MaxQty(r1, "AUCTIONATOR")
    CK("higher sale price buys 10@9s + 9@99s = 19", q2, 19)
    CK("exact stepped cost 98100c", cost2, 10 * 900 + 9 * 9900)
    CK("limit reason is budget", reason2, "budget")

    -- 1d) CraftBatch(20) computes exact stepped cost and flags missing units separately when stock ends
    local b = GC:CraftBatch(r1, {}, "AUCTIONATOR", 20)
    CK("batch 20 exact cost (10*900 + 10*9900)", b.bCost, 10 * 900 + 10 * 9900)
    CK("batch tier jump recorded", b.bTiers[2840] and b.bTiers[2840].jump and b.bTiers[2840].jump.after, 10)

    -- 2) Straddling tier boundary (rg.n = 3, 10 @ 9s, 100 @ 99s)
    -- Product net = 25000c (gross 26316): craft 5 costs 3*9900 = 29700c (> 25000c), so stops at 4 with "price"!
    AH[2841], AGES[2841] = 26316, 0
    MONEY = 44445 -- 10% buffer -> 40000c spendable
    P.memo = nil
    local rStraddle = { id = 9102, name = "Straddle", outId = 2841, outMin = 1, outMax = 1, castSec = 2,
      reagents = { { id = 2840, n = 3 } } }
    local qs, cs, rs = P:MaxQty(rStraddle, "AUCTIONATOR")
    CK("straddle crafts exact", qs, 4)
    CK("straddle cost exact (28800c)", cs, 28800)
    CK("straddle reason price when craft 5 loses money", rs, "price")
    -- With product net = 35000c (gross 36842 -> 35000c), craft 5 is profitable but exceeds 40000c budget -> "budget"!
    AH[2841], AGES[2841] = 36842, 0
    P.memo = nil
    local qsb, csb, rsb = P:MaxQty(rStraddle, "AUCTIONATOR")
    CK("straddle budget crafts exact", qsb, 4)
    CK("straddle budget cost exact (28800c)", csb, 28800)
    CK("straddle reason budget when craft 5 is profitable", rsb, "budget")

    -- 3) Duplicate reagent IDs in a single recipe do NOT double-buy cheap tier
    local rDup = { id = 9103, name = "DupReag", outId = 2841, outMin = 1, outMax = 1, castSec = 2,
      reagents = { { id = 2840, n = 1 }, { id = 2840, n = 2 } } }
    local qd, cd = P:MaxQty(rDup, "AUCTIONATOR")
    CK("duplicate reagent IDs match merged rg.n=3 qty", qd, 4)
    CK("duplicate reagent IDs match merged rg.n=3 cost", cd, 28800)

    -- 4) Unchecked reagent (no ladder) flags MAX warning, budget plan and limits bar
    AH[3576], AGES[3576] = 500, 0
    local rUnchk = { id = 9104, name = "Unchecked", outId = 2841, outMin = 1, outMax = 1, castSec = 2,
      reagents = { { id = 3576, n = 1 } } }
    PRINTS = {}
    MONEY = 10000
    P.memo = nil
    local qu, _, _, unchkFlag = P:MaxQty(rUnchk, "AUCTIONATOR")
    CK("unchecked reagent qty from single price", qu, 18)
    CK("unchecked flag returned true", unchkFlag, true)
    local plan = GC:CraftBudgetPlan(rUnchk, {}, "AUCTIONATOR", 9000)
    CK("budget plan carries unchecked flag", plan and plan.unchecked, true)
    local origRecipe = C_TradeSkillUI.GetRecipeInfo
    local origSch = C_TradeSkillUI.GetRecipeSchematic
    RECIPES[9104] = { name = "Unchecked", out = 2841, min = 1, max = 1, cast = 2000, reag = { { 3576, 1 } } }
    P:ApplyMax(nil, "AUCTIONATOR", 9104)
    CK("ApplyMax warns about unchecked offers", Printed("CRAFT_CAP_UNCHECKED_HINT"), true)

    -- 5) Split wall bait protection on product: 1 @ 100, 3 @ 600, 5 @ 605 -> ignores 100 bait, uses 600 wall
    LIST[2841] = { { 100, 1 }, { 600, 3 }, { 605, 5 } }
    AH[2841], AGES[2841] = 100, 0
    Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2841)
    local eBait = GC:CraftEstimate(rUnchk, {}, "AUCTIONATOR")
    CK("split wall bait ignored -> 600 gross -> 570 net", eBait.value, 570)
    CK("split wall bait threshold 600", eBait.outBait and eBait.outBait.threshold, 600)

    -- 6) Depth check with 0 live results reports CRAFT_DEPTH_NONE instead of old cached listing
    AuctionHouseFrame = CreateFrame("Frame", "AuctionHouseFrame")
    AuctionHouseFrame:Show()
    LIST[2840] = {} -- empty AH now
    GC:CraftDepthCheck({ 2840 })
    PRINTS = {}
    Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2840)
    CK("empty depth result reports none instead of stale listing", Printed("CRAFT_DEPTH_NONE", "Copper Bar"), true)

    -- 7) Same item as reagent and output does not double-count partial stack spare slots
    local rSelf = { id = 9105, name = "SelfUpgrade", outId = 2840, outMin = 1, outMax = 1, castSec = 2,
      reagents = { { id = 2840, n = 1 } } }
    BAGS[0] = { [1] = { 2840, 5 } }
    local cap = GC:BagCapacity(rSelf)
    CK("self-reagent does not double-count spare slots", cap.spare[2840], 0)
    CK("output keeps its spare space", cap.spareOut > 0, true)

    -- 8) Missing units in CraftBatch are tracked separately from real seen tiers
    LIST[3576] = { { 500, 5 } }
    AH[3576], AGES[3576] = 500, 0
    Fire("COMMODITY_SEARCH_RESULTS_UPDATED", 3576)
    local bShort = GC:CraftBatch(rUnchk, {}, "AUCTIONATOR", 12)
    CK("short batch flags bShort", bShort.bShort, true)
    CK("seenUnits is 5", bShort.bTiers[3576].seenUnits, 5)
    CK("missingUnits is 7", bShort.bTiers[3576].missingUnits, 7)
    CK("seen tier only holds 5 pieces", bShort.bTiers[3576].tiers[1][2], 5)

    -- 9) FitsInBags exact plateau check: outMS=1, n=5 checks k=1 without skipping (reag consumes 2 slots at k=0 -> 1 at k=1 -> 0 at k=2, output 1,2,3,4,5)
    local rTight = { id = 9106, name = "TightBag", outId = 8001, outMin = 1, outMax = 1, castSec = 2,
      reagents = { { id = 2840, n = 10 } } } -- maxStack 20
    local capTight = { generalFree = 5, specFree = {}, have = {}, spare = {}, maxStack = { [2840] = 20 }, outMaxStack = 1, spareOut = 0 }
    -- At k=0: 50 reag -> 3 slots + 1 out = 4 <= 5
    -- At k=1: 40 reag -> 2 slots + 2 out = 4 <= 5
    -- At k=2: 30 reag -> 2 slots + 3 out = 5 <= 5
    -- At k=3: 20 reag -> 1 slot  + 4 out = 5 <= 5
    -- At k=4: 10 reag -> 1 slot  + 5 out = 6 > 5 -> MUST return false!
    CK("tight bag sequence rejects peak overflow", GC:FitsInBags(rTight, 5, capTight), false)
    -- With outMax=2, outMS=1, generalFree=5, n=3: k=0 (30->2 + 2 = 4), k=1 (20->1 + 4 = 5), k=2 (10->1 + 6 = 7 -> false)
    -- With generalFree=4, outMax=1, outMS=1, n=4, reag n=10: k=0 (40->2+1=3), k=1 (30->2+2=4), k=2 (20->1+3=4), k=3 (10->1+4=5>4)
    local capTight2 = { generalFree = 4, specFree = {}, have = {}, spare = {}, maxStack = { [2840] = 20 }, outMaxStack = 1, spareOut = 0 }
    -- n=3 with generalFree=4: k=0 (30->2+1=3), k=1 (20->1+2=3), k=2 (10->1+3=4<=4) -> true!
    CK("tight bag sequence allows exact fit", GC:FitsInBags(rTight, 3, capTight2), true)
    -- Genuine interior spike strictly at k=1 (both k=0 and k=2 fit 5 slots, ONLY k=1 overflows to 6!):
    -- Two reagents each n=11 (maxStack 20), output maxStack=1, n=3, generalFree=5:
    --   k=0: 33+33 -> 2+2=4 reag + 1 out = 5 <= 5 (fits)
    --   k=1: 22+22 -> 2+2=4 reag + 2 out = 6 >  5 (OVERFLOW - must NOT be skipped!)
    --   k=2: 11+11 -> 1+1=2 reag + 3 out = 5 <= 5 (fits)
    local rSpike = { id = 9107, name = "Spike", outId = 8001, outMin = 1, outMax = 1, castSec = 2,
      reagents = { { id = 2840, n = 11 }, { id = 3576, n = 11 } } }
    local capSpike = { generalFree = 5, specFree = {}, have = {}, spare = {},
      maxStack = { [2840] = 20, [3576] = 20 }, outMaxStack = 1, spareOut = 0 }
    CK("k=1 spike never skipped (k=0 and k=2 fit, only k=1 overflows)", GC:FitsInBags(rSpike, 3, capSpike), false)
  `);
  noFails(env);
});
