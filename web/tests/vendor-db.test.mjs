import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  VENDOR_BY_ID,
  VENDOR_DATABASE,
  getVendorItemById,
  searchVendorDatabase,
} from '../js/vendorDatabase.js';
import { parseSavedVariablesLua } from '../js/luaParser.js';
import { analyzeMarketDatabase } from '../js/engine.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ADDON_VENDOR_LUA = path.resolve(__dirname, '..', '..', 'addon', 'ForeverAHProfit', 'VendorData.lua');

test('pre-built vendor database contains 150+ items across all 5 categories with valid fields', () => {
  assert.ok(VENDOR_DATABASE.length >= 150, `Expected >= 150 vendor items, got ${VENDOR_DATABASE.length}`);

  const categories = new Set();
  for (const item of VENDOR_DATABASE) {
    assert.ok(item.itemID > 0);
    assert.ok(item.name.length > 0);
    assert.ok(item.nameDE.length > 0);
    assert.ok(item.baseCost > 0);
    assert.ok(item.vendorSell >= 0);
    assert.ok(item.maxStackSize >= 1);
    assert.ok(item.depositUnitCost >= 0);
    assert.equal(typeof item.isLimited, 'boolean');
    assert.ok(item.vendors.length > 0);
    categories.add(item.category);
  }

  for (const requiredCat of [
    'Reagent',
    'Crafting Supply',
    'Limited Recipe',
    'Limited Material',
    'Consumable',
  ]) {
    assert.ok(categories.has(requiredCat), `Missing category: ${requiredCat}`);
  }
});

test('supports EN and DE vendor lookup and search', () => {
  const byId = getVendorItemById(17031);
  assert.equal(byId.name, 'Rune of Teleportation');
  assert.equal(byId.baseCost, 100);

  const de1 = searchVendorDatabase('Rune der Teleportation');
  assert.ok(de1.some((x) => x.itemID === 17031));

  const de2 = searchVendorDatabase('Teleportationsrune');
  assert.ok(de2.some((x) => x.itemID === 17031));

  const enRecipe = searchVendorDatabase('Free Action');
  assert.ok(enRecipe.some((x) => x.itemID === 5637 && x.isLimited));

  const deRecipe = searchVendorDatabase('Trank der freien Aktion');
  assert.ok(deRecipe.some((x) => x.itemID === 5637 && x.isLimited));

  const limitedAlchemy = searchVendorDatabase('Transmutieren', { category: 'Limited Recipe' });
  assert.ok(limitedAlchemy.some((x) => x.itemID === 12958));
});

test('automatically detects NPC arbitrage on AH-only SavedVariables without any vendorBuy table', () => {
  const ahOnlyLua = `
    ForeverAHProfitDB = {
      ["meta"] = { ["realm"] = "WoW: Forever - AH Only" },
      ["items"] = {
        [17032] = { ["name"] = "Rune of Portals", ["minBuyout"] = 2400, ["numListings"] = 12 },
        [12958] = { ["name"] = "Recipe: Transmute Arcanite", ["minBuyout"] = 125000, ["numListings"] = 1 },
        [18567] = { ["name"] = "Elemental Flux", ["minBuyout"] = 18500, ["numListings"] = 8 },
        [13468] = { ["name"] = "Black Lotus", ["minBuyout"] = 950000, ["vendorSell"] = 5000, ["maxStackSize"] = 10 },
      },
    }
  `;

  const parsed = parseSavedVariablesLua(ahOnlyLua);
  const analyzed = analyzeMarketDatabase(parsed.items, {
    repDiscountPct: 10,
    ahCutPct: 5,
    minAuctionDeposit: 100,
    durationMultiplier: 1,
  });

  const portals = analyzed.find((x) => x.itemID === 17032);
  assert.equal(portals.isNpcArbitrage, true);
  assert.equal(portals.effectiveVendorBuy, 1800); // 2000c * 0.90
  assert.equal(portals.verdict, 'NPC ARBITRAGE');
  assert.match(portals.vendors, /Reagent Vendors/);

  const arcaniteRecipe = analyzed.find((x) => x.itemID === 12958);
  assert.equal(arcaniteRecipe.isNpcArbitrage, true);
  assert.equal(arcaniteRecipe.isLimited, true);
  assert.equal(arcaniteRecipe.effectiveVendorBuy, 45000); // 5g * 0.90 = 4.5g
  assert.match(arcaniteRecipe.vendors, /Alchemist Pestlezugg/);

  const lotus = analyzed.find((x) => x.itemID === 13468);
  assert.equal(lotus.isNpcArbitrage, false);
  assert.equal(lotus.vendorBuy, 0);
});

test('generated VendorData.lua contains synced StaticVendorDB entries and Live Delta learner', () => {
  const lua = fs.readFileSync(ADDON_VENDOR_LUA, 'utf8');
  assert.match(lua, /\[17031\]\s*=/);
  assert.match(lua, /\[12958\]\s*=/);
  assert.match(lua, /\[18567\]\s*=/);
  assert.match(lua, /verifiedLive\s*=\s*true/);
  assert.ok(Object.keys(VENDOR_BY_ID).length >= 150);
});
