local addonName, Addon = ...

local floor, max, min, format, strlower, strtrim =
    math.floor, math.max, math.min, string.format, string.lower, strtrim
local tostring, tonumber, pairs, type, wipe = tostring, tonumber, pairs, type, wipe
local time = time

Addon.name = addonName
Addon.version = "1.3.0"

-- both clients expose the item cache under C_Item; the bare global is not there on the Forever client, so every
-- lookup goes through this one adapter (it used to be four separate `if GetItemInfo then` guards that never fired)
local GetItem = (C_Item and C_Item.GetItemInfo) or GetItemInfo
Addon.GetItemInfo = GetItem

-- the market the prices in the cache belong to: realm and faction have separate auction houses
local function MarketKey()
    local realm = GetRealmName and GetRealmName() or "?"
    local faction = UnitFactionGroup and UnitFactionGroup("player") or ""
    return tostring(realm) .. "-" .. tostring(faction)
end
Addon.MarketKey = MarketKey
Addon.pendingItemInfo = {}

local DEFAULT_CONFIG = {
    -- Localization ("AUTO", "enUS", "deDE")
    locale = "AUTO",

    -- Financial & Risk Engine
    repDiscountPct = 10,
    ahCutPct = 5,
    depositMode = "manual",
    minAuctionDeposit = 100,
    durationMultiplier = 1,
    riskPeriods = 1,
    targetRoiPct = 25,
    getAllCooldownSec = 900, -- 15 minutes server-enforced GetAll cooldown
    batchChunkSize = 300,
    frameBudgetMs = 3.5,

    -- Tooltip UI/UX Customization
    tooltipEnabled = true,
    tooltipModifier = "NONE", -- "NONE", "SHIFT", "ALT", "CTRL"
    tooltipCompactMode = false,
    tooltipShowVerdict = true,
    tooltipShowVendorSell = true,
    tooltipShowVendorBuy = true,
    tooltipShowVendorSource = true,
    tooltipShowAHBuyout = true,
    tooltipShowNetProfit = true,
    tooltipShowBreakEven = true,
    tooltipShowTargetPrice = true,
    tooltipShowDeposit = true,
    tooltipShowMarketAlerts = true,

    -- AH Overlay Bar & Alerts Customization
    ahBarEnabled = true,
    ahBarLocked = false,
    ahBarScale = 1.0,
    ahBarAlpha = 0.95,
    ahBarPoint = nil,
    ahShowSellAdvisor = true,
    ahShowScanButton = true,
    ahShowConfigButton = true,
    chatAlertsArbitrage = true,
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

function Addon:ResetConfigToDefaults()
    if not ForeverAHProfitDB then
        return
    end
    ForeverAHProfitDB.config = {}
    CopyDefaults(ForeverAHProfitDB.config, DEFAULT_CONFIG)
    if Addon.TooltipAndUI then
        if Addon.TooltipAndUI.InvalidateCache then
            Addon.TooltipAndUI:InvalidateCache()
        end
        if Addon.TooltipAndUI.RefreshAuctionBarStyle then
            Addon.TooltipAndUI:RefreshAuctionBarStyle()
        end
    end
    if Addon.ConfigUI and Addon.ConfigUI.Refresh then
        Addon.ConfigUI:Refresh()
    end
end

function Addon:Print(msg)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cfff5c542[ForeverAHProfit]|r " .. tostring(msg))
    end
end

function Addon:FormatCopper(copper)
    local value = floor((tonumber(copper) or 0) + 0.5)
    local sign = ""
    if value < 0 then
        sign = "-"
        value = -value
    end
    local g = floor(value / 10000)
    local s = floor((value % 10000) / 100)
    local c = value % 100
    if g > 0 then
        return format("%s%dg %02ds %02dc", sign, g, s, c)
    elseif s > 0 then
        return format("%s%ds %02dc", sign, s, c)
    else
        return format("%s%dc", sign, c)
    end
end

function Addon:GetItemIDFromLink(itemLink)
    if not itemLink then
        return nil
    end
    local idStr = string.match(itemLink, "item:(%d+)")
    return idStr and tonumber(idStr) or nil
end

function Addon:EnsureDB()
    if type(ForeverAHProfitDB) ~= "table" then
        ForeverAHProfitDB = {}
    end
    if type(ForeverAHProfitDB.config) ~= "table" then
        ForeverAHProfitDB.config = {}
    end
    if type(ForeverAHProfitDB.items) ~= "table" then
        ForeverAHProfitDB.items = {}
    end
    if type(ForeverAHProfitDB.vendorBuy) ~= "table" then
        ForeverAHProfitDB.vendorBuy = {}
    end
    if type(ForeverAHProfitDB.meta) ~= "table" then
        ForeverAHProfitDB.meta = {}
    end

    CopyDefaults(ForeverAHProfitDB.config, DEFAULT_CONFIG)
    ForeverAHProfitDB.meta.version = Addon.version
    if GetRealmName then
        ForeverAHProfitDB.meta.realm = GetRealmName()
    end
    if UnitFactionGroup then
        ForeverAHProfitDB.meta.faction = UnitFactionGroup("player")
    end

    -- prices belong to one market: when the realm or the faction changed, the cached buyouts are another market's
    -- and must not be shown (the vendor table is the same everywhere and stays)
    local market = MarketKey()
    if ForeverAHProfitDB.meta.marketKey ~= market then
        ForeverAHProfitDB.meta.marketKey = market
        wipe(ForeverAHProfitDB.items)
        ForeverAHProfitDB.meta.lastFullScan = nil
    end
end

local function CountTableKeys(tbl)
    local count = 0
    for _ in pairs(tbl) do
        count = count + 1
    end
    return count
end

local function HandleLangSlash(rawArg)
    local cfg = ForeverAHProfitDB.config
    local sub = strlower(strtrim and strtrim(rawArg or "") or (rawArg or ""))
    if sub == "" or sub == "auto" then
        cfg.locale = "AUTO"
    elseif sub == "en" or sub == "enus" or sub == "english" then
        cfg.locale = "enUS"
    elseif sub == "de" or sub == "dede" or sub == "deutsch" or sub == "german" then
        cfg.locale = "deDE"
    else
        Addon:Print(Addon:L("MSG_LANG_USAGE"))
        return
    end

    if Addon.TooltipAndUI then
        if Addon.TooltipAndUI.InvalidateCache then Addon.TooltipAndUI:InvalidateCache() end
        if Addon.TooltipAndUI.RefreshAuctionBarStyle then Addon.TooltipAndUI:RefreshAuctionBarStyle() end
    end
    if Addon.ConfigUI and Addon.ConfigUI.Refresh then
        Addon.ConfigUI:Refresh()
    end
    Addon:Print(Addon:L("MSG_LANG_SET", cfg.locale))
end

local function HandleTooltipSlash(rawArg)
    local cfg = ForeverAHProfitDB.config
    local sub, rest = string.match(strlower(rawArg or ""), "^(%S*)%s*(.*)$")
    sub = sub or ""

    if sub == "on" then
        cfg.tooltipEnabled = true
    elseif sub == "off" then
        cfg.tooltipEnabled = false
    elseif sub == "compact" then
        cfg.tooltipCompactMode = not cfg.tooltipCompactMode
        Addon:Print("Tooltip Compact Mode: " .. (cfg.tooltipCompactMode and "ON" or "OFF"))
    elseif sub == "mod" then
        local m = string.upper(rest or "NONE")
        if m == "NONE" or m == "SHIFT" or m == "ALT" or m == "CTRL" then
            cfg.tooltipModifier = m
            Addon:Print("Tooltip Modifier Key set to " .. m .. ".")
        else
            Addon:Print("Usage: /fah tooltip mod <none|shift|alt|ctrl>")
            return
        end
    else
        Addon:Print("Usage: /fah tooltip [on|off|compact|mod <none|shift|alt|ctrl>]")
        return
    end

    if Addon.TooltipAndUI and Addon.TooltipAndUI.InvalidateCache then
        Addon.TooltipAndUI:InvalidateCache()
    end
    if Addon.ConfigUI and Addon.ConfigUI.Refresh then
        Addon.ConfigUI:Refresh()
    end
end

local function HandleBarSlash(rawArg)
    local cfg = ForeverAHProfitDB.config
    local sub, rest = string.match(strlower(rawArg or ""), "^(%S*)%s*(.*)$")
    sub = sub or ""

    if sub == "on" then
        cfg.ahBarEnabled = true
    elseif sub == "off" then
        cfg.ahBarEnabled = false
    elseif sub == "lock" then
        cfg.ahBarLocked = true
        Addon:Print("AH Overlay Bar locked.")
    elseif sub == "unlock" then
        cfg.ahBarLocked = false
        Addon:Print("AH Overlay Bar unlocked (drag to move).")
    elseif sub == "reset" then
        cfg.ahBarPoint = nil
        cfg.ahBarScale = 1.0
        cfg.ahBarAlpha = 0.95
        Addon:Print("AH Overlay Bar position & scale reset.")
    elseif sub == "scale" then
        local s = tonumber(rest)
        if s and s >= 0.6 and s <= 1.6 then
            cfg.ahBarScale = s
            Addon:Print(format("AH Overlay Bar scale set to %.2f.", s))
        else
            Addon:Print("Usage: /fah bar scale <0.6 - 1.6>")
            return
        end
    else
        Addon:Print("Usage: /fah bar [on|off|lock|unlock|reset|scale <0.6-1.6>]")
        return
    end

    if Addon.TooltipAndUI and Addon.TooltipAndUI.RefreshAuctionBarStyle then
        Addon.TooltipAndUI:RefreshAuctionBarStyle()
    end
    if Addon.ConfigUI and Addon.ConfigUI.Refresh then
        Addon.ConfigUI:Refresh()
    end
end

local function HandleSlashCommand(rawMsg)
    local msg = strtrim and strtrim(rawMsg or "") or (rawMsg or "")
    local cmd, arg = string.match(msg, "^(%S+)%s*(.*)$")
    cmd = cmd and strlower(cmd) or "help"

    if cmd == "config" or cmd == "ui" or cmd == "options" or cmd == "settings" then
        if Addon.ConfigUI and Addon.ConfigUI.Toggle then
            Addon.ConfigUI:Toggle()
        end
        return
    end

    if cmd == "lang" or cmd == "locale" or cmd == "sprache" then
        HandleLangSlash(arg)
        return
    end

    if cmd == "tooltip" or cmd == "tt" then
        HandleTooltipSlash(arg)
        return
    end

    if cmd == "bar" or cmd == "hud" then
        HandleBarSlash(arg)
        return
    end

    if cmd == "rep" then
        local pct = tonumber(arg)
        if pct == 0 or pct == 10 or pct == 15 or pct == 20 then
            ForeverAHProfitDB.config.repDiscountPct = pct
            if Addon.TooltipAndUI and Addon.TooltipAndUI.InvalidateCache then
                Addon.TooltipAndUI:InvalidateCache()
            end
            Addon:Print("Reputation discount set to " .. pct .. "%.")
        else
            Addon:Print("Usage: /fah rep <0|10|15|20>")
        end
        return
    end

    if cmd == "scan" then
        -- a click (button or Enter) is the trigger; the scanner still waits for CanSendAuctionQuery and the
        -- 15-minute GetAll cooldown. "reset" clears a cooldown that an aborted scan left behind.
        if Addon.Scanner then
            if arg == "reset" then
                Addon.Scanner:ResetCooldown()
                Addon:Print(Addon:L("SCAN_COOLDOWN_RESET"))
            else
                Addon.Scanner:RequestFullScan()
            end
        end
        return
    end

    if cmd == "stats" then
        local itemCount = CountTableKeys(ForeverAHProfitDB.items)
        local vendorCount = CountTableKeys(ForeverAHProfitDB.vendorBuy)
        local cdRemaining = Addon.Scanner and Addon.Scanner:GetCooldownRemaining() or 0
        Addon:Print(format(
            "Tracked AH Items: %d | Vendor Items: %d | Full Scan Cooldown: %ds",
            itemCount,
            vendorCount,
            cdRemaining
        ))
        return
    end

    if cmd == "reset" then
        wipe(ForeverAHProfitDB.items)
        if Addon.TooltipAndUI and Addon.TooltipAndUI.InvalidateCache then
            Addon.TooltipAndUI:InvalidateCache()
        end
        Addon:Print("Cleared cached AH item prices (vendor database preserved).")
        return
    end

    Addon:Print("Commands: /fah config | /fah lang [auto|en|de] | /fah tooltip [compact|mod] | /fah bar [lock|unlock|scale] | /fah scan [reset] | /fah stats")
end

-- Event Dispatcher Frame
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("MERCHANT_SHOW")
eventFrame:RegisterEvent("AUCTION_HOUSE_SHOW")
eventFrame:RegisterEvent("AUCTION_HOUSE_CLOSED")
-- events of the classic auction house; unknown to the Forever client, where registering them is an error
pcall(eventFrame.RegisterEvent, eventFrame, "AUCTION_ITEM_LIST_UPDATE")
pcall(eventFrame.RegisterEvent, eventFrame, "NEW_AUCTION_UPDATE")
eventFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
if C_AuctionHouse then
    eventFrame:RegisterEvent("REPLICATE_ITEM_LIST_UPDATE")
end

local function OnGetItemInfoReceived(itemID, success)
    if not success or not itemID or not Addon.pendingItemInfo[itemID] or not ForeverAHProfitDB then
        return
    end
    if not GetItem then
        return
    end
    local name, _, _, _, _, _, _, maxStack, _, _, sellPrice = GetItem(itemID)
    if not name then
        return -- the answer is not usable yet: keep the flag so the next event retries
    end

    local touched = false
    local ahEntry = ForeverAHProfitDB.items and ForeverAHProfitDB.items[itemID]
    if ahEntry then
        ahEntry.name = name
        if sellPrice and sellPrice > 0 then
            ahEntry.vendorSell = sellPrice
            ahEntry.depositUnit = math.max(15, floor(sellPrice * 0.15))
        end
        if maxStack and maxStack > 0 then
            ahEntry.maxStackSize = maxStack
        end
        touched = true
    end

    local vendorEntry = ForeverAHProfitDB.vendorBuy and ForeverAHProfitDB.vendorBuy[itemID]
    if vendorEntry then
        vendorEntry.name = name
        if sellPrice and sellPrice > 0 then
            vendorEntry.vendorSell = sellPrice
        end
        if maxStack and maxStack > 0 then
            vendorEntry.maxStackSize = maxStack
        end
        touched = true
    end

    -- the flag is cleared only when an entry was actually written: clearing it up front lost the answer of every
    -- item whose entry is committed later (the scan aggregates after the coroutine ends)
    if touched then
        Addon.pendingItemInfo[itemID] = nil
    end

    if Addon.TooltipAndUI and Addon.TooltipAndUI.InvalidateCache then
        Addon.TooltipAndUI:InvalidateCache()
    end
end

eventFrame:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "ADDON_LOADED" and arg1 == addonName then
        Addon:EnsureDB()
        if Addon.VendorData and Addon.VendorData.SeedDefaults then
            Addon.VendorData:SeedDefaults()
        end
        if Addon.TooltipAndUI and Addon.TooltipAndUI.Init then
            Addon.TooltipAndUI:Init()
        end
        Addon:Print(Addon:L(
            "MSG_LOADED",
            Addon.version,
            Addon.GetEffectiveLocale and Addon:GetEffectiveLocale() or "enUS"
        ))
    elseif event == "MERCHANT_SHOW" then
        if Addon.VendorData and Addon.VendorData.OnMerchantShow then
            Addon.VendorData:OnMerchantShow()
        end
    elseif event == "AUCTION_HOUSE_SHOW" then
        if Addon.Scanner and Addon.Scanner.OnAuctionHouseShow then
            Addon.Scanner:OnAuctionHouseShow()
        end
        if Addon.TooltipAndUI and Addon.TooltipAndUI.AttachAuctionBar then
            Addon.TooltipAndUI:AttachAuctionBar()
        end
    elseif event == "AUCTION_HOUSE_CLOSED" then
        if Addon.Scanner and Addon.Scanner.OnAuctionHouseClosed then
            Addon.Scanner:OnAuctionHouseClosed()
        end
        if Addon.TooltipAndUI and Addon.TooltipAndUI.OnAuctionHouseClosed then
            Addon.TooltipAndUI:OnAuctionHouseClosed()
        end
    elseif event == "AUCTION_ITEM_LIST_UPDATE" then
        if Addon.Scanner and Addon.Scanner.OnAuctionListUpdate then
            Addon.Scanner:OnAuctionListUpdate()
        end
    elseif event == "NEW_AUCTION_UPDATE" then
        if Addon.TooltipAndUI and Addon.TooltipAndUI.OnNewAuctionUpdate then
            Addon.TooltipAndUI:OnNewAuctionUpdate()
        end
    elseif event == "REPLICATE_ITEM_LIST_UPDATE" then
        if Addon.Scanner and Addon.Scanner.OnReplicateListUpdate then
            Addon.Scanner:OnReplicateListUpdate()
        end
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        OnGetItemInfoReceived(arg1, arg2)
    end
end)

SLASH_FOREVERAHPROFIT1 = "/fah"
SLASH_FOREVERAHPROFIT2 = "/foreverah"
SlashCmdList["FOREVERAHPROFIT"] = HandleSlashCommand
