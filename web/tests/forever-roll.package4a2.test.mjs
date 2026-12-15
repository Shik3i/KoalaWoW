// ForeverRoll package 4a, second part: E5 (text widths), E6 (custom accent), D7 (options window), D4 (history lists), D5 (statistics).
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

// ---------------------------------------------------------------------------------------------------
// E5: buttons follow the text
// ---------------------------------------------------------------------------------------------------
const BUTTON_CHECK = `
  local function buttons(card)
    local o = {}
    for _, b in ipairs({ card.btnNeed, card.btnGreed, card.btnDE, card.btnPass }) do if b:IsShown() then o[#o + 1] = b end end
    return o
  end
  function CheckButtons(tag, card)
    local cl, _, cw = ScreenRect(card)
    local list = buttons(card)
    CK(tag .. ": buttons shown", #list >= 3, true)
    local prevRight
    for _, b in ipairs(list) do
      local l, _, w = ScreenRect(b)
      local text = b.text:GetText() or ""
      local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
      local fits = b.text:GetStringWidth() + 8 <= w + 0.5
      CK(tag .. ": " .. plain .. " fits its button", fits, true)
      CK(tag .. ": " .. plain .. " inside the card", l >= cl - 0.5 and l + w <= cl + cw + 0.5, true)
      if prevRight then CK(tag .. ": " .. plain .. " does not overlap", l >= prevRight - 0.5, true) end
      prevRight = l + w
      -- a shortened label always ends in a dot and the tooltip still holds the full word
      if plain:sub(-1) == "." then CK(tag .. ": full text reachable", b.labelKey ~= nil and ADDON:L(b.labelKey) ~= plain, true) end
    end
  end
`;

matrix("E5: the buttons of a compact row and of a 280 px card fit their text, with four buttons, at 100 and 140 percent", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE') Advance(200)
    ${BUTTON_CHECK}
    local cfg = ADDON:GetConfig()
    for _, scale in ipairs({ 100, 140 }) do
      cfg.fontScale = scale
      -- a compact row (the default in raids)
      cfg.contextModes.WORLD = "COMPACT"
      cfg.cardWidth = 280
      local r = StartRoll("Row" .. scale, { de = true })
      CheckButtons("compact " .. scale, CardOf(r))
      Chosen(r)
      -- a full card at the narrowest width with all four buttons
      cfg.contextModes.WORLD = "FULL"
      ADDON.RollStageUI:ApplyLayout()
      local r2 = StartRoll("Card" .. scale, { de = true })
      CheckButtons("full " .. scale, CardOf(r2))
      Chosen(r2)
      Advance(60)
    end
  `);
  noFails(env);
});

matrix("E5: category buttons and option buttons of the options window fit their text in both languages", (env) => {
  env.login();
  env.run(`
    local cfg = ADDON:GetConfig()
    ADDON.ConfigUI:Toggle()
    for _, scale in ipairs({ 100, 140 }) do
      cfg.fontScale = scale
      ADDON.ConfigUI:RefreshLocale()
      for i, t in ipairs(ADDON.ConfigUI.nav) do
        CK("category " .. i .. " at " .. scale, t:GetStringWidth() + 16 <= t:GetWidth(), true)
      end
      for _, c in ipairs(ADDON.ConfigUI.controls) do
        if c.kind == "CYCLE" then CK("cycle " .. c.widget._t .. " at " .. scale, c.widget:GetStringWidth() + 16 <= c.widget:GetWidth(), true) end
      end
      for _, a in ipairs(ADDON.ConfigUI.actionButtons) do
        CK("button " .. tostring(a.btn._t) .. " at " .. scale, a.btn:GetStringWidth() + 16 <= a.btn:GetWidth(), true)
      end
    end
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// E6: custom accent
// ---------------------------------------------------------------------------------------------------
matrix("E6: a too dark accent is lightened until it reads, a bright one stays", (env) => {
  env.login();
  env.run(`
    local function lum(r, g, b) return 0.299 * r + 0.587 * g + 0.114 * b end
    local r, g, b = ADDON:ClampAccent(0, 0, 0)
    CK("black is lifted", lum(r, g, b) >= 0.349, true)
    r, g, b = ADDON:ClampAccent(0.05, 0.02, 0.2)
    CK("dark blue is lifted", lum(r, g, b) >= 0.349, true)
    r, g, b = ADDON:ClampAccent(0.9, 0.8, 0.1)
    CK("bright stays", r == 0.9 and g == 0.8 and b == 0.1, true)
    r, g, b = ADDON:ClampAccent(nil, "x", 7)
    CK("garbage stays inside 0..1", r >= 0 and r <= 1 and g >= 0 and g <= 1 and b >= 0 and b <= 1, true)
    local cfg = ADDON:GetConfig()
    cfg.theme = "CUSTOM" cfg.customAccent = { 0.9, 0.1, 0.1 }
    local t = ADDON:GetTheme()
    CK("accent", t.accent[1] > 0.89 and t.accent[2] < 0.12, true)
    CK("hex (the too dark red is lightened a little first)", t.accentHex, "e61d1d")
    CK("the win look differs from the normal one", t.winBorder[1] ~= t.border[1], true)
    CK("the win background is dark", lum(t.winBg[1], t.winBg[2], t.winBg[3]) < 0.25, true)
    cfg.customAccent = nil
    CK("a missing color falls back", ADDON:GetTheme().accent ~= nil, true)
  `);
  noFails(env);
});

matrix("E6: the picker applies live, cancel restores the old color and theme, open cards keep their single frame", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE') Advance(200)
    local cfg = ADDON:GetConfig()
    cfg.theme = "ARCANE" cfg.customAccent = { 0.2, 0.84, 0.56 }
    local r = StartRoll("Look")
    CK("one card", CardsFor(r), 1)
    CK("picker opened", ADDON:PickAccent(), true)
    CK("custom theme is on while picking", cfg.theme, "CUSTOM")
    PickColor(0.9, 0.2, 0.2)
    CK("live color", cfg.customAccent[1] > 0.89, true)
    CK("card still single", CardsFor(r), 1)
    PickColor(0.1, 0.1, 0.9)
    CancelPicker()
    CK("cancel restores the theme", cfg.theme, "ARCANE")
    CK("cancel restores the color", cfg.customAccent[1] == 0.2 and cfg.customAccent[2] == 0.84 and cfg.customAccent[3] == 0.56, true)
    CK("card still single after cancel", CardsFor(r), 1)
    ADDON:PickAccent() PickColor(0.3, 0.6, 0.9)
    CK("kept without cancel", cfg.theme == "CUSTOM" and cfg.customAccent[3] > 0.89, true)
    ADDON.ConfigUI:Toggle()
    local opts
    for _, c in ipairs(ADDON.ConfigUI.controls) do if c.key == "theme" then opts = c end end
    CK("the theme button names the custom theme", opts.widget._t:find(ADDON:L("THEME_CUSTOM"), 1, true) ~= nil, true)
    ColorPickerFrame = nil
    CK("no picker: reported, nothing breaks", ADDON:PickAccent(), false)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// D7: options window
// ---------------------------------------------------------------------------------------------------
matrix("D7: the options window and the history are built on the first open; everything before runs without errors", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE') Advance(200)
    CK("config not built", ADDON.ConfigUI.frame, nil)
    CK("history not built", ADDON.HistoryUI.frame, nil)
    CK("no frame by name", _G.ForeverRollConfigFrame == nil and _G.ForeverRollHistoryFrame == nil, true)
    ADDON.ConfigUI:Refresh() ADDON.ConfigUI:RefreshLocale() ADDON.HistoryUI:Refresh() ADDON.HistoryUI:RefreshLocale()
    ADDON:SetProfile("Zweit", true) ADDON:SetProfile("Default")
    ADDON:GetConfig().locale = ADDON:GetConfig().locale == "deDE" and "enUS" or "deDE"
    ADDON:ApplyConfigEverywhere()
    local r = StartRoll("Early") Chosen(r)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(r)))
    ADDON:ResetConfigToDefaults()
    CK("still not built", ADDON.ConfigUI.frame == nil and ADDON.HistoryUI.frame == nil, true)
    ADDON.HistoryUI:Toggle() ADDON.ConfigUI:Toggle()
    CK("built on open", ADDON.ConfigUI.frame ~= nil and ADDON.HistoryUI.frame ~= nil, true)
    CK("both shown", ADDON.ConfigUI.frame:IsShown() and ADDON.HistoryUI.frame:IsShown(), true)
  `);
  noFails(env);
});

matrix("D7: choices with three or more options open a menu; two options still switch; the profile button too", (env) => {
  env.login();
  env.run(`
    local cfg = ADDON:GetConfig()
    ADDON.ConfigUI:Toggle()
    local function ctrl(key) for _, c in ipairs(ADDON.ConfigUI.controls) do if c.key == key then return c end end end
    local th = ctrl("theme")
    th.widget._s.OnClick(th.widget)
    local m = ADDON.ChoiceMenu
    CK("menu open", m:IsShown(), true)
    local n = 0 for _, b in ipairs(m.frame.buttons) do if b:IsShown() then n = n + 1 end end
    CK("one entry per theme", n, 8) -- 6b: light, minimal and class colour came to the five of before
    m.frame.buttons[2]._s.OnClick(m.frame.buttons[2])
    CK("picked", cfg.theme, "CLASSIC_GOLD")
    CK("menu closed", m:IsShown(), false)
    local side = ctrl("growDirection")
    local before = cfg.growDirection
    side.widget._s.OnClick(side.widget)
    CK("two options just switch", cfg.growDirection ~= before and not m:IsShown(), true)
    -- fonts and sounds are menus as well
    local s = ctrl("soundChoices.WIN") s.widget._s.OnClick(s.widget)
    CK("sound menu", m:IsShown(), true) m.frame.catcher._s.OnClick(m.frame.catcher)
    CK("a click elsewhere closes it", m:IsShown(), false)
    s.widget._s.OnClick(s.widget) m.frame.buttons[3]._s.OnClick(m.frame.buttons[3])
    CK("sound chosen", cfg.soundChoices.WIN ~= nil, true)
  `);
  noFails(env);
});

matrix("D7: dependent options are greyed out and ignore clicks", (env) => {
  env.login();
  env.run(`
    local cfg = ADDON:GetConfig()
    ADDON.ConfigUI:Toggle()
    local function ctrl(key) for _, c in ipairs(ADDON.ConfigUI.controls) do if c.key == key then return c end end end
    cfg.soundEnabled = true ADDON.ConfigUI:Refresh()
    CK("on: win sound usable", ctrl("soundOnWin").disabled, false)
    cfg.soundEnabled = false ADDON.ConfigUI:Refresh()
    local w = ctrl("soundOnWin")
    CK("off: win sound greyed", w.disabled, true)
    CK("off: dimmed", w.widget:GetAlpha() < 1, true)
    local before = cfg.soundOnWin
    w.widget:SetChecked(not before) w.widget._s.OnClick(w.widget)
    CK("click is ignored", cfg.soundOnWin, before)
    CK("channel greyed too", ctrl("soundChannel").disabled, true)
    local tests = 0
    for _, a in ipairs(ADDON.ConfigUI.actionButtons) do if a.dep == "soundEnabled" then tests = tests + 1 CK("test button greyed", a.disabled, true) end end
    CK("eight test buttons (C14 added the wish list tone to the six events, the epic item tone came after)", tests, 8)
    cfg.soundEnabled = true ADDON.ConfigUI:Refresh()
    CK("on again", ctrl("soundOnWin").disabled, false)
    CK("on again: alpha", ctrl("soundOnWin").widget:GetAlpha(), 1)
    cfg.showPartyCounters = false ADDON.ConfigUI:Refresh()
    CK("party counters off greys the offsets", ctrl("partyCounterOffsetX").disabled, true)
    cfg.reducedMotion = true ADDON.ConfigUI:Refresh()
    CK("reduced motion greys the animation time", ctrl("animDuration").disabled, true)
    cfg.reducedMotion = false ADDON.ConfigUI:Refresh()
    CK("and releases it", ctrl("animDuration").disabled, false)
  `);
  noFails(env);
});

matrix("D7: the reset needs two clicks and falls back on its own", (env) => {
  env.login();
  env.run(`
    local cfg = ADDON:GetConfig()
    ADDON.ConfigUI:Toggle()
    ADDON.ConfigUI:SelectCategory(8)
    local b = ADDON.ConfigUI.resetBtn
    cfg.scale = 1.3
    b._s.OnClick(b)
    CK("first click only arms", ADDON:GetConfig().scale, 1.3)
    CK("it says so", b._t:find(ADDON:L("BTN_RESET_CONFIRM"), 1, true) ~= nil, true)
    Advance(6)
    CK("falls back", b._t, ADDON:L("BTN_RESET_DEFAULTS"))
    b._s.OnClick(b)
    ADDON.ConfigUI:SelectCategory(1) ADDON.ConfigUI:SelectCategory(8)
    CK("a tab change disarms", b._t, ADDON:L("BTN_RESET_DEFAULTS"))
    b._s.OnClick(b)
    CK("still not reset", ADDON:GetConfig().scale, 1.3)
    b._s.OnClick(b)
    CK("second click resets", ADDON:GetConfig().scale ~= 1.3, true)
  `);
  noFails(env);
});

matrix("D7: profiles can be created and deleted in the window, delete needs two clicks", (env) => {
  env.login();
  env.run(`
    ADDON.ConfigUI:Toggle()
    ADDON.ConfigUI:SelectCategory(8)
    local p
    for _, c in ipairs(ADDON.ConfigUI.controls) do if c.kind == "PROFILE" then p = c end end
    CK("delete is greyed on Default", p.deleteDisabled, true)
    local before = #ADDON:ListProfiles()
    p.newBtn._s.OnClick(p.newBtn)
    CK("one more profile", #ADDON:ListProfiles(), before + 1)
    CK("and it is active", ADDON:GetProfileName(), ADDON:L("PROFILE_NEW_NAME", 1))
    p.newBtn._s.OnClick(p.newBtn)
    CK("the next name is free", ADDON:GetProfileName(), ADDON:L("PROFILE_NEW_NAME", 2))
    CK("delete usable", p.deleteDisabled, false)
    p.deleteBtn._s.OnClick(p.deleteBtn)
    CK("first click only arms", ADDON:GetProfileName(), ADDON:L("PROFILE_NEW_NAME", 2))
    p.deleteBtn._s.OnClick(p.deleteBtn)
    CK("second click deletes and falls back to Default", ADDON:GetProfileName(), "Default")
    CK("profile 1 is still there", #ADDON:ListProfiles(), before + 1)
    p.deleteBtn._s.OnClick(p.deleteBtn) p.deleteBtn._s.OnClick(p.deleteBtn)
    CK("Default cannot be deleted", #ADDON:ListProfiles(), before + 1)
  `);
  noFails(env);
});

matrix("D7: the preview follows the look and leaves history, counters and the roll stage alone", (env) => {
  env.login();
  env.run(`Party(4) Fire('GROUP_ROSTER_UPDATE') Advance(200)
    local runs, cards = #ForeverRollDB.runs, #ADDON.RollStageUI.activeCards
    local cfg = ADDON:GetConfig()
    ADDON.ConfigUI:Toggle()
    ADDON.ConfigUI:SelectCategory(3)
    local pv = ADDON.ConfigUI.preview
    CK("preview exists on the appearance page", pv ~= nil and pv:GetParent() == ADDON.ConfigUI.panels[3], true)
    CK("shows an example", pv.title._t, ADDON:L("CFG_PREVIEW_ITEM"))
    cfg.theme = "EMERALD" ADDON.ConfigUI:Refresh()
    CK("text follows the theme", pv.line._t:find(ADDON.THEMES.EMERALD.accentHex, 1, true) ~= nil, true)
    cfg.theme = "CUSTOM" cfg.customAccent = { 0.9, 0.2, 0.2 } ADDON.ConfigUI:Refresh()
    CK("and the custom accent", pv.line._t:find("e63333", 1, true) ~= nil, true)
    CK("no history entry", #ForeverRollDB.runs, runs)
    CK("no card", #ADDON.RollStageUI.activeCards, cards)
    CK("no counter", ADDON.PartyTracker.counters == nil or next(ADDON.PartyTracker.counters) == nil, true)
    local l, b, w, h = ScreenRect(pv)
    local pl, pb, pw, ph = ScreenRect(ADDON.ConfigUI.panels[3])
    CK("inside its panel", l >= pl and b >= pb and l + w <= pl + pw and b + h <= pb + ph, true)
    local r = StartRoll("Real")
    CK("a real roll still has exactly one clickable frame", CardsFor(r), 1)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// D4: history lists
// ---------------------------------------------------------------------------------------------------
const MANY = `
  function MakeMany()
    local runs = {}
    local now = time()
    for i = 1, 150 do
      local items = {}
      local n = (i == 7) and 200 or 2
      for k = 1, n do
        items[k] = { id = "i" .. i .. "_" .. k, itemID = 1000 + k, itemLink = "[L" .. k .. "]", itemName = (i == 90 or i == 120) and (k == 1 and "Zorn des Titanen" or "Plain") or ("Plain " .. k),
          quality = 2, outcome = "WON", winner = "Mira Wald", winType = "NEED", timestamp = now - i * 100,
          participants = { { name = "Mira Wald", rollType = "NEED", rollValue = 50 } } }
      end
      runs[i] = { id = "r" .. i, instanceID = 5, instanceName = "Run " .. i, startedAt = now - i * 3600, updatedAt = now - i * 3600 + 600, char = PNAME,
        roster = { ["koala bär"] = "DRUID", ["mira wald"] = "MAGE", ["torben stein"] = "WARRIOR" }, items = items }
    end
    ForeverRollDB.runs = runs
  end
  function Shown(pool) local o = {} for _, r in ipairs(pool) do if r:IsShown() then o[#o + 1] = r end end return o end
  function Wheel(view, delta) view._s.OnMouseWheel(view, delta) end
`;

matrix("D4: 150 runs and one run with 200 entries use a handful of row frames, and a click hits the visible row", (env) => {
  env.login();
  env.run(`${MANY}
    MakeMany()
    local H = ADDON.HistoryUI
    H.selectedRunId = "r7"
    H:Toggle()
    local created = #H.leftRows + #H.rightRows
    CK("few frames at the start", created <= 20, true)
    CK("left shows its window", #Shown(H.leftRows) >= 7 and #Shown(H.leftRows) <= 10, true)
    -- scroll the left list down by wheel
    for i = 1, 30 do Wheel(H.leftView, -1) end
    CK("still few frames after scrolling", #H.leftRows + #H.rightRows, created)
    local rows = Shown(H.leftRows)
    CK("rows are shown after scrolling", #rows >= 7, true)
    for _, row in ipairs(rows) do CK("row title matches its run", row.title._t:find(row.run.instanceName, 1, true) ~= nil, true) end
    local pick = rows[3]
    local want = pick.run.id
    CK("it is not one of the first rows", tonumber(want:sub(2)) > 20, true)
    pick._s.OnClick(pick)
    CK("the click selects exactly the visible row", H.selectedRunId, want)
    CK("the right list shows that run", H.rightRows[1].run.id, want)
    -- the big run on the right: scroll deep
    H.selectedRunId = "r7" H.leftY = 0 H.rightY = 0 H:Refresh()
    CK("200 entries: still few frames", #H.rightRows <= 9, true)
    for i = 1, 250 do Wheel(H.rightView, -1) end
    local rr = Shown(H.rightRows)
    CK("right rows shown after scrolling", #rr >= 3, true)
    local row = rr[2]
    local id, entry = row.entry.id, row.entry
    CK("the row shows a late entry", tonumber(id:match("_(%d+)$")) > 100, true)
    CK("the row is bound to the run", row.run.id, "r7")
    CK("same frame count", #H.leftRows + #H.rightRows, created)
    -- right click, delete exactly this entry
    row._s.OnMouseUp(row, "RightButton")
    local menu = H.menu
    menu.buttons[2]._s.OnClick(menu.buttons[2])
    local still = false for _, it in ipairs(ForeverRollDB.runs[7].items) do if it.id == id then still = true end end
    CK("the entry shown is the one deleted", still, false)
    CK("199 left", #ForeverRollDB.runs[7].items, 199)
    ADDON.History:Undo()
    CK("undo brings it back", #ForeverRollDB.runs[7].items, 200)
    -- pin a scrolled run
    for i = 1, 20 do Wheel(H.leftView, -1) end
    local lrow = Shown(H.leftRows)[2]
    local lid = lrow.run.id
    lrow._s.OnMouseUp(lrow, "RightButton")
    H.menu.buttons[1]._s.OnClick(H.menu.buttons[1])
    local pinned
    for _, r in ipairs(ForeverRollDB.runs) do if r.id == lid then pinned = r.pinned end end
    CK("the visible run was pinned", pinned, true)
    -- delete a scrolled run and undo
    H:Refresh()
    local drow = Shown(H.leftRows)[1]
    local did = drow.run.id
    drow._s.OnMouseUp(drow, "RightButton")
    H.menu.buttons[2]._s.OnClick(H.menu.buttons[2])
    CK("run gone", ADDON.History:FindRunById(did), nil)
    ADDON.History:Undo()
    CK("run back", ADDON.History:FindRunById(did) ~= nil, true)
  `);
  noFails(env);
});

matrix("D4: the search runs over all runs with a hit count after 0.2 seconds, and reused rows carry nothing over", (env) => {
  env.login();
  env.run(`${MANY}
    MakeMany()
    local H = ADDON.HistoryUI
    H:Toggle()
    CK("all runs listed", #H.leftList, 150)
    H.searchBox:SetText("zorn")
    H.searchBox._s.OnTextChanged(H.searchBox)
    CK("not at once", #H.leftList, 150)
    Advance(0.1)
    CK("still waiting", #H.leftList, 150)
    Advance(0.15)
    CK("two runs match across all runs", #H.leftList, 2)
    local rows = Shown(H.leftRows)
    CK("two rows", #rows, 2)
    CK("the hit count is shown", rows[1].sub._t:find(ADDON:L("HIST_HITS", 1), 1, true) ~= nil, true)
    CK("the first match is selected", H.selectedRunId, rows[1].run.id)
    CK("right list shows only the match", #Shown(H.rightRows), 1)
    CK("unused left rows lost their run", #H.leftRows >= 3 and H.leftRows[3].run == nil and H.leftRows[3].cr == nil, true)
    -- typing fast: only the last text counts
    H.searchBox:SetText("") H.searchBox._s.OnTextChanged(H.searchBox) Advance(0.3)
    CK("cleared", #H.leftList, 150)
    H.searchBox:SetText("gibtes") H.searchBox._s.OnTextChanged(H.searchBox)
    Advance(0.1)
    H.searchBox:SetText("zor") H.searchBox._s.OnTextChanged(H.searchBox)
    Advance(0.15)
    CK("the earlier text did not fire", #H.leftList, 150)
    Advance(0.1)
    CK("the last text did", #H.leftList, 2)
    -- no hit
    H.searchBox:SetText("gibtesnicht") H.searchBox._s.OnTextChanged(H.searchBox) Advance(0.3)
    CK("nothing", #H.leftList, 0)
    CK("says so", H.emptyText._t, ADDON:L("HIST_NO_MATCH"))
    CK("no stale rows", #Shown(H.leftRows) + #Shown(H.rightRows), 0)
    for _, row in ipairs(H.leftRows) do CK("no run left", row.run, nil) end
    for _, row in ipairs(H.rightRows) do CK("no entry left", row.entry, nil) end
  `);
  noFails(env);
});

matrix("D4: tabs are highlighted, runs show 'Today, HH:MM', duration and group size, /roll has its own filter", (env) => {
  env.login();
  env.run(`${MANY}
    MakeMany()
    ForeverRollDB.runs[1].startedAt = time() ForeverRollDB.runs[1].updatedAt = time() + 125
    ForeverRollDB.runs[3].startedAt = time() - 10 * 86400
    ForeverRollDB.customRolls = {
      { id = "c1", kind = "CUSTOM", minVal = 1, maxVal = 100, startedAt = time(), char = PNAME, rolls = { { player = PNAME, value = 5, minVal = 1, maxVal = 100, timestamp = time() } } },
      { id = "c2", kind = "DEATHROLL", minVal = 1, maxVal = 100, startedAt = time() - 10, char = PNAME, rolls = { { player = "Mira Wald", value = 50, minVal = 1, maxVal = 100, timestamp = time() } } },
    }
    local H = ADDON.HistoryUI
    H:Toggle()
    CK("runs tab active", H.tabRuns.active, true)
    CK("others not", H.tabCustom.active or H.tabStats.active, false)
    local sub = Shown(H.leftRows)[1].sub._t
    CK("today with the time", sub:find(ADDON:L("HIST_TODAY", date("%H:%M", time())), 1, true) ~= nil, true)
    CK("duration", sub:find(ADDON:L("HIST_DURATION", 2), 1, true) ~= nil, true)
    CK("group size", sub:find(ADDON:L("HIST_GROUP_SIZE", 3), 1, true) ~= nil, true)
    local old = Shown(H.leftRows)[3].sub._t
    CK("older runs keep the date", old:find("%d%d%d%d%-%d%d%-%d%d") ~= nil, true)
    H.tabCustom._s.OnClick(H.tabCustom)
    CK("custom tab active", H.tabCustom.active, true)
    CK("runs tab no longer", H.tabRuns.active, false)
    CK("two sessions", #Shown(H.leftRows), 2)
    CK("quality filter is hidden here", H.qualBtn:IsShown(), false)
    H.typeBtn._s.OnClick(H.typeBtn)
    CK("own filter: only /roll", H.customKind, "CUSTOM")
    CK("one session", #Shown(H.leftRows), 1)
    H.typeBtn._s.OnClick(H.typeBtn)
    CK("deathrolls only", H.customKind, "DEATHROLL")
    CK("one session again", #Shown(H.leftRows), 1)
    CK("the loot filter is untouched", H.typeFilter, "ALL")
    H.tabStats._s.OnClick(H.tabStats)
    CK("stats tab active", H.tabStats.active, true)
    -- the options window highlights too
    ADDON.ConfigUI:Toggle() ADDON.ConfigUI:SelectCategory(3)
    CK("config category highlighted", ADDON.ConfigUI.nav[3].active and not ADDON.ConfigUI.nav[1].active, true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// D5: statistics
// ---------------------------------------------------------------------------------------------------
const STATS_DATA = `
  function MakeStats()
    local now = time()
    ForeverRollDB.runs = {
      { id = "a", instanceID = 5, instanceName = "A", startedAt = now - 500, updatedAt = now - 100, char = PNAME, roster = {},
        items = {
          { id = "a1", itemID = 1, quality = 3, outcome = "WON", winner = PNAME, winType = "NEED", timestamp = now - 300,
            participants = { { name = PNAME, rollType = "NEED", rollValue = 95 }, { name = "Mira Wald", rollType = "NEED", rollValue = 10 } } },
          { id = "a2", itemID = 2, quality = 3, outcome = "WON", winner = "Mira Wald", winType = "NEED", timestamp = now - 200,
            participants = { { name = PNAME, rollType = "GREED", rollValue = 5 }, { name = "Mira Wald", rollType = "NEED", rollValue = 50 } } },
          { id = "a3", itemID = 3, quality = 2, outcome = "ALL_PASSED", timestamp = now - 100,
            participants = { { name = PNAME, rollType = "PASS" } } },
        } },
      { id = "b", instanceID = 5, instanceName = "B", startedAt = now - 40 * 86400, updatedAt = now - 40 * 86400, char = "Zweit Alt", roster = {},
        items = { { id = "b1", itemID = 4, quality = 3, outcome = "WON", winner = "Zweit Alt", winType = "NEED", timestamp = now - 40 * 86400,
          participants = { { name = "Zweit Alt", rollType = "NEED", rollValue = 100 } } } } },
    }
    ForeverRollDB.customRolls = { { id = "c1", kind = "CUSTOM", minVal = 1, maxVal = 100, startedAt = now - 50, char = PNAME,
      rolls = { { player = PNAME, value = 1, minVal = 1, maxVal = 100, timestamp = now - 50 }, { player = PNAME, value = 100, minVal = 1, maxVal = 100, timestamp = now - 49 } } } }
  end
`;

matrix("D5: statistics split loot and /roll, filter by character and period, and the old numbers stay", (env) => {
  env.login();
  env.run(`${STATS_DATA}
    MakeStats()
    local H = ADDON.History
    local old = H:GetStats()
    CK("GetStats items", old.totalItems, 4)
    CK("GetStats wins", old.myWins, 2)
    CK("GetStats crit", old.crit100, 2)
    CK("GetStats fail1", old.fail1, 1)
    CK("GetStats avg", math.abs(old.avgRoll - 60.2) < 0.001, true)
    local all = H:GetStatsEx({})
    CK("all: wins", all.loot.wins, 2)
    CK("all: rolls", all.loot.rolls, 3)
    CK("all: passed items count as seen", all.loot.items, 4)
    local sum = 0 for i = 1, 10 do sum = sum + all.loot.buckets[i] end
    CK("ten bars hold every loot roll", sum, all.loot.rollCount)
    CK("95 lands in the last bar next to the 100", all.loot.buckets[10], 2)
    CK("5 lands in the first", all.loot.buckets[1], 1)
    CK("loot and /roll are apart", all.custom.rolls, 2)
    CK("custom: crit", all.custom.crit100, 1)
    CK("custom: fail", all.custom.fail1, 1)
    CK("custom: first and last bar", all.custom.buckets[1] == 1 and all.custom.buckets[10] == 1, true)
    local me = H:GetStatsEx({ char = PNAME })
    CK("character: wins", me.loot.wins, 1)
    CK("character: rolls", me.loot.rolls, 2)
    CK("character: no crit from the alt", me.loot.crit100, 0)
    local alt = H:GetStatsEx({ char = "Zweit Alt" })
    CK("alt: wins", alt.loot.wins, 1)
    CK("alt: crit", alt.loot.crit100, 1)
    CK("alt: no /roll", alt.custom.rolls, 0)
    local month = H:GetStatsEx({ days = 30 })
    CK("30 days drop the old run", month.loot.wins, 1)
    CK("chars listed", #H:ListChars(), 2)
    CK("streak counts consecutive wins", all.loot.bestStreak >= 1, true)
  `);
  noFails(env);
});

matrix("D5: the statistics tab shows tiles, ten bars and the filters, and works with no data", (env) => {
  env.login();
  env.run(`${STATS_DATA}
    local H = ADDON.HistoryUI
    H.activeTab = "STATS"
    H:Toggle()
    local p = H.statsPanel
    CK("empty database renders", p:IsShown(), true)
    CK("ten bars", #p.lootChart.bars, 10)
    H:Toggle()
    MakeStats()
    H:Toggle()
    CK("wins tile", p.tiles.wins.value._t, "2")
    CK("rolls tile", p.tiles.rolls.value._t, "3")
    CK("tile label is localized", p.tiles.wins.label._t, ADDON:L("HIST_TILE_WINS"))
    local top = 0 for i = 1, 10 do top = math.max(top, p.lootChart.bars[i]:GetHeight()) end
    CK("the highest bar is full height", top, 56)
    CK("an empty bar is one pixel", p.lootChart.bars[5]:GetHeight(), 1)
    -- character filter through the menu
    p.charBtn._s.OnClick(p.charBtn)
    local m = ADDON.ChoiceMenu.frame
    CK("menu: all + two characters", m.buttons[3]:IsShown() and not m.buttons[4]:IsShown(), true)
    local pick for i = 1, 3 do if m.buttons[i].item.value == "Zweit Alt" then pick = m.buttons[i] end end
    pick._s.OnClick(pick)
    CK("filtered", H.statsChar, "Zweit Alt")
    CK("alt wins", p.tiles.wins.value._t, "1")
    CK("button names the character", p.charBtn._t:find("Zweit Alt", 1, true) ~= nil, true)
    p.periodBtn._s.OnClick(p.periodBtn)
    local seven for i = 1, 3 do if ADDON.ChoiceMenu.frame.buttons[i].item.value == 7 then seven = ADDON.ChoiceMenu.frame.buttons[i] end end
    seven._s.OnClick(seven)
    CK("period applied", H.statsDays, 7)
    CK("the alt has nothing in 7 days", p.tiles.wins.value._t, "0")
  `);
  noFails(env);
});
