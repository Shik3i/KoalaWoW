// Loot Cockpit: the numbers of the web page against the numbers of the real addon.
// The same history runs through the addon (History:GetStatsEx, Drops:Get, History:GetRivals, History:ListChars,
// executed in the Lua VM of the test harness) and through lootParser.js + lootStats.js. Both clients x both languages.
import assert from "node:assert/strict";
import test from "node:test";
import { CLIENTS, LOCALES } from "./helpers/wow-env.mjs";
import { skip, withEnv, ME, MIRA, TORBEN } from "./helpers/matrix.mjs";
import { makeHistory, toLuaLiteral } from "./helpers/loot-history.mjs";
import { parseForeverRollLua } from "../js/lootParser.js";
import { computeDrops, computeLuckCurve, computeRivals, computeStats, listChars, LUCK_MIN_ROLLS } from "../js/lootStats.js";

// ---- what the addon says ---------------------------------------------------------------------------------------
const LUA_HELPERS = `
  function FlatDrops(idx)
    local gs = {}
    for gi, g in ipairs(idx.groups) do
      local bs = {}
      for bi, b in ipairs(g.bosses) do
        local its = {}
        for ii, it in ipairs(b.items) do
          its[ii] = { itemID = it.itemID, seen = it.seen, mine = it.mine, last = it.last, name = it.name, quality = it.quality }
        end
        bs[bi] = { key = b.key, kind = b.kind, name = b.name, drops = b.drops, last = b.last, items = its }
      end
      gs[gi] = { key = g.key, kind = g.kind, instanceID = g.instanceID, difficulty = g.difficulty, runs = g.runs, drops = g.drops,
        mine = g.mine, last = g.last, name = g.name, multiDiff = g.multiDiff, itemCount = g.itemCount, bosses = bs }
    end
    return gs
  end
  function FlatRivals(char)
    local c = ADDON.History:GetRivals(char)
    local by, order = {}, {}
    for key, r in pairs(c.byKey) do by[key] = { name = r.name, wins = r.wins, losses = r.losses, streak = r.streak } end
    for i, r in ipairs(c.list) do order[i] = r.wins + r.losses end
    return { by = by, order = order }
  end
`;
const q = (v) => (v === undefined ? "nil" : JSON.stringify(v));

function addonNumbers(env, chars, days) {
  env.run(LUA_HELPERS);
  const out = { stats: {}, drops: {}, rivals: {} };
  for (const char of chars) {
    for (const d of days) {
      out.stats[`${char}|${d}`] = env.eval(`ADDON.History:GetStatsEx({ char = ${q(char)}, days = ${d} })`);
    }
    out.drops[char] = env.eval(`FlatDrops(ADDON.Drops:Get(${q(char)}))`);
    if (char !== undefined) out.rivals[char] = env.eval(`FlatRivals(${q(char)})`);
  }
  return out;
}

/** json round trip: undefined keys vanish, as nil does on the Lua side */
const plain = (v) => JSON.parse(JSON.stringify(v));

function close(a, b, path = "") {
  if (typeof a === "number" && typeof b === "number") {
    assert.ok(Math.abs(a - b) <= 1e-9 * Math.max(1, Math.abs(a), Math.abs(b)), `${path}: ${a} != ${b}`);
  } else if (Array.isArray(a) && Array.isArray(b)) {
    assert.equal(a.length, b.length, `${path}: length ${a.length} != ${b.length}`);
    a.forEach((x, i) => close(x, b[i], `${path}[${i}]`));
  } else if (a && b && typeof a === "object" && typeof b === "object") {
    assert.deepEqual(Object.keys(a).sort(), Object.keys(b).sort(), `${path}: keys`);
    for (const k of Object.keys(a)) close(a[k], b[k], `${path}.${k}`);
  } else {
    assert.equal(a, b, path);
  }
}

const STAT_LOOT = ["items", "rolls", "wins", "rollSum", "rollCount", "crit100", "fail1", "buckets", "bestStreak", "luckRolls", "luckWins", "luckExpected", "avg", "luckPercent"];
const STAT_CUSTOM = ["rolls", "rollSum", "rollCount", "crit100", "fail1", "drWins", "drLosses", "buckets", "avg"];

function pickKeys(o, keys) {
  const out = {};
  for (const k of keys) if (o[k] !== undefined && o[k] !== null) out[k] = o[k];
  return out;
}

function compareAll(env, db, chars, days, { withAll }) {
  const addon = addonNumbers(env, chars, days);
  const now = env.eval("time()");
  for (const char of chars) {
    if (char === undefined && !withAll) continue;
    for (const d of days) {
      const js = computeStats(db, { char, days: d, now });
      const lua = addon.stats[`${char}|${d}`];
      close(plain(pickKeys(js.loot, STAT_LOOT)), plain(lua.loot), `stats.loot[${char}|${d}]`);
      close(plain(pickKeys(js.custom, STAT_CUSTOM)), plain(lua.custom), `stats.custom[${char}|${d}]`);
      // the luck curve ends where the addon's luck counters end
      const curve = computeLuckCurve(db, { char, days: d, now });
      assert.equal(curve.length, lua.loot.luckRolls, `curve length [${char}|${d}]`);
      if (curve.length) {
        assert.equal(curve.at(-1).wins, lua.loot.luckWins);
        close(curve.at(-1).expected, lua.loot.luckExpected, "curve expected");
      }
    }
    // drop table: the addon builds it without a period
    close(plain(computeDrops(db, { char, now }).groups.map(stripDrops)), plain(addon.drops[char]), `drops[${char}]`);
    if (char !== undefined) {
      const js = computeRivals(db, { char, now });
      const lua = addon.rivals[char];
      const jsBy = Object.fromEntries(js.list.map((r) => [r.key, { name: r.name, wins: r.wins, losses: r.losses, streak: r.streak }]));
      close(plain(jsBy), plain(lua.by), `rivals[${char}]`);
      assert.deepEqual(js.list.map((r) => r.wins + r.losses), lua.order.length ? lua.order : [], `rival order [${char}]`);
    }
  }
}

function stripDrops(g) {
  return {
    key: g.key, kind: g.kind, instanceID: g.instanceID, difficulty: g.difficulty, runs: g.runs, drops: g.drops, mine: g.mine, last: g.last,
    name: g.name, multiDiff: g.multiDiff, itemCount: g.itemCount,
    bosses: g.bosses.map((b) => ({
      key: b.key, kind: b.kind, name: b.name, drops: b.drops, last: b.last,
      items: b.items.map((it) => ({ itemID: it.itemID, seen: it.seen, mine: it.mine, last: it.last, name: it.name, quality: it.quality })),
    })),
  };
}

const parseHistory = (hist) => parseForeverRollLua(`ForeverRollDB = ${toLuaLiteral(hist)}`).db;

// ---- the matrix ------------------------------------------------------------------------------------------------
for (const client of CLIENTS) {
  for (const locale of LOCALES) {
    const own = client === "forever" ? ["Koala Bär", "Mira Wald", "koala bär", "KOALA-BÄR"] : ["Koala", "Mira", "koala"];
    for (const seed of [1, 2, 3]) {
      test(`loot cockpit = addon: stats, luck, drops, deathrolls [${client}/${locale}/seed ${seed}]`, { skip }, () => {
        const hist = makeHistory(seed, { client });
        withEnv({ client, locale, savedVariables: toLuaLiteral(hist) }, (env) => {
          const db = parseHistory(hist);
          assert.equal(db.client, client, "client is told from the file");
          assert.equal(db.schemaVersion, 2);
          compareAll(env, db, [undefined, ...own], [0, 2], { withAll: true });
          const nowT = env.eval("time()");
          const part = computeStats(db, { days: 2, now: nowT }).loot.items;
          assert.ok(part > 0 && part < computeStats(db, { now: nowT }).loot.items, "the period case is not trivial");
          // the characters the addon lists are the ones the page lists
          assert.deepEqual(listChars(db), env.eval("ADDON.History:ListChars()"));
          assert.equal(computeStats(db, { now: env.eval("time()") }).loot.runs, env.eval("ADDON.History:GetStats().totalRuns"));
        });
      });
    }

    // review: the page counted no roll in a run without `char` as the player's, the addon counts the logged-in
    // character's. Now the page counts the file's own characters there, so with several of them it is the sum.
    test(`loot cockpit = addon: runs without a character count for the own characters by name [${client}/${locale}]`, { skip }, () => {
      const hist = makeHistory(7, { client, charless: true });
      withEnv({ client, locale, savedVariables: toLuaLiteral(hist) }, (env) => {
        const db = parseHistory(hist);
        // with a character filter the addon and the page agree (also on the Deathrolls without `char`: the names decide)
        compareAll(env, db, own.slice(0, 2), [0], { withAll: false });
        const now = env.eval("time()");
        const all = computeStats(db, { now });
        assert.ok(all.loot.unassignedItems > 0);
        // the charless runs alone, once per own character as the logged-in one: their sum is what "all" adds
        const bare = { ...db, runs: db.runs.filter((r) => r.char === undefined), customRolls: [] };
        let extra = 0;
        for (const c of own.slice(0, 2)) {
          extra += computeStats({ ...bare, runs: bare.runs.map((r) => ({ ...r, char: c })) }, { now }).loot.wins;
        }
        const perChar = own.slice(0, 2).map((c) => computeStats(db, { char: c, now }).loot.wins);
        assert.equal(all.loot.wins, perChar.reduce((s, w) => s + w, 0) + extra, "own wins in charless runs are counted, foreign ones never");
      });
    });
  }
}

// ---- a history that is made by the addon itself ----------------------------------------------------------------
const LUA_FLOW = `
  Party(4) Fire('GROUP_ROSTER_UPDATE')
  local H = ADDON.History
  local T = time()
  local function link(id, n) return Link(id, n, "ffa335ee") end
  local clock = 0
  local function stamp() clock = clock + 45 return T + clock end
  local function enter(name, id) INST = { true, "party", name, id } Fire("ZONE_CHANGED_NEW_AREA") end
  local function item(id, name, boss, outcome, winner, winType, winRoll, parts)
    local ts = stamp()
    H.currentBoss = nil
    H:RecordItemRoll({ id = "t" .. ts, itemLink = link(id, name), itemName = name, itemID = id, quality = 4, boss = boss, outcome = outcome,
      winner = winner, winType = winType, winRoll = winRoll, participants = parts, settledAt = ts })
  end
  local function P(n, t, v, w) return { name = n, rollType = t, rollValue = v, isWinner = w or false } end
  enter("Todesminen", 36)
  item(5201, "Schwert des Tests", "Rhahk'Zor", "WON", "${ME}", "NEED", 88, { P("${ME}", "NEED", 88, true), P("${MIRA}", "NEED", 41), P("${TORBEN}", "GREED", 99) })
  item(5201, "Schwert des Tests", "Rhahk'Zor", "WON", "${MIRA}", "NEED", 77, { P("${ME}", "NEED", 12), P("${MIRA}", "NEED", 77, true), P("${TORBEN}", "PASS") })
  item(5202, "Ring der Probe", "Edwin VanCleef", "ALL_PASSED", nil, nil, nil, { P("${ME}", "PASS"), P("${MIRA}", "PASS") })
  item(5203, "Umhang", "Edwin VanCleef", "WON", "${TORBEN}", "GREED", 64, { P("${ME}", "GREED", 5), P("${TORBEN}", "GREED", 64, true) })
  H:RecordDirectLoot("${ME}", link(5204, "Kleinod"), "Kleinod", 4, nil, 1)
  H:RecordDirectLoot("${MIRA}", link(5204, "Kleinod"), "Kleinod", 4, nil, 2)
  Advance(20)
  enter("Die Klagenden Höhlen", 43)
  item(5301, "Stab der Probe", "Kresh", "WON", "${ME}", "GREED", 31, { P("${ME}", "GREED", 31, true), P("${MIRA}", "GREED", 12) })
  local function dr(id, winner, loser, rolls)
    H:RecordCustomRollSession({ id = id, kind = "DEATHROLL", minVal = 1, maxVal = 1000, startedAt = stamp(), winner = winner, loser = loser, finished = true, rolls = rolls })
  end
  dr("d1", "${ME}", "${TORBEN}", { { player = "${ME}", value = 500, minVal = 1, maxVal = 1000, timestamp = T + 1 }, { player = "${TORBEN}", value = 1, minVal = 1, maxVal = 500, timestamp = T + 2 } })
  dr("d2", "${TORBEN}", "${ME}", { { player = "${TORBEN}", value = 9, minVal = 1, maxVal = 1000, timestamp = T + 3 }, { player = "${ME}", value = 1, minVal = 1, maxVal = 9, timestamp = T + 4 } })
  dr("d3", "${ME}", "${MIRA}", { { player = "${ME}", value = 70, minVal = 1, maxVal = 1000, timestamp = T + 5 } })
  H:RecordCustomRollSession({ id = "c1", kind = "CUSTOM", minVal = 1, maxVal = 100, startedAt = stamp(), finished = true,
    rolls = { { player = "${ME}", value = 100, minVal = 1, maxVal = 100, timestamp = T + 6 }, { player = "${MIRA}", value = 3, minVal = 1, maxVal = 100, timestamp = T + 6 } } })
`;

for (const client of CLIENTS) {
  for (const locale of LOCALES) {
    test(`loot cockpit = addon: history recorded by the addon itself, read from its own SavedVariables dump [${client}/${locale}]`, { skip }, () => {
      withEnv({ client, locale }, (env) => {
        env.login();
        env.run(LUA_FLOW);
        const dump = env.dumpSavedVariables();
        assert.match(dump, /Schwert des Tests/);
        const db = parseForeverRollLua(`ForeverRollDB = ${dump}`).db;
        assert.ok(db.runs.length >= 2 && db.customRolls.length >= 4);
        assert.equal(db.runs.every((r) => r.char === ME), true, "the addon stamps the character on every run");
        compareAll(env, db, [undefined, ME, MIRA], [0], { withAll: true });
        const s = computeStats(db, { char: ME, now: env.eval("time()") });
        assert.equal(s.loot.wins, 2, "two items won by the recorder");
        assert.equal(s.custom.drWins, 2);
        assert.equal(s.custom.drLosses, 1);
        assert.equal(s.loot.luckPercent, null, "fewer than the minimum number of rolls: no luck value");
        assert.ok(s.loot.luckRolls < LUCK_MIN_ROLLS);
      });
    });
  }
}

// ---- the luck value appears exactly from the addon's minimum on -------------------------------------------------
test("luck value: none below the addon's minimum, the addon's value from it on (both clients)", { skip }, () => {
  for (const client of CLIENTS) {
    const hist = makeHistory(11, { client, runs: 40, items: 10 });
    withEnv({ client, locale: "enUS", savedVariables: toLuaLiteral(hist) }, (env) => {
      const db = parseHistory(hist);
      const now = env.eval("time()");
      const own = client === "forever" ? "Koala Bär" : "Koala";
      const lua = env.eval(`ADDON.History:GetStatsEx({ char = ${q(own)} })`).loot;
      const js = computeStats(db, { char: own, now }).loot;
      assert.ok(js.luckRolls >= LUCK_MIN_ROLLS, "the generated history is long enough");
      close(js.luckPercent, lua.luckPercent, "luck percent");
      // the same history cut short: both say nothing
      const few = { ...hist, runs: hist.runs.slice(0, 1).map((r) => ({ ...r, items: r.items.slice(0, 3) })), customRolls: [] };
      withEnv({ client, locale: "enUS", savedVariables: toLuaLiteral(few) }, (env2) => {
        const j = computeStats(parseHistory(few), { char: own, now }).loot;
        const l = env2.eval(`ADDON.History:GetStatsEx({ char = ${q(own)} })`).loot;
        assert.equal(j.luckPercent, null);
        assert.equal(l.luckPercent, undefined);
        assert.equal(j.luckRolls, l.luckRolls);
      });
    });
  }
});

// review: a file of one character whose old runs have no `char` (what the migration leaves when it cannot tell) gives
// the same numbers on the page as in the addon with that character logged in, for every view
for (const client of ["forever", "era"]) {
  test(`loot cockpit = addon: one character, some runs without char, all characters [${client}]`, { skip }, () => {
    withEnv({ client, locale: "deDE" }, (env) => {
      env.login();
      const me = env.eval("ADDON:GetPlayerName()");
      const other = client === "era" ? "Mira" : "Mira Wald";
      const item = (id, ts, winner, mine, hers) => ({ id: `e${id}`, timestamp: ts, itemID: 5000 + id, itemName: `Ding ${id}`, quality: 3,
        outcome: "WON", winner, winType: "GREED", participants: [{ name: me, rollType: "GREED", rollValue: mine }, { name: other, rollType: "GREED", rollValue: hers }] });
      const runs = [
        { id: "r3", char: me, instanceID: 36, instanceName: "Todesminen", startedAt: 3000, updatedAt: 3100, items: [item(1, 3050, me, 80, 20), item(2, 3060, other, 10, 90)] },
        { id: "r2", instanceID: 36, instanceName: "Todesminen", startedAt: 2000, updatedAt: 2100, items: [item(3, 2050, me, 70, 30), item(4, 2060, other, 5, 95), item(5, 2070, me, 60, 40)] },
        { id: "r1", instanceID: 48, instanceName: "Tiefschwarze Grotte", startedAt: 1000, updatedAt: 1100, items: [item(6, 1050, other, 1, 99)] },
      ];
      const lua = (v) => (Array.isArray(v) ? `{ ${v.map(lua).join(", ")} }` : v && typeof v === "object"
        ? `{ ${Object.entries(v).map(([k, x]) => `${k} = ${lua(x)}`).join(", ")} }` : typeof v === "string" ? JSON.stringify(v) : String(v));
      env.run(`ForeverRollDB.runs = ${lua(runs)} ForeverRollDB.customRolls = {} ADDON.History.version = (ADDON.History.version or 0) + 1`);
      const addon = env.eval("ADDON.History:GetStatsEx({})").loot;
      const { db } = parseForeverRollLua(`ForeverRollDB = { schemaVersion = 2, runs = ${lua(runs)}, customRolls = {} }`);
      const js = computeStats(db, { now: env.eval("time()") }).loot;
      for (const k of ["rolls", "wins", "rollSum", "luckRolls", "luckWins", "luckExpected"]) assert.equal(js[k], addon[k], k);
      const drops = env.eval("(function() local m = 0 for _, g in ipairs(ADDON.Drops:Get(nil).groups) do m = m + g.mine end return m end)()");
      assert.equal(computeDrops(db, {}).groups.reduce((s, g) => s + g.mine, 0), drops);
    });
  });
}
