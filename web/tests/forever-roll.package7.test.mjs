// ForeverRoll package 7: the small extras of the second audit (Q1-Q9), on both clients and in both languages.
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";
import { OPTIONS_LUA } from "./helpers/options.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

const PRE = `${OPTIONS_LUA}
  function L(k, ...) return ADDON:L(k, ...) end
  function Go(name, id) INST = { true, "party", name, id } Fire("PLAYER_ENTERING_WORLD") end
  function Out() INST = { false, "none", "World", 0 } Fire("PLAYER_ENTERING_WORLD") end
  function Kill(boss) Fire("ENCOUNTER_END", 1, boss, 1, 5, 1) end
  function Won(r, who)
    if who == PNAME then Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_YOU_WON, LOOTHISTORY_ID, ItemLink(r)))
    else Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, who, ItemLink(r))) end
  end
  function Drop(name, id, who) local r = StartRoll(name, { id = id }) Won(r, who or "Mira Wald") return r end
  function NewRun(name, id) Out() Advance(3 * 3600) Go(name, id) end
`;

// ---------------------------------------------------------------------------------------------------
// Q1
// ---------------------------------------------------------------------------------------------------
matrix("Q1: other loot addons are named with their state on the page General and in /fr status; nothing is switched", (env) => {
  env.login();
  env.run(`${PRE}
    local LA = ADDON.LootAddons
    CK("none loaded", LA:Text(), L("LOOTADDONS_NONE"))
    LOADED_ADDONS.ElvUI = true
    ElvUI = { { private = { general = { lootRoll = true } } } }
    LOADED_ADDONS.XLoot_Group = true
    local list = LA:List()
    CK("two found", #list, 2)
    CK("ElvUI with its own roll windows", list[1].name .. ":" .. list[1].state, "ElvUI:ROLLS")
    CK("XLoot", list[2].name, "XLoot")
    CK("ElvUI setting untouched", ElvUI[1].private.general.lootRoll, true)
    ElvUI[1].private.general.lootRoll = false
    CK("ElvUI rolls off", LA:List()[1].state, "IDLE")
    LOADED_ADDONS.FlareUI = true
    CK("FlareUI first", LA:List()[1].name, "FlareUI")
    CK("FlareUI idle", LA:List()[1].state, "FLARE_IDLE")
    Cfg().yieldRollsToFlareUI = true
    CK("FlareUI in charge", LA:List()[1].state, "FLARE_ON")
    -- the options page shows it and follows changes
    local C = ADDON.ConfigUI C:Open("general")
    local note
    for _, n in ipairs(C.notes) do if n.key == "CFG_LOOT_ADDONS" then note = n end end
    CK("note on the page General", note and note.cat, 1)
    CK("note text", note.fs._t:find(L("LOOTADDON_FLARE_ON"), 1, true) ~= nil, true)
    Cfg().yieldRollsToFlareUI = false
    C:Refresh()
    CK("note follows", note.fs._t:find(L("LOOTADDON_FLARE_IDLE"), 1, true) ~= nil, true)
    PRINTS = {}
    Slash("status")
    CK("status names ElvUI", Printed(L("LOOTADDONS_LINE", "ElvUI", L("LOOTADDON_IDLE"))), true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// Q2
// ---------------------------------------------------------------------------------------------------
matrix("Q2: the tour comes once after the first world entry (not in combat, not in an instance), three steps, ESC counts", (env) => {
  env.login();
  env.run(`${PRE}
    local T = ADDON.Tour
    CK("not at once", T.frame == nil or not T.frame:IsShown(), true)
    Advance(9)
    CK("after a few seconds", T.frame and T.frame:IsShown(), true)
    CK("step 1", T.frame.body._t, L("TOUR_1"))
    T.frame.next._s.OnClick(T.frame.next)
    CK("step 2", T.frame.body._t, L("TOUR_2"))
    T.frame.act._s.OnClick(T.frame.act)
    CK("step 2 opens the page General", ADDON.ConfigUI.frame:IsShown(), true)
    T.frame.next._s.OnClick(T.frame.next)
    CK("step 3, last button says done", T.frame.next._t, L("TOUR_DONE"))
    T.frame.next._s.OnClick(T.frame.next)
    CK("closed", T.frame:IsShown(), false)
    CK("seen", Cfg().tourDone, true)
    -- again by command, and ESC (hide) also marks it seen
    Cfg().tourDone = false
    Slash("intro")
    CK("again", T.frame:IsShown(), true)
    T.frame:Hide()
    CK("ESC marks it", Cfg().tourDone, true)
    CK("special frame for ESC", (function() for _, n in ipairs(UISpecialFrames) do if n == "ForeverRollTourFrame" then return true end end return false end)(), true)
    -- once per session: a second world entry starts nothing
    Cfg().tourDone = false
    Fire("PLAYER_ENTERING_WORLD") Advance(9)
    CK("no second auto start", T.frame:IsShown(), false)
  `);
  noFails(env);
});

matrix("Q2: no tour in combat or in an instance", (env) => {
  env.login();
  env.run(`${PRE}
    COMBAT = true
    Advance(9)
    CK("combat: none", ADDON.Tour.frame == nil or not ADDON.Tour.frame:IsShown(), true)
    CK("not marked", Cfg().tourDone, false)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// Q3
// ---------------------------------------------------------------------------------------------------
matrix("Q3: with LibDataBroker a data source shows the own session balance; without it nothing happens", (env) => {
  env.login();
  env.run(`${PRE}
    CK("no LDB: nothing", ADDON.Broker:Init(), false)
    OBJS = {}
    local ldb = { NewDataObject = function(self, name, t) OBJS[name] = t return t end }
    LibStub = function(name, silent) if name == "LibDataBroker-1.1" then return ldb end end
    Fire("PLAYER_ENTERING_WORLD")
    local o = OBJS.ForeverRoll
    CK("created", o ~= nil and o.type, "data source")
    CK("text", o.text, L("BROKER_TEXT", 0, 0))
    -- an own win counts in the badge and in the text
    PARTY = { party1 = "Mira Wald" } GROUP = 2 Fire("GROUP_ROSTER_UPDATE")
    local r = StartRoll("Ring", { id = 7001 })
    Won(r, PNAME)
    CK("text follows", o.text, L("BROKER_TEXT", 1, 0))
    o.OnClick(nil, "LeftButton")
    CK("left: history", ADDON.HistoryUI.frame:IsShown(), true)
    o.OnClick(nil, "RightButton")
    CK("right: options", ADDON.ConfigUI.frame:IsShown(), true)
    local lines = {}
    o.OnTooltipShow({ AddLine = function(_, t) lines[#lines + 1] = t end })
    CK("tooltip", lines[2], L("BROKER_TT_SESSION", 1, 0))
    CK("only one object", ADDON.Broker:Init(), true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// Q4
// ---------------------------------------------------------------------------------------------------
matrix("Q4: a recipe that is already known gets the Pass hint 'Already known'; other items are not scanned", (env) => {
  env.login();
  env.run(`${PRE}
    ITEM_SPELL_KNOWN = ITEM_SPELL_KNOWN or "Already known"
    SCANS = 0
    TIPLINES = {}
    C_TooltipInfo = { GetHyperlink = function(link)
      SCANS = SCANS + 1
      local id = tonumber(link:match("item:(%d+)"))
      local lines = { { leftText = "Name" } }
      for _, t in ipairs(TIPLINES[id] or {}) do lines[#lines + 1] = { leftText = t } end
      return { lines = lines }
    end }
    Cfg().passHints = true
    ITEMDATA[8401] = { loc = "", class = 9, sub = 1, ilvl = 30 } TIPLINES[8401] = { "Requires Tailoring", ITEM_SPELL_KNOWN }
    ITEMDATA[8402] = { loc = "", class = 9, sub = 1, ilvl = 30 } TIPLINES[8402] = { "Requires Tailoring" }
    ITEMDATA[8403] = { loc = "INVTYPE_CHEST", class = 4, sub = 2, ilvl = 60 }
    local known = StartRoll("Muster", { id = 8401 })
    CK("known recipe", Session(known).passReason, "KNOWN")
    CK("the card says so", CardOf(known).dejaText._t:find(L("PASSHINT_KNOWN"), 1, true) ~= nil, true)
    CK("unknown recipe: none", Session(StartRoll("Muster2", { id = 8402 })).passReason, nil)
    local before = SCANS
    CK("armor: none", Session(StartRoll("Brust", { id = 8403 })).passReason, nil)
    CK("armor is not scanned", SCANS, before)
    CK("cached", ADDON.ItemRules:IsKnown(ItemLink(known)), true)
    CK("no second scan", SCANS, before)
    CK("nothing rolled", ROLLED_N or 0, 0)
    -- Era without C_TooltipInfo: the scan tooltip path does not fail
    C_TooltipInfo = nil
    ITEMDATA[8404] = { loc = "", class = 9, sub = 1, ilvl = 30 }
    CK("fallback: no error", ADDON.ItemRules:IsKnown(Link(8404, "Muster3")), false)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// Q5
// ---------------------------------------------------------------------------------------------------
matrix("Q5: the wish list row says where the item dropped, how often it was seen and won", (env) => {
  env.login();
  env.run(`${PRE}
    PARTY = { party1 = "Mira Wald" } GROUP = 2 Fire("GROUP_ROSTER_UPDATE")
    for i = 1, 3 do
      if i == 1 then Go("Todesminen", 36) else NewRun("Todesminen", 36) end
      Kill("Edwin van Cleef")
      Drop("Grausamer Widerhaken", 5001, i == 3 and PNAME or "Mira Wald")
    end
    Out()
    ADDON.Wishlist:Toggle(Link(5001, "Grausamer Widerhaken"))
    ADDON.Wishlist:Toggle(Link(5002, "Nie gesehen"))
    CK("where", ADDON.Drops:WhereText(5001), L("WISH_WHERE", "Todesminen - Edwin van Cleef", 3, 1))
    CK("never seen", ADDON.Drops:WhereText(5002), L("WISH_NOT_SEEN"))
    local H = ADDON.HistoryUI H:Toggle()
    H.tabWish._s.OnClick(H.tabWish)
    local found = false
    for _, r in ipairs(H.leftRows) do
      if r:IsShown() and r.sub._t and r.sub._t:find(L("WISH_WHERE", "Todesminen - Edwin van Cleef", 3, 1), 1, true) then found = true end
    end
    CK("the wish tab shows it", found, true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// Q6
// ---------------------------------------------------------------------------------------------------
matrix("Q6: streamer mode shows other players as 'Player N' (cards, history, people); data and chat keep the names", (env) => {
  env.login();
  env.run(`${PRE}
    CK("off: real name", ADDON:FormatPlayerName("Mira Wald"), "Mira Wald")
    Cfg().streamerMode = true
    CK("on: numbered", ADDON:DisplayName("Mira Wald"), L("STREAMER_NAME", 1))
    CK("same person, same number", ADDON:DisplayName("Mira Wald"), L("STREAMER_NAME", 1))
    CK("next person", ADDON:DisplayName("Torben Stein"), L("STREAMER_NAME", 2))
    CK("own name stays", ADDON:DisplayName(PNAME), ADDON:StripRealm(PNAME))
    Cfg().showClassColors = false
    CK("FormatPlayerName follows", ADDON:FormatPlayerName("Torben Stein"), L("STREAMER_NAME", 2))
    PARTY = { party1 = "Mira Wald" } GROUP = 2 Fire("GROUP_ROSTER_UPDATE")
    Go("Todesminen", 36)
    local r = Drop("Ring", 7101, "Mira Wald")
    local c = CardOf(r)
    local shown = (c.subText._t or "") .. (c.participantsText and c.participantsText._t or "")
    CK("card hides the name", shown:find("Mira", 1, true), nil)
    CK("card shows the alias", shown:find(L("STREAMER_NAME", 1), 1, true) ~= nil, true)
    CK("saved data keeps it", ForeverRollDB.runs[#ForeverRollDB.runs].items[1].winner:find("Mira", 1, true) ~= nil, true)
    local res = ADDON.RollStageUI:ResultText(Session(r))
    CK("the chat result line keeps the real name", res ~= nil and res:find("Mira", 1, true) ~= nil, true)
    -- the option is on the page General, switching resets the numbering
    local c2 = OpenOption("streamerMode")
    CK("on page General", c2.cat, 1)
    Flip("streamerMode", false)
    CK("off again", ADDON:DisplayName("Mira Wald"), "Mira Wald")
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// Q7
// ---------------------------------------------------------------------------------------------------
matrix("Q7: gold collected in a run (without vendor, trade, mail) in the recap; /fr split divides", (env) => {
  env.login();
  env.run(`${PRE}
    MONEY = 10000
    GetMoney = function() return MONEY end
    Fire("PLAYER_ENTERING_WORLD")
    local run = {}
    ADDON.Recap.insideRun = run
    MONEY = MONEY + 2500 Fire("PLAYER_MONEY")
    Fire("MERCHANT_SHOW") MONEY = MONEY + 90000 Fire("PLAYER_MONEY") Fire("MERCHANT_CLOSED")
    Fire("TRADE_SHOW") MONEY = MONEY + 50000 Fire("PLAYER_MONEY") Fire("TRADE_CLOSED")
    MONEY = MONEY - 500 Fire("PLAYER_MONEY")
    MONEY = MONEY + 1500 Fire("PLAYER_MONEY")
    CK("only looted coins", run.moneyGained, 4000)
    ADDON.Recap.insideRun = nil
    MONEY = MONEY + 7000 Fire("PLAYER_MONEY")
    CK("outside a run: nothing", run.moneyGained, 4000)
    local lines = ADDON.Recap:Lines({ items = 2, gold = run.moneyGained })
    CK("recap line", lines[#lines], L("RECAP_GOLD", ADDON:FormatMoney(4000)))
    CK("no gold: no line", #ADDON.Recap:Lines({ items = 2 }), 1)
    -- split
    CK("parse", ADDON.Gold.Parse("412g 50s"), 4125000)
    CK("parse copper", ADDON.Gold.Parse("1000"), 1000)
    CK("parse bad", ADDON.Gold.Parse("abc"), nil)
    PRINTS = {}
    CK("split by 5", ADDON.Gold:Slash("412g 5"), 824000)
    CK("printed", Printed(L("SPLIT_RESULT", ADDON:FormatMoney(4120000), 5, ADDON:FormatMoney(824000))), true)
    GROUP = 4
    CK("default: group size", ADDON.Gold:Slash("100g"), 250000)
    PRINTS = {}
    Slash("split")
    CK("usage", Printed(L("SPLIT_USAGE")), true)
    CK("nothing posted", #SENT_LINES, 0)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// Q8
// ---------------------------------------------------------------------------------------------------
matrix("Q8: settings as text and back: checked first, applied on the second click, positions and broken texts rejected", (env) => {
  env.login();
  env.run(`${PRE}
    local S = ADDON.Share
    Cfg().theme = "LIGHT" Cfg().diceSkin = Cfg().diceSkin Cfg().soundEnabled = false Cfg().contextModes.RAID = "COMPACT"
    Cfg().stagePoint = { point = "TOP", x = 11, y = 22 }
    local text = S:Export()
    CK("prefix", text:sub(1, 4), "FR1:")
    CK("no positions", text:find("stagePoint", 1, true), nil)
    CK("sub keys", text:find("contextModes.RAID=sCOMPACT", 1, true) ~= nil, true)
    -- a friend with the defaults takes it over
    ADDON:ResetConfigToDefaults()
    CK("reset", Cfg().theme ~= "LIGHT", true)
    S:Show()
    S.frame.edit:SetText(text)
    CK("check first", S:CheckOrApply(), nil)
    CK("nothing applied yet", Cfg().theme ~= "LIGHT", true)
    CK("button says how many", S.frame.check._t, L("SHARE_APPLY", #S.pending.changes))
    local n = S:CheckOrApply()
    CK("applied", n >= 3, true)
    CK("theme", Cfg().theme, "LIGHT")
    CK("sound", Cfg().soundEnabled, false)
    CK("context", Cfg().contextModes.RAID, "COMPACT")
    CK("position not taken", Cfg().stagePoint == nil or Cfg().stagePoint.x ~= 11, true)
    -- the same text again: nothing to do
    S.frame.edit:SetText(text)
    S:CheckOrApply()
    CK("same: no pending", S.pending, nil)
    -- broken: checksum, wrong types, unknown keys
    local bad = text:gsub("theme=sLIGHT", "theme=sDARK")
    CK("checksum", S:Parse(bad), nil)
    local body = "theme=n5;soundEnabled=b1;nope=b1;stagePoint=sX"
    local function sum(s) local n = 0 for i = 1, #s do n = (n * 31 + s:byte(i)) % 65521 end return string.format("%04x", n) end
    local res = S:Parse("FR1:" .. body .. ":" .. sum(body))
    CK("wrong type, unknown key and position ignored", res.ignored, 3)
    CK("only the valid one", #res.changes == 1 and res.changes[1].key, "soundEnabled")
    CK("garbage", S:Parse("hello"), nil)
    -- the button on the page "History & data", the command
    ADDON.ConfigUI:Open()
    local b = Btn("BTN_SHARE")
    CK("button on page 8", b.cat, 8)
    S.frame:Hide()
    Slash("share")
    CK("command opens it", S.frame:IsShown(), true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// Q9
// ---------------------------------------------------------------------------------------------------
matrix("Q9: own wins are read out only when switched on, at most once every 2 seconds, never for others", (env) => {
  env.login();
  env.run(`${PRE}
    SPOKEN = {}
    C_VoiceChat = { SpeakText = function(voice, text, rate, volume, overlap) SPOKEN[#SPOKEN + 1] = { voice, text, rate, volume, overlap } end }
    C_TTSSettings = { GetVoiceOptionID = function() return 3 end, GetSpeechRate = function() return 1 end, GetSpeechVolume = function() return 80 end }
    PARTY = { party1 = "Mira Wald" } GROUP = 2 Fire("GROUP_ROSTER_UPDATE")
    Won(StartRoll("Ring", { id = 7201 }), PNAME)
    CK("off by default", #SPOKEN, 0)
    Cfg().speakWins = true
    Won(StartRoll("Kette", { id = 7202 }), PNAME)
    CK("spoken", #SPOKEN, 1)
    CK("text", SPOKEN[1][2], L("SPEAK_WIN", "Kette"))
    CK("game settings used", SPOKEN[1][1] == 3 and SPOKEN[1][3] == 1 and SPOKEN[1][4] == 80 and SPOKEN[1][5] == false, true)
    Won(StartRoll("Stab", { id = 7203 }), PNAME)
    CK("throttled", #SPOKEN, 1)
    Advance(3)
    Won(StartRoll("Mira-Ring", { id = 7204 }), "Mira Wald")
    CK("others: never", #SPOKEN, 1)
    Won(StartRoll("Helm", { id = 7205 }), PNAME)
    CK("later again", #SPOKEN, 2)
    C_VoiceChat = nil
    Advance(3)
    Won(StartRoll("Schild", { id = 7206 }), PNAME)
    CK("no TTS API: no error", #SPOKEN, 2)
    CK("option on the sound page", OpenOption("speakWins").cat, 7)
  `);
  noFails(env);
});
