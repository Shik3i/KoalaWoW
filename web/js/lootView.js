/**
 * Loot Cockpit views as markup strings: pure functions of (data, ctx), no DOM, so that they can be checked in node.
 * Every text that comes from the file, and every text of a language file, passes escapeHTML() on its way into
 * markup or into an attribute (also inside SVG). Player names additionally pass ctx.names.name().
 *
 * ctx = {
 *   t(key, vars)      translation (i18n.js t)
 *   names             createNameMapper(...) from lootStats.js
 *   locale            'de' | 'en' (number and date format)
 *   width             pixel width available for a chart (the viewBox follows it, so text keeps its size)
 * }
 */

import { LUCK_MIN_ROLLS, bossName, groupName, visibleDrops } from './lootStats.js';

export function escapeHTML(value) {
  return String(value)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}
const e = escapeHTML;

export const DROPS_PAGE = 150;
export const MAX_RIVAL_BARS = 12;
const MAX_MARKS = 24;
const MAX_LINE_POINTS = 300;
const MAX_TABLE_ROWS = 40;

const finite = (n) => typeof n === 'number' && Number.isFinite(n);

/** number for display; never "NaN" */
export function fmtNum(ctx, n, digits = 0) {
  if (!finite(n)) return '–';
  return n.toLocaleString(ctx.locale, { minimumFractionDigits: 0, maximumFractionDigits: digits });
}

export function fmtDate(ctx, ts) {
  if (!finite(ts) || ts <= 0) return '–';
  const d = new Date(ts * 1000);
  if (Number.isNaN(d.getTime())) return '–';
  return d.toLocaleDateString(ctx.locale, { year: 'numeric', month: '2-digit', day: '2-digit' });
}

function fmtPct(ctx, v) {
  if (!finite(v)) return '–';
  const s = fmtNum(ctx, Math.abs(v), 0);
  return `${v > 0 ? '+' : v < 0 ? '−' : ''}${s} %`;
}

const clampWidth = (w) => Math.max(300, Math.min(Number(w) || 640, 820));

function niceCeil(max) {
  if (!finite(max) || max <= 0) return { top: 1, step: 1 };
  const raw = max / 4;
  const pow = 10 ** Math.floor(Math.log10(raw));
  const step = [1, 2, 5, 10].map((m) => m * pow).find((s) => s >= raw) ?? pow * 10;
  return { top: Math.ceil(max / step) * step, step };
}

function evenIndices(n, max) {
  if (n <= max) return Array.from({ length: n }, (_, i) => i);
  const out = [];
  for (let i = 0; i < max; i += 1) out.push(Math.round((i * (n - 1)) / (max - 1)));
  return [...new Set(out)];
}

function truncate(s, max) {
  return s.length > max ? `${s.slice(0, Math.max(1, max - 1))}…` : s;
}

const r1 = (n) => Math.round(n * 10) / 10;

function markAttrs(tip) {
  return `class="loot-mark" tabindex="0" role="img" aria-label="${e(tip)}" data-tip="${e(tip)}"`;
}

function dataTable(ctx, caption, head, rows, numFrom = 1) {
  const th = head
    .map((h, i) => `<th scope="col"${i >= numFrom ? ' class="num"' : ''}>${e(h)}</th>`)
    .join('');
  const body = rows
    .map(
      (row) =>
        `<tr>${row.map((c, i) => (i === 0 ? `<th scope="row">${e(c)}</th>` : `<td class="num">${e(c)}</td>`)).join('')}</tr>`,
    )
    .join('');
  return (
    `<details class="loot-table"><summary>${e(ctx.t('lootTableShow'))}</summary>` +
    `<div class="table-wrap"><table><caption class="sr-only">${e(caption)}</caption>` +
    `<thead><tr>${th}</tr></thead><tbody>${body}</tbody></table></div></details>`
  );
}

// ---------------------------------------------------------------------------------------------------------------
// notices (warnings of the file, unassigned runs)
// ---------------------------------------------------------------------------------------------------------------

export function renderNotices(ctx, warnings, unassigned, supported) {
  const out = [];
  for (const w of warnings ?? []) {
    const key = `lootWarn${w.code}`;
    out.push(ctx.t(key, { schema: w.schema ?? '', supported, n: w.n ?? '' }));
  }
  if (unassigned && (unassigned.runs > 0 || unassigned.customRolls > 0)) {
    out.push(ctx.t('lootWarnUnassigned', { runs: unassigned.runs, rolls: unassigned.customRolls }));
  }
  return out.map((m) => `<p class="loot-notice" role="note">${e(m)}</p>`).join('');
}

// ---------------------------------------------------------------------------------------------------------------
// (a) overview
// ---------------------------------------------------------------------------------------------------------------

function kpi(label, value, sub, cls = '') {
  return (
    `<div class="kpi-card ${cls}"><div class="kpi-label">${e(label)}</div><div class="kpi-value">${e(value)}</div>` +
    `${sub ? `<div class="kpi-sub">${e(sub)}</div>` : ''}</div>`
  );
}

export function renderOverview(stats, ctx) {
  const { t } = ctx;
  const { loot, custom } = stats;
  const n = (v) => fmtNum(ctx, v);
  let luck;
  if (loot.luckPercent !== null && finite(loot.luckPercent)) {
    luck = kpi(
      t('lootOvLuck'),
      t('lootOvLuckValue', { pct: fmtPct(ctx, loot.luckPercent) }),
      `${t('lootOvLuckSub', { wins: n(loot.luckWins), expected: fmtNum(ctx, loot.luckExpected, 1), n: n(loot.luckRolls) })}. ${t('lootOvLuckNote')}`,
    );
  } else {
    luck = kpi(t('lootOvLuck'), '–', t('lootOvLuckFew', { n: n(loot.luckRolls), min: LUCK_MIN_ROLLS }), 'is-warn');
  }
  const avg = loot.rollCount > 0 ? fmtNum(ctx, loot.avg, 1) : '–';
  const avgSub = loot.rollCount > 0 ? t('lootOvAvgSub', { n: n(loot.rollCount) }) : t('lootOvAvgNone');
  const tiles =
    kpi(t('lootOvRuns'), n(loot.runs)) +
    kpi(t('lootOvItems'), n(loot.items)) +
    kpi(t('lootOvRolls'), n(loot.rolls)) +
    kpi(t('lootOvWins'), n(loot.wins), '', loot.wins > 0 ? 'is-profit' : '') +
    kpi(t('lootOvAvg'), avg, avgSub) +
    luck +
    kpi(t('lootOvStreak'), n(loot.bestStreak)) +
    kpi(t('lootOvCrit'), t('lootOvTimes', { n: n(loot.crit100) })) +
    kpi(t('lootOvFail'), t('lootOvTimes', { n: n(loot.fail1) }));
  const customTiles =
    kpi(t('lootOvCustomRolls'), n(custom.rolls), custom.rollCount > 0 ? t('lootOvAvgSub', { n: n(custom.rollCount) }) : '') +
    kpi(t('lootOvDr'), `${n(custom.drWins)} : ${n(custom.drLosses)}`);
  return (
    `<h3 class="loot-h">${e(t('lootOvTitle'))}</h3><div class="kpi-grid">${tiles}</div>` +
    `<h4 class="loot-h2">${e(t('lootOvCustomTitle'))}</h4><div class="kpi-grid">${customTiles}</div>`
  );
}

// ---------------------------------------------------------------------------------------------------------------
// (b) luck curve
// ---------------------------------------------------------------------------------------------------------------

export function renderLuckChart(curve, stats, ctx) {
  const { t } = ctx;
  const head = `<h3 class="loot-h">${e(t('lootLuckTitle'))}</h3><p class="loot-note">${e(t('lootLuckIntro'))}</p>`;
  const luckLine =
    stats.loot.luckPercent === null
      ? `<p class="loot-note loot-note-warn">${e(t('lootOvLuckFew', { n: fmtNum(ctx, stats.loot.luckRolls), min: LUCK_MIN_ROLLS }))}</p>`
      : '';
  if (curve.length === 0) return `${head}<p class="empty-state">${e(t('lootLuckEmpty'))}</p>`;

  const W = clampWidth(ctx.width);
  const H = 290;
  const m = { l: 46, r: 16, t: 14, b: 58 };
  const pw = W - m.l - m.r;
  const ph = H - m.t - m.b;
  const last = curve[curve.length - 1];
  const { top, step } = niceCeil(Math.max(last.wins, last.expected, 1));
  const X = (i) => r1(m.l + (curve.length === 1 ? pw / 2 : (i / (curve.length - 1)) * pw));
  const Y = (v) => r1(m.t + ph - (v / top) * ph);

  let grid = '';
  for (let v = 0; v <= top + 1e-9; v += step) {
    grid +=
      `<line class="loot-grid" x1="${m.l}" x2="${m.l + pw}" y1="${Y(v)}" y2="${Y(v)}"/>` +
      `<text class="loot-axis-text" x="${m.l - 6}" y="${r1(Y(v) + 4)}" text-anchor="end">${e(fmtNum(ctx, v, 1))}</text>`;
  }
  const lineIdx = evenIndices(curve.length, MAX_LINE_POINTS);
  const poly = (sel) => lineIdx.map((i) => `${X(i)},${Y(curve[i][sel])}`).join(' ');
  const markIdx = evenIndices(curve.length, MAX_MARKS);
  const hw = Math.max(6, Math.min(16, pw / markIdx.length / 2));
  let marks = '';
  for (const i of markIdx) {
    const p = curve[i];
    const tip = t('lootLuckPoint', { n: fmtNum(ctx, p.n), date: fmtDate(ctx, p.t), wins: fmtNum(ctx, p.wins), expected: fmtNum(ctx, p.expected, 1) });
    const x = X(i);
    const yd = Y(p.expected);
    marks +=
      `<g ${markAttrs(tip)}><title>${e(tip)}</title>` +
      `<rect class="loot-hit" x="${r1(x - hw)}" y="${m.t}" width="${r1(hw * 2)}" height="${ph}"/>` +
      `<circle class="loot-dot-wins" cx="${x}" cy="${Y(p.wins)}" r="4"/>` +
      `<path class="loot-dot-exp" d="M${x} ${r1(yd - 5)} L${r1(x + 5)} ${yd} L${x} ${r1(yd + 5)} L${r1(x - 5)} ${yd} Z"/></g>`;
  }
  const xl = [0, Math.floor((curve.length - 1) / 2), curve.length - 1];
  const xLabels = [...new Set(xl)]
    .map((i, k, arr) => {
      const anchor = curve.length === 1 ? 'middle' : k === 0 ? 'start' : k === arr.length - 1 ? 'end' : 'middle';
      return `<text class="loot-axis-text" x="${X(i)}" y="${m.t + ph + 16}" text-anchor="${anchor}">${e(fmtDate(ctx, curve[i].t))}</text>`;
    })
    .join('');
  const aria = t('lootLuckChartAria', { n: fmtNum(ctx, curve.length) });
  const svg =
    `<svg class="loot-chart" viewBox="0 0 ${W} ${H}" width="${W}" height="${H}" role="img" aria-label="${e(aria)}" focusable="false">` +
    `<title>${e(t('lootLuckTitle'))}</title>${grid}` +
    `<line class="loot-axis" x1="${m.l}" x2="${m.l}" y1="${m.t}" y2="${m.t + ph}"/>` +
    `<line class="loot-axis" x1="${m.l}" x2="${m.l + pw}" y1="${m.t + ph}" y2="${m.t + ph}"/>` +
    xLabels +
    `<text class="loot-axis-title" x="${r1(m.l + pw / 2)}" y="${H - 8}" text-anchor="middle">${e(t('lootLuckAxisX'))}</text>` +
    `<text class="loot-axis-title" transform="rotate(-90 12 ${r1(m.t + ph / 2)})" x="12" y="${r1(m.t + ph / 2)}" text-anchor="middle">${e(t('lootLuckAxisY'))}</text>` +
    `<polyline class="loot-line-exp" points="${poly('expected')}"/>` +
    `<polyline class="loot-line-wins" points="${poly('wins')}"/>${marks}</svg>`;
  const legend =
    `<ul class="loot-legend"><li><svg width="30" height="12" aria-hidden="true"><line class="loot-line-wins" x1="0" x2="30" y1="6" y2="6"/><circle class="loot-dot-wins" cx="15" cy="6" r="4"/></svg>${e(t('lootLuckSeriesWins'))}</li>` +
    `<li><svg width="30" height="12" aria-hidden="true"><line class="loot-line-exp" x1="0" x2="30" y1="6" y2="6"/><path class="loot-dot-exp" d="M15 1 L20 6 L15 11 L10 6 Z"/></svg>${e(t('lootLuckSeriesExpected'))}</li></ul>`;
  const tIdx = evenIndices(curve.length, MAX_TABLE_ROWS);
  const rows = tIdx.map((i) => [fmtNum(ctx, curve[i].n), fmtDate(ctx, curve[i].t), fmtNum(ctx, curve[i].wins), fmtNum(ctx, curve[i].expected, 2)]);
  const table = dataTable(ctx, t('lootLuckTitle'), [t('lootLuckHeadN'), t('lootLuckHeadDate'), t('lootLuckHeadWins'), t('lootLuckHeadExp')], rows);
  const sampled = tIdx.length < curve.length ? `<p class="field-hint">${e(t('lootLuckSampled', { shown: tIdx.length, total: curve.length }))}</p>` : '';
  return `${head}${luckLine}<div class="loot-chart-wrap">${svg}</div><p class="field-hint">${e(t('lootChartHint'))}</p>${legend}${table}${sampled}`;
}

// ---------------------------------------------------------------------------------------------------------------
// (c) drop table
// ---------------------------------------------------------------------------------------------------------------

/**
 * @param {{ groups: Array<object> }} drops   computeDrops()
 * @param {{ needle?: string, limit?: number, open?: Set<string>|null }} view
 * @returns {{ html: string, shown: number, total: number }}
 */
export function renderDropTable(drops, view, ctx) {
  const { t } = ctx;
  const labels = {
    openWorld: t('lootOpenWorld'),
    unknownPlace: t('lootUnknownPlace'),
    bossNone: t('lootBossNone'),
    direct: t('lootDirect'),
  };
  const needle = view.needle ?? '';
  const limit = view.limit ?? DROPS_PAGE;
  const head = `<h3 class="loot-h">${e(t('lootDropsTitle'))}</h3><p class="loot-note">${e(t('lootDropsNote'))}</p>`;
  if (drops.groups.length === 0) return { html: `${head}<p class="empty-state">${e(t('lootDropsEmpty'))}</p>`, shown: 0, total: 0 };

  const prepared = drops.groups.map((g) => ({ g, vis: visibleDrops(g, needle, labels) })).filter((x) => x.vis.count > 0);
  const total = prepared.reduce((s, x) => s + x.vis.count, 0);
  if (total === 0) return { html: `${head}<p class="empty-state">${e(t('lootDropsNoMatch'))}</p>`, shown: 0, total: 0 };

  let budget = limit;
  let shown = 0;
  let out = '';
  prepared.forEach(({ g, vis }, gi) => {
    if (budget <= 0) return;
    const name = groupName(g, labels);
    const open = needle !== '' || (view.open ? view.open.has(g.key) : gi === 0);
    out +=
      `<details class="loot-group" data-key="${e(g.key)}"${open ? ' open' : ''}><summary><strong>${e(name)}</strong> ` +
      `<span class="field-hint">${e(t('lootDropsSummary', { runs: fmtNum(ctx, g.runs), drops: fmtNum(ctx, g.drops), mine: fmtNum(ctx, g.mine) }))}</span></summary>`;
    for (const { boss, items } of vis.bosses) {
      if (budget <= 0) break;
      const take = items.slice(0, budget);
      budget -= take.length;
      shown += take.length;
      const rows = take
        .map(
          (it) =>
            `<tr><th scope="row">${e(it.name)}</th><td class="num">${e(t('lootDropsSeen', { n: fmtNum(ctx, it.seen) }))}</td>` +
            `<td class="num">${e(t('lootDropsSeen', { n: fmtNum(ctx, it.mine) }))}</td></tr>`,
        )
        .join('');
      out +=
        `<h4 class="loot-boss">${e(bossName(boss, labels))}</h4><div class="table-wrap loot-wrap"><table>` +
        `<thead><tr><th scope="col">${e(t('lootDropsHeadItem'))}</th><th scope="col" class="num">${e(t('lootDropsHeadSeen'))}</th>` +
        `<th scope="col" class="num">${e(t('lootDropsHeadMine'))}</th></tr></thead><tbody>${rows}</tbody></table></div>`;
    }
    out += '</details>';
  });
  const more =
    shown < total
      ? `<div class="pagination-bar"><span>${e(t('lootDropsShown', { shown: fmtNum(ctx, shown), total: fmtNum(ctx, total) }))}</span>` +
        `<button type="button" class="btn btn-sm" data-loot-more="1">${e(t('lootDropsMore', { shown: fmtNum(ctx, Math.min(total, shown + DROPS_PAGE)), total: fmtNum(ctx, total) }))}</button></div>`
      : '';
  return { html: `${head}<div class="loot-groups">${out}</div>${more}`, shown, total };
}

// ---------------------------------------------------------------------------------------------------------------
// (d) Deathroll record
// ---------------------------------------------------------------------------------------------------------------

export function renderRivals(rivals, ctx) {
  const { t, names } = ctx;
  const head = `<h3 class="loot-h">${e(t('lootDrTitle'))}</h3><p class="loot-note">${e(t('lootDrIntro'))}</p>`;
  if (rivals.list.length === 0) return `${head}<p class="empty-state">${e(t('lootDrEmpty'))}</p>`;

  const list = rivals.list.map((r) => ({ ...r, label: names.name(r.name, r.key) }));
  const totalWins = list.reduce((s, r) => s + r.wins, 0);
  const totalLosses = list.reduce((s, r) => s + r.losses, 0);
  const bars = list.slice(0, MAX_RIVAL_BARS);

  const W = clampWidth(ctx.width);
  const rowH = 28;
  const ll = Math.round(Math.min(150, W * 0.36));
  const m = { l: ll, r: 52, t: 10, b: 50 };
  const pw = W - m.l - m.r;
  const H = m.t + bars.length * rowH + m.b;
  const { top, step } = niceCeil(Math.max(...bars.map((r) => r.wins + r.losses), 1));
  const X = (v) => r1(m.l + (v / top) * pw);
  let grid = '';
  for (let v = 0; v <= top + 1e-9; v += step) {
    grid +=
      `<line class="loot-grid" x1="${X(v)}" x2="${X(v)}" y1="${m.t}" y2="${m.t + bars.length * rowH}"/>` +
      `<text class="loot-axis-text" x="${X(v)}" y="${m.t + bars.length * rowH + 15}" text-anchor="middle">${e(fmtNum(ctx, v))}</text>`;
  }
  const maxChars = Math.max(5, Math.floor((ll - 30) / 6.6));
  const cyAxis = r1(m.t + (bars.length * rowH) / 2);
  let rows = '';
  bars.forEach((r, i) => {
    const y = m.t + i * rowH;
    const tip = t('lootDrBar', { name: r.label, wins: fmtNum(ctx, r.wins), losses: fmtNum(ctx, r.losses) });
    const wW = r1((r.wins / top) * pw);
    const lW = r1((r.losses / top) * pw);
    rows +=
      `<g ${markAttrs(tip)}><title>${e(tip)}</title><rect class="loot-hit" x="0" y="${y}" width="${W}" height="${rowH}"/>` +
      `<text class="loot-axis-text" x="${m.l - 8}" y="${y + 18}" text-anchor="end">${e(truncate(r.label, maxChars))}</text>` +
      `<rect class="loot-bar-win" x="${m.l}" y="${y + 5}" width="${wW}" height="${rowH - 10}"/>` +
      `<rect class="loot-bar-loss" x="${r1(m.l + wW)}" y="${y + 5}" width="${lW}" height="${rowH - 10}" fill="url(#lootHatch)"/>` +
      `<text class="loot-value-text" x="${r1(m.l + wW + lW + 6)}" y="${y + 18}">${e(`${fmtNum(ctx, r.wins)} : ${fmtNum(ctx, r.losses)}`)}</text></g>`;
  });
  const aria = t('lootDrChartAria');
  const svg =
    `<svg class="loot-chart" viewBox="0 0 ${W} ${H}" width="${W}" height="${H}" role="img" aria-label="${e(aria)}" focusable="false">` +
    `<title>${e(t('lootDrTitle'))}</title><defs><pattern id="lootHatch" width="6" height="6" patternUnits="userSpaceOnUse" patternTransform="rotate(45)">` +
    `<rect class="loot-hatch-bg" width="6" height="6"/><line class="loot-hatch-line" x1="0" y1="0" x2="0" y2="6"/></pattern></defs>${grid}` +
    `<line class="loot-axis" x1="${m.l}" x2="${m.l}" y1="${m.t}" y2="${m.t + bars.length * rowH}"/>` +
    `<line class="loot-axis" x1="${m.l}" x2="${m.l + pw}" y1="${m.t + bars.length * rowH}" y2="${m.t + bars.length * rowH}"/>` +
    `<text class="loot-axis-title" x="${r1(m.l + pw / 2)}" y="${H - 8}" text-anchor="middle">${e(t('lootDrAxisX'))}</text>` +
    `<text class="loot-axis-title" transform="rotate(-90 11 ${cyAxis})" x="11" y="${cyAxis}" text-anchor="middle">${e(t('lootDrAxisY'))}</text>${rows}</svg>`;
  const legend =
    `<ul class="loot-legend"><li><svg width="20" height="12" aria-hidden="true"><rect class="loot-bar-win" width="20" height="12"/></svg>${e(t('lootDrWon'))}</li>` +
    `<li><svg width="20" height="12" aria-hidden="true"><defs><pattern id="lootHatchLg" width="6" height="6" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><rect class="loot-hatch-bg" width="6" height="6"/><line class="loot-hatch-line" x1="0" y1="0" x2="0" y2="6"/></pattern></defs><rect class="loot-bar-loss" width="20" height="12" fill="url(#lootHatchLg)"/></svg>${e(t('lootDrLost'))}</li></ul>`;
  const streakText = (s) => (s >= 1 ? t('lootDrStreakWin', { n: fmtNum(ctx, s) }) : s <= -1 ? t('lootDrStreakLoss', { n: fmtNum(ctx, -s) }) : t('lootDrStreakNone'));
  const body = list
    .map(
      (r) =>
        `<tr><th scope="row">${e(r.label)}</th><td class="num">${e(fmtNum(ctx, r.wins))}</td><td class="num">${e(fmtNum(ctx, r.losses))}</td>` +
        `<td>${e(Math.abs(r.streak) >= 2 ? streakText(r.streak) : t('lootDrStreakNone'))}</td></tr>`,
    )
    .join('');
  const table =
    `<div class="table-wrap"><table><thead><tr><th scope="col">${e(t('lootDrHeadOpp'))}</th><th scope="col" class="num">${e(t('lootDrHeadWon'))}</th>` +
    `<th scope="col" class="num">${e(t('lootDrHeadLost'))}</th><th scope="col">${e(t('lootDrHeadStreak'))}</th></tr></thead><tbody>${body}</tbody></table></div>`;
  const totals = `<p class="loot-note">${e(t('lootDrTotals', { wins: fmtNum(ctx, totalWins), losses: fmtNum(ctx, totalLosses), n: fmtNum(ctx, list.length) }))}${
    list.length > bars.length ? ` ${e(t('lootDrChartTop', { n: bars.length }))}` : ''
  }</p>`;
  return `${head}${totals}<div class="loot-chart-wrap">${svg}</div><p class="field-hint">${e(t('lootChartHint'))}</p>${legend}${table}`;
}

// ---------------------------------------------------------------------------------------------------------------
// (e) distribution of the own rolls
// ---------------------------------------------------------------------------------------------------------------

function renderBars(title, buckets, ctx, uid) {
  const { t } = ctx;
  const total = buckets.reduce((s, v) => s + v, 0);
  const W = clampWidth(ctx.width);
  const H = 290;
  const m = { l: 46, r: 14, t: 22, b: 66 };
  const pw = W - m.l - m.r;
  const ph = H - m.t - m.b;
  const ref = total / 10;
  const { top, step } = niceCeil(Math.max(...buckets, ref, 1));
  const Y = (v) => r1(m.t + ph - (v / top) * ph);
  const slot = pw / 10;
  const bw = r1(slot * 0.72);
  let grid = '';
  for (let v = 0; v <= top + 1e-9; v += step) {
    grid +=
      `<line class="loot-grid" x1="${m.l}" x2="${m.l + pw}" y1="${Y(v)}" y2="${Y(v)}"/>` +
      `<text class="loot-axis-text" x="${m.l - 6}" y="${r1(Y(v) + 4)}" text-anchor="end">${e(fmtNum(ctx, v))}</text>`;
  }
  const rotate = slot < 46;
  let bars = '';
  buckets.forEach((n, i) => {
    const from = i * 10 + 1;
    const to = (i + 1) * 10;
    const tip = t('lootDistBar', { from, to, n: fmtNum(ctx, n) });
    const x = r1(m.l + i * slot + (slot - bw) / 2);
    const cx = r1(m.l + i * slot + slot / 2);
    const label = `${from}–${to}`;
    const lab = rotate
      ? `<text class="loot-axis-text" transform="rotate(-40 ${cx} ${m.t + ph + 14})" x="${cx}" y="${m.t + ph + 14}" text-anchor="end">${e(label)}</text>`
      : `<text class="loot-axis-text" x="${cx}" y="${m.t + ph + 16}" text-anchor="middle">${e(label)}</text>`;
    bars +=
      `<g ${markAttrs(tip)}><title>${e(tip)}</title><rect class="loot-hit" x="${r1(m.l + i * slot)}" y="${m.t}" width="${r1(slot)}" height="${ph}"/>` +
      `<rect class="loot-bar-count" x="${x}" y="${Y(n)}" width="${bw}" height="${r1(m.t + ph - Y(n))}"/>` +
      `<text class="loot-value-text" x="${cx}" y="${r1(Y(n) - 5)}" text-anchor="middle">${e(fmtNum(ctx, n))}</text>${lab}</g>`;
  });
  const refTxt = t('lootDistRef', { n: fmtNum(ctx, ref, 1) });
  const aria = t('lootDistChartAria', { n: fmtNum(ctx, total) });
  const svg =
    `<svg class="loot-chart" viewBox="0 0 ${W} ${H}" width="${W}" height="${H}" role="img" aria-label="${e(`${title}. ${aria}`)}" focusable="false" data-uid="${e(uid)}">` +
    `<title>${e(title)}</title>${grid}` +
    `<line class="loot-axis" x1="${m.l}" x2="${m.l}" y1="${m.t}" y2="${m.t + ph}"/>` +
    `<line class="loot-axis" x1="${m.l}" x2="${m.l + pw}" y1="${m.t + ph}" y2="${m.t + ph}"/>${bars}` +
    `<line class="loot-line-ref" x1="${m.l}" x2="${m.l + pw}" y1="${Y(ref)}" y2="${Y(ref)}"/>` +
    `<text class="loot-axis-text loot-halo" x="${m.l + pw}" y="${r1(Y(ref) - 4)}" text-anchor="end">${e(refTxt)}</text>` +
    `<text class="loot-axis-title" x="${r1(m.l + pw / 2)}" y="${H - 6}" text-anchor="middle">${e(t('lootDistAxisX'))}</text>` +
    `<text class="loot-axis-title" transform="rotate(-90 12 ${r1(m.t + ph / 2)})" x="12" y="${r1(m.t + ph / 2)}" text-anchor="middle">${e(t('lootDistAxisY'))}</text></svg>`;
  const rows = buckets.map((n, i) => [`${i * 10 + 1}–${(i + 1) * 10}`, fmtNum(ctx, n)]);
  return (
    `<h4 class="loot-h2">${e(title)}</h4><div class="loot-chart-wrap">${svg}</div>` +
    dataTable(ctx, title, [t('lootDistHeadRange'), t('lootDistHeadCount')], rows)
  );
}

export function renderDistribution(stats, ctx) {
  const { t } = ctx;
  const head = `<h3 class="loot-h">${e(t('lootDistTitle'))}</h3><p class="loot-note">${e(t('lootDistIntro'))}</p>`;
  const { loot, custom } = stats;
  if (loot.rollCount === 0 && custom.rollCount === 0) return `${head}<p class="empty-state">${e(t('lootDistEmpty'))}</p>`;
  let out = head;
  if (loot.rollCount > 0) out += renderBars(t('lootDistLoot'), loot.buckets, ctx, 'loot');
  if (custom.rollCount > 0) out += renderBars(t('lootDistCustom'), custom.buckets, ctx, 'custom');
  return `${out}<p class="field-hint">${e(t('lootChartHint'))}</p>`;
}
