// ForeverRoll: defects found while reviewing the options window, the selection menu and the history window.
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

matrix("options: no two controls of a page lie on top of each other, and all stay inside the page (6c: pages with a scroll, not tabs with fixed coordinates)", (env) => {
  env.login();
  env.run(`
    local C = ADDON.ConfigUI
    C:Toggle()
    local function chars(s) s = tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") return select(2, s:gsub("[%z\\1-\\127\\194-\\244][\\128-\\191]*", "")) end
    local total = 0
    for i, cat in ipairs(C.cats) do
      local page, H = C.panels[i], cat.layout.height
      local rects = {}
      local function add(name, x, y, w, h) rects[#rects + 1] = { name = name, x = x, y = -y, w = w, h = h } end
      local function at(w) local _, rel, _, x, y = w:GetPoint(1) return rel, x, y end
      for _, c in ipairs(C.controls) do
        if c.cat == i then
          local p, x, y = at(c.widget)
          CK("anchored to its page", p, page)
          local w, h = c.widget:GetWidth(), c.widget:GetHeight()
          if c.kind == "CHECK" then w = 26 + chars(c.label:GetText()) * 5.6 end
          if c.kind == "SLIDER" then local _, _, ty = at(c.title) h = (y - ty) + 18 y = ty end
          add(tostring(c.key or c.kind), x, y, w, h)
        end
      end
      for _, b in ipairs(C.actionButtons) do if b.cat == i then local p, x, y = at(b.btn) add(b.labelKey, x, y, b.btn:GetWidth(), b.btn:GetHeight()) end end
      for _, h in ipairs(C.headers) do if h.cat == i then local p, x, y = at(h.fs) add(h.key, x, y, chars(h.fs:GetText()) * 7, 13) end end
      for _, it in ipairs(cat.layout.items) do if it.kind == "PREVIEW" then local p, x, y = at(it.frame) add("PREVIEW", x, y, it.frame:GetWidth(), it.frame:GetHeight()) end end
      total = total + #rects
      for ai, a in ipairs(rects) do
        CK("inside: " .. cat.id .. "/" .. a.name, a.x >= 0 and a.y >= 0 and a.x + a.w <= C.CONTENT_W and a.y + a.h <= H, true)
        for j = ai + 1, #rects do
          local b = rects[j]
          if a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h then
            CK("overlap " .. cat.id .. ": " .. a.name .. " / " .. b.name, true, false)
          end
        end
      end
    end
    CK("enough controls", total > 60, true)
  `);
  noFails(env);
});

matrix("options: every armed two-click button falls back, also when several are armed or the window closes", (env) => {
  env.login();
  env.run(`
    local C = ADDON.ConfigUI
    local function click(b) b._s.OnClick(b, "LeftButton") end
    ForeverRollDB.runs = { { id = "a", startedAt = 1, items = {} } }
    C:Toggle()
    click(C.clearBtn) Pass(1) click(C.resetBtn) Pass(6)
    CK("clear fell back", C.clearConfirmArmed, false) CK("reset fell back", C.resetConfirmArmed, false)
    click(C.clearBtn) C:Toggle() C:Toggle()
    CK("closing the window falls back", C.clearConfirmArmed, false)
    CK("history untouched", #ForeverRollDB.runs, 1)
    -- "delete profile" armed, then another profile chosen: the next click must not delete that one
    ADDON:SetProfile("One", true) ADDON:SetProfile("Two", true)
    local del for _, c in ipairs(C.controls) do if c.deleteBtn then del = c.deleteBtn end end
    click(del) ADDON:SetProfile("One") click(del)
    CK("One still exists", type(ForeverRollDB.profiles.One), "table")
  `);
  noFails(env);
});

matrix("options: switching a main option greys its dependents at once", (env) => {
  env.login();
  env.run(`
    local C = ADDON.ConfigUI C:Toggle()
    local main, dep
    for _, c in ipairs(C.controls) do if c.key == "soundEnabled" then main = c.widget elseif c.key == "soundOnWin" then dep = c.widget end end
    CK("on", dep.frDisabled, false)
    main:SetChecked(false) main._s.OnClick(main) CK("off at once", dep.frDisabled, true)
    main:SetChecked(true) main._s.OnClick(main) CK("on at once", dep.frDisabled, false)
  `);
  noFails(env);
});

matrix("menus: closing the window closes its menu and the click catcher, and long lists can be scrolled", (env) => {
  env.login();
  env.run(`
    local M, C, H = ADDON.ChoiceMenu, ADDON.ConfigUI, ADDON.HistoryUI
    C:Toggle()
    M:Show(nil, { { label = "a", value = 1 } }, function() end)
    C.frame:Hide() CK("menu gone", M:IsShown(), false) CK("catcher gone", M.frame.catcher:IsShown(), false)
    ForeverRollDB.runs = { { id = "a", startedAt = 1, items = {} } }
    H:Toggle() H.leftRows[1]._s.OnMouseUp(H.leftRows[1], "RightButton") CK("open", H.menu:IsShown(), true)
    H.frame:Hide() CK("history menu gone", H.menu:IsShown(), false) CK("its catcher gone", H.menu.catcher:IsShown(), false)
    local items, got = {}, nil
    for i = 1, 40 do items[i] = { label = "Font " .. i, value = i } end
    M:Show(nil, items, function(it) got = it.value end)
    for _ = 1, 60 do M.frame._s.OnMouseWheel(M.frame, -1) end
    local last for _, b in ipairs(M.frame.buttons) do if b:IsShown() then last = b end end
    last._s.OnClick(last) CK("the last entry is reachable", got, 40)
    items[30].current = true M:Show(nil, items, function() end)
    local seen for _, b in ipairs(M.frame.buttons) do if b.item and b.item.value == 30 then seen = true end end
    CK("the current entry is in view", seen, true)
  `);
  noFails(env);
});

matrix("accent: the picker keeps writing into the profile it was opened for", (env) => {
  env.login();
  env.run(`
    ADDON:GetConfig().theme = "ARCANE"
    ADDON:PickAccent() ADDON:SetProfile("Other", true)
    ADDON:GetConfig().theme = "EMERALD"
    PickColor(1, 0, 0) CK("other profile untouched", ADDON:GetConfig().theme, "EMERALD")
    CancelPicker() CK("still untouched", ADDON:GetConfig().theme, "EMERALD")
    ADDON:SetProfile("Default") CK("restored", ADDON:GetConfig().theme, "ARCANE")
  `);
  noFails(env);
});

matrix("history: the row height leaves room for long participant names", (env) => {
  env.login();
  env.run(`
    local parts = {}
    for i = 1, 25 do parts[i] = { name = "Maximiliana Sturmwanderer", rollType = "GREED", rollValue = 100 } end
    ForeverRollDB.runs = { { id = "a", instanceID = 5, startedAt = 1, items = { { itemName = "X", quality = 3, outcome = "ALL_PASSED", participants = parts }, { itemName = "Y", quality = 3, outcome = "ALL_PASSED", participants = {} } } } }
    local H = ADDON.HistoryUI H:Toggle()
    -- at least 43 characters per participant at about 5.3 pixels, 388 pixels per line, 12 pixels per line
    CK("high enough", H.rightH[1] >= 46 + 12 * math.ceil(25 * 43 * 5.3 / 388), true)
    CK("short entry stays small", H.rightH[2], 52)
  `);
  noFails(env);
});
