local _, Addon = ...

local floor, ceil, max = math.floor, math.ceil, math.max

local Calculator = {}
Addon.Calculator = Calculator

local function Round(num)
    if num >= 0 then
        return floor(num + 0.5)
    end
    return ceil(num - 0.5)
end

function Calculator:GetEffectiveUnitCost(baseCostCopper, repDiscountPct)
    local base = max(0, Round(baseCostCopper or 0))
    local rep = max(0, Round(repDiscountPct or 0))
    if rep > 100 then
        rep = 100
    end
    return floor((base * (100 - rep)) / 100)
end

function Calculator:CalculateStackSplit(totalQty, postingSize, depositUnitCost, minDeposit, durationMult)
    local qty = max(1, floor(totalQty or 1))
    local stackSize = max(1, floor(postingSize or 1))
    local unitDeposit = max(0, Round(depositUnitCost or 0)) * max(1, Round(durationMult or 1))
    local minSlot = max(0, Round(minDeposit or 100))

    local fullStacksCount = floor(qty / stackSize)
    local remainderCount = qty % stackSize
    local totalAuctionsCreated = fullStacksCount + (remainderCount > 0 and 1 or 0)

    local fullStackDeposit = fullStacksCount > 0 and max(minSlot, stackSize * unitDeposit) or 0
    local remainderStackDeposit = remainderCount > 0 and max(minSlot, remainderCount * unitDeposit) or 0
    local totalDeposit = (fullStacksCount * fullStackDeposit) + remainderStackDeposit

    return {
        fullStacksCount = fullStacksCount,
        remainderCount = remainderCount,
        totalAuctionsCreated = totalAuctionsCreated,
        fullStackDeposit = fullStackDeposit,
        remainderStackDeposit = remainderStackDeposit,
        totalDeposit = totalDeposit,
        singleRemainderAlert = (remainderCount == 1 and unitDeposit < minSlot),
    }
end

function Calculator:CalculateBatch(params)
    local baseCost = max(0, Round(params.baseCost or 0))
    local repDiscountPct = max(0, Round(params.repDiscountPct or 0))
    local totalQty = max(1, floor(params.totalQuantity or 1))
    local maxStackSize = max(1, floor(params.maxStackSize or 1))
    local postingSize = max(1, floor(params.targetPostingSize or maxStackSize))
    if postingSize > maxStackSize then
        postingSize = maxStackSize
    end

    local unitBuyout = max(0, Round(params.unitBuyoutPrice or 0))
    local ahCutPct = (params.ahCutPct == 15) and 15 or 5
    local keepPct = 100 - ahCutPct
    local depositUnitCost = max(0, Round(params.depositUnitCost or 0))
    local minDeposit = max(0, Round(params.minAuctionDeposit or 100))
    local durationMult = max(1, Round(params.durationMultiplier or 1))
    local riskPeriods = max(0, floor(params.riskPeriods or 1))
    local targetRoiPct = max(0, params.targetRoiPct or 25)

    local effectiveUnitCost = self:GetEffectiveUnitCost(baseCost, repDiscountPct)
    local split = self:CalculateStackSplit(totalQty, postingSize, depositUnitCost, minDeposit, durationMult)

    local totalMaterialCost = totalQty * effectiveUnitCost
    local upfrontDeposit = split.totalDeposit
    local totalLockedCapital = totalMaterialCost + upfrontDeposit

    local grossRevenue = totalQty * unitBuyout
    local ahCut = Round((grossRevenue * ahCutPct) / 100)
    local netPayout0 = grossRevenue - ahCut
    local netProfit0 = netPayout0 - totalMaterialCost
    local netProfitR = netProfit0 - (riskPeriods * upfrontDeposit)

    local roiPct0 = totalMaterialCost > 0 and (netProfit0 / totalMaterialCost) * 100 or 0
    local roiPctR = totalMaterialCost > 0 and (netProfitR / totalMaterialCost) * 100 or 0

    local unitBreakEven0 = ceil((effectiveUnitCost * 100) / keepPct)
    local totalCostWithR = totalMaterialCost + (riskPeriods * upfrontDeposit)
    local unitBreakEvenR = ceil((totalCostWithR * 100) / (totalQty * keepPct))
    local targetProfit = Round((totalMaterialCost * targetRoiPct) / 100)
    local unitTargetPriceR = ceil(((totalCostWithR + targetProfit) * 100) / (totalQty * keepPct))

    return {
        effectiveUnitCost = effectiveUnitCost,
        stackSplit = split,
        totalMaterialCost = totalMaterialCost,
        upfrontDeposit = upfrontDeposit,
        totalLockedCapital = totalLockedCapital,
        grossRevenue = grossRevenue,
        ahCut = ahCut,
        netPayout0 = netPayout0,
        netProfit0 = netProfit0,
        netProfitR = netProfitR,
        roiPct0 = roiPct0,
        roiPctR = roiPctR,
        unitBreakEven0 = unitBreakEven0,
        unitBreakEvenR = unitBreakEvenR,
        unitTargetPriceR = unitTargetPriceR,
    }
end

-- Zero-GC tooltip evaluation writing into a pre-allocated result table
function Calculator:EvaluateTooltipItem(itemID, stackCount, vendorSell, maxStack, out)
    local cfg = ForeverAHProfitDB.config
    local ahData = ForeverAHProfitDB.items[itemID]
    local vendorInfo = Addon.VendorData and Addon.VendorData:GetVendorInfo(itemID) or nil

    local ahMin = ahData and ahData.minBuyout or 0
    if ahMin == 0 and Addon.Scanner then
        ahMin = Addon.Scanner:GetFallbackPrice(itemID)
    end

    local baseBuy = vendorInfo and vendorInfo.baseCost or 0
    local repPct = baseBuy > 0 and (cfg.repDiscountPct or 10) or 0
    local effectiveBuy = baseBuy > 0 and self:GetEffectiveUnitCost(baseBuy, repPct) or 0
    local effectiveCost = baseBuy > 0 and effectiveBuy or (vendorSell or 0)

    local qty = max(1, stackCount or 1)
    local mStack = max(1, maxStack or (vendorInfo and vendorInfo.maxStackSize) or 1)
    local depUnit = (ahData and ahData.depositUnit)
        or (vendorInfo and vendorInfo.depositUnit)
        or max(15, floor((vendorSell or 0) * 0.15))

    local ahCutPct = cfg.ahCutPct or 5
    local keepPct = 100 - ahCutPct
    local minSlot = cfg.minAuctionDeposit or 100
    local stackDep = max(minSlot, qty * depUnit)

    local ahCutUnit = ahMin > 0 and Round((ahMin * ahCutPct) / 100) or 0
    local netUnit0 = ahMin > 0 and (ahMin - ahCutUnit - effectiveCost) or 0
    local roiPct0 = (ahMin > 0 and effectiveCost > 0) and (netUnit0 / effectiveCost) * 100 or 0

    local batchCost = qty * effectiveCost
    local netBatch1 = (ahMin * qty) - Round(((ahMin * qty) * ahCutPct) / 100) - batchCost - stackDep
    local unitBreakEven1 = effectiveCost > 0
        and ceil(((batchCost + stackDep) * 100) / (qty * keepPct))
        or 0

    local verdict = "NO AH DATA"
    local r, g, b = 0.65, 0.70, 0.78

    if ahMin > 0 and vendorSell and vendorSell > ahMin then
        verdict = "VENDOR IT!"
        r, g, b = 0.96, 0.77, 0.26
    elseif ahMin > 0 then
        if baseBuy > 0 and netUnit0 > 0 then
            if netBatch1 < 0 then
                verdict = "HIGH DEPOSIT RISK"
                r, g, b = 0.96, 0.62, 0.04
            else
                verdict = "NPC ARBITRAGE"
                r, g, b = 0.22, 0.74, 0.97
            end
        elseif netUnit0 > 0 then
            if netBatch1 < 0 then
                verdict = "HIGH DEPOSIT RISK"
                r, g, b = 0.96, 0.62, 0.04
            else
                verdict = "AH PROFIT"
                r, g, b = 0.06, 0.73, 0.51
            end
        else
            verdict = "HIGH DEPOSIT RISK"
            r, g, b = 0.96, 0.25, 0.37
        end
    end

    out.itemID = itemID
    out.vendorSell = vendorSell or 0
    out.vendorBuyBase = baseBuy
    out.effectiveVendorBuy = effectiveBuy
    out.ahMinBuyout = ahMin
    out.netProfitUnit0 = netUnit0
    out.roiPct0 = roiPct0
    out.unitBreakEven1 = unitBreakEven1
    out.stackDeposit = stackDep
    out.maxStackSize = mStack
    out.verdict = verdict
    out.vr = r
    out.vg = g
    out.vb = b
    return out
end
