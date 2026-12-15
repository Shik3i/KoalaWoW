local _, Addon = ...

local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min

local Calculator = {}
Addon.Calculator = Calculator

local MAX_COPPER = 9999999999 -- 999,999g 99s 99c
local MAX_QUANTITY = 1000000

local function ClampInt(val, minVal, maxVal, fallback)
    local n = tonumber(val)
    if not n or n ~= n or n == math.huge or n == -math.huge then
        return fallback
    end
    local truncated = (n >= 0) and floor(n) or ceil(n)
    if truncated < minVal then
        return minVal
    end
    if truncated > maxVal then
        return maxVal
    end
    return truncated
end

-- Pure integer half-up percentage rounding matching web/js/engine.js
local function RoundPctCopper(amountCopper, pct)
    local amount = max(0, ClampInt(amountCopper, 0, MAX_COPPER, 0))
    local p = ClampInt(pct, 0, 100, 0)
    return floor((amount * p + 50) / 100)
end

function Calculator:RoundPctCopper(amountCopper, pct)
    return RoundPctCopper(amountCopper, pct)
end

function Calculator:GetEffectiveUnitCost(baseCostCopper, repDiscountPct)
    local base = ClampInt(baseCostCopper, 0, MAX_COPPER, 0)
    local rep = ClampInt(repDiscountPct, 0, 100, 0)
    return floor((base * (100 - rep)) / 100)
end

function Calculator:DeriveClassicDepositUnit(vendorSellCopper)
    local sell = ClampInt(vendorSellCopper, 0, MAX_COPPER, 0)
    return max(1, floor((sell * 15) / 100))
end

function Calculator:CalculateStackSplit(totalQty, postingSize, depositUnitCost, minDeposit, durationMult)
    local qty = ClampInt(totalQty, 1, MAX_QUANTITY, 1)
    local stackSize = ClampInt(postingSize, 1, MAX_QUANTITY, 1)
    local unitDeposit = ClampInt(depositUnitCost, 0, MAX_COPPER, 0) * ClampInt(durationMult, 1, 4, 1)
    local minSlot = ClampInt(minDeposit, 0, MAX_COPPER, 100)

    local fullStacksCount = floor(qty / stackSize)
    local remainderCount = qty % stackSize
    local totalAuctionsCreated = fullStacksCount + (remainderCount > 0 and 1 or 0)

    local fullStackDeposit = fullStacksCount > 0 and max(minSlot, stackSize * unitDeposit) or 0
    local remainderStackDeposit = remainderCount > 0 and max(minSlot, remainderCount * unitDeposit) or 0
    local totalDeposit = (fullStacksCount * fullStackDeposit) + remainderStackDeposit

    return {
        totalQuantity = qty,
        targetPostingSize = stackSize,
        fullStacksCount = fullStacksCount,
        remainderCount = remainderCount,
        totalAuctionsCreated = totalAuctionsCreated,
        fullStackDeposit = fullStackDeposit,
        remainderStackDeposit = remainderStackDeposit,
        totalDeposit = totalDeposit,
        singleRemainderAlert = (remainderCount == 1 and unitDeposit < minSlot),
    }
end

local function ComputePerStackPayout(unitBuyout, split, ahCutPct)
    local fullStackGross = split.targetPostingSize * unitBuyout
    local fullStackCut = split.fullStacksCount > 0 and RoundPctCopper(fullStackGross, ahCutPct) or 0
    local remGross = split.remainderCount * unitBuyout
    local remCut = split.remainderCount > 0 and RoundPctCopper(remGross, ahCutPct) or 0

    local grossRevenue = split.totalQuantity * unitBuyout
    local ahCut = (split.fullStacksCount * fullStackCut) + remCut
    return grossRevenue, ahCut, (grossRevenue - ahCut)
end

local function FindExactRequiredUnitPrice(requiredNetCopper, split, ahCutPct)
    if requiredNetCopper <= 0 then
        return 0
    end
    local keepPct = 100 - ahCutPct
    local unitPrice = ceil((requiredNetCopper * 100) / (split.totalQuantity * keepPct))
    for _ = 1, 6 do
        local _, _, netPayout = ComputePerStackPayout(unitPrice, split, ahCutPct)
        if netPayout >= requiredNetCopper then
            break
        end
        unitPrice = unitPrice + 1
    end
    return unitPrice
end

function Calculator:CalculateBatch(params)
    local baseCost = ClampInt(params.baseCost, 0, MAX_COPPER, 0)
    local repDiscountPct = ClampInt(params.repDiscountPct, 0, 20, 0)
    local totalQty = ClampInt(params.totalQuantity, 1, MAX_QUANTITY, 1)
    local maxStackSize = ClampInt(params.maxStackSize, 1, MAX_QUANTITY, 1)
    local postingSize = ClampInt(params.targetPostingSize or maxStackSize, 1, maxStackSize, maxStackSize)

    local unitBuyout = ClampInt(params.unitBuyoutPrice, 0, MAX_COPPER, 0)
    local ahCutPct = (params.ahCutPct == 15) and 15 or 5
    local keepPct = 100 - ahCutPct
    local depositMode = (params.depositMode == "classic_formula") and "classic_formula" or "manual"
    local vendorSell = ClampInt(params.vendorSell or 0, 0, MAX_COPPER, 0)
    local depositUnitCost = (depositMode == "classic_formula")
        and self:DeriveClassicDepositUnit(vendorSell)
        or ClampInt(params.depositUnitCost, 0, MAX_COPPER, 0)
    local minDeposit = ClampInt(params.minAuctionDeposit ~= nil and params.minAuctionDeposit or 100, 0, MAX_COPPER, 100)
    local durationMult = ClampInt(params.durationMultiplier, 1, 4, 1)
    local riskPeriods = ClampInt(params.riskPeriods, 0, 10, 1)
    local targetRoiRaw = tonumber(params.targetRoiPct ~= nil and params.targetRoiPct or 25) or 25
    local targetRoiPct = max(0, min(10000, targetRoiRaw))

    local effectiveUnitCost = self:GetEffectiveUnitCost(baseCost, repDiscountPct)
    local split = self:CalculateStackSplit(totalQty, postingSize, depositUnitCost, minDeposit, durationMult)

    local totalMaterialCost = totalQty * effectiveUnitCost
    local upfrontDeposit = split.totalDeposit
    local totalLockedCapital = totalMaterialCost + upfrontDeposit

    local grossRevenue, ahCut, netPayout0 = ComputePerStackPayout(unitBuyout, split, ahCutPct)
    local netProfit0 = netPayout0 - totalMaterialCost
    local netProfitR = netProfit0 - (riskPeriods * upfrontDeposit)

    local roiPct0 = totalMaterialCost > 0 and (netProfit0 / totalMaterialCost) * 100 or 0
    local roiPctR = totalMaterialCost > 0 and (netProfitR / totalMaterialCost) * 100 or 0

    local unitBreakEven0 = effectiveUnitCost > 0 and ceil((effectiveUnitCost * 100) / keepPct) or 0
    if unitBreakEven0 > 0 then
        for _ = 1, 6 do
            if (unitBreakEven0 - RoundPctCopper(unitBreakEven0, ahCutPct)) >= effectiveUnitCost then
                break
            end
            unitBreakEven0 = unitBreakEven0 + 1
        end
    end

    local totalCostWithR = totalMaterialCost + (riskPeriods * upfrontDeposit)
    local unitBreakEvenR = FindExactRequiredUnitPrice(totalCostWithR, split, ahCutPct)
    local targetProfit = floor((totalMaterialCost * targetRoiPct) / 100 + 0.5)
    local unitTargetPriceR = FindExactRequiredUnitPrice(totalCostWithR + targetProfit, split, ahCutPct)

    return {
        isZeroCost = (totalMaterialCost == 0),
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

    local ahMin = (ahData and ahData.minBuyout and ahData.minBuyout > 0) and ahData.minBuyout or 0
    if ahMin == 0 and Addon.Scanner then
        ahMin = Addon.Scanner:GetFallbackPrice(itemID)
    end

    local baseBuy = vendorInfo and vendorInfo.baseCost or 0
    local repPct = baseBuy > 0 and (cfg.repDiscountPct or 10) or 0
    local effectiveBuy = baseBuy > 0 and self:GetEffectiveUnitCost(baseBuy, repPct) or 0
    local effectiveCost = baseBuy > 0 and effectiveBuy or (vendorSell or 0)

    local qty = max(1, ClampInt(stackCount, 1, MAX_QUANTITY, 1))
    local mStack = max(1, ClampInt(maxStack or (vendorInfo and vendorInfo.maxStackSize) or 1, 1, MAX_QUANTITY, 1))
    local useClassic = (cfg.depositMode == "classic_formula")
    local depUnit = useClassic
        and self:DeriveClassicDepositUnit(vendorSell or (vendorInfo and vendorInfo.vendorSell) or 0)
        or ((ahData and ahData.depositUnit)
            or (vendorInfo and vendorInfo.depositUnit)
            or self:DeriveClassicDepositUnit(vendorSell or (vendorInfo and vendorInfo.vendorSell) or 0))

    local ahCutPct = (cfg.ahCutPct == 15) and 15 or 5
    local minSlot = cfg.minAuctionDeposit or 100
    local stackDep = max(minSlot, qty * depUnit)

    local ahCutUnit = ahMin > 0 and RoundPctCopper(ahMin, ahCutPct) or 0
    local netUnit0 = ahMin > 0 and (ahMin - ahCutUnit - effectiveCost) or 0
    local roiPct0 = (ahMin > 0 and effectiveCost > 0) and (netUnit0 / effectiveCost) * 100 or 0

    local batchCost = qty * effectiveCost
    local stackCut = ahMin > 0 and RoundPctCopper(ahMin * qty, ahCutPct) or 0
    local netBatch1 = (ahMin * qty) - stackCut - batchCost - stackDep

    local targetRoiPct = max(0, min(10000, tonumber(cfg.targetRoiPct) or 25))
    local unitBreakEven1 = 0
    local unitTargetPrice1 = 0
    if (batchCost + stackDep) > 0 then
        local split = self:CalculateStackSplit(qty, mStack, depUnit, minSlot, cfg.durationMultiplier or 1)
        unitBreakEven1 = FindExactRequiredUnitPrice(batchCost + stackDep, split, ahCutPct)
        local targetProfit = floor((batchCost * targetRoiPct) / 100 + 0.5)
        unitTargetPrice1 = FindExactRequiredUnitPrice(batchCost + stackDep + targetProfit, split, ahCutPct)
    end

    local verdict = "NO AH DATA"
    local r, g, b = 0.65, 0.70, 0.78

    -- both routes net to the pocket: the auction keeps the buyout less the cut, so a raw comparison against the
    -- vendor price called every margin inside the cut an auction profit (and the other way round by luck)
    local ahNetUnit = ahMin > 0 and (ahMin - RoundPctCopper(ahMin, ahCutPct)) or 0
    if ahMin > 0 and vendorSell and vendorSell > ahNetUnit then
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
            verdict = "LOSS / OVERPRICED"
            r, g, b = 0.96, 0.25, 0.37
        end
    end

    local lastSeenTs = (ahData and ahData.lastSeenTimestamp) or 0
    local ageSec = (lastSeenTs > 0 and time) and max(0, time() - lastSeenTs) or 0
    local isStale = (lastSeenTs > 0 and ageSec > 7200)
    local numListings = (ahData and ahData.numListings) or 0
    local secondMin = (ahData and ahData.secondMinBuyout) or 0
    local refPrice = (secondMin > 0) and secondMin or ((ahData and ahData.medianPrice) or 0)
    local baitPct = (refPrice > ahMin and ahMin > 0) and floor(((refPrice - ahMin) * 100) / refPrice + 0.5) or 0
    local isLowLiquidity = (numListings == 1 and ahMin > 0)
    local isBaitPrice = (baitPct > 35)

    out.itemID = itemID
    out.isZeroCost = (effectiveCost == 0)
    out.vendorSell = (vendorSell and vendorSell > 0) and vendorSell or (vendorInfo and vendorInfo.vendorSell or 0)
    out.vendorBuyBase = baseBuy
    out.effectiveVendorBuy = effectiveBuy
    out.vendorSource = vendorInfo and vendorInfo.vendors or nil
    out.isLimitedVendor = vendorInfo and vendorInfo.isLimited or false
    out.verifiedLive = (vendorInfo and vendorInfo.verifiedLive) or (ahData and ahData.verifiedLive) or false
    out.ahMinBuyout = ahMin
    out.secondMinBuyout = secondMin
    out.numListings = numListings
    out.totalVolume = (ahData and ahData.totalVolume) or 0
    out.lastSeenTimestamp = lastSeenTs
    out.ageSeconds = ageSec
    out.isStale = isStale
    out.isLowLiquidity = isLowLiquidity
    out.isBaitPrice = isBaitPrice
    out.baitDiscountPct = baitPct
    out.netProfitUnit0 = netUnit0
    out.netBatch1 = netBatch1
    out.roiPct0 = roiPct0
    out.unitBreakEven1 = unitBreakEven1
    out.unitTargetPrice1 = unitTargetPrice1
    out.targetRoiPct = targetRoiPct
    out.stackDeposit = stackDep
    out.maxStackSize = mStack
    out.verdict = verdict
    out.vr = r
    out.vg = g
    out.vb = b
    return out
end
