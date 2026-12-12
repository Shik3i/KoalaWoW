// ForeverRoll: before the own choice every button shows how many players already chose it, the tooltip
// names them. From the chat lines and from the loot history. Both clients, both languages.
import assert from "node:assert/strict";
import { matrix, ME, MIRA, TORBEN } from "./helpers/matrix.mjs";

const J = JSON.stringify;
const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

const PRE = `
  function CardOf(r) local s = Session(r) return s and ADDON.RollStageUI:FindActiveCard(s.id) end
  function NeedText(r) return CardOf(r).btnNeed.text:GetText() end
  function Tip(btn) btn._s.OnEnter(btn) return table.concat(TIP_LINES, " / ") end
`;

matrix("choices ahead: each button counts the players who already chose it, the tooltip names them", (env, { locale }) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  env.run(PRE);
  const r = env.run("return StartRoll('Ahead')");
  env.run(`
    local card = CardOf(${r})
    CK("a card with buttons", card ~= nil and card.btnNeed:IsShown(), true)
    CK("nobody yet", card.btnNeed.choiceCount, 0)
    CK("no number yet", NeedText(${r}), ADDON:L("ROLL_NEED"))
    CK("no name in the tooltip", Tip(card.btnNeed):find("Torben", 1, true), nil)
    -- a Need in the chat, a Greed and a Pass that do not count
    local link = ItemLink(${r})
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_NEED, LOOTHISTORY_ID, ${J(MIRA)}, link))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_GREED, LOOTHISTORY_ID, ${J(TORBEN)}, link))
    CK("one Need", card.btnNeed.choiceCount, 1)
    CK("the number on the button", NeedText(${r}):find("|cfffbbf241|r", 1, true) ~= nil, true)
    CK("the name in the tooltip", Tip(card.btnNeed):find(ADDON:L("CHOSEN_BY", ADDON:L("ROLL_NEED"), ADDON:StripRealm(${J(MIRA)})), 1, true) ~= nil, true)
    CK("Greed is not counted on Need", Tip(card.btnNeed):find("Torben", 1, true), nil)
    CK("but on Greed", card.btnGreed.choiceCount, 1)
    CK("the number on Greed", card.btnGreed.text:GetText():find("|cfffbbf241|r", 1, true) ~= nil, true)
    CK("named on Greed", Tip(card.btnGreed):find(ADDON:L("CHOSEN_BY", ADDON:L("ROLL_GREED"), "Torben"), 1, true) ~= nil, true)
    CK("no Pass yet", card.btnPass.choiceCount, 0)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_PASSED, LOOTHISTORY_ID, "Kai Fels", link))
    CK("a Pass", card.btnPass.choiceCount, 1)
    CK("named on Pass", Tip(card.btnPass):find("Kai Fels", 1, true) ~= nil, true)
    -- a Need from the loot history, before any roll value
    local d = LH_Add(${r}, { { name = ${J(MIRA)}, t = "NEED" }, { name = "Kai Fels", t = "NEED" } }) -- Kai changes his mind
    LH_Changed(d, 2)
    CK("two now", card.btnNeed.choiceCount, 2)
    CK("both named", Tip(card.btnNeed):find("Kai Fels", 1, true) ~= nil, true)
    -- the two-step safeguard shows its own label
    ADDON.RollStageUI:Arm(card)
    ADDON.RollStageUI:RefreshCards()
    CK("armed: the question, no number", NeedText(${r}):find("|cfffbbf242|r", 1, true), nil)
    ADDON.RollStageUI:Disarm()
    -- the own Need is never counted
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_NEED_SELF, LOOTHISTORY_ID, link))
    CK("own Need not counted", #ADDON.RollStageUI.OthersChose(Session(${r}), "NEED"), 2)
    -- settled: nothing
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, ${J(MIRA)}, link))
    CK("settled", ADDON.RollStageUI.OthersChose(Session(${r}), "NEED"), nil)
  `);
  noFails(env);
});

matrix("party counter: wins and rolls as numbers only, without the word", (env) => {
  env.login();
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE')");
  env.run(`
    local PT = ADDON.PartyTracker
    local stats = { wins = 3, totalChoices = 12, need = 6, greed = 4, pass = 2 }
    local long = PT:BadgeLabel(stats, "WINS_ROLLS")
    local short = PT:BadgeLabel(stats, "WINS_ROLLS_SHORT")
    CK("long has the word", long:find(ADDON:L("BADGE_ROLLS", 12), 1, true) ~= nil, true)
    CK("short has the numbers", short:find("|cff34d3993|r", 1, true) ~= nil and short:find("12", 1, true) ~= nil, true)
    CK("short has no word", short:find(ADDON:L("BADGE_ROLLS", 12), 1, true), nil)
    CK("shorter", #short < #long, true)
    CK("named in the options", ADDON:L("BADGE_WINS_ROLLS_SHORT") ~= "BADGE_WINS_ROLLS_SHORT", true)
    CK("the default", ADDON.DEFAULT_CONFIG.badgeStyle, "WINS_ROLLS_SHORT")
    CK("this config", ADDON:GetConfig().badgeStyle, "WINS_ROLLS_SHORT")
  `);
  noFails(env);
});

matrix("party counter: the old default turns into the short one once; a later choice of the word stays", (env) => {
  env.login();
  env.run(`
    local c = ForeverRollDB.config
    c.badgeStyle = "WINS_ROLLS" c.badgeShortMigrated = nil
    ADDON.cfgDB = nil ADDON:EnsureDB()
    CK("turned into the short one", c.badgeStyle, "WINS_ROLLS_SHORT")
    c.badgeStyle = "WINS_ROLLS"
    ADDON.cfgDB = nil ADDON:EnsureDB()
    CK("the word chosen again stays", c.badgeStyle, "WINS_ROLLS")
    c.badgeStyle = "PERCENT" c.badgeShortMigrated = nil
    ADDON.cfgDB = nil ADDON:EnsureDB()
    CK("another style stays", c.badgeStyle, "PERCENT")
  `);
  noFails(env);
});
