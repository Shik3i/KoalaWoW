local _, Addon = ...

local floor, format, pairs, ipairs = math.floor, string.format, pairs, ipairs

local AutoClam = {
    pendingScan = false,
    openingClamActive = false,
    lootProcessedForCurrentClam = false,
    lastOpenedClamID = nil,
    lastOpenTime = 0,
}
Addon.AutoClam = AutoClam

AutoClam.CLAM_CATALOG = {
    [5523] = { name = "Small Barnacled Clam", nameDE = "Kleine bärtige Muschel" },
    [5524] = { name = "Thick-shelled Clam", nameDE = "Dickschalige Muschel" },
    [7973] = { name = "Big-mouth Clam", nameDE = "Großmaulmuschel" },
    [15874] = { name = "Soft-shelled Clam", nameDE = "Weichschalige Muschel" },
    [24476] = { name = "Jaggal Clam", nameDE = "Jaggalmuschel" },
}

AutoClam.PEARL_CATALOG = {
    [5498] = { name = "Small Lustrous Pearl", nameDE = "Kleine schimmernde Perle" },
    [5500] = { name = "Iridescent Pearl", nameDE = "Schillernde Perle" },
    [7971] = { name = "Black Pearl", nameDE = "Schwarze Perle" },
    [13926] = { name = "Golden Pearl", nameDE = "Goldene Perle" },
    [24478] = { name = "Jaggal Pearl", nameDE = "Jaggalperle" },
    [24479] = { name = "Shadow Pearl", nameDE = "Schattenperle" },
}

local function GetLocalizedPearlName(itemID)
    local p = AutoClam.PEARL_CATALOG[itemID]
    if not p then
        return "Pearl #" .. tostring(itemID)
    end
    if type(p) == "table" then
        if Addon.IsGerman and Addon:IsGerman() and p.nameDE then
            return p.nameDE
        end
        return p.name
    end
    return tostring(p)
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

-- Critical Blizzard interaction guard: prevents UseContainerItem from selling,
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

    local cfg = ForeverAHProfitDB and ForeverAHProfitDB.config
    if cfg and cfg.clamPauseInCombat then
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
    local cfg = ForeverAHProfitDB and ForeverAHProfitDB.config
    if not cfg or not cfg.autoOpenClams then
        return false, "disabled"
    end
    return self:IsEnvironmentSafe()
end

function AutoClam:CountClamsInBags()
    local cfg = ForeverAHProfitDB and ForeverAHProfitDB.config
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
    -- Delay first check slightly after login so container cache settles cleanly
    self:ScheduleScan(1.5)
end

function AutoClam:ScheduleScan(delaySec)
    local cfg = ForeverAHProfitDB and ForeverAHProfitDB.config
    if not cfg or not cfg.autoOpenClams then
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
    local cfg = ForeverAHProfitDB and ForeverAHProfitDB.config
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
            Addon:Print(Addon:L("MSG_CLAM_BLOCKED_WINDOW"))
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

    local minFree = cfg.clamMinFreeSlots or 1
    if GetFreeNormalSlots() < minFree then
        if forceManual then
            Addon:Print(Addon:L("MSG_CLAM_NO_SLOTS", minFree))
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

                if ForeverAHProfitDB.clamStats then
                    ForeverAHProfitDB.clamStats.totalOpened =
                        (ForeverAHProfitDB.clamStats.totalOpened or 0) + 1
                end

                if cfg.clamAnnounceOpen then
                    local label = itemLink or (Addon.GetLocalizedClamName and Addon:GetLocalizedClamName(itemID)) or ("Item #" .. itemID)
                    Addon:Print(Addon:L("MSG_CLAM_OPENING", label))
                end

                UseBagSlot(bag, slot)
                if Addon.ConfigUI and Addon.ConfigUI.RefreshStatsOnly then
                    Addon.ConfigUI:RefreshStatsOnly()
                end
                return true
            end
        end
    end

    return false
end

function AutoClam:OnLootReady()
    if not self.openingClamActive or self.lootProcessedForCurrentClam then
        return
    end
    self.lootProcessedForCurrentClam = true
    local cfg = ForeverAHProfitDB and ForeverAHProfitDB.config
    if not cfg then
        return
    end

    local numLoot = GetNumLootItems and GetNumLootItems() or 0
    for slot = 1, numLoot do
        local link = GetLootSlotLink and GetLootSlotLink(slot) or nil
        local itemID = Addon:GetItemIDFromLink(link)
        if itemID and self.PEARL_CATALOG[itemID] then
            local stats = ForeverAHProfitDB.clamStats
            if stats then
                stats.totalPearls = (stats.totalPearls or 0) + 1
                stats.pearlsByItemID[itemID] = (stats.pearlsByItemID[itemID] or 0) + 1
            end

            if cfg.clamAnnounceValuableDrops then
                local ahEntry = ForeverAHProfitDB.items and ForeverAHProfitDB.items[itemID]
                local priceNote = (ahEntry and ahEntry.minBuyout and ahEntry.minBuyout > 0)
                    and (" | AH: " .. Addon:FormatCopper(ahEntry.minBuyout))
                    or ""
                Addon:Print(Addon:L(
                    "MSG_PEARL_DROP",
                    link or GetLocalizedPearlName(itemID),
                    priceNote
                ))
            end
        end

        if cfg.clamAutoLootContents and LootSlot then
            LootSlot(slot)
        end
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
