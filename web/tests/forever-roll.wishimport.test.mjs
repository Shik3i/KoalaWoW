// ForeverRoll: the text import of the wish list. Parser, preview, adding in one step, one undo, the window and /fr wish import.
import test from "node:test";
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";
import { readFileSync } from "node:fs";

const PRE = `
  local W = ADDON.Wishlist
  function Plan(t) return W:PlanImport(t) end
  function Ids(t) local p = Plan(t) return table.concat(p.new, ",") end
`;

matrix("wish import: every format, once, and no numbers out of prose", (env) => {
  env.login();
  env.run(`${PRE}
    CK("link", Ids(Link(19019, "Thunderfury")), "19019")
    CK("link as a chat box gives it (doubled bars)", Ids("||cff0070dd||Hitem:12345::::::::60:::::::||h[Name]||h||r"), "12345")
    CK("item string", Ids("item:555::::::::::::1:1234"), "555")
    CK("wowhead", Ids("https://www.wowhead.com/item=777/some-name"), "777")
    CK("wowhead with a locale", Ids("https://www.wowhead.com/de/item=778/ein-name"), "778")
    CK("wowhead classic", Ids("https://www.wowhead.com/classic/item=779"), "779")
    CK("ids on a line", Ids("101, 102; 103  104"), "101,102,103,104")
    CK("ids one per line, windows breaks", Ids("201\\r\\n202\\r\\n\\r\\n203"), "201,202,203")
    CK("several links in a row", Ids(Link(1, "A") .. Link(2, "B") .. " " .. Link(3, "C")), "1,2,3")
    CK("mixed", Ids("Best:\\n" .. Link(31, "A") .. "\\nitem=32\\n33 34"), "31,32,33,34")
    CK("prose numbers are ignored", Ids("+12 Stamina\\nLevel 60 gear\\n60% hit\\nPhase 2"), "")
    CK("a bare number inside a sentence", Ids("get 4500 gold"), "")
    CK("empty", Ids(""), "")
    CK("nil", Ids(nil), "")
    local p = Plan("5 6 5\\n" .. Link(6, "x") .. "\\nitem:5")
    CK("duplicates counted once each", #p.new, 2)
    CK("duplicates reported", p.dup, 3)
    local n = Plan("[Hand of Justice]\\nSome guide text\\n[Ashkandi, Greatsword of the Brotherhood] 4")
    CK("a name without an ID is reported", #n.names, 2)
    CK("and the ID next to it is taken", #n.new, 0) -- "4" shares a line with text: not a list of numbers
  `);
  assert.deepEqual(env.eval("FAILS"), []);
});

matrix("wish import: unknown IDs, known entries, the limit", (env) => {
  env.login();
  env.run(`${PRE}
    ITEMDATA[900] = { unknown = true }
    local p = Plan("900 901 0 5000000")
    CK("only the known one", table.concat(p.new, ","), "901")
    CK("unknown and out of range", #p.invalid, 3)

    W:Toggle(Link(910, "Schon da"))
    p = Plan("910 911")
    CK("already on the list", p.known, 1)
    CK("new", table.concat(p.new, ","), "911")

    -- fill up to the limit
    local t = W:Mine(true)
    for i = 1, 198 do t[20000 + i] = { id = 20000 + i, name = "x", addedAt = 1 } end
    CK("count", W:Count(), 199)
    p = Plan("930 931 932")
    CK("one fits", #p.new, 1)
    CK("two do not", p.over, 2)
    CK("room", p.room, 1)
    CK("the summary says so", W:ImportSummary(p):find("200", 1, true) ~= nil, true)
  `);
  assert.deepEqual(env.eval("FAILS"), []);
});

matrix("wish import: nothing before Add, one step, one undo, entries untouched", (env) => {
  env.login();
  env.run(`${PRE}
    W:Toggle(Link(910, "Meins"))
    local mine = W:Mine()[910]
    local p = Plan("940 941 942 910")
    CK("planning saves nothing", W:Count(), 1)
    CK("added", W:ApplyImport(p), 3)
    CK("count", W:Count(), 4)
    CK("the old entry is the same table", W:Mine()[910] == mine, true)
    CK("an entry", W:Mine()[940].id, 940)
    CK("order of the text: the first is on top", W:List()[1].id, 940)
    CK("one step to take back", #ADDON.History.undoStack, 1)
    CK("a second import of the same text adds nothing", W:ApplyImport(Plan("940 941")), 0)
    CK("and leaves no step", #ADDON.History.undoStack, 1)
    CK("undo", ADDON.History:Undo(), "WISH_IMPORT")
    CK("exactly the imported ones are gone", W:Count(), 1)
    CK("the earlier one stays", W:Has(910), true)
    CK("an empty plan", W:ApplyImport(nil), 0)
  `);
  assert.deepEqual(env.eval("FAILS"), []);
});

matrix("wish import: a name arrives later, once the client has the item", (env) => {
  env.login();
  env.run(`${PRE}
    W:ApplyImport(Plan("950"))
    local e = W:Mine()[950]
    CK("first only the ID", W:Describe(e), "item:950")
    CK("the data was requested", LOADREQ[#LOADREQ], 950)
    ITEMINFO[950] = { "Schwert der Tests", 4, 134400 }
    CK("now the name", W:Describe(e), "Schwert der Tests")
    CK("and the link is kept", e.link:find("|Hitem:950", 1, true) ~= nil, true)
    ITEMINFO[951] = { "Gleich da", 3, 134400 }
    W:ApplyImport(Plan("951"))
    CK("a cached item has it at once", W:Mine()[951].name, "Gleich da")
  `);
  assert.deepEqual(env.eval("FAILS"), []);
});

matrix("wish import: the window, the button and /fr wish import", (env) => {
  env.login();
  env.run(`${PRE}
    local UI = ADDON.HistoryUI
    UI:ShowTab("WISH")
    CK("the button is on the wish tab", UI.wishBtn:IsShown(), true)
    UI:ShowTab("ALL")
    CK("and not elsewhere", UI.wishBtn:IsShown(), false)
    CK("no window before it is asked for", UI.wishImport, nil)

    SlashCmdList["FOREVERROLL"]("wish import 960 961")
    local f = UI.wishImport
    CK("the slash opens it", f:IsShown(), true)
    CK("with the text", f.edit:GetText(), "960 961")
    CK("two new", #f.plan.new, 2)
    CK("Add is on", f.apply:IsEnabled(), true)
    CK("nothing saved yet", W:Count(), 0)
    f.apply:Click()
    CK("added", W:Count(), 2)
    CK("closed", f:IsShown(), false)
    CK("the text is gone", f.edit:GetText(), "")

    UI:ShowWishImport()
    CK("empty text: Add is off", f.apply:IsEnabled(), false)
    f.edit:SetText("[Name only]")
    f.edit:GetScript("OnTextChanged")(f.edit)
    CK("a name alone is not enough", f.apply:IsEnabled(), false)
    local esc = false
    for _, n in ipairs(UISpecialFrames) do if n == "ForeverRollWishImportFrame" then esc = true end end
    CK("Escape closes it", esc, true)
  `);
  assert.deepEqual(env.eval("FAILS"), []);
});

test("wish import: English and German have the same texts", () => {
  const src = readFileSync(new URL("../../addon/ForeverRoll/Locales.lua", import.meta.url), "utf8");
  const keys = [...src.matchAll(/^\s+((?:WISH_IMP_\w+)|BTN_WISH_IMPORT) = /gm)].map((m) => m[1]);
  const count = (k) => keys.filter((x) => x === k).length;
  for (const k of new Set(keys)) assert.equal(count(k), 2, `${k}: one text per language`);
});
