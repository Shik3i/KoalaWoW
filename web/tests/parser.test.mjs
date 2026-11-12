import test from 'node:test';
import assert from 'node:assert/strict';
import { DEMO_SAVED_VARIABLES_LUA, parseSavedVariablesLua } from '../js/luaParser.js';
import { analyzeMarketDatabase } from '../js/engine.js';

test('parses DEMO_SAVED_VARIABLES_LUA cleanly without errors', () => {
  const parsed = parseSavedVariablesLua(DEMO_SAVED_VARIABLES_LUA);
  assert.equal(parsed.meta.realm, 'WoW: Forever - EU');
  assert.equal(parsed.meta.totalAuctionsScanned, 38420);
  assert.equal(parsed.items.length, 18);

  const rune = parsed.items.find((x) => x.itemID === 17031);
  assert.ok(rune);
  assert.equal(rune.name, 'Rune of Teleportation');
  assert.equal(rune.vendorBuy, 100);
  assert.equal(rune.minBuyout, 110);
  assert.equal(rune.depositUnitCost, 50);
  assert.equal(rune.maxStackSize, 10);
});

test('parses Lua comments, escaped strings, and nested tables', () => {
  const sample = `
    --[[ Block comment
         should be ignored ]]
    ForeverAHProfitDB = {
      -- Single line comment
      ["meta"] = { ["realm"] = "Forever \\"Test\\"", ["ok"] = true },
      ["items"] = {
        [9999] = { name = 'Test Herb', minBuyout = 500, vendorSell = 600, maxStackSize = 20 },
      },
    }
  `;
  const parsed = parseSavedVariablesLua(sample);
  assert.equal(parsed.meta.realm, 'Forever "Test"');
  assert.equal(parsed.meta.ok, true);
  assert.equal(parsed.items.length, 1);
  assert.equal(parsed.items[0].name, 'Test Herb');
  assert.equal(parsed.items[0].vendorSell, 600);
});

test('analyzeMarketDatabase flags NPC arbitrage, Vendor Shuffle, and High Deposit Risk', () => {
  const parsed = parseSavedVariablesLua(DEMO_SAVED_VARIABLES_LUA);
  const analyzed = analyzeMarketDatabase(parsed.items, {
    repDiscountPct: 10,
    ahCutPct: 5,
    minAuctionDeposit: 100,
    durationMultiplier: 1,
  });

  const rune = analyzed.find((x) => x.itemID === 17031);
  assert.equal(rune.isNpcArbitrage, true);
  assert.equal(rune.verdict, 'HIGH DEPOSIT RISK'); // profitable at 0x (+14.5c/u), negative at 1x (-35.5c/u)
  assert.equal(rune.effectiveVendorBuy, 90);

  const recipe = analyzed.find((x) => x.itemID === 5637);
  assert.equal(recipe.isNpcArbitrage, true);
  assert.equal(recipe.verdict, 'NPC ARBITRAGE');

  const leather = analyzed.find((x) => x.itemID === 4304);
  assert.equal(leather.isVendorShuffle, true);
  assert.equal(leather.vendorShuffleUnitProfit, 40);
  assert.equal(leather.verdict, 'VENDOR IT!');
});
