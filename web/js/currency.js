/**
 * Integer-copper currency utilities and inline SVG coin formatting.
 * 1 Gold = 100 Silver = 10,000 Copper.
 */

export const COPPER_PER_SILVER = 100;
export const COPPER_PER_GOLD = 10000;
export const MAX_COPPER = 9_999_999_999; // 999,999g 99s 99c

/**
 * Clamps a numeric input to a finite integer within [min, max].
 * @param {unknown} value
 * @param {{ min?: number, max?: number, fallback?: number }} [bounds]
 * @returns {number}
 */
export function toSafeInt(value, { min = 0, max = MAX_COPPER, fallback = 0 } = {}) {
  const n = Number(value);
  if (!Number.isFinite(n)) return fallback;
  const rounded = Math.trunc(n);
  return Math.min(max, Math.max(min, rounded));
}

/**
 * Splits an integer copper amount into { isNegative, gold, silver, copper, totalCopper }.
 * @param {number} copper
 */
export function splitCopper(copper) {
  const safe = Number.isFinite(copper) ? Math.round(copper) : 0;
  const isNegative = safe < 0;
  const abs = Math.abs(safe);
  const gold = Math.floor(abs / COPPER_PER_GOLD);
  const silver = Math.floor((abs % COPPER_PER_GOLD) / COPPER_PER_SILVER);
  const remCopper = abs % COPPER_PER_SILVER;
  return {
    isNegative,
    gold,
    silver,
    copper: remCopper,
    totalCopper: safe,
  };
}

/**
 * Converts gold, silver, copper inputs to exact integer copper.
 * @param {number} gold
 * @param {number} silver
 * @param {number} copper
 * @returns {number}
 */
export function gscToCopper(gold = 0, silver = 0, copper = 0) {
  const g = toSafeInt(gold, { min: 0, max: 999_999, fallback: 0 });
  const s = toSafeInt(silver, { min: 0, max: 99, fallback: 0 });
  const c = toSafeInt(copper, { min: 0, max: 99, fallback: 0 });
  return Math.min(MAX_COPPER, g * COPPER_PER_GOLD + s * COPPER_PER_SILVER + c);
}

/**
 * Formats integer copper as plain text (e.g. "55s 80c", "+8s 99c", "-22s 01c").
 * @param {number} copper
 * @param {{ showPlus?: boolean }} [options]
 * @returns {string}
 */
export function formatCopperText(copper, { showPlus = false } = {}) {
  const parts = splitCopper(copper);
  const sign = parts.isNegative ? '-' : (showPlus && parts.totalCopper > 0 ? '+' : '');
  const segments = [];

  if (parts.gold > 0) {
    segments.push(`${parts.gold}g`);
  }
  if (parts.silver > 0 || parts.gold > 0) {
    const silverStr = parts.gold > 0 ? String(parts.silver).padStart(2, '0') : String(parts.silver);
    segments.push(`${silverStr}s`);
  }
  const showLeadingZeroCopper = parts.gold > 0 || parts.silver > 0;
  const copperStr = showLeadingZeroCopper
    ? String(parts.copper).padStart(2, '0')
    : String(parts.copper);
  segments.push(`${copperStr}c`);

  return `${sign}${segments.join(' ')}`;
}

const SVG_GOLD =
  '<svg class="coin-svg coin-gold" viewBox="0 0 16 16" aria-hidden="true"><circle cx="8" cy="8" r="6.5" fill="#f5c542" stroke="#9e740b" stroke-width="1.5"/><circle cx="8" cy="8" r="3.2" fill="#ffe58a" opacity="0.55"/></svg>';

const SVG_SILVER =
  '<svg class="coin-svg coin-silver" viewBox="0 0 16 16" aria-hidden="true"><circle cx="8" cy="8" r="6.5" fill="#cbd5e1" stroke="#64748b" stroke-width="1.5"/><circle cx="8" cy="8" r="3.2" fill="#f1f5f9" opacity="0.6"/></svg>';

const SVG_COPPER =
  '<svg class="coin-svg coin-copper" viewBox="0 0 16 16" aria-hidden="true"><circle cx="8" cy="8" r="6.5" fill="#d97745" stroke="#7c3616" stroke-width="1.5"/><circle cx="8" cy="8" r="3.2" fill="#f3a97e" opacity="0.55"/></svg>';

/**
 * Formats integer copper as inline HTML with crisp SVG Gold/Silver/Copper icons.
 * @param {number} copper
 * @param {{ showPlus?: boolean, compact?: boolean }} [options]
 * @returns {string}
 */
export function formatCopperHTML(copper, { showPlus = false, compact = false } = {}) {
  const parts = splitCopper(copper);
  const sign = parts.isNegative ? '-' : (showPlus && parts.totalCopper > 0 ? '+' : '');
  const chunks = [];

  if (parts.gold > 0) {
    chunks.push(`<span class="coin-part"><span class="coin-num">${parts.gold}</span>${SVG_GOLD}</span>`);
  }
  if (parts.silver > 0 || parts.gold > 0) {
    const sVal = parts.gold > 0 && !compact ? String(parts.silver).padStart(2, '0') : String(parts.silver);
    chunks.push(`<span class="coin-part"><span class="coin-num">${sVal}</span>${SVG_SILVER}</span>`);
  }
  const padCopper = (parts.gold > 0 || parts.silver > 0) && !compact;
  const cVal = padCopper ? String(parts.copper).padStart(2, '0') : String(parts.copper);
  chunks.push(`<span class="coin-part"><span class="coin-num">${cVal}</span>${SVG_COPPER}</span>`);

  const signHtml = sign ? `<span class="coin-sign">${sign}</span>` : '';
  return `<span class="currency-inline" title="${formatCopperText(copper, { showPlus })}">${signHtml}${chunks.join('')}</span>`;
}
