// ForeverRoll package 5b, part 2: C11 the award list and the master looter's help.
// Everything runs through the real flow: slash command, chat lines, loot window events (MockMasterLoot), clicks on the
// card's button and on our confirmation. The master loot functions of the mock are installed on demand.
import assert from "node:assert/strict";
import test from "node:test";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { matrix, withEnv, skip } from "./helpers/matrix.mjs";
import { parseForeverRollLua } from "../js/lootParser.js";
import { computeStats, computeDrops } from "../js/lootStats.js";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);
const ADDON_DIR = process.env.FR_ADDON_DIR || path.join(path.dirname(fileURLToPath(import.meta.url)), "../../addon/ForeverRoll");
const NEW_FEATURE = fs.existsSync(path.join(ADDON_DIR, "MasterLoot.lua"));

const PRE = `
  function Raid(arg) SlashCmdList.FOREVERROLL("raid " .. arg) end
  function RS() return ADDON.RaidRoll.active end
  function RCard(s) for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session == (s or RS()) then return c end end end
  function Plain(t) return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|c[n]?[%w_]*:", ""):gsub("|r", "")) end
  function Has(text, sub) return tostring(text):find(sub, 1, true) ~= nil end
  function Printed(key, ...) return table.concat(PRINTS, "\\n"):find(ADDON:L(key, ...), 1, true) ~= nil end
  function Group(n) Party(n) Fire("GROUP_ROSTER_UPDATE") Advance(100) end
  function Raid40()
    PARTY = {} PARTYCLASS = {}
    for i = 1, 40 do PARTY["raid" .. i] = "Held" .. i .. " Test" PARTYCLASS["raid" .. i] = "WARRIOR" end
    RAID, GROUP = true, 40
    Fire("GROUP_ROSTER_UPDATE") Advance(100)
  end
  NAMES = { PNAME, "Mira Wald", "Torben Stein", "Lena Frost", "Joran Eich" }
  SWORD, RING, AXE = Link(19019, "Donnerzorn"), Link(18000, "Ring"), Link(17000, "Axt")
  function Setup(names) MockMasterLoot() LOOT.leader = true LOOT.names = names or NAMES end
  function Round(link, winner, value, extra)
    Raid(link .. " 10") Roll(winner, value or 90)
    if extra then extra() end
    Advance(11) return RS()
  end
  function GBtn() return RCard().giveBtn end
  function GClick() local b = GBtn() Advance(0.3) b._s.OnClick(b) end
  function Dlg() return _G.ForeverRollAwardConfirm end
  function DShown() local d = Dlg() return d ~= nil and d:IsShown() end
  function Yes() local d = Dlg() d.yes._s.OnClick(d.yes) end
  function No() local d = Dlg() d.no._s.OnClick(d.no) end
  function Awards() local o = {} for _, cr in ipairs(ForeverRollDB.customRolls) do if cr.kind == "AWARD" then o[#o + 1] = cr end end return o end
  function ML() return ADDON.MasterLoot end
`;

// ---------------------------------------------------------------------------------------------------
// 1: the whole way: winner -> list entry -> button -> confirmation -> one GiveMasterLoot -> given
// ---------------------------------------------------------------------------------------------------
matrix("C11/1: raid roll winner: entry on the list, button, our confirmation, exactly one GiveMasterLoot, outcome from the game", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4) Setup() LootOpen({ RING, SWORD }) -- the sword is the second slot
    local s = Round(SWORD, "Mira Wald", 90)
    CK("winner", s.winner, "Mira Wald")
    local a = Awards()
    CK("one entry", #a, 1)
    CK("item", a[1].itemLink, SWORD) CK("winner on the entry", a[1].winner, "Mira Wald")
    CK("roll and spec", a[1].rollValue == 90 and a[1].spec == "MAIN", true)
    CK("not given yet", a[1].state, "OPEN")
    CK("a time", type(a[1].startedAt), "number")
    CK("it came from the raid round", a[1].raidId, s.id)
    local b = GBtn()
    CK("button shown", b:IsShown(), true) CK("button enabled", b:IsEnabled(), true)
    CK("button names the winner", Has(b.text._t, "Mira Wald"), true)
    CK("nothing given by itself", #LOOT.gives, 0)
    CK("no dialog yet", Dlg() == nil or not DShown(), true)
    CK("nothing sent to the chat", #SENT_LINES, 0)

    GClick()
    CK("our dialog", DShown(), true)
    CK("the dialog names the item", Has(Dlg().text._t, SWORD), true)
    CK("and the full name", Has(Dlg().text._t, "Mira Wald"), true)
    CK("still nothing given", #LOOT.gives, 0)
    CK("a second click on the card opens nothing more", (function() GClick() return #LOOT.gives end)(), 0)
    Yes() Yes() -- a double click on "Give"
    CK("exactly one call", #LOOT.gives, 1)
    CK("the slot found now (2)", LOOT.gives[1].slot, 2)
    CK("the right candidate", LOOT.gives[1].name, "Mira Wald")
    CK("index of Mira in the candidate list", LOOT.gives[1].index, 2)
    CK("the sword was the item", LOOT.gives[1].link, SWORD)
    CK("given", a[1].state, "GIVEN")
    CK("with a time", type(a[1].givenAt), "number")
    CK("button: done", GBtn():IsEnabled(), false)
    CK("a click on a done button gives nothing", (function() GClick() return #LOOT.gives end)(), 1)
    CK("reported", Printed("ML_GIVEN", SWORD, "Mira Wald"), true)
    CK("still nothing in the chat", #SENT_LINES, 0)
    CK("the result button of the card posts exactly one message", (function()
      local c = RCard() Advance(0.3) c.duelBtn._s.OnClick(c.duelBtn) c.duelBtn._s.OnClick(c.duelBtn) return #SENT_LINES end)(), 1)
  `);
  noFails(env);
}, {});

// ---------------------------------------------------------------------------------------------------
// 2: cancel: Escape, "Cancel", a closing loot window
// ---------------------------------------------------------------------------------------------------
matrix("C11/2: Escape, Cancel and a closing loot window give nothing; the entry stays open", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4) Setup() LootOpen({ SWORD })
    Round(SWORD, "Mira Wald", 90) local a = Awards()[1]
    GClick() Dlg():Hide() -- Escape
    CK("escape: nothing given", #LOOT.gives, 0)
    CK("escape: reported", Printed("ML_CANCELLED"), true)
    CK("escape: entry open", a.state, "OPEN")
    CK("escape: button usable again", GBtn():IsEnabled(), true)
    GClick() No()
    CK("cancel: nothing given", #LOOT.gives, 0) CK("cancel: dialog gone", DShown(), false)
    GClick() LootShut()
    CK("window closed: dialog gone", DShown(), false)
    CK("window closed: nothing given", #LOOT.gives, 0)
    CK("button off at once", GBtn():IsEnabled(), false)
    CK("with its reason", Has(GBtn().text._t, ADDON:L("ML_BTN_CLOSED")), true)
    PRINTS = {} GClick()
    CK("a click on it: no dialog", DShown(), false)
    CK("a click on it: says why", Printed("ML_REFUSED", ADDON:L("ML_BTN_CLOSED")), true)
    -- the confirmation is stale: a late "Give" (the dialog was shown, then the window shut and opened again) gives nothing
    LootOpen({ SWORD }) GClick() LootShut() LootOpen({ RING }) Yes()
    CK("late Yes after another window: nothing given", #LOOT.gives, 0)
    CK("window with another item: no item", Has(GBtn().text._t, ADDON:L("ML_BTN_NOITEM")), true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 3: slots move, two identical items
// ---------------------------------------------------------------------------------------------------
matrix("C11/3: the slot is looked up at the click and at \"Give\" (never remembered); two identical items: the first, and it says so", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4) Setup() LootOpen({ RING, AXE, SWORD })
    Round(SWORD, "Torben Stein", 70) local a = Awards()[1]
    GClick()
    -- somebody else's item leaves slot 1 and the window shifts up before "Give"
    LOOT.slots = { { link = AXE }, { link = SWORD } } Fire("LOOT_SLOT_CHANGED", 1)
    Yes()
    CK("one call", #LOOT.gives, 1)
    CK("the slot of NOW", LOOT.gives[1].slot, 2)
    CK("the sword", LOOT.gives[1].link, SWORD)
    CK("Torben", LOOT.gives[1].name, "Torben Stein")
  `);
  env.run(`${PRE}
    LOOT.gives = {} Raid("stop")
    LootOpen({ SWORD, RING, SWORD, SWORD })
    Round(SWORD, "Mira Wald", 90) local b = Awards()[1]
    GClick()
    CK("the dialog says there are several", Has(Dlg().text._t, ADDON:L("ML_CONFIRM_MULTI", 3)), true)
    Yes()
    CK("the first slot", LOOT.gives[1].slot, 1)
    CK("one call", #LOOT.gives, 1)
    CK("the other two are still there", (function() local n = 0 for _, s in ipairs(LOOT.slots) do if s.link == SWORD then n = n + 1 end end return n end)(), 2)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 4: candidates, group
// ---------------------------------------------------------------------------------------------------
matrix("C11/4: the winner must be a candidate of the slot and in the group; otherwise the button is off with a reason", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4) Setup({ PNAME, "Torben Stein", "Lena Frost" }) LootOpen({ SWORD })
    Round(SWORD, "Mira Wald", 90)
    CK("not a candidate: button off", GBtn():IsEnabled(), false)
    CK("reason", Has(GBtn().text._t, ADDON:L("ML_BTN_NOCAND")), true)
    PRINTS = {} GClick()
    CK("no dialog", DShown(), false) CK("no give", #LOOT.gives, 0) CK("said why", Printed("ML_REFUSED", ADDON:L("ML_BTN_NOCAND")), true)
    LOOT.names = NAMES Fire("UPDATE_MASTER_LOOT_LIST")
    CK("now a candidate: on", GBtn():IsEnabled(), true)
    GClick()
    -- the candidate list changes while the question is open: nothing is given
    LOOT.names = { PNAME, "Torben Stein" } Yes()
    CK("candidate gone before Give: nothing given", #LOOT.gives, 0)
    CK("and said", Printed("ML_REFUSED", ADDON:L("ML_BTN_NOCAND")), true)
    LOOT.names = NAMES Fire("UPDATE_MASTER_LOOT_LIST")
    -- the winner leaves the group
    PARTY.party1 = nil GROUP = 4 Fire("GROUP_ROSTER_UPDATE")
    CK("left: off", GBtn():IsEnabled(), false)
    CK("left: reason", Has(GBtn().text._t, ADDON:L("ML_BTN_LEFT")), true)
    GClick() CK("left: no give", #LOOT.gives, 0)
    -- the list: not given
    CK("the entry is still open, not given", Awards()[1].state, "OPEN")
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 5: errors after the call
// ---------------------------------------------------------------------------------------------------
matrix("C11/5: errors after GiveMasterLoot (too far, full bags, no answer, unclear) are shown and listed as not given; a retry is one more call", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4) Setup() LootOpen({ SWORD })
    Round(SWORD, "Mira Wald", 90) local a = Awards()[1]
    LOOT.mode = "error" PRINTS = {}
    GClick() Yes()
    CK("one call", #LOOT.gives, 1)
    -- review: an error message decides only when the item is still in its slot a moment later (it may be about something else)
    Advance(1.5)
    CK("failed at once", a.state, "FAILED")
    CK("with the message of the game", a.reason, "ERROR:" .. LOOT.error)
    CK("reported", Printed("ML_FAILED", SWORD, "Mira Wald", ADDON:L("ML_WHY_ERROR", LOOT.error)), true)
    CK("the list says not given", Has(ML().StateText(a), ADDON:L("ML_ST_FAILED")), true)
    CK("the item is still in the window", LOOT.slots[1].link, SWORD)
    CK("button back", GBtn():IsEnabled(), true)
    Advance(10) CK("a late timer changes nothing", a.state, "FAILED") CK("still one call", #LOOT.gives, 1)

    LOOT.mode = "silent" GClick() Yes()
    CK("silent: pending", a.state, "PENDING")
    CK("while pending the button is off", GBtn():IsEnabled(), false)
    CK("while pending a click does nothing", (function() GClick() return #LOOT.gives end)(), 2)
    CK("and a pending entry cannot be deleted", ADDON.History:DeleteAward(a), false)
    Advance(6)
    CK("silent: no answer -> not given", a.state, "FAILED")
    CK("reason: timeout", a.reason, "TIMEOUT")

    LOOT.mode = "silent" GClick() Yes() LOOT.slots[1].link = nil Advance(6) -- gone without any event
    CK("gone without a sign: not confirmed, not claimed", a.state, "FAILED")
    CK("reason: unclear", a.reason, "UNCLEAR")

    -- and a good retry
    LootOpen({ SWORD }) LOOT.mode = "ok" GClick() Yes()
    CK("the retry: a fourth call", #LOOT.gives, 4)
    CK("given", a.state, "GIVEN") CK("no reason left", a.reason, nil)
    Advance(10) CK("a late timer changes nothing", a.state, "GIVEN")
    CK("one entry only", #Awards(), 1)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 6: name twins
// ---------------------------------------------------------------------------------------------------
matrix("C11/6: players with the same first name are never mixed up (Forever: same first name, Era: same name on two realms)", (env, { client }) => {
  env.login();
  if (client === "forever") {
    env.run(`${PRE}
      PARTY = { party1 = "Mira Wald", party2 = "Mira Frost" } PARTYCLASS = { party1 = "MAGE", party2 = "PRIEST" } GROUP = 3
      Fire("GROUP_ROSTER_UPDATE") Advance(100)
      Setup({ PNAME, "Mira Wald", "Mira Frost" }) LootOpen({ SWORD })
      Round(SWORD, "Mira Frost", 90)
      CK("button names the full name", Has(GBtn().text._t, "Mira Frost"), true)
      GClick() CK("dialog: full name", Has(Dlg().text._t, "Mira Frost"), true) Yes()
      CK("the right Mira", LOOT.gives[1].name, "Mira Frost")
      CK("and her index", LOOT.gives[1].index, 3)
    `);
  } else {
    env.run(`${PRE}
      PARTY = { party1 = "Mira", party2 = "Mira" } PARTYCLASS = { party1 = "MAGE", party2 = "PRIEST" } GROUP = 3
      local old = UnitName UnitName = function(u) if u == "party1" then return "Mira", "Razorfen" end return old(u) end
      Fire("GROUP_ROSTER_UPDATE") Advance(100)
      Setup({ PNAME, "Mira", "Mira-Razorfen" }) LootOpen({ SWORD })
      Round(SWORD, "Mira-Razorfen", 90)
      CK("the winner is the Razorfen one", RS().winnerKey, "mira-razorfen")
      CK("button names the realm", Has(GBtn().text._t, "Mira-Razorfen"), true)
      GClick() CK("dialog names the realm", Has(Dlg().text._t, "Mira-Razorfen"), true) Yes()
      CK("the right Mira", LOOT.gives[1].name, "Mira-Razorfen")
      CK("and her index", LOOT.gives[1].index, 3)
      -- only the other one is a candidate: the Razorfen winner is NOT replaced by her
      LOOT.gives = {} LOOT.names = { PNAME, "Mira" } LootOpen({ SWORD })
      CK("not a candidate", GBtn():IsEnabled(), false)
      GClick() CK("nothing given", #LOOT.gives, 0)
    `);
  }
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 7: switches, clients, roles
// ---------------------------------------------------------------------------------------------------
matrix("C11/7: option off, not master looter, other loot method, client without master loot functions", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4) Setup() LootOpen({ SWORD })
    ADDON:GetConfig().masterLootHelp = false
    Round(SWORD, "Mira Wald", 90)
    CK("option off: no entry", #Awards(), 0)
    CK("option off: no button", GBtn():IsShown(), false)
    ADDON:GetConfig().masterLootHelp = true
    Raid("stop")
    LOOT.master = false
    Round(SWORD, "Mira Wald", 90)
    CK("leader but not master looter: the list still gets its entry", #Awards(), 1)
    CK("no button for a non master looter", GBtn():IsShown(), false)
    LOOT.master = true LOOT.method = 1
    Round(SWORD, "Mira Wald", 90)
    CK("round robin: no button", GBtn():IsShown(), false)
    CK("round robin as leader: the list notes it", #Awards(), 2)
    LOOT.method = 2 LOOT.leader = false LOOT.master = false
    Round(SWORD, "Mira Wald", 90)
    CK("neither leader nor master: no new entry", #Awards(), 2)
  `);
  noFails(env);
  env.run(`ADDON:GetConfig().masterLootHelp = true`);
});

matrix("C11/7b: a client without master loot functions: the list works, the card has no button, nothing breaks", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    UnitIsGroupLeader = function() return true end
    CK("no GiveMasterLoot there", GiveMasterLoot, nil)
    local s = Round(SWORD, "Mira Wald", 90)
    CK("entry", #Awards(), 1) CK("open", Awards()[1].state, "OPEN")
    CK("no button", GBtn():IsShown(), false)
    CK("clicks and events are harmless", pcall(function() ML():OnGiveClick(s) Fire("LOOT_OPENED") Fire("LOOT_CLOSED") end), true)
    CK("no dialog", Dlg() == nil, true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 8: aborted rounds
// ---------------------------------------------------------------------------------------------------
matrix("C11/8: a stopped round, a round nobody joined, a round whose leader left leave no entry and no button", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4) Setup() LootOpen({ SWORD })
    Raid(SWORD .. " 10") Raid("stop")
    CK("stopped without rolls: nothing", #Awards(), 0)
    Raid(SWORD .. " 10") Roll("Mira Wald", 80) Raid("stop")
    CK("stopped with a roll: nothing", #Awards(), 0)
    CK("no button", GBtn():IsShown(), false)
    Raid(SWORD .. " 10") Advance(11)
    CK("nobody rolled: nothing", #Awards(), 0)
    Raid(SWORD .. " 10") Roll("Mira Wald", 80) GROUP = 0 PARTY = {} Fire("GROUP_ROSTER_UPDATE")
    CK("left the group: round ended", RS().endReason, "LEFT")
    CK("left: nothing", #Awards(), 0)
    CK("left: no button", GBtn():IsShown(), false)
    CK("never anything given", #LOOT.gives, 0)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 9: combat, raid of 40
// ---------------------------------------------------------------------------------------------------
matrix("C11/9: combat does not block an award (no protected call: the click is on our own frames); raid of 40", (env) => {
  env.login();
  env.run(`${PRE}
    Raid40() Setup((function() local o = { PNAME } for i = 1, 40 do o[#o + 1] = "Held" .. i .. " Test" end return o end)())
    LootOpen({ RING, SWORD })
    Round(SWORD, "Held37 Test", 99)
    local a = Awards()[1]
    CK("winner from the raid", a.winner, "Held37 Test")
    COMBAT = true Fire("PLAYER_REGEN_DISABLED")
    CK("the button is there in combat", GBtn():IsEnabled(), true)
    GClick() Yes()
    CK("one call", #LOOT.gives, 1)
    CK("slot 2", LOOT.gives[1].slot, 2)
    CK("candidate 38 (the player is 1)", LOOT.gives[1].index, 38)
    CK("candidate name", LOOT.gives[1].name, "Held37 Test")
    CK("given", a.state, "GIVEN")
    COMBAT = false Fire("PLAYER_REGEN_ENABLED")
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 10: /reload
// ---------------------------------------------------------------------------------------------------
matrix("C11/10: the list survives /reload; an award that was on its way becomes \"not given\"; the card is not there any more", (env, { client, locale }) => {
  env.login();
  env.run(`${PRE}
    Group(4) Setup() LootOpen({ SWORD, RING })
    Round(SWORD, "Mira Wald", 90) GClick() Yes()
    Raid("Ring 10") Roll("Torben Stein", 50) Advance(11)
    Raid("stop")
    LootOpen({ RING }) LOOT.mode = "silent" Round(RING, "Lena Frost", 60) GClick() Yes()
    CK("three entries", #Awards(), 3)
    CK("one is pending", Awards()[1].state, "PENDING")
  `);
  const sv = env.dumpSavedVariables();
  withEnv({ client, locale, savedVariables: sv }, (e) => {
    e.login();
    e.run(`${PRE}
      local a = Awards()
      CK("still three", #a, 3)
      CK("the pending one is not given", a[1].state == "FAILED" and a[1].reason == "RELOAD", true)
      CK("the given one is given", a[3].state == "GIVEN" and a[3].winner == "Mira Wald", true)
      CK("roll and item kept", a[3].rollValue == 90 and a[3].itemLink == SWORD and a[3].spec == "MAIN", true)
      CK("the open one", a[2].state, "OPEN")
      CK("no raid round", RS(), nil)
      Group(4)
      PRINTS = {} SlashCmdList.FOREVERROLL("ml")
      CK("/fr ml lists them", #PRINTS, 4)
      local H = ADDON.HistoryUI H.activeTab = "CUSTOM" H:Toggle() H.tabCustom._s.OnClick(H.tabCustom)
      CK("the window opens", H.tabCustom.active, true)
    `);
    noFails(e);
  });
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 11: history window, delete, undo, filter
// ---------------------------------------------------------------------------------------------------
matrix("C11/11: the list is in the roll tab (all, raid filter; not under /roll groups), shows the details, delete and undo", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4) Setup() LootOpen({ SWORD })
    Round(SWORD, "Mira Wald", 90) GClick() Yes()
    local a = Awards()[1]
    local H = ADDON.HistoryUI H.activeTab = "CUSTOM" H:Toggle() H.tabCustom._s.OnClick(H.tabCustom)
    local function Rows(list) local o = {} for _, r in ipairs(list) do if r:IsShown() then o[#o + 1] = r end end return o end
    local function Find() for _, r in ipairs(Rows(H.leftRows)) do if r.cr == a then return r end end end
    H.customKind = "ALL" H:Refresh()
    local row = Find()
    CK("listed under all", row ~= nil, true)
    CK("title: item and winner", Has(Plain(row.title._t), "Donnerzorn") and Has(Plain(row.title._t), "Mira Wald"), true)
    CK("sub: the state", Has(Plain(row.sub._t), ADDON:L("ML_ST_GIVEN")), true)
    row._s.OnClick(row)
    local right = Rows(H.rightRows)
    CK("two lines on the right", #right, 2)
    CK("the roll, the spec", Has(Plain(right[1].title._t), "90") and Has(Plain(right[1].title._t), ADDON:L("RAID_SPEC_MAIN")), true)
    CK("the state", Has(Plain(right[2].title._t), ADDON:L("ML_ST_GIVEN")), true)
    H.customKind = "RAID" H:Refresh() CK("listed under raid", Find() ~= nil, true)
    H.customKind = "CUSTOM" H:Refresh() CK("not under /roll groups", Find(), nil)
    H.customKind = "DEATHROLL" H:Refresh() CK("not under deathrolls", Find(), nil)
    H.customKind = "ALL" H.searchText = "mira" H:Refresh() CK("found by the winner", Find() ~= nil, true)
    H.searchText = "zzz" H:Refresh() CK("not found by something else", Find(), nil)
    H.searchText = "" H:Refresh()

    -- delete with the menu, undo
    local n = #ForeverRollDB.customRolls
    local r2 = Find()
    r2._s.OnMouseUp(r2, "RightButton")
    local b1 = H.menu.buttons[1]
    CK("the menu offers the delete", b1:IsShown() and Has(b1._t or "", ADDON:L("ML_HIST_DELETE")), true)
    PRINTS = {} b1._s.OnClick(b1)
    CK("gone", #ForeverRollDB.customRolls, n - 1) CK("not in the list", Find(), nil)
    CK("said, with the way back", Printed("HIST_DELETED_UNDO"), true)
    PRINTS = {} SlashCmdList.FOREVERROLL("undo")
    CK("back (/fr undo)", #ForeverRollDB.customRolls, n) CK("same entry", Awards()[1] == a, true)
    CK("at the same place", ForeverRollDB.customRolls[1] == a, true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 12: loot lines, drop table, statistics, achievements, web cockpit: nothing counted twice
// ---------------------------------------------------------------------------------------------------
matrix("C11/12: a master loot award is ONE loot line; the award entry changes no number of the drop table, the statistics or the cockpit", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4) Setup() INST = { true, "party", "Todesminen", 36 } Fire("ZONE_CHANGED_NEW_AREA")
    LootOpen({ SWORD })
    function Totals()
      local st = ADDON.History:GetStats()
      local d = ADDON.Drops:Get(nil)
      local n = 0 for _, g in ipairs(d.groups) do n = n + g.drops end
      local run = ADDON.History:GetActiveRun()
      return st.totalItems .. "/" .. n .. "/" .. (run and #run.items or -1)
    end
    function AchSig()
      local o = {} for c, st in pairs(ForeverRollDB.achievements or {}) do for k in pairs(type(st) == "table" and st.got or {}) do o[#o + 1] = c .. "/" .. k end end
      table.sort(o) return #o .. ":" .. table.concat(o, ",")
    end
    local ach0 = AchSig()
    local before = Totals()
    Round(SWORD, "Mira Wald", 90)
    CK("the award entry alone changes no count", Totals(), before)
    GClick() Yes()
    CK("giving alone changes no count", Totals(), before)
    -- the game's loot line for the recipient
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ITEM, "Mira Wald", SWORD))
    local after = Totals()
    CK("one loot line", after, "1/1/1")
    local run = ADDON.History:GetActiveRun()
    CK("the line is a direct loot of Mira", run.items[1].outcome == "DIRECT_LOOT" and run.items[1].winner == "Mira Wald", true)
    Advance(30)
    CK("the achievements are the same with or without the award entry", AchSig(), ach0)
  `);
  // the web cockpit (read only): the same file with and without the award entry gives the same numbers
  const withAward = env.dumpSavedVariables();
  env.run(`for i = #ForeverRollDB.customRolls, 1, -1 do if ForeverRollDB.customRolls[i].kind == "AWARD" then table.remove(ForeverRollDB.customRolls, i) end end`);
  const without = env.dumpSavedVariables();
  const a = parseForeverRollLua(`ForeverRollDB = ${withAward}`).db;
  const b = parseForeverRollLua(`ForeverRollDB = ${without}`).db;
  assert.equal(a.customRolls.filter((c) => c.kind === "AWARD").length, 1, "the cockpit reads the award entry as an entry");
  assert.deepEqual(computeStats(a, { now: 2_000_000 }), computeStats(b, { now: 2_000_000 }));
  assert.deepEqual(computeDrops(a, { now: 2_000_000 }), computeDrops(b, { now: 2_000_000 }));
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 13: a normal loot roll with a winner, as leader / master looter
// ---------------------------------------------------------------------------------------------------
matrix("C11/13: a normal loot roll with a winner is noted once when the player leads; not for a plain member; a deleted note stays deleted", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4) Setup() INST = { true, "party", "Todesminen", 36 } Fire("ZONE_CHANGED_NEW_AREA")
    local r = StartRoll("Axt", { id = 1001 })
    Fire("CANCEL_LOOT_ROLL", r)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(r)))
    Advance(5)
    local a = Awards()
    CK("one entry", #a, 1)
    CK("who and what", a[1].winner == "Mira Wald" and Has(a[1].itemName or "", "Axt"), true)
    CK("decided by the game", a[1].state, "ROLL")
    CK("its source", a[1].source, "ITEM")
    -- late updates of the same roll change the entry, they do not add one
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(r)))
    Advance(5)
    CK("still one", #Awards(), 1)
    CK("a delete stays", ADDON.History:DeleteAward(Awards()[1]), true)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(r)))
    Advance(5)
    CK("no comeback", #Awards(), 0)
    -- not a leader, not a master looter
    LOOT.leader = false LOOT.master = false
    local r2 = StartRoll("Ring", { id = 1002 })
    Fire("CANCEL_LOOT_ROLL", r2)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Torben Stein", ItemLink(r2)))
    Advance(5)
    CK("a plain member keeps no list", #Awards(), 0)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 14: /fr ml, help, option, card
// ---------------------------------------------------------------------------------------------------
matrix("C11/14: /fr ml shows the awards of the session, the help names it, the option is in the config (default on)", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4) Setup() LootOpen({ SWORD })
    PRINTS = {} SlashCmdList.FOREVERROLL("ml")
    CK("empty: said so", Printed("ML_LIST_EMPTY", ML().LIST_HOURS), true)
    Round(SWORD, "Mira Wald", 90) GClick() Yes()
    PRINTS = {} SlashCmdList.FOREVERROLL("ml")
    CK("header", Printed("ML_LIST_HEADER", ML().LIST_HOURS, 1), true)
    CK("the line: item, winner, roll, state", Has(PRINTS[2], SWORD) and Has(PRINTS[2], "Mira Wald") and Has(PRINTS[2], "90") and Has(PRINTS[2], ADDON:L("ML_ST_GIVEN")), true)
    Advance(9 * 3600) PRINTS = {} SlashCmdList.FOREVERROLL("ml")
    CK("old awards are not of this session", Printed("ML_LIST_EMPTY", ML().LIST_HOURS), true)
    PRINTS = {} SlashCmdList.FOREVERROLL("help")
    CK("the help lists /fr ml", Printed("HELP_ML"), true)
    CK("default on", ADDON.DEFAULT_CONFIG and ADDON.DEFAULT_CONFIG.masterLootHelp or ADDON:GetConfig().masterLootHelp, true)
    ADDON.ConfigUI:Initialize()
    local found = false
    for _, c in ipairs(ADDON.ConfigUI.controls) do if c.key == "masterLootHelp" then found = c.labelKey == "CFG_MASTERLOOT" end end
    CK("a checkbox for it", found, true)
  `);
  noFails(env);
});

matrix("C11/15: the button's row on the card: inside the card, apart from the announcement button; a reused card is clean", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4) Setup() LootOpen({ SWORD })
    local s = Round(SWORD, "Mira Wald", 90)
    local c = RCard()
    local g, d = c.giveBtn, c.duelBtn
    CK("both shown", g:IsShown() and d:IsShown(), true)
    CK("inside the card", g:GetLeft() >= c:GetLeft() - 0.01 and g:GetRight() <= c:GetRight() + 0.01 and g:GetBottom() >= c:GetBottom() - 0.01 and g:GetTop() <= c:GetTop() + 0.01, true)
    CK("not over the announcement button", g:GetBottom() >= d:GetTop() - 0.01 or g:GetTop() <= d:GetBottom() + 0.01, true)
    ADDON.RollStageUI:ReleaseCard(c)
    CK("released: hidden", g:IsShown(), false) CK("released: enabled again", g:IsEnabled(), true) CK("released: no text", g.text._t, "")
    ADDON.RollStageUI.condensed = true
    LootShut() LootOpen({ SWORD }) ADDON.RollStageUI:RestoreLastCard()
    ADDON.RollStageUI.condensed = false
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 16: where the calls are: static look at the sources
// ---------------------------------------------------------------------------------------------------
const code = (file) =>
  fs
    .readFileSync(path.join(ADDON_DIR, file), "utf8")
    .split(/\r?\n/)
    .map((l) => l.replace(/--.*$/, ""))
    .join("\n");
const ALL = fs.readdirSync(ADDON_DIR).filter((f) => f.endsWith(".lua"));
const count = (re) => {
  const hits = {};
  for (const f of ALL) {
    const n = (code(f).match(re) || []).length;
    if (n) hits[f] = n;
  }
  return hits;
};

test("C11/16: exactly one GiveMasterLoot, one RollOnLoot, one RandomRoll; the chat is written by GroupChat only", { skip: skip || !NEW_FEATURE }, () => {
  assert.deepEqual(count(/pcall\(\s*GiveMasterLoot|[^.\w"]GiveMasterLoot\s*\(/g), { "MasterLoot.lua": 1 });
  assert.deepEqual(count(/[^.\w]RollOnLoot\s*\(/g), { "RollEngine.lua": 1 });
  assert.deepEqual(count(/[^.\w]RandomRoll\s*\(/g), { "RollEngine.lua": 1 });
  const chat = count(/SendChatMessage/g);
  assert.deepEqual(Object.keys(chat), ["GroupChat.lua"], JSON.stringify(chat));
  assert.ok(!/GroupChat/.test(code("MasterLoot.lua")), "the award code does not write to the chat");
  assert.ok(!/OnUpdate/.test(code("MasterLoot.lua")), "no OnUpdate in the new module");
  const toc = fs.readFileSync(path.join(ADDON_DIR, "ForeverRoll.toc"), "utf8");
  assert.ok(/^MasterLoot\.lua\s*$/m.test(toc), "in the .toc");
  assert.ok(toc.indexOf("MasterLoot.lua") > toc.indexOf("RaidRoll.lua"));
});

test("C11/17: DE and EN have the same keys for the new texts", { skip: skip || !NEW_FEATURE }, () => {
  const src = fs.readFileSync(path.join(ADDON_DIR, "Locales.lua"), "utf8");
  const keys = [...src.matchAll(/^\s+((?:ML_|CFG_MASTERLOOT|HELP_ML)[A-Z0-9_]*) = "/gm)].map((m) => m[1]);
  const seen = new Map();
  for (const k of keys) seen.set(k, (seen.get(k) || 0) + 1);
  assert.ok(seen.size > 30);
  for (const [k, n] of seen) assert.equal(n, 2, `${k} once per language`);
});
