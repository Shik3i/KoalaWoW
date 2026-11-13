local addonName, Addon = ...

local floor, format, strlower, strtrim = math.floor, string.format, string.lower, strtrim
local tostring, tonumber, pairs, type = tostring, tonumber, pairs, type
local time = time

Addon.name = addonName
Addon.version = "1.0.0"

local DEFAULT_CONFIG = {
    locale = "AUTO",
    persona = "STCU",

    -- Functional Auto-Clam Engine (Default ON, ToS-compliant)
    enabled = true,
    pauseInCombat = true,
    minFreeSlots = 1,
    autoLootContents = true,
    announceOpen = false,
    announcePearls = true,
    punMode = true,
    soundOnPearl = true,

    -- Mini-HUD UI/UX Customization
    hudEnabled = true,
    hudLocked = false,
    hudHideWhenEmpty = false,
    hudScale = 1.0,
    hudAlpha = 0.92,
    hudPoint = nil,

    clamWhitelist = {
        [5523] = true,  -- Small Barnacled Clam / Kleine bärtige Muschel
        [5524] = true,  -- Thick-shelled Clam / Dickschalige Muschel
        [7973] = true,  -- Big-mouth Clam / Großmaulmuschel
        [15874] = true, -- Soft-shelled Clam / Weichschalige Muschel
        [24476] = true, -- Jaggal Clam / Jaggalmuschel
    },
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
    if type(ShutTheClamUpDB) ~= "table" then
        ShutTheClamUpDB = {}
    end
    if type(ShutTheClamUpDB.config) ~= "table" then
        ShutTheClamUpDB.config = {}
    end
    if type(ShutTheClamUpDB.stats) ~= "table" then
        ShutTheClamUpDB.stats = {}
    end
    ShutTheClamUpDB.stats.totalOpened = ShutTheClamUpDB.stats.totalOpened or 0
    ShutTheClamUpDB.stats.totalPearls = ShutTheClamUpDB.stats.totalPearls or 0
    if type(ShutTheClamUpDB.stats.pearlsByItemID) ~= "table" then
        ShutTheClamUpDB.stats.pearlsByItemID = {}
    end

    CopyDefaults(ShutTheClamUpDB.config, DEFAULT_CONFIG)
end

function Addon:ResetConfigToDefaults()
    if not ShutTheClamUpDB then
        return
    end
    ShutTheClamUpDB.config = {}
    CopyDefaults(ShutTheClamUpDB.config, DEFAULT_CONFIG)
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

function Addon:FormatCopper(copper)
    local value = floor((tonumber(copper) or 0) + 0.5)
    local g = floor(value / 10000)
    local s = floor((value % 10000) / 100)
    local c = value % 100
    if g > 0 then
        return format("%dg %02ds %02dc", g, s, c)
    elseif s > 0 then
        return format("%ds %02dc", s, c)
    end
    return format("%dc", c)
end

function Addon:GetItemIDFromLink(itemLink)
    if not itemLink then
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

local function GetNumSlots(bag)
    if C_Container and C_Container.GetContainerNumSlots then
        return C_Container.GetContainerNumSlots(bag) or 0
    end
    if GetContainerNumSlots then
        return GetContainerNumSlots(bag) or 0
    end
    return 0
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
    for bag = 0, 4 do
        local free, family = GetBagFreeSlots(bag)
        if free and free > 0 and (not family or family == 0) then
            totalFree = totalFree + free
        end
    end
    return totalFree
end

local function GetSlotInfo(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if info then
            return info.itemID, info.isLocked, info.hyperlink, info.stackCount
        end
        return nil
    end
    if GetContainerItemInfo then
        local _, itemCount, locked, _, _, _, itemLink, _, _, itemID = GetContainerItemInfo(bag, slot)
        if not itemID and itemLink then
            itemID = Addon:GetItemIDFromLink(itemLink)
        end
        return itemID, locked, itemLink, itemCount
    end
    return nil
end

local function UseBagSlot(bag, slot)
    if C_Container and C_Container.UseContainerItem then
        C_Container.UseContainerItem(bag, slot)
        return true
    end
    if UseContainerItem then
        UseContainerItem(bag, slot)
        return true
    end
    return false
end

local function IsFrameShown(frame)
    return frame and frame.IsShown and frame:IsShown() or false
end

-- ================= AUTO-CLAM CORE ENGINE =================
local AutoClam = {
    pendingScan = false,
    openingClamActive = false,
    lootProcessedForCurrentClam = false,
    lastOpenedClamID = nil,
    lastOpenTime = 0,
}
Addon.AutoClam = AutoClam

-- Blizzard ToS & interaction guard: prevents UseContainerItem from selling,
-- mailing, banking, trading, or auctioning a clam instead of opening it.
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

    local cfg = ShutTheClamUpDB and ShutTheClamUpDB.config
    if cfg and cfg.pauseInCombat then
        if (InCombatLockdown and InCombatLockdown())
            or (UnitAffectingCombat and UnitAffectingCombat("player"))
        then
            return false, "combat"
        end
    end

    if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then
        return false, "dead"
    end
    if (UnitCastingInfo and UnitCastingInfo("player"))
        or (UnitChannelInfo and UnitChannelInfo("player"))
    then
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
    for bag = 0, 4 do
        local numSlots = GetNumSlots(bag)
        for slot = 1, numSlots do
            local itemID, _, _, count = GetSlotInfo(bag, slot)
            if itemID and whitelist[itemID] then
                total = total + (count or 1)
            end
        end
    end
    return total
end

function AutoClam:Init()
    self:ScheduleScan(1.2)
end

function AutoClam:ScheduleScan(delaySec)
    if Addon.ConfigUI and Addon.ConfigUI.UpdateHUD then
        Addon.ConfigUI:UpdateHUD()
    end

    local cfg = ShutTheClamUpDB and ShutTheClamUpDB.config
    if not cfg or not cfg.enabled then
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

    local safe, reason
    if forceManual then
        safe, reason = self:IsEnvironmentSafe()
    else
        safe, reason = self:CanSafelyOpen()
    end

    if not safe then
        if forceManual and reason == "blocking_window" then
            Addon:Print(Addon:L("MSG_BLOCKED_WINDOW"))
        end
        return false
    end

    local now = GetNowSec()
    if self.openingClamActive and (now - self.lastOpenTime) > 2.0 then
        self.openingClamActive = false
        self.lootProcessedForCurrentClam = false
    end
    if not forceManual and (now - self.lastOpenTime) < 0.20 then
        self:ScheduleScan(0.25)
        return false
    end

    local minFree = cfg.minFreeSlots or 1
    if GetFreeNormalSlots() < minFree then
        if forceManual then
            Addon:Print(Addon:L("MSG_NO_SLOTS", minFree))
        end
        return false
    end

    local whitelist = cfg.clamWhitelist or {}
    for bag = 0, 4 do
        local numSlots = GetNumSlots(bag)
        for slot = 1, numSlots do
            local itemID, isLocked, itemLink = GetSlotInfo(bag, slot)
            if itemID and whitelist[itemID] and not isLocked then
                self.openingClamActive = true
                self.lootProcessedForCurrentClam = false
                self.lastOpenedClamID = itemID
                self.lastOpenTime = now

                if ShutTheClamUpDB.stats then
                    ShutTheClamUpDB.stats.totalOpened =
                        (ShutTheClamUpDB.stats.totalOpened or 0) + 1
                end

                if cfg.announceOpen then
                    local label = itemLink or Addon:GetLocalizedClamName(itemID)
                    local quip = cfg.punMode and Addon:GetRandomPun("OPEN")
                    local suffix = quip and (" — " .. quip) or ""
                    Addon:Print(Addon:L("MSG_OPENING", label) .. suffix)
                end

                UseBagSlot(bag, slot)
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

function AutoClam:OnLootReady()
    if not self.openingClamActive or self.lootProcessedForCurrentClam then
        return
    end
    self.lootProcessedForCurrentClam = true

    local cfg = ShutTheClamUpDB and ShutTheClamUpDB.config
    if not cfg then
        return
    end

    local numLoot = GetNumLootItems and GetNumLootItems() or 0
    for slot = 1, numLoot do
        local link = GetLootSlotLink and GetLootSlotLink(slot) or nil
        local itemID = Addon:GetItemIDFromLink(link)
        if itemID and Addon.PEARL_CATALOG[itemID] then
            local stats = ShutTheClamUpDB.stats
            if stats then
                stats.totalPearls = (stats.totalPearls or 0) + 1
                stats.pearlsByItemID[itemID] = (stats.pearlsByItemID[itemID] or 0) + 1
            end

            if cfg.soundOnPearl and PlaySound then
                if SOUNDKIT and SOUNDKIT.LOOT_WINDOW_COIN_SOUND then
                    pcall(PlaySound, SOUNDKIT.LOOT_WINDOW_COIN_SOUND)
                elseif type(PlaySound) == "function" then
                    pcall(PlaySound, 120)
                end
            end

            if cfg.announcePearls then
                -- Optional synergy with ForeverAHProfit if also installed
                local ahEntry = ForeverAHProfitDB and ForeverAHProfitDB.items and ForeverAHProfitDB.items[itemID]
                local priceNote = (ahEntry and ahEntry.minBuyout and ahEntry.minBuyout > 0)
                    and (" | AH: " .. Addon:FormatCopper(ahEntry.minBuyout))
                    or ""
                local quip = cfg.punMode and Addon:GetRandomPun("PEARL")
                if quip then
                    priceNote = priceNote .. " — |cff94a3b8" .. quip .. "|r"
                end
                Addon:Print(Addon:L(
                    "MSG_PEARL_DROP",
                    link or Addon:GetLocalizedPearlName(itemID),
                    priceNote
                ))
            end
        end

        if cfg.autoLootContents and LootSlot then
            LootSlot(slot)
        end
    end

    if Addon.ConfigUI then
        if Addon.ConfigUI.UpdateHUD then Addon.ConfigUI:UpdateHUD() end
        if Addon.ConfigUI.RefreshStatsOnly then Addon.ConfigUI:RefreshStatsOnly() end
    end
end

function AutoClam:OnLootClosed()
    self.lootProcessedForCurrentClam = false
    if self.openingClamActive then
        self.openingClamActive = false
        self.lastOpenedClamID = nil
        self:ScheduleScan(0.22)
    end
end

-- ================= SLASH COMMANDS =================
local function HandleSlashCommand(rawMsg)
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
        Addon:Print("Pun Mode: " .. (cfg.punMode and Addon:L("ON") or Addon:L("OFF")))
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
            Addon:Print("Min free bag slots: " .. cfg.minFreeSlots)
            if Addon.ConfigUI and Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
        else
            Addon:Print("Usage: /stcu slots <0-4>")
        end
        return
    elseif cmd == "add" then
        local id = tonumber(rest)
        if id and id > 0 then
            cfg.clamWhitelist[floor(id)] = true
            Addon:Print("Added item #" .. floor(id) .. " to Clam Whitelist.")
            if Addon.ConfigUI and Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
        end
        return
    elseif cmd == "remove" or cmd == "del" then
        local id = tonumber(rest)
        if id and id > 0 then
            cfg.clamWhitelist[floor(id)] = false
            Addon:Print("Removed item #" .. floor(id) .. " from Clam Whitelist.")
            if Addon.ConfigUI and Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
        end
        return
    elseif cmd == "stats" then
        local s = ShutTheClamUpDB.stats or {}
        Addon:Print(format("Opened: %d clams | Looted: %d pearls | In bags: %d", s.totalOpened or 0, s.totalPearls or 0, AutoClam:CountClamsInBags()))
        return
    else
        Addon:Print("Commands: /stcu [config|on|off|toggle|shuck|theme|puns|hud|lang <auto|en|de>|slots <0-4>|stats]")
        return
    end

    Addon:Print(cfg.enabled and Addon:L("MSG_ENABLED") or Addon:L("MSG_DISABLED"))
    if Addon.ConfigUI then
        if Addon.ConfigUI.UpdateHUD then Addon.ConfigUI:UpdateHUD() end
        if Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
    end
    if cfg.enabled then
        AutoClam:ScanAndOpenNext(true)
    end
end

-- ================= EVENT DISPATCHER =================
local function SafeRegisterEvent(frame, evt)
    if frame and frame.RegisterEvent then
        pcall(frame.RegisterEvent, frame, evt)
    end
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
SafeRegisterEvent(eventFrame, "BAG_UPDATE_DELAYED")
SafeRegisterEvent(eventFrame, "BAG_UPDATE")
SafeRegisterEvent(eventFrame, "LOOT_READY")
SafeRegisterEvent(eventFrame, "LOOT_OPENED")
SafeRegisterEvent(eventFrame, "LOOT_CLOSED")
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
            ShutTheClamUpDB.config.enabled and Addon:L("ON") or Addon:L("OFF"),
            Addon.GetEffectiveLocale and Addon:GetEffectiveLocale() or "enUS"
        ))
    elseif event == "BAG_UPDATE_DELAYED" or event == "BAG_UPDATE" or event == "PLAYER_REGEN_ENABLED" then
        AutoClam:ScheduleScan()
    elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
        AutoClam:OnLootReady()
    elseif event == "LOOT_CLOSED" then
        AutoClam:OnLootClosed()
    end
end)

SLASH_SHUTTHECLAMUP1 = "/stcu"
SLASH_SHUTTHECLAMUP2 = "/shuttheclamup"
SLASH_SHUTTHECLAMUP3 = "/clam"
SLASH_SHUTTHECLAMUP4 = "/shuck"
SlashCmdList["SHUTTHECLAMUP"] = HandleSlashCommand
