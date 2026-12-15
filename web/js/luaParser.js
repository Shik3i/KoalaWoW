/**
 * Pure client-side Lua SavedVariables tokenizer, recursive-descent table parser,
 * and normalized ForeverAHProfitDB extractor with automatic NPC vendor cross-referencing.
 * Zero eval() / new Function() usage; strict syntax validation and high-throughput scanning.
 */

import { deriveClassicDepositUnitCost } from './engine.js';
import { VENDOR_BY_ID } from './vendorDatabase.js';

/**
 * Sets an own data property. A plain assignment of `__proto__` would replace the prototype of the table instead
 * (the file is untrusted), so that key becomes an ordinary own key.
 */
function setOwn(obj, key, val) {
  if (key === '__proto__') {
    Object.defineProperty(obj, key, { value: val, enumerable: true, writable: true, configurable: true });
  } else {
    obj[key] = val;
  }
}

function isDigitCode(c) {
  return c >= 48 && c <= 57;
}

function isHexCode(c) {
  return (c >= 48 && c <= 57) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102);
}

function isIdentStart(c) {
  return (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c === 95;
}

function isIdentCont(c) {
  return isIdentStart(c) || isDigitCode(c);
}

/**
 * Checks for Lua long bracket opener (`[[` or `[=[` etc.) at index `i`.
 * Returns number of `=` signs if matched, or -1 if not a long bracket.
 */
function matchLongBracketOpen(src, i) {
  if (src.charCodeAt(i) !== 91) return -1; // '['
  let eqCount = 0;
  let j = i + 1;
  while (j < src.length && src.charCodeAt(j) === 61) {
    eqCount += 1;
    j += 1;
  }
  return src.charCodeAt(j) === 91 ? eqCount : -1;
}

function findLongBracketClose(src, startIdx, eqCount) {
  const closing = `]${'='.repeat(eqCount)}]`;
  return src.indexOf(closing, startIdx);
}

/**
 * Tokenizes a Lua SavedVariables string with strict validation.
 * Every token carries its source offset (`at`) so parse errors can name the line; U+FEFF (a byte-order
 * mark some editors put in front of an export) counts as whitespace.
 * @param {string} src
 */
function tokenizeLua(src) {
  const tokens = [];
  let i = 0;
  const len = src.length;
  while (i < len) {
    const code = src.charCodeAt(i);

    // Whitespace: space, tab, newline, carriage return, U+FEFF byte-order mark
    if (code === 32 || code === 9 || code === 10 || code === 13 || code === 0xfeff) {
      i += 1;
      continue;
    }

    // Comments: --[[ ... ]], --[=[ ... ]=], or -- ...
    if (code === 45 && src.charCodeAt(i + 1) === 45) {
      const eqCount = matchLongBracketOpen(src, i + 2);
      if (eqCount >= 0) {
        const contentStart = i + 4 + eqCount;
        const end = findLongBracketClose(src, contentStart, eqCount);
        if (end === -1) {
          throw new Error('Unterminated block comment in Lua SavedVariables.');
        }
        i = end + 2 + eqCount;
      } else {
        const nl = src.indexOf('\n', i + 2);
        i = nl === -1 ? len : nl + 1;
      }
      continue;
    }

    // Long string literal: [[ ... ]] or [=[ ... ]=]
    if (code === 91) {
      const eqCount = matchLongBracketOpen(src, i);
      if (eqCount >= 0) {
        const contentStart = i + 2 + eqCount;
        const end = findLongBracketClose(src, contentStart, eqCount);
        if (end === -1) {
          throw new Error('Unterminated long string literal in Lua SavedVariables.');
        }
        let value = src.slice(contentStart, end);
        if (value.startsWith('\r\n')) value = value.slice(2);
        else if (value.startsWith('\n')) value = value.slice(1);
        tokens.push({ type: 'string', value, at: i });
        i = end + 2 + eqCount;
        continue;
      }
    }

    // Punctuation: { } [ ] = , ;
    if (
      code === 123 ||
      code === 125 ||
      code === 91 ||
      code === 93 ||
      code === 61 ||
      code === 44 ||
      code === 59
    ) {
      const ch = src[i];
      tokens.push({ type: ch, value: ch, at: i });
      i += 1;
      continue;
    }

    // Quoted strings: "..." or '...'
    if (code === 34 || code === 39) {
      const quoteCode = code;
      const start = i;
      i += 1;
      let str = '';
      let closed = false;
      while (i < len) {
        const c = src.charCodeAt(i);
        if (c === quoteCode) {
          closed = true;
          i += 1;
          break;
        }
        if (c === 10 || c === 13) {
          throw new Error('Unterminated string literal in Lua SavedVariables.');
        }
        if (c === 92 && i + 1 < len) {
          const next = src[i + 1];
          if (next === 'n') str += '\n';
          else if (next === 't') str += '\t';
          else if (next === 'r') str += '\r';
          else str += next;
          i += 2;
        } else {
          str += src[i];
          i += 1;
        }
      }
      if (!closed) {
        throw new Error('Unterminated string literal in Lua SavedVariables.');
      }
      tokens.push({ type: 'string', value: str, at: start });
      continue;
    }

    // Numbers: integer, decimal, hex (0x...), scientific notation (1.5e4, 1e-3)
    if (isDigitCode(code) || (code === 45 && isDigitCode(src.charCodeAt(i + 1)))) {
      const start = i;
      if (code === 45) i += 1;

      if (src.charCodeAt(i) === 48 && (src.charCodeAt(i + 1) === 120 || src.charCodeAt(i + 1) === 88)) {
        i += 2;
        while (i < len && isHexCode(src.charCodeAt(i))) i += 1;
      } else {
        while (i < len && isDigitCode(src.charCodeAt(i))) i += 1;
        if (src.charCodeAt(i) === 46 && isDigitCode(src.charCodeAt(i + 1))) {
          i += 1;
          while (i < len && isDigitCode(src.charCodeAt(i))) i += 1;
        }
        const expCode = src.charCodeAt(i);
        if (expCode === 101 || expCode === 69) {
          i += 1;
          const signCode = src.charCodeAt(i);
          if (signCode === 43 || signCode === 45) i += 1;
          while (i < len && isDigitCode(src.charCodeAt(i))) i += 1;
        }
      }

      const num = Number(src.slice(start, i));
      tokens.push({ type: 'number', value: Number.isFinite(num) ? num : 0, at: start });
      continue;
    }

    // Identifiers / booleans / nil
    if (isIdentStart(code)) {
      const start = i;
      i += 1;
      while (i < len && isIdentCont(src.charCodeAt(i))) {
        i += 1;
      }
      const word = src.slice(start, i);
      if (word === 'true') tokens.push({ type: 'boolean', value: true, at: start });
      else if (word === 'false') tokens.push({ type: 'boolean', value: false, at: start });
      else if (word === 'nil') tokens.push({ type: 'nil', value: null, at: start });
      else tokens.push({ type: 'ident', value: word, at: start });
      continue;
    }

    throw new Error(`Unexpected character "${src[i]}" at offset ${i} in Lua SavedVariables.`);
  }

  return tokens;
}

/**
 * 1-based line number of a character offset, used to point parse errors at the right place.
 * @param {string} src
 * @param {number} offset
 */
function lineOfOffset(src, offset) {
  const limit = Math.min(offset, src.length);
  let line = 1;
  for (let i = 0; i < limit; i += 1) {
    if (src.charCodeAt(i) === 10) line += 1;
  }
  return line;
}

/**
 * Recursive-descent parser for Lua values/tables.
 * A SavedVariables export only ever contains literal assignments (`Name = { ... }`); anything else
 * (an expression, a bare identifier as a value, a function call) is reported with its line instead of
 * being turned into a string or dropped.
 * @param {Array} tokens
 * @param {string} src original text, only used to resolve line numbers in error messages
 */
function parseLuaTokens(tokens, src) {
  let pos = 0;

  const peek = () => tokens[pos];
  const consume = () => tokens[pos++];
  const lineOf = (tok) => lineOfOffset(src, tok && Number.isFinite(tok.at) ? tok.at : 0);

  function parseValue() {
    const tok = peek();
    if (!tok) {
      throw new Error('Unexpected end of Lua SavedVariables input.');
    }

    if (tok.type === 'string' || tok.type === 'number' || tok.type === 'boolean' || tok.type === 'nil') {
      consume();
      return tok.value;
    }

    if (tok.type === '{') {
      return parseTable();
    }

    if (tok.type === 'ident') {
      throw new Error(
        `Expressions are not supported in a SavedVariables export (line ${lineOf(tok)}): ` +
          `expected a literal value but found "${tok.value}".`,
      );
    }

    throw new Error(
      `Unexpected token "${tok.value}" on line ${lineOf(tok)} while parsing a Lua table.`,
    );
  }

  function parseTable() {
    consume(); // '{'
    const obj = {};
    let arr = null;
    let arrayIndex = 1;
    let hasExplicitKey = false;
    let closed = false;

    while (pos < tokens.length) {
      const tok = peek();
      if (!tok) break;

      if (tok.type === '}') {
        consume();
        closed = true;
        break;
      }
      if (tok.type === ',' || tok.type === ';') {
        consume();
        continue;
      }

      // [key] = value
      if (tok.type === '[') {
        consume(); // '['
        const key = parseValue();
        if (peek()?.type !== ']') {
          throw new Error('Expected closing "]" in Lua table key.');
        }
        consume();
        if (peek()?.type !== '=') {
          throw new Error('Expected "=" after Lua table key.');
        }
        consume();
        const val = parseValue();
        if (val !== null) setOwn(obj, String(key), val);
        hasExplicitKey = true;
        continue;
      }

      // ident = value
      if (tok.type === 'ident' && tokens[pos + 1]?.type === '=') {
        const key = consume().value;
        consume(); // '='
        const val = parseValue();
        if (val !== null) setOwn(obj, key, val);
        hasExplicitKey = true;
        continue;
      }

      // Positional array entry
      const val = parseValue();
      if (!arr) arr = [];
      arr.push(val);
      obj[String(arrayIndex)] = val;
      arrayIndex += 1;
    }

    if (!closed) {
      throw new Error('Unbalanced table braces in Lua SavedVariables.');
    }

    if (!hasExplicitKey && arr) {
      return arr;
    }

    return obj;
  }

  const globals = {};
  while (pos < tokens.length) {
    const tok = peek();
    if (tok.type === 'ident' && tokens[pos + 1]?.type === '=') {
      const varName = consume().value;
      consume(); // '='
      setOwn(globals, varName, parseValue());
    } else {
      throw new Error(
        `Unexpected top-level token "${tok.value}" on line ${lineOf(tok)}: expressions are not ` +
          'supported in a SavedVariables export (expected "ForeverAHProfitDB = { ... }").',
      );
    }
  }

  return globals;
}

const ITEM_ID_KEY = /^[1-9]\d*$/;

/**
 * True when the parser produced a Lua array, i.e. the table was written positionally
 * (`{ { itemID = 100 }, { itemID = 200 } }`) instead of keyed by itemID (`{ [100] = { ... } }`).
 * Only `parseTable`'s own array return counts: a keyed table `[1]..[n]` also has consecutive integer
 * keys but still names each item by its key, so it must not be mistaken for an array.
 * @param {object} table
 */
function isArrayShapedTable(table) {
  return Array.isArray(table);
}

/**
 * Turns an `items` / `vendorBuy` table into `[itemID] -> record` pairs.
 * The addon writes these tables keyed by itemID; an array-shaped table is read record by record
 * using `entry.itemID` (or `entry.id`). Keys that cannot be an item ID are collected in `skippedKeys`
 * instead of being dropped without a trace.
 *
 * @param {object} table parsed Lua table
 * @param {{ label: string, requireRecordId: boolean }} options
 *   `requireRecordId` makes a record without an item ID an error (the items table is useless silently)
 * @returns {{ records: Array<{ idStr: string, entry: object }>, skippedKeys: string[] }}
 */
function collectItemRecords(table, { label, requireRecordId }) {
  const records = [];
  const skippedKeys = [];
  if (!table || typeof table !== 'object') return { records, skippedKeys };

  const arrayShaped = isArrayShapedTable(table);
  for (const key of Object.keys(table)) {
    const entry = table[key];
    if (!arrayShaped) {
      if (!ITEM_ID_KEY.test(key)) {
        skippedKeys.push(key);
        continue;
      }
      records.push({ idStr: key, entry });
      continue;
    }

    const rawId = entry && typeof entry === 'object' ? (entry.itemID ?? entry.id) : undefined;
    const recordId = Number(rawId);
    if (!Number.isFinite(recordId) || recordId <= 0) {
      if (requireRecordId) {
        throw new Error(
          `The ${label} table is array-shaped, but record #${key} has no numeric "itemID"/"id" field. ` +
            'Export the table keyed by itemID or give every record an itemID.',
        );
      }
      skippedKeys.push(key);
      continue;
    }
    records.push({ idStr: String(Math.trunc(recordId)), entry });
  }
  return { records, skippedKeys };
}

/**
 * Parses ForeverAHProfit.lua SavedVariables content and returns normalized items + metadata.
 * @param {string} luaText
 * @returns {{ meta: object, config: object, items: Array<object>, skippedKeys: string[] }}
 */
export function parseSavedVariablesLua(luaText) {
  if (typeof luaText !== 'string' || !luaText.trim()) {
    throw new Error('SavedVariables input is empty.');
  }

  // A UTF-8 BOM in front of the file is not part of the Lua text; the tokenizer also skips later ones.
  const source = luaText.charCodeAt(0) === 0xfeff ? luaText.slice(1) : luaText;
  const tokens = tokenizeLua(source);
  if (tokens.length === 0) {
    throw new Error('SavedVariables file contains only comments or whitespace.');
  }

  const parsedGlobals = parseLuaTokens(tokens, source);
  const db = parsedGlobals.ForeverAHProfitDB || parsedGlobals;

  if (
    !db ||
    typeof db !== 'object' ||
    ((!db.items || typeof db.items !== 'object') &&
      (!db.vendorBuy || typeof db.vendorBuy !== 'object'))
  ) {
    throw new Error('Could not locate valid ForeverAHProfitDB items or vendorBuy tables.');
  }

  const itemSource = collectItemRecords(db.items, { label: 'items', requireRecordId: true });
  const vendorSource = collectItemRecords(db.vendorBuy, { label: 'vendorBuy', requireRecordId: false });
  const skipped = new Set([...itemSource.skippedKeys, ...vendorSource.skippedKeys]);

  const ahById = new Map();
  for (const { idStr, entry } of itemSource.records) {
    ahById.set(idStr, entry && typeof entry === 'object' ? entry : {});
  }
  const vendorById = new Map();
  for (const { idStr, entry } of vendorSource.records) {
    vendorById.set(idStr, entry && typeof entry === 'object' ? entry : {});
  }

  const seenIds = new Set();
  const items = [];

  const pushNormalizedItem = (idStr) => {
    if (seenIds.has(idStr)) return;
    seenIds.add(idStr);

    const itemID = Number(idStr);
    if (!Number.isFinite(itemID) || itemID <= 0) {
      skipped.add(idStr);
      return;
    }

    const ahEntry = ahById.get(idStr) || {};
    const vendorEntry = vendorById.get(idStr) || {};
    const builtin = VENDOR_BY_ID[itemID] || {};

    const minBuyout = Math.max(0, Math.round(Number(ahEntry.minBuyout) || 0));
    const medianPrice = Math.max(minBuyout, Math.round(Number(ahEntry.medianPrice) || minBuyout));
    const secondMinBuyout = Math.max(0, Math.round(Number(ahEntry.secondMinBuyout) || 0));
    const totalVolume = Math.max(0, Math.floor(Number(ahEntry.totalVolume) || 0));
    const verifiedLive = Boolean(vendorEntry.verifiedLive || ahEntry.verifiedLive);
    const trustTier = verifiedLive ? 'LIVE_VERIFIED' : 'STATIC_DB';
    const vendorBuy = Math.max(
      0,
      Math.round(Number(vendorEntry.baseCost ?? ahEntry.vendorBuy ?? builtin.baseCost) || 0),
    );
    const vendorSell = Math.max(
      0,
      Math.round(Number(ahEntry.vendorSell ?? vendorEntry.vendorSell ?? builtin.vendorSell) || 0),
    );
    const maxStackSize = Math.max(
      1,
      Math.floor(Number(ahEntry.maxStackSize ?? vendorEntry.maxStackSize ?? builtin.maxStackSize) || 1),
    );
    const depositUnitCost = Math.max(
      0,
      Math.round(
        Number(
          ahEntry.depositUnit ??
            vendorEntry.depositUnit ??
            builtin.depositUnitCost ??
            deriveClassicDepositUnitCost(vendorSell),
        ) || 0,
      ),
    );

    items.push({
      itemID,
      name: String(ahEntry.name || vendorEntry.name || builtin.name || `Item #${itemID}`),
      nameDE: String(vendorEntry.nameDE || builtin.nameDE || ''),
      minBuyout,
      secondMinBuyout,
      medianPrice,
      totalVolume,
      numListings: Math.max(0, Math.floor(Number(ahEntry.numListings) || 0)),
      lastSeenTimestamp: Number(ahEntry.lastSeenTimestamp) || 0,
      vendorBuy,
      vendorSell,
      maxStackSize,
      depositUnitCost,
      isLimited: Boolean(vendorEntry.isLimited ?? builtin.isLimited),
      verifiedLive,
      trustTier,
      category: String(vendorEntry.category || builtin.category || ''),
      vendors: String(vendorEntry.vendors || builtin.vendors || ''),
    });
  };

  for (const { idStr } of itemSource.records) pushNormalizedItem(idStr);
  for (const { idStr } of vendorSource.records) pushNormalizedItem(idStr);

  return {
    meta: db.meta || {},
    config: db.config || {},
    items,
    skippedKeys: [...skipped],
  };
}

const DEMO_NOW = Math.floor(Date.now() / 1000);
const DEMO_FRESH_TS = DEMO_NOW - 300;   // 5 minutes ago
const DEMO_AGING_TS = DEMO_NOW - 3300;  // 55 minutes ago
const DEMO_STALE_TS = DEMO_NOW - 14400; // 4 hours ago

export const DEMO_SAVED_VARIABLES_LUA = `-- ForeverAHProfit SavedVariables Demo Export (WoW: Forever)
ForeverAHProfitDB = {
  ["meta"] = {
    ["realm"] = "WoW: Forever - EU",
    ["faction"] = "Alliance",
    ["lastFullScan"] = ${DEMO_FRESH_TS},
    ["totalAuctionsScanned"] = 38420,
    ["version"] = "1.0.0",
  },
  ["config"] = {
    ["repDiscountPct"] = 10,
    ["ahCutPct"] = 5,
    ["minAuctionDeposit"] = 100,
  },
  ["vendorBuy"] = {
    [17031] = { ["name"] = "Rune of Teleportation", ["baseCost"] = 100, ["vendorSell"] = 25, ["maxStackSize"] = 10, ["depositUnit"] = 50, ["isLimited"] = false, ["verifiedLive"] = true },
    [17032] = { ["name"] = "Rune of Portals", ["baseCost"] = 2000, ["vendorSell"] = 500, ["maxStackSize"] = 10, ["depositUnit"] = 100, ["isLimited"] = false, ["verifiedLive"] = true },
    [5637]  = { ["name"] = "Recipe: Free Action Potion", ["baseCost"] = 1800, ["vendorSell"] = 450, ["maxStackSize"] = 1, ["depositUnit"] = 100, ["isLimited"] = true, ["verifiedLive"] = false },
    [8925]  = { ["name"] = "Crystal Vial", ["baseCost"] = 500, ["vendorSell"] = 125, ["maxStackSize"] = 20, ["depositUnit"] = 50, ["isLimited"] = false, ["verifiedLive"] = true },
    [3713]  = { ["name"] = "Soothing Spices", ["baseCost"] = 160, ["vendorSell"] = 40, ["maxStackSize"] = 20, ["depositUnit"] = 20, ["isLimited"] = false, ["verifiedLive"] = false },
    [14341] = { ["name"] = "Rune Thread", ["baseCost"] = 5000, ["vendorSell"] = 1250, ["maxStackSize"] = 20, ["depositUnit"] = 150, ["isLimited"] = false, ["verifiedLive"] = true },
    [16072] = { ["name"] = "Expert Cookbook", ["baseCost"] = 10000, ["vendorSell"] = 2500, ["maxStackSize"] = 1, ["depositUnit"] = 250, ["isLimited"] = false, ["verifiedLive"] = false },
    [1179]  = { ["name"] = "Ice Cold Milk", ["baseCost"] = 125, ["vendorSell"] = 31, ["maxStackSize"] = 20, ["depositUnit"] = 15, ["isLimited"] = false, ["verifiedLive"] = true },
  },
  ["items"] = {
    -- NPC-to-AH Arbitrage Opportunities
    [17031] = { ["name"] = "Rune of Teleportation", ["minBuyout"] = 110, ["secondMinBuyout"] = 115, ["medianPrice"] = 125, ["numListings"] = 44, ["totalVolume"] = 380, ["lastSeenTimestamp"] = ${DEMO_FRESH_TS}, ["vendorSell"] = 25, ["maxStackSize"] = 10, ["depositUnit"] = 50 },
    [17032] = { ["name"] = "Rune of Portals", ["minBuyout"] = 2350, ["secondMinBuyout"] = 2400, ["medianPrice"] = 2500, ["numListings"] = 28, ["totalVolume"] = 190, ["lastSeenTimestamp"] = ${DEMO_FRESH_TS}, ["vendorSell"] = 500, ["maxStackSize"] = 10, ["depositUnit"] = 100 },
    [5637]  = { ["name"] = "Recipe: Free Action Potion", ["minBuyout"] = 14500, ["secondMinBuyout"] = 26000, ["medianPrice"] = 26000, ["numListings"] = 1, ["totalVolume"] = 1, ["lastSeenTimestamp"] = ${DEMO_AGING_TS}, ["vendorSell"] = 450, ["maxStackSize"] = 1, ["depositUnit"] = 100 },
    [8925]  = { ["name"] = "Crystal Vial", ["minBuyout"] = 680, ["secondMinBuyout"] = 700, ["medianPrice"] = 750, ["numListings"] = 60, ["totalVolume"] = 920, ["lastSeenTimestamp"] = ${DEMO_FRESH_TS}, ["vendorSell"] = 125, ["maxStackSize"] = 20, ["depositUnit"] = 50 },
    [3713]  = { ["name"] = "Soothing Spices", ["minBuyout"] = 240, ["secondMinBuyout"] = 250, ["medianPrice"] = 280, ["numListings"] = 35, ["totalVolume"] = 420, ["lastSeenTimestamp"] = ${DEMO_FRESH_TS}, ["vendorSell"] = 40, ["maxStackSize"] = 20, ["depositUnit"] = 20 },
    [14341] = { ["name"] = "Rune Thread", ["minBuyout"] = 5800, ["secondMinBuyout"] = 5950, ["medianPrice"] = 6200, ["numListings"] = 18, ["totalVolume"] = 240, ["lastSeenTimestamp"] = ${DEMO_AGING_TS}, ["vendorSell"] = 1250, ["maxStackSize"] = 20, ["depositUnit"] = 150 },
    [16072] = { ["name"] = "Expert Cookbook", ["minBuyout"] = 16500, ["secondMinBuyout"] = 18000, ["medianPrice"] = 19500, ["numListings"] = 4, ["totalVolume"] = 4, ["lastSeenTimestamp"] = ${DEMO_STALE_TS}, ["vendorSell"] = 2500, ["maxStackSize"] = 1, ["depositUnit"] = 250 },
    [1179]  = { ["name"] = "Ice Cold Milk", ["minBuyout"] = 95, ["secondMinBuyout"] = 105, ["medianPrice"] = 110, ["numListings"] = 15, ["totalVolume"] = 210, ["lastSeenTimestamp"] = ${DEMO_FRESH_TS}, ["vendorSell"] = 31, ["maxStackSize"] = 20, ["depositUnit"] = 15 },

    -- Vendor Shuffle (Zero-Risk Gold: AH MinBuyout < VendorSell)
    [4304]  = { ["name"] = "Thick Leather", ["minBuyout"] = 260, ["secondMinBuyout"] = 440, ["medianPrice"] = 450, ["numListings"] = 85, ["totalVolume"] = 1240, ["lastSeenTimestamp"] = ${DEMO_FRESH_TS}, ["vendorSell"] = 300, ["maxStackSize"] = 20, ["depositUnit"] = 45 },
    [8146]  = { ["name"] = "Wicked Claw", ["minBuyout"] = 410, ["secondMinBuyout"] = 580, ["medianPrice"] = 600, ["numListings"] = 22, ["totalVolume"] = 310, ["lastSeenTimestamp"] = ${DEMO_FRESH_TS}, ["vendorSell"] = 550, ["maxStackSize"] = 20, ["depositUnit"] = 80 },
    [14047] = { ["name"] = "Runecloth", ["minBuyout"] = 365, ["secondMinBuyout"] = 450, ["medianPrice"] = 480, ["numListings"] = 140, ["totalVolume"] = 2600, ["lastSeenTimestamp"] = ${DEMO_FRESH_TS}, ["vendorSell"] = 400, ["maxStackSize"] = 20, ["depositUnit"] = 60 },
    [8170]  = { ["name"] = "Rugged Leather", ["minBuyout"] = 445, ["secondMinBuyout"] = 600, ["medianPrice"] = 620, ["numListings"] = 64, ["totalVolume"] = 980, ["lastSeenTimestamp"] = ${DEMO_AGING_TS}, ["vendorSell"] = 500, ["maxStackSize"] = 20, ["depositUnit"] = 75 },

    -- General Market & High Deposit Risk Materials
    [10620] = { ["name"] = "Thorium Ore", ["minBuyout"] = 2900, ["secondMinBuyout"] = 3100, ["medianPrice"] = 3200, ["numListings"] = 120, ["totalVolume"] = 2100, ["lastSeenTimestamp"] = ${DEMO_FRESH_TS}, ["vendorSell"] = 150, ["maxStackSize"] = 20, ["depositUnit"] = 90 },
    [13463] = { ["name"] = "Dreamfoil", ["minBuyout"] = 4200, ["secondMinBuyout"] = 4400, ["medianPrice"] = 4500, ["numListings"] = 76, ["totalVolume"] = 1120, ["lastSeenTimestamp"] = ${DEMO_FRESH_TS}, ["vendorSell"] = 500, ["maxStackSize"] = 20, ["depositUnit"] = 75 },
    [13465] = { ["name"] = "Mountain Silversage", ["minBuyout"] = 6400, ["secondMinBuyout"] = 6700, ["medianPrice"] = 6900, ["numListings"] = 42, ["totalVolume"] = 640, ["lastSeenTimestamp"] = ${DEMO_FRESH_TS}, ["vendorSell"] = 550, ["maxStackSize"] = 20, ["depositUnit"] = 85 },
    [12360] = { ["name"] = "Arcanite Bar", ["minBuyout"] = 285000, ["secondMinBuyout"] = 292000, ["medianPrice"] = 298000, ["numListings"] = 14, ["totalVolume"] = 28, ["lastSeenTimestamp"] = ${DEMO_AGING_TS}, ["vendorSell"] = 2500, ["maxStackSize"] = 20, ["depositUnit"] = 375 },
    [13468] = { ["name"] = "Black Lotus", ["minBuyout"] = 940000, ["secondMinBuyout"] = 980000, ["medianPrice"] = 995000, ["numListings"] = 5, ["totalVolume"] = 6, ["lastSeenTimestamp"] = ${DEMO_STALE_TS}, ["vendorSell"] = 5000, ["maxStackSize"] = 10, ["depositUnit"] = 750 },
    [7068]  = { ["name"] = "Elemental Fire", ["minBuyout"] = 34500, ["secondMinBuyout"] = 36500, ["medianPrice"] = 37000, ["numListings"] = 31, ["totalVolume"] = 210, ["lastSeenTimestamp"] = ${DEMO_FRESH_TS}, ["vendorSell"] = 400, ["maxStackSize"] = 10, ["depositUnit"] = 60 },
  },
}
`;
