/**
 * Loot Cockpit (loot.html): DOM glue. The file is read with the File API in this page, evaluated by lootParser.js /
 * lootStats.js and drawn by lootView.js. Nothing is uploaded, requested or stored: only display options (view,
 * period) go to localStorage, never names or history. All numbers and markup come from the pure modules.
 */

import { getLocale, setLocale, t } from './i18n.js';
import './lootI18n.js';
import { buildDemoLua } from './lootDemo.js';
import { LootFileError, MAX_FILE_BYTES, SUPPORTED_SCHEMA, cleanText, parseForeverRollLua } from './lootParser.js';
import {
  computeDrops, computeLuckCurve, computeRivals, computeStats, countUnassigned, createNameMapper, listChars,
} from './lootStats.js';
import {
  DROPS_PAGE, escapeHTML, renderDistribution, renderDropTable, renderLuckChart, renderNotices, renderOverview, renderRivals,
} from './lootView.js';

const OPTIONS_KEY = 'forever_roll_loot_options_v1';
const TABS = ['overview', 'luck', 'drops', 'deathroll', 'dist'];
const PERIODS = ['0', '7', '30', '90', '365'];

const $ = (id) => document.getElementById(id);
const els = {
  dropzone: $('lootDropzone'), fileInput: $('lootFileInput'), demoBtn: $('lootDemoBtn'), status: $('lootStatus'),
  error: $('lootError'), notices: $('lootNotices'), charSelect: $('lootCharSelect'), periodSelect: $('lootPeriodSelect'),
  anonymize: $('lootAnonymize'), tabs: $('lootTabs'), panel: $('lootPanel'), searchRow: $('lootSearchRow'),
  search: $('lootSearch'), tip: $('lootTip'), langGroup: $('langSwitchGroup'),
};

const state = {
  db: null,
  warnings: [],
  sourceLabel: '',
  isDemo: false,
  chars: [],
  charIdx: -1, // -1 = all characters
  days: 0,
  anonymize: true, // always starts on; never stored
  tab: 'overview',
  needle: '',
  dropLimit: DROPS_PAGE,
  openGroups: null,
  now: Math.floor(Date.now() / 1000),
  names: null,
  cache: new Map(),
};

// ---- display options (the only thing kept in this browser) ---------------------------------------------------
function loadOptions() {
  try {
    const raw = JSON.parse(window.localStorage.getItem(OPTIONS_KEY) || '{}');
    if (TABS.includes(raw.tab)) state.tab = raw.tab;
    if (PERIODS.includes(String(raw.days))) state.days = Number(raw.days);
  } catch {
    // no storage or damaged value: defaults
  }
}

function saveOptions() {
  try {
    window.localStorage.setItem(OPTIONS_KEY, JSON.stringify({ tab: state.tab, days: state.days }));
  } catch {
    // storage unavailable: nothing to keep
  }
}

// ---- helpers ---------------------------------------------------------------------------------------------------
function rebuildNames() {
  if (!state.db) {
    state.names = null;
    return;
  }
  state.names = createNameMapper(state.db, {
    anonymize: state.anonymize,
    labels: { player: t('lootPlayerFmt'), own: t('lootOwnFmt') },
  });
}

const selectedChar = () => (state.charIdx >= 0 ? state.chars[state.charIdx] : undefined);

function memo(kind, compute) {
  const key = `${kind}|${state.charIdx}|${state.days}|${state.now}`;
  if (!state.cache.has(key)) state.cache.set(key, compute({ char: selectedChar(), days: state.days, now: state.now }));
  return state.cache.get(key);
}

function viewContext() {
  const w = Math.floor(els.panel.clientWidth || 640);
  return { t, names: state.names, locale: getLocale(), width: w };
}

function applyTranslations() {
  const loc = getLocale();
  document.documentElement.lang = loc;
  document.title = t('lootPageTitle');
  for (const b of els.langGroup.querySelectorAll('.seg-btn')) b.classList.toggle('active', b.dataset.lang === loc);
  document.querySelectorAll('[data-i18n]').forEach((el) => {
    el.textContent = t(el.dataset.i18n);
  });
  document.querySelectorAll('[data-i18n-placeholder]').forEach((el) => {
    el.placeholder = t(el.dataset.i18nPlaceholder);
  });
  document.querySelectorAll('[data-i18n-aria]').forEach((el) => {
    el.setAttribute('aria-label', t(el.dataset.i18nAria));
  });
}

function fillCharSelect() {
  els.charSelect.replaceChildren();
  const all = document.createElement('option');
  all.value = '-1';
  all.textContent = t('lootAllChars');
  els.charSelect.appendChild(all);
  state.chars.forEach((name, i) => {
    const o = document.createElement('option');
    o.value = String(i); // never the name: it must not sit in an attribute when anonymized
    o.textContent = state.names ? state.names.name(name) : name;
    els.charSelect.appendChild(o);
  });
  els.charSelect.value = String(state.charIdx);
}

function showError(message) {
  els.error.textContent = message;
  els.error.classList.remove('hidden');
}

function clearError() {
  els.error.textContent = '';
  els.error.classList.add('hidden');
}

function errorText(err, sourceLabel) {
  if (err instanceof LootFileError) {
    const msg = t(`lootErr${err.code}`, { mb: Math.round(MAX_FILE_BYTES / 1048576), detail: cleanText(err.detail, 120) });
    return t('lootErrorPrefix', { source: sourceLabel, msg });
  }
  return t('lootErrorPrefix', { source: sourceLabel, msg: t('lootErrPARSE', { detail: cleanText(String(err?.message ?? err), 120) }) });
}

// ---- rendering -----------------------------------------------------------------------------------------------
function renderStatus() {
  if (!state.db) {
    els.status.textContent = '';
    els.notices.innerHTML = '';
    return;
  }
  const source = state.isDemo ? t('lootDemoSource') : state.sourceLabel;
  els.status.textContent = t('lootStatusLoaded', { source, runs: state.db.runs.length, rolls: state.db.customRolls.length });
  const unassigned = countUnassigned(state.db);
  const demo = state.isDemo ? `<p class="loot-notice" role="note">${escapeHTML(t('lootDemoBanner'))}</p>` : '';
  els.notices.innerHTML = demo + renderNotices(viewContext(), state.warnings, unassigned, SUPPORTED_SCHEMA);
}

function render() {
  els.searchRow.classList.toggle('hidden', state.tab !== 'drops' || !state.db);
  for (const b of els.tabs.querySelectorAll('.tab-btn')) {
    const on = b.dataset.tab === state.tab;
    b.classList.toggle('active', on);
    b.setAttribute('aria-selected', String(on));
    b.tabIndex = on ? 0 : -1;
  }
  els.panel.setAttribute('aria-labelledby', `tab-${state.tab}`);
  hideTip();
  if (!state.db) {
    els.panel.innerHTML = `<p class="empty-state">${escapeHTML(t('lootNoDataHint'))}</p>`;
    return;
  }
  const ctx = viewContext();
  const hasData = state.db.runs.length > 0 || state.db.customRolls.length > 0;
  if (!hasData) {
    els.panel.innerHTML = `<p class="empty-state">${escapeHTML(t('lootEmptyData'))}</p>`;
    return;
  }
  let html = '';
  switch (state.tab) {
    case 'luck':
      html = renderLuckChart(memo('luck', (o) => computeLuckCurve(state.db, o)), memo('stats', (o) => computeStats(state.db, o)), ctx);
      break;
    case 'drops':
      html = renderDropTable(memo('drops', (o) => computeDrops(state.db, o)), { needle: state.needle, limit: state.dropLimit, open: state.openGroups }, ctx).html;
      break;
    case 'deathroll':
      html = renderRivals(memo('rivals', (o) => computeRivals(state.db, o)), ctx);
      break;
    case 'dist':
      html = renderDistribution(memo('stats', (o) => computeStats(state.db, o)), ctx);
      break;
    default:
      html = renderOverview(memo('stats', (o) => computeStats(state.db, o)), ctx);
  }
  els.panel.innerHTML = html;
}

function refreshAll() {
  rebuildNames();
  fillCharSelect();
  renderStatus();
  render();
}

// ---- loading -------------------------------------------------------------------------------------------------
function loadText(text, sourceLabel, isDemo = false) {
  try {
    const { db, warnings } = parseForeverRollLua(text);
    state.db = db;
    state.warnings = warnings;
    state.sourceLabel = sourceLabel;
    state.isDemo = isDemo;
    state.chars = listChars(db);
    state.charIdx = -1;
    state.needle = '';
    els.search.value = '';
    state.dropLimit = DROPS_PAGE;
    state.openGroups = null;
    state.now = Math.floor(Date.now() / 1000);
    state.cache = new Map();
    clearError();
    refreshAll();
  } catch (err) {
    showError(errorText(err, sourceLabel));
  }
}

async function readFile(file) {
  if (!file) return;
  const label = cleanText(file.name, 80) || 'ForeverRoll.lua';
  if (file.size > MAX_FILE_BYTES) {
    showError(errorText(new LootFileError('TOO_LARGE'), label));
    return;
  }
  try {
    loadText(await file.text(), label);
  } catch {
    showError(t('lootReadError', { name: label }));
  }
}

// ---- tooltip (text only) -------------------------------------------------------------------------------------
function showTip(target) {
  const text = target.getAttribute('data-tip');
  if (!text) return;
  els.tip.textContent = text;
  els.tip.classList.remove('hidden');
  const r = target.getBoundingClientRect();
  const tw = els.tip.offsetWidth;
  const left = Math.max(8, Math.min(window.innerWidth - tw - 8, r.left + r.width / 2 - tw / 2));
  const top = r.top - els.tip.offsetHeight - 8;
  els.tip.style.left = `${left}px`;
  els.tip.style.top = `${top < 8 ? r.bottom + 8 : top}px`;
}

function hideTip() {
  els.tip.classList.add('hidden');
  els.tip.textContent = '';
}

// ---- events --------------------------------------------------------------------------------------------------
function init() {
  loadOptions();
  els.periodSelect.value = String(state.days);
  els.anonymize.checked = true;
  applyTranslations();
  refreshAll();

  els.fileInput.addEventListener('change', (ev) => {
    readFile(ev.target.files?.[0]);
    ev.target.value = '';
  });
  els.demoBtn.addEventListener('click', () => loadText(buildDemoLua(), 'demo', true));
  els.dropzone.addEventListener('dragover', (ev) => {
    ev.preventDefault();
    els.dropzone.classList.add('drag-over');
  });
  els.dropzone.addEventListener('dragleave', () => els.dropzone.classList.remove('drag-over'));
  els.dropzone.addEventListener('drop', (ev) => {
    ev.preventDefault();
    els.dropzone.classList.remove('drag-over');
    readFile(ev.dataTransfer?.files?.[0]);
  });
  // a file dropped beside the zone must not make the browser open (and leave) the page
  window.addEventListener('dragover', (ev) => ev.preventDefault());
  window.addEventListener('drop', (ev) => ev.preventDefault());

  els.langGroup.addEventListener('click', (ev) => {
    const btn = ev.target.closest('[data-lang]');
    if (!btn) return;
    setLocale(btn.dataset.lang);
    applyTranslations();
    refreshAll();
  });

  els.charSelect.addEventListener('change', () => {
    state.charIdx = Number(els.charSelect.value);
    state.dropLimit = DROPS_PAGE;
    state.openGroups = null;
    render();
  });
  els.periodSelect.addEventListener('change', () => {
    state.days = Number(els.periodSelect.value) || 0;
    state.dropLimit = DROPS_PAGE;
    state.openGroups = null;
    saveOptions();
    render();
  });
  els.anonymize.addEventListener('change', () => {
    state.anonymize = els.anonymize.checked;
    refreshAll();
  });

  els.tabs.addEventListener('click', (ev) => {
    const btn = ev.target.closest('.tab-btn');
    if (!btn) return;
    state.tab = btn.dataset.tab;
    saveOptions();
    render();
  });
  els.tabs.addEventListener('keydown', (ev) => {
    if (ev.key !== 'ArrowLeft' && ev.key !== 'ArrowRight') return;
    const i = TABS.indexOf(state.tab);
    state.tab = TABS[(i + (ev.key === 'ArrowRight' ? 1 : TABS.length - 1)) % TABS.length];
    saveOptions();
    render();
    els.tabs.querySelector(`[data-tab="${state.tab}"]`).focus();
  });

  let searchTimer = null;
  els.search.addEventListener('input', () => {
    clearTimeout(searchTimer);
    searchTimer = setTimeout(() => {
      state.needle = els.search.value;
      state.dropLimit = DROPS_PAGE;
      render();
    }, 120);
  });

  els.panel.addEventListener('click', (ev) => {
    if (ev.target.closest('[data-loot-more]')) {
      state.dropLimit += DROPS_PAGE;
      render();
    }
  });
  els.panel.addEventListener(
    'toggle',
    (ev) => {
      const d = ev.target;
      if (!(d instanceof HTMLDetailsElement) || !d.classList.contains('loot-group')) return;
      if (!state.openGroups) {
        state.openGroups = new Set([...els.panel.querySelectorAll('details.loot-group[open]')].map((x) => x.dataset.key));
      }
      if (d.open) state.openGroups.add(d.dataset.key);
      else state.openGroups.delete(d.dataset.key);
    },
    true,
  );

  els.panel.addEventListener('mouseover', (ev) => {
    const m = ev.target.closest?.('.loot-mark');
    if (m) showTip(m);
  });
  els.panel.addEventListener('mouseout', (ev) => {
    if (ev.target.closest?.('.loot-mark')) hideTip();
  });
  els.panel.addEventListener('focusin', (ev) => {
    const m = ev.target.closest?.('.loot-mark');
    if (m) showTip(m);
  });
  els.panel.addEventListener('focusout', hideTip);
  window.addEventListener('keydown', (ev) => {
    if (ev.key === 'Escape') hideTip();
  });

  let lastWidth = els.panel.clientWidth;
  let resizeTimer = null;
  const onResize = () => {
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(() => {
      const w = els.panel.clientWidth;
      if (Math.abs(w - lastWidth) > 8) {
        lastWidth = w;
        if (state.db && state.tab !== 'drops') render();
      }
    }, 150);
  };
  if (typeof ResizeObserver !== 'undefined') new ResizeObserver(onResize).observe(els.panel);
  else window.addEventListener('resize', onResize);
}

init();
