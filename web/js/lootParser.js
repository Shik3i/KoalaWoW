/**
 * ForeverRoll SavedVariables extractor ("Loot Cockpit"): second extractor next to parseSavedVariablesLua(), on the
 * same tokenizer / table parser (luaParser.js). Pure data in, pure data out, no DOM.
 *
 * The file is untrusted. Every value is checked and copied into a fresh structure of known fields; texts lose their
 * WoW colour codes and hyperlinks; unknown keys are never carried over. Tables are only read with Object.hasOwn(),
 * so keys such as "__proto__" or "constructor" in the file cannot reach anything.
 */

import { parseLuaTokens, tokenizeLua } from './luaParser.js';

/** Largest file that is read (bytes of the text). A SavedVariables file of ForeverRoll is a few MB at most. */
export const MAX_FILE_BYTES = 24 * 1024 * 1024;
/** Newest schema this dashboard understands (Migration.lua: CURRENT_SCHEMA). */
export const SUPPORTED_SCHEMA = 2;

const MAX_TEXT = 100;

// control characters, zero-width and bidirectional formatting characters (written as escapes on purpose)
const INVISIBLE = new RegExp('[\\u0000-\\u001f\\u007f-\\u009f\\u200b-\\u200f\\u2028-\\u202e\\u2060-\\u2069\\ufeff]', 'g');

export class LootFileError extends Error {
  /** @param {string} code  EMPTY | TOO_LARGE | AH_FILE | NO_DB | BAD_DB | PARSE */
  constructor(code, detail = '') {
    super(`${code}${detail ? `: ${detail}` : ''}`);
    this.name = 'LootFileError';
    this.code = code;
    this.detail = detail;
  }
}

/**
 * Text from the file for display: item links reduced to their name, colour codes, textures and control / bidi
 * characters removed, length limited. Never returns markup meaning; callers still escape.
 */
export function cleanText(value, max = MAX_TEXT) {
  if (typeof value !== 'string') return '';
  let s = value
    .replace(/\|H[^|]*\|h(.*?)\|h/gi, '$1')
    .replace(/\|cn[A-Za-z0-9_]+:/gi, '')
    .replace(/\|c[0-9a-fA-F]{0,8}/gi, '')
    .replace(/\|[rR]/g, '')
    .replace(/\|T[^|]*\|t/gi, '')
    .replace(/\|A[^|]*\|a/gi, '')
    .replace(/\|K[^|]*\|k/gi, '?')
    .replace(/\|[HhnN]/g, ' ')
    .replace(INVISIBLE, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  const m = /^\[(.*)\]$/.exec(s);
  if (m) s = m[1].trim();
  if (s.length > max) s = `${s.slice(0, max - 1)}…`;
  return s;
}

const own = (obj, key) => (obj !== null && typeof obj === 'object' && Object.hasOwn(obj, key) ? obj[key] : undefined);

function toNum(v) {
  if (typeof v === 'number') return Number.isFinite(v) ? v : undefined;
  if (typeof v === 'string' && v.trim() !== '') {
    const n = Number(v.trim());
    return Number.isFinite(n) ? n : undefined;
  }
  return undefined;
}

const toStr = (v) => (typeof v === 'string' ? v : undefined);
const toName = (v) => (typeof v === 'string' ? cleanText(v, 64) : undefined);

/** A Lua list: a positional array, or a table with the keys "1", "2", ... (ipairs: ends at the first hole). */
function asList(v) {
  if (Array.isArray(v)) return v;
  if (v === null || typeof v !== 'object') return [];
  const out = [];
  for (let i = 1; Object.hasOwn(v, String(i)); i += 1) out.push(v[String(i)]);
  return out;
}

const isTable = (v) => v !== null && typeof v === 'object';

function itemIdFromLink(link) {
  const m = typeof link === 'string' ? /item:(\d+)/.exec(link) : null;
  return m ? Number(m[1]) : undefined;
}

/**
 * Normalizes one ForeverRollDB table. Entries that are not tables are skipped and counted.
 * @returns {{ db: object, skipped: number }}
 */
export function normalizeForeverRollDB(raw) {
  let skipped = 0;
  const clientHints = { forever: 0, era: 0 };
  const noteName = (name) => {
    if (typeof name !== 'string') return;
    if (/\s/.test(name)) clientHints.forever += 1;
    else if (name.includes('-')) clientHints.era += 1;
  };

  const runs = [];
  for (const r of asList(own(raw, 'runs'))) {
    if (!isTable(r) || Array.isArray(r)) {
      skipped += 1;
      continue;
    }
    const items = [];
    for (const it of asList(own(r, 'items'))) {
      if (!isTable(it) || Array.isArray(it)) {
        skipped += 1;
        continue;
      }
      const link = toStr(own(it, 'itemLink'));
      if (link) {
        if (link.includes('|cnIQ')) clientHints.forever += 3;
        else if (/\|c[0-9a-fA-F]{8}\|H/.test(link)) clientHints.era += 3;
      }
      const itemID = toNum(own(it, 'itemID')) ?? itemIdFromLink(link);
      let name = cleanText(own(it, 'itemName'));
      if (!name && link) name = cleanText(link);
      if (!name && itemID !== undefined) name = `item:${itemID}`;
      const participants = [];
      for (const p of asList(own(it, 'participants'))) {
        if (!isTable(p)) continue;
        const pname = toName(own(p, 'name'));
        noteName(pname);
        participants.push({
          name: pname,
          rollType: toStr(own(p, 'rollType')),
          rollValue: toNum(own(p, 'rollValue')),
        });
      }
      const winner = toName(own(it, 'winner'));
      noteName(winner);
      const id = toStr(own(it, 'id'));
      items.push({
        id,
        timestamp: toNum(own(it, 'timestamp')),
        boss: toStr(own(it, 'boss')) === undefined ? undefined : cleanText(own(it, 'boss')),
        itemID,
        itemName: name,
        quality: toNum(own(it, 'quality')),
        outcome: toStr(own(it, 'outcome')),
        inferred: Boolean(own(it, 'inferred')),
        winner,
        winType: toStr(own(it, 'winType')),
        count: toNum(own(it, 'count')),
        deleted: Boolean(own(it, 'deleted')),
        simulated: Boolean(own(it, 'isSimulated')) || (typeof id === 'string' && id.startsWith('sim_')),
        participants,
      });
    }
    const char = toName(own(r, 'char'));
    noteName(char);
    runs.push({
      id: toStr(own(r, 'id')),
      char,
      instanceName: cleanText(own(r, 'instanceName')),
      difficultyName: cleanText(own(r, 'difficultyName')),
      instanceID: toNum(own(r, 'instanceID')),
      startedAt: toNum(own(r, 'startedAt')),
      updatedAt: toNum(own(r, 'updatedAt')),
      items,
    });
  }

  const customRolls = [];
  for (const c of asList(own(raw, 'customRolls'))) {
    if (!isTable(c) || Array.isArray(c)) {
      skipped += 1;
      continue;
    }
    const rolls = [];
    for (const x of asList(own(c, 'rolls'))) {
      if (!isTable(x)) continue;
      const player = toName(own(x, 'player'));
      noteName(player);
      const full = toStr(own(x, 'full'));
      rolls.push({
        player,
        full: full === undefined ? undefined : cleanText(full, 64),
        value: toNum(own(x, 'value')),
        minVal: toNum(own(x, 'minVal')),
        maxVal: toNum(own(x, 'maxVal')),
        timestamp: toNum(own(x, 'timestamp')),
      });
    }
    const winner = toName(own(c, 'winner'));
    const loser = toName(own(c, 'loser'));
    const char = toName(own(c, 'char'));
    noteName(winner);
    noteName(loser);
    noteName(char);
    customRolls.push({
      id: toStr(own(c, 'id')),
      kind: toStr(own(c, 'kind')),
      startedAt: toNum(own(c, 'startedAt')),
      finished: Boolean(own(c, 'finished')),
      aborted: Boolean(own(c, 'aborted')),
      winner,
      loser,
      char,
      rolls,
    });
  }

  const schema = toNum(own(raw, 'schemaVersion'));
  const client = clientHints.era > clientHints.forever ? 'era' : 'forever';
  return { db: { schemaVersion: schema ?? null, client, runs, customRolls }, skipped };
}

/**
 * Parses the text of ForeverRoll.lua.
 * @param {string} luaText
 * @param {{ maxBytes?: number }} [opts]
 * @returns {{ db: object, warnings: Array<{code: string, n?: number, schema?: number}> }}
 * @throws {LootFileError}
 */
export function parseForeverRollLua(luaText, opts = {}) {
  const maxBytes = opts.maxBytes ?? MAX_FILE_BYTES;
  if (typeof luaText !== 'string' || !luaText.trim()) throw new LootFileError('EMPTY');
  if (luaText.length > maxBytes) throw new LootFileError('TOO_LARGE');

  let globals;
  try {
    globals = parseLuaTokens(tokenizeLua(luaText));
  } catch (err) {
    if (/ForeverAHProfitDB/.test(luaText) && !/ForeverRollDB/.test(luaText)) throw new LootFileError('AH_FILE');
    if (err instanceof RangeError) throw new LootFileError('PARSE', 'nesting too deep');
    throw new LootFileError('PARSE', err instanceof Error ? err.message : String(err));
  }

  if (!Object.hasOwn(globals, 'ForeverRollDB')) {
    if (Object.hasOwn(globals, 'ForeverAHProfitDB')) throw new LootFileError('AH_FILE');
    throw new LootFileError('NO_DB');
  }
  const raw = globals.ForeverRollDB;
  if (!isTable(raw) || Array.isArray(raw)) throw new LootFileError('BAD_DB');

  const { db, skipped } = normalizeForeverRollDB(raw);
  const warnings = [];
  const hasData = db.runs.length > 0 || db.customRolls.length > 0;
  if (db.schemaVersion === null && hasData) warnings.push({ code: 'OLD_SCHEMA' });
  if (db.schemaVersion !== null && db.schemaVersion > SUPPORTED_SCHEMA) {
    warnings.push({ code: 'NEWER_SCHEMA', schema: db.schemaVersion });
  }
  if (skipped > 0) warnings.push({ code: 'SKIPPED', n: skipped });
  return { db, warnings };
}
