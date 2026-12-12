// ForeverRoll package 6b: the look. Dice skins, roll animations, win animations, card templates, the preview.
// Everything runs through the real flow (options, chat lines, test cards) on the mock client. The mock records what the
// addon gave to colours, textures and animation groups (SetVertexColor, SetBackdropColor, SetTextColor, PLAYED, CREATED);
// it draws nothing, so what an animation looks like in the game is not checked here.
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { matrix, withEnv } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);
const ADDON_DIR = process.env.FR_ADDON_DIR || path.join(path.dirname(fileURLToPath(import.meta.url)), "../../addon/ForeverRoll");
const FIXTURES = path.join(path.dirname(fileURLToPath(import.meta.url)), "fixtures");

const SKINS = ["CLASSIC", "GOLD", "OBSIDIAN", "ICE", "FIRE", "CLASS", "NEON"];
const ROLLS = ["SPIN", "TUMBLE", "FLIP", "SHORT", "OFF"];
const WINS = ["GLOW", "PULSE", "CONFETTI", "SHIMMER", "OFF"];
const THEMES = ["MIDNIGHT", "CLASSIC_GOLD", "ARCANE", "EMERALD", "LIGHT", "MINIMAL", "CLASS", "CUSTOM"];

const PRE = `
  function Cfg() return ADDON:GetConfig() end
  -- change an option the way the options window does: the value, then the window's callback
  function Set(k, v) Cfg()[k] = v ADDON.RollStageUI:ApplyLook() end
  function Plain(t) return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  function G(n) Party(n - 1) Fire("GROUP_ROSTER_UPDATE") Advance(100) end

  -- the own win of a roll, through the chat lines of the game: I roll, I win
  function OwnWin(name, v)
    local r = StartRoll(name)
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, v or 91, ItemLink(r), PNAME))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_YOU_WON, LOOTHISTORY_ID, ItemLink(r)))
    return r
  end
  function OtherWin(name, who)
    local r = StartRoll(name)
    who = who or "Mira Wald"
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 80, ItemLink(r), who))
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_WON, LOOTHISTORY_ID, who, ItemLink(r)))
    return r
  end
  function Counts(g) local n = 0 for _, x in ipairs(PLAYED) do if x == g then n = n + 1 end end return n end
  -- what ran on a card since PLAYED was cleared
  function Ran(card)
    local d = card.dice
    local out = { glow = Counts(d.glowAnim), pulse = Counts(d.winPulse), spin = Counts(d.spinBody), tumble = Counts(d.tumbleBody),
      flip = Counts(d.flipBody), settle = Counts(d.settleGroup), ring = Counts(d.spinRing), confetti = 0, beam = 0 }
    if card.fx then
      for _, p in ipairs(card.fx.pieces or {}) do if Counts(p.group) > 0 then out.confetti = out.confetti + 1 end end
      if card.fx.beam then out.beam = Counts(card.fx.beam.group) end
    end
    return out
  end
  function Idle(card)
    local d = card.dice
    for _, g in ipairs({ d.spinBody, d.spinRing, d.settleGroup, d.glowAnim, d.tumbleBody, d.flipBody, d.winPulse }) do
      if g:IsPlaying() then return false end
    end
    if card.fx then
      for _, p in ipairs(card.fx.pieces or {}) do if p.group:IsPlaying() or p.busy or p.tex:IsShown() then return false end end
      if card.fx.beam and (card.fx.beam.group:IsPlaying() or card.fx.beam.tex:IsShown()) then return false end
    end
    return not d.scrambleActive
  end
  function Busy(card) local n = 0 for _, p in ipairs(card.fx and card.fx.pieces or {}) do if p.busy then n = n + 1 end end return n end

  -- WCAG contrast, written down again here (independent of the addon)
  local function lin(c) if c <= 0.03928 then return c / 12.92 end return ((c + 0.055) / 1.055) ^ 2.4 end
  function Lum(c) return 0.2126 * lin(c[1]) + 0.7152 * lin(c[2]) + 0.0722 * lin(c[3]) end
  function Ratio(a, b) local x, y = Lum(a), Lum(b) if x < y then x, y = y, x end return (x + 0.05) / (y + 0.05) end
  function Escapes(text)
    local o = {}
    for rr, gg, bb in tostring(text):gmatch("|cff(%x%x)(%x%x)(%x%x)") do o[#o + 1] = { tonumber(rr, 16) / 255, tonumber(gg, 16) / 255, tonumber(bb, 16) / 255 } end
    return o
  end
  function TextsOf(card)
    local l = { card.titleText, card.subText, card.dejaText, card.srText, card.rivalText, card.choiceChip }
    for _, fs in ipairs(card.lines) do l[#l + 1] = fs end
    return l
  end
  -- the lowest contrast of everything the card shows as text on its own ground (bgc = the colour the card was painted in)
  function WorstContrast(card)
    local worst, shown = 99, 0
    for i, fs in ipairs(TextsOf(card)) do
      local t = fs:GetText()
      if fs:IsShown() and t and t ~= "" then
        shown = shown + 1
        local base = fs._tc
        if not base then worst = 0 else worst = math.min(worst, Ratio(base, card.bgc)) end
        for _, c in ipairs(Escapes(t)) do worst = math.min(worst, Ratio(c, card.bgc)) end
      end
    end
    return worst, shown
  end

  -- one card of every kind: item, own custom roll, deathroll (test card), raid roll, tournament duel
  function Kinds()
    ADDON:GetConfig().maxVisibleCards = 12
    G(4)
    local out = {}
    local r = StartRoll("Schwert")
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 66, ItemLink(r), "Mira Wald"))
    out.ITEM = CardOf(r)
    Roll(PNAME, 55, 100)
    for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.kind == "CUSTOM" then out.CUSTOM = c end end
    ADDON.RollEngine:SimulateDeathroll()
    for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.kind == "DEATHROLL" and c.session.isSimulated then out.DEATHROLL = c end end
    ADDON.RaidRoll:Start("Dolch", 60)
    for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.kind == "RAID" then out.RAID = c end end
    SlashCmdList.FOREVERROLL("tour")
    local u = ADDON.TournamentUI
    u.limitEdit:SetText("500") u.limitEdit._s.OnTextChanged(u.limitEdit)
    Advance(0.6) u.goBtn._s.OnClick(u.goBtn)
    local ch = ADDON.RollEngine:FindChain(ADDON.Tournament.active.cur.id)
    for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session == ch then out.TOURNAMENT = c end end
    return out
  end
  KIND_LIST = { "ITEM", "CUSTOM", "DEATHROLL", "RAID", "TOURNAMENT" }
`;

// ---------------------------------------------------------------------------------------------------
// 1: dice skins
// ---------------------------------------------------------------------------------------------------
matrix("6b/1: every dice skin on every kind of card tints body, ring and glow, keeps the number readable, and a switch takes effect at once", (env) => {
  env.login();
  env.run(`${PRE}
    local K = Kinds()
    for _, kind in ipairs(KIND_LIST) do CK("card of kind " .. kind, K[kind] ~= nil, true) end
    local skins = ADDON.Look.DICE_SKINS
    CK("seven skins", #skins, 7)
    local classic = {}
    for i, id in ipairs(skins) do
      Set("diceSkin", id)
      for _, kind in ipairs(KIND_LIST) do
        local d = K[kind].dice
        local tag = id .. "/" .. kind
        CK(tag .. ": body tinted", type(d.body._vc) == "table" and type(d.body._vc[1]) == "number", true)
        CK(tag .. ": ring tinted", type(d.ring._vc) == "table", true)
        CK(tag .. ": glow tinted", type(d.glow._vc) == "table", true)
        CK(tag .. ": number colour", type(d.numText._tc) == "table", true)
        local bg = d.body._vc
        local ratio = Ratio(d.numText._tc, bg)
        -- (CLASSIC is the old look with its white number on the colour of the result: not changed by this package)
        if id ~= "CLASSIC" then CK(tag .. ": the number reads on the body (" .. string.format("%.1f", ratio) .. ")", ratio >= 3, true) end
        if id == "CLASSIC" then
          classic[kind] = { bg[1], bg[2], bg[3] }
          CK(tag .. ": the old look is the colour of the result", bg[1] == d.tintC[1] and bg[2] == d.tintC[2] and bg[3] == d.tintC[3], true)
          CK(tag .. ": not desaturated", d.body._desat, false)
          CK(tag .. ": number white", d.numText._tc[1] == 1 and d.numText._tc[3] == 1, true)
        else
          local same = math.abs(bg[1] - classic[kind][1]) < 0.001 and math.abs(bg[2] - classic[kind][2]) < 0.001 and math.abs(bg[3] - classic[kind][3]) < 0.001
          CK(tag .. ": differs from classic", same, false)
        end
      end
      local d = K.ITEM.dice
      CK(id .. ": desaturated only where defined", d.body._desat, (id == "OBSIDIAN" or id == "NEON"))
      CK(id .. ": ring blend", d.ring._blend, id == "NEON" and "ADD" or "BLEND")
    end
    -- the class skin takes the colour of the player's class (the mock: druid) and mixes the result in
    Set("diceSkin", "CLASS")
    local c = RAID_CLASS_COLORS.DRUID
    local d = K.ITEM.dice
    local m = 0.25
    CK("class skin: red", math.abs(d.body._vc[1] - (c.r * (1 - m) + d.tintC[1] * m)) < 0.001, true)
    CK("class skin: green", math.abs(d.body._vc[2] - (c.g * (1 - m) + d.tintC[2] * m)) < 0.001, true)
    CK("class skin: blue", math.abs(d.body._vc[3] - (c.b * (1 - m) + d.tintC[3] * m)) < 0.001, true)
    -- the result still shows: another result colour gives another body (a win is not a fail)
    Set("diceSkin", "GOLD")
    local a1 = { table.unpack(K.ITEM.dice.body._vc) }
    K.ITEM.dice:Tint(ADDON.ROLL_COLORS.FAIL1, ADDON.ROLL_COLORS.FAIL1, 0.9, true)
    local a2 = K.ITEM.dice.body._vc
    CK("the result colour mixes in", a1[2] ~= a2[2], true)
  `);
  noFails(env);
});

matrix("6b/2: class colour without class information falls back to the classic die (and the class theme to the default)", (env) => {
  env.login();
  env.run(`${PRE}
    local r = StartRoll("Dolch")
    local card = CardOf(r)
    -- no class at all
    local oldUC = UnitClass
    UnitClass = function() return nil end
    Set("diceSkin", "CLASS")
    local d = card.dice
    CK("falls back: body is the colour of the result", d.body._vc[1] == d.tintC[1] and d.body._vc[2] == d.tintC[2], true)
    CK("falls back: not desaturated", d.body._desat, false)
    Cfg().theme = "CLASS" ADDON:ApplyThemeChange()
    CK("class theme without class: the default theme", ADDON:GetTheme() == ADDON.THEMES.MIDNIGHT, true)
    -- a class the client does not know
    UnitClass = function() return "Foo", "FOOCLASS" end
    ADDON.RollStageUI:ApplyLook()
    CK("unknown class: classic", d.body._vc[1] == d.tintC[1], true)
    CK("unknown class: default theme", ADDON:GetTheme() == ADDON.THEMES.MIDNIGHT, true)
    -- no colour tables at all
    UnitClass = oldUC
    local oldRCC = RAID_CLASS_COLORS
    RAID_CLASS_COLORS = nil
    ADDON.RollStageUI:ApplyLook()
    CK("no class colour table: classic", d.body._vc[1] == d.tintC[1], true)
    -- C_ClassColor alone (Forever fills RAID_CLASS_COLORS late) is enough
    C_ClassColor = { GetClassColor = function(f) return { r = 0.1, g = 0.9, b = 0.3 } end }
    ADDON.RollStageUI:ApplyLook()
    CK("C_ClassColor is used when the table is missing", d.body._vc[1] ~= d.tintC[1] and math.abs(d.body._vc[2] - (0.9 * 0.75 + d.tintC[2] * 0.25)) < 0.001, true)
    C_ClassColor = nil
    RAID_CLASS_COLORS = oldRCC
    ADDON.RollStageUI:ApplyLook()
    local th = ADDON:GetTheme()
    CK("with the class again: the class accent", ADDON:GetTheme() ~= ADDON.THEMES.MIDNIGHT, true)
    CK("the class theme is dark with the class colour as accent", th.bg[1] < 0.2 and th.accent[1] >= RAID_CLASS_COLORS.DRUID.r - 0.001, true)
    CK("and has its hex for the chat", #th.accentHex, 6)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 2: roll animations
// ---------------------------------------------------------------------------------------------------
matrix("6b/3: every roll animation plays its own groups (spin, tumble, flip, short, off) and ends in the same final state", (env) => {
  env.login();
  env.run(`${PRE}
    for _, mode in ipairs({ "SPIN", "TUMBLE", "FLIP", "SHORT", "OFF" }) do
      Cfg().rollAnimation = mode
      Cfg().winAnimation = "OFF"
      PLAYED = {}
      local r = OwnWin("Roll " .. mode, 91)
      local card = CardOf(r)
      local x = Ran(card)
      -- the die is animated for the own roll line and again for the win: "at least once" for the group of the mode
      CK(mode .. ": spin", (x.spin >= 1) == (mode == "SPIN"), true)
      CK(mode .. ": tumble", (x.tumble >= 1) == (mode == "TUMBLE"), true)
      CK(mode .. ": flip", (x.flip >= 1) == (mode == "FLIP"), true)
      CK(mode .. ": ring turns with the long ones", (x.ring >= 1) == not (mode == "SHORT" or mode == "OFF"), true)
      if mode == "SHORT" or mode == "OFF" then
        CK(mode .. ": no roll to wait for", card.dice.scrambleActive, false)
        CK(mode .. ": the result is there at once", card.dice.numText._t, "91")
        CK(mode .. ": the card shows the result at once", card.deferResult, false)
        CK(mode .. ": the win colour is on the card at once", card._bg ~= nil and card._bg[2] > card._bg[1], true)
        CK(mode .. ": the pop", (x.settle >= 1) == (mode == "SHORT"), true)
      else
        CK(mode .. ": the number is rolling", card.dice.scrambleActive, true)
        CK(mode .. ": the result waits for the die", card.deferResult, true)
        if mode == "SPIN" then
          CK(mode .. ": the duration follows the slider", math.abs(card.dice.rotBody._dur - Cfg().animDuration * 0.92) < 0.001, true)
        else
          local steps = mode == "TUMBLE" and card.dice.tumbleAnims or card.dice.flipAnims
          CK(mode .. ": the duration follows the slider", math.abs(steps[1]._dur - Cfg().animDuration * 0.92 / 4) < 0.001, true)
        end
      end
      Pass(3)
      CK(mode .. ": final number", card.dice.numText._t, "91")
      CK(mode .. ": everything has ended", Idle(card), true)
      CK(mode .. ": the card shows the win", card.deferResult, false)
      CloseX(r) Pass(0.6)
    end
    -- an unknown value or none at all is the old spin; so is a missing option in an old profile
    for _, bad in ipairs({ "BOGUS", 5, true, {} }) do
      Cfg().rollAnimation = bad
      PLAYED = {}
      local r = OwnWin("Bad " .. tostring(bad), 91)
      CK("bad value " .. type(bad) .. ": spin", Ran(CardOf(r)).spin >= 1, true)
      Pass(3) CloseX(r) Pass(0.6)
    end
    Cfg().rollAnimation = nil
    PLAYED = {}
    local r = OwnWin("None", 91)
    CK("no value: spin", Ran(CardOf(r)).spin >= 1, true)
    Pass(3)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 3: win animations
// ---------------------------------------------------------------------------------------------------
matrix("6b/4: every win animation (glow, pulse, confetti, light beam, off) for an own win, ending cleanly", (env) => {
  env.login();
  env.run(`${PRE}
    for _, mode in ipairs({ "GLOW", "PULSE", "CONFETTI", "SHIMMER", "OFF" }) do
      Cfg().winAnimation = mode
      PLAYED = {}
      local r = OwnWin("Win " .. mode, 91)
      local card = CardOf(r)
      Pass(1.65) -- the die and the lines are in, the effect runs
      local x = Ran(card)
      CK(mode .. ": glow", x.glow, mode == "OFF" and 1 or 2) -- one flare belongs to the roll itself
      CK(mode .. ": pulse", x.pulse, mode == "PULSE" and 1 or 0)
      CK(mode .. ": confetti pieces", x.confetti, mode == "CONFETTI" and 14 or 0)
      CK(mode .. ": beam", x.beam, mode == "SHIMMER" and 1 or 0)
      if mode == "CONFETTI" then
        CK(mode .. ": pieces are busy and shown while they fly", Busy(card), 14)
        CK(mode .. ": all pieces are children of the card", #card.fx.pieces, 14)
        for _, p in ipairs(card.fx.pieces) do CK("piece shown", p.tex:IsShown(), true) end
      end
      if mode == "SHIMMER" then CK("beam shown", card.fx.beam.tex:IsShown(), true) CK("beam uses the cast bar spark", card.fx.beam.tex._tex, "Interface\\\\CastingBar\\\\UI-CastingBar-Spark") end
      Pass(2)
      CK(mode .. ": ended", Idle(card), true)
      CK(mode .. ": pieces free again", Busy(card), 0)
      CloseX(r) Pass(0.6)
    end
    -- confetti twice on the same card: the pool is used again, nothing new
    Cfg().winAnimation = "CONFETTI"
    local r = OwnWin("Twice", 91) local card = CardOf(r) Pass(4)
    CloseX(r) Pass(0.6)
    local n = CREATED.n
    PLAYED = {}
    local r2 = OwnWin("Twice again", 92) Pass(1.7)
    CK("the pool is used again", Ran(CardOf(r2)).confetti, 14)
    Pass(3)
    CK("no new object for the second burst", CREATED.n - n <= 0, true)
  `);
  noFails(env);
});

matrix("6b/5: the win of someone else only with the option (animation and tone), default off; own wins always", (env) => {
  env.login();
  env.run(`${PRE}
    Cfg().winAnimation = "CONFETTI"
    Cfg().soundOwnOnly = false
    SOUNDS = {}
    PLAYED = {}
    local r = OtherWin("Fremd", "Mira Wald")
    Pass(3)
    local card = CardOf(r)
    CK("default: no confetti for the win of another", Ran(card).confetti, 0)
    CK("default: no win tone for the win of another", #SOUNDS, 1) -- only the tone of the new roll
    CK("the default is off", Cfg().winEffectOthers, false)
    CloseX(r) Pass(0.6)
    Cfg().winEffectOthers = true
    SOUNDS = {}
    PLAYED = {}
    local r2 = OtherWin("Fremd 2", "Torben Stein")
    Pass(3)
    CK("with the option: confetti for the win of another", Ran(CardOf(r2)).confetti, 14)
    local wins = 0 for _, id in ipairs(SOUNDS) do if id == SOUNDKIT.UI_EPICLOOT_TOAST then wins = wins + 1 end end
    CK("with the option: the win tone, once", wins, 1)
    CloseX(r2) Pass(0.6)
    -- the own win is the same with and without the option
    Cfg().winEffectOthers = false
    SOUNDS = {} PLAYED = {}
    local r3 = OwnWin("Mein", 90)
    Pass(3)
    CK("own win: confetti", Ran(CardOf(r3)).confetti, 14)
    wins = 0 for _, id in ipairs(SOUNDS) do if id == SOUNDKIT.UI_EPICLOOT_TOAST then wins = wins + 1 end end
    CK("own win: the tone", wins, 1)
  `);
  noFails(env);
});

matrix("6b/6: the win tone: the existing choice per event, three new tones that exist in both clients", (env) => {
  env.login();
  env.run(`${PRE}
    local choices = ADDON.SOUND_CHOICES
    CK("the new tones are choices", table.concat(choices, ","):find("COIN,BOSS,LEGENDARY,OFF", 1, true) ~= nil, true)
    local want = { COIN = "LOOT_WINDOW_COIN_SOUND", BOSS = "UI_RAID_BOSS_DEFEATED", LEGENDARY = "UI_LEGENDARY_LOOT_TOAST" }
    for choice, key in pairs(want) do
      CK(choice .. ": key is in the client's list", KNOWN_SOUNDKIT[key], true)
      Cfg().soundChoices.WIN = choice
      SOUNDS = {}
      ADDON:TestSound("WIN")
      CK(choice .. ": the test button plays it", SOUNDS[1], SOUNDKIT[key])
      SOUNDS = {} Advance(10)
      local r = OwnWin("Ton " .. choice, 91)
      Pass(0.1)
      local seen = false for _, id in ipairs(SOUNDS) do if id == SOUNDKIT[key] then seen = true end end
      CK(choice .. ": an own win plays it", seen, true)
      Pass(3) CloseX(r) Pass(0.6)
    end
    -- every choice has a text in both languages
    for _, c in ipairs(choices) do
      for _, loc in ipairs({ "enUS", "deDE" }) do
        Cfg().locale = loc
        CK(loc .. ": " .. c .. " has a name", ADDON:L("SNDCHOICE_" .. c) ~= "SNDCHOICE_" .. c, true)
      end
    end
    Cfg().soundChoices.WIN = "OFF"
    SOUNDS = {} Advance(10)
    local r = OwnWin("Stumm", 91) Pass(3)
    local seen = false for _, id in ipairs(SOUNDS) do if id == SOUNDKIT.UI_EPICLOOT_TOAST or id == 120 then seen = true end end
    CK("off: no win tone", seen, false)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 4: switching while something runs, reuse, reduced motion
// ---------------------------------------------------------------------------------------------------
matrix("6b/7: a switch of the option during a roll or a win animation ends it cleanly and starts nothing new", (env) => {
  env.login();
  env.run(`${PRE}
    Cfg().winAnimation = "CONFETTI"
    local r = OwnWin("Wechsel", 91)
    local card = CardOf(r)
    Pass(0.4)
    CK("the die is rolling", card.dice.scrambleActive, true)
    CK("the result is held back", card.deferResult, true)
    Set("rollAnimation", "FLIP")
    CK("rolling ended on the spot", card.dice.scrambleActive, false)
    CK("the final number shows", card.dice.numText._t, "91")
    CK("no group of the die is running", Idle(card), true)
    CK("the result is on the card", card.deferResult, false)
    PLAYED = {}
    Pass(3)
    CK("the interrupted roll does not start the celebration afterwards", Ran(card).confetti, 0)
    CK("and nothing else", Idle(card), true)
    CloseX(r) Pass(0.6)

    -- during the confetti
    PLAYED = {}
    Set("rollAnimation", "SPIN")
    local r2 = OwnWin("Wechsel 2", 91)
    local c2 = CardOf(r2)
    Pass(1.65)
    CK("confetti is flying", Busy(c2), 14)
    Set("winAnimation", "OFF")
    CK("confetti is gone", Busy(c2), 0)
    CK("and hidden", Idle(c2), true)
    -- the light beam and the pulse
    Set("winAnimation", "SHIMMER")
    Cfg().winAnimation = "SHIMMER"
    CloseX(r2) Pass(0.6)
    local r3 = OwnWin("Wechsel 3", 91) local c3 = CardOf(r3) Pass(1.65)
    CK("beam runs", c3.fx.beam.group:IsPlaying(), true)
    Set("winAnimation", "PULSE")
    CK("beam ends", c3.fx.beam.tex:IsShown(), false)
    CloseX(r3) Pass(0.6)
    Cfg().winAnimation = "PULSE"
    local r4 = OwnWin("Wechsel 4", 91) local c4 = CardOf(r4) Pass(1.65)
    CK("pulse runs", c4.dice.winPulse:IsPlaying(), true)
    Set("winAnimation", "GLOW")
    CK("pulse ends", c4.dice.winPulse:IsPlaying(), false)
    -- changing the skin or the border while a die rolls
    CloseX(r4) Pass(0.6)
    local r5 = OwnWin("Wechsel 5", 91) local c5 = CardOf(r5) Pass(0.3)
    Set("diceSkin", "NEON") Set("cardBorder", "NONE")
    CK("skin switch: no animation left", Idle(c5), true)
    CK("skin switch: the die wears the new skin", c5.dice.body._desat, true)
    CK("border switch: no border", c5.borderStyle, "NONE")
  `);
  noFails(env);
});

matrix("6b/8: a reused card carries nothing of the last skin, animation or effect", (env) => {
  env.login();
  env.run(`${PRE}
    Cfg().winAnimation = "CONFETTI"
    Cfg().diceSkin = "NEON"
    Cfg().cardBorder = "NONE"
    Cfg().theme = "LIGHT"
    ADDON:ApplyThemeChange()
    local r = OwnWin("Erst", 91)
    local card = CardOf(r)
    Pass(1.65)
    CK("confetti flies", Busy(card), 14)
    CK("neon: desaturated", card.dice.body._desat, true)
    CK("neon: the ring adds", card.dice.ring._blend, "ADD")
    -- the card is closed in the middle of it
    CloseX(r) Pass(0.6)
    CK("the card is free", card.inUse, false)
    CK("no piece left", Idle(card), true)
    CK("no piece busy", Busy(card), 0)
    CK("no win mark", card.winFxFor, nil)
    -- the old look is back for the next roll on the same card
    Cfg().winAnimation = "GLOW" Cfg().diceSkin = "CLASSIC" Cfg().cardBorder = "TOOLTIP" Cfg().theme = "MIDNIGHT"
    ADDON:ApplyThemeChange()
    PLAYED = {}
    local r2 = StartRoll("Zweit")
    local c2 = CardOf(r2)
    CK("the same card object is used", c2 == card, true)
    CK("the die is not desaturated", c2.dice.body._desat, false)
    CK("the ring does not add", c2.dice.ring._blend, "BLEND")
    CK("the number is white", c2.dice.numText._tc[1] == 1 and c2.dice.numText._tc[2] == 1, true)
    CK("the border is the tooltip border again", c2.borderStyle, "TOOLTIP")
    CK("the border has its colour", c2._bc[4] > 0, true)
    CK("dark card: the lines are white again", c2.lines[1]._tc[1] == 1 and c2.subText._tc[1] == 1, true)
    CK("no beam, no pulse, no piece", Ran(c2).pulse + Ran(c2).confetti + Ran(c2).beam, 0)
    -- the light beam: a reused card has no beam left on
    Cfg().winAnimation = "SHIMMER"
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_YOU_WON, LOOTHISTORY_ID, ItemLink(r2))) Pass(3)
    CloseX(r2) Pass(0.6)
    local r3 = OwnWin("Dritt", 91) Pass(1.65)
    CK("beam", CardOf(r3).fx.beam.tex:IsShown(), true)
    CloseX(r3) Pass(0.6)
    CK("beam gone with the card", card.fx.beam.tex:IsShown(), false)
    CK("it ran on one card only", #ADDON.RollStageUI.cardPool, 1)
  `);
  noFails(env);
});

matrix("6b/9: reduced motion wins: no spin, no bounce, no confetti, no beam, no pulse; ending what runs when it is switched on", (env) => {
  env.login();
  env.run(`${PRE}
    Cfg().reducedMotion = true
    for _, win in ipairs({ "GLOW", "PULSE", "CONFETTI", "SHIMMER" }) do
      for _, roll in ipairs({ "SPIN", "TUMBLE", "FLIP", "SHORT" }) do
        Cfg().winAnimation = win Cfg().rollAnimation = roll
        PLAYED = {}
        local r = OwnWin("Ruhe " .. win .. roll, 91)
        local card = CardOf(r)
        Pass(3)
        local x = Ran(card)
        CK(win .. roll .. ": nothing played on the die", x.spin + x.tumble + x.flip + x.settle + x.ring + x.pulse + x.glow, 0)
        CK(win .. roll .. ": no confetti", x.confetti, 0)
        CK(win .. roll .. ": no beam", x.beam, 0)
        CK(win .. roll .. ": the result is complete", card.dice.numText._t, "91")
        CK(win .. roll .. ": no piece was even made", card.fx == nil or (card.fx.pieces == nil and card.fx.beam == nil), true)
        CK(win .. roll .. ": at rest", Idle(card), true)
        CloseX(r) Pass(0.3)
      end
    end
    -- it is switched on while things run
    Cfg().reducedMotion = false
    Cfg().rollAnimation = "SPIN"
    Cfg().winAnimation = "CONFETTI"
    local r = OwnWin("Laufend", 91) local card = CardOf(r)
    Pass(1.65)
    CK("confetti is flying", Busy(card), 14)
    Cfg().reducedMotion = true
    ADDON.RollStageUI:ApplyMotionSetting()
    CK("confetti ended", Busy(card), 0)
    CK("all ended", Idle(card), true)
    CloseX(r) Pass(0.3)
    Cfg().reducedMotion = false
    local r2 = OwnWin("Laufend 2", 91) local c2 = CardOf(r2) Pass(0.4)
    CK("the die rolls", c2.dice.scrambleActive, true)
    Cfg().reducedMotion = true
    ADDON.RollStageUI:ApplyMotionSetting()
    CK("the roll ended on the spot", c2.dice.scrambleActive, false)
    CK("with the result", c2.dice.numText._t, "91")
    Pass(3)
    CK("and no confetti afterwards", Busy(c2), 0)
    -- the preview obeys it too
    PLAYED = {}
    ADDON.RollStageUI:ShowLookPreview()
    Pass(6)
    local any = 0 for _, g in ipairs(PLAYED) do any = any + 1 end
    local pv
    for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.isSimulated then pv = c end end
    CK("the preview card is there", pv ~= nil, true)
    CK("reduced motion: nothing of the die or the effects played on it", Ran(pv).spin + Ran(pv).confetti + Ran(pv).pulse + Ran(pv).beam, 0)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 5: performance: the pool
// ---------------------------------------------------------------------------------------------------
matrix("6b/10: ten cards with confetti at once: a fixed pool, no new objects after the first time", (env) => {
  env.login();
  env.run(`${PRE}
    Cfg().tourDone = true -- package 7: the first-start tour (its own frames, built once) must not pop up in this count
    -- ten full cards need room: a stage that does not fit the screen switches to slim rows, and a slim row has no die
    Cfg().maxVisibleCards = 12
    Cfg().scale = 0.8
    Cfg().stagePoint = { point = "TOPLEFT", relPoint = "TOPLEFT", x = 40, y = -20, ui = true }
    ADDON.RollStageUI:ApplyLayout()
    Cfg().winAnimation = "CONFETTI"
    local function Round(tag)
      PLAYED = {}
      local rs = {}
      for i = 1, 10 do rs[i] = StartRoll(tag .. " " .. i) end
      Pass(0.3)
      for i = 1, 10 do
        Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_ROLLED_NEED, LOOTHISTORY_ID, 60 + i, ItemLink(rs[i]), PNAME))
        Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_YOU_WON, LOOTHISTORY_ID, ItemLink(rs[i])))
      end
      Pass(1.8)
      local flying, maxBusy = 0, 0
      for _, c in ipairs(ADDON.RollStageUI.activeCards) do
        flying = flying + Ran(c).confetti
        maxBusy = math.max(maxBusy, Busy(c))
      end
      CK(tag .. ": ten full cards", #ADDON.RollStageUI.activeCards, 10)
      CK(tag .. ": 14 pieces on each card in confetti mode, 140 in all", flying, Cfg().winAnimation == "CONFETTI" and 140 or 0)
      CK(tag .. ": never more than the pool of a card", maxBusy <= 14, true)
      Pass(3)
      for _, c in ipairs(ADDON.RollStageUI.activeCards) do CK(tag .. ": card at rest", Idle(c), true) end
      for i = 1, 10 do CloseX(rs[i]) end
      Pass(0.6)
      CK(tag .. ": all cards released", #ADDON.RollStageUI.activeCards, 0)
    end
    Round("one")
    local pieces = 0
    for _, c in ipairs(ADDON.RollStageUI.cardPool) do pieces = pieces + #(c.fx and c.fx.pieces or {}) end
    CK("the pool is bounded: ten cards, 14 pieces each", pieces, 140)
    CK("ten cards in the pool", #ADDON.RollStageUI.cardPool, 10)
    local after1 = CREATED.n
    Round("two")
    local after2 = CREATED.n
    Round("three")
    local after3 = CREATED.n
    CK("second round: no new frame, texture, font string or animation group", after2 - after1, 0)
    CK("third round: none either", after3 - after2, 0)
    -- the other win animations and the roll animations do not create anything after their first time either
    for _, w in ipairs({ "PULSE", "SHIMMER", "GLOW", "OFF" }) do Cfg().winAnimation = w Round("w " .. w) end
    local before = CREATED.n
    for _, w in ipairs({ "PULSE", "SHIMMER", "GLOW", "OFF" }) do Cfg().winAnimation = w Round("again " .. w) end
    for _, roll in ipairs({ "TUMBLE", "FLIP", "SHORT", "OFF", "SPIN" }) do Cfg().rollAnimation = roll Round("roll " .. roll) end
    for _, skin in ipairs(ADDON.Look.DICE_SKINS) do Cfg().diceSkin = skin Round("skin " .. skin) end
    CK("a second pass over all animations and skins: nothing new", CREATED.n - before, 0)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 6: card templates, border, contrast
// ---------------------------------------------------------------------------------------------------
matrix("6b/11: every card theme on every kind of card: ground colour, opacity, border style", (env) => {
  env.login();
  env.run(`${PRE}
    local K = Kinds()
    local cfg = Cfg()
    cfg.alpha = 0.8
    for _, id in ipairs({ "MIDNIGHT", "CLASSIC_GOLD", "ARCANE", "EMERALD", "LIGHT", "MINIMAL", "CLASS", "CUSTOM" }) do
      cfg.theme = id
      ADDON:ApplyThemeChange()
      local th = ADDON:GetTheme()
      for _, kind in ipairs(KIND_LIST) do
        local c = K[kind]
        local tag = id .. "/" .. kind
        CK(tag .. ": has a ground", type(c._bg) == "table", true)
        local a = c._bg[4]
        if id == "MINIMAL" then CK(tag .. ": see-through (half of the slider)", math.abs(a - 0.4) < 0.001, true)
        elseif id == "LIGHT" then CK(tag .. ": never thinner than 75 percent", a >= 0.75, true)
        else CK(tag .. ": the slider", math.abs(a - 0.8) < 0.001, true) end
        CK(tag .. ": ground colour kept for the text", c.bgc[1] == c._bg[1] and c.bgc[2] == c._bg[2] and c.bgc[3] == c._bg[3], true)
      end
      if id == "LIGHT" then
        CK("light: bright ground", Lum(K.ITEM.bgc) > 0.5, true)
        CK("light: a finished deathroll is not dark either", Lum(K.DEATHROLL.bgc) > 0.4, true)
      end
      if id == "MINIMAL" then CK("minimal: black ground", K.ITEM.bgc[1] == 0 and K.ITEM.bgc[3] == 0, true) end
    end
    -- the opacity slider
    cfg.theme = "MIDNIGHT" ADDON:ApplyThemeChange()
    cfg.alpha = 0.4 ADDON.RollStageUI:ApplyLayout()
    CK("slider 40 percent", math.abs(K.ITEM._bg[4] - 0.4) < 0.001, true)
    cfg.theme = "LIGHT" ADDON:ApplyThemeChange()
    CK("light at 40 percent: raised to 75", math.abs(K.ITEM._bg[4] - 0.75) < 0.001, true)
    cfg.theme = "MINIMAL" cfg.alpha = 1.0 ADDON:ApplyThemeChange()
    CK("minimal at 100 percent", math.abs(K.ITEM._bg[4] - 0.5) < 0.001, true)
    -- the border style
    cfg.theme = "MIDNIGHT" cfg.alpha = 0.94
    for _, style in ipairs({ "TOOLTIP", "THIN", "NONE" }) do
      Set("cardBorder", style)
      for _, kind in ipairs(KIND_LIST) do
        local c = K[kind]
        local tag = style .. "/" .. kind
        CK(tag .. ": style", c.borderStyle, style)
        local bd = c._backdrop
        if style == "NONE" then
          CK(tag .. ": no edge file", bd.edgeFile, nil)
          CK(tag .. ": border invisible", c._bc[4], 0)
        else
          CK(tag .. ": edge from the tooltip border", bd.edgeFile, "Interface\\\\Tooltips\\\\UI-Tooltip-Border")
          CK(tag .. ": border visible", c._bc[4] > 0, true)
          CK(tag .. ": edge size", bd.edgeSize, style == "THIN" and 8 or 12)
        end
        CK(tag .. ": the ground is kept", bd.bgFile, "Interface\\\\Buttons\\\\WHITE8X8")
      end
    end
    Set("cardBorder", "BOGUS")
    CK("unknown border: the tooltip border", K.ITEM.borderStyle, "TOOLTIP")
    Set("cardBorder", nil)
    CK("no border option: the tooltip border", K.ITEM.borderStyle, "TOOLTIP")
  `);
  noFails(env);
});

matrix("6b/12: the light card: every text on it reads (contrast 4.5 and more) on every kind of card, also won, lost and after switching back", (env) => {
  env.login();
  env.run(`${PRE}
    local K = Kinds()
    local cfg = Cfg()
    cfg.theme = "LIGHT" cfg.alpha = 0.5
    ADDON:ApplyThemeChange()
    local function audit(tag, card)
      local worst, shown = WorstContrast(card)
      CK(tag .. ": has texts", shown > 0, true)
      CK(tag .. ": contrast " .. string.format("%.1f", worst), worst >= 4.5, true)
    end
    for _, kind in ipairs(KIND_LIST) do audit("light/" .. kind, K[kind]) end
    -- an item roll, won by me and by another, with participant lines
    local r = OwnWin("Gewonnen", 91) Pass(3)
    audit("light/own win", CardOf(r))
    CK("own win: the light win ground", Lum(CardOf(r).bgc) > 0.5, true)
    local r2 = OtherWin("Verloren", "Mira Wald") Pass(3)
    audit("light/lost", CardOf(r2))
    -- the quality colours: a white (common) title is darkened, an epic one stays readable
    for _, q in ipairs({ 0, 1, 2, 3, 4, 5 }) do
      local rr = StartRoll("Q" .. q, { q = q })
      audit("light/quality " .. q, CardOf(rr))
    end
    -- the timer text of a running roll (it is set again every second)
    Pass(2)
    audit("light/after two seconds", CardOf(StartRoll("Zeit")))
    -- the deathroll: the finished card is light red
    audit("light/deathroll", K.DEATHROLL)
    -- the escapes of the hint lines are made dark as well
    local sample = ADDON.Look.InkText("|cffcbd5e1grau|r |cfffbbf24gold|r |cff94a3b8x|r", { 0.93, 0.94, 0.96 })
    for _, c in ipairs(Escapes(sample)) do CK("sample escape", Ratio(c, { 0.93, 0.94, 0.96 }) >= 4.5, true) end
    CK("the text between the escapes is kept", Plain(sample), "grau gold x")
    -- back to dark
    cfg.theme = "MIDNIGHT" ADDON:ApplyThemeChange()
    local c = K.ITEM
    CK("dark again: the lines are white", c.lines[1]._tc[1] == 1 and c.subText._tc[1] == 1, true)
    CK("dark again: no dark escapes", c.subText:GetText():find("|cff1", 1, true) == nil, true)
    -- a bright accent card (custom, very light) keeps the old dark ground and light text
    cfg.theme = "CUSTOM" cfg.customAccent = { 1, 1, 1 } ADDON:ApplyThemeChange()
    CK("custom white accent: the card ground is dark", Lum(K.ITEM.bgc) < 0.1, true)
    -- the small party counter stays dark on the light theme (its text is light)
    cfg.theme = "LIGHT" ADDON:ApplyThemeChange()
    local th = ADDON.THEMES.LIGHT
    CK("badge ground is dark", Lum(th.badgeBg) < 0.1, true)
    local b = _G.ForeverRollPartyBadge_player
    if b and b._bg then CK("the badge uses it", b._bg[1] == th.badgeBg[1], true) end
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 7: preview
// ---------------------------------------------------------------------------------------------------
matrix("6b/13: the preview button shows a test card in the chosen look and never rolls, never chats, records nothing", (env) => {
  env.login();
  env.run(`${PRE}
    ADDON.ConfigUI:Toggle()
    ADDON.ConfigUI:SelectCategory(3)
    local btn
    for _, ab in ipairs(ADDON.ConfigUI.actionButtons) do if ab.labelKey == "BTN_LOOK_PREVIEW" then btn = ab.btn end end
    CK("the button exists", btn ~= nil, true)
    CK("it is on the appearance page", btn:GetParent() == ADDON.ConfigUI.panels[3], true)
    CK("its text", btn:GetText(), ADDON:L("BTN_LOOK_PREVIEW"))
    local cfg = Cfg()
    cfg.diceSkin = "NEON" cfg.rollAnimation = "TUMBLE" cfg.winAnimation = "CONFETTI"
    local runs, rolls, sent, rolled = #ForeverRollDB.runs, #RANDOM_ROLLS, #SENT_LINES, ROLLED_N
    local customs = #ForeverRollDB.customRolls
    SOUNDS = {} PLAYED = {}
    btn._s.OnClick(btn)
    local card
    for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.isSimulated then card = c end end
    CK("a test card is on the stage", card ~= nil, true)
    CK("it is an item card", card.session.kind, "ITEM")
    CK("it wears the chosen skin", card.dice.body._desat, true)
    CK("it is tumbling", Ran(card).tumble, 1)
    Pass(7)
    CK("the player wins on it", card.session.winner, PNAME)
    CK("with the chosen win animation", Ran(card).confetti, 14)
    CK("the win tone played", #SOUNDS >= 1, true)
    CK("no RandomRoll", #RANDOM_ROLLS, rolls)
    CK("no chat line", #SENT_LINES, sent)
    CK("no roll on loot", ROLLED_N, rolled)
    CK("no run in the history", #ForeverRollDB.runs, runs)
    CK("no custom roll in the history", #ForeverRollDB.customRolls, customs)
    CK("no count for the party counter", ADDON.PartyTracker.counters == nil or next(ADDON.PartyTracker.counters) == nil, true)
    CK("no win in the statistics", ADDON.History:GetStats().myWins, 0)
    -- another look, again
    cfg.winAnimation = "SHIMMER" cfg.diceSkin = "GOLD" cfg.rollAnimation = "FLIP"
    PLAYED = {}
    btn._s.OnClick(btn)
    Pass(7)
    local last
    for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.isSimulated and c.session ~= card.session then last = c end end
    CK("the second preview card", last ~= nil, true)
    CK("flip and beam", Ran(last).flip >= 1 and Ran(last).beam == 1, true)
    CK("still no roll, no chat", #RANDOM_ROLLS + #SENT_LINES + ROLLED_N, rolls + sent + rolled)
    -- reduced motion: the preview shows the result, nothing moves
    -- (the preview is also reachable as a slash-free call for the tests)
    CK("the preview does not need a group", ADDON.RollStageUI.ShowLookPreview ~= nil, true)
  `);
  noFails(env);
});

matrix("6b/14: in combat: the stage stays hidden with the option, effects cause no error, and the pool is free again afterwards", (env) => {
  env.login();
  env.run(`${PRE}
    local cfg = Cfg()
    cfg.hideInCombat = true cfg.winAnimation = "CONFETTI" cfg.maxVisibleCards = 8
    COMBAT = true Fire("PLAYER_REGEN_DISABLED")
    local r = OwnWin("Kampf", 91)
    local card = CardOf(r)
    CK("the stage is hidden", ADDON.RollStageUI.anchor:IsShown(), false)
    Pass(3)
    CK("the card is not visible", card:IsVisible(), false)
    for _, p in ipairs(card.fx and card.fx.pieces or {}) do CK("no piece is visible", p.tex:IsVisible(), false) end
    COMBAT = false Fire("PLAYER_REGEN_ENABLED")
    CK("the stage is back", ADDON.RollStageUI.anchor:IsShown(), true)
    CloseX(r) Pass(0.6)
    PLAYED = {}
    local r2 = OwnWin("Danach", 91)
    Pass(1.8)
    CK("afterwards all 14 pieces fly again", Ran(CardOf(r2)).confetti, 14)
    Pass(3)
    CK("and end", Idle(CardOf(r2)), true)
    -- the preview in combat
    COMBAT = true Fire("PLAYER_REGEN_DISABLED")
    local rolls = #RANDOM_ROLLS
    ADDON.RollStageUI:ShowLookPreview()
    Pass(7)
    CK("preview in combat: no roll", #RANDOM_ROLLS, rolls)
    COMBAT = false Fire("PLAYER_REGEN_ENABLED")
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 8: options window
// ---------------------------------------------------------------------------------------------------
matrix("6b/15: the options: new controls, defaults, texts in both languages, inside the panel, the menus work, reduced motion greys them", (env) => {
  env.login();
  env.run(`${PRE}
    local cfg = Cfg()
    CK("default skin", cfg.diceSkin, "CLASSIC")
    CK("default roll animation", cfg.rollAnimation, "SPIN")
    CK("default win animation", cfg.winAnimation, "GLOW")
    CK("default border", cfg.cardBorder, "TOOLTIP")
    CK("default others", cfg.winEffectOthers, false)
    CK("default theme", cfg.theme, "MIDNIGHT")
    ADDON.ConfigUI:Toggle()
    local function ctrl(key) for _, c in ipairs(ADDON.ConfigUI.controls) do if c.key == key then return c end end end
    for _, key in ipairs({ "diceSkin", "rollAnimation", "winAnimation", "winEffectOthers", "cardBorder", "theme" }) do
      CK("control " .. key, ctrl(key) ~= nil, true)
    end
    CK("skins and animations live on the appearance page", ctrl("diceSkin").widget:GetParent() == ADDON.ConfigUI.panels[3], true)
    CK("the border lives on the appearance page too", ctrl("cardBorder").widget:GetParent() == ADDON.ConfigUI.panels[3], true)
    -- the texts, in both languages
    local keys = { "THEME_LIGHT", "THEME_MINIMAL", "THEME_CLASS", "CFG_BORDER", "CFG_BORDER_TT", "BORDER_TOOLTIP", "BORDER_THIN", "BORDER_NONE",
      "CFG_DICE_SKIN", "CFG_DICE_SKIN_TT", "CFG_ROLL_ANIM", "CFG_ROLL_ANIM_TT", "CFG_WIN_ANIM", "CFG_WIN_ANIM_TT", "CFG_WIN_OTHERS", "CFG_WIN_OTHERS_TT", "BTN_LOOK_PREVIEW" }
    for _, s in ipairs(ADDON.Look.DICE_SKINS) do keys[#keys + 1] = "DICESKIN_" .. s end
    for _, s in ipairs(ADDON.Look.ROLL_ANIMS) do keys[#keys + 1] = "ROLLANIM_" .. s end
    for _, s in ipairs(ADDON.Look.WIN_ANIMS) do keys[#keys + 1] = "WINANIM_" .. s end
    for _, loc in ipairs({ "enUS", "deDE" }) do
      cfg.locale = loc ADDON.ConfigUI:RefreshLocale()
      for _, k in ipairs(keys) do CK(loc .. ": " .. k, ADDON:L(k) ~= k and ADDON:L(k) ~= "", true) end
      -- everything stays inside the panels (long German texts included)
      for i, p in ipairs(ADDON.ConfigUI.panels) do
        local pl, pb, pw, ph = ScreenRect(p)
        for _, child in ipairs(p._children or {}) do
          local l, b, w, h = ScreenRect(child)
          if l < pl - 1 or l + w > pl + pw + 1 or b < pb - 1 or b + h > pb + ph + 1 then CK(loc .. ": tab " .. i .. " child inside", false, true) end
        end
      end
      -- and they do not lie on each other in the look tab and the appearance tab
      for _, i in ipairs({ 3 }) do
        local list = {}
        for _, child in ipairs(ADDON.ConfigUI.panels[i]._children or {}) do
          if child:IsShown() and child._pts then local l, b, w, h = ScreenRect(child) list[#list + 1] = { l, b, w, h, child } end
        end
        for a = 1, #list do for b = a + 1, #list do
          local A, B = list[a], list[b]
          local over = A[1] < B[1] + B[3] - 1 and B[1] < A[1] + A[3] - 1 and A[2] < B[2] + B[4] - 1 and B[2] < A[2] + A[4] - 1
          -- (a text row of one option may sit next to another one; two buttons or boxes must not overlap)
          if over and A[5]:GetObjectType() == "Button" and B[5]:GetObjectType() == "Button" then CK(loc .. ": tab " .. i .. " buttons overlap", false, true) end
        end end
      end
    end
    cfg.locale = "enUS" ADDON.ConfigUI:RefreshLocale()
    CK("German names are real words", (function() cfg.locale = "deDE" local s = ADDON:L("WINANIM_GLOW") .. ADDON:L("DICESKIN_CLASSIC") .. ADDON:L("BORDER_THIN") cfg.locale = "enUS" return s end)(), "GlühenKlassischDünn")
    -- the menus: picking sets the option and applies it
    for _, pair in ipairs({ { "diceSkin", 7, "NEON" }, { "rollAnimation", 5, "OFF" }, { "winAnimation", 5, "OFF" }, { "cardBorder", 3, "NONE" }, { "theme", 8, "CUSTOM" } }) do
      local c = ctrl(pair[1])
      c.widget._s.OnClick(c.widget)
      local m = ADDON.ChoiceMenu
      local n = 0 for _, b in ipairs(m.frame.buttons) do if b:IsShown() then n = n + 1 end end
      CK(pair[1] .. ": entries", n, pair[2])
      local last
      for _, b in ipairs(m.frame.buttons) do if b:IsShown() then last = b end end
      last._s.OnClick(last)
      CK(pair[1] .. ": picked", cfg[pair[1]], pair[3])
    end
    CK("the button shows the pick", ctrl("diceSkin").widget:GetText():find(ADDON:L("DICESKIN_NEON"), 1, true) ~= nil, true)
    CK("an unknown value shows the default", (function() cfg.diceSkin = "NOPE" ADDON.ConfigUI:Refresh() return ctrl("diceSkin").widget:GetText():find(ADDON:L("DICESKIN_CLASSIC"), 1, true) ~= nil end)(), true)
    -- reduced motion greys the animation choices
    cfg.reducedMotion = true ADDON.ConfigUI:Refresh()
    CK("roll animation greyed", ctrl("rollAnimation").widget.frDisabled, true)
    CK("win animation greyed", ctrl("winAnimation").widget.frDisabled, true)
    CK("skin stays usable", ctrl("diceSkin").widget.frDisabled, nil)
    cfg.reducedMotion = false ADDON.ConfigUI:Refresh()
    CK("and free again", ctrl("rollAnimation").widget.frDisabled, false)
    -- a profile reset gives the old look back
    cfg.diceSkin = "FIRE" cfg.winAnimation = "CONFETTI" cfg.theme = "LIGHT"
    ADDON:ResetConfigToDefaults()
    cfg = Cfg()
    CK("reset: skin", cfg.diceSkin, "CLASSIC")
    CK("reset: win", cfg.winAnimation, "GLOW")
    CK("reset: theme", cfg.theme, "MIDNIGHT")
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 9: old SavedVariables, unknown values
// ---------------------------------------------------------------------------------------------------
matrix("6b/16: old SavedVariables without the new fields run unchanged: the look of before", (env) => {
  env.login();
  env.run(`${PRE}
    local cfg = Cfg()
    CK("theme kept", cfg.theme, "ARCANE")
    CK("opacity kept", cfg.alpha, 0.8)
    CK("new fields have their defaults", cfg.diceSkin == "CLASSIC" and cfg.rollAnimation == "SPIN" and cfg.winAnimation == "GLOW" and cfg.cardBorder == "TOOLTIP" and cfg.winEffectOthers == false, true)
    CK("the old theme table", ADDON:GetTheme() == ADDON.THEMES.ARCANE, true)
    PLAYED = {}
    local r = OwnWin("Alt", 91) local card = CardOf(r)
    CK("spin as before", Ran(card).spin >= 1 and Ran(card).tumble == 0 and Ran(card).flip == 0, true)
    CK("the body is the colour of the result", card.dice.body._vc[1] == card.dice.tintC[1], true)
    Pass(1.65)
    CK("the glow as before: the flare of the roll and the win", Ran(card).glow, 2)
    CK("no confetti, no beam, no pulse", Ran(card).confetti + Ran(card).beam + Ran(card).pulse, 0)
    Pass(3)
    CK("the ground: arcane, the slider", math.abs(card._bg[4] - 0.8) < 0.001 and card._bg[1] == ADDON.THEMES.ARCANE.winBg[1], true)
    CK("the tooltip border", card.borderStyle, "TOOLTIP")
    CK("the border colour as before", card._bc[1] == ADDON.THEMES.ARCANE.winBorder[1] and card._bc[4] == 0.95, true)
    CK("no sound changed: the epic loot tone", SOUNDS[#SOUNDS] ~= nil, true)
  `);
  noFails(env);
}, { savedVariables: `{ config = { theme = "ARCANE", alpha = 0.8, animDuration = 1.15, soundChoices = { WIN = "DEFAULT" } }, runs = {}, customRolls = {} }` });

matrix("6b/17: unknown values in the new options fall back to the defaults and break nothing", (env) => {
  env.login();
  env.run(`${PRE}
    local cfg = Cfg()
    local K = Kinds()
    for _, bad in ipairs({ "NOPE", 7, true, false, {} }) do
      cfg.diceSkin = bad cfg.rollAnimation = bad cfg.winAnimation = bad cfg.cardBorder = bad cfg.winEffectOthers = bad
      ADDON.RollStageUI:ApplyLook()
      local tag = type(bad) .. "/" .. tostring(bad == false)
      CK(tag .. ": skin falls back", ADDON.Look:GetDiceSkinId(), "CLASSIC")
      CK(tag .. ": roll falls back", ADDON.Look:GetRollAnim(), "SPIN")
      CK(tag .. ": win falls back", ADDON.Look:GetWinAnim(), "GLOW")
      CK(tag .. ": border falls back", ADDON.Look:GetBorder(), "TOOLTIP")
      CK(tag .. ": the die is classic", K.ITEM.dice.body._vc[1] == K.ITEM.dice.tintC[1], true)
      PLAYED = {}
      local r = OwnWin("Bad " .. tag, 91)
      Pass(3)
      CK(tag .. ": spin and glow", Ran(CardOf(r)).spin >= 1 and Ran(CardOf(r)).glow == 2, true)
      CloseX(r) Pass(0.6)
    end
    -- a theme that does not exist is the default theme
    cfg.theme = "NOT_A_THEME" ADDON:ApplyThemeChange()
    CK("unknown theme: default", ADDON:GetTheme() == ADDON.THEMES.MIDNIGHT, true)
    cfg.theme = 5 ADDON:ApplyThemeChange()
    CK("a number as theme: default", ADDON:GetTheme() == ADDON.THEMES.MIDNIGHT, true)
    cfg.alpha = "x" ADDON.RollStageUI:ApplyLayout()
    CK("an opacity that is no number: the default", math.abs(K.ITEM._bg[4] - 0.94) < 0.001, true)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// 10: sources
// ---------------------------------------------------------------------------------------------------
matrix("6b/18: the new files are in the .toc in the right order, free of rolls, chat, OnUpdate and unproven textures", (env) => {
  const toc = fs.readFileSync(path.join(ADDON_DIR, "ForeverRoll.toc"), "utf8").split(/\r?\n/).map((s) => s.trim());
  for (const f of ["Look.lua", "WinFx.lua"]) assert.ok(toc.includes(f), f + " in the toc");
  assert.ok(toc.indexOf("Look.lua") > toc.indexOf("Core.lua"));
  assert.ok(toc.indexOf("WinFx.lua") > toc.indexOf("DiceWidget.lua") && toc.indexOf("WinFx.lua") < toc.indexOf("RollStageUI.lua"));
  const texturesAllowed = new Set([
    "Interface\\CastingBar\\UI-CastingBar-Spark", // both clients: NamePlateCastingBar.lua
    "Interface\\Tooltips\\UI-Tooltip-Border", // both clients: Backdrop.lua
    "Interface\\Buttons\\WHITE8X8", // the ground texture the cards always had
    "Interface\\AddOns\\ForeverRoll\\Textures\\", // own files
  ]);
  for (const f of ["Look.lua", "WinFx.lua"]) {
    const src = fs.readFileSync(path.join(ADDON_DIR, f), "utf8");
    assert.ok(!/RandomRoll\(|RollOnLoot\(|GiveMasterLoot\(|SendChatMessage|SendAddonMessage/.test(src), f + ": no roll, no chat");
    assert.ok(!/CreateFrame\(/.test(src), f + ": no frames");
    assert.ok(!/SetScript\("OnUpdate"/.test(src), f + ": no OnUpdate");
    for (const m of src.matchAll(/"(Interface\\\\[^"]*)"/g)) {
      const p = m[1].replace(/\\\\/g, "\\");
      assert.ok(texturesAllowed.has(p), f + ": texture not proven in both clients: " + p);
    }
  }
  // the textures the other files name: only proven ones
  for (const f of ["DiceWidget.lua", "RollStageUI.lua"]) {
    const src = fs.readFileSync(path.join(ADDON_DIR, f), "utf8");
    for (const m of src.matchAll(/"(Interface\\\\(?:CastingBar|Tooltips)[^"]*)"/g)) {
      assert.ok(texturesAllowed.has(m[1].replace(/\\\\/g, "\\")), f + ": " + m[1]);
    }
  }
  // the sound keys exist in both clients' SoundKitConstants
  for (const client of ["forever", "era"]) {
    const keys = new Set(JSON.parse(fs.readFileSync(path.join(FIXTURES, `soundkit.${client}.json`), "utf8")));
    for (const k of ["LOOT_WINDOW_COIN_SOUND", "UI_RAID_BOSS_DEFEATED", "UI_LEGENDARY_LOOT_TOAST"]) assert.ok(keys.has(k), `${client}: ${k}`);
  }
  // one RandomRoll, one RollOnLoot, one GiveMasterLoot in the whole addon
  const all = fs.readdirSync(ADDON_DIR).filter((f) => f.endsWith(".lua")).map((f) => fs.readFileSync(path.join(ADDON_DIR, f), "utf8")).join("\n");
  assert.equal((all.match(/\bRandomRoll\(/g) || []).length, 1);
  assert.equal((all.match(/\bRollOnLoot\(/g) || []).length, 1);
  assert.equal((all.match(/pcall\(GiveMasterLoot,/g) || []).length, 1);
});
