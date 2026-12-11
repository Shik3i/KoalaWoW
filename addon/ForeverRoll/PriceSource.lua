local addonName, Addon = ...

-- C13/G7: optional auction value of an item. Nothing here is required: without any price addon every call
-- answers nil and the UI shows nothing. Answers of other addons are never trusted blindly.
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

-- ForeverAHProfit: public function ForeverAHProfit_GetPrice(itemID) -> copper, timestamp (both optional)
local function FromForeverAHProfit(itemID)
    local fn = _G["ForeverAHProfit_GetPrice"]
    if type(fn) ~= "function" then return nil end
    local ok, price, stamp = pcall(fn, itemID)
    if not ok then return nil end
    price = Sane(price)
    if not price then return nil end
    stamp = tonumber(stamp)
    local age
    if stamp and stamp > 0 and time then
        age = time() - stamp
        if age < 0 then age = nil end
    end
    return price, age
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
    local ok, price = pcall(api.GetCustomPriceValue, "DBMinBuyout", "i:" .. itemID)
    price = ok and Sane(price) or nil
    return price, nil
end

local SOURCES = {
    { "ForeverAHProfit", FromForeverAHProfit },
    { "Auctionator", FromAuctionator },
    { "TSM", FromTSM },
}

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

-- text for a card: "≈ 12g" (greyed and with the age when the price is old); nil without a price
function PriceSource:CardText(itemID, count, isBoP)
    if isBoP then return nil end
    local price, age = self:GetPrice(itemID)
    if not price then return nil end
    local text = self:Format(price * (tonumber(count) or 1))
    if not text then return nil end
    if self:IsStale(age) then
        return "|cff94a3b8" .. Addon:L("PRICE_APPROX_OLD", text, floor(age / 86400)) .. "|r"
    end
    return "|cffffd24d" .. Addon:L("PRICE_APPROX", text) .. "|r"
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
