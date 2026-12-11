// Seeded generator of ForeverRoll histories for the Loot Cockpit tests. It produces the data shape of the addon
// (History.lua) including its awkward corners: direct loot next to a rolled drop, simulated / inferred / cancelled
// entries, case and separator variants of one name, free rolls seen in two sessions, Deathrolls with realm names.
import { toLuaLiteral } from "../../js/lootDemo.js";

export { toLuaLiteral };

export function rng(seed) {
  let s = seed >>> 0;
  return () => {
    s = (Math.imul(s, 1664525) + 1013904223) >>> 0;
    return s / 4294967296;
  };
}

const NAMES = {
  forever: {
    own: ["Koala Bär", "Mira Wald"],
    ownVariant: { "Koala Bär": ["koala bär", "Koala-Bär", "KOALA Bär"], "Mira Wald": ["mira wald", "MIRA WALD"] },
    others: ["Torben Stein", "Lena Frost", "Joran Eich", "Fenja Quell", "Bjarne Moor", "Svea Tann"],
  },
  era: {
    own: ["Koala", "Mira"],
    ownVariant: { Koala: ["koala", "KOALA"], Mira: ["mira", "MIRA"] },
    others: ["Torben", "Lena", "Joran", "Fenja", "Bjarne", "Svea"],
  },
};
const REALMS = ["Sunwell", "Moonbrook"];

/**
 * @param {number} seed
 * @param {{ client?: "forever"|"era", runs?: number, items?: number, participants?: number, charless?: boolean, from?: number, to?: number }} [o]
 * @returns {object} ForeverRollDB as plain data
 */
export function makeHistory(seed, o = {}) {
  const client = o.client ?? "forever";
  const nRuns = o.runs ?? 30;
  const nItems = o.items ?? 8;
  const nPart = o.participants ?? 5;
  const from = o.from ?? 200000;
  const to = o.to ?? 999000;
  const names = NAMES[client];
  const rand = rng(seed);
  const pick = (a) => a[Math.floor(rand() * a.length)];
  const d100 = () => Math.floor(rand() * 100) + 1;
  const roll = () => (rand() < 0.04 ? 100 : rand() < 0.04 ? 1 : d100());
  let tsCounter = 0;
  const totalSlots = nRuns * (nItems + 1) + 60; // about the number of stamps taken below
  const nextTs = () => from + Math.floor(((tsCounter++ + rand() * 0.5) / totalSlots) * (to - from));
  const uniqueTs = () => {
    // strictly increasing integer stamps (the addon sorts with an unstable sort: ties would make it undefined)
    const ts = Math.max(nextTs(), (uniqueTs.last ?? 0) + 1);
    uniqueTs.last = ts;
    return ts;
  };
  uniqueTs.last = 0;

  const ownSpelling = (own) => (rand() < 0.2 ? pick(names.ownVariant[own] ?? [own]) : own);
  const link = (id, name, q) =>
    client === "forever"
      ? `|cnIQ${q}:|Hitem:${id}::::::::60:::::::|h[${name}]|h|r`
      : `|c${["ff9d9d9d", "ffffffff", "ff1eff00", "ff0070dd", "ffa335ee", "ffff8000"][q]}|Hitem:${id}::::::::60:::::::|h[${name}]|h|r`;

  const runs = [];
  let seq = 0;
  const places = [
    { id: 36, name: "Todesminen", diff: "", bosses: ["Rhahk'Zor", "Mekgineer Thermaplugg", "Edwin VanCleef"] },
    { id: 36, name: "Todesminen", diff: "Heroisch", bosses: ["Rhahk'Zor", "Edwin VanCleef"] },
    { id: 43, name: "Die Klagenden Höhlen", diff: "Normal", bosses: ["Lady Anacondra", "Kresh"] },
    { id: 0, name: "Offene Welt", diff: "", bosses: ["Weltboss Azuregos"] },
    { id: undefined, name: "Altlast ohne ID", diff: "", bosses: [] },
  ];
  for (let r = 0; r < nRuns; r += 1) {
    const ownBase = r % 4 === 3 ? names.own[1] : names.own[0];
    const own = ownSpelling(ownBase);
    const place = pick(places);
    const group = [own, ...[...names.others].sort(() => rand() - 0.5).slice(0, nPart - 1)];
    const items = [];
    const startedAt = nextTs();
    for (let i = 0; i < nItems; i += 1) {
      const id = 20000 + Math.floor(rand() * 40);
      const q = 2 + Math.floor(rand() * 3);
      const name = `Gegenstand ${id}`;
      const boss = place.bosses.length > 0 && rand() < 0.85 ? pick(place.bosses) : rand() < 0.5 ? "" : undefined;
      const ts = uniqueTs();
      const kind = rand();
      if (kind < 0.12) {
        // loot nobody rolled for, sometimes a stack
        items.push({
          id: `direct_${seq++}`, timestamp: ts, boss, itemLink: link(id, name, q), itemName: rand() < 0.1 ? undefined : name,
          itemID: id, quality: q, count: rand() < 0.3 ? 2 : 1, outcome: "DIRECT_LOOT", winner: rand() < 0.5 ? own : pick(names.others), winType: "DIRECT", participants: [],
        });
        continue;
      }
      if (kind < 0.18) {
        items.push({ id: `sim_${seq++}`, timestamp: ts, boss, itemLink: link(id, name, q), itemName: name, itemID: id, quality: q, outcome: "WON", winner: own, winType: "NEED", winRoll: 55, participants: [{ name: own, rollType: "NEED", rollValue: 55, isWinner: true }] });
        continue;
      }
      if (kind < 0.22) {
        items.push({ id: `c_${seq++}`, timestamp: ts, boss, itemLink: link(id, name, q), itemName: name, itemID: id, quality: q, outcome: "CANCELLED", participants: [] });
        continue;
      }
      const participants = group.map((n) => {
        const rt = rand();
        const rollType = rt < 0.45 ? "NEED" : rt < 0.8 ? "GREED" : rt < 0.9 ? "DE" : "PASS";
        const spelled = n === own ? own : rand() < 0.15 ? n.toLowerCase() : n;
        return { name: spelled, rollType, rollValue: rollType === "PASS" ? undefined : roll(), classFile: "WARRIOR" };
      });
      let winner;
      let winType;
      let winRoll;
      for (const tier of ["NEED", "GREED", "DE"]) {
        const c = participants.filter((p) => p.rollType === tier).sort((a, b) => b.rollValue - a.rollValue);
        if (c.length > 0) {
          winner = c[0].name;
          winType = tier;
          winRoll = c[0].rollValue;
          break;
        }
      }
      for (const p of participants) p.isWinner = p.name === winner;
      const entry = {
        id: `r_${seq++}`, timestamp: ts, boss, itemLink: link(id, name, q), itemName: name, itemID: id, quality: q,
        outcome: winner ? "WON" : "ALL_PASSED", inferred: rand() < 0.1 ? true : undefined, winner, winType, winRoll, participants,
      };
      if (rand() < 0.05) entry.itemID = undefined; // old entry: the id only in the link
      if (rand() < 0.05) entry.itemName = undefined; // the name only in the link
      if (rand() < 0.03) entry.deleted = true;
      items.push(entry);
      if (rand() < 0.2) {
        // the loot line of that drop: same item right after it (a message, not a second drop) or by someone else
        items.push({
          id: `direct_${seq++}`, timestamp: ts + Math.floor(rand() * 40), boss: entry.boss, itemLink: entry.itemLink, itemName: name,
          itemID: id, quality: q, count: 1, outcome: "DIRECT_LOOT", winner: rand() < 0.7 ? winner : pick(names.others), winType: "DIRECT", participants: [],
        });
      }
    }
    items.sort(() => rand() - 0.5);
    const run = {
      id: `run_${r}`, instanceName: place.name, instanceType: "party", difficultyName: place.diff, instanceID: place.id,
      startedAt, updatedAt: startedAt + 600, roster: {}, items,
    };
    if (!(o.charless && r % 5 === 4)) run.char = own;
    runs.push(run);
  }
  runs.sort((a, b) => b.updatedAt - a.updatedAt);

  const customRolls = [];
  const nDr = 40;
  for (let g = 0; g < nDr; g += 1) {
    const own = ownSpelling(r2(g) ? names.own[1] : names.own[0]);
    const oppBase = pick(names.others);
    const realm = client === "era" ? `-${pick(REALMS)}` : "";
    const ownWins = rand() < 0.5;
    const startedAt = uniqueTs();
    const full = `${oppBase}${realm}`;
    const aborted = rand() < 0.1;
    const cr = {
      id: `dr_${g}`, kind: "DEATHROLL", minVal: 1, maxVal: 1000, startedAt, updatedAt: startedAt + 30,
      winner: ownWins ? own : oppBase, loser: ownWins ? oppBase : own, finished: rand() < 0.9, aborted: aborted ? true : undefined,
      rolls: [
        { player: own, value: 1 + Math.floor(rand() * 1000), minVal: 1, maxVal: 1000, timestamp: startedAt + 3 },
        { player: oppBase, full, value: 1 + Math.floor(rand() * 500), minVal: 1, maxVal: 1000, timestamp: startedAt + 7 },
      ],
    };
    if (!(o.charless && g % 6 === 5)) cr.char = own;
    customRolls.push(cr);
  }
  for (let g = 0; g < 14; g += 1) {
    const own = pick(names.own);
    const startedAt = uniqueTs();
    const maxVal = pick([100, 100, 100, 6, 1000]);
    const mk = (p, v) => ({ player: p, value: v, minVal: 1, maxVal, timestamp: startedAt + 2 });
    const rolls = [mk(own, 1 + Math.floor(rand() * maxVal)), mk(pick(names.others), 1 + Math.floor(rand() * maxVal))];
    if (g % 5 === 0) rolls.push({ ...rolls[0] }); // the same roll seen twice in one session
    customRolls.push({ id: `cu_${g}`, kind: "CUSTOM", minVal: 1, maxVal, startedAt, updatedAt: startedAt + 5, finished: true, char: own, rolls });
    if (g % 5 === 0) customRolls.push({ id: `cu_${g}_b`, kind: "CUSTOM", minVal: 1, maxVal, startedAt: startedAt + 1, updatedAt: startedAt + 5, finished: true, char: own, rolls: [{ ...rolls[0] }] });
  }
  customRolls.push({ id: "raid_1", kind: "RAID", minVal: 1, maxVal: 100, startedAt: uniqueTs(), finished: true, char: names.own[0], winner: names.others[0], rolls: [{ player: names.own[0], value: 99, minVal: 1, maxVal: 100, timestamp: 5 }] });
  customRolls.sort((a, b) => b.startedAt - a.startedAt);
  return { schemaVersion: 2, config: {}, runs, customRolls };
}

function r2(g) {
  return g % 3 === 2;
}
