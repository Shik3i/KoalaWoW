// ForeverRoll: defects found while reviewing the UI package. Each test failed before its fix.
import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import { matrix, ME } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);
const PRE = "Party(4) Fire('GROUP_ROSTER_UPDATE')";

const WIN = `
  local function win(r, v)
    local link = ItemLink(r)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, v, link, PNAME))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_YOU_WON, LOOTHISTORY_ID, link))
  end`;

// the die is hidden in the slim rows, its OnUpdate never runs there
matrix("slim rows show the result of a won roll at once", (env) => {
  env.login();
  env.run(PRE);
  env.run(`${WIN}
    ADDON:GetConfig().maxVisibleCards = 14 ADDON:GetConfig().autoHideSeconds = 0
    local t = {} for i = 1, 14 do t[i] = StartRoll("Slim" .. i) end Pass(1)
    CK("slim rows", ADDON.RollStageUI.condensed, true)
    win(t[3], 77) Pass(4)
    local c = CardOf(t[3])
    CK("nothing held back", c.deferResult and true or false, false)
    CK("no pending text", (c.subText._t or ""):find(ADDON:L("ROLL_PENDING"), 1, true), nil)
  `);
  noFails(env);
});

matrix("a die that is rolling when the stage switches to slim rows does not hold its result back", (env) => {
  env.login();
  env.run(PRE);
  env.run(`${WIN}
    ADDON:GetConfig().maxVisibleCards = 14 ADDON:GetConfig().autoHideSeconds = 0
    local r = StartRoll("First") Pass(0.5) win(r, 77) Pass(0.1)
    CK("still rolling", CardOf(r).deferResult, true)
    for i = 1, 13 do StartRoll("More" .. i) end Pass(3)
    CK("slim rows", ADDON.RollStageUI.condensed, true)
    CK("nothing held back", CardOf(r).deferResult and true or false, false)
  `);
  noFails(env);
});

// a hidden parent stops the animation, OnFinished never comes
matrix("a card that fades out while the stage gets hidden in combat does not come back as a ghost", (env) => {
  env.login();
  env.run(PRE);
  env.run(`${WIN}
    local S, cfg = ADDON.RollStageUI, ADDON:GetConfig()
    cfg.hideInCombat = true
    local r = StartRoll("Ghost") Pass(0.5) win(r, 50) Pass(3)
    local c = CardOf(r)
    COMBAT = true Fire("PLAYER_REGEN_DISABLED")
    S:DismissCard(c.session.id)
    CK("stage hidden", S.anchor:IsShown(), false)
    Pass(2) COMBAT = false Fire("PLAYER_REGEN_ENABLED") Pass(1)
    CK("card released", c.inUse and true or false, false) CK("card hidden", c:IsShown(), false)
    -- combat starts in the middle of the fade
    r = StartRoll("Ghost2") Pass(0.5) win(r, 50) Pass(3)
    c = CardOf(r) S:DismissCard(c.session.id) Pass(0.1) CK("fading", c.fadingOut, true)
    COMBAT = true Fire("PLAYER_REGEN_DISABLED") CK("stage hidden again", S.anchor:IsShown(), false)
    Pass(2) COMBAT = false Fire("PLAYER_REGEN_ENABLED") Pass(1)
    CK("released after the fade", c.inUse and true or false, false) CK("hidden after the fade", c:IsShown(), false)
  `);
  noFails(env);
});

// the index is first built after the entry was saved, then late data arrive
matrix("the seen/rolled/won counter counts a roll once when late data follow", (env) => {
  env.login();
  env.run(PRE);
  env.run(`${WIN}
    -- saving the new run drops the oldest one and with it the index, right before the entry is counted
    ForeverRollDB.runs = { { id = "old", instanceID = 99, instanceName = "Old", startedAt = 1, updatedAt = 1, roster = {}, items = { { id = "o", itemID = 1, itemLink = "[O]", outcome = "WON", participants = {} } } } }
    ADDON:GetConfig().maxRuns = 1
    local r = StartRoll("Count", { id = 4711 }) Pass(0.5)
    win(r, 60)
    CK("built", ADDON.History:GetItemStat(4711).seen, 1)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 12, ItemLink(r), "Mira Wald"))
    local s = ADDON.History:GetItemStat(4711)
    CK("seen once", s.seen, 1) CK("rolled once", s.rolled, 1) CK("won once", s.won, 1)
  `);
  noFails(env);
});

matrix("a double click on Need does not count as the confirmation of a bind-on-pickup roll", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    ADDON:GetConfig().autoConfirmBoP = true
    local r = StartRoll("BoP", { bop = true }) Pass(0.5)
    local b = CardOf(r).btnNeed ROLLED = nil
    b._s.OnClick(b) Pass(0.1) b._s.OnClick(b)
    CK("double click ignored", ROLLED, nil)
    Pass(0.5) b._s.OnClick(b)
    CK("second, deliberate click rolls", ROLLED and ROLLED[2], 1)
  `);
  noFails(env);
});

matrix("a stage drag ends when the dragged card disappears", (env) => {
  env.login();
  env.run(PRE);
  env.run(`${WIN}
    local S = ADDON.RollStageUI
    local r = StartRoll("Drag") Pass(0.5) win(r, 50) Pass(3)
    local c = CardOf(r)
    IsAltKeyDown = function() return true end
    c._s.OnDragStart(c) CK("dragging", S.anchor.dragging, true)
    S:DismissCard(c.session.id) Pass(1)
    CK("drag over", S.anchor.dragging, nil)
  `);
  noFails(env);
});

matrix("options: the pass-all switch has a default, the run value belongs to the recording character", (env) => {
  env.login();
  env.run(`
    CK("default", ADDON:GetConfig().showPassAllButton, true)
    ForeverAHProfit_GetPrice = function() return 10000, time() end
    local function run(char, winner) return { char = char, items = { { itemID = 5, outcome = "WON", winner = winner, count = 1 } } } end
    local sum = ADDON.PriceSource:RunValue(run("Twink Wolf", "Twink Wolf")) CK("twink run", sum, 10000)
    sum = ADDON.PriceSource:RunValue(run("Twink Wolf", ${JSON.stringify(ME)})) CK("foreign win in a twink run", sum, 0)
  `);
  noFails(env);
});

test("ForeverAHProfit registers events that only one client knows through pcall", () => {
  const dir = new URL("../../addon/ForeverAHProfit/", import.meta.url);
  const known = ["era", "forever"].map((c) => new Set(JSON.parse(fs.readFileSync(new URL(`./fixtures/events.${c}.json`, import.meta.url), "utf8"))));
  for (const file of fs.readdirSync(dir).filter((f) => f.endsWith(".lua"))) {
    for (const [, event] of fs.readFileSync(new URL(file, dir), "utf8").matchAll(/:RegisterEvent\("([A-Z_]+)"\)/g)) {
      assert.ok(known.every((set) => set.has(event)), `${file}: ${event}`);
    }
  }
});

matrix("luck: shown from 20 rolls on, against the real chances", (env) => {
  env.login();
  env.run(`
    local function add(n, won)
      local items = {}
      for i = 1, n do items[i] = { id = "l" .. won .. i, itemLink = "[L]", outcome = "WON", winner = i <= won and PNAME or "Mira Wald",
        participants = { { name = PNAME, rollType = "NEED", rollValue = 50 }, { name = "Mira Wald", rollType = "NEED", rollValue = 40 }, { name = "Torben Stein", rollType = "GREED", rollValue = 99 } } } end
      ForeverRollDB.runs = { { id = "r", char = PNAME, instanceID = 1, instanceName = "A", startedAt = 1, updatedAt = 1, roster = {}, items = items } }
    end
    add(19, 10) CK("19 rolls are too few", ADDON.History:GetStats().luckPercent, nil)
    add(20, 15) local s = ADDON.History:GetStats()
    CK("expected", s.luckExpected, 10) CK("wins", s.luckWins, 15) CK("luck", math.floor(s.luckPercent + 0.5), 50)
  `);
  noFails(env);
});
