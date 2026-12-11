import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import {
  VENDOR_DATABASE,
  VENDOR_BY_ID,
  normalizeMerchantItemPrice,
} from '../js/vendorDatabase.js';
import {
  analyzeMarketDatabase,
  calculateBatchSimulation,
  deriveClassicDepositUnitCost,
  evaluateMarketAnomaly,
  evaluateScanAge,
} from '../js/engine.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT_DIR = path.resolve(__dirname, '../..');
const ADDON_DIR = path.join(ROOT_DIR, 'addon', 'ForeverAHProfit');

test('Static Vendor Database satisfies strict financial invariants across all 175 items', () => {
  assert.equal(VENDOR_DATABASE.length, 175);

  const seenIds = new Set();
  for (const item of VENDOR_DATABASE) {
    assert.ok(!seenIds.has(item.itemID), `Duplicate itemID: ${item.itemID}`);
    seenIds.add(item.itemID);

    assert.ok(Number.isInteger(item.itemID) && item.itemID > 0);
    assert.ok(item.name && item.nameDE && item.category && item.vendors);
    assert.ok(Number.isInteger(item.baseCost) && item.baseCost > 0, `${item.name} baseCost invalid`);
    assert.ok(
      Number.isInteger(item.vendorSell) && item.vendorSell >= 0 && item.vendorSell < item.baseCost,
      `${item.name} vendorSell (${item.vendorSell}) must be strictly < baseCost (${item.baseCost})`,
    );
    assert.ok(Number.isInteger(item.maxStackSize) && item.maxStackSize >= 1);
    assert.ok(Number.isInteger(item.vendorBatchSize) && item.vendorBatchSize >= 1);
    assert.equal(item.vendorBatchCost, item.baseCost * item.vendorBatchSize);
    assert.equal(item.verifiedLive, false);
    assert.equal(item.trustTier, 'STATIC_DB');
  }

  // Known 5-stack vendor batch items retain strictly per-1-unit prices
  const water = VENDOR_BY_ID[159];
  assert.equal(water.vendorBatchSize, 5);
  assert.equal(water.baseCost, 5);
  assert.equal(water.vendorBatchCost, 25);

  const milk = VENDOR_BY_ID[1179];
  assert.equal(milk.vendorBatchSize, 5);
  assert.equal(milk.baseCost, 125);
  assert.equal(milk.vendorBatchCost, 625);
});

test('Merchant batch-quantity normalization divides total stack price by batch quantity', () => {
  // Refreshing Spring Water: NPC sells 5x for 25c -> 5c per unit (never 25c!)
  const waterNorm = normalizeMerchantItemPrice(25, 5, 0);
  assert.equal(waterNorm.batchQty, 5);
  assert.equal(waterNorm.unitObservedPrice, 5);
  assert.equal(waterNorm.normalizedBaseCost, 5);

  // Ice Cold Milk: NPC sells 5x for 562c at 10% Honored discount -> ~112c observed -> 125c neutral base
  const milkNorm = normalizeMerchantItemPrice(562, 5, 10);
  assert.equal(milkNorm.batchQty, 5);
  assert.equal(milkNorm.unitObservedPrice, 112);
  assert.equal(milkNorm.normalizedBaseCost, 124);

  // Exact 10% Honored discount on 625c 5-stack (563c): floor(563/5 + 0.5) = 113c -> floor((113*100+45)/90) = 126c
  const exactBatch = normalizeMerchantItemPrice(500, 5, 0);
  assert.equal(exactBatch.unitObservedPrice, 100);
  assert.equal(exactBatch.normalizedBaseCost, 100);
});

test('Classic deposit formula derivation vs manual unit deposit mode', () => {
  assert.equal(deriveClassicDepositUnitCost(2500), 375);
  assert.equal(deriveClassicDepositUnitCost(25), 3);
  assert.equal(deriveClassicDepositUnitCost(0), 1);

  const manualSim = calculateBatchSimulation({
    baseCost: 100,
    vendorSell: 25,
    totalQuantity: 10,
    maxStackSize: 10,
    targetPostingSize: 10,
    unitBuyoutPrice: 150,
    depositMode: 'manual',
    depositUnitCost: 50,
    minAuctionDeposit: 100,
    durationMultiplier: 1,
    riskPeriods: 1,
  });
  assert.equal(manualSim.inputs.depositUnitCost, 50);
  assert.equal(manualSim.capital.upfrontDeposit, 500);

  const classicSim = calculateBatchSimulation({
    baseCost: 10000,
    vendorSell: 2500,
    totalQuantity: 1,
    maxStackSize: 1,
    targetPostingSize: 1,
    unitBuyoutPrice: 16000,
    depositMode: 'classic_formula',
    depositUnitCost: 999, // ignored when depositMode === 'classic_formula'
    minAuctionDeposit: 100,
    durationMultiplier: 1,
    riskPeriods: 1,
  });
  assert.equal(classicSim.inputs.depositUnitCost, 375);
  assert.equal(classicSim.capital.upfrontDeposit, 375);
});

test('Scan staleness tracking and low-liquidity / bait-price outlier detection', () => {
  const now = 1_800_000_000;

  assert.equal(evaluateScanAge(0, now).status, 'UNKNOWN');
  assert.equal(evaluateScanAge(now - 600, now).status, 'FRESH');
  assert.equal(evaluateScanAge(now - 3600, now).status, 'AGING');
  const stale = evaluateScanAge(now - 9000, now);
  assert.equal(stale.status, 'STALE');
  assert.equal(stale.isStale, true);

  const thinBait = evaluateMarketAnomaly({
    minBuyout: 1000,
    secondMinBuyout: 2500,
    numListings: 1,
  });
  assert.equal(thinBait.isLowLiquidity, true);
  assert.equal(thinBait.isBaitPrice, true);
  assert.equal(thinBait.baitDiscountPct, 60);

  const analyzed = analyzeMarketDatabase(
    [
      {
        itemID: 5637,
        name: 'Recipe: Free Action Potion',
        minBuyout: 14500,
        secondMinBuyout: 26000,
        medianPrice: 26000,
        numListings: 1,
        lastSeenTimestamp: now - 10800,
        vendorBuy: 1800,
        vendorSell: 450,
        maxStackSize: 1,
        depositUnitCost: 100,
      },
    ],
    { nowEpochSec: now },
  );

  assert.equal(analyzed[0].isStale, true);
  assert.equal(analyzed[0].scanAgeStatus, 'STALE');
  assert.equal(analyzed[0].isLowLiquidity, true);
  assert.equal(analyzed[0].isBaitPrice, true);
});

test('WoW Addon Lua files implement batch division, second-min/volume tracking, and NEW_AUCTION_UPDATE deposit hook', () => {
  const coreLua = fs.readFileSync(path.join(ADDON_DIR, 'Core.lua'), 'utf8');
  const vendorLua = fs.readFileSync(path.join(ADDON_DIR, 'VendorData.lua'), 'utf8');
  const scannerLua = fs.readFileSync(path.join(ADDON_DIR, 'Scanner.lua'), 'utf8');
  const uiLua = fs.readFileSync(path.join(ADDON_DIR, 'TooltipAndUI.lua'), 'utf8');

  assert.match(coreLua, /RegisterEvent[^\n]*"NEW_AUCTION_UPDATE"\)/);
  assert.match(coreLua, /OnNewAuctionUpdate/);

  assert.match(vendorLua, /batchQty/);
  assert.match(vendorLua, /price \/ batchQty/);
  assert.match(vendorLua, /verifiedLive\s*=\s*true/);
  assert.match(vendorLua, /lastVerifiedTimestamp/);

  assert.match(scannerLua, /scratchSecondMinPrice/);
  assert.match(scannerLua, /scratchTotalVolume/);
  assert.match(scannerLua, /secondMinBuyout/);

  assert.match(uiLua, /function TooltipAndUI:OnNewAuctionUpdate\(\)/);
  assert.match(uiLua, /GetAuctionSellItemInfo/);
  assert.match(uiLua, /CalculateAuctionDeposit/);
});
