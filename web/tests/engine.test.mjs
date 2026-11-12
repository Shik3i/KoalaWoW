import test from 'node:test';
import assert from 'node:assert/strict';
import { formatCopperText, gscToCopper } from '../js/currency.js';
import {
  calculateBatchSimulation,
  calculateEffectiveUnitCost,
  calculateStackSplit,
} from '../js/engine.js';

test('currency formatting and conversions use exact integer copper', () => {
  assert.equal(gscToCopper(1, 15, 1), 11501);
  assert.equal(formatCopperText(5580), '55s 80c');
  assert.equal(formatCopperText(899, { showPlus: true }), '+8s 99c');
  assert.equal(formatCopperText(-2201, { showPlus: true }), '-22s 01c');
  assert.equal(formatCopperText(148), '1s 48c');
  assert.equal(formatCopperText(11501), '1g 15s 01c');
});

test('reputation discounts compute exact integer floor copper', () => {
  assert.equal(calculateEffectiveUnitCost(100, 0), 100);
  assert.equal(calculateEffectiveUnitCost(100, 10), 90);
  assert.equal(calculateEffectiveUnitCost(100, 15), 85);
  assert.equal(calculateEffectiveUnitCost(100, 20), 80);
});

test('62x Rune of Teleportation benchmark matches every copper metric', () => {
  const result = calculateBatchSimulation({
    baseCost: 100,
    repDiscountPct: 10,
    totalQuantity: 62,
    maxStackSize: 10,
    targetPostingSize: 10,
    unitBuyoutPrice: 110,
    ahCutPct: 5,
    depositUnitCost: 50,
    minAuctionDeposit: 100,
    durationMultiplier: 1,
    riskPeriods: 1,
    targetRoiPct: 25,
  });

  // Stack split: 6x10 + 1x2 = 7 auctions, 31s total deposit
  assert.equal(result.stackSplit.fullStacksCount, 6);
  assert.equal(result.stackSplit.remainderCount, 2);
  assert.equal(result.stackSplit.totalAuctionsCreated, 7);
  assert.equal(result.stackSplit.fullStackDeposit, 500);
  assert.equal(result.stackSplit.remainderStackDeposit, 100);
  assert.equal(result.stackSplit.totalDeposit, 3100);
  assert.equal(result.stackSplit.singleRemainderAlert, false);

  // Capital breakdown
  assert.equal(result.effectiveUnitCost, 90);
  assert.equal(result.capital.totalMaterialCost, 5580);
  assert.equal(result.capital.upfrontDeposit, 3100);
  assert.equal(result.capital.totalLockedCapital, 8680);

  // Profit & ROI
  assert.equal(result.profit.grossRevenue, 6820);
  assert.equal(result.profit.ahCut, 341);
  assert.equal(result.profit.netPayout0, 6479);
  assert.equal(result.profit.netProfit0, 899);
  assert.equal(result.profit.netProfitR, -2201);
  assert.equal(result.profit.roiPct0.toFixed(2), '16.11');

  // Break-even & recovery ratio
  assert.equal(result.pricing.unitBreakEven0, 95);
  assert.equal(result.pricing.unitBreakEvenR, 148);
  assert.equal(formatCopperText(result.pricing.unitBreakEvenR), '1s 48c');
  assert.equal(result.pricing.recoveryRatio.toFixed(2), '3.45');
});

test('61x Rune of Teleportation triggers single-remainder minimum deposit floor warning', () => {
  const split = calculateStackSplit({
    totalQuantity: 61,
    targetPostingSize: 10,
    depositUnitCost: 50,
    minAuctionDeposit: 100,
    durationMultiplier: 1,
  });

  assert.equal(split.fullStacksCount, 6);
  assert.equal(split.remainderCount, 1);
  assert.equal(split.remainderStackDeposit, 100);
  assert.equal(split.remainderUnitDeposit, 100);
  assert.equal(split.hitsRemainderMinFloor, true);
  assert.equal(split.singleRemainderAlert, true);
  assert.equal(split.recommendedFullStackQty, 60);
});
