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
    trackDirectLoot = true,
    minDirectLootQuality = 2,
    groupModeFilter = "ALL", -- ALL | GROUP | INSTANCE
    autoHideSeconds = 12,
    deathrollTimeoutSec = 90,

    -- Sounds
    soundEnabled = true,
    soundOnWin = true,
    soundOnCrit100 = true,
    soundOnFail1 = true,
    soundOwnOnly = true, -- 1s and 100s of other players stay silent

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

    -- Position & Minimap
    stageLocked = false,
    stagePoint = nil,
    minimapButtonEnabled = true,
    minimapAngle = 220,

    -- Party Member Frame Counters
    showPartyCounters = true,
    showPlayerCounter = false,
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
    return match(name, "^([^%-]+)") or name
end

function Addon:NormalizePlayerKey(name)
    local clean = self:StripRealm(name)
    if clean == "" then
        return ""
    end
    local firstWord = match(clean, "^([^%s]+)") or clean
    return strlower(firstWord)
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

-- Only SOUNDKIT names that exist in both clients. isOwn: the roll belongs to the local player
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
    end
    if soundID then
        pcall(PlaySound, soundID, "SFX")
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
    return (cfg.enabled and cfg.replaceBlizzardRollFrames and cfg.showItemRolls and self:IsContextAllowed()) and true or false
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

    local shown, muted = Addon:CountBlizzardRollFrames()
    Addon:Print(Addon:L("STATUS_FRAMES", shown, muted))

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
    else
        Addon:Print(Addon:L("HELP_HEADER"))
        Addon:Print(Addon:L("HELP_CONFIG"))
        Addon:Print(Addon:L("HELP_HISTORY"))
        Addon:Print(Addon:L("HELP_LOCK"))
        Addon:Print(Addon:L("HELP_TEST"))
        Addon:Print(Addon:L("HELP_RESET"))
        Addon:Print(Addon:L("HELP_RESETPARTY"))
        Addon:Print(Addon:L("HELP_STATUS"))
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
