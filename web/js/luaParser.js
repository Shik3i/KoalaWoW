/**
 * Pure client-side Lua SavedVariables tokenizer, recursive-descent table parser,
 * and normalized ForeverAHProfitDB extractor.
 * Zero eval() / new Function() usage; strict syntax validation and high-throughput scanning.
 */

const BUILTIN_VENDOR_METADATA = {
  17031: { name: 'Rune of Teleportation', vendorBuy: 100, vendorSell: 25, maxStack: 10, depositUnit: 50 },
  17032: { name: 'Rune of Portals', vendorBuy: 2000, vendorSell: 500, maxStack: 10, depositUnit: 100 },
  3372: { name: 'Leaded Vial', vendorBuy: 40, vendorSell: 10, maxStack: 20, depositUnit: 15 },
  8925: { name: 'Crystal Vial', vendorBuy: 500, vendorSell: 125, maxStack: 20, depositUnit: 50 },
  3713: { name: 'Soothing Spices', vendorBuy: 160, vendorSell: 40, maxStack: 20, depositUnit: 20 },
  14341: { name: 'Rune Thread', vendorBuy: 5000, vendorSell: 1250, maxStack: 20, depositUnit: 150 },
  5637: { name: 'Recipe: Free Action Potion', vendorBuy: 1800, vendorSell: 450, maxStack: 1, depositUnit: 100, isLimited: true },
  16072: { name: 'Expert Cookbook', vendorBuy: 10000, vendorSell: 2500, maxStack: 1, depositUnit: 250 },
  1179: { name: 'Ice Cold Milk', vendorBuy: 125, vendorSell: 31, maxStack: 20, depositUnit: 15 },
};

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
 * @param {string} src
 */
function tokenizeLua(src) {
  const tokens = [];
  let i = 0;
  const len = src.length;

  while (i < len) {
    const code = src.charCodeAt(i);

    // Whitespace: space, \t, \n, \r
    if (code === 32 || code === 9 || code === 10 || code === 13) {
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
        tokens.push({ type: 'string', value });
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
      tokens.push({ type: ch, value: ch });
      i += 1;
      continue;
    }

    // Quoted strings: "..." or '...'
    if (code === 34 || code === 39) {
      const quoteCode = code;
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
      tokens.push({ type: 'string', value: str });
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
      tokens.push({ type: 'number', value: Number.isFinite(num) ? num : 0 });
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
      if (word === 'true') tokens.push({ type: 'boolean', value: true });
      else if (word === 'false') tokens.push({ type: 'boolean', value: false });
      else if (word === 'nil') tokens.push({ type: 'nil', value: null });
      else tokens.push({ type: 'ident', value: word });
      continue;
    }

    throw new Error(`Unexpected character "${src[i]}" at offset ${i} in Lua SavedVariables.`);
  }

  return tokens;
}

/**
 * Recursive-descent parser for Lua values/tables.
 * @param {Array} tokens
 */
function parseLuaTokens(tokens) {
  let pos = 0;

  const peek = () => tokens[pos];
  const consume = () => tokens[pos++];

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
      consume();
      return tok.value;
    }

    throw new Error(`Unexpected token "${tok.value}" while parsing Lua table.`);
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
        if (val !== null) obj[String(key)] = val;
        hasExplicitKey = true;
        continue;
      }

      // ident = value
      if (tok.type === 'ident' && tokens[pos + 1]?.type === '=') {
        const key = consume().value;
        consume(); // '='
        const val = parseValue();
        if (val !== null) obj[key] = val;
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
      globals[varName] = parseValue();
    } else {
      throw new Error(`Unexpected top-level token "${tok.value}" in Lua SavedVariables.`);
    }
  }

  return globals;
}

/**
 * Parses ForeverAHProfit.lua SavedVariables content and returns normalized items + metadata.
 * @param {string} luaText
 * @returns {{ meta: object, config: object, items: Array<object> }}
 */
export function parseSavedVariablesLua(luaText) {
  if (typeof luaText !== 'string' || !luaText.trim()) {
    throw new Error('SavedVariables input is empty.');
  }

  const tokens = tokenizeLua(luaText);
  if (tokens.length === 0) {
    throw new Error('SavedVariables file contains only comments or whitespace.');
  }

  const parsedGlobals = parseLuaTokens(tokens);
  const db = parsedGlobals.ForeverAHProfitDB || parsedGlobals;

  if (
    !db ||
    typeof db !== 'object' ||
    ((!db.items || typeof db.items !== 'object') &&
      (!db.vendorBuy || typeof db.vendorBuy !== 'object'))
  ) {
    throw new Error('Could not locate valid ForeverAHProfitDB items or vendorBuy tables.');
  }

  const rawItems = db.items && typeof db.items === 'object' ? db.items : {};
  const rawVendors = db.vendorBuy && typeof db.vendorBuy === 'object' ? db.vendorBuy : {};

  const seenIds = new Set();
  const items = [];

  const pushNormalizedItem = (idStr) => {
    if (seenIds.has(idStr)) return;
    seenIds.add(idStr);

    const itemID = Number(idStr);
    if (!Number.isFinite(itemID) || itemID <= 0) return;

    const ahEntry = rawItems[idStr] || {};
    const vendorEntry = rawVendors[idStr] || {};
    const builtin = BUILTIN_VENDOR_METADATA[itemID] || {};

    const minBuyout = Math.max(0, Math.round(Number(ahEntry.minBuyout) || 0));
    const medianPrice = Math.max(minBuyout, Math.round(Number(ahEntry.medianPrice) || minBuyout));
    const vendorBuy = Math.max(
      0,
      Math.round(Number(vendorEntry.baseCost ?? ahEntry.vendorBuy ?? builtin.vendorBuy) || 0),
    );
    const vendorSell = Math.max(
      0,
      Math.round(Number(ahEntry.vendorSell ?? vendorEntry.vendorSell ?? builtin.vendorSell) || 0),
    );
    const maxStackSize = Math.max(
      1,
      Math.floor(Number(ahEntry.maxStackSize ?? vendorEntry.maxStackSize ?? builtin.maxStack) || 1),
    );
    const depositUnitCost = Math.max(
      0,
      Math.round(
        Number(
          ahEntry.depositUnit ??
            vendorEntry.depositUnit ??
            builtin.depositUnit ??
            Math.max(15, Math.floor(vendorSell * 0.15)),
        ) || 0,
      ),
    );

    items.push({
      itemID,
      name: String(ahEntry.name || vendorEntry.name || builtin.name || `Item #${itemID}`),
      minBuyout,
      medianPrice,
      numListings: Math.max(0, Math.floor(Number(ahEntry.numListings) || 0)),
      lastSeenTimestamp: Number(ahEntry.lastSeenTimestamp) || 0,
      vendorBuy,
      vendorSell,
      maxStackSize,
      depositUnitCost,
      isLimited: Boolean(vendorEntry.isLimited ?? builtin.isLimited),
    });
  };

  for (const idStr of Object.keys(rawItems)) pushNormalizedItem(idStr);
  for (const idStr of Object.keys(rawVendors)) pushNormalizedItem(idStr);

  return {
    meta: db.meta || {},
    config: db.config || {},
    items,
  };
}

export const DEMO_SAVED_VARIABLES_LUA = `-- ForeverAHProfit SavedVariables Demo Export (WoW: Forever)
ForeverAHProfitDB = {
  ["meta"] = {
    ["realm"] = "WoW: Forever - EU",
    ["faction"] = "Alliance",
    ["lastFullScan"] = 1762980000,
    ["totalAuctionsScanned"] = 38420,
    ["version"] = "1.0.0",
  },
  ["config"] = {
    ["repDiscountPct"] = 10,
    ["ahCutPct"] = 5,
    ["minAuctionDeposit"] = 100,
  },
  ["vendorBuy"] = {
    [17031] = { ["name"] = "Rune of Teleportation", ["baseCost"] = 100, ["vendorSell"] = 25, ["maxStackSize"] = 10, ["depositUnit"] = 50, ["isLimited"] = false },
    [17032] = { ["name"] = "Rune of Portals", ["baseCost"] = 2000, ["vendorSell"] = 500, ["maxStackSize"] = 10, ["depositUnit"] = 100, ["isLimited"] = false },
    [5637]  = { ["name"] = "Recipe: Free Action Potion", ["baseCost"] = 1800, ["vendorSell"] = 450, ["maxStackSize"] = 1, ["depositUnit"] = 100, ["isLimited"] = true },
    [8925]  = { ["name"] = "Crystal Vial", ["baseCost"] = 500, ["vendorSell"] = 125, ["maxStackSize"] = 20, ["depositUnit"] = 50, ["isLimited"] = false },
    [3713]  = { ["name"] = "Soothing Spices", ["baseCost"] = 160, ["vendorSell"] = 40, ["maxStackSize"] = 20, ["depositUnit"] = 20, ["isLimited"] = false },
    [14341] = { ["name"] = "Rune Thread", ["baseCost"] = 5000, ["vendorSell"] = 1250, ["maxStackSize"] = 20, ["depositUnit"] = 150, ["isLimited"] = false },
    [16072] = { ["name"] = "Expert Cookbook", ["baseCost"] = 10000, ["vendorSell"] = 2500, ["maxStackSize"] = 1, ["depositUnit"] = 250, ["isLimited"] = false },
    [1179]  = { ["name"] = "Ice Cold Milk", ["baseCost"] = 125, ["vendorSell"] = 31, ["maxStackSize"] = 20, ["depositUnit"] = 15, ["isLimited"] = false },
  },
  ["items"] = {
    -- NPC-to-AH Arbitrage Opportunities
    [17031] = { ["name"] = "Rune of Teleportation", ["minBuyout"] = 110, ["medianPrice"] = 125, ["numListings"] = 44, ["vendorSell"] = 25, ["maxStackSize"] = 10, ["depositUnit"] = 50 },
    [17032] = { ["name"] = "Rune of Portals", ["minBuyout"] = 2350, ["medianPrice"] = 2500, ["numListings"] = 28, ["vendorSell"] = 500, ["maxStackSize"] = 10, ["depositUnit"] = 100 },
    [5637]  = { ["name"] = "Recipe: Free Action Potion", ["minBuyout"] = 14500, ["medianPrice"] = 18000, ["numListings"] = 2, ["vendorSell"] = 450, ["maxStackSize"] = 1, ["depositUnit"] = 100 },
    [8925]  = { ["name"] = "Crystal Vial", ["minBuyout"] = 680, ["medianPrice"] = 750, ["numListings"] = 60, ["vendorSell"] = 125, ["maxStackSize"] = 20, ["depositUnit"] = 50 },
    [3713]  = { ["name"] = "Soothing Spices", ["minBuyout"] = 240, ["medianPrice"] = 280, ["numListings"] = 35, ["vendorSell"] = 40, ["maxStackSize"] = 20, ["depositUnit"] = 20 },
    [14341] = { ["name"] = "Rune Thread", ["minBuyout"] = 5800, ["medianPrice"] = 6200, ["numListings"] = 18, ["vendorSell"] = 1250, ["maxStackSize"] = 20, ["depositUnit"] = 150 },
    [16072] = { ["name"] = "Expert Cookbook", ["minBuyout"] = 16500, ["medianPrice"] = 19500, ["numListings"] = 4, ["vendorSell"] = 2500, ["maxStackSize"] = 1, ["depositUnit"] = 250 },
    [1179]  = { ["name"] = "Ice Cold Milk", ["minBuyout"] = 95, ["medianPrice"] = 110, ["numListings"] = 15, ["vendorSell"] = 31, ["maxStackSize"] = 20, ["depositUnit"] = 15 },

    -- Vendor Shuffle (Zero-Risk Gold: AH MinBuyout < VendorSell)
    [4304]  = { ["name"] = "Thick Leather", ["minBuyout"] = 260, ["medianPrice"] = 450, ["numListings"] = 85, ["vendorSell"] = 300, ["maxStackSize"] = 20, ["depositUnit"] = 45 },
    [8146]  = { ["name"] = "Wicked Claw", ["minBuyout"] = 410, ["medianPrice"] = 600, ["numListings"] = 22, ["vendorSell"] = 550, ["maxStackSize"] = 20, ["depositUnit"] = 80 },
    [14047] = { ["name"] = "Runecloth", ["minBuyout"] = 365, ["medianPrice"] = 480, ["numListings"] = 140, ["vendorSell"] = 400, ["maxStackSize"] = 20, ["depositUnit"] = 60 },
    [8170]  = { ["name"] = "Rugged Leather", ["minBuyout"] = 445, ["medianPrice"] = 620, ["numListings"] = 64, ["vendorSell"] = 500, ["maxStackSize"] = 20, ["depositUnit"] = 75 },

    -- General Market & High Deposit Risk Materials
    [10620] = { ["name"] = "Thorium Ore", ["minBuyout"] = 2900, ["medianPrice"] = 3200, ["numListings"] = 120, ["vendorSell"] = 150, ["maxStackSize"] = 20, ["depositUnit"] = 90 },
    [13463] = { ["name"] = "Dreamfoil", ["minBuyout"] = 4200, ["medianPrice"] = 4500, ["numListings"] = 76, ["vendorSell"] = 500, ["maxStackSize"] = 20, ["depositUnit"] = 75 },
    [13465] = { ["name"] = "Mountain Silversage", ["minBuyout"] = 6400, ["medianPrice"] = 6900, ["numListings"] = 42, ["vendorSell"] = 550, ["maxStackSize"] = 20, ["depositUnit"] = 85 },
    [12360] = { ["name"] = "Arcanite Bar", ["minBuyout"] = 285000, ["medianPrice"] = 298000, ["numListings"] = 14, ["vendorSell"] = 2500, ["maxStackSize"] = 20, ["depositUnit"] = 375 },
    [13468] = { ["name"] = "Black Lotus", ["minBuyout"] = 940000, ["medianPrice"] = 995000, ["numListings"] = 5, ["vendorSell"] = 5000, ["maxStackSize"] = 10, ["depositUnit"] = 750 },
    [7068]  = { ["name"] = "Elemental Fire", ["minBuyout"] = 34500, ["medianPrice"] = 37000, ["numListings"] = 31, ["vendorSell"] = 400, ["maxStackSize"] = 10, ["depositUnit"] = 60 },
  },
}
`;
