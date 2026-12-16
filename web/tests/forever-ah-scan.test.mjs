// ForeverAHProfit: a full scan only runs when it was asked for.
//
// REPLICATE_ITEM_LIST_UPDATE fires for the auction house's own refreshes as well, not only as the answer to our
// ReplicateItems() call. The handler started a scan on every one of them, so the addon read the whole market again
// right after the previous scan finished — a 12 s scan, the next refresh, the next scan, forever, and the counter
// climbed live the whole time. The handler now needs a request that is still fresh.
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const SCANNER = path.resolve(here, "../../addon/ForeverAHProfit/Scanner.lua");
const require = createRequire(import.meta.url);
const fengari = require("fengari");
const { lua, lauxlib, lualib, to_luastring } = fengari;

// only what Scanner.lua touches: a click, a ticker we drive by hand, and the auction house answering
const PRE = `
  FAILS = {}
  function CK(label, got, want)
      if got ~= want then
          FAILS[#FAILS + 1] = string.format("%s: got %s, want %s", label, tostring(got), tostring(want))
      end
  end
  PRINTS, TICKS, NOW = {}, {}, 1000
  wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
  GetTime = function() return NOW end
  time = function() return math.floor(NOW) end
  debugprofilestop = function() return NOW * 1000 end
  C_Timer = { NewTicker = function(_, fn)
      local t = { fn = fn, cancelled = false }
      function t:Cancel() self.cancelled = true end
      TICKS[#TICKS + 1] = t
      return t
  end }
  N_ITEMS, REPLICATE_CALLS, QUERIES = 3, 0, 0
  C_AuctionHouse = {
      ReplicateItems = function() REPLICATE_CALLS = REPLICATE_CALLS + 1 end,
      GetNumReplicateItems = function() return N_ITEMS end,
      GetReplicateItemInfo = function(i)
          return { itemID = 1000 + i, itemName = "Item " .. i, quantity = 2, unitPrice = 500 + i }
      end,
  }
  ForeverAHProfitDB = { meta = {}, items = {}, config = { getAllCooldownSec = 900, batchChunkSize = 300, frameBudgetMs = 3.5 } }
  Addon = {
      version = "test",
      Print = function(_, msg) PRINTS[#PRINTS + 1] = msg end,
      L = function(_, key) return key end,
      GetItemInfo = function() return nil end,
  }
  function Pump(n)
      for _ = 1, n do
          for i = 1, #TICKS do
              local t = TICKS[i]
              if not t.cancelled then t.fn() end
          end
      end
  end
  function Count(key)
      local n = 0
      for i = 1, #PRINTS do if PRINTS[i] == key then n = n + 1 end end
      return n
  end
`;

function make() {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);

  const run = (code, name = "=snippet") => {
    const status = lauxlib.luaL_loadbuffer(L, to_luastring(code), code.length, to_luastring(name));
    if (status !== lua.LUA_OK) throw new Error(`load ${name}: ${lua.lua_tojsstring(L, -1)}`);
    if (lua.lua_pcall(L, 0, 0, 0) !== lua.LUA_OK) throw new Error(`run ${name}: ${lua.lua_tojsstring(L, -1)}`);
  };

  run(PRE, "=prelude");

  // the scanner is loaded the way the client loads it: (addonName, addonTable)
  const src = fs.readFileSync(SCANNER, "utf8");
  const status = lauxlib.luaL_loadbuffer(L, to_luastring(src), src.length, to_luastring("Scanner.lua"));
  assert.equal(status, lua.LUA_OK, `Scanner.lua parses: ${lua.lua_tojsstring(L, -1)}`);
  lua.lua_pushstring(L, to_luastring("ForeverAHProfit"));
  lua.lua_getglobal(L, to_luastring("Addon"));
  assert.equal(lua.lua_pcall(L, 2, 0, 0), lua.LUA_OK, `Scanner.lua loads: ${lua.lua_tojsstring(L, -1)}`);

  return {
    run,
    fails() {
      const out = [];
      lua.lua_getglobal(L, to_luastring("FAILS"));
      const n = lua.lua_rawlen(L, -1);
      for (let i = 1; i <= n; i += 1) {
        lua.lua_rawgeti(L, -1, i);
        out.push(lua.lua_tojsstring(L, -1));
        lua.lua_pop(L, 1);
      }
      lua.lua_pop(L, 1);
      return out;
    },
  };
}

test("ForeverAHProfit scan: only a fresh request reads the market, a house refresh never starts a scan", () => {
  const env = make();
  env.run(`
    S = Addon.Scanner

    -- the house refreshes while the window is open: no request, so nothing is read
    for _ = 1, 5 do S:OnReplicateListUpdate() end
    Pump(3)
    CK("no scan without a request", Count("SCAN_COMPLETE_CHAT"), 0)
    CK("not scanning", S.isScanning, false)
    CK("no cooldown used", ForeverAHProfitDB.meta.lastFullScan, nil)

    -- the player asks for a scan: one ReplicateItems, one scan, one message
    CK("request accepted", S:RequestFullScan(), true)
    CK("the client was asked once", REPLICATE_CALLS, 1)
    S:OnReplicateListUpdate()
    CK("scan running", S.isScanning, true)
    Pump(1)
    CK("one completion", Count("SCAN_COMPLETE_CHAT"), 1)
    CK("scan finished", S.isScanning, false)
    CK("cooldown stamped on completion", ForeverAHProfitDB.meta.lastFullScan, math.floor(NOW))

    -- and now the reported bug: the house keeps refreshing
    for _ = 1, 8 do S:OnReplicateListUpdate() end
    Pump(6)
    CK("no second scan", Count("SCAN_COMPLETE_CHAT"), 1)
    CK("still idle", S.isScanning, false)
    CK("no scan was started", REPLICATE_CALLS, 1)
  `);
  assert.deepEqual(env.fails(), []);
});

test("ForeverAHProfit scan: a request the house never answered cannot fire hours later", () => {
  const env = make();
  env.run(`
    S = Addon.Scanner
    -- a request that came too late for this scan cycle
    S:RequestFullScan()
    NOW = NOW + 40
    S:OnReplicateListUpdate()
    Pump(2)
    CK("a late answer does not scan", Count("SCAN_COMPLETE_CHAT"), 0)
    CK("the request is dropped", S.pendingFullScan, false)
    CK("no cooldown", ForeverAHProfitDB.meta.lastFullScan, nil)

    -- a fresh request still works
    S:RequestFullScan()
    S:OnReplicateListUpdate()
    Pump(1)
    CK("a fresh request scans", Count("SCAN_COMPLETE_CHAT"), 1)
  `);
  assert.deepEqual(env.fails(), []);
});

test("ForeverAHProfit scan: closing the auction house aborts without using the cooldown, and without a message", () => {
  const env = make();
  env.run(`
    S = Addon.Scanner
    S:RequestFullScan()
    S:OnReplicateListUpdate()
    CK("scan running", S.isScanning, true)
    local before = ForeverAHProfitDB.meta.lastFullScan
    S:OnAuctionHouseClosed()
    CK("aborted", S.isScanning, false)
    CK("no completion message", Count("SCAN_COMPLETE_CHAT"), 0)
    CK("an aborted scan did not use the cooldown", ForeverAHProfitDB.meta.lastFullScan, before)
    Pump(2)
    CK("the ticker is gone", Count("SCAN_COMPLETE_CHAT"), 0)
  `);
  assert.deepEqual(env.fails(), []);
});

test("ForeverAHProfit scan: the classic house reads one page on a browse, and the whole list only on a request", () => {
  const env = make();
  env.run(`
    S = Addon.Scanner
    -- the classic client: no C_AuctionHouse
    C_AuctionHouse = nil
    GetNumAuctionItems = function() return 2, 5000 end
    GetAuctionItemInfo = function(_, i)
        return "Item " .. i, nil, 2, nil, nil, nil, nil, nil, nil, 1000 + i, nil, nil, nil, nil, nil, nil, 500 + i
    end
    GetAuctionItemLink = function() return nil end
    CanSendAuctionQuery = function() return true, true end
    QueryAuctionItems = function() QUERIES = QUERIES + 1 end

    -- a browse page: prices are recorded, no scan, no cooldown
    S:OnAuctionListUpdate()
    CK("a page is not a scan", Count("SCAN_PAGE_CHAT"), 0)
    CK("no cooldown from a page", ForeverAHProfitDB.meta.lastFullScan, nil)
    CK("the page was recorded", type(ForeverAHProfitDB.items[501]) == "table", true)

    -- a requested scan says honestly what it read
    CK("request accepted", S:RequestFullScan(), true)
    CK("the getall was sent", QUERIES, 1)
    S:OnAuctionListUpdate()
    Pump(1)
    CK("one page message", Count("SCAN_PAGE_CHAT"), 1)
    CK("cooldown stamped", ForeverAHProfitDB.meta.lastFullScan, math.floor(NOW))

    -- the next browse page does not start a scan
    S:OnAuctionListUpdate()
    Pump(2)
    CK("still one scan message", Count("SCAN_PAGE_CHAT"), 1)
  `);
  assert.deepEqual(env.fails(), []);
});
