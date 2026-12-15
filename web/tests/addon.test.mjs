import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import http from 'node:http';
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
const CLAM_ADDON_DIR = path.join(ROOT_DIR, 'addon', 'ShutTheClamUp');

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
    'TooltipAndUI.lua',
    'ConfigUI.lua',
  ]);

  for (const file of luaFiles) {
    assert.ok(fs.existsSync(path.join(ADDON_DIR, file)), `Missing Lua file: ${file}`);
  }
});

test('all ForeverAHProfit Lua files use addon namespace and contain no leaked global definitions', () => {
  const files = [
    'Core.lua',
    'Locales.lua',
    'VendorData.lua',
    'Calculator.lua',
    'Scanner.lua',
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

test('ForeverAHProfit Core.lua handles AH config, tooltip, bar, and scan commands without clam logic', () => {
  const core = fs.readFileSync(path.join(ADDON_DIR, 'Core.lua'), 'utf8');

  assert.match(core, /cmd\s*==\s*"config"/);
  assert.match(core, /cmd\s*==\s*"tooltip"/);
  assert.match(core, /cmd\s*==\s*"bar"/);
  assert.doesNotMatch(core, /autoOpenClams/);
});

test('ShutTheClamUp standalone mini-addon declares TOC, zero globals, safety guards, DE/EN & funny personas', () => {
  const tocPath = path.join(CLAM_ADDON_DIR, 'ShutTheClamUp.toc');
  assert.ok(fs.existsSync(tocPath), 'ShutTheClamUp.toc must exist');

  const toc = fs.readFileSync(tocPath, 'utf8');
  assert.match(toc, /##\s*SavedVariables:\s*ShutTheClamUpDB/);
  assert.match(toc, /##\s*Title-deDE:/);
  assert.match(toc, /##\s*Notes-deDE:/);

  const luaFiles = toc
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter((line) => line && !line.startsWith('#'));

  assert.deepEqual(luaFiles, ['Locales.lua', 'Core.lua', 'ConfigUI.lua']);

  const allowedGlobals = new Set([
    'ShutTheClamUpDB',
    'SLASH_SHUTTHECLAMUP1',
    'SLASH_SHUTTHECLAMUP2',
    'SLASH_SHUTTHECLAMUP3',
    'SLASH_SHUTTHECLAMUP4',
  ]);

  for (const file of luaFiles) {
    const filePath = path.join(CLAM_ADDON_DIR, file);
    assert.ok(fs.existsSync(filePath), `Missing ShutTheClamUp Lua file: ${file}`);
    const content = fs.readFileSync(filePath, 'utf8');
    assert.match(content, /^local\s+(addonName|_),\s*Addon\s*=\s*\.\.\./m, `${file} must unpack addon namespace`);

    for (const line of content.split(/\r?\n/)) {
      if (/^[A-Za-z_][A-Za-z0-9_]*\s*=/.test(line)) {
        const varName = line.match(/^([A-Za-z_][A-Za-z0-9_]*)\s*=/)?.[1];
        assert.ok(
          allowedGlobals.has(varName),
          `Unexpected global variable assignment in ShutTheClamUp/${file}: ${varName}`,
        );
      }
    }
  }

  const core = fs.readFileSync(path.join(CLAM_ADDON_DIR, 'Core.lua'), 'utf8');
  assert.match(core, /enabled\s*=\s*true/);
  assert.match(core, /MerchantFrame/);
  assert.match(core, /BankFrame/);
  assert.match(core, /AuctionFrame/);
  assert.match(core, /MailFrame/);
  assert.match(core, /TradeFrame/);
  assert.match(core, /TradeSkillFrame/);
  assert.match(core, /CraftFrame/);
  assert.match(core, /lootProcessedForCurrentClam/);
  assert.match(core, /lastOpenTime/);
  assert.match(core, /UseContainerItem/);
  assert.match(core, /LootSlot/);

  const locales = fs.readFileSync(path.join(CLAM_ADDON_DIR, 'Locales.lua'), 'utf8');
  assert.match(locales, /Addon:RegisterLocale\("enUS"/);
  assert.match(locales, /Addon:RegisterLocale\("deDE"/);
  for (const persona of ['STCU', 'SILENCE', 'CLAMSLAM', 'CLAMAGEDDON', 'MOTHER', 'SHUCK']) {
    assert.match(locales, new RegExp(`\\b${persona}\\b`));
  }

  const configUI = fs.readFileSync(path.join(CLAM_ADDON_DIR, 'ConfigUI.lua'), 'utf8');
  assert.match(configUI, /UpdateHUD/);
  assert.match(configUI, /punMode/);
  assert.match(configUI, /persona/);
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

test('audit fixes: TOC DE metadata and Calculator LOSS parity', () => {
  const toc = fs.readFileSync(path.join(ADDON_DIR, 'ForeverAHProfit.toc'), 'utf8');
  assert.match(toc, /##\s*Title-deDE:/);
  assert.match(toc, /##\s*Notes-deDE:/);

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

test('web static server refuses traversal, dotfiles and sibling directories', async () => {
  const server = createStaticServer();
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();

  const httpGet = (rawPath) =>
    new Promise((resolve, reject) => {
      const req = http.request({ host: '127.0.0.1', port, path: rawPath, method: 'GET' }, (res) => {
        const chunks = [];
        res.on('data', (chunk) => chunks.push(chunk));
        res.on('end', () =>
          resolve({ status: res.statusCode, headers: res.headers, body: Buffer.concat(chunks).toString('utf8') }),
        );
      });
      req.on('error', reject);
      req.end();
    });

  try {
    const root = await httpGet('/');
    assert.equal(root.status, 200);
    assert.match(root.body, /WoW: Forever/);
    assert.equal(root.headers['x-content-type-options'], 'nosniff');
    assert.equal(root.headers['referrer-policy'], 'no-referrer');
    assert.equal(root.headers['cache-control'], 'no-cache');

    // Every escape attempt: plain, backslash, percent-encoded and mixed-separator forms.
    for (const attack of [
      '/../README.md',
      '/../../package.json',
      '/..\\..\\README.md',
      '/%2e%2e/README.md',
      '/..%2fREADME.md',
      '/js/%2e%2e/%2e%2e/addon/ForeverAHProfit/Calculator.lua',
      '/..%5C..%5Caddon%5CForeverAHProfit%5CCalculator.lua',
      '/..%2F..%2Fweb%2Fweb-tests%2Fparser.test.mjs',
    ]) {
      const res = await httpGet(attack);
      assert.equal(res.status, 403, `${attack} must be refused, got ${res.status}`);
      assert.equal(res.body, 'Forbidden');
      assert.equal(res.headers['x-content-type-options'], 'nosniff');
    }

    // Dotfiles and dot-directories are not part of the served tree, existing or not.
    for (const dotPath of ['/.hidden', '/.git/config', '/js/.env']) {
      const res = await httpGet(dotPath);
      assert.equal(res.status, 403, `${dotPath} must be refused, got ${res.status}`);
    }

    // Modules and styles are still served normally.
    const moduleRes = await httpGet('/js/engine.js');
    assert.equal(moduleRes.status, 200);
    assert.equal(moduleRes.headers['content-type'], 'application/javascript; charset=utf-8');
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});

test('ForeverAHProfit registers events that only one client knows through pcall', () => {
  const known = ['era', 'forever'].map(
    (c) => new Set(JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures', `events.${c}.json`), 'utf8'))),
  );
  for (const file of fs.readdirSync(ADDON_DIR).filter((f) => f.endsWith('.lua'))) {
    for (const [, event] of fs.readFileSync(path.join(ADDON_DIR, file), 'utf8').matchAll(/:RegisterEvent\("([A-Z_]+)"\)/g)) {
      assert.ok(known.every((set) => set.has(event)), `${file}: ${event}`);
    }
  }
});
