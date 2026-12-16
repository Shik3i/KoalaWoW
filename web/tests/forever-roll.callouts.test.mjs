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

    -- the reported card: the local player rolled 9 against a 69. Nine against sixty-nine is not close by any
    -- reading of the two numbers on the card, so nothing may be played for it (Times counts what was played on THAT
    -- card, so a word left over from an earlier card cannot hide the result).
    PLAYED = {}
    local far = Result(2, { { "Mira Wald", 69 }, { PNAME, 9 } })
    CK("9 against 69 is not close", Times(far), 0)
    -- a third player: the drop was decided 69 against 68, and the local player's 9 was nowhere near it. Still nothing
    -- on his card.
    PLAYED = {}
    local stranger = Result(2, { { "Mira Wald", 69 }, { "Torben Stein", 68 }, { PNAME, 9 } })
    CK("a tight margin between two others is not close for me", Times(stranger), 0)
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
    -- two low rolls are not a round decided by one point. Reported from the client: the word was on the card next to a
    -- 69, because a 9 after an 8 said "close" at the bottom of a /roll 100.
    CK("39 after 40 is not close", Times(Custom()), 0)
    -- a fresh round (Mira already rolled, so her next roll opens one): 98 against nobody says nothing, 99 one above
    -- the 98 is a round decided at the top
    local function Newest()
      local pick
      for _, c in ipairs(ADDON.RollStageUI.activeCards) do
        if c.session and c.session.kind == "CUSTOM" then pick = c end
      end
      return pick
    end
    Roll("Mira Wald", 98, 100) Advance(2)
    CK("98 without a competitor: nothing", Times(Newest()), 0)
    Roll("Torben Stein", 99, 100) Advance(2)
    CK("99 after 98 at the top is close", Said(Newest()), W("CLOSE"))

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

matrix("callouts: several drops follow each other, an old roll is not new, wish, tie and a 1", (env) => {
  env.login();
  env.run(`${PRE}
    Cfg().maxVisibleCards = 12
    local delays = {}
    for i = 1, 3 do delays[i] = CardOf(StartRoll("Beute" .. i, { q = 4 })).callout.delay end
    CK("first at once", delays[1], 0)
    CK("second a moment later", delays[2] > delays[1], true)
    CK("third after the second", delays[3] > delays[2], true)
    Advance(2)
    CK("after a quiet moment at once again", CardOf(StartRoll("Spaet", { q = 4 })).callout.delay, 0)

    Cfg().rollCallouts = false
    local old = CardOf(StartRoll("Alt", { q = 4 }))
    Advance(5)
    Cfg().rollCallouts = true
    ADDON.RollStageUI:UpdateCard(old.session)
    CK("no EPIC for a roll that is not new any more", Callout(old), nil)

    ADDON.Wishlist:Toggle(Link(555, "Traum"))
    CK("a wish item says so", Said(CardOf(StartRoll("Traum", { id = 555, q = 4 }))), W("WISH"))

    Party(3) Fire("GROUP_ROSTER_UPDATE") Advance(100)
    local function Custom() for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.kind == "CUSTOM" then return c end end end
    Roll("Mira Wald", 40, 100) Advance(2)
    Roll("Torben Stein", 40, 100) Advance(2)
    CK("same top value", Said(Custom()), W("TIE"))
    CK("the big ones have their light", Custom().callout.glow:IsShown() or not Custom().callout.frame:IsShown(), true)
  `);
  assert.deepEqual(env.eval("FAILS"), []);
});

matrix("callouts: an own 1 and a tone of its own for an epic item", (env) => {
  env.login();
  env.run(`${PRE}
    local function Heard(id) local n = 0 for _, x in ipairs(SOUNDS) do if x == id then n = n + 1 end end return n end
    local function Open(name, o) SOUNDS = {} Advance(10) local r = StartRoll(name, o) return r end
    local NEW, EPIC = SOUNDKIT.IG_QUEST_LIST_OPEN, SOUNDKIT.UI_BNET_TOAST
    Cfg().maxVisibleCards = 12
    Open("Lila", { q = 4 })
    CK("epic: its own tone", Heard(EPIC), 1)
    CK("epic: not the plain one as well", Heard(NEW), 0)
    Open("Blau", { q = 3 })
    CK("rare: the plain tone", Heard(NEW), 1)
    CK("rare: no epic tone", Heard(EPIC), 0)
    ADDON.Wishlist:Toggle(Link(556, "Wunsch"))
    Open("Wunsch", { id = 556, q = 4 })
    CK("wish keeps precedence", Heard(SOUNDKIT.READY_CHECK) == 1 and Heard(EPIC) == 0, true)
    Cfg().soundNewRoll = false
    Open("Stumm", { q = 4 })
    CK("new roll tone off: no tone", #SOUNDS, 0)
    Cfg().soundNewRoll = true
    Cfg().soundChoices.EPICDROP = "OFF"
    Open("Aus", { q = 4 })
    CK("choice off: no tone", #SOUNDS, 0)
    Cfg().soundChoices.EPICDROP = nil -- a profile from before this key
    Open("Alt", { q = 4 })
    CK("no key: the default", Heard(EPIC), 1)

    local own = StartRoll("Pech", { q = 2 })
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 1, ItemLink(own), PNAME))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 50, ItemLink(own), "Mira Wald"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(own)))
    Pass(3)
    CK("my 1", Said(CardOf(own)), W("OUCH"))
  `);
  assert.deepEqual(env.eval("FAILS"), []);
});

matrix("callouts: raid roll - tie and one point", (env) => {
  env.login();
  env.run(`${PRE}
    Cfg().maxVisibleCards = 12
    Party(3) Fire("GROUP_ROSTER_UPDATE") Advance(100)
    local function Round(name, a, b)
      ADDON.RaidRoll:Start(name, 60)
      local card
      for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.kind == "RAID" and not c.session.finished then card = c end end
      Roll("Mira Wald", a, 100) Advance(1) Roll("Torben Stein", b, 100) Advance(1)
      ADDON.RaidRoll:End(card.session, "STOP") Pass(3)
      return card
    end
    CK("raid: one point", Said(Round("Dolch", 61, 60)), W("CLOSE"))
    CK("raid: tie", Said(Round("Ring", 70, 70)), W("TIE"))
  `);
  assert.deepEqual(env.eval("FAILS"), []);
});

matrix("callouts: a long word shrinks instead of covering the title, only my own 1, nothing for what nobody saw", (env) => {
  env.login();
  env.run(`${PRE}
    Cfg().maxVisibleCards = 12
    Cfg().fontScale = 140
    for _, q in ipairs({ 5, 4 }) do
      local card = CardOf(StartRoll("Lang" .. q, { q = q }))
      local word = Said(card)
      local _, size = Callout(card).text:GetFont()
      CK("word " .. word .. " fits the free place", size * 0.6 * #word <= 72.5, true)
      local at = Callout(card).frame._pts[1]
      CK("it stays over the die", at[4] == -39, true)
    end
    Cfg().fontScale = 100

    Party(3) Fire("GROUP_ROSTER_UPDATE") Advance(100)
    local function Custom() for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.kind == "CUSTOM" then return c end end end
    PLAYED = {} -- the cards of the pool are used again: count what plays from here
    Roll("Mira Wald", 1, 100) Advance(2)
    CK("the 1 of another is not worth a word", Times(Custom()), 0)
    Roll("Torben Stein", 50, 100) Advance(2)
    Roll(PNAME, 1, 100) Pass(3)
    CK("my own 1", Said(Custom()), W("OUCH"))
    CK("my own 1: once", Times(Custom()), 1)

    -- a result that came while the card was hidden is not announced afterwards
    Cfg().autoHideLost = 0 -- the card stays (0), so that there is one to look at afterwards
    local r = StartRoll("Versteckt", { q = 2 })
    local card = CardOf(r)
    ADDON.RollStageUI.anchor:Hide() -- the stage is hidden (combat)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 61, ItemLink(r), "Mira Wald"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 60, ItemLink(r), "Torben Stein"))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(r)))
    Advance(10)
    ADDON.RollStageUI.anchor:Show()
    PLAYED = {}
    ADDON.RollStageUI:UpdateCard(card.session)
    CK("old news stays quiet", Times(card), 0)
  `);
  assert.deepEqual(env.eval("FAILS"), []);
});

matrix("callouts: a restored roll keeps the plain new-roll tone; the sessions stay clean", (env) => {
  env.run("Party(4) Fire('GROUP_ROSTER_UPDATE') R = ReloadRoll('Zurueck', 20, { q = 4 }) SOUNDS = {}");
  env.login();
  env.run(`${PRE}
    local n = 0 for _, id in ipairs(SOUNDS) do if id == SOUNDKIT.UI_BNET_TOAST then n = n + 1 end end
    CK("no epic tone after a reload", n, 0)
    local s = Session(R)
    local keys = 0 for _ in pairs(s) do keys = keys + 1 end
    CK("nothing of the words in the session", s.callouts, nil)
  `);
  assert.deepEqual(env.eval("FAILS"), []);
});
