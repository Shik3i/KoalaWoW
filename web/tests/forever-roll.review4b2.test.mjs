// ForeverRoll: defects found while reviewing the recap, the item hints and the player notes.
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);
const RUN = `Advance(200)
  local function Go(a, b, c, d) INST = { a, b, c, d } Fire("PLAYER_ENTERING_WORLD") end
  local function Recaps() local out = {} for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.kind == "RECAP" then out[#out + 1] = c.session.instanceName end end return out end
  local function drop(name) local r = StartRoll(name) Pass(0.5) Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(r))) return r end
  Party(3) Go(true, "party", "Deadmines", 36) Fire("GROUP_ROSTER_UPDATE") drop("A")`;

matrix("recap: it also comes when the open world is switched off, and when the next instance follows directly", (env) => {
  env.login();
  env.run(`${RUN}
    ADDON:GetConfig().contextModes.WORLD = "OFF"
    Go(false, "none", "World", 0) Advance(40)
    CK("world off", table.concat(Recaps(), ","), "Deadmines")
    Go(true, "party", "Stockade", 34) drop("B") Go(true, "party", "Gnomeregan", 90) Advance(40)
    CK("direct change", table.concat(Recaps(), ","):find("Stockade") ~= nil, true)
  `);
  noFails(env);
});

matrix("upgrade: data that cannot be loaded is asked for once, not again and again", (env) => {
  env.login();
  env.run(`
    Party(3) Fire("GROUP_ROSTER_UPDATE")
    ITEMDATA[7777] = { loc = "INVTYPE_HEAD", cls = 4, sub = 1 } EQUIPPED[1] = "|Hitem:7778|h[Hut]|h" ITEMDATA[7778] = { loc = "INVTYPE_HEAD", ilvl = 10 }
    local r = StartRoll("Haube", { id = 7777 }) Pass(0.2)
    CK("asked", #LOADREQ, 1)
    for _ = 1, 5 do Fire("ITEM_DATA_LOAD_RESULT", 7777, false) Fire("GET_ITEM_INFO_RECEIVED", 7777, false) end
    CK("once", #LOADREQ, 1) CK("no number", Session(r).upgrade, nil)
    EQUIPPED[17] = nil EQUIPPED[16] = "|Hitem:7780|h[Zweihand]|h" ITEMDATA[7780] = { loc = "INVTYPE_2HWEAPON", ilvl = 64 }
    ITEMDATA[7781] = { loc = "INVTYPE_WEAPON", ilvl = 70 }
    CK("one hand against a worn two-hander: no statement", ADDON.ItemRules:Upgrade("|Hitem:7781|h[Dolch]|h"), nil)
  `);
  noFails(env);
});

matrix("join hint: the run that is going on now is not a shared past", (env) => {
  env.login();
  env.run(`${RUN}
    Advance(5) local before = #PRINTS
    PARTY.party4 = "Neu Dabei" PARTYCLASS.party4 = "ROGUE" GROUP = 5 Fire("GROUP_ROSTER_UPDATE")
    CK("no hint for a stranger who joins mid-run", #PRINTS, before)
    CK("tooltip: no shared runs yet", ADDON.Notes:GetInfo("Neu Dabei").runs, 0)
    Go(false, "none", "World", 0) ADDON.History:OnInstanceReset("Deadmines") Go(true, "party", "Stockade", 34)
    CK("the next run counts it", ADDON.Notes:GetInfo("Neu Dabei").runs, 1)
    ADDON.History:DeleteRun(ADDON.History:FindRunById(ForeverRollDB.runs[#ForeverRollDB.runs].id))
    CK("a deleted run counts no more", ADDON.Notes:GetInfo("Neu Dabei").runs, 0)
  `);
  noFails(env);
});

matrix("notes: players of the same name from other realms stay apart, and the menu deletes the right note (Era)", (env, { client }) => {
  if (client !== "era") return;
  env.login();
  env.run(`
    PARTY = { party1 = "Mira" } PARTYCLASS = { party1 = "MAGE" } GROUP = 2
    local old = UnitName UnitName = function(u) if u == "party1" then return "Mira", "Razorfen" end return old(u) end
    Fire("GROUP_ROSTER_UPDATE")
    local N = ADDON.Notes
    N:Set("Mira", "nett")
    CK("stored with the realm", N:Get("Mira-Razorfen") and N:Get("Mira-Razorfen").text, "nett")
    PARTY = {} GROUP = 0 Fire("GROUP_ROSTER_UPDATE")
    CK("another Mira has no note", N:Get("Mira"), nil)
    N:Set("Mira", "von hier")
    local H = ADDON.HistoryUI H.activeTab = "WISH" H:Toggle()
    local row for _, x in ipairs(H.leftRows) do if x.note and x.note.entry.text == "nett" then row = x end end
    row._s.OnMouseUp(row, "RightButton") H.menu.buttons[1]._s.OnClick(H.menu.buttons[1])
    CK("deleted", N:Get("Mira-Razorfen"), nil) CK("the other one stays", N:Get("Mira").text, "von hier")
    ADDON.History:Undo() CK("back", N:Get("Mira-Razorfen").text, "nett")
    PARTY = { party1 = "Mira" } GROUP = 2 PRINTS = {} Fire("GROUP_ROSTER_UPDATE")
    CK("hint with her note", table.concat(PRINTS):find("nett", 1, true) ~= nil, true)
    CK("not the other one", table.concat(PRINTS):find("von hier", 1, true), nil)
  `);
  noFails(env);
});

matrix("notes: /fr note takes a known first and last name without quotes (Forever)", (env, { client }) => {
  if (client !== "forever") return;
  env.login();
  env.run(`
    Party(2) Fire("GROUP_ROSTER_UPDATE")
    SlashCmdList.FOREVERROLL("note Mira Wald ist nett")
    CK("whole name", ADDON.Notes:Get("Mira Wald") and ADDON.Notes:Get("Mira Wald").text, "ist nett")
    SlashCmdList.FOREVERROLL("note Mira Wald -") CK("deleted", ADDON.Notes:Get("Mira Wald"), nil)
    SlashCmdList.FOREVERROLL('note "Fenja Moor" kennt den Weg') PARTY = {} GROUP = 0
    SlashCmdList.FOREVERROLL("note Fenja Moor hilft") CK("known from the notes", ADDON.Notes:Get("Fenja Moor").text, "hilft")
  `);
  noFails(env);
});

matrix("history window: the labels of the five tabs fit", (env) => {
  env.login();
  env.run(`
    local H = ADDON.HistoryUI H:Toggle()
    for _, t in ipairs({ H.tabRuns, H.tabCustom, H.tabStats, H.tabDebts, H.tabWish }) do
      CK("fits: " .. t:GetText(), t:GetStringWidth() + 8 <= t:GetWidth(), true)
    end
  `);
  noFails(env);
});
