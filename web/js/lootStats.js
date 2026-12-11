/**
 * Loot Cockpit evaluation: the numbers of the ForeverRoll addon, recomputed from the normalized SavedVariables
 * (lootParser.js). Pure functions, no DOM. The rules are ports of the addon and must stay equal to it:
 *   - computeStats  <-> History:GetStatsEx   (items, rolls, wins, luck, distribution, /roll statistics)
 *   - computeDrops  <-> Drops:Get / Visible   (instance -> boss -> item, the personal drop table)
 *   - computeRivals <-> History:GetRivals     (Deathroll record per opponent)
 * tests/loot-cockpit-addon.test.mjs runs the same history through the real addon and through these functions.
 *
 * What the file cannot tell: a run without `char` has no known owner. The addon counts a name in it as "mine" when it
 * is the character that is logged in; the page, which knows no login, when it is one of the characters the file names
 * as recorders (the same as the addon for a file of one character). A character filter never takes such runs.
 */

/** From this number of rolls on the addon states a luck value (History.lua: LUCK_MIN_ROLLS). */
export const LUCK_MIN_ROLLS = 20;
/** Direct loot this close (seconds) to a rolled drop of the same item is that drop's loot message (Drops.lua). */
const MERGE_SECONDS = 120;

const TIER = new Map([['NEED', 3], ['GREED', 2], ['DE', 1]]);
const tierOf = (rollType) => (typeof rollType === 'string' ? TIER.get(rollType) : undefined);

/** The name rules of the clients (Core.lua: StripRealm / CanonicalName / NormalizePlayerKey, without the live roster). */
export function makeNameKeys(client, ownChars = []) {
  const era = client === 'era';
  const lower = (s) => s.replace(/[A-Z]/g, (c) => c.toLowerCase()); // Lua's lower() only knows ASCII
  const strip = (name) => {
    if (!name) return '';
    if (!era) return name;
    const m = /^([^-]+)/.exec(name);
    return m ? m[1] : name;
  };
  const key = (name) => {
    const clean = strip(name);
    if (clean === '') return '';
    const l = lower(clean);
    return era ? l : l.replace(/-/g, ' ');
  };
  /** identity of an opponent: on Era the full name with realm, when the chat gave one (History.lua: RivalKey) */
  const rivalKey = (name, full) => {
    let k = key(name);
    if (full !== undefined && era && full.includes('-')) k = lower(full);
    return k;
  };
  const ownKeys = new Set();
  for (const c of ownChars) {
    const k = key(c);
    if (k !== '') ownKeys.add(k);
  }
  const isOwner = (ownerChar, name) => {
    if (!name) return false;
    if (ownerChar === undefined) return ownKeys.has(key(name)); // unknown recorder: one of the own characters
    return key(ownerChar) === key(name);
  };
  return { key, rivalKey, isOwner };
}

function bucketOf(v, lo, hi) {
  const i = Math.floor(((v - lo) / (hi - lo + 1)) * 10) + 1;
  return i < 1 ? 1 : i > 10 ? 10 : i;
}

function periodStart(days, now) {
  return Number(days) > 0 ? now - Number(days) * 86400 : null;
}

const finished = (o) => o.outcome === 'WON' || o.outcome === 'ALL_PASSED';

/**
 * ItemChance: the owner's share of an item in "expected wins" (1 / number of players at the highest choice, 0 for
 * a lower choice, undefined when the owner did not roll).
 */
function itemChance(item, ownerChar, isOwner) {
  let mine;
  let top = 0;
  let atTop = 0;
  for (const p of item.participants) {
    const t = tierOf(p.rollType);
    if (t) {
      if (t > top) {
        top = t;
        atTop = 1;
      } else if (t === top) atTop += 1;
      if (isOwner(ownerChar, p.name)) mine = t;
    }
  }
  if (mine === undefined) return undefined;
  return mine === top ? 1 / atTop : 0;
}

const rkey = (v) => (v === undefined ? 'nil' : String(v));

/**
 * @param {object} db   normalized database (parseForeverRollLua().db)
 * @param {{ char?: string, days?: number, now?: number }} [opts]
 */
/** the recorders the file names (runs and rolls with `char`) */
function recorders(db) {
  const out = [];
  for (const r of db.runs) if (r.char !== undefined) out.push(r.char);
  for (const c of db.customRolls) if (c.char !== undefined) out.push(c.char);
  return out;
}

export function computeStats(db, opts = {}) {
  const names = makeNameKeys(db.client, recorders(db));
  const { key, isOwner } = names;
  const charKey = opts.char ? key(opts.char) : null;
  const now = opts.now ?? Date.now() / 1000;
  const since = periodStart(opts.days, now);
  const charOk = (char) => !charKey || (char !== undefined && key(char) === charKey);

  const loot = {
    items: 0, rolls: 0, wins: 0, rollSum: 0, rollCount: 0, crit100: 0, fail1: 0, buckets: new Array(10).fill(0),
    bestStreak: 0, luckRolls: 0, luckWins: 0, luckExpected: 0, runs: 0, unassignedItems: 0,
  };
  const mine = [];
  for (const run of db.runs) {
    if (!charOk(run.char)) continue;
    let touched = false;
    for (const item of run.items) {
      const ts = item.timestamp ?? 0;
      if (since !== null && ts < since) continue;
      touched = true;
      if (!finished(item)) continue;
      loot.items += 1;
      if (run.char === undefined) loot.unassignedItems += 1;
      let rolled = false;
      for (const p of item.participants) {
        const own = isOwner(run.char, p.name);
        if (tierOf(p.rollType) && own) rolled = true;
        if (own && p.rollValue !== undefined) {
          loot.rollSum += p.rollValue;
          loot.rollCount += 1;
          loot.buckets[bucketOf(p.rollValue, 1, 100) - 1] += 1;
          if (p.rollValue === 100) loot.crit100 += 1;
          if (p.rollValue === 1) loot.fail1 += 1;
        }
      }
      const won = item.outcome === 'WON' && isOwner(run.char, item.winner);
      if (rolled) {
        loot.rolls += 1;
        mine.push({ t: ts, won });
      }
      if (won) loot.wins += 1;
      if (!item.inferred) {
        const chance = itemChance(item, run.char, isOwner);
        if (chance !== undefined) {
          loot.luckRolls += 1;
          loot.luckExpected += chance;
          if (won) loot.luckWins += 1;
        }
      }
    }
    if (touched || since === null) loot.runs += 1;
  }
  mine.sort((a, b) => a.t - b.t);
  let streak = 0;
  for (const e of mine) {
    streak = e.won ? streak + 1 : 0;
    if (streak > loot.bestStreak) loot.bestStreak = streak;
  }
  loot.avg = loot.rollCount > 0 ? loot.rollSum / loot.rollCount : 0;
  loot.luckPercent =
    loot.luckRolls >= LUCK_MIN_ROLLS && loot.luckExpected > 0
      ? ((loot.luckWins - loot.luckExpected) / loot.luckExpected) * 100
      : null;

  const custom = {
    rolls: 0, rollSum: 0, rollCount: 0, crit100: 0, fail1: 0, drWins: 0, drLosses: 0, buckets: new Array(10).fill(0),
  };
  const seen = new Set();
  for (const cr of db.customRolls) {
    if (!charOk(cr.char) || (since !== null && (cr.startedAt ?? 0) < since)) continue;
    if (cr.kind === 'DEATHROLL' && cr.finished) {
      if (isOwner(cr.char, cr.winner)) custom.drWins += 1;
      if (isOwner(cr.char, cr.loser)) custom.drLosses += 1;
    }
    if (cr.kind === 'RAID') continue;
    for (const r of cr.rolls) {
      const k = `${rkey(r.player)}|${rkey(r.timestamp)}|${rkey(r.value)}|${rkey(r.minVal)}-${rkey(r.maxVal)}`;
      if (seen.has(k)) continue;
      seen.add(k);
      if (isOwner(cr.char, r.player) && r.value !== undefined) {
        custom.rolls += 1;
        if (r.value === 1) custom.fail1 += 1;
        if (r.value === r.maxVal && r.maxVal >= 100) custom.crit100 += 1;
        if (r.minVal === 1 && r.maxVal === 100) {
          custom.rollSum += r.value;
          custom.rollCount += 1;
          custom.buckets[bucketOf(r.value, 1, 100) - 1] += 1;
        }
      }
    }
  }
  custom.avg = custom.rollCount > 0 ? custom.rollSum / custom.rollCount : 0;
  return { loot, custom };
}

/**
 * The luck curve: for every item the character rolled for (not guessed ones) the running sum of wins and of expected
 * wins, oldest first. The last point equals luckWins / luckExpected of computeStats.
 * @returns {Array<{ t: number, wins: number, expected: number, n: number, won: boolean, chance: number, name: string }>}
 */
export function computeLuckCurve(db, opts = {}) {
  const { key, isOwner } = makeNameKeys(db.client, recorders(db));
  const charKey = opts.char ? key(opts.char) : null;
  const now = opts.now ?? Date.now() / 1000;
  const since = periodStart(opts.days, now);
  const pts = [];
  for (const run of db.runs) {
    if (charKey && !(run.char !== undefined && key(run.char) === charKey)) continue;
    for (const item of run.items) {
      const ts = item.timestamp ?? 0;
      if (since !== null && ts < since) continue;
      if (!finished(item) || item.inferred) continue;
      const chance = itemChance(item, run.char, isOwner);
      if (chance === undefined) continue;
      pts.push({ t: ts, won: item.outcome === 'WON' && isOwner(run.char, item.winner), chance, name: item.itemName });
    }
  }
  pts.sort((a, b) => a.t - b.t);
  let wins = 0;
  let expected = 0;
  return pts.map((p, i) => {
    if (p.won) wins += 1;
    expected += p.chance;
    return { t: p.t, wins, expected, n: i + 1, won: p.won, chance: p.chance, name: p.name };
  });
}

/** characters that recorded something (History:ListChars), by their name key */
export function listChars(db) {
  const { key } = makeNameKeys(db.client);
  const seen = new Set();
  const list = [];
  const add = (name) => {
    if (typeof name !== 'string' || name === '') return;
    const k = key(name);
    if (!seen.has(k)) {
      seen.add(k);
      list.push(name);
    }
  };
  for (const r of db.runs) add(r.char);
  for (const c of db.customRolls) add(c.char);
  return list.sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));
}

export function countUnassigned(db) {
  return {
    runs: db.runs.filter((r) => r.char === undefined).length,
    customRolls: db.customRolls.filter((c) => c.char === undefined).length,
  };
}

// ---------------------------------------------------------------------------------------------------------------
// Drop table (Drops.lua). An observation of the saved runs, nothing else.
// ---------------------------------------------------------------------------------------------------------------

function groupOf(run) {
  const id = run.instanceID;
  const diff = run.difficultyName || '';
  if (id !== undefined && id > 0) return { key: `i${id}|${diff}`, kind: 'INSTANCE', id, diff };
  if (id === 0) return { key: 'world', kind: 'WORLD', id: 0, diff: '' };
  if (run.instanceName) return { key: `n|${run.instanceName}`, kind: 'NAMED', id: undefined, diff: '' };
  return { key: '?', kind: 'UNKNOWN', id: undefined, diff: '' };
}

function runDrops(run, owner, key, since) {
  const rolled = [];
  const directs = [];
  run.items.forEach((item, i) => {
    if (item.deleted || item.simulated) return;
    if (!(item.outcome === 'WON' || item.outcome === 'ALL_PASSED' || item.outcome === 'DIRECT_LOOT')) return;
    if (item.itemID === undefined) return;
    const at = item.timestamp ?? run.updatedAt ?? run.startedAt ?? 0;
    if (since !== null && at < since) return;
    const rec = { id: item.itemID, entry: item, at, order: i };
    (item.outcome === 'DIRECT_LOOT' ? directs : rolled).push(rec);
  });
  directs.sort((a, b) => (a.at !== b.at ? a.at - b.at : a.order - b.order));
  const claimed = new Map();
  const out = [];
  for (const d of directs) {
    let units = d.entry.count ?? 1;
    if (units < 1) units = 1;
    let best;
    let bestDt = 0;
    let bestExact = false;
    for (const r of rolled) {
      if (r.id === d.id && !claimed.has(r)) {
        const dt = r.at > d.at ? r.at - d.at : d.at - r.at;
        const known = r.entry.winner !== undefined && d.entry.winner !== undefined;
        const exact = known ? key(r.entry.winner) === key(d.entry.winner) : false;
        if (
          dt <= MERGE_SECONDS &&
          (exact || !known) &&
          (!best || (exact && !bestExact) || (exact === bestExact && dt < bestDt))
        ) {
          best = r;
          bestDt = dt;
          bestExact = exact;
        }
      }
    }
    if (best) {
      claimed.set(best, d);
      units -= 1;
    }
    if (units > 0) {
      out.push({ id: d.id, direct: true, entry: d.entry, at: d.at, units, got: owner(d.entry.winner) ? units : 0 });
    }
  }
  for (const r of rolled) {
    const e = r.entry;
    const c = claimed.get(r);
    const got = (e.outcome === 'WON' && owner(e.winner)) || (c && owner(c.entry.winner)) || false;
    const boss = typeof e.boss === 'string' && e.boss !== '' ? e.boss : undefined;
    out.push({ id: r.id, boss, entry: e, at: r.at, units: 1, got: got ? 1 : 0 });
  }
  return out;
}

const lowerAscii = (s) => s.replace(/[A-Z]/g, (c) => c.toLowerCase());
const cmp = (a, b) => (a < b ? -1 : a > b ? 1 : 0);

/**
 * @param {object} db
 * @param {{ char?: string, days?: number, now?: number }} [opts]
 * @returns {{ groups: Array<object> }}
 */
export function computeDrops(db, opts = {}) {
  const { key, isOwner } = makeNameKeys(db.client, recorders(db));
  const charKey = opts.char ? key(opts.char) : '';
  const now = opts.now ?? Date.now() / 1000;
  const since = periodStart(opts.days, now);
  const groups = [];
  const byKey = new Map();
  for (const run of db.runs) {
    if (charKey !== '' && !(run.char !== undefined && key(run.char) === charKey)) continue;
    const ownerChar = run.char;
    const list = runDrops(run, (name) => isOwner(ownerChar, name), key, since);
    if (list.length === 0) continue;
    const gi = groupOf(run);
    let g = byKey.get(gi.key);
    if (!g) {
      g = {
        key: gi.key, kind: gi.kind, instanceID: gi.id, difficulty: gi.diff, runs: 0, drops: 0, mine: 0, last: -1,
        name: undefined, bosses: [], bossBy: new Map(), itemCount: 0,
      };
      byKey.set(gi.key, g);
      groups.push(g);
    }
    const at = run.updatedAt ?? run.startedAt ?? 0;
    g.runs += 1;
    if (at > g.last) {
      g.last = at;
      if (run.instanceName) g.name = run.instanceName;
    }
    for (const d of list) {
      const kind = d.direct ? 'DIRECT' : d.boss ? 'BOSS' : 'NONE';
      const bkey = kind === 'BOSS' ? `b|${d.boss}` : `\u0001${kind}`;
      let b = g.bossBy.get(bkey);
      if (!b) {
        b = { key: bkey, kind, name: kind === 'BOSS' ? d.boss : undefined, items: [], itemBy: new Map(), drops: 0, last: 0 };
        g.bossBy.set(bkey, b);
        g.bosses.push(b);
      }
      let it = b.itemBy.get(d.id);
      if (!it) {
        it = { itemID: d.id, seen: 0, mine: 0, last: -1 };
        b.itemBy.set(d.id, it);
        b.items.push(it);
      }
      it.seen += d.units;
      it.mine += d.got;
      b.drops += d.units;
      if (d.at > b.last) b.last = d.at;
      if (d.at > it.last) {
        it.last = d.at;
        it.name = d.entry.itemName || `item:${d.id}`;
        it.lname = lowerAscii(it.name);
        it.quality = d.entry.quality ?? 1;
      }
      g.drops += d.units;
      g.mine += d.got;
    }
  }
  const diffs = new Map();
  for (const g of groups) if (g.kind === 'INSTANCE') diffs.set(g.instanceID, (diffs.get(g.instanceID) ?? 0) + 1);
  const RANK = { BOSS: 1, NONE: 2, DIRECT: 3 };
  for (const g of groups) {
    g.multiDiff = g.kind === 'INSTANCE' && diffs.get(g.instanceID) > 1;
    for (const b of g.bosses) {
      b.items.sort((x, y) => (x.seen !== y.seen ? y.seen - x.seen : x.lname !== y.lname ? cmp(x.lname, y.lname) : x.itemID - y.itemID));
      g.itemCount += b.items.length;
    }
    g.bosses.sort((x, y) => {
      if (RANK[x.kind] !== RANK[y.kind]) return RANK[x.kind] - RANK[y.kind];
      if (x.last !== y.last) return y.last - x.last;
      return cmp(x.name ?? '', y.name ?? '');
    });
    delete g.bossBy;
    for (const b of g.bosses) delete b.itemBy;
  }
  groups.sort((x, y) => (x.last !== y.last ? y.last - x.last : cmp(x.key, y.key)));
  return { groups };
}

/** Display name of a group; `labels` = { openWorld, unknownPlace } in the language of the page. */
export function groupName(g, labels) {
  let name;
  if (g.kind === 'WORLD') name = labels.openWorld;
  else if (g.name) name = g.name;
  else name = labels.unknownPlace;
  if (g.multiDiff && g.difficulty) name = `${name} (${g.difficulty})`;
  return name;
}

export function bossName(b, labels) {
  if (b.kind === 'NONE') return labels.bossNone;
  if (b.kind === 'DIRECT') return labels.direct;
  return b.name ?? labels.bossNone;
}

/**
 * What a search text leaves of one group (Drops:Visible): the name of the instance or of a boss that matches keeps
 * everything below it. `needle` is compared case-insensitively (ASCII, like the addon).
 */
export function visibleDrops(g, needle, labels) {
  const n = lowerAscii(String(needle ?? '').trim());
  const groupHit = n !== '' && lowerAscii(groupName(g, labels)).includes(n);
  const out = [];
  let count = 0;
  for (const b of g.bosses) {
    const bossHit = groupHit || (n !== '' && lowerAscii(bossName(b, labels)).includes(n));
    const items = b.items.filter((it) => n === '' || bossHit || it.lname.includes(n));
    if (items.length > 0) {
      out.push({ boss: b, items });
      count += items.length;
    }
  }
  return { bosses: out, count };
}

// ---------------------------------------------------------------------------------------------------------------
// Deathroll record per opponent (History:GetRivals)
// ---------------------------------------------------------------------------------------------------------------

/**
 * For a character: exactly History:GetRivals(char), also for sessions without `char` (the names decide there).
 * Without a character: the games of every character that recorded them, merged per opponent.
 * @returns {{ list: Array<{ key: string, name: string, wins: number, losses: number, streak: number }>, games: number }}
 */
export function computeRivals(db, opts = {}) {
  const { key, rivalKey } = makeNameKeys(db.client);
  const ownKeys = new Set(recorders(db).map((c) => key(c)));
  const now = opts.now ?? Date.now() / 1000;
  const since = periodStart(opts.days, now);
  const askedKey = opts.char ? key(opts.char) : null;
  const games = [];
  for (const cr of db.customRolls) {
    if (cr.kind !== 'DEATHROLL' || !cr.finished || cr.aborted) continue;
    if (cr.winner === undefined || cr.loser === undefined) continue;
    if (since !== null && (cr.startedAt ?? 0) < since) continue;
    let ownerKey;
    if (askedKey !== null) ownerKey = askedKey;
    else if (cr.char !== undefined) ownerKey = key(cr.char);
    else {
      // all characters, no recorder: the own character that played it, when exactly one of the two is one
      const w = ownKeys.has(key(cr.winner));
      const l = ownKeys.has(key(cr.loser));
      if (w === l) continue;
      ownerKey = w ? key(cr.winner) : key(cr.loser);
    }
    if (cr.char !== undefined && key(cr.char) !== ownerKey) continue;
    const won = key(cr.winner) === ownerKey;
    const lost = key(cr.loser) === ownerKey;
    if (won === lost) continue;
    const other = won ? cr.loser : cr.winner;
    const fullRoll = cr.rolls.find((r) => r.player === other && r.full !== undefined);
    games.push({ key: rivalKey(other, fullRoll?.full), name: other, won, at: cr.startedAt ?? 0 });
  }
  games.sort((a, b) => a.at - b.at);
  const byKey = new Map();
  const list = [];
  for (const g of games) {
    let r = byKey.get(g.key);
    if (!r) {
      r = { key: g.key, name: g.name, wins: 0, losses: 0, streak: 0 };
      byKey.set(g.key, r);
      list.push(r);
    }
    if (g.won) {
      r.wins += 1;
      r.streak = r.streak > 0 ? r.streak + 1 : 1;
    } else {
      r.losses += 1;
      r.streak = r.streak < 0 ? r.streak - 1 : -1;
    }
  }
  list.sort((a, b) => {
    if (a.wins + a.losses !== b.wins + b.losses) return b.wins + b.losses - (a.wins + a.losses);
    return cmp(a.name, b.name);
  });
  return { list, games: games.length };
}

// ---------------------------------------------------------------------------------------------------------------
// Names
// ---------------------------------------------------------------------------------------------------------------

/**
 * Maps names to what the page shows. With `anonymize` nobody but the own characters keeps a name, and not even those:
 * "Player 3", "Own character 1". The numbers are fixed per player for the loaded file (order of first appearance in
 * the Deathroll records, then in the loot), so they do not change with filters or when the switch is toggled.
 * @param {object} db
 * @param {{ anonymize: boolean, labels: { player: string, own: string } }} cfg  labels contain "{n}"
 */
export function createNameMapper(db, cfg) {
  const { key, rivalKey } = makeNameKeys(db.client);
  const own = new Map();
  for (const name of listChars(db)) own.set(key(name), own.size + 1);
  const others = new Map();
  const note = (k) => {
    if (k && !own.has(k) && !others.has(k)) others.set(k, others.size + 1);
  };
  for (const cr of db.customRolls) {
    for (const n of [cr.winner, cr.loser]) if (n !== undefined) note(key(n));
    for (const r of cr.rolls) {
      if (r.player !== undefined) {
        note(key(r.player));
        note(rivalKey(r.player, r.full));
      }
    }
  }
  for (const run of db.runs) {
    for (const it of run.items) {
      if (it.winner !== undefined) note(key(it.winner));
      for (const p of it.participants) if (p.name !== undefined) note(key(p.name));
    }
  }
  const fill = (tpl, n) => tpl.replace('{n}', String(n));
  return {
    isOwnChar: (name) => own.has(key(name)),
    /** @param {string} name  @param {string} [k]  identity key when it is not the plain name key (rivals on Era) */
    name(name, k) {
      if (!cfg.anonymize) return name;
      const nk = key(name);
      if (own.has(nk)) return fill(cfg.labels.own, own.get(nk));
      note(k ?? nk);
      return fill(cfg.labels.player, others.get(k ?? nk));
    },
    ownCount: own.size,
  };
}
