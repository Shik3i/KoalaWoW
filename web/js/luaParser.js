/**
 * Pure client-side Lua SavedVariables tokenizer, recursive-descent table parser,
 * and normalized ForeverAHProfitDB extractor.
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

/**
 * Tokenizes a Lua SavedVariables string.
 * @param {string} src
 */
function tokenizeLua(src) {
  const tokens = [];
  let i = 0;
  const len = src.length;

  while (i < len) {
    const ch = src[i];

    // Whitespace
    if (ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r') {
      i += 1;
      continue;
    }

    // Comments: --[[ ... ]] or -- ...
    if (ch === '-' && src[i + 1] === '-') {
      if (src[i + 2] === '[' && src[i + 3] === '[') {
        const end = src.indexOf(']]', i + 4);
        i = end === -1 ? len : end + 2;
      } else {
        const nl = src.indexOf('\n', i + 2);
        i = nl === -1 ? len : nl + 1;
      }
      continue;
    }

    // Punctuation
    if (ch === '{' || ch === '}' || ch === '[' || ch === ']' || ch === '=' || ch === ',') {
      tokens.push({ type: ch, value: ch });
      i += 1;
      continue;
    }

    // Strings: "..." or '...'
    if (ch === '"' || ch === "'") {
      const quote = ch;
      i += 1;
      let str = '';
      while (i < len && src[i] !== quote) {
        if (src[i] === '\\' && i + 1 < len) {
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
      i += 1; // closing quote
      tokens.push({ type: 'string', value: str });
      continue;
    }

    // Numbers (integers, floats, negatives, hex)
    if ((ch >= '0' && ch <= '9') || (ch === '-' && src[i + 1] >= '0' && src[i + 1] <= '9')) {
      let start = i;
      if (ch === '-') i += 1;
      while (i < len && /[0-9a-fA-FxX.]/.test(src[i])) {
        i += 1;
      }
      const raw = src.slice(start, i);
      const num = Number(raw);
      tokens.push({ type: 'number', value: Number.isFinite(num) ? num : 0 });
      continue;
    }

    // Identifiers / booleans / nil
    if (/[a-zA-Z_]/.test(ch)) {
      const start = i;
      while (i < len && /[a-zA-Z0-9_]/.test(src[i])) {
        i += 1;
      }
      const word = src.slice(start, i);
      if (word === 'true') tokens.push({ type: 'boolean', value: true });
      else if (word === 'false') tokens.push({ type: 'boolean', value: false });
      else if (word === 'nil') tokens.push({ type: 'nil', value: null });
      else tokens.push({ type: 'ident', value: word });
      continue;
    }

    // Skip unknown characters safely
    i += 1;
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
    if (!tok) return null;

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

    consume();
    return null;
  }

  function parseTable() {
    consume(); // '{'
    const entries = [];
    let arrayIndex = 1;
    let hasExplicitStringOrNonSeqKey = false;

    while (pos < tokens.length) {
      const tok = peek();
      if (!tok || tok.type === '}') {
        if (tok && tok.type === '}') consume();
        break;
      }
      if (tok.type === ',') {
        consume();
        continue;
      }

      // [key] = value
      if (tok.type === '[') {
        consume(); // '['
        const key = parseValue();
        if (peek()?.type === ']') consume();
        if (peek()?.type === '=') consume();
        const val = parseValue();
        entries.push([key, val]);
        hasExplicitStringOrNonSeqKey = true;
        continue;
      }

      // ident = value
      if (tok.type === 'ident' && tokens[pos + 1]?.type === '=') {
        const key = consume().value;
        consume(); // '='
        const val = parseValue();
        entries.push([key, val]);
        hasExplicitStringOrNonSeqKey = true;
        continue;
      }

      // Positional array entry
      const val = parseValue();
      entries.push([arrayIndex, val]);
      arrayIndex += 1;
    }

    if (!hasExplicitStringOrNonSeqKey && entries.length > 0) {
      return entries.map(([, v]) => v);
    }

    const obj = {};
    for (const [k, v] of entries) {
      if (v !== null) {
        obj[String(k)] = v;
      }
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
      consume();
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
  const parsedGlobals = parseLuaTokens(tokens);
  const db = parsedGlobals.ForeverAHProfitDB || parsedGlobals;

  if (!db || typeof db !== 'object') {
    throw new Error('Could not locate ForeverAHProfitDB table in Lua file.');
  }

  const rawItems = db.items && typeof db.items === 'object' ? db.items : {};
  const rawVendors = db.vendorBuy && typeof db.vendorBuy === 'object' ? db.vendorBuy : {};

  const allIds = new Set([
    ...Object.keys(rawItems),
    ...Object.keys(rawVendors),
  ]);

  const items = [];
  for (const idStr of allIds) {
    const itemID = Number(idStr);
    if (!Number.isFinite(itemID) || itemID <= 0) continue;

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
  }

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
