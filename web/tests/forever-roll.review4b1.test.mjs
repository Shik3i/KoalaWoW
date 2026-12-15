// ForeverRoll: defects found while reviewing tie-breaks, rivals, duels and the debt book.
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);
const PRE = `Party(4) Fire('GROUP_ROSTER_UPDATE') Advance(200)
  local E, S = ADDON.RollEngine, ADDON.RollStageUI
  local function group() return E.activeCustomGroups[#E.activeCustomGroups] end
  local function duel() for _, d in ipairs(E.activeDeathrolls) do if d.duel and not d.finished then return d end end end
  local function cardOf(s) for _, c in ipairs(S.activeCards) do if c.session == s then return c end end end`;

matrix("tie-break: the first roll of a player who had not rolled yet counts, also while two others are tied", (env) => {
  env.login();
  env.run(`${PRE}
    Roll("Mira Wald", 80) Roll("Torben Stein", 80) Roll("Lena Frost", 95)
    local first = group()
    CK("the higher first roll wins", first.winner, "Lena Frost") CK("no tie left", first.tie, nil)
    -- a player who already rolled starts the next round with his next roll: the result of the first one stands
    Roll("Mira Wald", 99)
    CK("a second roll does not win it back", first.winner, "Lena Frost")
    CK("it opens the next round", group() ~= first and group().winner, "Mira Wald")
    Advance(60)
    Roll("Mira Wald", 80) Roll("Torben Stein", 80) Roll("Lena Frost", 20) Roll("Lena Frost", 99)
    CK("a second roll of an outsider still does not count", group().winner, nil)
    Roll("Mira Wald", 3) Roll("Torben Stein", 4) CK("decided", group().winner, "Torben Stein")
  `);
  noFails(env);
});

// Two rounds of the same /roll range a few seconds apart are two rounds: the group of the first one is over when its
// round is over (before, the second round joined it and every one of its rolls was marked "ignored").
matrix("/roll: a second round of the same range within the window is a round of its own (two results)", (env) => {
  env.login();
  env.run(`${PRE}
    Advance(200)
    Roll("Mira Wald", 45) Roll("Torben Stein", 67)
    CK("round one has its winner", group().winner, "Torben Stein")
    CK("one result so far", #ForeverRollDB.customRolls, 1)
    Advance(5)
    -- the same /roll 100 again, started by a player who already rolled in the first round
    Roll("Mira Wald", 100)
    CK("a new group, the old one is closed", #E.activeCustomGroups, 1)
    Roll("Torben Stein", 20)
    CK("the second round has its winner", group().winner, "Mira Wald")
    CK("both of its rolls count", (function()
      local n = 0
      for _, r in ipairs(group().rolls) do if not r.ignored then n = n + 1 end end
      return n
    end)(), 2)
    CK("two results", #ForeverRollDB.customRolls, 2)
    local newest = ForeverRollDB.customRolls[1]
    CK("the newest is the second round", newest.winner, "Mira Wald")
    CK("with both rolls", #newest.rolls, 2)
    local ignored = 0
    for _, r in ipairs(newest.rolls) do if r.ignored then ignored = ignored + 1 end end
    CK("nothing of the second round is ignored", ignored, 0)
    local oldest = ForeverRollDB.customRolls[2]
    CK("the first round keeps its result", oldest.winner, "Torben Stein")
    CK("and its own rolls", #oldest.rolls, 2)
    -- and a third round works the same way
    Advance(5)
    Roll("Torben Stein", 30) Roll("Mira Wald", 70)
    CK("three results", #ForeverRollDB.customRolls, 3)
    CK("the third round has its winner", group().winner, "Mira Wald")
  `);
  noFails(env);
});

matrix("duel: an aborted duel offers no debt and the waiting line does not pile up", (env) => {
  env.login();
  env.run(`${PRE}
    E:StartDuel(100, 500000, "Mira Wald") local d = duel()
    Roll(PNAME, 50) S:UpdateCard(d, nil) S:UpdateCard(d, nil) S:UpdateCard(d, nil)
    local _, n = cardOf(d).rivalText:GetText():gsub(ADDON:L("DUEL_WAITING", ADDON:StripRealm("Mira Wald")), "")
    CK("waiting once", n, 1)
    local plain = { id = "p", kind = "DEATHROLL", duel = true, opponent = "Torben Stein", bet = 0, minVal = 1, maxVal = 100, nextMax = 50, startedAt = 1, rolls = { { player = PNAME, value = 50, minVal = 1, maxVal = 100 } } }
    S:ShowCard(plain, nil) S:UpdateCard(plain, nil) S:UpdateCard(plain, nil)
    _, n = cardOf(plain).rivalText:GetText():gsub(ADDON:L("DUEL_WAITING", ADDON:StripRealm("Torben Stein")), "")
    CK("waiting once without a stake", n, 1) S:DismissCard("p")
    Advance(95) CK("aborted", d.aborted, true)
    local c = cardOf(d) CK("no debt button", c and c.duelBtn:IsShown() or false, false)
    CK("no debt", ADDON.Ledger:NoteFromDuel(d), nil) CK("book empty", #ForeverRollDB.ledger, 0)
  `);
  noFails(env);
});

matrix("duel: many other rolls do not push a running duel out, and closing its card ends it", (env) => {
  env.login();
  env.run(`${PRE}
    E:StartDuel(500, 0, "Mira Wald") local d = duel()
    for i = 1, 14 do Roll("Torben Stein", 10 + i) end
    Roll("Mira Wald", 200, 500) CK("still running", #d.rolls, 1)
    S:CloseCard(d.id) CK("closed means over", d.finished and d.aborted, true)
    local n = #RANDOM_ROLLS CK("no roll on a closed duel", E:DuelRoll(d), false) CK("none sent", #RANDOM_ROLLS, n)
    CK("a new one can start at once", (E:StartDuel(100, 0, "Mira Wald")), true)
  `);
  noFails(env);
});

matrix("duel: typing only the first name finds the opponent's full name with the first roll", (env, { client }) => {
  if (client !== "forever") return;
  env.login();
  env.run(`Advance(200) local E = ADDON.RollEngine
    E:StartDuel(100, 0, "Fenja") local d = E.activeDeathrolls[#E.activeDeathrolls]
    Roll("Fenja Moor", 60) CK("accepted", #d.rolls, 1) CK("bound", d.opponent, "Fenja Moor")
    Roll(PNAME, 40, 60) Roll("Fenja Anders", 20, 40) CK("another Fenja is not the opponent", #d.rolls, 2)
  `);
  noFails(env);
});

matrix("duel: an NPC as target is no opponent", (env) => {
  env.login();
  env.run(`
    local old = UnitName UnitName = function(u) if u == "target" then return "Hogger" end return old(u) end
    UnitIsPlayer = function(u) return u ~= "target" end
    SlashCmdList.FOREVERROLL("duel 100")
    CK("no duel", #ADDON.RollEngine.activeDeathrolls, 0)
  `);
  noFails(env);
});

matrix("rivals: no record line on other people's Deathrolls; old sessions without a character count the same everywhere", (env) => {
  env.login();
  env.run(`${PRE}
    ForeverRollDB.customRolls = { { id = "o", kind = "DEATHROLL", finished = true, startedAt = 1, winner = PNAME, loser = "Mira Wald", rolls = {} } }
    CK("all characters", #ADDON.History:GetRivals().list, 1) ADDON.History:InvalidateRivals()
    CK("own character", #ADDON.History:GetRivals(PNAME).list, 1)
    CK("others' game", ADDON.Rivals:CardLine({ kind = "DEATHROLL", rolls = { { player = "Mira Wald" }, { player = "Torben Stein" } } }), nil)
    CK("own game", ADDON.Rivals:CardLine({ kind = "DEATHROLL", rolls = { { player = "Mira Wald" }, { player = PNAME } } }) ~= nil, true)
  `);
  noFails(env);
});

matrix("debts: a long note is never cut inside an umlaut, the selected debt is shown in full, /fr debt opens the tab", (env) => {
  env.login();
  env.run(`
    local e = ADDON.Ledger:Add("Mira Wald", 100, "I_OWE", string.rep("a", 59) .. "ü")
    CK("cut before the umlaut", e.note, string.rep("a", 59))
    local H = ADDON.HistoryUI H:Toggle() CK("runs tab", H.activeTab, "RUNS")
    SlashCmdList.FOREVERROLL("debt") CK("stays open", H.frame:IsShown(), true) CK("debt tab", H.activeTab, "DEBTS")
    H.leftRows[1]._s.OnClick(H.leftRows[1], "LeftButton")
    CK("shown in full", H.emptyText:GetText():find(ADDON.Ledger:Describe(e), 1, true) ~= nil, true)
  `);
  noFails(env);
});
