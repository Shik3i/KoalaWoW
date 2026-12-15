local addonName, Addon = ...

-- Shut the Clam Up!: opens whitelisted clams, counts what came out of them, and keeps the bags free.
--
-- One click opens one clam. The automatic mode still exists, but it is an explicit opt-in (autoOpen, off by
-- default) and capped per session: an addon that uses items on its own is exactly what the addon policy forbids,
-- so it may not be the default state. What the guards do: no window in which a use would be routed somewhere else
-- (merchant, bank, auction house, mail, trade, guild bank, profession), never in combat, never while dead, casting,
-- looting or holding an item on the cursor, and never twice for the same slot.
--
-- Statistics are booked where the effect is: an open counts when the clam left its slot (or its loot window was
-- seen), pearls are counted from the bags, not from a loot window (the client's auto-loot never shows one).

local format, floor, pairs, ipairs = string.format, math.floor, pairs, ipairs
local tostring, tonumber, type, pcall = tostring, tonumber, type, pcall
local strlower, strtrim = string.lower, strtrim

Addon.name = addonName
Addon.version = "1.1.0"

-- the whitelist default, the settings window and the checks read one list (they used to be three that could drift)
local DEFAULT_WHITELIST = {}
for itemID in pairs(Addon.CLAM_CATALOG or {}) do DEFAULT_WHITELIST[itemID] = true end

local DEFAULT_CONFIG = {
    locale = "AUTO",
    persona = "STCU",

    -- engine
    enabled = true,
    autoOpen = false,      -- off: a clam is opened by a click. On: the engine also opens on bag updates, capped.
    autoOpenLimit = 40,    -- clams per session while the automatic mode is on, then it switches itself off
    minFreeSlots = 1,
    autoLootContents = true,
    announceOpen = false,
    announcePearls = true,
    punMode = true,
    soundOnPearl = true,

    -- mini HUD
    hudEnabled = true,
    hudLocked = false,
    hudHideWhenEmpty = false,
    hudScale = 1.0,
    hudAlpha = 0.92,
    hudPoint = nil,

    clamWhitelist = DEFAULT_WHITELIST,
}

local OPEN_WINDOW = 2.0   -- seconds a loot window may appear after a use and still count as this clam
local MAX_TRIES = 2       -- how often one slot is tried before it is given up (until its content changes)
local AUTO_GAP = 0.20     -- seconds between two automatic opens
local CONTAINER_CLASS = 1 -- Enum.ItemClass.Container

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
    if type(ShutTheClamUpDB) ~= "table" then
        ShutTheClamUpDB = {}
    end
    if type(ShutTheClamUpDB.config) ~= "table" then
        ShutTheClamUpDB.config = {}
    end
    if type(ShutTheClamUpDB.stats) ~= "table" then
        ShutTheClamUpDB.stats = {}
    end
    ShutTheClamUpDB.stats.totalOpened = tonumber(ShutTheClamUpDB.stats.totalOpened) or 0
    ShutTheClamUpDB.stats.totalPearls = tonumber(ShutTheClamUpDB.stats.totalPearls) or 0
    if type(ShutTheClamUpDB.stats.pearlsByItemID) ~= "table" then
        ShutTheClamUpDB.stats.pearlsByItemID = {}
    end

    CopyDefaults(ShutTheClamUpDB.config, DEFAULT_CONFIG)
    -- a hand-edited whitelist must not carry junk keys into the scan loop
    local wl = ShutTheClamUpDB.config.clamWhitelist
    if type(wl) ~= "table" then
        ShutTheClamUpDB.config.clamWhitelist = {}
        wl = ShutTheClamUpDB.config.clamWhitelist
    end
    for k, v in pairs(wl) do
        if type(k) ~= "number" or (v ~= true and v ~= false) then wl[k] = nil end
    end
end

-- the user's own data survives a reset; only the behaviour settings go back to their defaults
local KEEP_ON_RESET = { locale = true, persona = true, hudPoint = true, hudScale = true, hudAlpha = true,
    clamWhitelist = true }

function Addon:ResetConfigToDefaults()
    local db = ShutTheClamUpDB
    if not db then return end
    local old = db.config or {}
    local kept = {}
    for k in pairs(KEEP_ON_RESET) do kept[k] = old[k] end
    db.config = {}
    CopyDefaults(db.config, DEFAULT_CONFIG)
    for k, v in pairs(kept) do
        if v ~= nil then db.config[k] = v end
    end
    if Addon.ConfigUI then
        if Addon.ConfigUI.UpdateHUD then Addon.ConfigUI:UpdateHUD() end
        if Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
    end
end

function Addon:Print(msg)
    local p = self.GetPersonaInfo and self:GetPersonaInfo() or nil
    local prefix = (p and p.prefix) or "[ShutTheClamUp]"
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cff38bdf8" .. prefix .. "|r " .. tostring(msg))
    end
end

function Addon:GetItemIDFromLink(itemLink)
    if type(itemLink) ~= "string" then
        return nil
    end
    local idStr = string.match(itemLink, "item:(%d+)")
    return idStr and tonumber(idStr) or nil
end

local function GetNowSec()
    if GetTime then
        return GetTime()
    end
    return time and time() or 0
end

-- ---------------------------------------------------------------------------------------------------------------------
-- the client's bags, in both API flavours
-- ---------------------------------------------------------------------------------------------------------------------
-- the last bag index: backpack + bags, plus the reagent bag where the client has one
local function LastBag()
    return (tonumber(NUM_BAG_SLOTS) or 4) + (tonumber(NUM_REAGENTBAG_SLOTS) or 0)
end

local function GetNumSlots(bag)
    local fn = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    if not fn then return 0 end
    local ok, n = pcall(fn, bag)
    return ok and tonumber(n) or 0
end

local function GetBagFreeSlots(bag)
    if C_Container and C_Container.GetContainerNumFreeSlots then
        return C_Container.GetContainerNumFreeSlots(bag)
    end
    if GetContainerNumFreeSlots then
        return GetContainerNumFreeSlots(bag)
    end
    return 0, 0
end

local function GetFreeNormalSlots()
    local totalFree = 0
    for bag = 0, LastBag() do
        local free, family = GetBagFreeSlots(bag)
        if free and free > 0 and (not family or family == 0) then
            totalFree = totalFree + free
        end
    end
    return totalFree
end

local function GetSlotInfo(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
        info = ok and info or nil
        if type(info) ~= "table" then
            return nil
        end
        return tonumber(info.itemID), info.isLocked, info.hyperlink, tonumber(info.stackCount)
    end
    if GetContainerItemInfo then
        local ok, _, count, locked, _, _, _, itemLink, _, _, itemID = pcall(GetContainerItemInfo, bag, slot)
        if not ok then
            return nil
        end
        itemID = tonumber(itemID) or Addon:GetItemIDFromLink(itemLink)
        return itemID, locked, itemLink, tonumber(count)
    end
    return nil
end

local function UseBagSlot(bag, slot)
    if C_Container and C_Container.UseContainerItem then
        return (pcall(C_Container.UseContainerItem, bag, slot))
    end
    if UseContainerItem then
        return (pcall(UseContainerItem, bag, slot))
    end
    return false
end

local function IsFrameShown(frame)
    return frame and frame.IsShown and frame:IsShown() or false
end

-- ---------------------------------------------------------------------------------------------------------------------
-- the engine
-- ---------------------------------------------------------------------------------------------------------------------
local AutoClam = {
    pendingScan = false,
    openingClamActive = false,
    lootProcessedForCurrentClam = false,
    lastOpenedClamID = nil,
    lastOpenTime = 0,
    openUntil = 0,          -- until when a loot window may belong to the last use
    pendingOpen = nil,      -- { bag, slot, itemID } until the clam left the slot or its window was seen
    opens = 0,              -- opens this session (for the automatic mode's cap)
    failed = {},            -- [bag][slot] = { id = itemID, n = tries }
    pearls = nil,           -- last pearl counts per itemID (the base of the bag diff)
}
Addon.AutoClam = AutoClam

-- Blizzard ToS & interaction guard: prevents UseContainerItem from selling, mailing, banking, trading or
-- auctioning a clam instead of opening it, and keeps the use out of combat and out of every busy situation.
function AutoClam:IsEnvironmentSafe()
    if IsFrameShown(MerchantFrame)
        or IsFrameShown(BankFrame)
        or IsFrameShown(AuctionFrame)
        or IsFrameShown(AuctionHouseFrame)
        or IsFrameShown(MailFrame)
        or IsFrameShown(TradeFrame)
        or IsFrameShown(GuildBankFrame)
        or IsFrameShown(GossipFrame)
        or IsFrameShown(TradeSkillFrame)
        or IsFrameShown(CraftFrame)
    then
        return false, "blocking_window"
    end

    -- combat, death and casting are unconditional: a guard a setting can switch off is no guard
    if (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player")) then
        return false, "combat"
    end
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then
        return false, "dead"
    end
    if (UnitCastingInfo and UnitCastingInfo("player")) or (UnitChannelInfo and UnitChannelInfo("player")) then
        return false, "casting"
    end
    if IsFrameShown(LootFrame) or (CursorHasItem and CursorHasItem()) then
        return false, "busy"
    end

    return true
end

function AutoClam:CanSafelyOpen()
    local cfg = ShutTheClamUpDB and ShutTheClamUpDB.config
    if not cfg or not cfg.enabled then
        return false, "disabled"
    end
    return self:IsEnvironmentSafe()
end

function AutoClam:CountClamsInBags()
    local cfg = ShutTheClamUpDB and ShutTheClamUpDB.config
    local whitelist = cfg and cfg.clamWhitelist or {}
    local total = 0
    for bag = 0, LastBag() do
        for slot = 1, GetNumSlots(bag) do
            local itemID, _, _, count = GetSlotInfo(bag, slot)
            if itemID and whitelist[itemID] then
                total = total + (count or 1)
            end
        end
    end
    return total
end

-- pearls per item id in the bags (the catalogue is small: the empty table costs nothing)
function AutoClam:CountPearls()
    local out = {}
    for itemID in pairs(Addon.PEARL_CATALOG or {}) do
        out[itemID] = 0
    end
    for bag = 0, LastBag() do
        for slot = 1, GetNumSlots(bag) do
            local itemID, _, _, count = GetSlotInfo(bag, slot)
            if itemID and out[itemID] ~= nil then
                out[itemID] = out[itemID] + (count or 1)
            end
        end
    end
    return out
end

-- Pearls are counted from the bags. A loot window is no source: with the client's auto-loot it never appears, and a
-- window that does appear belongs to whatever was opened last.
function AutoClam:CheckPearls(announce)
    local nowCounts = self:CountPearls()
    local before = self.pearls
    self.pearls = nowCounts
    if type(before) ~= "table" then
        return 0 -- first reading: the base, nothing was picked up by us
    end

    local cfg = ShutTheClamUpDB and ShutTheClamUpDB.config
    local stats = ShutTheClamUpDB and ShutTheClamUpDB.stats
    local gained = 0
    for itemID, n in pairs(nowCounts) do
        local d = n - (before[itemID] or 0)
        if d > 0 then
            gained = gained + d
            if stats and stats.pearlsByItemID then
                stats.totalPearls = (stats.totalPearls or 0) + d
                stats.pearlsByItemID[itemID] = (stats.pearlsByItemID[itemID] or 0) + d
            end
            if announce and cfg then
                if cfg.soundOnPearl then
                    local sound = SOUNDKIT and SOUNDKIT.LOOT_WINDOW_COIN_SOUND or 120
                    pcall(PlaySound, sound)
                end
                if cfg.announcePearls then
                    local quip = cfg.punMode and Addon:GetRandomPun("PEARL")
                    local note = quip and (" — |cff94a3b8" .. quip .. "|r") or ""
                    Addon:Print(Addon:L("MSG_PEARL_DROP", Addon:GetLocalizedPearlName(itemID), note)
                        .. (d > 1 and (" |cff94a3b8x" .. d .. "|r") or ""))
                end
            end
        end
    end
    if gained > 0 and Addon.ConfigUI then
        if Addon.ConfigUI.UpdateHUD then Addon.ConfigUI:UpdateHUD() end
        if Addon.ConfigUI.RefreshStatsOnly then Addon.ConfigUI:RefreshStatsOnly() end
    end
    return gained
end

-- one open, booked where it happened: when the clam left its slot or its window was seen
function AutoClam:NoteOpened()
    local stats = ShutTheClamUpDB and ShutTheClamUpDB.stats
    if stats then
        stats.totalOpened = (stats.totalOpened or 0) + 1
    end
    self.opens = (self.opens or 0) + 1
end

function AutoClam:ConfirmOpen()
    local p = self.pendingOpen
    if not p or p.noted then
        return false
    end
    p.noted = true
    self:NoteOpened()
    return true
end

-- the slot of the pending open: if it no longer holds that item, the use worked
function AutoClam:CheckPending()
    local p = self.pendingOpen
    if not p then return end
    local itemID, _, _, count = GetSlotInfo(p.bag, p.slot)
    -- the slot counts as opened when the item is gone or its stack got smaller: opening one clam of a stack of
    -- three leaves the same item id in the slot
    if itemID ~= p.itemID or (tonumber(count) or 0) < (tonumber(p.count) or 1) then
        self:ConfirmOpen()
        self.pendingOpen = nil
        self.openingClamActive = false
        self.lootProcessedForCurrentClam = false
    end
end

function AutoClam:IsGivenUp(bag, slot, itemID)
    local bySlot = self.failed[bag]
    local f = bySlot and bySlot[slot]
    return f ~= nil and f.id == itemID and f.n >= MAX_TRIES
end

function AutoClam:NoteFailure(bag, slot, itemID)
    self.failed[bag] = self.failed[bag] or {}
    local f = self.failed[bag][slot]
    if not f or f.id ~= itemID then
        f = { id = itemID, n = 0 }
        self.failed[bag][slot] = f
    end
    f.n = f.n + 1
    if f.n == MAX_TRIES then
        Addon:Print(Addon:L("MSG_GIVE_UP", Addon:GetLocalizedClamName(itemID)))
    end
end

-- a use that never opened anything: clear the flags, remember the failure. Without this the engine kept the
-- "opening" state until the next bag event and could loot an unrelated window.
function AutoClam:OnOpenTimeout(bag, slot, itemID)
    local p = self.pendingOpen
    if not p or p.bag ~= bag or p.slot ~= slot or p.itemID ~= itemID then
        return
    end
    local nowID, _, _, nowCount = GetSlotInfo(bag, slot)
    if nowID ~= itemID or (tonumber(nowCount) or 0) < (tonumber(p.count) or 1) then
        self:ConfirmOpen()
    else
        self:NoteFailure(bag, slot, itemID)
    end
    self.pendingOpen = nil
    self.openingClamActive = false
    self.lootProcessedForCurrentClam = false
end

function AutoClam:ResetState()
    self.pendingScan = false
    self.openingClamActive = false
    self.lootProcessedForCurrentClam = false
    self.pendingOpen = nil
    self.openUntil = 0
    self.failed = {}
end

function AutoClam:Init()
    self:ResetState()
    self.pearls = self:CountPearls() -- the base of the bag diff
    if ShutTheClamUpDB and ShutTheClamUpDB.config and ShutTheClamUpDB.config.autoOpen then
        self:ScheduleScan(1.2)
    end
end

-- only the automatic mode schedules scans; a click calls ScanAndOpenNext directly
function AutoClam:ScheduleScan(delaySec)
    local cfg = ShutTheClamUpDB and ShutTheClamUpDB.config
    if not cfg or not cfg.enabled or not cfg.autoOpen then
        return
    end
    if self.pendingScan then
        return
    end
    self.pendingScan = true

    local wait = delaySec or 0.25
    if C_Timer and C_Timer.After then
        C_Timer.After(wait, function()
            AutoClam.pendingScan = false
            AutoClam:ScanAndOpenNext(false)
        end)
    else
        self.pendingScan = false
        self:ScanAndOpenNext(false)
    end
end

function AutoClam:ScanAndOpenNext(forceManual)
    local cfg = ShutTheClamUpDB and ShutTheClamUpDB.config
    if not cfg then
        return false
    end

    self:CheckPending()

    -- one click opens one clam: without the explicit automatic mode nothing opens on its own
    if not forceManual and not cfg.autoOpen then
        return false, "manual"
    end
    if not forceManual and (self.opens or 0) >= (tonumber(cfg.autoOpenLimit) or 40) then
        cfg.autoOpen = false
        Addon:Print(Addon:L("MSG_AUTO_LIMIT", tonumber(cfg.autoOpenLimit) or 40))
        if Addon.ConfigUI and Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
        return false, "limit"
    end

    local safe, reason
    if forceManual then
        safe, reason = self:IsEnvironmentSafe()
    else
        safe, reason = self:CanSafelyOpen()
    end

    if not safe then
        if forceManual and reason == "blocking_window" then
            Addon:Print(Addon:L("MSG_BLOCKED_WINDOW"))
        elseif forceManual and reason == "combat" then
            Addon:Print(Addon:L("MSG_BLOCKED_COMBAT"))
        end
        return false
    end

    local now = GetNowSec()
    if not forceManual and (now - self.lastOpenTime) < AUTO_GAP then
        self:ScheduleScan(0.25)
        return false
    end

    local minFree = tonumber(cfg.minFreeSlots) or 1
    if GetFreeNormalSlots() < minFree then
        if forceManual then
            Addon:Print(Addon:L("MSG_NO_SLOTS", minFree))
        end
        return false
    end

    local whitelist = cfg.clamWhitelist or {}
    for bag = 0, LastBag() do
        for slot = 1, GetNumSlots(bag) do
            local itemID, isLocked, itemLink, count = GetSlotInfo(bag, slot)
            if itemID and whitelist[itemID] and not isLocked and not self:IsGivenUp(bag, slot, itemID) then
                self.openingClamActive = true
                self.lootProcessedForCurrentClam = false
                self.lastOpenedClamID = itemID
                self.lastOpenTime = now
                self.openUntil = now + OPEN_WINDOW
                self.pendingOpen = { bag = bag, slot = slot, itemID = itemID, count = count }

                if cfg.announceOpen then
                    local label = itemLink or Addon:GetLocalizedClamName(itemID)
                    local quip = cfg.punMode and Addon:GetRandomPun("OPEN")
                    local suffix = quip and (" — " .. quip) or ""
                    Addon:Print(Addon:L("MSG_OPENING", label) .. suffix)
                end

                local used = UseBagSlot(bag, slot)
                if not used then
                    self:NoteFailure(bag, slot, itemID)
                    self:ResetState()
                    return false
                end

                if C_Timer and C_Timer.After then
                    C_Timer.After(OPEN_WINDOW, function()
                        AutoClam:OnOpenTimeout(bag, slot, itemID)
                    end)
                end

                if Addon.ConfigUI then
                    if Addon.ConfigUI.UpdateHUD then Addon.ConfigUI:UpdateHUD() end
                    if Addon.ConfigUI.RefreshStatsOnly then Addon.ConfigUI:RefreshStatsOnly() end
                end
                return true
            end
        end
    end

    if forceManual then
        Addon:Print(Addon:L("MSG_NOTHING_TO_SHUCK"))
    end
    return false
end

-- the loot window of our clam: loot it, and take the open as happened
function AutoClam:OnLootReady()
    if not self.openingClamActive or self.lootProcessedForCurrentClam then
        return
    end
    -- a window that appears long after the use is not ours (a corpse, a chest, another addon's container)
    if GetNowSec() > (self.openUntil or 0) then
        return
    end
    self.lootProcessedForCurrentClam = true
    self:ConfirmOpen()

    local cfg = ShutTheClamUpDB and ShutTheClamUpDB.config
    if not cfg or not cfg.autoLootContents or not LootSlot then
        return
    end

    -- the loot list re-numbers after every loot: take the head until the window is empty. Looting slot 1..n in one
    -- pass skipped every second item and left the rest in the window.
    for _ = 1, 40 do
        local count = GetNumLootItems and GetNumLootItems() or 0
        if count <= 0 then
            break
        end
        if not pcall(LootSlot, 1) then
            break
        end
    end
end

function AutoClam:OnLootClosed()
    self.lootProcessedForCurrentClam = false
    if self.openingClamActive then
        self.openingClamActive = false
        self.lastOpenedClamID = nil
        local cfg = ShutTheClamUpDB and ShutTheClamUpDB.config
        if cfg and cfg.autoOpen then
            self:ScheduleScan(0.22)
        end
    end
end

-- a bag update: book what happened, count pearls, refresh the HUD, and only then continue opening
function AutoClam:OnBags()
    self:CheckPending()
    self:CheckPearls(true)
    if Addon.ConfigUI and Addon.ConfigUI.UpdateHUD then
        Addon.ConfigUI:UpdateHUD()
    end
    self:ScheduleScan(0.15)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- slash commands
-- ---------------------------------------------------------------------------------------------------------------------
local function IsContainerItem(itemID)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get then return nil end
    local ok, name, _, _, _, _, classID = pcall(get, itemID)
    name = ok and name or nil
    if type(name) ~= "string" or name == "" then
        return nil -- not cached yet: unknown, not "no container"
    end
    return tonumber(classID) == CONTAINER_CLASS
end

local function SetAutoOpen(on)
    local cfg = ShutTheClamUpDB and ShutTheClamUpDB.config
    if not cfg then return end
    cfg.autoOpen = on and true or false
    if on then
        AutoClam.opens = 0
        AutoClam:ScheduleScan(0.3)
    end
    Addon:Print(Addon:L(on and "MSG_AUTO_ON" or "MSG_AUTO_OFF"))
    if Addon.ConfigUI then
        if Addon.ConfigUI.UpdateHUD then Addon.ConfigUI:UpdateHUD() end
        if Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
    end
end

local function HandleSlashCommand(rawMsg)
    Addon:EnsureDB()
    local cfg = ShutTheClamUpDB.config
    local msg = strtrim and strtrim(rawMsg or "") or (rawMsg or "")
    local cmd, rest = string.match(strlower(msg), "^(%S*)%s*(.*)$")
    cmd = cmd or ""

    if cmd == "" or cmd == "config" or cmd == "ui" or cmd == "options" or cmd == "settings" then
        if Addon.ConfigUI and Addon.ConfigUI.Toggle then
            Addon.ConfigUI:Toggle()
        end
        return
    elseif cmd == "toggle" then
        cfg.enabled = not cfg.enabled
    elseif cmd == "on" or cmd == "enable" then
        cfg.enabled = true
    elseif cmd == "off" or cmd == "disable" then
        cfg.enabled = false
    elseif cmd == "auto" then
        local sub = strtrim and strtrim(rest or "") or (rest or "")
        if sub == "on" then
            SetAutoOpen(true)
        elseif sub == "off" then
            SetAutoOpen(false)
        elseif sub ~= "" then
            local n = tonumber(sub)
            if n and n >= 1 and n <= 500 then
                cfg.autoOpenLimit = floor(n)
                Addon:Print(Addon:L("MSG_AUTO_LIMIT_SET", cfg.autoOpenLimit))
            else
                Addon:Print(Addon:L("MSG_AUTO_USAGE"))
            end
        else
            Addon:Print(Addon:L(cfg.autoOpen and "MSG_AUTO_ON" or "MSG_AUTO_OFF"))
        end
        if Addon.ConfigUI and Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
        return
    elseif cmd == "shuck" or cmd == "open" or cmd == "scan" then
        AutoClam:ScanAndOpenNext(true)
        return
    elseif cmd == "lang" or cmd == "locale" or cmd == "sprache" then
        local l = strtrim and strtrim(rest or "") or (rest or "")
        if l == "" or l == "auto" then cfg.locale = "AUTO"
        elseif l == "en" or l == "enus" then cfg.locale = "enUS"
        elseif l == "de" or l == "dede" then cfg.locale = "deDE"
        else
            Addon:Print(Addon:L("MSG_LANG_USAGE"))
            return
        end
        if Addon.ConfigUI then
            if Addon.ConfigUI.UpdateHUD then Addon.ConfigUI:UpdateHUD() end
            if Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
        end
        Addon:Print(Addon:L("MSG_LANG_SET", cfg.locale))
        return
    elseif cmd == "name" or cmd == "theme" or cmd == "persona" or cmd == "stil" then
        local opts = Addon.SupportedPersonas or { "STCU" }
        local nextIdx = 1
        for i = 1, #opts do
            if opts[i] == cfg.persona then
                nextIdx = (i % #opts) + 1
                break
            end
        end
        cfg.persona = opts[nextIdx]
        local p = Addon:GetPersonaInfo()
        Addon:Print(Addon:L("MSG_PERSONA_SET", p.title, p.tagline))
        if Addon.ConfigUI then
            if Addon.ConfigUI.UpdateHUD then Addon.ConfigUI:UpdateHUD() end
            if Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
        end
        return
    elseif cmd == "puns" or cmd == "jokes" then
        cfg.punMode = not cfg.punMode
        Addon:Print(Addon:L("MSG_PUNS_STATE", Addon:L(cfg.punMode and "ON" or "OFF")))
        if Addon.ConfigUI and Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
        return
    elseif cmd == "hud" then
        local sub = strtrim and strtrim(rest or "") or (rest or "")
        if sub == "reset" then
            cfg.hudPoint = nil
            cfg.hudScale = 1.0
            cfg.hudAlpha = 0.92
            Addon:Print(Addon:L("MSG_HUD_POS_RESET"))
        else
            cfg.hudEnabled = not cfg.hudEnabled
        end
        if Addon.ConfigUI then
            if Addon.ConfigUI.UpdateHUD then Addon.ConfigUI:UpdateHUD() end
            if Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
        end
        return
    elseif cmd == "slots" then
        local n = tonumber(rest)
        if n and n >= 0 and n <= 4 then
            cfg.minFreeSlots = floor(n)
            Addon:Print(Addon:L("MSG_MIN_SLOTS_SET", cfg.minFreeSlots))
            if Addon.ConfigUI and Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
        else
            Addon:Print(Addon:L("MSG_MIN_SLOTS_USAGE"))
        end
        return
    elseif cmd == "add" then
        local id = tonumber(rest)
        if not id or id <= 0 then
            Addon:Print(Addon:L("MSG_ADD_USAGE"))
            return
        end
        id = floor(id)
        -- only containers: anything else would turn this into an auto-user for potions, food or quest items
        local container = IsContainerItem(id)
        if container == nil then
            Addon:Print(Addon:L("MSG_ADD_UNKNOWN", id))
        elseif not container then
            Addon:Print(Addon:L("MSG_ADD_REFUSED", id))
        else
            cfg.clamWhitelist[id] = true
            Addon:Print(Addon:L("MSG_ADD_OK", id))
            if Addon.ConfigUI and Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
        end
        return
    elseif cmd == "remove" or cmd == "del" then
        local id = tonumber(rest)
        if id and id > 0 then
            cfg.clamWhitelist[floor(id)] = false
            Addon:Print(Addon:L("MSG_REMOVED", floor(id)))
            if Addon.ConfigUI and Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
        else
            Addon:Print(Addon:L("MSG_ADD_USAGE"))
        end
        return
    elseif cmd == "stats" then
        local s = ShutTheClamUpDB.stats or {}
        Addon:Print(Addon:L("MSG_STATS_LINE", s.totalOpened or 0, s.totalPearls or 0, AutoClam:CountClamsInBags()))
        return
    else
        Addon:Print(Addon:L("MSG_CMDS"))
        return
    end

    Addon:Print(cfg.enabled and Addon:L("MSG_ENABLED") or Addon:L("MSG_DISABLED"))
    if Addon.ConfigUI then
        if Addon.ConfigUI.UpdateHUD then Addon.ConfigUI:UpdateHUD() end
        if Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
    end
    if cfg.enabled and cfg.autoOpen then
        AutoClam:ScheduleScan(0.2)
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- events
-- ---------------------------------------------------------------------------------------------------------------------
local function SafeRegisterEvent(frame, evt)
    if frame and frame.RegisterEvent then
        pcall(frame.RegisterEvent, frame, evt)
    end
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
SafeRegisterEvent(eventFrame, "PLAYER_ENTERING_WORLD")
SafeRegisterEvent(eventFrame, "BAG_UPDATE_DELAYED")
SafeRegisterEvent(eventFrame, "LOOT_READY")
SafeRegisterEvent(eventFrame, "LOOT_OPENED")
SafeRegisterEvent(eventFrame, "LOOT_CLOSED")
SafeRegisterEvent(eventFrame, "LOOT_BIND_CONFIRM")
SafeRegisterEvent(eventFrame, "PLAYER_REGEN_ENABLED")

eventFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == addonName then
        Addon:EnsureDB()
        if Addon.ConfigUI and Addon.ConfigUI.BuildHUD then
            Addon.ConfigUI:BuildHUD()
        end
        AutoClam:Init()
        Addon:Print(Addon:L(
            "MSG_LOADED",
            Addon.version,
            Addon:L(ShutTheClamUpDB.config.enabled and "ON" or "OFF"),
            Addon:L(ShutTheClamUpDB.config.autoOpen and "ON" or "OFF"),
            Addon.GetEffectiveLocale and Addon:GetEffectiveLocale() or "enUS"
        ))
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- a loading screen closes every window and eats the loot list: the engine starts clean
        AutoClam:ResetState()
        AutoClam.pearls = AutoClam:CountPearls()
        if Addon.ConfigUI and Addon.ConfigUI.UpdateHUD then Addon.ConfigUI:UpdateHUD() end
    elseif event == "BAG_UPDATE_DELAYED" then
        AutoClam:OnBags()
    elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
        AutoClam:OnLootReady()
    elseif event == "LOOT_CLOSED" then
        AutoClam:OnLootClosed()
    elseif event == "LOOT_BIND_CONFIRM" then
        -- a bind-on-pickup item in a container: the player decides, the engine only stops looting
        AutoClam.lootProcessedForCurrentClam = true
    elseif event == "PLAYER_REGEN_ENABLED" then
        AutoClam:ScheduleScan(0.5)
    end
end)

SLASH_SHUTTHECLAMUP1 = "/stcu"
SLASH_SHUTTHECLAMUP2 = "/shuttheclamup"
SLASH_SHUTTHECLAMUP3 = "/clam"
SLASH_SHUTTHECLAMUP4 = "/shuck"
SlashCmdList["SHUTTHECLAMUP"] = HandleSlashCommand
