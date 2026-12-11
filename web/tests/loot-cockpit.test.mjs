// Loot Cockpit (loot.html): extractor, evaluation edge cases, anonymization, injection, broken files, both languages,
// performance, privacy of the page itself. The comparison with the real addon is in loot-cockpit-addon.test.mjs.
import assert from "node:assert/strict";
import test from "node:test";
import fs from "node:fs";
import path from "node:path";
import http from "node:http";
import { fileURLToPath } from "node:url";
import { makeHistory, toLuaLiteral } from "./helpers/loot-history.mjs";
import { getLocale, LOCALES, setLocale, t } from "../js/i18n.js";
import { LOOT_DE, LOOT_EN } from "../js/lootI18n.js";
import { LootFileError, MAX_FILE_BYTES, SUPPORTED_SCHEMA, cleanText, parseForeverRollLua } from "../js/lootParser.js";
import { parseLuaTokens, parseSavedVariablesLua, tokenizeLua } from "../js/luaParser.js";
import { buildDemoLua } from "../js/lootDemo.js";
import {
  LUCK_MIN_ROLLS, computeDrops, computeLuckCurve, computeRivals, computeStats, countUnassigned, createNameMapper, listChars, makeNameKeys,
  visibleDrops,
} from "../js/lootStats.js";
import {
  DROPS_PAGE, escapeHTML, renderDistribution, renderDropTable, renderLuckChart, renderNotices, renderOverview, renderRivals,
} from "../js/lootView.js";
import { createStaticServer } from "../server.mjs";

const here = path.dirname(fileURLToPath(import.meta.url));
const WEB = path.resolve(here, "..");
const read = (p) => fs.readFileSync(path.join(WEB, p), "utf8");
const lua = (db) => `ForeverRollDB = ${toLuaLiteral(db)}`;
const parse = (db) => parseForeverRollLua(lua(db));
const NOW = 1_000_000;

function code(fn) {
  try {
    fn();
  } catch (err) {
    assert.ok(err instanceof LootFileError, `expected LootFileError, got ${err?.name}: ${err?.message}`);
    return err.code;
  }
  return null;
}

function ctxFor(db, locale, { anonymize = true, width = 640 } = {}) {
  setLocale(locale);
  return {
    t, locale, width,
    names: createNameMapper(db, { anonymize, labels: { player: t("lootPlayerFmt"), own: t("lootOwnFmt") } }),
  };
}

/** every view of the page for one filter */
function allViews(db, ctx, filter = {}) {
  const o = { now: NOW, ...filter };
  const stats = computeStats(db, o);
  return {
    overview: renderOverview(stats, ctx),
    luck: renderLuckChart(computeLuckCurve(db, o), stats, ctx),
    drops: renderDropTable(computeDrops(db, o), { limit: 100000 }, ctx).html,
    rivals: renderRivals(computeRivals(db, o), ctx),
    dist: renderDistribution(stats, ctx),
  };
}

// ---- strict markup grammar: every tag and attribute must be one the views write on purpose --------------------------
const TAGS = new Set("h3 h4 p div span ul li svg title g rect line text circle path polyline pattern defs details summary table caption thead tbody tr th td button strong".split(" "));
const ATTRS = new Set(
  "class id viewBox width height role aria-label aria-hidden focusable data-key data-uid data-tip data-loot-more tabindex x y x1 x2 y1 y2 cx cy r d points transform text-anchor fill scope open type patternUnits patternTransform".split(" "),
);
function assertSafeMarkup(html, what = "markup") {
  const tagRe = /<(\/?)([A-Za-z][A-Za-z0-9]*)((?:\s+[A-Za-z][A-Za-z0-9-]*(?:="[^"<>]*")?)*)\s*(\/?)>/g;
  const rest = html.replace(tagRe, (m, _close, name, attrs) => {
    assert.ok(TAGS.has(name), `${what}: unexpected tag <${name}>`);
    for (const a of attrs.matchAll(/\s([A-Za-z][A-Za-z0-9-]*)(?:="([^"]*)")?/g)) {
      assert.ok(ATTRS.has(a[1]), `${what}: unexpected attribute ${a[1]} in ${m.slice(0, 80)}`);
      // no URL-carrying attribute is whitelisted, so "javascript:" inside a data attribute is inert text
    }
    return "";
  });
  assert.ok(!/[<>]/.test(rest), `${what}: a raw < or > survived outside of a known tag: ${rest.match(/.{0,30}[<>].{0,30}/)?.[0]}`);
  assert.ok(!/NaN|Infinity|undefined|\[object/.test(html), `${what}: contains NaN / undefined / Infinity`);
}

// ====================================================================================================================
// extractor
// ====================================================================================================================
test("extractor: demo data, shape and warnings", () => {
  const { db, warnings } = parseForeverRollLua(buildDemoLua(1_800_000_000));
  assert.deepEqual(warnings, []);
  assert.equal(db.schemaVersion, 2);
  assert.equal(db.client, "forever");
  assert.ok(db.runs.length > 10 && db.customRolls.length > 20);
  const r = db.runs[0];
  assert.equal(typeof r.instanceName, "string");
  assert.ok(Array.isArray(r.items) && Array.isArray(r.items[0].participants));
  assert.equal(buildDemoLua(1_800_000_000), buildDemoLua(1_800_000_000), "demo data is deterministic");
});

test("extractor: demo names are obviously made up", () => {
  const { db } = parseForeverRollLua(buildDemoLua(1_800_000_000));
  const names = new Set();
  for (const r of db.runs) {
    if (r.char) names.add(r.char);
    for (const it of r.items) {
      if (it.winner) names.add(it.winner);
      for (const p of it.participants) names.add(p.name);
    }
  }
  for (const c of db.customRolls) for (const n of [c.winner, c.loser, c.char, ...c.rolls.map((x) => x.player)]) if (n) names.add(n);
  assert.ok(names.size >= 8);
  for (const n of names) assert.match(n, /^(Probe|Beispiel|Demo) /, `not an obviously made-up name: ${n}`);
});

test("extractor: schema warnings (no schema number, newer schema) and no warning for the current one", () => {
  const base = makeHistory(1, { runs: 2, items: 2 });
  assert.deepEqual(parse(base).warnings, []);
  const old = { ...base };
  delete old.schemaVersion;
  assert.deepEqual(parse(old).warnings, [{ code: "OLD_SCHEMA" }]);
  assert.deepEqual(parse({ ...base, schemaVersion: SUPPORTED_SCHEMA + 1 }).warnings, [{ code: "NEWER_SCHEMA", schema: SUPPORTED_SCHEMA + 1 }]);
  // an old file without data says nothing about a schema
  assert.deepEqual(parse({ runs: {}, customRolls: {} }).warnings, []);
});

test("extractor: backupV1 and other tables of the file are not counted", () => {
  const hist = makeHistory(2, { runs: 3, items: 3 });
  const withBackup = { ...hist, backupV1: { runs: makeHistory(3, { runs: 9 }).runs, customRolls: makeHistory(3).customRolls, createdAt: 1, logins: 0 }, ledger: { x: { bet: 500 } } };
  const a = parse(hist).db;
  const b = parse(withBackup).db;
  assert.equal(b.runs.length, a.runs.length);
  assert.equal(b.customRolls.length, a.customRolls.length);
  assert.deepEqual(computeStats(b, { now: NOW }), computeStats(a, { now: NOW }));
});

test("extractor: money, bets and debts are never read", () => {
  const hist = makeHistory(4, { runs: 2, items: 2 });
  hist.customRolls[0].bet = 123456;
  hist.customRolls[0].opponent = "Betrag Gegner";
  hist.ledger = { "torben stein": { owed: 99999, note: "Schuld" } };
  const text = JSON.stringify(parse(hist).db);
  assert.ok(!/123456|99999|Betrag Gegner|Schuld|bet|ledger/i.test(text), "no money field in the normalized data");
});

test("extractor: lists as positional arrays, as numbered keys, and a table with a hole", () => {
  const positional = `ForeverRollDB = { runs = { { id = "a", char = "Koala Bär", items = { { id = "i1", outcome = "WON", itemID = 1, winner = "Koala Bär", participants = { { name = "Koala Bär", rollType = "NEED", rollValue = 5 } } } } } }, customRolls = {} }`;
  const keyed = `ForeverRollDB = { ["runs"] = { [1] = { ["id"] = "a", ["char"] = "Koala Bär", ["items"] = { [1] = { ["id"] = "i1", ["outcome"] = "WON", ["itemID"] = 1, ["winner"] = "Koala Bär", ["participants"] = { [1] = { ["name"] = "Koala Bär", ["rollType"] = "NEED", ["rollValue"] = 5 } } } } } }, ["customRolls"] = {} }`;
  for (const src of [positional, keyed]) {
    const { db } = parseForeverRollLua(src);
    assert.equal(db.runs.length, 1);
    assert.equal(db.runs[0].items[0].participants[0].rollValue, 5);
    assert.equal(computeStats(db, { now: NOW }).loot.wins, 1);
  }
  // like ipairs: a list ends at the first hole
  const hole = parseForeverRollLua(`ForeverRollDB = { runs = { [1] = { id = "a", items = {} }, [3] = { id = "c", items = {} } } }`).db;
  assert.equal(hole.runs.length, 1);
});

test("extractor: wrong file (AH file in the loot cockpit and the other way round)", () => {
  const ah = `ForeverAHProfitDB = { ["items"] = { [17031] = { ["name"] = "Rune", ["minBuyout"] = 110 } }, ["vendorBuy"] = {} }`;
  assert.equal(code(() => parseForeverRollLua(ah)), "AH_FILE");
  assert.equal(code(() => parseForeverRollLua("ForeverAHProfitDB = { broken")), "AH_FILE", "even a cut-off AH file is recognised");
  assert.equal(code(() => parseForeverRollLua(`SomethingElse = { a = 1 }`)), "NO_DB");
  assert.equal(code(() => parseForeverRollLua(`ForeverRollDB = 5`)), "BAD_DB");
  assert.equal(code(() => parseForeverRollLua(`ForeverRollDB = { 1, 2, 3 }`)), "BAD_DB");
  // the AH cockpit says clearly where a ForeverRoll file belongs
  assert.throws(() => parseSavedVariablesLua(lua(makeHistory(1, { runs: 1, items: 1 }))), /Loot Cockpit.*loot\.html/s);
  // and still reads its own files
  assert.ok(parseSavedVariablesLua(ah).items.length >= 1);
});

test("extractor: empty, whitespace, comments only, binary and cut-off files give clear errors", () => {
  assert.equal(code(() => parseForeverRollLua("")), "EMPTY");
  assert.equal(code(() => parseForeverRollLua("   \n\t ")), "EMPTY");
  assert.equal(code(() => parseForeverRollLua(undefined)), "EMPTY");
  assert.equal(code(() => parseForeverRollLua("-- nothing here\n--[[ and nothing\nhere ]]")), "NO_DB");
  assert.equal(code(() => parseForeverRollLua("\u0000\u0001\u0002 binary �")), "PARSE");
  const full = buildDemoLua(1_800_000_000);
  let cutOffs = 0;
  for (const frac of [0.02, 0.1, 0.33, 0.5, 0.77, 0.95, 0.999]) {
    const c = code(() => parseForeverRollLua(full.slice(0, Math.floor(full.length * frac))));
    assert.ok(c === "PARSE" || c === "NO_DB" || c === null, `cut at ${frac}: ${c}`);
    if (c === "PARSE") cutOffs += 1;
  }
  assert.ok(cutOffs >= 5, "most cut-off files are reported as damaged");
  assert.equal(code(() => parseForeverRollLua(`ForeverRollDB = { runs = { { id = "x" `)), "PARSE");
  assert.equal(code(() => parseForeverRollLua(`ForeverRollDB = { name = "unterminated }`)), "PARSE");
  assert.equal(code(() => parseForeverRollLua(`ForeverRollDB = { a = --[[ never closed`)), "PARSE");
});

test("extractor: size limit, deep nesting", () => {
  assert.equal(code(() => parseForeverRollLua("ForeverRollDB = {}", { maxBytes: 5 })), "TOO_LARGE");
  assert.equal(code(() => parseForeverRollLua(`ForeverRollDB = { x = "${"a".repeat(MAX_FILE_BYTES)}" }`)), "TOO_LARGE");
  assert.equal(code(() => parseForeverRollLua(`ForeverRollDB = ${"{".repeat(200000)}${"}".repeat(200000)}`)), "PARSE");
});

test("extractor: garbage values never become NaN, undefined or an exception", () => {
  const src = `ForeverRollDB = {
    schemaVersion = "two",
    runs = { 5, "x", true, { items = 7, instanceID = "abc", startedAt = {} },
      { char = 12, items = { 3, { participants = 3, outcome = 9, itemID = "x", timestamp = "soon", quality = {} },
        { outcome = "WON", winner = {}, participants = { { name = {}, rollType = 7, rollValue = "high" }, "str" }, itemName = 5, itemLink = {} } } } },
    customRolls = { false, { rolls = 4, kind = 5 }, { kind = "DEATHROLL", finished = true, winner = "A B", loser = "C D", rolls = { { player = 1, value = "x" } } } } }`;
  const { db } = parseForeverRollLua(src);
  const ctx = ctxFor(db, "en");
  const views = allViews(db, ctx);
  for (const [name, html] of Object.entries(views)) assertSafeMarkup(html, name);
  const s = computeStats(db, { now: NOW });
  for (const v of [...Object.values(s.loot).filter((x) => typeof x === "number"), ...Object.values(s.custom).filter((x) => typeof x === "number")]) assert.ok(Number.isFinite(v));
});

test("extractor: `__proto__`, `constructor` and friends in the file change nothing", () => {
  const evil = `ForeverRollDB = {
    ["__proto__"] = { ["polluted"] = "top" },
    ["constructor"] = { ["prototype"] = { ["polluted"] = "ctor" } },
    ["runs"] = { { ["__proto__"] = { ["polluted"] = "run" }, ["id"] = "r", ["char"] = "Koala Bär", ["instanceName"] = "Evil",
      ["constructor"] = "x", ["toString"] = "y", ["hasOwnProperty"] = "z",
      ["items"] = { { ["__proto__"] = { ["polluted"] = "item", ["outcome"] = "WON" }, ["outcome"] = "ALL_PASSED", ["itemID"] = 7,
        ["participants"] = { { ["__proto__"] = { ["name"] = "Koala Bär", ["rollType"] = "NEED" }, ["name"] = "Torben Stein" } } } } } },
    ["customRolls"] = { { ["__proto__"] = { ["kind"] = "DEATHROLL" }, ["rolls"] = { ["__proto__"] = { ["x"] = 1 } } } },
  }
  __proto__ = { polluted = "global" }`;
  const before = Object.getOwnPropertyNames(Object.prototype).sort();
  const { db } = parseForeverRollLua(evil);
  assert.equal(({}).polluted, undefined);
  assert.equal(Object.prototype.polluted, undefined);
  assert.deepEqual(Object.getOwnPropertyNames(Object.prototype).sort(), before);
  assert.equal(db.runs.length, 1);
  assert.equal(db.runs[0].items[0].outcome, "ALL_PASSED", "a __proto__ key does not lend its values to the entry");
  assert.equal(db.runs[0].items[0].participants[0].name, "Torben Stein");
  assert.equal(db.customRolls[0].kind, undefined);
  assert.equal(Object.getPrototypeOf(db), Object.prototype);
  for (const html of Object.values(allViews(db, ctxFor(db, "en", { anonymize: false })))) assertSafeMarkup(html);
  // the table parser itself (also used by the AH cockpit): the key is an ordinary own key now
  const g = parseLuaTokens(tokenizeLua(`A = { ["__proto__"] = { polluted = 1 }, b = 2 }`));
  assert.equal(Object.getPrototypeOf(g.A), Object.prototype);
  assert.equal(g.A.polluted, undefined);
  assert.equal(Object.hasOwn(g.A, "__proto__"), true);
  assert.equal(g.A.b, 2);
  assert.equal(({}).polluted, undefined);
  // and the AH extractor on a file with the same trick
  const ah = parseSavedVariablesLua(`ForeverAHProfitDB = { ["__proto__"] = { ["polluted"] = true }, ["items"] = { [17031] = { ["name"] = "Rune of Teleportation" } } }`);
  assert.equal(({}).polluted, undefined);
  assert.equal(ah.items[0].itemID, 17031);
});

test("cleanText: colour codes, links, textures, control and bidi characters, length", () => {
  assert.equal(cleanText("|cff1eff00|Hitem:123::::::::60:::::::|h[Schwert]|h|r"), "Schwert");
  assert.equal(cleanText("|cnIQ4:|Hitem:123|h[Epic Thing]|h|r"), "Epic Thing");
  assert.equal(cleanText("|cff00ccffHallo|r Welt"), "Hallo Welt");
  assert.equal(cleanText("|TInterface\\Icons\\X:16|t Item"), "Item");
  assert.equal(cleanText("a\u0007b‮c​d\nx"), "a b c d x");
  assert.equal(cleanText("|cff12"), "");
  assert.equal(cleanText(5), "");
  assert.equal(cleanText(null), "");
  assert.ok(cleanText("x".repeat(500)).length <= 100);
  assert.equal(cleanText("<b>fett</b>"), "<b>fett</b>", "markup is escaped at output, not guessed at here");
  const { db } = parseForeverRollLua(`ForeverRollDB = { runs = { { char = "|cff00ff00Koala Bär|r", instanceName = "|cffff0000Todesminen|r", items = { { outcome = "WON", itemID = 1, itemName = "|cnIQ3:|Hitem:1|h[Klinge]|h|r", boss = "|cff00ff00Boss|r", winner = "Koala Bär", participants = {} } } } } }`);
  assert.equal(db.runs[0].items[0].itemName, "Klinge");
  assert.equal(db.runs[0].items[0].boss, "Boss");
  assert.equal(db.runs[0].instanceName, "Todesminen");
  assert.equal(db.runs[0].char, "Koala Bär");
});

test("client detection: Forever (named colour, surnames) and Era (hex colour)", () => {
  assert.equal(parse(makeHistory(1, { client: "forever", runs: 3 })).db.client, "forever");
  assert.equal(parse(makeHistory(1, { client: "era", runs: 3 })).db.client, "era");
});

// ====================================================================================================================
// evaluation edge cases
// ====================================================================================================================
test("evaluation: empty database gives zeros, never NaN", () => {
  const { db } = parseForeverRollLua(`ForeverRollDB = { schemaVersion = 2, runs = {}, customRolls = {} }`);
  const s = computeStats(db, { now: NOW });
  assert.equal(s.loot.avg, 0);
  assert.equal(s.loot.luckPercent, null);
  assert.deepEqual(computeDrops(db).groups, []);
  assert.deepEqual(computeRivals(db).list, []);
  assert.deepEqual(computeLuckCurve(db), []);
  assert.deepEqual(listChars(db), []);
  for (const locale of ["de", "en"]) for (const [name, html] of Object.entries(allViews(db, ctxFor(db, locale)))) assertSafeMarkup(html, name);
});

test("evaluation: the surname separator and realm rules of the two clients", () => {
  const f = makeNameKeys("forever");
  const e = makeNameKeys("era");
  assert.equal(f.key("Koala-Bär"), "koala bär");
  assert.equal(f.key("KOALA Bär"), "koala bär");
  assert.equal(f.key("ÄRGER Bär"), "Ärger bär", "only ASCII letters are lower-cased, like the addon's lower()");
  assert.equal(e.key("Koala-Sunwell"), "koala");
  assert.equal(e.rivalKey("Torben", "Torben-Sunwell"), "torben-sunwell");
  assert.equal(e.rivalKey("Torben", "Torben"), "torben");
  assert.equal(f.rivalKey("Torben Stein", "Torben Stein-X"), "torben stein");
  assert.equal(f.isOwner(undefined, "Koala Bär"), false);
  assert.equal(f.isOwner("Koala Bär", ""), false);
});

test("evaluation: character and period filters", () => {
  const db = parse(makeHistory(5)).db;
  const all = computeStats(db, { now: NOW });
  const a = computeStats(db, { char: "Koala Bär", now: NOW });
  const b = computeStats(db, { char: "mira wald", now: NOW });
  assert.equal(a.loot.items + b.loot.items, all.loot.items);
  assert.ok(a.loot.wins > 0 && b.loot.wins > 0);
  const recent = computeStats(db, { days: 2, now: 800_000 });
  assert.ok(recent.loot.items > 0 && recent.loot.items < all.loot.items);
  assert.equal(computeStats(db, { days: 0, now: 800_000 }).loot.items, all.loot.items);
  assert.equal(computeStats(db, { char: "Niemand Bekannt", now: NOW }).loot.items, 0);
  // an unknown character: the drop table and the Deathroll record are empty, not everyone's
  assert.deepEqual(computeDrops(db, { char: "Niemand Bekannt" }).groups, []);
  assert.deepEqual(computeRivals(db, { char: "Niemand Bekannt" }).list, []);
  // period on the drop table and the curve follows the same rule as the statistics
  const d = computeDrops(db, { days: 2, now: 800_000 });
  const dAll = computeDrops(db, { now: 800_000 });
  assert.ok(d.groups.reduce((s, g) => s + g.drops, 0) < dAll.groups.reduce((s, g) => s + g.drops, 0));
  assert.equal(computeLuckCurve(db, { days: 2, now: 800_000 }).length, recent.loot.luckRolls);
});

test("evaluation: runs without a character are listed and never taken by a character filter", () => {
  const db = parse(makeHistory(7, { charless: true })).db;
  const un = countUnassigned(db);
  assert.ok(un.runs > 0 && un.customRolls > 0);
  assert.equal(computeStats(db, { now: NOW }).loot.unassignedItems > 0, true);
  for (const c of listChars(db)) {
    assert.ok(computeStats(db, { char: c, now: NOW }).loot.unassignedItems === 0, "a character filter never takes unassigned runs");
  }
  const html = renderNotices(ctxFor(db, "de"), [], un, SUPPORTED_SCHEMA);
  assert.match(html, /keinen Charakter/);
  assertSafeMarkup(html);
});

test("evaluation: drop table counts a roll and its loot line once; search keeps what a boss or instance name matches", () => {
  const src = `ForeverRollDB = { schemaVersion = 2, runs = { { id = "r", char = "Koala Bär", instanceID = 36, instanceName = "Todesminen", difficultyName = "", startedAt = 100, updatedAt = 900, items = {
    { id = "a", timestamp = 500, boss = "Rhahk'Zor", itemID = 5, itemName = "Schwert", quality = 4, outcome = "WON", winner = "Koala Bär", participants = { { name = "Koala Bär", rollType = "NEED", rollValue = 9 } } },
    { id = "b", timestamp = 530, boss = "Rhahk'Zor", itemID = 5, itemName = "Schwert", quality = 4, outcome = "DIRECT_LOOT", winner = "Koala Bär", count = 1, participants = {} },
    { id = "c", timestamp = 800, itemID = 6, itemName = "Ring", quality = 3, outcome = "DIRECT_LOOT", winner = "Mira Wald", count = 3, participants = {} } } } } }`;
  const db = parseForeverRollLua(src).db;
  const g = computeDrops(db).groups;
  assert.equal(g.length, 1);
  assert.equal(g[0].drops, 1 + 3, "the loot line next to the roll is the same drop");
  assert.equal(g[0].mine, 1);
  const labels = { openWorld: "W", unknownPlace: "U", bossNone: "N", direct: "D" };
  assert.equal(visibleDrops(g[0], "todes", labels).count, 2, "instance name keeps everything below");
  assert.equal(visibleDrops(g[0], "rhahk", labels).count, 1);
  assert.equal(visibleDrops(g[0], "RING", labels).count, 1, "case does not matter");
  assert.equal(visibleDrops(g[0], "zzz", labels).count, 0);
  assert.equal(visibleDrops(g[0], "", labels).count, 2);
});

// ====================================================================================================================
// anonymization
// ====================================================================================================================
function allNames(db) {
  const names = new Set();
  const add = (n) => n && names.add(n);
  for (const r of db.runs) {
    add(r.char);
    for (const it of r.items) {
      add(it.winner);
      for (const p of it.participants) add(p.name);
    }
  }
  for (const c of db.customRolls) {
    add(c.char);
    add(c.winner);
    add(c.loser);
    for (const x of c.rolls) {
      add(x.player);
      add(x.full);
    }
  }
  return [...names];
}

for (const client of ["forever", "era"]) {
  for (const locale of ["de", "en"]) {
    test(`anonymization: no real name anywhere in the markup, in every view [${client}/${locale}]`, () => {
      const hist = makeHistory(21, { client, runs: 25, items: 6 });
      const { db } = parse(hist);
      const names = allNames(db);
      assert.ok(names.length >= 8);
      const ctx = ctxFor(db, locale, { anonymize: true });
      for (const filter of [{}, { char: client === "forever" ? "Koala Bär" : "Koala" }, { days: 2, now: 800_000 }]) {
        for (const [view, html] of Object.entries(allViews(db, ctx, filter))) {
          assertSafeMarkup(html, view);
          for (const n of names) {
            assert.ok(!html.toLowerCase().includes(n.toLowerCase()), `${view}: the name "${n}" is in the markup (tooltip, title, aria or text)`);
          }
        }
      }
      const rivals = renderRivals(computeRivals(db, { char: client === "forever" ? "Koala Bär" : "Koala", now: NOW }), ctx);
      assert.match(rivals, locale === "de" ? /Spieler \d+/ : /Player \d+/);
      // the same player has the same label in the chart, its tooltip, aria text and the table
      const label = rivals.match(locale === "de" ? /Spieler \d+/ : /Player \d+/)[0];
      assert.ok(rivals.split(label).length > 4, "label appears in text, tooltip, aria-label and table");
      // the character list of the page
      assert.ok(ctx.names.name(listChars(db)[0]).match(locale === "de" ? /^Eigener Charakter \d+$/ : /^Own character \d+$/));
    });
  }
}

test("anonymization: switching does not change numbers and keeps labels stable per player", () => {
  const { db } = parse(makeHistory(22, { runs: 20 }));
  const on = ctxFor(db, "en", { anonymize: true });
  const off = ctxFor(db, "en", { anonymize: false });
  const char = "Koala Bär";
  const rv = computeRivals(db, { char, now: NOW });
  const labels = rv.list.map((r) => on.names.name(r.name, r.key));
  assert.equal(new Set(labels).size, labels.length, "different players, different labels");
  assert.deepEqual(rv.list.map((r) => on.names.name(r.name, r.key)), labels, "asking again gives the same labels");
  // another filter, another call order: same player, same label
  const rvAll = computeRivals(db, { now: NOW });
  for (const r of rvAll.list) {
    const same = rv.list.find((x) => x.key === r.key);
    if (same) assert.equal(on.names.name(r.name, r.key), on.names.name(same.name, same.key));
  }
  // a name spelled differently is the same player
  assert.equal(on.names.name("TORBEN STEIN"), on.names.name("Torben Stein"));
  assert.equal(on.names.name("koala-bär"), on.names.name("Koala Bär"));
  // statistics do not depend on the switch (they never see a name)
  assert.deepEqual(computeStats(db, { now: NOW }), computeStats(db, { now: NOW }));
  assert.equal(off.names.name("Torben Stein"), "Torben Stein");
  assert.ok(on.names.name("Koala Bär").startsWith("Own character"));
  assert.ok(on.names.name("Niemand Bekannt").startsWith("Player"));
});

// ====================================================================================================================
// injection
// ====================================================================================================================
const PAYLOADS = [
  `"><img src=x onerror=alert(1)>`,
  `<script>alert(1)</script>`,
  `' onmouseover='alert(1)' x='`,
  `</text><script>alert(2)</script><text>`,
  `</title><svg onload=alert(3)>`,
  `&lt;b&gt;&amp;`,
  `javascript:alert(4)`,
  `</tspan></g></svg><iframe src=//evil.example>`,
  `"; alert(5); "`,
  "`$" + "{alert(6)}`",
];

test("injection: payloads in every text field of the file never become markup, tooltips or attributes (both languages, names shown and hidden)", () => {
  for (const [i, p] of PAYLOADS.entries()) {
    const hist = makeHistory(30 + i, { runs: 4, items: 5 });
    const me = `Koala ${p}`;
    const opp = `Gegner ${p}`;
    for (const run of hist.runs) {
      run.char = me;
      run.instanceName = `Ort ${p}`;
      run.difficultyName = `Stufe ${p}`;
      run.instanceID = 40 + i; // same instance, several difficulties
      for (const it of run.items) {
        it.itemName = `Item ${p}`;
        it.boss = `Boss ${p}`;
        if (it.participants.length) it.participants[0].name = me;
        it.participants.push({ name: opp, rollType: "NEED", rollValue: 3 });
        it.outcome = it.outcome === "DIRECT_LOOT" ? "DIRECT_LOOT" : "WON";
        it.winner = me;
      }
    }
    for (const [k, cr] of hist.customRolls.entries()) {
      cr.char = me;
      cr.kind = k % 2 ? "DEATHROLL" : cr.kind;
      if (cr.kind === "DEATHROLL") {
        cr.finished = true;
        cr.aborted = undefined;
        cr.winner = k % 4 ? me : opp;
        cr.loser = k % 4 ? opp : me;
        cr.rolls = [{ player: me, value: 5, minVal: 1, maxVal: 1000, timestamp: 1 }, { player: opp, value: 4, minVal: 1, maxVal: 1000, timestamp: 2, full: `${opp}-Realm` }];
      }
    }
    const { db } = parse(hist);
    assert.ok(computeRivals(db, { now: NOW }).list.length >= 1, "payload opponent is in the record");
    for (const locale of ["de", "en"]) {
      for (const anonymize of [true, false]) {
        const ctx = ctxFor(db, locale, { anonymize });
        for (const [view, html] of Object.entries(allViews(db, ctx))) {
          assertSafeMarkup(html, `${view} payload ${i} ${locale} anon=${anonymize}`);
          assert.ok(!html.includes("<script") && !html.includes("<img") && !html.includes("<iframe"), `${view}: raw payload`);
          if (!anonymize && (view === "drops" || view === "rivals")) {
            assert.ok(html.includes(escapeHTML(cleanText(`Boss ${p}`))) || view === "rivals", `${view}: escaped payload text is shown, not dropped`);
          }
        }
        assertSafeMarkup(renderNotices(ctx, [{ code: "SKIPPED", n: 3 }], { runs: 1, customRolls: 2 }, 2));
      }
    }
  }
});

test("injection: escapeHTML handles quotes, angle brackets, ampersands and non-strings", () => {
  assert.equal(escapeHTML(`<a href="x" onclick='y'>&</a>`), "&lt;a href=&quot;x&quot; onclick=&#39;y&#39;&gt;&amp;&lt;/a&gt;");
  assert.equal(escapeHTML(5), "5");
  assert.equal(escapeHTML(undefined), "undefined");
});

// ====================================================================================================================
// honest presentation
// ====================================================================================================================
test("honesty: the drop table says what it is and uses no rate vocabulary, percentages or money", () => {
  const { db } = parse(makeHistory(40));
  for (const locale of ["de", "en"]) {
    const ctx = ctxFor(db, locale);
    const html = renderDropTable(computeDrops(db, { now: NOW }), { limit: 100000 }, ctx).html;
    const text = html.replace(/<[^>]*>/g, " ");
    assert.ok(!/%|prozent|percent|rate\b|droprate|chance|wahrscheinlich|probab|quote|odds|\bgold\b|silber|silver|einsatz|stake/i.test(text), `${locale}: ${text.match(/.{0,20}(%|rate|chance|quote|odds).{0,20}/i)?.[0]}`);
    assert.ok(text.includes(t("lootDropsNote")), "the observation note is shown");
    assert.ok(text.includes(t("lootDropsHeadSeen")));
  }
  const words = [LOOT_EN.lootDropsTitle, LOOT_EN.lootDropsNote, LOOT_EN.lootDropsSummary, LOOT_EN.lootDropsHeadSeen, LOOT_EN.lootDropsHeadMine, LOOT_DE.lootDropsTitle, LOOT_DE.lootDropsNote, LOOT_DE.lootDropsSummary, LOOT_DE.lootDropsHeadSeen, LOOT_DE.lootDropsHeadMine].join(" ");
  assert.ok(!/%|rate|chance|percent|prozent|wahrscheinlich|droprate/i.test(words));
});

test("honesty: no luck value below the addon's minimum number of rolls, and the page says so", () => {
  const few = parse(makeHistory(41, { runs: 1, items: 6 })).db;
  const many = parse(makeHistory(41, { runs: 40, items: 8 })).db;
  const char = "Koala Bär";
  const sFew = computeStats(few, { char, now: NOW });
  const sMany = computeStats(many, { char, now: NOW });
  assert.ok(sFew.loot.luckRolls < LUCK_MIN_ROLLS && sMany.loot.luckRolls >= LUCK_MIN_ROLLS);
  assert.equal(sFew.loot.luckPercent, null);
  assert.equal(typeof sMany.loot.luckPercent, "number");
  for (const locale of ["de", "en"]) {
    const ctx = ctxFor(few, locale);
    const ov = renderOverview(sFew, ctx);
    assert.ok(ov.includes(escapeHTML(t("lootOvLuckFew", { n: sFew.loot.luckRolls, min: LUCK_MIN_ROLLS }))), "says there are too few rolls");
    assert.ok(!/[+−-]\d+ %/.test(ov.replace(/<[^>]*>/g, " ")), "no percentage is claimed");
    assert.ok(renderLuckChart(computeLuckCurve(few, { char, now: NOW }), sFew, ctx).includes(escapeHTML(t("lootOvLuckFew", { n: sFew.loot.luckRolls, min: LUCK_MIN_ROLLS }))));
    const ov2 = renderOverview(sMany, ctxFor(many, locale));
    assert.match(ov2.replace(/<[^>]*>/g, " "), /[+−]?\d+ %/);
  }
});

test("honesty: the Deathroll view reads results only", () => {
  const { db } = parse(makeHistory(42));
  for (const locale of ["de", "en"]) {
    const html = renderRivals(computeRivals(db, { char: "Koala Bär", now: NOW }), ctxFor(db, locale));
    assert.ok(!/gold|silber|silver|\bbet\b|wette|schuld|debt/i.test(html.replace(/<[^>]*>/g, " ").replace(t("lootDrIntro"), "")));
  }
});

// ====================================================================================================================
// charts: accessibility and structure
// ====================================================================================================================
test("charts: roles, labels, axes, keyboard focus, text values, no colour-only encoding", () => {
  const { db } = parse(makeHistory(50, { runs: 25 }));
  for (const locale of ["de", "en"]) {
    const ctx = ctxFor(db, locale);
    const v = allViews(db, ctx, { char: "Koala Bär" });
    for (const view of ["luck", "rivals", "dist"]) {
      const html = v[view];
      assert.match(html, /<svg [^>]*role="img"[^>]*aria-label="[^"]{20,}"/, `${view}: svg has an accessible name`);
      assert.match(html, /<title>[^<]+<\/title>/);
      const marks = html.match(/<g class="loot-mark" tabindex="0" role="img" aria-label="[^"]+" data-tip="[^"]+"><title>[^<]+<\/title>/g) ?? [];
      assert.ok(marks.length >= 3, `${view}: focusable marks with a value`);
      for (const m of marks) assert.equal(m.match(/aria-label="([^"]+)"/)[1], m.match(/data-tip="([^"]+)"/)[1]);
      assert.match(html, /class="loot-axis-title"/, `${view}: axes are labelled`);
    }
    assert.match(v.luck, /stroke-dasharray|class="loot-line-exp"/);
    assert.ok(v.luck.includes('class="loot-dot-wins"') && v.luck.includes('class="loot-dot-exp"'), "two series differ by marker shape");
    assert.ok(v.luck.includes("<details") && v.luck.includes("<table"), "luck values as table");
    assert.ok(v.dist.includes("<details") && v.dist.includes("<table"), "distribution values as table");
    assert.ok(v.rivals.includes("<table"), "rival values as table");
    assert.ok(v.rivals.includes("fill=\"url(#lootHatch)\""), "losses are hatched, not only coloured");
    assert.equal((v.dist.match(/class="loot-value-text"/g) ?? []).length >= 10, true, "bar values are also printed");
    assert.match(v.dist, /class="loot-line-ref"/);
    assert.ok(v.luck.includes(escapeHTML(t("lootLuckAxisX"))) && v.luck.includes(escapeHTML(t("lootLuckAxisY"))));
  }
});

test("charts: one value axis per chart, width follows the container (375 px phone: no wider than the screen)", () => {
  const { db } = parse(makeHistory(51, { runs: 25 }));
  setLocale("en");
  for (const width of [343, 300, 640, 5000, undefined, NaN]) {
    const ctx = ctxFor(db, "en", { width });
    const w = Number(width) ? Math.max(300, Math.min(width, 820)) : 640;
    for (const html of Object.values(allViews(db, ctx, { char: "Koala Bär" }))) {
      for (const m of html.matchAll(/<svg class="loot-chart" viewBox="0 0 (\d+) (\d+)" width="(\d+)"/g)) {
        assert.equal(Number(m[1]), w);
        assert.equal(Number(m[3]), w);
        assert.ok(Number(m[1]) <= 820);
      }
    }
  }
  const css = read("styles/main.css");
  assert.match(css, /\.loot-chart \{[^}]*max-width: 100%/);
  assert.match(css, /\.loot-chart-wrap \{[^}]*overflow: hidden/);
  assert.match(css, /@media \(max-width: 480px\)/);
  assert.match(css, /\.loot-mark:focus/, "keyboard focus is visible");
});

test("charts: luck curve ends where the statistics end, distribution counts add up", () => {
  const { db } = parse(makeHistory(52, { runs: 30 }));
  const s = computeStats(db, { char: "Koala Bär", now: NOW });
  const curve = computeLuckCurve(db, { char: "Koala Bär", now: NOW });
  assert.equal(curve.at(-1).wins, s.loot.luckWins);
  assert.ok(Math.abs(curve.at(-1).expected - s.loot.luckExpected) < 1e-9);
  assert.equal(s.loot.buckets.reduce((a, b) => a + b, 0), s.loot.rollCount);
  for (let i = 1; i < curve.length; i += 1) {
    assert.ok(curve[i].t >= curve[i - 1].t && curve[i].wins >= curve[i - 1].wins && curve[i].expected >= curve[i - 1].expected);
  }
});

// ====================================================================================================================
// languages
// ====================================================================================================================
const KEY_RE = /\bloot[A-Z][A-Za-z0-9_]*\b/g;

test("i18n: German and English have the same keys, the same placeholders, no empty text", () => {
  const en = Object.keys(LOOT_EN).sort();
  const de = Object.keys(LOOT_DE).sort();
  assert.deepEqual(de, en);
  for (const k of en) {
    assert.ok(LOOT_EN[k].trim() && LOOT_DE[k].trim(), k);
    const ph = (s) => (s.match(/\{[a-z]+\}/gi) ?? []).sort().join(",");
    assert.equal(ph(LOOT_DE[k]), ph(LOOT_EN[k]), `placeholders of ${k}`);
  }
});

test("i18n: every key the page uses exists in both languages; every key is used", () => {
  const sources = ["js/lootApp.js", "js/lootView.js", "js/lootStats.js", "loot.html"].map(read).join("\n");
  const used = new Set();
  for (const m of sources.matchAll(/\b(?:t|ctx\.t)\(\s*['"`](loot[A-Za-z0-9]+)['"`]/g)) used.add(m[1]);
  for (const m of sources.matchAll(/data-i18n(?:-placeholder|-aria)?="(loot[A-Za-z0-9]+)"/g)) used.add(m[1]);
  for (const m of sources.matchAll(/`(lootWarn|lootErr)\$\{/g)) {
    for (const k of Object.keys(LOOT_EN)) if (k.startsWith(m[1])) used.add(k);
  }
  for (const k of used) {
    assert.ok(k in LOOT_EN && k in LOOT_DE, `missing key ${k}`);
  }
  const unused = Object.keys(LOOT_EN).filter((k) => !used.has(k));
  assert.deepEqual(unused, [], "keys nobody uses");
  assert.ok(KEY_RE);
});

test("i18n: German text has real umlauts, no transliterations", () => {
  const all = Object.values(LOOT_DE).join("\n");
  assert.match(all, /[äöüß]/);
  assert.doesNotMatch(all, /\b(fuer|ueber|Wuerfe|Wurfe|Gluecks|waehl|koenn|moecht|Loesch|Groess|Naechst|zaehl|laeuft|Uebersicht|Gegenueber|gegenueber|abgeschnitten.*\bae\b)/i);
  const same = Object.keys(LOOT_EN).filter((k) => LOOT_EN[k] === LOOT_DE[k]);
  assert.ok(same.length <= 8, `untranslated: ${same.join(", ")}`);
  for (const v of Object.values(LOOT_DE)) assert.ok(!/\bthe\b|\bwith\b|\byour\b/.test(v), `English in German text: ${v}`);
});

test("i18n: both languages render every view with the right language", () => {
  const { db } = parse(makeHistory(60, { runs: 12 }));
  const de = allViews(db, ctxFor(db, "de"), { char: "Koala Bär" });
  const en = allViews(db, ctxFor(db, "en"), { char: "Koala Bär" });
  assert.match(de.overview, /Überblick/);
  assert.match(en.overview, /Overview/);
  assert.match(de.luck, /Glückskurve|Gewinne gegen erwartete Gewinne/);
  assert.match(de.rivals, /Gegner/);
  assert.match(en.rivals, /Opponent/);
  assert.notEqual(de.dist, en.dist);
  // the AH page links to the loot cockpit in both languages
  assert.ok(LOCALES.en.navLootCockpit && LOCALES.de.navLootCockpit);
  assert.match(read("index.html"), /href="\.\/loot\.html"[^>]*data-i18n="navLootCockpit"/);
  setLocale("en");
  assert.equal(getLocale(), "en");
});

// ====================================================================================================================
// performance and long lists
// ====================================================================================================================
test("performance: 150 runs x 30 items x 5 participants are evaluated in well under a second (limit generous)", () => {
  const hist = makeHistory(70, { runs: 150, items: 30, participants: 5 });
  const text = lua(hist);
  const t0 = performance.now();
  const { db } = parseForeverRollLua(text);
  const tParse = performance.now() - t0;
  assert.ok(db.runs.length === 150 && db.runs.every((r) => r.items.length >= 30));
  const t1 = performance.now();
  const o = { now: NOW };
  const stats = computeStats(db, o);
  const curve = computeLuckCurve(db, o);
  const drops = computeDrops(db, o);
  const rivals = computeRivals(db, o);
  const names = createNameMapper(db, { anonymize: true, labels: { player: "P {n}", own: "O {n}" } });
  const tEval = performance.now() - t1;
  assert.ok(stats.loot.items > 3000);
  assert.ok(tEval < 3000, `evaluation took ${Math.round(tEval)} ms`);
  assert.ok(tParse < 20000, `parse took ${Math.round(tParse)} ms`);
  setLocale("en");
  const ctx = { t, locale: "en", width: 640, names };
  const t2 = performance.now();
  const first = renderDropTable(drops, { limit: DROPS_PAGE }, ctx);
  renderLuckChart(curve, stats, ctx);
  renderRivals(rivals, ctx);
  renderDistribution(stats, ctx);
  const tRender = performance.now() - t2;
  assert.ok(tRender < 3000, `render took ${Math.round(tRender)} ms`);
  // long lists are cut: one page of rows, with the way to more
  assert.ok(first.shown <= DROPS_PAGE && first.total > DROPS_PAGE);
  assert.ok((first.html.match(/<tr>/g) ?? []).length <= DROPS_PAGE + 20);
  assert.ok(first.html.includes("data-loot-more"));
  assert.ok(first.html.length < 400_000, `first page is ${first.html.length} bytes`);
  const all = renderDropTable(drops, { limit: first.total }, ctx);
  assert.equal(all.shown, all.total);
  assert.ok(!all.html.includes("data-loot-more"));
  // the luck chart draws a bounded number of marks however long the history is
  assert.ok((renderLuckChart(curve, stats, ctx).match(/class="loot-mark"/g) ?? []).length <= 24);
  assert.ok((renderRivals(rivals, ctx).match(/class="loot-mark"/g) ?? []).length <= 12);
  console.log(`# loot cockpit perf: parse ${Math.round(tParse)} ms, evaluate ${Math.round(tEval)} ms, render ${Math.round(tRender)} ms`);
});

// ====================================================================================================================
// the page itself: privacy
// ====================================================================================================================
test("page: nothing leaves the browser (no network API, no external URL, strict CSP), nothing is stored but display options", () => {
  const html = read("loot.html");
  const js = ["js/lootApp.js", "js/lootParser.js", "js/lootStats.js", "js/lootView.js", "js/lootDemo.js", "js/lootI18n.js"].map(read).join("\n");
  assert.match(html, /http-equiv="Content-Security-Policy"[^>]*default-src 'none'[^>]*connect-src 'none'/);
  assert.doesNotMatch(html, /<script[^>]*src="https?:/);
  assert.doesNotMatch(html, /<link[^>]*href="https?:/);
  assert.doesNotMatch(html + js, /https?:\/\/(?!localhost|127\.0\.0\.1)/);
  assert.doesNotMatch(js, /\b(fetch|XMLHttpRequest|sendBeacon|WebSocket|EventSource|importScripts)\b/);
  assert.doesNotMatch(js, /\beval\(|new Function|document\.write|insertAdjacentHTML|outerHTML/);
  assert.doesNotMatch(html, /\sstyle=|\son[a-z]+=/i, "no inline style or handlers (the CSP forbids them)");
  // import graph stays inside js/ (no CDN, no library)
  for (const m of js.matchAll(/from\s+'([^']+)'/g)) assert.match(m[1], /^\.\/[A-Za-z0-9]+\.js$/);
  // storage: only the options key, only view and period
  const storageCalls = [...js.matchAll(/localStorage\.(setItem|getItem)\(([^)]*)\)/g)].map((m) => m[2].split(",")[0].trim());
  assert.ok(storageCalls.every((k) => k === "OPTIONS_KEY"), `unexpected storage key: ${storageCalls}`);
  assert.match(js, /JSON\.stringify\(\{ tab: state\.tab, days: state\.days \}\)/);
  assert.match(js, /anonymize: true, \/\/ always starts on; never stored/);
  assert.ok(!/sessionStorage|indexedDB|document\.cookie|caches\./.test(js));
  // the file input never carries a name into the DOM as attribute value
  assert.match(js, /o\.value = String\(i\); \/\/ never the name/);
});

test("page: the server serves loot.html and its modules", async () => {
  const server = createStaticServer();
  await new Promise((r) => server.listen(0, "127.0.0.1", r));
  const port = server.address().port;
  const get = (p) =>
    new Promise((resolve, reject) => {
      http.get({ host: "127.0.0.1", port, path: p }, (res) => {
        let body = "";
        res.on("data", (d) => (body += d));
        res.on("end", () => resolve({ status: res.statusCode, type: res.headers["content-type"], body }));
      }).on("error", reject);
    });
  try {
    const page = await get("/loot.html");
    assert.equal(page.status, 200);
    assert.match(page.type, /text\/html/);
    assert.match(page.body, /lootApp\.js/);
    for (const f of ["lootApp", "lootParser", "lootStats", "lootView", "lootI18n", "lootDemo"]) {
      const r = await get(`/js/${f}.js`);
      assert.equal(r.status, 200, f);
      assert.match(r.type, /javascript/);
    }
  } finally {
    await new Promise((r) => server.close(r));
  }
});

test("page: every data-i18n key of loot.html exists, ids used by the script exist, tabs and panel are wired", () => {
  const html = read("loot.html");
  const app = read("js/lootApp.js");
  for (const m of html.matchAll(/id="([A-Za-z]+)"/g)) assert.ok(m[1]);
  for (const m of app.matchAll(/\$\('([A-Za-z]+)'\)/g)) assert.ok(html.includes(`id="${m[1]}"`), `id ${m[1]} missing in loot.html`);
  for (const m of html.matchAll(/data-i18n(?:-placeholder|-aria)?="([A-Za-z]+)"/g)) {
    assert.ok(m[1] in LOCALES.en && m[1] in LOCALES.de, `i18n key ${m[1]}`);
  }
  for (const tab of ["overview", "luck", "drops", "deathroll", "dist"]) assert.match(html, new RegExp(`data-tab="${tab}"`));
  assert.match(html, /role="tablist"/);
  assert.match(html, /role="tabpanel"/);
  assert.match(html, /<input id="lootAnonymize" type="checkbox" checked/, "anonymize is on by default");
  assert.match(html, /href="\.\/index\.html"/);
  assert.match(html, /accept="\.lua,\.txt"/);
});
