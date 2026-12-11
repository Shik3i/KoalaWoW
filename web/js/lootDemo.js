/**
 * Demo data for the Loot Cockpit: a ForeverRoll.lua text with obviously made-up names ("Probe …", "Beispiel …",
 * "Demo-…"), made-up items and made-up rolls. The rolls come from a fixed seed, so the demo looks the same every time.
 */

const OWN = ['Probe Held', 'Probe Magierin'];
const OTHERS = ['Beispiel Alfa', 'Beispiel Bravo', 'Beispiel Charlie', 'Beispiel Delta', 'Beispiel Echo', 'Beispiel Foxtrott'];
const RIVALS = ['Demo Gegner Eins', 'Demo Gegner Zwei', 'Demo Gegner Drei', 'Demo Gegner Vier'];
const PLACES = [
  { id: 9001, name: 'Demo-Verlies', bosses: ['Demo-Wächter', 'Demo-Hexer', 'Demo-Drache'] },
  { id: 9002, name: 'Probe-Festung', bosses: ['Probe-Hauptmann', 'Probe-Magister'] },
  { id: 9003, name: 'Beispiel-Gruft', bosses: ['Beispiel-Fürst', 'Beispiel-Schatten', 'Beispiel-König'] },
];
const ITEMS = [
  [91001, 'Demo-Klinge der Probe', 3], [91002, 'Beispiel-Helm', 3], [91003, 'Probe-Ring', 2], [91004, 'Demo-Stab', 4],
  [91005, 'Beispiel-Umhang', 2], [91006, 'Probe-Stiefel', 3], [91007, 'Demo-Amulett', 4], [91008, 'Beispiel-Schild', 3],
  [91009, 'Probe-Handschuhe', 2], [91010, 'Demo-Dolch', 3],
];

/** serializes plain data as a Lua table constructor (the form the game writes into SavedVariables) */
export function toLuaLiteral(value, indent = '') {
  if (value === null || value === undefined) return 'nil';
  if (typeof value === 'number') return Number.isFinite(value) ? String(value) : '0';
  if (typeof value === 'boolean') return value ? 'true' : 'false';
  if (typeof value === 'string') {
    return `"${value
      .replace(/\\/g, '\\\\')
      .replace(/"/g, '\\"')
      .replace(/\n/g, '\\n')
      .replace(/\r/g, '\\r')
      .replace(/\t/g, '\\t')}"`;
  }
  const next = `${indent}  `;
  if (Array.isArray(value)) {
    if (value.length === 0) return '{}';
    return `{\n${value.map((v) => `${next}${toLuaLiteral(v, next)},`).join('\n')}\n${indent}}`;
  }
  const keys = Object.keys(value);
  if (keys.length === 0) return '{}';
  return `{\n${keys.map((k) => `${next}[${toLuaLiteral(k)}] = ${toLuaLiteral(value[k], next)},`).join('\n')}\n${indent}}`;
}

function rng(seed) {
  let s = seed >>> 0;
  return () => {
    s = (Math.imul(s, 1664525) + 1013904223) >>> 0;
    return s / 4294967296;
  };
}

/** @param {number} [nowSec] reference time (unix seconds) the dates are counted back from */
export function buildDemoDB(nowSec = Math.floor(Date.now() / 1000)) {
  const rand = rng(20260211);
  const pick = (arr) => arr[Math.floor(rand() * arr.length)];
  const d100 = () => Math.floor(rand() * 100) + 1;
  const runs = [];
  const customRolls = [];
  let seq = 0;
  const DAY = 86400;
  for (let r = 0; r < 18; r += 1) {
    const own = r % 3 === 2 ? OWN[1] : OWN[0];
    const place = PLACES[r % PLACES.length];
    const start = nowSec - (60 - r * 3) * DAY - Math.floor(rand() * 3600);
    const group = [own, ...OTHERS.slice(0, 4).sort(() => rand() - 0.5)];
    const items = [];
    const count = 4 + Math.floor(rand() * 5);
    for (let i = 0; i < count; i += 1) {
      const [itemID, name, quality] = pick(ITEMS);
      const at = start + 300 + i * 420;
      const boss = place.bosses[i % place.bosses.length];
      const link = `|cnIQ${quality}:|Hitem:${itemID}::::::::60:::::::|h[${name}]|h|r`;
      if (rand() < 0.15) {
        items.push({ id: `demo${(seq += 1)}`, timestamp: at, boss, itemLink: link, itemName: link, itemID, quality, count: 1, outcome: 'DIRECT_LOOT', winner: pick(group), winType: 'DIRECT', participants: [] });
        continue;
      }
      const participants = group.map((n) => {
        const type = rand() < 0.5 ? 'NEED' : rand() < 0.7 ? 'GREED' : 'PASS';
        return { name: n, rollType: type, rollValue: type === 'PASS' ? undefined : d100() };
      });
      const rolled = participants.filter((p) => p.rollValue !== undefined);
      let winner;
      let winType;
      let winRoll;
      for (const tier of ['NEED', 'GREED']) {
        const c = rolled.filter((p) => p.rollType === tier).sort((a, b) => b.rollValue - a.rollValue);
        if (c.length > 0) {
          [winner, winType, winRoll] = [c[0].name, tier, c[0].rollValue];
          break;
        }
      }
      for (const p of participants) p.isWinner = p.name === winner;
      items.push({
        id: `demo${(seq += 1)}`, timestamp: at, boss, itemLink: link, itemName: name, itemID, quality,
        outcome: winner ? 'WON' : 'ALL_PASSED', winner, winType, winRoll, participants,
      });
    }
    runs.unshift({
      id: `demo_run_${r}`, instanceName: place.name, instanceType: 'party', difficultyName: '', instanceID: place.id,
      startedAt: start, updatedAt: start + count * 420 + 300, char: own,
      roster: Object.fromEntries(group.map((n) => [n.toLowerCase(), 'WARRIOR'])), items,
    });
  }
  for (let g = 0; g < 28; g += 1) {
    const own = g % 4 === 3 ? OWN[1] : OWN[0];
    const opp = RIVALS[g % RIVALS.length];
    const startedAt = nowSec - (55 - g * 2) * DAY + g * 17;
    const ownWins = rand() < 0.5;
    customRolls.unshift({
      id: `demo_dr_${g}`, kind: 'DEATHROLL', minVal: 1, maxVal: 1000, startedAt, updatedAt: startedAt + 60,
      winner: ownWins ? own : opp, loser: ownWins ? opp : own, finished: true, char: own,
      rolls: [{ player: own, value: d100() * 10, minVal: 1, maxVal: 1000, timestamp: startedAt + 5 }, { player: opp, value: d100(), minVal: 1, maxVal: 1000, timestamp: startedAt + 9 }],
    });
  }
  for (let g = 0; g < 14; g += 1) {
    const startedAt = nowSec - (40 - g * 2) * DAY + g * 31;
    customRolls.unshift({
      id: `demo_roll_${g}`, kind: 'CUSTOM', minVal: 1, maxVal: 100, startedAt, updatedAt: startedAt + 5, finished: true, char: OWN[0],
      rolls: [{ player: OWN[0], value: d100(), minVal: 1, maxVal: 100, timestamp: startedAt + 2 }],
    });
  }
  return { schemaVersion: 2, config: {}, runs, customRolls };
}

export function buildDemoLua(nowSec) {
  return `-- ForeverRoll demo data (made-up names, made-up rolls)\nForeverRollDB = ${toLuaLiteral(buildDemoDB(nowSec))}\n`;
}
