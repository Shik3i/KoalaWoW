import test from 'node:test';
import assert from 'node:assert/strict';
import { DEMO_SAVED_VARIABLES_LUA, parseSavedVariablesLua } from '../js/luaParser.js';
import { analyzeMarketDatabase, deriveClassicDepositUnitCost } from '../js/engine.js';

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

test('tolerates a UTF-8 BOM in front of the export and treats inner U+FEFF as whitespace', () => {
  const withBom = `\uFEFF${DEMO_SAVED_VARIABLES_LUA}`;
  const parsed = parseSavedVariablesLua(withBom);
  assert.equal(parsed.meta.realm, 'WoW: Forever - EU');
  assert.equal(parsed.items.length, 18);

  // An editor that saves the file again may leave the mark somewhere else; it is whitespace, not syntax.
  const inner = DEMO_SAVED_VARIABLES_LUA.replace('ForeverAHProfitDB = {', 'ForeverAHProfitDB =\uFEFF{');
  assert.equal(parseSavedVariablesLua(inner).items.length, 18);
});

test('reads an array-shaped items table per record and surfaces keys it had to skip', () => {
  const arrayShaped = `
    ForeverAHProfitDB = {
      meta = { realm = 'Array Export' },
      items = {
        { itemID = 17031, name = 'Rune of Teleportation', minBuyout = 110, vendorSell = 25, maxStackSize = 10 },
        { id = 5637, name = 'Recipe: Free Action Potion', minBuyout = 14500, vendorSell = 450, maxStackSize = 1 },
      },
    }
  `;
  const parsed = parseSavedVariablesLua(arrayShaped);
  assert.deepEqual(parsed.items.map((x) => x.itemID), [17031, 5637]);
  assert.equal(parsed.items[0].name, 'Rune of Teleportation');
  assert.equal(parsed.items[1].name, 'Recipe: Free Action Potion');
  assert.deepEqual(parsed.skippedKeys, []);

  // A record without an item ID cannot be guessed from its position, so it is an error, not junk data.
  assert.throws(
    () => parseSavedVariablesLua("ForeverAHProfitDB = { items = { { name = 'No ID' } } }"),
    /array-shaped.*itemID/s,
  );

  // Non-item keys are reported instead of being dropped without a trace.
  const withJunkKeys = `
    ForeverAHProfitDB = {
      items = {
        [17031] = { name = 'Rune of Teleportation', minBuyout = 110, vendorSell = 25, maxStackSize = 10 },
        ['header'] = { name = 'not an item' },
        [0] = { name = 'invalid id' },
      },
    }
  `;
  const junk = parseSavedVariablesLua(withJunkKeys);
  assert.equal(junk.items.length, 1);
  assert.deepEqual(junk.skippedKeys.sort(), ['0', 'header']);
});

test('the parser derives the classic deposit unit with the engine formula (floor 1c, not 15c)', () => {
  const parsed = parseSavedVariablesLua(`
    ForeverAHProfitDB = {
      items = { [70001] = { name = 'Thin Reagent', vendorSell = 25, maxStackSize = 1 } },
    }
  `);
  // 15% of 25c = 3.75c -> 3c, the same value the addon's Calculator:DeriveClassicDepositUnit and the
  // simulator use; the old 15c floor invented a five-fold deposit on cheap reagents.
  assert.equal(parsed.items[0].depositUnitCost, 3);
  assert.equal(parsed.items[0].depositUnitCost, deriveClassicDepositUnitCost(25));
});

test('expressions in the export are reported with line and reason instead of becoming strings', () => {
  assert.throws(
    () => parseSavedVariablesLua('ForeverAHProfitDB = ForeverAHProfitDB or {}'),
    /Expressions are not supported in a SavedVariables export \(line 1\)/,
  );

  const multiLine = `ForeverAHProfitDB = {\n  meta = { realm = 'x' },\n  items = {},\n}\nSomeAddonDB = SomeAddonDB or {}`;
  assert.throws(() => parseSavedVariablesLua(multiLine), /\(line 5\)/);

  assert.throws(() => parseSavedVariablesLua('not valid lua at all'), /Unexpected top-level token .* line 1/);
});
