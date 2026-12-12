// Review of package 6d: the people view's cache must not be thrown away by events that change no data.
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

// The game sends UI_ERROR_MESSAGE all the time in combat ("out of range", "not ready yet"). Without an award on its way
// such a message is no news for the history: the version (that the people view and the drop table cache on) stays.
matrix("Review 6d: error messages and loot window events without an award on its way leave the history version alone", (env) => {
  env.login();
  env.run(`
    Party(4) Fire("GROUP_ROSTER_UPDATE") Advance(100)
    MockMasterLoot() LOOT.leader = true
    local v = ADDON.History.version or 0
    for i = 1, 20 do Fire("UI_ERROR_MESSAGE", 51, "Out of range.") end
    CK("errors: no new version", ADDON.History.version or 0, v)
    LootOpen({ Link(19019, "Donnerzorn") }) Fire("LOOT_OPENED") Fire("LOOT_SLOT_CHANGED", 1) LootShut() Fire("LOOT_CLOSED")
    CK("loot window: no new version", ADDON.History.version or 0, v)
  `);
  noFails(env);
});
