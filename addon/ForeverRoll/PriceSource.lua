local addonName, Addon = ...

-- C13/G7: optional auction value of an item. Nothing here is required: without any price addon every call
-- answers nil and the UI shows nothing. Answers of other addons are never trusted blindly.
-- The order: the average sale price of TSM (what items really sold for), then Auctioneer's market value, then
-- Auctionator (a scan is a snapshot: a single cheap or dear auction moves it a lot). The vendor price comes from the
-- client itself.
local PriceSource = {}
Addon.PriceSource = PriceSource

local type, tonumber, pcall, floor, format = type, tonumber, pcall, math.floor, string.format
local time = time

local CACHE_SECONDS = 60
local MAX_COPPER = 100000 * 10000 -- 100k gold: anything above is treated as garbage
local STALE_SECONDS = 3 * 24 * 3600

local cache = {}

-- a price is a positive, finite number of copper; everything else is "no price"
local function Sane(v)
    v = tonumber(v)
    if not v or v ~= v or v <= 0 or v > MAX_COPPER then
        return nil
    end
    return floor(v + 0.5)
end

local function FromAuctionator(itemID)
    local api = _G["Auctionator"]
    local v1 = type(api) == "table" and type(api.API) == "table" and api.API.v1
    if type(v1) ~= "table" or type(v1.GetAuctionPriceByItemID) ~= "function" then return nil end
    local ok, price = pcall(v1.GetAuctionPriceByItemID, "ForeverRoll", itemID)
    price = ok and Sane(price) or nil
    return price, nil
end

local function FromTSM(itemID)
    local api = _G["TSM_API"]
    if type(api) ~= "table" or type(api.GetCustomPriceValue) ~= "function" then return nil end
    local ok, price = pcall(api.GetCustomPriceValue, "DBRegionSaleAvg", "i:" .. itemID)
    price = ok and Sane(price) or nil
    return price, nil
end

local function ItemLinkOf(itemID)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get then return nil, nil end
    local ok, _, link, _, _, _, _, _, _, _, _, sell = pcall(get, "item:" .. itemID)
    if not ok then return nil, nil end
    return Addon.SafeRead(link), Addon.SafeRead(sell)
end

local function FromAuctioneer(itemID)
    local auc = _G["AucAdvanced"]
    local api = type(auc) == "table" and auc.API
    if type(api) ~= "table" or type(api.GetMarketValue) ~= "function" then return nil end
    local link = ItemLinkOf(itemID)
    local ok, price = pcall(api.GetMarketValue, type(link) == "string" and link or ("item:" .. itemID))
    price = ok and Sane(price) or nil
    return price, nil
end

local SOURCES = {
    { "TSM", FromTSM },
    { "Auctioneer", FromAuctioneer },
    { "Auctionator", FromAuctionator },
}

-- the vendor price of one piece from the client (nil: none, or the item is not loaded yet)
function PriceSource:VendorPrice(itemID)
    itemID = tonumber(itemID)
    if not itemID or itemID <= 0 then return nil end
    local _, sell = ItemLinkOf(itemID)
    return Sane(sell)
end

-- copper, ageInSeconds (nil = unknown), sourceName; nil when there is no usable price
function PriceSource:GetPrice(itemID)
    itemID = tonumber(itemID)
    if not itemID or itemID <= 0 or not Addon:GetConfig().showItemPrice then
        return nil
    end
    local now = time and time() or 0
    local hit = cache[itemID]
    if hit and now - hit.at < CACHE_SECONDS then
        return hit.price, hit.age, hit.source
    end
    local price, age, source
    for _, src in ipairs(SOURCES) do
        local ok, p, a = pcall(src[2], itemID)
        if ok and p then
            price, age, source = p, a, src[1]
            break
        end
    end
    cache[itemID] = { at = now, price = price, age = age, source = source }
    return price, age, source
end

function PriceSource:Invalidate()
    cache = {}
end

function PriceSource:IsStale(age)
    return age ~= nil and age > STALE_SECONDS
end

-- "12g 50s" style; copper below one silver stays in copper
function PriceSource:Format(copper)
    copper = Sane(copper)
    if not copper then return nil end
    local g, s = floor(copper / 10000), floor((copper % 10000) / 100)
    if g >= 100 then return format("%dg", g) end
    if g > 0 then return s > 0 and format("%dg %ds", g, s) or format("%dg", g) end
    if s > 0 then return format("%ds", s) end
    return format("%dc", copper)
end

-- text for a card: the vendor price, then "≈ 12g" from the auction house (greyed and with the age when the price
-- is old; none for soulbound items); nil without any price
function PriceSource:CardText(itemID, count, isBoP)
    if not Addon:GetConfig().showItemPrice then return nil end
    local n = tonumber(count) or 1
    local parts = {}
    local vendor = self:VendorPrice(itemID)
    local vtext = vendor and self:Format(vendor * n)
    if vtext then parts[#parts + 1] = "|cffcbd5e1" .. Addon:L("PRICE_VENDOR", vtext) .. "|r" end
    local price, age = nil, nil
    if not isBoP then price, age = self:GetPrice(itemID) end
    local text = price and self:Format(price * n)
    if text then
        if self:IsStale(age) then
            parts[#parts + 1] = "|cff94a3b8" .. Addon:L("PRICE_APPROX_OLD", text, floor(age / 86400)) .. "|r"
        else
            parts[#parts + 1] = "|cffffd24d" .. Addon:L("PRICE_APPROX", text) .. "|r"
        end
    end
    if #parts == 0 then return nil end
    return table.concat(parts, " |cff64748b·|r ")
end

-- value of the items the run's own character won (copper) and how many of them had a price
function PriceSource:RunValue(run)
    local sum, priced = 0, 0
    local ownKey = Addon:NormalizePlayerKey(run and run.char or Addon:GetPlayerName())
    for _, item in ipairs(run and run.items or {}) do
        if item.winner and Addon:NormalizePlayerKey(item.winner) == ownKey and item.outcome ~= "ALL_PASSED" then
            local price = self:GetPrice(item.itemID)
            if price then
                sum = sum + price * (tonumber(item.count) or 1)
                priced = priced + 1
            end
        end
    end
    return sum, priced
end
