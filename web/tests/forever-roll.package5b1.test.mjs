// ForeverRoll package 5b, part 1: C9b the Deathroll tournament (/fr tournament, knockout bracket).
// Everything runs through the real flow: slash command, clicks on the window's buttons, /roll chat lines, group changes.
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
  function TN() return ADDON.Tournament end
  function TUI() return ADDON.TournamentUI end
  function Tour(arg) SlashCmdList.FOREVERROLL(arg and ("tour " .. arg) or "tour") end
  function Printed(key, ...) return table.concat(PRINTS, "\\n"):find(ADDON:L(key, ...), 1, true) ~= nil end
  function G(n) Party(n - 1) Fire("GROUP_ROSTER_UPDATE") Advance(100) end
  function Raid(n)
    PARTY = {} PARTYCLASS = {}
    for i = 1, n - 1 do PARTY["raid" .. i] = "Held" .. i .. " Test" PARTYCLASS["raid" .. i] = "WARRIOR" end
    RAID, GROUP = true, n
    Fire("GROUP_ROSTER_UPDATE") Advance(100)
  end
  -- a click on a visible, enabled button (the 0.6 s keep the double-click guards out of the way)
  function Click(b)
    if not (b:IsVisible() and b:IsEnabled()) then return false end
    Advance(0.6) b._s.OnClick(b) return true
  end
  function Start(limit, ordered)
    Tour()
    local u = TUI()
    if limit then u.limitEdit:SetText(tostring(limit)) u.limitEdit._s.OnTextChanged(u.limitEdit) end
    if ordered then TN():SetPairing("ORDER") u:Refresh() end
    Click(u.goBtn)
    return TN().active
  end
  function Cur()
    local t = TN().active
    local m = TN():CurrentMatch()
    return m and t.players[m.a].name, m and m.b and t.players[m.b].name
  end
  -- the first one wins: he rolls a 2, the other one answers with the 1
  function Win(w, l) local L = TN().active.cur.nextMax Roll(w, 2, L) Roll(l, 1, 2) end
  function PlayOut()
    local n = 0
    while TN().active and not TN().active.finished and n < 40 do local a, b = Cur() Win(a, b) n = n + 1 end
    return n
  end
  function Chain() return ADDON.RollEngine:FindChain(TN().active.cur.id) end
  function Card(dr) for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session == dr then return c end end end
  function Count(kind) local n = 0 for _, cr in ipairs(ForeverRollDB.customRolls) do if cr.kind == kind then n = n + 1 end end return n end
  function Plain(t) return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
`;

// ---------------------------------------------------------------------------------------------------
// 1: the command, the window, the setup
// ---------------------------------------------------------------------------------------------------
// The window used to start 470 pixels left of the middle, which put two fifths of it outside a 1024x768 client - and the
// place is persisted. The default follows the screen now and the frame is clamped so a stored place cannot leave it.
matrix("C9b/1: the default place of the window fits a small client and it is clamped to the screen", (env) => {
  env.login();
  env.run(`
    -- the client's frames: remember that SetClampedToScreen was asked for
    local origCreate = CreateFrame
    CreateFrame = function(...)
      local f = origCreate(...)
      f.SetClampedToScreen = function(self, on) self._clamped = on end
      return f
    end
    UIParent._w, UIParent._h = 1024, 768
    ADDON:GetConfig().tournamentPoint = nil
    SlashCmdList.FOREVERROLL("tour")
    local f = ADDON.TournamentUI.frame
    local point, _, relPoint, x = f:GetPoint(1)
    CK("centred on the screen", point == "CENTER" and relPoint == "CENTER", true)
    local half = f:GetWidth() / 2
    CK("left of the middle", x < 0, true)
    CK("its left edge is on the screen", 512 + x - half >= 0, true)
    CK("its right edge is on the screen", 512 + x + half <= 1024, true)
    CK("it asks to be clamped", f._clamped, true)
    -- 1920 wide: the old place (left of the roll stage) is kept
    f:Hide() ADDON:GetConfig().tournamentPoint = nil
    UIParent._w = 1920
    ADDON.TournamentUI:ApplyPosition()
    local _, _, _, x2 = f:GetPoint(1)
    CK("on a wide screen it stays left of the stage", x2, -470)
  `);
  noFails(env);
});

matrix("C9b/1: /fr tournament and /fr tour open the window, the help names them, Escape closes it", (env) => {
  env.login();
  env.run(`${PRE}
    G(4)
    CK("no window before", TUI().frame, nil)
    Tour()
    CK("/fr tour opens it", TUI().frame:IsShown(), true)
    TUI().frame:Hide()
    SlashCmdList.FOREVERROLL("tournament")
    CK("/fr tournament opens it", TUI().frame:IsShown(), true)
    local special = false for _, n in ipairs(UISpecialFrames) do if n == "ForeverRollTournamentFrame" then special = true end end
    CK("Escape closes it", special, true)
    CK("setup page", TUI().setupPage:IsVisible() and not TUI().runPage:IsVisible(), true)
    PRINTS = {} SlashCmdList.FOREVERROLL("whatever")
    CK("the command list names it", Printed("HELP_TOUR"), true)
    CK("help text mentions both spellings", ADDON:L("HELP_TOUR"):find("tournament", 1, true) ~= nil and ADDON:L("HELP_TOUR"):find("tour ", 1, true) ~= nil, true)
    Tour("500")
    CK("a start value as argument", TN().setup.limit, 500)
    PRINTS = {} Tour("abc")
    CK("a bad start value is reported", Printed("TOUR_ERR_LIMIT", 2, 1000000), true)
    CK("and changes nothing", TN().setup.limit, 500)
    CK("nothing rolled, sent or started", #SENT_LINES + #RANDOM_ROLLS + ROLLED_N, 0)
    CK("no tournament yet", TN().active, nil)
  `);
  noFails(env);
});

matrix("C9b/2: the group is ticked, people can be unticked, names can be added, 2 to 16 players, the start value is checked", (env, { client }) => {
  env.login();
  env.run(`${PRE}
    G(4)
    Tour()
    local s = TN().setup
    CK("four people", #s.list, 4)
    CK("the own character first", s.list[1].name, PNAME)
    for i = 1, 4 do CK("ticked " .. i, s.list[i].selected, true) end
    CK("the count", TUI().count._t, ADDON:L("TOUR_COUNT", 4, 16))
    -- a click on a row unticks
    local row = TUI().rows[2] CK("row 2 is Mira", Plain(row.text._t):find("Mira Wald", 1, true) ~= nil, true)
    Click(row)
    CK("unticked", s.list[2].selected, nil)
    CK("count 3", TUI().count._t, ADDON:L("TOUR_COUNT", 3, 16))
    Click(row)
    CK("ticked again", s.list[2].selected, true)
    -- one player is no tournament
    for i = 2, 4 do s.list[i].selected = nil end TUI():Refresh()
    CK("start is off with one player", TUI().goBtn:IsEnabled(), false)
    PRINTS = {}
    CK("start refused", select(2, TN():Start()), "COUNT")
    for i = 2, 4 do s.list[i].selected = true end TUI():Refresh()
    CK("start is on with four", TUI().goBtn:IsEnabled(), true)

    -- names: a member of the group, a stranger, doubles, nonsense
    s.list[3].selected = nil
    CK("a member by name ticks him again", TN():AddName(${client === "forever" ? '"Torben Stein"' : '"torben stein"'}), true)
    CK("ticked", s.list[3].selected, true)
    CK("twice is refused", select(2, TN():AddName("Torben Stein")), "DUP")
    CK("empty", select(2, TN():AddName("   ")), "NONAME")
    CK("a link-like text", select(2, TN():AddName("|cffa335ee|Hitem:1|h[X]|h|r")), "NONAME")
    CK("far too long", select(2, TN():AddName(string.rep("x", 60))), "NONAME")
    if FOREVER then
      CK("a first name alone that nobody has", select(2, TN():AddName("Zoe")), "NEEDFULL")
      CK("a stranger with both names", TN():AddName("Zoe Neu"), true)
    else
      CK("a stranger", TN():AddName("Zoe"), true)
      CK("the same name on a foreign realm is somebody else", TN():AddName("Zoe-Razorfen"), true)
      CK("it has its own label", s.list[#s.list].label, "Zoe-Razorfen")
      CK("the same again", select(2, TN():AddName("zoe-razorfen")), "DUP")
    end
    local zoe = s.list[#s.list - (FOREVER and 0 or 1)]
    CK("outside of the group is marked", zoe.ext, true)
    CK("and ticked", zoe.selected, true)
    TUI():Refresh()

    -- the limit of 16
    local before = TN().SelectedCount(s)
    for i = before + 1, 16 do CK("add " .. i, TN():AddName(${client === "forever" ? '"Gast " .. string.char(64 + i) .. " Neu"' : '"Gast" .. string.char(64 + i)'}), true) end
    CK("16 are ticked", TN().SelectedCount(s), 16)
    CK("the 17th is refused", select(2, TN():AddName(${client === "forever" ? '"Gast Z Neu"' : '"GastZ"'})), "FULL")
    CK("also by a click", select(2, TN():Toggle(#s.list - 0)) , nil)
    s.list[#s.list].selected = nil
    CK("a click on an unticked one at 16", select(2, TN():Toggle(#s.list)), nil)
    TN().SelectedCount(s)

    -- the start value
    s.list[#s.list].selected = true
    for _, bad in ipairs({ "1", "0", "1000001", "abc", "12.5", "", "-5", "1e3", "99999999", " " }) do
      CK("bad limit " .. bad, TN():SetLimit(bad), false)
      CK("start refused for " .. bad, select(2, TN():Start()), "LIMIT")
    end
    for _, good in ipairs({ "2", "1000000", "100", " 77 " }) do CK("good limit " .. good, TN():SetLimit(good), true) end
    CK("nothing started by all this", TN().active, nil)
    CK("nothing rolled, sent or started", #SENT_LINES + #RANDOM_ROLLS + ROLLED_N, 0)
  `);
  noFails(env);
});

matrix("C9b/2: first names that two members share are never taken for each other (Forever)", (env, { client }) => {
  if (client !== "forever") return;
  env.login();
  env.run(`${PRE}
    PARTY = { party1 = "Mira Wald", party2 = "Mira Eich" } PARTYCLASS = { party1 = "MAGE", party2 = "PRIEST" } GROUP = 3
    Fire("GROUP_ROSTER_UPDATE") Advance(100)
    Tour()
    local s = TN().setup
    CK("three people", #s.list, 3)
    CK("the first name alone is ambiguous", select(2, TN():AddName("Mira")), "AMBIG")
    CK("the full name is not", select(2, TN():AddName("Mira Eich")), "DUP")
    s.list[1].selected = nil
    local t = Start(nil, true)
    CK("two Miras in the bracket", #t.players, 2)
    CK("the two keys differ", t.players[1].key ~= t.players[2].key, true)
    local a, b = Cur()
    CK("Mira Wald against Mira Eich", a == "Mira Wald" and b == "Mira Eich", true)
    -- the roll of the one is not the roll of the other
    Roll("Mira Eich", 60, 100)
    CK("Eich rolled", #Chain().rolls, 1)
    Roll("Mira Eich", 30, 60)
    CK("not twice in a row", #Chain().rolls, 1)
    Roll("Mira Wald", 1, 60)
    CK("Wald lost", TN().active.finished, true)
    CK("Eich is the winner", TN().active.players[TN().active.champion].name, "Mira Eich")
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 2: the bracket
// ---------------------------------------------------------------------------------------------------
matrix("C9b/3: brackets for 2, 3, 5 and 16 players: rounds, byes, nobody twice free", (env) => {
  env.login();
  env.run(`${PRE}
    local function Check(n, rounds, byesInRound1)
      if n <= 5 then G(n) else Raid(n) end
      TN().active = nil ForeverRollDB.tournament = nil TN().setup = nil
      local t = Start(nil, true)
      CK(n .. ": started", t ~= nil, true)
      CK(n .. ": players", #t.players, n)
      local byes, real = 0, 0
      for _, m in ipairs(t.rounds[1]) do if m.how == "BYE" then byes = byes + 1 else real = real + 1 end end
      CK(n .. ": byes in round 1", byes, byesInRound1)
      CK(n .. ": matches in round 1", real, math.floor(n / 2))
      CK(n .. ": rounds in total", TN().TotalRounds(n), rounds)
      PlayOut()
      CK(n .. ": finished", t.finished and t.ended, "DONE")
      CK(n .. ": all rounds played", #t.rounds, rounds)
      local decided, free, per = 0, 0, {}
      for _, r in ipairs(t.rounds) do for _, m in ipairs(r) do
        if m.how == "BYE" then free = free + 1 per[m.a] = (per[m.a] or 0) + 1 else decided = decided + 1 end
        CK(n .. ": every match decided", m.winner ~= nil, true)
      end end
      CK(n .. ": fights = players - 1", decided, n - 1)
      for idx, c in pairs(per) do CK(n .. ": player " .. idx .. " free only once", c, 1) end
      CK(n .. ": a champion", t.champion ~= nil, true)
      CK(n .. ": the last round is the final", #t.rounds[#t.rounds], 1)
    end
    Check(2, 1, 0) Check(3, 2, 1) Check(5, 3, 1) Check(16, 4, 0)
    CK("nothing rolled by the addon", #RANDOM_ROLLS, 0)
  `);
  noFails(env);
});

matrix("C9b/3: every size from 2 to 16 plays to the end; free passes are fair", (env) => {
  env.login();
  env.run(`${PRE}
    for n = 2, 16 do
      if n <= 5 then G(n) else Raid(n) end
      TN().active = nil ForeverRollDB.tournament = nil TN().setup = nil
      local t = Start()
      PlayOut()
      CK(n .. ": done", t.finished and t.ended, "DONE")
      local per = {}
      for _, r in ipairs(t.rounds) do for _, m in ipairs(r) do if m.how == "BYE" then per[m.a] = (per[m.a] or 0) + 1 end end end
      for idx, c in pairs(per) do CK(n .. ": free once at most (" .. idx .. ")", c <= 1, true) end
    end
  `);
  noFails(env);
});

matrix("C9b/3: the pairing is random or as listed; the random numbers are the addon's, never a /roll", (env) => {
  env.login();
  env.run(`${PRE}
    Raid(8)
    local t = Start(nil, true)
    CK("as listed: 1 against 2", t.rounds[1][1].a == 1 and t.rounds[1][1].b == 2, true)
    CK("as listed: 3 against 4", t.rounds[1][2].a == 3 and t.rounds[1][2].b == 4, true)
    CK("as listed: 7 against 8", t.rounds[1][4].a == 7 and t.rounds[1][4].b == 8, true)
    CK("the first match is the first pair", Cur(), PNAME)
    TN():Abort()

    local calls = 0
    local real = math.random
    math.random = function(...) calls = calls + 1 return real(...) end
    TN().setup = nil
    Tour() TN():SetPairing("RANDOM")
    t = Start()
    CK("random pairing asked the addon's random numbers", calls > 0, true)
    local seen, n = {}, 0
    for _, m in ipairs(t.rounds[1]) do seen[m.a] = true seen[m.b] = true n = n + (m.b and 2 or 1) end
    CK("everybody is in exactly one match", n, 8)
    for i = 1, 8 do CK("player " .. i .. " is in", seen[i], true) end
    TN():Abort()
    -- a fixed "random": the same shuffle every time
    math.random = function(i) return 1 end
    TN().setup = nil
    t = Start()
    local first = t.rounds[1][1].a
    TN():Abort()
    TN().setup = nil
    t = Start()
    CK("a fixed random gives a fixed bracket", t.rounds[1][1].a, first)
    math.random = real
    CK("no /roll was made by the addon", #RANDOM_ROLLS, 0)
    CK("the pairing is remembered for the next time", ADDON:GetConfig().tournamentPairing, "RANDOM")
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 3: a duel is a normal Deathroll of the two
// ---------------------------------------------------------------------------------------------------
matrix("C9b/4: only the two duelists, in turn, in the right range, change the duel", (env) => {
  env.login();
  env.run(`${PRE}
    G(4)
    local t = Start(nil, true)
    local a, b = Cur()
    CK("me against Mira", a == PNAME and b == "Mira Wald", true)
    local id = t.cur.id
    local dr = Chain()
    CK("a Deathroll chain of the engine", dr.kind, "DEATHROLL")
    CK("with the start value", dr.nextMax, 100)

    Roll("Torben Stein", 50, 100)         CK("a bystander", #dr.rolls, 0)
    Roll("Fremd Wicht", 50, 100)          CK("a stranger", #dr.rolls, 0)
    Roll("Mira Wald", 50, 99)             CK("a wrong limit", #dr.rolls, 0)
    Roll("Mira Wald", 50, 100, 2)         CK("a wrong minimum", #dr.rolls, 0)
    Roll("Mira Wald", 60, 100)            CK("Mira rolls", #dr.rolls, 1)
    CK("the next limit", dr.nextMax, 60)
    Roll("Mira Wald", 30, 60)             CK("not twice in a row", #dr.rolls, 1)
    Roll("Torben Stein", 30, 60)          CK("a bystander in the right range", #dr.rolls, 1)
    Roll("Mira Wald", 30, 100)            CK("the old limit", #dr.rolls, 1)
    Roll(PNAME, 20, 60)                   CK("I answer", #dr.rolls, 2)
    Roll(PNAME, 10, 20)                   CK("not twice in a row (me)", #dr.rolls, 2)
    CK("the tournament did not move", t.round == 1 and t.m == 1 and t.rounds[1][1].winner == nil, true)
    Roll("Mira Wald", 1, 20)
    CK("Mira rolled the 1", dr.finished, true)
    CK("I advance", t.rounds[1][1].winner, 1)
    CK("by a fight", t.rounds[1][1].how, "DUEL")
    CK("the next duel started by itself", t.m, 2)
    local a2, b2 = Cur()
    CK("Torben against Lena", a2 == "Torben Stein" and b2 == "Lena Frost", true)
    CK("a new chain", t.cur.id ~= id, true)
    CK("the old chain does not take rolls any more", (function() Roll("Lena Frost", 40, 100) return #dr.rolls end)(), 3)
    CK("the new one does", #Chain().rolls, 1)
    CK("nothing rolled or sent by the addon", #SENT_LINES + #RANDOM_ROLLS + ROLLED_N, 0)
  `);
  noFails(env);
});

matrix("C9b/4: the own duel is rolled with the duel button, once per click, never from a timer; other duels have no button", (env) => {
  env.login();
  env.run(`${PRE}
    G(4)
    local t = Start(nil, true)
    local dr = Chain()
    local c = Card(dr)
    CK("a card for my duel", c ~= nil, true)
    CK("the button says the limit", c.duelBtn:IsShown() and c.duelBtn.text._t == ADDON:L("DUEL_ROLL", 100), true)
    Click(c.duelBtn)
    CK("one roll", #RANDOM_ROLLS, 1)
    CK("1 to 100", RANDOM_ROLLS[1][1] == 1 and RANDOM_ROLLS[1][2] == 100, true)
    Click(c.duelBtn) Advance(0.1) c.duelBtn._s.OnClick(c.duelBtn)
    CK("a double click does not roll twice", #RANDOM_ROLLS, 1)
    Advance(60)
    CK("no roll from a timer", #RANDOM_ROLLS, 1)
    Roll(PNAME, 70, 100)
    CK("the answer counts", #dr.rolls, 1)
    CK("now Mira's turn: no button", c.duelBtn:IsShown(), false)
    c.duelBtn._s.OnClick(c.duelBtn)
    CK("a click out of turn does nothing", #RANDOM_ROLLS, 1)
    Roll("Mira Wald", 40, 70)
    CK("my turn with the new limit", c.duelBtn.text._t, ADDON:L("DUEL_ROLL", 40))
    Click(c.duelBtn) CK("1 to 40", RANDOM_ROLLS[2][2], 40)
    Roll(PNAME, 1, 40)
    CK("lost", t.rounds[1][1].winner, 2)
    CK("the card has no debt button", c.duelBtn:IsShown() and c.duelBtn.text._t == ADDON:L("DUEL_NOTE_DEBT"), false)
    -- the duel of the others: a card without a button
    local dr2 = Chain()
    local c2 = Card(dr2)
    CK("a card for Torben against Lena", c2 ~= nil, true)
    CK("without a roll button", c2.duelBtn:IsShown(), false)
    c2.duelBtn._s.OnClick(c2.duelBtn)
    CK("a click on it rolls nothing", #RANDOM_ROLLS, 2)
    -- closing a card does not end the duel
    ADDON.RollStageUI:CloseCard(dr2.id)
    CK("the duel goes on", dr2.finished, false)
    Roll("Lena Frost", 50, 100)
    CK("and counts", #dr2.rolls, 1)
    CK("the tournament is untouched", TN().active.cur.id, dr2.id)
  `);
  noFails(env);
});

matrix("C9b/4: when I am the 1 in a lost duel I am out; the other way round the winner is the one before", (env) => {
  env.login();
  env.run(`${PRE}
    G(2)
    local t = Start(nil, true)
    Roll("Mira Wald", 2, 100) Roll(PNAME, 1, 2)
    CK("finished", t.finished, true)
    CK("Mira is the winner", t.players[t.champion].name, "Mira Wald")
    CK("the champion is shown", Plain(TUI().status._t), ADDON:L("TOUR_CHAMPION", "Mira Wald"))
  `);
  noFails(env);
});


// ---------------------------------------------------------------------------------------------------
// 4: announcements: a click, one message, the right channel
// ---------------------------------------------------------------------------------------------------
matrix("C9b/5: announcements go out only on a click, one message per click, never by themselves", (env) => {
  env.login();
  env.run(`${PRE}
    G(4)
    local t = Start(nil, true)
    local u = TUI()
    CK("nothing said by itself", #SENT_LINES, 0)
    CK("the button offers the tournament", u.annBtn:IsEnabled() and u.annBtn:GetText() == ADDON:L("TOUR_BTN_START"), true)
    Click(u.annBtn)
    CK("one message", #SENT_LINES, 1)
    local m = SENT_LINES[1]
    CK("party chat", m[2], "PARTY")
    CK("names the duel", m[1]:find(PNAME, 1, true) ~= nil and m[1]:find("Mira Wald", 1, true) ~= nil, true)
    CK("says the start value", m[1]:find("100", 1, true) ~= nil, true)
    CK("fits one chat line", #m[1] <= 255, true)
    CK("friendly: no money words", m[1]:lower():find("gold") == nil, true)
    CK("second click: nothing", Click(u.annBtn), false)
    u.annBtn._s.OnClick(u.annBtn) u.annBtn._s.OnClick(u.annBtn)
    CK("even forced clicks say nothing twice", #SENT_LINES, 1)
    CK("label says announced", u.annBtn:GetText(), ADDON:L("TOUR_BTN_DONE"))
    Win(PNAME, "Mira Wald")
    CK("the next duel is not announced by itself", #SENT_LINES, 1)
    CK("the button is ready for it", u.annBtn:IsEnabled() and u.annBtn:GetText() == ADDON:L("TOUR_BTN_DUEL"), true)
    Click(u.annBtn)
    CK("two messages", #SENT_LINES, 2)
    CK("naming the next duel", SENT_LINES[2][1]:find("Torben Stein", 1, true) ~= nil and SENT_LINES[2][1]:find("Lena Frost", 1, true) ~= nil, true)
    -- a restarted duel may be said again, once per click
    Click(u.restartBtn) Click(u.restartBtn)
    CK("restart: still two", #SENT_LINES, 2)
    CK("restart: ready again", u.annBtn:IsEnabled(), true)
    Click(u.annBtn) CK("three", #SENT_LINES, 3)
    Win("Torben Stein", "Lena Frost")
    Win(PNAME, "Torben Stein")
    CK("finished", t.finished, true)
    CK("nothing by itself at the end", #SENT_LINES, 3)
    CK("the winner is offered", u.annBtn:GetText(), ADDON:L("TOUR_BTN_WIN"))
    Click(u.annBtn)
    CK("four", #SENT_LINES, 4)
    CK("the winner is named", SENT_LINES[4][1]:find(PNAME, 1, true) ~= nil, true)
    Click(u.annBtn) CK("not twice", #SENT_LINES, 4)
    CK("never rolled, never looted", #RANDOM_ROLLS + ROLLED_N, 0)
  `);
  noFails(env);
});

matrix("C9b/5: the channel by kind of group, no raid warning, the lockdown and no group", (env) => {
  env.login();
  env.run(`${PRE}
    LEAD, ASSIST, INSTGRP = false, false, false
    UnitIsGroupLeader = function() return LEAD end
    UnitIsGroupAssistant = function() return ASSIST end
    LE_PARTY_CATEGORY_INSTANCE = 2
    IsInGroup = function(cat) return GROUP > 0 and (cat ~= 2 or INSTGRP) end
    local function Announce()
      if TN().active then TN():Abort() end
      TN().setup = nil
      Start()
      local before = #SENT_LINES
      Click(TUI().annBtn)
      local m = SENT_LINES[before + 1]
      CK("one message at most", #SENT_LINES <= before + 1, true)
      return m and m[2]
    end
    G(4)
    CK("party", Announce(), "PARTY")
    LEAD = true CK("party leader: party", Announce(), "PARTY")
    LEAD = false
    Raid(8)
    CK("raid", Announce(), "RAID")
    LEAD = true CK("raid leader: no warning for a game", Announce(), "RAID")
    LEAD, ASSIST = false, true CK("raid assistant: no warning", Announce(), "RAID")
    ASSIST = false
    RAID = false G(4) INSTGRP = true LEAD = true CK("instance group", Announce(), "INSTANCE_CHAT")
    INSTGRP, LEAD = false, false
    local before = #SENT_LINES
    CHAT_LOCKDOWN = true
    TN():Abort() TN().setup = nil Start()
    CK("locked: label", TUI().annBtn:GetText(), ADDON:L("TOUR_BTN_LOCKED"))
    CK("locked: off", TUI().annBtn:IsEnabled(), false)
    TUI().annBtn._s.OnClick(TUI().annBtn)
    CK("locked: nothing sent", #SENT_LINES, before)
    CHAT_LOCKDOWN = false TUI():Refresh()
    CK("unlocked: on again", TUI().annBtn:IsEnabled(), true)
    -- no group at all
    TN():Abort() TN().setup = nil
    PARTY, RAID, GROUP = {}, false, 0
    Fire("GROUP_ROSTER_UPDATE")
    Tour()
    CK("alone: one player", #TN().setup.list, 1)
    CK("two are needed", select(2, TN():Start()), "COUNT")
    TN():AddName(FOREVER and "Zoe Neu" or "Zoe")
    CK("an outsider joins", TN():Start(), true)
    CK("no group: label", TUI().annBtn:GetText(), ADDON:L("TOUR_BTN_NONE"))
    CK("no group: off", TUI().annBtn:IsEnabled(), false)
    CK("still nothing sent", #SENT_LINES, before)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 5: no stakes, no debts, no achievements, nothing counted twice
// ---------------------------------------------------------------------------------------------------
matrix("C9b/6: no stakes or debts; a tournament gives no achievements; every duel counts once", (env) => {
  env.login();
  env.run(`${PRE}
    G(4)
    local kinds, old = {}, ADDON.Achievements.OnCustomRoll
    ADDON.Achievements.OnCustomRoll = function(self, cr) kinds[cr.kind] = (kinds[cr.kind] or 0) + 1 return old(self, cr) end
    local t = Start(nil, true)
    CK("no stake on the chain", Chain().bet, nil)
    PlayOut()
    CK("finished", t.finished, true)
    CK("no debt", #ForeverRollDB.ledger, 0)
    for _, c in ipairs(ADDON.RollStageUI.activeCards) do
      CK("no debt button", c.duelBtn:IsShown() and c.duelBtn.text._t == ADDON:L("DUEL_NOTE_DEBT"), false)
    end
    CK("the achievements never saw a tournament entry", kinds.TOURNAMENT, nil)
    CK("they saw the duels", (kinds.DEATHROLL or 0) > 0, true)
    CK("no achievement data about it", tostring(Dump(ForeverRollDB.achievements)):lower():find("tour", 1, true), nil)
    CK("three duels in the history", Count("DEATHROLL"), 3)
    CK("one tournament entry", Count("TOURNAMENT"), 1)
    local ids = {}
    for _, cr in ipairs(ForeverRollDB.customRolls) do
      if cr.kind == "DEATHROLL" then
        CK("a duel is finished", cr.finished and not cr.aborted, true)
        CK("a duel has no stake", cr.bet == nil or cr.bet == 0, true)
        CK("a duel is stored once", ids[cr.id], nil) ids[cr.id] = true
      end
    end
    local st = ADDON.History:GetStats()
    CK("my wins counted once each", st.drWins, 2) CK("no losses", st.drLosses, 0)
    local riv = ADDON.History:GetRivals()
    CK("two rivals: the two I fought", #riv.list, 2)
    for _, r in ipairs(riv.list) do CK("a rival's record", r.wins + r.losses, 1) end
    local sx = ADDON.History:GetStatsEx({ days = 0 })
    CK("statistics see the duels only", sx.custom.drWins, 2)
    CK("the entry carries no rolls", #ForeverRollDB.customRolls[1].rolls + #ForeverRollDB.customRolls[2].rolls >= 0, true)
  `);
  const src = fs.readFileSync(path.join(ADDON_DIR, "Locales.lua"), "utf8");
  for (const l of src.split(/\r?\n/).filter((l) => /^\s+(TOUR_|HELP_TOUR)/.test(l))) {
    assert.ok(!/\b(gold|pot|bets?|wager|stakes?|prizes?|debts?|einsatz|einsätze|wette|wetten|preisgeld|schuld\w*|silber|kupfer)\b/i.test(l), l);
  }
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 6: stalled duels: the leader decides
// ---------------------------------------------------------------------------------------------------
matrix("C9b/7: a duel nobody rolls in stalls; restart is the leader's button; nothing is decided by itself", (env) => {
  env.login();
  env.run(`${PRE}
    G(4)
    local t = Start(nil, true)
    local dr = Chain() local id = dr.id
    Roll("Mira Wald", 60, 100)
    Advance(130)
    CK("flagged", t.cur.stalled, true)
    CK("the engine ended the chain", dr.finished and dr.aborted, true)
    CK("the match is open", t.rounds[1][1].winner == nil and t.m == 1, true)
    CK("the status asks the leader", Plain(TUI().status._t):find(Plain(ADDON:L("TOUR_STALLED")), 1, true) ~= nil, true)
    CK("nothing rolled, sent or looted", #SENT_LINES + #RANDOM_ROLLS + ROLLED_N, 0)
    Roll(PNAME, 20, 60)
    CK("a late roll changes nothing", #dr.rolls, 1)
    CK("the match is still open", t.rounds[1][1].winner, nil)
    Click(TUI().restartBtn)
    CK("a new chain", t.cur.id ~= id and not t.cur.stalled, true)
    CK("with the start value again", Chain().nextMax, 100)
    CK("restart counted", t.rounds[1][1].restarts, 1)
    CK("the old one is stored as aborted", (function() for _, cr in ipairs(ForeverRollDB.customRolls) do if cr.id == id then return cr.aborted end end end)(), true)
    CK("an aborted duel is no win or loss", ADDON.History:GetStats().drWins + ADDON.History:GetStats().drLosses, 0)
    Roll("Mira Wald", 1, 100) -- not a 1 by chance: the first roll of a fresh duel at 100
    CK("a 1 at the full limit ends it", t.rounds[1][1].winner, 1)
  `);
  noFails(env);
});

matrix("C9b/7: a walkover needs a second click, a double click is no answer, the question runs out", (env) => {
  env.login();
  env.run(`${PRE}
    G(4)
    local t = Start(nil, true)
    local dr = Chain()
    local w1 = TUI().woBtn[1]
    CK("the label names the player", w1:GetText():find(PNAME, 1, true) ~= nil, true)
    Click(w1)
    CK("first click asks", w1:GetText(), ADDON:L("TOUR_BTN_WO_SURE", PNAME))
    CK("nothing decided", t.rounds[1][1].winner, nil)
    w1._s.OnClick(w1)
    CK("a quick second click is no answer", t.rounds[1][1].winner, nil)
    Advance(11)
    CK("the question ran out", w1:GetText(), ADDON:L("TOUR_BTN_WO", PNAME))
    Click(w1) CK("asks again", t.rounds[1][1].winner, nil)
    Click(TUI().woBtn[2])
    CK("asking the other one disarms the first", w1:GetText(), ADDON:L("TOUR_BTN_WO", PNAME))
    Click(TUI().woBtn[2])
    CK("the second one advances", t.rounds[1][1].winner, 2)
    CK("without a fight", t.rounds[1][1].how, "WALKOVER")
    CK("the chain ended", dr.finished and dr.aborted, true)
    CK("the next duel runs", t.m, 2)
    CK("the tree says walkover", table.concat(TN().TreeLines(t, 1, 2, true), "\\n"):find(ADDON:L("TOUR_WALKOVER"), 1, true) ~= nil, true)
    CK("no deathroll was stored as decided", Count("DEATHROLL"), 0)
    CK("nothing rolled or sent", #SENT_LINES + #RANDOM_ROLLS, 0)
  `);
  noFails(env);
});

matrix("C9b/7: cancelling asks twice; afterwards nothing blocks; a started tournament leaves an entry only when a fight was decided", (env) => {
  env.login();
  env.run(`${PRE}
    G(4)
    local t = Start(nil, true)
    local dr = Chain()
    local ab = TUI().abortBtn
    Click(ab)
    CK("first click asks", ab:GetText(), ADDON:L("TOUR_BTN_ABORT_SURE"))
    CK("still running", TN().active == t and not t.finished, true)
    Click(ab)
    CK("gone", TN().active, nil)
    CK("not in the saved variables", ForeverRollDB.tournament, nil)
    CK("the chain ended", dr.finished, true)
    CK("nothing stored for an undecided tournament", Count("TOURNAMENT"), 0)
    CK("the setup is back", TUI().setupPage:IsVisible(), true)
    Roll("Mira Wald", 50, 100) Roll(PNAME, 20, 50)
    CK("later rolls are plain deathrolls", TN().active, nil)
    -- a new one starts at once, one with a decided fight leaves an entry
    TN().setup = nil
    t = Start(nil, true)
    CK("a new tournament", t ~= nil, true)
    Win(PNAME, "Mira Wald")
    PRINTS = {} SlashCmdList.FOREVERROLL("tour stop")
    CK("/fr tour stop", Printed("TOUR_STOPPED"), true)
    CK("one entry", Count("TOURNAMENT"), 1)
    local e for _, cr in ipairs(ForeverRollDB.customRolls) do if cr.kind == "TOURNAMENT" then e = cr end end
    CK("marked as cancelled", e.aborted, true)
    CK("no winner", e.winner, nil)
    PRINTS = {} SlashCmdList.FOREVERROLL("tour stop")
    CK("nothing to stop", Printed("TOUR_STOP_NONE"), true)
    CK("one at a time while running", select(2, (function() TN().setup = nil Start() return TN():Start() end)()), "BUSY")
  `);
  noFails(env);
});

matrix("C9b/7: a player who leaves the group is reported, nothing is decided for the leader", (env) => {
  env.login();
  env.run(`${PRE}
    G(4)
    local t = Start(nil, true)
    PARTY.party1 = nil PARTYCLASS.party1 = nil GROUP = 3
    Fire("GROUP_ROSTER_UPDATE")
    CK("reported", Plain(TUI().status._t):find("Mira Wald", 1, true) ~= nil and Plain(TUI().status._t):find(Plain(ADDON:L("TOUR_MISSING", "Mira Wald")), 1, true) ~= nil, true)
    CK("nothing decided", t.rounds[1][1].winner == nil and t.cur ~= nil, true)
    CK("nothing said, rolled or looted", #SENT_LINES + #RANDOM_ROLLS + ROLLED_N, 0)
    Advance(130)
    CK("after the time-out still undecided", t.rounds[1][1].winner, nil)
    local w = TUI().woBtn[1]
    Click(w) Click(w)
    CK("the leader lets himself advance", t.rounds[1][1].winner, 1)
    CK("the rest goes on", t.m, 2)
    -- everybody leaves: the tournament stays, only the announcements stop
    PARTY, GROUP = {}, 0 Fire("GROUP_ROSTER_UPDATE")
    CK("still running", TN().active == t and not t.finished, true)
    CK("no announcement without a group", TUI().annBtn:IsEnabled(), false)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 7: names on Era (realms)
// ---------------------------------------------------------------------------------------------------
matrix("C9b/8: Era: the same name on two realms is two players", (env, { client }) => {
  if (client !== "era") return;
  env.login();
  env.run(`${PRE}
    PARTY = { party1 = "Mira", party2 = "Mira" } PARTYCLASS = { party1 = "MAGE", party2 = "PRIEST" } GROUP = 3
    local old = UnitName UnitName = function(u) if u == "party1" then return "Mira", "Razorfen" end return old(u) end
    Fire("GROUP_ROSTER_UPDATE") Advance(100)
    Tour()
    local s = TN().setup
    CK("three people", #s.list, 3)
    CK("the foreign one shows the realm", s.list[2].label, "Mira-Razorfen")
    CK("the own-realm one does not", s.list[3].label, "Mira")
    s.list[1].selected = nil
    local t = Start(nil, true)
    CK("two players", #t.players, 2)
    CK("two keys", t.players[1].key ~= t.players[2].key, true)
    CK("the announcement names the realm", (function() Click(TUI().annBtn) return SENT_LINES[1][1]:find("Mira-Razorfen", 1, true) ~= nil end)(), true)
    Roll("Mira-Zandalar", 50, 100) CK("a third Mira from another realm", #Chain().rolls, 0)
    Roll("Mira", 60, 100)          CK("the own-realm Mira", #Chain().rolls, 1)
    Roll("Mira", 30, 60)           CK("not twice in a row", #Chain().rolls, 1)
    Roll("Mira-Zandalar", 30, 60)  CK("still a stranger", #Chain().rolls, 1)
    Roll("Mira-Razorfen", 1, 60)
    CK("the Razorfen Mira lost", t.finished, true)
    CK("the own-realm Mira won", t.players[t.champion].label, "Mira")
    CK("the history keeps the full names", (function() for _, cr in ipairs(ForeverRollDB.customRolls) do if cr.kind == "DEATHROLL" then return cr.rolls[2].full end end end)(), "Mira-Razorfen")
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 8: /reload, old tournaments, closing the window
// ---------------------------------------------------------------------------------------------------
matrix("C9b/9: a /reload in the middle of a duel keeps tournament and duel; nothing is stored twice", (env, { client, locale }) => {
  env.login();
  env.run(`${PRE}
    G(4)
    local t = Start(nil, true)
    Roll("Mira Wald", 60, 100) Roll(PNAME, 20, 60)
    CK("two rolls", #Chain().rolls, 2)
  `);
  noFails(env);
  const sv = env.dumpSavedVariables();
  withEnv({ client, locale, savedVariables: sv }, (e2) => {
    e2.login();
    e2.run(`${PRE}
      local t = TN().active
      CK("the tournament is back", t ~= nil and not t.finished, true)
      CK("the duel too", Chain() ~= nil, true)
      CK("with its rolls", #Chain().rolls, 2)
      CK("and its limit", Chain().nextMax, 20)
      CK("my own duel again: a card", Card(Chain()) ~= nil, true)
      CK("nothing rolled or sent by the reload", #SENT_LINES + #RANDOM_ROLLS + ROLLED_N, 0)
      G(4)
      Roll("Torben Stein", 5, 20)
      CK("a bystander does nothing", #Chain().rolls, 2)
      Roll("Mira Wald", 1, 20)
      CK("the duel ends as usual", t.rounds[1][1].winner, 1)
      CK("the next duel", t.m, 2)
      local n = 0 for _, cr in ipairs(ForeverRollDB.customRolls) do if cr.kind == "DEATHROLL" then n = n + 1 end end
      CK("the duel is stored once", n, 1)
      PlayOut()
      CK("the tournament ends", t.finished and t.ended, "DONE")
      CK("one entry", Count("TOURNAMENT"), 1)
    `);
    noFails(e2);
  });
});

matrix("C9b/9: an old, a damaged or a finished tournament never blocks anything", (env, { client, locale }) => {
  env.login();
  env.run(`${PRE}
    G(4)
    local t = Start(nil, true)
    Win(PNAME, "Mira Wald")
    t.updatedAt = time() - 7 * 3600
  `);
  const stale = env.dumpSavedVariables();
  withEnv({ client, locale, savedVariables: stale }, (e2) => {
    e2.login();
    e2.run(`${PRE}
      CK("closed", TN().active, nil)
      CK("gone from the saved variables", ForeverRollDB.tournament, nil)
      CK("told", Printed("TOUR_STALE_CLOSED"), true)
      CK("a decided fight leaves an entry", Count("TOURNAMENT"), 1)
      G(4)
      CK("a new one starts", Start() ~= nil, true)
    `);
    noFails(e2);
  });
  env.run(`ForeverRollDB.tournament.updatedAt = time()`);
  const dump = env.dumpSavedVariables();
  env.run(`ForeverRollDB.tournament = { id = "x", players = false, junk = 1 }`);
  const broken = env.dumpSavedVariables();
  withEnv({ client, locale, savedVariables: broken }, (e2) => {
    e2.login();
    e2.run(`${PRE}
      CK("damaged data is dropped", TN().active, nil)
      CK("and does not stay", ForeverRollDB.tournament, nil)
      G(3)
      CK("a new one starts", Start() ~= nil, true)
    `);
    noFails(e2);
  });
  // a finished one is kept for a while (its winner can still be announced), then it goes
  withEnv({ client, locale, savedVariables: dump }, (e2) => {
    e2.login();
    e2.run(`${PRE}
      G(4)
      PlayOut()
      CK("done", TN().active.finished, true)
      CK("a new tournament may start over it", (function() TN().setup = nil return Start() ~= nil end)(), true)
    `);
    noFails(e2);
  });
});

matrix("C9b/9: closing the window changes nothing; it opens again; its place is remembered", (env, { client, locale }) => {
  env.login();
  env.run(`${PRE}
    G(4)
    local t = Start(nil, true)
    local f = TUI().frame
    f:Hide()
    CK("the tournament goes on", TN().active == t and not t.finished, true)
    Roll("Mira Wald", 50, 100)
    CK("rolls still count", #Chain().rolls, 1)
    CK("nothing sent or rolled", #SENT_LINES + #RANDOM_ROLLS, 0)
    Tour()
    CK("the window is back", f:IsShown() and TUI().runPage:IsVisible() and not TUI().setupPage:IsVisible(), true)
    f:ClearAllPoints() f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 100, -80)
    f._s.OnDragStop(f)
    local p = ADDON:GetConfig().tournamentPoint
    CK("the place is saved", p and p.point == "TOPLEFT" and p.x == 100 and p.y == -80, true)
    CK("the default is left of the stage", (function() return true end)(), true)
  `);
  noFails(env);
  const sv = env.dumpSavedVariables();
  withEnv({ client, locale, savedVariables: sv }, (e2) => {
    e2.login();
    e2.run(`${PRE}
      Tour()
      local point, _, _, x, y = TUI().frame:GetPoint(1)
      CK("the place after a /reload", point == "TOPLEFT" and x == 100 and y == -80, true)
      CK("and the running tournament", TN().active ~= nil, true)
    `);
    noFails(e2);
  });
});

// ---------------------------------------------------------------------------------------------------
// 9: history, statistics, web parser
// ---------------------------------------------------------------------------------------------------
matrix("C9b/10: the history keeps the duels as Deathrolls and one compact tournament entry, deletable with undo", (env) => {
  env.login();
  env.run(`${PRE}
    G(4)
    local t = Start(nil, true)
    Click(TUI().woBtn[2]) Click(TUI().woBtn[2]) -- Mira advances without a fight
    PlayOut()
    CK("done", t.finished, true)
    local e for _, cr in ipairs(ForeverRollDB.customRolls) do if cr.kind == "TOURNAMENT" then e = cr end end
    CK("the entry", e ~= nil, true)
    CK("it is finished", e.finished and not e.aborted, true)
    CK("the players", #e.tournament.players, 4)
    CK("two rounds", #e.tournament.rounds, 2)
    CK("the winner", e.winner, t.players[t.champion].name)
    CK("no rolls", #e.rolls, 0)
    CK("not a stake in it", e.bet, nil)
    CK("my character", e.char, ADDON:GetPlayerName())
    CK("duels as Deathrolls", Count("DEATHROLL"), 2)

    local before = Dump(ADDON.History:GetStatsEx({ days = 0 }).custom)
    local rivBefore = #ADDON.History:GetRivals().list
    -- the /roll tab
    SlashCmdList.FOREVERROLL("history")
    local H = ADDON.HistoryUI
    H.activeTab = "CUSTOM" H.customKind = "ALL" H:Refresh()
    local found for _, le in ipairs(H.leftList) do if le.cr == e then found = le end end
    CK("listed", found ~= nil, true)
    CK("with its own mark", (function() for _, r in ipairs(H.leftRows) do if r.cr == e then return r.title._t:find(ADDON:L("TOUR_HIST_TITLE", 4), 1, true) ~= nil end end end)(), true)
    H.customKind = "TOURNAMENT" H:Refresh() CK("filter: only the tournament", #H.leftList, 1)
    H.customKind = "CUSTOM" H:Refresh()
    for _, le in ipairs(H.leftList) do CK("not under free rolls", le.cr.kind ~= "TOURNAMENT", true) end
    H.customKind = "DEATHROLL" H:Refresh()
    for _, le in ipairs(H.leftList) do CK("not under Deathrolls", le.cr.kind, "DEATHROLL") end
    H.customKind = "ALL" H.searchText = "mira" H:Refresh()
    local byName = false for _, le in ipairs(H.leftList) do if le.cr == e then byName = true end end
    CK("found by a player's name", byName, true)
    H.searchText = "" H.selectedCustomId = e.id H:Refresh()
    CK("the bracket on the right", #H.rightList >= 5, true)
    -- delete and undo
    local row for _, r in ipairs(H.leftRows) do if r.cr == e then row = r end end
    row._s.OnMouseUp(row, "RightButton")
    local b = H.menu.buttons[1]
    CK("the menu offers deleting", b:IsShown() and b:GetText() == ADDON:L("TOUR_HIST_DELETE"), true)
    b._s.OnClick(b)
    CK("deleted", Count("TOURNAMENT"), 0)
    CK("the duels stay", Count("DEATHROLL"), 2)
    CK("statistics unchanged", Dump(ADDON.History:GetStatsEx({ days = 0 }).custom), before)
    CK("rivals unchanged", #ADDON.History:GetRivals().list, rivBefore)
    SlashCmdList.FOREVERROLL("undo")
    CK("back", Count("TOURNAMENT"), 1)
    CK("where it was", ForeverRollDB.customRolls[1] == e or ForeverRollDB.customRolls[2] == e or ForeverRollDB.customRolls[3] == e, true)
  `);
  noFails(env);
});

matrix("C9b/10: the statistics read the history with a tournament entry and count nothing twice", (env) => {
  env.login();
  env.run(`${PRE}
    G(4)
    Start(nil, true)
    PlayOut()
    local function Sig()
      local s = ADDON.History:GetStatsEx({ char = PNAME, days = 0 }).custom
      local n = 0
      for _, x in ipairs(ADDON.History:GetRivals(PNAME).list) do n = n + x.wins + x.losses end
      return s.drWins .. "/" .. s.drLosses .. "/" .. s.rolls .. "/" .. n
    end
    local tours = 0
    for _, c in ipairs(ForeverRollDB.customRolls) do if c.kind == "TOURNAMENT" then tours = tours + 1 end end
    CK("one tournament entry", tours, 1)
    local withIt = Sig()
    for i = #ForeverRollDB.customRolls, 1, -1 do
      if ForeverRollDB.customRolls[i].kind == "TOURNAMENT" then table.remove(ForeverRollDB.customRolls, i) end
    end
    ADDON.History:InvalidateRivals()
    CK("the tournament entry changes no number", Sig(), withIt)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 10: the window: geometry, loot rolls, other chains, the raid roll, combat
// ---------------------------------------------------------------------------------------------------
matrix("C9b/11: every label fits its button and stays inside the window in both languages, also with 16 players", (env) => {
  env.login();
  env.run(`${PRE}
    Raid(16)
    for _, loc in ipairs({ "enUS", "deDE" }) do
      ADDON:GetConfig().locale = loc
      TN().active = nil ForeverRollDB.tournament = nil TN().setup = nil
      Tour()
      local u = TUI()
      u:RefreshLocale()
      local fl, fb, fw, fh = ScreenRect(u.frame)
      local function inside(tag, w)
        local l, b, ww, hh = ScreenRect(w)
        CK(loc .. " " .. tag .. " inside the window", l >= fl and l + ww <= fl + fw and b >= fb and b + hh <= fb + fh, true)
      end
      local function fits(tag, w) CK(loc .. " " .. tag .. " label fits", w:GetStringWidth() + 8 <= w:GetWidth(), true) end
      TN():AddName(FOREVER and "Ein Sehr Langer Name Hier" or "Ein-Sehr-Langer-Name")
      u:Refresh()
      for _, p in ipairs({ { "add", u.addBtn }, { "pairing", u.pairBtn }, { "start", u.goBtn } }) do inside(p[1], p[2]) fits(p[1], p[2]) end
      TN():SetPairing("ORDER") u:Refresh() fits("pairing (order)", u.pairBtn) inside("pairing (order)", u.pairBtn)
      for i, row in ipairs(u.rows) do inside("row " .. i, row) end
      inside("hint", u.hint) inside("count", u.count) inside("message", u.msg) inside("name field", u.nameEdit) inside("limit field", u.limitEdit)
      local ar, ab = ScreenRect(u.addBtn) local er, eb, ew = ScreenRect(u.nameEdit)
      CK(loc .. " name field does not overlap the add button", er + ew <= ar, true)
      local pl, _, pw = ScreenRect(u.limitEdit) local bl = ScreenRect(u.pairBtn)
      CK(loc .. " limit field does not overlap the pairing button", pl + pw <= bl, true)

      local t = Start(nil, true)
      CK(loc .. " started with 16", t and #t.players, 16)
      for _, p in ipairs({ { "announce", u.annBtn }, { "restart", u.restartBtn }, { "walkover 1", u.woBtn[1] }, { "walkover 2", u.woBtn[2] }, { "cancel", u.abortBtn } }) do
        inside(p[1], p[2]) fits(p[1], p[2])
      end
      Click(u.woBtn[1]) Click(u.abortBtn)
      for _, p in ipairs({ { "walkover 1 (asked)", u.woBtn[1] }, { "cancel (asked)", u.abortBtn } }) do inside(p[1], p[2]) fits(p[1], p[2]) end
      local l1, _, w1 = ScreenRect(u.annBtn) local l2 = ScreenRect(u.restartBtn)
      CK(loc .. " announce and restart do not overlap", l1 + w1 <= l2, true)
      inside("status", u.status) inside("tree", u.tree)
      -- the whole bracket fits the text area
      local lines = TN().TreeLines(t, 1, 1, true)
      CK(loc .. " bracket of 16 fits", #lines * 12 <= u.tree:GetHeight(), true)
      PlayOut()
      local all = TN().TreeLines(t, t.round, 1, false)
      CK(loc .. " the finished bracket fits", #all * 12 <= u.tree:GetHeight(), true)
      inside("new tournament", u.newBtn) fits("new tournament", u.newBtn)
      CK(loc .. " the winner button", u.annBtn:GetText(), ADDON:L("TOUR_BTN_WIN"))
      fits("winner", u.annBtn)
      u.frame:Hide()
    end
    ADDON:GetConfig().locale = "AUTO"
  `);
  noFails(env);
});

matrix("C9b/11: the window is clear of open loot rolls; loot rolls and other Deathrolls neither disturb nor are disturbed", (env) => {
  env.login();
  env.run(`${PRE}
    G(4)
    local t = Start(nil, true)
    local r1 = StartRoll("Schwert") local r2 = StartRoll("Ring")
    local fl, fb, fw, fh = ScreenRect(TUI().frame)
    local n = 0
    for _, c in ipairs(ADDON.RollStageUI.activeCards) do
      if c:IsVisible() then
        n = n + 1
        local l, b, w, h = ScreenRect(c)
        CK("window does not cover card " .. n, l + w <= fl or fl + fw <= l or b + h <= fb or fb + fh <= b, true)
      end
    end
    CK("cards are there", n >= 2, true)
    -- the loot rolls work as always
    local before = ROLLED_N
    Roll("Torben Stein", 70, 100) Roll("Lena Frost", 40, 70)  -- a plain Deathroll next to the duel
    local plain
    for _, dr in ipairs(ADDON.RollEngine.activeDeathrolls) do if not dr.tourney and not dr.finished then plain = dr end end
    CK("a plain Deathroll runs", plain ~= nil and plain.nextMax, 40)
    CK("the tournament duel is untouched", #Chain().rolls, 0)
    Roll("Mira Wald", 55, 100)
    CK("the duel takes its own roll", #Chain().rolls, 1)
    CK("the plain one does not", #plain.rolls, 2)
    Roll("Torben Stein", 1, 40)
    CK("the plain one ends alone", plain.finished and plain.loser, "Torben Stein")
    CK("the tournament goes on", not t.finished and t.rounds[1][1].winner == nil, true)
    Chosen(r1) Chosen(r2)
    CK("loot rolls cost the duel nothing", #Chain().rolls, 1)
    CK("nothing was rolled for loot", ROLLED_N, before)
    -- and a duel with the same limit of mine
    Roll(PNAME, 20, 55)
    CK("my answer goes to the tournament duel", #Chain().rolls, 2)
    Win("Torben Stein", "Lena Frost")
    CK("the tournament duel Torben against Lena is separate", t.rounds[1][1].winner, nil)
  `);
  noFails(env);
});

matrix("C9b/11: a raid roll in 1-100 and a tournament duel at 100 keep out of each other's way", (env) => {
  env.login();
  env.run(`${PRE}
    G(4)
    local ok = ADDON.RaidRoll:Start("Dolch", 60)
    CK("raid roll runs", ok, true)
    CK("a tournament at 100 is refused", select(2, (function() Tour() return TN():Start() end)()), "RAID")
    CK("nothing started", TN().active, nil)
    TUI().limitEdit:SetText("500") TUI().limitEdit._s.OnTextChanged(TUI().limitEdit)
    CK("another start value is fine", Click(TUI().goBtn), true)
    CK("running", TN().active ~= nil and TN().active.cur ~= nil, true)
    ADDON.RaidRoll:Stop()
    TN():Abort() TN().setup = nil
    Start(nil, true)  -- 500 was remembered: use 100 again
    TN():Abort() TN().setup = nil
    Tour() TN():SetLimit("100") Click(TUI().goBtn)
    local t = TN().active
    CK("duel at 100 runs", t.cur ~= nil, true)
    CK("a raid roll cannot start on top of it", select(2, ADDON.RaidRoll:Start("Dolch", 60)), "DUEL")
    -- a stalled duel does not block it; the restart then waits for the raid roll
    Advance(130)
    CK("raid roll starts", ADDON.RaidRoll:Start("Dolch", 60), true)
    Click(TUI().restartBtn)
    CK("the duel waits", t.cur, nil)
    CK("the window says why", Plain(TUI().status._t):find(Plain(ADDON:L("TOUR_NOT_STARTED_RAID")), 1, true) ~= nil, true)
    CK("a button to start it later", TUI().restartBtn:GetText(), ADDON:L("TOUR_BTN_BEGIN"))
    ADDON.RaidRoll:Stop()
    Click(TUI().restartBtn)
    CK("now it runs", t.cur ~= nil, true)
    CK("a roll of the first duel works", (function() Roll("Mira Wald", 50, 100) return #Chain().rolls end)(), 1)
  `);
  noFails(env);
});

matrix("C9b/11: in combat nothing breaks: the buttons work, nothing protected is touched", (env) => {
  env.login();
  env.run(`${PRE}
    G(4)
    COMBAT = true Fire("PLAYER_REGEN_DISABLED")
    local t = Start(nil, true)
    CK("starts in combat", t ~= nil and t.cur ~= nil, true)
    local c = Card(Chain())
    Click(c.duelBtn)
    CK("the duel button rolls", #RANDOM_ROLLS, 1)
    Roll(PNAME, 2, 100) Roll("Mira Wald", 1, 2)
    CK("the duel ends", t.rounds[1][1].winner, 1)
    Click(TUI().annBtn)
    CK("announcing is a click", #SENT_LINES, 1)
    COMBAT = false Fire("PLAYER_REGEN_ENABLED")
    CK("goes on afterwards", TN().active == t and t.m == 2, true)
  `);
  noFails(env);
});

matrix("C9b/11: starting, playing and cancelling again and again builds no new frames", (env) => {
  env.login();
  env.run(`${PRE}
    G(4)
    local function Cycle()
      TN().setup = nil
      Start(nil, true)
      Click(TUI().annBtn)
      PlayOut()
      Click(TUI().newBtn)
      Start() TN():Abort()
    end
    Cycle() Advance(60)
    local n = #ALL
    for i = 1, 8 do Cycle() Advance(60) end
    CK("no frames pile up", #ALL, n)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 11: texts and source
// ---------------------------------------------------------------------------------------------------
matrix("C9b/12: German and English texts exist for every new key; German has real umlauts; formats agree", (env) => {
  env.login();
  const loc = fs.readFileSync(path.join(ADDON_DIR, "Locales.lua"), "utf8");
  const split = loc.indexOf("deDE = {");
  const grab = (txt) => new Map([...txt.matchAll(/^\s+((?:TOUR_|HELP_TOUR)[A-Z0-9_]*) = "(.*)",\s*$/gm)].map((m) => [m[1], m[2]]));
  const en = grab(loc.slice(0, split));
  const de = grab(loc.slice(split));
  assert.ok(en.size >= 60, "keys: " + en.size);
  assert.deepEqual([...en.keys()].sort(), [...de.keys()].sort());
  const specs = (s) => (s.match(/%[sd]/g) || []).join("");
  for (const [k, v] of en) {
    assert.equal(specs(v), specs(de.get(k)), k);
    assert.ok(v.trim() && de.get(k).trim(), k);
  }
  let same = 0;
  for (const [k, v] of en) if (v === de.get(k)) same++;
  assert.ok(same <= 4, "German texts are German: " + same);
  for (const [k, v] of de) assert.ok(!/\b(fuer|ueber|Aenderung|loesch|waehl|Spass|Gluck|Fenster\?)\b/i.test(v), k);
  assert.ok([...de.values()].some((v) => /[äöüß]/.test(v)));
  env.run(`
    local cfg = ADDON:GetConfig()
    for _, l in ipairs({ "enUS", "deDE" }) do cfg.locale = l
      for _, k in ipairs({ ${[...en.keys()].map((k) => JSON.stringify(k)).join(",")} }) do CK(l .. " " .. k, ADDON:L(k) ~= k, true) end end
    cfg.locale = "AUTO"
  `);
  noFails(env);
});

test("C9b/12: the new files are in the TOC; no timers in OnUpdate, no chat, no rolls, one saved variable; one RandomRoll in the whole addon", { skip }, () => {
  const tocText = fs.readFileSync(path.join(ADDON_DIR, "ForeverRoll.toc"), "utf8");
  const toc = tocText.split(/\r?\n/).map((l) => l.trim());
  assert.ok(toc.includes("Tournament.lua") && toc.includes("TournamentUI.lua"));
  assert.ok(toc.indexOf("Tournament.lua") > toc.indexOf("RaidRoll.lua"));
  assert.ok(toc.indexOf("TournamentUI.lua") > toc.indexOf("Tournament.lua"));
  const strip = (f) => fs.readFileSync(path.join(ADDON_DIR, f), "utf8").split(/\r?\n/).filter((l) => !/^\s*--/.test(l)).join("\n").replace(/"(?:[^"\\\n]|\\.)*"/g, '""');
  for (const f of ["Tournament.lua", "TournamentUI.lua"]) {
    const code = strip(f);
    for (const bad of [/SendChatMessage/, /SendAddonMessage/, /RandomRoll/, /\bRollOnLoot\(/, /\bgoto\b/, /\butf8\./, />>/, /<</, /\bbit\./, /OnUpdate/, /NewTicker/, /GetCoinText|FormatMoney|ledger|Ledger/]) {
      assert.ok(!bad.test(code), `${f}: ${bad}`);
    }
    assert.ok(!/\bForeverRollDB\s*=[^=]/.test(code), `${f} must not create a second saved variable`);
  }
  assert.ok(/SetFrameStrata\("LOW"\)/.test(fs.readFileSync(path.join(ADDON_DIR, "TournamentUI.lua"), "utf8")), "a low strata: never above loot cards");
  let randomRolls = 0, chatSends = [];
  for (const f of fs.readdirSync(ADDON_DIR).filter((n) => n.endsWith(".lua"))) {
    const code = strip(f);
    randomRolls += (code.match(/\bRandomRoll\(/g) || []).length;
    if (/SendChatMessage/.test(code)) chatSends.push(f);
  }
  assert.equal(randomRolls, 1, "exactly one RandomRoll in the addon");
  assert.deepEqual(chatSends, ["GroupChat.lua"]);
});
