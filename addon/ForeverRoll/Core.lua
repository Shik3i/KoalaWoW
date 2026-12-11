local addonName, Addon = ...

local floor, format, strlower, strtrim = math.floor, string.format, string.lower, strtrim
local tostring, tonumber, pairs, ipairs, type, select = tostring, tonumber, pairs, ipairs, type, select
local tinsert = table.insert
local match = string.match
local time = time
local date = date

Addon.name = addonName
Addon.version = "1.0.0"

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
    groupModeFilter = "ALL", -- ALL | GROUP | INSTANCE
    autoHideSeconds = 12,       -- own win / any other result (0 = stays)
    autoHideLost = 5,           -- somebody else won
    autoHideAllPassed = 3,      -- everybody passed
    deathrollTimeoutSec = 90,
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
    theme = "MIDNIGHT",
    scale = 1.0,
    alpha = 0.94,
    cardWidth = 360,
    compactMode = false,
    growDirection = "DOWN", -- DOWN | UP
    maxVisibleCards = 4,
    animDuration = 1.15,
    showDieSpin = true,
    showGlowEffects = true,
    showClassColors = true,
    showParticipantList = true,
    flashTaskbar = true,      -- flash the taskbar icon for a new roll while the game is in the background
    showItemPrice = true,     -- auction value from an installed price addon (optional)
    showPassAllButton = true, -- one click passes all open rolls on screen
    reducedMotion = false, -- no spin, bounce, fades, slides or reveal: results appear at once

    -- Position & Minimap
    stageLocked = false,
    stagePoint = nil,
    minimapButtonEnabled = true,
    minimapAngle = 220,

    -- Party Member Frame Counters
    showPartyCounters = true,
    showPlayerCounter = false,
    badgeStyle = "WINS_ROLLS", -- WINS_ROLLS | WINS | PERCENT
    partyCounterSide = "RIGHT", -- RIGHT | LEFT
    partyCounterOffsetX = 6,
    partyCounterOffsetY = 0,

    -- History Limits
    maxRuns = 150,
    maxCustomRolls = 500,
}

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

    CopyDefaults(ForeverRollDB.config, DEFAULT_CONFIG)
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
    ForeverRollDB.config = {}
    CopyDefaults(ForeverRollDB.config, DEFAULT_CONFIG)
    self:ApplyBlizzardRollFrameVisibility()
    if self.RollStageUI then
        self.RollStageUI:ApplyLayout()
        self.RollStageUI:UpdateMinimapButton()
    end
    if self.PartyTracker then
        self.PartyTracker:RefreshAll()
    end
    if self.ConfigUI and self.ConfigUI.Refresh then
        self.ConfigUI:Refresh()
    end
    self:Print(self:L("MSG_SETTINGS_RESET"))
end

function Addon:GetConfig()
    self:EnsureDB()
    return ForeverRollDB.config
end

function Addon:GetTheme()
    local cfg = self:GetConfig()
    return self.THEMES[cfg.theme] or self.THEMES.MIDNIGHT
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

function Addon:FormatPlayerName(name, classFile)
    local clean = self:StripRealm(name or "?")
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
local SOUND_PRIORITY = { WIN = 3, CRIT100 = 2, FAIL1 = 2, WARN = 2, ROLL = 1, NEWROLL = 1 }
local lastSoundAt, lastSoundPrio = -100, 0

function Addon:PlayRollSound(kind, isOwn)
    local cfg = self:GetConfig()
    if not cfg.soundEnabled or not PlaySound then
        return
    end
    if cfg.soundOwnOnly and (kind == "CRIT100" or kind == "FAIL1") and not isOwn then
        return
    end
    local sk = SOUNDKIT
    local soundID = nil
    if kind == "WIN" and cfg.soundOnWin then
        soundID = (sk and sk.UI_EPICLOOT_TOAST) or 31578
    elseif kind == "CRIT100" and cfg.soundOnCrit100 then
        soundID = (sk and sk.ACHIEVEMENT_MENU_OPEN) or 13832
    elseif kind == "FAIL1" and cfg.soundOnFail1 then
        soundID = (sk and sk.IG_QUEST_LOG_ABANDON_QUEST) or 846
    elseif kind == "ROLL" then
        soundID = (sk and sk.IG_MAINMENU_OPTION_CHECKBOX_ON) or 856
    elseif kind == "NEWROLL" and cfg.soundNewRoll then
        soundID = sk and sk.IG_QUEST_LIST_OPEN
    elseif kind == "WARN" and cfg.soundWarn then
        soundID = sk and sk.ALARM_CLOCK_WARNING_2
    end
    if not soundID then
        return
    end
    local now = GetTime and GetTime() or 0
    local prio = SOUND_PRIORITY[kind] or 1
    if now - lastSoundAt < SOUND_GAP and prio <= lastSoundPrio then
        return
    end
    lastSoundAt, lastSoundPrio = now, prio
    pcall(PlaySound, soundID, cfg.soundChannel == "Master" and "Master" or "SFX")
end

-- F14: a roll opens while the game window is in the background: flash the taskbar icon (no-op without the API)
function Addon:FlashTaskbar()
    if FlashClientIcon and self:GetConfig().flashTaskbar then
        pcall(FlashClientIcon)
    end
end

function Addon:IsContextAllowed()
    local cfg = self:GetConfig()
    if not cfg.enabled then
        return false
    end
    if cfg.groupModeFilter == "GROUP" then
        local inGroup = (IsInGroup and IsInGroup()) or (IsInRaid and IsInRaid())
        return inGroup and true or false
    elseif cfg.groupModeFilter == "INSTANCE" then
        local inInstance = IsInInstance and select(1, IsInInstance())
        return inInstance and true or false
    end
    return true
end

-- ForeverRoll cards only replace the Blizzard roll frames when item rolls are shown in this context
function Addon:ShouldReplaceBlizzardRollFrames()
    local cfg = self:GetConfig()
    return (cfg.enabled and cfg.replaceBlizzardRollFrames and cfg.showItemRolls and self:IsContextAllowed()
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

local KNOWN_LOOT_ADDONS = { "FlareUI", "ElvUI", "XLoot", "XLootGroup" }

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
    Addon:Print(Addon:L("STATUS_MODE", yn(cfg.enabled), yn(Addon:ShouldReplaceBlizzardRollFrames()), yn(cfg.showItemRolls), Addon:L("FILTER_" .. tostring(cfg.groupModeFilter))))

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
end

local function HandleSlashCommand(rawMsg)
    local msg = strlower(strtrim(rawMsg or ""))
    if msg == "" or msg == "config" or msg == "options" or msg == "settings" then
        if Addon.ConfigUI then
            Addon.ConfigUI:Toggle()
        end
    elseif msg == "history" or msg == "hist" or msg == "log" then
        if Addon.HistoryUI then
            Addon.HistoryUI:Toggle()
        end
    elseif msg == "lock" then
        Addon:GetConfig().stageLocked = true
        if Addon.RollStageUI then Addon.RollStageUI:ApplyLayout() end
        if Addon.ConfigUI and Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
        Addon:Print(Addon:L("STAGE_LOCKED_MSG"))
    elseif msg == "unlock" then
        Addon:GetConfig().stageLocked = false
        if Addon.RollStageUI then Addon.RollStageUI:ApplyLayout() end
        if Addon.ConfigUI and Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
        Addon:Print(Addon:L("STAGE_UNLOCKED_MSG"))
    elseif msg == "resetpos" then
        Addon:GetConfig().stagePoint = nil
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
    elseif msg == "last" then
        if Addon.RollStageUI then Addon.RollStageUI:RestoreLastCard() end
    else
        Addon:Print(Addon:L("HELP_HEADER"))
        Addon:Print(Addon:L("HELP_CONFIG"))
        Addon:Print(Addon:L("HELP_HISTORY"))
        Addon:Print(Addon:L("HELP_LOCK"))
        Addon:Print(Addon:L("HELP_TEST"))
        Addon:Print(Addon:L("HELP_RESET"))
        Addon:Print(Addon:L("HELP_RESETPARTY"))
        Addon:Print(Addon:L("HELP_STATUS"))
        Addon:Print(Addon:L("HELP_LAST"))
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
