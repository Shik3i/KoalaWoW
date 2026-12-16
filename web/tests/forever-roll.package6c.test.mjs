// ForeverRoll package 6c: the options window. Categories on the left, one scrolling page, a search box, a layout flow
// instead of hand-written coordinates, a page reset, an entry in the game's settings. Everything runs on the mock
// client (2 clients x 2 languages); the mock draws nothing and measures text with a generous guess, so what the window
// looks like in the game is not checked here (see the report: points that can only be checked in the game).
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";
import { OPTIONS_LUA } from "./helpers/options.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

// every option of the old window (HEAD 5cd8fec), by config key; the dotted ones are the sub-keys of a table
const OLD_KEYS = `enabled replaceBlizzardRollFrames autoConfirmBoP hideInCombat showItemRolls showCustomRolls showDeathrolls trackDirectLoot logOpenWorld showRivalLine masterLootHelp showAchievements yieldRollsToFlareUI autoHideSeconds deathrollTimeoutSec soundEnabled soundOnWin soundOnCrit100 soundOnFail1 soundOwnOnly scale alpha cardWidth maxVisibleCards compactMode animDuration showDieSpin showGlowEffects showClassColors showParticipantList stageLocked minimapButtonEnabled showPartyCounters showOwnBalance partyCounterOffsetX partyCounterOffsetY raidTooltip partyTooltip maxRuns maxCustomRolls retainDays keepEpicWins wishlistEnabled showUpgradeHint passHints classHints showRecap playerTooltips groupJoinHint softResShow reducedMotion showPassAllButton autoHideLost autoHideAllPassed deathrollMinMax customRollWindow soundNewRoll soundWarn flashTaskbar showItemPrice fontScale colorblind winEffectOthers minDirectLootQuality theme growDirection cardBorder partyCounterSide locale showDisenchantButton badgeStyle soundChannel fontFace diceSkin rollAnimation winAnimation minCardQuality contextModes.WORLD contextModes.DUNGEON contextModes.RAID soundChoices.NEWROLL soundChoices.WARN soundChoices.ROLL soundChoices.WIN soundChoices.CRIT100 soundChoices.FAIL1 soundChoices.WISH soundChoices.EPICDROP wishFromLevelingBiS`.split(" ")
  // package 7 (second audit): new options of the window
  .concat(["streamerMode", "speakWins", "cardTexture"]) // package 8: cardTexture
  .concat(["splitStage", "queueStyle"]) // the split stage: action field and results list
  .concat(["rollCallouts"]) // the pop-up words on the cards
  // package 9: the player's own texts and die (M9)
  .concat(["dieIdleText", "dieInk", "dieScale", "cardTextPending", "cardTextWon", "cardTextAllPassed", "cardTextTimer"])
  .concat(["dieTexture", "calloutRare", "calloutEpic", "calloutLegendary", "calloutHundred", "calloutClose",
    "calloutTie", "calloutOuch", "calloutBoom", "calloutWish"]);

// DEFAULT_CONFIG fields that are deliberately NOT an option of the window
//   schemaVersion, contextMigrated, groupModeFilter   internal data/migration state
//   flareUIAsked                                       "the one-time question was answered" (set by the FlareUI checkbox)
//   stagePoint, ownBalancePoint, tournamentPoint       positions: set by dragging, "reset position" button, Edit Mode
//   feedPoint, actionPoint                             the same for the two parts of the split stage
//   minimapAngle                                       set by dragging the minimap button
//   tournamentLimit, tournamentPairing                 live in the tournament window (/fr tournament)
//   customAccent                                       set by the colour picker button; reset with the "Appearance" page
//   tourDone                                           package 7: "the first-start tour was seen" (set by the tour)
const NOT_IN_WINDOW = ["schemaVersion", "contextMigrated", "groupModeFilter", "flareUIAsked", "stagePoint", "feedPoint", "actionPoint", "ownBalancePoint", "tournamentPoint", "minimapAngle", "tournamentLimit", "tournamentPairing", "customAccent", "contextModes", "soundChoices", "tourDone"];

const lua = (arr) => `{ ${arr.map((s) => JSON.stringify(s)).join(", ")} }`;
const CATS = ["general", "cards", "look", "custom", "position", "group", "raid", "sounds", "history", "advanced"];

matrix("6c/1: every option of the old window is in the new one exactly once; every default is either there or on the list", (env) => {
  env.login();
  env.run(OPTIONS_LUA);
  env.run(`
    local C = ADDON.ConfigUI C:Toggle()
    local count = {}
    for _, c in ipairs(C.controls) do if c.key then count[c.key] = (count[c.key] or 0) + 1 end end
    local OLD = ${lua(OLD_KEYS)}
    local luaOld = {}
    for _, k in ipairs(OLD) do luaOld[k] = true end
    for k in pairs(luaOld) do CK("exactly once: " .. k, count[k], 1) end
    for k, n in pairs(count) do CK("known option: " .. k, luaOld[k] == true, true) end
    -- every DEFAULT_CONFIG field: in the window, or deliberately not
    local skip = {}
    for _, k in ipairs(${lua(NOT_IN_WINDOW)}) do skip[k] = true end
    for k, v in pairs(ADDON.DEFAULT_CONFIG) do
      if not skip[k] then CK("default field in the window: " .. k, count[k], 1) end
    end
    for _, tbl in ipairs({ "contextModes", "soundChoices" }) do
      for sub in pairs(ADDON.DEFAULT_CONFIG[tbl]) do CK("sub field: " .. tbl .. "." .. sub, count[tbl .. "." .. sub], 1) end
    end
    CK("one profile control", (function() local n = 0 for _, c in ipairs(C.controls) do if c.kind == "PROFILE" then n = n + 1 end end return n end)(), 1)
    -- nothing lives on two pages: every control belongs to one category
    for _, c in ipairs(C.controls) do CK("has a category", type(c.cat), "number") end
    CK("ten categories", #C.cats, 10)
    for i, id in ipairs(${lua(CATS)}) do CK("category " .. i, C.cats[i].id, id) end
  `);
  noFails(env);
});

matrix("6c/2: every category opens, shows only its page and scrolls to the very last element", (env) => {
  env.login();
  env.run(OPTIONS_LUA);
  env.run(`
    local C = ADDON.ConfigUI C:Toggle()
    CK("window shown", C.frame:IsShown(), true)
    for i, cat in ipairs(C.cats) do
      C:SelectCategory(i)
      CK(cat.id .. ": active", C.activeCat, i)
      for j, p in ipairs(C.panels) do CK(cat.id .. ": only its page shows " .. j, p:IsShown(), j == i) end
      CK(cat.id .. ": title", C.pageTitle:GetText(), ADDON:L(cat.nameKey))
      local l = cat.layout
      CK(cat.id .. ": has items", #l.items > 3, true)
      CK(cat.id .. ": scroll child as high as the page", C.content:GetHeight(), math.max(l.height, 1))
      -- the mouse wheel reaches the end, and the last element is inside the view there
      for _ = 1, 400 do C.scroll._s.OnMouseWheel(C.scroll, -1) end
      CK(cat.id .. ": wheel reaches the end", C.scrollY, C:ScrollRange())
      local last
      for _, it in ipairs(l.items) do if it.kind ~= "BREAK" and (not last or it.y + it.h > last.y + last.h) then last = it end end
      CK(cat.id .. ": last element in view", last.y + last.h - C.scrollY <= C.VIEW_H, true)
      for _ = 1, 400 do C.scroll._s.OnMouseWheel(C.scroll, 1) end
      CK(cat.id .. ": wheel back to the top", C.scrollY, 0)
      -- every element can be scrolled into the view
      for _, it in ipairs(l.items) do
        if it.kind ~= "BREAK" then
          C:SetScroll(it.y - 12)
          local top = it.y - C.scrollY
          CK(cat.id .. ": element in view (" .. it.kind .. ")", top >= 0 and top + it.h <= C.VIEW_H, true)
        end
      end
    end
  `);
  noFails(env);
});

const GEOMETRY = `
  -- the rectangles of everything on a page, from the real anchors and sizes of the widgets (not from the layout's own numbers)
  function PageRects(i)
    local C = ADDON.ConfigUI
    local page, out = C.panels[i], {}
    local function pos(w) local _, rel, _, x, y = w:GetPoint(1) return rel, x, -y end
    local function add(name, w, x, y, wd, ht) out[#out + 1] = { name = name, x = x, y = y, w = wd, h = ht } end
    for _, c in ipairs(C.controls) do
      if c.cat == i then
        local rel, x, y = pos(c.widget)
        CK("anchored to the page: " .. tostring(c.key or c.kind), rel, page)
        if c.kind == "CHECK" then
          local lw = c.label:GetStringWidth()
          local wrapped = c.label:GetWidth() > 0 and c.label._w and c.label._w > 0
          add(tostring(c.key), c.widget, x, y, 26 + (wrapped and c.label._w or lw), wrapped and c.item.h or 22)
        elseif c.kind == "SLIDER" then
          local trel, tx, ty = pos(c.title)
          local vrel, vx, vy = pos(c.valueText)
          add(tostring(c.key) .. " title", c.title, tx, ty, c.title:GetStringWidth(), C.measureLine)
          add(tostring(c.key) .. " bar", c.widget, x, y, c.widget:GetWidth(), 18)
          add(tostring(c.key) .. " value", c.valueText, vx, vy, 52, C.measureLine)
          CK("value text inside its slider: " .. c.key, vx + 52 <= x + c.widget:GetWidth() + 0.01, true)
        else
          add(tostring(c.key or c.kind), c.widget, x, y, c.widget:GetWidth(), c.widget:GetHeight())
        end
      end
    end
    for _, ab in ipairs(C.actionButtons) do
      if ab.cat == i then
        local rel, x, y = pos(ab.btn)
        CK("button anchored to the page: " .. ab.labelKey, rel, page)
        add(ab.labelKey, ab.btn, x, y, ab.btn:GetWidth(), ab.btn:GetHeight())
      end
    end
    for _, h in ipairs(C.headers) do
      if h.cat == i then local _, x, y = pos(h.fs) add(h.key, h.fs, x, y, h.fs:GetStringWidth(), C.measureLine) end
    end
    for _, n in ipairs(C.notes) do
      if n.cat == i then local _, x, y = pos(n.fs) add(n.key, n.fs, x, y, C.CONTENT_W, n.fs:GetStringHeight()) end
    end
    for _, it in ipairs(C.cats[i].layout.items) do
      if it.kind == "PREVIEW" then local _, x, y = pos(it.frame) add("PREVIEW", it.frame, x, y, it.frame:GetWidth(), it.frame:GetHeight()) end
    end
    return out
  end

  function CheckGeometry(tag)
    local C = ADDON.ConfigUI
    C.measureLine = math.ceil(C.measureFS:GetFont() and select(2, C.measureFS:GetFont()) * 1.25 or 15)
    local total = 0
    for i, cat in ipairs(C.cats) do
      local rects = PageRects(i)
      total = total + #rects
      local W, H = C.CONTENT_W, cat.layout.height
      for a, r in ipairs(rects) do
        CK(tag .. " inside: " .. cat.id .. "/" .. r.name, r.x >= -0.01 and r.y >= -0.01 and r.x + r.w <= W + 0.01 and r.y + r.h <= H + 0.01, true)
        for b = a + 1, #rects do
          local o = rects[b]
          if r.x < o.x + o.w - 0.01 and o.x < r.x + r.w - 0.01 and r.y < o.y + o.h - 0.01 and o.y < r.y + r.h - 0.01 then
            CK(tag .. " overlap: " .. cat.id .. " " .. r.name .. " / " .. o.name, true, false)
          end
        end
      end
      -- the layout's own boxes: no two overlap, widgets stay in their box
      local boxes = {}
      for _, it in ipairs(cat.layout.items) do if it.kind ~= "BREAK" then boxes[#boxes + 1] = it end end
      for a, r in ipairs(boxes) do
        CK(tag .. " box inside: " .. cat.id, r.x >= 0 and r.x + r.w <= W and r.y >= 0 and r.y + r.h <= H, true)
        for b = a + 1, #boxes do
          local o = boxes[b]
          if r.x < o.x + o.w and o.x < r.x + r.w and r.y < o.y + o.h and o.y < r.y + r.h then CK(tag .. " boxes overlap in " .. cat.id, true, false) end
        end
      end
      -- every text fits its widget: buttons (the label, and the longest text a cycle button shows)
      local function chars(s) s = tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") return select(2, s:gsub("[%z\\1-\\127\\194-\\244][\\128-\\191]*", "")) end
      for _, ab in ipairs(C.actionButtons) do
        if ab.cat == i then
          CK(tag .. " button text fits: " .. ab.labelKey, chars(ADDON:L(ab.labelKey)) * 5.6 + 16 <= ab.btn:GetWidth(), true)
          if ab.confirmKey then CK(tag .. " confirm text fits: " .. ab.labelKey, chars(ADDON:L(ab.confirmKey)) * 5.6 + 16 <= ab.btn:GetWidth(), true) end
        end
      end
      for _, c in ipairs(C.controls) do
        if c.cat == i and c.kind == "CYCLE" then
          local list = type(c.options) == "function" and c.options() or c.options
          for _, v in ipairs(list) do
            local text = ADDON:L(c.prefixKey) .. ": " .. (c.formatter and c.formatter(v) or tostring(v))
            CK(tag .. " cycle text fits: " .. c.key .. "=" .. tostring(v), chars(text) * 5.6 + 20 <= c.widget:GetWidth(), true)
          end
        end
      end
    end
    CK(tag .. ": enough things to check", total > 100, true)
  end
`;

matrix("6c/3: no overlap, nothing outside its page, every text fits (all pages, both languages)", (env, { locale }) => {
  env.login();
  env.run(OPTIONS_LUA + GEOMETRY);
  env.run(`
    local C = ADDON.ConfigUI C:Toggle()
    CheckGeometry("${locale}")
    -- the other language, switched while the window exists
    ADDON:GetConfig().locale = "${locale === "deDE" ? "enUS" : "deDE"}" C:RefreshLocale()
    CheckGeometry("switched")
    ADDON:GetConfig().locale = "deDE" C:RefreshLocale() CheckGeometry("deDE") -- the longest texts
    -- a bigger font: spacing follows the font size, labels get wider (wrap or a full row)
    C.measureFS:SetFont("Fonts\\\\FRIZQT__.TTF", 16, "")
    for _, c in ipairs(C.controls) do
      if c.label then c.label:SetFont("Fonts\\\\FRIZQT__.TTF", 16, "") end
      if c.title then c.title:SetFont("Fonts\\\\FRIZQT__.TTF", 16, "") end
    end
    local before = C.cats[2].layout.height
    C:ReflowAll()
    CK("a bigger font makes the page higher", C.cats[2].layout.height > before, true)
    CheckGeometry("big font")
    ADDON:GetConfig().locale = "enUS" C:RefreshLocale() CheckGeometry("big font en")
  `);
  noFails(env);
});

matrix("6c/4: every option has a tooltip text in both languages, and the tooltip shows", (env) => {
  env.login();
  env.run(OPTIONS_LUA);
  env.run(`
    local C = ADDON.ConfigUI C:Toggle()
    local function has(loc, key) return ADDON:LIn(loc, key) ~= key and ADDON:LIn(loc, key) ~= "" end
    for _, c in ipairs(C.controls) do
      for _, loc in ipairs({ "enUS", "deDE" }) do
        CK("label " .. loc .. ": " .. tostring(c.labelKey), has(loc, c.labelKey), true)
        CK("tooltip " .. loc .. ": " .. tostring(c.labelKey), has(loc, c.ttKey), true)
      end
      TIP_SHOWN = false
      c.widget._s.OnEnter(c.widget)
      CK("tooltip shows: " .. tostring(c.labelKey), TIP_SHOWN, true)
      c.widget._s.OnLeave(c.widget)
    end
    for _, ab in ipairs(C.actionButtons) do
      for _, loc in ipairs({ "enUS", "deDE" }) do
        CK("button label " .. loc .. ": " .. ab.labelKey, has(loc, ab.labelKey), true)
        CK("button tooltip " .. loc .. ": " .. ab.labelKey, has(loc, ab.ttKey), true)
        if ab.confirmKey then CK("confirm text " .. loc, has(loc, ab.confirmKey), true) end
      end
    end
    for _, h in ipairs(C.headers) do for _, loc in ipairs({ "enUS", "deDE" }) do CK("header " .. loc .. ": " .. h.key, has(loc, h.key), true) end end
    for _, n in ipairs(C.notes) do for _, loc in ipairs({ "enUS", "deDE" }) do CK("note " .. loc .. ": " .. n.key, has(loc, n.key), true) end end
    for _, cat in ipairs(C.cats) do for _, loc in ipairs({ "enUS", "deDE" }) do CK("category " .. loc .. ": " .. cat.id, has(loc, cat.nameKey), true) end end
    for _, k in ipairs({ "BTN_CAT_RESET", "BTN_CAT_RESET_CONFIRM", "BTN_CAT_RESET_TT", "MSG_CAT_RESET", "CFG_SEARCH_HINT", "CFG_SEARCH_NONE", "CFG_SEARCH_RESULTS", "CFG_SEARCH_MORE", "CFG_NAV_HINT", "CFG_CAT_UNKNOWN", "BLIZZ_OPEN", "BLIZZ_DESC", "HELP_CONFIG" }) do
      for _, loc in ipairs({ "enUS", "deDE" }) do CK("text " .. loc .. ": " .. k, has(loc, k), true) end
    end
    -- real umlauts, no "ae/oe/ue" replacements
    CK("umlauts", ADDON:LIn("deDE", "CAT_CARDS"), "Würfe & Karten")
    CK("umlauts 2", ADDON:LIn("deDE", "CAT_SOUNDS"), "Töne")
    CK("umlauts 3", ADDON:LIn("deDE", "CS_ATTENTION") ~= nil and ADDON:LIn("deDE", "CS_RAID"):find("Plündermeister", 1, true) ~= nil, true)
  `);
  noFails(env);
});

matrix("6c/5: search finds by label and tooltip, in both languages, ignoring case and umlauts", (env) => {
  env.login();
  env.run(OPTIONS_LUA);
  env.run(`
    local C = ADDON.ConfigUI C:Toggle()
    local function ids(hits) local t = {} for _, h in ipairs(hits) do t[#t + 1] = (h.ctrl and h.ctrl.key) or (h.button and h.button.labelKey) or ("cat:" .. C.cats[h.cat].id) end return table.concat(t, ",") end
    local function has(hits, key) for _, h in ipairs(hits) do if (h.ctrl and h.ctrl.key == key) or (h.button and h.button.labelKey == key) then return true end end return false end
    -- the label of every option finds that option (the full text, in either language, any case)
    for _, c in ipairs(C.controls) do
      if c.labelKey then
        for _, loc in ipairs({ "enUS", "deDE" }) do
          local hits = C:FindHits(ADDON:LIn(loc, c.labelKey):upper())
          local found = false
          for _, h in ipairs(hits) do if h.ctrl == c then found = true end end
          CK("found by its " .. loc .. " label: " .. tostring(c.labelKey), found, true)
        end
      end
    end
    -- umlauts and case do not matter
    local a, b, c3, d = C:FindHits("Würfel"), C:FindHits("WUERFEL"), C:FindHits("wurfel"), C:FindHits("wÜrFeL")
    CK("umlaut query finds something", #a > 0, true)
    CK("ue = ü", ids(a), ids(b)) CK("u = ü", ids(a), ids(c3)) CK("case", ids(a), ids(d))
    local t1, t2 = C:FindHits("Töne"), C:FindHits("toene")
    CK("Töne = toene", ids(t1), ids(t2))
    CK("Töne finds the page", ids(t1):find("cat:sounds", 1, true) ~= nil, true)
    -- either language, whatever the language of the window
    CK("English term finds the option", has(C:FindHits("handles item rolls"), "yieldRollsToFlareUI"), true)
    CK("German term finds the option", has(C:FindHits("übernimmt Item-Würfe"), "yieldRollsToFlareUI"), true)
    CK("tooltip text counts", has(C:FindHits("FlareUI"), "yieldRollsToFlareUI"), true)
    -- several words: all of them
    CK("two words", #C:FindHits("sound crit") < #C:FindHits("sound"), true)
    CK("nothing", #C:FindHits("xyzzyqq"), 0)
    CK("blank", #C:FindHits("   "), 0)
  `);
  noFails(env);
});

matrix("6c/6: the search box: one hit jumps to the page and lights the option up, several hits give a list, none says so", (env) => {
  env.login();
  env.run(OPTIONS_LUA);
  env.run(`
    local C = ADDON.ConfigUI C:Toggle()
    local function type_(text) C.searchBox:SetText(text) C.searchBox._s.OnTextChanged(C.searchBox, true) end
    -- one hit: pick a query that has exactly one
    local one
    for _, q in ipairs({ "keep epic", "epische", "wunschliste", "wish list", "upgrade", "taskbar", "taskleiste" }) do
      if #C:FindHits(q) == 1 then one = q break end
    end
    CK("there is a one-hit query", one ~= nil, true)
    C:SelectCategory(1)
    type_(one)
    local hit = C:FindHits(one)[1]
    CK("jumped to its page", C.activeCat, hit.cat)
    CK("no list", C.showingResults, false)
    CK("it is lit up", C.hl:IsShown() and C.hlItem == hit.item, true)
    CK("the page title follows", C.pageTitle:GetText(), C:CategoryName(hit.cat))
    CK("the option is in the view", hit.item.y - C.scrollY >= 0 and hit.item.y + hit.item.h - C.scrollY <= C.VIEW_H, true)
    Pass(3)
    CK("the light goes out", C.hl:IsShown(), false)
    -- several hits: a list
    type_("sound")
    local hits = C:FindHits("sound")
    CK("list shown", C.showingResults, true)
    CK("more than one hit", #hits > 1, true)
    CK("list entries (max 14)", (function() local n = 0 for _, b in ipairs(C.resultButtons) do if b:IsShown() then n = n + 1 end end return n end)(), math.min(#hits, 14))
    CK("title says how many", C.pageTitle:GetText(), ADDON:L("CFG_SEARCH_RESULTS", #hits))
    CK("no page shows behind the list", (function() for _, p in ipairs(C.panels) do if p:IsShown() then return false end end return true end)(), true)
    CK("reset button hidden in the list", C.catResetBtn:IsShown(), false)
    local first = C.resultButtons[1]
    first._s.OnClick(first)
    CK("click: page of the hit", C.activeCat, first.entry.cat)
    CK("click: list gone", C.showingResults, false)
    if first.entry.item then CK("click: lit", C.hlItem, first.entry.item) end
    -- no hit
    type_("xyzzyqq")
    CK("empty list", C.showingResults, true)
    CK("says so", C.resultsNote:GetText(), ADDON:L("CFG_SEARCH_NONE"))
    CK("no result button", (function() for _, b in ipairs(C.resultButtons) do if b:IsShown() then return false end end return true end)(), true)
    -- clearing the box brings the page back
    C:SelectCategory(3) type_("sound") type_("")
    CK("page back", C.activeCat, 3) CK("page shown", C.panels[3]:IsShown(), true) CK("no list", C.showingResults, false)
    -- a click in the category list ends the search
    type_("sound") C.nav[2]._s.OnClick(C.nav[2])
    CK("category click empties the box", C.searchBox:GetText(), "") CK("category opened", C.activeCat, 2)
    -- many hits: only the first 14, and the rest is announced
    type_("e")
    CK("a very short query gives a capped list", (function() local n = 0 for _, b in ipairs(C.resultButtons) do if b:IsShown() then n = n + 1 end end return n end)(), 14)
    CK("the rest is announced", C.resultsNote:GetText(), ADDON:L("CFG_SEARCH_MORE", #C.lastHits - 14))
    -- enter takes the first hit
    type_("sound") C.searchBox._s.OnEnterPressed(C.searchBox)
    CK("enter: first hit", C.activeCat, C.lastHits[1].cat)
    C.searchBox._s.OnEscapePressed(C.searchBox)
  `);
  noFails(env);
});

matrix("6c/7: dependent options are greyed while their main option is off, and do nothing then", (env) => {
  env.login();
  env.run(OPTIONS_LUA);
  env.run(`
    local C = ADDON.ConfigUI C:Toggle()
    local function dis(key) return Ctl(key).widget.frDisabled == true end
    -- sounds
    Flip("soundEnabled", false)
    for _, k in ipairs({ "soundOnWin", "soundOnCrit100", "soundOnFail1", "soundOwnOnly", "soundNewRoll", "soundWarn", "soundChannel", "soundChoices.WIN", "soundChoices.WISH" }) do CK("sound off greys " .. k, dis(k), true) end
    CK("test button greyed", Btn("BTN_TEST_SOUND").btn.frDisabled, true)
    CK("label greyed", Ctl("soundOnWin").label:GetAlpha() < 1, true)
    local before = Cfg().soundOnWin
    Click(Ctl("soundOnWin").widget) CK("a greyed checkbox changes nothing", Cfg().soundOnWin, before)
    local ch = Cfg().soundChannel Click(Ctl("soundChannel").widget) CK("a greyed cycle changes nothing", Cfg().soundChannel, ch)
    Flip("soundEnabled", true)
    for _, k in ipairs({ "soundOnWin", "soundChannel", "soundChoices.WIN" }) do CK("sound on frees " .. k, dis(k), false) end
    CK("test button free", Btn("BTN_TEST_SOUND").btn.frDisabled, false)
    -- motion
    Flip("reducedMotion", true)
    for _, k in ipairs({ "animDuration", "showDieSpin", "rollAnimation", "winAnimation" }) do CK("reduced motion greys " .. k, dis(k), true) end
    Flip("reducedMotion", false)
    CK("and frees them", dis("animDuration"), false)
    -- group counters
    Flip("showPartyCounters", false)
    for _, k in ipairs({ "partyCounterSide", "partyCounterOffsetX", "partyCounterOffsetY" }) do CK("counters off greys " .. k, dis(k), true) end
    Flip("showPartyCounters", true) CK("counters on frees", dis("partyCounterSide"), false)
    -- history: epic wins only matter while a retention time is set
    Cfg().retainDays = 0 C:Refresh() CK("keep epic greyed at 0 days", dis("keepEpicWins"), true)
    Cfg().retainDays = 30 C:Refresh() CK("keep epic free at 30 days", dis("keepEpicWins"), false)
    -- deathroll / custom rolls / FlareUI / direct loot / participant list
    Flip("showDeathrolls", false) CK("deathroll timeout", dis("deathrollTimeoutSec") and dis("deathrollMinMax"), true) Flip("showDeathrolls", true)
    Flip("showCustomRolls", false) CK("custom window", dis("customRollWindow"), true) Flip("showCustomRolls", true)
    Flip("yieldRollsToFlareUI", true) CK("FlareUI greys the Blizzard replacement", dis("replaceBlizzardRollFrames"), true) CK("but not itself", dis("yieldRollsToFlareUI"), false)
    Flip("yieldRollsToFlareUI", false) CK("back", dis("replaceBlizzardRollFrames"), false)
    Flip("trackDirectLoot", false) CK("direct loot quality", dis("minDirectLootQuality"), true) Flip("trackDirectLoot", true)
    Flip("showParticipantList", false) CK("participant tooltips", dis("playerTooltips"), true) Flip("showParticipantList", true)
    -- a switch of the profile or a reset refreshes the greying too
    Cfg().soundEnabled = false C:Refresh() CK("refresh applies it", dis("soundOnWin"), true)
    Cfg().soundEnabled = true C:Refresh() CK("refresh frees it", dis("soundOnWin"), false)
  `);
  noFails(env);
});

matrix("6c/7: a slider sets the options it gates at once, and the whole row of a checkbox is the button", (env) => {
  env.login();
  env.run(OPTIONS_LUA);
  env.run(`
    local C = ADDON.ConfigUI C:Toggle()
    local function dis(key) return Ctl(key).widget.frDisabled == true end
    Cfg().retainDays = 0 C:Refresh()
    CK("greyed while the retention is off", dis("keepEpicWins"), true)
    -- the slider is moved (what a drag does), not the table written behind its back
    local sl = Ctl("retainDays").widget
    sl:SetValue(30)
    CK("the value is written", Cfg().retainDays, 30)
    CK("the option it gates is free at once, without opening the window again", dis("keepEpicWins"), false)
    sl:SetValue(0)
    CK("greyed again at 0", dis("keepEpicWins"), true)
    -- a click on the text of a checkbox has to toggle it: the button covers the box and its label
    local cb, lbl = Ctl("keepEpicWins").widget, Ctl("keepEpicWins").label
    CK("the button covers the box and the text", cb:GetWidth() >= 22 + 4 + lbl:GetStringWidth(), true)
    CK("its height stays the height of the row", cb:GetHeight(), 22)
    -- a long label that has to wrap keeps the whole row clickable
    local wrapped
    for _, c in ipairs(C.controls) do
      if c.kind == "CHECK" and c.label._w and c.label._w > 0 then wrapped = c break end
    end
    if wrapped then CK("a wrapped label: the button is the row", wrapped.widget:GetWidth() >= wrapped.label:GetWidth() + 20, true) end
  `);
  noFails(env);
});

matrix("6c/8: the page reset resets only the fields of its page, after two clicks, and announces it", (env) => {
  env.login();
  env.run(OPTIONS_LUA);
  env.run(`
    local C = ADDON.ConfigUI C:Toggle()
    local cfg = Cfg()
    cfg.soundEnabled = false cfg.soundOnWin = false cfg.soundChannel = "Master" cfg.soundChoices.WIN = "COIN" cfg.flashTaskbar = false
    cfg.theme = "ARCANE" cfg.scale = 1.3 cfg.customAccent = { 0.1, 0.2, 0.3 } cfg.diceSkin = "FIRE"
    cfg.stagePoint = { "TOPLEFT", "UIParent", "TOPLEFT", 10, -10 } cfg.contextModes.RAID = "OFF" cfg.locale = "enUS"
    C:SelectCategory(8) -- sounds
    local rb = C.catResetBtn
    CK("reset button shown", rb:IsShown(), true)
    CK("tooltip announces it", (function() TIP_LINES = {} rb._s.OnEnter(rb) return TIP_LINES[1] end)() ~= nil, true)
    Click(rb)
    CK("first click only arms", cfg.soundEnabled, false)
    CK("the button says it cannot be undone", rb:GetText():find(ADDON:L("BTN_CAT_RESET_CONFIRM"), 1, true) ~= nil, true)
    -- another page disarms
    C:SelectCategory(3) C:SelectCategory(8)
    CK("page change disarms", rb:GetText(), ADDON:L("BTN_CAT_RESET"))
    Click(rb) Pass(6)
    CK("falls back after a few seconds", rb:GetText(), ADDON:L("BTN_CAT_RESET"))
    Click(rb) Click(rb)
    CK("sound on again", cfg.soundEnabled, true) CK("win sound", cfg.soundOnWin, true) CK("channel", cfg.soundChannel, "SFX")
    CK("sound choice", cfg.soundChoices.WIN, "DEFAULT") CK("taskbar flash (same page)", cfg.flashTaskbar, true)
    -- other pages untouched
    CK("theme untouched", cfg.theme, "ARCANE") CK("scale untouched", cfg.scale, 1.3) CK("dice skin untouched", cfg.diceSkin, "FIRE")
    CK("accent untouched", cfg.customAccent[1], 0.1) CK("stage position untouched", cfg.stagePoint ~= nil, true)
    CK("context untouched", cfg.contextModes.RAID, "OFF") CK("other sub field of the same table untouched", cfg.contextModes.WORLD, "FULL")
    CK("chat says which page", Printed(C:CategoryName(8)), true)
    CK("the window shows it", Ctl("soundOnWin").widget:GetChecked(), true)
    -- the look page includes the accent colour; the position stays
    C:SelectCategory(3) Click(rb) Click(rb)
    CK("theme reset", cfg.theme, "MIDNIGHT") CK("scale reset", cfg.scale, 1.0) CK("dice skin reset", cfg.diceSkin, "CLASSIC")
    CK("accent reset", cfg.customAccent[1], 0.20)
    CK("stage position still untouched", cfg.stagePoint ~= nil, true)
    CK("the reset of the look has no 'sound' side effect", #SOUNDS, 0)
    -- the general page resets one entry of a table, not the table
    cfg.contextModes.WORLD = "OFF" cfg.contextModes.RAID = "OFF"
    C:SelectCategory(1) Click(rb) Click(rb)
    CK("context reset", cfg.contextModes.RAID .. cfg.contextModes.WORLD, "COMPACTFULL")
    CK("locale reset", cfg.locale, "AUTO")
    -- the defaults table itself is never changed by a reset
    CK("defaults intact", ADDON.DEFAULT_CONFIG.contextModes.RAID, "COMPACT")
    cfg.customAccent[1] = 0.9 C:SelectCategory(3) Click(rb) Click(rb)
    CK("defaults not shared", ADDON.DEFAULT_CONFIG.customAccent[1], 0.20)
  `);
  noFails(env);
});

matrix("6c/9: the FlareUI switch is on the first page, at the top, and works", (env) => {
  env.login();
  env.run(OPTIONS_LUA);
  env.run(`
    local C = ADDON.ConfigUI
    C:Open()
    CK("opens on the general page", C.activeCat, 1)
    local first = C.cats[1].layout.items[1]
    CK("the first thing is the item roll owner section", first.kind, "HEADER")
    local yield = Ctl("yieldRollsToFlareUI")
    CK("on the general page", yield.cat, 1)
    CK("first option of the page", C.cats[1].layout.items[2], yield.item)
    CK("at the top", yield.item.y < 40, true)
    CK("in view without scrolling", yield.item.y + yield.item.h < C.VIEW_H, true)
    CK("the way back is explained next to it", C.notes[1].key, "CFG_NOTE_OWNER")
    local r = StartRoll("Box") Pass(0.5)
    CK("a card", CardsFor(r), 1)
    PRINTS = {}
    Flip("yieldRollsToFlareUI", true)
    CK("config", Cfg().yieldRollsToFlareUI, true) CK("question marked answered", Cfg().flareUIAsked, true)
    CK("the hint with the way back", Printed("FLARE_BACK_HINT"), true)
    CK("the card leaves", CardsFor(r), 0)
    Flip("yieldRollsToFlareUI", false)
    CK("the card is back", CardsFor(r), 1)
    CK("the explanation names the command", ADDON:L("CFG_NOTE_OWNER"):find("/fr owner forever", 1, true) ~= nil, true)
    -- the search finds it as well
    local hits = C:FindHits("flareui")
    CK("search finds it first", hits[1].ctrl == yield or hits[1].isCategory, true)
  `);
  noFails(env);
});

matrix("6c/10: /fr config <page> opens a page; aliases, both languages, unknown names, help", (env) => {
  env.login();
  env.run(OPTIONS_LUA);
  env.run(`
    local C = ADDON.ConfigUI
    Slash("config")
    CK("/fr config opens", C.frame:IsShown(), true)
    Slash("config")
    CK("/fr config closes again", C.frame:IsShown(), false)
    local want = {
      general = 1, allgemein = 1, cards = 2, karten = 2, ["würfe & karten"] = 2, ["Wuerfe"] = 2, ["rolls & cards"] = 2, look = 3, Aussehen = 3, appearance = 3,
      custom = 4, texte = 4, texts = 4, wuerfel = 4, einblendungen = 4,
      position = 5, group = 6, GRUPPE = 6, raid = 7, deathroll = 7, ["deathroll & raid"] = 7, sounds = 8, ["töne"] = 8, toene = 8, history = 9, ["historie & daten"] = 9, daten = 9,
      advanced = 10, erweitert = 10,
    }
    for name, idx in pairs(want) do
      C.frame:Hide()
      Slash("config " .. name)
      CK("shown: " .. name, C.frame:IsShown(), true)
      CK("page: " .. name, C.activeCat, idx)
      CK("only its page: " .. name, C.panels[idx]:IsShown(), true)
    end
    -- the other spellings of the command
    C.frame:Hide() Slash("options sounds") CK("options <page>", C.activeCat, 8) CK("shown", C.frame:IsShown(), true)
    C.frame:Hide() Slash("settings group") CK("settings <page>", C.activeCat, 6)
    -- a second call with a page does not close the window
    Slash("config look") CK("stays open", C.frame:IsShown(), true) CK("moves on", C.activeCat, 3)
    -- unknown
    PRINTS = {} C.frame:Hide() Slash("config nonsense")
    CK("says it", Printed("nonsense"), true) CK("lists the pages", Printed("advanced"), true) CK("still opens the window", C.frame:IsShown(), true)
    -- the help names the form
    PRINTS = {} Slash("help")
    CK("help line", Printed("/fr config [") , true)
    CK("help line names a page", Printed("history"), true)
    CK("ids", C:CategoryIds(), "general, cards, look, custom, position, group, raid, sounds, history, advanced")
  `);
  noFails(env);
});

matrix("6c/11: the entry in the game's settings: registered once, one button, nothing protected touched in combat", (env) => {
  env.run(`COMBAT = true`);
  env.login();
  env.run(`
    local C = ADDON.ConfigUI
    CK("not registered while in combat", #SETTINGS.canvas, 0)
    CK("waits for the end of the fight", C.blizzPending, true)
    COMBAT = false
    Fire("PLAYER_REGEN_ENABLED")
    CK("registered after the fight", #SETTINGS.canvas, 1)
    CK("name", SETTINGS.canvas[1].name, "ForeverRoll")
    CK("added to the add-on list", SETTINGS.registered[1], SETTINGS.canvas[1])
    Fire("PLAYER_REGEN_ENABLED") Fire("PLAYER_LOGIN")
    CK("only once", #SETTINGS.canvas, 1)
    local p = SETTINGS.canvas[1].frame
    p._s.OnShow(p)
    CK("button text", p.button:GetText(), ADDON:L("BLIZZ_OPEN"))
    CK("description", p.desc:GetText(), ADDON:L("BLIZZ_DESC"))
    CK("the window is not built yet", C.frame, nil)
    -- the button opens our window and closes the game's settings (out of combat)
    SettingsPanel._shown = true
    p.button._s.OnClick(p.button)
    CK("window open", C.frame:IsShown(), true)
    CK("settings closed", #HIDDEN_PANELS, 1)
    CK("settings really hidden", SettingsPanel:IsShown(), false)
    -- again: our window stays open (Open, not Toggle)
    p.button._s.OnClick(p.button) CK("stays open", C.frame:IsShown(), true)
    -- in combat: our own window opens, the game's settings window is left alone
    C.frame:Hide() SettingsPanel._shown = true COMBAT = true
    p.button._s.OnClick(p.button)
    CK("combat: window open", C.frame:IsShown(), true)
    CK("combat: settings untouched", #HIDDEN_PANELS, 1)
    CK("combat: no error", FAILS ~= nil, true)
    -- the language change reaches the panel
    COMBAT = false ADDON:GetConfig().locale = "deDE" C:RefreshLocale()
    CK("panel in German", p.button:GetText(), ADDON:LIn("deDE", "BLIZZ_OPEN"))
  `);
  noFails(env);
});

matrix("6c/12: the entry in the settings is there right after login, out of combat, and opens the page of the window", (env) => {
  env.login();
  env.run(`
    local C = ADDON.ConfigUI
    CK("one category", #SETTINGS.canvas, 1) CK("id", SETTINGS.canvas[1]:GetID(), 1) CK("title", SETTINGS.canvas[1]:GetName(), "ForeverRoll")
    CK("no pending", C.blizzPending == nil or C.blizzPending == false, true)
    local created = CREATED.n
    SETTINGS.canvas[1].frame.button._s.OnClick(SETTINGS.canvas[1].frame.button)
    CK("a click builds the window", C.frame ~= nil and C.frame:IsShown(), true)
  `);
  noFails(env);
});

matrix("6c/13: ESC closes the window; the position is remembered and restored", (env) => {
  env.login();
  env.run(OPTIONS_LUA);
  env.run(`
    local C = ADDON.ConfigUI C:Toggle()
    local special = false
    for _, n in ipairs(UISpecialFrames) do if n == "ForeverRollConfigFrame" then special = true end end
    CK("ESC closes it (UISpecialFrames)", special, true)
    CK("named frame", _G.ForeverRollConfigFrame, C.frame)
    CK("kept on the screen", C.frame.SetClampedToScreen ~= nil, true)
    CK("nothing saved before it moved", ForeverRollDB.configWindow, nil)
    CK("movable", C.frame._s.OnDragStart ~= nil, true)
    C.frame:ClearAllPoints() C.frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 120, -80)
    C.frame._s.OnDragStop(C.frame)
    local p = ForeverRollDB.configWindow
    CK("saved", p.point .. p.relPoint .. math.floor(p.x) .. "," .. math.floor(p.y), "TOPLEFTTOPLEFT120,-80")
    C.frame:Hide() C.frame:Show()
    CK("same place after closing and opening", select(4, C.frame:GetPoint(1)), 120)
    -- a damaged entry is ignored
    ForeverRollDB.configWindow = { point = "NOWHERE", x = "a" }
    C:RestorePosition() CK("damaged entry ignored", select(4, C.frame:GetPoint(1)), 120)
  `);
  noFails(env);
});

matrix("6c/14: a fresh start with a saved position opens the window there", (env) => {
  env.login();
  env.run(`
    local C = ADDON.ConfigUI C:Toggle()
    local pt, _, rel, x, y = C.frame:GetPoint(1)
    CK("restored", pt .. rel .. x .. "," .. y, "BOTTOMRIGHTBOTTOMRIGHT-60,90")
  `);
  noFails(env);
}, { savedVariables: `{ configWindow = { point = "BOTTOMRIGHT", relPoint = "BOTTOMRIGHT", x = -60, y = 90 } }` });

matrix("6c/15: old SavedVariables: the window shows them and changes nothing it was not asked to change", (env) => {
  env.login();
  env.run(OPTIONS_LUA);
  env.run(`
    local C = ADDON.ConfigUI C:Toggle()
    local runs0 = #ForeverRollDB.runs
    CK("enabled off is shown", Ctl("enabled").widget:GetChecked(), false)
    CK("theme shown", Ctl("theme").widget:GetText():find(ADDON:L("THEME_ARCANE"), 1, true) ~= nil, true)
    CK("context shown", Ctl("contextModes.WORLD").widget:GetText():find(ADDON:L("CTX_MODE_OFF"), 1, true) ~= nil, true)
    CK("sound choice shown", Ctl("soundChoices.WIN").widget:GetText():find(ADDON:L("SNDCHOICE_COIN"), 1, true) ~= nil, true)
    CK("a new default is filled in", Ctl("badgeStyle").widget:GetText():find(ADDON:L("BADGE_WINS_ROLLS_SHORT"), 1, true) ~= nil, true)
    for i = 1, #C.cats do C:SelectCategory(i) end
    C:Search("sound") C:Search("")
    CK("unknown field kept", ForeverRollDB.config.futureThing, 5)
    CK("value kept", ForeverRollDB.config.theme, "ARCANE")
    CK("nothing written by looking", ForeverRollDB.configWindow, nil)
    CK("history kept", #ForeverRollDB.runs, runs0)
    -- a page reset only touches its own page, also with an old table
    C:SelectCategory(9) Click(C.catResetBtn) Click(C.catResetBtn)
    CK("unknown field still kept", ForeverRollDB.config.futureThing, 5)
    CK("other page kept", ForeverRollDB.config.theme, "ARCANE")
    CK("history kept after the reset", #ForeverRollDB.runs, runs0)
  `);
  noFails(env);
}, { savedVariables: `{ config = { enabled = false, theme = "ARCANE", soundChoices = { WIN = "COIN" }, contextModes = { WORLD = "OFF", DUNGEON = "FULL", RAID = "COMPACT" }, futureThing = 5 }, runs = { { id = "r1", startedAt = 1, items = {} } } }` });

matrix("6c/16: the language can change while the window is open (page, search, texts, tooltips)", (env) => {
  env.login();
  env.run(OPTIONS_LUA + GEOMETRY);
  env.run(`
    local C = ADDON.ConfigUI C:Toggle()
    C:SelectCategory(8)
    local cfg = Cfg()
    -- through the window's own language button
    cfg.locale = "enUS"
    local lc = Ctl("locale")
    C:SelectCategory(1)
    Click(lc.widget) -- a menu opens (3 choices): choose German
    local items = ADDON.ChoiceMenu.frame.buttons
    local de for _, b in ipairs(items) do if b.item and b.item.value == "deDE" then de = b end end
    CK("the menu has German", de ~= nil, true)
    de._s.OnClick(de)
    CK("German chosen", cfg.locale, "deDE")
    CK("category list in German", C.nav[2]:GetText():find("Würfe", 1, true) ~= nil, true)
    CK("page title in German", C.pageTitle:GetText(), "Allgemein")
    CK("title in German", Ctl("enabled").label:GetText(), ADDON:LIn("deDE", "CFG_ENABLED"))
    CK("headers in German", C.headers[1].fs:GetText():find(ADDON:LIn("deDE", "CS_OWNER"), 1, true) ~= nil, true)
    CK("note in German", C.notes[1].fs:GetText(), ADDON:LIn("deDE", "CFG_NOTE_OWNER"))
    CK("search hint in German", C.searchHint:GetText(), ADDON:LIn("deDE", "CFG_SEARCH_HINT"))
    CK("reset button in German", C.catResetBtn:GetText():find("Standard", 1, true) ~= nil, true)
    CK("button in German", Btn("BTN_OPEN_HISTORY").btn:GetText(), ADDON:LIn("deDE", "BTN_OPEN_HISTORY"))
    CK("cycle in German", Ctl("theme").widget:GetText():find(ADDON:LIn("deDE", "CFG_THEME"), 1, true) ~= nil, true)
    TIP_LINES = {} Ctl("enabled").widget._s.OnEnter(Ctl("enabled").widget)
    CK("tooltip in German", TIP_LINES[#TIP_LINES], ADDON:LIn("deDE", "CFG_ENABLED_TT"))
    CheckGeometry("de")
    -- a list of search results follows the language too
    C:Search("sound") CK("list", C.showingResults, true)
    cfg.locale = "enUS" C:RefreshLocale()
    CK("list title follows", C.pageTitle:GetText(), ADDON:LIn("enUS", "CFG_SEARCH_RESULTS"):format(#C.lastHits))
    CK("list buttons follow", C.resultButtons[1]:GetText():find(ADDON:LIn("enUS", C.resultButtons[1].entry.labelKey), 1, true) ~= nil, true)
    C:Search("")
    CheckGeometry("en")
  `);
  noFails(env);
});

matrix("6c/17: in combat the window opens, searches, resets and keeps working", (env) => {
  env.login();
  env.run(OPTIONS_LUA);
  env.run(`
    COMBAT = true
    local C = ADDON.ConfigUI
    Slash("config sounds")
    CK("open in combat", C.frame:IsShown(), true) CK("page", C.activeCat, 8)
    C:Search("sound") C:Search("")
    Flip("soundEnabled", false) CK("option works", Cfg().soundEnabled, false)
    Click(C.catResetBtn) Click(C.catResetBtn) CK("reset works", Cfg().soundEnabled, true)
    C.frame:Hide() CK("closes", C.frame:IsShown(), false)
    C:Toggle() CK("toggle", C.frame:IsShown(), true)
    COMBAT = false
  `);
  noFails(env);
});

matrix("6c/18: opening again builds nothing new; the frames are reused", (env) => {
  env.login();
  env.run(OPTIONS_LUA);
  env.run(`
    local C = ADDON.ConfigUI
    Cfg().tourDone = true -- package 7: the first-start tour (its own frames, built once) must not pop up in this count
    local n0 = CREATED.n
    CK("no window before the first open (D7)", C.frame, nil)
    C:Toggle()
    local n1 = CREATED.n
    CK("the first open builds it", n1 > n0, true)
    -- warm up the one lazily built thing: the result buttons and the highlight
    C:Search("e") C:Search("sound") C:Search("keep epic") C:Search("")
    local n2 = CREATED.n
    local widgets = #C.controls + #C.actionButtons
    for _ = 1, 6 do
      C:Toggle() C:Toggle()
      for i = 1, #C.cats do C:SelectCategory(i) end
      C:Search("sound") C:Search("e") C:Search("keep epic") C:Search("xyzzy") C:Search("")
      Slash("config sounds") Slash("config look") Slash("config")
      C:RefreshLocale() C:Refresh() C:ReflowAll()
      Click(C.catResetBtn) Pass(6)
    end
    CK("no new frame or region", CREATED.n, n2)
    CK("same controls", #C.controls + #C.actionButtons, widgets)
    CK("same pages", #C.panels, 10)
  `);
  noFails(env);
});

matrix("6c/19: values still reach the config and the game: an option of every kind, the same as before", (env) => {
  env.login();
  env.run(OPTIONS_LUA);
  env.run(`
    local C = ADDON.ConfigUI C:Toggle()
    local cfg = Cfg()
    -- checkbox
    Flip("hideInCombat", true) CK("check", cfg.hideInCombat, true)
    -- slider (snapped to its step, like before)
    local s = Ctl("alpha") s.widget:SetValue(0.7) CK("slider", math.abs(cfg.alpha - 0.7) < 1e-9, true) CK("slider text", s.valueText:GetText(), "70%")
    Ctl("autoHideSeconds").widget:SetValue(0) CK("slider off text", Ctl("autoHideSeconds").valueText:GetText(), ADDON:L("CFG_VALUE_OFF"))
    -- a refresh does not write the snapped values back
    cfg.scale = 1.07 C:Refresh() CK("refresh writes nothing", cfg.scale, 1.07)
    -- cycle: two choices switch, three or more open the menu
    local g = Ctl("growDirection") Click(g.widget) CK("two choices switch", cfg.growDirection, "UP")
    local t = Ctl("theme") Click(t.widget)
    CK("a menu opens", ADDON.ChoiceMenu:IsShown(), true)
    local b = ADDON.ChoiceMenu.frame.buttons[2] b._s.OnClick(b)
    CK("menu choice", cfg.theme, "CLASSIC_GOLD")
    -- sub keys
    local x = Ctl("contextModes.RAID") Click(x.widget) local m = ADDON.ChoiceMenu.frame.buttons[3] m._s.OnClick(m)
    CK("sub key", cfg.contextModes.RAID, "BLIZZARD")
    CK("sub key text", x.widget:GetText():find(ADDON:L("CTX_MODE_BLIZZARD"), 1, true) ~= nil, true)
    -- buttons
    local n = #SOUNDS
    Click(Btn("BTN_TEST_SOUND").btn) CK("test sound plays", #SOUNDS > n, true)
    -- the two-click buttons
    ForeverRollDB.runs = { { id = "a", startedAt = 1, items = {} } }
    Click(C.clearBtn) CK("first click arms", #ForeverRollDB.runs, 1) Click(C.clearBtn) CK("second clears", #ForeverRollDB.runs, 0)
    cfg.scale = 1.4 Click(C.resetBtn) CK("armed", cfg.scale, 1.4) Click(C.resetBtn) CK("all reset", cfg.scale, 1.0)
    -- profile
    local pr for _, c in ipairs(C.controls) do if c.kind == "PROFILE" then pr = c end end
    CK("delete greyed on Default", pr.deleteBtn.frDisabled, true)
    Click(pr.newBtn) CK("new profile", ADDON:GetProfileName() ~= "Default", true) CK("delete free", pr.deleteBtn.frDisabled, false)
    -- the escape key of the search box and the nav stay quiet
    C.searchBox._s.OnEscapePressed(C.searchBox)
  `);
  noFails(env);
});
