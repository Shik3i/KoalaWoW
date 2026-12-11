// ForeverRoll package 5a, part 4: C8 achievements with a friendly sense of gallows humour.
// Everything runs through the real flow: roll lines, loot history API, /roll lines, duels, combat events, slash commands, clicks.
import assert from "node:assert/strict";
import test from "node:test";
import { matrix, skip } from "./helpers/matrix.mjs";
import { createWowEnv, CLIENTS, LOCALES } from "./helpers/wow-env.mjs";

const addonDir = process.env.FR_ADDON_DIR || undefined;
const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

const PRE = `
  function Plain(t) return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  function L(k, ...) return ADDON:L(k, ...) end
  function Slash(m) SlashCmdList.FOREVERROLL(m) end
  function Key() return ADDON.Achievements:CurrentKey() end
  function Store() return ForeverRollDB.achievements and ForeverRollDB.achievements[Key()] end
  function Got(id) local s = Store() return s and s.got[id] end
  function GotCount() local s, n = Store(), 0 for _ in pairs(s and s.got or {}) do n = n + 1 end return n end
  function Prog(id) local s, n = Store(), 0 for _ in pairs(s and s.prog and s.prog[id] or {}) do n = n + 1 end return n end
  function Rolled(r, who, t, v)
    local gs = ({ NEED = LOOT_ROLL_ROLLED_NEED, GREED = LOOT_ROLL_ROLLED_GREED, DE = LOOT_ROLL_ROLLED_DE })[t]
    -- the Disenchant line of both clients has no loot history link in front
    if t == "DE" then Fire("CHAT_MSG_LOOT", Fmt(gs, v, ItemLink(r), who)) else Fire("CHAT_MSG_LOOT", Fmt(gs, LOOTHISTORY_ID, v, ItemLink(r), who)) end
  end
  function Passed(r, who)
    if who == PNAME then Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_PASSED_SELF, LOOTHISTORY_ID, ItemLink(r)))
    else Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_PASSED, LOOTHISTORY_ID, who, ItemLink(r))) end
  end
  function Won(r, who)
    if who == PNAME then Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_YOU_WON, LOOTHISTORY_ID, ItemLink(r)))
    else Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, who, ItemLink(r))) end
  end
  -- a complete roll: o.rolls = { {who, type, value}, ... }, o.passes = { who, ... }, o.winner | o.allPassed
  function Play(o)
    local r = StartRoll(o.name or ("Ding" .. (RID + 1)), { id = o.id, q = o.q })
    for _, x in ipairs(o.rolls or {}) do Rolled(r, x[1], x[2], x[3]) end
    for _, who in ipairs(o.passes or {}) do Passed(r, who) end
    if o.winner then Won(r, o.winner)
    elseif o.allPassed then Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ALL_PASSED, LOOTHISTORY_ID, ItemLink(r))) end
    ACTIVE = {}
    return r
  end
  function Settle(s) Advance(s or 25) end
  -- me against Mira: my roll, her roll, who wins (type default GREED)
  function Duel1(mine, hers, winner, t, o)
    o = o or {}
    local r = Play({ id = o.id, q = o.q, rolls = { { PNAME, t or "GREED", mine }, { "Mira Wald", o.hisType or t or "GREED", hers } }, winner = winner })
    Settle()
    return r
  end
  function WinGreed(n) for i = 1, n do Duel1(60, 30, PNAME, "GREED") Advance(1) end end
  function Print_()  return table.concat(PRINTS, "\\n") end
  function Last(r) return ADDON.RollEngine:FindSessionByRollID(r) end
  function NoChat() CK("nothing was sent to a chat", #SENT_LINES, 0) CK("nothing was put into the chat box", CHATBOX, nil) end
  Party(4) Fire("GROUP_ROSTER_UPDATE")
`;

const DEF_IDS = ["CLOSE_CALL", "GREED_GOOD", "SOULMATES", "SUDDEN_DEATH", "ROLL_100", "ROLL_1", "FIRST_WIN", "NEED_FIVE", "DE_WIN", "EPIC_WIN", "LOW_WIN", "PASS_TEN", "RAID_WIN"];

function fresh({ client, locale, sv = null, name = null }) {
  const env = createWowEnv({ client, locale, addonDir, savedVariables: sv });
  if (name) env.run(`PNAME = ${JSON.stringify(name)}`);
  return env;
}

// ---------------------------------------------------------------------------------------------------
// 1: the list: size, both languages, tone, nothing that invites gambling
// ---------------------------------------------------------------------------------------------------
matrix("C8/1: 12 to 16 achievements, each with a name and a description in both languages, written separately", (env) => {
  env.login();
  env.run(`${PRE}
    local A = ADDON.Achievements
    CK("between 12 and 16 achievements", #A.DEFS >= 12 and #A.DEFS <= 16, true)
    local seen, same = {}, 0
    for _, d in ipairs(A.DEFS) do
      CK("unique id " .. d.id, seen[d.id], nil) seen[d.id] = true
      local en, de = {}, {}
      ForeverRollDB.config.locale = "enUS" en.n, en.d = A:NameOf(d.id), A:TextOf(d.id)
      ForeverRollDB.config.locale = "deDE" de.n, de.d = A:NameOf(d.id), A:TextOf(d.id)
      for _, t in ipairs({ en.n, en.d, de.n, de.d }) do CK(d.id .. ": a text exists, not the key", t ~= "" and not t:find("^ACH_"), true) end
      CK(d.id .. ": the description is its own sentence, not a translation of the English one", en.d ~= de.d, true)
      if en.n == de.n then same = same + 1 end
    end
    CK("only a loanword may keep its name in both languages (Sudden Death)", same <= 1, true)
    ForeverRollDB.config.locale = "AUTO"
  `);
  const ids = env.eval("(function() local o = {} for _, d in ipairs(ADDON.Achievements.DEFS) do o[#o + 1] = d.id end return o end)()");
  assert.deepEqual([...ids].sort(), [...DEF_IDS].sort());
  noFails(env);
});

matrix("C8/1: no achievement for stakes, gold, debts or a number of Deathrolls; no player name in any text", (env) => {
  env.login();
  env.run(`${PRE}
    local A = ADDON.Achievements
    local bad = { "gold", "silver", "silber", "einsatz", "stake", "bet ", "wette", "schuld", "debt", "owe", "pot", "jackpot", "gamble", "glücksspiel", "bank" }
    for _, loc in ipairs({ "enUS", "deDE" }) do
      ForeverRollDB.config.locale = loc
      for _, d in ipairs(A.DEFS) do
        for _, t in ipairs({ A:NameOf(d.id):lower(), A:TextOf(d.id):lower() }) do
          for _, w in ipairs(bad) do CK(loc .. " " .. d.id .. " says nothing about '" .. w .. "'", t:find(w, 1, true), nil) end
          for _, n in ipairs({ "mira", "torben", "lena", "joran", "koala" }) do CK(d.id .. " names nobody (" .. n .. ")", t:find(n, 1, true), nil) end
        end
        -- Deathrolls: only the single event "1 on the first move", nothing counted
        if d.chain then CK(d.id .. " is no counter", d.goal, nil) end
        CK(d.id .. ": counts are small (nobody has to roll more because of this)", (d.goal or 1) <= 10, true)
      end
    end
    local chains = 0 for _, d in ipairs(A.DEFS) do if d.chain then chains = chains + 1 end end
    CK("exactly one Deathroll achievement", chains, 1)
    ForeverRollDB.config.locale = "AUTO"
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 2: every achievement: one case that unlocks, one near miss that does not
// ---------------------------------------------------------------------------------------------------
matrix("C8/2 CLOSE_CALL: lost with a 99 against a 99/100 of the same kind; 98, a higher kind, a win and a guess do not count", (env) => {
  env.login();
  env.run(`${PRE}
    Duel1(98, 100, "Mira Wald", "GREED")
    CK("lost with a 98", Got("CLOSE_CALL"), nil)
    Duel1(99, 40, "Mira Wald", "GREED", { hisType = "NEED" })
    CK("a 99 that lost to a NEED is a lost category, not a near miss", Got("CLOSE_CALL"), nil)
    Duel1(99, 40, PNAME, "GREED")
    CK("won with a 99", Got("CLOSE_CALL"), nil)
    local r = Play({ rolls = { { PNAME, "GREED", 99 }, { "Mira Wald", "GREED", 100 } } })
    Advance(81) Settle(60)
    CK("the roll ended without a result line: a guess", Last(r).inferred, true)
    CK("a guessed loser does not count", Got("CLOSE_CALL"), nil)
    Duel1(99, 100, "Mira Wald", "GREED")
    CK("lost with a 99 against a 100", Got("CLOSE_CALL") ~= nil, true)
  `);
  noFails(env);
});

matrix("C8/2 CLOSE_CALL: a late real result decides, a corrected winner never unlocks it by mistake", (env) => {
  env.login();
  env.run(`${PRE}
    -- the winner line says Mira (100), then the loot history reports that the player won after all: nothing to unlock
    local r = Play({ rolls = { { PNAME, "GREED", 99 }, { "Mira Wald", "GREED", 100 } }, winner = "Mira Wald" })
    Advance(8)
    local d = LH_Add(r, { { name = PNAME, t = "GREED", roll = 99, win = true, me = true }, { name = "Mira Wald", t = "GREED", roll = 100 } }, { done = true })
    LH_Complete(d)
    CK("the history API took over", Last(r).winner, PNAME)
    Settle(40)
    CK("a result that changed within the wait never unlocked the near miss", Got("CLOSE_CALL"), nil)
    -- the guess that is replaced by the real line: counts only from then on
    local r2 = Play({ rolls = { { PNAME, "GREED", 99 }, { "Mira Wald", "GREED", 100 } } })
    Advance(81)
    CK("guess", Last(r2).inferred, true)
    Settle(40)
    CK("still nothing while it is a guess", Got("CLOSE_CALL"), nil)
    Won(r2, "Mira Wald")
    CK("the real line replaced the guess", Last(r2).inferred == nil and Last(r2).winner, "Mira Wald")
    Advance(10)
    CK("not yet: the result must stay unchanged first", Got("CLOSE_CALL"), nil)
    Settle(15)
    CK("now it counts", Got("CLOSE_CALL") ~= nil, true)
  `);
  noFails(env);
});

matrix("C8/2 GREED_GOOD: ten Greed wins (not nine, not Need wins, not other players' wins)", (env) => {
  env.login();
  env.run(`${PRE}
    for i = 1, 3 do Duel1(60, 30, PNAME, "NEED") end
    for i = 1, 4 do Duel1(30, 60, "Mira Wald", "GREED") end
    WinGreed(9)
    CK("nine Greed wins", Got("GREED_GOOD"), nil)
    CK("progress is shown", Prog("GREED_GOOD"), 9)
    WinGreed(1)
    CK("the tenth", Got("GREED_GOOD") ~= nil, true)
    CK("the counted ids are not kept any more", Prog("GREED_GOOD"), 0)
    local at = Got("GREED_GOOD")
    WinGreed(2)
    CK("unlocked exactly once: the date stays", Got("GREED_GOOD"), at)
  `);
  noFails(env);
});

matrix("C8/2 SOULMATES: the same number as another player; 55 against 56, a pass and a bare first name do not", (env) => {
  env.login();
  env.run(`${PRE}
    Duel1(55, 56, "Mira Wald", "NEED")
    local r = Play({ rolls = { { PNAME, "NEED", 55 } }, passes = { "Mira Wald" }, winner = PNAME }) Settle()
    CK("no other roll with the number", Got("SOULMATES"), nil)
    -- direct record: a participant that is only a first name could be the player itself (Forever: or a namesake)
    ADDON.History:RecordItemRoll({ id = "t_bare", itemLink = Link(9101, "Bare"), itemName = "Bare", outcome = "WON", winner = "Mira Wald", winType = "NEED", winRoll = 70,
      participants = { { name = PNAME, rollType = "NEED", rollValue = 55 }, { name = "Koala", rollType = "NEED", rollValue = 55 }, { name = "Mira Wald", rollType = "NEED", rollValue = 70, isWinner = true } } })
    Settle()
    local forever = ADDON.GetSurnameSeparator() ~= nil
    CK("a bare first name never counts as another player (Forever)", forever and Got("SOULMATES") == nil or not forever, true)
    Duel1(55, 55, "Mira Wald", "NEED", { hisType = "GREED" })
    CK("55 and 55 in the same roll", Got("SOULMATES") ~= nil, true)
  `);
  noFails(env);
});

matrix("C8/2 SUDDEN_DEATH: a 1 on the first move of a Deathroll; a 1 later, a tiny range and an aborted chain do not", (env) => {
  env.login();
  env.run(`${PRE}
    local E = ADDON.RollEngine
    -- my first move is 40, my second a 1: the first move was not the 1
    E:StartDuel(100, 0, "Mira Wald")
    Roll(PNAME, 40, 100) Roll("Mira Wald", 20, 40) Roll(PNAME, 1, 20) Advance(2)
    CK("the chain ended with my 1", ForeverRollDB.customRolls[1].finished, true)
    CK("a 1 on the second move is not sudden", Got("SUDDEN_DEATH"), nil)
    -- a tiny range
    E:StartDuel(5, 0, "Mira Wald") Roll(PNAME, 1, 5) Advance(2)
    CK("1 in 1-5 is no sudden death", Got("SUDDEN_DEATH"), nil)
    -- aborted: I roll, nobody answers
    E:StartDuel(100, 0, "Mira Wald") Roll(PNAME, 50, 100) Advance(100)
    CK("aborted chain", ForeverRollDB.customRolls[1].aborted, true)
    CK("nothing for an aborted chain", Got("SUDDEN_DEATH"), nil)
    -- the opponent rolls first, my first move is the 1
    E:StartDuel(100, 0, "Mira Wald") Roll("Mira Wald", 70, 100) Roll(PNAME, 1, 70) Advance(2)
    CK("the first move of mine was a 1 and ended it", Got("SUDDEN_DEATH") ~= nil, true)
    CK("one unlock only", GotCount(), 1)
  `);
  noFails(env);
});

matrix("C8/2 SUDDEN_DEATH: a duel whose first move is my 1 at once; the simulator never counts", (env) => {
  env.login();
  env.run(`${PRE}
    Slash("testdr") Slash("testroll") Slash("test") Advance(30)
    CK("simulated rolls unlock nothing", GotCount(), 0)
    ADDON.RollEngine:StartDuel(100, 0, "Mira Wald")
    Roll(PNAME, 1, 100) Advance(2)
    CK("sudden death", Got("SUDDEN_DEATH") ~= nil, true)
  `);
  noFails(env);
});

matrix("C8/2 ROLL_100 and ROLL_1: loot rolls and free /roll 1-100; another player's number, a 1-50 range and a repeated roll do not", (env) => {
  env.login();
  env.run(`${PRE}
    Duel1(99, 2, PNAME, "GREED")
    Roll("Mira Wald", 100, 100) Roll("Mira Wald", 1, 100) Advance(2)
    CK("another player's 100 and 1", Got("ROLL_100") == nil and Got("ROLL_1") == nil, true)
    Advance(30) Roll(PNAME, 50, 50) Advance(2)
    CK("50 on 1-50 is no 100", Got("ROLL_100"), nil)
    Advance(30) Roll(PNAME, 40, 100) Roll(PNAME, 100, 100) Roll(PNAME, 1, 100) Advance(2)
    CK("only the first roll of a player counts", Got("ROLL_100") == nil and Got("ROLL_1") == nil, true)
    Advance(30) Roll(PNAME, 100, 100) Advance(2)
    CK("100 on a free /roll 1-100", Got("ROLL_100") ~= nil, true)
    Duel1(1, 50, "Mira Wald", "NEED")
    CK("a 1 on a loot roll", Got("ROLL_1") ~= nil, true)
  `);
  noFails(env);
});

matrix("C8/2 ROLL_100 on a loot roll", (env) => {
  env.login();
  env.run(`${PRE}
    Duel1(99, 5, PNAME, "NEED")
    CK("99 is not 100", Got("ROLL_100"), nil)
    Duel1(100, 99, PNAME, "NEED")
    CK("100", Got("ROLL_100") ~= nil, true)
  `);
  noFails(env);
});

matrix("C8/2 FIRST_WIN: the first win; a loss, all passed and a guessed win of mine do not", (env) => {
  env.login();
  env.run(`${PRE}
    Duel1(30, 60, "Mira Wald", "GREED")
    Play({ passes = { PNAME, "Mira Wald" }, allPassed = true }) Settle()
    local r = Play({ rolls = { { PNAME, "GREED", 70 }, { "Mira Wald", "GREED", 20 } } }) Advance(81) Settle(60)
    CK("my win is a guess", Last(r).inferred and Last(r).winner == PNAME, true)
    CK("nothing yet", Got("FIRST_WIN"), nil)
    Duel1(61, 30, PNAME, "GREED")
    CK("the first real win", Got("FIRST_WIN") ~= nil, true)
  `);
  noFails(env);
});

matrix("C8/2 NEED_FIVE: five Need wins, not four, not Greed wins", (env) => {
  env.login();
  env.run(`${PRE}
    WinGreed(3)
    for i = 1, 4 do Duel1(60, 30, PNAME, "NEED") end
    CK("four Need wins", Got("NEED_FIVE"), nil)
    Duel1(60, 30, PNAME, "NEED")
    CK("five", Got("NEED_FIVE") ~= nil, true)
  `);
  noFails(env);
});

matrix("C8/2 DE_WIN: a won Disenchant roll; a Greed win does not", (env) => {
  env.login();
  env.run(`${PRE}
    Duel1(60, 30, PNAME, "GREED")
    CK("a Greed win", Got("DE_WIN"), nil)
    Duel1(30, 60, "Mira Wald", "DE")
    CK("a lost Disenchant roll", Got("DE_WIN"), nil)
    Duel1(60, 30, PNAME, "DE")
    CK("a won Disenchant roll", Got("DE_WIN") ~= nil, true)
  `);
  noFails(env);
});

matrix("C8/2 EPIC_WIN: an epic won; a rare won and an epic lost do not", (env) => {
  env.login();
  env.run(`${PRE}
    Duel1(60, 30, PNAME, "GREED", { q = 3 })
    Duel1(30, 60, "Mira Wald", "GREED", { q = 4 })
    CK("rare won, epic lost", Got("EPIC_WIN"), nil)
    Duel1(60, 30, PNAME, "GREED", { q = 4 })
    CK("epic won", Got("EPIC_WIN") ~= nil, true)
  `);
  noFails(env);
});

matrix("C8/2 LOW_WIN: a win with 10 or less; 11 and a low loss do not", (env) => {
  env.login();
  env.run(`${PRE}
    Duel1(5, 2, "Mira Wald", "GREED")
    CK("a low roll that lost", Got("LOW_WIN"), nil)
    Duel1(11, 4, PNAME, "GREED")
    CK("11", Got("LOW_WIN"), nil)
    Duel1(10, 4, PNAME, "GREED")
    CK("10", Got("LOW_WIN") ~= nil, true)
  `);
  noFails(env);
});

matrix("C8/2 PASS_TEN: ten passes, not nine", (env) => {
  env.login();
  env.run(`${PRE}
    for i = 1, 9 do Play({ passes = { PNAME }, rolls = { { "Mira Wald", "GREED", 50 } }, winner = "Mira Wald" }) Advance(1) end
    Settle()
    CK("nine passes", Got("PASS_TEN"), nil)
    CK("progress", Prog("PASS_TEN"), 9)
    Play({ passes = { PNAME, "Mira Wald" }, allPassed = true }) Settle()
    CK("the tenth (everybody passed)", Got("PASS_TEN") ~= nil, true)
  `);
  noFails(env);
});

matrix("C8/2 RAID_WIN: a win inside a raid; a win in a dungeon and a lost raid roll do not", (env) => {
  env.login();
  env.run(`${PRE}
    INST = { true, "party", "Todesminen", 36 } Fire("PLAYER_ENTERING_WORLD")
    Duel1(60, 30, PNAME, "GREED")
    CK("a dungeon win", Got("RAID_WIN"), nil)
    INST = { true, "raid", "Geschmolzener Kern", 409 } Fire("PLAYER_ENTERING_WORLD")
    Duel1(30, 60, "Mira Wald", "GREED")
    CK("a raid roll that was lost", Got("RAID_WIN"), nil)
    Duel1(60, 30, PNAME, "GREED")
    CK("a raid win", Got("RAID_WIN") ~= nil, true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 3: once per character, with a date; characters and namesakes stay apart
// ---------------------------------------------------------------------------------------------------
matrix("C8/3: unlocked exactly once with the date of the triggering entry; other characters and namesakes start empty", (env, { client, locale }) => {
  env.login();
  env.run(`${PRE}
    Duel1(60, 30, PNAME, "GREED")
    local at = Got("FIRST_WIN")
    CK("unlocked", at ~= nil, true)
    CK("the date is the one of the entry", at, ForeverRollDB.runs[1].items[1].timestamp)
    CK("saved under the character, with its realm part", Key(), "Koala Bär-")
    Advance(500) Duel1(61, 30, PNAME, "GREED")
    CK("exactly once: the date of the first", Got("FIRST_WIN"), at)
    Advance(500) Duel1(30, 60, "Mira Wald", "GREED")
    ForeverRollDB.achievements["Koala Bär-"].got.FIRST_WIN = at
  `);
  const dump = env.dumpSavedVariables();
  for (const name of ["Fia Nacht", "Koala Fremd"]) {
    const e = fresh({ client, locale, sv: dump, name });
    try {
      e.login();
      e.run(`${PRE}
        CK("the other character starts empty", GotCount(), 0)
        CK("the old history is not theirs", ForeverRollDB.achievements["Koala Bär-"].got.FIRST_WIN ~= nil, true)
        Duel1(60, 30, PNAME, "GREED")
        CK("its own unlock", Got("FIRST_WIN") ~= nil, true)
        CK("two characters in the data", #ADDON.Achievements:Chars(), 2)
        CK("the first character's date is untouched", ForeverRollDB.achievements["Koala Bär-"].got.FIRST_WIN, ${env.eval('ForeverRollDB.achievements["Koala Bär-"].got.FIRST_WIN')})
      `);
      noFails(e);
    } finally {
      e.close();
    }
  }
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 4: history that exists is entered silently, per character and per list version
// ---------------------------------------------------------------------------------------------------
const ME = "Koala Bär";
const lstr = (s) => JSON.stringify(s);
function entry(id, ts, o) {
  const parts = o.parts.map((p) => `{ name = ${lstr(p[0])}, rollType = ${lstr(p[1])}, rollValue = ${p[2]}, isWinner = ${p[3] ? "true" : "false"} }`).join(", ");
  return `{ id = ${lstr(id)}, timestamp = ${ts}, itemLink = "|cff0070dd|Hitem:${o.item || 1}::::::::60:::::::|h[X]|h|r", itemName = "X", itemID = ${o.item || 1}, quality = ${o.q || 3},
    outcome = ${lstr(o.outcome || "WON")}, winner = ${o.winner ? lstr(o.winner) : "nil"}, winType = ${lstr(o.winType || "GREED")}, winRoll = ${o.winRoll || 50},
    ${o.inferred ? "inferred = true," : ""} ${o.deleted ? "deleted = true," : ""} participants = { ${parts} } }`;
}
const run = (id, char, items, o = {}) => `{ id = ${lstr(id)}, instanceName = "Todesminen", instanceID = 36, instanceType = ${lstr(o.type || "party")}, difficultyName = "Normal",
    startedAt = ${o.at || 900000}, updatedAt = ${(o.at || 900000) + 500}, ${char ? `char = ${lstr(char)},` : ""} roster = {}, items = { ${items.join(", ")} } }`;
const win = (id, ts, who, v, other) => entry(id, ts, { winner: who, winRoll: v, parts: [[ME, "GREED", who === ME ? v : other || 20, who === ME], ["Mira Wald", "GREED", who === ME ? other || 20 : v, who !== ME]] });
function history(extra = "") {
  return `{ schemaVersion = 2, config = {}, ${extra}
    runs = {
      ${run("A", ME, [
        win("a3", 900300, ME, 70),
        entry("a2", 900200, { winner: "Mira Wald", winRoll: 100, parts: [[ME, "GREED", 99, false], ["Mira Wald", "GREED", 100, true]] }),
        win("a1", 900100, ME, 60),
      ], { at: 900000 })},
      ${run("B", "Koala Fremd", [entry("b1", 900600, { winner: ME, q: 4, winRoll: 100, parts: [[ME, "GREED", 100, true]] })], { at: 901000 })},
      ${run("C", null, [entry("c1", 900700, { winner: ME, q: 4, parts: [[ME, "GREED", 3, true]] })], { at: 902000 })},
      ${run("D", ME, [
        entry("sim_d1", 900800, { winner: ME, q: 4, parts: [[ME, "GREED", 3, true]] }),
        entry("d2", 900810, { outcome: "CANCELLED", winner: ME, q: 4, parts: [[ME, "GREED", 3, true]] }),
        entry("d3", 900820, { winner: ME, q: 4, inferred: true, parts: [[ME, "GREED", 3, true]] }),
        entry("d4", 900830, { winner: ME, q: 4, deleted: true, parts: [[ME, "GREED", 3, true]] }),
      ], { at: 903000 })},
    },
    customRolls = {
      { id = "dr_me", kind = "DEATHROLL", minVal = 1, maxVal = 100, startedAt = 900400, char = ${lstr(ME)}, finished = true, loser = ${lstr(ME)}, winner = "Mira Wald",
        rolls = { { player = ${lstr(ME)}, value = 1, minVal = 1, maxVal = 100, timestamp = 900400 } } },
      { id = "c_nochar", kind = "CUSTOM", minVal = 1, maxVal = 100, startedAt = 900500, finished = false,
        rolls = { { player = ${lstr(ME)}, value = 100, minVal = 1, maxVal = 100, timestamp = 900500 } } },
      { id = "c_other", kind = "CUSTOM", minVal = 1, maxVal = 100, startedAt = 900510, char = "Koala Fremd", finished = false,
        rolls = { { player = ${lstr(ME)}, value = 1, minVal = 1, maxVal = 100, timestamp = 900510 } } },
    },
  }`;
}

matrix("C8/4: old history is entered silently at the first login: dates of the entries, nothing foreign, nothing doubtful, no toast", (env) => {
  env.login();
  env.run(`${PRE}
    local A = ADDON.Achievements
    CK("close call: date of its entry", Got("CLOSE_CALL"), 900200)
    CK("first win: the oldest triggering entry", Got("FIRST_WIN"), 900100)
    CK("sudden death from the own Deathroll", Got("SUDDEN_DEATH"), 900400)
    CK("nothing else: no foreign run, no run without a recorder, no simulation, no cancelled / guessed / deleted entry, no roll of nobody", GotCount(), 3)
    CK("the counting one has its ids, not a date", Prog("GREED_GOOD"), 2)
    CK("no toast queued", #A.queue, 0)
    CK("no toast shown", A.showing, nil)
    CK("no toast frame has been shown", ADDON.AchievementsUI.toast == nil or not ADDON.AchievementsUI.toast:IsShown(), true)
    Advance(60)
    CK("still no toast later", ADDON.AchievementsUI.toast == nil or not ADDON.AchievementsUI.toast:IsShown(), true)
    CK("scanned once for this list", Store().scan, A.VERSION)
    CK("the history itself is untouched", #ForeverRollDB.runs, 4)
  `);
  noFails(env);
}, { savedVariables: history() });

matrix("C8/4: a later update that adds achievements enters them silently; what is unlocked keeps its date; a scanned list is not read again", (env) => {
  env.login();
  env.run(`${PRE}
    CK("kept date", Got("FIRST_WIN"), 111)
    CK("the new ones from the history", Got("CLOSE_CALL"), 900200)
    CK("silently", #ADDON.Achievements.queue, 0)
    CK("no frame", ADDON.AchievementsUI.toast == nil or not ADDON.AchievementsUI.toast:IsShown(), true)
    CK("the progress of the counting one holds the old and the new ids once", Prog("GREED_GOOD"), 2)
  `);
  noFails(env);
}, { savedVariables: history(`achievements = { ["Koala Bär-"] = { got = { FIRST_WIN = 111 }, prog = { GREED_GOOD = { a1 = true } }, scan = 0 } },`) });

matrix("C8/4: a list that was scanned before is not scanned again (history added behind its back stays out)", (env) => {
  env.login();
  env.run(`${PRE}
    CK("nothing is unlocked by the history", GotCount(), 0)
    Advance(30)
    CK("not later either", GotCount(), 0)
  `);
  noFails(env);
}, { savedVariables: history(`achievements = { ["Koala Bär-"] = { got = {}, prog = {}, scan = 1 } },`) });

test("C8/4: the own name arrives late: nothing is saved before, nothing under a first name, the old history follows once it is certain", { skip }, () => {
  for (const client of CLIENTS) {
    for (const locale of LOCALES) {
      const e = fresh({ client, locale, sv: history() });
      try {
        e.run("PNAME = nil");
        e.login();
        e.run(`${PRE}
          CK("no name: no character data", next(ForeverRollDB.achievements), nil)
          Slash("ach")
          CK("the window says why it is empty", ADDON.AchievementsUI.frame.empty:IsShown(), true)
          CK("and no rows", ADDON.AchievementsUI.rows[1]:IsShown(), false)
          Slash("ach")
        `);
        if (client === "forever") {
          e.run(`${PRE} PNAME = "Koala" Advance(6)
            CK("only a first name (Forever has surnames): still nothing", next(ForeverRollDB.achievements), nil)
          `);
        }
        e.run(`${PRE} PNAME = "Koala Bär" Advance(6)
          CK("the full name is there: the data of this character exist", Store() ~= nil, true)
          CK("and nothing under any other key", #ADDON.Achievements:Chars(), 1)
          CK("history entered", Got("FIRST_WIN"), 900100)
        `);
        noFails(e);
      } finally {
        e.close();
      }
    }
  }
});

// ---------------------------------------------------------------------------------------------------
// 5/6: only own, real, final results; deleting or trimming takes nothing away and never doubles
// ---------------------------------------------------------------------------------------------------
matrix("C8/5: cancelled, deleted and cleared entries never unlock; neither does a roll somebody else won", (env) => {
  env.login();
  env.run(`${PRE}
    ADDON.History:RecordItemRoll({ id = "t_c", itemLink = Link(9201, "Gone"), itemName = "Gone", outcome = "CANCELLED", winner = PNAME, winType = "GREED", winRoll = 5, quality = 4,
      participants = { { name = PNAME, rollType = "GREED", rollValue = 5, isWinner = true } } })
    Settle()
    CK("a cancelled roll", GotCount(), 0)
    Duel1(60, 30, "Mira Wald", "GREED")
    CK("the roll of another player", GotCount(), 0)
    -- a win that is deleted before it is final
    Play({ rolls = { { PNAME, "GREED", 60 }, { "Mira Wald", "GREED", 30 } }, winner = PNAME })
    Advance(5)
    local run = ForeverRollDB.runs[1]
    CK("deleted", ADDON.History:DeleteEntry(run, run.items[1]), true)
    Settle()
    CK("a deleted entry unlocks nothing", GotCount(), 0)
    -- and a win that is removed by clearing the history before it is final
    Play({ rolls = { { PNAME, "GREED", 60 }, { "Mira Wald", "GREED", 30 } }, winner = PNAME })
    Advance(5) ADDON.History:ClearHistory() Settle()
    CK("cleared before it was final", GotCount(), 0)
  `);
  noFails(env);
});

matrix("C8/6: a deleted, cleared or trimmed history takes nothing that is unlocked; /reload and undo never count twice", (env, { client, locale }) => {
  env.login();
  env.run(`${PRE}
    Duel1(100, 30, PNAME, "GREED", { q = 4 })
    CK("three unlocks", GotCount(), 3)
    WinGreed(5)
    CK("six counted", Prog("GREED_GOOD"), 6)
    -- delete and bring back the last win, then a late roll line rewrites the same entry once more
    local run = ForeverRollDB.runs[1]
    local e = run.items[1]
    ADDON.History:DeleteEntry(run, e) Advance(2) CK("undone", ADDON.History:Undo(), "ENTRY") Advance(2)
    local r = ADDON.RollEngine.recentItemSessions[#ADDON.RollEngine.recentItemSessions]
    Rolled(r.rollID, "Torben Stein", "GREED", 12) Settle()
    CK("the same entry is not counted a second time", Prog("GREED_GOOD"), 6)
    -- the history is cleared and trimmed: what was counted stays
    ADDON.History:ClearHistory()
    CK("history is gone", #ForeverRollDB.runs, 0)
    CK("unlocks stay", GotCount(), 3)
    CK("progress stays", Prog("GREED_GOOD"), 6)
    ADDON.History:Undo() CK("an undo of the clear changes nothing", Prog("GREED_GOOD"), 6)
    Advance(5)
  `);
  const dump = env.dumpSavedVariables();
  // /reload: the same character continues; the history that came back is not read again
  const e2 = fresh({ client, locale, sv: dump });
  try {
    e2.run("CLOCK = 5000000") // the real clock of a later day (the mock restarts at the same second, and an id carries the second)
    e2.login();
    e2.run(`${PRE}
      CK("after /reload: the unlocks", GotCount(), 3)
      CK("after /reload: the progress", Prog("GREED_GOOD"), 6)
      WinGreed(3)
      CK("nine", Prog("GREED_GOOD"), 9)
      CK("not unlocked yet", Got("GREED_GOOD"), nil)
      WinGreed(1)
      CK("the tenth, although the history of the first six is long gone", Got("GREED_GOOD") ~= nil, true)
    `);
    noFails(e2);
  } finally {
    e2.close();
  }
  noFails(env);
});

matrix("C8/6: the ids of a list that is scanned again are not counted twice; a run that is pruned by the limit takes nothing", (env) => {
  env.login();
  env.run(`${PRE}
    CK("six Greed wins exist in the history, three were counted before: six, not nine", Prog("GREED_GOOD"), 6)
    ADDON:GetConfig().maxRuns = 25
    for i = 1, 30 do ADDON.History:CommitRun({ id = "x" .. i, instanceName = "X", instanceID = 5, startedAt = i, updatedAt = i, char = PNAME, roster = {}, items = { { id = "xi" .. i, outcome = "WON", participants = {} } } }) end
    CK("pruned", #ForeverRollDB.runs <= 31, true)
    CK("progress untouched", Prog("GREED_GOOD"), 6)
  `);
  noFails(env);
}, { savedVariables: `{ schemaVersion = 2, config = {},
  achievements = { ["Koala Bär-"] = { got = {}, prog = { GREED_GOOD = { w1 = true, w2 = true, w3 = true } }, scan = 0 } },
  runs = { ${run("W", ME, [1, 2, 3, 4, 5, 6].map((i) => win("w" + i, 900000 + i * 10, ME, 60)).reverse())} }, customRolls = {} }` });

// ---------------------------------------------------------------------------------------------------
// 7: the toast: collected while fighting or while a roll is open, shown afterwards, never in the way
// ---------------------------------------------------------------------------------------------------
const PRE2 = `${PRE}
  function Toast() return ADDON.AchievementsUI.toast end
  function ToastShown() local t = Toast() return t ~= nil and t:IsShown() end
  function ToastName() return Plain(Toast().name._t) end
  function Combat(on) COMBAT = on Fire(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED") end
  function Hit(a, b)
    local l1, b1, w1, h1 = ScreenRect(a) local l2, b2, w2, h2 = ScreenRect(b)
    return l1 < l2 + w2 and l2 < l1 + w1 and b1 < b2 + h2 and b2 < b1 + h1
  end
`;

matrix("C8/7: nothing is shown while fighting; the toast comes after the fight and goes by itself", (env) => {
  env.login();
  env.run(`${PRE2}
    Combat(true)
    Duel1(60, 30, PNAME, "GREED")
    CK("unlocked in the fight", Got("FIRST_WIN") ~= nil, true)
    CK("waiting", #ADDON.Achievements.queue, 1)
    Advance(30)
    CK("not shown in the fight", ToastShown(), false)
    Combat(false) Advance(3)
    CK("shown after the fight", ToastShown(), true)
    CK("it names the achievement", ToastName(), ADDON.Achievements:NameOf("FIRST_WIN"))
    CK("with the header", Plain(Toast().head._t), L("ACH_TOAST_HEAD"))
    Advance(7)
    CK("gone by itself", ToastShown(), false)
    CK("nothing left", ADDON.Achievements.showing == nil and #ADDON.Achievements.queue == 0, true)
    NoChat()
  `);
  noFails(env);
});

matrix("C8/7: a roll that is open holds the toast back (the whole time) and makes a toast that is showing step aside", (env) => {
  env.login();
  env.run(`${PRE2}
    local open = StartRoll("Offen", { id = 7701 })
    Roll(PNAME, 100, 100) Advance(2)
    CK("unlocked", Got("ROLL_100") ~= nil, true)
    for i = 1, 10 do Advance(3) CK("not while the roll is open (" .. i .. ")", ToastShown(), false) end
    Rolled(open, "Mira Wald", "GREED", 50) Won(open, "Mira Wald") ACTIVE = {}
    Advance(3)
    CK("the roll is decided: the toast comes", ToastShown(), true)
    -- a toast is showing and a new roll opens
    local r2 = StartRoll("Neu", { id = 7702 })
    CK("it steps aside at once", ToastShown(), false)
    CK("and waits for its turn again", #ADDON.Achievements.queue, 1)
    Advance(30) CK("still waiting while the roll is open", ToastShown(), false)
    Won(r2, "Mira Wald") ACTIVE = {} Advance(3)
    CK("back after the roll", ToastShown(), true)
    Advance(8) CK("gone", ToastShown(), false)
    -- a running Deathroll chain is no free moment either
    Duel1(60, 30, PNAME, "GREED") Advance(3) Advance(8)
    ADDON.RollEngine:StartDuel(100, 0, "Mira Wald")
    Roll("Mira Wald", 50, 100)
    Duel1(61, 30, PNAME, "GREED", { q = 4 })
    Advance(10) CK("not during a running chain", ToastShown(), false)
    Roll(PNAME, 1, 50) Advance(4)
    CK("after the chain", ToastShown(), true)
    NoChat()
  `);
  noFails(env);
});

matrix("C8/7: the toast is no click area and stays clear of the stage in both growth directions (cards, buttons, bar)", (env) => {
  env.login();
  env.run(`${PRE2}
    local S = ADDON.RollStageUI
    for _, dir in ipairs({ "DOWN", "UP" }) do
      ADDON:GetConfig().growDirection = dir S:ApplyLayout()
      for i = 1, 4 do StartRoll("Karte" .. dir .. i, { id = 7800 + i }) end
      ADDON.AchievementsUI:ShowToast({ "FIRST_WIN" }, false)
      local t = Toast()
      CK(dir .. ": the toast takes no mouse", t:IsMouseEnabled(), false)
      CK(dir .. ": a pass-all button is there", S.passAllBtn:IsShown(), true)
      CK(dir .. ": clear of the pass-all button", Hit(t, S.passAllBtn), false)
      CK(dir .. ": clear of the stage bar", Hit(t, S.anchor), false)
      local n = 0
      for _, c in ipairs(S.activeCards) do if c:IsShown() then n = n + 1 CK(dir .. ": clear of a card", Hit(t, c), false) end end
      CK(dir .. ": there were cards", n >= 2, true)
      local l, b, w, h = ScreenRect(t)
      CK(dir .. ": on the screen", l >= 0 and b >= 0 and l + w <= 1920 and b + h <= 1080, true)
      ADDON.AchievementsUI:HideToast()
      for _, c in ipairs({ table.unpack(S.activeCards) }) do S:DismissCard(c.session.id) end
      ACTIVE = {}
    end
    local found = false
    for _, name in ipairs(UISpecialFrames) do if name == "ForeverRollAchievementToast" then found = true end end
    CK("Escape does not close it (it is not a window)", found, false)
  `);
  noFails(env);
});

matrix("C8/7: several unlocks come one after the other, many at once come as one summary", (env) => {
  env.login();
  env.run(`${PRE2}
    Combat(true)
    Duel1(100, 30, PNAME, "GREED", { q = 4 })
    CK("three unlocked", GotCount(), 3)
    Combat(false)
    local seen, order, shownTogether = {}, {}, 0
    for i = 1, 160 do
      Advance(0.25)
      if ToastShown() then
        local n = ToastName()
        if not seen[n] then seen[n] = true order[#order + 1] = n end
      end
    end
    CK("three different toasts", #order, 3)
    CK("one at a time, each one on its own", Toast():IsShown(), false)
    CK("nothing left", #ADDON.Achievements.queue, 0)
    -- five at once: Disenchant (Need-like category), epic, 100, raid, first win
    INST = { true, "raid", "Geschmolzener Kern", 409 } Fire("PLAYER_ENTERING_WORLD")
    Combat(true)
    Play({ q = 4, rolls = { { PNAME, "DE", 100 }, { "Mira Wald", "DE", 50 } }, winner = PNAME }) Settle()
    CK("five more? no: only the new ones", GotCount(), 3 + 2)
  `);
  noFails(env);
});

matrix("C8/7: more than a handful at once: one summary, then nothing more", (env) => {
  env.login();
  env.run(`${PRE2}
    INST = { true, "raid", "Geschmolzener Kern", 409 } Fire("PLAYER_ENTERING_WORLD")
    Combat(true)
    Play({ q = 4, rolls = { { PNAME, "DE", 100 }, { "Mira Wald", "DE", 50 } }, winner = PNAME }) Settle()
    CK("five unlocked", GotCount(), 5)
    CK("collected", #ADDON.Achievements.queue, 5)
    Combat(false) Advance(3)
    CK("one summary", ToastShown(), true)
    CK("with the count", Plain(Toast().head._t), L("ACH_TOAST_MANY", 5))
    CK("and the way to the overview", Plain(Toast().name._t), L("ACH_TOAST_MANY_SUB"))
    CK("nothing is left to show", #ADDON.Achievements.queue, 0)
    Advance(7) CK("gone", ToastShown(), false)
    Advance(30) CK("and no second toast", ToastShown(), false)
  `);
  noFails(env);
});

matrix("C8/7: hidden UI (Alt+Z): the toast still ends, nothing hangs, the next unlock shows again", (env) => {
  env.login();
  env.run(`${PRE2}
    UIParent:Hide()
    Duel1(60, 30, PNAME, "GREED")
    CK("it was started", ADDON.Achievements.showing ~= nil, true)
    CK("nobody can see it", Toast():IsVisible(), false)
    Advance(8)
    CK("it ended all the same", ADDON.Achievements.showing, nil)
    CK("and is hidden", ToastShown(), false)
    UIParent:Show()
    Duel1(100, 30, PNAME, "GREED")
    CK("the next one shows", ToastShown(), true)
    Advance(8) CK("and goes", ToastShown(), false)
    Advance(200)
    CK("no timer is left hanging", ADDON.Achievements.pumpPending == nil and ADDON.Achievements.sweepPending == nil, true)
  `);
  noFails(env);
});

matrix("C8/7: toasts that wait at logout are gone, the unlock is not", (env, { client, locale }) => {
  env.login();
  env.run(`${PRE2}
    Combat(true)
    Duel1(100, 30, PNAME, "GREED", { q = 4 })
    CK("waiting", #ADDON.Achievements.queue, 3)
  `);
  const dump = env.dumpSavedVariables();
  const e2 = fresh({ client, locale, sv: dump });
  try {
    e2.run("CLOCK = 5000000");
    e2.login();
    e2.run(`${PRE2}
      CK("the unlocks are there", GotCount(), 3)
      Advance(60)
      CK("but nobody shows them again", ToastShown() or #ADDON.Achievements.queue > 0, false)
    `);
    noFails(e2);
  } finally {
    e2.close();
  }
  noFails(env);
});

matrix("C8/8: the option is on by default and in the options window; off: still unlocked, silently, and nothing shows up later", (env) => {
  env.login();
  env.run(`${PRE2}
    CK("default on", ADDON:GetConfig().showAchievements, true)
    ADDON.ConfigUI:Toggle()
    local c
    for _, ctrl in ipairs(ADDON.ConfigUI.controls) do if ctrl.key == "showAchievements" then c = ctrl end end
    CK("the option is in the window", c ~= nil, true)
    CK("with its label", c.label._t, L("CFG_SHOW_ACH"))
    CK("checked", c.widget:GetChecked(), true)
    Combat(true) Duel1(100, 30, PNAME, "GREED", { q = 4 })
    CK("three waiting", #ADDON.Achievements.queue, 3)
    c.widget:SetChecked(false) c.widget._s.OnClick(c.widget)
    CK("off", ADDON:GetConfig().showAchievements, false)
    CK("the waiting toasts are dropped", #ADDON.Achievements.queue, 0)
    Combat(false)
    WinGreed(1) Duel1(100, 5, PNAME, "NEED", { q = 4 })
    Advance(60)
    CK("still unlocked: Need win count / date", Prog("NEED_FIVE"), 1)
    CK("no toast frame is shown", ToastShown(), false)
    Duel1(5, 4, PNAME, "GREED")
    CK("a new unlock is silent too", GotCount(), 4)
    CK("silent", ToastShown() or #ADDON.Achievements.queue > 0, false)
    c.widget:SetChecked(true) c.widget._s.OnClick(c.widget)
    Advance(60)
    CK("switching it on shows nothing of the past", ToastShown() or #ADDON.Achievements.queue > 0, false)
    Slash("ach")
    local U = ADDON.AchievementsUI
    local unlocked = 0
    for i = 1, 7 do if U.rows[i]:IsShown() and Plain(U.rows[i].status._t):find(Plain(L("ACH_UNLOCKED_ON", "")), 1, true) then unlocked = unlocked + 1 end end
    CK("the overview lists them", unlocked >= 2, true)
    -- the settings reset brings the option back and takes no achievement away
    c.widget:SetChecked(false) c.widget._s.OnClick(c.widget)
    local n = GotCount()
    ADDON:ResetConfigToDefaults()
    CK("settings reset: option back", ADDON:GetConfig().showAchievements, true)
    CK("settings reset: achievements stay", GotCount(), n)
    ADDON.History:ClearHistory()
    CK("clear history: achievements stay", GotCount(), n)
  `);
  noFails(env);
});

matrix("C8/8: the options window still fits every control in its panel (the new option included)", (env) => {
  env.login();
  env.run(`${PRE2}
    ADDON.ConfigUI:Toggle()
    for i, p in ipairs(ADDON.ConfigUI.panels) do
      local pl, pb, pw, ph = ScreenRect(p)
      for _, child in ipairs(p._children or {}) do
        local l, b, w, h = ScreenRect(child)
        if l < pl - 1 or l + w > pl + pw + 1 or b < pb - 1 or b + h > pb + ph + 1 then CK("tab " .. i .. " child inside", false, true) end
      end
    end
    for _, loc in ipairs({ "enUS", "deDE" }) do
      ForeverRollDB.config.locale = loc ADDON.ConfigUI:RefreshLocale()
      local label
      for _, ctrl in ipairs(ADDON.ConfigUI.controls) do if ctrl.key == "showAchievements" then label = ctrl.label end end
      CK(loc .. ": the label fits its column (the next column starts 270 px further)", label:GetStringWidth() + 26 <= 270 - 6 + 20, true)
      CK(loc .. ": the tooltip text exists", L("CFG_SHOW_ACH_TT") ~= "CFG_SHOW_ACH_TT", true)
    end
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 9: the overview
// ---------------------------------------------------------------------------------------------------
matrix("C8/9: /fr achievements and /fr ach show unlocked ones with their date, locked ones with the condition, counting ones with progress", (env) => {
  env.login();
  env.run(`${PRE2}
    Duel1(100, 30, PNAME, "GREED", { q = 4 })
    WinGreed(2)
    local A, U = ADDON.Achievements, ADDON.AchievementsUI
    Slash("ach")
    CK("the window is open", U.frame:IsShown(), true)
    CK("Escape closes it (like the other windows)", (function() for _, n in ipairs(UISpecialFrames) do if n == "ForeverRollAchievementsFrame" then return true end end return false end)(), true)
    Slash("achievements") CK("the long form toggles it", U.frame:IsShown(), false)
    Slash("achievements") CK("and opens it again", U.frame:IsShown(), true)
    local shown = 0 for _, r in ipairs(U.rows) do if r:IsShown() then shown = shown + 1 end end
    CK("seven rows on the first page", shown, 7)
    CK("title", Plain(U.frame.title._t), L("ACH_TITLE"))
    CK("count", U.frame.count._t, L("ACH_COUNT", 3, #A.DEFS))
    CK("character", U.frame.charBtn._t, L("ACH_CHAR", "Koala Bär"))
    CK("a locked one: name", Plain(U.rows[1].name._t), A:NameOf("CLOSE_CALL"))
    CK("a locked one: the condition", U.rows[1].desc._t, A:TextOf("CLOSE_CALL"))
    CK("a locked one: status", Plain(U.rows[1].status._t), L("ACH_LOCKED"))
    CK("a counting one: progress", Plain(U.rows[2].status._t), L("ACH_LOCKED_PROGRESS", 3, 10))
    CK("an unlocked one: date", Plain(U.rows[7].status._t), L("ACH_UNLOCKED_ON", date("%Y-%m-%d", Got("FIRST_WIN"))))
    CK("an unlocked one: still its description", U.rows[7].desc._t, A:TextOf("FIRST_WIN"))
    CK("page text", U.frame.pageText._t, L("ACH_PAGE", 1, 2))
    U.frame.nextBtn._s.OnClick(U.frame.nextBtn)
    shown = 0 for _, r in ipairs(U.rows) do if r:IsShown() then shown = shown + 1 end end
    CK("six rows on the second page", shown, 6)
    CK("the second page starts with the eighth", Plain(U.rows[1].name._t), A:NameOf("NEED_FIVE"))
    CK("an epic win: unlocked", Plain(U.rows[3].status._t):find(Plain(L("ACH_UNLOCKED_ON", "")), 1, true) ~= nil, true)
    U.frame._s.OnMouseWheel(U.frame, 1) CK("the wheel goes back", U.page, 1)
    Slash("help")
    CK("the help names the command", table.concat(PRINTS, "\\n"):find(L("HELP_ACH"), 1, true) ~= nil, true)
    NoChat()
  `);
  noFails(env);
});

matrix("C8/9: character switch like the statistics; the window is read only for the other character", (env) => {
  env.login();
  env.run(`${PRE2}
    Duel1(60, 30, PNAME, "GREED")
    ForeverRollDB.achievements["Fia Nacht-Mondfels"] = { got = { ROLL_1 = 1000100 }, prog = { GREED_GOOD = { a = true, b = true } }, scan = 1 }
    local A, U = ADDON.Achievements, ADDON.AchievementsUI
    Slash("ach")
    CK("my own first", U.frame.charBtn._t, L("ACH_CHAR", "Koala Bär"))
    U.frame.charBtn._s.OnClick(U.frame.charBtn)
    local labels = {}
    for _, b in ipairs(ADDON.ChoiceMenu.frame.buttons) do if b:IsShown() and b.item then labels[#labels + 1] = Plain(b.item.label) end end
    CK("two characters in the menu (the realm of the other is shown)", table.concat(labels, "|"), "Fia Nacht (Mondfels)|Koala Bär")
    for _, b in ipairs(ADDON.ChoiceMenu.frame.buttons) do if b:IsShown() and b.item and b.item.value == "Fia Nacht-Mondfels" then b._s.OnClick(b) end end
    CK("the other character", U.frame.charBtn._t, L("ACH_CHAR", "Fia Nacht (Mondfels)"))
    CK("its count", U.frame.count._t, L("ACH_COUNT", 1, #A.DEFS))
    CK("its progress", Plain(U.rows[2].status._t), L("ACH_LOCKED_PROGRESS", 2, 10))
    CK("its unlock", Plain(U.rows[6].status._t):find(Plain(L("ACH_UNLOCKED_ON", "")), 1, true) ~= nil, true)
    CK("mine are not shown there", Plain(U.rows[7].status._t), L("ACH_LOCKED"))
    CK("looking does not change anything", Got("FIRST_WIN") ~= nil and ForeverRollDB.achievements["Fia Nacht-Mondfels"].got.ROLL_1, 1000100)
  `);
  noFails(env);
});

matrix("C8/9: every label fits in both languages (rows, buttons, toast); the window is a window like the others", (env) => {
  env.login();
  env.run(`${PRE2}
    Duel1(100, 30, PNAME, "GREED", { q = 4 })
    local A, U = ADDON.Achievements, ADDON.AchievementsUI
    Slash("ach")
    local f = U.frame
    CK("movable by its title like the other windows", f:IsMouseEnabled() and f._s.OnDragStart ~= nil and f._s.OnDragStop ~= nil, true)
    for _, loc in ipairs({ "enUS", "deDE" }) do
      ForeverRollDB.config.locale = loc
      for page = 1, 2 do
        U.page = page U:Refresh()
        for i, row in ipairs(U.rows) do
          if row:IsShown() then
            local where = loc .. " page " .. page .. " row " .. i
            CK(where .. ": name fits", row.name:GetStringWidth() <= row.name:GetWidth(), true)
            CK(where .. ": status fits", row.status:GetStringWidth() <= row.status:GetWidth(), true)
            CK(where .. ": the condition fits in two lines", row.desc:GetStringWidth() <= 2 * row.desc:GetWidth() - 20, true)
            local l, b, w, h = ScreenRect(row)
            local fl, fb, fw, fh = ScreenRect(f)
            CK(where .. ": inside the window", l >= fl and l + w <= fl + fw and b >= fb and b + h <= fb + fh, true)
          end
        end
      end
      CK(loc .. ": character button fits", f.charBtn:GetStringWidth() + 8 <= f.charBtn:GetWidth(), true)
      CK(loc .. ": back / more fit", f.prevBtn:GetStringWidth() + 8 <= f.prevBtn:GetWidth() and f.nextBtn:GetStringWidth() + 8 <= f.nextBtn:GetWidth(), true)
      CK(loc .. ": the note fits in two lines", f.note:GetStringWidth() <= 2 * f.note:GetWidth() - 20, true)
      CK(loc .. ": count fits", f.count:GetStringWidth() <= f.count:GetWidth(), true)
      for _, d in ipairs(A.DEFS) do
        U:ShowToast({ d.id }, false)
        local t = Toast()
        CK(loc .. " toast " .. d.id .. ": name", t.name:GetStringWidth() <= t.name:GetWidth(), true)
        CK(loc .. " toast " .. d.id .. ": two lines", t.desc:GetStringWidth() <= 2 * t.desc:GetWidth() - 20, true)
      end
      U:ShowToast({ "a", "b", "c", "d" }, true)
      CK(loc .. " summary fits", Toast().head:GetStringWidth() <= Toast().head:GetWidth() and Toast().name:GetStringWidth() <= Toast().name:GetWidth(), true)
      U:HideToast()
    end
    ForeverRollDB.config.locale = "AUTO"
    f:Hide() CK("the window closes", f:IsShown(), false)
  `);
  noFails(env);
});

matrix("C8/9: switching the language while the window is open changes its texts", (env) => {
  env.login();
  env.run(`${PRE2}
    Slash("ach")
    ForeverRollDB.config.locale = "enUS" ADDON.ConfigUI:Toggle() ADDON.ConfigUI:RefreshLocale()
    ADDON.AchievementsUI:RefreshLocale()
    CK("english", Plain(ADDON.AchievementsUI.rows[1].name._t), "Off by a Whisker")
    ForeverRollDB.config.locale = "deDE" ADDON.AchievementsUI:RefreshLocale()
    CK("german", Plain(ADDON.AchievementsUI.rows[1].name._t), "Knapp daneben ist auch vorbei")
    ForeverRollDB.config.locale = "AUTO"
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 10: a broken check, damaged data, cost
// ---------------------------------------------------------------------------------------------------
matrix("C8/10: a check that throws is reported once, never disturbs the roll or the history, and the others still work", (env) => {
  env.login();
  env.run(`${PRE2}
    local A = ADDON.Achievements
    A.BY_ID.FIRST_WIN.item = function() error("boom") end
    A.BY_ID.NEED_FIVE.item = function() return nil + 1 end
    for i = 1, 3 do Duel1(60 + i, 30, PNAME, "GREED", { q = 4 }) Advance(1) end
    CK("the history has all three rolls", #ForeverRollDB.runs[1].items, 3)
    CK("the broken check unlocked nothing", Got("FIRST_WIN"), nil)
    CK("the others work", Got("EPIC_WIN") ~= nil, true)
    local n = 0
    for _, p in ipairs(PRINTS) do if p:find('"' .. A:NameOf("FIRST_WIN") .. '"', 1, true) then n = n + 1 end end
    CK("reported exactly once for three rolls", n, 1)
    local m = 0
    for _, p in ipairs(PRINTS) do if p:find('"' .. A:NameOf("NEED_FIVE") .. '"', 1, true) then m = m + 1 end end
    CK("a second broken check is reported too, once", m, 1)
    A.BY_ID.EPIC_WIN.chain = nil
    A.BY_ID.ROLL_100.roll = function() error("boom2") end
    Roll(PNAME, 50, 100) Roll("Mira Wald", 3, 100) Advance(2)
    CK("a broken free-roll check does not stop the roll record", ForeverRollDB.customRolls[1].rolls[1].value, 50)
    ADDON.RollEngine:StartDuel(100, 0, "Mira Wald") Roll(PNAME, 1, 100) Advance(2)
    CK("nor the chain", ForeverRollDB.customRolls[1].finished, true)
    A.BY_ID.SUDDEN_DEATH.chain = function() error("boom3") end
    ADDON.RollEngine:StartDuel(100, 0, "Mira Wald") Roll(PNAME, 1, 100) Advance(2)
    CK("a broken chain check: record is there", ForeverRollDB.customRolls[1].finished, true)
    CK("no Lua error reached the player's screen as an error: the roll stage is alive", ADDON.RollStageUI.anchor ~= nil, true)
  `);
  noFails(env);
});

matrix("C8/10: damaged and old entries throw nothing, at login and on every roll", (env) => {
  env.login();
  env.run(`${PRE2}
    local n = 0 for _, p in ipairs(PRINTS) do if p:find(L("ACH_ERR", "", ""):sub(1, 12), 1, true) then n = n + 1 end end
    CK("no check failed on the damaged data", n, 0)
    Duel1(60, 30, PNAME, "GREED")
    CK("a normal roll still unlocks", Got("FIRST_WIN") ~= nil, true)
    CK("without a single failure message", (function() for _, p in ipairs(PRINTS) do if p:find(L("ACH_ERR", "", ""):sub(1, 12), 1, true) then return false end end return true end)(), true)
  `);
  noFails(env);
}, { savedVariables: `{ schemaVersion = 2, config = {}, achievements = { ["Koala Bär-"] = { got = "x", prog = 5 }, ["Weird"] = 7, [3] = {} },
  runs = { { char = "Koala Bär", items = {} }, { char = "Koala Bär", items = { { participants = "x", outcome = "WON", winner = 5 },
    { participants = { {}, { name = "Fremd", rollType = 3, rollValue = "x" }, { name = "Koala Bär", rollType = "GREED", rollValue = 1e300 } }, outcome = "WON", winner = "Koala Bär", id = {} },
    { participants = { { name = "Koala Bär", rollType = "GREED", rollValue = 0/0 } }, outcome = "ALL_PASSED", id = 12 } } }, { char = 5, items = {} } },
  customRolls = { { char = "Koala Bär", kind = "DEATHROLL", finished = true, rolls = {} }, { char = "Koala Bär", kind = "DEATHROLL", finished = true, rolls = { {}, { player = "Koala Bär", value = "x" } } },
    { char = "Koala Bär", kind = "CUSTOM", rolls = { { player = "Koala Bär", value = "x", minVal = "a", maxVal = {} } } } } }` });

matrix("C8/10: a roll costs no evaluation of the history: checks run for the one entry, once it has settled", (env) => {
  env.login();
  env.run(`${PRE2}
    local A = ADDON.Achievements
    -- a big history
    local items = {}
    for i = 1, 1500 do items[i] = { id = "bulk" .. i, timestamp = 900000 + i, outcome = "WON", winner = "Mira Wald", winType = "GREED", winRoll = 50, itemLink = Link(5, "B"), itemID = 5,
      participants = { { name = PNAME, rollType = "GREED", rollValue = 10, isWinner = false }, { name = "Mira Wald", rollType = "GREED", rollValue = 50, isWinner = true } } } end
    table.insert(ForeverRollDB.runs, { id = "big", instanceName = "Big", instanceID = 5, instanceType = "party", startedAt = 1, updatedAt = 1, char = PNAME, roster = {}, items = items })
    local calls = 0
    for _, d in ipairs(A.DEFS) do
      for _, field in ipairs({ "item", "roll", "chain" }) do
        local f = d[field]
        if f then d[field] = function(...) calls = calls + 1 return f(...) end end
      end
    end
    local r = Play({ rolls = { { PNAME, "GREED", 60 }, { "Mira Wald", "GREED", 30 } }, winner = PNAME })
    Rolled(r, "Torben Stein", "GREED", 5)
    CK("nothing is evaluated while the roll is recorded", calls, 0)
    Advance(30)
    CK("once it has settled: the checks of one entry only", calls > 0 and calls <= #A.DEFS, true)
    CK("and the win is there", Got("FIRST_WIN") ~= nil, true)
    local before = calls
    Advance(300) CK("no periodic scan of the history", calls, before)
  `);
  noFails(env);
});

matrix("C8/10: a raid roll with 40 players: the checks work on a big roll", (env) => {
  env.login();
  env.run(`${PRE2}
    INST = { true, "raid", "Geschmolzener Kern", 409 } Fire("PLAYER_ENTERING_WORLD")
    local r = StartRoll("Raidbeute", { id = 8801, q = 4 })
    for i = 1, 39 do Rolled(r, "Raider" .. i .. " Stein", "NEED", i * 2) end
    Rolled(r, PNAME, "NEED", 40)
    Won(r, "Raider39 Stein") ACTIVE = {}
    CK("forty are in the entry", #ForeverRollDB.runs[1].items[1].participants, 40)
    Advance(25)
    CK("the same number as player 20 (soulmates)", Got("SOULMATES") ~= nil, true)
    CK("a lost raid roll gives no raid win", Got("RAID_WIN"), nil)
    local r2 = StartRoll("Mehr", { id = 8802, q = 4 })
    for i = 1, 39 do Rolled(r2, "Raider" .. i .. " Stein", "GREED", i) end
    Rolled(r2, PNAME, "NEED", 7)
    Won(r2, PNAME) ACTIVE = {} Advance(25)
    CK("a raid win with a Need 7 against 39 others", Got("RAID_WIN") ~= nil and Got("LOW_WIN") ~= nil, true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 11: nothing goes into a chat; the data does not disturb the web parser
// ---------------------------------------------------------------------------------------------------
matrix("C8/11: nothing of this goes into any chat: unlocks, toasts, the overview, the commands", (env) => {
  env.login();
  env.run(`${PRE2}
    Fire("GROUP_ROSTER_UPDATE")
    Combat(true) Duel1(100, 30, PNAME, "GREED", { q = 4 }) Combat(false) Advance(30)
    Slash("ach") Slash("achievements") Slash("ach") Slash("help")
    ADDON.AchievementsUI.frame.nextBtn._s.OnClick(ADDON.AchievementsUI.frame.nextBtn)
    for i, p in ipairs(PRINTS) do CK("the print is local only", type(p), "string") end
    NoChat()
    CK("no key press, no roll, no pass was made for the player", ROLLED_N, 0)
  `);
  noFails(env);
});

test("C8/11: the new field in ForeverRollDB does not disturb the web parser (it reads the AH data base and ignores the rest)", { skip }, async () => {
  const { parseSavedVariablesLua, DEMO_SAVED_VARIABLES_LUA } = await import("../js/luaParser.js");
  const env = fresh({ client: "forever", locale: "enUS", sv: history() });
  let dump;
  try {
    env.login();
    dump = env.dumpSavedVariables();
  } finally {
    env.close();
  }
  assert.ok(dump.includes("achievements"), "the dump holds the new field");
  const alone = parseSavedVariablesLua(DEMO_SAVED_VARIABLES_LUA);
  const together = parseSavedVariablesLua(`${DEMO_SAVED_VARIABLES_LUA}\nForeverRollDB = ${dump}\n`);
  assert.deepEqual(together, alone);
  assert.throws(() => parseSavedVariablesLua(`ForeverRollDB = ${dump}`), /ForeverAHProfitDB/);
});
