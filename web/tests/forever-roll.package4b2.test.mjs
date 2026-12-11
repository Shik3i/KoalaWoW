// ForeverRoll package 4b, part 2: C14 wish list, C4 run recap, C15 upgrade hint, F3 pass hints, C3 class hints,
// F11 player tooltips, C19 notes and the hint when somebody joins.
import assert from "node:assert/strict";
import { matrix, withEnv } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

const PRE = `
  -- a roll that somebody decided: rolled lines first, then the winner (the real chat lines of the client)
  function Decide(r, winner, value, kind)
    kind = kind or "NEED"
    local pat = kind == "NEED" and LOOT_ROLL_ROLLED_NEED or LOOT_ROLL_ROLLED_GREED
    Fire("CHAT_MSG_LOOT", Fmt(pat, LOOTHISTORY_ID, value, ItemLink(r), winner))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, winner, ItemLink(r)))
  end
  function Choice(r, who, kind)
    local pat = kind == "NEED" and LOOT_ROLL_NEED or LOOT_ROLL_GREED
    Fire("CHAT_MSG_LOOT", Fmt(pat, LOOTHISTORY_ID, who, ItemLink(r)))
  end
  function Cards() local o = {} for _, c in ipairs(ADDON.RollStageUI.activeCards) do o[#o + 1] = c end return o end
  function Click(btn) btn._s.OnClick(btn) end
  function WishLink(id, n) return Link(id, n or ("Wunsch" .. id)) end
  function GoldBorder(c) return c._bc ~= nil and c._bc[1] == 1 and c._bc[2] == 0.82 and c._bc[3] == 0.2 end
`;
const RAID40 = `
  PARTY, PARTYCLASS = {}, {}
  local classes = { "WARRIOR", "MAGE", "PRIEST", "ROGUE", "HUNTER" }
  for i = 1, 39 do PARTY["raid" .. i] = "Spieler" .. i PARTYCLASS["raid" .. i] = classes[(i % 5) + 1] end
  GROUP, RAID = 40, true
  INST = { true, "raid", "Geschmolzener Kern", 409 }
  Fire("GROUP_ROSTER_UPDATE")
`;

// ---------------------------------------------------------------------------------------------------
// C14
// ---------------------------------------------------------------------------------------------------
matrix("C14: a wish list hit gets a golden card, its own tone and the top place; a click always reaches the item it shows", (env) => {
  env.login();
  env.run(`${PRE}
    local key = ADDON:GetCharKey()
    SlashCmdList.FOREVERROLL("wish " .. WishLink(5001, "Wunschklinge"))
    CK("stored for this character", ForeverRollDB.wishlist[key][5001] ~= nil, true)
    CK("not in the history, not in the profile", ForeverRollDB.config.wishlist, nil)
    local a = StartRoll("Normal", { id = 7001 })
    Advance(1)
    local nSounds = #SOUNDS
    local b = StartRoll("Wunschklinge", { id = 5001 })
    local cards = Cards()
    CK("two cards", #cards, 2)
    CK("the wish card is on top", cards[1].session.rollID, b)
    CK("golden border", GoldBorder(cards[1]), true)
    CK("the other card is not golden", GoldBorder(cards[2]), false)
    CK("its glow shows", cards[1].wishGlow:IsShown(), true)
    CK("one tone, the own one", #SOUNDS - nSounds, 1)
    CK("it is the wish tone, not the new roll tone", SOUNDS[nSounds + 1], SOUNDKIT.READY_CHECK)
    CK("the info line says wish list", cards[1].dejaText._t:find(ADDON:L("WISH_TAG"), 1, true) ~= nil, true)
    -- the old card slid down: its buttons wait, a click meant for the card that was there is dropped
    local oldCard = CardOf(a)
    Click(oldCard.btnPass)
    CK("no roll through the moved card", ROLLED_N, 0)
    -- keys: the marker follows the top card and the keys pause when it changes
    BOUND["FOREVERROLL_GREED"] = "G"
    ADDON.RollStageUI:UpdateKeyTarget()
    CK("the key target is the wish card", ADDON.RollStageUI.keyTargetId, cards[1].session.id)
    CK("a key right after the change is dropped", ADDON.RollStageUI:KeyPress("GREED"), false)
    CK("still nothing rolled", ROLLED_N, 0)
    Advance(0.4)
    CK("then the key rolls the card it marks", ADDON.RollStageUI:KeyPress("GREED"), true)
    CK("exactly that roll", ROLLED[1] == b and ROLLED[2] == 2 and ROLLED_N == 1, true)
    Advance(0.4)
    Click(oldCard.btnPass)
    CK("the old card answers again after the pause", ROLLED[1] == a and ROLLED[2] == 0, true)
    CK("each open roll had exactly one window", CardsFor(a) + BlizzFor(a) <= 1, true)
  `);
  noFails(env);
});

matrix("C14: sound can be changed, the option and the old data work; the list is the character's own", (env) => {
  env.login();
  env.run(`${PRE}
    ADDON.Wishlist:Toggle(WishLink(5002))
    ADDON:GetConfig().soundChoices.WISH = "OFF"
    local n = #SOUNDS
    StartRoll("Wunsch", { id = 5002 })
    CK("silent when chosen", #SOUNDS, n)
    ADDON:GetConfig().soundChoices.WISH = "TOAST" CBN = true
    Advance(2)
    StartRoll("Wunsch", { id = 5002 })
    CK("the chosen tone", SOUNDS[#SOUNDS], SOUNDKIT.UI_BNET_TOAST)
    ADDON:GetConfig().wishlistEnabled = false
    local c = StartRoll("Wunsch", { id = 5002 })
    CK("off: no hit", Session(c).wish, nil)
    CK("off: no golden border", GoldBorder(CardOf(c)), false)
    CK("the entry is kept", ADDON.Wishlist:Has(5002), true)
  `);
  noFails(env);
});

matrix("C14: a wish item in a raid in compact mode is a full card on top and stays visible with many open rolls", (env) => {
  env.login();
  env.run(`${PRE}${RAID40}
    ADDON:GetConfig().maxVisibleCards = 4
    ADDON.Wishlist:Toggle(WishLink(5003, "Raidwunsch"))
    local normal = {}
    for i = 1, 6 do normal[i] = StartRoll("Trash" .. i, { id = 7100 + i }) end
    CK("a normal roll is a slim row in a raid", Session(normal[1]).compactRow, true)
    local w = StartRoll("Raidwunsch", { id = 5003 })
    local cards = Cards()
    CK("the wish card is first", cards[1].session.rollID, w)
    CK("a full card, no slim row", Session(w).compactRow, nil)
    CK("it is visible", cards[1]:IsVisible(), true)
    CK("taller than a slim row", cards[1]:GetHeight() > 40, true)
    CK("every open roll still has exactly one window", (function()
      local bad = 0
      for _, r in ipairs({ normal[1], normal[2], normal[3], normal[4], normal[5], normal[6], w }) do
        if CardsFor(r) + BlizzFor(r) ~= 1 then bad = bad + 1 end
      end
      return bad
    end)(), 0)
    -- the stack is crowded: slim rows everywhere, the wish card stays on top and marked
    ADDON.RollStageUI.condensed = true
    ADDON.RollStageUI:RefreshLocale()
    CK("still first when crowded", Cards()[1].session.rollID, w)
    CK("still golden when crowded", GoldBorder(Cards()[1]), true)
    -- passing the rest never takes the wish item with it
    for _, c in ipairs(ADDON.RollStageUI:CollectPassable()) do CK("wish item not in 'pass the rest'", c.session.wish, nil) end
  `);
  noFails(env);
});

matrix("C14: growing upward the wish card is the top (far) end; a card of the old roll never keeps wish marks", (env) => {
  env.login();
  env.run(`${PRE}
    ADDON:GetConfig().growDirection = "UP"
    ADDON.Wishlist:Toggle(WishLink(5004))
    local a = StartRoll("Normal", { id = 7201 })
    local w = StartRoll("Wunsch", { id = 5004 })
    local cards = Cards()
    CK("the far end", cards[#cards].session.rollID, w)
    -- the wish roll ends, its card is released and used again by a normal roll
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(w)))
    Advance(40)
    local x = StartRoll("Spaeter", { id = 7202 })
    local c = CardOf(x)
    CK("the reused card is plain", GoldBorder(c), false)
    CK("its glow is gone", c.wishGlow:IsShown(), false)
    CK("no wish line shown", c.dejaText:IsShown() and (c.dejaText._t or ""):find(ADDON:L("WISH_TAG"), 1, true) or nil, nil)
  `);
  noFails(env);
});

matrix("C14: Blizzard mode shows a hint without a card, Off shows nothing; Alt-click on the icon adds and removes", (env) => {
  env.login();
  env.run(`${PRE}
    ADDON.Wishlist:Toggle(WishLink(5005, "Hinweisding"))
    ADDON:GetConfig().contextModes.WORLD = "BLIZZARD"
    local n = #PRINTS
    local r = StartRoll("Hinweisding", { id = 5005 })
    CK("no card", CardOf(r), nil)
    CK("a hint in the chat window", #PRINTS - n, 1)
    CK("the hint names the item", PRINTS[#PRINTS]:find("Hinweisding", 1, true) ~= nil, true)
    CK("Blizzard's own window is there", BlizzFor(r), 1)
    ADDON:GetConfig().contextModes.WORLD = "OFF"
    n = #PRINTS
    local r2 = StartRoll("Hinweisding", { id = 5005 })
    CK("Off: no card", CardOf(r2), nil)
    CK("Off: no hint", #PRINTS, n)
    ADDON:GetConfig().contextModes.WORLD = "FULL"
    -- Alt-click on the icon of a card
    local r3 = StartRoll("Ding", { id = 5006 })
    local c = CardOf(r3)
    IS_ALT = true
    c.iconBtn._s.OnClick(c.iconBtn)
    IS_ALT = false
    CK("added by Alt-click", ADDON.Wishlist:Has(5006), true)
    CK("the card is marked at once", GoldBorder(CardOf(r3)), true)
    CK("and no item click was passed on", #CLICKED_LINKS, 0)
    IS_ALT = true
    CardOf(r3).iconBtn._s.OnClick(CardOf(r3).iconBtn)
    IS_ALT = false
    CK("removed by the second Alt-click", ADDON.Wishlist:Has(5006), false)
    CK("and the card is plain again", GoldBorder(CardOf(r3)), false)
  `);
  noFails(env);
});

matrix("C14: the list is shown in the history window, removal can be undone, clearing the history or switching the profile keeps it", (env) => {
  env.login();
  env.run(`${PRE}
    ADDON.Wishlist:Toggle(WishLink(5007, "Erstes")) Advance(2) ADDON.Wishlist:Toggle(WishLink(5008, "Zweites"))
    SlashCmdList.FOREVERROLL("note \\"Mira Wald\\" Zuverlaessig")
    local H = ADDON.HistoryUI H:Toggle()
    H.activeTab = "WISH" H:Refresh()
    CK("two wishes and a note", #H.leftList, 3)
    CK("newest first", H.leftList[1].wish.id, 5008)
    local row = H.leftRows[1]
    row._s.OnMouseUp(row, "RightButton")
    H.menu.buttons[1]._s.OnClick(H.menu.buttons[1])
    CK("removed", ADDON.Wishlist:Has(5008), false)
    CK("the list shows it", #H.leftList, 2)
    CK("undo is offered", H.undoBtn:IsShown(), true)
    H.undoBtn._s.OnClick(H.undoBtn)
    CK("back again", ADDON.Wishlist:Has(5008), true)
    -- neither the history nor a profile touches it
    ADDON.History:ClearHistory()
    CK("kept by 'clear history'", ADDON.Wishlist:Count(), 2)
    ADDON.History:PruneHistory()
    ADDON:SetProfile("Raid", true)
    CK("kept by a profile switch", ADDON.Wishlist:Count(), 2)
    CK("notes too", ADDON.Notes:Get("Mira Wald") ~= nil, true)
    -- another character has its own list
    local other = ForeverRollDB.wishlist[ADDON:GetCharKey()]
    ForeverRollDB.wishlist[ADDON:GetCharKey()] = nil
    CK("no list for a character without wishes", ADDON.Wishlist:Count(), 0)
    ForeverRollDB.wishlist[ADDON:GetCharKey()] = other
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// C4
// ---------------------------------------------------------------------------------------------------
const RECAP_RUN = `${PRE}
  INST = { true, "party", "Das Verlies", 33 }
  Party(2) Fire("GROUP_ROSTER_UPDATE") Fire("PLAYER_ENTERING_WORLD")
  local function finish(name, winner, v)
    local r = StartRoll(name)
    Choice(r, "Torben Stein", "NEED") Choice(r, "Mira Wald", "NEED")
    Decide(r, winner, v)
    return r
  end
  finish("A", "Mira Wald", 91) finish("B", "Mira Wald", 99) finish("C", "Torben Stein", 12)
  function Leave() INST = { false, "none", "World", 0 } Fire("PLAYER_ENTERING_WORLD") end
  function Enter() INST = { true, "party", "Das Verlies", 33 } Fire("PLAYER_ENTERING_WORLD") end
  function Recaps() local n = 0 for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.kind == "RECAP" then n = n + 1 end end return n end
  function RecapCard() for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.kind == "RECAP" then return c end end end
`;

matrix("C4: the recap comes once after leaving, with the numbers, and never writes into a chat by itself", (env) => {
  env.login();
  env.run(`${RECAP_RUN}
    CK("nothing while inside", Recaps(), 0)
    Leave()
    CK("not at the very second", Recaps(), 0)
    Advance(31)
    CK("one recap", Recaps(), 1)
    local c = RecapCard()
    local data = c.session.recapData
    CK("three items", data.items, 3)
    CK("highest roll", data.best.value, 99)
    CK("by Mira", data.best.name, "Mira Wald")
    CK("lucky: two wins", data.lucky and data.lucky.name, "Mira Wald")
    CK("nobody is unlucky with two rolls", data.unlucky, nil)
    CK("the card says so", c.lines[1]._t, ADDON:L("RECAP_ITEMS", 3))
    CK("the run is marked", ForeverRollDB.runs[1].recapShown, true)
    CK("nothing written into a chat", #SENT_LINES, 0)
    Advance(200)
    CK("still nothing written", #SENT_LINES, 0)
    -- once per run: back in and out again, the card was closed
    CloseXRecap = c.closeBtn._s.OnClick CloseXRecap(c.closeBtn)
    Enter() Leave() Advance(40)
    CK("no second recap for the same run", Recaps(), 0)
  `);
  noFails(env);
});

matrix("C4: not on a ghost run, not after /reload, not after a short leave, not for an empty run, not when the option is off", (env, { client, locale }) => {
  env.login();
  env.run(`${RECAP_RUN}
    -- died on the way out: the run goes on
    DEAD = true
    Leave() Advance(100)
    CK("ghost run: no recap", Recaps(), 0)
    DEAD = false
    Enter() Leave() Advance(31)
    CK("the walk back and out again counts once", Recaps(), 1)
    ADDON.RollStageUI:CloseCard(RecapCard().session.id)
  `);
  // short leave: back in the same run within the wait
  withEnv({ client, locale }, (e2) => {
    e2.login();
    e2.run(`${RECAP_RUN}
      Leave() Advance(10) Enter() Advance(60)
      CK("a short leave: nothing", Recaps(), 0)
      Leave() Advance(31)
      CK("the real leave", Recaps(), 1)
    `);
    noFails(e2);
  });
  // an empty run and the option
  withEnv({ client, locale }, (e3) => {
    e3.login();
    e3.run(`${PRE}
      INST = { true, "party", "Leer", 44 } Fire("PLAYER_ENTERING_WORLD")
      INST = { false, "none", "World", 0 } Fire("PLAYER_ENTERING_WORLD") Advance(100)
      local n = 0 for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.kind == "RECAP" then n = n + 1 end end
      CK("empty run: no recap", n, 0)
    `);
    noFails(e3);
  });
  withEnv({ client, locale }, (e4) => {
    e4.login();
    e4.run(`${RECAP_RUN}
      ADDON:GetConfig().showRecap = false
      Leave() Advance(40)
      CK("option off: none", Recaps(), 0)
    `);
    noFails(e4);
  });
  // after /reload outside nothing "left" the instance
  const sv = env.dumpSavedVariables();
  withEnv({ client, locale, savedVariables: sv }, (e5) => {
    e5.login();
    e5.run(`${PRE}
      local n = 0 for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.kind == "RECAP" then n = n + 1 end end
      Fire("PLAYER_ENTERING_WORLD") Advance(100)
      for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.kind == "RECAP" then n = n + 1 end end
      CK("after /reload: nothing", n, 0)
    `);
    noFails(e5);
  });
  noFails(env);
});

matrix("C4: rolls that are still open when leaving finish first and belong to the recap; the card takes no place of an open roll", (env) => {
  env.login();
  env.run(`${RECAP_RUN}
    ADDON:GetConfig().maxVisibleCards = 2
    local open1 = StartRoll("Spaet1") local open2 = StartRoll("Spaet2") local open3 = StartRoll("Spaet3")
    Leave()
    Advance(31)
    CK("open rolls: the recap waits", Recaps(), 0)
    Choice(open1, "Mira Wald", "NEED") Decide(open1, "Mira Wald", 77)
    Advance(6)
    CK("two still open: still waiting", Recaps(), 0)
    Decide(open2, "Torben Stein", 55) Decide(open3, "Mira Wald", 66)
    Advance(6)
    CK("then the recap", Recaps(), 1)
    CK("with the late items", RecapCard().session.recapData.items, 6)
    -- the open roll windows were never touched
    for _, r in ipairs({ open1, open2, open3 }) do CK("roll answered or settled, one window at most", CardsFor(r) <= 1, true) end
  `);
  noFails(env);
});

matrix("C4: the recap never evicts an open roll, however small the limit is", (env) => {
  env.login();
  env.run(`${RECAP_RUN}
    ADDON:GetConfig().maxVisibleCards = 1
    Advance(30)
    local late = StartRoll("Spaetling")
    local run = ForeverRollDB.runs[1]
    CK("a recap is built for the run", ADDON.Recap:Show(run) ~= nil, true)
    CK("the open roll keeps its card", CardOf(late) ~= nil and CardsFor(late) == 1, true)
    CK("and has exactly one window", CardsFor(late) + BlizzFor(late), 1)
    CK("the recap is there, too (the limit is exceeded rather than a roll lost)", Recaps(), 1)
    CK("the roll can still be answered", (function() local c = CardOf(late) Advance(0.4) Click(c.btnPass) return ROLLED and ROLLED[1] end)(), late)
  `);
  noFails(env);
});

matrix("C4: posting needs a click, sends exactly one message of at most 255 bytes, and is off without a group or while chat is locked", (env) => {
  env.login();
  env.run(`${RECAP_RUN}
    ForeverRollDB.runs[1].instanceName = string.rep("ü", 150)
    Leave() Advance(31)
    local c = RecapCard()
    CK("enabled in a group", c.duelBtn:IsEnabled(), true)
    CK("the label", c.duelBtn.text._t, ADDON:L("RECAP_POST"))
    Advance(0.4)
    Click(c.duelBtn)
    CK("one click: one message", #SENT_LINES, 1)
    CK("to the party", SENT_LINES[1][2], "PARTY")
    CK("at most 255 bytes", #SENT_LINES[1][1] <= 255, true)
    CK("no half character", utf8.len(SENT_LINES[1][1]) ~= nil, true)
    Click(c.duelBtn) Click(c.duelBtn)
    CK("a second click sends nothing", #SENT_LINES, 1)
    CK("the button says posted", c.duelBtn.text._t, ADDON:L("RECAP_POSTED"))
    CK("and is off", c.duelBtn:IsEnabled(), false)
  `);
  noFails(env);
});

matrix("C4: without a group or in a chat lockdown the button is off and nothing is sent", (env) => {
  env.login();
  env.run(`${RECAP_RUN}
    Leave() Advance(31)
    local c = RecapCard()
    PARTY = {} GROUP = 0 Fire("GROUP_ROSTER_UPDATE")
    ADDON.RollStageUI:UpdateCard(c.session, nil)
    CK("no group: off", c.duelBtn:IsEnabled(), false)
    CK("no group: label", c.duelBtn.text._t, ADDON:L("RECAP_NONE"))
    Advance(0.4) Click(c.duelBtn)
    CK("nothing sent", #SENT_LINES, 0)
    Party(2) Fire("GROUP_ROSTER_UPDATE")
    CHAT_LOCKDOWN = true
    ADDON.RollStageUI:UpdateCard(c.session, nil)
    CK("lockdown: off", c.duelBtn:IsEnabled(), false)
    CK("lockdown: label", c.duelBtn.text._t, ADDON:L("RECAP_LOCKED"))
    Click(c.duelBtn)
    CK("lockdown: nothing sent", #SENT_LINES, 0)
    -- the state changes between layout and click: the click checks again
    CHAT_LOCKDOWN = false
    ADDON.RollStageUI:UpdateCard(c.session, nil)
    CHAT_LOCKDOWN = true
    c.duelBtn:SetEnabled(true)
    Click(c.duelBtn)
    CK("lockdown at the moment of the click", #SENT_LINES, 0)
  `);
  noFails(env);
});

matrix("C4: a raid run with 40 players sums up in one card and one short message", (env) => {
  env.login();
  env.run(`${PRE}${RAID40}
    Fire("PLAYER_ENTERING_WORLD")
    for i = 1, 6 do
      local r = StartRoll("Raiditem" .. i)
      for p = 1, 25 do Choice(r, "Spieler" .. p, (p % 2 == 0) and "NEED" or "GREED") end
      Decide(r, "Spieler" .. i, 50 + i)
    end
    INST = { false, "none", "World", 0 } GROUP, RAID = 0, false Fire("PLAYER_ENTERING_WORLD") Advance(31)
    local c
    for _, x in ipairs(ADDON.RollStageUI.activeCards) do if x.session.kind == "RECAP" then c = x end end
    CK("a recap", c ~= nil, true)
    CK("six items", c.session.recapData.items, 6)
    CK("fits one message", #ADDON.Recap:ChatText(c.session) <= 255, true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// C15
// ---------------------------------------------------------------------------------------------------
const GEAR = `${PRE}
  local function Item(id, loc, ilvl, o) o = o or {} ITEMDATA[id] = { loc = loc, ilvl = ilvl, class = o.class, sub = o.sub, uncached = o.uncached } return Link(id, "Item" .. id) end
  function Equip(slot, id, loc, ilvl) EQUIPPED[slot] = Item(id, loc, ilvl) end
  function Offer(id, loc, ilvl, o) Item(id, loc, ilvl, o) return StartRoll("Item" .. id, { id = id }) end
  function Upgrade(r) return Session(r).upgrade end
`;

matrix("C15: item level against the equipped piece, the weaker ring or trinket, nothing when it cannot be compared", (env) => {
  env.login();
  env.run(`${GEAR}
    Equip(5, 9001, "INVTYPE_CHEST", 60)
    local r = Offer(8001, "INVTYPE_CHEST", 66)
    CK("chest +6", Upgrade(r), 6)
    CK("the card says so", CardOf(r).dejaText._t:find(ADDON:L("UPGRADE_LINE", "+6"), 1, true) ~= nil, true)
    CK("a downgrade is negative", Upgrade(Offer(8002, "INVTYPE_CHEST", 55)), -5)
    CK("an empty slot: no statement", Upgrade(Offer(8003, "INVTYPE_HEAD", 70)), nil)
    CK("neck has no comparison, too", Upgrade(Offer(8004, "INVTYPE_NECK", 70)), nil)
    -- rings and trinkets: the weaker one
    Equip(11, 9002, "INVTYPE_FINGER", 60) Equip(12, 9003, "INVTYPE_FINGER", 65)
    CK("ring against the weaker", Upgrade(Offer(8005, "INVTYPE_FINGER", 70)), 10)
    Equip(13, 9004, "INVTYPE_TRINKET", 50)
    CK("one trinket slot empty: no statement", Upgrade(Offer(8006, "INVTYPE_TRINKET", 70)), nil)
    Equip(14, 9005, "INVTYPE_TRINKET", 58)
    CK("trinket against the weaker", Upgrade(Offer(8007, "INVTYPE_TRINKET", 70)), 20)
    -- an item that is no equipment
    CK("no slot, no statement", Upgrade(Offer(8008, "", 70)), nil)
  `);
  noFails(env);
});

matrix("C15: two-handers against main hand and off hand", (env) => {
  env.login();
  env.run(`${GEAR}
    Equip(16, 9101, "INVTYPE_WEAPON", 60) Equip(17, 9102, "INVTYPE_WEAPONOFFHAND", 62)
    CK("two-hander against main + off hand: no statement", Upgrade(Offer(8101, "INVTYPE_2HWEAPON", 80)), nil)
    CK("one-hander against the weaker of both weapons", Upgrade(Offer(8102, "INVTYPE_WEAPON", 70)), 10)
    CK("main-hand only against the main hand", Upgrade(Offer(8103, "INVTYPE_WEAPONMAINHAND", 70)), 10)
    EQUIPPED[17] = Link(9103, "Schild") ITEMDATA[9103] = { loc = "INVTYPE_SHIELD", ilvl = 61 }
    CK("a shield in the off hand is not compared with a one-hander", Upgrade(Offer(8104, "INVTYPE_WEAPON", 70)), 10)
    CK("a shield against the shield", Upgrade(Offer(8105, "INVTYPE_SHIELD", 66)), 5)
    -- a two-hander is worn
    EQUIPPED[17] = nil Equip(16, 9104, "INVTYPE_2HWEAPON", 64)
    CK("two-hander against two-hander", Upgrade(Offer(8106, "INVTYPE_2HWEAPON", 70)), 6)
    CK("one-hander against the worn two-hander: no statement", Upgrade(Offer(8107, "INVTYPE_WEAPON", 70)), nil)
    CK("off-hand item while a two-hander is worn: no statement", Upgrade(Offer(8108, "INVTYPE_SHIELD", 70)), nil)
  `);
  noFails(env);
});

matrix("C15: unloaded item data is requested, never guessed, and the card updates when it arrives", (env) => {
  env.login();
  env.run(`${GEAR}
    Equip(5, 9201, "INVTYPE_CHEST", 60)
    local r = Offer(8201, "INVTYPE_CHEST", 70, { uncached = true })
    CK("no number yet", Upgrade(r), nil)
    CK("waiting", Session(r).upgradePending, true)
    CK("the load was requested", LOADREQ[#LOADREQ], 8201)
    CK("no text on the card", (CardOf(r).dejaText._t or ""):find(ADDON:L("UPGRADE_LINE", "+10"), 1, true), nil)
    ITEMDATA[8201].uncached = nil
    Fire("GET_ITEM_INFO_RECEIVED", 8201, true)
    CK("now +10", Upgrade(r), 10)
    CK("on the card", CardOf(r).dejaText._t:find(ADDON:L("UPGRADE_LINE", "+10"), 1, true) ~= nil, true)
    -- the equipped piece is not loaded
    ITEMDATA[9201].uncached = true
    local r2 = Offer(8202, "INVTYPE_CHEST", 70)
    CK("equipped piece unknown: no number", Upgrade(r2), nil)
    CK("and waiting for it", Session(r2).upgradePending, true)
    ITEMDATA[9201].uncached = nil
    Fire("ITEM_DATA_LOAD_RESULT", 12345, true)
    CK("an event of an item nobody waits for changes nothing", Upgrade(r2), nil)
    Fire("ITEM_DATA_LOAD_RESULT", 9201, true)
    CK("recalculated when the data of the equipped piece arrives", Upgrade(r2), 10)
    ADDON:GetConfig().showUpgradeHint = false
    CK("off: nothing", Upgrade(Offer(8203, "INVTYPE_CHEST", 99)), nil)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// F3 + C3
// ---------------------------------------------------------------------------------------------------
matrix("F3: a rule only marks Pass: nothing is rolled or passed, the keys and 'pass the rest' stay the player's", (env) => {
  env.login();
  env.run(`${GEAR}
    CK("off by default", ADDON:GetConfig().passHints, false)
    ADDON:GetConfig().passHints = true
    local white = StartRoll("Weiss", { id = 8301, q = 1 })
    CK("gray or white: a suggestion", Session(white).passReason, "LOW")
    local c = CardOf(white)
    CK("Pass is marked", c.btnPass._bc[1] == 1 and c.btnPass._bc[2] == 1, true)
    CK("Need is not", c.btnNeed._bc[2] ~= 1, true)
    CK("the card says why", c.dejaText._t:find(ADDON:L("PASSHINT_LOW"), 1, true) ~= nil, true)
    ITEMDATA[8302] = { loc = "INVTYPE_CHEST", class = 4, sub = 4, ilvl = 60 } -- plate; the player is a druid
    local plate = StartRoll("Platte", { id = 8302 })
    CK("plate for a druid", Session(plate).passReason, "CLASS")
    ITEMDATA[8303] = { loc = "INVTYPE_CHEST", class = 4, sub = 2, ilvl = 60 }
    CK("leather for a druid: none", Session(StartRoll("Leder", { id = 8303 })).passReason, nil)
    EQUIPPED[1] = Link(8304, "Helm") ITEMDATA[8304] = { loc = "INVTYPE_HEAD", class = 4, sub = 2, ilvl = 60 }
    CK("the same item is worn", Session(StartRoll("Helm", { id = 8304 })).passReason, "OWNED")
    ITEMDATA[8305] = { loc = "INVTYPE_CLOAK", class = 4, sub = 1, ilvl = 60 }
    CK("a cloak is not an armor type rule", Session(StartRoll("Umhang", { id = 8305 })).passReason, nil)
    Advance(30)
    CK("nothing was rolled or passed by itself", ROLLED_N, 0)
    -- the keys do what they say: the key for Need rolls Need, even on a marked card
    BOUND["FOREVERROLL_NEED"] = "N" BOUND["FOREVERROLL_PASS"] = "P"
    ADDON.RollStageUI:UpdateKeyTarget() Advance(0.5)
    local target = ADDON.RollStageUI:GetKeyTarget()
    CK("the key marker is not moved by the suggestion", target ~= nil, true)
    local want = target.session.rollID
    CK("Need key", ADDON.RollStageUI:KeyPress("NEED"), true)
    CK("rolled Need on exactly that card", ROLLED[1] == want and ROLLED[2] == 1 and ROLLED_N == 1, true)
    -- 'pass the rest' is a click and passes the open rolls on screen, not one more
    Advance(0.5)
    local list = ADDON.RollStageUI:CollectPassable()
    local before = ROLLED_N
    CK("the list is what is open", #list >= 2, true)
    Advance(0.5)
    CK("one click", ADDON.RollStageUI:PassAllVisible(), #list)
    CK("exactly those", ROLLED_N - before, #list)
    -- off again: no mark
    ADDON:GetConfig().passHints = false
    CK("off: none", Session(StartRoll("Weiss2", { id = 8306, q = 1 })).passReason, nil)
  `);
  noFails(env);
});

matrix("F3/C3: class rules hold only where they are safe (level gates on Era only)", (env, { client }) => {
  env.login();
  env.run(`${GEAR}
    local R = ADDON.ItemRules
    local plate = Link(8401, "P") ITEMDATA[8401] = { loc = "INVTYPE_CHEST", class = 4, sub = 4 }
    local mail = Link(8402, "M") ITEMDATA[8402] = { loc = "INVTYPE_CHEST", class = 4, sub = 3 }
    local cloth = Link(8403, "C") ITEMDATA[8403] = { loc = "INVTYPE_CHEST", class = 4, sub = 1 }
    local shield = Link(8404, "S") ITEMDATA[8404] = { loc = "INVTYPE_SHIELD", class = 4, sub = 6 }
    local ring = Link(8405, "R") ITEMDATA[8405] = { loc = "INVTYPE_FINGER", class = 4, sub = 0 }
    CK("mage: plate never", R:ArmorUnusable("MAGE", plate, nil), true)
    CK("mage: cloth", R:ArmorUnusable("MAGE", cloth, nil), false)
    CK("rogue: mail never", R:ArmorUnusable("ROGUE", mail, nil), true)
    CK("hunter: plate never", R:ArmorUnusable("HUNTER", plate, nil), true)
    CK("priest: shield never", R:ArmorUnusable("PRIEST", shield, nil), true)
    CK("warrior: shield", R:ArmorUnusable("WARRIOR", shield, 20), false)
    CK("a ring is no armor type", R:ArmorUnusable("MAGE", ring, nil), nil)
    CK("unknown class: no statement", R:ArmorUnusable("MONK", plate, 60), nil)
    CK("no class: no statement", R:ArmorUnusable(nil, plate, 60), nil)
    -- the level gates (Era only): without a level there is no statement
    CK("warrior plate without level", R:ArmorUnusable("WARRIOR", plate, nil), false)
    CK("warrior plate at 30", R:ArmorUnusable("WARRIOR", plate, 30), ${client === "era" ? "true" : "false"})
    CK("warrior plate at 40", R:ArmorUnusable("WARRIOR", plate, 40), false)
    CK("hunter mail at 35", R:ArmorUnusable("HUNTER", mail, 35), ${client === "era" ? "true" : "false"})
    CK("C3 uses only the rules without level", R:UnusualNeed("WARRIOR", plate), false)
    CK("C3: mage and plate", R:UnusualNeed("MAGE", plate), true)
  `);
  noFails(env);
});

matrix("C3: a neutral mark at a Need roll the class does not wear; local only, default off, never in a chat", (env) => {
  env.login();
  env.run(`${GEAR}
    CK("off by default", ADDON:GetConfig().classHints, false)
    Party(4) Fire("GROUP_ROSTER_UPDATE")
    ITEMDATA[8501] = { loc = "INVTYPE_CHEST", class = 4, sub = 4, ilvl = 60 }
    local function lineOf(card, who) for i, fs in ipairs(card.lines) do if fs:IsShown() and (fs._t or ""):find(who, 1, true) then return fs._t end end end
    local r = StartRoll("Platte", { id = 8501 })
    Choice(r, "Mira Wald", "NEED") Choice(r, "Torben Stein", "NEED")
    CK("off: no mark", (lineOf(CardOf(r), "Mira") or ""):find("(*)", 1, true), nil)
    ADDON:GetConfig().classHints = true
    ADDON.RollStageUI:RefreshLocale()
    local c = CardOf(r)
    CK("the mage gets the mark", (lineOf(c, "Mira") or ""):find("(*)", 1, true) ~= nil, true)
    CK("the warrior does not", (lineOf(c, "Torben") or ""):find("(*)", 1, true), nil)
    -- the tooltip words it neutrally
    local btn
    for _, b in ipairs(c.lineBtns) do if b:IsShown() and b.p and b.p.name == "Mira Wald" then btn = b end end
    CK("the line has a button", btn ~= nil, true)
    btn._s.OnEnter(btn)
    local text = table.concat(TIP_LINES, "\\n")
    CK("neutral wording", text:find(ADDON:L("CLASSHINT_TT"), 1, true) ~= nil, true)
    CK("nothing sent", #SENT_LINES, 0)
    -- a greed roll or an unknown class gets nothing
    local g = StartRoll("Platte2", { id = 8501 })
    Choice(g, "Mira Wald", "GREED")
    CK("greed: no mark", (lineOf(CardOf(g), "Mira") or ""):find("(*)", 1, true), nil)
  `);
  noFails(env);
});

matrix("C3: in a raid only the shown lines are marked and a card with 40 participants stays small", (env) => {
  env.login();
  env.run(`${GEAR}${RAID40}
    ADDON:GetConfig().classHints = true
    ADDON:GetConfig().contextModes.RAID = "FULL"
    ITEMDATA[8601] = { loc = "INVTYPE_CHEST", class = 4, sub = 4, ilvl = 60 }
    local r = StartRoll("Platte", { id = 8601 })
    for p = 1, 39 do Choice(r, "Spieler" .. p, "NEED") end
    local c = CardOf(r)
    local shown, marked = 0, 0
    for _, fs in ipairs(c.lines) do if fs:IsShown() then shown = shown + 1 if (fs._t or ""):find("(*)", 1, true) then marked = marked + 1 end end end
    CK("at most five lines", shown <= 5, true)
    CK("some marked (mages, priests, hunters, rogues)", marked >= 1, true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// F11 / C19
// ---------------------------------------------------------------------------------------------------
const HISTORY_WITH_MIRA = `${PRE}
  INST = { true, "party", "Altes Verlies", 71 }
  Party(2) Fire("GROUP_ROSTER_UPDATE") Fire("PLAYER_ENTERING_WORLD")
  for i = 1, 2 do
    local r = StartRoll("Alt" .. i)
    Choice(r, "Mira Wald", "NEED") Choice(r, "Torben Stein", "GREED")
    Decide(r, i == 1 and "Mira Wald" or "Torben Stein", 70 + i)
  end
  INST = { true, "party", "Neues Verlies", 72 } Fire("PLAYER_ENTERING_WORLD")
  Advance(5)
`;

matrix("F11: the tooltip on a participant line shows what is known from the history, and the line never swallows a click", (env) => {
  env.login();
  env.run(`${HISTORY_WITH_MIRA}
    local r = StartRoll("Neu")
    Choice(r, "Mira Wald", "NEED") Choice(r, "Torben Stein", "GREED")
    local c = CardOf(r)
    local btn
    for _, b in ipairs(c.lineBtns) do if b:IsShown() and b.p and b.p.name == "Mira Wald" then btn = b end end
    CK("a button on her line", btn ~= nil, true)
    btn._s.OnEnter(btn)
    local text = table.concat(TIP_LINES, "\\n")
    CK("runs together", text:find(ADDON:L("PTIP_RUNS", 1), 1, true) ~= nil, true)
    CK("rolls and wins", text:find(ADDON:L("PTIP_ROLLS", 2, 1), 1, true) ~= nil, true)
    CK("shown", TIP_SHOWN, true)
    btn._s.OnLeave(btn)
    CK("hidden again", TIP_SHOWN, false)
    -- the roll buttons are not under a line button
    local function rect(f) local l, b, w, h = ScreenRect(f) return l, b, l + w, b + h end
    for _, btnName in ipairs({ "btnNeed", "btnGreed", "btnPass" }) do
      if c[btnName]:IsShown() then
        local nl, nb, nr, nt = rect(c[btnName])
        for _, lb in ipairs(c.lineBtns) do
          if lb:IsShown() then
            local l, b, r2, t = rect(lb)
            CK("line button clear of " .. btnName, r2 <= nl or l >= nr or t <= nb or b >= nt, true)
          end
        end
      end
    end
    -- a click on the line is a click on the card: Shift on a finished card puts the result into the chat box
    Decide(r, "Mira Wald", 88)
    Advance(1) CHATBOX = nil CHATBOX_OPEN = false
    IS_SHIFT = true
    local c2 = CardOf(r)
    local b2
    for _, b in ipairs(c2.lineBtns) do if b:IsShown() and b.p then b2 = b end end
    CK("a line button on the finished card", b2 ~= nil, true)
    b2._s.OnMouseUp(b2, "LeftButton")
    IS_SHIFT = false
    CK("the click reached the card", CHATBOX ~= nil, true)
    -- Alt-click: the note command for this player is in the chat box, nothing is sent
    IS_ALT = true CHATBOX = nil
    b2._s.OnMouseUp(b2, "LeftButton")
    IS_ALT = false
    CK("note command prepared", CHATBOX ~= nil and CHATBOX:find("/fr note", 1, true) == 1, true)
    CK("nothing sent", #SENT_LINES, 0)
  `);
  noFails(env);
});

matrix("F11: the option switches the tooltip off; own line and unknown players have none; raid lines work", (env) => {
  env.login();
  env.run(`${HISTORY_WITH_MIRA}
    local r = StartRoll("Neu")
    Choice(r, "Mira Wald", "NEED") Choice(r, PNAME, "GREED") Choice(r, "Fremder Spieler", "GREED")
    local c = CardOf(r)
    local byName = {}
    for _, b in ipairs(c.lineBtns) do if b:IsShown() and b.p then byName[b.p.name] = b end end
    CK("own line: no tooltip", (function() local b = byName[PNAME] if not b then return true end b._s.OnEnter(b) return TIP_SHOWN == false end)(), true)
    local fremd = byName["Fremder Spieler"]
    if fremd then fremd._s.OnEnter(fremd) CK("unknown player: says nothing is known", table.concat(TIP_LINES, "\\n"):find(ADDON:L("PTIP_NONE"), 1, true) ~= nil, true) end
    ADDON:GetConfig().playerTooltips = false
    ADDON.RollStageUI:RefreshLocale()
    local any = false
    for _, b in ipairs(CardOf(r).lineBtns) do if b:IsShown() then any = true end end
    CK("off: no line buttons", any, false)
  `);
  noFails(env);
});

matrix("C19: notes are the player's own: stored by full name, cut safely, deletable with undo, not touched by history or profile", (env) => {
  env.login();
  env.run(`${HISTORY_WITH_MIRA}
    SlashCmdList.FOREVERROLL("note \\"Mira Wald\\" " .. string.rep("a", 119) .. "ü")
    local n = ADDON.Notes:Get("Mira Wald")
    CK("saved", n ~= nil, true)
    CK("cut before the umlaut", n.text, string.rep("a", 119))
    CK("kept by the key of the full name", ADDON.Notes.Key("Mira Wald") ~= ADDON.Notes.Key("Mira Anders"), true)
    CK("no note for another one", ADDON.Notes:Get("Mira Anders"), nil)
    SlashCmdList.FOREVERROLL("note \\"Mira Wald\\" Pünktlich")
    CK("overwritten", ADDON.Notes:Get("Mira Wald").text, "Pünktlich")
    CK("the tooltip has the note", table.concat(ADDON.Notes:TooltipLines("Mira Wald"), "\\n"):find("Pünktlich", 1, true) ~= nil, true)
    ADDON.History:ClearHistory()
    CK("'clear history' keeps it", ADDON.Notes:Get("Mira Wald") ~= nil, true)
    ADDON:SetProfile("Zweit", true)
    CK("a profile switch keeps it", ADDON.Notes:Get("Mira Wald") ~= nil, true)
    SlashCmdList.FOREVERROLL("note \\"Mira Wald\\" -")
    CK("deleted", ADDON.Notes:Get("Mira Wald"), nil)
    CK("undo brings back the last text", (ADDON.History:Undo()), "NOTE")
    CK("and it is there", ADDON.Notes:Get("Mira Wald") ~= nil, true)
    CK("the own character gets no note", ADDON.Notes:Set(PNAME, "ich"), nil)
    CK("empty name: help only", (function() SlashCmdList.FOREVERROLL("note") return true end)(), true)
  `);
  noFails(env);
});

matrix("C19: the hint when somebody joins: once per player and group, never in a raid, not after /reload, only with data", (env) => {
  env.login();
  env.run(`${HISTORY_WITH_MIRA}
    PARTY = {} GROUP = 0 Fire("GROUP_ROSTER_UPDATE")
    local before = #PRINTS
    -- somebody with a shared history joins
    PARTY = { party1 = "Mira Wald" } PARTYCLASS = { party1 = "MAGE" } GROUP = 2
    Fire("GROUP_ROSTER_UPDATE")
    CK("one line", #PRINTS - before, 1)
    CK("with the runs", PRINTS[#PRINTS]:find("Mira Wald", 1, true) ~= nil, true)
    Fire("GROUP_ROSTER_UPDATE") Fire("GROUP_ROSTER_UPDATE")
    CK("not again", #PRINTS - before, 1)
    -- leaves and joins again within the same group
    PARTY = {} GROUP = 1 Fire("GROUP_ROSTER_UPDATE")
    PARTY = { party1 = "Mira Wald" } GROUP = 2 Fire("GROUP_ROSTER_UPDATE")
    CK("same group: not again", #PRINTS - before, 1)
    -- a stranger
    PARTY = { party1 = "Mira Wald", party2 = "Jemand Neues" } PARTYCLASS.party2 = "ROGUE" GROUP = 3 Fire("GROUP_ROSTER_UPDATE")
    CK("no data: no hint", #PRINTS - before, 1)
    -- a new group
    PARTY = {} GROUP = 0 Fire("GROUP_ROSTER_UPDATE")
    PARTY = { party1 = "Mira Wald" } GROUP = 2 Fire("GROUP_ROSTER_UPDATE")
    CK("a new group: again", #PRINTS - before, 2)
    -- never in a raid
    PARTY = {} GROUP = 0 Fire("GROUP_ROSTER_UPDATE")
    RAID = true PARTY = { raid1 = "Mira Wald" } GROUP = 10 Fire("GROUP_ROSTER_UPDATE")
    CK("raid: none", #PRINTS - before, 2)
    RAID = false
    -- switched off
    PARTY = {} GROUP = 0 Fire("GROUP_ROSTER_UPDATE")
    ADDON:GetConfig().groupJoinHint = false
    PARTY = { party1 = "Mira Wald" } GROUP = 2 Fire("GROUP_ROSTER_UPDATE")
    CK("off: none", #PRINTS - before, 2)
    -- a note alone is a reason, too
    ADDON:GetConfig().groupJoinHint = true
    ADDON.Notes:Set("Neuling Fremd", "schwierig")
    PARTY = {} GROUP = 0 Fire("GROUP_ROSTER_UPDATE")
    PARTY = { party1 = "Neuling Fremd" } PARTYCLASS.party1 = "MAGE" GROUP = 2 Fire("GROUP_ROSTER_UPDATE")
    CK("note: a hint", #PRINTS - before, 3)
    CK("it shows the note", PRINTS[#PRINTS]:find("schwierig", 1, true) ~= nil, true)
    CK("nothing sent to a chat", #SENT_LINES, 0)
  `);
  noFails(env);
});

matrix("C19: after /reload inside a group nothing is announced", (env, { client, locale }) => {
  env.login();
  env.run(`${HISTORY_WITH_MIRA}`);
  const sv = env.dumpSavedVariables();
  withEnv({ client, locale, savedVariables: sv }, (e2) => {
    e2.run(`INST = { true, "party", "Neues Verlies", 72 } PARTY = { party1 = "Mira Wald" } PARTYCLASS = { party1 = "MAGE" } GROUP = 2`);
    e2.login();
    e2.run(`local n = #PRINTS Fire("GROUP_ROSTER_UPDATE") Fire("GROUP_ROSTER_UPDATE") CK("no announcement after a reload", #PRINTS - n, 0)`);
    noFails(e2);
  });
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// data
// ---------------------------------------------------------------------------------------------------
matrix("old SavedVariables without the new fields work and the new options have defaults", (env) => {
  env.login();
  env.run(`
    local cfg = ADDON:GetConfig()
    CK("wish list on", cfg.wishlistEnabled, true)
    CK("upgrade hint on", cfg.showUpgradeHint, true)
    CK("pass hints off", cfg.passHints, false)
    CK("class hints off", cfg.classHints, false)
    CK("recap on", cfg.showRecap, true)
    CK("tooltips on", cfg.playerTooltips, true)
    CK("join hint on", cfg.groupJoinHint, true)
    CK("tone default", cfg.soundChoices.WISH, "DEFAULT")
    CK("tables exist", type(ForeverRollDB.wishlist) == "table" and type(ForeverRollDB.notes) == "table", true)
    CK("slash without link lists", (function() SlashCmdList.FOREVERROLL("wish") return true end)(), true)
    CK("slash with junk", (function() SlashCmdList.FOREVERROLL("wish nonsense") return true end)(), true)
    CK("nothing added by junk", ADDON.Wishlist:Count(), 0)
  `);
  noFails(env);
}, { savedVariables: "{ runs = {}, customRolls = {}, config = { schemaVersion = 1, locale = 'AUTO' } }" });

// ---------------------------------------------------------------------------------------------------
// reused cards, history Alt-click, no guesses
// ---------------------------------------------------------------------------------------------------
matrix("a card that carried a recap, a marked Pass or a wish is clean when the next roll uses it", (env) => {
  env.login();
  env.run(`${RECAP_RUN}
    ADDON:GetConfig().passHints = true
    ADDON:GetConfig().maxVisibleCards = 1
    Leave() Advance(31)
    local rc = RecapCard()
    CK("a recap", rc ~= nil, true)
    ADDON.RollStageUI:CloseCard(rc.session.id)
    Advance(1)
    CK("closing ends it", Recaps(), 0)
    -- a marked white roll on the pooled card, then a normal roll on the same card
    local w = StartRoll("Weiss", { id = 8801, q = 1 })
    local c = CardOf(w)
    CK("marked", c.btnPass._bc[1] == 1 and c.btnPass._bc[2] == 1, true)
    Chosen(w)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, "Mira Wald", ItemLink(w)))
    Advance(40)
    local n = StartRoll("Normal", { id = 8802 })
    local c2 = CardOf(n)
    CK("the same frame", c2 == c, true)
    CK("Pass is plain again", c2.btnPass._bc[2] ~= 1, true)
    CK("the action button of the recap is gone", c2.duelBtn:IsShown(), false)
    CK("and the right size again", c2.duelBtn:GetWidth(), 150)
    CK("no line button of an old roll", (function() for _, b in ipairs(c2.lineBtns) do if b:IsShown() then return true end end return false end)(), false)
  `);
  noFails(env);
});

matrix("C14: Alt-click on an item of the history window adds it to the wish list (and a plain click does not)", (env) => {
  env.login();
  env.run(`${PRE}
    local r = StartRoll("Verlauf", { id = 8901 })
    Decide(r, "Mira Wald", 60)
    local H = ADDON.HistoryUI H:Toggle()
    local row = H.rightRows[1]
    local icon = row.iconBtn
    CK("the history row has the item", icon.itemLink ~= nil, true)
    icon._s.OnClick(icon)
    CK("a plain click: no wish", ADDON.Wishlist:Has(8901), false)
    IS_ALT = true icon._s.OnClick(icon) IS_ALT = false
    CK("Alt-click: wish", ADDON.Wishlist:Has(8901), true)
  `);
  noFails(env);
});

matrix("F3: an unknown item quality is no reason to suggest Pass", (env) => {
  env.login();
  env.run(`${PRE}
    ADDON:GetConfig().passHints = true
    CK("unknown quality: no suggestion", ADDON.ItemRules:PassReason({ quality = 1, itemLink = Link(1, "X") }), nil)
    CK("known gray: suggestion", ADDON.ItemRules:PassReason({ quality = 0, qualityKnown = true, itemLink = Link(1, "X") }), "LOW")
  `);
  noFails(env);
});
