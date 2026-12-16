local addonName, Addon = ...

local floor, format, strlower, strtrim = math.floor, string.format, string.lower, strtrim
local tostring, tonumber, pairs, ipairs, type, select = tostring, tonumber, pairs, ipairs, type, select
local tinsert = table.insert
local match = string.match
local time = time
local date = date

Addon.name = addonName
Addon.version = "1.4.0"

Addon.THEMES = {
    MIDNIGHT = {
        bg = { 0.06, 0.08, 0.12, 0.94 },
        border = { 0.24, 0.34, 0.48, 0.90 },
        accent = { 0.22, 0.74, 0.97, 1.0 },
        accentHex = "38bdf8",
        winBg = { 0.05, 0.20, 0.14, 0.95 },
        winBorder = { 0.16, 0.78, 0.48, 0.95 },
    },
    CLASSIC_GOLD = {
        bg = { 0.09, 0.07, 0.05, 0.94 },
        border = { 0.68, 0.54, 0.22, 0.92 },
        accent = { 0.96, 0.78, 0.26, 1.0 },
        accentHex = "f5c742",
        winBg = { 0.06, 0.20, 0.12, 0.95 },
        winBorder = { 0.20, 0.82, 0.48, 0.95 },
    },
    ARCANE = {
        bg = { 0.09, 0.06, 0.14, 0.94 },
        border = { 0.54, 0.34, 0.86, 0.92 },
        accent = { 0.75, 0.52, 0.98, 1.0 },
        accentHex = "c084fc",
        winBg = { 0.05, 0.20, 0.15, 0.95 },
        winBorder = { 0.20, 0.84, 0.52, 0.95 },
    },
    EMERALD = {
        bg = { 0.04, 0.10, 0.08, 0.94 },
        border = { 0.18, 0.58, 0.42, 0.92 },
        accent = { 0.20, 0.84, 0.56, 1.0 },
        accentHex = "34d399",
        winBg = { 0.06, 0.24, 0.16, 0.96 },
        winBorder = { 0.24, 0.92, 0.58, 0.98 },
    },
    -- 6b: complete templates. LIGHT has dark text (the card texts are made readable on it, see RollStageUI) and a
    -- background that is never thinner than minAlpha; MINIMAL is see-through (alphaMul on the opacity slider).
    -- accentHex stays bright (chat is dark), inkHex is the one for text on the light card.
    LIGHT = {
        bg = { 0.93, 0.94, 0.96, 0.96 },
        border = { 0.50, 0.56, 0.66, 0.95 },
        accent = { 0.22, 0.74, 0.97, 1.0 },
        accentHex = "38bdf8",
        inkHex = "0369a1",
        winBg = { 0.78, 0.93, 0.84, 0.97 },
        winBorder = { 0.10, 0.60, 0.34, 0.98 },
        loseBg = { 0.97, 0.84, 0.85, 0.97 },
        loseBorder = { 0.75, 0.20, 0.22, 0.97 },
        badgeBg = { 0.06, 0.08, 0.12, 0.94 },
        light = true,
        minAlpha = 0.75,
    },
    MINIMAL = {
        bg = { 0.0, 0.0, 0.0, 0.94 },
        border = { 0.40, 0.45, 0.52, 0.60 },
        accent = { 0.22, 0.74, 0.97, 1.0 },
        accentHex = "38bdf8",
        winBg = { 0.02, 0.16, 0.09, 0.95 },
        winBorder = { 0.16, 0.78, 0.48, 0.80 },
        alphaMul = 0.50,
    },
}

Addon.ROLL_COLORS = {
    NEED = { 0.24, 0.68, 0.98, 1.0 },
    GREED = { 0.96, 0.76, 0.22, 1.0 },
    DE = { 0.76, 0.45, 0.98, 1.0 },
    PASS = { 0.55, 0.58, 0.64, 1.0 },
    WIN = { 0.18, 0.84, 0.48, 1.0 },
    CRIT100 = { 1.00, 0.84, 0.18, 1.0 },
    FAIL1 = { 0.94, 0.26, 0.28, 1.0 },
    CUSTOM = { 0.38, 0.78, 0.98, 1.0 },
    DEATHROLL = { 0.96, 0.42, 0.28, 1.0 },
}

local DEFAULT_CONFIG = {
    schemaVersion = 1,
    enabled = true,
    locale = "AUTO",

    -- Behavior & Blizzard replacement
    replaceBlizzardRollFrames = true,
    autoConfirmBoP = false,
    hideInCombat = false,
    showItemRolls = true,
    showCustomRolls = true,
    showDeathrolls = true,
    yieldRollsToFlareUI = false, -- FlareUI's roll window is in charge: no item cards, Blizzard frames untouched
    flareUIAsked = false,        -- the one-time question about it was answered
    logOpenWorld = false, -- record loot outside instances in the history
    trackDirectLoot = true,
    minDirectLootQuality = 2,
    groupModeFilter = "ALL", -- legacy (before E2): moved into contextModes once, not read any more
    contextMigrated = false,
    -- E2: behavior per context: FULL card | COMPACT row | BLIZZARD (the Blizzard frame, history still runs) | OFF
    contextModes = { WORLD = "FULL", DUNGEON = "FULL", RAID = "COMPACT" },
    minCardQuality = 2, -- E3: items below this quality get a compact row (never none)
    autoHideSeconds = 12,       -- own win / any other result (0 = stays)
    autoHideLost = 5,           -- somebody else won
    autoHideAllPassed = 3,      -- everybody passed
    deathrollTimeoutSec = 90,
    tournamentLimit = 100,      -- C9b: the start value of the duels of the next tournament (as /fr duel)
    tournamentPairing = "RANDOM", -- C9b: RANDOM | ORDER (as listed)
    tournamentPoint = nil,      -- C9b: where the tournament window was left
    deathrollMinMax = 100,      -- a /roll 1-N only starts a deathroll chain from N on
    customRollWindow = 20,      -- seconds a group of /roll results stays open
    showDisenchantButton = "AUTO", -- AUTO (only when available) | ALWAYS | NEVER

    -- Sounds
    soundEnabled = true,
    soundOnWin = true,
    soundOnCrit100 = true,
    soundOnFail1 = true,
    soundOwnOnly = true, -- 1s and 100s of other players stay silent
    soundNewRoll = true, -- a subtle tone when a new roll opens
    soundWarn = true,    -- a tone shortly before a roll you have not answered runs out
    soundChannel = "SFX", -- SFX | Master

    -- Appearance & Animation
    theme = "MIDNIGHT",       -- MIDNIGHT | CLASSIC_GOLD | ARCANE | EMERALD | LIGHT | MINIMAL | CLASS | CUSTOM
    cardBorder = "TOOLTIP",   -- 6b: TOOLTIP | THIN | NONE
    diceSkin = "CLASSIC",     -- 6b: CLASSIC | GOLD | OBSIDIAN | ICE | FIRE | CLASS | NEON
    rollAnimation = "SPIN",   -- 6b: SPIN | TUMBLE | FLIP | SHORT | OFF
    winAnimation = "GLOW",    -- 6b: GLOW | PULSE | CONFETTI | SHIMMER | OFF
    winEffectOthers = false,  -- 6b: the win animation and tone for the wins of others as well (default: only yours)
    scale = 1.0,
    alpha = 0.94,
    cardWidth = 360,
    compactMode = false,
    growDirection = "DOWN", -- DOWN | UP (the single stack; the results list of the split stage grows away from its edge)
    splitStage = true,      -- an action field for the roll that waits for you, the results in a list in a top corner
    queueStyle = "BADGE",   -- BADGE ("+2" at the action field) | MINI (the waiting rolls as small rows under it)
    maxVisibleCards = 4,
    animDuration = 1.15,
    showDieSpin = true,
    showGlowEffects = true,
    showClassColors = true,
    showParticipantList = true,
    flashTaskbar = true,      -- flash the taskbar icon for a new roll while the game is in the background
    showItemPrice = true,     -- auction value from an installed price addon (optional)
    showRivalLine = true, -- C7: the record against the opponent on a Deathroll card
    showPassAllButton = true, -- one click passes all open rolls on screen
    wishFromLevelingBiS = true, -- the stars of Forever Leveling BiS count as wish list too (read live, never copied)
    wishlistEnabled = true,   -- C14: a roll for an item of the wish list gets a golden card, a sound and the top place
    softResShow = true,       -- C12: a loot card says who reserved the item (soft reserve list); only a hint
    masterLootHelp = true,    -- C11: the raid roll card offers "give to <winner>" while the master looter has the loot window open
    showUpgradeHint = true,   -- C15: item level against the equipped piece on the card
    passHints = false,        -- F3: "Pass" is marked when a rule says so (the click stays yours)
    classHints = false,       -- C3: a neutral mark at a Need roll the class does not usually make (local only)
    showRecap = true,         -- C4: the run recap card after leaving an instance
    playerTooltips = true,    -- F11: a tooltip on the participant lines
    groupJoinHint = true,     -- C19: "played with X before" when somebody joins the group (once per player and group)
    showAchievements = true,  -- C8: a quiet toast when an achievement is unlocked (off: still unlocked, just silently)
    customAccent = { 0.20, 0.84, 0.56 }, -- E6: the accent of the "Custom" theme (r, g, b)
    fontScale = 100,    -- E5: 80-140 (percent)
    cardTexture = "DEFAULT", -- M6: DEFAULT (plain colour) or the name of a LibSharedMedia background/statusbar texture
    fontFace = "DEFAULT", -- E4: DEFAULT (the client font) or the name of a LibSharedMedia font (only read when present)
    soundChoices = { WIN = "DEFAULT", CRIT100 = "DEFAULT", FAIL1 = "DEFAULT", NEWROLL = "DEFAULT", WARN = "DEFAULT", ROLL = "DEFAULT", WISH = "DEFAULT", EPICDROP = "DEFAULT" }, -- E8
    colorblind = false,  -- E7: blue/yellow/purple plus symbols; a win is not shown by green alone
    retainDays = 0,        -- E18: runs older than this many days are removed (0 = never; a removal can be undone)
    keepEpicWins = true,   -- E18: runs with an epic win of yours are never removed automatically
    rollCallouts = true,   -- short words on the card: RARE!/EPIC!, CLOSE!, 100!, BOOM!
    reducedMotion = false, -- no spin, bounce, fades, slides or reveal: results appear at once

    -- M9: what the card says and how the die looks — the player's own words. An empty field keeps the shipped text
    dieIdleText = "",      -- what the die shows before the player rolled (empty: "d100")
    dieInk = "SKIN",       -- SKIN | WHITE | DARK | GOLD | GREEN | RED | BLUE: the colour of that text
    dieScale = 100,        -- 80-130 percent, size of the die inside its slot
    cardTextPending = "",  -- the status line while the roll runs, the shipped text is "Rolling..."
    cardTextWon = "",      -- %s = winner, %s = what they chose
    cardTextAllPassed = "", -- everybody passed
    cardTextTimer = "",    -- %d = seconds left in an open roll
    dieTexture = "DEFAULT", -- DEFAULT (the shipped die) or a LibSharedMedia background/statusbar texture as its face
    -- the pop-up words, each shown when its moment comes (switched on with "Pop-up words")
    calloutRare = "",      -- a rare item is new
    calloutEpic = "",
    calloutLegendary = "",
    calloutClose = "",     -- one point decided it
    calloutTie = "",
    calloutOuch = "",      -- the own 1
    calloutBoom = "",      -- a 1 against a high roll
    calloutHundred = "",   -- the own 100
    calloutWish = "",      -- an item of the wish list drops

    -- Position & Minimap
    stageLocked = false,
    stagePoint = nil,
    feedPoint = nil,   -- the results list of the split stage
    actionPoint = nil, -- the action field of the split stage
    minimapButtonEnabled = true,
    minimapAngle = 220,

    -- Party Member Frame Counters
    showPartyCounters = true,
    showOwnBalance = true,    -- 6a: the own session balance next to the own unit frame (alone, in a party, in a raid)
    ownBalancePoint = nil,    -- 6a: where the free badge stands when no unit frame is found (placed in Edit Mode / after /fr move)
    raidTooltip = true,       -- 6a: "ForeverRoll: <counter>" in the tooltip of a raid member
    partyTooltip = false,     -- 6a: the same in the tooltip of a party member
    badgeStyle = "WINS_ROLLS_SHORT", -- WINS_ROLLS_SHORT | WINS_ROLLS | WINS | PERCENT
    partyCounterSide = "RIGHT", -- RIGHT | LEFT
    partyCounterOffsetX = 6,
    partyCounterOffsetY = 0,

    -- History Limits
    maxRuns = 150,
    maxCustomRolls = 500,

    -- Package 7 (second audit)
    streamerMode = false,     -- Q6: other players appear as "Player 1", "Player 2" on cards and in the history
    speakWins = false,        -- Q9: own wins are read out (text-to-speech of the game)
    tourDone = false,         -- Q2: the first-start tour was seen
}
Addon.DEFAULT_CONFIG = DEFAULT_CONFIG -- 6c: the options window resets one page to these values

local function CopyDefaults(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then
                dst[k] = {}
            end
            CopyDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

-- E1: profiles. ForeverRollDB.config stays the "Default" profile (shared by everybody who never switches),
-- ForeverRollDB.profiles holds the named extra profiles, ForeverRollDB.profileKeys maps a character to its
-- profile. History, runs and migration are account-wide and do not depend on the profile.
Addon.DEFAULT_PROFILE = "Default"

local charKeyCache
local CharKey
function Addon:GetCharKey() return CharKey() end
function CharKey()
    if charKeyCache then return charKeyCache end
    -- the full name: on Forever two characters can share the first name
    local name = Addon.GetUnitNameSafe and Addon:GetUnitNameSafe("player")
    if type(name) ~= "string" or name == "" or name == UNKNOWNOBJECT or name == "Unknown" then return nil end
    local realm = GetRealmName and GetRealmName() or ""
    charKeyCache = name .. "-" .. tostring(realm)
    return charKeyCache
end

function Addon:GetProfileName()
    local db = ForeverRollDB
    local key = CharKey()
    local name = key and type(db) == "table" and type(db.profileKeys) == "table" and db.profileKeys[key]
    if type(name) == "string" and name ~= self.DEFAULT_PROFILE and type(db.profiles) == "table" and type(db.profiles[name]) == "table" then
        return name
    end
    return self.DEFAULT_PROFILE
end

function Addon:ListProfiles()
    local list = { self.DEFAULT_PROFILE }
    local db = ForeverRollDB
    if type(db) == "table" and type(db.profiles) == "table" then
        local names = {}
        for name, t in pairs(db.profiles) do
            if type(name) == "string" and type(t) == "table" and name ~= self.DEFAULT_PROFILE then names[#names + 1] = name end
        end
        table.sort(names)
        for _, n in ipairs(names) do list[#list + 1] = n end
    end
    return list
end

local function ProfileNameValid(name)
    return type(name) == "string" and #name >= 1 and #name <= 24 and not name:find("[%c|]")
end

-- everything that depends on the config is refreshed, also while rolls are running
function Addon:ApplyConfigEverywhere()
    self:ApplyColorMode()
    self:ApplyBlizzardRollFrameVisibility()
    if self.PriceSource then self.PriceSource:Invalidate() end
    if self.RollStageUI then
        self.RollStageUI:ApplyLayout()
        self.RollStageUI:UpdateMinimapButton()
        if self.RollStageUI.RefreshLocale then self.RollStageUI:RefreshLocale() end
        if self.RollStageUI.ApplyMotionSetting then self.RollStageUI:ApplyMotionSetting() end
        if self.RollStageUI.ApplyLook then self.RollStageUI:ApplyLook() end
    end
    if self.PartyTracker then self.PartyTracker:RefreshAll() end
    if self.ConfigUI and self.ConfigUI.Refresh then
        self.ConfigUI:DisarmAll() -- an armed "delete profile" must not hit the profile that is active now
        self.ConfigUI:Refresh()
    end
end

-- switch the profile of this character; "new" copies the current settings
function Addon:SetProfile(name, create)
    self:EnsureDB()
    local db = ForeverRollDB
    local key = CharKey()
    if not key then return false, "NOCHAR" end
    if name ~= self.DEFAULT_PROFILE then
        if not ProfileNameValid(name) then return false, "BADNAME" end
        if type(db.profiles) ~= "table" then db.profiles = {} end
        if create then
            if db.profiles[name] then return false, "EXISTS" end
            local copy = {}
            for k, v in pairs(self:GetConfig()) do
                if type(v) == "table" then
                    local c = {} for a, b in pairs(v) do c[a] = b end
                    copy[k] = c
                else
                    copy[k] = v
                end
            end
            db.profiles[name] = copy
        elseif type(db.profiles[name]) ~= "table" then
            return false, "MISSING"
        end
    end
    if type(db.profileKeys) ~= "table" then db.profileKeys = {} end
    db.profileKeys[key] = name
    self.activeCfg = nil
    self:EnsureDB()
    self:ApplyConfigEverywhere()
    return true
end

-- deleting a profile sends every character that used it back to Default
function Addon:DeleteProfile(name)
    local db = ForeverRollDB
    if name == self.DEFAULT_PROFILE or type(db) ~= "table" or type(db.profiles) ~= "table" or type(db.profiles[name]) ~= "table" then
        return false
    end
    db.profiles[name] = nil
    for k, v in pairs(db.profileKeys or {}) do
        if v == name then db.profileKeys[k] = nil end
    end
    self.activeCfg = nil
    self:EnsureDB()
    self:ApplyConfigEverywhere()
    return true
end

function Addon:EnsureDB()
    if type(ForeverRollDB) ~= "table" then
        ForeverRollDB = {}
    end
    if type(ForeverRollDB.config) ~= "table" then
        ForeverRollDB.config = {}
    end
    if type(ForeverRollDB.runs) ~= "table" then
        ForeverRollDB.runs = {}
    end
    if type(ForeverRollDB.customRolls) ~= "table" then
        ForeverRollDB.customRolls = {}
    end
    if type(ForeverRollDB.ledger) ~= "table" then
        ForeverRollDB.ledger = {} -- C6: debts between players (notes only), never pruned by the history limits
    end
    -- C14 / C19: like the debt book these are the player's own data, not history: no limit, no prune, no "clear history"
    if type(ForeverRollDB.wishlist) ~= "table" then
        ForeverRollDB.wishlist = {} -- [character key] = { [itemID] = { id, name, link, addedAt } }
    end
    if type(ForeverRollDB.notes) ~= "table" then
        ForeverRollDB.notes = {} -- [player key] = { name, text, createdAt }
    end
    if type(ForeverRollDB.achievements) ~= "table" then
        ForeverRollDB.achievements = {} -- C8: [character key] = { got = { [id] = date }, prog = { [id] = { [entry id] = true } }, scan = n }
    end

    -- a damaged saved variable must not break every event (a string where a table belongs): the containers are
    -- checked here, the entries once per login in Migration
    if type(ForeverRollDB.profiles) ~= "table" then
        ForeverRollDB.profiles = {}
    end
    if type(ForeverRollDB.profileKeys) ~= "table" then
        ForeverRollDB.profileKeys = {}
    end
    local cfg = ForeverRollDB.config
    local name = self:GetProfileName()
    if name ~= self.DEFAULT_PROFILE then
        cfg = ForeverRollDB.profiles[name]
        if type(cfg) ~= "table" then
            cfg = ForeverRollDB.config -- the profile is gone (damaged data): the character falls back to Default
        end
    end
    CopyDefaults(ForeverRollDB.config, DEFAULT_CONFIG)
    if cfg ~= ForeverRollDB.config then CopyDefaults(cfg, DEFAULT_CONFIG) end
    -- E2: the old filter "only in instances" becomes "open world = off"; everything else stays as it was
    for _, c in ipairs({ ForeverRollDB.config, cfg }) do
        if not c.contextMigrated then
            c.contextMigrated = true
            if c.groupModeFilter == "INSTANCE" then
                c.contextModes.WORLD = "OFF" -- as before: no cards, no tracking, Blizzard's frames work
            end
        end
        -- the party counter lost the word "rolls" by default: the old default turns into the new one, once
        if not c.badgeShortMigrated then
            c.badgeShortMigrated = true
            if c.badgeStyle == "WINS_ROLLS" then c.badgeStyle = "WINS_ROLLS_SHORT" end
        end
    end
    self.activeCfg = cfg
    -- GetConfig() is called for every card update: it skips the work above until the data base or the profile changes
    self.cfgDB = CharKey() and ForeverRollDB or nil
end

-- Session ids: a counter that lives in the SavedVariables, so two groups in the same second (or
-- before and after a /reload) can never share an id and merge their history entries.
function Addon:NextId(prefix)
    self:EnsureDB()
    ForeverRollDB.idCounter = (tonumber(ForeverRollDB.idCounter) or 0) + 1
    return prefix .. "_" .. tostring(time and time() or 0) .. "_" .. tostring(ForeverRollDB.idCounter)
end

function Addon:ResetConfigToDefaults()
    if not ForeverRollDB then
        return
    end
    -- only the active profile is reset (in place, so every reference stays valid)
    local cfg = self:GetConfig()
    for k in pairs(cfg) do cfg[k] = nil end
    CopyDefaults(cfg, DEFAULT_CONFIG)
    self:ApplyConfigEverywhere()
    self:Print(self:L("MSG_SETTINGS_RESET"))
end

function Addon:GetConfig()
    if self.activeCfg and self.cfgDB == ForeverRollDB and ForeverRollDB then
        return self.activeCfg
    end
    self:EnsureDB()
    return self.activeCfg
end

-- A hidden text field can keep keyboard focus, and from then on every key goes into a box nobody sees — in combat that
-- means no abilities and no movement. Windows with a text field register themselves here; hiding a window and the start
-- of a fight both hand the keyboard back.
Addon.focusWindows = Addon.focusWindows or {}

function Addon:DropFocus(frame)
    if not frame then return end
    if type(frame.HasFocus) == "function" and type(frame.ClearFocus) == "function" and frame:HasFocus() then
        frame:ClearFocus()
    end
    if type(frame.GetChildren) == "function" then
        local kids = { frame:GetChildren() }
        for _, child in ipairs(kids) do self:DropFocus(child) end
    end
end

function Addon:DropFocusAll()
    for _, win in ipairs(self.focusWindows) do pcall(self.DropFocus, self, win) end
end

function Addon:RegisterFocusWindow(frame)
    if frame then tinsert(self.focusWindows, frame) end
    return frame
end

-- a text field registers the window it lives in: the topmost parent is what hides
function Addon:RegisterFocusBox(box)
    if not box then return end
    local cur = box
    while type(cur.GetParent) == "function" do
        local parent = cur:GetParent()
        if not parent then break end
        cur = parent
    end
    self:RegisterFocusWindow(cur)
    return box
end

-- M9: a text the player typed wins over the shipped one; an empty field means the shipped text. A format string that
-- does not match its arguments is shown as typed instead of throwing away the card (the player may delete a %s).
function Addon:CardText(configKey, locKey, ...)
    local cfg = self:GetConfig()
    local typed = cfg and cfg[configKey]
    local text = (type(typed) == "string" and typed ~= "") and typed or (locKey and self:L(locKey)) or nil
    if not text then
        return nil
    end
    if select("#", ...) > 0 then
        local ok, out = pcall(string.format, text, ...)
        if ok and type(out) == "string" then
            return out
        end
    end
    return text
end

-- the die's face before the player rolled: the player's text, else the ship's "d100"
function Addon:DieIdleText()
    local typed = self:GetConfig().dieIdleText
    if type(typed) == "string" and typed ~= "" then
        return typed
    end
    return "d100"
end

-- E5/E4: scale and face for the card fonts. A face the client cannot load falls back to the original font.
function Addon:GetFontScale()
    local v = tonumber(self:GetConfig().fontScale) or 100
    if v < 80 then v = 80 elseif v > 140 then v = 140 end
    return v / 100
end

local function GetLSM()
    local libStub = _G["LibStub"]
    if type(libStub) ~= "table" and type(libStub) ~= "function" then return nil end
    local ok, lsm = pcall(libStub, "LibSharedMedia-3.0", true)
    if ok and type(lsm) == "table" and type(lsm.Fetch) == "function" then return lsm end
    return nil
end

-- font file for the chosen face, or nil for "use the original"
function Addon:ResolveFontPath()
    local face = self:GetConfig().fontFace
    if type(face) ~= "string" or face == "DEFAULT" then return nil end
    local lsm = GetLSM()
    if not lsm then return nil end
    local ok, path = pcall(lsm.Fetch, lsm, "font", face, true)
    if ok and type(path) == "string" and path ~= "" then return path end
    return nil
end

Addon.GetLSM = GetLSM

-- M6: a LibSharedMedia file of any kind ("background", "statusbar", "sound"), nil when missing or without the library
function Addon:ResolveMedia(kind, name)
    if type(name) ~= "string" or name == "" or name == "DEFAULT" then return nil end
    local lsm = GetLSM()
    if not lsm then return nil end
    local ok, path = pcall(lsm.Fetch, lsm, kind, name, true)
    if ok and (type(path) == "string" or type(path) == "number") and path ~= "" then return path end
    return nil
end

-- M6: the names LibSharedMedia offers for a kind (at most 60), each list starting with the given defaults
function Addon:ListMedia(kind, first)
    local list = {}
    for _, v in ipairs(first or {}) do list[#list + 1] = v end
    local lsm = GetLSM()
    if lsm and type(lsm.List) == "function" then
        local ok, names = pcall(lsm.List, lsm, kind)
        if ok and type(names) == "table" then
            for _, n in ipairs(names) do
                if type(n) == "string" and #list < 60 then list[#list + 1] = n end
            end
        end
    end
    return list
end

-- M6: card textures: plain colour plus the background and statusbar textures of LibSharedMedia
function Addon:ListCardTextures()
    local list = self:ListMedia("background", { "DEFAULT" })
    local seen = {}
    for _, n in ipairs(list) do seen[n] = true end
    for _, n in ipairs(self:ListMedia("statusbar")) do
        if not seen[n] and #list < 60 then list[#list + 1] = n seen[n] = true end
    end
    return list
end

function Addon:ResolveCardTexture()
    local name = self:GetConfig().cardTexture
    return self:ResolveMedia("background", name) or self:ResolveMedia("statusbar", name)
end

-- M9: the face of the die from LibSharedMedia, nil for the shipped one
function Addon:ResolveDieTexture()
    local name = self:GetConfig().dieTexture
    return self:ResolveMedia("background", name) or self:ResolveMedia("statusbar", name)
end

-- M6: the sound choices plus the sounds of LibSharedMedia ("LSM:<name>"), "OFF" stays last
function Addon:ListSoundChoices()
    local list = {}
    for _, v in ipairs(self.SOUND_CHOICES) do
        if v ~= "OFF" then list[#list + 1] = v end
    end
    for _, n in ipairs(self:ListMedia("sound")) do
        if #list < 60 then list[#list + 1] = "LSM:" .. n end
    end
    list[#list + 1] = "OFF"
    return list
end

-- M6: one click sets theme, border, die, animations and look (fonts and sizes stay)
Addon.LOOK_PRESETS = {
    CLASSIC = { theme = "MIDNIGHT", cardBorder = "TOOLTIP", diceSkin = "CLASSIC", rollAnimation = "SPIN", winAnimation = "GLOW",
        compactMode = false, showGlowEffects = true, showClassColors = true, cardTexture = "DEFAULT" },
    COMPACT = { theme = "MIDNIGHT", cardBorder = "THIN", diceSkin = "CLASSIC", rollAnimation = "SHORT", winAnimation = "PULSE",
        compactMode = true, showGlowEffects = true, showClassColors = true, cardTexture = "DEFAULT" },
    MINIMAL = { theme = "MINIMAL", cardBorder = "NONE", diceSkin = "OBSIDIAN", rollAnimation = "SHORT", winAnimation = "SHIMMER",
        compactMode = false, showGlowEffects = false, showClassColors = false, cardTexture = "DEFAULT" },
    COLORFUL = { theme = "ARCANE", cardBorder = "TOOLTIP", diceSkin = "NEON", rollAnimation = "TUMBLE", winAnimation = "CONFETTI",
        compactMode = false, showGlowEffects = true, showClassColors = true, cardTexture = "DEFAULT" },
}
Addon.LOOK_PRESET_ORDER = { "CLASSIC", "COMPACT", "MINIMAL", "COLORFUL" }

function Addon:ApplyLookPreset(id)
    local p = self.LOOK_PRESETS[id]
    if not p then return false end
    local cfg = self:GetConfig()
    for k, v in pairs(p) do cfg[k] = v end
    self:ApplyConfigEverywhere()
    self:Print(self:L("MSG_PRESET", self:L("PRESET_" .. id)))
    return true
end

-- {"DEFAULT", names...} of the installed LibSharedMedia fonts (only the default without the library)
function Addon:ListFontFaces()
    local list = { "DEFAULT" }
    local lsm = GetLSM()
    if lsm and type(lsm.List) == "function" then
        local ok, names = pcall(lsm.List, lsm, "font")
        if ok and type(names) == "table" then
            for _, n in ipairs(names) do
                if type(n) == "string" and #list < 60 then list[#list + 1] = n end
            end
        end
    end
    return list
end

-- apply scale and face to one font string; the original font (taken from the template) is remembered
function Addon:ApplyFont(fs)
    if not fs or not fs.GetFont or not fs.SetFont then return end
    local base = fs.frBaseFont
    if not base then
        local path, size, flags = fs:GetFont()
        if type(path) ~= "string" or type(size) ~= "number" then return end
        base = { path, size, flags }
        fs.frBaseFont = base
    end
    local size = floor(base[2] * self:GetFontScale() + 0.5)
    local face = self:ResolveFontPath()
    if face and fs:SetFont(face, size, base[3]) == false then
        face = nil -- the client refused the file
    end
    if not face then
        fs:SetFont(base[1], size, base[3])
    end
end

-- E7: colorblind palette (blue / yellow / purple, a win in gold); the defaults are kept to switch back
local ROLL_COLOR_DEFAULTS
local COLORBLIND_COLORS = {
    NEED = { 0.00, 0.45, 0.70, 1.0 },
    GREED = { 0.94, 0.89, 0.26, 1.0 },
    DE = { 0.80, 0.47, 0.65, 1.0 },
    WIN = { 1.00, 0.76, 0.03, 1.0 },
    FAIL1 = { 0.84, 0.37, 0.00, 1.0 },
}

-- the color picker (both clients: ColorPickerFrame:SetupColorPickerAndShow). Cancel restores the old accent
-- and the theme that was active before. Returns false when the picker is not available.
function Addon:PickAccent()
    local picker = _G.ColorPickerFrame
    if type(picker) ~= "table" or type(picker.SetupColorPickerAndShow) ~= "function" or type(picker.GetColorRGB) ~= "function" then
        return false
    end
    local cfg = self:GetConfig()
    local old = type(cfg.customAccent) == "table" and cfg.customAccent or { 0.20, 0.84, 0.56 }
    local oldAccent, oldTheme = { old[1], old[2], old[3] }, cfg.theme
    local function apply(r, g, b)
        cfg.customAccent = { r, g, b } -- always the profile the picker was opened for
        cfg.theme = "CUSTOM"
        self:ApplyThemeChange()
    end
    local info = {
        r = oldAccent[1], g = oldAccent[2], b = oldAccent[3],
        swatchFunc = function()
            local r, g, b = picker:GetColorRGB()
            if r then apply(r, g, b) end
        end,
        cancelFunc = function()
            cfg.customAccent = oldAccent
            cfg.theme = oldTheme
            self:ApplyThemeChange()
        end,
    }
    return (pcall(picker.SetupColorPickerAndShow, picker, info))
end

function Addon:ApplyThemeChange()
    if self.RollStageUI then
        self.RollStageUI:ApplyLayout()
        if self.RollStageUI.RefreshLocale then self.RollStageUI:RefreshLocale() end
    end
    if self.PartyTracker then self.PartyTracker:RefreshAll() end
    if self.ConfigUI and self.ConfigUI.Refresh then self.ConfigUI:Refresh() end
end

function Addon:ApplyColorMode()
    if not ROLL_COLOR_DEFAULTS then
        ROLL_COLOR_DEFAULTS = {}
        for k, v in pairs(self.ROLL_COLORS) do ROLL_COLOR_DEFAULTS[k] = { v[1], v[2], v[3], v[4] } end
    end
    local cb = self:GetConfig().colorblind
    for k, v in pairs(ROLL_COLOR_DEFAULTS) do
        local src = (cb and COLORBLIND_COLORS[k]) or v
        local dst = self.ROLL_COLORS[k]
        dst[1], dst[2], dst[3], dst[4] = src[1], src[2], src[3], src[4]
    end
    if self.RollStageUI and self.RollStageUI.RefreshLocale then self.RollStageUI:RefreshLocale() end
end

-- E6: an accent that is too dark would vanish on the dark card; it is lightened until it reads (luminance >= 0.35)
function Addon:ClampAccent(r, g, b)
    r, g, b = tonumber(r) or 0.2, tonumber(g) or 0.84, tonumber(b) or 0.56
    r, g, b = math.max(0, math.min(1, r)), math.max(0, math.min(1, g)), math.max(0, math.min(1, b))
    local lum = 0.299 * r + 0.587 * g + 0.114 * b
    if lum < 0.35 then
        local t = (0.35 - lum) / (1 - lum)
        r, g, b = r + (1 - r) * t, g + (1 - g) * t, b + (1 - b) * t
    end
    return r, g, b
end

-- a dark card in an accent colour: the custom theme and (6b) the class colour theme
local accentThemes = {}
local function BuildAccentTheme(slot, r, g, b)
    r, g, b = Addon:ClampAccent(r, g, b)
    local key = string.format("%.3f/%.3f/%.3f", r, g, b)
    local entry = accentThemes[slot]
    if not entry or entry.key ~= key then
        local base = Addon.THEMES.MIDNIGHT
        entry = {
            key = key,
            theme = {
                bg = base.bg,
                border = { r * 0.55, g * 0.55, b * 0.55, 0.92 },
                accent = { r, g, b, 1.0 },
                accentHex = string.format("%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5)),
                winBg = { r * 0.18, g * 0.18, b * 0.18, 0.96 },
                winBorder = { r, g, b, 0.98 },
            },
        }
        accentThemes[slot] = entry
    end
    return entry.theme
end
local function BuildCustomTheme(cfg)
    local c = type(cfg.customAccent) == "table" and cfg.customAccent or {}
    return BuildAccentTheme("CUSTOM", c[1], c[2], c[3])
end
-- 6b: the accent is the class colour of the player; without a class (or colour) the default theme
local function BuildClassTheme()
    local r, g, b = Addon:GetPlayerClassRGB()
    if not r then return Addon.THEMES.MIDNIGHT end
    return BuildAccentTheme("CLASS", r, g, b)
end

local cbThemes = setmetatable({}, { __mode = "k" }) -- weak: dragging the color picker makes many custom themes
function Addon:GetTheme()
    local cfg = self:GetConfig()
    local theme
    if cfg.theme == "CUSTOM" then
        theme = BuildCustomTheme(cfg)
    elseif cfg.theme == "CLASS" then
        theme = BuildClassTheme()
    else
        theme = self.THEMES[cfg.theme] or self.THEMES.MIDNIGHT
    end
    if cfg.colorblind then
        -- E7: a win is gold, not only green
        local t = cbThemes[theme]
        if not t then
            t = {}
            for k, v in pairs(theme) do t[k] = v end
            t.winBg = { 0.22, 0.17, 0.02, 0.95 }
            t.winBorder = { 1.00, 0.76, 0.03, 0.95 }
            cbThemes[theme] = t
        end
        return t
    end
    return theme
end

function Addon:Print(msg)
    local theme = self:GetTheme()
    local hex = theme and theme.accentHex or "34d399"
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cff" .. hex .. "[ForeverRoll]|r " .. tostring(msg))
    end
end

function Addon:StripRealm(name)
    if not name then
        return ""
    end
    -- Forever has surnames and no realms, and the separator is "-" or " " (the constant is not in the
    -- sources we have): a dash may be part of the name, so nothing is cut there
    if Addon.GetSurnameSeparator() then
        return name
    end
    return match(name, "^([^%-]+)") or name
end

-- lower case, the surname separator turned into a blank: one spelling for chat, API and unit names
local function CanonicalName(name)
    local lower = strlower(name)
    if Addon.GetSurnameSeparator() then
        lower = lower:gsub("%-", " ") -- both spellings of the separator map to one key
    end
    return lower
end

-- First names of the group (own character included) -> full names, so that chat lines without the
-- surname still resolve while "Koala Fremd" and "Koala Baer" stay different players.
local rosterByFirst = {}

local function FirstWord(clean)
    return match(clean, "^([^%s]+)") or clean
end

function Addon:RebuildRosterIndex()
    rosterByFirst = {}
    local function add(unit)
        if UnitExists and UnitExists(unit) then
            local name = Addon:GetUnitNameSafe(unit)
            if name then
                local full = CanonicalName(Addon:StripRealm(name))
                local first = FirstWord(full)
                local list = rosterByFirst[first]
                if not list then
                    list = {}
                    rosterByFirst[first] = list
                end
                for _, known in ipairs(list) do
                    if known == full then return end
                end
                tinsert(list, full)
            end
        end
    end
    add("player")
    for i = 1, 4 do add("party" .. i) end
    if IsInRaid and IsInRaid() then
        for i = 1, 40 do add("raid" .. i) end
    end
end

-- Identity key of a player: the full name; a bare first name only counts as that player when exactly
-- one group member carries it. An ambiguous first name matches nobody.
function Addon:NormalizePlayerKey(name)
    local clean = self:StripRealm(name)
    if clean == "" then
        return ""
    end
    local lower = CanonicalName(clean)
    if match(lower, "%s") then
        return lower
    end
    local list = rosterByFirst[lower]
    if list and #list == 1 then
        return list[1]
    end
    return lower
end

function Addon:IsLocalPlayer(name)
    if not name or name == "" then
        return false
    end
    return self:NormalizePlayerKey(name) == self:NormalizePlayerKey(self:GetPlayerName())
end

function Addon:GetPlayerName()
    return self:StripRealm(self:GetUnitNameSafe("player") or "Player")
end

function Addon:GetItemIDFromLink(itemLink)
    if not itemLink then
        return nil
    end
    local idStr = match(itemLink, "item:(%d+)")
    return idStr and tonumber(idStr) or nil
end

function Addon:GetClassColorHex(classFile)
    if not classFile or not RAID_CLASS_COLORS then
        return "e2e8f0"
    end
    local c = RAID_CLASS_COLORS[classFile]
    if not c then
        return "e2e8f0"
    end
    return format("%02x%02x%02x", floor(c.r * 255 + 0.5), floor(c.g * 255 + 0.5), floor(c.b * 255 + 0.5))
end

-- Q6: the name as shown (not as posted to the chat): in streamer mode other players become "Player 1", "Player 2", ...
-- numbered in the order they first appear in this session; nothing of it is saved
function Addon:DisplayName(name)
    local clean = self:StripRealm(name or "?")
    if not self:GetConfig().streamerMode or not name or name == "?" or self:IsLocalPlayer(name) then return clean end
    local map = self.streamerNames
    if not map then
        map = { n = 0 }
        self.streamerNames = map
    end
    local key = self:NormalizePlayerKey(name) or clean
    local idx = map[key]
    if not idx then
        map.n = map.n + 1
        idx = map.n
        map[key] = idx
    end
    return self:L("STREAMER_NAME", idx)
end

function Addon:FormatPlayerName(name, classFile)
    local clean = self:DisplayName(name or "?")
    local cfg = self:GetConfig()
    if cfg.showClassColors and classFile then
        return "|cff" .. self:GetClassColorHex(classFile) .. clean .. "|r"
    end
    return clean
end

function Addon:FormatTimestamp(ts)
    if not ts then
        return ""
    end
    if date then
        return date("%Y-%m-%d %H:%M", ts)
    end
    return tostring(ts)
end

-- Only SOUNDKIT names that exist in both clients. isOwn: the roll belongs to the local player.
-- At most one sound per SOUND_GAP seconds: inside that window only a more important sound gets through.
local SOUND_GAP = 0.5
local SOUND_PRIORITY = { WIN = 3, CRIT100 = 2, FAIL1 = 2, WARN = 2, ROLL = 1, NEWROLL = 1, WISH = 2, EPICDROP = 2 }
local lastSoundAt, lastSoundPrio = -100, 0

-- E8: sounds the player can pick per event (all SOUNDKIT keys exist on both clients)
-- 6b: COIN, BOSS and LEGENDARY (SOUNDKIT.LOOT_WINDOW_COIN_SOUND, UI_RAID_BOSS_DEFEATED, UI_LEGENDARY_LOOT_TOAST: in the
-- SoundKitConstants.lua of Forever (Mainline) and Era (Vanilla))
Addon.SOUND_CHOICES = { "DEFAULT", "EPIC", "ACHIEVEMENT", "QUEST_DONE", "QUEST_OPEN", "TOAST", "READY", "ALARM", "TICK", "RAID", "COIN", "BOSS", "LEGENDARY", "OFF" }

local function SoundByChoice(choice)
    local sk = SOUNDKIT
    if not sk then return nil end
    if choice == "EPIC" then return sk.UI_EPICLOOT_TOAST
    elseif choice == "ACHIEVEMENT" then return sk.ACHIEVEMENT_MENU_OPEN
    elseif choice == "QUEST_DONE" then return sk.IG_QUEST_LIST_COMPLETE
    elseif choice == "QUEST_OPEN" then return sk.IG_QUEST_LIST_OPEN
    elseif choice == "TOAST" then return sk.UI_BNET_TOAST
    elseif choice == "READY" then return sk.READY_CHECK
    elseif choice == "ALARM" then return sk.ALARM_CLOCK_WARNING_2
    elseif choice == "TICK" then return sk.IG_MAINMENU_OPTION_CHECKBOX_ON
    elseif choice == "RAID" then return sk.RAID_WARNING
    elseif choice == "COIN" then return sk.LOOT_WINDOW_COIN_SOUND
    elseif choice == "BOSS" then return sk.UI_RAID_BOSS_DEFEATED
    elseif choice == "LEGENDARY" then return sk.UI_LEGENDARY_LOOT_TOAST
    end
    return nil
end

-- the sound id for an event: the player's choice, else the built-in default. nil = silent.
local function ResolveSound(kind, cfg, ignoreSwitches)
    local choices = cfg.soundChoices
    local choice = type(choices) == "table" and choices[kind] or "DEFAULT"
    if choice == "OFF" then return nil end
    if type(choice) == "string" and choice:sub(1, 4) == "LSM:" then -- M6: a sound of LibSharedMedia (a file)
        local path = Addon:ResolveMedia("sound", choice:sub(5))
        if path then return path end
        choice = "DEFAULT" -- the addon that brought it is gone: the built-in sound
    end
    if choice ~= "DEFAULT" then
        local id = SoundByChoice(choice)
        if id then return id end
    end
    local sk = SOUNDKIT
    local on = ignoreSwitches
    if kind == "WIN" and (on or cfg.soundOnWin) then
        return (sk and sk.UI_EPICLOOT_TOAST) or 31578
    elseif kind == "CRIT100" and (on or cfg.soundOnCrit100) then
        return (sk and sk.ACHIEVEMENT_MENU_OPEN) or 13832
    elseif kind == "FAIL1" and (on or cfg.soundOnFail1) then
        return (sk and sk.IG_QUEST_LOG_ABANDON_QUEST) or 846
    elseif kind == "WISH" then
        return (sk and sk.READY_CHECK) or 8960 -- C14: its own tone, it replaces the "new roll" tone
    elseif kind == "ROLL" then
        return (sk and sk.IG_MAINMENU_OPTION_CHECKBOX_ON) or 856
    elseif kind == "NEWROLL" and (on or cfg.soundNewRoll) then
        return sk and sk.IG_QUEST_LIST_OPEN
    elseif kind == "EPICDROP" and (on or cfg.soundNewRoll) then
        return sk and sk.UI_BNET_TOAST
    elseif kind == "WARN" and (on or cfg.soundWarn) then
        return sk and sk.ALARM_CLOCK_WARNING_2
    end
    return nil
end

-- the "Test" button: plays what the event would play, regardless of the switches and the throttle
function Addon:TestSound(kind)
    local cfg = self:GetConfig()
    local id = PlaySound and ResolveSound(kind, cfg, true)
    if id then
        pcall(type(id) == "string" and PlaySoundFile or PlaySound, id, cfg.soundChannel == "Master" and "Master" or "SFX")
    end
    return id ~= nil
end

function Addon:PlayRollSound(kind, isOwn)
    local cfg = self:GetConfig()
    if not cfg.soundEnabled or not PlaySound then
        return
    end
    if cfg.soundOwnOnly and (kind == "CRIT100" or kind == "FAIL1") and not isOwn then
        return
    end
    local soundID = ResolveSound(kind, cfg, false)
    if not soundID then
        return
    end
    local now = GetTime and GetTime() or 0
    local prio = SOUND_PRIORITY[kind] or 1
    if now - lastSoundAt < SOUND_GAP and prio <= lastSoundPrio then
        return
    end
    lastSoundAt, lastSoundPrio = now, prio
    pcall(type(soundID) == "string" and PlaySoundFile or PlaySound, soundID, cfg.soundChannel == "Master" and "Master" or "SFX")
end

-- F14: a roll opens while the game window is in the background: flash the taskbar icon (no-op without the API)
function Addon:FlashTaskbar()
    if FlashClientIcon and self:GetConfig().flashTaskbar then
        pcall(FlashClientIcon)
    end
end

local VALID_MODES = { FULL = true, COMPACT = true, BLIZZARD = true, OFF = true }

-- WORLD | DUNGEON | RAID
function Addon:GetContext()
    local inInstance, kind
    if IsInInstance then
        inInstance, kind = IsInInstance()
    end
    if inInstance and kind == "raid" then return "RAID" end
    if inInstance and (kind == "party" or kind == "scenario") then return "DUNGEON" end
    return "WORLD"
end

-- FULL | COMPACT | BLIZZARD | OFF for the context the player is in now; unknown values count as FULL
function Addon:GetContextMode()
    local modes = self:GetConfig().contextModes
    local mode = type(modes) == "table" and modes[self:GetContext()]
    return VALID_MODES[mode] and mode or "FULL"
end

function Addon:IsContextAllowed()
    return self:GetConfig().enabled and self:GetContextMode() ~= "OFF" and true or false
end

-- ForeverRoll cards only replace the Blizzard roll frames when item rolls are shown in this context
function Addon:ShouldReplaceBlizzardRollFrames()
    local cfg = self:GetConfig()
    -- the place (context mode) is not part of this: it decides at the start of a roll whether a card exists, and a
    -- card that exists keeps covering its roll when the setting changes
    return (cfg.enabled and cfg.replaceBlizzardRollFrames and cfg.showItemRolls
        and not cfg.yieldRollsToFlareUI) and true or false
end

-- Blizzard keeps opening, queueing and closing its own roll frames on every client. ForeverRoll only
-- makes a frame invisible and click-through while one of its cards covers that exact roll, so a roll
-- without a card always has a clickable frame. Never Hide() these frames or touch their events:
-- that desyncs GroupLootContainer (rollFrames, waitingRolls) and spreads taint into the managed frames.
local NUM_BLIZZARD_ROLL_FRAMES = 4
local rollFrameMouseRegions = {} -- [GroupLootFrameN] = regions that accept the mouse by default
local mutedRollFrames = {}

local function CollectMouseRegions(frame, out)
    if frame.IsMouseEnabled and frame:IsMouseEnabled() then
        tinsert(out, frame)
    end
    if frame.GetChildren then
        for _, child in ipairs({ frame:GetChildren() }) do
            CollectMouseRegions(child, out)
        end
    end
    return out
end

local function SetRollFrameMuted(frame, muted)
    if (mutedRollFrames[frame] or false) == muted then
        return
    end
    mutedRollFrames[frame] = muted
    frame:SetAlpha(muted and 0 or 1)
    for _, region in ipairs(rollFrameMouseRegions[frame]) do
        region:EnableMouse(not muted)
    end
end

local function SyncRollFrame(frame)
    local covered = Addon:ShouldReplaceBlizzardRollFrames()
        and Addon.RollEngine and Addon.RollEngine:IsRollCovered(frame.rollID)
    SetRollFrameMuted(frame, covered and true or false)
end

-- The container reserves 100 px per roll frame and pushes the cast bar up; keep it flat while every
-- roll in it is (or, for a roll that is just starting, is about to be) covered by a card.
local function OnRollContainerSetHeight(container, height)
    if height == 1 or not Addon.RollEngine or not Addon:ShouldReplaceBlizzardRollFrames() then
        return
    end
    for _, frame in pairs(container.rollFrames or {}) do
        if not rollFrameMouseRegions[frame] then
            return -- bonus roll or similar
        end
        if Addon.RollEngine:FindSessionByRollID(frame.rollID) and not Addon.RollEngine:IsRollCovered(frame.rollID) then
            return
        end
    end
    container:SetHeight(1)
end

local rollContainerHooked = false
function Addon:ApplyBlizzardRollFrameVisibility()
    for i = 1, NUM_BLIZZARD_ROLL_FRAMES do
        local frame = _G["GroupLootFrame" .. i]
        if frame then
            if not rollFrameMouseRegions[frame] then
                rollFrameMouseRegions[frame] = CollectMouseRegions(frame, {})
                frame:HookScript("OnShow", SyncRollFrame)
            end
            if frame:IsShown() then
                SyncRollFrame(frame)
            end
        end
    end
    if not rollContainerHooked and GroupLootContainer and hooksecurefunc then
        rollContainerHooked = true
        hooksecurefunc(GroupLootContainer, "SetHeight", OnRollContainerSetHeight)
    end
end

-- True while Blizzard has a frame open for this roll (muted or not)
function Addon:HasBlizzardRollFrame(rollID)
    for i = 1, NUM_BLIZZARD_ROLL_FRAMES do
        local frame = _G["GroupLootFrame" .. i]
        if frame and frame:IsShown() and frame.rollID == rollID then
            return true
        end
    end
    return false
end

-- open Blizzard roll frames and how many of them are currently muted by a card
function Addon:CountBlizzardRollFrames()
    local shown, muted = 0, 0
    for i = 1, NUM_BLIZZARD_ROLL_FRAMES do
        local frame = _G["GroupLootFrame" .. i]
        if frame and frame:IsShown() then
            shown = shown + 1
            if mutedRollFrames[frame] then
                muted = muted + 1
            end
        end
    end
    return shown, muted
end

local KNOWN_LOOT_ADDONS = { "FlareUI", "ElvUI", "XLoot", "XLootGroup", "XLoot_Group" }

local function IsAddonLoaded(name)
    local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if not isLoaded then
        return false
    end
    return isLoaded(name) and true or false
end

local function PrintStatus()
    local cfg = Addon:GetConfig()
    local yes, no = Addon:L("STATUS_YES"), Addon:L("STATUS_NO")
    local function yn(v) return v and yes or no end

    local version, build, toc
    if GetBuildInfo then
        local v, b, _, t = GetBuildInfo()
        version, build, toc = v, b, t
    end
    Addon:Print(Addon:L("STATUS_HEADER", Addon.version))
    Addon:Print(Addon:L("STATUS_CLIENT", tostring(version or "?"), tostring(build or "?"), tostring(toc or "?")))
    Addon:Print(Addon:L("STATUS_MODE", yn(cfg.enabled), yn(Addon:ShouldReplaceBlizzardRollFrames()), yn(cfg.showItemRolls), Addon:L("CTX_MODE_" .. Addon:GetContextMode())))

    local open, covered, handed = 0, 0, 0
    if Addon.RollEngine then
        open, covered, handed = Addon.RollEngine:CountOpenRolls()
    end
    Addon:Print(Addon:L("STATUS_ROLLS", open, covered, handed))

    -- who answers for each open roll
    if Addon.RollEngine and Addon.RollEngine.ListOpenRolls then
        for _, rollID in ipairs(Addon.RollEngine:ListOpenRolls()) do
            local key = "STATUS_BY_NONE"
            if Addon:ItemCardsSuppressed() then
                key = "STATUS_BY_FLARE"
            elseif Addon.RollEngine:IsRollCovered(rollID) then
                key = (Addon.RollStageUI and Addon.RollStageUI.condensed) and "STATUS_BY_ROW" or "STATUS_BY_CARD"
            elseif Addon:HasBlizzardRollFrame(rollID) then
                key = "STATUS_BY_BLIZZARD"
            end
            Addon:Print(Addon:L("STATUS_COVERED_BY", rollID, Addon:L(key)))
        end
    end

    local shown, muted = Addon:CountBlizzardRollFrames()
    Addon:Print(Addon:L("STATUS_FRAMES", shown, muted))

    local flareState = Addon:IsFlareUILootRollsActive() and "STATUS_FLARE_ACTIVE"
        or (Addon:IsFlareUILoaded() and "STATUS_FLARE_IDLE" or "STATUS_FLARE_NONE")
    Addon:Print(Addon:L("STATUS_FLARE", Addon:L(flareState), Addon:GetRollOwnerName()))

    local found = {}
    for _, name in ipairs(KNOWN_LOOT_ADDONS) do
        if IsAddonLoaded(name) then
            tinsert(found, name)
        end
    end
    Addon:Print(Addon:L("STATUS_ADDONS", #found > 0 and table.concat(found, ", ") or Addon:L("STATUS_NONE")))
    if Addon.LootAddons then
        for _, a in ipairs(Addon.LootAddons:List()) do
            Addon:Print(Addon:L("LOOTADDONS_LINE", a.name, Addon:L("LOOTADDON_" .. a.state))) -- Q1
        end
    end
end

-- money as whole copper: 1g = 10000c, 1s = 100c
function Addon:FormatMoney(copper)
    copper = math.floor(tonumber(copper) or 0)
    if copper <= 0 then return "0" .. self:L("MONEY_C") end
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local out = {}
    if g > 0 then out[#out + 1] = g .. self:L("MONEY_G") end
    if s > 0 then out[#out + 1] = s .. self:L("MONEY_S") end
    if c > 0 then out[#out + 1] = c .. self:L("MONEY_C") end
    return table.concat(out, " ")
end

-- "150g", "2g50s", "15s", "30c" or a plain number (gold) -> whole copper, nil when it is not an amount
function Addon:ParseMoney(text)
    if type(text) ~= "string" then return nil end
    text = strlower(text):gsub("%s+", "")
    if text == "" then return nil end
    if match(text, "^%d+$") then text = text .. "g" end
    local total, rest = 0, text
    local mult = { g = 10000, s = 100, c = 1 }
    local seen = {}
    while rest ~= "" do
        local num, unit, tail = match(rest, "^(%d+)([gsc])(.*)$")
        if not num or seen[unit] or #num > 9 then return nil end
        seen[unit] = true
        total = total + tonumber(num) * mult[unit]
        rest = tail
    end
    if total <= 0 or total > 1000000000000 then return nil end
    return total
end

-- the key binding names the game shows (global strings are how bindings are named); set again when the language changes
function Addon:SetBindingLabels()
    _G.BINDING_HEADER_FOREVERROLL = "ForeverRoll"
    _G.BINDING_NAME_FOREVERROLL_NEED = self:L("BIND_NEED")
    _G.BINDING_NAME_FOREVERROLL_GREED = self:L("BIND_GREED")
    _G.BINDING_NAME_FOREVERROLL_DE = self:L("BIND_DE")
    _G.BINDING_NAME_FOREVERROLL_PASS = self:L("BIND_PASS")
end

-- /fr duel [max] [stake] [name]   |   /fr debt [in|out <name> <amount> [note] | list]
local function HandleDuelSlash(arg)
    local max, stake, nameParts = nil, nil, {}
    for tok in string.gmatch(arg or "", "%S+") do
        if not max and match(tok, "^%d+$") then
            max = tonumber(tok)
        elseif not stake and #nameParts == 0 and Addon:ParseMoney(tok) then
            stake = Addon:ParseMoney(tok)
        else
            nameParts[#nameParts + 1] = tok
        end
    end
    local name = table.concat(nameParts, " ")
    if name == "" and UnitIsPlayer and UnitIsPlayer("target") then name = Addon:GetUnitNameSafe("target") end
    local ok, why = Addon.RollEngine:StartDuel(max or 100, stake or 0, name)
    if not ok then Addon:Print(Addon:L("DUEL_ERR_" .. tostring(why))) end
end

local function HandleDebtSlash(arg)
    arg = strtrim(arg or "")
    local dir, rest = match(arg, "^(%S+)%s*(.*)$")
    dir = dir and strlower(dir) or ""
    if dir == "in" or dir == "out" then
        -- the name may have blanks (Forever): the first word after it that is an amount ends the name
        local words, copper, noteStart = {}, nil, nil
        for w in string.gmatch(rest, "%S+") do words[#words + 1] = w end
        for i = 2, #words do
            if Addon:ParseMoney(words[i]) then copper, noteStart = Addon:ParseMoney(words[i]), i break end
        end
        local who = copper and table.concat(words, " ", 1, noteStart - 1)
        local note = copper and table.concat(words, " ", noteStart + 1) or ""
        if not who or who == "" or not copper then
            Addon:Print(Addon:L("HELP_DEBT"))
            return
        end
        local entry = Addon.Ledger:Add(who, copper, dir == "in" and "OWED_TO_ME" or "I_OWE", note)
        Addon:Print(Addon:L(entry and "DEBT_ADDED" or "DEBT_ERR"))
    elseif dir == "list" then
        for _, d in ipairs(Addon.Ledger:OpenList()) do Addon:Print(Addon.Ledger:Describe(d)) end
    else
        local ui = Addon.HistoryUI
        if ui then
            local other = ui.activeTab ~= "DEBTS"
            ui.activeTab = "DEBTS"
            if other and ui.frame and ui.frame:IsShown() then ui:Refresh() else ui:Toggle() end
        end
    end
end

-- /fr profile | use <name> | new <name> | delete <name>
local function HandleProfileSlash(arg)
    local sub, name = match(arg or "", "^%s*(%S*)%s*(.-)%s*$")
    sub = strlower(sub or "")
    if sub == "use" or sub == "new" or sub == "delete" then
        if name == "" then
            Addon:Print(Addon:L("HELP_PROFILE"))
            return
        end
        local ok, why
        if sub == "delete" then
            ok = Addon:DeleteProfile(name)
            why = "MISSING"
        else
            ok, why = Addon:SetProfile(name, sub == "new")
        end
        if ok then
            Addon:Print(Addon:L(sub == "delete" and "PROFILE_DELETED" or "PROFILE_ACTIVE", name))
        else
            Addon:Print(Addon:L("PROFILE_ERR_" .. tostring(why), name))
        end
    else
        Addon:Print(Addon:L("PROFILE_LIST", Addon:GetProfileName(), table.concat(Addon:ListProfiles(), ", ")))
    end
end

-- /fr trace: the last roll events with the reason behind them, plus the switches that decide whether a card appears.
-- A card that does not come cannot be explained by guessing; this says what the addon saw and did.
local function PrintTrace()
    local cfg = Addon:GetConfig()
    Addon:Print(Addon:L("TRACE_SWITCHES",
        cfg.replaceBlizzardRollFrames and Addon:L("STATUS_YES") or Addon:L("STATUS_NO"),
        cfg.showItemRolls and Addon:L("STATUS_YES") or Addon:L("STATUS_NO"),
        Addon:GetContext(), Addon:GetContextMode(),
        cfg.splitStage and Addon:L("STATUS_YES") or Addon:L("STATUS_NO"),
        cfg.hideInCombat and Addon:L("STATUS_YES") or Addon:L("STATUS_NO"),
        cfg.maxVisibleCards or 4, Addon:GetRollOwnerName() or "?"))
    local t = Addon.RollEngine and Addon.RollEngine.trace
    if not t or #t == 0 then
        Addon:Print(Addon:L("TRACE_EMPTY"))
        return
    end
    Addon:Print(Addon:L("TRACE_HEADER", #t))
    for _, line in ipairs(t) do
        Addon:Print(line)
    end
end

local function HandleSlashCommand(rawMsg)
    local msg = strlower(strtrim(rawMsg or ""))
    if msg == "" or msg == "config" or msg == "options" or msg == "settings" then
        if Addon.ConfigUI then
            Addon.ConfigUI:Toggle()
        end
    elseif msg:match("^config%s") or msg:match("^options%s") or msg:match("^settings%s") then
        if Addon.ConfigUI then
            Addon.ConfigUI:Open((strtrim(rawMsg or ""):gsub("^%S+%s*", ""))) -- 6c: /fr config <category> opens that page
        end
    elseif msg == "history" or msg == "hist" or msg == "log" then
        if Addon.HistoryUI then
            Addon.HistoryUI:Toggle()
        end
    elseif msg == "drops" or msg == "drop" then
        if Addon.HistoryUI then
            Addon.HistoryUI:ShowTab("DROPS") -- C18: the personal drop table
        end
    elseif msg == "people" or msg:sub(1, 7) == "people " or msg == "personen" or msg:sub(1, 9) == "personen " then
        if Addon.HistoryUI then
            Addon.HistoryUI:ShowPeople((strtrim(rawMsg or ""):gsub("^%S+%s*", ""))) -- 6d: the people view, optionally for a name
        end
    elseif msg == "achievements" or msg == "achievement" or msg == "ach" then
        if Addon.AchievementsUI then Addon.AchievementsUI:Toggle() end -- C8
    elseif msg == "lock" then
        Addon:GetConfig().stageLocked = true
        if Addon.RollStageUI then Addon.RollStageUI:ApplyLayout() end
        if Addon.ConfigUI and Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
        Addon:Print(Addon:L("STAGE_LOCKED_MSG"))
    elseif msg == "move" then
        if Addon.RollStageUI then Addon.RollStageUI:ToggleMoveMode() end -- 6a: shows the green bar until "Done" / ESC / /fr move
    elseif msg == "owner" or msg:sub(1, 6) == "owner " then
        Addon:HandleOwnerSlash(strtrim(msg:sub(7))) -- 6a: who shows the item rolls
    elseif msg == "unlock" then
        Addon:GetConfig().stageLocked = false
        if Addon.RollStageUI then Addon.RollStageUI:ApplyLayout() end
        if Addon.ConfigUI and Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
        Addon:Print(Addon:L("STAGE_UNLOCKED_MSG"))
    elseif msg == "resetpos" then
        Addon:GetConfig().stagePoint = nil
        Addon:GetConfig().feedPoint = nil
        Addon:GetConfig().actionPoint = nil
        if Addon.RollStageUI then Addon.RollStageUI:ApplyLayout() end
        Addon:Print(Addon:L("STAGE_POS_RESET"))
    elseif msg == "test" or msg == "testitem" then
        if Addon.RollEngine then Addon.RollEngine:SimulateItemRoll() end
    elseif msg == "testroll" then
        if Addon.RollEngine then Addon.RollEngine:SimulateCustomRoll() end
    elseif msg == "testdeathroll" or msg == "testdr" then
        if Addon.RollEngine then Addon.RollEngine:SimulateDeathroll() end
    elseif msg == "resetparty" or msg == "partyreset" then
        if Addon.PartyTracker then Addon.PartyTracker:ResetSession(true) end
    elseif msg == "status" then
        PrintStatus()
    elseif msg == "trace" or msg == "rolltrace" then
        PrintTrace()
    elseif msg == "profile" or msg:sub(1, 8) == "profile " then
        HandleProfileSlash(strtrim(rawMsg or ""):sub(8))
    elseif msg == "export" then
        if Addon.Export then Addon.Export:Show() end
    elseif msg == "undo" then
        local ok = Addon.History and Addon.History:Undo()
        Addon:Print(Addon:L(ok and "HIST_UNDONE" or "HIST_UNDO_NONE"))
    elseif msg == "duel" or msg:sub(1, 5) == "duel " then
        HandleDuelSlash(strtrim(rawMsg or ""):sub(5))
    elseif msg == "debt" or msg:sub(1, 5) == "debt " then
        HandleDebtSlash(strtrim(rawMsg or ""):sub(5))
    elseif msg == "tournament" or msg:sub(1, 11) == "tournament " or msg == "tour" or msg:sub(1, 5) == "tour " then
        Addon.Tournament:Slash((strtrim(rawMsg or ""):gsub("^%S+", ""))) -- C9b: the window of the Deathroll tournament
    elseif msg == "raid" or msg:sub(1, 5) == "raid " then
        Addon.RaidRoll:Slash(strtrim(rawMsg or ""):sub(5)) -- C10: the raw text, an item link must keep its capitals
    elseif msg == "wish" or msg:sub(1, 5) == "wish " then
        Addon.Wishlist:Slash(strtrim(rawMsg or ""):sub(5))
    elseif msg == "note" or msg:sub(1, 5) == "note " then
        Addon.Notes:Slash(strtrim(rawMsg or ""):sub(5))
    elseif msg == "ml" or msg == "masterloot" then
        Addon.MasterLoot:ShowList() -- C11: the award list of this session
    elseif msg == "sr" or msg:sub(1, 3) == "sr " then
        Addon.SoftRes:Slash(strtrim(rawMsg or ""):sub(3)) -- C12: soft reserve import window
    elseif msg == "last" then
        if Addon.RollStageUI then Addon.RollStageUI:RestoreLastCard() end
    elseif msg == "intro" or msg == "tutorial" then
        Addon.Tour:Start() -- Q2 ("tour" is the tournament)
    elseif msg == "share" then
        Addon.Share:Show() -- Q8
    elseif msg == "split" or msg:sub(1, 6) == "split " then
        Addon.Gold:Slash(strtrim(rawMsg or ""):sub(6)) -- Q7
    else
        Addon:Print(Addon:L("HELP_HEADER"))
        Addon:Print(Addon:L("HELP_CONFIG"))
        Addon:Print(Addon:L("HELP_HISTORY"))
        Addon:Print(Addon:L("HELP_DROPS"))
        Addon:Print(Addon:L("HELP_PEOPLE"))
        Addon:Print(Addon:L("HELP_ACH"))
        Addon:Print(Addon:L("HELP_LOCK"))
        Addon:Print(Addon:L("HELP_MOVE"))
        Addon:Print(Addon:L("HELP_INTRO"))
        Addon:Print(Addon:L("HELP_SHARE"))
        Addon:Print(Addon:L("HELP_SPLIT"))
        Addon:Print(Addon:L("HELP_OWNER"))
        Addon:Print(Addon:L("HELP_TEST"))
        Addon:Print(Addon:L("HELP_RESET"))
        Addon:Print(Addon:L("HELP_RESETPARTY"))
        Addon:Print(Addon:L("HELP_STATUS"))
        Addon:Print(Addon:L("HELP_LAST"))
        Addon:Print(Addon:L("HELP_PROFILE"))
        Addon:Print(Addon:L("HELP_DUEL"))
        Addon:Print(Addon:L("HELP_DEBT"))
        Addon:Print(Addon:L("HELP_RAID"))
        Addon:Print(Addon:L("HELP_TOUR"))
        Addon:Print(Addon:L("HELP_WISH"))
        Addon:Print(Addon:L("HELP_NOTE"))
        Addon:Print(Addon:L("HELP_SR"))
        Addon:Print(Addon:L("HELP_ML"))
        Addon:Print(Addon:L("HELP_UNDO"))
        Addon:Print(Addon:L("HELP_EXPORT"))
        Addon:Print(Addon:L("HELP_ALIASES"))
    end
end

SLASH_FOREVERROLL1 = "/fr"
SLASH_FOREVERROLL2 = "/froll"
SLASH_FOREVERROLL3 = "/foreverroll"
SLASH_FOREVERROLL4 = "/rolls"
if SlashCmdList then
    SlashCmdList["FOREVERROLL"] = HandleSlashCommand
end
