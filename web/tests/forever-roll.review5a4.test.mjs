// Review of package 5a, part 4 (C8 achievements): cases the first round of tests did not cover.
import assert from "node:assert/strict";
import { matrix, withEnv } from "./helpers/matrix.mjs";

const PRE = `
  function Key() return ADDON.Achievements:CurrentKey() end
  function Store() return ForeverRollDB.achievements and ForeverRollDB.achievements[Key()] end
  function Greed(r, who, v) Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_GREED, LOOTHISTORY_ID, v, ItemLink(r), who)) end
  function Win(v)
    local r = StartRoll("Ding" .. (RID + 1), {})
    Greed(r, PNAME, v or 60) Greed(r, "Mira Wald", 30)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_YOU_WON, LOOTHISTORY_ID, ItemLink(r)))
    ACTIVE = {}
    return r
  end
  Party(4) Fire("GROUP_ROSTER_UPDATE")
`;

matrix("C8 review: a win right before logging out or /reload still counts", (env, { client, locale }) => {
  env.login();
  env.run(`${PRE} Win() Advance(3) Fire("PLAYER_LOGOUT")`);
  const sv = env.dumpSavedVariables();
  withEnv({ client, locale, savedVariables: sv }, (e) => {
    e.login();
    const r = e.run(`${PRE} local s = Store() local n = 0 for _ in pairs(s and s.prog.GREED_GOOD or {}) do n = n + 1 end return { first = s and s.got.FIRST_WIN ~= nil or false, counted = n }`);
    assert.deepEqual(r, { first: true, counted: 1 });
  });
});

matrix("C8 review: logging out while a roll is still open unlocks nothing", (env, { client, locale }) => {
  env.login();
  env.run(`${PRE} local r = StartRoll("Offen", {}) Greed(r, PNAME, 100) Fire("PLAYER_LOGOUT")`);
  const sv = env.dumpSavedVariables();
  withEnv({ client, locale, savedVariables: sv }, (e) => {
    e.login();
    assert.equal(e.run(`${PRE} local n = 0 for _ in pairs(Store().got) do n = n + 1 end return n`), 0);
  });
});

matrix("C8 review: a realm with a hyphen is shown as the realm, not as part of the name", (env) => {
  env.run(`GetRealmName = function() return "Azjol-Nerub" end`);
  env.login();
  const r = env.run(`local A = ADDON.Achievements A:Ready() local k = A:CurrentKey() return { label = A:CharLabel(k), name = ADDON:GetUnitNameSafe("player") }`);
  assert.equal(r.label, `${r.name} (Azjol-Nerub)`);
});

matrix("C8 review: two different records of my name in one roll: no win is claimed", (env) => {
  env.login();
  const n = env.run(`${PRE}
    local e = { id = "x1", timestamp = 1000, outcome = "WON", winner = PNAME, winType = "GREED", winRoll = 5, quality = 4,
      participants = { { name = PNAME, rollType = "GREED", rollValue = 5 }, { name = PNAME, rollType = "NEED", rollValue = 7 } } }
    ADDON.Achievements:OnItemEntry(e, { instanceType = "raid" })
    Advance(30)
    local n = 0 for _ in pairs(Store().got) do n = n + 1 end return n`);
  assert.equal(n, 0);
});

matrix("C8 review: the toast stays on the screen when the stage sits at its edge", (env) => {
  env.login();
  const ok = env.run(`
    local clamped
    local real = CreateFrame
    CreateFrame = function(...) local f = real(...) f.SetClampedToScreen = function(_, v) clamped = v end return f end
    ADDON.AchievementsUI:BuildToast()
    CreateFrame = real
    return clamped == true`);
  assert.equal(ok, true);
});
