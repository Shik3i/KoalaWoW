import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createStaticServer } from '../server.mjs';
import {
  getLocale,
  getSupportedLocales,
  localizeScanAgeBadge,
  localizeVerdict,
  registerLocale,
  setLocale,
  t,
} from '../js/i18n.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT_DIR = path.resolve(__dirname, '..', '..');
const ADDON_DIR = path.join(ROOT_DIR, 'addon', 'ForeverAHProfit');

test('ForeverAHProfit.toc declares SavedVariables and references existing Lua files', () => {
  const tocPath = path.join(ADDON_DIR, 'ForeverAHProfit.toc');
  assert.ok(fs.existsSync(tocPath), 'ForeverAHProfit.toc must exist');

  const toc = fs.readFileSync(tocPath, 'utf8');
  assert.match(toc, /##\s*SavedVariables:\s*ForeverAHProfitDB/);

  const luaFiles = toc
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter((line) => line && !line.startsWith('#'));

  assert.deepEqual(luaFiles, [
    'Core.lua',
    'Locales.lua',
    'VendorData.lua',
    'Calculator.lua',
    'Scanner.lua',
    'AutoClam.lua',
    'TooltipAndUI.lua',
    'ConfigUI.lua',
  ]);

  for (const file of luaFiles) {
    assert.ok(fs.existsSync(path.join(ADDON_DIR, file)), `Missing Lua file: ${file}`);
  }
});

test('all Lua files use addon namespace and contain no leaked global definitions', () => {
  const files = [
    'Core.lua',
    'Locales.lua',
    'VendorData.lua',
    'Calculator.lua',
    'Scanner.lua',
    'AutoClam.lua',
    'TooltipAndUI.lua',
    'ConfigUI.lua',
  ];
  const allowedGlobals = new Set([
    'ForeverAHProfitDB',
    'SLASH_FOREVERAHPROFIT1',
    'SLASH_FOREVERAHPROFIT2',
  ]);

  for (const file of files) {
    const content = fs.readFileSync(path.join(ADDON_DIR, file), 'utf8');
    assert.match(content, /^local\s+(addonName|_),\s*Addon\s*=\s*\.\.\./m, `${file} must unpack addon namespace`);

    // Check top-level assignments (column 0) are either local, comments, SlashCmdList, Addon:, or allowedGlobals
    const lines = content.split(/\r?\n/);
    for (const line of lines) {
      if (/^[A-Za-z_][A-Za-z0-9_]*\s*=/.test(line)) {
        const varName = line.match(/^([A-Za-z_][A-Za-z0-9_]*)\s*=/)?.[1];
        assert.ok(
          allowedGlobals.has(varName),
          `Unexpected global variable assignment in ${file}: ${varName}`,
        );
      }
    }
  }
});

test('Scanner.lua implements ToS query checks and coroutine batching', () => {
  const scanner = fs.readFileSync(path.join(ADDON_DIR, 'Scanner.lua'), 'utf8');
  assert.match(scanner, /CanSendAuctionQuery/);
  assert.match(scanner, /coroutine\.create/);
  assert.match(scanner, /coroutine\.yield/);
  assert.match(scanner, /C_Timer\.NewTicker/);
});

test('AutoClam.lua and Core.lua implement ToS-safe auto-clam opening and defaults', () => {
  const core = fs.readFileSync(path.join(ADDON_DIR, 'Core.lua'), 'utf8');
  const autoClam = fs.readFileSync(path.join(ADDON_DIR, 'AutoClam.lua'), 'utf8');

  assert.match(core, /autoOpenClams\s*=\s*true/);
  assert.match(core, /cmd\s*==\s*"clam"/);
  assert.match(core, /cmd\s*==\s*"config"/);
  assert.match(core, /cmd\s*==\s*"tooltip"/);
  assert.match(core, /cmd\s*==\s*"bar"/);

  assert.match(autoClam, /MerchantFrame/);
  assert.match(autoClam, /BankFrame/);
  assert.match(autoClam, /AuctionFrame/);
  assert.match(autoClam, /MailFrame/);
  assert.match(autoClam, /TradeFrame/);
  assert.match(autoClam, /clamMinFreeSlots/);
  assert.match(autoClam, /UseContainerItem/);
  assert.match(autoClam, /LootSlot/);
});

test('TooltipAndUI.lua and ConfigUI.lua expose full functional and UI customization', () => {
  const tooltipUI = fs.readFileSync(path.join(ADDON_DIR, 'TooltipAndUI.lua'), 'utf8');
  const configUI = fs.readFileSync(path.join(ADDON_DIR, 'ConfigUI.lua'), 'utf8');

  assert.match(tooltipUI, /tooltipModifier/);
  assert.match(tooltipUI, /tooltipCompactMode/);
  assert.match(tooltipUI, /RefreshAuctionBarStyle/);
  assert.match(configUI, /ConfigUI:Toggle/);
  assert.match(configUI, /ResetConfigToDefaults/);
});

test('extensible DE/EN localization works in both Lua Locales.lua and web/js/i18n.js', () => {
  const localesLua = fs.readFileSync(path.join(ADDON_DIR, 'Locales.lua'), 'utf8');
  assert.match(localesLua, /function Addon:RegisterLocale\(/);
  assert.match(localesLua, /function Addon:L\(/);
  assert.match(localesLua, /Addon:RegisterLocale\("enUS"/);
  assert.match(localesLua, /Addon:RegisterLocale\("deDE"/);

  setLocale('en');
  assert.equal(getLocale(), 'en');
  assert.equal(t('simParamsTitle'), 'Batch & Risk Parameters');
  assert.equal(localizeVerdict('NPC ARBITRAGE'), 'NPC ARBITRAGE');

  setLocale('de');
  assert.equal(getLocale(), 'de');
  assert.equal(t('simParamsTitle'), 'Batch- & Risikoparameter');
  assert.equal(localizeVerdict('NPC ARBITRAGE'), 'HÄNDLER-ARBITRAGE');

  // Verify extensibility & automatic English fallback
  registerLocale('es', { simParamsTitle: 'Parámetros de Lote y Riesgo' });
  assert.ok(getSupportedLocales().includes('es'));
  setLocale('es');
  assert.equal(t('simParamsTitle'), 'Parámetros de Lote y Riesgo');
  assert.equal(t('tabCatalog'), 'NPC Vendor Catalog');

  setLocale('de');
  assert.equal(localizeVerdict('LOSS / OVERPRICED'), 'VERLUST / ÜBERTEUERT');
  assert.equal(localizeScanAgeBadge({ status: 'FRESH', ageSeconds: 300 }), '🟢 Frisch (5m)');

  setLocale('en');
});

test('audit fixes: TOC DE metadata, AutoClam duplicate-loot guard, Calculator LOSS parity', () => {
  const toc = fs.readFileSync(path.join(ADDON_DIR, 'ForeverAHProfit.toc'), 'utf8');
  assert.match(toc, /##\s*Title-deDE:/);
  assert.match(toc, /##\s*Notes-deDE:/);

  const autoClam = fs.readFileSync(path.join(ADDON_DIR, 'AutoClam.lua'), 'utf8');
  assert.match(autoClam, /lootProcessedForCurrentClam/);
  assert.match(autoClam, /lastOpenTime/);

  const calc = fs.readFileSync(path.join(ADDON_DIR, 'Calculator.lua'), 'utf8');
  assert.match(calc, /"LOSS \/ OVERPRICED"/);
  assert.match(calc, /out\.netBatch1/);
});

test('web static server serves index.html and ES modules with 200 OK', async () => {
  const server = createStaticServer();
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const address = server.address();
  const baseUrl = `http://127.0.0.1:${address.port}`;

  try {
    const resHtml = await fetch(`${baseUrl}/`);
    assert.equal(resHtml.status, 200);
    const html = await resHtml.text();
    assert.match(html, /WoW: Forever/);

    const resJs = await fetch(`${baseUrl}/js/engine.js`);
    assert.equal(resJs.status, 200);

    const resCss = await fetch(`${baseUrl}/styles/main.css`);
    assert.equal(resCss.status, 200);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});
