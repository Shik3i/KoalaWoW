// Review of package 5b, part 2 (C11): cases the package tests did not reach.
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

const PRE = `
  function Raid(arg) SlashCmdList.FOREVERROLL("raid " .. arg) end
  function RS() return ADDON.RaidRoll.active end
  function RCard(s) for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session == (s or RS()) then return c end end end
  function Group(n) Party(n) Fire("GROUP_ROSTER_UPDATE") Advance(100) end
  NAMES = { PNAME, "Mira Wald", "Torben Stein", "Lena Frost", "Joran Eich" }
  SWORD = Link(19019, "Donnerzorn")
  function Setup() MockMasterLoot() LOOT.leader = true LOOT.names = NAMES end
  function Round(link, winner, value) Raid(link .. " 10") Roll(winner, value or 90) Advance(11) return RS() end
  function GBtn() return RCard().giveBtn end
  function GClick() local b = GBtn() Advance(0.3) b._s.OnClick(b) end
  function Yes() local d = _G.ForeverRollAwardConfirm d.yes._s.OnClick(d.yes) end
  function Awards() local o = {} for _, cr in ipairs(ForeverRollDB.customRolls) do if cr.kind == "AWARD" then o[#o + 1] = cr end end return o end
`;

// An error message of the game during an award need not be about the award (a spell, the bags, anything). When the slot
// is emptied right after, the item went out: the list must say "given", and with a second identical item in the window
// the button must not offer that item to the same winner again (a give cannot be taken back).
matrix("Review C11: an unrelated error message while an award is on its way does not turn a given item into \"not given\"", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4) Setup() LootOpen({ SWORD, SWORD })
    local s = Round(SWORD, "Mira Wald", 90) local a = Awards()[1]
    LOOT.mode = "silent" GClick() Yes()
    CK("one call", #LOOT.gives, 1)
    CK("on its way", a.state, "PENDING")
    Fire("UI_ERROR_MESSAGE", 51, "Not enough mana")
    LootClear(1) -- the server answers: the sword of slot 1 went out
    CK("given", a.state, "GIVEN")
    Advance(10) CK("stays given", a.state, "GIVEN")
    CK("no second offer for the same round", GBtn():IsEnabled(), false)
    GClick() local d = _G.ForeverRollAwardConfirm if d and d:IsShown() then Yes() end
    CK("never a second give", #LOOT.gives, 1)
  `);
  noFails(env);
});

matrix("Review C11: a real error message still ends the award as not given, shortly after", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4) Setup() LootOpen({ SWORD })
    Round(SWORD, "Mira Wald", 90) local a = Awards()[1]
    LOOT.mode = "error" GClick() Yes()
    Advance(1.5)
    CK("not given", a.state, "FAILED")
    CK("with the message of the game", a.reason, "ERROR:" .. LOOT.error)
    CK("button back", GBtn():IsEnabled(), true)
  `);
  noFails(env);
});

// Every leader of a dungeon group with group loot would get an award entry for every won item. The entries share the
// limit of the /roll tab (maxCustomRolls) with Deathrolls and /roll groups and push them out, and they only repeat what the
// item history already holds. Under group loot the game hands out the items: nothing is awarded by anybody.
matrix("Review C11: a party leader under group loot keeps no award entries for normal loot rolls", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4) Setup() LOOT.method = 3 LOOT.master = false LOOT.leader = true
    CK("the leader", UnitIsGroupLeader("player"), true)
    INST = { true, "party", "Todesminen", 36 } Fire("ZONE_CHANGED_NEW_AREA")
    local r = StartRoll("Axt", { id = 1001 })
    Fire("CANCEL_LOOT_ROLL", r)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(r)))
    Advance(5)
    CK("no award entry", #Awards(), 0)
  `);
  noFails(env);
});
