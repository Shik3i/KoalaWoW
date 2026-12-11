// ForeverRoll: defects found while reviewing the raid roll (C10).
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);
const PRE = `
  function Raid(arg) SlashCmdList.FOREVERROLL("raid " .. arg) end
  function RS() return ADDON.RaidRoll.active end
  function RCard(s) for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session == (s or RS()) then return c end end end
  function Click(c) Advance(0.3) c.duelBtn._s.OnClick(c.duelBtn) end
  function Group(n) Party(n) Fire("GROUP_ROSTER_UPDATE") Advance(100) end
  function Text(c) local o = {} for _, l in ipairs(c.lines) do if l:IsShown() then o[#o + 1] = l._t end end return table.concat(o, "\\n") end
`;

matrix("raid roll and wish list take item links with a named colour (|cnIQ4:), the form of the Forever client", (env) => {
  env.login();
  env.run(`${PRE} Group(3)
    local link = "|cnIQ4:|Hitem:11815::::::::60:::::::|h[Hand of Justice]|h|r"
    Raid(link .. " 20")
    CK("started", RS() ~= nil, true)
    CK("the link is kept", RS() and RS().itemLink, link)
    CK("name", RS() and RS().itemName, "Hand of Justice")
    Click(RCard())
    CK("one message", #SENT_LINES, 1)
    CK("with the whole link", tostring(SENT_LINES[1] and SENT_LINES[1][1]):find(link, 1, true) ~= nil, true)
    local Cut = ADDON.GroupChat.CutBytes
    CK("cut in front of the link", Cut("ab " .. link .. " cd", 30), "ab ")
    CK("cut behind it", Cut("ab " .. link .. " cd", 3 + #link + 1), "ab " .. link .. " ")
    SlashCmdList.FOREVERROLL("wish " .. link)
    CK("wish keeps the colour", ADDON.Wishlist:List()[1].link, link)
  `);
  noFails(env);
});

matrix("raid roll: the tied players can be called by click, once per round of the tie-break", (env) => {
  env.login();
  env.run(`${PRE} Group(3)
    Raid("Axt 10") Roll("Mira Wald", 80) Roll("Torben Stein", 80) Advance(10)
    local c = RCard()
    CK("button on", c.duelBtn:IsEnabled(), true) CK("label", c.duelBtn.text._t, ADDON:L("RAID_BTN_TIE"))
    CK("nothing sent by itself", #SENT_LINES, 0)
    Click(c) Click(c)
    CK("one message", #SENT_LINES, 1)
    local m = tostring(SENT_LINES[1] and SENT_LINES[1][1])
    CK("who and what", m:find("Mira Wald", 1, true) ~= nil and m:find("Torben Stein", 1, true) ~= nil and m:find("/roll 100", 1, true) ~= nil, true)
    Roll("Mira Wald", 40) Roll("Torben Stein", 40) Click(RCard())
    CK("the next tie-break can be called again", #SENT_LINES, 2)
    Roll("Mira Wald", 41) Roll("Mira Wald", 99) Roll("Torben Stein", 3)
    CK("first tie-break roll counts", RS().winner, "Mira Wald")
    local again for _, r in ipairs(RS().rolls) do if r.value == 99 then again = r end end
    CK("a repeat is a repeat, not too late", again.ignored == true and not again.late, true)
    Click(RCard()) CK("result", #SENT_LINES, 3)
  `);
  noFails(env);
});

matrix("raid roll: a stranger with the own name from another realm is not the own character; same names show the realm (Era)", (env, { client }) => {
  if (client !== "era") return;
  env.login();
  env.run(`${PRE} Group(2)
    local me = ADDON:GetPlayerName()
    Raid("Dolch 15") local s = RS()
    Roll(me .. "-Razorfen", 99) CK("stranger stays out", #s.rolls, 0)
    PARTY.party3 = me GROUP = 4
    local old = UnitName UnitName = function(u) if u == "party3" then return me, "Aerie Peak" end return old(u) end
    Fire("GROUP_ROSTER_UPDATE")
    Roll(me .. "-AeriePeak", 98) CK("member from a realm with a blank", #s.rolls, 1)
    CK("not mine", ADDON.RaidRoll:MyRoll(s), nil)
    Roll(me, 5) CK("mine", ADDON.RaidRoll:MyRoll(s) and ADDON.RaidRoll:MyRoll(s).value, 5)
    CK("the card tells them apart", Text(RCard()):find("AeriePeak", 1, true) ~= nil, true)
    Advance(16) Click(RCard())
    CK("the result, too", tostring(SENT_LINES[1] and SENT_LINES[1][1]):find(me .. "-AeriePeak", 1, true) ~= nil, true)
  `);
  noFails(env);
});

matrix("raid roll: /fr last brings a running round back also after another card was closed", (env) => {
  env.login();
  env.run(`${PRE} Group(3)
    local r = StartRoll("Alt") Pass(0.5) Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(r))) Advance(1)
    Raid("Axt 60") local s = RS() local c = RCard() Advance(0.3) c.closeBtn._s.OnClick(c.closeBtn)
    CK("closed", RCard(s), nil)
    CK("loot card is there", CardOf(r) ~= nil, true) CloseX(r) Advance(1)
    SlashCmdList.FOREVERROLL("last")
    CK("the round is back", RCard(s) ~= nil, true)
  `);
  noFails(env);
});

matrix("raid roll: a round that runs goes on when the place is switched off", (env) => {
  env.login();
  env.run(`${PRE} Group(3) INST = { true, "party", "Deadmines", 36 } Fire("PLAYER_ENTERING_WORLD")
    Raid("Axt 30") local s = RS() Roll("Mira Wald", 20)
    ADDON:GetConfig().contextModes.WORLD = "OFF" INST = { false, "none", "World", 0 } Fire("PLAYER_ENTERING_WORLD")
    Roll("Torben Stein", 90) CK("counted", #s.rolls, 2)
    Roll("Torben Stein", 33, 50) CK("nothing else is recorded", #ADDON.RollEngine.activeCustomGroups, 0)
    Advance(31) CK("winner", s.winner, "Torben Stein")
  `);
  noFails(env);
});
