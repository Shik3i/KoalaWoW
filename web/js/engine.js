/**
 * Core Integer-Copper Auction House Financial, Stack-Splitting, and Deposit Risk Engine.
 * All monetary amounts are represented in integer copper (1g = 100s = 10,000c)
 * to guarantee zero IEEE-754 floating-point drift.
 */

import { MAX_COPPER, toSafeInt } from './currency.js';
import { VENDOR_BY_ID } from './vendorDatabase.js';

export const MAX_QUANTITY = 1_000_000;
export const MAX_ROI_PCT = 10_000;
export const MAX_RISK_PERIODS = 10;
export const MAX_DURATION_MULTIPLIER = 4;

/**
 * Derives Classic/Forever 12h base unit deposit cost from an item's NPC vendor sell price (15%).
 * Scales by durationMultiplier (1x / 2x / 4x for 12h / 24h / 48h) with per-slot min floor applied in split.
 * The addon's Calculator:DeriveClassicDepositUnit uses the same floor of 1 copper; web/js/luaParser.js
 * imports this function so the export and the simulator never disagree.
 * @param {number} vendorSellCopper
 * @returns {number}
 */
export function deriveClassicDepositUnitCost(vendorSellCopper) {
  const sell = toSafeInt(vendorSellCopper, { min: 0, max: MAX_COPPER, fallback: 0 });
  return Math.max(1, Math.floor((sell * 15) / 100));
}

/**
 * Classifies a scan timestamp without building any display strings (hot path for 15k+ items).
 * `evaluateScanAge` and `analyzeMarketDatabase` both use this one classification.
 * @param {number} lastSeenTimestamp
 * @param {number} [nowEpochSec]
 * @returns {{ status: 'UNKNOWN'|'FRESH'|'AGING'|'STALE', ageSeconds: number|null, isStale: boolean }}
 */
export function classifyScanAge(lastSeenTimestamp, nowEpochSec = Math.floor(Date.now() / 1000)) {
  const ts = Math.trunc(Number(lastSeenTimestamp) || 0);
  if (ts <= 0) {
    return { status: 'UNKNOWN', ageSeconds: null, isStale: false };
  }
  const now = Math.trunc(Number(nowEpochSec) || Math.floor(Date.now() / 1000));
  const ageSeconds = Math.max(0, now - ts);
  if (ageSeconds < 1800) return { status: 'FRESH', ageSeconds, isStale: false };
  if (ageSeconds <= 7200) return { status: 'AGING', ageSeconds, isStale: false };
  return { status: 'STALE', ageSeconds, isStale: true };
}

/**
 * Evaluates how stale an AH market scan snapshot is relative to current Unix epoch seconds.
 * @param {number} lastSeenTimestamp
 * @param {number} [nowEpochSec]
 */
export function evaluateScanAge(lastSeenTimestamp, nowEpochSec = Math.floor(Date.now() / 1000)) {
  const { status, ageSeconds, isStale } = classifyScanAge(lastSeenTimestamp, nowEpochSec);
  if (status === 'UNKNOWN') {
    return {
      status,
      badge: '⚪ Unscanned',
      label: 'No Timestamp',
      ageSeconds,
      isStale,
    };
  }
  if (status === 'FRESH') {
    const mins = Math.max(1, Math.floor(ageSeconds / 60));
    return {
      status,
      badge: `🟢 Fresh (${mins}m)`,
      label: 'Fresh (<30m)',
      ageSeconds,
      isStale,
    };
  }
  if (status === 'AGING') {
    const mins = Math.floor(ageSeconds / 60);
    return {
      status,
      badge: `🟡 Aging (${mins}m)`,
      label: 'Aging (30m–2h)',
      ageSeconds,
      isStale,
    };
  }
  const hours = Math.max(2, Math.floor(ageSeconds / 3600));
  return {
    status,
    badge: `🔴 Stale (${hours}h+)`,
    label: 'Stale (>2h — Verify Live!)',
    ageSeconds,
    isStale,
  };
}

/**
 * Detects low-liquidity single-listing markets and outlier/bait undercuts (>35% below 2nd min/median).
 * @param {{ minBuyout?: number, secondMinBuyout?: number, medianPrice?: number, numListings?: number }} item
 */
export function evaluateMarketAnomaly(item) {
  const minBuyout = Math.trunc(Number(item?.minBuyout) || 0);
  const secondMinBuyout = Math.trunc(Number(item?.secondMinBuyout) || 0);
  const medianPrice = Math.trunc(Number(item?.medianPrice) || 0);
  const numListings = Math.trunc(Number(item?.numListings) || 0);

  const isLowLiquidity = numListings === 1 && minBuyout > 0;
  const refPrice = secondMinBuyout > 0 ? secondMinBuyout : medianPrice > 0 ? medianPrice : 0;
  const baitDiscountPct =
    refPrice > minBuyout && minBuyout > 0
      ? Math.round(((refPrice - minBuyout) * 100) / refPrice)
      : 0;
  const isBaitPrice = baitDiscountPct > 35;

  return {
    isLowLiquidity,
    isBaitPrice,
    baitDiscountPct,
    refPrice,
    liquidityWarning: isLowLiquidity ? '[LOW LIQUIDITY: Only 1 listing!]' : '',
    baitWarning: isBaitPrice ? `[SNIPE / BAIT ALERT: -${baitDiscountPct}% vs 2nd/Med]` : '',
  };
}

/**
 * Pure integer half-up percentage rounding: floor((amount * pct + 50) / 100).
 * Matches WoW's integer copper AH cut rounding without floating-point drift.
 * @param {number} amountCopper
 * @param {number} pct
 * @returns {number}
 */
export function roundPctCopper(amountCopper, pct) {
  const amount = Math.max(0, Math.trunc(Number(amountCopper) || 0));
  const p = Math.max(0, Math.min(100, Math.trunc(Number(pct) || 0)));
  return Math.floor((amount * p + 50) / 100);
}

/**
 * Computes effective acquisition unit cost after faction reputation discount.
 * @param {number} baseCostCopper
 * @param {number} repDiscountPct - 0, 10, 15, or 20
 * @returns {number} Integer copper
 */
export function calculateEffectiveUnitCost(baseCostCopper, repDiscountPct = 0) {
  const base = toSafeInt(baseCostCopper, { min: 0, max: MAX_COPPER, fallback: 0 });
  const rep = toSafeInt(repDiscountPct, { min: 0, max: 100, fallback: 0 });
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
  const qty = toSafeInt(totalQuantity, { min: 1, max: MAX_QUANTITY, fallback: 1 });
  const stackSize = toSafeInt(targetPostingSize, { min: 1, max: MAX_QUANTITY, fallback: 1 });
  const unitDepositBase = toSafeInt(depositUnitCost, { min: 0, max: MAX_COPPER, fallback: 0 });
  const minDeposit = toSafeInt(minAuctionDeposit, { min: 0, max: MAX_COPPER, fallback: 0 });
  const durMult = toSafeInt(durationMultiplier, { min: 1, max: 4, fallback: 1 });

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
 * Computes exact per-stack AH cut and net payout for a given unit buyout price.
 * WoW calculates the 5%/15% AH cut per individual auction sold, NOT on the batch sum.
 * @param {number} unitBuyoutPrice
 * @param {{ totalQuantity: number, targetPostingSize: number, fullStacksCount: number, remainderCount: number }} stackSplit
 * @param {number} ahCutPct
 */
export function computePerStackPayout(unitBuyoutPrice, stackSplit, ahCutPct) {
  const unitPrice = Math.max(0, Math.trunc(Number(unitBuyoutPrice) || 0));
  const fullStackGross = stackSplit.targetPostingSize * unitPrice;
  const fullStackAhCut = stackSplit.fullStacksCount > 0 ? roundPctCopper(fullStackGross, ahCutPct) : 0;
  const remainderStackGross = stackSplit.remainderCount * unitPrice;
  const remainderStackAhCut =
    stackSplit.remainderCount > 0 ? roundPctCopper(remainderStackGross, ahCutPct) : 0;

  const grossRevenue = stackSplit.totalQuantity * unitPrice;
  const ahCut = stackSplit.fullStacksCount * fullStackAhCut + remainderStackAhCut;
  const netPayout = grossRevenue - ahCut;

  return {
    grossRevenue,
    fullStackAhCut,
    remainderStackAhCut,
    ahCut,
    netPayout,
  };
}

function findExactRequiredUnitPrice(requiredNetCopper, stackSplit, ahCutPct) {
  if (requiredNetCopper <= 0) return 0;
  const keepPct = 100 - ahCutPct;
  let unitPrice = Math.ceil((requiredNetCopper * 100) / (stackSplit.totalQuantity * keepPct));

  // Verify against per-stack half-up AH cut rounding (can differ by 1c on small stacks)
  for (let i = 0; i < 6; i += 1) {
    const payout = computePerStackPayout(unitPrice, stackSplit, ahCutPct);
    if (payout.netPayout >= requiredNetCopper) {
      break;
    }
    unitPrice += 1;
  }
  return unitPrice;
}

function formatRoiLabel(netProfit, totalMaterialCost, roiPct) {
  if (totalMaterialCost > 0) {
    return `${roiPct >= 0 ? '+' : ''}${roiPct.toFixed(2)}%`;
  }
  if (netProfit > 0) return '∞ (Pure Farm)';
  if (netProfit < 0) return '-100% (Deposit Loss)';
  return '0.00%';
}

/**
 * Computes full batch financials, ROI, break-even pricing, target ROI pricing,
 * recovery ratio, and a multi-period risk matrix (0x..5x expirations).
 * @param {object} params
 * @param {{ includeRiskMatrix?: boolean }} [options]
 * @returns {object}
 */
export function calculateBatchSimulation(params, options = {}) {
  const includeRiskMatrix = options.includeRiskMatrix !== false;

  const baseCost = toSafeInt(params.baseCost, { min: 0, max: MAX_COPPER, fallback: 0 });
  const repDiscountPct = toSafeInt(params.repDiscountPct, { min: 0, max: 20, fallback: 0 });
  const totalQuantity = toSafeInt(params.totalQuantity, { min: 1, max: MAX_QUANTITY, fallback: 1 });
  const maxStackSize = toSafeInt(params.maxStackSize, { min: 1, max: MAX_QUANTITY, fallback: 1 });
  const targetPostingSize = Math.min(
    maxStackSize,
    toSafeInt(params.targetPostingSize ?? maxStackSize, {
      min: 1,
      max: MAX_QUANTITY,
      fallback: maxStackSize,
    }),
  );
  const unitBuyoutPrice = toSafeInt(params.unitBuyoutPrice, { min: 0, max: MAX_COPPER, fallback: 0 });
  const ahCutPct = Number(params.ahCutPct) === 15 ? 15 : 5;
  const keepPct = 100 - ahCutPct;
  const depositMode = params.depositMode === 'classic_formula' ? 'classic_formula' : 'manual';
  const vendorSell = toSafeInt(params.vendorSell ?? 0, { min: 0, max: MAX_COPPER, fallback: 0 });
  const depositUnitCost =
    depositMode === 'classic_formula'
      ? deriveClassicDepositUnitCost(vendorSell)
      : toSafeInt(params.depositUnitCost, { min: 0, max: MAX_COPPER, fallback: 0 });
  const minAuctionDeposit = toSafeInt(params.minAuctionDeposit ?? 100, {
    min: 0,
    max: MAX_COPPER,
    fallback: 100,
  });
  const durationMultiplier = [1, 2, MAX_DURATION_MULTIPLIER].includes(Number(params.durationMultiplier))
    ? Number(params.durationMultiplier)
    : 1;
  const riskPeriods = toSafeInt(params.riskPeriods, { min: 0, max: MAX_RISK_PERIODS, fallback: 0 });
  const targetRoiRaw = Number(params.targetRoiPct ?? 25);
  const targetRoiPct = Number.isFinite(targetRoiRaw)
    ? Math.min(MAX_ROI_PCT, Math.max(0, targetRoiRaw))
    : 25;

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
  const isZeroCost = totalMaterialCost === 0;

  // Revenue & Profit (Per-Stack AH Cut)
  const payout = computePerStackPayout(unitBuyoutPrice, stackSplit, ahCutPct);
  const { grossRevenue, fullStackAhCut, remainderStackAhCut, ahCut, netPayout: netPayout0 } = payout;
  const naiveBatchAhCut = roundPctCopper(grossRevenue, ahCutPct);

  const netProfit0 = netPayout0 - totalMaterialCost;
  const unitNetProfit0 = totalQuantity > 0 ? netProfit0 / totalQuantity : 0;

  const netProfitR = netProfit0 - riskPeriods * upfrontDeposit;
  const unitNetProfitR = totalQuantity > 0 ? netProfitR / totalQuantity : 0;

  const roiPct0 = totalMaterialCost > 0 ? (netProfit0 / totalMaterialCost) * 100 : 0;
  const roiPctR = totalMaterialCost > 0 ? (netProfitR / totalMaterialCost) * 100 : 0;
  const marginPct0 = grossRevenue > 0 ? (netProfit0 / grossRevenue) * 100 : 0;
  const marginPctR = grossRevenue > 0 ? (netProfitR / grossRevenue) * 100 : 0;

  const roiLabel0 = formatRoiLabel(netProfit0, totalMaterialCost, roiPct0);
  const roiLabelR = formatRoiLabel(netProfitR, totalMaterialCost, roiPctR);

  // Break-even engine (0x and Rx, verified against per-stack AH cut rounding)
  let unitBreakEven0 = effectiveUnitCost > 0 ? Math.ceil((effectiveUnitCost * 100) / keepPct) : 0;
  if (unitBreakEven0 > 0) {
    for (let i = 0; i < 6; i += 1) {
      if (unitBreakEven0 - roundPctCopper(unitBreakEven0, ahCutPct) >= effectiveUnitCost) break;
      unitBreakEven0 += 1;
    }
  }
  const stackBreakEven0 = unitBreakEven0 * targetPostingSize;
  const batchBreakEven0 = Math.ceil((totalMaterialCost * 100) / keepPct);

  const computeBreakEvenForRisk = (r) => {
    const totalCostWithDeposits = totalMaterialCost + r * upfrontDeposit;
    const batchBreakEven = Math.ceil((totalCostWithDeposits * 100) / keepPct);
    const unitBreakEven = findExactRequiredUnitPrice(totalCostWithDeposits, stackSplit, ahCutPct);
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
  const unitTargetPriceR = findExactRequiredUnitPrice(requiredNetAtR, stackSplit, ahCutPct);
  const stackTargetPriceR = unitTargetPriceR * targetPostingSize;

  // Recovery ratio (sales needed to cover 1 expiration)
  const recoveryRatio = netProfit0 > 0 ? upfrontDeposit / netProfit0 : Infinity;

  // Multi-period risk matrix (0x..5x)
  const riskMatrix = [];
  if (includeRiskMatrix) {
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
        roiLabel: formatRoiLabel(netProfit, totalMaterialCost, roiPct),
        marginPct,
        unitBreakEven: be.unitBreakEven,
        stackBreakEven: be.stackBreakEven,
        batchBreakEven: be.batchBreakEven,
        isProfitable: netProfit > 0,
        isSelected: r === riskPeriods,
      });
    }
  }

  return {
    inputs: {
      baseCost,
      vendorSell,
      repDiscountPct,
      totalQuantity,
      maxStackSize,
      targetPostingSize,
      unitBuyoutPrice,
      ahCutPct,
      depositMode,
      depositUnitCost,
      minAuctionDeposit,
      durationMultiplier,
      riskPeriods,
      targetRoiPct,
    },
    isZeroCost,
    effectiveUnitCost,
    stackSplit,
    capital: {
      totalMaterialCost,
      upfrontDeposit,
      totalLockedCapital,
    },
    profit: {
      grossRevenue,
      fullStackAhCut,
      remainderStackAhCut,
      ahCut,
      naiveBatchAhCut,
      netPayout0,
      netProfit0,
      unitNetProfit0,
      netProfitR,
      unitNetProfitR,
      roiPct0,
      roiPctR,
      roiLabel0,
      roiLabelR,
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
  const repDiscountPct = toSafeInt(options.repDiscountPct ?? 10, { min: 0, max: 20, fallback: 10 });
  const ahCutPct = Number(options.ahCutPct) === 15 ? 15 : 5;
  const keepPct = 100 - ahCutPct;
  const depositMode = options.depositMode === 'classic_formula' ? 'classic_formula' : 'manual';
  const minAuctionDeposit = toSafeInt(options.minAuctionDeposit ?? 100, {
    min: 0,
    max: MAX_COPPER,
    fallback: 100,
  });
  const durationMultiplier = [1, 2, MAX_DURATION_MULTIPLIER].includes(Number(options.durationMultiplier))
    ? Number(options.durationMultiplier)
    : 1;
  const nowEpochSec = Math.trunc(Number(options.nowEpochSec) || Math.floor(Date.now() / 1000));

  const results = new Array(items.length);
  for (let i = 0; i < items.length; i += 1) {
    const rawItem = items[i];
    const builtin = VENDOR_BY_ID[rawItem.itemID];
    const vendorBuy = rawItem.vendorBuy > 0 ? rawItem.vendorBuy : (builtin ? builtin.baseCost : 0);
    const vendorSell = rawItem.vendorSell > 0 ? rawItem.vendorSell : (builtin ? builtin.vendorSell : 0);
    const maxStackSize = Math.max(1, rawItem.maxStackSize || (builtin ? builtin.maxStackSize : 1));
    const depositUnitCost =
      depositMode === 'classic_formula'
        ? deriveClassicDepositUnitCost(vendorSell)
        : rawItem.depositUnitCost > 0
          ? rawItem.depositUnitCost
          : builtin
            ? builtin.depositUnitCost
            : deriveClassicDepositUnitCost(vendorSell);
    const vendors = rawItem.vendors || (builtin ? builtin.vendors : '');
    const nameDE = rawItem.nameDE || (builtin ? builtin.nameDE : '');
    const category = rawItem.category || (builtin ? builtin.category : '');
    const isLimited = Boolean(rawItem.isLimited || (builtin && builtin.isLimited));

    const item = builtin
      ? {
          ...rawItem,
          vendorBuy,
          vendorSell,
          maxStackSize,
          depositUnitCost,
          vendors,
          nameDE,
          category,
          isLimited,
        }
      : rawItem;

    const hasVendorBuy = vendorBuy > 0;
    const hasAHPrice = item.minBuyout > 0;
    const stackSize = maxStackSize;

    const baseAcquisitionCost = hasVendorBuy ? vendorBuy : vendorSell;
    const effectiveCost = hasVendorBuy
      ? calculateEffectiveUnitCost(baseAcquisitionCost, repDiscountPct)
      : Math.max(0, Math.trunc(Number(baseAcquisitionCost) || 0));

    const totalMaterialCost = stackSize * effectiveCost;
    // A deposit is only payable for a stack that can actually be posted: an item without AH price data
    // is never listed, so charging it the min-slot floor would invent a loss that cannot happen.
    const depositApplicable = hasAHPrice;
    const stackDeposit = depositApplicable
      ? Math.max(
          minAuctionDeposit,
          stackSize * Math.max(0, Math.trunc(Number(depositUnitCost) || 0)) * durationMultiplier,
        )
      : 0;
    const grossRevenue = stackSize * item.minBuyout;
    const ahCut = roundPctCopper(grossRevenue, ahCutPct);
    const netPayout0 = grossRevenue - ahCut;
    const stackNetProfit0 = netPayout0 - totalMaterialCost;
    const stackNetProfit1 = stackNetProfit0 - stackDeposit;

    const roiPct0 = totalMaterialCost > 0 ? (stackNetProfit0 / totalMaterialCost) * 100 : 0;
    const roiPct1 = totalMaterialCost > 0 ? (stackNetProfit1 / totalMaterialCost) * 100 : 0;
    const roiLabel0 = formatRoiLabel(stackNetProfit0, totalMaterialCost, roiPct0);

    const requiredNet1 = totalMaterialCost + stackDeposit;
    // Without a payable deposit there is no 1x-risk break-even to show; the UI prints "—" for it.
    let unitBreakEven1 = 0;
    if (depositApplicable && requiredNet1 > 0) {
      unitBreakEven1 = Math.ceil((requiredNet1 * 100) / (stackSize * keepPct));
      for (let k = 0; k < 6; k += 1) {
        const g = stackSize * unitBreakEven1;
        if (g - roundPctCopper(g, ahCutPct) >= requiredNet1) break;
        unitBreakEven1 += 1;
      }
    }

    const vendorShuffleUnitProfit =
      hasAHPrice && item.vendorSell > item.minBuyout ? item.vendorSell - item.minBuyout : 0;

    const unitNetProfit0 = Math.round(stackNetProfit0 / stackSize);
    const unitNetProfit1 = Math.round(stackNetProfit1 / stackSize);

    // Scan staleness & bait/liquidity checks (fast path for 15k+ items, no display strings built)
    const scanAge = classifyScanAge(rawItem.lastSeenTimestamp, nowEpochSec);

    const numListings = Math.trunc(Number(rawItem.numListings) || 0);
    const secondMinBuyout = Math.trunc(Number(rawItem.secondMinBuyout) || 0);
    const medianPrice = Math.trunc(Number(rawItem.medianPrice) || 0);
    const refPrice = secondMinBuyout > 0 ? secondMinBuyout : medianPrice;
    const baitDiscountPct =
      refPrice > item.minBuyout && item.minBuyout > 0
        ? Math.round(((refPrice - item.minBuyout) * 100) / refPrice)
        : 0;
    const isLowLiquidity = numListings === 1 && hasAHPrice;
    const isBaitPrice = baitDiscountPct > 35;

    let verdict = 'AH PROFIT';
    if (vendorShuffleUnitProfit > 0) {
      verdict = 'VENDOR IT!';
    } else if (!hasAHPrice) {
      verdict = 'NO AH DATA';
    } else if (hasVendorBuy && stackNetProfit0 > 0) {
      verdict = stackNetProfit1 < 0 ? 'HIGH DEPOSIT RISK' : 'NPC ARBITRAGE';
    } else if (stackNetProfit0 <= 0) {
      verdict = 'LOSS / OVERPRICED';
    } else if (stackNetProfit1 < 0) {
      verdict = 'HIGH DEPOSIT RISK';
    }

    results[i] = {
      ...item,
      effectiveVendorBuy: hasVendorBuy ? effectiveCost : 0,
      vendorShuffleUnitProfit,
      isVendorShuffle: vendorShuffleUnitProfit > 0,
      isNpcArbitrage: hasVendorBuy && hasAHPrice && stackNetProfit0 > 0,
      isZeroCost: totalMaterialCost === 0,
      unitNetProfit0,
      unitNetProfit1,
      stackNetProfit0,
      stackNetProfit1,
      stackDeposit,
      roiPct0,
      roiPct1,
      roiLabel0,
      unitBreakEven1,
      recoveryRatio: stackNetProfit0 > 0 ? stackDeposit / stackNetProfit0 : Infinity,
      depositApplicable,
      scanAgeStatus: scanAge.status,
      scanAgeSeconds: scanAge.ageSeconds,
      isStale: scanAge.isStale,
      isLowLiquidity,
      isBaitPrice,
      baitDiscountPct,
      verdict,
    };
  }

  return results;
}
