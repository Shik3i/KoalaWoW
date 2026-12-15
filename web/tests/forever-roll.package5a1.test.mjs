// ForeverRoll package 5a, part 1: C10 the raid roll mode (/fr raid, Main spec 1-100, Off spec 1-99).
// Everything runs through the real flow: slash command, chat lines, events, clicks on the card's button.
import assert from "node:assert/strict";
import test from "node:test";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { matrix, withEnv, skip } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);
const ADDON_DIR = process.env.FR_ADDON_DIR || path.join(path.dirname(fileURLToPath(import.meta.url)), "../../addon/ForeverRoll");

// Lua helpers shared by the tests
const PRE = `
  function Raid(arg) SlashCmdList.FOREVERROLL("raid " .. arg) end
  function RS() return ADDON.RaidRoll.active end
  function RCard(s) for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session == (s or RS()) then return c end end end
  function Lines(c) local o = {} for _, l in ipairs(c.lines) do if l:IsShown() then o[#o + 1] = l._t end end return o end
  function Plain(t) return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  function Click(c) Advance(0.3) c.duelBtn._s.OnClick(c.duelBtn) end
  function Printed(key, ...) return table.concat(PRINTS, "\\n"):find(ADDON:L(key, ...), 1, true) ~= nil end
  function Has(text, sub) return tostring(text):find(sub, 1, true) ~= nil end
  function Group(n) Party(n) Fire("GROUP_ROSTER_UPDATE") Advance(100) end
  function Raid40()
    PARTY = {} PARTYCLASS = {}
    for i = 1, 40 do PARTY["raid" .. i] = "Held" .. i .. " Test" PARTYCLASS["raid" .. i] = "WARRIOR" end
    RAID, GROUP = true, 40
    Fire("GROUP_ROSTER_UPDATE") Advance(100)
  end
  function CustomGroupWith(name, value)
    for _, g in ipairs(ADDON.RollEngine.activeCustomGroups) do
      for _, r in ipairs(g.rolls) do if r.player == name and r.value == value then return g end end
    end
  end
  function Valid(t)
    local i, color, link = 1, 0, 0
    while true do
      local p = t:find("|", i, true)
      if not p then break end
      local d = t:sub(p + 1, p + 1)
      if d == "|" then i = p + 2
      elseif d == "c" and t:find("^%x%x%x%x%x%x%x%x", p + 2) then color = color + 1 i = p + 10
      elseif d == "c" and t:find("^nIQ%d:", p + 2) then color = color + 1 i = p + 7 -- Forever: named quality colour
      elseif d == "r" then color = color - 1 i = p + 2
      elseif d == "H" then local e = t:find("|h", p + 2, true) if not e then return false end link = link + 1 i = e + 2
      elseif d == "h" then link = link - 1 i = p + 2
      else return false end
    end
    return color == 0 and link == 0
  end
`;

// ---------------------------------------------------------------------------------------------------
// 1: the command
// ---------------------------------------------------------------------------------------------------
matrix("C10/1: /fr raid starts a round (15 s default, 5-120 s), stop ends it, nothing gives help, bad input is reported", (env) => {
  env.login();
  env.run(`${PRE}
    Group(2)
    Raid("")
    CK("no argument: the help", Printed("HELP_RAID"), true)
    CK("no round from help", RS(), nil)
    PRINTS = {} SlashCmdList.FOREVERROLL("whatever")
    CK("the command list names it", Printed("HELP_RAID"), true)

    local bad = { "abc 3", "4", "121", "0", "-5", "15.5", "|cffa335ee|Hitem:1|h[Kaputt", "x|Hitem:1|h[A]|h y", string.rep("x", 90), "9999999999999999999999" }
    for _, a in ipairs(bad) do
      PRINTS = {} Raid(a)
      CK("rejected: " .. a, RS(), nil)
      CK("reported once: " .. a, #PRINTS, 1)
    end

    PRINTS = {} Raid("Thunderfury")
    local s = RS()
    CK("default length", s.seconds, 15)
    CK("ends in 15 s", s.endsAtGT - GetTime(), 15)
    CK("plain text is the item", s.itemName, "Thunderfury")
    CK("no link", s.itemLink, nil)
    CK("started message", Printed("RAID_STARTED", "Thunderfury", 15), true)
    CK("a card", RCard() ~= nil, true)
    Raid("stop")
    CK("stopped", s.phase, "ENDED")
    CK("stop message", Printed("RAID_STOPPED"), true)
    PRINTS = {} Raid("stop")
    CK("nothing to stop", Printed("RAID_STOP_NONE"), true)

    local link = Link(19019, "Thunderfury")
    Raid(link .. " 30")
    CK("link kept as typed (capitals)", RS().itemLink, link)
    CK("name from the link", RS().itemName, "Thunderfury")
    CK("30 s", RS().seconds, 30)
    Raid("STOP")
    Raid("5") CK("5 s, no item", RS().seconds == 5 and RS().itemName == nil, true) Raid("stop")
    Raid("120") CK("120 s", RS().seconds, 120) Raid("stop")
    Raid("Dolch des Todes 45") CK("text with blanks", RS().itemName, "Dolch des Todes") CK("45 s", RS().seconds, 45) Raid("stop")

    ADDON:GetConfig().contextModes[ADDON:GetContext()] = "OFF"
    PRINTS = {} local before = RS() Raid("Ring")
    CK("off place: reported", Printed("RAID_ERR_OFF"), true)
    CK("off place: nothing new", RS() == before, true)
    CK("never sent, never rolled", #SENT_LINES + #RANDOM_RESULTS_SAFE() + ROLLED_N, 0)
  `.replace("#RANDOM_RESULTS_SAFE()", "#RANDOM_ROLLS"));
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 2: one round at a time
// ---------------------------------------------------------------------------------------------------
matrix("C10/2: only one round; a second start says so and replaces nothing", (env) => {
  env.login();
  env.run(`${PRE}
    Group(2)
    Raid("Item A 20") local first = RS()
    Advance(5) PRINTS = {}
    Raid("Item B 30")
    CK("same round", RS() == first, true)
    CK("reported with the time left", Printed("RAID_ERR_BUSY", 15), true)
    CK("item untouched", first.itemName, "Item A")
    local n = 0 for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.kind == "RAID" then n = n + 1 end end
    CK("one card", n, 1)
    Roll("Mira Wald", 50)
    CK("still counting", #first.rolls, 1)
    Advance(16)
    CK("ended", first.phase, "ENDED")
    Raid("Item B 30")
    CK("a new one may start after the end", RS() ~= first and RS().itemName == "Item B", true)
    CK("the old result is untouched", first.winner, "Mira Wald")
    Roll("Torben Stein", 99)
    CK("the new round counts", #RS().rolls, 1) CK("the old one does not", #first.rolls, 1)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 3: Main spec 1-100, Off spec 1-99, shown apart, Main always wins
// ---------------------------------------------------------------------------------------------------
matrix("C10/3: Main spec beats Off spec whatever the numbers; the two are listed apart", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    Raid("Beil 15")
    Roll("Torben Stein", 99, 99) Roll("Mira Wald", 20) Roll("Lena Frost", 45, 99) Roll(PNAME, 60)
    local s, c = RS(), RCard()
    local lines = Lines(c)
    CK("four lines", #lines, 4)
    CK("1: my Main 60", Has(Plain(lines[1]), "Koala Bär - Main 60"), true)
    CK("2: Main 20", Has(Plain(lines[2]), "Mira Wald - Main 20"), true)
    CK("3: Off 99", Has(Plain(lines[3]), "Torben Stein - Off 99"), true)
    CK("4: Off 45", Has(Plain(lines[4]), "Lena Frost - Off 45"), true)
    CK("count in the line under the title", Has(c.subText._t, "Main 2") and Has(c.subText._t, "Off 2"), true)
    Advance(15)
    CK("ended", s.phase, "ENDED")
    CK("Main wins with 60 over Off 99", s.winner, PNAME)
    CK("spec", s.winSpec, "MAIN")
    CK("the card says so", Has(c.subText._t, ADDON:L("RAID_SUB_WON", "Koala Bär", "Main")), true)
    local stored = ForeverRollDB.customRolls[1]
    CK("history: kind", stored.kind, "RAID") CK("item", stored.itemName, "Beil") CK("winner", stored.winner, PNAME)
    CK("finished", stored.finished, true) CK("all four rolls", #stored.rolls, 4)
    local specs = {} for _, r in ipairs(stored.rolls) do specs[r.player] = r.spec end
    CK("specs kept", specs["Mira Wald"] .. specs["Torben Stein"], "MAINOFF")

    -- Off spec only: the highest Off roll wins
    Raid("Gürtel 10") local t = RS()
    Roll("Mira Wald", 12, 99) Roll("Lena Frost", 80, 99) Roll("Torben Stein", 100, 100)
    CK("a Main roll beats every Off roll", (function() Advance(10) return t.winner end)(), "Torben Stein")
    Raid("Hose 10") local u = RS()
    Roll("Mira Wald", 12, 99) Roll("Lena Frost", 80, 99)
    Advance(10)
    CK("Off winner", u.winner, "Lena Frost") CK("Off spec", u.winSpec, "OFF")
    CK("nothing sent", #SENT_LINES, 0)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 4: first roll counts, repeats are marked, other ranges are not part of the round
// ---------------------------------------------------------------------------------------------------
matrix("C10/4: the first roll of a player counts (also across specs); repeats are marked; other ranges stay out", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    Raid("Ring 15")
    Roll("Mira Wald", 30) Roll("Mira Wald", 99, 99) Roll("Mira Wald", 95)
    Roll("Torben Stein", 50)
    Roll("Torben Stein", 70, 50)
    local s = RS()
    CK("four rolls in the round (the 1-50 roll is not one)", #s.rolls, 4)
    CK("first counts", not s.rolls[1].ignored, true)
    CK("second (other spec) is marked", s.rolls[2].ignored and s.rolls[2].spec == "OFF", true)
    CK("third is marked", s.rolls[3].ignored, true)
    local rows = ADDON.RaidRoll:Rows(s)
    CK("Mira's row shows the two", rows[2].player == "Mira Wald" and rows[2].extra == 2, true)
    local text = table.concat(Lines(RCard()), "\\n")
    CK("visible mark on the line", Has(Plain(text), ADDON:L("RAID_EXTRA", 2)), true)
    CK("the 1-50 roll is a normal group", CustomGroupWith("Torben Stein", 70) ~= nil, true)
    CK("and not in the round", (function() for _, r in ipairs(s.rolls) do if r.value == 70 then return true end end return false end)(), false)
    Advance(15)
    CK("Torben wins with 50 although Mira rolled 99 and 95 later", s.winner, "Torben Stein")
    local stored for _, e in ipairs(ForeverRollDB.customRolls) do if e.kind == "RAID" then stored = e end end
    local marked = 0 for _, r in ipairs(stored.rolls) do if r.ignored then marked = marked + 1 end end
    CK("history keeps the marks", marked, 2)
    CK("the raid round is no normal group", (function() for _, g in ipairs(ADDON.RollEngine.activeCustomGroups) do if g.kind == "RAID" then return true end end return false end)(), false)
    CK("no deathroll was opened by a raid roll", #ADDON.RollEngine.activeDeathrolls, 0)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 5: countdown on the card, late rolls
// ---------------------------------------------------------------------------------------------------
matrix("C10/5: countdown on the card; rolls after the end are marked and do not count; no countdown in the chat", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    Raid("Helm 15") local s, c = RS(), RCard()
    CK("starts with 15", Has(c.subText._t, ADDON:L("RAID_SUB_RUN", 15, 0, 0)), true)
    Pass(3)
    CK("counts down", c.subText._t:find("1[23] ") ~= nil, true)
    Roll("Mira Wald", 40)
    Advance(11.5)
    Roll("Torben Stein", 60) -- half a second before the end: counts
    Advance(1)
    CK("ended by itself", s.phase, "ENDED")
    Roll("Lena Frost", 99) Roll("Mira Wald", 100)
    CK("late rolls are in the round, marked", s.rolls[3].late and s.rolls[3].ignored and s.rolls[4].late, true)
    CK("winner unchanged", s.winner, "Torben Stein")
    local lines = table.concat(Lines(c), "\\n")
    CK("Lena's row says too late", Has(Plain(lines), "Lena Frost - Main 99 [" .. ADDON:L("RAID_TAG_LATE") .. "]"), true)
    CK("Mira's late repeat is marked", Has(Plain(lines), ADDON:L("RAID_EXTRA", 1)), true)
    local stored = ForeverRollDB.customRolls[1]
    CK("history keeps late", stored.rolls[3].late, true)
    CK("late players are not counted in the line", Has(c.subText._t, ADDON:L("RAID_SUB_WON", "Torben Stein", "Main")), true)
    -- after the grace time the rolls belong to the normal groups again
    Advance(10)
    local n = #s.rolls
    Roll("Mira Wald", 77)
    CK("round untouched", #s.rolls, n)
    CK("normal group has it", CustomGroupWith("Mira Wald", 77) ~= nil, true)
    CK("nothing in the chat, no roll made", #SENT_LINES + #RANDOM_ROLLS + ROLLED_N, 0)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 6: members only (also strangers and same names)
// ---------------------------------------------------------------------------------------------------
matrix("C10/6: only members of the group (the own character included) count; strangers roll along", (env, { client }) => {
  env.login();
  env.run(`${PRE}
    Group(2)
    Raid("Stab 15") local s = RS()
    Roll("Fremder Held", 99) Roll("Mira Frost", 98) Roll("Mira Wald", 10) Roll(PNAME, 20)
    CK("only the two members", #s.rolls, 2)
    CK("the stranger rolled in a normal group", CustomGroupWith("Fremder Held", 99) ~= nil, true)
    CK("a stranger of the same first name too", CustomGroupWith("Mira Frost", 98) ~= nil, true)
    CK("my own roll counts", ADDON.RaidRoll:MyRoll(s).value, 20)
    Advance(15)
    CK("winner is a member", s.winner, PNAME)
    CK("history has two rolls", #ForeverRollDB.customRolls[1].rolls, 2)
  `);
  if (client === "forever") {
    env.run(`${PRE}
      Advance(60)
      Raid("Stab 15") local s = RS()
      Roll("Mira", 66)
      CK("Forever: a first name that is unique in the group is that member", #s.rolls == 1 and s.rolls[1].key, "mira wald")
      Advance(15)
    `);
  }
  noFails(env);
});

matrix("C10/6: Era: two players of the same name on different realms stay two players", (env, { client }) => {
  if (client !== "era") return;
  env.login();
  env.run(`${PRE}
    PARTY = { party1 = "Mira" } PARTYCLASS = { party1 = "MAGE" } GROUP = 2
    local old = UnitName UnitName = function(u) if u == "party1" then return "Mira", "Razorfen" end return old(u) end
    Fire("GROUP_ROSTER_UPDATE") Advance(100)
    Raid("Dolch 15") local s = RS()
    Roll("Mira", 90)
    CK("an own-realm Mira who is not in the group does not count", #s.rolls, 0)
    Roll("Mira-Razorfen", 50)
    CK("the member counts", #s.rolls, 1)
    PARTY.party2 = "Mira" PARTYCLASS.party2 = "PRIEST" GROUP = 3
    Fire("GROUP_ROSTER_UPDATE")
    Roll("Mira", 50)
    CK("both Miras, two players", #s.rolls, 2)
    CK("two rows", #ADDON.RaidRoll:Rows(s), 2)
    CK("not an ignored repeat", s.rolls[2].ignored, nil)
    Advance(15)
    CK("a tie between the two Miras", s.phase, "TIEBREAK")
    CK("both pending", #s.tie.pending, 2)
    Roll("Mira-Razorfen", 70) Roll("Mira", 60)
    CK("decided", s.phase, "ENDED")
    CK("the Razorfen one won", s.winnerKey, "mira-razorfen")
    CK("history winner", ForeverRollDB.customRolls[1].winnerKey, "mira-razorfen")
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 7: top five with "+N"
// ---------------------------------------------------------------------------------------------------
matrix("C10/7: the card shows the sorted top five and '+N'; forty rolls keep it small", (env) => {
  env.login();
  env.run(`${PRE}
    Raid40()
    Raid("Schwert 20") local s, c = RS(), RCard()
    local h0
    for i = 1, 40 do
      Roll("Held" .. i .. " Test", i * 2, (i % 2 == 0) and 100 or 99)
      if i == 6 then h0 = c:GetHeight() CK("six rows: five and +1", #Lines(c), 6) end
    end
    CK("forty rolls counted", #s.rolls, 40)
    local lines = Lines(c)
    CK("six lines: five names and the rest", #lines, 6)
    CK("best Main first", Has(Plain(lines[1]), "Held40 Test - Main 80"), true)
    CK("then Main 76", Has(Plain(lines[2]), "Held38 Test - Main 76"), true)
    CK("fifth", Has(Plain(lines[5]), "Held32 Test - Main 64"), true)
    CK("+N for the rest", Has(Plain(lines[6]), ADDON:L("ROLL_MORE_PARTICIPANTS", 35)), true)
    CK("the card does not grow with the players", c:GetHeight(), h0)
    CK("and is small", c:GetHeight() < 200, true)
    Advance(20)
    CK("winner", s.winner, "Held40 Test")
    CK("same after the end", #Lines(c), 6)
    -- fewer rows: no "+N"
    for _, n in ipairs({ 3, 5, 6 }) do
      Advance(10)
      Raid("Ring 10") local t = RS()
      for i = 1, n do Roll("Held" .. i .. " Test", 10 + i) end
      local shown = Lines(RCard(t))
      CK(n .. " rows", #shown, n <= 5 and n or 6)
      CK(n .. " rows: +N only above five", Has(Plain(shown[#shown]), "+1") or n <= 5, true)
      Advance(10)
    end
    CK("nothing sent", #SENT_LINES, 0)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 8: tie at the top: only inside one spec, only the tied players
// ---------------------------------------------------------------------------------------------------
matrix("C10/8: a tie at the top is settled by the tied players of that spec only (existing tie-break logic)", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    Raid("Axt 10") local s = RS()
    Roll("Mira Wald", 80) Roll("Torben Stein", 80) Roll("Lena Frost", 99, 99) Roll("Joran Eich", 50)
    Advance(10)
    CK("tie-break", s.phase, "TIEBREAK") CK("no winner yet", s.winner, nil)
    CK("the tied players", #s.tie.players, 2) CK("Main", s.tie.spec, "MAIN")
    local c = RCard()
    CK("the card says tie-break", Has(c.subText._t, ADDON:L("ROLL_TIEBREAK_VS", "Mira Wald vs Torben Stein")), true)
    CK("the button offers to call the tied players", c.duelBtn.text._t == ADDON:L("RAID_BTN_TIE") and c.duelBtn:IsEnabled(), true)
    PRINTS = {} Raid("Neu 15")
    CK("busy during the tie-break", Printed("RAID_ERR_BUSY", 0), true)
    Roll("Joran Eich", 100) Roll("Lena Frost", 99, 99) Roll("Mira Wald", 60, 99)
    CK("others and wrong ranges do not break the tie", #s.tie.pending, 2)
    CK("they are marked as repeats", s.rolls[5].ignored and s.rolls[6].ignored and s.rolls[7].ignored, true)
    Roll("Mira Wald", 70) Roll("Torben Stein", 55)
    CK("Mira wins", s.winner, "Mira Wald") CK("ended", s.phase, "ENDED") CK("tie closed", s.tie, nil)
    local stored = ForeverRollDB.customRolls[1]
    local ties = 0 for _, r in ipairs(stored.rolls) do if r.tie then ties = ties + 1 end end
    CK("tie-break rolls marked in history", ties, 2) CK("history winner", stored.winner, "Mira Wald")
    CK("the tie roll is shown on the row", Has(Plain(table.concat(Lines(c), "\\n")), ADDON:L("ROLL_TAG_TIE") .. " 70"), true)

    -- a tie in a lower place or between the specs is no tie
    Advance(10) Raid("Hut 10") local t = RS()
    Roll("Mira Wald", 90) Roll("Torben Stein", 99, 99) Roll("Lena Frost", 99, 99) Roll("Joran Eich", 90, 99)
    Advance(10)
    CK("Main 90 wins, Off ties do not matter", t.phase == "ENDED" and t.winner == "Mira Wald", true)
    Advance(10) Raid("Schuh 10") local u = RS()
    Roll("Mira Wald", 80) Roll("Torben Stein", 80, 99)
    Advance(10)
    CK("Main 80 and Off 80 are no tie", u.phase == "ENDED" and u.winner == "Mira Wald", true)

    -- tie in Off spec: the tie-break rolls are 1-99
    Advance(10) Raid("Cape 10") local v = RS()
    Roll("Mira Wald", 50, 99) Roll("Torben Stein", 50, 99)
    Advance(10)
    CK("Off tie", v.phase == "TIEBREAK" and v.tie.spec == "OFF", true)
    Roll("Mira Wald", 90, 100)
    CK("a 1-100 roll is no tie-break roll", #v.tie.pending, 2)
    Roll("Mira Wald", 30, 99) Roll("Torben Stein", 31, 99)
    CK("Torben wins in Off", v.winner, "Torben Stein")

    -- nobody answers the tie-break: it ends by itself, the tie stays what it is
    Advance(10) Raid("Amulett 10") local w = RS()
    Roll("Mira Wald", 70) Roll("Torben Stein", 70)
    Advance(10)
    CK("waits", w.phase, "TIEBREAK")
    Advance(25)
    CK("closed by itself", w.phase == "ENDED" and w.finished == true, true)
    CK("tie open, no winner", w.winner == nil and w.tie ~= nil, true)
    CK("history knows", ForeverRollDB.customRolls[1].tied == true and ForeverRollDB.customRolls[1].finished == true, true)
    CK("the card says no decision", Has(RCard(w).subText._t, ADDON:L("RAID_SUB_TIE_OPEN")), true)
    -- stop during a tie-break
    Raid("Kugel 10") local x = RS()
    Roll("Mira Wald", 70) Roll("Torben Stein", 70)
    Advance(10) CK("tie-break again", x.phase, "TIEBREAK")
    Raid("stop")
    CK("stop closes the tie-break", x.phase, "ENDED")
    CK("nothing sent", #SENT_LINES, 0)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 9: announcement and result: only by click, one message per click
// ---------------------------------------------------------------------------------------------------
matrix("C10/9: announcement and result go out only on a click, one message each, at most 255 bytes", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    local link = Link(19019, "Donnerzorn")
    Raid(link .. " 15") local s, c = RS(), RCard()
    Roll("Mira Wald", 70) Roll(PNAME, 20)
    CK("nothing sent by itself", #SENT_LINES, 0)
    CK("label: announce", c.duelBtn.text._t, ADDON:L("RAID_BTN_ANNOUNCE")) CK("enabled", c.duelBtn:IsEnabled(), true)
    Click(c) Click(c) Click(c)
    CK("three clicks, one message", #SENT_LINES, 1)
    local m = SENT_LINES[1]
    CK("party chat", m[2], "PARTY") CK("the link is in whole", Has(m[1], link), true)
    CK("at most 255 bytes", #m[1] <= 255, true) CK("escapes fine", Valid(m[1]), true)
    CK("says the ranges", Has(m[1], "/roll 100") and Has(m[1], "/roll 99"), true)
    CK("button: announced", c.duelBtn.text._t == ADDON:L("RAID_BTN_ANNOUNCED") and c.duelBtn:IsEnabled() == false, true)
    Advance(16)
    CK("the end sends nothing", #SENT_LINES, 1)
    CK("label: result", c.duelBtn.text._t, ADDON:L("RAID_BTN_RESULT")) CK("enabled", c.duelBtn:IsEnabled(), true)
    Click(c) Click(c)
    CK("two messages in all", #SENT_LINES, 2)
    local r = SENT_LINES[2][1]
    CK("result names the winner and the link", Has(r, "Mira Wald") and Has(r, link), true)
    CK("and the Main roll", Has(r, "70"), true) CK("fine", #r <= 255 and Valid(r), true)
    CK("posted", c.duelBtn.text._t == ADDON:L("RAID_BTN_POSTED") and c.duelBtn:IsEnabled() == false, true)
    CK("no roll was made by the addon", #RANDOM_ROLLS + ROLLED_N, 0)
  `);
  noFails(env);
});

matrix("C10/9: the channel (raid warning only with rights in a raid), the lockdown and no group", (env) => {
  env.login();
  env.run(`${PRE}
    LEAD, ASSIST, INSTGRP = false, false, false
    UnitIsGroupLeader = function() return LEAD end
    UnitIsGroupAssistant = function() return ASSIST end
    LE_PARTY_CATEGORY_INSTANCE = 2
    IsInGroup = function(cat) return GROUP > 0 and (cat ~= 2 or INSTGRP) end
    local function Announce()
      Advance(10)
      Raid("Kette 15") Roll("Mira Wald", 10) Click(RCard())
      local m = SENT_LINES[#SENT_LINES]
      Raid("stop")
      return m and m[2]
    end
    Group(4)
    CK("party", Announce(), "PARTY")
    LEAD = true
    CK("party leader: still party (no raid warning outside a raid)", Announce(), "PARTY")
    LEAD = false
    RAID = true Fire("GROUP_ROSTER_UPDATE")
    CK("raid without rights", Announce(), "RAID")
    LEAD = true CK("raid leader: warning", Announce(), "RAID_WARNING")
    LEAD, ASSIST = false, true CK("raid assistant: warning", Announce(), "RAID_WARNING")
    ASSIST = false
    INSTGRP = true LEAD = true CK("instance group: instance chat", Announce(), "INSTANCE_CHAT")
    INSTGRP, LEAD = false, false
    local before = #SENT_LINES
    -- lockdown
    CHAT_LOCKDOWN = true
    Advance(10) Raid("Kette 15") Roll("Mira Wald", 10)
    local c = RCard()
    CK("locked: label", c.duelBtn.text._t, ADDON:L("RAID_BTN_LOCKED")) CK("locked: off", c.duelBtn:IsEnabled(), false)
    Click(c) CK("locked: nothing sent", #SENT_LINES, before)
    CHAT_LOCKDOWN = false
    ADDON.RollStageUI:UpdateCard(RS())
    CK("unlocked: on again", c.duelBtn:IsEnabled(), true)
    Click(c) CK("one message after the unlock", #SENT_LINES, before + 1)
    -- no group: the button is off
    Advance(20)
    PARTY = {} GROUP, RAID = 0, false Fire("GROUP_ROSTER_UPDATE")
    Raid("Solo 15") Roll(PNAME, 33)
    c = RCard()
    CK("no group: label", c.duelBtn.text._t, ADDON:L("RAID_BTN_NONE")) CK("no group: off", c.duelBtn:IsEnabled(), false)
    Click(c) CK("no group: nothing sent", #SENT_LINES, before + 1)
    Advance(15)
    CK("a solo round ends by itself and counts me", RS().winner, PNAME)
    CK("no group: result off too", c.duelBtn:IsEnabled(), false)
    Click(c) CK("still nothing", #SENT_LINES, before + 1)
  `);
  noFails(env);
});

matrix("C10/9: long links and texts are never cut inside a character, a link or an escape", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    local long = Link(1234, string.rep("L", 120))
    Raid(long .. " 15") Roll("Mira Wald", 10) Click(RCard())
    local m = SENT_LINES[1][1]
    CK("announcement: limit", #m <= 255, true) CK("announcement: valid", Valid(m) and utf8.len(m) ~= nil, true)
    Advance(16) Click(RCard())
    local r = SENT_LINES[2][1]
    CK("result: limit", #r <= 255, true) CK("result: valid", Valid(r) and utf8.len(r) ~= nil, true)
    Raid(string.rep("ä", 40) .. " 15") Roll("Mira Wald", 10) Click(RCard())
    local u = SENT_LINES[3][1]
    CK("umlauts: limit and utf-8", #u <= 255 and utf8.len(u) ~= nil, true)
    -- a long result with many players
    Advance(30) Raid40() Raid(Link(19019, "Donnerzorn") .. " 10")
    for i = 1, 40 do Roll("Held" .. i .. " Test", i, 100) end
    Advance(10) Click(RCard())
    local v = SENT_LINES[4][1]
    CK("40 players: limit and valid", #v <= 255 and Valid(v), true)
    CK("names the winner", Has(v, "Held40 Test"), true)
  `);
  noFails(env);
});

matrix("C10/9: CutBytes cuts at every limit without breaking a character, a link or a colour code", (env) => {
  env.login();
  env.run(`${PRE}
    local link = Link(19019, "Donnerzorn")
    local texts = {
      "Anfang " .. link .. " Mitte äöü€😀 Ende " .. "|cff00ff00grün|r" .. " und noch mehr Text dahinter",
      "ääääää€€€€€€😀😀😀😀",
      "pipe || doppelt " .. link .. link,
    }
    for ti, S in ipairs(texts) do
      for n = 0, #S + 3 do
        local out = ADDON.GroupChat.CutBytes(S, n)
        if #out > n or S:sub(1, #out) ~= out or utf8.len(out) == nil or not Valid(out) then
          CK("text " .. ti .. " limit " .. n, "broken", "fine")
        end
        if n >= #S and out ~= S then CK("text " .. ti .. " whole at " .. n, "cut", "whole") end
      end
    end
    CK("short text unchanged", ADDON.GroupChat.CutBytes("kurz", 255), "kurz")
    CK("a lone pipe is never sent", ADDON.GroupChat.CutBytes("abc|def", 5), "abc")
    CK("recap keeps its alias", ADDON.Recap.CutBytes == ADDON.GroupChat.CutBytes, true)
  `);
  noFails(env);
});

test("C10/9: there is exactly one place that sends a chat message, one RandomRoll and one RollOnLoot call", { skip }, () => {
  const files = fs.readdirSync(ADDON_DIR).filter((f) => f.endsWith(".lua"));
  const code = (f) => fs.readFileSync(path.join(ADDON_DIR, f), "utf8").split(/\r?\n/).filter((l) => !/^\s*--/.test(l));
  const count = (re) => files.flatMap((f) => code(f).filter((l) => re.test(l)).map((l) => `${f}: ${l.trim()}`));
  const sends = count(/SendChatMessage/);
  assert.equal(sends.length, 1, `send sites: ${sends.join(" | ")}`);
  assert.ok(sends[0].startsWith("GroupChat.lua"), sends[0]);
  assert.equal(count(/\bRandomRoll\(/).length, 1);
  assert.equal(count(/\bRollOnLoot\(/).length, 1);
  assert.equal(count(/SendAddonMessage|C_ChatInfo\.SendChatMessage\(/).length, 0);
});

// ---------------------------------------------------------------------------------------------------
// 10: normal /roll groups, duels and Deathrolls do not take rolls from each other
// ---------------------------------------------------------------------------------------------------
matrix("C10/10: a normal /roll group before the round, and after it, keeps its rolls; nothing is counted twice", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    Roll("Mira Wald", 50)
    local g = CustomGroupWith("Mira Wald", 50)
    CK("a normal group", g ~= nil and #g.rolls, 1)
    local nChains = #ADDON.RollEngine.activeDeathrolls
    Raid("Kette 10") local s = RS()
    Roll("Torben Stein", 60) Roll("Mira Wald", 45)
    CK("the round has both", #s.rolls, 2)
    CK("the old group did not get them", #g.rolls, 1)
    CK("the roll is nowhere else", CustomGroupWith("Mira Wald", 45) == nil and CustomGroupWith("Torben Stein", 60) == nil, true)
    CK("and opened no deathroll", #ADDON.RollEngine.activeDeathrolls, nChains)
    Advance(10)
    Advance(9)
    Roll("Lena Frost", 33)
    CK("after the grace the group is back", CustomGroupWith("Lena Frost", 33) ~= nil, true)
    CK("not in the round", #s.rolls, 2)
    local stored = 0 for _, cr in ipairs(ForeverRollDB.customRolls) do for _, r in ipairs(cr.rolls) do if r.value == 45 then stored = stored + 1 end end end
    CK("the raid roll is stored once in all", stored, 1)
  `);
  noFails(env);
});

matrix("C10/10: a duel with the limit 100 or 99 and a raid round do not start over each other", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    SlashCmdList.FOREVERROLL("duel 100 Mira Wald")
    local duel = ADDON.RollEngine.activeDeathrolls[1]
    PRINTS = {} Raid("Ring 15")
    CK("raid refused while a duel with limit 100 runs", RS(), nil) CK("reported", Printed("RAID_ERR_DUEL"), true)
    ADDON.RollEngine:CancelDuel(duel)
    SlashCmdList.FOREVERROLL("duel 99 Mira Wald") duel = ADDON.RollEngine.activeDeathrolls[2]
    PRINTS = {} Raid("Ring 15")
    CK("also with 99", RS(), nil)
    ADDON.RollEngine:CancelDuel(duel)

    Raid("Ring 15") local s = RS()
    PRINTS = {} SlashCmdList.FOREVERROLL("duel 100 Mira Wald")
    CK("duel refused while the round runs", Printed("DUEL_ERR_RAID"), true)
    CK("no new duel", #ADDON.RollEngine.activeDeathrolls, 2)
    SlashCmdList.FOREVERROLL("duel 99 Mira Wald") CK("also 99", #ADDON.RollEngine.activeDeathrolls, 2)
    -- a duel with another limit runs next to the round
    SlashCmdList.FOREVERROLL("duel 1000 Torben Stein")
    local d = ADDON.RollEngine.activeDeathrolls[#ADDON.RollEngine.activeDeathrolls]
    CK("a 1000 duel is fine", d.duel and not d.finished, true)
    local dc = RCard(d)
    Click(dc)
    CK("its roll was made with 1-1000", RANDOM_ROLLS[#RANDOM_ROLLS][2], 1000)
    Roll(PNAME, 600, 1000)
    Roll("Torben Stein", 100, 600)
    CK("the duel went down to 100 (the rolls are not 1-100)", d.nextMax, 100)
    CK("those rolls are no raid rolls", #s.rolls, 0)
    local n = #RANDOM_ROLLS PRINTS = {}
    Click(dc)
    CK("my duel roll at 100 waits while the round runs", #RANDOM_ROLLS, n)
    CK("and says why", Printed("DUEL_ERR_RAID"), true)
    CK("the duel is not lost", d.finished, false)
    Roll("Mira Wald", 70)
    CK("a roll of the group in the raid range is a raid roll", #s.rolls, 1)
    CK("not a duel roll", #d.rolls, 2)
    Advance(16)
    Click(dc)
    CK("after the round the duel rolls 1-100", #RANDOM_ROLLS == n + 1 and RANDOM_ROLLS[#RANDOM_ROLLS][2] == 100, true)
    Roll(PNAME, 40, 100)
    CK("the duel roll in the grace time goes to the duel", d.nextMax, 40)
    CK("and is not marked in the round", #s.rolls, 1)
  `);
  noFails(env);
});

matrix("C10/10: a Deathroll chain at the limit 100 keeps its rolls: raid rolls stay raid rolls", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    Roll("Mira Wald", 600, 1000) Roll("Torben Stein", 100, 600)
    local chain = ADDON.RollEngine.activeDeathrolls[1]
    CK("a chain waits at 100", chain.nextMax, 100)
    Raid("Ring 10") local s = RS()
    Roll("Mira Wald", 40)
    CK("the roll is a raid roll", #s.rolls, 1)
    CK("the chain did not take it", #chain.rolls, 2)
    Advance(10)
    Roll("Mira Wald", 30)
    CK("in the grace time the chain goes first", #chain.rolls, 3)
    CK("and the round does not mark it", #s.rolls, 1)
    CK("no roll made, nothing sent", #RANDOM_ROLLS + #SENT_LINES, 0)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 11: states
// ---------------------------------------------------------------------------------------------------
matrix("C10/11: closing the card (X) does not change the count; /fr last brings it back; the round ends by itself", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    Raid("Ring 15") local s, c = RS(), RCard()
    Roll("Torben Stein", 55)
    c.closeBtn._s.OnClick(c.closeBtn)
    CK("card gone", RCard(s), nil) CK("round runs", s.phase, "RUNNING")
    Roll("Mira Wald", 70) Roll("Torben Stein", 99)
    CK("rolls counted without a card", #s.rolls, 3) CK("the repeat is marked", s.rolls[3].ignored, true)
    PRINTS = {} Raid("Neu 15")
    CK("still busy", Printed("RAID_ERR_BUSY", 15), true)
    SlashCmdList.FOREVERROLL("last")
    CK("/fr last: the card is back", RCard(s) ~= nil, true)
    CK("with all rolls", #Lines(RCard(s)), 2)
    CK("and the button", RCard(s).duelBtn.text._t, ADDON:L("RAID_BTN_ANNOUNCE"))
    c = RCard(s) c.closeBtn._s.OnClick(c.closeBtn)
    Advance(16)
    CK("ended while closed", s.phase, "ENDED") CK("Mira won", s.winner, "Mira Wald")
    CK("recorded", ForeverRollDB.customRolls[1].winner, "Mira Wald") CK("finished", ForeverRollDB.customRolls[1].finished, true)
    CK("the closed card did not come back by itself", RCard(s), nil)
    SlashCmdList.FOREVERROLL("last")
    CK("/fr last shows the result", RCard(s) ~= nil and Has(RCard(s).subText._t, "Mira Wald"), true)
    CK("with the result button", RCard(s).duelBtn.text._t, ADDON:L("RAID_BTN_RESULT"))
    PRINTS = {} SlashCmdList.FOREVERROLL("last")
    CK("a card on the stage: nothing to restore", Printed("LAST_NONE"), true)
    CK("nothing sent", #SENT_LINES, 0)
  `);
  noFails(env);
});

matrix("C10/11: auto-hide: a running round stays, the result stays for the button, then it goes; hidden stage changes nothing", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    Raid("Ring 15") local s = RS()
    Advance(14)
    CK("a running round is not hidden by the auto-hide (12 s)", RCard(s) ~= nil, true)
    Roll("Mira Wald", 70)
    Advance(2)
    CK("ended", s.phase, "ENDED")
    Advance(60)
    CK("the result is still there after a minute", RCard(s) ~= nil, true)
    Advance(70)
    CK("then it hides", RCard(s), nil)
    SlashCmdList.FOREVERROLL("last")
    CK("/fr last brings the result back", RCard(s) ~= nil and RCard(s).duelBtn:IsEnabled(), true)
    Click(RCard(s)) CK("and it can still be announced", #SENT_LINES, 1)

    -- the stage never hides: auto-hide off
    ADDON:GetConfig().autoHideSeconds = 0
    Raid("Hut 10") local t = RS() Roll("Mira Wald", 20) Advance(10)
    Advance(500)
    CK("0 = stays", RCard(t) ~= nil, true)

    -- stage hidden in combat: the round ends all the same
    ADDON:GetConfig().hideInCombat = true
    Raid("Schuh 10") local u = RS() Roll("Torben Stein", 20)
    Fire("PLAYER_REGEN_DISABLED")
    CK("stage hidden", ADDON.RollStageUI.anchor:IsShown(), false)
    Advance(11)
    CK("ended while hidden", u.phase, "ENDED") CK("won", u.winner, "Torben Stein") CK("recorded", ForeverRollDB.customRolls[1].finished, true)
    Fire("PLAYER_REGEN_ENABLED")
    CK("stage back", ADDON.RollStageUI.anchor:IsShown(), true)
  `);
  noFails(env);
});

matrix("C10/11: leaving the group ends a round (alone it does not); stop and the timer never end it twice", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    Raid("Ring 15") local s = RS()
    Roll("Mira Wald", 70) Advance(3)
    PARTY = {} GROUP = 0 Fire("GROUP_ROSTER_UPDATE")
    CK("group left: ended", s.phase, "ENDED") CK("reason", s.endReason, "LEFT")
    CK("what was counted stays", s.winner, "Mira Wald")
    CK("recorded", ForeverRollDB.customRolls[1].finished and #ForeverRollDB.customRolls[1].rolls, 1)
    CK("button off", RCard(s).duelBtn:IsEnabled(), false) CK("says no group", RCard(s).duelBtn.text._t, ADDON:L("RAID_BTN_NONE"))
    CK("the card says why", Has(RCard(s).subText._t, ADDON:L("RAID_SUB_LEFT")), true)
    local at = s.endedAt
    Advance(30)
    CK("the old timer changed nothing", s.endedAt == at and #ForeverRollDB.customRolls, 1)
    -- a round started alone is not bound to a group
    Raid("Solo 15") local t = RS()
    Party(2) Fire("GROUP_ROSTER_UPDATE") PARTY = {} GROUP = 0 Fire("GROUP_ROSTER_UPDATE")
    CK("started alone: still running", t.phase, "RUNNING")
    Advance(15) CK("ends by its timer", t.phase, "ENDED")
    -- in a group, leaving during a tie-break
    Group(4) Advance(20)
    Raid("Axt 10") local u = RS()
    Roll("Mira Wald", 70) Roll("Torben Stein", 70) Advance(10)
    CK("tie-break", u.phase, "TIEBREAK")
    PARTY = {} GROUP = 0 Fire("GROUP_ROSTER_UPDATE")
    CK("left in the tie-break: closed", u.phase == "ENDED" and u.finished, true)
    Advance(40) CK("nothing hangs", u.phase, "ENDED")
    -- stop, then the timer
    Group(4) Advance(20)
    Raid("Hut 20") local v = RS() Roll("Mira Wald", 10) Advance(5) Raid("stop")
    local count = #ForeverRollDB.customRolls local ended = v.endedAt
    CK("stopped early", v.endReason, "STOP") CK("the card says so", Has(RCard(v).subText._t, ADDON:L("RAID_SUB_STOPPED")), true)
    Roll("Torben Stein", 99)
    CK("a roll after the stop is late", v.rolls[2].late, true)
    Advance(40)
    CK("the timer did nothing more", #ForeverRollDB.customRolls == count and v.endedAt == ended and v.winner == "Mira Wald", true)
  `);
  noFails(env);
});

matrix("C10/11: /reload in the middle: the stored round is closed, nothing hangs, the next one starts", (env, { client, locale }) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    Raid("Ring 30") Roll("Mira Wald", 70) Roll("Torben Stein", 30) Roll(PNAME, 60)
    -- the round is in the stored history from the own roll on (other people's rolls alone do not write it per line)
    CK("stored while running", ForeverRollDB.customRolls[1].finished, false)
    CK("with all three rolls", #ForeverRollDB.customRolls[1].rolls, 3)
  `);
  const sv = env.dumpSavedVariables();
  withEnv({ client, locale, savedVariables: sv }, (e) => {
    e.login();
    e.run(`${PRE}
      local stored = ForeverRollDB.customRolls[1]
      CK("closed after the reload", stored.finished == true and stored.aborted == true, true)
      CK("rolls kept", #stored.rolls, 3)
      CK("no round", RS(), nil)
      PRINTS = {} Raid("stop") CK("nothing to stop", Printed("RAID_STOP_NONE"), true)
      Party(4) Fire("GROUP_ROSTER_UPDATE")
      Raid("Neu 10") CK("a new round starts", RS() ~= nil and RS().phase == "RUNNING", true)
      Roll("Mira Wald", 10) Advance(10) CK("and ends", RS().phase, "ENDED")
      CK("two entries", #ForeverRollDB.customRolls, 2)
      local H = ADDON.HistoryUI H.activeTab = "CUSTOM" H:Toggle()
      H.tabStats._s.OnClick(H.tabStats)
      CK("history and statistics open", H.tabStats.active, true)
    `);
    noFails(e);
  });
  noFails(env);
});

matrix("C10/11: a reused card carries nothing of the raid round, and a raid card nothing of its former use", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    Raid("Ring 15") local s, c = RS(), RCard()
    Roll("Mira Wald", 70) Roll("Torben Stein", 20) Roll("Lena Frost", 99, 99)
    CK("six lines were possible", #c.lines, 6)
    Raid("stop")
    ADDON.RollStageUI:DismissCard(s.id) Advance(1)
    CK("the card is free", c.inUse, false)
    CK("no leftover: button", c.duelBtn:IsShown(), false)
    local r = StartRoll("Schwert") Pass(0.5)
    local c2 = CardOf(r)
    CK("same frame again", c2 == c, true)
    CK("item card: its buttons", CardsFor(r), 1)
    CK("item card: no raid button", c2.duelBtn:IsShown(), false)
    CK("item card: no leftover lines", #Lines(c2), 0)
    CK("item card: no raid line six", c2.lines[6]:IsShown(), false)
    Chosen(r)
    ADDON.RollStageUI:DismissCard(c2.session.id) Advance(1)
    CK("free again", c2.inUse, false)
    Advance(30)
    Raid("Hut 15") local t = RS() local c3 = RCard()
    CK("reused for the raid card", c3 == c, true)
    CK("title is the round's", Has(Plain(c3.titleText._t), ADDON:L("RAID_TITLE")), true)
    CK("no item buttons", c3.btnPass:IsShown() or c3.btnNeed:IsShown(), false)
    CK("button there", c3.duelBtn:IsShown(), true)
    CK("no lines yet", #Lines(c3), 0)
    Roll("Mira Wald", 12)
    CK("one line", #Lines(c3), 1)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 12: history, statistics, rivals, export, old saves
// ---------------------------------------------------------------------------------------------------
matrix("C10/12: the result is in the roll history with item, spec and marks; window, statistics, rivals and export work", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    local H, Hist = ADDON.HistoryUI, ADDON.History
    -- a Deathroll game as the baseline of the rivals, and a normal 1-100 group of mine
    Advance(30) Roll("Mira Wald", 600, 1000) Roll(PNAME, 200, 600) Roll("Mira Wald", 1, 200) Advance(30)
    Roll(PNAME, 77) Advance(30)
    local st0, ex0, rv0 = Hist:GetStats(), Hist:GetStatsEx(), Hist:GetRivals()
    local rivals0 = #rv0.list local rec0 = rv0.list[1] and rv0.list[1].wins

    local link = Link(19019, "Donnerzorn")
    Raid(link .. " 10") local s = RS()
    Roll(PNAME, 100) Roll(PNAME, 1) Roll("Mira Wald", 1) Roll("Torben Stein", 99, 99) Roll("Lena Frost", 5)
    Advance(10) Roll("Joran Eich", 50)
    local e = ForeverRollDB.customRolls[1]
    CK("kind", e.kind, "RAID") CK("link", e.itemLink, link) CK("item name", e.itemName, "Donnerzorn")
    CK("winner", e.winner, PNAME) CK("spec", e.winSpec, "MAIN") CK("finished", e.finished, true)
    CK("rolls: 5 + 1 late", #e.rolls, 6)
    local flags = {} for _, r in ipairs(e.rolls) do flags[#flags + 1] = (r.spec == "OFF" and "o" or "m") .. (r.ignored and "i" or "") .. (r.late and "l" or "") end
    CK("flags", table.concat(flags, " "), "m mi m o m mil")

    -- window
    H.activeTab = "CUSTOM" H:Toggle()
    H.tabCustom._s.OnClick(H.tabCustom)
    local function Rows(list) local o = {} for _, r in ipairs(list) do if r:IsShown() then o[#o + 1] = r end end return o end
    local left = Rows(H.leftRows)
    local row for _, r in ipairs(left) do if r.cr == e then row = r end end
    CK("the raid round is listed", row ~= nil, true)
    CK("with its item", Has(Plain(row.title._t), "Donnerzorn"), true)
    row._s.OnClick(row)
    local right = Rows(H.rightRows)
    CK("six roll rows", #right, 6)
    CK("Main tag, winner tag on the counted roll", Has(Plain(right[1].meta._t), ADDON:L("RAID_SPEC_MAIN")) and Has(Plain(right[1].meta._t), ADDON:L("ROLL_WINNER")), true)
    CK("the repeat is marked, no winner", Has(Plain(right[2].meta._t), ADDON:L("ROLL_TAG_IGNORED")) and not Has(Plain(right[2].meta._t), ADDON:L("ROLL_WINNER")), true)
    CK("Off tag", Has(Plain(right[4].meta._t), ADDON:L("RAID_SPEC_OFF")), true)
    CK("late tag", Has(Plain(right[6].meta._t), ADDON:L("RAID_TAG_LATE")), true)
    -- filters: CUSTOM leaves the raid out, RAID shows only it
    H.typeBtn._s.OnClick(H.typeBtn) CK("filter CUSTOM", H.customKind, "CUSTOM")
    local any for _, r in ipairs(Rows(H.leftRows)) do if r.cr == e then any = true end end
    CK("normal filter: no raid round", any, nil)
    H.typeBtn._s.OnClick(H.typeBtn) H.typeBtn._s.OnClick(H.typeBtn) CK("filter RAID", H.customKind, "RAID")
    local only = Rows(H.leftRows) CK("only the raid round", #only == 1 and only[1].cr == e, true)
    CK("the button says so", H.typeBtn._t, ADDON:L("RAID_TITLE"))
    CK("label fits", H.typeBtn:GetStringWidth() + 8 <= H.typeBtn:GetWidth(), true)
    H.typeBtn._s.OnClick(H.typeBtn) CK("then the tournament filter (C9b)", H.customKind, "TOURNAMENT")
    H.typeBtn._s.OnClick(H.typeBtn) CK("back to all", H.customKind, "ALL")
    H.tabStats._s.OnClick(H.tabStats) CK("statistics tab", H.tabStats.active, true)

    -- numbers
    local st1, ex1, rv1 = Hist:GetStats(), Hist:GetStatsEx(), Hist:GetRivals()
    CK("avg roll unchanged", st1.avgRoll, st0.avgRoll) CK("crit100 unchanged", st1.crit100, st0.crit100) CK("fail1 unchanged", st1.fail1, st0.fail1)
    CK("custom rolls unchanged", ex1.custom.rolls, ex0.custom.rolls) CK("custom crit unchanged", ex1.custom.crit100, ex0.custom.crit100)
    CK("custom fail unchanged", ex1.custom.fail1, ex0.custom.fail1) CK("custom avg unchanged", ex1.custom.avg, ex0.custom.avg)
    CK("luck unchanged", ex1.loot.luckRolls .. ":" .. ex1.loot.luckWins, ex0.loot.luckRolls .. ":" .. ex0.loot.luckWins)
    CK("duel stats unchanged", st1.drWins .. st1.drLosses, st0.drWins .. st0.drLosses)
    CK("rivals unchanged", #rv1.list == rivals0 and (rv1.list[1] and rv1.list[1].wins) == rec0, true)
    CK("characters list", #Hist:ListChars() >= 1, true)

    -- export
    local csv = ADDON.Export:BuildCSV()
    CK("export runs", type(csv), "string")
    ADDON.Export:Show()
    CK("the export window opens", ADDON.Export.frame:IsShown(), true)
  `);
  noFails(env);
});

matrix("C10/12: old SavedVariables without the new fields keep working", (env) => {
  env.login();
  env.run(`${PRE}
    CK("an old raid-like entry was closed", ForeverRollDB.customRolls[1].finished == true and ForeverRollDB.customRolls[1].aborted == true, true)
    local H = ADDON.HistoryUI
    H.activeTab = "CUSTOM" H:Toggle()
    H.tabCustom._s.OnClick(H.tabCustom)
    for i = 1, 5 do H.typeBtn._s.OnClick(H.typeBtn) end -- one full turn of the kind filter (five kinds since C9b)
    H.tabStats._s.OnClick(H.tabStats)
    H.tabCustom._s.OnClick(H.tabCustom)
    local n = 0 for _, r in ipairs(H.leftRows) do if r:IsShown() then n = n + 1 end end
    CK("listed", n >= 1, true)
    CK("stats", ADDON.History:GetStatsEx().custom.rolls >= 0, true)
    CK("export", type(ADDON.Export:BuildCSV()), "string")
    Group(2)
    Raid("Ring 10") Roll("Mira Wald", 20) Advance(10)
    CK("a round works on top of it", RS().winner, "Mira Wald")
  `);
  noFails(env);
}, {
  savedVariables: `{ config = {}, runs = {}, customRolls = {
    { id = "raid_1_1", kind = "RAID", minVal = 1, maxVal = 100, startedAt = 1000000, finished = false,
      rolls = { { player = "Mira Wald", value = 5, minVal = 1, maxVal = 100, timestamp = 1000001 } } },
    { id = "custom_1_2", kind = "CUSTOM", minVal = 1, maxVal = 100, startedAt = 1000000, finished = false,
      rolls = { { player = "Mira Wald", value = 5, minVal = 1, maxVal = 100, timestamp = 1000001 } } },
    { id = "dr_1_3", kind = "DEATHROLL", minVal = 1, maxVal = 100, startedAt = 1000000, finished = true, winner = "Mira Wald", loser = "Torben Stein",
      rolls = { { player = "Mira Wald", value = 5, minVal = 1, maxVal = 100, timestamp = 1000001 } } },
  } }`,
});

// ---------------------------------------------------------------------------------------------------
// 13: never displace an open loot roll
// ---------------------------------------------------------------------------------------------------
matrix("C10/13: the raid card never takes the place of an open loot roll, and a running one is not pushed out by loot", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    local r1, r2, r3, r4 = StartRoll("A"), StartRoll("B"), StartRoll("C"), StartRoll("D")
    Pass(0.5)
    Raid("Ring 15") local s = RS()
    local all = { r1, r2, r3, r4 }
    for _, r in ipairs(all) do
      CK("card " .. r, CardsFor(r), 1)
      CK("exactly one window " .. r, CardsFor(r) + BlizzFor(r), 1)
    end
    CK("the raid card is there", RCard(s) ~= nil, true)
    local r5 = StartRoll("E") Pass(0.5) all[#all + 1] = r5
    CK("the running raid card was not pushed out by loot", RCard(s) ~= nil, true)
    for _, r in ipairs(all) do CK("one window for " .. r, CardsFor(r) + BlizzFor(r), 1) end
    Roll("Mira Wald", 50) Advance(16)
    CK("ended", s.phase, "ENDED")
    for _, r in ipairs(all) do CK("still one window after the end " .. r, CardsFor(r) + BlizzFor(r), 1) end
    -- a finished card may give way to loot, never the other way round
    for _, r in ipairs(all) do Chosen(r) end
    Advance(100)
  `);
  noFails(env);
});

matrix("C10/13: a finished raid card gives way to new loot rolls, which keep their windows", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    Raid("Ring 10") local s = RS() Roll("Mira Wald", 50) Advance(10)
    CK("finished card on the stage", RCard(s) ~= nil, true)
    local rolls = {}
    for i = 1, 4 do rolls[i] = StartRoll("Item" .. i) Pass(0.3) end
    for _, r in ipairs(rolls) do CK("a window for " .. r, CardsFor(r) + BlizzFor(r), 1) end
    CK("the finished card made room", RCard(s), nil)
    SlashCmdList.FOREVERROLL("last")
    CK("and comes back with /fr last", RCard(s) ~= nil, true)
    for _, r in ipairs(rolls) do CK("windows stay " .. r, CardsFor(r) + BlizzFor(r), 1) end
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// context modes, dense display, geometry
// ---------------------------------------------------------------------------------------------------
matrix("C10: all context modes (Full, Compact, Blizzard, Off) and the raid instance", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    for _, mode in ipairs({ "FULL", "COMPACT", "BLIZZARD" }) do
      ADDON:GetConfig().contextModes[ADDON:GetContext()] = mode
      Raid("Ring 10") local s = RS() Roll("Mira Wald", 50) Roll("Torben Stein", 40)
      local c = RCard(s)
      CK(mode .. ": a card", c ~= nil, true)
      CK(mode .. ": full card, lines shown", #Lines(c), 2)
      CK(mode .. ": not a slim row", c:GetHeight() > 60, true)
      CK(mode .. ": button", c.duelBtn:IsShown() and c.duelBtn:IsEnabled(), true)
      Advance(10) CK(mode .. ": result", s.winner, "Mira Wald")
      Advance(20)
    end
    -- in a raid instance (default: Compact)
    INST = { true, "raid", "Molten Core", 409 } Fire("PLAYER_ENTERING_WORLD")
    CK("raid context", ADDON:GetContext(), "RAID") CK("default mode there", ADDON:GetContextMode(), "COMPACT")
    Raid("Ring 10") local t = RS() Roll("Mira Wald", 50)
    local c = RCard(t)
    CK("raid instance: full card with its list", #Lines(c) == 1 and c:GetHeight() > 60, true)
    Advance(10)
    for _, mode in ipairs({ "OFF" }) do
      ADDON:GetConfig().contextModes.RAID = mode
      PRINTS = {} Raid("Ring 10")
      CK("off: reported", Printed("RAID_ERR_OFF"), true)
    end
    -- switched off while a round runs: it is counted to its end
    ADDON:GetConfig().contextModes.RAID = "FULL"
    Raid("Ring 10") local u = RS() Roll("Mira Wald", 50)
    ADDON:GetConfig().contextModes.RAID = "OFF"
    Roll("Torben Stein", 90)
    Advance(10)
    CK("ended anyway", u.phase, "ENDED") CK("every roll up to the end counted", u.winner, "Torben Stein")
  `);
  noFails(env);
});

matrix("C10: a crowded stage (slim rows) keeps the countdown and the button; back to the full card afterwards", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    Raid("Ring 15") local s, c = RS(), RCard()
    Roll("Mira Wald", 50)
    local full = c:GetHeight()
    ADDON.RollStageUI.condensed = true
    ADDON.RollStageUI:PopulateCard(c, s, nil)
    CK("slim row", c:GetHeight() < 40, true)
    CK("button is there", c.duelBtn:IsShown() and c.duelBtn.text._t == ADDON:L("RAID_BTN_ANNOUNCE"), true)
    CK("the title carries the countdown", Has(Plain(c.titleText._t), "15 s") or Has(Plain(c.titleText._t), "14 s"), true)
    Pass(3)
    CK("and it counts down", Plain(c.titleText._t):find("1[12] s") ~= nil, true)
    local bl, _, bw = ScreenRect(c.duelBtn) local cl, _, cw = ScreenRect(c)
    CK("button inside the row", bl >= cl and bl + bw <= cl + cw + 0.5, true)
    CK("lines hidden in the slim row", #Lines(c), 0)
    Click(c) CK("one message from the slim row", #SENT_LINES, 1)
    ADDON.RollStageUI.condensed = false
    ADDON.RollStageUI:PopulateCard(c, s, nil)
    CK("full again", c:GetHeight(), full)
    CK("line again", #Lines(c), 1)
    Advance(15) CK("ended", s.phase, "ENDED")
  `);
  noFails(env);
});

matrix("C10: labels fit their elements at 100 and 140 percent font and on a narrow card", (env) => {
  env.login();
  env.run(`${PRE}
    local cfg = ADDON:GetConfig()
    local function Fits(tag)
      local c = RCard()
      local btn = c.duelBtn
      CK(tag .. ": label fits its button", btn.text:GetStringWidth() + 8 <= btn:GetWidth(), true)
      local bl, _, bw = ScreenRect(btn) local cl, _, cw = ScreenRect(c)
      CK(tag .. ": button inside the card", bl >= cl - 0.5 and bl + bw <= cl + cw + 0.5, true)
      return c
    end
    local function Run(scale, width)
      cfg.fontScale = scale cfg.cardWidth = width
      ADDON.RollStageUI:ApplyLayout() ADDON.RollStageUI:RefreshLocale()
      local t = scale .. "/" .. width
      Party(0) PARTY = {} GROUP = 0 Fire("GROUP_ROSTER_UPDATE")
      Raid("Ring 15") Roll(PNAME, 20)
      Fits(t .. " no group")
      Party(4) Fire("GROUP_ROSTER_UPDATE") ADDON.RollStageUI:UpdateCard(RS())
      local c = Fits(t .. " announce")
      CHAT_LOCKDOWN = true ADDON.RollStageUI:UpdateCard(RS()) Fits(t .. " locked") CHAT_LOCKDOWN = false
      ADDON.RollStageUI:UpdateCard(RS())
      Click(c) Fits(t .. " announced")
      -- the rows of a typical round
      Roll("Mira Wald", 50) Roll("Mira Wald", 51) Roll("Torben Stein", 99, 99)
      local avail = c:GetWidth() - 84 - 6
      for _, l in ipairs(Lines(c)) do
        local plain = Plain(l)
        if width >= 360 and (scale == 100 or not Has(plain, "(+")) then
          CK(t .. ": line fits: " .. plain, c.lines[1]:GetStringWidth() >= 0 and (function() c.lines[1]:SetText(l) return c.lines[1]:GetStringWidth() end)() <= avail, true)
        end
      end
      Advance(15)
      Fits(t .. " result")
      Click(c) Fits(t .. " posted")
      Advance(30)
      Raid("Hut 10") Roll("Mira Wald", 50) Roll("Torben Stein", 50) Advance(10)
      Fits(t .. " tie-break")
      Advance(30) Fits(t .. " tie, no decision")
      Advance(30)
      Raid("Leer 10") Advance(10)
      Fits(t .. " nobody")
      CK(t .. ": no result to announce", RCard().duelBtn:IsEnabled(), false)
      Advance(30)
    end
    Run(100, 360) Run(140, 360) Run(100, 280) Run(140, 280)
  `);
  noFails(env);
});

matrix("C10: German and English texts exist for every new key, with real umlauts", (env) => {
  env.login();
  env.run(`
    local keys = { "RAID_TITLE", "RAID_ITEM_NONE", "RAID_SPEC_MAIN", "RAID_SPEC_OFF", "RAID_SUB_RUN", "RAID_SUB_WON", "RAID_SUB_TIE_OPEN", "RAID_SUB_NOBODY",
      "RAID_SUB_STOPPED", "RAID_SUB_LEFT", "RAID_TAG_LATE", "RAID_EXTRA", "RAID_BTN_ANNOUNCE", "RAID_BTN_RESULT", "RAID_BTN_NONE", "RAID_BTN_LOCKED",
      "RAID_BTN_ANNOUNCED", "RAID_BTN_POSTED", "RAID_BTN_WAIT", "RAID_BTN_NORESULT", "RAID_CHAT_ANNOUNCE", "RAID_CHAT_WON", "RAID_CHAT_TIE", "HELP_RAID",
      "RAID_STARTED", "RAID_STOPPED", "RAID_STOP_NONE", "RAID_ERR_BUSY", "RAID_ERR_OFF", "RAID_ERR_SECONDS", "RAID_ERR_ITEM", "RAID_ERR_DUEL", "DUEL_ERR_RAID" }
    local cfg = ADDON:GetConfig()
    local seen = {}
    for _, loc in ipairs({ "enUS", "deDE" }) do
      cfg.locale = loc
      for _, k in ipairs(keys) do
        local t = ADDON:L(k)
        CK(loc .. " " .. k, t ~= k and t ~= "", true)
        seen[loc .. k] = t
      end
    end
    local different = 0 for _, k in ipairs(keys) do if seen["enUS" .. k] ~= seen["deDE" .. k] then different = different + 1 end end
    CK("the German texts are not the English ones", different >= #keys - 3, true)
    cfg.locale = "deDE"
    CK("umlaut: gewürfelt", ADDON:L("RAID_SUB_NOBODY"), "Niemand hat gewürfelt")
    CK("umlaut: zählt", ADDON:L("RAID_EXTRA", 2), "+2 zählt nicht")
    CK("umlaut: läuft", ADDON:L("RAID_BTN_WAIT"), "Stechen läuft")
    CK("umlaut: für", ADDON:L("RAID_ERR_OFF"):find("für", 1, true) ~= nil, true)
    cfg.locale = "AUTO"
  `);
  noFails(env);
});

matrix("C10: nothing is rolled or sent without a click, whatever happens in a round", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    Raid("Ring 15") Roll("Mira Wald", 50) Roll("Torben Stein", 50) Advance(15)
    Roll("Mira Wald", 60) Roll("Torben Stein", 70) Advance(30)
    PARTY = {} GROUP = 0 Fire("GROUP_ROSTER_UPDATE") Fire("PLAYER_ENTERING_WORLD")
    CK("no message", #SENT_LINES, 0) CK("no roll by the addon", #RANDOM_ROLLS, 0) CK("no loot roll made", ROLLED_N, 0)
  `);
  noFails(env);
});
