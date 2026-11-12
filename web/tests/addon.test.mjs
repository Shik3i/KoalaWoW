import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createStaticServer } from '../server.mjs';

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
    'VendorData.lua',
    'Calculator.lua',
    'Scanner.lua',
    'TooltipAndUI.lua',
  ]);

  for (const file of luaFiles) {
    assert.ok(fs.existsSync(path.join(ADDON_DIR, file)), `Missing Lua file: ${file}`);
  }
});

test('all Lua files use addon namespace and contain no leaked global definitions', () => {
  const files = ['Core.lua', 'VendorData.lua', 'Calculator.lua', 'Scanner.lua', 'TooltipAndUI.lua'];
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
