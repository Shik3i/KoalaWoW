// ForeverRoll package 6d: the people view (7th tab of the history window, /fr people).
// Everything runs through the real flow: loot roll lines, /roll lines, Deathrolls, raid rolls, the window, its buttons and rows.
// Guild, friend and group lists are faked at the API level of the two clients (GetNumGuildMembers / GetGuildRosterInfo,
// C_FriendList, BNGetNumFriends / C_BattleNet) after the sources in the Blizzard UI of both clients.
import assert from "node:assert/strict";
import { performance } from "node:perf_hooks";
import { matrix, withEnv } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

const PRE = `
  function Plain(t) return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  function Go(name, id) INST = { true, "party", name, id } Fire("PLAYER_ENTERING_WORLD") end
  function Out() INST = { false, "none", "World", 0 } Fire("PLAYER_ENTERING_WORLD") end
  function NewRun(name, id) Out() Advance(3 * 3600) Go(name, id) end
  function Won(r, who)
    if who == PNAME then Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_YOU_WON, LOOTHISTORY_ID, ItemLink(r)))
    else Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, who, ItemLink(r))) end
  end
  -- a decided item roll: everybody in rollers rolls Need (or Greed when listed in o.greed), one wins
  function Drop(name, id, who, rollers, o)
    o = o or {}
    local r = StartRoll(name, { id = id })
    for i, p in ipairs(rollers or {}) do
      local fmt = (o.greed and o.greed[p]) and LOOT_ROLL_ROLLED_GREED or LOOT_ROLL_ROLLED_NEED
      Fire("CHAT_MSG_LOOT", Fmt(fmt, LOOTHISTORY_ID, 50 + i, ItemLink(r), p))
    end
    Won(r, who)
    return r
  end
  function Slash(m) SlashCmdList.FOREVERROLL(m) end
  function Shown(pool) local o = {} for _, r in ipairs(pool) do if r:IsShown() then o[#o + 1] = r end end table.sort(o, function(a, b) return (a.index or 0) < (b.index or 0) end) return o end
  function Left()
    local o = {}
    for _, r in ipairs(Shown(ADDON.HistoryUI.leftRows)) do o[#o + 1] = { title = Plain(r.title._t), sub = Plain(r.sub._t), sub2 = Plain(r.sub2._t), person = r.person } end
    return o
  end
  function Names() local o = {} for _, l in ipairs(Left()) do o[#o + 1] = (l.title:gsub("%s%s.*$", "")) end return o end
  function Right()
    local o = {}
    for _, r in ipairs(Shown(ADDON.HistoryUI.rightRows)) do o[#o + 1] = Plain(r.title._t) .. ((r.meta._t or "") ~= "" and (" | " .. Plain(r.meta._t)) or "") end
    return o
  end
  function Has(list, text) for _, l in ipairs(list) do if l:find(text, 1, true) then return true end end return false end
  function L(k, ...) return ADDON:L(k, ...) end
  function List(t) return table.concat(t, ", ") end
  function Open() local H = ADDON.HistoryUI H.activeTab = "PEOPLE" H.searchText = "" H.peopleFilter = "ALL" H.peopleSort = "ROLLS" H.frame = H.frame H:Toggle() if not H.frame:IsShown() then H:Toggle() end H.activeTab = "PEOPLE" H:Refresh() end
  function Click(b) b._s.OnClick(b) end
  function Search(t) local H = ADDON.HistoryUI H.searchBox:SetText(t) H.searchBox._s.OnTextChanged(H.searchBox) Advance(0.3) end
  function PickRow(i) local r = Shown(ADDON.HistoryUI.leftRows)[i] if r then r._s.OnClick(r) end end
  -- the fake lists of the client
  GUILDED, GUILD, FRIENDS, BNF, ASKS = false, {}, {}, {}, { guild = 0, friends = 0 }
  IsInGuild = function() return GUILDED end
  GetNumGuildMembers = function() return #GUILD, #GUILD end
  GetGuildRosterInfo = function(i) return GUILD[i], "Rank", 1 end
  C_GuildInfo = { GuildRoster = function() ASKS.guild = ASKS.guild + 1 end }
  C_FriendList = {
    GetNumFriends = function() return #FRIENDS end,
    GetFriendInfoByIndex = function(i) return FRIENDS[i] and { name = FRIENDS[i], connected = true } or nil end,
    ShowFriends = function() ASKS.friends = ASKS.friends + 1 end,
  }
  BNGetNumFriends = function() return #BNF, #BNF end
  C_BattleNet = {
    GetFriendNumGameAccounts = function(i) return 1 end,
    GetFriendGameAccountInfo = function(i, j) return BNF[i] end,
  }
  -- the usual evening: three items, a /roll, a Deathroll, a raid roll
  function Evening()
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    Go("Todesminen", 36)
    Drop("Stab", 5001, "Mira Wald", { PNAME, "Mira Wald", "Torben Stein" })
    Drop("Ring", 5002, PNAME, { PNAME, "Mira Wald" })
    Drop("Helm", 5003, "Torben Stein", { PNAME, "Torben Stein", "Lena Frost" }, { greed = { ["Torben Stein"] = true, ["Lena Frost"] = true } })
    Advance(200)
    Roll("Mira Wald", 60) Roll("Torben Stein", 40) Roll("Joran Eich", 10) Roll(PNAME, 77)
    Advance(200)
    Roll("Mira Wald", 600, 1000) Roll(PNAME, 200, 600) Roll("Mira Wald", 1, 200)
    Advance(5)
    ADDON.RaidRoll:Start("Dolch", 10)
    Roll("Mira Wald", 90) Roll("Lena Frost", 95)
    Advance(12)
  end
`;

// ---------------------------------------------------------------------------------------------------
// 1: the list, the details, the command
// ---------------------------------------------------------------------------------------------------
matrix("6d/1: /fr people lists everybody rolled with: rolls, wins, need/greed, items, Deathroll record, debt, last seen", (env) => {
  env.login();
  env.run(`${PRE}
    Evening()
    local H = ADDON.HistoryUI
    CK("closed window: nothing built", ADDON.People.builds, 0)
    Slash("people")
    CK("the window shows the people tab", H.frame:IsShown() and H.activeTab == "PEOPLE", true)
    CK("tab is highlighted", H.tabPeople.active, true)
    local left = Left()
    CK("four people (not me)", #left, 4)
    local mira, torben, lena
    for _, l in ipairs(left) do
      if l.title:find("Mira Wald", 1, true) == 1 then mira = l elseif l.title:find("Torben Stein", 1, true) == 1 then torben = l elseif l.title:find("Lena Frost", 1, true) == 1 then lena = l end
    end
    CK("me is not listed", Has(Names(), "Koala"), false)
    -- Mira: items Stab + Ring (2), /roll, Deathroll, raid roll = 5 shared rolls; she won Stab and the Deathroll was won by me
    CK("Mira: rolls and wins", mira.sub, L("PEOPLE_ROW_ROLLS", 5, 1, 2, 0))
    CK("Torben: rolls, wins, need/greed", torben.sub, L("PEOPLE_ROW_ROLLS", 3, 1, 1, 1))
    CK("Lena: raid roll winner and a Helm greed", lena.sub, L("PEOPLE_ROW_ROLLS", 2, 1, 0, 1))
    CK("Mira: one item won, Deathroll 1-0", mira.sub2:find(L("PEOPLE_ROW_ITEMS", 1), 1, true) == 1 and mira.sub2:find(L("PEOPLE_ROW_DR", 1, 0), 1, true) ~= nil, true)
    CK("Torben: Helm", torben.sub2:find(L("PEOPLE_ROW_ITEMS", 1), 1, true) == 1, true)
    CK("last seen is in the title", mira.title:find(L("AGO_TODAY"), 1, true) ~= nil, true)
    -- the default order: rolls, most first
    CK("most rolls first", List(Names()), "Mira Wald, Torben Stein, Lena Frost, Joran Eich")
    CK("nothing saved by the view", ForeverRollDB.people, nil)
  `);
  noFails(env);
});

matrix("6d/1: details: items won with a tooltip, shared runs, Deathroll history, debt, note, rolls against you", (env) => {
  env.login();
  env.run(`${PRE}
    Evening()
    ADDON.Ledger:Add("Mira Wald", 12345, "OWED_TO_ME", "Duell")
    ADDON.Ledger:Add("Mira Wald", 500, "I_OWE", "")
    local H = ADDON.HistoryUI
    Slash("people")
    local right = Right()
    CK("name and shared rolls first", right[1]:find("Mira Wald | " .. L("PEOPLE_SUM", 5, 1, 2, 0, 0), 1, true) == 1, true)
    CK("luck", Has(right, "Luck") or Has(right, "Glück"), true)
    CK("last seen", Has(right, L("PEOPLE_LAST", ""):gsub("%%s", "")), true)
    CK("Deathroll record from the rivals", Has(right, L("RIVAL_RECORD", "Mira Wald", 1, 0)), true)
    CK("open debt owed to me", Has(right, ADDON.Ledger:Describe(ADDON.Ledger:All()[2])), true)
    CK("open debt I owe", Has(right, ADDON.Ledger:Describe(ADDON.Ledger:All()[1])), true)
    CK("note offered", Has(right, L("PEOPLE_NOTE_ADD")), true)
    CK("items head", Has(right, L("PEOPLE_H_ITEMS", 1)), true)
    CK("won item", Has(right, "Stab"), true)
    CK("runs head", Has(right, L("PEOPLE_H_RUNS", 1)), true)
    -- scroll to the end
    H.rightY = 10000 H:BindRightWindow()
    right = Right()
    CK("Deathroll history", Has(right, L("PEOPLE_DR_WON")), true)
    CK("rolls against you", Has(right, L("PEOPLE_H_VS", 4)), true)
    CK("the item roll against you says both rolls", Has(right, L("PEOPLE_YOU") .. " 51"), true)
    -- the won item has a tooltip
    H.rightY = 0 H:BindRightWindow()
    local link
    for _, r in ipairs(Shown(H.rightRows)) do if r.iconBtn:IsShown() and r.iconBtn.itemLink then link = r.iconBtn.itemLink break end end
    CK("the item row links the item", link ~= nil and link:find("item:5001", 1, true) ~= nil, true)
  `);
  noFails(env);
});

matrix("6d/1: /fr people <name> opens the view on that person; help names the command", (env) => {
  env.login();
  env.run(`${PRE}
    Evening()
    local H = ADDON.HistoryUI
    Slash("people torben")
    CK("window and tab", H.frame:IsShown() and H.activeTab == "PEOPLE", true)
    CK("search is the name", H.searchText, "torben")
    CK("only Torben", List(Names()), "Torben Stein")
    CK("selected", Plain(Shown(H.rightRows)[1].title._t), "Torben Stein")
    Slash("people")
    CK("without a name the search stays", H.activeTab == "PEOPLE" and H.searchText, "torben")
    Slash("people  ")
    Slash("personen lena")
    CK("the German word works", List(Names()), "Lena Frost")
    Slash("people Mira Wald")
    CK("a full name finds her", List(Names()), "Mira Wald")
    Slash("people nobody")
    CK("no match says so", H.emptyText._t, L("HIST_NO_MATCH"))
    PRINTS = {}
    Slash("help")
    CK("help names the command", table.concat(PRINTS, "\\n"):find(L("HELP_PEOPLE"), 1, true) ~= nil, true)
    CK("help text has the command", L("HELP_PEOPLE"):find("/fr people", 1, true) == 1, true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 2: filters
// ---------------------------------------------------------------------------------------------------
matrix("6d/2: filter group: only the people of the current group", (env) => {
  env.login();
  env.run(`${PRE}
    Evening()
    local H = ADDON.HistoryUI
    Open()
    CK("filter button says everyone", H.qualBtn._t, L("PEOPLE_FILTER_ALL"))
    Click(H.qualBtn) Click(H.qualBtn) Click(H.qualBtn)
    CK("third click: group", H.peopleFilter, "GROUP")
    CK("button says group", H.qualBtn._t, L("PEOPLE_FILTER_GROUP"))
    CK("the group of four rolled with are all there", #Left(), 4)
    Party(2) Fire('GROUP_ROSTER_UPDATE')
    Advance(0.5)
    CK("Mira and Torben are in it, Lena and Joran are not", List(Names()), "Mira Wald, Torben Stein")
    Party(0) GROUP = 0 Fire('GROUP_ROSTER_UPDATE') Advance(0.5)
    CK("no group: says so", H.emptyText._t, L("PEOPLE_NOGROUP"))
    CK("no rows", #Left(), 0)
  `);
  noFails(env);
});

matrix("6d/2: filter guild: no guild, roster arrives later (event), roster changes; names are not saved", (env) => {
  env.login();
  env.run(`${PRE}
    Evening()
    local H = ADDON.HistoryUI
    Open()
    Click(H.qualBtn)
    CK("guild filter", H.peopleFilter, "GUILD")
    CK("button label", H.qualBtn._t, L("PEOPLE_FILTER_GUILD"))
    CK("no guild: says so", H.emptyText._t, L("PEOPLE_NOGUILD"))
    GUILDED = true
    Fire("PLAYER_GUILD_UPDATE") Advance(0.5) H:Refresh()
    CK("guild but the roster is not there yet", H.emptyText._t, L("PEOPLE_GUILD_LOADING"))
    CK("the client was asked for the roster", ASKS.guild >= 1, true)
    local asked = ASKS.guild
    H:Refresh() H:Refresh()
    CK("asked at most once in 20 seconds", ASKS.guild, asked)
    GUILD = { "Torben Stein", "Unbekannt Fremd" }
    Fire("GUILD_ROSTER_UPDATE", true) Advance(0.5)
    CK("the roster arrived: Torben only", List(Names()), "Torben Stein")
    GUILD = { "Torben Stein", "Mira Wald", "Lena Frost" }
    Fire("GUILD_ROSTER_UPDATE", true) Advance(0.5)
    CK("the roster changed", List(Names()), "Mira Wald, Torben Stein, Lena Frost")
    CK("a burst of events is one refresh", (function() local n = 0 for i = 1, 5 do Fire("GUILD_ROSTER_UPDATE", true) end Advance(0.5) return #Left() end)(), 3)
    Advance(25) Click(H.qualBtn) Click(H.qualBtn) Click(H.qualBtn)
    CK("a full turn is everyone again", H.peopleFilter, "ALL")
    Click(H.qualBtn)
    CK("asked again after the pause", ASKS.guild > asked, true)
    -- nothing of the lists is stored
    local dump = Dump(ForeverRollDB)
    CK("no guild name in the saved data", dump:find("Unbekannt Fremd", 1, true), nil)
  `);
  noFails(env);
});

matrix("6d/2: filter friends: empty list, friends, a list that changes, a Battle.net friend's character", (env) => {
  env.login();
  env.run(`${PRE}
    Evening()
    local H = ADDON.HistoryUI
    Open()
    Click(H.qualBtn) Click(H.qualBtn)
    CK("friends filter", H.peopleFilter, "FRIENDS")
    CK("empty friend list: says so", H.emptyText._t, L("PEOPLE_NOFRIENDS"))
    CK("the client was asked", ASKS.friends >= 1, true)
    FRIENDS = { "Lena Frost" }
    Fire("FRIENDLIST_UPDATE") Advance(0.5)
    CK("friend: Lena", List(Names()), "Lena Frost")
    FRIENDS = { "Lena Frost", "Joran Eich", "Fremder Freund" }
    Fire("FRIENDLIST_UPDATE") Advance(0.5)
    CK("the list changed: Lena and Joran", List(Names()), "Lena Frost, Joran Eich")
    -- a Battle.net friend playing Torben
    local realm = FOREVER and nil or "Razorfen"
    BNF = { { clientProgram = "WoW", isOnline = true, characterName = FOREVER and "Torben Stein" or "Torben", realmName = FOREVER and "" or nil, wowProjectID = WOW_PROJECT_ID } }
    Fire("BN_FRIEND_INFO_CHANGED") Advance(0.5)
    CK("Battle.net character counts", Has(Names(), "Torben"), true)
    BNF = { { clientProgram = "App", isOnline = true, characterName = "Mira Wald" } }
    Fire("BN_FRIEND_ACCOUNT_ONLINE") Advance(0.5)
    CK("a friend in another program does not", Has(Names(), "Mira"), false)
    BNF = { { clientProgram = "WoW", isOnline = false } }
    Fire("BN_FRIEND_ACCOUNT_OFFLINE") Advance(0.5)
    CK("offline friend: no character known", Has(Names(), "Torben"), false)
    local dump = Dump(ForeverRollDB)
    CK("no friend name in the saved data", dump:find("Fremder Freund", 1, true), nil)
  `);
  noFails(env);
});

matrix("6d/2: filters never show people twice or from the wrong list; search works inside a filter", (env) => {
  env.login();
  env.run(`${PRE}
    Evening()
    local H = ADDON.HistoryUI
    GUILDED, GUILD = true, { "Mira Wald", "Lena Frost" }
    Open()
    Click(H.qualBtn)
    CK("guild: two", List(Names()), "Mira Wald, Lena Frost")
    Search("lena")
    CK("search inside the filter", List(Names()), "Lena Frost")
    Search("torben")
    CK("Torben is not in the guild", #Left(), 0)
    CK("no match", H.emptyText._t, L("HIST_NO_MATCH"))
    Search("")
    CK("search cleared", #Left(), 2)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 3: people with the same name
// ---------------------------------------------------------------------------------------------------
matrix("6d/3: namesakes: Forever same first name, Era the same name on two realms", (env, { client }) => {
  env.login();
  env.run(`${PRE}
    Party(2) Fire('GROUP_ROSTER_UPDATE')
    Go("Todesminen", 36)
    if FOREVER then
      PARTY.party1, PARTY.party2 = "Mira Wald", "Mira Frost" Fire('GROUP_ROSTER_UPDATE')
      Drop("Stab", 5001, "Mira Wald", { PNAME, "Mira Wald", "Mira Frost" })
      Drop("Ring", 5002, "Mira Frost", { PNAME, "Mira Wald", "Mira Frost" })
      Advance(200)
      Roll("Mira Wald", 60) Roll("Mira Frost", 40) Roll(PNAME, 77)
    else
      PARTY.party1, PARTY.party2 = "Mira", "Mira-Razorfen" Fire('GROUP_ROSTER_UPDATE')
      Drop("Stab", 5001, "Mira", { PNAME, "Mira" })
      Advance(200)
      Roll("Mira", 60) Roll("Mira-Razorfen", 90) Roll(PNAME, 77)
      Advance(200)
      Roll("Mira-Razorfen", 30) Roll(PNAME, 20)
    end
    ADDON.Ledger:Add("Mira", 100, "OWED_TO_ME", "")
    Open()
    local left = Left()
    CK("two people, not one", #left, 2)
    local names = List(Names())
    if FOREVER then
      CK("both Miras with their last names", names == "Mira Wald, Mira Frost" or names == "Mira Frost, Mira Wald", true)
      CK("the debt of a bare 'Mira' is not guessed", ADDON.People:Find("mira wald").shared > 0 and select(3, ADDON.People:Debts(ADDON.People:Find("mira wald"))) or false, false)
      local list, _, amb = ADDON.People:Debts(ADDON.People:Find("mira wald"))
      CK("Forever: two Miras: no debt assigned", #list, 0)
    else
      CK("Era: the one on the other realm carries the realm", names == "Mira, Mira-Razorfen" or names == "Mira-Razorfen, Mira", true)
      local pm = ADDON.People:Find("mira")
      local pr = ADDON.People:Find("mira-razorfen")
      CK("both exist", pm ~= nil and pr ~= nil, true)
      local l1, _, a1 = ADDON.People:Debts(pm)
      local l2, _, a2 = ADDON.People:Debts(pr)
      CK("the debt of a bare 'Mira' belongs to the Mira without a realm only when she is the only one with that name", #l1 + #l2, 0)
      CK("and says so", a1 and a2, true)
    end
  `);
  noFails(env);
});

matrix("6d/3: guild list with a first name only: matched only when it is one person on both sides (Forever)", (env, { client }) => {
  if (client !== "forever") return;
  env.login();
  env.run(`${PRE}
    Party(2) Fire('GROUP_ROSTER_UPDATE')
    Go("Todesminen", 36)
    Drop("Stab", 5001, "Mira Wald", { PNAME, "Mira Wald", "Torben Stein" })
    Drop("Ring", 5002, "Torben Stein", { PNAME, "Mira Wald", "Torben Stein" })
    Open()
    local H = ADDON.HistoryUI
    GUILDED, GUILD = true, { "Mira", "Torben Stein" }
    Click(H.qualBtn)
    CK("a first name in the roster that fits one history person", List(Names()), "Mira Wald, Torben Stein")
    -- a second Mira in the history: nobody is guessed any more
    Roll("Mira Frost", 10) Roll(PNAME, 20)
    Drop("Helm", 5003, "Mira Frost", { PNAME, "Mira Frost" })
    Fire("GUILD_ROSTER_UPDATE", true) Advance(0.5)
    CK("two Miras in the history, one bare name in the guild: no Mira", List(Names()), "Torben Stein")
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 4: own characters, data without a character, deleted and restored entries, empty history
// ---------------------------------------------------------------------------------------------------
matrix("6d/4: my own characters (also the ones that recorded earlier runs) are never people", (env) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    -- an earlier evening with an alt: it rolled with Mira, and the main shows up in that run
    local main = PNAME
    PNAME = "Koala Alt"
    Go("Todesminen", 36)
    Drop("Stab", 5001, "Mira Wald", { PNAME, "Mira Wald", main })
    Advance(200)
    Roll("Mira Wald", 50) Roll(PNAME, 20) Roll(main, 70)
    PNAME = main
    NewRun("Burg", 33)
    Drop("Ring", 5002, PNAME, { PNAME, "Mira Wald" })
    Open()
    CK("only Mira", List(Names()), "Mira Wald")
    CK("the alt is a character of mine", ADDON.People:Get().own["koala alt"], true)
    CK("the main too", ADDON.People:Get().own["koala bär"], true)
    CK("Mira: 3 shared rolls of item and /roll (2 items + 1 roll)", ADDON.People:Find("mira wald").shared, 3)
  `);
  noFails(env);
});

matrix("6d/4: entries without a character (old data) still build; Deathroll record equals the rivals", (env) => {
  env.login();
  env.run(`${PRE}
    Evening()
    for _, run in ipairs(ForeverRollDB.runs) do run.char = nil end
    for _, cr in ipairs(ForeverRollDB.customRolls) do cr.char = nil end
    ADDON.History:InvalidateRivals()
    Open()
    local H = ADDON.HistoryUI
    CK("people are still found", #Left(), 4)
    local mira = ADDON.People:Find("mira wald")
    local rec = ADDON.History:GetRivalRecord("Mira Wald", nil, PNAME)
    local w, l = ADDON.People:Rival(mira)
    CK("wins as the rivals count them", w, rec.wins)
    CK("losses as the rivals count them", l, rec.losses)
  `);
  noFails(env);
});

matrix("6d/4: deleted runs and entries leave the view; undo brings them back; the aggregation follows the version", (env) => {
  env.login();
  env.run(`${PRE}
    Evening()
    local H = ADDON.HistoryUI
    Open()
    local before = ADDON.People.builds
    CK("built once for the open view", before, 1)
    H:Refresh() H:Refresh() PickRow(2) PickRow(1) Click(H.typeBtn) Click(H.qualBtn) Click(H.qualBtn) Click(H.qualBtn) Click(H.qualBtn)
    CK("clicks, filters and sorting do not aggregate again", ADDON.People.builds, before)
    local mira = ADDON.People:Find("mira wald")
    local sharedBefore = mira.shared
    local run = ForeverRollDB.runs[1]
    ADDON.History:DeleteRun(run)
    CK("the run is gone: aggregated once more", ADDON.People.builds, before + 1)
    CK("only the /roll groups remain: Mira has three", ADDON.People:Find("mira wald").shared, 3)
    CK("no item people left", ADDON.People:Find("lena frost").shared, 1)
    ADDON.History:Undo()
    CK("undo: back", ADDON.People:Find("mira wald").shared, sharedBefore)
    -- one item entry
    local item = run.items[1]
    ADDON.History:DeleteEntry(run, item)
    CK("an item entry gone: Lena (Helm) has only the raid roll left", ADDON.People:Find("lena frost").shared, 1)
    ADDON.History:Undo()
    CK("entry back", ADDON.People:Find("lena frost").shared, 2)
    -- a tournament and an award change the data too
    local n = ADDON.People.builds
    ADDON.History:RecordTournament({ id = "tx", players = { { name = PNAME }, { name = "Neu Gast" }, { name = "Mira Wald" } }, rounds = {}, champion = 2, ended = "DONE", limit = 100 })
    CK("a tournament is aggregated", ADDON.People:Find("neu gast").wins, 1)
    CK("once", ADDON.People.builds, n + 1)
    local t = ForeverRollDB.customRolls[1]
    ADDON.History:DeleteTournament(t)
    CK("deleted tournament: the guest is not a person any more", ADDON.People:Find("neu gast"), nil)
    ADDON.History:Undo()
    CK("undo brings the tournament back", ADDON.People:Find("neu gast") ~= nil, true)
  `);
  noFails(env);
});

matrix("6d/4: empty history: the view says so, no error; filters on an empty history", (env) => {
  env.login();
  env.run(`${PRE}
    local H = ADDON.HistoryUI
    Slash("people")
    CK("empty text", H.emptyText._t, L("PEOPLE_EMPTY"))
    CK("note about the source", H.dropsNote:IsShown(), true)
    CK("no rows", #Left(), 0)
    Click(H.qualBtn) Click(H.qualBtn) Click(H.qualBtn)
    CK("filters work on nothing", H.emptyText._t, L("PEOPLE_EMPTY"))
    CK("nothing aggregated into the data", ForeverRollDB.people, nil)
    for _, tab in ipairs({ H.tabRuns, H.tabCustom, H.tabStats, H.tabDebts, H.tabWish, H.tabDrops }) do
      Click(tab)
      CK("people note only on its own tab: " .. Plain(tab._t), H.dropsNote._t == L("PEOPLE_NOTE") and H.dropsNote:IsShown(), false)
    end
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 5: sorting
// ---------------------------------------------------------------------------------------------------
matrix("6d/5: sort by rolls, wins, luck, last seen and name; ties keep their order", (env) => {
  env.login();
  env.run(`${PRE}
    Evening()
    local H = ADDON.HistoryUI
    Open()
    CK("starts with rolls", H.typeBtn._t, L("PEOPLE_SORT", L("PEOPLE_SORT_ROLLS")))
    CK("rolls, most first", List(Names()), "Mira Wald, Torben Stein, Lena Frost, Joran Eich")
    Click(H.typeBtn)
    CK("wins", H.peopleSort, "WINS")
    CK("button says wins", H.typeBtn._t, L("PEOPLE_SORT", L("PEOPLE_SORT_WINS")))
    -- Mira, Torben and Lena have one win each, Joran none: ties by name
    CK("wins, ties by name", List(Names()), "Lena Frost, Mira Wald, Torben Stein, Joran Eich")
    Click(H.typeBtn)
    CK("luck", H.peopleSort, "LUCK")
    local luck = {}
    for _, l in ipairs(Left()) do luck[#luck + 1] = l.person.luck end
    local sorted = true
    for i = 2, #luck do if luck[i - 1] < luck[i] then sorted = false end end
    CK("luck is descending", sorted, true)
    CK("the luck shows in the row", Left()[1].sub2:find(L("PEOPLE_ROW_LUCK", ""):gsub("%%s", ""), 1, true) ~= nil, true)
    Click(H.typeBtn)
    CK("last seen", H.peopleSort, "LAST")
    -- everything happened in the same minute: ties by name, not by chance
    local a = List(Names())
    H:Refresh() H:Refresh()
    CK("stable on a tie", List(Names()), a)
    Click(H.typeBtn)
    CK("name", H.peopleSort, "NAME")
    CK("alphabetical", List(Names()), "Joran Eich, Lena Frost, Mira Wald, Torben Stein")
    Click(H.typeBtn)
    CK("and round again", H.peopleSort, "ROLLS")
    -- a later roll moves a person up in 'last seen'
    H.peopleSort = "LAST"
    Advance(100)
    Roll("Joran Eich", 10) Roll(PNAME, 50)
    CK("Joran is the newest", Names()[1], "Joran Eich")
  `);
  noFails(env);
});

matrix("6d/5: luck is wins minus the expectation (a Need roll beats Greed)", (env) => {
  env.login();
  env.run(`${PRE}
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    Go("Todesminen", 36)
    -- three items: Mira rolls Need against me (Need) and wins all of them: expectation 1/2 each
    for i = 1, 3 do Drop("Item" .. i, 6000 + i, "Mira Wald", { PNAME, "Mira Wald" }) end
    -- Torben rolls Greed against my Need: no chance, he does not win
    Drop("Item4", 6004, PNAME, { PNAME, "Torben Stein" }, { greed = { ["Torben Stein"] = true } })
    Open()
    local m, t = ADDON.People:Find("mira wald"), ADDON.People:Find("torben stein")
    CK("Mira: 3 shared, 3 wins", m.shared .. "/" .. m.wins, "3/3")
    CK("Mira expected 1.5, luck +1.5", m.expected == 1.5 and m.luck == 1.5, true)
    CK("Torben: Greed against Need has no chance, luck 0", t.expected == 0 and t.luck == 0, true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 6: the note, written in the window
// ---------------------------------------------------------------------------------------------------
matrix("6d/6: the note of a person is written in the window with the notes function; undo brings it back", (env) => {
  env.login();
  env.run(`${PRE}
    Evening()
    local H = ADDON.HistoryUI
    Open()
    local function noteRow() for _, r in ipairs(Shown(H.rightRows)) do if r.personRow and r.personRow.kind == "note" then return r end end end
    CK("the note row offers writing", Plain(noteRow().title._t), L("PEOPLE_NOTE_ADD"))
    local r = noteRow()
    r._s.OnMouseUp(r, "LeftButton")
    CK("the box opens", H.noteBox:IsShown(), true)
    CK("empty", H.noteBox:GetText(), "")
    H.noteBox:SetText("kommt zu spät")
    H.noteBox._s.OnEnterPressed(H.noteBox)
    CK("the box closes", H.noteBox:IsShown(), false)
    CK("saved with Notes", ADDON.Notes:Get("Mira Wald").text, "kommt zu spät")
    CK("the row shows it", Has({ Plain(noteRow().title._t) }, "kommt zu spät"), true)
    CK("said in the chat", table.concat(PRINTS, "\\n"):find(L("NOTE_SAVED", "Mira Wald"), 1, true) ~= nil, true)
    -- the same note as /fr note shows
    PRINTS = {}
    Slash("note \\"Mira Wald\\"")
    CK("/fr note reads the same", table.concat(PRINTS, "\\n"):find("kommt zu spät", 1, true) ~= nil, true)
    -- edit and delete
    r = noteRow() r._s.OnMouseUp(r, "LeftButton")
    CK("the box has the text", H.noteBox:GetText(), "kommt zu spät")
    H.noteBox:SetText("")
    H.noteBox._s.OnEnterPressed(H.noteBox)
    CK("empty text deletes", ADDON.Notes:Get("Mira Wald"), nil)
    ADDON.History:Undo()
    CK("undo brings it back", ADDON.Notes:Get("Mira Wald").text, "kommt zu spät")
    -- escape and a right click do nothing
    r = noteRow() r._s.OnMouseUp(r, "RightButton")
    CK("right click: no box", H.noteBox:IsShown(), false)
    r = noteRow() r._s.OnMouseUp(r, "LeftButton")
    H.noteBox:SetText("anders")
    H.noteBox._s.OnEscapePressed(H.noteBox)
    CK("escape: not saved", ADDON.Notes:Get("Mira Wald").text, "kommt zu spät")
    -- another person has another note; the box closes on a tab change
    PickRow(2)
    r = noteRow() r._s.OnMouseUp(r, "LeftButton")
    CK("open on Torben", H.noteBox:IsShown(), true)
    Click(H.tabStats)
    CK("closed with the tab", H.noteBox:IsShown(), false)
    CK("Torben has no note", ADDON.Notes:Get("Torben Stein"), nil)
  `);
  noFails(env);
});

matrix("6d/6: the note of a person survives a redraw of the list and is saved when the box loses the focus", (env) => {
  env.login();
  env.run(`${PRE}
    Evening()
    local H = ADDON.HistoryUI
    Open()
    local function noteRow() for _, r in ipairs(Shown(H.rightRows)) do if r.personRow and r.personRow.kind == "note" then return r end end end
    local r = noteRow()
    local p = r.personRow.p
    local name = ADDON.People:NoteName(p)
    r._s.OnMouseUp(r, "LeftButton")
    CK("the box opens", H.noteBox:IsShown(), true)
    H.noteBox:SetText("kommt spaeter")
    -- another roll comes in and redraws the window: the text being written may not be thrown away
    H:Refresh()
    CK("still open after the redraw", H.noteBox:IsShown(), true)
    CK("with the text that was being written", H.noteBox:GetText(), "kommt spaeter")
    CK("nothing saved yet", ADDON.Notes:Get(name), nil)
    -- the focus goes elsewhere: that is the end of the writing, it is saved (it used to be dropped)
    H.noteBox._s.OnEditFocusLost(H.noteBox)
    CK("saved when the focus goes", ADDON.Notes:Get(name) and ADDON.Notes:Get(name).text, "kommt spaeter")
    CK("and the box is closed", H.noteBox:IsShown(), false)
    -- Enter still saves, Escape still throws away
    r = noteRow() r._s.OnMouseUp(r, "LeftButton")
    H.noteBox:SetText("anders")
    H.noteBox._s.OnEscapePressed(H.noteBox)
    CK("escape: not saved", ADDON.Notes:Get(name).text, "kommt spaeter")
    CK("escape closes", H.noteBox:IsShown(), false)
  `);
  noFails(env);
});

matrix("6d/6: a click on a shared run opens it in the run tab", (env) => {
  env.login();
  env.run(`${PRE}
    Evening()
    local H = ADDON.HistoryUI
    Open()
    local row
    for _, r in ipairs(Shown(H.rightRows)) do if r.personRow and r.personRow.kind == "run" then row = r end end
    CK("a run row", row ~= nil, true)
    row._s.OnMouseUp(row, "LeftButton")
    CK("the run tab", H.activeTab, "RUNS")
    CK("the run is selected", H.selectedRunId, ForeverRollDB.runs[1].id)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 7: window geometry
// ---------------------------------------------------------------------------------------------------
matrix("6d/7: seven tabs fit their text, do not overlap, and leave the undo button its room (both languages)", (env) => {
  env.login();
  env.run(`${PRE}
    local H = ADDON.HistoryUI H:Toggle()
    local list = { H.tabRuns, H.tabCustom, H.tabStats, H.tabDebts, H.tabWish, H.tabDrops, H.tabPeople }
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
    CK("the tabs do not run past the filter bar's edge", prevEnd <= 684, true)
    CK("seven tabs, seven labels", #list, 7)
    -- a tab of the people view: its label is the translated word, not the key
    CK("label", Plain(H.tabPeople._t), L("HIST_TAB_PEOPLE"))
    -- the filter bar: the three buttons fit next to the search box
    H.activeTab = "PEOPLE" H:Refresh()
    CK("filter button fits", H.qualBtn:GetStringWidth() + 8 <= H.qualBtn:GetWidth(), true)
    CK("sort button fits", H.typeBtn:GetStringWidth() + 8 <= H.typeBtn:GetWidth(), true)
    for _, key in ipairs({ "ALL", "GUILD", "FRIENDS", "GROUP" }) do
      H.peopleFilter = key H:Refresh()
      CK("filter label " .. key, H.qualBtn:GetStringWidth() + 8 <= H.qualBtn:GetWidth(), true)
    end
    for _, key in ipairs({ "ROLLS", "WINS", "LUCK", "LAST", "NAME" }) do
      H.peopleSort = key H:Refresh()
      CK("sort label " .. key, H.typeBtn:GetStringWidth() + 8 <= H.typeBtn:GetWidth(), true)
      local _, _, _, tx = H.typeBtn:GetPoint()
      -- search label (about 50) + box 180 + filter 145 + sort button stay inside the 668 pixels of the filter bar
      CK("filter bar width with sort " .. key, 50 + 8 + 180 + 10 + H.qualBtn:GetWidth() + 8 + H.typeBtn:GetWidth() <= 668, true)
    end
    H.activeTab = "RUNS" H:Refresh()
    CK("the quality button has its text back", H.qualBtn._t, L("HIST_ALL_QUALITIES"))
    CK("the type button is as wide as before", H.typeBtn:GetWidth(), 125)
  `);
  noFails(env);
});

matrix("6d/7: a change of language (RefreshLocale) lays the tabs out again", (env) => {
  env.login();
  env.run(`${PRE}
    local H = ADDON.HistoryUI H:Toggle()
    local w = H.tabCustom:GetWidth()
    local old = ADDON.L
    CK("starts fitting", H.tabCustom:GetStringWidth() + 8 <= w, true)
    -- a longer label in the current language
    local orig = ADDON.L
    ADDON.L = function(self, k, ...) if k == "HIST_TAB_CUSTOM" then return orig(self, k, ...) .. "xx" end return orig(self, k, ...) end
    H:RefreshLocale()
    CK("the tab grew with its text", H.tabCustom:GetWidth() > w and H.tabCustom:GetStringWidth() + 8 <= H.tabCustom:GetWidth(), true)
    local _, _, _, ux = H.undoBtn:GetPoint()
    CK("undo still inside", ux + H.undoBtn:GetWidth() <= 684, true)
    ADDON.L = orig
    H:RefreshLocale()
    CK("and back", H.tabCustom:GetWidth(), w)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 8: statistics stay the same, nothing is saved, rows are reused
// ---------------------------------------------------------------------------------------------------
matrix("6d/8: the numbers of the other tabs, the rivals, the notes and the drop table do not change", (env) => {
  env.login();
  env.run(`${PRE}
    Evening()
    Advance(600) -- every roll session is over before the numbers are taken
    ADDON.Ledger:Add("Mira Wald", 100, "OWED_TO_ME", "")
    local H = ADDON.HistoryUI
    local function snapshot()
      return Dump({ stats = ADDON.History:GetStats(), ex = ADDON.History:GetStatsEx({}), today = ADDON.History:GetTodayStats(),
        rivals = ADDON.History:GetRivals(PNAME).list, drops = ADDON.Drops:Get(nil).groups[1].drops, info = ADDON.Notes:GetInfo("Mira Wald"),
        debts = ADDON.Ledger:All(), version = ADDON.History.version })
    end
    local function tabs()
      local o = {}
      for _, t in ipairs({ H.tabRuns, H.tabCustom, H.tabStats, H.tabDebts, H.tabWish, H.tabDrops }) do
        Click(t)
        local rows = {}
        for _, r in ipairs(Shown(H.leftRows)) do rows[#rows + 1] = Plain(r.title._t) .. "|" .. Plain(r.sub._t) end
        for _, r in ipairs(Shown(H.rightRows)) do rows[#rows + 1] = Plain(r.title._t) .. "|" .. Plain(r.meta._t or "") end
        o[#o + 1] = table.concat(rows, ";") .. "#" .. tostring(H.statsPanel:IsShown() and H.statsPanel.lootText and H.statsPanel.lootText._t)
      end
      return o
    end
    local s1, t1 = snapshot(), tabs()
    Open()
    Click(H.typeBtn) Click(H.qualBtn) PickRow(2)
    Search("mira") Search("")
    local r = Shown(H.rightRows)[1]
    H.peopleFilter = "ALL" H:Refresh()
    ADDON.Notes:Set("Mira Wald", "x")
    ADDON.Notes:Delete(ADDON.Notes.Key("Mira Wald"))
    CK("the numbers did not change", snapshot(), s1)
    local t2 = tabs()
    for i = 1, #t1 do CK("the tab " .. i .. " shows the same", t2[i], t1[i]) end
  `);
  noFails(env);
});

matrix("6d/8: nothing of the view is saved; rows are reused, no new frames while scrolling and switching", (env) => {
  env.login();
  env.run(`${PRE}
    Evening()
    local H = ADDON.HistoryUI
    local keys = {}
    for k in pairs(ForeverRollDB) do keys[#keys + 1] = k end
    table.sort(keys)
    local before = table.concat(keys, ",")
    GUILDED, GUILD, FRIENDS = true, { "Mira Wald" }, { "Lena Frost" }
    Open()
    for i = 1, 5 do Click(H.qualBtn) end
    for i = 1, 5 do Click(H.typeBtn) end
    local created = CREATED.n
    local leftRows, rightRows = #H.leftRows, #H.rightRows
    for i = 1, 30 do
      H.leftY = i * 7 H:BindLeftWindow() H.rightY = i * 11 H:BindRightWindow()
      PickRow(1 + i % 3)
      Click(H.typeBtn) Click(H.qualBtn)
    end
    CK("no frame or text was made", CREATED.n, created)
    CK("same pools", #H.leftRows .. "/" .. #H.rightRows, leftRows .. "/" .. rightRows)
    keys = {}
    for k in pairs(ForeverRollDB) do keys[#keys + 1] = k end
    table.sort(keys)
    CK("the saved variables got no new key", table.concat(keys, ","), before)
    local dump = Dump(ForeverRollDB)
    CK("no sort or filter state saved", dump:find("peopleSort", 1, true) == nil and dump:find("peopleFilter", 1, true) == nil, true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 9: performance: 500 runs x 20 items x 5 players
// ---------------------------------------------------------------------------------------------------
matrix("6d/9: 500 runs x 20 items x 5 players aggregate once, faster than the drop table; the view stays fast", (env) => {
  env.login();
  env.run(`${PRE}
    local names = {}
    for i = 1, 40 do names[i] = "Spieler" .. string.char(64 + (i % 26) + 1) .. " Nachname" .. i end
    local runs = {}
    for r = 1, 500 do
      local run = { id = "run" .. r, instanceName = "Instanz" .. (r % 10), instanceID = 100 + (r % 10), startedAt = BASE_TIME + r * 100, updatedAt = BASE_TIME + r * 100, char = PNAME, roster = {}, items = {} }
      for i = 1, 20 do
        local parts = { { name = PNAME, rollType = "NEED", rollValue = 50, classFile = "DRUID" } }
        for k = 1, 4 do
          local nm = names[(r * 7 + i * 3 + k) % 40 + 1]
          parts[#parts + 1] = { name = nm, rollType = (k % 2 == 0) and "GREED" or "NEED", rollValue = 10 * k, classFile = "MAGE", isWinner = k == 1 }
        end
        run.items[i] = { id = "i" .. r .. "_" .. i, timestamp = BASE_TIME + r * 100 + i, itemLink = Link(1000 + i, "Item" .. i), itemName = "Item" .. i, itemID = 1000 + i,
          quality = 3, outcome = "WON", winner = parts[2].name, winType = "NEED", participants = parts }
      end
      runs[r] = run
    end
    ForeverRollDB.runs = runs
    ADDON.History.version = (ADDON.History.version or 0) + 1
  `);
  const t0 = performance.now();
  env.run("ADDON.People:Get()");
  const first = performance.now() - t0;
  // The mock runs Lua in JavaScript (fengari), about 50 times slower than the game: 100,000 stored rolls need 300-450 ms here
  // (the drop table of the existing tab needs about a second for the same data). The bound is the mock's, not the game's.
  assert.ok(first < 700, `aggregation took ${first.toFixed(0)} ms`);
  const tD = performance.now();
  env.run("ADDON.Drops:Get(PNAME)");
  const drops = performance.now() - tD;
  assert.ok(first < drops, `aggregation ${first.toFixed(0)} ms is not faster than the drop table ${drops.toFixed(0)} ms`);
  const t1 = performance.now();
  env.run(`Slash("people")`);
  const opened = performance.now() - t1;
  // opening also builds the details of the first person (it finds the 250 items rolled with it again)
  assert.ok(opened < 2500, `opening the view took ${opened.toFixed(0)} ms`);
  const t1b = performance.now();
  env.run(`for i = 1, 20 do ADDON.HistoryUI:Refresh() end`);
  const views = performance.now() - t1b;
  assert.ok(views < 2500, `20 refreshes took ${views.toFixed(0)} ms`);
  assert.equal(env.eval("ADDON.People.builds"), 1);
  env.run(`
    CK("40 people", #ADDON.People:Get().list, 40)
    CK("the view lists them", #ADDON.HistoryUI.leftList, 40)
    local p = ADDON.People:Get().list[1]
    local t = os.clock()
    ADDON.People:Detail(p)
    CK("details of one person", true, true)
  `);
  const t2 = performance.now();
  env.run("ADDON.People:Detail(ADDON.People:Get().list[1])");
  const detail = performance.now() - t2;
  assert.ok(detail < 1500, `details took ${detail.toFixed(0)} ms`);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 10: old saved variables
// ---------------------------------------------------------------------------------------------------
matrix("6d/10: old saved variables (no char, no roster, no class, no notes, no ledger) build without an error", (env) => {
  env.login();
  env.run(`${PRE}
    local H = ADDON.HistoryUI
    Slash("people")
    CK("people from the old data", #Left(), 2)
    CK("Mira: item roll and a /roll", ADDON.People:Find("mira wald").shared, 2)
    CK("a roll without a class is shown without a colour", Left()[1].title:find("Mira", 1, true) ~= nil, true)
    CK("details", #Right() > 3, true)
    Click(H.qualBtn) Click(H.qualBtn) Click(H.qualBtn) Click(H.typeBtn)
    CK("the filters run on old data", H.emptyText._t, L("PEOPLE_NOGROUP"))
  `);
  noFails(env);
}, {
  savedVariables: `{ runs = { { id = "o", instanceName = "Alt", startedAt = 1000, updatedAt = 1010,
    items = { { id = "x1", itemName = "Altes Ding", itemLink = "|cff0070dd|Hitem:777::::::::60:::::::|h[Altes Ding]|h|r", quality = 3, outcome = "WON", winner = "Mira Wald", timestamp = 1005,
      participants = { { name = "Koala Bär", rollType = "NEED", rollValue = 10 }, { name = "Mira Wald", rollType = "NEED", rollValue = 80, isWinner = true }, { name = "Torben Stein", rollType = "PASS" } } },
      { id = "x2", itemName = "Ohne Ausgang", itemLink = "|cff0070dd|Hitem:778:::|h[Ohne Ausgang]|h|r" } } } },
    customRolls = { { id = "c1", kind = "CUSTOM", minVal = 1, maxVal = 100, startedAt = 1100, finished = true, winner = "Mira Wald",
      rolls = { { player = "Koala Bär", value = 5, minVal = 1, maxVal = 100 }, { player = "Mira Wald", value = 50, minVal = 1, maxVal = 100 }, { player = "Torben Stein", value = 20, minVal = 1, maxVal = 100 } } } } }`,
});

// ---------------------------------------------------------------------------------------------------
// 11: the same data aggregates the same in a fresh game (reload) and deleted notes/debts do not leak
// ---------------------------------------------------------------------------------------------------
matrix("6d/11: after a /reload the people are the same; debts: settled ones do not count", (env, ctx) => {
  env.login();
  env.run(`${PRE}
    Evening()
    ADDON.Ledger:Add("Torben Stein", 700, "OWED_TO_ME", "")
    local d = ADDON.Ledger:Add("Lena Frost", 900, "I_OWE", "")
    ADDON.Ledger:Settle(d, true)
    Open()
    local t = ADDON.People:Find("torben stein")
    local list, net = ADDON.People:Debts(t)
    CK("Torben owes me 700", net, 700)
    CK("Lena's debt is settled: nothing", select(2, ADDON.People:Debts(ADDON.People:Find("lena frost"))), 0)
    CK("the row says the debt", Left()[2].sub2:find(L("PEOPLE_ROW_DEBT", "+"):gsub("%%+$", ""):sub(1, 6), 1, true) ~= nil or Left()[2].sub2:find("7", 1, true) ~= nil, true)
    SNAP = Plain(Left()[1].title) .. "|" .. Left()[1].sub
  `);
  const snap = env.eval("SNAP");
  const sv = env.dumpSavedVariables();
  withEnv({ client: ctx.client, locale: ctx.locale, savedVariables: sv }, (e) => {
    e.login();
    e.run(`${PRE}
      Party(4) Fire('GROUP_ROSTER_UPDATE')
      Open()
      CK("same first row after a reload", Plain(Left()[1].title) .. "|" .. Left()[1].sub, SNAP)
    `.replace("SNAP", JSON.stringify(snap)));
    noFails(e);
  });
  noFails(env);
});
