// ForeverRoll behavior tests: the real addon Lua files run in a Lua VM (fengari) on a WoW client mock.
// Matrix: 2 clients (Forever 1.60.x / Era 1.15.x) x 2 languages (enUS / deDE) wherever texts or client differences matter.
// FR_ADDON_DIR=<folder> runs the suite against another copy of the addon (e.g. an older revision, for counter-checks).
import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { CLIENTS, LOCALES, createWowEnv, fengariAvailable, loadGlobalStrings, SKIP_REASON } from "./helpers/wow-env.mjs";

const here = path.dirname(fileURLToPath(import.meta.url));
const skip = fengariAvailable ? false : SKIP_REASON;
const addonDir = process.env.FR_ADDON_DIR || undefined;

function withEnv(opts, fn) {
  const env = createWowEnv({ addonDir, ...opts });
  try {
    return fn(env);
  } finally {
    env.close();
  }
}

function matrix(name, fn, { blizzOrders = [false], clients = CLIENTS, locales = LOCALES } = {}) {
  for (const client of clients) {
    for (const locale of locales) {
      for (const blizzLast of blizzOrders) {
        const tag = blizzOrders.length > 1 ? `/${blizzLast ? "blizzard-last" : "blizzard-first"}` : "";
        test(`${name} [${client}/${locale}${tag}]`, { skip }, () => withEnv({ client, locale, blizzLast }, (env) => fn(env, { client, locale, blizzLast })));
      }
    }
  }
}

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);
const ME = "Koala Bär";
const MIRA = "Mira Wald";
const TORBEN = "Torben Stein";

// ---------------------------------------------------------------------------------------------------
// G1/B5/B6: invariant "every open roll has exactly one clickable frame" (Blizzard frame or card)
// ---------------------------------------------------------------------------------------------------
matrix(
  "invariant: every open loot roll has exactly one clickable frame",
  (env) => {
    env.login();
    env.run(`
      local A, S, RE = ADDON, ADDON.RollStageUI, ADDON.RollEngine
      local function cardFor(r) return CardsFor(r) end
      local start, X, done = StartRoll, CloseX, Chosen
      -- one roll: card only, layout flat
      local r = start() CK("card", cardFor(r), 1) CK("blizz muted", BlizzFor(r), 0) CK("flat", LAYOUTS[#LAYOUTS], 1)
      X(r) CK("X card gone", cardFor(r), 0) CK("X blizz usable", BlizzFor(r), 1)
      done(r) CK("gone", BlizzVisible(), 0)
      -- a reused frame is muted again for the next card
      r = start() CK("reuse card", cardFor(r), 1) CK("reuse muted", BlizzFor(r), 0) done(r) CK("after choice", BlizzVisible(), 0)
      -- six simultaneous rolls
      local t = {} for i = 1, 6 do t[i] = start() end
      for i = 1, 6 do CK("multi " .. i, cardFor(t[i]) + BlizzFor(t[i]), 1) CK("multi card " .. i, cardFor(t[i]), 1) end
      local before = #PRINTS X(t[6]) CK("X without free frame keeps the card", cardFor(t[6]), 1) CK("X message", #PRINTS, before + 1)
      X(t[2]) CK("X multi", BlizzFor(t[2]), 1) CK("others", BlizzVisible(), 1)
      done(t[1]) for i = 2, 6 do CK("after1 " .. i, cardFor(t[i]) + BlizzFor(t[i]), 1) end
      for i = 2, 6 do done(t[i]) for j = i + 1, 6 do CK("seq " .. i .. "/" .. j, cardFor(t[j]) + BlizzFor(t[j]), 1) end end
      CK("all closed", BlizzVisible(), 0)
      -- toggles
      local cfg = A:GetConfig()
      cfg.replaceBlizzardRollFrames = false A:ApplyBlizzardRollFrameVisibility() r = start() CK("off blizz", BlizzFor(r), 1) CK("off buttons", cardFor(r), 0)
      cfg.replaceBlizzardRollFrames = true A:ApplyBlizzardRollFrameVisibility() CK("on mid-roll any", (cardFor(r) + BlizzFor(r)) >= 1, true) done(r)
      r = start() cfg.replaceBlizzardRollFrames = false A:ApplyBlizzardRollFrameVisibility() CK("off mid-roll", BlizzFor(r), 1) done(r) cfg.replaceBlizzardRollFrames = true
      cfg.showItemRolls = false r = start() CK("items off", BlizzFor(r), 1) done(r) cfg.showItemRolls = true
      cfg.contextModes.WORLD = "BLIZZARD" r = start() CK("ctx", BlizzFor(r), 1) done(r) cfg.contextModes.WORLD = "FULL"
      cfg.enabled = false r = start() CK("disabled", BlizzFor(r), 1) done(r) cfg.enabled = true
      -- combat
      cfg.hideInCombat = true COMBAT = true Fire("PLAYER_REGEN_DISABLED") r = start() CK("combat", cardFor(r) + BlizzFor(r), 1) done(r) COMBAT = false Fire("PLAYER_REGEN_ENABLED")
      -- /reload: Blizzard reopens the roll, no card
      RID = RID + 1 ITEMS[RID] = { id = 9999, n = "R" } OpenBlizz(RID) CK("reload", BlizzFor(RID), 1) done(RID)
      -- a simulated card closes
      RE:SimulateItemRoll() local n = #S.activeCards local sim = S.activeCards[n] sim.closeBtn._s.OnClick(sim.closeBtn) CK("sim X", #S.activeCards, n - 1)
    `);
    noFails(env);
  },
  { blizzOrders: [false, true] },
);

// ---------------------------------------------------------------------------------------------------
// B1-B4: every loot line of both clients and both languages is understood
// ---------------------------------------------------------------------------------------------------
const part = (name, rollType = null, rollValue = null, isWinner = false) => ({ name, rollType, rollValue, isWinner });
const base = { settled: false, outcome: null, winner: null, winType: null, winRoll: null, localRolled: false, inferred: false };
const choice = (who, type) => ({ ...base, localRolled: who === ME, parts: [part(who, type)] });
const rolled = (type) => ({ ...base, parts: [part(MIRA, type, 84)] });
const won = (who, type) => ({ ...base, settled: true, outcome: "WON", winner: who, winType: type, winRoll: type ? 84 : null, localRolled: false, parts: [part(who, type, type ? 84 : null, true)] });
const WIN_TYPES = { NEED: "NEED", GREED: "GREED", DE: "DE" };

function parserCases(client) {
  const era = client === "era";
  const cases = [];
  const add = (key, order, expect) => cases.push({ key, order, expect });
  // selections
  add("LOOT_ROLL_NEED", ["P", "I"], choice(MIRA, "NEED"));
  add("LOOT_ROLL_GREED", ["P", "I"], choice(MIRA, "GREED"));
  add("LOOT_ROLL_DISENCHANT", ["P", "I"], choice(MIRA, "DE"));
  add("LOOT_ROLL_PASSED", ["P", "I"], choice(MIRA, "PASS"));
  add("LOOT_ROLL_PASSED_AUTO", ["P", "I"], choice(MIRA, "PASS"));
  add("LOOT_ROLL_PASSED_AUTO_FEMALE", ["P", "I"], choice(MIRA, "PASS"));
  add("LOOT_ROLL_NEED_SELF", ["I"], choice(ME, "NEED"));
  add("LOOT_ROLL_NEED_SELF_OFF_SPEC", ["I"], choice(ME, "NEED"));
  add("LOOT_ROLL_GREED_SELF", ["I"], choice(ME, "GREED"));
  add("LOOT_ROLL_DISENCHANT_SELF", ["I"], choice(ME, "DE"));
  add("LOOT_ROLL_PASSED_SELF", ["I"], choice(ME, "PASS"));
  add("LOOT_ROLL_PASSED_SELF_AUTO", ["I"], choice(ME, "PASS"));
  // everybody passed
  add("LOOT_ROLL_ALL_PASSED", ["I"], { ...base, settled: true, outcome: "ALL_PASSED" });
  // rolled numbers
  add("LOOT_ROLL_ROLLED_NEED", ["R", "I", "P"], rolled("NEED"));
  add("LOOT_ROLL_ROLLED_GREED", ["R", "I", "P"], rolled("GREED"));
  add("LOOT_ROLL_ROLLED_DE", ["R", "I", "P"], rolled("DE"));
  // plain winners
  add("LOOT_ROLL_WON", ["P", "I"], won(MIRA, null));
  add("LOOT_ROLL_YOU_WON", ["I"], won(ME, null));
  // winners with type and number: the argument order differs between the clients
  for (const [suffix, type] of [["NEED", "NEED"], ["GREED", "GREED"], ["DE", "DE"], ["NEED_OFF_SPEC", "NEED"]]) {
    const others = era && (suffix === "NEED" || suffix === "GREED") ? ["P", "I", "R"] : ["P", "R", "I"];
    const self = era && (suffix === "NEED" || suffix === "GREED") ? ["I", "R"] : ["R", "I"];
    add(`LOOT_ROLL_WON_NO_SPAM_${suffix}`, others, won(MIRA, type));
    add(`LOOT_ROLL_YOU_WON_NO_SPAM_${suffix}`, self, won(ME, type));
  }
  return cases;
}

for (const client of CLIENTS) {
  for (const locale of LOCALES) {
    test(`B1-B4: all loot lines are parsed with the right player, type, roll and winner [${client}/${locale}]`, { skip }, () => {
      const strings = loadGlobalStrings(client, locale);
      withEnv({ client, locale }, (env) => {
        env.login();
        env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
        const mismatches = [];
        let checked = 0;
        for (const { key, order, expect } of parserCases(client)) {
          if (!strings[key]) continue;
          checked++;
          const r = env.run(`return StartRoll("Parse_${key}")`);
          const args = [];
          if (strings[key].includes("lootHistory")) args.push("LOOTHISTORY_ID");
          for (const o of order) args.push({ P: JSON.stringify(MIRA), I: `ItemLink(${r})`, R: "84" }[o]);
          env.run(`Fire("CHAT_MSG_LOOT", Fmt(${key}, ${args.join(", ")}))`);
          const snap = env.run(`return Snap(${r})`);
          const got = { ...snap, parts: snap.parts };
          for (const f of Object.keys(expect).filter((k) => k !== "parts")) {
            if (JSON.stringify(got[f] ?? null) !== JSON.stringify(expect[f] ?? null)) mismatches.push(`${key}: ${f} = ${JSON.stringify(got[f])}, want ${JSON.stringify(expect[f])}`);
          }
          const norm = (ps) => JSON.stringify((ps || []).map((p) => [p.name, p.rollType ?? null, p.rollValue ?? null, p.isWinner]));
          if (norm(got.parts) !== norm(expect.parts)) mismatches.push(`${key}: participants ${norm(got.parts)}, want ${norm(expect.parts)}`);
        }
        assert.ok(checked >= 18, `only ${checked} loot lines exist in the fixtures`);
        assert.deepEqual(mismatches, []);
      });
    });
  }
}

matrix("B2: an own win is credited to the local player (sound, stats, no extra participant)", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') SOUNDS = {}");
  const r = env.run("return StartRoll('Mine')");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_YOU_WON, LOOTHISTORY_ID, ItemLink(${r})))`);
  const snap = env.run(`return Snap(${r})`);
  assert.equal(snap.winner, ME);
  assert.equal(snap.parts.length, 1, "no extra participant named Euch/You/Ihr");
  assert.ok(env.eval("SOUNDS[1] ~= nil"), "win sound played");
  assert.equal(env.eval("ADDON.History:GetStats().myWins"), 1);
  assert.equal(env.eval(`ADDON.RollStageUI:FindActiveCard(Session(${r}).id).session.winner`), ME);
});

matrix("B1: choices feed the party counters and a pass is counted", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  const r = env.run("return StartRoll('Passed')");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_PASSED, LOOTHISTORY_ID, ${JSON.stringify(MIRA)}, ItemLink(${r})))`);
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ALL_PASSED, LOOTHISTORY_ID, ItemLink(${r})))`);
  assert.equal(env.eval("ADDON.PartyTracker.members['mira wald'].pass"), 1);
  assert.equal(env.eval(`Session(${r}).outcome`), "ALL_PASSED");
  assert.equal(env.eval("ADDON.History:GetStats().totalItems"), 1);
});

// ---------------------------------------------------------------------------------------------------
// B3: off-spec wins, inferred results and their later correction
// ---------------------------------------------------------------------------------------------------
matrix("B3: an off-spec win settles immediately and is not inferred", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  const r = env.run("return StartRoll('Off')");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON_NO_SPAM_NEED_OFF_SPEC, LOOTHISTORY_ID, ${JSON.stringify(MIRA)}, 90, ItemLink(${r})))`);
  const snap = env.run(`return Snap(${r})`);
  assert.equal(snap.settled, true);
  assert.equal(snap.winRoll, 90);
  assert.equal(snap.winType, "NEED");
  assert.equal(snap.inferred, false);
});

matrix("B3: a guessed result is marked inferred and a later winner corrects an 'all passed' entry", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  const r = env.run("return StartRoll('Late')");
  env.advance(81); // fallback timer: no line seen -> guessed "all passed"
  assert.equal(env.eval(`Session(${r}).outcome`), "ALL_PASSED");
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].inferred"), true, "history entry carries inferred");
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 1);
  // the real winner line shows up late
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, ${JSON.stringify(MIRA)}, ItemLink(${r})))`);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 1, "corrected in place, no duplicate");
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].outcome"), "WON");
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].winner"), MIRA);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].inferred"), null, "no longer inferred");
  assert.equal(env.eval("ADDON.PartyTracker.members['mira wald'].wins"), 1);
});

matrix("B3: an inferred winner is replaced by the real one", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  const r = env.run("return StartRoll('Guess')");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_NEED, LOOTHISTORY_ID, ${JSON.stringify(TORBEN)}, ItemLink(${r})))`);
  env.advance(81);
  assert.equal(env.eval(`Session(${r}).winner`), TORBEN);
  assert.equal(env.eval(`Session(${r}).inferred`), true);
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, ${JSON.stringify(MIRA)}, ItemLink(${r})))`);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].winner"), MIRA);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].inferred"), null);
  const winners = env.run(`local o = {} for _, p in ipairs(Session(${r}).participants) do if p.isWinner then o[#o + 1] = p.name end end return o`);
  assert.deepEqual(winners, [MIRA]);
});

// ---------------------------------------------------------------------------------------------------
// B10, B11, G4: direct loot, quality, class, Compat layer
// ---------------------------------------------------------------------------------------------------
matrix("B10: direct epic loot is saved (item data uncached and cached) with quality, texture and class", (env) => {
  env.login();
  // uncached: quality only from the link color
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ITEM_SELF, Link(777, "EpicSword", "ffa335ee")))`);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 1);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].quality"), 4);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].winnerClass"), "DRUID");
  // cached: API wins, texture available
  env.run(`ITEMINFO[778] = { "RareHelm", 3, 133071 } Fire("CHAT_MSG_LOOT", Fmt(LOOT_ITEM_SELF, Link(778, "RareHelm", "ff0070dd")))`);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].quality"), 3);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].texture"), 133071);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].itemName"), "RareHelm");
  // the party counter follows the saved item
  assert.equal(env.eval("ADDON.PartyTracker.members['koala bär'].directLoot"), 2);
});

matrix("B10: direct loot of other players and stacks is parsed", (env) => {
  env.login();
  env.run("Party(2) Fire('GROUP_ROSTER_UPDATE')");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ITEM, ${JSON.stringify(MIRA)}, Link(780, "Blue", "ff0070dd")))`);
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ITEM_MULTIPLE, ${JSON.stringify(TORBEN)}, Link(781, "Stack", "ff1eff00"), 3))`);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 2);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].count"), 3);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].winner"), TORBEN);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[2].winnerClass"), "MAGE");
});

matrix("B11: gray items and won rolls do not inflate the direct-loot counter", (env) => {
  env.login();
  env.run("Party(2) Fire('GROUP_ROSTER_UPDATE')");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ITEM_SELF, Link(790, "Junk", "ff9d9d9d")))`);
  assert.equal(env.eval("#ForeverRollDB.runs"), 0, "gray loot is not saved (and no empty run is written)");
  assert.equal(env.eval("ADDON.PartyTracker.members['koala bär']"), null, "gray loot is not counted at all");
  // won roll, then the loot line of the same item
  const r = env.run("return StartRoll('Won')");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_YOU_WON, LOOTHISTORY_ID, ItemLink(${r})))`);
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ITEM_SELF, ItemLink(${r})))`);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 1);
  assert.equal(env.eval("ADDON.PartyTracker.members['koala bär'].directLoot"), 0);
  assert.equal(env.eval("ADDON.PartyTracker.members['koala bär'].wins"), 1);
});

matrix("B10: the class of the local player is known without a group (roster, simulators)", (env) => {
  env.login();
  assert.equal(env.eval("ADDON.History:FindClassInActiveRun(PNAME)"), "DRUID");
  assert.equal(env.eval("ADDON.History:GetActiveRun().roster['koala bär']"), "DRUID");
  env.run("ADDON.RollEngine:SimulateDeathroll()");
  assert.equal(env.eval("ADDON.RollStageUI.activeCards[1].session.rolls[1].classFile"), "DRUID");
});

matrix("G4: Compat reads item data and class without the 'F and F()' truncation", (env) => {
  env.login();
  env.run(`ITEMINFO[900] = { "Cached", 2, 4242 }`);
  const cached = env.run(`local n, q, t = ADDON:GetItemData(Link(900, "Cached", "ff1eff00")) return { n, q, t }`);
  assert.deepEqual(cached, ["Cached", 2, 4242]);
  const uncached = env.run(`local n, q, t = ADDON:GetItemData(Link(901, "Fresh", "ffa335ee")) return { n, q, t or false }`);
  assert.equal(uncached[0], "Fresh");
  assert.equal(uncached[1], 4);
  assert.equal(env.eval(`ADDON:GetUnitClassFile("player")`), "DRUID");
  assert.equal(env.eval(`ADDON.SafeRead(SECRET)`), null);
  assert.equal(env.eval(`ADDON.SafeRead("x")`), "x");
  assert.equal(env.eval(`select("#", ADDON:GetQualityColor(4))`), 3);
});

test("G4: no 'local a, b = F and F(...)' truncation pattern anywhere in the addon", () => {
  const dir = process.env.FR_ADDON_DIR || path.resolve(here, "../../addon/ForeverRoll");
  const offenders = [];
  for (const f of fs.readdirSync(dir).filter((n) => n.endsWith(".lua"))) {
    fs.readFileSync(path.join(dir, f), "utf8")
      .split(/\r?\n/)
      .forEach((line, i) => {
        if (/\blocal\s+[\w_]+\s*,\s*[\w_,\s]+=\s*[\w_.]+\s+and\s+[\w_.]+\s*\(/.test(line)) offenders.push(`${f}:${i + 1}: ${line.trim()}`);
      });
  }
  assert.deepEqual(offenders, []);
});

// ---------------------------------------------------------------------------------------------------
// B9: the stack does not slide away under the mouse
// ---------------------------------------------------------------------------------------------------
matrix(
  "B9: reflow pauses while the mouse is over the stage, new cards are never hidden or overlapping, click lock only for moved cards",
  (env) => {
    env.login();
    env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') ADDON:GetConfig().maxVisibleCards = 8");
    env.run(`
      local S = ADDON.RollStageUI
      local r1, r2, r3 = StartRoll("A"), StartRoll("B"), StartRoll("C")
      R1, R2, R3 = r1, r2, r3
      -- the player aims at card 3
      HOVER[CardOf(r3)] = true
      local top2, top3 = AbsTop(CardOf(r2)), AbsTop(CardOf(r3))
      -- card 1 is settled by someone else and fades away while the mouse is on the stage
      Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(r1)))
      Pass(13)
      CK("card 1 gone", CardOf(r1), nil)
      CK("card 2 did not move under the mouse", AbsTop(CardOf(r2)), top2)
      CK("card 3 did not move under the mouse", AbsTop(CardOf(r3)), top3)
      -- a new roll while the mouse is still there
      local r4 = StartRoll("D") R4 = r4
      CK("new open card visible", CardsFor(r4), 1)
      local cards = {}
      for _, c in ipairs(S.activeCards) do if c:IsShown() then cards[#cards + 1] = c end end
      for i = 1, #cards do for j = i + 1, #cards do
        local a, b = cards[i], cards[j]
        local overlap = AbsTop(a) > AbsTop(b) - b:GetHeight() and AbsTop(b) > AbsTop(a) - a:GetHeight()
        CK("cards " .. i .. "/" .. j .. " do not overlap", overlap, false)
      end end
      CK("card 3 still did not move", AbsTop(CardOf(r3)), top3)
      -- the mouse leaves: the stack closes up, moved cards are click-locked for a moment
      HOVER = {}
      Tick(0.25)
      local c2 = CardOf(r2)
      CK("gap closed", AbsTop(c2) > top2, true)
      ROLLED = nil
      c2.btnNeed._s.OnClick(c2.btnNeed)
      CK("moved card ignores a click right after the move", ROLLED, nil)
      Advance(0.3)
      c2.btnNeed._s.OnClick(c2.btnNeed)
      CK("moved card accepts clicks afterwards", ROLLED ~= nil and ROLLED[1], r2)
    `);
    noFails(env);
  },
);

matrix("B9: a card that did not move accepts clicks immediately", (env) => {
  env.login();
  env.run(`
    local r1, r2 = StartRoll("A"), StartRoll("B")
    local c1 = CardOf(r1)
    local r3 = StartRoll("C")  -- appended below, card 1 stays where it is
    ROLLED = nil
    c1.btnGreed._s.OnClick(c1.btnGreed)
    CK("unmoved card clickable", ROLLED ~= nil and ROLLED[1], r1)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// B12: a data update does not abort the running dice animation
// ---------------------------------------------------------------------------------------------------
matrix("B12: the own dice animation survives the burst of following loot lines", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  env.run(`
    local r = StartRoll("Burst") Chosen(r)
    local card = CardOf(r)
    local link = ItemLink(r)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 70, link, PNAME))
    CK("animating after own line", card.dice.scrambleActive, true)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 81, link, "Mira Wald"))
    CK("animating after the next player's line", card.dice.scrambleActive, true)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", link))
    CK("animating after a foreign win", card.dice.scrambleActive, true)
    Pass(3)
    CK("animation finished", card.dice.scrambleActive, false)
    CK("die shows the own roll", card.dice.numText._t, "70")
  `);
  noFails(env);
});

matrix("B12: after the animation the die shows the latest state (own win)", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  env.run(`
    local r = StartRoll("Winner") Chosen(r)
    local card = CardOf(r)
    local link = ItemLink(r)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 91, link, PNAME))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, PNAME, link))
    CK("still animating", card.dice.scrambleActive, true)
    Pass(3)
    CK("finished", card.dice.scrambleActive, false)
    CK("win value", card.dice.numText._t, "91")
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// B13, B25: deathroll detection
// ---------------------------------------------------------------------------------------------------
matrix("B13: a 100 on /roll 100 does not hijack the following group rolls", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') Advance(200) Roll('Mira Wald', 100) Roll('Torben Stein', 42) Roll(PNAME, 77)");
  const list = env.run(`local o = {} for _, x in ipairs(ForeverRollDB.customRolls) do local v = {} for _, y in ipairs(x.rolls) do v[#v + 1] = y.value end o[#o + 1] = { x.kind, v } end return o`);
  assert.equal(list.length, 1, JSON.stringify(list));
  assert.equal(list[0][0], "CUSTOM");
  assert.deepEqual(list[0][1], [100, 42, 77]);
});

matrix("B13: a real deathroll between two players starting at 100 is still tracked", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') Advance(200) Roll('Mira Wald', 73, 100) Roll('Torben Stein', 40, 73) Roll('Mira Wald', 1, 40)");
  const dr = env.run(`for _, x in ipairs(ForeverRollDB.customRolls) do if x.kind == "DEATHROLL" then local v = {} for _, y in ipairs(x.rolls) do v[#v + 1] = y.value end return { x.finished, x.loser, x.winner, v } end end`);
  assert.ok(dr, "a DEATHROLL entry exists");
  assert.deepEqual(dr, [true, MIRA, TORBEN, [73, 40, 1]]);
});

matrix("B13: only the two duelists continue a chain, never the same player twice", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') Advance(200) Roll('Mira Wald', 73, 100) Roll('Torben Stein', 40, 73) Roll('Lena Frost', 5, 40)");
  const dr = env.run(`for _, x in ipairs(ForeverRollDB.customRolls) do if x.kind == "DEATHROLL" then return #x.rolls end end`);
  assert.equal(dr, 2, "Lena's /roll 40 is a plain roll");
  env.run("Advance(200) Roll('Mira Wald', 73, 100) Roll('Mira Wald', 30, 73)");
  const chains = env.eval(`(function() local n = 0 for _, x in ipairs(ForeverRollDB.customRolls) do if x.kind == "DEATHROLL" and x.rolls[1].player == "Mira Wald" and #x.rolls > 1 and x.rolls[2].player == "Mira Wald" then n = n + 1 end end return n end)()`);
  assert.equal(chains, 0, "a player cannot answer her own roll");
});

matrix("B25: the opening roll of a deathroll is not counted twice", (env) => {
  env.login();
  // 1000 on /roll 1000: one natural max, no deathroll seed
  env.run("Advance(200) Roll(PNAME, 1000, 1000)");
  assert.equal(env.eval("ADDON.History:GetStats().crit100"), 1);
  // own opening roll of a 1-100 deathroll counts once for the average
  env.run("Advance(200) Roll(PNAME, 73, 100) Roll('Mira Wald', 40, 73) Roll(PNAME, 1, 40) Advance(200) Roll(PNAME, 50, 100)");
  const avg = env.eval("ADDON.History:GetStats().avgRoll");
  assert.equal(avg, (73 + 50) / 2);
});

// ---------------------------------------------------------------------------------------------------
// B14: abandoned deathroll ends
// ---------------------------------------------------------------------------------------------------
matrix("B14: a deathroll that stops is closed as aborted and its card goes away", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') Advance(200) Roll('Mira Wald', 600, 1000) Roll('Torben Stein', 200, 600)");
  const drCards = `local n = 0 for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.kind == "DEATHROLL" then n = n + 1 end end return n`;
  assert.equal(env.run(drCards), 1);
  env.advance(95);
  const dr = env.run(`for _, x in ipairs(ForeverRollDB.customRolls) do if x.kind == "DEATHROLL" then return { x.finished, x.aborted, x.winner == nil and "none" or x.winner, x.loser == nil and "none" or x.loser } end end`);
  assert.deepEqual(dr, [true, true, "none", "none"]);
  env.pass(14);
  assert.equal(env.run(drCards), 0);
});

// ---------------------------------------------------------------------------------------------------
// B18: boss assignment
// ---------------------------------------------------------------------------------------------------
matrix("B18: only a kill sets the boss, it expires and ends with the next fight", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE') INST = { true, "party", "Todesminen", 36 } Fire("ZONE_CHANGED_NEW_AREA")`);
  env.fire("ENCOUNTER_END", 1, "Vancleef", 1, 5, 0); // wipe
  assert.equal(env.eval("ADDON.History:GetCurrentBoss()"), null);
  env.fire("ENCOUNTER_END", 1, "Vancleef", 1, 5, 1); // kill
  assert.equal(env.eval("ADDON.History:GetCurrentBoss()"), "Vancleef");
  const r = env.run("return StartRoll('Drop')");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(${r})))`);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].boss"), "Vancleef");
  // trash after the next pull is not credited to the boss
  env.fire("PLAYER_REGEN_DISABLED");
  env.fire("PLAYER_REGEN_ENABLED");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ITEM, "Mira Wald", Link(1234, "TrashDrop", "ff0070dd")))`);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].boss"), null);
  // and a kill is forgotten after a few minutes
  env.fire("ENCOUNTER_END", 2, "Gilnid", 1, 5, 1);
  env.advance(200);
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ITEM, "Mira Wald", Link(1235, "ChestDrop", "ff0070dd")))`);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].boss"), null);
});

matrix("B18: the history names loot without a boss 'Trash / Chest' inside an instance", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE') INST = { true, "party", "Todesminen", 36 } Fire("ZONE_CHANGED_NEW_AREA")`);
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ITEM, "Mira Wald", Link(1236, "TrashDrop", "ff0070dd")))`);
  env.run("ADDON.HistoryUI:Toggle()");
  const meta = env.eval("ADDON.HistoryUI.rightRows[1].meta._t");
  assert.ok(meta.includes(env.eval(`ADDON:L("HIST_BOSS_UNKNOWN")`)), meta);
});

// ---------------------------------------------------------------------------------------------------
// B20, B21, B22, B23
// ---------------------------------------------------------------------------------------------------
matrix("B20: an own win always gets a card, even when the card was pushed out", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') ADDON:GetConfig().maxVisibleCards = 1");
  env.run(`
    local r1 = StartRoll("First") Chosen(r1)
    local r2 = StartRoll("Second")
    CK("card of roll 1 was pushed out", CardOf(r1), nil)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_YOU_WON, LOOTHISTORY_ID, ItemLink(r1)))
    CK("own win shows a card", CardOf(r1) ~= nil, true)
    CK("roll 2 still has its buttons", CardsFor(r2), 1)
  `);
  noFails(env);
});

matrix("B21: the history shows its rows right after the first Toggle", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE')`);
  const r = env.run("return StartRoll('Seen')");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(${r})))`);
  env.run("ADDON.HistoryUI:Toggle()");
  const shown = env.eval(`(function() local n = 0 for _, row in ipairs(ADDON.HistoryUI.leftRows) do if row:IsShown() then n = n + 1 end end return n end)()`);
  assert.equal(shown, env.eval("#ForeverRollDB.runs"));
  assert.ok(shown > 0);
  const right = env.eval(`(function() local n = 0 for _, row in ipairs(ADDON.HistoryUI.rightRows) do if row:IsShown() then n = n + 1 end end return n end)()`);
  assert.equal(right, 1);
  // closing and opening again also shows fresh data
  env.run("ADDON.HistoryUI:Toggle()");
  const r2 = env.run("return StartRoll('Second')");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(${r2})))`);
  env.run("ADDON.HistoryUI:Toggle()");
  const right2 = env.eval(`(function() local n = 0 for _, row in ipairs(ADDON.HistoryUI.rightRows) do if row:IsShown() then n = n + 1 end end return n end)()`);
  assert.equal(right2, 2);
});

matrix("B22: 'hide in combat' reacts to the combat event itself", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') ADDON:GetConfig().hideInCombat = true");
  const r = env.run("return StartRoll('Hidden')");
  env.run(`Chosen(${r}) Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(${r})))`);
  assert.equal(env.eval("ADDON.RollStageUI.anchor:IsShown()"), true);
  // InCombatLockdown() still reports false while PLAYER_REGEN_DISABLED fires
  env.run("COMBAT = false Fire('PLAYER_REGEN_DISABLED')");
  assert.equal(env.eval("ADDON.RollStageUI.anchor:IsShown()"), false);
  env.run("COMBAT = false Fire('PLAYER_REGEN_ENABLED')");
  assert.equal(env.eval("ADDON.RollStageUI.anchor:IsShown()"), true);
  // a roll that needs the player's choice keeps the stage visible
  env.run("Fire('PLAYER_REGEN_DISABLED')");
  const r2 = env.run("return StartRoll('Pending')");
  assert.equal(env.eval(`CardsFor(${r2})`), 1);
  assert.equal(env.eval("ADDON.RollStageUI.anchor:IsShown()"), true);
});

matrix("B23: the simulators leave history and statistics untouched", (env) => {
  env.login();
  const before = env.run("local s = ADDON.History:GetStats() return { s.totalItems, s.myWins, s.avgRoll, s.crit100, s.fail1, s.drWins, s.drLosses, #ForeverRollDB.customRolls, #ForeverRollDB.runs }");
  env.run("local RE = ADDON.RollEngine RE:SimulateItemRoll() RE:SimulateCustomRoll() RE:SimulateDeathroll() Advance(10)");
  const after = env.run("local s = ADDON.History:GetStats() return { s.totalItems, s.myWins, s.avgRoll, s.crit100, s.fail1, s.drWins, s.drLosses, #ForeverRollDB.customRolls, #ForeverRollDB.runs }");
  assert.deepEqual(after, before);
  const text = env.eval(`ADDON:L("HIST_NO_RUNS")`);
  assert.doesNotMatch(text, /imulat/, "the empty text must not invite to simulate");
});

// ---------------------------------------------------------------------------------------------------
// B24: BoP confirmation
// ---------------------------------------------------------------------------------------------------
matrix("B24: auto-confirm confirms and closes Blizzard's popup (disenchant event on Forever)", (env, { client }) => {
  env.login();
  env.run("ADDON:GetConfig().autoConfirmBoP = true");
  const r = env.run("return StartRoll('Bop', { bop = true })");
  env.fire("CONFIRM_LOOT_ROLL", r, 1);
  assert.deepEqual(env.eval("CONFIRMED[1]"), [r, 1]);
  assert.deepEqual(env.eval("POPUPHIDES[1]"), ["CONFIRM_LOOT_ROLL", r]);
  if (client === "forever") {
    env.fire("CONFIRM_DISENCHANT_ROLL", r, 3);
    assert.deepEqual(env.eval("CONFIRMED[2]"), [r, 3]);
  }
  // off: nothing is confirmed on the player's behalf
  env.run("ADDON:GetConfig().autoConfirmBoP = false CONFIRMED = {} POPUPHIDES = {}");
  env.fire("CONFIRM_LOOT_ROLL", r, 1);
  assert.deepEqual(env.eval("CONFIRMED"), []);
  assert.deepEqual(env.eval("POPUPHIDES"), []);
});

// ---------------------------------------------------------------------------------------------------
// B26, E9: sounds
// ---------------------------------------------------------------------------------------------------
matrix("B26/E9: strangers' 1s and 100s are silent by default, the own 1 uses an existing sound", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') GROUP = 40 RAID = true SOUNDS = {}");
  assert.equal(env.eval("ADDON:GetConfig().soundOwnOnly"), true);
  env.run("Roll('Fremder Raider', 1) Roll('Fremder Raider', 100)");
  assert.equal(env.eval("#SOUNDS"), 0, "no sound for other players' rolls");
  env.run("Advance(100) Roll(PNAME, 1)");
  assert.equal(env.eval("#SOUNDS"), 1);
  assert.equal(env.eval("SOUNDS[1]"), env.eval("SOUNDKIT.IG_QUEST_LOG_ABANDON_QUEST"));
  assert.notEqual(env.eval("SOUNDS[1]"), env.eval("SOUNDKIT.RAID_WARNING"), "never the raid warning");
  // switching the option off restores sounds for everybody
  env.run("ADDON:GetConfig().soundOwnOnly = false SOUNDS = {} Advance(100) Roll('Fremder Raider', 1)");
  assert.equal(env.eval("#SOUNDS"), 1);
});

matrix("E9: the option has a checkbox in both languages", (env) => {
  env.login();
  const has = env.eval(`(function() for _, c in ipairs((ADDON.ConfigUI:Initialize() or ADDON.ConfigUI).controls) do if c.key == "soundOwnOnly" then return true end end return false end)()`);
  assert.equal(has, true);
  for (const key of ["CFG_SOUND_OWN_ONLY", "CFG_SOUND_OWN_ONLY_TT"]) assert.notEqual(env.eval(`ADDON:L("${key}")`), key);
});

// ---------------------------------------------------------------------------------------------------
// B27: secret values and the order in SettleItemSession
// ---------------------------------------------------------------------------------------------------
matrix("B27: unreadable (secret) event values are ignored instead of throwing", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  env.run("local r = StartRoll('Sec')");
  for (const ev of ["CHAT_MSG_LOOT", "CHAT_MSG_SYSTEM"]) {
    assert.doesNotThrow(() => env.run(`Fire("${ev}", SECRET)`), ev);
  }
  assert.doesNotThrow(() => env.run(`Fire("ENCOUNTER_END", SECRET, SECRET, 1, 5, SECRET)`));
  assert.doesNotThrow(() => env.run(`Fire("START_LOOT_ROLL", SECRET, SECRET)`));
  assert.doesNotThrow(() => env.run(`Fire("CANCEL_LOOT_ROLL", SECRET)`));
  assert.doesNotThrow(() => env.run(`local u = UnitName UnitName = function(unit) if unit == "party1" then return SECRET end return u(unit) end Fire("GROUP_ROSTER_UPDATE")`));
  assert.equal(env.eval("#ForeverRollDB.customRolls"), 0);
});

matrix("B27: the card is updated before history and badges (an error there cannot strand the card)", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  const r = env.run("return StartRoll('Order')");
  env.run("ADDON.History.RecordItemRoll = function() error('history exploded') end");
  assert.throws(() => env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(${r})))`), /history exploded/);
  const sub = env.eval(`ADDON.RollStageUI:FindActiveCard(Session(${r}).id).subText._t`);
  assert.match(sub, /Mira/);
  assert.equal(env.eval(`Session(${r}).settled`), true);
});

// ---------------------------------------------------------------------------------------------------
// B28
// ---------------------------------------------------------------------------------------------------
matrix("B28: logging in does not rewrite the saved settings (alpha stays 0.94), real slider changes still apply", (env) => {
  env.login();
  assert.equal(env.eval("ADDON:GetConfig().alpha"), 0.94);
  env.run(`for _, c in ipairs((ADDON.ConfigUI:Initialize() or ADDON.ConfigUI).controls) do if c.key == "alpha" then c.widget:SetValue(0.7) end end`);
  assert.equal(Math.round(env.eval("ADDON:GetConfig().alpha") * 100), 70);
});

matrix("B28: texts - opacity wording, localized 'Off', rolls and BOOM", (env, { locale }) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') Advance(200)");
  const alpha = env.eval(`ADDON:L("CFG_ALPHA")`);
  assert.equal(alpha, locale === "deDE" ? "Deckkraft" : "Card Opacity");
  // 0 = off in the autohide slider
  const off = env.eval(`(function() for _, c in ipairs((ADDON.ConfigUI:Initialize() or ADDON.ConfigUI).controls) do if c.key == "autoHideSeconds" then return c.formatter(0) end end end)()`);
  assert.equal(off, locale === "deDE" ? "Aus" : "Off");
  // custom roll list says "N rolls" in the addon language
  env.run("Roll('Mira Wald', 50) Roll(PNAME, 60) ADDON.HistoryUI.activeTab = 'CUSTOM' ADDON.HistoryUI:Toggle()");
  const sub = env.eval("ADDON.HistoryUI.leftRows[1].sub._t");
  assert.match(sub, locale === "deDE" ? /2 Würfe/ : /2 rolls/);
  // BOOM tag on a deathroll that ends
  env.run("Advance(200) Roll('Mira Wald', 300, 1000) Roll(PNAME, 1, 300)");
  const lines = env.run(`local o = {} for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.kind == "DEATHROLL" then for _, l in ipairs(c.lines) do if l._t then o[#o + 1] = l._t end end end end return o`);
  assert.ok(lines.some((l) => l.includes(locale === "deDE" ? "BUMM" : "BOOM")), JSON.stringify(lines));
});

matrix("B28: an empty filter result is not reported as 'no runs recorded'", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  env.run("ADDON.HistoryUI:Toggle()");
  assert.equal(env.eval("ADDON.HistoryUI.emptyText._t"), env.eval(`ADDON:L("HIST_NO_RUNS")`), "nothing is recorded yet");
  const r = env.run("return StartRoll('Filter')");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(${r})))`);
  env.run("ADDON.HistoryUI.searchText = 'no such item' ADDON.HistoryUI:Refresh()");
  assert.equal(env.eval("ADDON.HistoryUI.emptyText._t"), env.eval(`ADDON:L("HIST_NO_MATCH")`));
  assert.notEqual(env.eval(`ADDON:L("HIST_NO_MATCH")`), env.eval(`ADDON:L("HIST_NO_RUNS")`));
});

matrix("B28: history rows grow with long participant lists", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  env.run(`
    local names = { "Mira Wald", "Torben Stein", "Lena Frost", "Joran Eich", "Anna Berg", "Kurt Fels", "Ida Moor", "Karl Stahl", "Sven Hain", "Olga Reh" }
    local r = StartRoll("Crowd")
    for i, n in ipairs(names) do Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 10 + i, ItemLink(r), n)) end
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Olga Reh", ItemLink(r)))
    local r2 = StartRoll("Solo")
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(r2)))
    ADDON.HistoryUI:Toggle()
  `);
  const crowd = env.eval("ADDON.HistoryUI.rightRows[2]:GetHeight()");
  const solo = env.eval("ADDON.HistoryUI.rightRows[1]:GetHeight()");
  assert.ok(crowd > solo, `crowd row ${crowd} must be taller than ${solo}`);
  const gap = env.eval("AbsTop(ADDON.HistoryUI.rightRows[1]) - AbsTop(ADDON.HistoryUI.rightRows[2])");
  assert.ok(gap >= solo, "rows do not overlap");
});

matrix("B28: one line per choice — four greed picks are one line, the winner and the player keep theirs", (env, { locale }) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  env.run(`
    local r = StartRoll("Crowd")
    local link = ItemLink(r)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_PASSED, LOOTHISTORY_ID, "Anna Berg", link))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_GREED, LOOTHISTORY_ID, 33, link, "Kurt Fels"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 12, link, "Mira Wald"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 77, link, "Torben Stein"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 41, link, "Lena Frost"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_GREED, LOOTHISTORY_ID, 90, link, "Joran Eich"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 55, link, PNAME))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Torben Stein", link))
    CR = r
  `);
  // the own die rolls first, the participant lines turn up when it has settled (D2)
  env.run("Pass(3)");
  const lines = env.run(`local o = {} for _, l in ipairs(CardOf(CR).lines) do if l:IsShown() then o[#o + 1] = l._t end end return o`);
  const text = JSON.stringify(lines);
  assert.match(lines[0], /Torben/, text);
  // the winner and the player himself keep their own line ...
  assert.ok(lines.some((l) => l.includes("Koala")), "the local player stays visible: " + text);
  // ... everybody else is one line per choice, with the count and the names
  assert.match(text, locale === "deDE" ? /Bedarf ×2/ : /Need ×2/, text);
  assert.match(text, locale === "deDE" ? /Gier ×2/ : /Greed ×2/, text);
  // seven participants but far fewer lines: that is the point of folding them
  assert.ok(lines.length <= 5, "seven picks, at most five lines: " + text);
});

matrix("B28: four greed picks are one line and the one who never picked is named", (env, { locale }) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  env.run(`
    local r = StartRoll("Dye")
    local link = ItemLink(r)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_GREED, LOOTHISTORY_ID, 61, link, "Mira Wald"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_GREED, LOOTHISTORY_ID, 22, link, "Lena Frost"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_GREED, LOOTHISTORY_ID, 14, link, "Joran Eich"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_GREED, LOOTHISTORY_ID, 90, link, "Torben Stein"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Torben Stein", link))
    DR = r
  `);
  env.run("Pass(3)");
  const lines = env.run(`local o = {} for _, l in ipairs(CardOf(DR).lines) do if l:IsShown() then o[#o + 1] = l._t end end return o`);
  const text = JSON.stringify(lines);
  // the winner has his own line
  assert.match(lines[0], /Torben/, text);
  // three more greed picks are one line with the count and the names, not three lines
  assert.match(text, locale === "deDE" ? /Gier ×3/ : /Greed ×3/, text);
  assert.ok(!text.includes('"Mira Wald, 61"'), "no line per pick: " + text);
  // and the player, who never picked, is named
  assert.match(text, locale === "deDE" ? /nicht gewürfelt: .*Koala/ : /did not roll: .*Koala/, text);
  // four picks plus one who did nothing: three lines, not five
  assert.ok(lines.length <= 3, "compact card: " + text);
});

matrix("B28: the party counters survive /reload within the same group", (env, { client, locale }) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  const r = env.run("return StartRoll('Keep')");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(${r})))`);
  assert.equal(env.eval("ADDON.PartyTracker.members['mira wald'].wins"), 1);
  const sv = env.dumpSavedVariables();
  withEnv({ client, locale, savedVariables: sv }, (env2) => {
    env2.login();
    env2.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
    assert.equal(env2.eval("ADDON.PartyTracker.members['mira wald'].wins"), 1, "counters restored");
  });
  // a different group starts fresh
  withEnv({ client, locale, savedVariables: sv }, (env3) => {
    env3.login();
    env3.run(`PARTY = { party1 = "Fremd Eins", party2 = "Fremd Zwei" } GROUP = 3 Fire('GROUP_ROSTER_UPDATE')`);
    assert.equal(env3.eval("ADDON.PartyTracker.members['mira wald']"), null);
  });
});

matrix("B28: dead state is gone (stats table, outcomeText, unused locale keys)", (env) => {
  env.login();
  assert.equal(env.eval("ForeverRollDB.stats"), null);
  assert.equal(env.eval("ADDON.RollStageUI.cardPool[1]"), null);
  env.run("local r = StartRoll('x')");
  assert.equal(env.eval("ADDON.RollStageUI.cardPool[1].outcomeText"), null);
});

test("B28: tie-break and unknown-boss texts are kept, dead locale keys are removed", () => {
  const dir = process.env.FR_ADDON_DIR || path.resolve(here, "../../addon/ForeverRoll");
  const loc = fs.readFileSync(path.join(dir, "Locales.lua"), "utf8");
  for (const key of ["ROLL_TIEBREAK", "HIST_BOSS_UNKNOWN"]) assert.match(loc, new RegExp(`^\\s*${key} =`, "m"));
  for (const key of ["ROLL_WAITING_PLAYERS", "HIST_SELECT_CUSTOM"]) assert.doesNotMatch(loc, new RegExp(`^\\s*${key} =`, "m"), `${key} is dead`);
});

test("Locales: every addon text key used in code exists in both languages, with real umlauts", () => {
  const dir = process.env.FR_ADDON_DIR || path.resolve(here, "../../addon/ForeverRoll");
  const src = fs.readdirSync(dir).filter((f) => f.endsWith(".lua") && f !== "Locales.lua").map((f) => fs.readFileSync(path.join(dir, f), "utf8")).join("\n");
  const loc = fs.readFileSync(path.join(dir, "Locales.lua"), "utf8");
  const [en, de] = loc.split(/\n\s*deDE = \{/);
  const keys = (block) => new Set([...block.matchAll(/^\s*([A-Z0-9_]+) = /gm)].map((m) => m[1]));
  const enKeys = keys(en);
  const deKeys = keys(de);
  const used = [...src.matchAll(/\bL\("([A-Z0-9_]+)"\s*[,)]/g)].map((m) => m[1]);
  assert.ok(used.length > 50);
  const missing = used.filter((k) => !enKeys.has(k) || !deKeys.has(k));
  assert.deepEqual([...new Set(missing)], []);
  assert.doesNotMatch(de, /\\u00|\\195|\\\d{3}/, "deDE must contain real umlauts, not escapes");
  assert.match(de, /[äöüÄÖÜß]/);
  assert.doesNotMatch(de, /\b(Zuruecksetzen|fuer|ueber|waehlen|Groesse)\b/);
});

// ---------------------------------------------------------------------------------------------------
// F12, F15
// ---------------------------------------------------------------------------------------------------
matrix("F12: /fr status reports mode, open rolls, Blizzard frames and loot addons", (env, { locale }) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') LOADED_ADDONS.ElvUI = true");
  const r = env.run("return StartRoll('Open')");
  env.run("PRINTS = {} SlashCmdList.FOREVERROLL('status')");
  const out = env.eval("PRINTS").join("\n");
  assert.match(out, /ElvUI/);
  assert.match(out, locale === "deDE" ? /Offene Würfe: 1/ : /Open rolls: 1/);
  assert.match(out, locale === "deDE" ? /stummgeschaltet: 1/ : /muted: 1/);
  assert.match(out, /Interface|1\.60\.1|1\.15\.9/);
  assert.ok(r > 0);
  env.run("PRINTS = {} LOADED_ADDONS = {} SlashCmdList.FOREVERROLL('status')");
  assert.doesNotMatch(env.eval("PRINTS").join("\n"), /ElvUI/);
});

matrix("F15: /fr help lists every command and alias", (env) => {
  env.login();
  env.run("PRINTS = {} SlashCmdList.FOREVERROLL('help')");
  const out = env.eval("PRINTS").join("\n");
  for (const word of ["hist", "log", "partyreset", "testdr", "status", "/froll", "/foreverroll", "/rolls"]) {
    assert.ok(out.includes(word), `help lacks ${word}:\n${out}`);
  }
  // every command named in the help really works
  for (const cmd of ["hist", "log", "partyreset", "testdr", "status"]) assert.doesNotThrow(() => env.run(`SlashCmdList.FOREVERROLL('${cmd}')`), cmd);
});
