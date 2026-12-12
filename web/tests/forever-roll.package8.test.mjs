// ForeverRoll package 8 (roadmap phase 1): M2 characters side by side, M8 Deathroll seasons, M6 look presets and
// LibSharedMedia textures and sounds. Both clients, both languages.
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";
import { OPTIONS_LUA } from "./helpers/options.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

const PRE = `${OPTIONS_LUA}
  function L(k, ...) return ADDON:L(k, ...) end
  local nextId = 9000
  -- a stored Deathroll of a character against someone (won = true: the character won)
  function DR(char, other, won, at)
    nextId = nextId + 1
    table.insert(ForeverRollDB.customRolls, { id = nextId, kind = "DEATHROLL", finished = true, char = char, startedAt = at,
      winner = won and char or other, loser = won and other or char, rolls = { { player = char }, { player = other } } })
  end
  -- a stored run of a character with one item it rolled for
  function RunOf(char, at, won)
    nextId = nextId + 1
    table.insert(ForeverRollDB.runs, { id = nextId, char = char, startedAt = at, updatedAt = at, instanceName = "Todesminen", instanceID = 36,
      items = { { itemID = nextId, itemName = "Item" .. nextId, outcome = "WON", timestamp = at, winner = won and char or "Mira Wald",
        participants = { { name = char, rollType = "NEED", rollValue = won and 90 or 10, isWinner = won },
                         { name = "Mira Wald", rollType = "NEED", rollValue = won and 10 or 90, isWinner = not won } } } } })
  end
  -- a moment in the previous calendar month: back past the first day of this month (works on every day)
  function LastMonth(now, extra) return now - (tonumber(date("%d", now)) + 5 + (extra or 0)) * 86400 end
`;

// ---------------------------------------------------------------------------------------------------
// M2
// ---------------------------------------------------------------------------------------------------
matrix("M2: all own characters side by side in the statistics, newest first; the button switches back", (env) => {
  env.login();
  env.run(`${PRE}
    local now = time()
    RunOf("Koala Bär", now - 3600, true)
    RunOf("Koala Bär", now - 7200, false)
    RunOf("Zweit Krieger", now - 86400 * 3, true)
    DR("Zweit Krieger", "Torben Stein", true, now - 86400 * 3)
    local list = ADDON.History:GetAltOverview(0)
    CK("two characters", #list, 2)
    CK("newest first", list[1].name, "Koala Bär")
    CK("runs", list[1].runs, 2)
    CK("wins", list[1].wins, 1)
    CK("rolls", list[1].rolls, 2)
    CK("second", list[2].name .. ":" .. list[2].runs .. ":" .. list[2].wins, "Zweit Krieger:1:1")
    CK("deathroll", list[2].drWins .. "-" .. list[2].drLosses, "1-0")
    CK("period: 2 days leaves the alt without runs", ADDON.History:GetAltOverview(2)[2].runs, 0)
    -- the view
    local H = ADDON.HistoryUI H:Toggle()
    H.tabStats._s.OnClick(H.tabStats)
    local p = H.statsPanel
    CK("button text", p.altBtn._t, L("HIST_ALTS"))
    p.altBtn._s.OnClick(p.altBtn)
    CK("alt view on", p.altText:IsShown(), true)
    CK("charts hidden", p.lootChart:IsShown(), false)
    CK("one line per character", select(2, p.altText._t:gsub("\\n", "")), 2)
    CK("line of the main", p.altText._t:find(L("HIST_ALTS_LINE", "|cffffffff" .. ADDON:StripRealm("Koala Bär") .. "|r", 2, 2, 1, "|cff94a3b8-|r", 0, 0, H.FormatWhen(now - 3600)), 1, true) ~= nil, true)
    CK("back button text", p.altBtn._t, L("HIST_ALTS_BACK"))
    p.altBtn._s.OnClick(p.altBtn)
    CK("charts again", p.lootChart:IsShown(), true)
    CK("alt view off", p.altText:IsShown(), false)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// M8
// ---------------------------------------------------------------------------------------------------
matrix("M8: Deathroll seasons: rivals of this month, last month and all time; the card adds the month when it differs", (env) => {
  env.login();
  env.run(`${PRE}
    BASE_TIME = 1780000000 -- the mock clock starts in January 1970: a real date, so there is a previous month
    local H = ADDON.History
    local now = time()
    local thisMonth = H.MonthKey(now)
    local y, m = thisMonth:match("^(%d+)%-(%d+)$")
    y, m = tonumber(y), tonumber(m)
    local ly, lm = y, m - 1
    if lm < 1 then ly, lm = y - 1, 12 end
    CK("last month key", H.SeasonKey("LAST"), string.format("%04d-%02d", ly, lm))
    CK("this month key", H.SeasonKey("MONTH"), thisMonth)
    CK("all time", H.SeasonKey("ALL"), nil)
    local me = PNAME
    DR(me, "Torben Stein", true, now - 60)
    DR(me, "Torben Stein", false, now - 30)
    DR(me, "Torben Stein", true, LastMonth(now))
    DR(me, "Torben Stein", true, LastMonth(now, 1))
    DR(me, "Torben Stein", true, now - 800 * 86400)
    local all = H:GetRivals(me).list[1]
    CK("all time 4-1", all.wins .. "-" .. all.losses, "4-1")
    local cur = H:GetRivals(me, H.SeasonKey("MONTH")).list[1]
    CK("this month 1-1", cur.wins .. "-" .. cur.losses, "1-1")
    local last = H:GetRivals(me, H.SeasonKey("LAST")).list[1]
    CK("last month 2-0", last.wins .. "-" .. last.losses, "2-0")
    CK("all time unchanged after the season queries", H:GetRivals(me).list[1].wins, 4)
    -- the card line of a Deathroll against him
    Cfg().showRivalLine = true
    local line = ADDON.Rivals:CardLine({ duel = true, opponent = "Torben Stein", rolls = {} })
    CK("card: all time with the month", line:find(L("RIVAL_SEASON_SHORT", 1, 1), 1, true) ~= nil, true)
    CK("card: all time record", line:find(L("RIVAL_RECORD", ADDON:DisplayName("Torben Stein"), 4, 1), 1, true) ~= nil, true)
    -- the statistics
    local UI = ADDON.HistoryUI UI:Toggle()
    UI.tabStats._s.OnClick(UI.tabStats)
    local p = UI.statsPanel
    CK("season button", p.seasonBtn._t, L("SEASON_BTN", L("SEASON_ALL")))
    CK("all time in the list", p.rivalText._t:find(L("RIVAL_RECORD", ADDON:DisplayName("Torben Stein"), 4, 1), 1, true) ~= nil, true)
    UI.statsSeason = "LAST" UI:Refresh()
    CK("season button follows", p.seasonBtn._t, L("SEASON_BTN", L("SEASON_LAST")))
    CK("last month in the list", p.rivalText._t:find(L("RIVAL_RECORD", ADDON:DisplayName("Torben Stein"), 2, 0), 1, true) ~= nil, true)
    UI.statsSeason = "MONTH" UI:Refresh()
    CK("this month in the list", p.rivalText._t:find(L("RIVAL_RECORD", ADDON:DisplayName("Torben Stein"), 1, 1), 1, true) ~= nil, true)
    CK("nothing deleted", #ForeverRollDB.customRolls, 5)
  `);
  noFails(env);
});

matrix("M8: only games of this month: the card shows no extra month part", (env) => {
  env.login();
  env.run(`${PRE}
    DR(PNAME, "Torben Stein", true, time() - 60)
    Cfg().showRivalLine = true
    local line = ADDON.Rivals:CardLine({ duel = true, opponent = "Torben Stein", rolls = {} })
    CK("no month part", line:find("(", 1, true), nil)
  `);
  noFails(env);
});

// ---------------------------------------------------------------------------------------------------
// M6
// ---------------------------------------------------------------------------------------------------
matrix("M6: a preset sets theme, border, die and animations in one click; fonts and sizes stay", (env) => {
  env.login();
  env.run(`${PRE}
    Cfg().fontScale = 120 Cfg().scale = 1.2 Cfg().cardWidth = 400
    local C = ADDON.ConfigUI C:Open("look")
    local b = Btn("PRESET_COLORFUL")
    CK("button on the page Look", b and b.cat, 3)
    Click(b.btn)
    CK("theme", Cfg().theme, "ARCANE")
    CK("die", Cfg().diceSkin, "NEON")
    CK("roll", Cfg().rollAnimation, "TUMBLE")
    CK("win", Cfg().winAnimation, "CONFETTI")
    CK("font scale stays", Cfg().fontScale, 120)
    CK("scale stays", Cfg().scale, 1.2)
    CK("width stays", Cfg().cardWidth, 400)
    CK("controls follow", Ctl("theme").widget._t:find(L("THEME_ARCANE"), 1, true) ~= nil, true)
    Click(Btn("PRESET_MINIMAL").btn)
    CK("minimal", Cfg().theme .. "/" .. Cfg().cardBorder .. "/" .. tostring(Cfg().showGlowEffects), "MINIMAL/NONE/false")
    Click(Btn("PRESET_COMPACT").btn)
    CK("compact", Cfg().compactMode, true)
    Click(Btn("PRESET_CLASSIC").btn)
    CK("classic", Cfg().theme .. "/" .. Cfg().diceSkin .. "/" .. tostring(Cfg().compactMode), "MIDNIGHT/CLASSIC/false")
    for _, id in ipairs(ADDON.LOOK_PRESET_ORDER) do
      for k, v in pairs(ADDON.LOOK_PRESETS[id]) do CK(id .. " sets a real option: " .. k, ADDON.DEFAULT_CONFIG[k] ~= nil, true) end
    end
  `);
  noFails(env);
});

matrix("M6: LibSharedMedia textures on the cards and sounds per event; without the library the built-in look and tones", (env) => {
  env.login();
  env.run(`${PRE}
    -- without LibSharedMedia
    CK("textures: only the plain colour", #ADDON:ListCardTextures(), 1)
    CK("sounds: the built-in list", #ADDON:ListSoundChoices(), #ADDON.SOUND_CHOICES)
    CK("sounds end with off", ADDON:ListSoundChoices()[#ADDON:ListSoundChoices()], "OFF")
    -- with it
    MEDIA = { background = { Stein = "Interface\\\\X\\\\Stein" }, statusbar = { Glatt = "Interface\\\\X\\\\Glatt" }, sound = { Gong = "Interface\\\\X\\\\gong.ogg" } }
    local lsm = {
      Fetch = function(self, kind, name) return MEDIA[kind] and MEDIA[kind][name] end,
      List = function(self, kind) local o = {} for n in pairs(MEDIA[kind] or {}) do o[#o + 1] = n end table.sort(o) return o end,
    }
    LibStub = function(name) if name == "LibSharedMedia-3.0" then return lsm end end
    local tex = ADDON:ListCardTextures()
    CK("textures", table.concat(tex, ","), "DEFAULT,Stein,Glatt")
    Cfg().cardTexture = "Glatt"
    CK("statusbar texture found", ADDON:ResolveCardTexture(), "Interface\\\\X\\\\Glatt")
    local r = StartRoll("Ring", { id = 7301 })
    local c = CardOf(r)
    CK("card uses it", c._backdrop and c._backdrop.bgFile, "Interface\\\\X\\\\Glatt")
    CK("border name unchanged", c.borderStyle, "TOOLTIP")
    Cfg().cardTexture = "DEFAULT"
    ADDON.RollStageUI:UpdateCard(ADDON.RollEngine.activeItemRolls[r], nil)
    CK("plain again", c._backdrop and c._backdrop.bgFile, "Interface\\\\Buttons\\\\WHITE8X8")
    -- sounds
    local list = ADDON:ListSoundChoices()
    CK("LSM sound offered before off", list[#list - 1], "LSM:Gong")
    PLAYED_FILES = {}
    PlaySoundFile = function(path, ch) PLAYED_FILES[#PLAYED_FILES + 1] = path end
    Cfg().soundChoices.WIN = "LSM:Gong"
    CK("test plays the file", ADDON:TestSound("WIN"), true)
    CK("file played", PLAYED_FILES[1], "Interface\\\\X\\\\gong.ogg")
    -- the library goes away: the built-in tone, no error
    LibStub = nil
    local before = #PLAYED_FILES
    CK("fallback", ADDON:TestSound("WIN"), true)
    CK("no file", #PLAYED_FILES, before)
    -- the option is on the page Look
    CK("texture option on the page Look", OpenOption("cardTexture").cat, 3)
  `);
  noFails(env);
});
