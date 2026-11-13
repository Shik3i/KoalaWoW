local addonName, Addon = ...

local floor, format, strlower, strtrim = math.floor, string.format, string.lower, strtrim
local tostring, tonumber, pairs, wipe = tostring, tonumber, pairs, wipe
local time = time

Addon.name = addonName
Addon.version = "1.0.0"
Addon.pendingItemInfo = {}

local DEFAULT_CONFIG = {
    repDiscountPct = 10,
    ahCutPct = 5,
    depositMode = "manual",
    minAuctionDeposit = 100,
    durationMultiplier = 1,
    riskPeriods = 1,
    getAllCooldownSec = 900, -- 15 minutes server-enforced GetAll cooldown
    batchChunkSize = 300,
    frameBudgetMs = 3.5,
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
end

local function CountTableKeys(tbl)
    local count = 0
    for _ in pairs(tbl) do
        count = count + 1
    end
    return count
end

local function HandleSlashCommand(rawMsg)
    local msg = strtrim and strtrim(rawMsg or "") or (rawMsg or "")
    local cmd, arg = string.match(msg, "^(%S+)%s*(.*)$")
    cmd = cmd and strlower(cmd) or "help"

    if cmd == "test62" then
        local res = Addon.Calculator:CalculateBatch({
            baseCost = 100,
            repDiscountPct = 10,
            totalQuantity = 62,
            maxStackSize = 10,
            targetPostingSize = 10,
            unitBuyoutPrice = 110,
            ahCutPct = 5,
            depositUnitCost = 50,
            minAuctionDeposit = 100,
            durationMultiplier = 1,
            riskPeriods = 1,
            targetRoiPct = 25,
        })
        Addon:Print(format(
            "62x Teleportation Runes | Cost: %s | Deposit: %s | Net(0x): %s (%.2f%% ROI) | Net(1x): %s | 1x BE: %s",
            Addon:FormatCopper(res.totalMaterialCost),
            Addon:FormatCopper(res.upfrontDeposit),
            Addon:FormatCopper(res.netProfit0),
            res.roiPct0,
            Addon:FormatCopper(res.netProfitR),
            Addon:FormatCopper(res.unitBreakEvenR)
        ))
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
        -- ToS-compliant: slash commands are hardware-triggered by Enter keypress,
        -- and Scanner still checks CanSendAuctionQuery() + 15m GetAll cooldown.
        if Addon.Scanner then
            Addon.Scanner:RequestFullScan()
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

    Addon:Print("Commands: /fah test62 | /fah rep <0|10|15|20> | /fah scan | /fah stats | /fah reset")
end

-- Event Dispatcher Frame
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("MERCHANT_SHOW")
eventFrame:RegisterEvent("AUCTION_HOUSE_SHOW")
eventFrame:RegisterEvent("AUCTION_HOUSE_CLOSED")
eventFrame:RegisterEvent("AUCTION_ITEM_LIST_UPDATE")
eventFrame:RegisterEvent("NEW_AUCTION_UPDATE")
eventFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
if C_AuctionHouse then
    eventFrame:RegisterEvent("REPLICATE_ITEM_LIST_UPDATE")
end

local function OnGetItemInfoReceived(itemID, success)
    if not success or not itemID or not Addon.pendingItemInfo[itemID] or not ForeverAHProfitDB then
        return
    end
    Addon.pendingItemInfo[itemID] = nil
    if not GetItemInfo then
        return
    end
    local name, _, _, _, _, _, _, maxStack, _, _, sellPrice = GetItemInfo(itemID)
    if not name then
        return
    end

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
        Addon:Print("Loaded v" .. Addon.version .. " (ToS-compliant, integer-copper). Type /fah for commands.")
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
