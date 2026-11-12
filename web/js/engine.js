/**
 * Core Integer-Copper Auction House Financial, Stack-Splitting, and Deposit Risk Engine.
 * All monetary amounts are represented in integer copper (1g = 100s = 10,000c)
 * to guarantee zero IEEE-754 floating-point drift.
 */

/**
 * Computes effective acquisition unit cost after faction reputation discount.
 * @param {number} baseCostCopper
 * @param {number} repDiscountPct - 0, 10, 15, or 20
 * @returns {number} Integer copper
 */
export function calculateEffectiveUnitCost(baseCostCopper, repDiscountPct = 0) {
  const base = Math.max(0, Math.round(Number(baseCostCopper) || 0));
  const rep = Math.min(100, Math.max(0, Math.round(Number(repDiscountPct) || 0)));
  return Math.floor((base * (100 - rep)) / 100);
}

/**
 * Computes stack-splitting layout and per-stack deposit risk.
 * @param {object} params
 * @returns {object}
 */
export function calculateStackSplit({
  totalQuantity,
  targetPostingSize,
  depositUnitCost,
  minAuctionDeposit = 100,
  durationMultiplier = 1,
}) {
  const qty = Math.max(1, Math.floor(Number(totalQuantity) || 1));
  const stackSize = Math.max(1, Math.floor(Number(targetPostingSize) || 1));
  const unitDepositBase = Math.max(0, Math.round(Number(depositUnitCost) || 0));
  const minDeposit = Math.max(0, Math.round(Number(minAuctionDeposit) || 0));
  const durMult = Math.max(1, Math.round(Number(durationMultiplier) || 1));

  const effectiveUnitDeposit = unitDepositBase * durMult;
  const fullStacksCount = Math.floor(qty / stackSize);
  const remainderCount = qty % stackSize;
  const totalAuctionsCreated = fullStacksCount + (remainderCount > 0 ? 1 : 0);

  const rawFullStackDeposit = stackSize * effectiveUnitDeposit;
  const fullStackDeposit = fullStacksCount > 0 ? Math.max(minDeposit, rawFullStackDeposit) : 0;

  const rawRemainderDeposit = remainderCount * effectiveUnitDeposit;
  const remainderStackDeposit = remainderCount > 0 ? Math.max(minDeposit, rawRemainderDeposit) : 0;

  const totalDeposit =
    fullStacksCount * fullStackDeposit + (remainderCount > 0 ? remainderStackDeposit : 0);

  const fullStackUnitDeposit = fullStacksCount > 0 ? fullStackDeposit / stackSize : 0;
  const remainderUnitDeposit = remainderCount > 0 ? remainderStackDeposit / remainderCount : 0;

  const hitsFullStackMinFloor = fullStacksCount > 0 && rawFullStackDeposit < minDeposit;
  const hitsRemainderMinFloor = remainderCount > 0 && rawRemainderDeposit < minDeposit;
  const singleRemainderAlert = remainderCount === 1 && effectiveUnitDeposit < minDeposit;
  const recommendedFullStackQty = fullStacksCount * stackSize;

  return {
    totalQuantity: qty,
    targetPostingSize: stackSize,
    effectiveUnitDeposit,
    minAuctionDeposit: minDeposit,
    durationMultiplier: durMult,
    fullStacksCount,
    remainderCount,
    totalAuctionsCreated,
    fullStackDeposit,
    remainderStackDeposit,
    totalDeposit,
    fullStackUnitDeposit,
    remainderUnitDeposit,
    hitsFullStackMinFloor,
    hitsRemainderMinFloor,
    singleRemainderAlert,
    recommendedFullStackQty,
  };
}

/**
 * Computes full batch financials, ROI, break-even pricing, target ROI pricing,
 * recovery ratio, and a multi-period risk matrix (0x..5x expirations).
 * @param {object} params
 * @returns {object}
 */
export function calculateBatchSimulation(params) {
  const baseCost = Math.max(0, Math.round(Number(params.baseCost) || 0));
  const repDiscountPct = Math.min(20, Math.max(0, Math.round(Number(params.repDiscountPct) || 0)));
  const totalQuantity = Math.max(1, Math.floor(Number(params.totalQuantity) || 1));
  const maxStackSize = Math.max(1, Math.floor(Number(params.maxStackSize) || 1));
  const targetPostingSize = Math.min(
    maxStackSize,
    Math.max(1, Math.floor(Number(params.targetPostingSize) || maxStackSize)),
  );
  const unitBuyoutPrice = Math.max(0, Math.round(Number(params.unitBuyoutPrice) || 0));
  const ahCutPct = Number(params.ahCutPct) === 15 ? 15 : 5;
  const keepPct = 100 - ahCutPct;
  const depositUnitCost = Math.max(0, Math.round(Number(params.depositUnitCost) || 0));
  const minAuctionDeposit = Math.max(0, Math.round(Number(params.minAuctionDeposit ?? 100) || 0));
  const durationMultiplier = [1, 2, 4].includes(Number(params.durationMultiplier))
    ? Number(params.durationMultiplier)
    : 1;
  const riskPeriods = Math.min(10, Math.max(0, Math.floor(Number(params.riskPeriods) || 0)));
  const targetRoiPct = Math.max(0, Number(params.targetRoiPct ?? 25) || 0);

  const effectiveUnitCost = calculateEffectiveUnitCost(baseCost, repDiscountPct);
  const stackSplit = calculateStackSplit({
    totalQuantity,
    targetPostingSize,
    depositUnitCost,
    minAuctionDeposit,
    durationMultiplier,
  });

  // Capital breakdown
  const totalMaterialCost = totalQuantity * effectiveUnitCost;
  const upfrontDeposit = stackSplit.totalDeposit;
  const totalLockedCapital = totalMaterialCost + upfrontDeposit;

  // Revenue & Profit
  const grossRevenue = totalQuantity * unitBuyoutPrice;
  const ahCut = Math.round((grossRevenue * ahCutPct) / 100);
  const netPayout0 = grossRevenue - ahCut;
  const netProfit0 = netPayout0 - totalMaterialCost;
  const unitNetProfit0 = totalQuantity > 0 ? netProfit0 / totalQuantity : 0;

  const netProfitR = netProfit0 - riskPeriods * upfrontDeposit;
  const unitNetProfitR = totalQuantity > 0 ? netProfitR / totalQuantity : 0;

  const roiPct0 = totalMaterialCost > 0 ? (netProfit0 / totalMaterialCost) * 100 : 0;
  const roiPctR = totalMaterialCost > 0 ? (netProfitR / totalMaterialCost) * 100 : 0;
  const marginPct0 = grossRevenue > 0 ? (netProfit0 / grossRevenue) * 100 : 0;
  const marginPctR = grossRevenue > 0 ? (netProfitR / grossRevenue) * 100 : 0;

  // Break-even engine (0x and Rx)
  const unitBreakEven0 = Math.ceil((effectiveUnitCost * 100) / keepPct);
  const stackBreakEven0 = unitBreakEven0 * targetPostingSize;
  const batchBreakEven0 = Math.ceil((totalMaterialCost * 100) / keepPct);

  const computeBreakEvenForRisk = (r) => {
    const totalCostWithDeposits = totalMaterialCost + r * upfrontDeposit;
    const batchBreakEven = Math.ceil((totalCostWithDeposits * 100) / keepPct);
    const unitBreakEven = Math.ceil((totalCostWithDeposits * 100) / (totalQuantity * keepPct));
    const stackBreakEven = unitBreakEven * targetPostingSize;
    return {
      totalCostWithDeposits,
      batchBreakEven,
      unitBreakEven,
      stackBreakEven,
    };
  };

  const selectedRiskBreakEven = computeBreakEvenForRisk(riskPeriods);

  // Target ROI price at R expirations
  const targetProfitCopper = Math.round((totalMaterialCost * targetRoiPct) / 100);
  const requiredNetAtR = totalMaterialCost + targetProfitCopper + riskPeriods * upfrontDeposit;
  const unitTargetPriceR = Math.ceil((requiredNetAtR * 100) / (totalQuantity * keepPct));
  const stackTargetPriceR = unitTargetPriceR * targetPostingSize;

  // Recovery ratio (sales needed to cover 1 expiration)
  const recoveryRatio = netProfit0 > 0 ? upfrontDeposit / netProfit0 : Infinity;

  // Multi-period risk matrix (0x..5x)
  const riskMatrix = [];
  for (let r = 0; r <= 5; r += 1) {
    const cumulativeDepositLost = r * upfrontDeposit;
    const netProfit = netProfit0 - cumulativeDepositLost;
    const roiPct = totalMaterialCost > 0 ? (netProfit / totalMaterialCost) * 100 : 0;
    const marginPct = grossRevenue > 0 ? (netProfit / grossRevenue) * 100 : 0;
    const be = computeBreakEvenForRisk(r);
    riskMatrix.push({
      riskPeriods: r,
      cumulativeDepositLost,
      netProfit,
      roiPct,
      marginPct,
      unitBreakEven: be.unitBreakEven,
      stackBreakEven: be.stackBreakEven,
      batchBreakEven: be.batchBreakEven,
      isProfitable: netProfit > 0,
      isSelected: r === riskPeriods,
    });
  }

  return {
    inputs: {
      baseCost,
      repDiscountPct,
      totalQuantity,
      maxStackSize,
      targetPostingSize,
      unitBuyoutPrice,
      ahCutPct,
      depositUnitCost,
      minAuctionDeposit,
      durationMultiplier,
      riskPeriods,
      targetRoiPct,
    },
    effectiveUnitCost,
    stackSplit,
    capital: {
      totalMaterialCost,
      upfrontDeposit,
      totalLockedCapital,
    },
    profit: {
      grossRevenue,
      ahCut,
      netPayout0,
      netProfit0,
      unitNetProfit0,
      netProfitR,
      unitNetProfitR,
      roiPct0,
      roiPctR,
      marginPct0,
      marginPctR,
    },
    pricing: {
      unitBreakEven0,
      stackBreakEven0,
      batchBreakEven0,
      unitBreakEvenR: selectedRiskBreakEven.unitBreakEven,
      stackBreakEvenR: selectedRiskBreakEven.stackBreakEven,
      batchBreakEvenR: selectedRiskBreakEven.batchBreakEven,
      unitTargetPriceR,
      stackTargetPriceR,
      targetProfitCopper,
      recoveryRatio,
    },
    riskMatrix,
  };
}

/**
 * Evaluates all items from a parsed ForeverAHProfitDB against current rep discount,
 * AH cut, and deposit risk settings for the Arbitrage & Market Cockpit.
 * @param {Array<object>} items
 * @param {object} [options]
 * @returns {Array<object>}
 */
export function analyzeMarketDatabase(items, options = {}) {
  const repDiscountPct = Number(options.repDiscountPct ?? 10);
  const ahCutPct = Number(options.ahCutPct) === 15 ? 15 : 5;
  const minAuctionDeposit = Math.max(0, Math.round(Number(options.minAuctionDeposit ?? 100)));
  const durationMultiplier = [1, 2, 4].includes(Number(options.durationMultiplier))
    ? Number(options.durationMultiplier)
    : 1;

  return items.map((item) => {
    const hasVendorBuy = item.vendorBuy > 0;
    const hasAHPrice = item.minBuyout > 0;
    const stackSize = Math.max(1, item.maxStackSize || 1);

    const baseAcquisitionCost = hasVendorBuy ? item.vendorBuy : item.vendorSell;
    const sim = calculateBatchSimulation({
      baseCost: baseAcquisitionCost,
      repDiscountPct: hasVendorBuy ? repDiscountPct : 0,
      totalQuantity: stackSize,
      maxStackSize: stackSize,
      targetPostingSize: stackSize,
      unitBuyoutPrice: item.minBuyout,
      ahCutPct,
      depositUnitCost: item.depositUnitCost,
      minAuctionDeposit,
      durationMultiplier,
      riskPeriods: 1,
      targetRoiPct: 25,
    });

    const vendorShuffleUnitProfit =
      hasAHPrice && item.vendorSell > item.minBuyout ? item.vendorSell - item.minBuyout : 0;

    const unitNetProfit0 = Math.round(sim.profit.unitNetProfit0);
    const unitNetProfit1 = Math.round(sim.profit.unitNetProfitR);

    let verdict = 'AH PROFIT';
    if (vendorShuffleUnitProfit > 0) {
      verdict = 'VENDOR IT!';
    } else if (!hasAHPrice) {
      verdict = 'NO AH DATA';
    } else if (hasVendorBuy && sim.profit.netProfit0 > 0) {
      verdict = sim.profit.netProfitR < 0 ? 'HIGH DEPOSIT RISK' : 'NPC ARBITRAGE';
    } else if (sim.profit.netProfit0 <= 0) {
      verdict = 'LOSS / OVERPRICED';
    } else if (sim.profit.netProfitR < 0) {
      verdict = 'HIGH DEPOSIT RISK';
    }

    return {
      ...item,
      effectiveVendorBuy: hasVendorBuy
        ? calculateEffectiveUnitCost(item.vendorBuy, repDiscountPct)
        : 0,
      vendorShuffleUnitProfit,
      isVendorShuffle: vendorShuffleUnitProfit > 0,
      isNpcArbitrage: hasVendorBuy && hasAHPrice && sim.profit.netProfit0 > 0,
      unitNetProfit0,
      unitNetProfit1,
      stackNetProfit0: sim.profit.netProfit0,
      stackNetProfit1: sim.profit.netProfitR,
      stackDeposit: sim.capital.upfrontDeposit,
      roiPct0: sim.profit.roiPct0,
      roiPct1: sim.profit.roiPctR,
      unitBreakEven1: sim.pricing.unitBreakEvenR,
      recoveryRatio: sim.pricing.recoveryRatio,
      verdict,
    };
  });
}
