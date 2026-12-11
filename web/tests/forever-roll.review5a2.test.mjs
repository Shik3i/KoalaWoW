// ForeverRoll: defects found while reviewing the soft reserve import (C12).
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);
const PRE = `
  SR = ADDON.SoftRes
  function Raid(arg) SlashCmdList.FOREVERROLL("raid " .. arg) end
  function RS() return ADDON.RaidRoll.active end
  function Group(n) Party(n) Fire("GROUP_ROSTER_UPDATE") Advance(100) end
  function Names(p, id) local o = {} for _, e in ipairs(p.items[id] and p.items[id].res or {}) do o[#o + 1] = e.name end return table.concat(o, ",") end
`;

matrix("import: an 'Attendee' column is the player; a running number called ID never beats ItemId", (env) => {
  env.login();
  env.run(`${PRE}
    local p = SR.Parse('ID,Item,Boss,Attendee,Class,Specialization,Comment,Date\\n19019,"Donnerzorn, Gesegnete Klinge",Boss,Mira,Mage,Frost,,2026-12-01')
    CK("read", p.ok, true) CK("player", p.ok and Names(p, 19019), "Mira")
    p = SR.Parse("ID,ItemId,Name\\n1,19019,Mira\\n2,18407,Torben")
    CK("the item id", p.ok and Names(p, 19019), "Mira") CK("not the number", p.items[1], nil)
    p = SR.Parse("ItemId,ID,Name\\n19019,1,Mira") CK("any order", p.ok and Names(p, 19019), "Mira")
  `);
  noFails(env);
});

matrix("reserved round: the card does not say 'nobody rolled' when others rolled", (env) => {
  env.login();
  env.run(`${PRE} Group(3)
    SR:Apply(SR.Parse("ItemId,Name\\n19019,Mira Wald")) Raid(Link(19019, "Donnerzorn") .. " 10")
    Roll("Torben Stein", 70) Advance(11)
    CK("no winner", RS().winner, nil)
    CK("not 'nobody'", ADDON.RaidRoll:SubText(RS()):find(ADDON:L("RAID_SUB_NOBODY"), 1, true), nil)
    Raid("Hut 10") Advance(11)
    CK("really nobody", ADDON.RaidRoll:SubText(RS()):find(ADDON:L("RAID_SUB_NOBODY"), 1, true) ~= nil, true)
  `);
  noFails(env);
});

matrix("reserved round: a reserver who joins while it runs counts; the list itself stays frozen", (env) => {
  env.login();
  env.run(`${PRE} Group(2)
    SR:Apply(SR.Parse("ItemId,Name\\n19019,Mira Wald\\n19019,Lena Frost")) Raid(Link(19019, "Donnerzorn") .. " 30")
    SR:Apply(SR.Parse("ItemId,Name\\n19019,Joran Eich"))
    Party(4) Fire("GROUP_ROSTER_UPDATE")
    Roll("Joran Eich", 99) Roll("Lena Frost", 80) Roll("Mira Wald", 20) Roll("Torben Stein", 90)
    CK("only on the new list", RS().rolls[1].noRes, true) CK("joined", RS().rolls[2].noRes, nil)
    CK("never reserved", RS().rolls[4].noRes, true)
    Advance(31) CK("winner", RS().winner, "Lena Frost")
    local names = table.concat(ForeverRollDB.customRolls[1].sr.names, ",")
    CK("history names the joined one", names:find("Lena", 1, true) ~= nil, true)
  `);
  noFails(env);
});

matrix("import window: a double click on Apply does not replace the old list", (env) => {
  env.login();
  env.run(`${PRE}
    SR:Apply(SR.Parse("ItemId,Name\\n19019,Mira Wald"))
    SlashCmdList.FOREVERROLL("sr") local U = ADDON.SoftResUI
    U.edit:SetText("ItemId,Name\\n18407,Torben Stein") U:OnInput()
    local click = U.applyBtn._s.OnClick click(U.applyBtn) click(U.applyBtn)
    CK("still the old list", ForeverRollDB.softres.items[19019] ~= nil, true)
    Advance(1) click(U.applyBtn) CK("replaced by the second click", ForeverRollDB.softres.items[18407] ~= nil, true)
  `);
  noFails(env);
});
