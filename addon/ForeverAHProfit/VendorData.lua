local _, Addon = ...

local floor, max, pairs, format = math.floor, math.max, pairs, string.format

local VendorData = {}
Addon.VendorData = VendorData

-- Built-in Classic / WoW: Forever vendor reagents, vials, spices, threads, and recipes.
-- All prices are base integer copper (before faction reputation discount).
Addon.StaticVendorDB = {
    [17031] = { name = "Rune of Teleportation", baseCost = 100, vendorSell = 25, maxStackSize = 10, depositUnit = 50, isLimited = false },
    [17032] = { name = "Rune of Portals", baseCost = 2000, vendorSell = 500, maxStackSize = 10, depositUnit = 100, isLimited = false },
    [3371]  = { name = "Empty Vial", baseCost = 5, vendorSell = 1, maxStackSize = 20, depositUnit = 5, isLimited = false },
    [3372]  = { name = "Leaded Vial", baseCost = 40, vendorSell = 10, maxStackSize = 20, depositUnit = 15, isLimited = false },
    [8925]  = { name = "Crystal Vial", baseCost = 500, vendorSell = 125, maxStackSize = 20, depositUnit = 50, isLimited = false },
    [2678]  = { name = "Mild Spices", baseCost = 10, vendorSell = 2, maxStackSize = 20, depositUnit = 5, isLimited = false },
    [2692]  = { name = "Hot Spices", baseCost = 40, vendorSell = 10, maxStackSize = 20, depositUnit = 10, isLimited = false },
    [3713]  = { name = "Soothing Spices", baseCost = 160, vendorSell = 40, maxStackSize = 20, depositUnit = 20, isLimited = false },
    [2320]  = { name = "Coarse Thread", baseCost = 10, vendorSell = 2, maxStackSize = 20, depositUnit = 5, isLimited = false },
    [2321]  = { name = "Fine Thread", baseCost = 100, vendorSell = 25, maxStackSize = 20, depositUnit = 15, isLimited = false },
    [4291]  = { name = "Silken Thread", baseCost = 500, vendorSell = 125, maxStackSize = 20, depositUnit = 30, isLimited = false },
    [8343]  = { name = "Heavy Silken Thread", baseCost = 2000, vendorSell = 500, maxStackSize = 20, depositUnit = 75, isLimited = false },
    [14341] = { name = "Rune Thread", baseCost = 5000, vendorSell = 1250, maxStackSize = 20, depositUnit = 150, isLimited = false },
    [2604]  = { name = "Red Dye", baseCost = 50, vendorSell = 12, maxStackSize = 20, depositUnit = 10, isLimited = false },
    [4342]  = { name = "Purple Dye", baseCost = 2500, vendorSell = 625, maxStackSize = 20, depositUnit = 80, isLimited = false },
    [1179]  = { name = "Ice Cold Milk", baseCost = 125, vendorSell = 31, maxStackSize = 20, depositUnit = 15, isLimited = false },
    [159]   = { name = "Refreshing Spring Water", baseCost = 5, vendorSell = 1, maxStackSize = 20, depositUnit = 5, isLimited = false },
    [5637]  = { name = "Recipe: Free Action Potion", baseCost = 1800, vendorSell = 450, maxStackSize = 1, depositUnit = 100, isLimited = true },
    [16072] = { name = "Expert Cookbook", baseCost = 10000, vendorSell = 2500, maxStackSize = 1, depositUnit = 250, isLimited = false },
    [16084] = { name = "Expert First Aid - Under Wraps", baseCost = 10000, vendorSell = 2500, maxStackSize = 1, depositUnit = 250, isLimited = false },
}

local REACTION_DISCOUNT_PCT = {
    [6] = 10, -- Honored
    [7] = 15, -- Revered
    [8] = 20, -- Exalted
}

function VendorData:SeedDefaults()
    local db = ForeverAHProfitDB.vendorBuy
    for itemID, entry in pairs(Addon.StaticVendorDB) do
        if not db[itemID] then
            db[itemID] = {
                name = entry.name,
                baseCost = entry.baseCost,
                vendorSell = entry.vendorSell,
                maxStackSize = entry.maxStackSize,
                depositUnit = entry.depositUnit,
                isLimited = entry.isLimited,
            }
        end
    end
end

function VendorData:GetMerchantDiscountPct()
    if not UnitReaction then
        return 0
    end
    local reaction = UnitReaction("npc", "player")
    -- Standard WoW Classic: Honored (6) = 10% (or rank 3 PvP +10% capped); map conservative standing.
    return REACTION_DISCOUNT_PCT[reaction] or 0
end

function VendorData:GetVendorInfo(itemID)
    if ForeverAHProfitDB and ForeverAHProfitDB.vendorBuy and ForeverAHProfitDB.vendorBuy[itemID] then
        return ForeverAHProfitDB.vendorBuy[itemID]
    end
    return Addon.StaticVendorDB[itemID]
end

function VendorData:OnMerchantShow()
    if not GetMerchantNumItems or not GetMerchantItemInfo then
        return
    end

    local numItems = GetMerchantNumItems()
    if not numItems or numItems <= 0 then
        return
    end

    local observedDiscountPct = self:GetMerchantDiscountPct()
    local dbVendor = ForeverAHProfitDB.vendorBuy
    local dbItems = ForeverAHProfitDB.items
    local ahCutPct = ForeverAHProfitDB.config.ahCutPct or 5
    local learnedCount = 0

    for i = 1, numItems do
        local name, _, price, quantity, numAvailable, _, _, extendedCost = GetMerchantItemInfo(i)
        local link = GetMerchantItemLink and GetMerchantItemLink(i) or nil
        local itemID = Addon:GetItemIDFromLink(link)

        -- Guard against alternate currencies (honor, tokens, or item trade-ins via extendedCost)
        local altCostCount = 0
        if GetMerchantItemCostInfo then
            altCostCount = GetMerchantItemCostInfo(i) or 0
        end

        if itemID and price and price > 0 and not extendedCost and altCostCount == 0 then
            local qty = (quantity and quantity > 0) and quantity or 1
            local unitObservedPrice = floor(price / qty)
            -- Normalize back to 0% reputation base cost (with half-up integer rounding)
            local factor = 100 - observedDiscountPct
            local normalizedBase = (factor > 0)
                and floor((unitObservedPrice * 100 + floor(factor / 2)) / factor)
                or unitObservedPrice

            local itemStackCount, sellPrice
            if GetItemInfo then
                local _, _, _, _, _, _, _, stackMax, _, _, itemSell = GetItemInfo(link or itemID)
                itemStackCount = stackMax
                sellPrice = itemSell
            end
            if not itemStackCount then
                Addon.pendingItemInfo[itemID] = true
            end

            local existing = dbVendor[itemID]
            local isLimited = (numAvailable and numAvailable > 0) and true or false

            if not existing then
                dbVendor[itemID] = {
                    name = name or ("Item #" .. itemID),
                    baseCost = normalizedBase,
                    vendorSell = sellPrice or 0,
                    maxStackSize = itemStackCount or 1,
                    depositUnit = max(15, floor((sellPrice or 0) * 0.15)),
                    isLimited = isLimited,
                }
                learnedCount = learnedCount + 1
            else
                existing.baseCost = normalizedBase
                existing.isLimited = existing.isLimited or isLimited
                if sellPrice and sellPrice > 0 then
                    existing.vendorSell = sellPrice
                end
                if itemStackCount and itemStackCount > 0 then
                    existing.maxStackSize = itemStackCount
                end
            end

            -- Alert on profitable limited-supply or high-ROI vendor items
            local ahData = dbItems[itemID]
            if ahData and ahData.minBuyout and ahData.minBuyout > 0 then
                local cut = Addon.Calculator
                    and Addon.Calculator:RoundPctCopper(ahData.minBuyout, ahCutPct)
                    or floor((ahData.minBuyout * ahCutPct + 50) / 100)
                local netAfterCut = ahData.minBuyout - cut
                local spread = netAfterCut - unitObservedPrice
                if spread > 0 and (isLimited or spread >= floor(unitObservedPrice * 0.25)) then
                    local roi = unitObservedPrice > 0 and (spread / unitObservedPrice) * 100 or 0
                    Addon:Print(format(
                        "|cff38bdf8[%s]|r %s: Buy %s -> AH %s (Net +%s, %.1f%% ROI)",
                        isLimited and "LIMITED ARBITRAGE" or "NPC ARBITRAGE",
                        name or ("Item #" .. itemID),
                        Addon:FormatCopper(unitObservedPrice),
                        Addon:FormatCopper(ahData.minBuyout),
                        Addon:FormatCopper(spread),
                        roi
                    ))
                end
            end
        end
    end

    if learnedCount > 0 and Addon.TooltipAndUI and Addon.TooltipAndUI.InvalidateCache then
        Addon.TooltipAndUI:InvalidateCache()
    end
end
