// ForeverRoll: defects found while reviewing profiles, context modes, deletion and export.
import assert from "node:assert/strict";
import { matrix, withEnv, ME } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);
const RUN = `
  local function run(id, o)
    o = o or {}
    return { id = id, instanceID = o.iid or 5, instanceName = id, startedAt = o.at or 1, updatedAt = o.at or 1, pinned = o.pinned, char = PNAME,
      roster = { ["koala bär"] = "DRUID", ["mira wald"] = "MAGE" },
      items = { { id = "i" .. id, itemID = 7, itemLink = "[L]", itemName = "L", quality = 2, outcome = "WON", winner = "Mira Wald", participants = { { name = "Mira Wald", rollType = "NEED", rollValue = 9 } } } } }
  end`;

matrix("export: the roster column holds the group, anonymized like the other names", (env) => {
  env.login();
  env.run(`${RUN}
    local csv = ADDON.Export:BuildCSV({ run("a") }, {})
    CK("roster exported", csv:find("koala bär", 1, true) ~= nil, true)
    csv = ADDON.Export:BuildCSV({ run("a") }, { anonymize = true }):lower()
    CK("no name left", csv:find("koala", 1, true) or csv:find("mira", 1, true) or csv:find("wald", 1, true), nil)
    CK("two players", csv:find(ADDON:L("EXPORT_PLAYER", 2):lower(), 1, true) ~= nil, true)
    CK("not more", csv:find(ADDON:L("EXPORT_PLAYER", 3):lower(), 1, true), nil)
  `);
  noFails(env);
});

matrix("history: a right click in the /roll tab never acts on a loot entry shown earlier in the same row", (env) => {
  env.login();
  env.run(`${RUN}
    ForeverRollDB.runs = { run("a") }
    ForeverRollDB.customRolls = { { id = "c", kind = "CUSTOM", minVal = 1, maxVal = 100, startedAt = 1, rolls = { { player = PNAME, value = 5, minVal = 1, maxVal = 100, timestamp = 1 } } } }
    local H = ADDON.HistoryUI
    H:Toggle() H.activeTab = "RUNS" H:Refresh()
    CK("entry bound", H.rightRows[1].entry ~= nil, true)
    H.tabCustom._s.OnClick(H.tabCustom)
    for _, row in ipairs(H.rightRows) do CK("no entry", row.entry, nil) row._s.OnMouseUp(row, "RightButton") end
    for _, row in ipairs(H.leftRows) do CK("no run", row.run, nil) end
    CK("no menu", H.menu and H.menu:IsShown() or false, false)
  `);
  noFails(env);
});

matrix("history: the run being recorded is never pruned, and pruned runs can be brought back for good", (env) => {
  env.login();
  env.run(`${RUN}
    ADDON:GetConfig().maxRuns = 2
    ForeverRollDB.runs = { run("p1", { pinned = true }), run("p2", { pinned = true }) }
    local now = run("now", { at = time() })
    ADDON.History.active = now ADDON.History:CommitRun(now)
    CK("kept", ForeverRollDB.runs[1] == now, true)
    ForeverRollDB.runs = { run("x", { at = 30 }), run("y", { at = 20 }), run("z", { at = 10 }) } ADDON.History.active = nil ADDON.History.undoStack = {}
    ADDON.History:PruneHistory() CK("pruned by count", #ForeverRollDB.runs, 2)
    CK("undo", ADDON.History:Undo(), "PRUNE") CK("back", #ForeverRollDB.runs, 3)
    ADDON.History:PruneHistory()
    local z for _, r in ipairs(ForeverRollDB.runs) do if r.id == "z" then z = r end end
    CK("a run the player brought back stays", z ~= nil, true)
  `);
  noFails(env);
});

matrix("profiles: two characters that share the first name have their own profile", (env, { client, locale }) => {
  if (client !== "forever") return;
  env.login();
  env.run(`ADDON:SetProfile("Mine", true)`);
  withEnv({ client, locale, savedVariables: env.dumpSavedVariables() }, (e) => {
    e.run("PNAME = 'Koala Wolf'");
    e.login();
    assert.equal(e.eval("ADDON:GetProfileName()"), "Default");
  });
});

matrix("context: 'only in instances' from older versions keeps the open world switched off", (env) => {
  env.login();
  assert.equal(env.eval("ADDON:GetContextMode()"), "OFF");
  env.run(`Roll(PNAME, 50) CK("no /roll card", #ADDON.RollStageUI.activeCards, 0)`);
  noFails(env);
}, { savedVariables: `{ runs = {}, customRolls = {}, schemaVersion = 2, config = { groupModeFilter = "INSTANCE" } }` });

matrix("context: a roll that is open when the place is switched off still gets its result", (env) => {
  env.login();
  env.run(`
    Party(4) Fire('GROUP_ROSTER_UPDATE')
    local r = StartRoll("Late") Pass(0.5)
    ADDON:GetConfig().contextModes.WORLD = "OFF"
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(r)))
    CK("settled", Session(r).settled, true)
  `);
  noFails(env);
});

matrix("history: a roll that ends after leaving the instance belongs to the run it dropped in", (env) => {
  env.login();
  env.run(`
    ADDON:GetConfig().logOpenWorld = false
    Party(4) INST = { true, "party", "Deadmines", 36 } Fire('PLAYER_ENTERING_WORLD')
    local r = StartRoll("LastBoss") Pass(0.5)
    INST = { false, "none", "World", 0 } Fire('PLAYER_ENTERING_WORLD')
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(r)))
    CK("one run", #ForeverRollDB.runs, 1)
    CK("right place", ForeverRollDB.runs[1] and ForeverRollDB.runs[1].instanceName, "Deadmines")
    CK("entry", ForeverRollDB.runs[1] and #ForeverRollDB.runs[1].items, 1)
  `);
  noFails(env);
});

matrix("help lists undo and export", (env) => {
  env.login();
  env.run(`
    PRINTS = {} SlashCmdList.FOREVERROLL("help") local all = table.concat(PRINTS, " ")
    CK("undo", all:find("/fr undo", 1, true) ~= nil, true) CK("export", all:find("/fr export", 1, true) ~= nil, true)
  `);
  noFails(env);
});
