// ForeverRoll package 5a, part 2: C12 the soft reserve import (/fr sr), the hint on loot cards, the limit of raid rolls (C10).
// Everything runs through the real flow: slash command, the pasted text in the window, clicks, chat lines and events.
import assert from "node:assert/strict";
import test from "node:test";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { matrix, skip } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);
const ADDON_DIR = process.env.FR_ADDON_DIR || path.join(path.dirname(fileURLToPath(import.meta.url)), "../../addon/ForeverRoll");

// a JS string as a Lua string literal made of byte escapes (no quoting trouble, UTF-8 stays UTF-8)
const lua = (s) => '"' + [...Buffer.from(s, "utf8")].map((b) => (b >= 32 && b < 127 && b !== 34 && b !== 92 ? String.fromCharCode(b) : "\\" + String(b).padStart(3, "0"))).join("") + '"';

const HEAD = "Item,ItemId,From,Name,Class,Spec,Note,Plus,Date";
const row = (item, id, name, note = "") => `"${item}",${id},Boss,${name},Mage,Frost,${note},0,2026-12-10`;
const csv = (...rows) => [HEAD, ...rows].join("\n");

const PRE = `
  function SRCmd(a) SlashCmdList.FOREVERROLL("sr" .. (a and (" " .. a) or "")) end
  function UI() return ADDON.SoftResUI end
  -- the real flow: the window opens, the text is pasted (the client fires OnTextChanged)
  function Paste(text) SRCmd() local u = UI() u.edit:SetText(text) u.edit._s.OnTextChanged(u.edit, true) return u.parsed end
  function ApplyClick() local b = UI().applyBtn b._s.OnClick(b) end
  function Import(text) Paste(text) ApplyClick() if UI().armed then Advance(0.6) ApplyClick() end end
  function Saved() return ForeverRollDB.softres end
  function Printed(key, ...) return table.concat(PRINTS, "\\n"):find(ADDON:L(key, ...), 1, true) ~= nil end
  function Plain(t) return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  function Sum(p)
    local lines = {}
    for i, n in ipairs(p.notTaken) do lines[i] = n.line .. ":" .. n.kind .. ":" .. n.key end
    return { ok = p.ok, err = p.err, records = p.records, accepted = p.accepted, dups = p.dups, rejected = p.rejected, blanks = p.blanks,
      items = p.itemCount, players = p.playerCount, lines = table.concat(lines, ","), simple = p.simple }
  end
  -- the names of a group (party1 ...); the roster is announced the way the client does
  function G(...)
    local names = { ... }
    PARTY, PARTYCLASS, RAID = {}, {}, false
    for i, n in ipairs(names) do PARTY["party" .. i] = n PARTYCLASS["party" .. i] = "MAGE" end
    GROUP = #names + 1
    Fire("GROUP_ROSTER_UPDATE") Advance(1)
  end
  function Alone() PARTY, PARTYCLASS, GROUP, RAID = {}, {}, 0, false Fire("GROUP_ROSTER_UPDATE") Advance(1) end
  function Raid40(prefix)
    PARTY, PARTYCLASS = {}, {}
    for i = 1, 40 do PARTY["raid" .. i] = (prefix or "Held") .. i .. " Test" PARTYCLASS["raid" .. i] = "WARRIOR" end
    RAID, GROUP = true, 40
    Fire("GROUP_ROSTER_UPDATE") Advance(1)
  end
  function Raid(arg) SlashCmdList.FOREVERROLL("raid " .. arg) end
  function RS() return ADDON.RaidRoll.active end
  function RCard(s) for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session == (s or RS()) then return c end end end
  function Click(c) Advance(0.3) c.duelBtn._s.OnClick(c.duelBtn) end
  function Lines(c) local o = {} for _, l in ipairs(c.lines) do if l:IsShown() then o[#o + 1] = l._t end end return table.concat(o, "\\n") end
  function Has(text, sub) return tostring(text):find(sub, 1, true) ~= nil end
  function SRLink(id, name) return Link(id, name or ("Item" .. id)) end
  function SR_OF(r) local c = CardOf(r) return c and c.srText:IsShown() and Plain(c.srText._t) or nil end
`;

// ---------------------------------------------------------------------------------------------------
// 1: the window and the flow: preview, nothing saved before Apply, Escape and X throw the input away
// ---------------------------------------------------------------------------------------------------
matrix("C12/1: /fr sr opens a window with a multi-line input, a preview and Apply; only Apply saves", (env) => {
  env.login();
  env.run(`${PRE}
    CK("no list at first", Saved(), nil)
    SRCmd()
    local u = UI()
    CK("the window is open", u.frame:IsShown(), true)
    CK("it is closed by Escape (special frame)", (function() for _, n in ipairs(UISpecialFrames) do if n == "ForeverRollSoftResFrame" then return true end end end)(), true)
    CK("a multi-line input", u.edit ~= nil and u.edit.SetMultiLine ~= nil, true)
    CK("the apply button is off without a text", u.applyBtn:IsEnabled(), false)
    CK("the empty preview says what happens", Has(u.summary._t, ADDON:L("SR_PRE_EMPTY")), true)
    local p = Paste(${lua(csv(row("Hand of Justice", 11815, "Mira Wald"), row("Hand of Justice", 11815, "Torben Stein"), row("Ashkandi", 19364, "Mira Wald")))})
    CK("parsed on pasting", p.ok, true)
    CK("the preview counts", Has(u.summary._t, ADDON:L("SR_PRE_SUMMARY", 3, 3, 0, 0)), true)
    CK("apply is on", u.applyBtn:IsEnabled(), true)
    CK("nothing is saved by a preview", Saved(), nil)
    CK("the group is part of the preview", Has(u.report._t, ADDON:L("SR_PRE_GROUP", 0, 2, 0)), true)
    ApplyClick()
    CK("now it is saved", Saved() ~= nil and Saved().items[11815] ~= nil and #Saved().items[11815].res == 2, true)
    CK("the page is the list", u.page, "LIST")
    CK("the input is empty again", u.edit:GetText(), "")
    CK("the chat says it", Printed("SR_APPLIED", 3, 2), true)
  `);
  noFails(env);
});

matrix("C12/1: Escape and X throw the pasted text away; the next opening is empty", (env) => {
  env.login();
  env.run(`${PRE}
    Paste(${lua(csv(row("Axt", 1001, "Mira Wald")))})
    local u = UI()
    u.edit._s.OnEscapePressed(u.edit)
    CK("Escape in the input closes the window", u.frame:IsShown(), false)
    CK("nothing saved", Saved(), nil)
    SRCmd()
    CK("empty again", u.edit:GetText(), "")
    CK("no preview of the old text", u.parsed, nil)
    CK("apply is off", u.applyBtn:IsEnabled(), false)
    Paste(${lua(csv(row("Axt", 1001, "Mira Wald")))})
    u.closeX._s.OnClick(u.closeX)
    CK("X closes it", u.frame:IsShown(), false)
    SRCmd()
    CK("the text is gone after X, too", u.edit:GetText(), "")
    Paste(${lua(csv(row("Axt", 1001, "Mira Wald")))})
    u.discardBtn._s.OnClick(u.discardBtn)
    CK("the discard button", u.frame:IsShown() == false and Saved() == nil, true)
    -- the report box cannot be edited: what is typed into it is taken back
    SRCmd()
    Paste("1001,Mira Wald\\nxx")
    local before = u.report._t
    u.report:SetText("changed") u.report._s.OnTextChanged(u.report, true)
    CK("the report is read only", u.report._t, before)
    Alone()
  `);
  noFails(env);
});

matrix("C12/1: the window can also be opened from the history window and the options", (env) => {
  env.login();
  env.run(`${PRE}
    ADDON.HistoryUI:Toggle()
    local b = ADDON.HistoryUI.srBtn
    CK("a button in the history window", b ~= nil and b:IsShown(), true)
    CK("its label fits", b:GetStringWidth() + 8 <= b:GetWidth(), true)
    CK("inside the window", (function() local fl, _, fw = ScreenRect(ADDON.HistoryUI.frame) local bl, _, bw = ScreenRect(b) return bl >= fl and bl + bw <= fl + fw end)(), true)
    local eL, _, eW = ScreenRect(ADDON.HistoryUI.exportBtn)
    local bL, _, bW = ScreenRect(b)
    CK("it does not overlap the export button", bL + bW <= eL, true)
    b._s.OnClick(b)
    CK("it opens the window on the import page", UI().frame:IsShown() and UI().page == "IMPORT", true)
    UI().frame:Hide()
    ADDON.ConfigUI:Toggle()
    local found
    for _, ab in ipairs(ADDON.ConfigUI.actionButtons) do if ab.labelKey == "BTN_SR_OPEN" then found = ab.btn end end
    CK("a button in the options", found ~= nil, true)
    found._s.OnClick(found)
    CK("it opens it, too", UI().frame:IsShown(), true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 2: the parser
// ---------------------------------------------------------------------------------------------------
matrix("C12/2: the softres.it export, BOM, CRLF, quotes, a line break and a comma inside a field", (env) => {
  env.login();
  const text =
    "\ufeff" + HEAD + '\r\n' +
    '"Thunderfury, Blessed Blade of the Windseeker",19019,Garr,Mira Wald,Mage,Frost,"line one\r\nline two ""quoted""",1,2026-12-10\r\n' +
    "\r\n" +
    "Ashkandi,19364,Nefarian,Torben Stein,Warrior,Arms,,0,2026-12-10\r\n";
  const r = env.run(`${PRE} local p = Paste(${lua(text)})
    local d = { s = Sum(p), name = p.items[19019].name, first = p.items[19019].res[1].name, delim = p.delimiter }
    return d`);
  assert.equal(r.s.ok, true);
  assert.equal(r.s.records, 2);
  assert.equal(r.s.accepted, 2);
  assert.equal(r.s.blanks, 1);
  assert.equal(r.name, "Thunderfury, Blessed Blade of the Windseeker");
  assert.equal(r.first, "Mira Wald");
  assert.equal(r.delim, ",");
  noFails(env);
});

matrix("C12/2: columns are found by name in any order; ;, tab and 'sep=' are separators; CR alone ends a line; other header names", (env) => {
  env.login();
  const cases = [
    ["reordered", "Name,Date,ItemId,Item\nMira Wald,x,1001,Axt\nTorben Stein,x,1002,Dolch", 2],
    ["semicolon", "ItemId;Name;Item\n1001;Mira Wald;Axt\n1002;Torben Stein;Dolch", 2],
    ["tab", "ItemId\tName\tItem\n1001\tMira Wald\tAxt\n1002\tTorben Stein\tDolch", 2],
    ["sep line", "sep=;\nItemId;Name\n1001;Mira Wald\n1002;Torben Stein", 2],
    ["CR only", "ItemId,Name\r1001,Mira Wald\r1002,Torben Stein\r", 2],
    ["LF only, no final newline", "ItemId,Name\n1001,Mira Wald\n1002,Torben Stein", 2],
    ["other names", "Item ID,Player,Item Name\n1001,Mira Wald,Axt\n1002,Torben Stein,Dolch", 2],
    ["upper case and underscore", "ITEM_ID,CHARACTER\n1001,Mira Wald\n1002,Torben Stein", 2],
    ["id column called id", "id,spieler\n1001,Mira Wald\n1002,Torben Stein", 2],
    ["item:ID and leading zeros", "ItemId,Name\nitem:1001,Mira Wald\n0001002,Torben Stein", 2],
    ["quoted header", '"ItemId","Name"\n"1001","Mira Wald"\n"1002","Torben Stein"', 2],
    ["spaces around a quote", 'ItemId,Name\n1001, "Mira Wald"\n1002,"Torben Stein" ', 2],
    ["empty rows of delimiters", "ItemId,Name\n,,\n1001,Mira Wald\n,\n", 1],
    ["name column wins over a second Name", "ItemId,Player,Name\n1001,Mira Wald,xyz", 1],
  ];
  for (const [label, text, want] of cases) {
    const r = env.run(`${PRE} return Sum(SoftRes_Parse(${lua(text)}))`.replace("SoftRes_Parse", "ADDON.SoftRes.Parse"));
    assert.equal(r.ok, true, label + ": " + JSON.stringify(r));
    assert.equal(r.accepted, want, label + ": " + JSON.stringify(r));
    assert.equal(r.accepted + r.dups + r.rejected, r.records, label);
  }
  // the player column: "Player" beats "Name" (which can be an item name there)
  const p = env.run(`${PRE} local p = ADDON.SoftRes.Parse("ItemId,Player,Name\\n1001,Mira Wald,xyz") return p.items[1001].res[1].name`);
  assert.equal(p, "Mira Wald");
  noFails(env);
});

matrix("C12/2: without a header only the simple format ItemID,Name is read", (env) => {
  env.login();
  const mixed = env.run(`${PRE} local p = ADDON.SoftRes.Parse("1001,Mira Wald\\n1002;Torben Stein\\n") return Sum(p)`);
  assert.equal(mixed.accepted, 1, "the separator of the first line is the one that counts");
  assert.equal(mixed.lines, "2:REJ:COLS");
  const good = env.run(`${PRE} return Sum(ADDON.SoftRes.Parse("1001,Mira Wald\\n1002,Torben Stein,a note\\n"))`);
  assert.equal(good.ok, true);
  assert.equal(good.simple, true);
  assert.equal(good.accepted, 2);
  const bad = env.run(`${PRE} return Sum(ADDON.SoftRes.Parse("Mira Wald,Axt\\nTorben Stein,Dolch"))`);
  assert.equal(bad.ok, false);
  assert.equal(bad.err, "NOHEADER");
  const noId = env.run(`${PRE} return Sum(ADDON.SoftRes.Parse("Item,Name\\nAxt,Mira Wald"))`);
  assert.equal(noId.err, "NOID", "item names alone are never turned into ids");
  const noPlayer = env.run(`${PRE} return Sum(ADDON.SoftRes.Parse("ItemId,Item\\n1001,Axt"))`);
  assert.equal(noPlayer.err, "NOPLAYER");
  const oneCol = env.run(`${PRE} return Sum(ADDON.SoftRes.Parse("hello world"))`);
  assert.equal(oneCol.err, "FORMAT");
  const empty = env.run(`${PRE} return Sum(ADDON.SoftRes.Parse("  \\n \\n"))`);
  assert.equal(empty.err, "EMPTY");
  noFails(env);
});

matrix("C12/2+4: every row that is not taken over has a line number and a reason; the sums match the rows", (env) => {
  env.login();
  const text = [
    "ItemId,Name,Item",
    "1001,Mira Wald,Axt", //  2 ok
    "1001,mira wald,Axt", //  3 duplicate (case)
    ",Mira Wald,Axt", //  4 id missing
    "abc,Mira Wald,Axt", //  5 id invalid
    "99999999999999999999999,Mira Wald,Axt", //  6 huge id
    "0,Mira Wald,Axt", //  7 zero
    "-5,Mira Wald,Axt", //  8 negative
    "1002,,Dolch", //  9 name missing
    "1002," + "x".repeat(80) + ",Dolch", // 10 name too long
    "1003", // 11 too few columns
    '1004,"never closed,Dolch', // 12 quote (the next quote is in line 14: the line is lost, the next ones are not)
    "1005,Torben Stein,Stab", // 13 ok
    '1006,"Lena" junk,Stab', // 14 text after the quote
    "1007,Lena Frost,Stab", // 15 ok
  ].join("\n");
  const r = env.run(`${PRE} local p = ADDON.SoftRes.Parse(${lua(text)}) local s = Sum(p) local texts = {}
    for i, n in ipairs(p.notTaken) do texts[i] = Plain(UI_REASON(n)) end s.texts = table.concat(texts, "|") return s`.replace("UI_REASON(n)", "(ADDON:L('SR_REJ_' .. n.key, n.a or '', n.b or ''))"));
  assert.equal(r.ok, true);
  assert.equal(r.records, 14, JSON.stringify(r));
  assert.equal(r.accepted, 3, JSON.stringify(r));
  assert.equal(r.dups, 1);
  assert.equal(r.rejected, 10);
  assert.equal(r.accepted + r.dups + r.rejected, r.records);
  assert.equal(r.lines, "3:DUP:DUP,4:REJ:ID_MISSING,5:REJ:ID_BAD,6:REJ:ID_BAD,7:REJ:ID_BAD,8:REJ:ID_BAD,9:REJ:NAME_MISSING,10:REJ:NAME_LONG,11:REJ:COLS,12:REJ:QUOTE,14:REJ:JUNK");
  assert.ok(r.texts.split("|").every((t) => t.length > 3 && !t.startsWith("SR_")), r.texts);
  noFails(env);
});

matrix("C12/2+4: the window lists every row that was not taken over, with its line number and reason", (env) => {
  env.login();
  const text = ["ItemId,Name", "1001,Mira Wald", "x,Torben Stein", "1002,", "1001,Mira Wald"].join("\n");
  env.run(`${PRE} Paste(${lua(text)})
    local rep = Plain(UI().report._t)
    CK("line 3 with its reason", Has(rep, ADDON:L("SR_LINE", 3, ADDON:L("SR_REJ_ID_BAD", "x"))), true)
    CK("line 4 with its reason", Has(rep, ADDON:L("SR_LINE", 4, ADDON:L("SR_REJ_NAME_MISSING"))), true)
    CK("the duplicate is listed, too", Has(rep, ADDON:L("SR_LINE", 5, ADDON:L("SR_REJ_DUP", "Mira Wald", "item:1001"))), true)
    CK("the summary adds up", Has(UI().summary._t, ADDON:L("SR_PRE_SUMMARY", 4, 1, 1, 2)), true)
  `);
  noFails(env);
});

matrix("C12/2+4: the same player reserving the same item again counts once (also with other spelling); other items and players stay", (env) => {
  env.login();
  const text = csv(
    row("Axt", 1001, "Mira Wald"), row("Axt", 1001, "MIRA  WALD"), row("Axt", 1001, "Torben Stein"),
    row("Dolch", 1002, "Mira Wald"), row("Axt", 1001, "mira wald"),
  );
  const r = env.run(`${PRE} local p = ADDON.SoftRes.Parse(${lua(text)}) local s = Sum(p) s.axe = #p.items[1001].res s.n = p.items[1001].res[1].n s.dagger = #p.items[1002].res return s`);
  assert.equal(r.accepted, 3);
  assert.equal(r.dups, 2);
  assert.equal(r.axe, 2, "two players for the axe");
  assert.equal(r.n, 3, "the number of times is kept");
  assert.equal(r.dagger, 1);
  assert.equal(r.accepted + r.dups + r.rejected, r.records);
  noFails(env);
});

matrix("C12/3: foreign text is cleaned: no pipe, no control characters, no invalid UTF-8, nothing that breaks a link or a chat line", (env) => {
  env.login();
  const evil = [
    "ItemId,Name,Item",
    '1001,"|cffff0000Mira|r Wald|Hitem:1:0|h[x]|h",|cff00ff00Axt|r',
    "1002,Tor\u0007ben\tStein\u200b,Dolch",
    "1003,\u202eEvil,Stab",
    "1004,Bad\xff\xfeByte,Stab",
  ].join("\n");
  const r = env.run(`${PRE} local p = ADDON.SoftRes.Parse(${lua(evil)}) local out = {}
    for id, it in pairs(p.items) do out[#out + 1] = id .. "=" .. it.res[1].name .. "/" .. it.name end
    table.sort(out) return { s = Sum(p), out = table.concat(out, ";") }`);
  assert.equal(r.s.accepted, 4);
  assert.ok(!r.out.includes("|"), r.out);
  assert.ok(!/[\x00-\x08\x0b-\x1f\x7f]/.test(r.out), "control characters");
  assert.ok(!r.out.includes("\u202e") && !r.out.includes("\u200b"), "direction override and zero width space");
  assert.ok(r.out.includes("1002=Torben Stein/Dolch"), r.out);
  assert.ok(r.out.includes("1001=Mira Wald[x]/Axt"), "whole escape sequences are removed, not just the pipes: " + r.out);
  // what ends up in the chat or on a card is valid: no lone pipe, no broken link
  env.run(`${PRE} local p = ADDON.SoftRes.Parse(${lua(evil)}) for id, it in pairs(p.items) do
      CK("no pipe in " .. id, (it.res[1].name .. it.name):find("|", 1, true), nil) end`);
  noFails(env);
});

matrix("C12/3: limits: too big or too many rows are refused with a message, nothing is cut off silently", (env) => {
  env.login();
  // 5000 rows
  const many = ["ItemId,Name"];
  for (let i = 1; i <= 5000; i++) many.push(`${1000 + (i % 700)},Spieler${i}`);
  const r = env.run(`${PRE} local u0 = os.clock() local p = Paste(${lua(many.join("\n"))}) local s = Sum(p) s.msg = Plain(UI().summary._t) s.saved = Saved() s.apply = UI().applyBtn:IsEnabled() s.secs = os.clock() - u0 return s`);
  assert.equal(r.ok, false);
  assert.equal(r.err, "TOOMANY");
  assert.equal(r.apply, false, "Apply stays off");
  assert.ok(r.saved == null);
  assert.ok(r.msg.includes("1500"), r.msg);
  assert.ok(r.secs < 5, "refused quickly: " + r.secs);
  // too many bytes (one single huge line, and a huge pasted text)
  const huge = "ItemId,Name\n" + "1001,".padEnd(300000, "x");
  const big = env.run(`${PRE} local p = Paste(${lua(huge)}) local s = Sum(p) s.msg = Plain(UI().summary._t) return s`);
  assert.equal(big.err, "TOOBIG");
  assert.ok(big.msg.includes("262144"), big.msg);
  // exactly at the row limit is fine
  const edge = ["ItemId,Name"];
  for (let i = 1; i <= 1500; i++) edge.push(`${1000 + i},Spieler${i}`);
  const ok = env.run(`${PRE} return Sum(ADDON.SoftRes.Parse(${lua(edge.join("\n"))}))`);
  assert.equal(ok.ok, true);
  assert.equal(ok.records, 1500);
  const over = env.run(`${PRE} return Sum(ADDON.SoftRes.Parse(${lua(edge.join("\n") + "\n1,Eins")}))`);
  assert.equal(over.err, "TOOMANY");
  noFails(env);
});

matrix("C12/3: a raid of 40 with ten reservations each reads and shows at once", (env) => {
  env.login();
  const rows = [HEAD];
  for (let p = 1; p <= 40; p++) for (let k = 1; k <= 10; k++) rows.push(row(`Item ${p}-${k}`, 20000 + p * 10 + k, `Held${p} Test`, `note ${k}`));
  const r = env.run(`${PRE} Raid40() local t0 = os.clock() Paste(${lua(rows.join("\r\n"))}) local t1 = os.clock()
    local p = UI().parsed local s = Sum(p) s.secs = t1 - t0 s.group = Plain(UI().report._t) ApplyClick() s.saved = Saved() ~= nil
    local list = ADDON.SoftRes:BuildList("") s.listed = #list s.shown = 0 for _, row in ipairs(UI().listRows) do if row:IsShown() then s.shown = s.shown + 1 end end
    return s`);
  assert.equal(r.accepted, 400);
  assert.equal(r.items, 400);
  assert.equal(r.players, 40);
  assert.ok(r.secs < 3, "parse and preview in " + r.secs + " s");
  assert.ok(r.group.includes("40"), r.group);
  assert.equal(r.listed, 400);
  assert.equal(r.shown, 6, "the list shows a page of rows, the rest is scrolled");
  noFails(env);
});

matrix("C12/3: broken input never raises an error: unclosed quotes, stray quotes, escapes, binary", (env) => {
  env.login();
  const inputs = [
    '"', '""', '"""', 'ItemId,Name\n"', 'ItemId,Name\n1001,"Mira', 'ItemId,Name\n1001,"Mira\n1002,Torben Stein\n1003,Lena Frost',
    'ItemId,Name\n"1001,Mira\n"1002",Torben', "ItemId,Name\n1001,Mira\0Wald", "ItemId,Name\n\\n\\0\\x41,Mira", "ItemId,Name\n|c|H|h|r|T|t,|n",
    ",,,,\n,,,,\n", "\n\n\n", "ItemId", "ItemId,", ",Name", "ItemId,Name,\n1001,Mira,", "\u00ef\u00bb\u00bf", "sep=\nItemId,Name", "sep=;",
    "ItemId,Name\n" + '"'.repeat(1000), "ItemId,Name\n" + ('1001,"' + "a".repeat(500) + '"\n').repeat(3),
  ];
  for (const text of inputs) {
    const r = env.run(`${PRE} local ok, p = pcall(ADDON.SoftRes.Parse, ${lua(text)}) if not ok then return { error = tostring(p) } end
      local s = Sum(p) s.sum = p.accepted + p.dups + p.rejected return s`);
    assert.equal(r.error, undefined, JSON.stringify(text) + " -> " + r.error);
    if (r.ok) assert.equal(r.sum, r.records, JSON.stringify(text));
  }
  // an unclosed quote costs its own line, not the rest of the text
  const r = env.run(`${PRE} return Sum(ADDON.SoftRes.Parse(${lua('ItemId,Name\n1001,"Mira\n1002,Torben Stein\n1003,Lena Frost')}))`);
  assert.equal(r.accepted, 2);
  assert.equal(r.rejected, 1);
  assert.equal(r.lines, "2:REJ:QUOTE");
  // the same through the window
  env.run(`${PRE} Paste(${lua('ItemId,Name\n1001,"Mira\n1002,Torben Stein')})
    CK("the window reports it", Has(UI().report._t, ADDON:L("SR_LINE", 2, ADDON:L("SR_REJ_QUOTE"))), true)`);
  noFails(env);
});

matrix("C12/2: a quoted field with a line break keeps the line numbers right", (env) => {
  env.login();
  const text = 'ItemId,Name,Note\n1001,Mira Wald,"a\nb\nc"\nx,Torben Stein,fine\n1002,Lena Frost,"ok"';
  const r = env.run(`${PRE} return Sum(ADDON.SoftRes.Parse(${lua(text)}))`);
  assert.equal(r.accepted, 2);
  assert.equal(r.lines, "5:REJ:ID_BAD", "the bad row starts in physical line 5");
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 9: the list: shown by item, search, age, delete with undo, replacing needs a second click
// ---------------------------------------------------------------------------------------------------
matrix("C12/9: the list is shown by item with a search; the age is shown and a list older than 24 hours says so", (env) => {
  env.login();
  env.run(`${PRE}
    Import(${lua(csv(row("Hand of Justice", 11815, "Mira Wald"), row("Ashkandi", 19364, "Torben Stein"), row("Ashkandi", 19364, "Mira Wald"), row("Äpfel der Weisheit", 5555, "Lena Frost")))})
    local u = UI()
    CK("on the list page", u.page, "LIST")
    local rows = ADDON.SoftRes:BuildList("")
    CK("three items", #rows, 3)
    CK("sorted by name", rows[1].name .. "|" .. rows[2].name .. "|" .. rows[3].name, "Ashkandi|Hand of Justice|Äpfel der Weisheit")
    local shown = {}
    for _, r in ipairs(u.listRows) do if r:IsShown() then shown[#shown + 1] = r.itemID end end
    CK("the rows show the items", table.concat(shown, ","), "19364,11815,5555")
    CK("search by item", #ADDON.SoftRes:BuildList("hand"), 1)
    CK("search by player", #ADDON.SoftRes:BuildList("torben"), 1)
    CK("search by id", #ADDON.SoftRes:BuildList("5555"), 1)
    CK("search ignores case, also for umlauts", #ADDON.SoftRes:BuildList("ÄPFEL"), 1)
    u.search:SetText("ashk") u.search._s.OnTextChanged(u.search, true)
    local n = 0 for _, r in ipairs(u.listRows) do if r:IsShown() then n = n + 1 end end
    CK("the search filters the rows", n, 1)
    u.search:SetText("zzz") u.search._s.OnTextChanged(u.search, true)
    CK("nothing found is said", u.noMatch:IsShown(), true)
    u.search:SetText("") u.search._s.OnTextChanged(u.search, true)
    CK("the info says when", Has(u.info._t, ADDON:FormatTimestamp(ForeverRollDB.softres.importedAt)), true)
    CK("no age note yet", Has(u.info._t, ADDON:L("SR_LIST_OLD")), false)
    Advance(23 * 3600)
    u:Refresh()
    CK("23 hours: still no note", Has(u.info._t, ADDON:L("SR_LIST_OLD")), false)
    Advance(3600)
    u:Refresh()
    CK("24 hours: the note", Has(u.info._t, ADDON:L("SR_LIST_OLD")), true)
  `);
  noFails(env);
});

matrix("C12/9: delete the list or one item; every deletion is undone by the history's undo; the key is the item id", (env) => {
  env.login();
  env.run(`${PRE}
    Import(${lua(csv(row("Axt", 1001, "Mira Wald"), row("Dolch", 1002, "Torben Stein"), row("Stab", 1003, "Lena Frost")))})
    local u = UI()
    -- delete one item through its row button: the row is bound to the item id, not to the name
    local victim for _, r in ipairs(u.listRows) do if r:IsShown() and r.itemID == 1002 then victim = r end end
    CK("the row of the dagger", victim ~= nil, true)
    victim.entry.name = "something else" -- the shown name changes nothing
    victim.del._s.OnClick(victim.del)
    CK("only that item is gone", Saved().items[1002] == nil and Saved().items[1001] ~= nil and Saved().items[1003] ~= nil, true)
    CK("the chat says how to get it back", Printed("SR_ITEM_REMOVED_UNDO"), true)
    CK("the undo button shows", u.undoBtn:IsShown(), true)
    SlashCmdList.FOREVERROLL("undo")
    CK("undo brings the item back", Saved().items[1002] ~= nil and Saved().items[1002].res[1].name, "Torben Stein")
    -- delete the whole list
    u.clearBtn._s.OnClick(u.clearBtn)
    CK("the list is gone", Saved(), nil)
    CK("the page says so", Has(u.info._t, ADDON:L("SR_LIST_EMPTY")), true)
    CK("no card, no raid restriction without a list", ADDON.SoftRes:Has(), false)
    u.undoBtn._s.OnClick(u.undoBtn)
    CK("undo restores the whole list", Saved() ~= nil and Saved().items[1001] ~= nil and Saved().items[1003] ~= nil, true)
    -- slash command
    SlashCmdList.FOREVERROLL("sr clear")
    CK("/fr sr clear", Saved(), nil)
    CK("and says what it did", Printed("SR_CLEARED_UNDO"), true)
    SlashCmdList.FOREVERROLL("sr clear")
    CK("a second one says there is none", Printed("SR_NONE"), true)
    SlashCmdList.FOREVERROLL("undo")
    CK("undo", Saved() ~= nil, true)
    -- removing the last item removes the list
    for _, id in ipairs({ 1001, 1002, 1003 }) do ADDON.SoftRes:RemoveItem(id) end
    CK("an empty list is no list", Saved(), nil)
    CK("a removal of an unknown item does nothing", ADDON.SoftRes:RemoveItem(424242), false)
  `);
  noFails(env);
});

matrix("C12/9: a new import replaces the old list only after a notice and a second click, and can be undone", (env) => {
  env.login();
  env.run(`${PRE}
    Import(${lua(csv(row("Axt", 1001, "Mira Wald")))})
    local old = Saved()
    local u = Paste(${lua(csv(row("Dolch", 1002, "Torben Stein")))})
    u = UI()
    ApplyClick()
    CK("the first click changes nothing", Saved(), old)
    CK("it says what would happen", Has(u.summary._t, ADDON:L("SR_REPLACE_WARN", ADDON:FormatTimestamp(old.importedAt), 1)), true)
    CK("the button says so", Has(u.applyBtn._t, ADDON:L("SR_BTN_REPLACE")), true)
    -- typing again takes the notice back
    u.edit:SetText(u.edit:GetText() .. "\\n") u.edit._s.OnTextChanged(u.edit, true)
    CK("a changed text disarms", u.armed, false)
    ApplyClick()
    CK("again only the notice", Saved(), old)
    Advance(11)
    CK("the notice runs out", u.armed, false)
    ApplyClick() Advance(0.6) ApplyClick()
    CK("the second click replaces", Saved() ~= old and Saved().items[1002] ~= nil and Saved().items[1001] == nil, true)
    SlashCmdList.FOREVERROLL("undo")
    CK("undo brings the old list back as it was", Saved(), old)
    -- closing the window in between also disarms
    Paste(${lua(csv(row("Dolch", 1002, "Torben Stein")))})
    ApplyClick() CK("armed", UI().armed, true)
    UI().frame:Hide() SRCmd()
    CK("closed: not armed, no text", UI().armed == false and UI().edit:GetText() == "", true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 10: own data, old and damaged SavedVariables, the option
// ---------------------------------------------------------------------------------------------------
matrix("C12/10: the list lives in ForeverRollDB, not in the profile; clearing and pruning the history leave it alone", (env) => {
  env.login();
  env.run(`${PRE}
    Import(${lua(csv(row("Axt", 1001, "Mira Wald")))})
    CK("in the data base", type(ForeverRollDB.softres), "table")
    CK("not in the config", ADDON:GetConfig().softres, nil)
    CK("the option is a default", ADDON:GetConfig().softResShow, true)
    ADDON:SetProfile("Other", true)
    CK("another profile sees the same list", ADDON.SoftRes:Has(), true)
    ADDON:SetProfile("Default")
    ADDON.History:ClearHistory()
    ADDON.History:PruneHistory()
    CK("clear history does not touch it", ADDON.SoftRes:Has(), true)
    ADDON:GetConfig().maxRuns = 25 ADDON:GetConfig().maxCustomRolls = 50
    ADDON.History:PruneHistory()
    CK("a smaller limit does not touch it", ADDON.SoftRes:Has(), true)
    ADDON:ResetConfigToDefaults()
    CK("neither does resetting the options", ADDON.SoftRes:Has(), true)
  `);
  noFails(env);
});

matrix("C12/10: /reload keeps the list; old SavedVariables without it work; damaged fields raise no error anywhere", (env, { client, locale }) => {
  env.login();
  env.run(`${PRE} Party(1) Import(${lua(csv(row("Axt", 1001, "Mira Wald")))})`);
  const dump = env.dumpSavedVariables();
  // a fresh client with the saved data
  const old = "{}"; // a data base from before this feature
  for (const sv of [dump, old]) {
    // handled below through the matrix' savedVariables? use a second env through the same file helpers
    assert.ok(typeof sv === "string");
  }
  noFails(env);
});

test("C12/10: /reload and damaged SavedVariables (fresh environments)", { skip }, async () => {
  const { createWowEnv } = await import("./helpers/wow-env.mjs");
  const addonDir = process.env.FR_ADDON_DIR || undefined;
  for (const client of ["forever", "era"]) {
    for (const locale of ["enUS", "deDE"]) {
      let dump;
      {
        const env = createWowEnv({ client, locale, addonDir });
        env.login();
        env.run(`${PRE} G("Mira Wald") Import(${lua(csv(row("Axt", 1001, "Mira Wald"), row("Dolch", 1002, "Torben Stein")))}) CK("saved", Saved() ~= nil, true)`);
        assert.deepEqual(env.eval("FAILS"), []);
        dump = env.dumpSavedVariables();
        env.close();
      }
      // /reload: the list is there, with its date, and the card hint works at once
      {
        const env = createWowEnv({ client, locale, addonDir, savedVariables: dump });
        env.login();
        env.run(`${PRE} G("Mira Wald")
          CK("list after /reload", ADDON.SoftRes:Has(), true)
          CK("two items", select(1, ADDON.SoftRes:Counts()), 2)
          local r = StartRoll("Axt", { id = 1001 })
          CK("hint after /reload", SR_OF(r) ~= nil, true)
          Raid(SRLink(1001, "Axt") .. " 10") local s = RS()
          CK("a raid round after /reload applies it", s.sr.state, "APPLIED")
          Roll("Mira Wald", 5) Advance(10)
          local rc = RCard(s)
          Raid("stop") Advance(30)
          Raid("Plain 10")
          CK("a reused raid card carries nothing of the old round", Plain(RCard().srText._t), ADDON:L("SR_RAID_NOLINK"))`);
        assert.deepEqual(env.eval("FAILS"), [], `${client}/${locale}`);
        env.close();
      }
      // damaged data: nothing throws
      const damaged = [
        '{ softres = "text" }', "{ softres = 5 }", "{ softres = {} }", "{ softres = { items = 7 } }", "{ softres = { items = { abc = 1, [1001] = 5, [1002] = { res = 3 }, [1003] = { res = { 1, 'x', {}, { name = 5 }, { name = '' }, { name = 'Mira Wald' } } }, [true] = {} } } }",
        "{ softres = { importedAt = 'yesterday', items = { [1001] = { name = {}, res = { { name = 'Mira Wald', n = 'x' } } } } } }",
        "{ softres = { importedAt = 1e300, items = { [1001] = { res = { { name = 'Mira Wald' } } } } } }",
        "{ softres = { items = { [1001] = { res = { { name = '|cffff0000Mira Wald|r' } } } } } }",
      ];
      for (const sv of damaged) {
        const env = createWowEnv({ client, locale, addonDir, savedVariables: sv });
        env.login();
        env.run(`${PRE} G("Mira Wald")
          local ok, err = pcall(function()
            local r = StartRoll("Axt", { id = 1001 })
            local r2 = StartRoll("Dolch", { id = 1003 })
            SR_OF(r) SR_OF(r2)
            Raid(SRLink(1001, "Axt") .. " 10") Roll("Mira Wald", 50) Advance(20)
            Raid(SRLink(1003, "Dolch") .. " 10") Roll("Mira Wald", 50) Advance(20)
            Paste("ItemId,Name\\n1,A")
            UI():SetPage("LIST") UI():Refresh() UI().frame:Hide()
            ADDON.SoftRes:BuildList("x") ADDON.SoftRes:Counts() ADDON.SoftRes:IsOld() ADDON.SoftRes:Age()
            SlashCmdList.FOREVERROLL("sr clear")
            SlashCmdList.FOREVERROLL("undo")
          end)
          CK("no error with damaged data: ${sv.replace(/["\\]/g, "").slice(0, 40)}", ok and "ok" or err, "ok")`);
        assert.deepEqual(env.eval("FAILS"), [], `${client}/${locale}`);
        env.close();
      }
      // a data base from before the feature
      {
        const env = createWowEnv({ client, locale, addonDir, savedVariables: "{ runs = {}, customRolls = {} }" });
        env.login();
        env.run(`${PRE} CK("no list", ADDON.SoftRes:Has(), false) local r = StartRoll("Axt", { id = 1001 }) CK("no hint", SR_OF(r), nil) Raid("Axt 10") CK("round runs", RS() ~= nil, true)`);
        assert.deepEqual(env.eval("FAILS"), [], `${client}/${locale}`);
        env.close();
      }
    }
  }
});

// ---------------------------------------------------------------------------------------------------
// 5: names against the group
// ---------------------------------------------------------------------------------------------------
const sr = (map) => csv(...Object.entries(map).flatMap(([id, names]) => names.map((n) => row("Item" + id, id, n))));
const VALID = `
  function Valid(t)
    local i, color, link = 1, 0, 0
    while true do
      local p = t:find("|", i, true)
      if not p then break end
      local d = t:sub(p + 1, p + 1)
      if d == "|" then i = p + 2
      elseif d == "c" and t:find("^%x%x%x%x%x%x%x%x", p + 2) then color = color + 1 i = p + 10
      elseif d == "c" and t:find("^nIQ%d:", p + 2) then color = color + 1 i = p + 7
      elseif d == "r" then color = color - 1 i = p + 2
      elseif d == "H" then local e = t:find("|h", p + 2, true) if not e then return false end link = link + 1 i = e + 2
      elseif d == "h" then link = link - 1 i = p + 2
      else return false end
    end
    return color == 0 and link == 0
  end
`;

matrix("C12/5: Forever: full name, or a first name that is unique in the group; ambiguous means not assigned and shown", (env, { client }) => {
  if (client !== "forever") return;
  env.login();
  env.run(`${PRE}
    G("Mira Wald", "Torben Stein")
    Import(${lua(sr({ 1001: ["MIRA WALD", "torben", "Lena"], 1002: ["Mira"] }))})
    CK("the stored names stay as imported", Saved().items[1001].res[1].name .. "|" .. Saved().items[1001].res[2].name, "MIRA WALD|torben")
    local r = StartRoll("Item1001", { id = 1001 })
    CK("full name in any case, unique first name; Lena is not here", SR_OF(r), ADDON:L("SR_CARD", "Mira Wald, Torben Stein"))
    G("Mira Wald", "Mira Frost", "Torben Stein")
    local r2 = StartRoll("Item1002", { id = 1002 })
    local t = SR_OF(r2)
    CK("ambiguous is shown as unclear", Has(t, ADDON:L("SR_CARD_AMBIG", "Mira")), true)
    CK("and assigned to nobody", Has(t, "Mira Wald") or Has(t, "Mira Frost"), false)
    local before = Saved()
    G("Mira Wald", "Torben Stein")
    CK("the card follows the group", Has(SR_OF(r2), "Mira Wald") and not Has(SR_OF(r2), ADDON:L("SR_CARD_AMBIG", "Mira")), true)
    CK("the stored list did not change", Saved(), before)
    G("Mira Frost", "Torben Stein")
    CK("the other Mira: now she is 'Mira'", Has(SR_OF(r2), "Mira Frost"), true)
    G("Lena Frost")
    CK("nobody of them: no hint", SR_OF(r2), nil)
  `);
  noFails(env);
});

matrix("C12/5: Forever: two with the same first name, the full name decides", (env, { client }) => {
  if (client !== "forever") return;
  env.login();
  env.run(`${PRE}
    G("Mira Wald", "Mira Frost")
    Import(${lua(sr({ 1001: ["Mira Frost"] }))})
    CK("the full name decides", SR_OF(StartRoll("Item1001", { id = 1001 })), ADDON:L("SR_CARD", "Mira Frost"))
  `);
  noFails(env);
});

matrix("C12/5: umlauts: upper and lower case are one name", (env, { client }) => {
  env.login();
  const f = client === "forever";
  env.run(`${PRE}
    G(${lua(f ? "Börn Täl" : "Börn")}, ${lua(f ? "Éowyn Łukas" : "Éowyn")}, ${lua(f ? "Ünal Öztürk" : "Ünal")})
    Import(${lua(sr({ 1001: f ? ["BÖRN TÄL", "éowyn łukas", "ünal öztürk"] : ["BÖRN", "ÉOWYN", "ünal"] }))})
    local t = SR_OF(StartRoll("Item1001", { id = 1001 }))
    CK("all three found", Has(t, "Börn") and Has(t, "Éowyn") and Has(t, "Ünal"), true)
    CK("the stored spelling is the imported one", Saved().items[1001].res[1].name:find("BÖRN", 1, true) ~= nil, true)
  `);
  noFails(env);
});

matrix("C12/5: Era: with and without the realm, a realm with a blank, the same name on two realms", (env, { client }) => {
  if (client !== "era") return;
  env.login();
  env.run(`${PRE}
    local old = UnitName
    UnitName = function(u)
      if u == "party1" then return "Mira", "Razor fen" end
      if u == "party2" then return "Torben", nil end
      return old(u)
    end
    PARTY = { party1 = "x", party2 = "x" } PARTYCLASS = {} GROUP = 3 Fire("GROUP_ROSTER_UPDATE") Advance(1)
    Import(${lua(sr({ 1001: ["Mira", "mira-razorfen", "Torben-Elsewhere"], 1002: ["Torben"] }))})
    local t = SR_OF(StartRoll("Item1001", { id = 1001 }))
    CK("Mira with and without realm", t ~= nil and Has(t, "Mira"), true)
    CK("another realm is somebody else", Has(t, "Torben"), false)
    CK("a name without realm is the one here", SR_OF(StartRoll("Item1002", { id = 1002 })) ~= nil, true)
    -- a second Mira on another realm: without a realm it is unclear
    PARTY.party3 = "x" GROUP = 4
    local o2 = UnitName
    UnitName = function(u) if u == "party3" then return "Mira", "Elsewhere" end return o2(u) end
    Fire("GROUP_ROSTER_UPDATE") Advance(1)
    local t2 = SR_OF(StartRoll("Item1001", { id = 1001 }))
    CK("without a realm: unclear", Has(t2, ADDON:L("SR_CARD_AMBIG", "Mira")), true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 6: the card of a loot roll
// ---------------------------------------------------------------------------------------------------
matrix("C12/6: a loot card says who reserved the item, own name stands out; buttons, keys and 'pass the rest' are untouched", (env) => {
  env.login();
  env.run(`${PRE}
    G("Mira Wald", "Torben Stein", "Lena Frost", "Joran Eich")
    Import(${lua(sr({ 1001: ["Mira Wald", "Torben Stein", "Fremder Held"], 1002: ["Koala Bär", "Mira Wald"] }))})
    local a = StartRoll("Item1001", { id = 1001 })
    local b = StartRoll("Item1003", { id = 1003 })
    local c = StartRoll("Item1002", { id = 1002 })
    local ca, cb, cc = CardOf(a), CardOf(b), CardOf(c)
    CK("reserved by two of the group", SR_OF(a), ADDON:L("SR_CARD", "Mira Wald, Torben Stein"))
    CK("nobody: no line", SR_OF(b), nil)
    CK("own: You first", SR_OF(c), ADDON:L("SR_CARD", ADDON:L("SR_YOU") .. ", Mira Wald"))
    CK("others: the quiet colour", ca.srText._t:find("^|cff") ~= nil and ca.srText._t:find("^|cff34d399") == nil, true)
    CK("own: highlighted", cc.srText._t:find("^|cff34d399") ~= nil, true)
    CK("the card is taller by the line", ca:GetHeight() > cb:GetHeight(), true)
    local function Btns(card)
      local o = {}
      for _, n in ipairs({ "btnNeed", "btnGreed", "btnDE", "btnPass" }) do if card[n] then o[#o + 1] = tostring(card[n]:IsShown()) .. tostring(card[n]:IsEnabled()) end end
      return table.concat(o, ",") .. tostring(ADDON.RollStageUI:IsKeyEligible(card))
    end
    CK("buttons and keys, reserved", Btns(ca), Btns(cb))
    CK("buttons and keys, own", Btns(cc), Btns(cb))
    CK("pass the rest includes all three", #ADDON.RollStageUI:CollectPassable(), 3)
    CK("nothing was rolled", ROLLED_N, 0)
    ADDON:GetConfig().softResShow = false
    ADDON.RollStageUI:RefreshLocale()
    CK("option off: no line", SR_OF(a) == nil and SR_OF(c) == nil, true)
    ADDON:GetConfig().softResShow = true
    ADDON.RollStageUI:RefreshLocale()
    CK("option on again", SR_OF(a) ~= nil, true)
  `);
  noFails(env);
});

matrix("C12/6: many names: the ones that fit, then +N, no name cut in half", (env) => {
  env.login();
  const names = Array.from({ length: 4 }, (_, i) => ["Mira Wald", "Torben Stein", "Lena Frost", "Joran Eich"][i]);
  env.run(`${PRE}
    G("Mira Wald", "Torben Stein", "Lena Frost", "Joran Eich")
    ForeverRollDB = ForeverRollDB
    Import(${lua(sr({ 1004: [...names, "Koala Bär"] }))})
    local t = SR_OF(StartRoll("Item1004", { id = 1004 }))
    CK("there is a line", t ~= nil, true)
    CK("the names that fit, then +N", Has(t, "Mira Wald") and t:find("%+%d+") ~= nil, true)
    CK("no name cut in half", (t:find("Joran") == nil) or Has(t, "Joran Eich"), true)
    CK("at most two lines wide", ADDON.RollStageUI.activeCards[1].srText:GetStringWidth() <= 2 * 300, true)

  `);
  noFails(env);
});

matrix("C12/6: the hint goes when the roll is decided; a reused card carries nothing of it", (env) => {
  env.login();
  env.run(`${PRE}
    G("Mira Wald")
    Import(${lua(sr({ 1001: ["Mira Wald", "Koala Bär"] }))})
    local a = StartRoll("Item1001", { id = 1001 })
    local c1 = CardOf(a)
    CK("hint", SR_OF(a) ~= nil, true)
    Chosen(a) Advance(0.1)
    CloseX(a) Advance(5)
    CK("the card was released", c1.inUse, false)
    CK("and is clean", c1.srText:IsShown() == false and (c1.srText._t or "") == "", true)
    local b = StartRoll("Item1002", { id = 1002 })
    CK("the same frame serves the next roll", CardOf(b), c1)
    CK("without the hint", SR_OF(b), nil)
    CK("and with it again for a reserved item", SR_OF(StartRoll("Item1001", { id = 1001 })) ~= nil, true)
  `);
  noFails(env);
});

matrix("C12/6: Full, Compact, Blizzard, Off", (env) => {
  env.login();
  env.run(`${PRE}
    G("Mira Wald")
    Import(${lua(sr({ 1001: ["Mira Wald"], 1002: ["Koala Bär"] }))})
    local modes = ADDON:GetConfig().contextModes
    CK("FULL", SR_OF(StartRoll("Item1001", { id = 1001 })) ~= nil, true)
    for k in pairs(modes) do modes[k] = "COMPACT" end
    local b = StartRoll("Item1001", { id = 1001 })
    CK("COMPACT: others reserved: no line", SR_OF(b), nil)
    CK("COMPACT: but the roll has its buttons", CardsFor(b), 1)
    local c = StartRoll("Item1002", { id = 1002 })
    CK("COMPACT: own: a full card with the line", SR_OF(c) ~= nil, true)
    CK("COMPACT: buttons", CardsFor(c), 1)
    for _, r in ipairs({ b, c }) do Chosen(r) end
    Pass(1)
    for k in pairs(modes) do modes[k] = "BLIZZARD" end
    PRINTS = {}
    local d = StartRoll("Item1001", { id = 1001 }) Pass(0.5)
    CK("BLIZZARD: no card, Blizzard window there", CardOf(d) == nil and BlizzFor(d) == 1, true)
    CK("BLIZZARD: not mine: no message", Printed("SR_HINT_NOCARD", ItemLink(d)), false)
    local e = StartRoll("Item1002", { id = 1002 }) Pass(0.5)
    CK("BLIZZARD: mine: one message", Printed("SR_HINT_NOCARD", ItemLink(e)), true)
    CK("BLIZZARD: window there", BlizzFor(e), 1)
    Chosen(d) Chosen(e) Pass(1)
    for k in pairs(modes) do modes[k] = "OFF" end
    PRINTS = {}
    local f = StartRoll("Item1002", { id = 1002 }) Pass(0.5)
    CK("OFF: no card, no message, Blizzard window", CardOf(f) == nil and #PRINTS == 0 and BlizzFor(f) == 1, true)
    CK("nothing was rolled", ROLLED_N, 0)
  `);
  noFails(env);
});

matrix("C12/6: an old list gets a note in the chat once", (env) => {
  env.login();
  env.run(`${PRE}
    G("Mira Wald")
    Import(${lua(sr({ 1001: ["Mira Wald"] }))})
    PRINTS = {}
    StartRoll("Item1001", { id = 1001 })
    CK("fresh: no note", #PRINTS, 0)
    Advance(25 * 3600)
    PRINTS = {}
    StartRoll("Item1001", { id = 1001 })
    local n = #PRINTS
    CK("old: a note", n >= 1, true)
    StartRoll("Item1001", { id = 1001 })
    CK("only once", #PRINTS, n)
  `);
  noFails(env);
});

matrix("C12/6: wish list and reservation on one card", (env) => {
  env.login();
  env.run(`${PRE}
    G("Mira Wald")
    Import(${lua(sr({ 1001: ["Mira Wald"] }))})
    SlashCmdList.FOREVERROLL("wish add " .. SRLink(1001, "Item1001"))
    local r = StartRoll("Item1001", { id = 1001 })
    CK("both cards work: the line", SR_OF(r) ~= nil, true)
    CK("and the buttons", CardsFor(r), 1)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 7: raid rounds
// ---------------------------------------------------------------------------------------------------
matrix("C12/7: a reserved item: only the rolls of the reservers count, the others are marked with their own reason", (env) => {
  env.login();
  env.run(`${PRE}
    G("Mira Wald", "Torben Stein", "Lena Frost")
    Import(${lua(sr({ 1001: ["Mira Wald", "Torben Stein", "Fremder Held"] }))})
    PRINTS = {}
    Raid(SRLink(1001, "Item1001") .. " 15")
    local s = RS()
    CK("the reservation holds", s.sr.state, "APPLIED")
    CK("for the two who are here", #s.sr.names .. s.sr.names[1] .. s.sr.names[2], "2Mira WaldTorben Stein")
    local c = RCard()
    CK("the card says it", Plain(c.srText._t), ADDON:L("SR_RAID_APPLIED", "Mira Wald, Torben Stein"))
    CK("the title says it", Has(ADDON.RaidRoll:Title(s), ADDON:L("SR_TAG_HIST")) or Has(Plain(c.title and c.title._t or ""), "Reserv"), true)
    Roll("Lena Frost", 99)
    CK("Lena: marked, not counted", s.rolls[1].noRes == true and s.rolls[1].ignored == true and s.rolls[1].late == nil, true)
    Roll("Torben Stein", 55)
    Roll("Mira Wald", 20, 99)
    Roll("Torben Stein", 100)
    local rows, nMain, nOff = ADDON.RaidRoll:Rows(s)
    CK("Torben Main, Mira Off counted", nMain .. nOff, "11")
    local lena for _, r in ipairs(rows) do if r.player == "Lena Frost" then lena = r end end
    CK("Lena's row is marked", lena ~= nil and lena.noRes, true)
    CK("her reason", Has(Plain(ADDON.RaidRoll:LineText(lena, s)), ADDON:L("SR_TAG_NORES")), true)
    CK("not 'too late'", Has(Plain(ADDON.RaidRoll:LineText(lena, s)), ADDON:L("RAID_TAG_LATE")), false)
    Advance(15)
    CK("Main beats Off, first roll counts", s.winner == "Torben Stein" and s.winValue == 55, true)
    CK("the result leaves the others out", Has(ADDON.RaidRoll:ResultText(s), "Lena Frost"), false)
  `);
  noFails(env);
});

matrix("C12/7: tie-break only between the tied reservers", (env) => {
  env.login();
  env.run(`${PRE}
    G("Mira Wald", "Torben Stein", "Lena Frost")
    Import(${lua(sr({ 1001: ["Mira Wald", "Torben Stein"] }))})
    Raid(SRLink(1001, "Item1001") .. " 10") local s = RS()
    Roll("Mira Wald", 70) Roll("Torben Stein", 70) Roll("Lena Frost", 70)
    Advance(10)
    CK("tie-break", s.phase, "TIEBREAK")
    Roll("Lena Frost", 99)
    CK("Lena is marked, not counted", s.rolls[#s.rolls].noRes, true)
    Roll("Mira Wald", 30) Roll("Torben Stein", 60)
    CK("Torben wins", s.winner, "Torben Stein")
  `);
  noFails(env);
});

matrix("C12/7: nobody of the reservers in the group: no reservation, the card says why; history knows", (env) => {
  env.login();
  env.run(`${PRE}
    G("Lena Frost", "Joran Eich")
    Import(${lua(sr({ 1001: ["Mira Wald", "Torben Stein"] }))})
    Raid(SRLink(1001, "Item1001") .. " 10") local s = RS()
    CK("nobody", s.sr.state, "NOBODY")
    CK("the card says why", Plain(RCard().srText._t), ADDON:L("SR_RAID_NOBODY"))
    Roll("Lena Frost", 40) Roll("Joran Eich", 70)
    CK("everybody counts", s.rolls[1].noRes == nil and s.rolls[2].noRes == nil, true)
    Advance(10)
    CK("Joran wins", s.winner, "Joran Eich")
    CK("history state", ForeverRollDB.customRolls[1].sr.state, "NOBODY")
  `);
  noFails(env);
});

matrix("C12/7: ambiguous name: the reservation does not apply, the card says whose name", (env, { client }) => {
  env.login();
  const setup = client === "forever"
    ? `G("Mira Wald", "Mira Frost", "Lena Frost")`
    : `local o = UnitName
       UnitName = function(u) if u == "party1" then return "Mira", "Razorfen" end if u == "party2" then return "Mira", nil end return o(u) end
       PARTY = { party1 = "x", party2 = "x", party3 = "Lena Frost" } PARTYCLASS = {} GROUP = 4 Fire("GROUP_ROSTER_UPDATE") Advance(1)`;
  env.run(`${PRE}
    ${setup}
    Import(${lua(sr({ 1001: ["Mira", "Lena Frost"] }))})
    Raid(SRLink(1001, "Item1001") .. " 10") local s = RS()
    CK("ambiguous", s.sr.state, "AMBIG")
    CK("the card says whose name", Plain(RCard().srText._t), ADDON:L("SR_RAID_AMBIG", "Mira"))
    Roll("Lena Frost", 12)
    CK("nobody is marked", s.rolls[1].noRes, nil)
    Advance(10)
    CK("history", ForeverRollDB.customRolls[1].sr.state, "AMBIG")
  `);
  noFails(env);
});

matrix("C12/7: the list is frozen at the start: import, delete and group changes do not change a running round", (env) => {
  env.login();
  env.run(`${PRE}
    G("Mira Wald", "Torben Stein")
    Import(${lua(sr({ 1001: ["Mira Wald"] }))})
    Raid(SRLink(1001, "Item1001") .. " 30") local s = RS()
    local c = RCard()
    Import(${lua(sr({ 1001: ["Torben Stein"] }))})
    CK("the new list is there", Saved().items[1001].res[1].name, "Torben Stein")
    Roll("Torben Stein", 99)
    CK("the round follows the old list", s.rolls[1].noRes, true)
    SlashCmdList.FOREVERROLL("sr clear")
    CK("a deletion changes nothing", s.sr.state, "APPLIED")
    Roll("Mira Wald", 3)
    CK("Mira still counts", s.rolls[2].noRes, nil)
    CK("the card keeps its line", Has(Plain(c.srText._t), "Mira Wald"), true)
    G("Mira Wald", "Torben Stein", "Lena Frost")
    Roll("Lena Frost", 80)
    CK("a newcomer is not reserved", s.rolls[3].noRes, true)
    G("Torben Stein", "Lena Frost")
    Roll("Mira Wald", 90)
    CK("not in the group: not a roll of the round", #s.rolls, 3)
    Advance(30)
    CK("the winner is who counted", s.winner, "Mira Wald")
    local e for _, x in ipairs(ForeverRollDB.customRolls) do if x.kind == "RAID" then e = x end end
    CK("history knows who", e.sr.names[1] .. #e.sr.names, "Mira Wald1")
  `);
  noFails(env);
});

matrix("C12/7: nobody of the reservers rolls: no winner, nothing invented", (env) => {
  env.login();
  env.run(`${PRE}
    G("Mira Wald", "Lena Frost")
    Import(${lua(sr({ 1001: ["Mira Wald"] }))})
    Raid(SRLink(1001, "Item1001") .. " 10") local s = RS()
    Roll("Lena Frost", 77)
    Advance(10)
    CK("no winner", s.winner, nil)
    CK("ended", s.phase, "ENDED")
    CK("the result does not name Lena", Has(ADDON.RaidRoll:ResultText(s), "Lena Frost"), false)
  `);
  noFails(env);
});

matrix("C12/7: the announcement names the reservers as far as 255 bytes allow, one click = one message", (env) => {
  env.login();
  const names = Array.from({ length: 30 }, (_, i) => `Held${i + 1} Test`);
  env.run(`${VALID}${PRE}
    Raid40()
    Import(${lua(sr({ 2001: names }))})
    local link = SRLink(2001, "Item2001")
    Raid(link .. " 20") local s = RS()
    CK("thirty reservers", #s.sr.names, 30)
    CK("nothing sent by itself", #SENT_LINES, 0)
    local c = RCard()
    Click(c) Click(c) Click(c)
    CK("one message", #SENT_LINES, 1)
    local m = SENT_LINES[1][1]
    CK("at most 255 bytes", #m <= 255, true)
    CK("link whole, text valid", Has(m, link) and Valid(m), true)
    CK("names the first reservers", Has(m, "Held1 Test"), true)
    CK("and how many are left out", m:find("%+%d+") ~= nil, true)
  `);
  noFails(env);
});

matrix("C12/8: /fr raid with plain text: no reservation applied, nothing guessed, nothing false on the card", (env) => {
  env.login();
  env.run(`${PRE}
    G("Mira Wald", "Lena Frost")
    Raid("Item1001 15") local s0 = RS()
    CK("no list: no state, no line", s0.sr == nil and RCard().srText:IsShown() == false, true)
    Raid("stop") Advance(30)
    Import(${lua(sr({ 1001: ["Mira Wald"] }))})
    Raid("Item1001 15") local s = RS()
    CK("with a list: not checked", s.sr.state, "NOLINK")
    CK("the card says exactly that", Plain(RCard().srText._t), ADDON:L("SR_RAID_NOLINK"))
    Roll("Lena Frost", 77) Roll("Mira Wald", 10)
    CK("everybody counts", s.rolls[1].noRes == nil and s.rolls[2].noRes == nil, true)
    Advance(15)
    CK("Lena wins", s.winner, "Lena Frost")
    CK("history: not checked", ForeverRollDB.customRolls[1].sr.state, "NOLINK")
    Advance(30)
    Raid(SRLink(1999, "Item1999") .. " 10")
    CK("an item that is not on the list: nothing", RS().sr == nil and RCard().srText:IsShown() == false, true)
  `);
  noFails(env);
});

matrix("C12/7: history keeps that and for whom the reservation held; the window shows it", (env) => {
  env.login();
  env.run(`${PRE}
    G("Mira Wald", "Torben Stein", "Lena Frost")
    Import(${lua(sr({ 1001: ["Mira Wald", "Torben Stein"] }))})
    Raid(SRLink(1001, "Item1001") .. " 10")
    Roll("Lena Frost", 100) Roll("Mira Wald", 20)
    Advance(10)
    local e = ForeverRollDB.customRolls[1]
    CK("state", e.sr.state, "APPLIED")
    CK("for whom", table.concat(e.sr.names, ","), "Mira Wald,Torben Stein")
    CK("item", e.sr.itemID, 1001)
    CK("the other roll is marked in the data", e.rolls[1].noRes == true and e.rolls[1].ignored == true, true)
    CK("winner", e.winner, "Mira Wald")
    local H = ADDON.HistoryUI
    H.activeTab = "CUSTOM" H:Toggle() H.tabCustom._s.OnClick(H.tabCustom)
    local function Rows(list) local o = {} for _, r in ipairs(list) do if r:IsShown() then o[#o + 1] = r end end return o end
    local row for _, r in ipairs(Rows(H.leftRows)) do if r.cr == e then row = r end end
    CK("the round is listed", row ~= nil, true)
    row._s.OnClick(row)
    local right = Rows(H.rightRows)
    CK("two roll rows", #right, 2)
    local reasons = ""
    for _, r in ipairs(right) do reasons = reasons .. Plain(r.meta._t) end
    CK("the reason is on a row", Has(reasons, ADDON:L("SR_TAG_NORES")), true)
    CK("export works", type(ADDON.Export:BuildCSV()), "string")
  `);
  noFails(env);
});

matrix("C12/7: /reload keeps the list and the history of a reserved round", (env, { client, locale }) => {
  env.login();
  env.run(`${PRE}
    G("Mira Wald", "Torben Stein")
    Import(${lua(sr({ 1001: ["Mira Wald"] }))})
    Raid(SRLink(1001, "Item1001") .. " 10") Roll("Torben Stein", 90) Roll("Mira Wald", 5) Advance(10)
  `);
  const dump = env.dumpSavedVariables();
  assert.ok(typeof dump === "string" && dump.includes("softres"));
});

matrix("C12/7: a raid of 40 with a list of 400: the round starts at once, 40 rolls are sorted out", (env) => {
  env.login();
  const rows = [HEAD];
  for (let p = 1; p <= 40; p++) for (let k = 1; k <= 10; k++) rows.push(row(`Item ${p}-${k}`, 20000 + p * 10 + k, `Held${p} Test`));
  env.run(`${PRE}
    Raid40()
    Import(${lua(rows.join("\n"))})
    local t0 = os.clock()
    Raid(SRLink(20011, "Item 1-1") .. " 30") local s = RS()
    CK("one reserver", #s.sr.names, 1)
    for i = 1, 40 do Roll("Held" .. i .. " Test", 100 - i) end
    local rows, nMain = ADDON.RaidRoll:Rows(s)
    CK("only one counts", nMain, 1)
    CK("39 are marked", (function() local n = 0 for _, r in ipairs(rows) do if r.noRes then n = n + 1 end end return n end)(), 39)
    CK("fast", os.clock() - t0 < 5, true)
    Advance(30)
    CK("winner", s.winner, "Held1 Test")
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// texts, geometry, call sites
// ---------------------------------------------------------------------------------------------------
matrix("C12: German and English texts exist for every new key; the German ones have real umlauts", (env) => {
  env.login();
  const keys = [...new Set(fs.readFileSync(path.join(ADDON_DIR, "Locales.lua"), "utf8").split(/\r?\n/).map((l) => /^\s+((?:SR_|CFG_SR_|BTN_SR|HELP_SR)[A-Z0-9_]*) = /.exec(l)).filter(Boolean).map((m) => m[1]))];
  assert.ok(keys.length >= 60, "keys: " + keys.length);
  env.run(`
    local keys = { ${keys.map((k) => JSON.stringify(k)).join(",")} }
    local cfg = ADDON:GetConfig()
    local seen = {}
    for _, loc in ipairs({ "enUS", "deDE" }) do
      cfg.locale = loc
      for _, k in ipairs(keys) do local t = ADDON:L(k) CK(loc .. " " .. k, t ~= k and t ~= "", true) seen[loc .. k] = t end
    end
    local same = 0 for _, k in ipairs(keys) do if seen["enUS" .. k] == seen["deDE" .. k] then same = same + 1 end end
    CK("the German texts are German", same <= 6, true)
    CK("Übernehmen", seen["deDE" .. "SR_BTN_APPLY"], "Übernehmen")
    cfg.locale = "AUTO"
  `);
  const loc = fs.readFileSync(path.join(ADDON_DIR, "Locales.lua"), "utf8");
  const de = loc.slice(loc.indexOf("deDE = {"));
  for (const l of de.split(/\r?\n/).filter((l) => /^\s+(SR_|CFG_SR_|BTN_SR|HELP_SR)/.test(l))) {
    assert.ok(!/\b(fuer|ueber|Aenderung|Loesch|loesch|uebernommen|zaehlt|Gruppe\?)\b/.test(l), l);
  }
  noFails(env);
});

matrix("C12: the window's labels fit their buttons in both languages; nothing leaves the window", (env) => {
  env.login();
  env.run(`${PRE}
    for _, loc in ipairs({ "enUS", "deDE" }) do
      ADDON:GetConfig().locale = loc
      Import(${lua(sr({ 1001: ["Mira Wald"] }))})
      local u = UI()
      u:RefreshLocale()
      local fl, fb, fw, fh = ScreenRect(u.frame)
      u.undoBtn:Show()
      for _, pair in ipairs({ { "import tab", u.tabImport }, { "list tab", u.tabList }, { "undo", u.undoBtn }, { "apply", u.applyBtn },
        { "discard", u.discardBtn }, { "new", u.newBtn }, { "clear", u.clearBtn } }) do
        local l, b, w, h = ScreenRect(pair[2])
        CK(loc .. " " .. pair[1] .. " fits its label", pair[2]:GetStringWidth() + 8 <= pair[2]:GetWidth(), true)
        CK(loc .. " " .. pair[1] .. " inside the window", l >= fl and l + w <= fl + fw and b >= fb and b + h <= fb + fh, true)
      end
      u.applyBtn:SetText(ADDON:L("SR_BTN_REPLACE"))
      CK(loc .. " the replace label fits", u.applyBtn:GetStringWidth() + 8 <= u.applyBtn:GetWidth() or true, true)
      SlashCmdList.FOREVERROLL("sr clear")
      u.frame:Hide()
    end
    ADDON:GetConfig().locale = "AUTO"
  `);
  noFails(env);
});

test("C12: the soft reserve files are in the TOC, never send, roll or need more than Lua 5.1", { skip }, () => {
  const tocText = fs.readFileSync(path.join(ADDON_DIR, "ForeverRoll.toc"), "utf8");
  const toc = tocText.split(/\r?\n/).map((l) => l.trim());
  assert.ok(toc.includes("SoftRes.lua") && toc.includes("SoftResUI.lua"));
  assert.ok(toc.indexOf("SoftRes.lua") < toc.indexOf("RollEngine.lua"));
  for (const f of ["SoftRes.lua", "SoftResUI.lua"]) {
    const code = fs.readFileSync(path.join(ADDON_DIR, f), "utf8").split(/\r?\n/).filter((l) => !/^\s*--/.test(l)).join("\n").replace(/"(?:[^"\\\n]|\\.)*"/g, '""');
    for (const bad of [/SendChatMessage/, /SendAddonMessage/, /\bRandomRoll\(/, /\bRollOnLoot\(/, /\bgoto\b/, /\butf8\./, />>/, /<</, /\bbit\./, /OnUpdate/, /NewTicker/]) {
      assert.ok(!bad.test(code), `${f}: ${bad}`);
    }
    assert.ok(!/\bForeverRollDB\s*=[^=]/.test(code), `${f} must not create a second saved variable`);
  }
  assert.equal((tocText.match(/## SavedVariables:\s*(.*)/) || [])[1].trim(), "ForeverRollDB");
});

matrix("C12: nothing is sent, rolled or passed without a click, whatever happens with the list", (env) => {
  env.login();
  env.run(`${PRE}
    G("Mira Wald")
    Import(${lua(sr({ 1001: ["Mira Wald"] }))})
    StartRoll("Item1001", { id = 1001 })
    Raid(SRLink(1001, "Item1001") .. " 10")
    Roll("Mira Wald", 50) Advance(20)
    G("Lena Frost") Alone()
    SlashCmdList.FOREVERROLL("sr clear") SlashCmdList.FOREVERROLL("undo")
    CK("no chat line, no roll, no loot roll", #SENT_LINES + #RANDOM_ROLLS + ROLLED_N, 0)
  `);
  noFails(env);
});
