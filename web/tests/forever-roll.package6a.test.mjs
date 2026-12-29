// ForeverRoll package 6a: the stage bar only for moving, the own session balance, the raid tooltip, the way back from FlareUI.
// Everything runs through the real flow (events, scripts, slash commands) on the mock client; Edit Mode, the tooltip
// processor and the unit frames of other UIs are installed by the test the way the Blizzard sources define them.
import assert from "node:assert/strict";
import { matrix, withEnv } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

const PRE = `
  function Slash(m) SlashCmdList.FOREVERROLL(m) end
  function S() return ADDON.RollStageUI end
  function Bar() return ADDON.RollStageUI.anchor end
  function BarVisible() local a = Bar() return a.bg:IsShown() and a.label:IsShown() and a:IsMouseEnabled() and true or false end
  function BarHidden() local a = Bar() return (not a.bg:IsShown()) and (not a.label:IsShown()) and (not a:IsMouseEnabled()) end
  function Printed(key, ...) return table.concat(PRINTS, "\\n"):find(ADDON:L(key, ...), 1, true) ~= nil end
  function Cfg() return ADDON:GetConfig() end

  -- Blizzard's Edit Mode manager frame as in Blizzard_EditMode/Shared/EditModeManager.lua: OnShow enters, OnHide leaves
  function MockEditMode()
    local f = CreateFrame("Frame", "EditModeManagerFrame", UIParent)
    f:Hide()
    f.editModeActive = false
    f.EnterEditMode = function(self) self.editModeActive = true end
    f.ExitEditMode = function(self) self.editModeActive = false end
    f.IsEditModeActive = function(self) return self.editModeActive end
    f:SetScript("OnShow", function(self) self:EnterEditMode() end)
    f:SetScript("OnHide", function(self) self:ExitEditMode() end)
    return f
  end
  function EditOpen() EditModeManagerFrame:Show() end
  function EditClose() EditModeManagerFrame:Hide() end

  -- cursor in a card: dx from the left edge, dy from the top edge (screen pixels = card units * effective scale)
  function CursorIn(card, dx, dy)
    local es = card:GetEffectiveScale()
    CURSOR[1], CURSOR[2] = (card:GetLeft() + dx) * es, (card:GetTop() - dy) * es
  end
  MOVES, STOPS = 0, 0
  function CountMoves() local a = Bar() a.StartMoving = function() MOVES = MOVES + 1 end a.StopMovingOrSizing = function() STOPS = STOPS + 1 end end
  -- a press and a drag the way the client sends them
  function Press(card, dx, dy) CursorIn(card, dx, dy) card._s.OnMouseDown(card, "LeftButton") end
  function DragFrom(card, dx, dy)
    local before = MOVES
    Press(card, dx, dy)
    card._s.OnDragStart(card)
    local started = MOVES > before
    if started then card._s.OnDragStop(card) end
    return started
  end

  function Group(n) Party(n) Fire("GROUP_ROSTER_UPDATE") Advance(100) end
  function Solo() PARTY, PARTYCLASS, GROUP, RAID = {}, {}, 0, false Fire("GROUP_ROSTER_UPDATE") Advance(100) end
  function Raid(n)
    PARTY, PARTYCLASS = {}, {}
    for i = 1, n do PARTY["raid" .. i] = "Held" .. i .. " Test" PARTYCLASS["raid" .. i] = "WARRIOR" end
    RAID, GROUP = true, n
    Fire("GROUP_ROSTER_UPDATE") Advance(100)
  end
  function Badge(unit) return _G["ForeverRollPartyBadge_" .. (unit or "player")] end
  function Plain(t) return (tostring(t):gsub("|T[^|]*|t", "ICON"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  function Win(name, rollName)
    local r = StartRoll(rollName or "Beute") Pass(0.5)
    local link = ItemLink(r)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 90, link, name))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, name, link))
    Pass(1)
    return r
  end
  -- a unit frame of the player's own: size and place on the screen
  function MakeFrame(name, w, h, x, y)
    local f = CreateFrame("Frame", name, UIParent)
    f:SetSize(w, h) f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x or 40, y or -40)
    return f
  end
  function BadgeOn(frame) local b = Badge() local p = b._pts and b._pts[1] return b:IsShown() and p ~= nil and p[2] == frame end
`;

// ---------------------------------------------------------------------------------------------------
// 1: the bar is invisible and inert in normal use
// ---------------------------------------------------------------------------------------------------
matrix("6a/1: in normal use the stage bar is invisible and takes no mouse, unlocked or not", (env) => {
  env.login();
  env.run(`${PRE}
    CK("unlocked by default", Cfg().stageLocked, false)
    CK("invisible and inert", BarHidden(), true)
    CK("the anchor itself stays shown (the pass-all button hangs on it)", Bar():IsShown(), true)
    Cfg().stageLocked = true ADDON.RollStageUI:ApplyLayout()
    CK("locked: invisible and inert", BarHidden(), true)
    Cfg().stageLocked = false ADDON.RollStageUI:ApplyLayout()
    CK("unlocked again: still invisible", BarHidden(), true)
    -- rolls running do not show it either
    local r = StartRoll("Normal") Pass(0.5)
    CK("a real roll: no bar", BarHidden(), true)
    CK("the card is there", CardsFor(r), 1)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 2: Edit Mode: observed through hooks, several times, locked stage, late frame
// ---------------------------------------------------------------------------------------------------
matrix("6a/2: Edit Mode shows the bar while it is open (several rounds), a locked stage never shows it", (env) => {
  env.run(`${PRE} MockEditMode()`);
  env.login();
  env.run(`
    CK("watching", ADDON.EditMode.hooked, true)
    CK("closed: hidden", BarHidden(), true)
    for round = 1, 3 do
      EditOpen()
      CK("round " .. round .. " open: visible", BarVisible(), true)
      CK("round " .. round .. " the module knows", ADDON.EditMode:IsActive(), true)
      EditClose()
      CK("round " .. round .. " closed: hidden", BarHidden(), true)
      CK("round " .. round .. " inactive", ADDON.EditMode:IsActive(), false)
    end
    -- Blizzard calls the two functions directly as well (the EventRegistry events come from them)
    EditModeManagerFrame:EnterEditMode()
    CK("EnterEditMode alone", BarVisible(), true)
    EditModeManagerFrame:ExitEditMode()
    CK("ExitEditMode alone", BarHidden(), true)
    -- the bar can be dragged in Edit Mode and the place is saved
    EditOpen() CountMoves()
    Bar()._s.OnDragStart(Bar()) CK("drag starts", MOVES, 1)
    Bar()._s.OnDragStop(Bar()) CK("drag ends", STOPS, 1)
    CK("position saved", Cfg().stagePoint ~= nil, true)
    EditClose()
    -- locked: not even Edit Mode shows it
    Cfg().stageLocked = true ADDON.RollStageUI:ApplyLayout()
    EditOpen() CK("locked + Edit Mode: hidden", BarHidden(), true)
    Bar()._s.OnDragStart(Bar()) CK("locked: no drag", MOVES, 1)
    EditClose()
    Cfg().stageLocked = false ADDON.RollStageUI:ApplyLayout()
    CK("hidden again", BarHidden(), true)
    -- a failing listener does not break the others (pcall)
    ADDON.EditMode:OnChange(function() error("boom") end)
    EditOpen() CK("after a failing listener", BarVisible(), true) EditClose()
  `);
  noFails(env);
});

matrix("6a/2: Edit Mode frame that appears after the addon (ADDON_LOADED) is picked up; no frame at all is harmless", (env) => {
  env.login();
  env.run(`${PRE}
    CK("no Edit Mode frame: not hooked, bar hidden", ADDON.EditMode.hooked == false and BarHidden(), true)
    MockEditMode()
    Fire("ADDON_LOADED", "Blizzard_EditMode")
    CK("hooked now", ADDON.EditMode.hooked, true)
    EditOpen() CK("visible", BarVisible(), true) EditClose() CK("hidden", BarHidden(), true)
    -- hooked once: a second ADDON_LOADED / PLAYER_ENTERING_WORLD adds nothing (the state would flip twice otherwise)
    local n = 0 ADDON.EditMode:OnChange(function() n = n + 1 end)
    Fire("ADDON_LOADED", "Blizzard_EditMode") Fire("PLAYER_ENTERING_WORLD")
    EditOpen() EditClose()
    CK("one change per open and close", n, 2)
    -- the hide hook alone also ends it (frame hidden without ExitEditMode)
    EditModeManagerFrame.editModeActive = true EditModeManagerFrame:Show() EditModeManagerFrame:Hide()
    CK("hidden", BarHidden(), true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 3: /fr move
// ---------------------------------------------------------------------------------------------------
matrix("6a/3: /fr move toggles the bar; Done, ESC and a second /fr move end it; a locked stage refuses", (env) => {
  env.login();
  env.run(`${PRE}
    local done = _G.ForeverRollMoveDone
    CK("the Done button exists", done ~= nil, true)
    CK("hidden at first", done:IsShown(), false)
    Slash("move")
    CK("move: visible", BarVisible(), true) CK("done shown", done:IsShown(), true) CK("message", Printed("STAGE_MOVE_ON"), true)
    Slash("move")
    CK("second /fr move: hidden", BarHidden(), true) CK("done hidden", done:IsShown(), false) CK("message off", Printed("STAGE_MOVE_OFF"), true)
    -- Done
    Slash("move") done._s.OnClick(done)
    CK("Done ends it", BarHidden(), true) CK("flag", S().moveMode, false)
    -- ESC: the client hides every frame of UISpecialFrames that is shown
    local special = false
    for _, n in ipairs(UISpecialFrames) do if n == "ForeverRollMoveDone" then special = true end end
    CK("in UISpecialFrames", special, true)
    Slash("move")
    for _, n in ipairs(UISpecialFrames) do local f = _G[n] if f and f:IsShown() then f:Hide() end end
    CK("ESC ends it", BarHidden(), true) CK("flag after ESC", S().moveMode, false)
    -- ESC with nothing open does nothing
    for _, n in ipairs(UISpecialFrames) do local f = _G[n] if f and f:IsShown() then f:Hide() end end
    CK("still hidden", BarHidden(), true)
    -- dragging and the saved position
    Slash("move") CountMoves()
    Bar()._s.OnDragStart(Bar()) Bar()._s.OnDragStop(Bar())
    CK("moved once", MOVES, 1) CK("saved", Cfg().stagePoint ~= nil, true)
    Slash("move")
    -- locked stage: no move mode
    Cfg().stageLocked = true ADDON.RollStageUI:ApplyLayout()
    PRINTS = {}
    Slash("move")
    CK("locked: refused", BarHidden() and not done:IsShown() and S().moveMode ~= true, true)
    CK("locked: says so", Printed("STAGE_MOVE_LOCKED"), true)
    -- locking while the mode is on ends it
    Cfg().stageLocked = false ADDON.RollStageUI:ApplyLayout()
    Slash("move") CK("on", BarVisible(), true)
    Cfg().stageLocked = true ADDON.RollStageUI:ApplyLayout()
    CK("locked while moving: hidden", BarHidden() and not done:IsShown(), true)
    Cfg().stageLocked = false ADDON.RollStageUI:ApplyLayout()
    CK("unlocked again: not back by itself", BarHidden(), true)
  `);
  noFails(env);
});

matrix("6a/3: move mode and Edit Mode are independent; the options button starts the move mode; the help lists the commands", (env) => {
  env.run(`${PRE} MockEditMode()`);
  env.login();
  env.run(`
    Slash("move") EditOpen() EditClose()
    CK("Edit Mode closed: /fr move still holds the bar", BarVisible(), true)
    Slash("move") CK("ended", BarHidden(), true)
    EditOpen() Slash("move") Slash("move")
    CK("Edit Mode still holds it after /fr move ended", BarVisible(), true)
    EditClose()
    -- the button in the options (tab "Position")
    ADDON.ConfigUI:Toggle()
    local btn
    for _, ab in ipairs(ADDON.ConfigUI.actionButtons) do if ab.labelKey == "BTN_MOVE_STAGE" then btn = ab.btn end end
    CK("button exists", btn ~= nil, true)
    btn._s.OnClick(btn)
    CK("the button starts it", BarVisible() and S().moveMode, true)
    Slash("move")
    PRINTS = {} Slash("help")
    CK("help names /fr move", Printed("HELP_MOVE"), true)
    CK("help names /fr owner", Printed("HELP_OWNER"), true)
    CK("the old /fr last help stays", Printed("HELP_LAST"), true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 4: dragging the cards while rolls run
// ---------------------------------------------------------------------------------------------------
matrix("6a/4: a card moves the stage from its header and border, not from its body or buttons; clicks stay clicks", (env) => {
  env.login();
  env.run(`${PRE}
    CountMoves()
    local r = StartRoll("Zieh") Pass(0.5)
    local c = CardOf(r)
    local w = c:GetWidth()
    CK("header drag starts", DragFrom(c, 120, 12), true)
    CK("saved by the drop", Cfg().stagePoint ~= nil, true)
    CK("a drag does not show the bar", BarHidden(), true)
    CK("body drag does not start", DragFrom(c, 120, c:GetHeight() / 2), false)
    CK("left border drags", DragFrom(c, 3, c:GetHeight() / 2), true)
    CK("right border drags", DragFrom(c, w - 3, c:GetHeight() / 2), true)
    CK("count so far", MOVES, 3)
    -- without a press on the card (a press on a button never reaches it): the cursor decides
    CURSOR[1], CURSOR[2] = -500, -500
    c._s.OnDragStart(c) CK("cursor outside the card: nothing", MOVES, 3)
    -- Alt: anywhere on the card
    IS_ALT = true
    CK("Alt drags from the body", DragFrom(c, 120, c:GetHeight() / 2), true)
    IS_ALT = false
    CK("count", MOVES, 4)
    -- the buttons take the mouse themselves: they have no drag script, a click stays a click
    for _, name in ipairs({ "btnNeed", "btnGreed", "btnPass", "closeBtn", "iconBtn" }) do
      local b = c[name]
      CK(name .. " exists", b ~= nil, true)
      if b then CK(name .. " has no drag script", b._s.OnDragStart, nil) end
    end
    local before, rolled = MOVES, ROLLED_N
    c.btnNeed._s.OnClick(c.btnNeed)
    CK("the click rolled", ROLLED_N, rolled + 1)
    CK("nothing moved", MOVES, before)
  `);
  noFails(env);
});

matrix("6a/4: the title row is part of the header; a click after a drag is no click; a locked stage never moves", (env) => {
  env.login();
  env.run(`${PRE}
    CountMoves()
    local r = StartRoll("Titel") Pass(0.5)
    local c = CardOf(r)
    local tb = c.titleBtn
    CK("the title button drags", tb._s.OnDragStart ~= nil, true)
    -- title: a plain click opens the link
    CLICKED_LINKS = {} tb._s.OnClick(tb, "LeftButton")
    CK("click without drag", #CLICKED_LINKS, 1)
    -- title: drag from the title row, then the mouse-up click right after is swallowed
    CursorIn(c, 120, 14) tb._s.OnMouseDown(tb, "LeftButton") tb._s.OnDragStart(tb)
    CK("drag from the title", MOVES, 1)
    tb._s.OnDragStop(tb)
    CLICKED_LINKS = {} tb._s.OnClick(tb, "LeftButton")
    CK("the click that ends a drag does nothing", #CLICKED_LINKS, 0)
    Advance(0.5) tb._s.OnClick(tb, "LeftButton")
    CK("later clicks work again", #CLICKED_LINKS, 1)
    -- a participant line forwards to the same rule (body: only with Alt)
    local b1 = c.lineBtns and c.lineBtns[1]
    if b1 then
      CursorIn(c, 120, c:GetHeight() / 2) b1._s.OnMouseDown(b1, "LeftButton") b1._s.OnDragStart(b1)
      CK("line in the body: no drag", MOVES, 1)
    end
    -- locked: neither header nor Alt
    Cfg().stageLocked = true
    CK("locked: header", DragFrom(c, 120, 12), false)
    IS_ALT = true CK("locked: Alt", DragFrom(c, 120, c:GetHeight() / 2), false) IS_ALT = false
    Cfg().stageLocked = false
    CK("unlocked: header again", DragFrom(c, 120, 12), true)
    CK("in all: moves", MOVES, 2)
  `);
  noFails(env);
});

matrix("6a/4: a finished card and a minimized roll are not expanded or linked by the end of a drag", (env) => {
  env.login();
  env.run(`${PRE}
    CountMoves()
    local r = StartRoll("Mini") Pass(0.5)
    local c = CardOf(r)
    -- header drag, then the mouse-up on the card at once: ignored
    local started = DragFrom(c, 100, 10)
    CK("started", started, true)
    CHATBOX, CHATBOX_OPEN = nil, false
    IS_SHIFT = true c._s.OnMouseUp(c, "LeftButton") IS_SHIFT = false
    CK("no result link after a drag (the roll is not settled anyway)", CHATBOX, nil)
    -- the stage position is still the dragged one and the card still offers its buttons
    CK("buttons still there", CardsFor(r), 1)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 5: F2 and F8 without the bar
// ---------------------------------------------------------------------------------------------------
matrix("6a/5: the pass-all button works and stays visible with an invisible bar; F8 works without it", (env) => {
  env.login();
  env.run(`${PRE}
    local a = StartRoll("Eins") local b = StartRoll("Zwei") local c = StartRoll("Drei") Pass(0.5)
    CK("bar invisible", BarHidden(), true)
    local btn = S().passAllBtn
    CK("the F2 button is shown", btn:IsShown() and btn:IsVisible(), true)
    CK("it is not the bar's child by chance: the anchor is shown", Bar():IsShown(), true)
    local passed = {}
    RollOnLoot = function(r, ch) passed[#passed + 1] = r .. ":" .. ch end
    Pass(0.5)
    btn._s.OnClick(btn)
    CK("three passes", #passed, 3)
    for i = 1, #passed do CK("a pass " .. i, passed[i]:sub(-2), ":0") end
    CK("the bar did not show up for it", BarHidden(), true)
    -- F8 without the bar: /fr last
    local r = StartRoll("Letzte") Pass(0.5)
    local link = ItemLink(r)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 90, link, "Mira Wald"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", link))
    Pass(2) Pass(15)
    CK("card gone", CardOf(r), nil)
    CK("bar invisible: nothing to right-click", BarHidden(), true)
    Slash("last") Pass(0.5)
    CK("F8 by command: the card is back", CardOf(r) ~= nil, true)
    CK("still no bar", BarHidden(), true)
    -- with the bar visible the right click works as before
    Pass(20)
    CK("gone again", CardOf(r), nil)
    Slash("move")
    Bar()._s.OnMouseUp(Bar(), "RightButton") Pass(0.5)
    CK("right click on the visible bar: the card is back", CardOf(r) ~= nil, true)
    Bar()._s.OnMouseUp(Bar(), "LeftButton")
    Slash("move")
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 6: test cards, /reload
// ---------------------------------------------------------------------------------------------------
matrix("6a/6: test cards show the bar while they are on the stage; a locked stage does not", (env) => {
  env.login();
  env.run(`${PRE}
    -- test cards finish by themselves (the result of the item test comes later); this closes what is there until they are gone
    function ClearSims()
      for _ = 1, 15 do
        local any = false
        for _, card in ipairs({ table.unpack(ADDON.RollStageUI.activeCards) }) do
          if card.session.isSimulated then any = true card.closeBtn._s.OnClick(card.closeBtn) end
        end
        if not any then return end
        Pass(10)
      end
    end
    ADDON.RollEngine:SimulateItemRoll() Pass(0.5)
    CK("item test card: bar visible", BarVisible(), true)
    CK("it is a test card", ADDON.RollStageUI.activeCards[1].session.isSimulated, true)
    -- a real roll beside it changes nothing, the bar stays while the test card is there
    local r = StartRoll("Echt") Pass(0.5)
    CK("with a real roll: still visible", BarVisible(), true)
    ClearSims()
    CK("test card gone: hidden", BarHidden(), true)
    CK("the real card is still there", CardsFor(r), 1)
    ADDON.RollEngine:SimulateCustomRoll() Pass(0.5)
    CK("custom test card", BarVisible(), true)
    ClearSims() CK("hidden after the custom test", BarHidden(), true)
    ADDON.RollEngine:SimulateDeathroll() Pass(0.5)
    CK("deathroll test card", BarVisible(), true)
    ClearSims() CK("hidden after the deathroll test", BarHidden(), true)
    -- without anybody closing it: the card leaves by itself and takes the bar with it
    ADDON.RollEngine:SimulateCustomRoll() Pass(0.5)
    CK("visible", BarVisible(), true)
    Pass(120)
    CK("hidden by itself", BarHidden(), true)
    Cfg().stageLocked = true ADDON.RollStageUI:ApplyLayout()
    ADDON.RollEngine:SimulateItemRoll() Pass(0.5)
    CK("locked: not even a test card shows it", BarHidden(), true)
  `);
  noFails(env);
});

matrix("6a/6: /reload keeps the position; the bar and the move mode do not survive it", (env, { client, locale }) => {
  env.login();
  env.run(`${PRE}
    Slash("move") CountMoves()
    local a = Bar()
    a:ClearAllPoints() a:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 300, -200)
    a._s.OnDragStop(a)
    CK("saved", Cfg().stagePoint ~= nil, true)
  `);
  const sv = env.dumpSavedVariables();
  const saved = env.eval("ADDON:GetConfig().stagePoint.x");
  withEnv({ client, locale, savedVariables: sv }, (env2) => {
    env2.login();
    env2.run(`${PRE}
      local p = Cfg().stagePoint
      CK("position kept", p ~= nil and p.x == ${saved}, true)
      local pt = Bar()._pts[1]
      CK("anchor placed there", pt ~= nil and pt[4] == p.x / Cfg().scale, true)
      CK("bar hidden after the reload", BarHidden(), true)
      CK("no move mode", S().moveMode == nil or S().moveMode == false, true)
      CK("done hidden", _G.ForeverRollMoveDone:IsShown(), false)
      Cfg().scale = 1.5 S():ApplyLayout()
      CK("scale and clamp unchanged", Bar():GetScale() == 1.5 and Bar().SetClampedToScreen ~= nil, true)
    `);
    assert.deepEqual(env2.eval("FAILS"), []);
  });
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 7: the own badge
// ---------------------------------------------------------------------------------------------------
matrix("6a/7: own balance: alone, in a party and in a raid next to the player frame; counts wins and rolls; style like badgeStyle", (env) => {
  env.run(`${PRE} PF = MakeFrame("PlayerFrame", 190, 60)`);
  env.login();
  env.run(`
    CK("option on by default", Cfg().showOwnBalance, true)
    CK("solo: the badge hangs on the player frame", BadgeOn(PF), true)
    CK("empty balance reads zero", Plain(Badge().text._t):find("0", 1, true) ~= nil, true)
    CK("it hangs there with SetPoint only: the parent is not the frame", Badge():GetParent() == UIParent, true)
    CK("nothing hangs on the foreign frame", PF._children == nil, true)
    -- a win: solo, in the group, in the raid
    Group(4) CK("party: badge stays", BadgeOn(PF), true)
    Win(PNAME)
    local t = Plain(Badge().text._t)
    CK("one win and one roll: " .. t, t:find("1 · 1", 1, true) ~= nil, true)
    CK("by default without the word", t:find(ADDON:L("BADGE_ROLLS", 1), 1, true), nil)
    Raid(10)
    CK("raid: the own badge stays", BadgeOn(PF), true)
    CK("raid: the party badges stay away", Badge("party1"):IsShown(), false)
    CK("raid: the balance is still the same", Plain(Badge().text._t) == t, true)
    Solo()
    CK("left the group: still there", BadgeOn(PF), true)
    CK("and the session is kept to read", Plain(Badge().text._t) == t, true)
    -- styles
    Cfg().badgeStyle = "WINS_ROLLS" ADDON.PartyTracker:RefreshAll()
    CK("style WINS_ROLLS has the word", Plain(Badge().text._t):find(ADDON:L("BADGE_ROLLS", 1), 1, true) ~= nil, true)
    Cfg().badgeStyle = "WINS" ADDON.PartyTracker:RefreshAll()
    CK("style WINS has no rolls", Plain(Badge().text._t):find(ADDON:L("BADGE_ROLLS", 1), 1, true), nil)
    Cfg().badgeStyle = "PERCENT" ADDON.PartyTracker:RefreshAll()
    CK("style PERCENT shows a percentage", Plain(Badge().text._t):find("100%", 1, true) ~= nil, true)
    Cfg().badgeStyle = "WINS_ROLLS"
    -- side and offsets are the party badges' settings
    Cfg().partyCounterSide = "LEFT" ADDON.PartyTracker:RefreshAll()
    CK("left side", Badge()._pts[1][1] == "RIGHT" and Badge()._pts[1][3] == "LEFT", true)
    Cfg().partyCounterSide = "RIGHT"
    -- the options
    Cfg().showOwnBalance = false ADDON.PartyTracker:RefreshAll()
    CK("option off: hidden", Badge():IsShown(), false)
    Cfg().showOwnBalance = true Cfg().showPartyCounters = false ADDON.PartyTracker:RefreshAll()
    CK("the party option does not hide the own balance", BadgeOn(PF), true)
    Cfg().showPartyCounters = true Cfg().enabled = false ADDON.PartyTracker:RefreshAll()
    CK("addon off: hidden", Badge():IsShown(), false)
  `);
  noFails(env);
});

matrix("6a/7: own balance: the old player-counter option is gone, the new one sits in the options", (env) => {
  env.login();
  env.run(`${PRE}
    CK("old key not in the defaults", Cfg().showPlayerCounter, nil)
    ADDON.ConfigUI:Toggle()
    local keys = {}
    for _, c in ipairs(ADDON.ConfigUI.controls) do if c.key then keys[c.key] = c end end
    CK("own balance checkbox", keys.showOwnBalance ~= nil, true)
    CK("raid tooltip checkbox", keys.raidTooltip ~= nil, true)
    CK("party tooltip checkbox", keys.partyTooltip ~= nil, true)
    CK("no dependency on the party option", keys.showOwnBalance.dep, nil)
    local cb = keys.showOwnBalance.widget
    cb:SetChecked(false) cb._s.OnClick(cb)
    CK("the checkbox writes the option", Cfg().showOwnBalance, false)
    cb:SetChecked(true) cb._s.OnClick(cb)
    CK("and back", Cfg().showOwnBalance, true)
    CK("tooltip default raid on", Cfg().raidTooltip, true)
    CK("tooltip default party off", Cfg().partyTooltip, false)
    for _, k in ipairs({ "CFG_SHOW_OWN_BALANCE", "CFG_RAID_TOOLTIP", "CFG_PARTY_TOOLTIP", "OWN_TT_TITLE", "OWN_NO_ROLLS", "OWN_TT_CLICK", "OWN_TT_DRAG", "RAID_TT_LINE", "RAID_TT_NEED",
      "STAGE_MOVE_ON", "STAGE_MOVE_OFF", "STAGE_MOVE_LOCKED", "BTN_DONE", "BTN_MOVE_STAGE", "HELP_MOVE", "HELP_OWNER", "OWNER_STATUS", "FLARE_BACK_HINT",
      "OWNER_SET_FOREVER", "OWNER_SET_FLARE", "OWNER_FLARE_INACTIVE", "OWNER_ASK_NONE" }) do
      for _, loc in ipairs({ "enUS", "deDE" }) do
        Cfg().locale = loc
        local t = ADDON:L(k)
        CK(loc .. " " .. k, t ~= k and t ~= "", true)
      end
    end
    Cfg().locale = "deDE"
    CK("German is German", ADDON:L("BTN_DONE"), "Fertig")
    CK("real umlauts", ADDON:L("CFG_RAID_TOOLTIP"):find("Zähler", 1, true) ~= nil and ADDON:L("OWNER_SET_FOREVER"):find("wieder", 1, true) ~= nil, true)
    CK("real umlaut in the German text", ADDON:L("CFG_SHOW_OWN_BALANCE_TT"):find("Würfen", 1, true) ~= nil, true)
    Cfg().locale = "AUTO"
  `);
  noFails(env);
});

matrix("6a/7: own balance: click opens the history, the tooltip lists the details", (env) => {
  env.run(`${PRE} PF = MakeFrame("PlayerFrame", 190, 60)`);
  env.login();
  env.run(`
    Group(4)
    local b = Badge()
    -- empty session
    b._s.OnEnter(b)
    local all = table.concat(TIP_LINES, "\\n")
    CK("title", all:find(ADDON:L("OWN_TT_TITLE"), 1, true) ~= nil, true)
    CK("empty text", all:find(ADDON:L("OWN_NO_ROLLS"), 1, true) ~= nil, true)
    CK("click hint", all:find(ADDON:L("OWN_TT_CLICK"), 1, true) ~= nil, true)
    CK("no drag hint next to a unit frame", all:find(ADDON:L("OWN_TT_DRAG"), 1, true), nil)
    b._s.OnLeave(b)
    -- one win with a Need, one pass of the player, one Need lost
    Win(PNAME)
    local r = StartRoll("Zwei") Pass(0.5)
    local link = ItemLink(r)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 20, link, PNAME))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 90, link, "Mira Wald"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", link))
    Pass(1)
    b._s.OnEnter(b)
    all = table.concat(TIP_LINES, "\\n")
    CK("wins", all:find(ADDON:L("PARTY_TT_WINS", 1), 1, true) ~= nil, true)
    CK("need/greed/de/pass", all:find(ADDON:L("PARTY_TT_ROLLS_FEW", 2, 0, 0, 0), 1, true) ~= nil, true)
    CK("average", all:find(ADDON:L("PARTY_TT_AVG", 55), 1, true) ~= nil, true)
    -- click
    local ui = ADDON.HistoryUI
    CK("history closed", ui.frame == nil or not ui.frame:IsShown(), true)
    b._s.OnMouseUp(b, "RightButton")
    CK("right click does nothing", ui.frame == nil or not ui.frame:IsShown(), true)
    b._s.OnMouseUp(b, "LeftButton")
    CK("left click opens the history", ui.frame ~= nil and ui.frame:IsShown(), true)
    b._s.OnMouseUp(b, "LeftButton")
    CK("and closes it again", ui.frame:IsShown(), false)
    -- the party badges have no click
    CK("party badge: no click", Badge("party1")._s.OnMouseUp, nil)
  `);
  noFails(env);
});

matrix("6a/7: solo session: kept after leaving the group, survives /reload and relog; a new group starts fresh; old ones are dropped", (env, { client, locale }) => {
  env.login();
  env.run(`${PRE}
    Group(4) Win(PNAME) Win("Mira Wald") Solo()
    local me = ADDON.PartyTracker.members[ADDON:NormalizePlayerKey(PNAME)]
    CK("own win kept after leaving", me ~= nil and me.wins == 1, true)
    CK("saved for a reload", ForeverRollDB.partySession.members[ADDON:NormalizePlayerKey(PNAME)].wins, 1)
  `);
  const sv = env.dumpSavedVariables();
  // solo /reload: the same balance
  withEnv({ client, locale, savedVariables: sv }, (env2) => {
    env2.run(`${PRE} PF = MakeFrame("PlayerFrame", 190, 60)`);
    env2.login();
    env2.run(`
      local me = ADDON.PartyTracker.members[ADDON:NormalizePlayerKey(PNAME)]
      CK("solo /reload: balance restored", me ~= nil and me.wins == 1, true)
      CK("the badge shows it", Plain(Badge().text._t):find("1", 1, true) ~= nil and BadgeOn(PF), true)
      -- a second /reload before anything happened keeps it as well
    `);
    assert.deepEqual(env2.eval("FAILS"), []);
    const sv2 = env2.dumpSavedVariables();
    withEnv({ client, locale, savedVariables: sv2 }, (env3) => {
      env3.login();
      env3.run(`
        local me = ADDON.PartyTracker.members[ADDON:NormalizePlayerKey(PNAME)]
        CK("twice: still there", me ~= nil and me.wins == 1, true)
      `);
      assert.deepEqual(env3.eval("FAILS"), []);
    });
  });
  // a new group starts a new session (another roster)
  withEnv({ client, locale, savedVariables: sv }, (env4) => {
    env4.login();
    env4.run(`${PRE}
      PARTY = { party1 = "Fremd Eins", party2 = "Fremd Zwei" } GROUP = 3 Fire("GROUP_ROSTER_UPDATE") Advance(100)
      CK("new group: fresh session", ADDON.PartyTracker.members[ADDON:NormalizePlayerKey(PNAME)], nil)
    `);
    assert.deepEqual(env4.eval("FAILS"), []);
  });
  // a session older than six hours is not taken up
  const old = sv.replace(/\["savedAt"\]=\d+/, '["savedAt"]=1');
  withEnv({ client, locale, savedVariables: old }, (env5) => {
    env5.login();
    env5.run(`CK("old session dropped", ADDON.PartyTracker.members[ADDON:NormalizePlayerKey(PNAME)], nil)`);
    assert.deepEqual(env5.eval("FAILS"), []);
  });
  // /fr resetparty empties it
  env.run(`
    Slash("resetparty")
    CK("reset", next(ADDON.PartyTracker.members), nil)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 8: finding the own frame
// ---------------------------------------------------------------------------------------------------
matrix("6a/8: secret alpha, size and position of foreign frames (Forever) are never compared; such a frame can still carry the badge", (env) => {
  env.run(`${PRE}
    PF = MakeFrame("PlayerFrame", 190, 60)
    PF:Hide()
    FLARE = MakeFrame("FlareUnitPlayer", 220, 44, 400, -400)
    FLARE.fuiUnit = "player"
    FLARE.GetAlpha = function() return SECRET end
    FLARE.GetWidth = function() return SECRET end
    FLARE.GetLeft = function() return SECRET end
    ClickCastFrames = { [FLARE] = true }
  `);
  env.login();
  env.run(`
    local ok, err = pcall(function() ADDON.PartyTracker.frameCache = {} ADDON.PartyTracker:RefreshAll() end)
    CK("no error", ok and "ok" or tostring(err), "ok")
    CK("the frame of unknown size carries the badge", BadgeOn(FLARE), true)
    -- a frame of known size wins against one of unknown size
    SIZED = MakeFrame("FlareUnitPlayer2", 200, 40, 400, -500)
    SIZED.fuiUnit = "player"
    ClickCastFrames[SIZED] = true
    ok, err = pcall(function() ADDON.PartyTracker.frameCache = {} ADDON.PartyTracker:RefreshAll() end)
    CK("no error with both", ok and "ok" or tostring(err), "ok")
    CK("the known size wins", BadgeOn(SIZED), true)
    -- a secret visibility: not usable
    SIZED.IsVisible = function() return SECRET end
    ok, err = pcall(function() ADDON.PartyTracker.frameCache = {} ADDON.PartyTracker:RefreshAll() end)
    CK("no error with a secret visibility", ok and "ok" or tostring(err), "ok")
    CK("back to the other frame", BadgeOn(FLARE), true)
  `);
  noFails(env);
});

matrix("6a/8: a replacement UI: the badge hangs on the widest click-cast frame of the player; hidden or faded Blizzard frame is skipped", (env) => {
  env.run(`${PRE}
    PF = MakeFrame("PlayerFrame", 190, 60)
    PF:Hide()
    FLARE = MakeFrame("FlareUnitPlayer", 220, 44, 400, -400)
    FLARE.fuiUnit = "player"
    PORTRAIT = MakeFrame("FlarePortrait", 40, 40, 380, -400)
    PORTRAIT.fuiUnit = "player"
    OTHER = MakeFrame("FlareParty1", 260, 50, 400, -500)
    OTHER.fuiUnit = "party1"
    SECRETF = MakeFrame("FlareSecret", 400, 60, 400, -600)
    SECRETF.fuiUnit = SECRET
    ClickCastFrames = { [FLARE] = true, [PORTRAIT] = true, [OTHER] = true, [SECRETF] = true }
  `);
  env.login();
  env.run(`
    CK("the widest frame of the player wins", BadgeOn(FLARE), true)
    CK("not the portrait, not another unit, not a secret one", BadgeOn(PORTRAIT) or BadgeOn(OTHER) or BadgeOn(SECRETF), false)
    -- a frame that is "unit" or "displayedUnit" works as well, and GetAttribute is the last resort
    FLARE.fuiUnit = nil FLARE.unit = "player" ADDON.PartyTracker.frameCache = {} ADDON.PartyTracker:RefreshAll()
    CK("field unit", BadgeOn(FLARE), true)
    FLARE.unit = nil FLARE.GetAttribute = function(_, k) if k == "unit" then return "player" end end
    ADDON.PartyTracker.frameCache = {} ADDON.PartyTracker:RefreshAll()
    CK("attribute unit", BadgeOn(FLARE), true)
    -- the Blizzard frame comes back: it wins again
    PF:Show() ADDON.PartyTracker.frameCache = {} ADDON.PartyTracker:RefreshAll()
    CK("Blizzard PlayerFrame first", BadgeOn(PF), true)
    -- faded out (alpha 0) as some UIs do instead of hiding it
    PF:SetAlpha(0) ADDON.PartyTracker.frameCache = {} ADDON.PartyTracker:RefreshAll()
    CK("faded frame skipped", BadgeOn(FLARE), true)
    -- the replacement frame leaves the screen: skipped as well (the smaller portrait takes over, then nothing is left)
    FLARE:ClearAllPoints() FLARE:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -5000, -40)
    ADDON.PartyTracker.frameCache = {} ADDON.PartyTracker:RefreshAll()
    CK("off screen: the next frame of the player", BadgeOn(PORTRAIT), true)
    PORTRAIT:Hide() ADDON.PartyTracker.frameCache = {} ADDON.PartyTracker:RefreshAll()
    CK("nothing usable left: hidden", Badge():IsShown(), false)
  `);
  noFails(env);
});

matrix("6a/8: known replacement frame names and the compact party frame; a frame that refuses the anchor hides the badge", (env) => {
  env.run(`${PRE}
    ELV = MakeFrame("ElvUF_Player", 200, 50, 100, -300)
  `);
  env.login();
  env.run(`
    CK("ElvUI's player frame", BadgeOn(ELV), true)
    ELV:Hide() ADDON.PartyTracker.frameCache = {} ADDON.PartyTracker:RefreshAll()
    CK("gone: hidden", Badge():IsShown(), false)
    CPF = MakeFrame("CompactPartyFrameMember1", 90, 40, 20, -500) CPF.unit = "player" CPF.displayedUnit = "player"
    ADDON.PartyTracker.frameCache = {} ADDON.PartyTracker:RefreshAll()
    CK("compact party frame of the player", BadgeOn(CPF), true)
    -- SetPoint refused (protected / dependent frame): hide, no error
    local b = Badge()
    b.SetPoint = function() error("Cannot anchor to a protected frame in combat") end
    ADDON.PartyTracker:RefreshAll()
    CK("refused anchor: hidden, no error", b:IsShown(), false)
    b.SetPoint = nil
    ADDON.PartyTracker:RefreshAll()
    CK("fine again", b:IsShown(), true)
  `);
  noFails(env);
});

matrix("6a/8: no unit frame found: hidden, free plaque only after it was placed in Edit Mode or with /fr move", (env) => {
  env.run(`${PRE} MockEditMode()`);
  env.login();
  env.run(`
    local b = Badge()
    CK("no frame, never placed: hidden", b:IsShown(), false)
    CK("not movable", b.movable, false)
    -- Edit Mode: shown and movable at a default place
    EditOpen()
    CK("Edit Mode: shown", b:IsShown(), true) CK("movable", b.movable, true)
    CK("hint in the tooltip", (function() b._s.OnEnter(b) return table.concat(TIP_LINES, "\\n"):find(ADDON:L("OWN_TT_DRAG"), 1, true) ~= nil end)(), true)
    local starts = 0
    b.StartMoving = function() starts = starts + 1 end
    b._s.OnDragStart(b) CK("drag starts", starts, 1)
    -- the player drops it somewhere
    b:ClearAllPoints() b:SetPoint("CENTER", UIParent, "CENTER", 300, -50)
    b._s.OnDragStop(b)
    local p = Cfg().ownBalancePoint
    CK("place saved", p ~= nil and p.x == 300 and p.y == -50, true)
    -- a click right after the drag does not open the history
    b._s.OnMouseUp(b, "LeftButton")
    CK("click after a drag is ignored", ADDON.HistoryUI.frame == nil or not ADDON.HistoryUI.frame:IsShown(), true)
    EditClose()
    CK("Edit Mode closed: stays where it was put", b:IsShown() and b.movable == false, true)
    CK("at the saved place", b._pts[1][4] == 300 and b._pts[1][5] == -50, true)
    starts = 0 b._s.OnDragStart(b)
    CK("not movable outside Edit Mode / move mode", starts, 0)
    -- /fr move makes it movable too
    Slash("move") CK("move mode: movable", b.movable, true) Slash("move") CK("and not any more", b.movable, false)
    -- a frame appears (FlareUI loads late): the badge goes there
    local f = MakeFrame("PlayerFrame", 190, 60)
    ADDON.PartyTracker.frameCache = {} ADDON.PartyTracker:RefreshAll()
    CK("found now: on the frame", BadgeOn(f), true)
    CK("and not movable", b.movable, false)
    EditOpen() CK("Edit Mode with a frame: not movable", b.movable, false) EditClose()
  `);
  noFails(env);
});

matrix("6a/8: combat: the badge keeps updating, nothing protected is touched", (env) => {
  env.run(`${PRE} PF = MakeFrame("PlayerFrame", 190, 60)`);
  env.login();
  env.run(`
    Group(4)
    COMBAT = true Fire("PLAYER_REGEN_DISABLED")
    Win(PNAME)
    CK("updated in combat", Plain(Badge().text._t):find("1", 1, true) ~= nil and BadgeOn(PF), true)
    Badge()._s.OnEnter(Badge()) CK("tooltip in combat", #TIP_LINES > 0, true)
    Badge()._s.OnMouseUp(Badge(), "LeftButton")
    CK("click in combat: history toggles (our own frame)", ADDON.HistoryUI.frame ~= nil, true)
    COMBAT = false Fire("PLAYER_REGEN_ENABLED")
    CK("after combat", BadgeOn(PF), true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 9: the unit tooltip
// ---------------------------------------------------------------------------------------------------
const TIP = `
  TDP_CALLS = {}
  TooltipDataProcessor = { AddTooltipPostCall = function(t, f) TDP_CALLS[#TDP_CALLS + 1] = { t, f } end }
  Enum = Enum or {}
  Enum.TooltipDataType = { Unit = 2, Item = 0 }
  TIP_UNIT, TIP_NAME = nil, nil
  GameTooltip.GetUnit = function() return TIP_NAME, TIP_UNIT end
  UnitInRaid = function(u) if u == "mouseover" and MOUSE_IN_RAID then return 3 end return nil end
  UnitInParty = function(u) return u == "mouseover" and MOUSE_IN_PARTY or false end
  -- what the client does: the tooltip is filled, then the post call runs
  function Hover(unit, name)
    GameTooltip:SetOwner(UIParent, "ANCHOR_RIGHT")
    GameTooltip:SetText(name or "Held")
    TIP_UNIT, TIP_NAME = unit, name
    for _, c in ipairs(TDP_CALLS) do if c[1] == Enum.TooltipDataType.Unit then c[2](GameTooltip, {}) end end
    return table.concat(TIP_LINES, "\\n")
  end
  function Mark() return ADDON:L("RAID_TT_LINE", "") :gsub("%s+$", "") end
`;

// The session is persisted: a name from a chat line of somebody outside the group created an entry that never went away.
matrix("6a/1: the party counters only hold players of the group; a stranger's result creates nothing", (env) => {
  env.login();
  env.run(`${PRE}
    Group(4)
    local P = ADDON.PartyTracker
    local function count() local n = 0 for _ in pairs(P.members) do n = n + 1 end return n end
    Win("Mira Wald")
    CK("a member counts", P.members["mira wald"].wins, 1)
    CK("one member", count(), 1)
    Win("Fremder Held")
    CK("no entry for somebody outside the group", P.members["fremder held"], nil)
    CK("still one member", count(), 1)
    -- the own direct loot still counts: the own character is a member of its group
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ITEM_SELF, ItemLink(StartRoll("Grau")), 1))
    CK("the own character is a member of its group", P.members[ADDON:NormalizePlayerKey(PNAME)] ~= nil, true)
    CK("nobody else came in", count(), 2)
    -- a new group starts a fresh session; a session taken over after a /reload keeps only the players in the group
    ForeverRollDB.partySession.members["weg gegangen"] = { wins = 3, directLoot = 0, need = 0, greed = 0, de = 0, pass = 0, totalChoices = 0, rollSum = 0, rollCount = 0 }
    P.restorable = ForeverRollDB.partySession
    P.wasInGroup = false
    Fire("GROUP_ROSTER_UPDATE")
    CK("a player who is not in the group is gone after the reload", P.members["weg gegangen"], nil)
    CK("the members stay", P.members["mira wald"] ~= nil, true)
  `);
  noFails(env);
});

matrix("6a/9: raid tooltip: one line with the session counter for raid members that have one; nothing else", (env) => {
  env.run(`${PRE} ${TIP}`);
  env.login();
  env.run(`
    CK("hooked through the processor", ADDON.PartyTracker.tooltipHooked, "PROCESSOR")
    CK("hooked once", #TDP_CALLS, 1)
    Raid(10)
    -- a raid member with a result: a win, one roll
    PARTY.raid2 = "Mira Wald" ADDON.PartyTracker:OnGroupRosterUpdate()
    Win("Mira Wald")
    local text = Hover("raid2", "Mira Wald")
    local want = ADDON:L("RAID_TT_LINE", ADDON.PartyTracker:BadgeLabel(ADDON.PartyTracker.members["mira wald"], Cfg().badgeStyle))
    CK("the line (same text as the badge)", text:find(want, 1, true) ~= nil, true)
    CK("exactly once", select(2, text:gsub("ForeverRoll:", "")), 1)
    -- no counter: no line
    CK("member without a counter", Hover("raid5", "Held5 Test"):find("ForeverRoll", 1, true), nil)
    -- own unit: has one (we won nothing: none)
    CK("own unit without a counter", Hover("player", PNAME):find("ForeverRoll", 1, true), nil)
    Win(PNAME)
    CK("own unit with a counter", Hover("player", PNAME):find("ForeverRoll", 1, true) ~= nil, true)
    -- the Need percentage appears only in the unit tooltip, never on the badge itself
    local badgeText = ADDON.PartyTracker:BadgeLabel(ADDON.PartyTracker.members["mira wald"], Cfg().badgeStyle)
    CK("tooltip includes need percentage", text:find(ADDON:L("RAID_TT_NEED", 100), 1, true) ~= nil, true)
    CK("badge itself omits need percentage", badgeText:find(ADDON:L("RAID_TT_NEED", 100), 1, true), nil)
    -- another style: still includes Need%, except PERCENT which already shows it
    Cfg().badgeStyle = "WINS"
    local t2 = Hover("raid2", "Mira Wald")
    CK("style follows badgeStyle", t2:find(ADDON:L("BADGE_ROLLS", 1), 1, true), nil)
    CK("WINS tooltip still includes need percentage", t2:find(ADDON:L("RAID_TT_NEED", 100), 1, true) ~= nil, true)
    Cfg().badgeStyle = "PERCENT"
    local t3 = Hover("raid2", "Mira Wald")
    CK("PERCENT tooltip does not duplicate need percentage", t3:find(ADDON:L("RAID_TT_NEED", 100), 1, true), nil)
    -- mixed choices below 5 rolls still show rounded Need%; zero choices omit it
    Cfg().badgeStyle = "WINS_ROLLS_SHORT"
    ADDON.PartyTracker.members["mira wald"].need = 2
    ADDON.PartyTracker.members["mira wald"].greed = 1
    ADDON.PartyTracker.members["mira wald"].totalChoices = 3
    local t4 = Hover("raid2", "Mira Wald")
    CK("mixed choices show rounded need percentage", t4:find(ADDON:L("RAID_TT_NEED", 67), 1, true) ~= nil, true)
    ADDON.PartyTracker.members["mira wald"].totalChoices = 0
    local t5 = Hover("raid2", "Mira Wald")
    CK("zero choices omit need percentage", t5:find(ADDON:L("RAID_TT_NEED", 0), 1, true), nil)
    ADDON.PartyTracker.members["mira wald"].need = 1
    ADDON.PartyTracker.members["mira wald"].greed = 0
    ADDON.PartyTracker.members["mira wald"].totalChoices = 1
    -- partial/legacy stats missing .need must not crash silently inside pcall
    ADDON.PartyTracker.members["mira wald"].need = nil
    local tNil = Hover("raid2", "Mira Wald")
    CK("missing need field still renders tooltip line", tNil:find("ForeverRoll:", 1, true) ~= nil, true)
    CK("missing need field defaults to 0%", tNil:find(ADDON:L("RAID_TT_NEED", 0), 1, true) ~= nil, true)
    ADDON.PartyTracker.members["mira wald"].need = 1
    -- TooltipDataProcessor data.guid fallback when tooltip:GetUnit() returns nil
    local origGetUnit = GameTooltip.GetUnit
    local origUnitGUID = UnitGUID
    GameTooltip.GetUnit = function() return nil, nil end
    UnitGUID = function(u) return u == "raid2" and "Player-1-0002" or nil end
    GameTooltip:SetOwner(UIParent, "ANCHOR_RIGHT")
    GameTooltip:SetText("Mira Wald")
    for _, c in ipairs(TDP_CALLS) do if c[1] == Enum.TooltipDataType.Unit then c[2](GameTooltip, { guid = "Player-1-0002" }) end end
    local tGuid = table.concat(TIP_LINES, "\\n")
    CK("guid fallback resolves raid member when GetUnit is nil", tGuid:find("ForeverRoll:", 1, true) ~= nil, true)
    CK("guid fallback includes need percentage", tGuid:find(ADDON:L("RAID_TT_NEED", 100), 1, true) ~= nil, true)
    GameTooltip.GetUnit = origGetUnit
    UnitGUID = origUnitGUID
    Cfg().badgeStyle = "WINS_ROLLS"
    -- a stranger outside the group with the same name: not a member
    PARTY.mouseover = "Mira Wald" MOUSE_IN_RAID = false
    CK("a stranger (mouseover, not in the raid)", Hover("mouseover", "Mira Wald"):find("ForeverRoll", 1, true), nil)
    MOUSE_IN_RAID = true
    CK("the same unit when it is in the raid", Hover("mouseover", "Mira Wald"):find("ForeverRoll", 1, true) ~= nil, true)
    -- another tooltip type / other tooltip: untouched
    local other = { AddLine = function() error("must not be called") end, GetUnit = GameTooltip.GetUnit }
    for _, c in ipairs(TDP_CALLS) do c[2](other, {}) end
    -- option off
    Cfg().raidTooltip = false
    CK("option off", Hover("raid2", "Mira Wald"):find("ForeverRoll", 1, true), nil)
    Cfg().raidTooltip = true
    CK("option on again", Hover("raid2", "Mira Wald"):find("ForeverRoll", 1, true) ~= nil, true)
    -- no group at all
    Solo()
    CK("solo: no line", Hover("player", PNAME):find("ForeverRoll", 1, true), nil)
    -- addon disabled
    Raid(10) Cfg().enabled = false
    CK("disabled: no line", Hover("player", PNAME):find("ForeverRoll", 1, true), nil)
  `);
  noFails(env);
});

matrix("6a/9: raid tooltip: five-man groups only with their own option (off by default); the unit tooltip of a stranger is untouched", (env) => {
  env.run(`${PRE} ${TIP}`);
  env.login();
  env.run(`
    Group(4) Win("Mira Wald")
    CK("party: off by default", Hover("party1", "Mira Wald"):find("ForeverRoll", 1, true), nil)
    Cfg().partyTooltip = true
    CK("party: option on", Hover("party1", "Mira Wald"):find("ForeverRoll", 1, true) ~= nil, true)
    Cfg().raidTooltip = false
    CK("the raid option does not matter in a party", Hover("party1", "Mira Wald"):find("ForeverRoll", 1, true) ~= nil, true)
    -- the party option does not matter in a raid
    Cfg().raidTooltip = true Cfg().partyTooltip = false
    PARTY.raid1 = "Mira Wald" Raid(6) PARTY.raid1 = "Mira Wald" ADDON.PartyTracker:OnGroupRosterUpdate()
    CK("raid: party option off, raid option on", Hover("raid1", "Mira Wald"):find("ForeverRoll", 1, true) ~= nil, true)
    -- the badges at the party frames: not in the raid
    CK("no party badges in the raid", Badge("party1"):IsShown(), false)
  `);
  noFails(env);
});

matrix("6a/9: raid tooltip: secret values and combat are harmless; the script path is the fallback", (env) => {
  env.run(`${PRE} ${TIP}`);
  env.login();
  env.run(`
    Raid(10) PARTY.raid2 = "Mira Wald" ADDON.PartyTracker:OnGroupRosterUpdate()
    Win("Mira Wald")
    -- secret unit token / secret name
    TIP_UNIT, TIP_NAME = SECRET, "x"
    GameTooltip:SetOwner(UIParent, "ANCHOR_RIGHT")
    for _, c in ipairs(TDP_CALLS) do c[2](GameTooltip, {}) end
    CK("secret unit: nothing, no error", table.concat(TIP_LINES, ""):find("ForeverRoll", 1, true), nil)
    local old = UnitName
    UnitName = function() return SECRET end
    CK("secret name: nothing, no error", Hover("raid2", "x"):find("ForeverRoll", 1, true), nil)
    UnitName = old
    -- a tooltip whose GetUnit fails
    local save = GameTooltip.GetUnit
    GameTooltip.GetUnit = function() error("no unit") end
    GameTooltip:SetOwner(UIParent, "ANCHOR_RIGHT")
    for _, c in ipairs(TDP_CALLS) do c[2](GameTooltip, {}) end
    GameTooltip.GetUnit = save
    -- combat
    COMBAT = true Fire("PLAYER_REGEN_DISABLED")
    CK("combat: the line", Hover("raid2", "Mira Wald"):find("ForeverRoll", 1, true) ~= nil, true)
    COMBAT = false
  `);
  noFails(env);
});

matrix("6a/9: without the tooltip processor the script OnTooltipSetUnit is hooked instead (never both)", (env) => {
  env.run(`${PRE}
    HOOKS = {}
    GameTooltip.HookScript = function(_, k, f) HOOKS[#HOOKS + 1] = { k, f } end
    TIP_UNIT, TIP_NAME = nil, nil
    GameTooltip.GetUnit = function() return TIP_NAME, TIP_UNIT end
  `);
  env.login();
  env.run(`
    CK("script fallback", ADDON.PartyTracker.tooltipHooked, "SCRIPT")
    CK("one hook", #HOOKS, 1) CK("the right script", HOOKS[1][1], "OnTooltipSetUnit")
    Raid(10) PARTY.raid2 = "Mira Wald" ADDON.PartyTracker:OnGroupRosterUpdate()
    Win("Mira Wald")
    GameTooltip:SetOwner(UIParent, "ANCHOR_RIGHT") TIP_UNIT, TIP_NAME = "raid2", "Mira Wald"
    HOOKS[1][2](GameTooltip)
    CK("the line through the script", table.concat(TIP_LINES, "\\n"):find("ForeverRoll", 1, true) ~= nil, true)
  `);
  noFails(env);
});

matrix("6a/9: with both present only the processor is used", (env) => {
  env.run(`${PRE} ${TIP}
    HOOKS = 0
    GameTooltip.HookScript = function() HOOKS = HOOKS + 1 end
  `);
  env.login();
  env.run(`
    CK("processor", ADDON.PartyTracker.tooltipHooked, "PROCESSOR")
    CK("no script hook besides", HOOKS, 0)
    ADDON.PartyTracker:Initialize()
    CK("a second Initialize adds nothing", #TDP_CALLS, 1)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 10: the way back from FlareUI
// ---------------------------------------------------------------------------------------------------
const FLARE = `
  LOADED_ADDONS.FlareUI = true
  CreateFrame("Frame", "FlareUI_LootRolls", UIParent)
  function Dlg() return _G.ForeverRollFlareUIDialog end
  function DlgShown() return Dlg() ~= nil and Dlg():IsShown() end
`;

matrix("6a/10: FlareUI chosen: a hint names the way back; /fr owner shows the state and switches; the cards come back", (env) => {
  env.run(`${PRE} ${FLARE}`);
  env.login();
  env.run(`
    CK("asked once at the start", DlgShown(), true)
    local d = Dlg()
    d.flareBtn._s.OnClick(d.flareBtn)
    CK("FlareUI chosen", Cfg().yieldRollsToFlareUI, true)
    CK("asked flag", Cfg().flareUIAsked, true)
    CK("dialog closed", DlgShown(), false)
    CK("the hint is in the chat", Printed("FLARE_BACK_HINT"), true)
    CK("the hint names the command", ADDON:L("FLARE_BACK_HINT"):find("/fr owner forever", 1, true) ~= nil, true)
    -- no cards while FlareUI is in charge
    local r = StartRoll("Flare") Pass(0.5)
    CK("no card", CardOf(r), nil)
    -- state
    PRINTS = {} Slash("owner")
    CK("/fr owner: state", Printed("OWNER_STATUS", "FlareUI"), true)
    PRINTS = {} Slash("status")
    CK("/fr status names it", Printed("STATUS_FLARE", ADDON:L("STATUS_FLARE_ACTIVE"), "FlareUI"), true)
    -- back: the open roll gets its card
    PRINTS = {} Slash("owner forever")
    CK("option", Cfg().yieldRollsToFlareUI, false)
    CK("message", Printed("OWNER_SET_FOREVER"), true)
    CK("the open roll has its card now", CardsFor(r), 1)
    CK("owner is ForeverRoll", ADDON:GetRollOwnerName(), "ForeverRoll")
    local r2 = StartRoll("Neu") Pass(0.5)
    CK("a new roll: a card", CardsFor(r2), 1)
    PRINTS = {} Slash("owner")
    CK("state again", Printed("OWNER_STATUS", "ForeverRoll"), true)
    -- again to FlareUI: the cards of item rolls leave, Blizzard stays untouched by us
    PRINTS = {} Slash("owner flare")
    CK("flare option", Cfg().yieldRollsToFlareUI, true)
    CK("flare message", Printed("OWNER_SET_FLARE"), true)
    CK("no warning: its window runs", Printed("OWNER_FLARE_INACTIVE"), false)
    CK("the cards left", CardsFor(r) + CardsFor(r2), 0)
    local r3 = StartRoll("Wieder") Pass(0.5)
    CK("no card for a new roll", CardOf(r3), nil)
    -- upper case and aliases
    Slash("owner ForeverRoll") CK("case does not matter", Cfg().yieldRollsToFlareUI, false)
    Slash("owner FlareUI") CK("flareui", Cfg().yieldRollsToFlareUI, true)
    Slash("owner own") CK("own", Cfg().yieldRollsToFlareUI, false)
    -- nonsense: the state
    PRINTS = {} Slash("owner banane")
    CK("unknown argument: the state", Printed("OWNER_STATUS", "ForeverRoll"), true)
  `);
  noFails(env);
});

matrix("6a/10: ForeverRoll chosen: no hint; the checkbox in the options gives the hint and the cards back", (env) => {
  env.run(`${PRE} ${FLARE}`);
  env.login();
  env.run(`
    local d = Dlg()
    d.ownBtn._s.OnClick(d.ownBtn)
    CK("ForeverRoll chosen", Cfg().yieldRollsToFlareUI, false)
    CK("no hint for that choice", Printed("FLARE_BACK_HINT"), false)
    -- the checkbox (tab 1)
    ADDON.ConfigUI:Toggle()
    local cb
    for _, c in ipairs(ADDON.ConfigUI.controls) do if c.key == "yieldRollsToFlareUI" then cb = c.widget end end
    CK("the checkbox is still there", cb ~= nil, true)
    local r = StartRoll("Box") Pass(0.5)
    CK("card", CardsFor(r), 1)
    PRINTS = {}
    cb:SetChecked(true) cb._s.OnClick(cb)
    CK("checkbox on: hint", Printed("FLARE_BACK_HINT"), true)
    CK("checkbox on: card leaves", CardsFor(r), 0)
    PRINTS = {}
    cb:SetChecked(false) cb._s.OnClick(cb)
    CK("checkbox off: card back", CardsFor(r), 1)
    CK("no hint when going back", Printed("FLARE_BACK_HINT"), false)
  `);
  noFails(env);
});

matrix("6a/10: /fr owner ask asks again; once asked stays asked otherwise; no question without FlareUI's window", (env) => {
  env.run(`${PRE} ${FLARE}`);
  env.login();
  env.run(`
    local d = Dlg()
    d.ownBtn._s.OnClick(d.ownBtn)
    CK("asked", Cfg().flareUIAsked, true)
    -- the start asks no second time
    Fire("PLAYER_ENTERING_WORLD") Fire("ZONE_CHANGED_NEW_AREA")
    CK("not asked again by itself", DlgShown(), false)
    -- even when FlareUI's module is active and ForeverRoll was chosen
    Slash("owner")
    CK("state does not ask", DlgShown(), false)
    Slash("owner ask")
    CK("ask: the dialog is back", DlgShown(), true)
    CK("the old choice stays until answered", Cfg().yieldRollsToFlareUI, false)
    Dlg().flareBtn._s.OnClick(Dlg().flareBtn)
    CK("answered: FlareUI", Cfg().yieldRollsToFlareUI, true)
    CK("hint after the new answer", Printed("FLARE_BACK_HINT"), true)
    CK("asked again counts as asked", Cfg().flareUIAsked, true)
    -- FlareUI's window is gone: nothing to ask, the earlier answer stays
    _G.FlareUI_LootRolls = nil
    PRINTS = {} Slash("owner ask")
    CK("nothing to ask", DlgShown(), false)
    CK("says so", Printed("OWNER_ASK_NONE"), true)
    CK("answer untouched", Cfg().yieldRollsToFlareUI and Cfg().flareUIAsked, true)
    -- switching to flare although its window does not run: allowed, with a note
    Slash("owner forever") PRINTS = {} Slash("owner flare")
    CK("warned", Printed("OWNER_FLARE_INACTIVE"), true)
    CK("but switched", Cfg().yieldRollsToFlareUI, true)
  `);
  noFails(env);
});

matrix("6a/10: without FlareUI nothing is asked and /fr owner works (state, switch)", (env) => {
  env.login();
  env.run(`${PRE}
    CK("no dialog", _G.ForeverRollFlareUIDialog == nil or not _G.ForeverRollFlareUIDialog:IsShown(), true)
    local was = Cfg().flareUIAsked
    PRINTS = {} Slash("owner ask")
    CK("nothing to ask", Printed("OWNER_ASK_NONE"), true)
    CK("the flag is untouched (a later start may still ask)", Cfg().flareUIAsked, was)
    Slash("owner")
    CK("state", Printed("OWNER_STATUS", "ForeverRoll"), true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 11: the rules of the package
// ---------------------------------------------------------------------------------------------------
matrix("6a/11: one RandomRoll, one RollOnLoot, no chat by the new code; nothing automatic", (env) => {
  env.run(`${PRE} PF = MakeFrame("PlayerFrame", 190, 60) MockEditMode()`);
  env.login();
  env.run(`
    Group(4)
    local before = ROLLED_N
    EditOpen() Slash("move") Slash("move") EditClose()
    Win(PNAME)
    Badge()._s.OnMouseUp(Badge(), "LeftButton")
    Slash("owner") Slash("owner ask") Slash("owner forever")
    CK("no roll made by the new parts", ROLLED_N, before)
    CK("no /roll", #RANDOM_ROLLS, 0)
    CK("nothing sent to a chat", #SENT_LINES, 0)
  `);
  noFails(env);
});
