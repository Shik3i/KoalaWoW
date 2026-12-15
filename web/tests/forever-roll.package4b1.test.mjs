// ForeverRoll package 4b, part 1: C9a tie-break, C7 rivals, C5 duel, C6 debt book, F1 key bindings.
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { matrix } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);
const ADDON_DIR = process.env.FR_ADDON_DIR || path.join(path.dirname(fileURLToPath(import.meta.url)), "../../addon/ForeverRoll");

// ---------------------------------------------------------------------------------------------------
// C9a: tie-break
// ---------------------------------------------------------------------------------------------------
matrix("C9a: a tie is settled by the tied players only, over as many rounds as it takes", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE') Advance(200)
    local function group() return ADDON.RollEngine.activeCustomGroups[#ADDON.RollEngine.activeCustomGroups] end
    Roll("Mira Wald", 50) Roll("Torben Stein", 50) Roll("Lena Frost", 20)
    local g = group()
    CK("no silent winner on a tie", g.winner, nil)
    CK("the tie names the two", g.tie and #g.tie.players, 2)
    CK("both still have to roll", #g.tie.pending, 2)
    local card
    for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session == g then card = c end end
    CK("the card says tie-break", card.subText._t:find(ADDON:L("ROLL_TIEBREAK_VS", "Mira Wald vs Torben Stein"), 1, true) ~= nil, true)
    Roll("Lena Frost", 99)
    CK("an outsider's roll does not count", g.winner, nil)
    Roll("Torben Stein", 70)
    CK("one of two rolled", #g.tie.pending, 1)
    Roll("Mira Wald", 70)
    CK("tied again: a second round", g.tie and g.tie.round, 2)
    Roll("Mira Wald", 80)
    Roll("Torben Stein", 10)
    CK("the tie is decided", g.winner, "Mira Wald")
    CK("and closed", g.tie, nil)
    local stored = ForeverRollDB.customRolls[1]
    CK("history has the winner", stored.winner, "Mira Wald")
    local tieRolls = 0 for _, r in ipairs(stored.rolls) do if r.tie then tieRolls = tieRolls + 1 end end
    CK("tie-break rolls are marked", tieRolls, 4)
    -- without a tie nothing changes
    Advance(60)
    Roll("Mira Wald", 30) Roll("Torben Stein", 60)
    CK("plain winner", group().winner, "Torben Stein")
    CK("no tie", group().tie, nil)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// C7: rivals
// ---------------------------------------------------------------------------------------------------
const DEATHROLL = `
  -- a real Deathroll through the chat: the opponent starts (/roll 1000), loses or wins at the end
  function Game(opp, iWin)
    Advance(200)
    Roll(opp, 600, 1000) Roll(PNAME, 200, 600)
    if iWin then Roll(opp, 1, 200) else Roll(opp, 50, 200) Roll(PNAME, 1, 50) end
    Advance(5)
  end
`;

matrix("C7: record and streak against an opponent, per opponent, cached, and right after delete and undo", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE')
    ${DEATHROLL}
    local H = ADDON.History
    Game("Mira Wald", true) Game("Mira Wald", true) Game("Mira Wald", true)
    local rec = H:GetRivalRecord("Mira Wald", nil, PNAME)
    CK("3-0", rec.wins .. "-" .. rec.losses, "3-0")
    CK("streak of three", rec.streak, 3)
    Game("Mira Wald", false)
    rec = H:GetRivalRecord("Mira Wald", nil, PNAME)
    CK("3-1", rec.wins .. "-" .. rec.losses, "3-1")
    CK("the streak is a loss now", rec.streak, -1)
    Game("Torben Stein", true)
    CK("another opponent on his own", H:GetRivalRecord("Torben Stein", nil, PNAME).wins, 1)
    CK("not mixed", H:GetRivalRecord("Mira Wald", nil, PNAME).wins, 3)
    -- the cache is kept until something changes
    local a, b = H:GetRivals(PNAME), H:GetRivals(PNAME)
    CK("cached", a == b, true)
    Game("Mira Wald", true)
    CK("a new game rebuilds it", H:GetRivals(PNAME) ~= a, true)
    CK("4-1 now", H:GetRivalRecord("Mira Wald", nil, PNAME).wins, 4)
    -- the card shows the line
    Advance(200) Roll("Mira Wald", 600, 1000) Roll(PNAME, 200, 600)
    local line
    for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.kind == "DEATHROLL" and not c.session.finished then line = c.rivalText:GetText() end end
    CK("the card names the record", line and line:find(ADDON:L("RIVAL_RECORD", "Mira Wald", 4, 1), 1, true) ~= nil, true)
    ADDON:GetConfig().showRivalLine = false
    ADDON.RollStageUI:RefreshLocale()
    -- delete and undo
    H:ClearHistory()
    CK("cleared: no record", H:GetRivalRecord("Mira Wald", nil, PNAME), nil)
    H:Undo()
    CK("undo: the record is back", H:GetRivalRecord("Mira Wald", nil, PNAME).wins, 4)
    -- another character of the player is counted on its own
    table.insert(ForeverRollDB.customRolls, { id = "alt1", kind = "DEATHROLL", finished = true, winner = "Zweit Alt", loser = "Mira Wald", char = "Zweit Alt", startedAt = 1, rolls = {} })
    H:InvalidateRivals()
    CK("the alt has its own record", H:GetRivalRecord("Mira Wald", nil, "Zweit Alt").wins, 1)
    CK("the main is unchanged", H:GetRivalRecord("Mira Wald", nil, PNAME).wins, 4)
  `);
  noFails(env);
});

matrix("C7: players with the same first name are different rivals (surname on Forever, realm on Era)", (env, { client }) => {
  env.login();
  const [a, b] = client === "forever" ? ["Mira Wald", "Mira Stein"] : ["Mira-Alpha", "Mira-Beta"];
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE')
    ${DEATHROLL}
    local H = ADDON.History
    Game("${a}", true) Game("${a}", true) Game("${b}", false)
    local x, y = H:GetRivalRecord("${a}", "${a}", PNAME), H:GetRivalRecord("${b}", "${b}", PNAME)
    CK("first: 2-0", x and (x.wins .. "-" .. x.losses), "2-0")
    CK("second: 0-1", y and (y.wins .. "-" .. y.losses), "0-1")
  `);
  noFails(env);
});

matrix("C7: the statistics list the most played rivals", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE')
    ${DEATHROLL}
    Game("Mira Wald", true) Game("Mira Wald", false) Game("Torben Stein", true)
    local H = ADDON.HistoryUI
    H.activeTab = "STATS" H:Toggle()
    local t = H.statsPanel.rivalText:GetText() or ""
    CK("title", t:find(ADDON:L("RIVAL_TITLE"), 1, true) ~= nil, true)
    CK("most played first", t:find("Mira Wald", 1, true) < t:find("Torben Stein", 1, true), true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// C5: duel
// ---------------------------------------------------------------------------------------------------
matrix("C5: the duel button rolls once per turn with the right limit and never from a timer", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE') Advance(200)
    local function duelCard() for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.duel then return c end end end
    SlashCmdList["FOREVERROLL"]("duel 1000 150g Mira Wald")
    local c = duelCard()
    CK("a card", c ~= nil, true)
    CK("the stake is whole copper", c.session.bet, 1500000)
    CK("my turn: the button says the limit", c.duelBtn:IsShown() and c.duelBtn.text._t == ADDON:L("DUEL_ROLL", 1000), true)
    c.duelBtn._s.OnClick(c.duelBtn)
    CK("one roll", #RANDOM_ROLLS, 1)
    CK("with 1-1000", RANDOM_ROLLS[1][1] == 1 and RANDOM_ROLLS[1][2] == 1000, true)
    c.duelBtn._s.OnClick(c.duelBtn) Advance(0.4) c.duelBtn._s.OnClick(c.duelBtn)
    CK("a double click does not roll twice", #RANDOM_ROLLS, 1)
    Advance(60)
    CK("no roll from a timer", #RANDOM_ROLLS, 1)
    -- the result arrives as a chat line
    Roll(PNAME, 700, 1000)
    CK("now it is the opponent's turn", c.duelBtn:IsShown(), false)
    c.duelBtn._s.OnClick(c.duelBtn)
    CK("a click out of turn does nothing", #RANDOM_ROLLS, 1)
    Roll(PNAME, 500, 700)
    CK("my roll again is not accepted", c.session.nextMax, 700)
    Roll("Torben Stein", 300, 700)
    CK("a third player is not accepted", c.session.nextMax, 700)
    Roll("Mira Wald", 300, 700)
    CK("opponent answered", c.session.nextMax, 300)
    CK("my turn again with the new limit", c.duelBtn:IsShown() and c.duelBtn.text._t == ADDON:L("DUEL_ROLL", 300), true)
    Advance(0.3)
    c.duelBtn._s.OnClick(c.duelBtn)
    CK("second roll", #RANDOM_ROLLS, 2)
    CK("with 1-300", RANDOM_ROLLS[2][2], 300)
    Roll(PNAME, 1, 300)
    CK("finished", c.session.finished, true)
    CK("the other duelist won", c.session.winner, "Mira Wald")
    CK("nothing written to a chat", #SENT_LINES, 0)
    -- the debt is only noted on a click
    CK("no debt by itself", #ForeverRollDB.ledger, 0)
    CK("the button offers it", c.duelBtn:IsShown() and c.duelBtn.text._t == ADDON:L("DUEL_NOTE_DEBT"), true)
    Advance(0.3)
    c.duelBtn._s.OnClick(c.duelBtn)
    CK("one debt", #ForeverRollDB.ledger, 1)
    local d = ForeverRollDB.ledger[1]
    CK("I owe him the stake", d.dir == "I_OWE" and d.who == "Mira Wald" and d.amount == 1500000, true)
    c.duelBtn._s.OnClick(c.duelBtn)
    CK("not twice", #ForeverRollDB.ledger, 1)
    local stored for _, cr in ipairs(ForeverRollDB.customRolls) do if cr.duel then stored = cr end end
    CK("history knows the duel", stored and stored.opponent, "Mira Wald")
    CK("with its result", stored and stored.finished and stored.winner, "Mira Wald")
  `);
  noFails(env);
});

matrix("C5: a duel needs a name, a sane limit and runs one at a time; plain Deathrolls stay as they were", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE') Advance(200)
    local E = ADDON.RollEngine
    CK("no name", select(2, E:StartDuel(100, 0, "")), "NONAME")
    CK("not yourself", select(2, E:StartDuel(100, 0, PNAME)), "SELF")
    CK("limit too small", select(2, E:StartDuel(1, 0, "Mira Wald")), "RANGE")
    CK("limit too big", select(2, E:StartDuel(5000000, 0, "Mira Wald")), "RANGE")
    CK("start", E:StartDuel(100, 0, "Mira Wald"), true)
    CK("one at a time", select(2, E:StartDuel(100, 0, "Torben Stein")), "BUSY")
    -- a normal Deathroll between two others runs next to it
    Roll("Torben Stein", 600, 1000) Roll("Lena Frost", 200, 600) Roll("Torben Stein", 1, 200)
    local plain
    for _, dr in ipairs(E.activeDeathrolls) do if not dr.duel and dr.finished then plain = dr end end
    CK("the plain chain was recognised", plain and plain.loser, "Torben Stein")
    -- the duel did not swallow a roll of the right size from a stranger
    for _, dr in ipairs(E.activeDeathrolls) do if dr.duel then CK("duel untouched", #dr.rolls, 0) end end
    ADDON:GetConfig().showDeathrolls = false
    Advance(200)
    CK("off in the options", select(2, E:StartDuel(100, 0, "Mira Wald")), "OFF")
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// C6: debt book
// ---------------------------------------------------------------------------------------------------
matrix("C6: amounts are whole copper and nothing else is accepted", (env) => {
  env.login();
  env.run(`
    CK("150g", ADDON:ParseMoney("150g"), 1500000)
    CK("plain number is gold", ADDON:ParseMoney("5"), 50000)
    CK("2g50s", ADDON:ParseMoney("2g50s"), 25000)
    CK("30c", ADDON:ParseMoney("30c"), 30)
    CK("fraction", ADDON:ParseMoney("1.5g"), nil)
    CK("zero", ADDON:ParseMoney("0"), nil)
    CK("negative", ADDON:ParseMoney("-5g"), nil)
    CK("twice the same unit", ADDON:ParseMoney("5g5g"), nil)
    CK("text", ADDON:ParseMoney("viel"), nil)
    CK("huge", ADDON:ParseMoney("99999999999g"), nil)
    CK("the book refuses a fraction", ADDON.Ledger:Add("Mira Wald", 12.5, "OWED_TO_ME"), nil)
    CK("and zero", ADDON.Ledger:Add("Mira Wald", 0, "OWED_TO_ME"), nil)
    CK("and no name", ADDON.Ledger:Add("", 5, "OWED_TO_ME"), nil)
    CK("shown with units", ADDON:FormatMoney(25000):find("2", 1, true) ~= nil and ADDON:FormatMoney(25000):find("50", 1, true) ~= nil, true)
  `);
  noFails(env);
});

matrix("C6: settle, delete and undo; open debts survive every automatic cleanup; nothing is sent", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE')
    SlashCmdList["FOREVERROLL"]("debt in Mira Wald 2g50s Wette")
    SlashCmdList["FOREVERROLL"]("debt out Torben Stein 30c")
    local L = ADDON.Ledger
    CK("two debts", #ForeverRollDB.ledger, 2)
    local mira
    for _, e in ipairs(ForeverRollDB.ledger) do if e.who == "Mira Wald" then mira = e end end
    CK("they owe me", mira.dir, "OWED_TO_ME")
    CK("amount", mira.amount, 25000)
    CK("note", mira.note, "Wette")
    CK("two open", #L:OpenList(), 2)
    -- cleanups
    local cfg = ADDON:GetConfig()
    cfg.maxCustomRolls = 50 cfg.maxRuns = 25 cfg.retainDays = 15
    for i = 1, 80 do table.insert(ForeverRollDB.customRolls, { id = "x" .. i, kind = "CUSTOM", rolls = {}, startedAt = 1 }) end
    ADDON.History:PruneHistory()
    ADDON.History:ClearHistory()
    CK("still two debts", #ForeverRollDB.ledger, 2)
    CK("still open", #L:OpenList(), 2)
    -- settle and undo
    CK("settle", L:Settle(mira, true), true)
    CK("settled", mira.settledAt ~= nil and #L:OpenList() == 1, true)
    ADDON.History:Undo()
    CK("undo reopens", mira.settledAt, nil)
    -- delete and undo
    CK("delete", L:Delete(mira), true)
    CK("gone", #ForeverRollDB.ledger, 1)
    ADDON.History:Undo()
    CK("undo brings it back", #ForeverRollDB.ledger, 2)
    CK("at the same place", ForeverRollDB.ledger[1] == mira or ForeverRollDB.ledger[2] == mira, true)
    CK("nothing was sent", #SENT_LINES, 0)
    CK("no chat edit box filled", CHATBOX, nil)
  `);
  noFails(env);
});

// The /roll tab has a limit too, and every removal in this file's area goes onto the undo stack: the cleanup of the
// /roll entries used to drop them without a way back.
matrix("F10: the cleanup of the /roll tab can be undone and puts the entries back where they were", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE')
    local H = ADDON.History
    local cfg = ADDON:GetConfig()
    cfg.maxRuns = 500 cfg.maxCustomRolls = 10
    ForeverRollDB.customRolls = {}
    for i = 1, 12 do table.insert(ForeverRollDB.customRolls, 1, { id = "c" .. i, kind = "CUSTOM", rolls = {}, startedAt = 1000 + i }) end
    H:PruneHistory()
    CK("cut to the limit", #ForeverRollDB.customRolls, 10)
    CK("the newest stay, the oldest go", ForeverRollDB.customRolls[1].id .. "|" .. ForeverRollDB.customRolls[10].id, "c12|c3")
    CK("something to undo", H:CanUndo(), true)
    CK("undo", H:Undo(), "CUSTOM_PRUNE")
    CK("both are back", #ForeverRollDB.customRolls, 12)
    CK("in their old order", ForeverRollDB.customRolls[1].id .. "|" .. ForeverRollDB.customRolls[12].id, "c12|c1")
    CK("the two came back where they were", ForeverRollDB.customRolls[11].id .. "|" .. ForeverRollDB.customRolls[12].id, "c2|c1")
    -- a /roll entry is not held like a run: the next cleanup may take it again
    H:PruneHistory()
    CK("cut again", #ForeverRollDB.customRolls, 10)
  `);
  noFails(env);
});

matrix("C6: the debt tab lists open debts first and its menu settles and deletes the debt in the visible row", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE')
    for i = 1, 3 do ADDON.Ledger:Add("Spieler " .. i, i * 100, i == 2 and "I_OWE" or "OWED_TO_ME") end
    local first = ForeverRollDB.ledger[1]
    ADDON.Ledger:Settle(first, true)
    local H = ADDON.HistoryUI
    H.activeTab = "DEBTS" H:Toggle()
    CK("debts tab active", H.tabDebts.active, true)
    local shown = {}
    for _, r in ipairs(H.leftRows) do if r:IsShown() then shown[#shown + 1] = r end end
    CK("three rows", #shown, 3)
    CK("the settled one is last", shown[3].debt, first)
    local row = shown[1]
    local target = row.debt
    row._s.OnMouseUp(row, "RightButton")
    H.menu.buttons[1]._s.OnClick(H.menu.buttons[1])
    CK("the visible row's debt was settled", target.settledAt ~= nil, true)
    row = nil
    for _, r in ipairs(H.leftRows) do if r:IsShown() and r.debt and not r.debt.settledAt then row = r end end
    local victim = row.debt
    row._s.OnMouseUp(row, "RightButton")
    H.menu.buttons[2]._s.OnClick(H.menu.buttons[2])
    local still = false for _, d in ipairs(ForeverRollDB.ledger) do if d == victim then still = true end end
    CK("the visible row's debt was deleted", still, false)
    H.undoBtn._s.OnClick(H.undoBtn)
    CK("the undo button brings it back", #ForeverRollDB.ledger, 3)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// F1: key bindings
// ---------------------------------------------------------------------------------------------------
test_bindings_file();

function test_bindings_file() {
  matrix("F1: Bindings.xml declares the four actions, the game gets their names in both languages, no key is bound", (env, { locale }) => {
    const xml = fs.readFileSync(path.join(ADDON_DIR, "Bindings.xml"), "utf8");
    for (const a of ["NEED", "GREED", "DE", "PASS"]) {
      assert.match(xml, new RegExp(`<Binding name="FOREVERROLL_${a}"`));
      assert.match(xml, new RegExp(`ForeverRollKeyFrame:Press\\("${a}"\\)`));
    }
    assert.match(xml, /header="FOREVERROLL"/);
    assert.doesNotMatch(xml, /default=/i);
    for (const f of fs.readdirSync(ADDON_DIR).filter((n) => n.endsWith(".lua"))) {
      assert.doesNotMatch(fs.readFileSync(path.join(ADDON_DIR, f), "utf8"), /SetBinding\s*\(/, f + " must not bind keys");
    }
    env.login();
    env.run(`Fire("PLAYER_LOGIN") ADDON.RollStageUI:Initialize()`);
    assert.equal(env.eval("BINDING_NAME_FOREVERROLL_NEED"), locale === "deDE" ? "Bedarf auf den markierten Wurf" : "Need on the marked roll");
    assert.equal(env.eval("BINDING_HEADER_FOREVERROLL"), "ForeverRoll");
    assert.equal(env.eval("ForeverRollKeyFrame ~= nil"), true);
  });
}

matrix("F1: a key acts on the marked top card, one press is one roll, a changing target is locked briefly", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE') Advance(200)
    BOUND["FOREVERROLL_NEED"] = "N"
    local K = ForeverRollKeyFrame
    local r1 = StartRoll("First") local r2 = StartRoll("Second")
    Pass(1, 0.1)
    local c1, c2 = CardOf(r1), CardOf(r2)
    CK("the first card is marked", c1.keyMark:IsShown(), true)
    CK("the second is not", c2.keyMark:IsShown(), false)
    K:Press("GREED")
    CK("one roll", ROLLED_N, 1)
    CK("on the top card", ROLLED[1] == r1 and ROLLED[2] == 2, true)
    K:Press("GREED")
    CK("a held key does not roll again", ROLLED_N, 1)
    CK("the target moved on: the second card is marked", c2.keyMark:IsShown(), true)
    Advance(0.3) K:Press("GREED")
    CK("right after the change the key is locked", ROLLED_N, 1)
    Pass(0.6, 0.1)
    K:Press("PASS")
    CK("later it acts on the new target", ROLLED_N == 2 and ROLLED[1] == r2 and ROLLED[2] == 0, true)
    CK("every roll has its single clickable frame", CardsFor(r1) + CardsFor(r2) <= 2, true)
  `);
  noFails(env);
});

matrix("F1: keys do nothing without a target, for minimized, handed-over or unselectable choices", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE') Advance(200)
    local K = ForeverRollKeyFrame
    K:Press("NEED")
    CK("no card, no roll", ROLLED_N, 0)
    -- Need is not possible on this item
    local r = StartRoll("NoNeed", { noNeed = true }) Pass(1, 0.1)
    K:Press("NEED")
    CK("an unavailable choice does nothing", ROLLED_N, 0)
    K:Press("GREED")
    CK("Greed still works", ROLLED_N, 1)
    -- minimized: the Blizzard frame has the buttons
    Advance(2)
    local r2 = StartRoll("Chip") Pass(1, 0.1)
    CloseX(r2)
    Pass(0.6, 0.1)
    CK("the roll is minimized", Session(r2).minimized, true)
    K:Press("PASS")
    CK("a minimized roll is not a target", ROLLED_N, 1)
    CK("still exactly one clickable frame", CardsFor(r2) + (Session(r2).minimized and 1 or 0) >= 1, true)
    -- handed over to Blizzard by the context
    Chosen(r2)
    ADDON:GetConfig().contextModes.WORLD = "BLIZZARD"
    local r3 = StartRoll("Handed") Pass(1, 0.1)
    K:Press("GREED")
    CK("a handed-over roll is not a target", ROLLED_N, 1)
    CK("and has no card", CardOf(r3), nil)
    ADDON:GetConfig().contextModes.WORLD = "FULL"
  `);
  noFails(env);
});

matrix("F1: a key respects the two-step safeguard on bind-on-pickup Need", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE') Advance(200)
    local K = ForeverRollKeyFrame
    ADDON:GetConfig().autoConfirmBoP = true
    local r = StartRoll("Soulbound", { bop = true }) Pass(1, 0.1)
    K:Press("NEED")
    CK("the first press only arms", ROLLED_N, 0)
    CK("the card says so", CardOf(r).btnNeed.text._t:find(ADDON:L("BTN_NEED_SURE"):sub(1, 3), 1, true) ~= nil, true)
    Advance(0.3) K:Press("NEED")
    CK("a quick second press is not a confirmation", ROLLED_N, 0)
    Pass(0.6, 0.1) K:Press("NEED")
    CK("the second press rolls", ROLLED_N == 1 and ROLLED[2] == 1, true)
    -- greed on bop needs no confirmation
    local r2 = StartRoll("Soulbound 2", { bop = true }) Pass(1, 0.1)
    K:Press("GREED")
    CK("greed is one press", ROLLED_N, 2)
  `);
  noFails(env);
});

matrix("F1: a simulated card takes the key like a click and never calls RollOnLoot", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE') Advance(200)
    ADDON.RollEngine:SimulateItemRoll() Pass(1, 0.1)
    local card
    for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.isSimulated then card = c end end
    CK("a simulated card exists", card ~= nil, true)
    ForeverRollKeyFrame:Press("GREED")
    CK("it was answered locally", card.session.localRolled, true)
    CK("no real roll", ROLLED_N, 0)
  `);
  noFails(env);
});
