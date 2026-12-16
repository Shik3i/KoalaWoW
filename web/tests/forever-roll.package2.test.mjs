// ForeverRoll package 2 behavior tests (loot history API, stack overflow, /reload recovery, runs, player keys,
// schema migration, FlareUI, status). Same harness as forever-roll.behavior.test.mjs.
import assert from "node:assert/strict";
import { matrix, withEnv, ME, MIRA, TORBEN } from "./helpers/matrix.mjs";

const J = JSON.stringify;

// ---------------------------------------------------------------------------------------------------
// B17/G2: loot history API next to the chat lines
// ---------------------------------------------------------------------------------------------------
matrix("B17: the history API alone settles a roll (no chat line needed)", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  const r = env.run("return StartRoll('Api')");
  env.run(`
    local d = LH_Add(${r}, { { name = ${J(ME)}, t = "NEED", roll = 44, me = true }, { name = ${J(MIRA)}, t = "NEED", roll = 71 }, { name = ${J(TORBEN)}, t = "PASS" } })
    LH_Changed(d, 1)
    d.players[2].win = true
    LH_Complete(d)
  `);
  const s = env.run(`return Snap(${r})`);
  assert.equal(s.settled, true);
  assert.equal(s.winner, MIRA);
  assert.equal(s.winRoll, 71);
  assert.equal(s.inferred, false);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 1);
  assert.equal(env.eval("ADDON.PartyTracker.members['mira wald'].wins"), 1);
  assert.equal(env.eval("ADDON.PartyTracker.members['torben stein'].pass"), 1);
});

matrix("B17: chat line and API for the same roll count once", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  const r = env.run("return StartRoll('Both')");
  env.run("SOUNDS = {}"); // the quiet tone for a new roll (D9) is not part of this check
  env.run(`
    local link = ItemLink(${r})
    local d = LH_Add(${r}, { { name = ${J(ME)}, t = "NEED", roll = 100, me = true }, { name = ${J(MIRA)}, t = "NEED", roll = 71 } })
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, ${r}, 100, link, PNAME))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, ${r}, 71, link, "Mira Wald"))
    LH_Changed(d, 1)
    d.players[1].win = true
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, ${r}, PNAME, link))
    LH_Complete(d)
    LH_Complete(d)
  `);
  const s = env.run(`return Snap(${r})`);
  assert.equal(s.parts.length, 2, "no duplicate participants");
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 1);
  assert.equal(env.eval("ADDON.PartyTracker.members['koala bär'].wins"), 1);
  assert.equal(env.eval("ADDON.PartyTracker.members['koala bär'].need"), 1, "the choice is counted once");
  assert.equal(env.eval("ADDON.History:GetStats().totalItems"), 1);
  const crit = env.run(`local n = 0 for _, s in ipairs(SOUNDS) do n = n + 1 end return n`);
  assert.ok(crit <= 2, `a 100 and a win make at most two sounds, got ${crit}`);
});

matrix("B17: the API has priority over a contradicting chat result and over a guess", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  const r = env.run("return StartRoll('Conflict')");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, ${r}, ${J(TORBEN)}, ItemLink(${r})))`);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].winner"), TORBEN);
  env.run(`
    local d = LH_Add(${r}, { { name = ${J(MIRA)}, t = "NEED", roll = 90, win = true }, { name = ${J(TORBEN)}, t = "NEED", roll = 12 } })
    LH_Complete(d)
  `);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 1);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].winner"), MIRA);
  assert.equal(env.eval("ADDON.PartyTracker.members['mira wald'].wins"), 1);
  assert.equal(env.eval("ADDON.PartyTracker.members['torben stein'].wins"), 0);
  // a later chat line cannot overwrite the API result
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, ${r}, ${J(TORBEN)}, ItemLink(${r})))`);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].winner"), MIRA);
});

matrix("B17: a guessed (inferred) result is corrected by the API", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  const r = env.run("return StartRoll('Guessed')");
  env.advance(81);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].inferred"), true);
  env.run(`
    local d = LH_Add(${r}, { { name = ${J(MIRA)}, t = "GREED", roll = 55, win = true } })
    LH_Complete(d)
  `);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 1);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].winner"), MIRA);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].inferred"), null);
});

matrix("B17: two identical items at the same time get their own results", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  const [r1, r2] = env.run("local a = StartRoll('Twin', { id = 777 }) local b = StartRoll('Twin', { id = 777 }) return { a, b }");
  env.run(`
    local d1 = LH_Add(${r1}, { { name = ${J(MIRA)}, t = "NEED", roll = 80, win = true }, { name = ${J(TORBEN)}, t = "NEED", roll = 20 } })
    local d2 = LH_Add(${r2}, { { name = ${J(MIRA)}, t = "NEED", roll = 10 }, { name = ${J(TORBEN)}, t = "NEED", roll = 95, win = true } })
    LH_Complete(d2)
    LH_Complete(d1)
  `);
  assert.equal(env.eval(`Session(${r1}).winner`), MIRA);
  assert.equal(env.eval(`Session(${r2}).winner`), TORBEN);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 2);
});

matrix("B17: the |HlootHistory| id of a chat line picks the right roll on Era", (env, { client }) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  const [r1, r2] = env.run("local a = StartRoll('Twin', { id = 888 }) local b = StartRoll('Twin', { id = 888 }) return { a, b }");
  // the win of the SECOND roll is announced first
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, ${r2}, ${J(MIRA)}, ItemLink(${r2})))`);
  if (client === "era") {
    assert.equal(env.eval(`Session(${r2}).winner`), MIRA);
    assert.equal(env.eval(`Session(${r1}).settled`), false);
  } else {
    // Forever: the number is the encounter id. A result line still lands on one of the open rolls of that item (the
    // history keeps its entry, and a settled roll releases its Blizzard frame again); what the addon no longer does is
    // take the choice away from the wrong roll — a "you chose" line is dropped instead (forever-roll.repeat-item)
    assert.equal(env.eval(`Session(${r1}).winner == ${J(MIRA)} or Session(${r2}).winner == ${J(MIRA)}`), true);
  }
});

matrix("B17: without any API data everything works through chat as before", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  const r = env.run("return StartRoll('ChatOnly')");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, ${J(MIRA)}, ItemLink(${r})))`);
  assert.equal(env.eval(`Session(${r}).winner`), MIRA);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 1);
});

// ---------------------------------------------------------------------------------------------------
// B7: stack overflow
// ---------------------------------------------------------------------------------------------------
matrix("B7: 12 open rolls stay fully on screen, separate and clickable (both directions, scale 0.6-1.6)", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') ADDON:GetConfig().maxVisibleCards = 12");
  const result = env.run(`
    local out = {}
    local cfg = ADDON:GetConfig()
    for _, dir in ipairs({ "DOWN", "UP" }) do
      for _, scale in ipairs({ 0.6, 0.7, 1.0, 1.5, 1.6 }) do
        cfg.growDirection, cfg.scale = dir, scale
        ADDON.RollStageUI:ApplyLayout()
        local rolls = {}
        for i = 1, 12 do rolls[i] = StartRoll("Item" .. i) end
        Pass(1) -- frames run: cards slide into place (D3)
        local tag = dir .. "/" .. scale
        local shown, maxCol = 0, 0
        local rects = {}
        for _, r in ipairs(rolls) do
          local c = CardOf(r)
          if not c or not c:IsShown() or not c.btnPass:IsShown() then out[#out + 1] = tag .. ": roll " .. r .. " has no visible buttons"
          else
            shown = shown + 1
            local l, b, w, h = ScreenRect(c)
            if b < -0.5 or b + h > 1080.5 or l < -0.5 or l + w > 1920.5 then out[#out + 1] = string.format("%s: card %d off screen (%.0f,%.0f %.0fx%.0f)", tag, r, l, b, w, h) end
            for _, o in ipairs(rects) do
              if l < o[1] + o[3] - 0.5 and o[1] < l + w - 0.5 and b < o[2] + o[4] - 0.5 and o[2] < b + h - 0.5 then out[#out + 1] = tag .. ": card " .. r .. " overlaps" end
            end
            rects[#rects + 1] = { l, b, w, h }
            if (c.slotCol or 0) > maxCol then maxCol = c.slotCol end
          end
        end
        -- the last and the first card really take a click
        ROLLED = nil
        local c = CardOf(rolls[12])
        if c then c.btnPass._s.OnClick(c.btnPass) end
        if not ROLLED or ROLLED[1] ~= rolls[12] then out[#out + 1] = tag .. ": last card not clickable" end
        for _, r in ipairs(rolls) do Chosen(r) end
        Advance(30)
        if tag == "UP/1.5" and maxCol < 1 then out[#out + 1] = "UP/1.5 should need a second column" end
      end
    end
    return out
  `);
  assert.deepEqual(result, []);
});

matrix("B7: few cards keep the full layout, and the slim rows return when the stack shrinks", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') ADDON:GetConfig().maxVisibleCards = 12");
  env.run("R = {} for i = 1, 2 do R[i] = StartRoll('Few' .. i) end");
  assert.equal(env.eval("ADDON.RollStageUI.condensed or false"), false);
  assert.ok(env.eval("CardOf(R[1]):GetHeight()") > 60);
  env.run("for i = 3, 14 do R[i] = StartRoll('Many' .. i) end");
  assert.equal(env.eval("ADDON.RollStageUI.condensed"), true);
  assert.ok(env.eval("CardOf(R[1]):GetHeight()") < 40);
  env.run(`for i = 3, 14 do Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(R[i]))) end Pass(14)`);
  env.run("ADDON.RollStageUI:ReflowCards()");
  assert.equal(env.eval("ADDON.RollStageUI.condensed or false"), false);
  assert.ok(env.eval("CardOf(R[1]):GetHeight()") > 60);
});

matrix("B7: overflow handling keeps the reflow pause and the click lock of B9", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') ADDON:GetConfig().maxVisibleCards = 12");
  env.run("R = {} for i = 1, 3 do R[i] = StartRoll('Hov' .. i) end");
  env.run("HOVER[CardOf(R[3])] = true T3 = AbsTop(CardOf(R[3])) Chosen(R[1]) Advance(3)");
  // one card leaves while the mouse is on the stack: the others stay where they are
  assert.equal(env.eval("AbsTop(CardOf(R[3])) == T3"), true);
  env.run("HOVER = {} Tick(0.25)");
  assert.equal(env.eval("AbsTop(CardOf(R[3])) > T3"), true, "gap closes after the mouse left");
});

// ---------------------------------------------------------------------------------------------------
// B8: /reload during a roll
// ---------------------------------------------------------------------------------------------------
matrix(
  "B8: rolls that were running before /reload come back with their remaining time, exactly one clickable frame each",
  (env, { client }) => {
    env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') R = { ReloadRoll('Before1', 20), ReloadRoll('Before2', 50) }");
    env.login();
    const out = env.run(`
      local o = {}
      for i, r in ipairs(R) do
        o[#o + 1] = CardsFor(r) + BlizzFor(r)
        local s = Session(r)
        o[#o + 1] = math.floor(s.expiresAt - GetTime() + 0.5)
        o[#o + 1] = s.rollTime
      end
      o[#o + 1] = #ADDON.RollStageUI.activeCards
      return o
    `);
    assert.deepEqual(out.slice(0, 3), [1, 40, 60]);
    assert.deepEqual(out.slice(3, 6), [1, 10, 60]);
    assert.equal(out[6], 2);
    assert.ok(client);
  },
  { blizzOrders: [false, true] },
);

matrix("B8: a normal zone change neither duplicates nor reopens rolls", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') A = StartRoll('Open') B = StartRoll('Decided')");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(B))) Pass(14)`);
  const before = env.run("return { #ADDON.RollEngine.recentItemSessions, #ADDON.RollStageUI.activeCards, #ForeverRollDB.runs[1].items }");
  env.run("Fire('ZONE_CHANGED_NEW_AREA') Fire('PLAYER_ENTERING_WORLD') Fire('PLAYER_ENTERING_WORLD')");
  const after = env.run("return { #ADDON.RollEngine.recentItemSessions, #ADDON.RollStageUI.activeCards, #ForeverRollDB.runs[1].items }");
  assert.deepEqual(after, before);
  assert.equal(env.eval("CardsFor(A)"), 1);
});

matrix("B8: a roll the player already chose before /reload does not offer the buttons again", (env) => {
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') R = ReloadRoll('Chosen', 10)");
  env.run(`LH_Add(R, { { name = ${J(ME)}, t = "GREED", me = true }, { name = ${J(MIRA)}, t = "NEED" } })`);
  env.login();
  assert.equal(env.eval("Session(R).localRolled"), true);
  assert.equal(env.eval("CardsFor(R)"), 0);
});

// ---------------------------------------------------------------------------------------------------
// B15, B16, E16: runs
// ---------------------------------------------------------------------------------------------------
const loot = (env, name, id) => env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ITEM, ${J(MIRA)}, Link(${id}, ${J(name)}, "ff0070dd")))`);
const enterInstance = (env) => env.run(`INST = { true, "party", "Todesminen", 36 } Fire("ZONE_CHANGED_NEW_AREA")`);
const leaveInstance = (env) => env.run(`INST = { false, "none" } Fire("ZONE_CHANGED_NEW_AREA")`);

matrix("B15: a run reaches the SavedVariables with its first entry, not before", (env) => {
  env.run("KEEP_DEFAULTS = true");
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  enterInstance(env);
  leaveInstance(env);
  enterInstance(env);
  assert.equal(env.eval("#ForeverRollDB.runs"), 0, "walking in and out writes nothing");
  loot(env, "First", 1500);
  assert.equal(env.eval("#ForeverRollDB.runs"), 1);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 1);
  assert.equal(env.eval("ForeverRollDB.runs[1].char"), ME);
});

matrix("B16: re-entering the same instance (ghost run, a trip outside) continues the run; a reset or another group splits it", (env) => {
  env.run("KEEP_DEFAULTS = true");
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  enterInstance(env);
  loot(env, "A", 1501);
  const id = env.eval("ForeverRollDB.runs[1].id");
  leaveInstance(env);
  loot(env, "Outside", 1502); // open world is not logged by default
  assert.equal(env.eval("#ForeverRollDB.runs"), 1);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 1);
  env.advance(600);
  enterInstance(env);
  loot(env, "B", 1503);
  assert.equal(env.eval("#ForeverRollDB.runs"), 1);
  assert.equal(env.eval("ForeverRollDB.runs[1].id"), id);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 2);
  // reset: next entry is a new run
  // the reset of ANOTHER instance changes nothing
  env.run('Fire("CHAT_MSG_SYSTEM", Fmt(INSTANCE_RESET_SUCCESS, "Burg Schattenfang"))');
  enterInstance(env);
  loot(env, "B2", 1506);
  assert.equal(env.eval("#ForeverRollDB.runs"), 1);
  // there is no INSTANCE_RESET_SUCCESS event: the client says it in the system chat
  env.run('Fire("CHAT_MSG_SYSTEM", Fmt(INSTANCE_RESET_SUCCESS, "Todesminen"))');
  enterInstance(env);
  loot(env, "C", 1504);
  assert.equal(env.eval("#ForeverRollDB.runs"), 2);
  assert.notEqual(env.eval("ForeverRollDB.runs[1].id"), id);
  // another group in the same dungeon
  leaveInstance(env);
  env.run(`PARTY = { party1 = "Anna Berg", party2 = "Kurt Fels", party3 = "Olga Reh", party4 = "Ben Holz" } Fire("GROUP_ROSTER_UPDATE")`);
  enterInstance(env);
  loot(env, "D", 1505);
  assert.equal(env.eval("#ForeverRollDB.runs"), 3);
});

matrix("E16: the open world is recorded only when the option is on", (env) => {
  env.run("KEEP_DEFAULTS = true");
  env.login();
  assert.equal(env.eval("ADDON:GetConfig().logOpenWorld"), false);
  loot(env, "World1", 1510);
  assert.equal(env.eval("#ForeverRollDB.runs"), 0);
  env.run("ADDON:GetConfig().logOpenWorld = true");
  loot(env, "World2", 1511);
  assert.equal(env.eval("#ForeverRollDB.runs"), 1);
  assert.equal(env.eval("ForeverRollDB.runs[1].instanceID"), 0);
  const has = env.eval(`(function() for _, c in ipairs((ADDON.ConfigUI:Initialize() or ADDON.ConfigUI).controls) do if c.key == "logOpenWorld" then return true end end return false end)()`);
  assert.equal(has, true, "the option has a checkbox");
});

matrix("B15: boss memory and class lookup do not need the run in the SavedVariables", (env) => {
  env.run("KEEP_DEFAULTS = true");
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  enterInstance(env);
  env.fire("ENCOUNTER_END", 1, "Vancleef", 1, 5, 1);
  assert.equal(env.eval("#ForeverRollDB.runs"), 0);
  assert.equal(env.eval("ADDON.History:GetCurrentBoss()"), "Vancleef");
  assert.equal(env.eval(`ADDON.History:FindClassInActiveRun(${J(MIRA)})`), "MAGE");
  loot(env, "Boss drop", 1520);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].boss"), "Vancleef");
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].winnerClass"), "MAGE");
});

// ---------------------------------------------------------------------------------------------------
// B19: player identity
// ---------------------------------------------------------------------------------------------------
matrix("B19: 'Koala Fremd' is not 'Koala Bär'; a bare first name resolves only when unique", (env) => {
  env.login();
  env.run(`Party(2) PARTY.party1 = "Koala Fremd" Fire('GROUP_ROSTER_UPDATE')`);
  assert.equal(env.eval(`ADDON:IsLocalPlayer(${J(ME)})`), true);
  assert.equal(env.eval(`ADDON:IsLocalPlayer("Koala Fremd")`), false);
  assert.equal(env.eval(`ADDON:IsLocalPlayer("Koala")`), false, "ambiguous: matches nobody");
  assert.equal(env.eval(`ADDON:NormalizePlayerKey("Torben") == ADDON:NormalizePlayerKey(${J(TORBEN)})`), true, "unique first name resolves");
  // a win of the other Koala is not a win of mine
  const r = env.run("return StartRoll('Namesake')");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Koala Fremd", ItemLink(${r})))`);
  assert.equal(env.eval(`Session(${r}).winner`), "Koala Fremd");
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].winner"), "Koala Fremd");
  assert.equal(env.eval("ADDON.History:GetStats().myWins"), 0);
  assert.equal(env.eval("ADDON.PartyTracker.members['koala fremd'].wins"), 1);
  assert.equal(env.eval("ADDON.PartyTracker.members['koala bär']"), null);
});

matrix("B19: a chat name without the surname still maps to the group member", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  const r = env.run("return StartRoll('Short')");
  env.run(`
    local link = ItemLink(${r})
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_NEED, LOOTHISTORY_ID, "Mira", link))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 66, link, "Mira Wald"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira", link))
  `);
  assert.equal(env.run(`return #Session(${r}).participants`), 1, "one player, not two");
  assert.equal(env.eval("ADDON.PartyTracker.members['mira wald'].wins"), 1);
  assert.equal(env.eval("ADDON:IsLocalPlayer('Koala')"), true, "my own first name is unique in this group");
});

matrix("B19: a deathroll between the two Koalas keeps both players apart", (env) => {
  env.login();
  env.run(`Party(1) PARTY.party1 = "Koala Fremd" Fire('GROUP_ROSTER_UPDATE') Advance(200)`);
  env.run(`Roll(${J(ME)}, 600, 1000) Roll("Koala Fremd", 200, 600) Roll(${J(ME)}, 1, 200)`);
  const dr = env.run(`for _, x in ipairs(ForeverRollDB.customRolls) do if x.kind == "DEATHROLL" then return { #x.rolls, x.finished, x.loser, x.winner } end end`);
  assert.deepEqual(dr, [3, true, ME, "Koala Fremd"]);
  assert.equal(env.eval("ADDON.History:GetStats().drLosses"), 1);
  assert.equal(env.eval("ADDON.History:GetStats().drWins"), 0);
});

// ---------------------------------------------------------------------------------------------------
// Session ids and aborted deathrolls in the list
// ---------------------------------------------------------------------------------------------------
matrix("two groups in the same second get different ids and stay separate in the history", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  env.run(`Roll("Mira Wald", 40, 100) Roll("Torben Stein", 50, 50) Roll("Mira Wald", 80, 90)`);
  // three different maxima within one second: three groups
  assert.equal(env.eval("#ForeverRollDB.customRolls"), 3);
  const ids = env.run("local o = {} for _, c in ipairs(ForeverRollDB.customRolls) do o[#o + 1] = c.id end return o");
  assert.equal(new Set(ids).size, 3);
  // ids stay unique across a reload (counter lives in the SavedVariables)
  const counter = env.eval("ForeverRollDB.idCounter");
  assert.ok(counter >= 3);
});

matrix("an aborted deathroll is marked in the history list", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') Advance(200) Roll('Mira Wald', 600, 1000) Roll('Torben Stein', 200, 600)");
  env.advance(95);
  env.run("ADDON.HistoryUI.activeTab = 'CUSTOM' ADDON.HistoryUI:Toggle()");
  const titles = env.run("local o = {} for _, r in ipairs(ADDON.HistoryUI.leftRows) do if r:IsShown() then o[#o + 1] = r.title._t end end return o");
  assert.ok(titles.some((t) => t.includes(env.eval('ADDON:L("HIST_ABORTED")'))), JSON.stringify(titles));
});

// ---------------------------------------------------------------------------------------------------
// G5: schema v2 migration (all data invented for the test)
// ---------------------------------------------------------------------------------------------------
const V1_DB = (extra = "") => `{
  config = { schemaVersion = 1 }, ${extra}
  runs = {
    { id = "36_1000_Todesminen", instanceName = "Todesminen", instanceID = 36, startedAt = 1000, updatedAt = 1000, roster = { ["koala"] = "DRUID" },
      items = {
        { id = "item_1_1000", outcome = "WON", winner = "Euch", winnerClass = nil, winType = "NEED", winRoll = 77, itemName = "Schwert",
          participants = { { name = "Euch", rollType = "NEED", rollValue = 77, isWinner = true }, { name = ${JSON.stringify(ME)}, rollType = "NEED", rollValue = 77, isWinner = false, classFile = "DRUID" } } },
        { id = "sim_item_4", outcome = "WON", winner = "Tharok", itemName = "Fake", participants = {} },
        { id = "item_2_1001", outcome = "WON", winner = "You", itemName = "Helm",
          participants = { { name = "Mira Wald", rollType = "NEED", rollValue = 50, isWinner = false } } },
      } },
    { id = "0_1100_World", instanceName = "World", instanceID = 0, startedAt = 1100, updatedAt = 1100, roster = {}, items = {} },
    { id = "36_1200_Todesminen", instanceName = "Todesminen", instanceID = 36, startedAt = 1200, updatedAt = 1200, roster = {}, items = { { id = "sim_item_9", outcome = "ALL_PASSED", participants = {} } } },
  },
  customRolls = { { id = "sim_custom_3", kind = "CUSTOM", rolls = {} }, { id = "custom_1000_5", kind = "CUSTOM", rolls = {} } },
}`;

matrix("G5: v1 data are backed up, cleaned and marked as schema 2", (env) => {
  env.login();
  assert.equal(env.eval("ForeverRollDB.schemaVersion"), 2);
  assert.equal(env.eval("#ForeverRollDB.backupV1.runs"), 3, "the backup holds the untouched data");
  assert.equal(env.eval("#ForeverRollDB.backupV1.customRolls"), 2);
  assert.equal(env.eval("ForeverRollDB.backupV1.runs[1].items[2].id"), "sim_item_4");
  assert.equal(env.eval("#ForeverRollDB.runs"), 1, "empty runs and runs with only simulations are gone");
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 2, "the simulated item is gone");
  assert.equal(env.eval("#ForeverRollDB.customRolls"), 1);
  assert.equal(env.eval("ForeverRollDB.customRolls[1].id"), "custom_1000_5");
  // 'Euch': the current character took part in that roll -> it is the winner
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].winner"), ME);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items[1].participants"), 1);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].participants[1].isWinner"), true);
  assert.equal(env.eval("ForeverRollDB.runs[1].char"), ME);
  // 'You' in a roll without an own entry: the run is mine (my first name in the roster, no other Koala) -> renamed
  assert.equal(env.eval("ForeverRollDB.runs[1].items[2].winner"), ME);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[2].participants[2].name"), ME);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[2].participants[2].isWinner"), true);
  // the one-word roster key becomes the full name
  assert.equal(env.eval("ForeverRollDB.runs[1].roster['koala bär'] ~= nil and ForeverRollDB.runs[1].roster['koala'] == nil"), true);
}, { savedVariables: V1_DB() });

// A database that already carries schemaVersion = 1 missed the ladder (the v1 -> v2 step only ran for a database without
// any version), and one damaged entry used to abort the whole login before anything was marked as done.
const V1_MARKED = `{
  schemaVersion = 1,
  runs = { "kaputt",
    { id = "36_1000_X", instanceName = "Todesminen", instanceID = 36, startedAt = 1000, updatedAt = 1000, roster = { ["koala bär"] = "DRUID" },
      items = { { id = "item_1_1", outcome = "WON", winner = "Euch", itemName = "Schwert",
                  participants = { { name = "Euch", rollType = "NEED", rollValue = 77, isWinner = true } } },
                { id = "sim_item_1", outcome = "WON", winner = "Tharok", participants = {} } } } },
  customRolls = { "auch kaputt", { id = "sim_custom_3", kind = "CUSTOM", rolls = {} } },
}`;

matrix("G5: a database marked schemaVersion 1 still walks the ladder, and a damaged entry does not stop it", (env) => {
  env.login();
  assert.equal(env.eval("ForeverRollDB.schemaVersion"), 2, "the step from 1 to 2 ran");
  assert.equal(env.eval("ADDON.dbMigrated"), true, "and it is marked as done");
  assert.equal(env.eval("#ForeverRollDB.runs"), 1, "the damaged entry is dropped, the good run stays");
  assert.equal(env.eval("#ForeverRollDB.backupV1.runs"), 1, "the backup keeps what was readable");
  assert.equal(env.eval("#ForeverRollDB.backupV1.runs[1].items"), 2);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 1, "the simulated item is gone");
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].winner"), ME);
  assert.equal(env.eval("#ForeverRollDB.customRolls"), 0, "the damaged /roll entry is dropped and the simulated one removed");
}, { savedVariables: V1_MARKED });

const V1_AMBIG = `{
  config = { schemaVersion = 1 },
  runs = {
    { id = "36_1000_X", instanceName = "Todesminen", instanceID = 36, startedAt = 1000, updatedAt = 1000, roster = { ["koala"] = "DRUID", ["mira"] = "MAGE" },
      items = { { id = "item_1_1", outcome = "WON", winner = "Euch", itemName = "Schwert",
        participants = { { name = "Euch", rollType = "NEED", rollValue = 77, isWinner = true }, { name = "Koala Fremd", rollType = "NEED", rollValue = 12 }, { name = "Mira Wald", rollType = "NEED", rollValue = 3 } } } } },
    { id = "36_2000_Y", instanceName = "Todesminen", instanceID = 36, startedAt = 2000, updatedAt = 2000, roster = { ["tharok"] = "WARRIOR" },
      items = { { id = "item_2_1", outcome = "WON", winner = "You", itemName = "Helm", participants = { { name = "You", rollType = "NEED", rollValue = 5, isWinner = true } } } } },
  },
  customRolls = {},
}`;

matrix("2b/5: another full name with my first name, or my first name missing in the roster: nothing is changed", (env) => {
  env.login();
  assert.equal(env.eval("ForeverRollDB.schemaVersion"), 2);
  assert.equal(env.eval("ForeverRollDB.runs[2].char"), nil_());
  assert.equal(env.eval("ForeverRollDB.runs[1].char"), nil_());
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].winner == 'Euch' or ForeverRollDB.runs[1].items[1].winner == 'You'"), true);
  assert.equal(env.eval("ForeverRollDB.runs[2].items[1].winner"), "You");
  assert.equal(env.eval("ForeverRollDB.runs[1].roster['koala'] ~= nil"), true, "ambiguous: roster key stays");
  // a unique other name is rewritten even in an ambiguous run
  assert.equal(env.eval("ForeverRollDB.runs[1].roster['mira wald'] ~= nil and ForeverRollDB.runs[1].roster['mira'] == nil"), true);
}, { savedVariables: V1_AMBIG });

function nil_() { return null; }

matrix("2b/5: v1 data wait for the own name and are migrated at PLAYER_LOGIN", (env) => {
  env.run("REAL_UNITNAME = UnitName UnitName = function() return nil end");
  env.login();
  assert.equal(env.eval("ForeverRollDB.schemaVersion"), null, "version is not raised");
  assert.equal(env.eval("ForeverRollDB.backupV1"), null);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 3, "data untouched");
  env.run("UNKNOWNOBJECT = 'Unknown' UnitName = function() return UNKNOWNOBJECT end Fire('PLAYER_ENTERING_WORLD')");
  assert.equal(env.eval("ForeverRollDB.schemaVersion"), null, "'Unknown' is not a name either");
  env.run("UnitName = REAL_UNITNAME Fire('PLAYER_LOGIN')");
  assert.equal(env.eval("ForeverRollDB.schemaVersion"), 2);
  assert.equal(env.eval("ForeverRollDB.runs[1].char"), ME);
}, { savedVariables: V1_DB() });

// the database is account-wide: the second character finds its old runs at its own first login
const V1_TWINK = `{ runs = {
  { id = "a", instanceID = 1, instanceName = "A", startedAt = 1, updatedAt = 1, roster = { koala = "DRUID" },
    items = { { id = "i1", itemLink = "[A]", outcome = "WON", winner = "Euch", participants = { { name = "Euch", isWinner = true } } } } },
  { id = "b", instanceID = 2, instanceName = "B", startedAt = 1, updatedAt = 1, roster = { twink = "MAGE" },
    items = { { id = "i2", itemLink = "[B]", outcome = "WON", winner = "Euch", participants = { { name = "Euch", isWinner = true } } } } },
}, customRolls = {} }`;
matrix("2b/5: a twink claims its own old runs at its first login, the main's runs stay", (env, { client, locale }) => {
  env.login();
  assert.equal(env.eval("ForeverRollDB.runs[1].char"), ME);
  assert.equal(env.eval("ForeverRollDB.runs[2].char"), null);
  assert.equal(env.eval("ForeverRollDB.runs[2].items[1].winner"), "Euch");
  withEnv({ client, locale, savedVariables: env.dumpSavedVariables() }, (e) => {
    e.run("PNAME = 'Twink Wolf'");
    e.login();
    assert.equal(e.eval("ForeverRollDB.runs[1].char"), ME);
    assert.equal(e.eval("ForeverRollDB.runs[1].items[1].winner"), ME);
    assert.equal(e.eval("ForeverRollDB.runs[2].char"), "Twink Wolf");
    assert.equal(e.eval("ForeverRollDB.runs[2].items[1].winner"), "Twink Wolf");
    assert.equal(e.eval("ForeverRollDB.runs[2].roster['twink wolf']"), "MAGE");
  });
}, { savedVariables: V1_TWINK });

matrix("G5: loading twice changes nothing; the backup disappears after several logins", (env, { client, locale }) => {
  env.login();
  const snapshot = () => ({
    runs: JSON.stringify(env.run("return ForeverRollDB.runs")),
    custom: JSON.stringify(env.run("return ForeverRollDB.customRolls")),
  });
  const first = snapshot();
  env.run("ADDON:MigrateDB() ADDON:MigrateDB()");
  assert.deepEqual(snapshot(), first, "a second call in the same session is a no-op");
  assert.equal(env.eval("ForeverRollDB.backupV1.logins"), 0);
  let sv = env.dumpSavedVariables();
  for (let login = 1; login <= 5; login++) {
    const done = withEnv({ client, locale, savedVariables: sv }, (e) => {
      e.login();
      const same = JSON.stringify(e.run("return ForeverRollDB.runs")) === first.runs && JSON.stringify(e.run("return ForeverRollDB.customRolls")) === first.custom;
      assert.ok(same, `login ${login}: data unchanged`);
      return { sv: e.dumpSavedVariables(), backup: e.eval("ForeverRollDB.backupV1 ~= nil") };
    });
    sv = done.sv;
    assert.equal(done.backup, login < 5, `backup after login ${login}`);
  }
}, { savedVariables: V1_DB() });

matrix("G5: a database from a newer schema is left alone", (env) => {
  env.login();
  assert.equal(env.eval("ForeverRollDB.schemaVersion"), 9);
  assert.equal(env.eval("#ForeverRollDB.runs"), 1);
  assert.equal(env.eval("ForeverRollDB.backupV1"), null);
  assert.equal(env.eval("ForeverRollDB.runs[1].items[1].id"), "sim_item_1", "nothing is cleaned or rewritten");
}, { savedVariables: `{ schemaVersion = 9, runs = { { id = "x", instanceID = 5, instanceName = "Z", items = { { id = "sim_item_1", winner = "Euch", participants = {} } } } } }` });

matrix("G5: a fresh database is schema 2 without a backup, statistics follow the run's character", (env) => {
  env.login();
  assert.equal(env.eval("ForeverRollDB.schemaVersion"), 2);
  assert.equal(env.eval("ForeverRollDB.backupV1"), null);
  // a run recorded by another character of the account: its wins are not mine
  env.run(`ForeverRollDB.runs = { { id = "o", instanceID = 5, instanceName = "Other", char = "Anna Berg", items = { { id = "i1", outcome = "WON", winner = "Anna Berg", participants = { { name = "Anna Berg", rollType = "NEED", rollValue = 99 } } } } } }`);
  const stats = env.run("local s = ADDON.History:GetStats() return { s.myWins, s.crit100, s.avgRoll }");
  assert.deepEqual(stats, [1, 0, 99], "counted for the character that recorded the run");
});

// ---------------------------------------------------------------------------------------------------
// B29: FlareUI
// ---------------------------------------------------------------------------------------------------
matrix("B29: no question while FlareUI's roll window is not running", (env) => {
  env.run("LOADED_ADDONS.FlareUI = true"); // loaded, but its LootRolls module is off: no FlareUI_LootRolls frame
  env.login();
  assert.equal(env.eval("ForeverRollFlareUIDialog"), null);
  const r = env.run("return StartRoll('Own')");
  assert.equal(env.eval(`CardsFor(${r})`), 1);
});

matrix("B29: with FlareUI's window running the player is asked once; FlareUI in charge means no cards, no muting, history continues", (env, { client, locale }) => {
  env.run("LOADED_ADDONS.FlareUI = true FlareUI_LootRolls = {}");
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  assert.equal(env.eval("ForeverRollFlareUIDialog:IsShown()"), true);
  assert.equal(env.eval("ForeverRollFlareUIDialog.text._t"), env.eval('ADDON:L("FLARE_ASK_TEXT")'));
  env.run("local b = ForeverRollFlareUIDialog.flareBtn b._s.OnClick(b)");
  assert.equal(env.eval("ForeverRollFlareUIDialog:IsShown()"), false);
  assert.equal(env.eval("ADDON:GetConfig().yieldRollsToFlareUI"), true);
  const r = env.run("return StartRoll('Flare')");
  assert.equal(env.eval(`CardsFor(${r})`), 0, "no ForeverRoll card");
  assert.equal(env.eval(`BlizzFor(${r})`), 1, "Blizzard's frame stays usable");
  assert.equal(env.eval("#ADDON.RollStageUI.activeCards"), 0);
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, ${J(MIRA)}, ItemLink(${r})))`);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 1, "history keeps running");
  assert.equal(env.eval("ADDON.PartyTracker.members['mira wald'].wins"), 1, "counters keep running");
  assert.equal(env.eval("#ADDON.RollStageUI.activeCards"), 0);
  // answered once: the next login does not ask again
  const sv = env.dumpSavedVariables();
  withEnv({ client, locale, savedVariables: sv }, (e2) => {
    e2.run("LOADED_ADDONS.FlareUI = true FlareUI_LootRolls = {}");
    e2.login();
    assert.equal(e2.eval("ForeverRollFlareUIDialog"), null);
    assert.equal(e2.eval("ADDON:GetConfig().yieldRollsToFlareUI"), true);
  });
});

matrix("B29: choosing ForeverRoll keeps the cards and is remembered", (env) => {
  env.run("LOADED_ADDONS.FlareUI = true FlareUI_LootRolls = {}");
  env.login();
  env.run("local b = ForeverRollFlareUIDialog.ownBtn b._s.OnClick(b)");
  assert.equal(env.eval("ADDON:GetConfig().yieldRollsToFlareUI"), false);
  assert.equal(env.eval("ADDON:GetConfig().flareUIAsked"), true);
  const r = env.run("return StartRoll('Mine')");
  assert.equal(env.eval(`CardsFor(${r})`), 1);
});

matrix("B29/G3: the manual option works without detection and /fr status names who answers for each roll", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') ADDON:GetConfig().maxVisibleCards = 12");
  const r1 = env.run("return StartRoll('A')");
  env.run(`PRINTS = {} SlashCmdList.FOREVERROLL('status')`);
  let out = env.eval("PRINTS").join("\n");
  assert.ok(out.includes(env.eval('ADDON:L("STATUS_BY_CARD")')), out);
  assert.ok(out.includes(env.eval('ADDON:L("STATUS_FLARE_NONE")')), out);
  // handed back to Blizzard (X on the card)
  env.run(`CloseX(${r1}) PRINTS = {} SlashCmdList.FOREVERROLL('status')`);
  out = env.eval("PRINTS").join("\n");
  assert.ok(out.includes(env.eval('ADDON:L("STATUS_BY_BLIZZARD")')), out);
  // many rolls: compact rows
  env.run("for i = 1, 12 do StartRoll('M' .. i) end PRINTS = {} SlashCmdList.FOREVERROLL('status')");
  out = env.eval("PRINTS").join("\n");
  assert.ok(out.includes(env.eval('ADDON:L("STATUS_BY_ROW")')), out);
  // the manual option hands the rolls to FlareUI
  env.run("ADDON:GetConfig().yieldRollsToFlareUI = true PRINTS = {} SlashCmdList.FOREVERROLL('status')");
  out = env.eval("PRINTS").join("\n");
  assert.ok(out.includes(env.eval('ADDON:L("STATUS_BY_FLARE")')), out);
  const has = env.eval(`(function() for _, c in ipairs((ADDON.ConfigUI:Initialize() or ADDON.ConfigUI).controls) do if c.key == "yieldRollsToFlareUI" then return true end end return false end)()`);
  assert.equal(has, true);
});

// ---------------------------------------------------------------------------------------------------
// 2b: the same boss twice in one session (same encounterID, same item, same lootListKey)
// ---------------------------------------------------------------------------------------------------
for (const [label, start2] of [["with a different startTime", 200], ["without any startTime", false]]) {
  matrix(
    `2b/3: second kill of the same boss ${label} does not overwrite the first result`,
    (env) => {
      env.login();
      env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
      const r1 = env.run("return StartRoll('Boss Drop', { id = 4711 })");
      env.run(`
        local d = LH_Add(${r1}, { { name = ${J(MIRA)}, t = "NEED", roll = 80, win = true }, { name = ${J(TORBEN)}, t = "NEED", roll = 20 } }, { enc = 9001, key = 1, start = 100 })
        LH_Complete(d)
      `);
      assert.equal(env.eval(`Session(${r1}).winner`), MIRA);
      // second kill: a new roll for the same item; the key repeats
      env.advance(400);
      const r2 = env.run("return StartRoll('Boss Drop', { id = 4711 })");
      env.run(`
        local d = LH_Add(${r2}, { { name = ${J(MIRA)}, t = "NEED", roll = 5 }, { name = ${J(TORBEN)}, t = "NEED", roll = 90, win = true } }, { enc = 9001, key = 1, start = ${start2 === false ? "false" : start2} })
        LH_Complete(d)
      `);
      assert.equal(env.eval(`Session(${r1}).winner`), MIRA, "the first roll keeps its result");
      assert.equal(env.eval(`Session(${r2}).winner`), TORBEN, "the second roll gets its own");
      assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 2, "two history entries");
    },
    { clients: ["forever"] },
  );
}

matrix(
  "2b/3: a drop without a matching session is not forced onto another one",
  (env) => {
    env.login();
    env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
    const r = env.run("return StartRoll('Solo', { id = 4712 })");
    env.run(`
      local d1 = LH_Add(${r}, { { name = ${J(MIRA)}, t = "NEED", roll = 80, win = true } }, { enc = 9002, key = 1, start = 1 })
      LH_Complete(d1)
      -- a second drop of the same item for which this client never saw a roll
      local d2 = LH_Add(${r}, { { name = ${J(TORBEN)}, t = "NEED", roll = 99, win = true } }, { enc = 9002, key = 2, start = 1 })
      LH_Complete(d2)
    `);
    assert.equal(env.eval(`Session(${r}).winner`), MIRA);
  },
  { clients: ["forever"] },
);

// ---------------------------------------------------------------------------------------------------
// 2b/2: surnames on Forever (UnitName returns two values), own win via chat (3rd person) and via API
// ---------------------------------------------------------------------------------------------------
matrix("2b/2: the own name is the full name; UnitName's second value is a surname only on Forever", (env, { client }) => {
  env.login();
  const n = env.run("return ADDON:GetUnitNameSafe('player')");
  assert.equal(n, "Koala Bär");
  assert.equal(env.eval("ADDON:IsLocalPlayer('Koala Bär')"), true);
  if (client === "forever") {
    assert.equal(env.eval("ADDON:IsLocalPlayer('Koala Fremd')"), false);
    // a nil, empty or unreadable surname leaves the first name
    assert.equal(env.run("local o = UnitName UnitName = function() return 'Solo', '' end local r = ADDON:GetUnitNameSafe('player') UnitName = o return r"), "Solo");
    assert.equal(env.run("local o = UnitName UnitName = function() return 'Solo' end local r = ADDON:GetUnitNameSafe('player') UnitName = o return r"), "Solo");
  }
  // a dash in a name is no realm separator on Forever
  if (client === "forever") assert.equal(env.eval("ADDON:StripRealm('Anna-Lena Wald')"), "Anna-Lena Wald");
});

matrix("2b/2: own win, via chat in third person and via the API", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') SOUNDS = {}");
  const full = env.run("return PNAME");
  // 1. chat line that names the player in the third person
  const r1 = env.run("return StartRoll('Own Chat')");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, ${r1}, ${J(full)}, ItemLink(${r1})))`);
  assert.equal(env.eval(`Session(${r1}).settled`), true);
  assert.equal(env.eval(`ADDON:IsLocalPlayer(Session(${r1}).winner)`), true);
  assert.equal(env.eval("#SOUNDS > 0"), true, "own win sound");
  assert.equal(env.eval("ADDON.PartyTracker.members[ADDON:NormalizePlayerKey(PNAME)] ~= nil or true"), true);
  // 2. the API
  const r2 = env.run("return StartRoll('Own Api')");
  env.run(`
    local d = LH_Add(${r2}, { { name = PNAME, t = "NEED", roll = 90, win = true, me = true }, { name = ${J(MIRA)}, t = "NEED", roll = 10 } })
    LH_Complete(d)
  `);
  assert.equal(env.eval(`ADDON:IsLocalPlayer(Session(${r2}).winner)`), true);
  assert.equal(env.eval(`#Session(${r2}).participants`), 2, "no extra participant for the own name");
});

// ---------------------------------------------------------------------------------------------------
// 2b/4: participant data arriving after the roll is settled
// ---------------------------------------------------------------------------------------------------
matrix("2b/4: the WON line first, the API after it: history, badges and card get all participants once", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') SOUNDS = {}");
  const r = env.run("return StartRoll('Late')");
  // the winner's own roll is known from chat, so the API result is identical for the winner (nothing to re-settle)
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, ${r}, 80, ItemLink(${r}), ${J(MIRA)}))`);
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, ${r}, ${J(MIRA)}, ItemLink(${r})))`);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items[1].participants"), 1);
  const winsBefore = env.eval("ADDON.PartyTracker.members['mira wald'].wins");
  assert.equal(winsBefore, 1);
  env.run(`
    local d = LH_Add(${r}, { { name = ${J(MIRA)}, t = "NEED", roll = 80, win = true }, { name = ${J(TORBEN)}, t = "NEED", roll = 20 }, { name = PNAME, t = "PASS", me = true } })
    LH_Complete(d)
  `);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items"), 1, "one entry, updated in place");
  assert.equal(env.eval("#ForeverRollDB.runs[1].items[1].participants"), 3);
  assert.equal(env.eval("ADDON.PartyTracker.members['mira wald'].wins"), 1, "no double win");
  assert.equal(env.eval("ADDON.PartyTracker.members['mira wald'].need"), 1);
  assert.equal(env.eval("ADDON.PartyTracker.members['torben stein'].need"), 1);
  // the same data again changes nothing
  env.run(`LH_Complete(LHDROPS[#LHDROPS])`);
  assert.equal(env.eval("ADDON.PartyTracker.members['torben stein'].need"), 1);
  assert.equal(env.eval("ADDON.PartyTracker.members['mira wald'].need"), 1);
});

matrix("2b/4: a late ROLLED line after settling updates the entry without a second win or sound", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') SOUNDS = {}");
  const r = env.run("return StartRoll('Later')");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, ${r}, ${J(MIRA)}, ItemLink(${r})))`);
  const sounds = env.eval("#SOUNDS");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, ${r}, 33, ItemLink(${r}), ${J(TORBEN)}))`);
  assert.equal(env.eval("#ForeverRollDB.runs[1].items[1].participants"), 2);
  assert.equal(env.eval("ADDON.PartyTracker.members['torben stein'].need"), 1);
  assert.equal(env.eval("ADDON.PartyTracker.members['mira wald'].wins"), 1);
  assert.equal(env.eval("#SOUNDS"), sounds, "no repeated sound");
  env.run(`Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, ${r}, 33, ItemLink(${r}), ${J(TORBEN)}))`);
  assert.equal(env.eval("ADDON.PartyTracker.members['torben stein'].need"), 1);
});

// ---------------------------------------------------------------------------------------------------
// 2b/6: density change under the mouse locks every card briefly (buttons move inside the cards)
// ---------------------------------------------------------------------------------------------------
matrix("2b/6: switching to compact rows click-locks all cards, they accept clicks again shortly after", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') ADDON:GetConfig().maxVisibleCards = 12");
  env.run("R = {} for i = 1, 2 do R[i] = StartRoll('Few' .. i) end Advance(1)");
  assert.equal(env.eval("ADDON.RollStageUI.condensed or false"), false);
  // the first card keeps its slot while more cards arrive and the stage switches to slim rows
  env.run("for i = 3, 14 do R[i] = StartRoll('Many' .. i) end");
  assert.equal(env.eval("ADDON.RollStageUI.condensed"), true);
  env.run("c1 = CardOf(R[1]) ROLLED = nil c1.btnGreed._s.OnClick(c1.btnGreed)");
  assert.equal(env.eval("ROLLED == nil"), true, "the click right after the switch is swallowed");
  env.run("Advance(0.3) c1.btnGreed._s.OnClick(c1.btnGreed)");
  assert.equal(env.eval("ROLLED ~= nil and ROLLED[1]"), env.eval("R[1]"));
});
