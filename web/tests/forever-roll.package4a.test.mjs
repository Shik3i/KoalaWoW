// ForeverRoll package 4a tests: profiles, context modes, fonts, colors, sounds, history pins / undo / retention, CSV export.
import assert from "node:assert/strict";
import { matrix, withEnv, ME, MIRA, TORBEN } from "./helpers/matrix.mjs";

const J = JSON.stringify;
const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);
const PRE = "Party(4) Fire('GROUP_ROSTER_UPDATE')";
const click = (expr) => `local __b = ${expr} __b._s.OnClick(__b, "LeftButton")`;

// E1: profiles ---------------------------------------------------------------------------------------
matrix("E1: profiles - nothing changes without a switch, a switch applies at once, history stays account-wide", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local A = ADDON
    CK("default profile", A:GetProfileName(), "Default")
    CK("the Default profile is the old config table", A:GetConfig() == ForeverRollDB.config, true)
    A:GetConfig().cardWidth = 400
    local r = StartRoll("Open") Pass(0.5)
    CK("new copies the current settings", A:SetProfile("Raid", true), true)
    CK("active", A:GetProfileName(), "Raid")
    CK("copy has the value", A:GetConfig().cardWidth, 400)
    A:GetConfig().cardWidth = 300
    CK("the other profile is untouched", ForeverRollDB.config.cardWidth, 400)
    local runs = ForeverRollDB.runs
    CK("back", A:SetProfile("Default"), true) CK("width again", A:GetConfig().cardWidth, 400)
    CK("applied to the open roll", CardOf(r):GetWidth(), 400)
    CK("still exactly one clickable frame", CardsFor(r) + BlizzFor(r), 1)
    A:SetProfile("Raid") CK("and the other way", CardOf(r):GetWidth(), 300)
    CK("history is shared", ForeverRollDB.runs == runs, true)
    A:SetProfile("Default")
    CK("unknown profile refused", A:SetProfile("Nope"), false)
    CK("bad name refused", A:SetProfile("a|b", true), false)
    CK("duplicate refused", A:SetProfile("Raid", true), false)
    CK("list", table.concat(A:ListProfiles(), ","), "Default,Raid")
    A:SetProfile("Raid")
    CK("delete returns to Default", A:DeleteProfile("Raid"), true) CK("default again", A:GetProfileName(), "Default")
    CK("Default cannot be deleted", A:DeleteProfile("Default"), false)
    -- reset only touches the active profile
    A:SetProfile("Two", true) A:GetConfig().cardWidth = 280 A:ResetConfigToDefaults()
    CK("reset of the active profile", A:GetConfig().cardWidth, 360) CK("Default kept", ForeverRollDB.config.cardWidth, 400)
  `);
  noFails(env);
});

matrix("E1: old SavedVariables without profile fields keep every setting", (env, { client, locale }) => {
  const sv = "{ config = { cardWidth = 333, soundEnabled = false }, runs = {}, customRolls = {}, schemaVersion = 2 }";
  withEnv({ client, locale, savedVariables: sv }, (e2) => {
    e2.login();
    e2.run(`
      CK("kept", ADDON:GetConfig().cardWidth, 333) CK("kept off", ADDON:GetConfig().soundEnabled, false)
      CK("new keys defaulted", ADDON:GetConfig().fontScale, 100)
      CK("profile fields are not required", ForeverRollDB.profiles == nil or type(ForeverRollDB.profiles) == "table", true)
    `);
    noFails(e2);
  });
});

matrix("E1: /fr profile commands and a profile survives /reload per character", (env, { client, locale }) => {
  env.login();
  env.run(`SlashCmdList["FOREVERROLL"]("profile new Tank") ADDON:GetConfig().scale = 1.3`);
  assert.equal(env.eval("ADDON:GetProfileName()"), "Tank");
  const sv = env.dumpSavedVariables();
  withEnv({ client, locale, savedVariables: sv }, (e2) => {
    e2.login();
    assert.equal(e2.eval("ADDON:GetProfileName()"), "Tank");
    assert.equal(e2.eval("ADDON:GetConfig().scale"), 1.3);
    e2.run(`SlashCmdList["FOREVERROLL"]("profile use Default")`);
    assert.equal(e2.eval("ADDON:GetProfileName()"), "Default");
    e2.run(`SlashCmdList["FOREVERROLL"]("profile delete Tank")`);
    assert.deepEqual(e2.eval("ADDON:ListProfiles()"), ["Default"]);
  });
});

// E2/E3: context modes ---------------------------------------------------------------------------------
matrix("E2: every mode keeps an open roll reachable; BLIZZARD shows the Blizzard frame, OFF tracks nothing", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local cfg = ADDON:GetConfig()
    CK("defaults", cfg.contextModes.WORLD .. "/" .. cfg.contextModes.DUNGEON .. "/" .. cfg.contextModes.RAID, "FULL/FULL/COMPACT")
    for _, mode in ipairs({ "FULL", "COMPACT", "BLIZZARD", "OFF" }) do
      cfg.contextModes.WORLD = mode
      local r = StartRoll("Mode " .. mode) Pass(0.5)
      CK(mode .. ": one clickable frame", CardsFor(r) + BlizzFor(r), 1)
      if mode == "BLIZZARD" or mode == "OFF" then CK(mode .. ": Blizzard frame usable", BlizzFor(r), 1) CK(mode .. ": no card", CardOf(r), nil) end
      if mode == "FULL" or mode == "COMPACT" then CK(mode .. ": card has buttons", CardsFor(r), 1) end
      if mode == "COMPACT" then CK("compact is a slim row", CardOf(r):GetHeight() <= 34, true) end
      if mode == "FULL" then CK("full is a full card", CardOf(r):GetHeight() > 50, true) end
      Chosen(r) Pass(0.3)
    end
    cfg.contextModes.WORLD = "BLIZZARD"
    local before = #ForeverRollDB.runs
    local r = StartRoll("Tracked") Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ALL_PASSED, LOOTHISTORY_ID, ItemLink(r))) Pass(0.3)
    CK("history still runs in BLIZZARD mode", Session(r).settled, true)
    CK("no card appears for the result", CardOf(r), nil)
    cfg.contextModes.WORLD = "OFF"
    local r2 = StartRoll("Off") CK("OFF: no session", Session(r2), nil) CK("OFF: Blizzard usable", BlizzFor(r2), 1)
  `);
  noFails(env);
});

matrix("E2: switching the mode while rolls are open does not take them away", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local cfg = ADDON:GetConfig()
    local a, b = StartRoll("A"), StartRoll("B") Pass(0.5)
    cfg.contextModes.WORLD = "BLIZZARD" ADDON:ApplyBlizzardRollFrameVisibility() Pass(0.3)
    CK("open roll a still has one frame", CardsFor(a) + BlizzFor(a), 1) CK("open roll b", CardsFor(b) + BlizzFor(b), 1)
    cfg.contextModes.WORLD = "OFF" ADDON:ApplyBlizzardRollFrameVisibility() Pass(0.3)
    CK("after OFF a", CardsFor(a) + BlizzFor(a), 1) CK("after OFF b", CardsFor(b) + BlizzFor(b), 1)
  `);
  noFails(env);
});

matrix("E2: the old context filter moves over once; raid and dungeon use their own mode", (env, { client, locale }) => {
  const sv = '{ config = { groupModeFilter = "INSTANCE" }, runs = {}, customRolls = {}, schemaVersion = 2 }';
  withEnv({ client, locale, savedVariables: sv }, (e2) => {
    e2.login();
    e2.run(`CK("open world stays off", ADDON:GetConfig().contextModes.WORLD, "OFF") CK("flag set", ADDON:GetConfig().contextMigrated, true)`);
    e2.run(`ADDON:GetConfig().contextModes.WORLD = "FULL" ADDON:EnsureDB() CK("not migrated twice", ADDON:GetConfig().contextModes.WORLD, "FULL")`);
    e2.run(`INST = { true, "raid" } CK("raid", ADDON:GetContext(), "RAID") CK("raid mode", ADDON:GetContextMode(), "COMPACT")
            INST = { true, "party" } CK("dungeon", ADDON:GetContext(), "DUNGEON")
            INST = { false, "none" } CK("world", ADDON:GetContext(), "WORLD")
            ADDON:GetConfig().contextModes.WORLD = "garbage" CK("garbage counts as full", ADDON:GetContextMode(), "FULL")`);
    noFails(e2);
  });
});

matrix("E3: items below the minimum quality get a slim row, never none", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local cfg = ADDON:GetConfig()
    CK("default", cfg.minCardQuality, 2)
    local low = StartRoll("Grey", { q = 0 }) local high = StartRoll("Blue", { q = 3 }) Pass(0.5)
    CK("low quality: slim row", CardOf(low):GetHeight() <= 34, true) CK("low quality: still has its buttons", CardsFor(low), 1)
    CK("high quality: full card", CardOf(high):GetHeight() > 50, true)
    cfg.minCardQuality = 4
    local mid = StartRoll("Green", { q = 2 }) Pass(0.5)
    CK("raised minimum applies to new rolls", CardOf(mid):GetHeight() <= 34, true)
    CK("an open roll keeps its look", CardOf(high):GetHeight() > 50, true)
    CK("exactly one frame each", CardsFor(low) + BlizzFor(low) + CardsFor(mid) + BlizzFor(mid) + CardsFor(high) + BlizzFor(high), 3)
  `);
  noFails(env);
});

// E4/E5: fonts ------------------------------------------------------------------------------------------
matrix("E4/E5: font size 80-140 percent and a font face with fallback", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local A, cfg = ADDON, ADDON:GetConfig()
    local r = StartRoll("Font") Pass(0.5)
    local c = CardOf(r)
    local base = select(2, c.titleText:GetFont())
    local h100 = c:GetHeight()
    cfg.fontScale = 140 ADDON.RollStageUI:RefreshLocale()
    CK("title scaled", select(2, c.titleText:GetFont()), math.floor(base * 1.4 + 0.5))
    CK("card grows", c:GetHeight() > h100, true)
    cfg.fontScale = 80 ADDON.RollStageUI:RefreshLocale()
    CK("title smaller", select(2, c.titleText:GetFont()), math.floor(base * 0.8 + 0.5))
    cfg.fontScale = 500 CK("clamped", A:GetFontScale(), 1.4) cfg.fontScale = "x" CK("garbage is 100 percent", A:GetFontScale(), 1)
    cfg.fontScale = 100
    -- no library: any face means the original font
    cfg.fontFace = "Fancy" ADDON.RollStageUI:RefreshLocale()
    CK("no library: original path", (c.titleText:GetFont()), "Fonts\\\\FRIZQT__.TTF")
    CK("faces without library", #A:ListFontFaces(), 1)
    -- with LibSharedMedia
    local fonts = { Fancy = "Interface\\\\AddOns\\\\X\\\\Fancy.ttf", Broken = "Interface\\\\AddOns\\\\X\\\\BAD.ttf" }
    local LSM = { Fetch = function(self, kind, name) return fonts[name] end, List = function() return { "Fancy", "Broken" } end }
    LibStub = function() return LSM end
    CK("faces with library", #A:ListFontFaces(), 3)
    ADDON.RollStageUI:RefreshLocale() CK("the face is used", (c.titleText:GetFont()), fonts.Fancy)
    cfg.fontFace = "Broken" ADDON.RollStageUI:RefreshLocale() CK("refused file falls back", (c.titleText:GetFont()), "Fonts\\\\FRIZQT__.TTF")
    cfg.fontFace = "Unknown" ADDON.RollStageUI:RefreshLocale() CK("unknown name falls back", (c.titleText:GetFont()), "Fonts\\\\FRIZQT__.TTF")
    LibStub = function() error("boom") end ADDON.RollStageUI:RefreshLocale() CK("faulty library is ignored", (c.titleText:GetFont()), "Fonts\\\\FRIZQT__.TTF")
    LibStub = nil
    CK("buttons stay usable at 140", (function() cfg.fontScale = 140 ADDON.RollStageUI:RefreshLocale() return CardsFor(r) end)(), 1)
  `);
  noFails(env);
});

// E7: colors ---------------------------------------------------------------------------------------------
matrix("E7: color-blind mode swaps the palette and back, the winner stays marked by text", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local A, cfg = ADDON, ADDON:GetConfig()
    local need0 = { table.unpack(A.ROLL_COLORS.NEED) } local win0 = { table.unpack(A.ROLL_COLORS.WIN) }
    cfg.colorblind = true A:ApplyColorMode()
    CK("need changed", A.ROLL_COLORS.NEED[1] ~= need0[1] or A.ROLL_COLORS.NEED[3] ~= need0[3], true)
    CK("win is gold, not green", A.ROLL_COLORS.WIN[1] > A.ROLL_COLORS.WIN[2] * 0.9 and A.ROLL_COLORS.WIN[3] < 0.2, true)
    CK("theme win border is gold", A:GetTheme().winBorder[1] > 0.9, true)
    cfg.colorblind = false A:ApplyColorMode()
    CK("restored need", A.ROLL_COLORS.NEED[1] == need0[1] and A.ROLL_COLORS.NEED[3] == need0[3], true)
    CK("restored win", A.ROLL_COLORS.WIN[2], win0[2])
    CK("theme win border green again", A:GetTheme().winBorder[2] > A:GetTheme().winBorder[1], true)
    cfg.colorblind = true A:ApplyColorMode()
    local r = StartRoll("Win") Pass(0.5)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 90, ItemLink(r), PNAME))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_YOU_WON, LOOTHISTORY_ID, ItemLink(r))) Pass(3)
    local txt = "" for _, l in ipairs(CardOf(r).lines) do if l:IsShown() then txt = txt .. (l._t or "") end end
    CK("winner marked by text", txt:find(A:L("ROLL_WINNER"), 1, true) ~= nil, true)
  `);
  noFails(env);
});

// E8: sounds ---------------------------------------------------------------------------------------------
matrix("E8: a sound per event, Test plays it regardless of the switches, Off keeps it quiet", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local A, cfg = ADDON, ADDON:GetConfig()
    SOUNDS = {} cfg.soundChoices.NEWROLL = "TOAST" StartRoll("S1")
    CK("chosen sound plays", SOUNDS[1], SOUNDKIT.UI_BNET_TOAST)
    Advance(1) SOUNDS = {} cfg.soundChoices.NEWROLL = "OFF" StartRoll("S2") CK("Off is silent", #SOUNDS, 0)
    cfg.soundChoices.NEWROLL = "DEFAULT" cfg.soundNewRoll = false Advance(1) SOUNDS = {} StartRoll("S3") CK("switch still honored", #SOUNDS, 0)
    CK("test ignores the switch", A:TestSound("NEWROLL"), true) CK("test played", SOUNDS[1], SOUNDKIT.IG_QUEST_LIST_OPEN)
    SOUNDS = {} cfg.soundChoices.WIN = "OFF" CK("test of an Off event is silent", A:TestSound("WIN"), false)
    cfg.soundChoices.WIN = "RAID" CK("test with a choice", A:TestSound("WIN"), true) CK("raid sound", SOUNDS[1], SOUNDKIT.RAID_WARNING)
    cfg.soundChoices = nil CK("missing table means defaults", A:TestSound("ROLL"), true)
    cfg.soundChoices = { WIN = "nonsense" } CK("unknown choice means default", A:TestSound("WIN"), true)
  `);
  noFails(env);
});

// F9/F10/E18: history -------------------------------------------------------------------------------------
const seed = `
  local H = ADDON.History
  local function item(id, q, winner, t) return { id = "e" .. id, itemID = id, itemName = "Item" .. id, itemLink = "[Item" .. id .. "]", quality = q, outcome = "WON", winner = winner, timestamp = t, participants = {} } end
  local now = time()
  ForeverRollDB.runs = {
    { id = "r1", instanceName = "New", startedAt = now, updatedAt = now, char = PNAME, roster = {}, items = { item(1, 2, "Mira Wald", now), item(2, 3, PNAME, now) } },
    { id = "r2", instanceName = "Old", startedAt = now - 40 * 86400, updatedAt = now - 40 * 86400, char = PNAME, roster = {}, items = { item(3, 2, "Mira Wald", now - 40 * 86400) } },
    { id = "r3", instanceName = "Older epic", startedAt = now - 60 * 86400, updatedAt = now - 60 * 86400, char = PNAME, roster = {}, items = { item(4, 4, PNAME, now - 60 * 86400) } },
    { id = "r4", instanceName = "Oldest", startedAt = now - 90 * 86400, updatedAt = now - 90 * 86400, char = PNAME, roster = {}, items = { item(5, 2, "Torben Stein", now - 90 * 86400) } },
  }
  H.itemIndex = nil
`;

matrix("F9: clear history is undoable, also after new runs were recorded", (env) => {
  env.login();
  env.run(PRE + seed);
  env.run(`
    local H = ADDON.History
    CK("nothing to undo yet", H:CanUndo(), false)
    H:ClearHistory()
    CK("cleared", #ForeverRollDB.runs, 0) CK("undo available", H:CanUndo(), true)
    -- something is recorded before the undo
    local r = StartRoll("New") Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ALL_PASSED, LOOTHISTORY_ID, ItemLink(r)))
    local fresh = #ForeverRollDB.runs
    CK("undo restores", H:Undo(), "CLEAR") CK("old runs back", #ForeverRollDB.runs, fresh + 4)
    CK("recent ones stay on top", ForeverRollDB.runs[1].id ~= "r1", true)
    CK("nothing left to undo", H:Undo(), nil)
    CK("index is rebuilt", H:GetItemStat(1) ~= nil, true)
    SlashCmdList["FOREVERROLL"]("undo") CK("slash with nothing to undo does not fail", true, true)
  `);
  noFails(env);
});

matrix("F10: delete and pin single entries and runs, with undo; late results do not resurrect or lose marks", (env) => {
  env.login();
  env.run(PRE + seed);
  env.run(`
    local H = ADDON.History
    local run, e1 = ForeverRollDB.runs[1], ForeverRollDB.runs[1].items[1]
    CK("stat before", H:GetItemStat(1).seen, 1)
    CK("delete entry", H:DeleteEntry(run, e1), true) CK("gone", #run.items, 1) CK("index updated", H:GetItemStat(1), nil)
    CK("undo entry", H:Undo(), "ENTRY") CK("back at its place", run.items[1], e1) CK("index again", H:GetItemStat(1).seen, 1)
    H:SetEntryPinned(e1, true) CK("pinned", e1.pinned, true)
    CK("run with a pinned entry is protected", H:IsRunProtected(run), true)
    -- a late result for an entry that was deleted: it stays deleted and keeps its pin
    local s = { itemLink = "[Item1]", itemID = 1, itemName = "Item1", quality = 2, outcome = "WON", winner = "Mira Wald", participants = {}, historyEntry = e1, id = "late", startedAt = time() }
    H:DeleteEntry(run, e1)
    H:RecordItemRoll(s)
    CK("late result does not bring it back", #run.items, 1) CK("pin survived the rewrite", e1.pinned, true) CK("still deleted", e1.deleted, true)
    CK("index not touched by the late result", H:GetItemStat(1), nil)
    H:Undo() CK("restored with the latest data", run.items[1], e1) CK("flag cleared", e1.deleted, nil)
    -- run delete
    local r2 = ForeverRollDB.runs[2]
    CK("delete run", H:DeleteRun(r2), true) CK("runs", #ForeverRollDB.runs, 3) CK("undo run", H:Undo(), "RUN") CK("same place", ForeverRollDB.runs[2], r2)
    -- the active run is dropped from "active" when deleted, so later entries are not lost into it
    H.active = ForeverRollDB.runs[1] H:DeleteRun(ForeverRollDB.runs[1]) CK("active cleared", H.active, nil)
    -- an entry whose run is gone cannot be restored into nowhere; the undo is kept
    local r3 = ForeverRollDB.runs[1] local ent = r3.items[1]
    H:DeleteEntry(r3, ent) H:DeleteRun(r3)
    CK("run undo first", H:Undo(), "RUN") CK("then entry", H:Undo(), "ENTRY")
  `);
  noFails(env);
});

matrix("E18: retention by age is off by default, protects pins and epic wins, and can be undone", (env) => {
  env.login();
  env.run(PRE + seed);
  env.run(`
    local H, cfg = ADDON.History, ADDON:GetConfig()
    CK("default off", cfg.retainDays, 0)
    H:PruneHistory() CK("off: nothing removed", #ForeverRollDB.runs, 4)
    cfg.retainDays = 30 PRINTS = {}
    H:PruneHistory()
    -- r2 (40d) and r4 (90d) go, r3 is an epic win of the owner and stays
    local ids = {} for _, r in ipairs(ForeverRollDB.runs) do ids[#ids + 1] = r.id end
    CK("kept", table.concat(ids, ","), "r1,r3")
    CK("the player was told", #PRINTS >= 1, true)
    CK("undo", H:Undo(), "PRUNE") CK("all back", #ForeverRollDB.runs, 4)
    CK("sorted newest first", ForeverRollDB.runs[1].id, "r1") CK("oldest last", ForeverRollDB.runs[4].id, "r4")
    -- what an undo brings back is not pinned for good: it is held for the rest of this session only
    CK("brought back without a permanent pin", (ForeverRollDB.runs[2].pinned or ForeverRollDB.runs[4].pinned) == nil, true)
    CK("the cleanup of this session leaves them alone", (function() H:PruneHistory() return #ForeverRollDB.runs end)(), 4)
    -- unpinning releases that hold; with epics no longer kept the epic run goes
    H:SetRunPinned(ForeverRollDB.runs[2], false) cfg.keepEpicWins = false
    H:PruneHistory()
    ids = {} for _, r in ipairs(ForeverRollDB.runs) do ids[#ids + 1] = r.id end
    CK("the rest of the session keeps a run an undo brought back", table.concat(ids, ","), "r1,r4")
    -- count limit never removes a run an undo brought back (until it is unpinned)
    H:Undo() cfg.retainDays = 0 cfg.maxRuns = 2 for i = 1, 3 do H:SetRunPinned(ForeverRollDB.runs[i], false) end
    H:PruneHistory() ids = {} for _, r in ipairs(ForeverRollDB.runs) do ids[#ids + 1] = r.id end
    CK("count limit keeps the pinned run", ids[#ids], "r4") CK("count limit removed what it could", #ForeverRollDB.runs <= 3, true)
    CK("an empty history does not fail", pcall(function() ForeverRollDB.runs = {} cfg.retainDays = 10 H:PruneHistory() end), true)
  `);
  noFails(env);
});

// C17a: CSV export -------------------------------------------------------------------------------------------
matrix("C17a: CSV escaping, formula guard and full anonymization", (env) => {
  env.login();
  env.run(PRE + seed);
  env.run(`
    local X = ADDON.Export
    CK("plain", X.Cell("abc"), "abc") CK("number", X.Cell(12), "12") CK("nil", X.Cell(nil), "")
    CK("comma", X.Cell("a,b"), '"a,b"') CK("semicolon", X.Cell("a;b"), '"a;b"')
    CK("quote", X.Cell('say "hi"'), '"say ""hi"""') CK("newline", X.Cell("a\\nb"), '"a\\nb"')
    CK("formula =", X.Cell("=1+1"), "'=1+1") CK("formula +", X.Cell("+cmd"), "'+cmd") CK("formula -", X.Cell("-2"), "'-2") CK("formula @", X.Cell("@SUM(A1)"), "'@SUM(A1)")
    CK("formula and quote", X.Cell('=A,"b"'), "\\"'=A,\\"\\"b\\"\\"\\"")
    local run = ForeverRollDB.runs[1]
    run.roster = { ["lena frost"] = "PRIEST", ["joran eich"] = "ROGUE" }
    run.items[1].participants = { { name = "Mira Wald", rollType = "NEED", rollValue = 55 }, { name = PNAME, rollType = "GREED", rollValue = 7 } }
    run.items[1].itemName = "=Evil,\\"Item\\""
    local csv = X:BuildCSV(nil, { anonymize = false })
    CK("header", csv:match("^[^\\n]+"), "run_start,instance,difficulty,boss,item_id,item_name,quality,outcome,winner,win_type,win_roll,participants,recorded_by,roster")
    CK("evil item name is defused and quoted", csv:find("\\"'=Evil,\\"\\"Item\\"\\"\\"", 1, true) ~= nil, true)
    CK("names present", csv:find("Mira Wald", 1, true) ~= nil and csv:find("lena frost", 1, true) ~= nil, true)
    local anon = X:BuildCSV(nil, { anonymize = true })
    for _, n in ipairs({ "Mira Wald", "Torben Stein", "lena frost", "joran eich", PNAME }) do CK("anonymized: " .. n, anon:find(n, 1, true), nil) end
    CK("placeholders", anon:find(ADDON:L("EXPORT_PLAYER", 1), 1, true) ~= nil, true)
    CK("same player same label", select(2, anon:gsub(ADDON:L("EXPORT_PLAYER", 1) .. "[^%d]", "")) >= 2, true)
    CK("empty history", X:BuildCSV({}, {}), csv:match("^[^\\n]+"))
    ForeverRollDB.runs = {} CK("no runs at all", X:BuildCSV(nil, {}):find("\\n"), nil)
  `);
  noFails(env);
});

matrix("C17a: the export window shows the text selected and sends nothing", (env) => {
  env.login();
  env.run(PRE + seed);
  env.run(`
    SENT = {} SendChatMessage = function(...) SENT[#SENT + 1] = { ... } end
    SlashCmdList["FOREVERROLL"]("export")
    local f = ADDON.Export.frame
    CK("window", f:IsShown(), true) CK("text set", (f.edit:GetText() or ""):find("run_start", 1, true) ~= nil, true)
    f.anon:SetChecked(true) f.anon._s.OnClick(f.anon) CK("anonymize toggles the text", (f.edit:GetText() or ""):find("Mira Wald", 1, true), nil)
    CK("nothing sent", #SENT, 0)
  `);
  noFails(env);
});

// Options UI: new controls stay inside their panel (incl. the long German texts) --------------------------
matrix("Options: the new tabs and controls fit the panels and the profile switch works", (env) => {
  env.login();
  env.run(`
    ADDON.ConfigUI:Toggle()
    CK("nine pages", #ADDON.ConfigUI.panels, 9)
    for i, p in ipairs(ADDON.ConfigUI.panels) do
      local pl, pb, pw, ph = ScreenRect(p)
      CK("panel " .. i .. " has controls", #(p._children or {}) > 3, true)
      for _, child in ipairs(p._children or {}) do
        local l, b, w, h = ScreenRect(child)
        if l < pl - 1 or l + w > pl + pw + 1 or b < pb - 1 or b + h > pb + ph + 1 then CK("tab " .. i .. " child inside", false, true) end
      end
    end
    local nav = ADDON.ConfigUI.nav
    local last = nav[#nav]
    local fl, fb, fw, fh = ScreenRect(ADDON.ConfigUI.frame)
    local tl, tb, tw, th = ScreenRect(last)
    CK("category list inside the window", tl >= fl and tb >= fb and tl + tw <= fl + fw and tb + th <= fb + fh, true)
    for _, ctrl in ipairs(ADDON.ConfigUI.controls) do if ctrl.kind == "PROFILE" then ctrl.widget._s.OnClick(ctrl.widget) end end
    CK("one profile only: stays Default", ADDON:GetProfileName(), "Default")
    CK("the menu lists the one profile", ADDON.ChoiceMenu.frame.buttons[1].item.value, "Default")
    ADDON:SetProfile("Alt", true) ADDON:SetProfile("Default")
    for _, ctrl in ipairs(ADDON.ConfigUI.controls) do if ctrl.kind == "PROFILE" then ctrl.widget._s.OnClick(ctrl.widget) end end
    CK("the menu lists both", ADDON.ChoiceMenu.frame.buttons[2].item.value, "Alt")
    ADDON.ChoiceMenu.frame.buttons[2]._s.OnClick(ADDON.ChoiceMenu.frame.buttons[2])
    CK("pick the other profile from the menu", ADDON:GetProfileName(), "Alt")
  `);
  noFails(env);
});
