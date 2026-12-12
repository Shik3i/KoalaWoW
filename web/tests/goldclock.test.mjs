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
const DIR = path.resolve(here, "../../addon/GoldClock");
const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

function make(client, locale, savedVariables = null) {
  return createWowEnv({ client, locale, savedVariables, addonDir: DIR, addonName: "GoldClock", savedVariablesName: "GoldClockDB" });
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
  BAGS = { [0] = {}, [1] = {} }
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
  function Earn(c) MONEY = MONEY + c Fire("PLAYER_MONEY") end
  function Enter() Fire("ADDON_LOADED", "GoldClock") Fire("PLAYER_ENTERING_WORLD") end
  function R(w) return GC:Result(w or "session") end
  function ItemOf(r, id) for _, e in ipairs(r.items) do if e.id == id then return e end end end
  function Slash(m) SlashCmdList.GOLDCLOCK(m) end
  function F() return GoldClockFrame end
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
        Put(0, 1, 2589, 0) Earn(65)             -- sold or handed over: the linen leaves, money comes in
        Put(0, 3, 4306, 4)                      -- bought or received: silk comes in
        CK(w[1] .. ": nothing changes while open", R().total, before)
        Fire(w[2])
        CK(w[1] .. ": nothing changes after closing", R().total, before)
        Fire(w[1]) BAGS[0][1] = { 2589, 5 } BAGS[0][3] = nil Fire("BAG_UPDATE_DELAYED") Fire(w[2]) -- back to the start
        CK(w[1] .. ": back to the start", R().total, before)
      end
    end
    -- the picked-up Aquamarine sold at a vendor: its value stays counted once, the coins are not added
    Fire("MERCHANT_SHOW") Put(0, 2, 7909, 0) Earn(100) Fire("MERCHANT_CLOSED")
    CK("sold item counted once", R().total, before)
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
    -- TSM and Auctioneer as well, the highest auction source in the order Auctionator, TSM, Auctioneer
    Auctionator = nil
    TSM_API = { GetCustomPriceValue = function(_, s) if s == "i:7909" then return 7777 end end }
    GC:InvalidatePrices()
    Put(0, 3, 7909, 1)
    CK("TSM", ItemOf(R(), 7909).value, 7777)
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
        Enter()
        CK("session money kept", R().money, 5000)
        CK("session time kept", R().elapsed, 620)
        CK("stopwatch money kept", R("watch").money, 1000)
        CK("stopwatch did not run offline", R("watch").elapsed, 600)
        CK("still running", R("watch").running, true)
        Advance(60)
        CK("and runs on", R("watch").elapsed, 660)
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
    CK("time", UI.sub:GetText():find("1:00:00", 1, true) ~= nil, true)
    CK("no details when closed", #UI.lines, 0)
    CK("no chart when closed", UI.chart:IsShown(), false)
    UI.detailsBtn._s.OnClick(UI.detailsBtn)
    CK("chart", UI.chart:IsShown(), true)
    CK("details", #UI.lines > 3, true)
    CK("at most the rows there are", #UI.lines <= #UI.rows, true)
    CK("first line: the money", UI.rows[1].right:GetText(), GC:Money(12345))
    -- the chart: money, the four most valuable items, the rest; shares add up to 100
    local seg = UI.segments
    CK("six parts", #seg, 6)
    CK("money first", seg[1].label, ${JSON.stringify(locale === "deDE" ? "Geld" : "Money")})
    CK("then the most valuable item", seg[2].label, "Thing 16")
    CK("the rest last", seg[6].rest, true)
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

test("GoldClock/8: own folder, own saved variable, no other addon of this repository, no automation, both languages complete", () => {
  const toc = fs.readFileSync(path.join(DIR, "GoldClock.toc"), "utf8");
  assert.match(toc, /^## Interface: 11503, 16001$/m);
  assert.match(toc, /^## SavedVariables: GoldClockDB$/m);
  const files = toc.split(/\r?\n/).map((s) => s.trim()).filter((s) => s && !s.startsWith("#"));
  assert.deepEqual(files, ["Locales.lua", "Core.lua", "UI.lua"]);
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
