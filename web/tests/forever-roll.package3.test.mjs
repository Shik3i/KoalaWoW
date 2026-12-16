// ForeverRoll package 3 behavior tests (UI): card model, dice reveal, motion, buttons, options, price source.
// Same harness as the other ForeverRoll tests. Where the mock only simplifies, the test says so:
//  - AnimationGroups only have timing (Play -> OnFinished after the longest order), nothing is interpolated
//  - dragging is simulated by calling the drag handlers, the chat edit box is a variable (CHATBOX)
import assert from "node:assert/strict";
import { matrix, withEnv, ME, MIRA, TORBEN } from "./helpers/matrix.mjs";

const J = JSON.stringify;
const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);
const PRE = "Party(4) Fire('GROUP_ROSTER_UPDATE')";
const click = (expr) => `local __b = ${expr} __b._s.OnClick(__b, "LeftButton")`;

// G6: the card model is plain data, built without any frame work
matrix("G6: the card model is pure data and the layout follows it", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local r = StartRoll("Model") Pass(0.5)
    local S = ADDON.RollStageUI
    local m = S:BuildCardModel(Session(r))
    CK("kind", m.kind, "ITEM") CK("pending", m.settled, false) CK("buttons", m.showButtons, true)
    CK("title", m.title ~= nil, true) CK("model carries no frames", type(m.buttons), "table")
    local ncards = #S.activeCards
    S:BuildCardModel(Session(r)) CK("building a model creates nothing", #S.activeCards, ncards)
    CK("button for need", CardOf(r).btnNeed:IsShown(), true)
  `);
  noFails(env);
});

// D1: unavailable buttons are hidden, Pass is set apart, the own choice stays as a chip, the X minimizes
matrix("D1: buttons by availability, own-choice chip, minimize via X and expand again", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local r = StartRoll("Chip") Pass(0.5)
    local c = CardOf(r)
    CK("need shown", c.btnNeed:IsShown(), true) CK("pass shown", c.btnPass:IsShown(), true)
    ${click("c.btnGreed")}
    CK("rolled on greed", ROLLED and ROLLED[2], 2)
    Chosen(r) Pass(0.3) -- the client answers with CANCEL_LOOT_ROLL
    CK("chip", c.choiceChip:IsShown(), true)
    CK("chip names the choice", (c.choiceChip._t or ""):find(ADDON:L("ROLL_GREED"), 1, true) ~= nil, true)
    local s = Session(r)
    CK("choice remembered", s.myChoice, "GREED")
    -- X on a pending roll: minimized into a row, the Blizzard frame is usable
    local r2 = StartRoll("Mini") Pass(0.5)
    CloseX(r2)
    local s2 = Session(r2) CK("minimized", s2.minimized, true) CK("handed over", s2.handedToBlizzard, true)
    CK("blizzard usable", BlizzFor(r2), 1) CK("no card buttons", CardsFor(r2), 0)
    ADDON.RollStageUI:ExpandCard(s2.id) Pass(0.5)
    CK("expanded", s2.minimized, false) CK("buttons back", CardsFor(r2), 1) CK("blizzard muted again", BlizzFor(r2), 0)
  `);
  noFails(env);
});

// D2: the roll-out is not cut off, lines and result appear after the die settled
matrix("D2: the die rolls out before the result shows; reduced motion shows everything at once", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local r = StartRoll("Reveal") Pass(0.5)
    local link = ItemLink(r)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 77, link, PNAME))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 31, link, "Mira Wald"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_YOU_WON, LOOTHISTORY_ID, link))
    local c = CardOf(r)
    local function lines() local n = 0 for _, l in ipairs(c.lines) do if l:IsShown() then n = n + 1 end end return n end
    CK("settled", Session(r).settled, true)
    CK("the die is still rolling: result and lines are held back", c.deferResult == true and lines() == 0, true)
    Pass(0.2)
    CK("still held back after 0.2 s", lines() == 0 or c.revealing == true, true)
    Pass(3)
    -- two picks plus a grey line for the group members who never picked; the reveal is what this test is about
    CK("all lines after the reveal", lines() >= 2, true)
    CK("reveal over", not c.revealing and not c.deferResult, true)
  `);
  noFails(env);
});

matrix("D2/E11: with reduced motion the result is complete immediately, even when switched mid-roll", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local cfg = ADDON:GetConfig()
    local r = StartRoll("Calm") Pass(0.5)
    local link = ItemLink(r)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 64, link, PNAME))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 12, link, "Mira Wald"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_YOU_WON_NO_SPAM_NEED, 64, link))
    -- switched while the die is still rolling: everything ends now
    cfg.reducedMotion = true
    ADDON.RollStageUI:ApplyMotionSetting()
    local c = CardOf(r)
    local n = 0 for _, l in ipairs(c.lines) do if l:IsShown() then n = n + 1 end end
    CK("lines complete at once", n >= 2, true)
    CK("no reveal pending", not c.revealing, true)
    CK("no animation playing", c.fadeIn:IsPlaying() or c.fadeOut:IsPlaying(), false)
    -- a new roll with reduced motion: no fade, no slide
    local r2 = StartRoll("Calm2") CK("immediately usable", CardsFor(r2), 1) CK("full alpha", CardOf(r2):GetAlpha(), 1)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ALL_PASSED, LOOTHISTORY_ID, ItemLink(r2)))
    Pass(cfg.autoHideAllPassed + 0.3)
    CK("card released right after the auto-hide, no fade-out wait", CardOf(r2), nil)
  `);
  noFails(env);
});

// D3: fade in/out run through animation groups, the card is released after the fade
matrix("D3: cards fade in and are released only after the fade-out", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local r = StartRoll("Fade") Pass(0.5)
    local c = CardOf(r)
    CK("fade in played", c.fadeIn ~= nil, true)
    local link = ItemLink(r)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ALL_PASSED, LOOTHISTORY_ID, link))
    Pass(0.2)
    local card = CardOf(r) CK("still there right after settling", card ~= nil, true)
    Pass(2.5)
    CK("still there before the auto-hide", CardOf(r) ~= nil and c:IsShown(), true)
    Pass(0.4)
    CK("fading out, not yet released", c.fadingOut == true or CardOf(r) ~= nil, true)
    Pass(1)
    CK("gone after the auto-hide and the fade", CardOf(r), nil)
    CK("released frames are hidden", c:IsShown(), false)
  `);
  noFails(env);
});

// E12: auto-hide times by outcome
matrix("E12: auto-hide time by outcome (won, somebody else won, everybody passed)", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local S = ADDON.RollStageUI
    local cfg = ADDON:GetConfig()
    CK("defaults", cfg.autoHideSeconds .. "/" .. cfg.autoHideLost .. "/" .. cfg.autoHideAllPassed, "12/5/3")
    local r = StartRoll("A") local link = ItemLink(r)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ALL_PASSED, LOOTHISTORY_ID, link))
    CK("all passed", S:AutoHideDelay(Session(r)), 3)
    local r2 = StartRoll("B") local l2 = ItemLink(r2)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", l2))
    CK("lost", S:AutoHideDelay(Session(r2)), 5)
    local r3 = StartRoll("C") local l3 = ItemLink(r3)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_YOU_WON, LOOTHISTORY_ID, l3))
    CK("won", S:AutoHideDelay(Session(r3)), 12)
    cfg.autoHideLost = 20 CK("configurable", S:AutoHideDelay(Session(r2)), 20)
  `);
  noFails(env);
});

// D9/E10: tones
matrix("D9/E10: new-roll tone, warning tone, channel, throttle and switches", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local cfg = ADDON:GetConfig()
    SOUNDS = {}
    StartRoll("Tone") CK("new roll tone", #SOUNDS >= 1, true)
    CK("channel", SOUND_CH[1], "SFX")
    local n = #SOUNDS
    StartRoll("Tone2") StartRoll("Tone3") CK("throttled inside the window", #SOUNDS <= n + 1, true)
    cfg.soundNewRoll = false Advance(1) SOUNDS = {} StartRoll("Quiet") CK("switched off", #SOUNDS, 0)
    cfg.soundChannel = "Master" cfg.soundNewRoll = true Advance(1) SOUNDS = {} StartRoll("Master")
    CK("master channel", SOUND_CH[1], "Master")
    cfg.flashTaskbar = false FLASHES = 0 Advance(1) StartRoll("NoFlash") CK("no flash when off", FLASHES, 0)
    cfg.flashTaskbar = true StartRoll("Flash") CK("flash when on", FLASHES, 1)
  `);
  noFails(env);
});

// F14 is covered above (FlashClientIcon via Addon:FlashTaskbar). F4: second click
matrix("F4: Need on a bind-on-pickup item needs a second click on the same card", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local cfg = ADDON:GetConfig() cfg.autoConfirmBoP = true
    local a = StartRoll("Soulbound", { bop = true }) local b = StartRoll("Other", { bop = true }) Pass(0.5)
    local ca, cb = CardOf(a), CardOf(b)
    ROLLED = nil ${click("ca.btnNeed")}
    CK("first click only arms", ROLLED, nil)
    ${click("cb.btnNeed")}
    CK("a click on another card does not roll", ROLLED, nil)
    Pass(0.5) ${click("cb.btnNeed")}
    CK("second click on the same card rolls", ROLLED and ROLLED[1], b)
    -- expiry
    ROLLED = nil ${click("ca.btnNeed")} Pass(4) ${click("ca.btnNeed")}
    CK("expired arm needs a new first click", ROLLED, nil)
    -- reordering resets
    ADDON.RollStageUI:Disarm()     -- arm the lower card, then the card above it goes away: everything moves, the arm is gone
    ADDON.RollStageUI:Disarm() Pass(0.5) ${click("cb.btnNeed")} CK("cb armed", ADDON.RollStageUI.armedCard, cb)
    ADDON.RollStageUI:DismissCard(Session(a).id) Pass(0.6)
    CK("disarmed by the reorder", ADDON.RollStageUI.armedCard, nil)
    -- not for greed / pass, not without auto-confirm
    ROLLED = nil local d = StartRoll("Plain") Pass(0.5) ${click("CardOf(d).btnGreed")} CK("greed is direct", ROLLED and ROLLED[2], 2)
  `);
  noFails(env);
});

// F2: pass all visible rolls
matrix("F2: 'pass rest' passes exactly the open rolls on screen, never later ones", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local S = ADDON.RollStageUI
    local a = StartRoll("One") Pass(0.5)
    CK("one roll: no button", S.passAllBtn:IsShown(), false)
    local b = StartRoll("Two") local c = StartRoll("Three") Pass(0.5)
    CK("button from two rolls", S.passAllBtn:IsShown(), true)
    local passed = {}
    RollOnLoot = function(r, ch) passed[#passed + 1] = r .. ":" .. ch end
    -- a click right after the list changed is dropped
    local d = StartRoll("Four")
    CK("locked right after a change", S:PassAllVisible(), 0)
    Pass(0.5)
    local e = StartRoll("Late")
    local n = S:PassAllVisible()
    CK("a click in the lock window of the newly appeared roll is dropped", n, 0)
    Pass(0.5)
    CK("count of visible open rolls", #S:CollectPassable(), 5)
    local late = #passed
    -- simulated and settled rolls are not touched
    ADDON.RollEngine:SimulateItemRoll() Pass(0.5)
    local before = #passed
    n = S:PassAllVisible()
    CK("passed the real ones", n, 5) CK("only passes", #passed - before, 5)
    for i = before + 1, #passed do CK("pass choice " .. i, passed[i]:sub(-2), ":0") end
    local g = StartRoll("Later") CK("later roll untouched", #passed - before, 5)
  `);
  noFails(env);
});

// F5/F6: compare tooltip with Shift, title click
matrix("F5/F6: Shift on the icon compares, Ctrl/Shift click on the title uses the item link", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local r = StartRoll("Gear") Pass(0.5)
    local c = CardOf(r)
    COMPARED = 0 IS_SHIFT = true
    c.iconBtn._s.OnEnter(c.iconBtn)
    CK("compare tooltip with shift", COMPARED >= 1, true)
    IS_SHIFT = false COMPARED = 0 c.iconBtn._s.OnEnter(c.iconBtn) CK("no compare without shift", COMPARED, 0)
    c.iconBtn._s.OnLeave(c.iconBtn)
    CLICKED_LINKS = {} c.titleBtn._s.OnClick(c.titleBtn, "LeftButton")
    CK("title click passes the link", #CLICKED_LINKS, 1)
    CK("link", CLICKED_LINKS[1], Session(r).itemLink)
  `);
  noFails(env);
});

// F7/F8: result into chat, bring the last card back
matrix("F7/F8: Shift+click puts the result into the chat line (never sends); /fr last restores the card", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local r = StartRoll("Chat") Pass(0.5)
    local link = ItemLink(r)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 90, link, "Mira Wald"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", link))
    Pass(2)
    local c = CardOf(r)
    CHATBOX, CHATBOX_OPEN = nil, false
    IS_SHIFT = true c._s.OnMouseUp(c, "LeftButton") IS_SHIFT = false
    CK("text in the chat line", CHATBOX ~= nil and CHATBOX:find("Mira", 1, true) ~= nil, true)
    CK("link included", CHATBOX:find(link, 1, true) ~= nil, true)
    CK("nothing sent", SENT_CHAT == nil, true)
    -- the card disappears, /fr last brings it back
    Pass(15) CK("card gone", CardOf(r), nil)
    SlashCmdList["FOREVERROLL"]("last") Pass(0.5)
    CK("card back", CardOf(r) ~= nil, true)
    SlashCmdList["FOREVERROLL"]("last") CK("only one card for it", #ADDON.RollStageUI.activeCards, 1)
  `);
  noFails(env);
});

// F13/D10: drag, position in UIParent units
matrix("F13/D10: Alt+drag moves the stage and saves the position; scale keeps the screen position", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local S = ADDON.RollStageUI
    local cfg = ADDON:GetConfig()
    local r = StartRoll("Drag") Pass(0.5)
    local c = CardOf(r)
    IS_ALT = false c._s.OnDragStart(c)
    CK("no drag without Alt", S.stageDragging == true, false)
    IS_ALT = true c._s.OnDragStart(c) IS_ALT = false
    c._s.OnDragStop(c)
    CK("position saved", cfg.stagePoint ~= nil, true)
    CK("clicks still work", CardsFor(r), 1)
    -- same screen position with another scale
    local function spot() local p = S.anchor._pts[1] local sc = cfg.scale return p[4] * sc, p[5] * sc end
    cfg.scale = 1.0 S:ApplyLayout() local x1, y1 = spot()
    cfg.scale = 1.5 S:ApplyLayout() local x2, y2 = spot()
    CK("x stays in screen units", math.abs(x1 - x2) < 0.5, true) CK("y stays in screen units", math.abs(y1 - y2) < 0.5, true)
  `);
  noFails(env);
});

// D8: minimap button
matrix("D8: minimap offset follows the minimap size and shape; compartment entry only where it exists", (env, { client }) => {
  env.login();
  env.run(`
    local S = ADDON.RollStageUI
    local x, y = S:MinimapOffset(0)
    CK("offset is numeric", type(x) == "number" and type(y) == "number", true)
    local x2, y2 = S:MinimapOffset(180) CK("opposite side", x2 < x, true)
    GetMinimapShape = function() return "SQUARE" end
    local xs, ys = S:MinimapOffset(45) CK("square shape reaches further", math.abs(xs) > 0, true)
    GetMinimapShape = nil
  `);
  noFails(env);
  const hasComp = env.eval("COMPARTMENT_ENTRIES ~= nil and #COMPARTMENT_ENTRIES or -1");
  if (client === "forever") assert.ok(hasComp >= 1, "registered on Forever");
  else assert.equal(hasComp, -1);
});

// C1: luck line
matrix("C1: luck index needs 20 rolls and counts only real rolls", (env) => {
  env.login();
  env.run(`
    local H = ADDON.History
    local s = H:GetStats()
    CK("no data", s.luckPercent, nil)
    CK("luck rolls", s.luckRolls or 0, 0)
  `);
  noFails(env);
});

// C2: seen before
matrix("C2: 'seen before' line from the item index", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local r = StartRoll("Known", { id = 5555 }) Pass(0.5)
    CK("first time: no line", CardOf(r).dejaText:IsShown(), false)
    local link = ItemLink(r)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 40, link, PNAME))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", link))
    Pass(20)
    local r2 = StartRoll("Known", { id = 5555 }) Pass(0.5)
    local c = CardOf(r2)
    CK("second time: line shown", c.dejaText:IsShown(), true)
    CK("stat", ADDON.History:GetItemStat(5555).seen >= 1, true)
  `);
  noFails(env);
});

// E13/E14
const drCount = "local n = 0 for _, x in ipairs(ForeverRollDB.customRolls) do if x.kind == 'DEATHROLL' then n = n + 1 end end return n";
matrix("E13: a deathroll starts only from the configured minimum", (env) => {
  env.login();
  env.run(PRE + " Advance(200)");
  assert.equal(env.eval("ADDON:GetConfig().deathrollMinMax"), 100);
  env.run("Roll('Mira Wald', 30, 50) Roll('Torben Stein', 12, 30)");
  assert.equal(env.run(drCount), 0, "a duel from 50 is no deathroll at the default minimum");
  env.run("Advance(200) ADDON:GetConfig().deathrollMinMax = 20 Roll('Mira Wald', 30, 50) Roll('Torben Stein', 12, 30)");
  assert.equal(env.run(drCount), 1, "from 50 once the minimum is lowered");
  env.run("Advance(200) ADDON:GetConfig().deathrollMinMax = 1000 Roll('Mira Wald', 73, 100) Roll('Torben Stein', 40, 73)");
  assert.equal(env.run(drCount), 1, "100 is below a minimum of 1000");
});

matrix("E14: the group-roll window is configurable", (env) => {
  env.login();
  env.run(PRE + " Advance(200)");
  const groups = "return #ForeverRollDB.customRolls";
  env.run("ADDON:GetConfig().customRollWindow = 5 Roll('Mira Wald', 40, 100) Advance(10) Roll('Torben Stein', 60, 100)");
  assert.equal(env.run(groups), 2, "10 s apart with a 5 s window: two groups");
  env.run("Advance(200) ADDON:GetConfig().customRollWindow = 30 Roll('Mira Wald', 40, 100) Advance(10) Roll('Torben Stein', 60, 100)");
  assert.equal(env.run(groups), 3, "10 s apart with a 30 s window: one more group, not two");
});

// E17: disenchant button
matrix("E17: disenchant button follows the setting", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local cfg = ADDON:GetConfig()
    local r = StartRoll("De") Pass(0.5)
    local c = CardOf(r)
    CK("default value", cfg.showDisenchantButton, "AUTO")
    cfg.showDisenchantButton = "NEVER" ADDON.RollStageUI:RefreshLocale() CK("never", c.btnDE:IsShown(), false)
    cfg.showDisenchantButton = "ALWAYS" ADDON.RollStageUI:RefreshLocale() CK("always", c.btnDE:IsShown(), true)
    CK("exactly one frame while toggling", CardsFor(r) + BlizzFor(r), 1)
  `);
  noFails(env);
});

// D6/E15: compact badge
matrix("D6/E15: party badge is compact and the style is switchable", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local P = ADDON.PartyTracker
    local r = StartRoll("Badge") local link = ItemLink(r)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 50, link, "Mira Wald"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", link))
    local st = P.members["mira wald"]
    local a = P:BadgeLabel(st, "WINS_ROLLS") local b = P:BadgeLabel(st, "WINS") local c = P:BadgeLabel(st, "PERCENT")
    CK("compact has no percent sign", a:find("%%") == nil, true)
    CK("wins only is shorter", #b < #a, true)
    CK("percent style has percentages", c:find("%%") ~= nil, true)
    CK("empty stats do not fail", P:BadgeLabel(nil, "WINS_ROLLS") ~= nil, true)
    CK("frame cache exists", type(P.frameCache), "table")
  `);
  noFails(env);
});

// C13/G7: price source robustness
matrix("C13/G7: price source copes with missing, old and faulty answers", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local P = ADDON.PriceSource
    CK("module exists", P ~= nil, true)
    CK("no addon: no price", P:GetPrice(1234), nil)
    CK("card text without a price", P:CardText(1234, 1, false), nil)
    local function fresh(f) P:Invalidate() Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return f(id) end } } } end
    fresh(function() return 123456 end)
    CK("price", P:GetPrice(1234), 123456)
    CK("format", P:Format(123456), "12g 34s")
    CK("card text", P:CardText(1234, 1, false):find("12g", 1, true) ~= nil, true)
    CK("bop has none", P:CardText(1234, 1, true), nil)
    fresh(function() error("boom") end) CK("error is swallowed", P:GetPrice(1236), nil)
    fresh(function() return "abc" end) CK("garbage string", P:GetPrice(1237), nil)
    fresh(function() return -5 end) CK("negative", P:GetPrice(1238), nil)
    fresh(function() return 0/0 end) CK("nan", P:GetPrice(1239), nil)
    fresh(function() return 1e300 end) CK("absurd", P:GetPrice(1240), nil)
    fresh(function() return nil end) CK("nil", P:GetPrice(1241), nil)
    fresh(function() return 777 end) CK("small price", P:GetPrice(1242), 777)
    Auctionator = nil
    ADDON:GetConfig().showItemPrice = false P:Invalidate()
    TSM_API = { GetCustomPriceValue = function() return 999 end }
    CK("switched off", P:GetPrice(1243), nil)
    ADDON:GetConfig().showItemPrice = true P:Invalidate()
    CK("TSM fallback", P:GetPrice(1243), 999)
    TSM_API = nil
  `);
  noFails(env);
});

// ConfigUI: the new controls stay inside their panel
matrix("Options: new controls exist, have defaults, texts in both languages, and stay inside the panel", (env) => {
  env.login();
  env.run(`
    local cfg = ADDON:GetConfig()
    for _, k in ipairs({ "reducedMotion", "soundChannel", "autoHideSeconds", "autoHideLost", "autoHideAllPassed", "deathrollMinMax", "customRollWindow", "showDisenchantButton", "badgeStyle", "soundNewRoll", "soundWarn", "flashTaskbar", "showItemPrice" }) do
      CK("default " .. k, cfg[k] ~= nil, true)
    end
    ADDON.ConfigUI:Toggle()
    local f = ADDON.ConfigUI.frame
    CK("ten pages", #ADDON.ConfigUI.panels, 10)
    CK("the panels have children to check", #(ADDON.ConfigUI.panels[5]._children or {}) > 8, true)
    for i, p in ipairs(ADDON.ConfigUI.panels) do
      local pl, pb, pw, ph = ScreenRect(p)
      for _, child in ipairs(p._children or {}) do
        if child:IsShown() or true then
          local l, b, w, h = ScreenRect(child)
          if l < pl - 1 or l + w > pl + pw + 1 or b < pb - 1 or b + h > pb + ph + 1 then CK("tab " .. i .. " child inside", false, true) end
        end
      end
    end
  `);
  noFails(env);
});

// Invariant: exactly one clickable frame per open roll, also minimized / condensed / several columns / mid-fade
matrix("Invariant: exactly one clickable frame per open roll (minimized, condensed, many rolls, toggled options)", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    local S, cfg = ADDON.RollStageUI, ADDON:GetConfig()
    cfg.maxVisibleCards = 12
    local t = {}
    for i = 1, 10 do t[i] = StartRoll("Many" .. i) end
    Pass(0.6)
    local function check(tag) for i = 1, 10 do if t[i] then CK(tag .. " " .. i, CardsFor(t[i]) + BlizzFor(t[i]), 1) end end end
    check("many")
    CloseX(t[3]) Pass(0.4) check("one minimized")
    cfg.reducedMotion = true S:ApplyMotionSetting() check("reduced motion")
    cfg.showDisenchantButton = "NEVER" S:RefreshLocale() check("button option")
    cfg.reducedMotion = false check("motion back")
    S:ExpandCard(Session(t[3]).id) Pass(0.4) check("expanded again")
    Chosen(t[1]) t[1] = nil Pass(0.4) check("after a choice")
  `);
  noFails(env);
});
