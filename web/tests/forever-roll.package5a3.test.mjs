// ForeverRoll package 5a, part 3: C18 the personal drop table (/fr drops).
// Everything runs through the real flow: entering an instance, boss kills, roll lines, loot lines, the window, its buttons and rows.
import assert from "node:assert/strict";
import { matrix, withEnv } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

const PRE = `
  function Plain(t) return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  function Go(name, id) INST = { true, "party", name, id } Fire("PLAYER_ENTERING_WORLD") end
  function Out() INST = { false, "none", "World", 0 } Fire("PLAYER_ENTERING_WORLD") end
  function Kill(boss) Fire("ENCOUNTER_END", 1, boss, 1, 5, 1) end
  function Won(r, who)
    if who == PNAME then Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_YOU_WON, LOOTHISTORY_ID, ItemLink(r)))
    else Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, who, ItemLink(r))) end
  end
  -- a decided roll: the players roll, one of them wins
  function Drop(name, id, who, o)
    o = o or {}
    local r = StartRoll(name, { id = id, q = o.q })
    for i, p in ipairs(o.rollers or {}) do
      Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 50 + i, ItemLink(r), p))
    end
    Won(r, who or "Mira Wald")
    return r
  end
  function Loot(who, id, name, color, count)
    local link = Link(id, name, color or "ff0070dd")
    if count then
      if who == PNAME then Fire("CHAT_MSG_LOOT", Fmt(LOOT_ITEM_SELF_MULTIPLE, link, count)) else Fire("CHAT_MSG_LOOT", Fmt(LOOT_ITEM_MULTIPLE, who, link, count)) end
    elseif who == PNAME then Fire("CHAT_MSG_LOOT", Fmt(LOOT_ITEM_SELF, link))
    else Fire("CHAT_MSG_LOOT", Fmt(LOOT_ITEM, who, link)) end
  end
  -- a new run of the same place: the old one is long over
  function NewRun(name, id) Out() Advance(3 * 3600) Go(name, id) end
  function Slash(m) SlashCmdList.FOREVERROLL(m) end
  function Shown(pool) local o = {} for _, r in ipairs(pool) do if r:IsShown() then o[#o + 1] = r end end table.sort(o, function(a, b) return (a.index or 0) < (b.index or 0) end) return o end
  -- what the right list shows, one string per row
  function Right()
    local o = {}
    for _, r in ipairs(Shown(ADDON.HistoryUI.rightRows)) do o[#o + 1] = Plain(r.title._t) .. ((r.meta._t or "") ~= "" and (" | " .. Plain(r.meta._t)) or "") end
    return o
  end
  function Left()
    local o = {}
    for _, r in ipairs(Shown(ADDON.HistoryUI.leftRows)) do o[#o + 1] = Plain(r.title._t) .. " | " .. Plain(r.sub._t) end
    return o
  end
  function Has(list, text) for _, l in ipairs(list) do if l:find(text, 1, true) then return true end end return false end
  function Line(list, text) for _, l in ipairs(list) do if l:find(text, 1, true) == 1 then return l end end return nil end
  function L(k, ...) return ADDON:L(k, ...) end
  function Seen(a, b) return L("DROPS_ITEM_LINE", a, b) end
  function Tab() local H = ADDON.HistoryUI H.activeTab = "DROPS" H.searchText = "" H.qualityFilter = -1 H.frame:Show() H:Refresh() end
  function Search(t) local H = ADDON.HistoryUI H.searchBox:SetText(t) H.searchBox._s.OnTextChanged(H.searchBox) Advance(0.3) end
  function PickChar(label)
    local H = ADDON.HistoryUI
    H.typeBtn._s.OnClick(H.typeBtn)
    for _, b in ipairs(ADDON.ChoiceMenu.frame.buttons) do
      if b:IsShown() and b.item and b.item.label == label then b._s.OnClick(b) return true end
    end
    return false
  end
  function Entries(id) local n = 0 for _, run in ipairs(ForeverRollDB.runs) do for _, it in ipairs(run.items) do if it.itemID == id then n = n + 1 end end end return n end
`;

// ---------------------------------------------------------------------------------------------------
// 1: the view, the tab, the command, the example of the report
// ---------------------------------------------------------------------------------------------------
matrix("C18/1: 12 runs of one instance: 'N runs' on the left, boss and item with 'seen N, you M' on the right; /fr drops opens it", (env) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    for i = 1, 12 do
      if i == 1 then Go("Todesminen", 36) else NewRun("Todesminen", 36) end
      Kill("Edwin van Cleef")
      if i == 3 or i == 8 then Drop("Grausamer Widerhaken", 5001, "Mira Wald") else Drop("Anderer Stab", 5100, "Mira Wald") end
    end
    CK("12 runs saved", #ForeverRollDB.runs, 12)
    local H = ADDON.HistoryUI
    CK("closed window: nothing built", ADDON.Drops.builds, 0)
    Slash("drops")
    CK("the window shows the drop tab", H.frame:IsShown() and H.activeTab == "DROPS", true)
    CK("tab is highlighted", H.tabDrops.active, true)
    local left = Left()
    CK("one instance", #left, 1)
    CK("name and 12 runs", left[1]:find("Todesminen | " .. L("DROPS_RUNS_N", 12), 1, true) ~= nil, true)
    local right = Right()
    CK("boss header with its drops", right[1], "Edwin van Cleef  (" .. L("DROPS_BOSS_COUNT", 12) .. ")")
    CK("the common item first: 10 seen, never won", right[2], "Anderer Stab | " .. Seen(10, 0))
    CK("the example: seen twice, you 0", right[3], "Grausamer Widerhaken | " .. Seen(2, 0))
    CK("three rows", #right, 3)
    H.tabStats._s.OnClick(H.tabStats) H.tabDrops._s.OnClick(H.tabDrops)
    CK("back on the drop tab", Right()[3], "Grausamer Widerhaken | " .. Seen(2, 0))
    Slash("help")
    CK("help names the command", table.concat(PRINTS, "\\n"):find(L("HELP_DROPS"), 1, true) ~= nil, true)
    H.activeTab = "STATS" Slash("drops")
    CK("the command also switches from another tab", H.activeTab, "DROPS")
    Slash("drops")
    CK("and never closes the window", H.frame:IsShown(), true)
    CK("a single run reads '1 run'", (function() NewRun("Burg Schattenfang", 33) Drop("X", 6001, "Mira Wald") H:Refresh() return Has(Left(), L("DROPS_RUNS_1", 1)) end)(), true)
  `);
  noFails(env);
});

matrix("C18/1: six tabs fit their text, do not overlap and leave the undo button its room", (env) => {
  env.login();
  env.run(`${PRE}
    local H = ADDON.HistoryUI H:Toggle()
    local list = { H.tabRuns, H.tabCustom, H.tabStats, H.tabDebts, H.tabWish, H.tabDrops }
    local prevEnd = 0
    for _, t in ipairs(list) do
      local _, _, _, x = t:GetPoint()
      CK("fits: " .. Plain(t:GetText()), t:GetStringWidth() + 8 <= t:GetWidth(), true)
      CK("no overlap: " .. Plain(t:GetText()), x >= prevEnd, true)
      prevEnd = x + t:GetWidth()
    end
    local _, _, _, ux = H.undoBtn:GetPoint()
    CK("undo right of the tabs", ux >= prevEnd, true)
    CK("undo inside the window", ux + H.undoBtn:GetWidth() <= 684, true)
    CK("undo text fits (6 px per letter)", #L("HIST_UNDO") * 6 <= H.undoBtn:GetWidth(), true)
    H.activeTab = "DROPS" H:Refresh()
    CK("the character button shows its label", H.typeBtn._t, L("HIST_ALL_CHARS"))
    CK("the character button fits", H.typeBtn:GetStringWidth() + 8 <= H.typeBtn:GetWidth(), true)
    H.activeTab = "RUNS" H:Refresh()
    CK("the type button is as wide as before", H.typeBtn:GetWidth(), 125)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 2: an own observation, nothing that sounds like a drop rate
// ---------------------------------------------------------------------------------------------------
matrix("C18/2: the view says it is an own observation of the saved runs; no percentage, no rate wording", (env, { locale }) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    local H = ADDON.HistoryUI
    Slash("drops")
    CK("empty: the note is there", H.dropsNote:IsShown(), true)
    CK("empty: says so", H.emptyText._t, L("DROPS_EMPTY"))
    Go("Todesminen", 36) Kill("Edwin van Cleef")
    Drop("Widerhaken", 5001, "Mira Wald", { rollers = { "Mira Wald", "Torben Stein" } })
    Loot("Mira Wald", 5002, "Truhenstück")
    Out() Drop("Weltding", 5003, PNAME)
    H:Refresh()
    local texts = { H.dropsNote._t, Plain(H.tabDrops._t), L("HELP_DROPS"), L("DROPS_EMPTY"), L("DROPS_NOTE") }
    for _, key in ipairs({ "DROPS_RUNS_1", "DROPS_RUNS_N", "DROPS_ITEM_LINE", "DROPS_BOSS_COUNT", "DROPS_BOSS_NONE", "DROPS_DIRECT", "DROPS_UNKNOWN_PLACE" }) do texts[#texts + 1] = L(key) end
    for _, l in ipairs(Left()) do texts[#texts + 1] = l end
    for _, l in ipairs(Right()) do texts[#texts + 1] = l end
    CK("something was rendered", #texts > 14, true)
    local bad = {}
    for _, t in ipairs(texts) do
      local low = t:lower():gsub("%%d", "")
      for _, w in ipairs({ "%%", "rate", "chance", "quote", "quota", "wahrscheinlich", "prozent", "percent" }) do
        if low:find(w, 1, true) then bad[#bad + 1] = t end
      end
    end
    CK("no percent or rate wording: " .. table.concat(bad, " / "), #bad, 0)
    CK("the note is on the drop tab", H.dropsNote:IsShown(), true)
    for _, tab in ipairs({ H.tabRuns, H.tabCustom, H.tabStats, H.tabDebts, H.tabWish }) do
      tab._s.OnClick(tab)
      CK("no note on " .. Plain(tab._t), H.dropsNote:IsShown(), false)
    end
    H.tabDrops._s.OnClick(H.tabDrops)
    CK("and back", H.dropsNote:IsShown(), true)
  `);
  const note = env.eval("ADDON.HistoryUI.dropsNote._t");
  if (locale === "deDE") {
    assert.ok(note.includes("Eigene Beobachtung"), note);
    assert.ok(note.includes("Gekürzte oder gelöschte Runs fehlen"), note);
  } else {
    assert.ok(note.includes("Your own observation"), note);
    assert.ok(note.includes("Trimmed or deleted runs are missing"), note);
  }
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 3: grouping by instanceID, difficulty, open world, old runs
// ---------------------------------------------------------------------------------------------------
matrix("C18/3: one instance ID is one group whatever the name says; the latest saved name is shown; another ID is another row", (env) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    Go("Todesminen", 36) Drop("A", 7001, "Mira Wald")
    NewRun("Deadmines", 36) Drop("A", 7001, PNAME)
    local H = ADDON.HistoryUI
    Slash("drops")
    local left = Left()
    CK("one row for both names", #left, 1)
    CK("the latest name", left[1]:find("Deadmines | ", 1, true), 1)
    CK("two runs", Has(left, L("DROPS_RUNS_N", 2)), true)
    CK("counted together", Right()[2], "A | " .. Seen(2, 1))
    NewRun("Burg Schattenfang", 33) Drop("B", 7002, "Mira Wald")
    CK("two rows now", #Left(), 2)
    CK("the latest visit first", Left()[1]:find("Burg Schattenfang", 1, true), 1)
    NewRun("Todesminen", 36) Drop("C", 7003, "Mira Wald")
    left = Left()
    CK("the visited instance moves up and takes the name of its last run", left[1]:find("Todesminen | " .. L("DROPS_RUNS_N", 3), 1, true), 1)
    CK("the name list has no duplicate", #left, 2)
    -- clicking the second row selects it and shows its items
    local row = Shown(H.leftRows)[2]
    row._s.OnClick(row)
    CK("the click selects the visible row", Right()[2], "B | " .. Seen(1, 0))
  `);
  noFails(env);
});

matrix("C18/3: difficulties of one instance are not mixed; a single difficulty carries no suffix", (env) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    local DIFF = "Normal"
    GetInstanceInfo = function() return INST[3], INST[2], 1, DIFF, 5, 0, false, INST[4] end
    Go("Todesminen", 36) Drop("A", 7001, "Mira Wald")
    local H = ADDON.HistoryUI
    Slash("drops")
    CK("alone: no suffix", Left()[1]:find("Todesminen | ", 1, true), 1)
    DIFF = "Heroisch"
    NewRun("Todesminen", 36) Drop("A", 7001, "Mira Wald") Drop("H", 7004, PNAME)
    local left = Left()
    CK("two rows", #left, 2)
    CK("heroic first, with its suffix", left[1]:find("Todesminen (Heroisch) | " .. L("DROPS_RUNS_1", 1), 1, true), 1)
    CK("normal with its suffix", left[2]:find("Todesminen (Normal) | " .. L("DROPS_RUNS_1", 1), 1, true), 1)
    local first = Shown(H.leftRows)[1] first._s.OnClick(first)
    CK("heroic items", table.concat(Right(), "#"):find("H | " .. Seen(1, 1), 1, true) ~= nil, true)
    local row = Shown(H.leftRows)[2] row._s.OnClick(row)
    CK("normal shows only its own item", #Right(), 2)
    CK("not the heroic one", Has(Right(), "H |"), false)
    -- a run without a difficulty name is a group of its own, not glued to a named one
    DIFF = ""
    NewRun("Todesminen", 36) Drop("A", 7001, "Mira Wald")
    CK("three groups", #Left(), 3)
  `);
  noFails(env);
});

matrix("C18/3: the open world is one group with a localized name; runs without an instanceID are grouped by the name they carry", (env, { locale }) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    Out() Drop("Weltding", 7010, PNAME)
    Advance(3 * 3600) Drop("Wasser", 7011, "Mira Wald")
    CK("two world runs", #ForeverRollDB.runs, 2)
    Slash("drops")
    local left = Left()
    CK("one world group", #left, 1)
    CK("localized name", left[1]:find(L("HIST_OPEN_WORLD") .. " | " .. L("DROPS_RUNS_N", 2), 1, true), 1)
    CK("no boss: the group of unknown bosses", Right()[1]:find(L("DROPS_BOSS_NONE"), 1, true), 1)
    -- old runs: no instanceID at all
    local items = function(id) return { { id = "o" .. id, itemID = id, itemName = "Alt" .. id, itemLink = Link(id, "Alt" .. id), quality = 3, outcome = "WON", winner = "Mira Wald", timestamp = time() - 100, participants = {} } } end
    table.insert(ForeverRollDB.runs, { id = "old1", instanceName = "Alte Instanz", startedAt = time() - 500, updatedAt = time() - 400, items = items(7020) })
    table.insert(ForeverRollDB.runs, { id = "old2", startedAt = time() - 900, updatedAt = time() - 800, items = items(7021) })
    table.insert(ForeverRollDB.runs, { id = "old3", instanceID = 0, instanceName = "Offene Welt", startedAt = time() - 900, updatedAt = time() - 800, items = items(7022) })
    ADDON.History:InvalidateRivals()
    ADDON.HistoryUI:Refresh()
    left = Left()
    CK("world + named old + unknown", #left, 3)
    CK("the old run keeps its name", Has(left, "Alte Instanz | "), true)
    CK("the nameless one says so", Has(left, L("DROPS_UNKNOWN_PLACE") .. " | "), true)
    CK("the old world run joined the world group", Has(left, L("HIST_OPEN_WORLD") .. " | " .. L("DROPS_RUNS_N", 3)), true)
  `);
  // the name follows the language of the client, the stored instance name does not
  env.run(`LOCALE = "${locale === "deDE" ? "enUS" : "deDE"}" ADDON.HistoryUI:RefreshLocale()`);
  assert.equal(env.eval(`Has(Left(), ADDON:L("HIST_OPEN_WORLD") .. " | ")`), true);
  assert.equal(env.eval(`Has(Left(), "Alte Instanz | ")`), true);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 4: bosses
// ---------------------------------------------------------------------------------------------------
matrix("C18/4: unnamed boss, trash and direct loot never become boss loot; both languages of a boss stay apart", (env) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    Go("Todesminen", 36)
    Drop("Trash1", 8001, "Mira Wald")
    CK("no boss on trash", ForeverRollDB.runs[1].items[1].boss, nil)
    Fire("ENCOUNTER_END", 1, "Mr. Smite", 1, 5, 0) -- wipe
    Drop("Trash2", 8002, "Mira Wald")
    CK("a wipe names nothing", ForeverRollDB.runs[1].items[1].boss, nil)
    Kill("Edwin van Cleef")
    Drop("BossItem", 8003, PNAME)
    Loot("Mira Wald", 8004, "Truhenstück")
    Advance(200)
    Drop("Late", 8005, "Mira Wald")
    Kill("Edwin VanCleef") -- the same boss, another spelling: not guessed
    Drop("BossItem2", 8006, "Mira Wald")
    Slash("drops")
    local right = Right()
    CK("boss, other spelling, unknown, direct: four headers", (function() local n = 0 for _, l in ipairs(right) do if l:find("%(", 1) and not l:find("|", 1, true) then n = n + 1 end end return n end)(), 4)
    CK("order: the latest boss first", right[1]:find("Edwin VanCleef", 1, true), 1)
    CK("its item", right[2], "BossItem2 | " .. Seen(1, 0))
    CK("the older spelling is a group of its own", right[3]:find("Edwin van Cleef", 1, true), 1)
    CK("its item, won by me", right[4], "BossItem | " .. Seen(1, 1))
    CK("then the unknown bosses", right[5]:find(L("DROPS_BOSS_NONE"), 1, true), 1)
    CK("with the trash and the late drop", Has(right, "Trash1 |") and Has(right, "Trash2 |") and Has(right, "Late |"), true)
    CK("the unknown group counts 3", right[5]:find(L("DROPS_BOSS_COUNT", 3), 1, true) ~= nil, true)
    CK("direct loot last, under its own header", Has(right, L("DROPS_DIRECT")), true)
    CK("the chest piece is there", right[#right]:find("Truhenstück | " .. Seen(1, 0), 1, true), 1)
    CK("direct loot right after a kill is not under the boss", Has({ right[2], right[4] }, "Truhenstück"), false)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 5: counting
// ---------------------------------------------------------------------------------------------------
matrix("C18/5: a drop counts once however many rolled; passes count as seen; two equal drops count twice", (env) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    Go("Todesminen", 36) Kill("Edwin van Cleef")
    Drop("Widerhaken", 5001, "Mira Wald", { rollers = { "Mira Wald", "Torben Stein", "Lena Frost", PNAME } })
    local r = StartRoll("Alle passen", { id = 5002 })
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ALL_PASSED, LOOTHISTORY_ID, ItemLink(r)))
    CK("the pass is recorded", ForeverRollDB.runs[1].items[1].outcome, "ALL_PASSED")
    Drop("Zwilling", 5003, "Mira Wald")
    Drop("Zwilling", 5003, PNAME)
    Slash("drops")
    local right = Right()
    CK("four rolled for one: seen once", Line(right, "Widerhaken"), "Widerhaken | " .. Seen(1, 0))
    CK("all passed is seen, not won", Line(right, "Alle passen"), "Alle passen | " .. Seen(1, 0))
    CK("two equal items from one boss: two drops, one of them mine", Line(right, "Zwilling"), "Zwilling | " .. Seen(2, 1))
    CK("header counts four drops", right[1]:find(L("DROPS_BOSS_COUNT", 4), 1, true) ~= nil, true)
    -- the same item at the same time (two open rolls): whatever the history keeps, the table follows it
    local a = StartRoll("Doppelt", { id = 5004 }) local b = StartRoll("Doppelt", { id = 5004 })
    Won(a, "Mira Wald") Won(b, PNAME)
    ADDON.HistoryUI:Refresh()
    CK("concurrent equal rolls: as many drops as entries", Line(Right(), "Doppelt"), "Doppelt | " .. Seen(Entries(5004), (function() local n = 0 for _, it in ipairs(ForeverRollDB.runs[1].items) do if it.itemID == 5004 and it.winner == PNAME then n = n + 1 end end return n end)()))
  `);
  noFails(env);
});

matrix("C18/5: a roll and the direct loot line of the same item are one drop (also after a /reload); stacks count their pieces", (env, ctx) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    Go("Todesminen", 36) Kill("Edwin van Cleef")
    Drop("Widerhaken", 5001, PNAME)
    Advance(30) -- past the 15 seconds in which the loot line is recognised as the result of the roll
    Loot(PNAME, 5001, "Widerhaken")
    CK("history holds roll and direct line", Entries(5001), 2)
    Drop("Klinge", 5005, "Mira Wald")
    Advance(30)
    Loot("Mira Wald", 5005, "Klinge")
    CK("the other player's line too", Entries(5005), 2)
    Loot(PNAME, 5006, "Flasche", "ff1eff00", 3)
    Slash("drops")
    local right = Right()
    CK("won roll + own loot line: one drop, mine", Line(right, "Widerhaken"), "Widerhaken | " .. Seen(1, 1))
    CK("lost roll + the winner's loot line: one drop, not mine", Line(right, "Klinge"), "Klinge | " .. Seen(1, 0))
    CK("a stack of three: three pieces seen, all mine", Line(right, "Flasche"), "Flasche | " .. Seen(3, 3))
    CK("the stack is not boss loot", right[#right - 1]:find(L("DROPS_DIRECT"), 1, true), 1)
  `);
  const sv = env.dumpSavedVariables();
  withEnv({ client: ctx.client, locale: ctx.locale, savedVariables: sv }, (e) => {
    e.login();
    e.run(`${PRE}
      Party(4) Fire('GROUP_ROSTER_UPDATE')
      Go("Todesminen", 36) Kill("Edwin van Cleef")
      CK("one run continues", #ForeverRollDB.runs, 1)
      Drop("Neu", 5010, "Mira Wald")
      Advance(30) Loot("Mira Wald", 5010, "Neu")
      Advance(5) Loot("Mira Wald", 5010, "Neu")
      Slash("drops")
      CK("after /reload: roll + its loot line are one drop", Line(Right(), "Neu"), "Neu | " .. Seen(1, 0))
      CK("a second loot line of the item has no roll: it is its own direct drop", Has(Right(), L("DROPS_DIRECT")), true)
      CK("of one piece", Right()[#Right()], "Neu | " .. Seen(1, 0))
      CK("earlier data survived", Line(Right(), "Widerhaken"), "Widerhaken | " .. Seen(1, 1))
    `);
    noFails(e);
  });
});

matrix("C18/5: a late result changes the entry, not the count; the boss stays the one of the roll start; a deleted entry stays deleted", (env) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    Go("Todesminen", 36) Kill("Edwin van Cleef")
    local r = StartRoll("Spaet", { id = 5020 })
    Advance(400) -- the boss is long forgotten when the result comes
    Won(r, "Mira Wald")
    Slash("drops")
    local right = Right()
    CK("under the boss of the roll start", right[1]:find("Edwin van Cleef", 1, true), 1)
    CK("seen once", Line(right, "Spaet"), "Spaet | " .. Seen(1, 0))
    -- late lines of the roll: the entry is changed in place
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 77, ItemLink(r), "Torben Stein"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 12, ItemLink(r), PNAME))
    CK("still one entry", Entries(5020), 1)
    CK("still one drop", Line(Right(), "Spaet"), "Spaet | " .. Seen(1, 0))
    CK("no unknown-boss group appeared", Has(Right(), L("DROPS_BOSS_NONE")), false)
    -- delete it, then a late line arrives again: it stays deleted
    local run = ForeverRollDB.runs[1]
    ADDON.History:DeleteEntry(run, run.items[1])
    CK("deleted: table empty", ADDON.HistoryUI.emptyText._t, L("DROPS_EMPTY"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 33, ItemLink(r), "Lena Frost"))
    CK("a late line does not bring it back", #Right(), 0)
    ADDON.History:Undo()
    CK("undo does", Line(Right(), "Spaet"), "Spaet | " .. Seen(1, 0))
  `);
  noFails(env);
});

matrix("C18/5: deleted, cancelled and simulated entries do not count; delete and undo update the open window", (env) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    Go("Todesminen", 36) Kill("Edwin van Cleef")
    Drop("Eins", 5031, PNAME) Drop("Zwei", 5032, "Mira Wald")
    local run = ForeverRollDB.runs[1]
    local function inject(e) table.insert(run.items, 1, e) ADDON.History:InvalidateRivals() end
    inject({ id = "c1", itemID = 5033, itemName = "Abgebrochen", itemLink = Link(5033, "Abgebrochen"), quality = 3, outcome = "CANCELLED", boss = "Edwin van Cleef", timestamp = time(), participants = {} })
    inject({ id = "sim_1", itemID = 5034, itemName = "Simuliert", itemLink = Link(5034, "Simuliert"), quality = 3, outcome = "WON", winner = PNAME, boss = "Edwin van Cleef", timestamp = time(), participants = {} })
    inject({ id = "d1", itemID = 5035, itemName = "Geloescht", itemLink = Link(5035, "Geloescht"), quality = 3, outcome = "WON", winner = PNAME, deleted = true, boss = "Edwin van Cleef", timestamp = time(), participants = {} })
    Slash("drops")
    local right = Right()
    CK("only the two real ones", #right, 3)
    CK("no cancelled", Has(right, "Abgebrochen"), false)
    CK("no simulated", Has(right, "Simuliert"), false)
    CK("no deleted", Has(right, "Geloescht"), false)
    local H = ADDON.HistoryUI
    local builds = ADDON.Drops.builds
    -- delete one entry of the history while the drop table is open
    local victim for _, it in ipairs(run.items) do if it.itemID == 5031 then victim = it end end
    ADDON.History:DeleteEntry(run, victim)
    CK("rebuilt after the deletion", ADDON.Drops.builds, builds + 1)
    CK("gone from the open window", Has(Right(), "Eins"), false)
    ADDON.History:Undo()
    CK("undo brings it back at once", Line(Right(), "Eins"), "Eins | " .. Seen(1, 1))
    -- delete the whole run through the window's menu, then undo
    ADDON.History:DeleteRun(run)
    CK("run gone: empty table", H.emptyText._t, L("DROPS_EMPTY"))
    CK("and no rows", #Shown(H.leftRows) + #Shown(H.rightRows), 0)
    ADDON.History:Undo()
    CK("run back", Line(Right(), "Zwei"), "Zwei | " .. Seen(1, 0))
    -- clear everything, bring it back
    ADDON.History:ClearHistory()
    CK("cleared", H.emptyText._t, L("DROPS_EMPTY"))
    ADDON.History:Undo()
    CK("restored", Line(Right(), "Eins"), "Eins | " .. Seen(1, 1))
    -- a new roll while the table is open shows up without reopening
    Drop("Drei", 5036, "Mira Wald")
    CK("the running run counts and the table follows", Line(Right(), "Drei"), "Drei | " .. Seen(1, 0))
  `);
  noFails(env);
});

matrix("C18/5: trimming the history (maxRuns) removes the trimmed runs from the table; undo returns them", (env) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    ADDON:GetConfig().maxRuns = 2
    Go("Todesminen", 36) Drop("Alt", 5041, "Mira Wald")
    NewRun("Todesminen", 36) Drop("Mittel", 5042, "Mira Wald")
    Slash("drops")
    CK("two runs", Has(Left(), L("DROPS_RUNS_N", 2)), true)
    NewRun("Todesminen", 36) Drop("Neu", 5043, "Mira Wald")
    CK("two runs saved", #ForeverRollDB.runs, 2)
    local right = Right()
    CK("the oldest run is missing from the table", Has(right, "Alt |"), false)
    CK("the others are there", Has(right, "Mittel |") and Has(right, "Neu |"), true)
    CK("the count of runs follows", Has(Left(), L("DROPS_RUNS_N", 2)), true)
    ADDON.History:Undo()
    CK("undo of the trimming brings it back", Has(Right(), "Alt |"), true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 6: characters
// ---------------------------------------------------------------------------------------------------
matrix("C18/6: 'you' is the character that played the run; the filter picks all or one; old runs count for 'all' only", (env, ctx) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    Go("Todesminen", 36) Kill("Edwin van Cleef")
    Drop("Beide", 5051, PNAME) Drop("Nur Koala", 5052, PNAME)
  `);
  const sv = env.dumpSavedVariables();
  withEnv({ client: ctx.client, locale: ctx.locale, savedVariables: sv }, (e) => {
    e.run(`PNAME = "Fenja Moor"`);
    e.login();
    e.run(`${PRE}
      Party(4) Fire('GROUP_ROSTER_UPDATE')
      NewRun("Todesminen", 36) Kill("Edwin van Cleef")
      Drop("Beide", 5051, "Fenja Moor") Drop("Nur Fenja", 5053, "Fenja Moor") Drop("Fremd", 5054, "Mira Wald")
      -- an old run without a recording character
      table.insert(ForeverRollDB.runs, { id = "old", instanceID = 36, instanceName = "Todesminen", difficultyName = "Normal", startedAt = time() - 99999, updatedAt = time() - 99990,
        items = { { id = "o1", itemID = 5051, itemName = "Beide", itemLink = Link(5051, "Beide"), quality = 3, outcome = "WON", winner = "Koala Bär", boss = "Edwin van Cleef", timestamp = time() - 99990, participants = {} } } })
      ADDON.History:InvalidateRivals()
      Slash("drops")
      local H = ADDON.HistoryUI
      CK("all: three runs in the group", Has(Left(), "Todesminen | " .. L("DROPS_RUNS_N", 3)), true)
      CK("all: Beide seen 3, you 2 (the old run's winner is not the character playing now: not assigned)", Line(Right(), "Beide"), "Beide | " .. Seen(3, 2))
    `);
    e.run(`
      CK("menu offers the characters", PickChar("Fenja Moor"), true)
      CK("button names her", ADDON.HistoryUI.typeBtn._t, "Fenja Moor")
      CK("her runs: one", Has(Left(), "Todesminen | " .. L("DROPS_RUNS_1", 1)), true)
      CK("Beide: hers only", Line(Right(), "Beide"), "Beide | " .. Seen(1, 1))
      CK("her own item", Line(Right(), "Nur Fenja"), "Nur Fenja | " .. Seen(1, 1))
      CK("someone else's win is seen, not hers", Line(Right(), "Fremd"), "Fremd | " .. Seen(1, 0))
      CK("not the other character's item", Has(Right(), "Nur Koala"), false)
      CK("old run not assigned to her", Has(Right(), "Beide | " .. Seen(2, 1)), false)
      CK("the other character", PickChar("Koala Bär"), true)
      CK("Koala: one run", Has(Left(), "Todesminen | " .. L("DROPS_RUNS_1", 1)), true)
      CK("Koala Beide", Line(Right(), "Beide"), "Beide | " .. Seen(1, 1))
      CK("Koala item", Line(Right(), "Nur Koala"), "Nur Koala | " .. Seen(1, 1))
      CK("not Fenja's", Has(Right(), "Nur Fenja"), false)
      CK("back to all", PickChar(L("HIST_ALL_CHARS")), true)
      CK("all again", Has(Left(), "Todesminen | " .. L("DROPS_RUNS_N", 3)), true)
      CK("the filter label is back", ADDON.HistoryUI.typeBtn._t, L("HIST_ALL_CHARS"))
    `);
    noFails(e);
  });
});

matrix("C18/6: names that share a first name are different characters (full names decide)", (env, ctx) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    Go("Todesminen", 36)
    Drop("Ding", 5061, PNAME)
    local run = ForeverRollDB.runs[1]
    -- a second character of the same first name played another run
    table.insert(ForeverRollDB.runs, { id = "r2", instanceID = 36, instanceName = "Todesminen", difficultyName = "Normal", char = "Koala Fremd", startedAt = time() - 5, updatedAt = time() - 4,
      items = { { id = "x", itemID = 5061, itemName = "Ding", itemLink = Link(5061, "Ding"), quality = 3, outcome = "WON", winner = "Koala Fremd", timestamp = time() - 4, participants = {} } } })
    ADDON.History:InvalidateRivals()
    Slash("drops")
    CK("both characters are listed", (function() local n = 0 for _, c in ipairs(ADDON.History:ListChars()) do if c:find("Koala", 1, true) then n = n + 1 end end return n end)(), 2)
    CK("all: two seen, both mine", Line(Right(), "Ding"), "Ding | " .. Seen(2, 2))
    CK("pick the one", PickChar(PNAME), true)
    CK("only his own run", Line(Right(), "Ding"), "Ding | " .. Seen(1, 1))
    CK("pick the other", PickChar("Koala Fremd"), true)
    CK("only hers", Line(Right(), "Ding"), "Ding | " .. Seen(1, 1))
    CK("one run each", Has(Left(), L("DROPS_RUNS_1", 1)), true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 7: search, quality, order
// ---------------------------------------------------------------------------------------------------
matrix("C18/7: the search finds items, bosses and instances; the quality filter works; the order is by visit, count, name", (env) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    Go("Todesminen", 36) Kill("Edwin van Cleef")
    Drop("Zeta", 5071, "Mira Wald", { q = 2 }) Drop("Alpha", 5072, "Mira Wald", { q = 4 }) Drop("Mitte", 5073, "Mira Wald", { q = 2 })
    Drop("Mitte", 5073, "Mira Wald", { q = 2 }) Drop("Alpha", 5072, "Mira Wald", { q = 4 }) Drop("Alpha", 5072, "Mira Wald", { q = 4 })
    NewRun("Burg Schattenfang", 33) Kill("Baron Silberlein") Drop("Silberding", 5074, "Mira Wald", { q = 3 })
    local H = ADDON.HistoryUI
    Slash("drops")
    CK("latest visited instance first", Left()[1]:find("Burg Schattenfang", 1, true), 1)
    local row = Shown(H.leftRows)[2] row._s.OnClick(row)
    local right = Right()
    CK("by count: Alpha (3)", right[2]:find("Alpha | " .. Seen(3, 0), 1, true), 1)
    CK("Mitte (2)", right[3]:find("Mitte | " .. Seen(2, 0), 1, true), 1)
    CK("then the name among equals", right[4]:find("Zeta | " .. Seen(1, 0), 1, true), 1)
    -- item search
    Search("silber")
    CK("item, boss: both match in the other instance", #Left(), 1)
    CK("the match is shown with a hit count", Left()[1]:find(L("HIST_HITS", 1), 1, true) ~= nil, true)
    CK("selection followed the only match", Right()[2], "Silberding | " .. Seen(1, 0))
    Search("EDWIN")
    CK("a boss name finds the instance (case does not matter)", Left()[1]:find("Todesminen", 1, true), 1)
    CK("with all items of that boss", #Right(), 4)
    CK("hits are the items", Left()[1]:find(L("HIST_HITS", 3), 1, true) ~= nil, true)
    Search("todes")
    CK("an instance name finds its items", #Right(), 4)
    Search("alp")
    CK("an item name narrows the right list to it", #Right(), 2)
    Search("gibtesnicht")
    CK("nothing", #Left(), 0)
    CK("says so", H.emptyText._t, L("HIST_NO_MATCH"))
    CK("no stale rows", #Shown(H.leftRows) + #Shown(H.rightRows), 0)
    Search("")
    -- quality: the button cycles all / green / blue / epic
    H.qualBtn._s.OnClick(H.qualBtn)
    CK("green only", H.qualityFilter, 2)
    CK("one instance has green", #Left(), 1)
    CK("Todesminen with its two green items", #Right(), 3)
    H.qualBtn._s.OnClick(H.qualBtn) H.qualBtn._s.OnClick(H.qualBtn)
    CK("epic", H.qualityFilter, 4)
    CK("epic: Alpha only", Right()[2]:find("Alpha", 1, true), 1)
    H.qualBtn._s.OnClick(H.qualBtn)
    CK("all again", H.qualityFilter, -1)
    CK("both instances", #Left(), 2)
    -- the roll type filter has no meaning here: its button is the character filter
    CK("third button is the character", H.typeBtn._t, L("HIST_ALL_CHARS"))
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 8: tooltip, shift click, alt click
// ---------------------------------------------------------------------------------------------------
matrix("C18/8: item rows give the tooltip, Shift-click links, Alt-click toggles the wish list; header rows do nothing", (env) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    Go("Todesminen", 36) Kill("Edwin van Cleef")
    Drop("Widerhaken", 8901, "Mira Wald")
    local H = ADDON.HistoryUI
    Slash("drops")
    local rows = Shown(H.rightRows)
    CK("header has no link", rows[1].iconBtn.itemLink, nil)
    CK("header icon hidden", rows[1].iconBtn:IsShown(), false)
    local icon = rows[2].iconBtn
    CK("item icon shown", icon:IsShown(), true)
    CK("link is the item's", icon.itemLink, ItemLink(1))
    TIP_LINES = nil
    icon._s.OnEnter(icon)
    CK("tooltip for the item link", icon.itemLink ~= nil, true)
    CLICKED_LINKS = {}
    icon._s.OnClick(icon)
    CK("click hands the link to the client (Shift-click into chat)", CLICKED_LINKS[1], icon.itemLink)
    CK("a plain click: no wish", ADDON.Wishlist:Has(8901), false)
    IS_ALT = true icon._s.OnClick(icon) IS_ALT = false
    CK("Alt-click: on the wish list", ADDON.Wishlist:Has(8901), true)
    IS_ALT = true icon._s.OnClick(icon) IS_ALT = false
    CK("Alt-click again: off", ADDON.Wishlist:Has(8901), false)
    -- a context menu belongs to history entries, not to this table: nothing is deleted from here
    rows[2]._s.OnMouseUp(rows[2], "RightButton")
    CK("no menu, nothing removed", #ForeverRollDB.runs[1].items, 1)
    -- the rows are reused: the history tab shows the same row frames and nothing of the table
    H.tabRuns._s.OnClick(H.tabRuns)
    for _, r in ipairs(H.rightRows) do if r:IsShown() then CK("run row has an entry", r.entry ~= nil and r.dropRow == nil, true) end end
    H.tabDrops._s.OnClick(H.tabDrops)
    for _, r in ipairs(Shown(H.rightRows)) do CK("drop row has no entry", r.entry, nil) end
    -- a hidden row carries nothing
    H.tabStats._s.OnClick(H.tabStats)
    for _, r in ipairs(H.rightRows) do CK("reset: link", r.iconBtn.itemLink, nil) CK("reset: dropRow", r.dropRow, nil) end
    for _, r in ipairs(H.leftRows) do CK("reset: drop", r.drop, nil) end
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 9: cache, no work while closed, bounded rows
// ---------------------------------------------------------------------------------------------------
matrix("C18/9: the index is built once per state of the history and only while the table is shown", (env) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    local D = ADDON.Drops
    local H = ADDON.HistoryUI
    Go("Todesminen", 36) Kill("Edwin van Cleef")
    Drop("A", 9001, "Mira Wald") Drop("B", 9002, PNAME)
    CK("nothing built while the window was never opened", D.builds, 0)
    H:Toggle()
    CK("the runs tab does not build it either", D.builds, 0)
    Slash("drops")
    CK("built on opening", D.builds, 1)
    for i = 1, 20 do H:Refresh() end
    for i = 1, 20 do H.leftView._s.OnMouseWheel(H.leftView, -1) H.rightView._s.OnMouseWheel(H.rightView, -1) end
    Search("a") Search("") H.qualBtn._s.OnClick(H.qualBtn) H.qualBtn._s.OnClick(H.qualBtn) H.qualBtn._s.OnClick(H.qualBtn) H.qualBtn._s.OnClick(H.qualBtn)
    H.tabStats._s.OnClick(H.tabStats) H.tabDrops._s.OnClick(H.tabDrops)
    Advance(30)
    CK("refreshing, scrolling, searching, filtering and tab changes do not rebuild", D.builds, 1)
    Drop("C", 9003, "Mira Wald")
    CK("a new roll invalidates", D.builds, 2)
    Loot("Mira Wald", 9004, "Direkt")
    CK("a direct loot line too", D.builds, 3)
    ADDON.History:Undo()
    local b = D.builds
    ADDON.History:UpdateRunRoster(ADDON.History.active)
    CK("unrelated: nothing", D.builds, b)
    -- the window closes: records change the history, nothing is computed
    H.frame:Hide()
    Drop("D", 9005, "Mira Wald") Loot("Mira Wald", 9006, "Direkt2")
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ALL_PASSED, LOOTHISTORY_ID, ItemLink(StartRoll("P", { id = 9007 }))))
    ADDON.History:DeleteRun(ForeverRollDB.runs[1])
    ADDON.History:Undo()
    CK("closed window: no build", D.builds, b)
    Slash("drops")
    CK("opening builds once", D.builds, b + 1)
    CK("and shows what happened meanwhile", Has(Right(), "D |"), true)
    -- the character filters have their own index, also cached
    CK("pick", PickChar(PNAME), true)
    CK("one more build for the character", D.builds, b + 2)
    H:Refresh() H:Refresh()
    CK("not again", D.builds, b + 2)
    CK("all characters: the first index is still valid", (function() PickChar(L("HIST_ALL_CHARS")) return D.builds end)(), b + 2)
  `);
  noFails(env);
});

matrix("C18/9: 150 runs with 30 items: few frames, no rebuild while scrolling, a click hits the visible row", (env) => {
  env.login();
  env.run(`${PRE}
    local now = time()
    local runs = {}
    for i = 1, 150 do
      local items = {}
      for k = 1, 30 do
        local id = 20000 + ((i * 7 + k) % 90)
        items[k] = { id = "i" .. i .. "_" .. k, itemID = id, itemName = "Ding " .. id, itemLink = Link(id, "Ding " .. id), quality = 2 + (id % 3), outcome = "WON",
          winner = (k % 5 == 0) and PNAME or "Mira Wald", boss = "Boss " .. (k % 6), timestamp = now - i * 100 - k, participants = {} }
      end
      runs[i] = { id = "r" .. i, instanceID = 100 + (i % 12), instanceName = "Ort " .. (i % 12), difficultyName = "Normal", startedAt = now - i * 3600, updatedAt = now - i * 3600 + 600, char = PNAME,
        roster = {}, items = items }
    end
    ForeverRollDB.runs = runs
    local H, D = ADDON.HistoryUI, ADDON.Drops
    Slash("drops")
    CK("built once", D.builds, 1)
    CK("twelve instances", #H.leftList, 12)
    local frames = #H.leftRows + #H.rightRows
    CK("few frames", frames <= 9 + 12, true)
    CK("at most 9 left rows shown", #Shown(H.leftRows) <= 9, true)
    for i = 1, 40 do H.leftView._s.OnMouseWheel(H.leftView, -1) H.rightView._s.OnMouseWheel(H.rightView, -1) end
    for i = 1, 200 do H.rightView._s.OnMouseWheel(H.rightView, -1) end
    CK("scrolling creates no frames", #H.leftRows + #H.rightRows, frames)
    CK("scrolling builds nothing", D.builds, 1)
    local shown = Shown(H.rightRows)
    CK("rows shown after scrolling deep", #shown >= 3, true)
    for _, r in ipairs(shown) do
      CK("every row is bound to something", r.dropRow ~= nil, true)
      if r.dropRow.item then CK("the title is the item", r.title._t, r.dropRow.item.name) end
    end
    local pick = Shown(H.leftRows)[1]
    local key = pick.drop.key
    pick._s.OnClick(pick)
    CK("the click selects the visible row", H.selectedDropKey, key)
    CK("still few frames", #H.leftRows + #H.rightRows, frames)
    -- the numbers of a group add up: every one of its 13 runs has 30 items
    local g = pick.drop
    CK("drops of the group = runs x items", g.drops, g.runs * 30)
    local sum = 0 for _, b in ipairs(g.bosses) do sum = sum + b.drops end
    CK("bosses add up", sum, g.drops)
    local s2 = 0 for _, b in ipairs(g.bosses) do for _, it in ipairs(b.items) do s2 = s2 + it.seen end end
    CK("items add up", s2, g.drops)
  `);
  noFails(env);
});

matrix("C18/9: 150 runs of 30 items are indexed fast and the window tabs do not pile up frames", (env) => {
  env.login();
  env.run(`${PRE}
    local now = time()
    local runs = {}
    for i = 1, 150 do
      local items = {}
      for k = 1, 30 do
        local id = 20000 + ((i * 7 + k) % 400)
        items[k] = { id = "i" .. i .. "_" .. k, itemID = id, itemName = "Ding " .. id, itemLink = Link(id, "Ding " .. id), quality = 3, outcome = (k % 7 == 0) and "DIRECT_LOOT" or "WON",
          winner = "Mira Wald", boss = "Boss " .. (k % 6), timestamp = now - i * 100 - k, participants = {} }
      end
      runs[i] = { id = "r" .. i, instanceID = 100 + (i % 3), instanceName = "Ort", difficultyName = "Normal", startedAt = now - i * 3600, updatedAt = now - i * 3600 + 600, char = PNAME, items = items }
    end
    ForeverRollDB.runs = runs
    local t0 = os.clock()
    local idx = ADDON.Drops:Get(nil)
    local dt = os.clock() - t0
    CK("index of 4500 entries in well under 5 s (fengari, no JIT): " .. dt, dt < 5, true)
    local H = ADDON.HistoryUI
    Slash("drops")
    for _, tab in ipairs({ H.tabRuns, H.tabCustom, H.tabStats, H.tabDrops, H.tabRuns, H.tabDrops }) do tab._s.OnClick(tab) end
    CK("frames stay bounded across tabs", #H.leftRows <= 9 and #H.rightRows <= 12, true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 10: old and broken data
// ---------------------------------------------------------------------------------------------------
matrix("C18/10: old or broken entries (no fields, no item ID, wrong types) never raise an error", (env) => {
  env.login();
  env.run(`${PRE}
    local now = time()
    local good = { id = "g", itemID = 9101, itemName = "Heil", itemLink = Link(9101, "Heil"), quality = 3, outcome = "WON", winner = PNAME, boss = "Boss", timestamp = now, participants = {} }
    ForeverRollDB.runs = {
      { id = "a", instanceID = 5, instanceName = "Gut", startedAt = now, updatedAt = now, char = PNAME, items = { good } },
      { id = "b" },                                                         -- nothing at all
      { id = "c", items = "kaputt" },                                       -- items of the wrong type
      { id = "d", instanceID = 5, items = { 17, "x", false, {}, { outcome = "WON" }, { outcome = "WON", itemLink = "[nur Name]" } } },
      { id = "e", instanceID = "fuenf", instanceName = 42, difficultyName = 7, items = { { outcome = "WON", itemID = "abc", itemName = 5, quality = "x", timestamp = "gestern" } } },
      { id = "f", instanceID = 5, instanceName = "Gut", startedAt = "heute", updatedAt = {}, char = PNAME, items = {
        { outcome = "WON", itemID = 9102, winner = 12, boss = 7, count = "viel", timestamp = {}, participants = "nein" },
        { outcome = "DIRECT_LOOT", itemLink = Link(9103, "Direkt"), count = -4, winner = nil },
        { outcome = "ALL_PASSED", itemLink = Link(9104, "Gepasst") },
        { outcome = "WON", itemID = 9101, deleted = true },
        { outcome = "BOGUS", itemID = 9105 } } },
    }
    ForeverRollDB.runs[7] = nil
    local ok, err = pcall(function() ADDON.History:InvalidateRivals() Slash("drops") end)
    CK("no error opening: " .. tostring(err), ok, true)
    local H = ADDON.HistoryUI
    CK("shows rows", #Shown(H.leftRows) >= 1, true)
    local right = Right()
    CK("the good item", Has(right, "Heil | " .. Seen(1, 1)), true)
    CK("an item with an ID but no name still shows", Has(right, "item:9102"), true)
    CK("a link without a name is the name", Has(right, "Gepasst"), true)
    CK("the direct loot with a nonsense count counts once", Has(right, "Direkt | " .. Seen(1, 0)), true)
    CK("unknown outcome ignored", Has(right, "item:9105"), false)
    CK("no ID, no row", Has(right, "abc"), false)
    local ok2, err2 = pcall(function()
      Search("x") Search("") H.qualBtn._s.OnClick(H.qualBtn) H.qualBtn._s.OnClick(H.qualBtn)
      for _, r in ipairs(Shown(H.leftRows)) do r._s.OnClick(r) end
      H.tabCustom._s.OnClick(H.tabCustom) H.tabDrops._s.OnClick(H.tabDrops)
    end)
    CK("no error while using it: " .. tostring(err2), ok2, true)
    -- a nil database field
    ForeverRollDB.runs = nil
    local ok3, err3 = pcall(function() H:Refresh() end)
    CK("no run list: no error " .. tostring(err3), ok3, true)
  `);
  noFails(env);
});

matrix("C18/10: an old SavedVariables file (version 1, runs without char, boss or outcome fields) opens", (env, ctx) => {
  withEnv({ client: ctx.client, locale: ctx.locale, savedVariables: `{ runs = { { id = "o", instanceName = "Alt", startedAt = 1000, updatedAt = 1010, items = { { id = "x1", itemName = "Altes Ding", itemLink = "|cff0070dd|Hitem:777::::::::60:::::::|h[Altes Ding]|h|r", quality = 3, outcome = "WON", winner = "Mira Wald", timestamp = 1005, participants = {} }, { id = "x2", itemName = "Ohne Ausgang", itemLink = "|cff0070dd|Hitem:778:::|h[Ohne Ausgang]|h|r" } } } }, customRolls = {} }` }, (e) => {
    e.login();
    e.run(`${PRE}
      Slash("drops")
      CK("the old run is listed by its name", Has(Left(), "Alt | " .. L("DROPS_RUNS_1", 1)), true)
      CK("its drop, the item ID read from the link", Has(Right(), "Altes Ding | " .. Seen(1, 0)), true)
      CK("an entry without an outcome is not guessed", Has(Right(), "Ohne Ausgang"), false)
      CK("in the unknown-boss group", Has(Right(), L("DROPS_BOSS_NONE")), true)
    `);
    noFails(e);
  });
});

// ---------------------------------------------------------------------------------------------------
// language switch, reload
// ---------------------------------------------------------------------------------------------------
matrix("C18: the labels follow a language change, the stored names do not; /reload keeps the numbers", (env, ctx) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    Go("Todesminen", 36) Kill("Edwin van Cleef")
    Drop("Widerhaken", 5001, "Mira Wald") Drop("Widerhaken", 5001, PNAME) Drop("Ohne", 5002, "Mira Wald")
    Advance(300) Drop("Trash", 5003, "Mira Wald")
    Slash("drops")
    local before = table.concat(Right(), "#")
  `);
  const other = ctx.locale === "deDE" ? "enUS" : "deDE";
  env.run(`LOCALE = "${other}" ADDON.HistoryUI:RefreshLocale()`);
  env.run(`
    CK("the tab label", Plain(ADDON.HistoryUI.tabDrops._t), L("HIST_TAB_DROPS"))
    CK("the note", ADDON.HistoryUI.dropsNote._t, L("DROPS_NOTE"))
    CK("new language in the item line", Line(Right(), "Widerhaken"), "Widerhaken | " .. Seen(2, 1))
    CK("new language for the group of unknown bosses", Has(Right(), L("DROPS_BOSS_NONE")), true)
    CK("the stored boss name is as saved", Has(Right(), "Edwin van Cleef"), true)
    CK("the stored instance name is as saved", Left()[1]:find("Todesminen", 1, true), 1)
  `);
  const sv = env.dumpSavedVariables();
  withEnv({ client: ctx.client, locale: ctx.locale, savedVariables: sv }, (e) => {
    e.login();
    e.run(`${PRE}
      Slash("drops")
      CK("after /reload", Line(Right(), "Widerhaken"), "Widerhaken | " .. Seen(2, 1))
      CK("trash after /reload", Has(Right(), "Trash |"), true)
    `);
    noFails(e);
  });
  noFails(env);
});
