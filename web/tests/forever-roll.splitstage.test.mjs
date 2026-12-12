// ForeverRoll: the split stage. The roll that waits for the own choice stands alone in the action field, the others
// wait behind it ("+N" or small rows); after the choice the card goes to the results list. Both clients, both languages.
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

const PRE = `
  S = ADDON.RollStageUI
  ADDON:GetConfig().splitStage = true
  S:ApplyLayout()
  function Shown(r) local c = CardOf(r) return c ~= nil and c:IsShown() and true or false end
  function State(r) return CardOf(r).queuedState end
  function Answer(r) Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_PASSED_SELF, LOOTHISTORY_ID, ItemLink(r))) end
`;

matrix("split stage: one roll in the action field, the others wait behind a +N mark", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    CK("on by default", ADDON.DEFAULT_CONFIG.splitStage, true)
    CK("+N by default", ADDON.DEFAULT_CONFIG.queueStyle, "BADGE")
    a = StartRoll("Erstes") Advance(1)
    b = StartRoll("Zweites") Advance(1)
    c = StartRoll("Drittes")
    CK("the first in front", State(a), "FRONT")
    CK("the others wait", State(b) .. "/" .. State(c), "HIDDEN/HIDDEN")
    CK("only one with buttons", CardsFor(a) + CardsFor(b) + CardsFor(c), 1)
    CK("on the action field", select(2, CardOf(a):GetPoint(1)) == S.actionAnchor, true)
    local badge = CardOf(a).queueBadge
    CK("+2", badge ~= nil and badge:IsShown() and badge.text:GetText(), "+2")
    -- the waiting rolls count as covered: their Blizzard frames stay hidden
    CK("covered", ADDON.RollEngine:IsRollCovered(b), true)
    -- the keys and "pass all" reach them
    CK("key target is the front", S:GetKeyTarget() == CardOf(a), true)
    CK("pass all sees all three", #S:CollectPassable(), 3)
    -- the +N mark shows the next one first
    badge._s.OnClick(badge)
    CK("skipped", State(b), "FRONT")
    CK("a waits again", State(a), "HIDDEN")
    -- answered: the card goes to the results list, the next one moves up
    Answer(b)
    CK("b in the list", State(b), nil)
    CK("b shown in the list", Shown(b) and select(2, CardOf(b):GetPoint(1)) == S.anchor, true)
    CK("the earliest next", State(a), "FRONT")
    CK("+1", CardOf(a).queueBadge.text:GetText(), "+1")
    Answer(a) Answer(c)
    CK("nothing waits", S.queue and #S.queue, 0)
    CK("no badge", CardOf(c).queueBadge == nil or not CardOf(c).queueBadge:IsShown(), true)
    CK("all three in the list", Shown(a) and Shown(b) and Shown(c), true)
  `);
  noFails(env);
});

matrix("split stage: the waiting rolls as small rows, a click brings one to the front", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    ADDON:GetConfig().queueStyle = "MINI"
    a = StartRoll("Eins") Advance(1)
    b = StartRoll("Zwei")
    CK("front", State(a), "FRONT")
    CK("a small row", State(b), "MINI")
    CK("visible", Shown(b), true)
    CK("no buttons on the row", CardOf(b).btnPass:IsShown(), false)
    CK("under the action field", select(2, CardOf(b):GetPoint(1)) == S.actionAnchor, true)
    CK("no +N with rows", CardOf(a).queueBadge == nil or not CardOf(a).queueBadge:IsShown(), true)
    Advance(1)
    local row = CardOf(b)
    row._s.OnMouseUp(row, "LeftButton")
    CK("brought to the front", State(b), "FRONT")
    CK("full again", CardOf(b).btnPass:IsShown(), true)
    CK("a is the row now", State(a), "MINI")
    -- a roll that runs out leaves the queue
    Advance(61) S.actionAnchor._s.OnUpdate(S.actionAnchor, 1)
    CK("gone from the queue", #S.queue, 0)
  `);
  noFails(env);
});

matrix("split stage off: one stack as before; the results list has its own place", (env) => {
  env.login();
  env.run(PRE);
  env.run(`
    a = StartRoll("Eins") b = StartRoll("Zwei")
    ADDON:GetConfig().splitStage = false
    S:ApplyLayout()
    CK("both with buttons", CardsFor(a) + CardsFor(b), 2)
    CK("nothing queued", (CardOf(a).queuedState or "-") .. (CardOf(b).queuedState or "-"), "--")
    CK("action field hidden", S.actionAnchor:IsShown(), false)
    -- the two places are kept apart
    ADDON:GetConfig().stagePoint = { point = "CENTER", relPoint = "CENTER", x = 1, y = 2, ui = true }
    ADDON:GetConfig().splitStage = true
    ADDON:GetConfig().feedPoint = nil
    S:ApplyLayout()
    CK("list in the top corner", (S.anchor:GetPoint(1)), "TOPRIGHT")
    S:SaveStagePosition()
    CK("saved as the list", ADDON:GetConfig().feedPoint ~= nil and ADDON:GetConfig().stagePoint.x, 1)
    S:SaveActionPosition()
    CK("the action field has its own", ADDON:GetConfig().actionPoint ~= nil, true)
    CK("a label", ADDON:L("ACTION_ANCHOR") ~= "ACTION_ANCHOR" and ADDON:L("FEED_ANCHOR") ~= "FEED_ANCHOR", true)
  `);
  noFails(env);
});
