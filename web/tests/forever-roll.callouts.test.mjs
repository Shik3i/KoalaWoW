// ForeverRoll: the words that pop up on a card (RARE!/EPIC!, CLOSE!, 100!, BOOM!). The mock client records which
// animation groups ran and what the text was; it draws nothing, so position and look in the game are not checked here.
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";

const PRE = `
  function Cfg() return ADDON:GetConfig() end
  -- the callout of a card, if a word was ever put on it
  function Callout(card) local c = card.callout return c and c.text:GetText() and c or nil end
  function Said(card) local c = Callout(card) return c and c.text:GetText() or nil end
  function Times(card) local c, n = Callout(card), 0 for _, x in ipairs(PLAYED) do if c and x == c.group then n = n + 1 end end return n end
  function W(k) return ADDON:L("CALLOUT_" .. k) end

  -- others roll, one of them wins; rolls = { { name, value, greed } }, the first one is the winner
  function Result(q, rolls)
    local r = StartRoll("Ding" .. tostring(q), { q = q })
    Advance(2)
    for _, x in ipairs(rolls) do
      Fire("CHAT_MSG_LOOT", Fmt(x[3] and LOOT_ROLL_ROLLED_GREED or LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, x[2], ItemLink(r), x[1]))
    end
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, rolls[1][1], ItemLink(r)))
    local card = CardOf(r)
    Advance(1)
    return card, r
  end
`;

matrix("callouts: a new item says its quality once, a common one says nothing", (env) => {
  env.login();
  env.run(`${PRE}
    Cfg().maxVisibleCards = 8
    local want = { [2] = false, [3] = W("RARE"), [4] = W("EPIC"), [5] = W("LEGENDARY") }
    for q = 2, 5 do
      local r = StartRoll("Ding" .. q, { q = q })
      local card = CardOf(r)
      if want[q] then
        CK("quality " .. q .. ": word", Said(card), want[q])
        CK("quality " .. q .. ": once", Times(card), 1)
        ADDON.RollStageUI:UpdateCard(card.session)
        ADDON.RollStageUI:ApplyLook()
        CK("quality " .. q .. ": an update does not repeat it", Times(card), 1)
        CK("quality " .. q .. ": takes no mouse", Callout(card).frame:IsMouseEnabled(), false)
        local at = Callout(card).frame._pts[1]
        CK("quality " .. q .. ": hangs on its own card", at[2] == card and at[3] == "TOPRIGHT", true)
        CK("quality " .. q .. ": stays below the top edge, also after the rise", at[5] + 9 + 10 <= 0, true)
        CK("quality " .. q .. ": stays above the button row", at[5] - 9 >= -48, true)
        local h = card:GetHeight()
        Advance(2)
        CK("quality " .. q .. ": gone again", Callout(card).frame:IsShown(), false)
        CK("quality " .. q .. ": the card keeps its height", card:GetHeight(), h)
      else
        CK("common: nothing", Callout(card), nil)
      end
    end
  `);
  assert.deepEqual(env.eval("FAILS"), []);
});

matrix("callouts: one point decides - only within the same choice, and 100", (env) => {
  env.login();
  env.run(`${PRE}
    Cfg().maxVisibleCards = 8
    local close = Result(2, { { "Mira Wald", 61 }, { "Torben Stein", 60 } })
    CK("need 61 over need 60", Said(close), W("CLOSE"))
    CK("once", Times(close), 1)
    ADDON.RollStageUI:UpdateCard(close.session)
    CK("not again", Times(close), 1)

    local wide = Result(2, { { "Mira Wald", 61 }, { "Torben Stein", 59 } })
    CK("two apart is not close", Callout(wide), nil)
    local tiers = Result(2, { { "Mira Wald", 51 }, { "Torben Stein", 50, true } })
    CK("need over greed is not close", Callout(tiers), nil)
    PLAYED = {} -- the cards of the pool are used again
    local own = StartRoll("Meins", { q = 2 })
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 70, ItemLink(own), "Mira Wald"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 71, ItemLink(own), PNAME))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_YOU_WON, LOOTHISTORY_ID, ItemLink(own)))
    Pass(3)
    CK("own win by one, next to the win effect", Said(CardOf(own)), W("CLOSE"))
    CK("own win: said once", Times(CardOf(own)), 1)
    local hundred = Result(2, { { "Mira Wald", 100 }, { "Torben Stein", 99 } })
    CK("a 100 beats the margin", Said(hundred), "100!")
  `);
  assert.deepEqual(env.eval("FAILS"), []);
});

matrix("callouts: open rounds, deathroll, and the switches", (env) => {
  env.login();
  env.run(`${PRE}
    Cfg().maxVisibleCards = 8
    Party(3) Fire("GROUP_ROSTER_UPDATE") Advance(100)
    local function Custom() for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.kind == "CUSTOM" then return c end end end
    Roll("Mira Wald", 40, 100) Advance(2)
    CK("first roll: nothing", Callout(Custom()), nil)
    Roll("Torben Stein", 39, 100) Advance(2)
    CK("one short", Said(Custom()), W("CLOSE"))

    ADDON.RollEngine:SimulateDeathroll() Pass(3)
    local boom
    for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.kind == "DEATHROLL" and c.session.finished then boom = c end end
    CK("deathroll 1", Said(boom), ADDON:L("ROLL_BOOM") .. "!")

    ADDON.RollStageUI:ReleaseCard(boom)
    CK("a released card hides the word", Callout(boom).frame:IsShown() or Callout(boom).group:IsPlaying(), false)

    PLAYED = {}
    Cfg().rollCallouts = false
    local off = CardOf(StartRoll("Aus", { q = 4 }))
    CK("option off", Times(off), 0)
    Cfg().rollCallouts = true
    Cfg().reducedMotion = true
    local still = CardOf(StartRoll("Ruhig", { q = 4 }))
    CK("reduced motion", Times(still), 0)
  `);
  assert.deepEqual(env.eval("FAILS"), []);
});
