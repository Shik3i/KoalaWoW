// Review of package 5a, part 3 (C18 drop table): cases the first round of tests did not cover.
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";

const PRE = `
  function Item(id, o) o.id = tostring(math.random()) o.itemID = id o.itemLink = Link(id, "Hook", "ff0070dd") o.itemName = "Hook" o.quality = 3 o.participants = o.participants or {} return o end
  function Put(items, o)
    local run = { id = "r" .. #ForeverRollDB.runs, instanceID = 36, instanceName = "Deadmines", difficultyName = "", startedAt = 1000, updatedAt = 2000, char = PNAME, roster = {}, items = items }
    for k, v in pairs(o or {}) do run[k] = v end
    table.insert(ForeverRollDB.runs, 1, run)
    ADDON.History.version = (ADDON.History.version or 0) + 1
    return run
  end
  function Totals() local s, m = 0, 0 for _, g in ipairs(ADDON.Drops:Get(nil).groups) do s, m = s + g.drops, m + g.mine end return { s, m } end
`;

matrix("C18 review: my loot line belongs to the roll I won, not to the same item everybody passed on", (env) => {
    env.login();
    env.run(PRE);
    // the passed copy is closer in time than the won one
    env.run(`Put({
      Item(5191, { outcome = "DIRECT_LOOT", winner = PNAME, timestamp = 1030, count = 1 }),
      Item(5191, { outcome = "ALL_PASSED", timestamp = 1025 }),
      Item(5191, { outcome = "WON", winner = PNAME, timestamp = 1000 }),
    })`);
    assert.deepEqual(env.run("return Totals()"), [2, 1]);
});

matrix("C18 review: two winners of the same item keep their own loot lines, in any order", (env) => {
    env.login();
    env.run(PRE);
    env.run(`Put({
      Item(5191, { outcome = "DIRECT_LOOT", winner = PNAME, timestamp = 1022, count = 1 }),
      Item(5191, { outcome = "DIRECT_LOOT", winner = "Mira", timestamp = 1021, count = 1 }),
      Item(5191, { outcome = "WON", winner = "Mira", timestamp = 1001 }),
      Item(5191, { outcome = "WON", winner = PNAME, timestamp = 1000 }),
    })`);
    assert.deepEqual(env.run("return Totals()"), [2, 1]);
});

matrix("C18 review: the note stays below the lists", (env) => {
    env.login();
    const g = env.run(`
      SlashCmdList.FOREVERROLL("drops")
      local H = ADDON.HistoryUI
      local _, _, _, _, y = H.dropsNote:GetPoint()
      local _, size = H.dropsNote:GetFont()
      return { top = y + (size or 10), room = H.frame:GetHeight() - 108 - H.rightView:GetHeight() }`);
    assert.ok(g.top <= g.room + 0.01, JSON.stringify(g));
});

matrix("C18 review: switching from the drop table leaves nothing behind in the other tabs", (env) => {
    env.login();
    env.run(PRE);
    const r = env.run(`
      local items = {} for i = 1, 30 do items[i] = Item(5000 + i, { outcome = "WON", winner = "Mira", timestamp = 1000 + i, boss = "Boss " .. (i % 9) }) end
      Put(items)
      SlashCmdList.FOREVERROLL("drops")
      local H = ADDON.HistoryUI
      local o = { drops = 0, after = 0, stale = 0 }
      for _, row in ipairs(H.rightRows) do if row:IsShown() then o.drops = o.drops + 1 end end
      H.tabRuns._s.OnClick(H.tabRuns)
      for _, row in ipairs(H.rightRows) do if row:IsShown() then o.after = o.after + 1 end if row.dropRow then o.stale = o.stale + 1 end end
      for _, row in ipairs(H.leftRows) do if row.drop then o.stale = o.stale + 1 end end
      o.note = H.dropsNote:IsShown() and true or false
      o.type = H.typeBtn:GetText() == ADDON:L("HIST_ALL_TYPES")
      return o`);
    assert.ok(r.drops > 8, JSON.stringify(r));
    assert.ok(r.after > 0 && r.after <= 8, JSON.stringify(r));
    assert.equal(r.stale, 0);
    assert.equal(r.note, false);
    assert.equal(r.type, true);
});
