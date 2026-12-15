import { MAX_COPPER, formatCopperHTML, formatCopperText, gscToCopper, splitCopper, toSafeInt } from './currency.js';
import { buildCsvText } from './csvExport.js';
import {
  MAX_QUANTITY,
  MAX_RISK_PERIODS,
  MAX_ROI_PCT,
  analyzeMarketDatabase,
  calculateBatchSimulation,
  calculateEffectiveUnitCost,
  deriveClassicDepositUnitCost,
  evaluateScanAge,
} from './engine.js';
import { DEMO_SAVED_VARIABLES_LUA, parseSavedVariablesLua } from './luaParser.js';
import { SIMULATOR_PRESETS } from './presets.js';
import { VENDOR_BY_ID, VENDOR_DATABASE, searchVendorDatabase } from './vendorDatabase.js';
import {
  getLocale,
  localizeCategory,
  localizePreset,
  localizeScanAgeBadge,
  localizeVerdict,
  setLocale,
  t,
} from './i18n.js';

const STORAGE_KEY = 'forever_ah_profit_state_v1';
const WATCHLIST_STORAGE_KEY = 'forever_ah_profit_watchlist_v1';
const PAGE_SIZE = 100;

/** Largest SavedVariables export the cockpit accepts; a full AH scan export stays far below this. */
const MAX_FILE_BYTES = 32 * 1024 * 1024;

/** Whitelists and bounds the engine enforces; the input layer clamps to the same numbers. */
const REP_DISCOUNT_VALUES = [0, 10, 15, 20];
const AH_CUT_VALUES = [5, 15];
const DURATION_VALUES = [1, 2, 4];
const DEPOSIT_MODES = ['manual', 'classic_formula'];
/** The risk slider covers 0x-5x expirations, so that is the range the UI accepts. */
const RISK_PERIODS_MAX = 5;
const PRESET_IDS = new Set(SIMULATOR_PRESETS.map((preset) => preset.id));

/** Scrolls up to the simulator; users who ask for reduced motion get an instant jump instead. */
function scrollToTop() {
  const reduceMotion =
    typeof window.matchMedia === 'function' &&
    window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  window.scrollTo({ top: 0, behavior: reduceMotion ? 'auto' : 'smooth' });
}

function escapeHTML(str) {
  return String(str)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

const els = {
  langSwitchGroup: document.getElementById('langSwitchGroup'),
  vendorSearchInput: document.getElementById('vendorSearchInput'),
  vendorAutocomplete: document.getElementById('vendorAutocomplete'),
  vendorSourceBadge: document.getElementById('vendorSourceBadge'),
  presetSelect: document.getElementById('presetSelect'),
  presetDesc: document.getElementById('presetDesc'),
  itemNameInput: document.getElementById('itemNameInput'),
  baseCostInput: document.getElementById('baseCostInput'),
  baseCostPreview: document.getElementById('baseCostPreview'),
  baseCostG: document.getElementById('baseCostG'),
  baseCostS: document.getElementById('baseCostS'),
  baseCostC: document.getElementById('baseCostC'),
  unitBuyoutInput: document.getElementById('unitBuyoutInput'),
  unitBuyoutPreview: document.getElementById('unitBuyoutPreview'),
  buyoutG: document.getElementById('buyoutG'),
  buyoutS: document.getElementById('buyoutS'),
  buyoutC: document.getElementById('buyoutC'),
  effectiveCostPreview: document.getElementById('effectiveCostPreview'),
  repDiscountGroup: document.getElementById('repDiscountGroup'),
  totalQtyInput: document.getElementById('totalQtyInput'),
  maxStackInput: document.getElementById('maxStackInput'),
  postingSizeInput: document.getElementById('postingSizeInput'),
  depositModeGroup: document.getElementById('depositModeGroup'),
  depositModePreview: document.getElementById('depositModePreview'),
  vendorSellInput: document.getElementById('vendorSellInput'),
  vendorSellPreview: document.getElementById('vendorSellPreview'),
  depositUnitInput: document.getElementById('depositUnitInput'),
  depositUnitPreview: document.getElementById('depositUnitPreview'),
  minDepositInput: document.getElementById('minDepositInput'),
  minDepositPreview: document.getElementById('minDepositPreview'),
  targetRoiInput: document.getElementById('targetRoiInput'),
  ahCutGroup: document.getElementById('ahCutGroup'),
  durationGroup: document.getElementById('durationGroup'),
  riskPeriodsInput: document.getElementById('riskPeriodsInput'),
  riskPeriodsLabel: document.getElementById('riskPeriodsLabel'),

  activeItemTitle: document.getElementById('activeItemTitle'),
  summaryHeadline: document.getElementById('summaryHeadline'),
  pinActiveItemBtn: document.getElementById('pinActiveItemBtn'),
  test61Btn: document.getElementById('test61Btn'),
  reset62Btn: document.getElementById('reset62Btn'),

  kpiLockedCapital: document.getElementById('kpiLockedCapital'),
  kpiCapitalSub: document.getElementById('kpiCapitalSub'),
  kpiProfit0Card: document.getElementById('kpiProfit0Card'),
  kpiNetProfit0: document.getElementById('kpiNetProfit0'),
  kpiProfit0Sub: document.getElementById('kpiProfit0Sub'),
  kpiProfitRCard: document.getElementById('kpiProfitRCard'),
  kpiRiskCountLabel: document.getElementById('kpiRiskCountLabel'),
  kpiNetProfitR: document.getElementById('kpiNetProfitR'),
  kpiProfitRSub: document.getElementById('kpiProfitRSub'),

  statBe0Unit: document.getElementById('statBe0Unit'),
  statBe0Stack: document.getElementById('statBe0Stack'),
  beRiskLabel: document.getElementById('beRiskLabel'),
  statBeRUnit: document.getElementById('statBeRUnit'),
  statBeRStack: document.getElementById('statBeRStack'),
  targetRoiLabel: document.getElementById('targetRoiLabel'),
  targetRiskLabel: document.getElementById('targetRiskLabel'),
  statTargetUnit: document.getElementById('statTargetUnit'),
  statTargetStack: document.getElementById('statTargetStack'),
  statRecoveryRatio: document.getElementById('statRecoveryRatio'),
  statRecoverySub: document.getElementById('statRecoverySub'),

  fullStackBadge: document.getElementById('fullStackBadge'),
  fullStackMeta: document.getElementById('fullStackMeta'),
  remainderBadge: document.getElementById('remainderBadge'),
  remainderMeta: document.getElementById('remainderMeta'),
  remainderAlert: document.getElementById('remainderAlert'),
  remainderAlertText: document.getElementById('remainderAlertText'),
  snapFullStacksBtn: document.getElementById('snapFullStacksBtn'),

  riskMatrixBody: document.getElementById('riskMatrixBody'),

  dbMetaBadge: document.getElementById('dbMetaBadge'),
  luaDropzone: document.getElementById('luaDropzone'),
  luaFileInput: document.getElementById('luaFileInput'),
  chooseFileBtn: document.getElementById('chooseFileBtn'),
  loadDemoDataBtn: document.getElementById('loadDemoDataBtn'),
  parseStatus: document.getElementById('parseStatus'),
  parseErrorBanner: document.getElementById('parseErrorBanner'),
  cockpitTabs: document.getElementById('cockpitTabs'),
  watchlistItems: document.getElementById('watchlistItems'),
  countArbitrage: document.getElementById('countArbitrage'),
  countShuffle: document.getElementById('countShuffle'),
  countExplorer: document.getElementById('countExplorer'),
  countCatalog: document.getElementById('countCatalog'),
  catalogCategorySelect: document.getElementById('catalogCategorySelect'),
  marketSearchInput: document.getElementById('marketSearchInput'),
  exportCsvBtn: document.getElementById('exportCsvBtn'),
  cockpitTableBody: document.getElementById('cockpitTableBody'),
  cockpitPagination: document.getElementById('cockpitPagination'),
  paginationInfo: document.getElementById('paginationInfo'),
  prevPageBtn: document.getElementById('prevPageBtn'),
  nextPageBtn: document.getElementById('nextPageBtn'),
};

const DEFAULT_WATCHLIST = [17031, 5637, 12958];

function hasBrowserStorage() {
  return typeof window !== 'undefined' && typeof window.localStorage !== 'undefined';
}

function loadWatchlistFromStorage() {
  try {
    if (!hasBrowserStorage()) return [...DEFAULT_WATCHLIST];
    const raw = window.localStorage.getItem(WATCHLIST_STORAGE_KEY);
    if (raw === null) return [...DEFAULT_WATCHLIST];
    const parsed = JSON.parse(raw);
    if (!Array.isArray(parsed)) return [...DEFAULT_WATCHLIST];
    return parsed.map((id) => Number(id)).filter((id) => Number.isInteger(id) && id > 0);
  } catch {
    return [...DEFAULT_WATCHLIST];
  }
}

function saveWatchlistToStorage() {
  try {
    if (hasBrowserStorage()) {
      window.localStorage.setItem(WATCHLIST_STORAGE_KEY, JSON.stringify(cockpitState.watchlistIds));
    }
  } catch {
    // Ignore storage errors
  }
}

const cockpitState = {
  parsedDB: null,
  analyzedItems: [],
  lastRenderedRows: [],
  analysisSig: '',
  activeTab: 'arbitrage',
  catalogCategory: 'ALL',
  searchQuery: '',
  sortKey: 'roiPct0',
  sortDir: 'desc',
  currentPage: 1,
  watchlistIds: loadWatchlistFromStorage(),
  highlightedAutocompleteIdx: -1,
};

const state = {
  activeVendorItemId: 17031,
  ...SIMULATOR_PRESETS[0].params,
};

function saveStateToStorage() {
  try {
    if (hasBrowserStorage()) {
      window.localStorage.setItem(STORAGE_KEY, JSON.stringify(state));
    }
  } catch {
    // Ignore storage quota/private-mode errors
  }
}

/**
 * Coerces one restored field to an integer inside [min, max], falling back to a known-good value.
 */
function pickInt(value, min, max, fallback) {
  const n = Number(value);
  if (!Number.isFinite(n)) return fallback;
  return Math.min(max, Math.max(min, Math.trunc(n)));
}

/**
 * Coerces one restored field to a member of a whitelist (the segmented buttons only know those).
 */
function pickEnum(value, allowed, fallback) {
  const n = Number(value);
  return allowed.includes(n) ? n : fallback;
}

/**
 * Builds a complete, engine-valid state from a restored localStorage snapshot.
 * Anything missing, out of range or outside the engine whitelists falls back to the first preset, so a
 * stale value (e.g. `repDiscountPct: 12` from an older build) can no longer leave the segmented
 * buttons visually unselected or the fields showing numbers the engine silently rewrites.
 * @param {object} raw parsed localStorage payload
 */
function sanitizeRestoredState(raw) {
  const base = { activeVendorItemId: 17031, activePresetId: SIMULATOR_PRESETS[0].id, ...SIMULATOR_PRESETS[0].params };
  const source = raw && typeof raw === 'object' ? raw : {};
  const presetId = typeof source.activePresetId === 'string' && PRESET_IDS.has(source.activePresetId)
    ? source.activePresetId
    : base.activePresetId;

  return {
    activePresetId: presetId,
    activeVendorItemId: Number.isInteger(Number(source.activeVendorItemId)) && Number(source.activeVendorItemId) > 0
      ? Number(source.activeVendorItemId)
      : base.activeVendorItemId,
    itemName: typeof source.itemName === 'string' ? source.itemName.slice(0, 200) : base.itemName,
    baseCost: pickInt(source.baseCost, 0, MAX_COPPER, base.baseCost),
    unitBuyoutPrice: pickInt(source.unitBuyoutPrice, 0, MAX_COPPER, base.unitBuyoutPrice),
    vendorSell: pickInt(source.vendorSell, 0, MAX_COPPER, base.vendorSell),
    depositUnitCost: pickInt(source.depositUnitCost, 0, MAX_COPPER, base.depositUnitCost),
    minAuctionDeposit: pickInt(source.minAuctionDeposit, 0, MAX_COPPER, base.minAuctionDeposit),
    totalQuantity: pickInt(source.totalQuantity, 1, MAX_QUANTITY, base.totalQuantity),
    maxStackSize: pickInt(source.maxStackSize, 1, MAX_QUANTITY, base.maxStackSize),
    targetPostingSize: pickInt(source.targetPostingSize, 1, MAX_QUANTITY, base.targetPostingSize),
    repDiscountPct: pickEnum(source.repDiscountPct, REP_DISCOUNT_VALUES, base.repDiscountPct),
    ahCutPct: pickEnum(source.ahCutPct, AH_CUT_VALUES, base.ahCutPct),
    durationMultiplier: pickEnum(source.durationMultiplier, DURATION_VALUES, base.durationMultiplier),
    depositMode: DEPOSIT_MODES.includes(source.depositMode) ? source.depositMode : base.depositMode,
    targetRoiPct: pickInt(source.targetRoiPct, 0, MAX_ROI_PCT, base.targetRoiPct),
    riskPeriods: pickInt(source.riskPeriods, 0, Math.min(RISK_PERIODS_MAX, MAX_RISK_PERIODS), base.riskPeriods),
  };
}

function loadStateFromStorage() {
  try {
    if (!hasBrowserStorage()) return false;
    const raw = window.localStorage.getItem(STORAGE_KEY);
    if (!raw) return false;
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed !== 'object') return false;
    const restored = sanitizeRestoredState(parsed);
    if (restored.targetPostingSize > restored.maxStackSize) {
      restored.targetPostingSize = restored.maxStackSize;
    }
    Object.assign(state, restored);
    return true;
  } catch {
    return false;
  }
}

function setSegmentedActive(container, attr, value) {
  const buttons = container.querySelectorAll('.seg-btn');
  for (const btn of buttons) {
    btn.classList.toggle('active', String(btn.dataset[attr]) === String(value));
  }
}

function syncGscInputs(copperValue, gEl, sEl, cEl) {
  const parts = splitCopper(copperValue);
  gEl.value = parts.gold;
  sEl.value = parts.silver;
  cEl.value = parts.copper;
}

function syncInputsFromState() {
  els.itemNameInput.value = state.itemName;
  els.baseCostInput.value = state.baseCost;
  syncGscInputs(state.baseCost, els.baseCostG, els.baseCostS, els.baseCostC);
  els.unitBuyoutInput.value = state.unitBuyoutPrice;
  syncGscInputs(state.unitBuyoutPrice, els.buyoutG, els.buyoutS, els.buyoutC);
  els.totalQtyInput.value = state.totalQuantity;
  els.maxStackInput.value = state.maxStackSize;
  els.postingSizeInput.value = state.targetPostingSize;
  els.vendorSellInput.value = state.vendorSell ?? 0;
  els.depositUnitInput.value =
    state.depositMode === 'classic_formula'
      ? deriveClassicDepositUnitCost(state.vendorSell ?? 0)
      : state.depositUnitCost;
  els.depositUnitInput.readOnly = state.depositMode === 'classic_formula';
  els.minDepositInput.value = state.minAuctionDeposit;
  els.targetRoiInput.value = state.targetRoiPct;
  els.riskPeriodsInput.value = state.riskPeriods;

  setSegmentedActive(els.depositModeGroup, 'mode', state.depositMode || 'manual');
  setSegmentedActive(els.repDiscountGroup, 'rep', state.repDiscountPct);
  setSegmentedActive(els.ahCutGroup, 'cut', state.ahCutPct);
  setSegmentedActive(els.durationGroup, 'dur', state.durationMultiplier);
}

function vendorMatchesItemName(vendor, needle) {
  if (!vendor || !needle) return false;
  if (vendor.name.toLowerCase() === needle) return true;
  if (vendor.nameDE) {
    const deLower = vendor.nameDE.toLowerCase();
    if (deLower === needle) return true;
    const aliases = deLower.split('/');
    for (let i = 0; i < aliases.length; i += 1) {
      if (aliases[i].trim() === needle) return true;
    }
  }
  return false;
}

function findMatchedVendorItem() {
  const needle = String(state.itemName || '').trim().toLowerCase();
  if (state.activeVendorItemId && VENDOR_BY_ID[state.activeVendorItemId]) {
    const byId = VENDOR_BY_ID[state.activeVendorItemId];
    if (vendorMatchesItemName(byId, needle)) {
      return byId;
    }
  }
  if (!needle) return null;
  for (let i = 0; i < VENDOR_DATABASE.length; i += 1) {
    if (vendorMatchesItemName(VENDOR_DATABASE[i], needle)) return VENDOR_DATABASE[i];
  }
  return null;
}

function renderVendorSourceBadge() {
  const vendor = findMatchedVendorItem();
  if (!vendor) {
    els.vendorSourceBadge.classList.add('hidden');
    els.vendorSourceBadge.innerHTML = '';
    return;
  }

  const scanned = cockpitState.parsedDB?.items?.find((x) => x.itemID === vendor.itemID);
  const isLive = Boolean(scanned?.verifiedLive);
  const batchNote =
    vendor.vendorBatchSize > 1
      ? `<span class="field-hint">${t('soldInNpcStacks', { size: vendor.vendorBatchSize, cost: formatCopperText(vendor.vendorBatchCost) })}</span>`
      : '';
  const primaryName = getLocale() === 'de' ? vendor.nameDE : vendor.name;
  const altName = getLocale() === 'de' ? vendor.name : vendor.nameDE;

  els.vendorSourceBadge.classList.remove('hidden');
  els.vendorSourceBadge.innerHTML =
    `${isLive ? `<span class="badge badge-profit">${t('badgeLiveVerified')}</span>` : `<span class="badge badge-vendor">${t('badgeStaticDb')}</span>`}` +
    `${vendor.isLimited ? `<span class="badge badge-risk">${t('badgeLimitedRespawn')}</span>` : `<span class="badge badge-profit">${t('badgeUnlimited')}</span>`}` +
    `<span><strong>${t('whereToBuy')}</strong> ${escapeHTML(vendor.vendors)}</span>` +
    `<span class="field-hint">(${escapeHTML(altName)} · ${escapeHTML(primaryName)} · #${vendor.itemID})</span>` +
    batchNote;
}

function updatePinActiveButton() {
  const matched = findMatchedVendorItem();
  const activeId = state.activeVendorItemId || (matched ? matched.itemID : null);
  const isPinned = Boolean(activeId && cockpitState.watchlistIds.includes(activeId));
  els.pinActiveItemBtn.disabled = !activeId;
  els.pinActiveItemBtn.classList.toggle('btn-primary', isPinned);
  els.pinActiveItemBtn.textContent = isPinned ? t('pinnedItem') : t('pinItem');
}

function toggleWatchlistItem(itemID) {
  const id = Number(itemID);
  if (!Number.isInteger(id) || id <= 0) return;
  const idx = cockpitState.watchlistIds.indexOf(id);
  if (idx >= 0) cockpitState.watchlistIds.splice(idx, 1);
  else cockpitState.watchlistIds.push(id);
  saveWatchlistToStorage();
  updatePinActiveButton();
  renderCockpit();
}

function renderWatchlistBar() {
  if (!els.watchlistItems) return;
  if (cockpitState.watchlistIds.length === 0) {
    els.watchlistItems.innerHTML = `<span class="field-hint">${escapeHTML(t('watchlistEmpty'))}</span>`;
    return;
  }

  const frag = document.createDocumentFragment();
  for (const id of cockpitState.watchlistIds) {
    const analyzed = cockpitState.analyzedItems.find((x) => x.itemID === id);
    const vendor = VENDOR_BY_ID[id];
    const displayName =
      getLocale() === 'de' && vendor?.nameDE ? vendor.nameDE : analyzed?.name || vendor?.name;
    const label = displayName || `Item #${id}`;
    const priceInfo =
      analyzed && analyzed.minBuyout > 0
        ? formatCopperHTML(analyzed.minBuyout, { compact: true })
        : vendor
          ? formatCopperHTML(vendor.baseCost, { compact: true })
          : `#${id}`;

    const chip = document.createElement('span');
    chip.className = 'watchlist-chip';
    chip.innerHTML = `
      <button type="button" class="watchlist-chip-btn" data-watch-load="${id}" title="${escapeHTML(t('loadWatchTitle'))}">${escapeHTML(label)} · ${priceInfo}</button>
      <button type="button" class="watchlist-remove-btn" data-watch-remove="${id}" title="${escapeHTML(t('unpinTitle'))}" aria-label="${escapeHTML(t('unpinTitle'))}">×</button>
    `;
    frag.appendChild(chip);
  }
  els.watchlistItems.replaceChildren(frag);
}

function selectVendorItem(vendor) {
  if (!vendor) return;
  state.activeVendorItemId = vendor.itemID;
  state.activePresetId = null;
  state.itemName = getLocale() === 'de' && vendor.nameDE ? vendor.nameDE : vendor.name;
  state.baseCost = vendor.baseCost;
  state.vendorSell = vendor.vendorSell;
  state.maxStackSize = vendor.maxStackSize;
  state.targetPostingSize = vendor.maxStackSize;
  state.totalQuantity = vendor.maxStackSize;
  state.depositUnitCost = vendor.depositUnitCost;
  // Default suggested buyout to 1.25x base cost if no AH buyout is loaded from SavedVariables
  const scanned = cockpitState.parsedDB?.items?.find((x) => x.itemID === vendor.itemID);
  state.unitBuyoutPrice = scanned && scanned.minBuyout > 0
    ? scanned.minBuyout
    : Math.max(vendor.baseCost + 10, Math.round(vendor.baseCost * 1.25));

  els.vendorAutocomplete.classList.add('hidden');
  els.vendorSearchInput.value = `${vendor.name} (${vendor.nameDE})`;
  els.presetDesc.textContent = t('loadedFromVendorDb', { category: localizeCategory(vendor.category) });
  syncInputsFromState();
  render();
}

function applyPreset(presetId) {
  const rawPreset = SIMULATOR_PRESETS.find((p) => p.id === presetId) || SIMULATOR_PRESETS[0];
  const preset = localizePreset(rawPreset);
  Object.assign(state, rawPreset.params);
  state.activePresetId = rawPreset.id;
  state.activeVendorItemId = presetId.startsWith('rune_teleportation') ? 17031 : null;
  els.presetSelect.value = rawPreset.id;
  els.presetDesc.textContent = preset.description;
  syncInputsFromState();
  saveStateToStorage();
  render();
}

function render() {
  saveStateToStorage();
  renderVendorSourceBadge();
  updatePinActiveButton();
  const sim = calculateBatchSimulation(state);
  const { inputs, effectiveUnitCost, stackSplit, capital, profit, pricing, riskMatrix } = sim;

  // Input previews
  els.baseCostPreview.textContent = formatCopperText(inputs.baseCost);
  els.unitBuyoutPreview.textContent = formatCopperText(inputs.unitBuyoutPrice);
  els.effectiveCostPreview.textContent = t('effectiveUnitPrefix', { val: formatCopperText(effectiveUnitCost) });
  els.vendorSellPreview.textContent = formatCopperText(inputs.vendorSell);
  els.depositModePreview.textContent =
    inputs.depositMode === 'classic_formula'
      ? t('depModeAutoPreview', { sell: formatCopperText(inputs.vendorSell), dep: formatCopperText(inputs.depositUnitCost) })
      : t('depModeCustomPreview');
  els.depositUnitPreview.textContent = formatCopperText(inputs.depositUnitCost);
  if (inputs.depositMode === 'classic_formula') {
    els.depositUnitInput.value = inputs.depositUnitCost;
  }
  els.minDepositPreview.textContent = formatCopperText(inputs.minAuctionDeposit);
  els.riskPeriodsLabel.textContent = String(inputs.riskPeriods);

  // Header
  els.activeItemTitle.textContent = state.itemName || t('customItem');
  els.summaryHeadline.textContent = t('summaryHeadline', {
    qty: inputs.totalQuantity,
    auctions: stackSplit.totalAuctionsCreated,
    gross: formatCopperText(profit.grossRevenue),
    cutPct: inputs.ahCutPct,
    cut: formatCopperText(profit.ahCut),
    net: formatCopperText(profit.netPayout0),
  });

  // KPIs
  els.kpiLockedCapital.innerHTML = formatCopperHTML(capital.totalLockedCapital);
  els.kpiCapitalSub.innerHTML =
    `${t('capitalCostPrefix')} ${formatCopperHTML(capital.totalMaterialCost, { compact: true })} + ` +
    `${t('capitalDepositPrefix')} ${formatCopperHTML(capital.upfrontDeposit, { compact: true })}`;

  els.kpiNetProfit0.innerHTML = formatCopperHTML(profit.netProfit0, { showPlus: true });
  els.kpiNetProfit0.className = `kpi-value ${profit.netProfit0 >= 0 ? 'text-profit' : 'text-loss'}`;
  els.kpiProfit0Card.className = `kpi-card ${profit.netProfit0 >= 0 ? 'is-profit' : 'is-loss'}`;
  els.kpiProfit0Sub.textContent = t('profit0Sub', {
    roi: profit.roiLabel0,
    margin: profit.marginPct0.toFixed(2),
    unit: `${profit.unitNetProfit0 >= 0 ? '+' : ''}${profit.unitNetProfit0.toFixed(1)}`,
  });

  els.kpiRiskCountLabel.textContent = String(inputs.riskPeriods);
  els.kpiNetProfitR.innerHTML = formatCopperHTML(profit.netProfitR, { showPlus: true });
  els.kpiNetProfitR.className = `kpi-value ${profit.netProfitR >= 0 ? 'text-profit' : 'text-loss'}`;
  els.kpiProfitRCard.className = `kpi-card ${profit.netProfitR >= 0 ? 'is-profit' : 'is-loss'}`;
  els.kpiProfitRSub.textContent = t('profitRSub', {
    roi: profit.roiLabelR,
    lost: formatCopperText(inputs.riskPeriods * capital.upfrontDeposit),
  });

  // Break-Even & Target Strip
  const stackPrefix = t('stackLabel', { size: inputs.targetPostingSize });
  els.statBe0Unit.innerHTML = formatCopperHTML(pricing.unitBreakEven0);
  els.statBe0Stack.innerHTML = `${stackPrefix} ${formatCopperHTML(pricing.stackBreakEven0, { compact: true })}`;

  els.beRiskLabel.textContent = String(inputs.riskPeriods);
  els.statBeRUnit.innerHTML = formatCopperHTML(pricing.unitBreakEvenR);
  els.statBeRStack.innerHTML = `${stackPrefix} ${formatCopperHTML(pricing.stackBreakEvenR, { compact: true })}`;

  els.targetRoiLabel.textContent = String(inputs.targetRoiPct);
  els.targetRiskLabel.textContent = String(inputs.riskPeriods);
  els.statTargetUnit.innerHTML = formatCopperHTML(pricing.unitTargetPriceR);
  els.statTargetStack.innerHTML = `${stackPrefix} ${formatCopperHTML(pricing.stackTargetPriceR, { compact: true })}`;

  if (Number.isFinite(pricing.recoveryRatio)) {
    els.statRecoveryRatio.textContent = `${pricing.recoveryRatio.toFixed(2)}x`;
    els.statRecoveryRatio.className = `mini-stat-value ${pricing.recoveryRatio > 2 ? 'text-warn' : 'text-profit'}`;
    els.statRecoverySub.textContent = t('recoverySubOk');
  } else {
    els.statRecoveryRatio.textContent = 'N/A';
    els.statRecoveryRatio.className = 'mini-stat-value text-loss';
    els.statRecoverySub.textContent = t('recoverySubBad');
  }

  // Visual Stack Split
  els.fullStackBadge.textContent = t('fullStackUnitsBadge', {
    count: stackSplit.fullStacksCount,
    size: stackSplit.targetPostingSize,
  });
  els.fullStackMeta.innerHTML =
    `<div class="split-meta-row"><span>${t('depositPerFullStack')}</span><span>${formatCopperHTML(stackSplit.fullStackDeposit)}</span></div>` +
    `<div class="split-meta-row"><span>${t('effectiveDepositPerUnit')}</span><span>${stackSplit.fullStackUnitDeposit.toFixed(1)}c</span></div>` +
    `<div class="split-meta-row"><span>${t('subtotalDeposit')}</span><span>${formatCopperHTML(stackSplit.fullStacksCount * stackSplit.fullStackDeposit)}</span></div>`;

  if (stackSplit.remainderCount > 0) {
    els.remainderBadge.textContent = t('remainderBadgeCount', { count: stackSplit.remainderCount });
    els.remainderBadge.className = `badge ${stackSplit.hitsRemainderMinFloor ? 'badge-risk' : 'badge-arbitrage'}`;
    els.remainderMeta.innerHTML =
      `<div class="split-meta-row"><span>${t('remainderDepositLabel')}</span><span>${formatCopperHTML(stackSplit.remainderStackDeposit)}</span></div>` +
      `<div class="split-meta-row"><span>${t('effectiveDepositPerUnit')}</span><span>${stackSplit.remainderUnitDeposit.toFixed(1)}c</span></div>` +
      `<div class="split-meta-row"><span>${t('minFloorLabel', { floor: formatCopperText(stackSplit.minAuctionDeposit) })}</span><span>${stackSplit.hitsRemainderMinFloor ? t('penaltyHit') : t('optimalLabel')}</span></div>`;
  } else {
    els.remainderBadge.textContent = t('noRemainderBadge');
    els.remainderBadge.className = 'badge badge-profit';
    els.remainderMeta.innerHTML =
      `<div class="split-meta-row"><span>${t('cleanSplitLabel')}</span><span>${t('zeroRemainderWaste')}</span></div>`;
  }

  // Smart Risk Alert
  if (stackSplit.singleRemainderAlert || stackSplit.hitsRemainderMinFloor) {
    const floorPct = Math.round(
      ((stackSplit.remainderUnitDeposit - stackSplit.effectiveUnitDeposit) /
        Math.max(1, stackSplit.effectiveUnitDeposit)) *
        100,
    );
    els.remainderAlert.classList.remove('hidden');
    els.remainderAlertText.innerHTML = t('remainderWarningHtml', {
      count: stackSplit.remainderCount,
      floor: formatCopperText(stackSplit.minAuctionDeposit),
      unitDep: stackSplit.remainderUnitDeposit.toFixed(1),
      pct: floorPct,
    });
    if (stackSplit.recommendedFullStackQty > 0) {
      els.snapFullStacksBtn.style.display = 'inline-flex';
      els.snapFullStacksBtn.textContent = t('snapToFullStacks', { qty: stackSplit.recommendedFullStackQty });
    } else {
      els.snapFullStacksBtn.style.display = 'none';
    }
  } else {
    els.remainderAlert.classList.add('hidden');
  }

  // Multi-Period Risk Matrix
  els.riskMatrixBody.innerHTML = riskMatrix
    .map((row) => {
      const cls = row.netProfit >= 0 ? 'text-profit' : 'text-loss';
      const rowCls = row.isSelected ? 'row-selected' : '';
      return `
        <tr class="${rowCls}">
          <td><strong>${row.riskPeriods}x</strong> ${row.riskPeriods === 0 ? t('instantSale') : t('expiredSuffix')}</td>
          <td class="num">${formatCopperHTML(row.cumulativeDepositLost)}</td>
          <td class="num ${cls}">${formatCopperHTML(row.netProfit, { showPlus: true })}</td>
          <td class="num ${cls}">${row.roiLabel}</td>
          <td class="num ${cls}">${row.marginPct.toFixed(2)}%</td>
          <td class="num">${formatCopperHTML(row.unitBreakEven)}</td>
          <td class="num">${formatCopperHTML(row.stackBreakEven)}</td>
        </tr>
      `;
    })
    .join('');

  renderCockpit();
}

function getVerdictBadgeClass(verdict) {
  switch (verdict) {
    case 'NPC ARBITRAGE':
      return 'badge-arbitrage';
    case 'VENDOR IT!':
      return 'badge-vendor';
    case 'AH PROFIT':
      return 'badge-profit';
    case 'HIGH DEPOSIT RISK':
      return 'badge-risk';
    default:
      return 'badge-loss';
  }
}

function ensureAnalyzedItems() {
  if (!cockpitState.parsedDB) {
    cockpitState.analyzedItems = [];
    cockpitState.analysisSig = '';
    return;
  }
  const depMode = state.depositMode || 'manual';
  const sig = `${state.repDiscountPct}|${state.ahCutPct}|${state.minAuctionDeposit}|${state.durationMultiplier}|${depMode}`;
  if (cockpitState.analysisSig !== sig) {
    cockpitState.analyzedItems = analyzeMarketDatabase(cockpitState.parsedDB.items, {
      repDiscountPct: state.repDiscountPct,
      ahCutPct: state.ahCutPct,
      depositMode: depMode,
      minAuctionDeposit: state.minAuctionDeposit,
      durationMultiplier: state.durationMultiplier,
    });
    cockpitState.analysisSig = sig;
  }
}

function buildItemStatusTagsHtml(item) {
  const tags = [];
  if (item.verifiedLive) {
    tags.push(`<span class="mini-tag mini-tag-live">${t('badgeLiveVerified')}</span>`);
  } else {
    tags.push(`<span class="mini-tag mini-tag-static">${t('badgeStaticDb')}</span>`);
  }

  if (item.minBuyout > 0 && item.lastSeenTimestamp > 0) {
    const age = evaluateScanAge(item.lastSeenTimestamp);
    const cls = age.status === 'STALE' ? 'mini-tag-stale' : age.status === 'AGING' ? 'mini-tag-warn' : 'mini-tag-live';
    tags.push(`<span class="mini-tag ${cls}">${escapeHTML(localizeScanAgeBadge(age))}</span>`);
  }
  if (item.isLowLiquidity) {
    tags.push(`<span class="mini-tag mini-tag-warn">${t('lowLiquidityTag')}</span>`);
  }
  if (item.isBaitPrice) {
    tags.push(`<span class="mini-tag mini-tag-stale">${t('baitTag', { pct: item.baitDiscountPct })}</span>`);
  }
  return `<div class="row-tags">${tags.join('')}</div>`;
}

function renderCatalogTab() {
  const q = cockpitState.searchQuery.trim();
  const matches = searchVendorDatabase(q, {
    category: cockpitState.catalogCategory,
    limit: VENDOR_DATABASE.length,
  });

  const scannedById = Object.create(null);
  if (cockpitState.parsedDB) {
    for (const item of cockpitState.analyzedItems) {
      scannedById[item.itemID] = item;
    }
  }

  const enriched = matches.map((v) => {
    const ah = scannedById[v.itemID];
    const effectiveVendorBuy = calculateEffectiveUnitCost(v.baseCost, state.repDiscountPct);
    return {
      ...v,
      effectiveVendorBuy,
      verifiedLive: Boolean(ah?.verifiedLive),
      lastSeenTimestamp: ah ? ah.lastSeenTimestamp : 0,
      isLowLiquidity: ah ? ah.isLowLiquidity : false,
      isBaitPrice: ah ? ah.isBaitPrice : false,
      baitDiscountPct: ah ? ah.baitDiscountPct : 0,
      minBuyout: ah ? ah.minBuyout : 0,
      unitNetProfit0: ah ? ah.unitNetProfit0 : 0,
      roiPct0: ah ? ah.roiPct0 : 0,
      roiLabel0: ah ? ah.roiLabel0 : '—',
      depositApplicable: Boolean(ah && ah.depositApplicable),
      unitBreakEven1: ah && ah.depositApplicable ? ah.unitBreakEven1 : 0,
      verdict: ah ? ah.verdict : (v.isLimited ? 'LIMITED NPC' : 'UNLIMITED NPC'),
    };
  });

  cockpitState.lastRenderedRows = enriched;
  const totalPages = Math.max(1, Math.ceil(enriched.length / PAGE_SIZE));
  if (cockpitState.currentPage > totalPages) cockpitState.currentPage = totalPages;
  const startIdx = (cockpitState.currentPage - 1) * PAGE_SIZE;
  const pageRows = enriched.slice(startIdx, startIdx + PAGE_SIZE);

  if (pageRows.length === 0) {
    els.cockpitPagination.classList.add('hidden');
    els.cockpitTableBody.innerHTML =
      `<tr><td colspan="9" class="empty-state">${escapeHTML(t('emptyCatalog'))}</td></tr>`;
    return;
  }

  const frag = document.createDocumentFragment();
  const isDE = getLocale() === 'de';
  for (const item of pageRows) {
    const tr = document.createElement('tr');
    const supplyTag = item.isLimited ? t('limitedTag') : t('unlimitedTag');
    const badgeCls = item.minBuyout > 0
      ? getVerdictBadgeClass(item.verdict)
      : (item.isLimited ? 'badge-risk' : 'badge-profit');
    const profitHtml = item.minBuyout > 0
      ? formatCopperHTML(item.unitNetProfit0, { showPlus: true })
      : '—';
    const isPinned = cockpitState.watchlistIds.includes(item.itemID);
    const primaryName = isDE ? item.nameDE : item.name;
    const secondaryName = isDE ? item.name : item.nameDE;

    tr.innerHTML = `
      <td>
        <strong>${escapeHTML(primaryName)}</strong>
        <div class="field-hint">${escapeHTML(secondaryName)} · #${item.itemID} · Stack ${item.maxStackSize}${item.vendorBatchSize > 1 ? t('npcBatchTag', { size: item.vendorBatchSize }) : ''}</div>
        <div class="field-hint">${supplyTag}: ${escapeHTML(item.vendors)}</div>
        ${buildItemStatusTagsHtml(item)}
      </td>
      <td class="num">${formatCopperHTML(item.effectiveVendorBuy)}</td>
      <td class="num">${formatCopperHTML(item.vendorSell)}</td>
      <td class="num">${item.minBuyout > 0 ? formatCopperHTML(item.minBuyout) : '—'}</td>
      <td class="num ${item.unitNetProfit0 >= 0 ? 'text-profit' : 'text-loss'}">${profitHtml}</td>
      <td class="num">${escapeHTML(item.roiLabel0)}</td>
      <td class="num">${item.unitBreakEven1 > 0 ? formatCopperHTML(item.unitBreakEven1) : '—'}</td>
      <td><span class="badge ${badgeCls}">${escapeHTML(localizeVerdict(item.verdict))}</span></td>
      <td>
        <div class="action-cell">
          <button type="button" class="pin-btn ${isPinned ? 'pinned' : ''}" data-pin-id="${item.itemID}" title="${escapeHTML(t('pinTitle'))}">${isPinned ? '★' : '☆'}</button>
          <button type="button" class="btn btn-sm simulate-vendor-btn" data-item-id="${item.itemID}">
            ${escapeHTML(t('simulateBtn'))}
          </button>
        </div>
      </td>
    `;
    frag.appendChild(tr);
  }
  els.cockpitTableBody.replaceChildren(frag);

  if (enriched.length > PAGE_SIZE) {
    els.cockpitPagination.classList.remove('hidden');
    const endIdx = Math.min(enriched.length, startIdx + pageRows.length);
    els.paginationInfo.textContent = t('paginationCatalog', {
      start: startIdx + 1,
      end: endIdx,
      total: enriched.length,
      page: cockpitState.currentPage,
      pages: totalPages,
    });
    els.prevPageBtn.disabled = cockpitState.currentPage <= 1;
    els.nextPageBtn.disabled = cockpitState.currentPage >= totalPages;
  } else {
    els.cockpitPagination.classList.add('hidden');
  }
}

function renderCockpit() {
  els.countCatalog.textContent = String(VENDOR_DATABASE.length);
  renderWatchlistBar();

  if (!cockpitState.parsedDB) {
    els.countArbitrage.textContent = '0';
    els.countShuffle.textContent = '0';
    els.countExplorer.textContent = '0';
    if (cockpitState.activeTab === 'catalog') {
      renderCatalogTab();
      return;
    }
    cockpitState.lastRenderedRows = [];
    els.cockpitPagination.classList.add('hidden');
    els.cockpitTableBody.innerHTML =
      `<tr><td colspan="9" class="empty-state">${t('emptyNoDb')}</td></tr>`;
    return;
  }

  ensureAnalyzedItems();
  renderWatchlistBar();
  const analyzed = cockpitState.analyzedItems;
  const arbitrageItems = analyzed.filter((x) => x.isNpcArbitrage);
  const shuffleItems = analyzed.filter((x) => x.isVendorShuffle);

  els.countArbitrage.textContent = String(arbitrageItems.length);
  els.countShuffle.textContent = String(shuffleItems.length);
  els.countExplorer.textContent = String(analyzed.length);

  if (cockpitState.activeTab === 'catalog') {
    renderCatalogTab();
    return;
  }

  let rows = analyzed;
  if (cockpitState.activeTab === 'arbitrage') rows = arbitrageItems;
  else if (cockpitState.activeTab === 'shuffle') rows = shuffleItems;

  if (cockpitState.catalogCategory !== 'ALL') {
    rows = rows.filter((r) => r.category === cockpitState.catalogCategory);
  }

  const q = cockpitState.searchQuery.trim().toLowerCase();
  if (q) {
    rows = rows.filter(
      (r) =>
        r.name.toLowerCase().includes(q) ||
        (r.nameDE && r.nameDE.toLowerCase().includes(q)) ||
        (r.vendors && r.vendors.toLowerCase().includes(q)) ||
        String(r.itemID).includes(q),
    );
  }

  const { sortKey, sortDir } = cockpitState;
  const dir = sortDir === 'asc' ? 1 : -1;
  rows = [...rows].sort((a, b) => {
    const va = a[sortKey];
    const vb = b[sortKey];
    if (typeof va === 'string') return va.localeCompare(vb) * dir;
    return ((Number(va) || 0) - (Number(vb) || 0)) * dir;
  });

  cockpitState.lastRenderedRows = rows;

  if (rows.length === 0) {
    els.cockpitPagination.classList.add('hidden');
    els.cockpitTableBody.innerHTML =
      `<tr><td colspan="9" class="empty-state">${escapeHTML(t('emptyView'))}</td></tr>`;
    return;
  }

  const totalPages = Math.max(1, Math.ceil(rows.length / PAGE_SIZE));
  if (cockpitState.currentPage > totalPages) cockpitState.currentPage = totalPages;
  const startIdx = (cockpitState.currentPage - 1) * PAGE_SIZE;
  const pageRows = rows.slice(startIdx, startIdx + PAGE_SIZE);

  const frag = document.createDocumentFragment();
  const isDE = getLocale() === 'de';
  for (let i = 0; i < pageRows.length; i += 1) {
    const item = pageRows[i];
    const displayProfit = item.isVendorShuffle ? item.vendorShuffleUnitProfit : item.unitNetProfit0;
    const profitCls = displayProfit >= 0 ? 'text-profit' : 'text-loss';
    const costDisplay =
      item.vendorBuy > 0
        ? formatCopperHTML(item.effectiveVendorBuy)
        : `<span class="field-hint">${formatCopperHTML(item.vendorSell)} ${t('floorTag')}</span>`;
    const roiDisplay = item.isVendorShuffle
      ? `<span class="text-profit">${t('instantLabel')}</span>`
      : `<span class="${item.roiPct0 >= 0 ? 'text-profit' : 'text-loss'}">${escapeHTML(item.roiLabel0)}</span>`;

    const vendorLine = item.vendors
      ? `<div class="field-hint">${item.isLimited ? t('limitedTag') : t('unlimitedTag')}: ${escapeHTML(item.vendors)}</div>`
      : '';
    const isPinned = cockpitState.watchlistIds.includes(item.itemID);
    const displayName = isDE && item.nameDE ? item.nameDE : item.name;

    const tr = document.createElement('tr');
    tr.innerHTML = `
      <td>
        <strong>${escapeHTML(displayName)}</strong>
        <div class="field-hint">#${item.itemID} · Stack ${item.maxStackSize}${item.isLimited ? ` · ${t('limitedTag')}` : ''}</div>
        ${vendorLine}
        ${buildItemStatusTagsHtml(item)}
      </td>
      <td class="num">${costDisplay}</td>
      <td class="num">${formatCopperHTML(item.vendorSell)}</td>
      <td class="num">${item.minBuyout > 0 ? formatCopperHTML(item.minBuyout) : '—'}</td>
      <td class="num ${profitCls}">${formatCopperHTML(displayProfit, { showPlus: true })}</td>
      <td class="num">${roiDisplay}</td>
      <td class="num">${item.depositApplicable ? formatCopperHTML(item.unitBreakEven1) : '—'}</td>
      <td><span class="badge ${getVerdictBadgeClass(item.verdict)}">${escapeHTML(localizeVerdict(item.verdict))}</span></td>
      <td>
        <div class="action-cell">
          <button type="button" class="pin-btn ${isPinned ? 'pinned' : ''}" data-pin-id="${item.itemID}" title="${escapeHTML(t('pinTitle'))}">${isPinned ? '★' : '☆'}</button>
          <button type="button" class="btn btn-sm simulate-item-btn" data-item-id="${item.itemID}">
            ${escapeHTML(t('simulateBtn'))}
          </button>
        </div>
      </td>
    `;
    frag.appendChild(tr);
  }

  els.cockpitTableBody.replaceChildren(frag);

  if (rows.length > PAGE_SIZE) {
    els.cockpitPagination.classList.remove('hidden');
    const endIdx = Math.min(rows.length, startIdx + pageRows.length);
    els.paginationInfo.textContent = t('paginationItems', {
      start: startIdx + 1,
      end: endIdx,
      total: rows.length,
      page: cockpitState.currentPage,
      pages: totalPages,
    });
    els.prevPageBtn.disabled = cockpitState.currentPage <= 1;
    els.nextPageBtn.disabled = cockpitState.currentPage >= totalPages;
  } else {
    els.cockpitPagination.classList.add('hidden');
  }
}

function exportCurrentCockpitCsv() {
  const rows = cockpitState.lastRenderedRows || [];
  if (rows.length === 0) return;

  const headers = [
    'itemID',
    'name',
    'nameDE',
    'vendorBuy',
    'vendorSell',
    'minBuyout',
    'unitNetProfit0',
    'roiPct0',
    'unitBreakEven1',
    'verdict',
    'vendors',
  ];

  const csvRows = [];
  for (const row of rows) {
    const vendorNames = Array.isArray(row.vendors)
      ? row.vendors.map((v) => `${v.npc} (${v.zone})`).join(' | ')
      : String(row.vendors ?? '');
    csvRows.push([
      row.itemID ?? '',
      row.name ?? '',
      row.nameDE ?? '',
      row.vendorBuy ?? row.baseCost ?? '',
      row.vendorSell ?? '',
      row.minBuyout ?? '',
      row.unitNetProfit0 ?? '',
      row.roiPct0 != null ? Number(row.roiPct0).toFixed(2) : '',
      row.unitBreakEven1 ?? '',
      row.verdict ?? '',
      vendorNames,
    ]);
  }

  // Quoted cells, a leading apostrophe on formula lead-ins and a UTF-8 BOM (see js/csvExport.js).
  const blob = new Blob([buildCsvText(headers, csvRows)], { type: 'text/csv;charset=utf-8;' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = `forever-ah-profit-${cockpitState.activeTab || 'cockpit'}.csv`;
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
  URL.revokeObjectURL(url);
}

function loadLuaText(luaText, sourceLabel) {
  try {
    const parsed = parseSavedVariablesLua(luaText);
    cockpitState.parsedDB = parsed;
    cockpitState.lastSourceLabel = sourceLabel;
    cockpitState.analysisSig = '';
    cockpitState.currentPage = 1;

    if (parsed.config) {
      if ([0, 10, 15, 20].includes(Number(parsed.config.repDiscountPct))) {
        state.repDiscountPct = Number(parsed.config.repDiscountPct);
      }
      if ([5, 15].includes(Number(parsed.config.ahCutPct))) {
        state.ahCutPct = Number(parsed.config.ahCutPct);
      }
      if (Number.isFinite(Number(parsed.config.minAuctionDeposit)) && Number(parsed.config.minAuctionDeposit) >= 0) {
        state.minAuctionDeposit = Math.trunc(Number(parsed.config.minAuctionDeposit));
      }
      if (parsed.config.depositMode === 'manual' || parsed.config.depositMode === 'classic_formula') {
        state.depositMode = parsed.config.depositMode;
      }
      syncInputsFromState();
      render();
    }

    const realm = parsed.meta.realm || 'Local Export';
    const scanned = parsed.meta.totalAuctionsScanned
      ? ` · ${t('auctionsLabel', { count: Number(parsed.meta.totalAuctionsScanned).toLocaleString() })}`
      : '';
    els.dbMetaBadge.textContent = `${realm} (${parsed.items.length} items${scanned})`;
    els.dbMetaBadge.className = 'pill pill-emerald';
    const skippedKeys = Array.isArray(parsed.skippedKeys) ? parsed.skippedKeys : [];
    const skippedNote = skippedKeys.length
      ? ` ${t('skippedKeysNote', {
          count: skippedKeys.length,
          keys: skippedKeys.slice(0, 5).join(', ') + (skippedKeys.length > 5 ? '…' : ''),
        })}`
      : '';
    els.parseStatus.textContent = `${t('loadedItemsStatus', { count: parsed.items.length, source: sourceLabel })}${skippedNote}`;
    els.parseErrorBanner.classList.add('hidden');
    els.parseErrorBanner.textContent = '';
    renderCockpit();
  } catch (err) {
    els.parseStatus.textContent = '';
    els.parseErrorBanner.textContent = t('parseErrorPrefix', { source: sourceLabel, msg: err.message });
    els.parseErrorBanner.classList.remove('hidden');
  }
}

function populatePresetDropdown() {
  const prevVal = state.activePresetId || els.presetSelect.value || SIMULATOR_PRESETS[0].id;
  els.presetSelect.replaceChildren();
  for (const rawPreset of SIMULATOR_PRESETS) {
    const p = localizePreset(rawPreset);
    const opt = document.createElement('option');
    opt.value = p.id;
    opt.textContent = p.label;
    els.presetSelect.appendChild(opt);
  }
  els.presetSelect.value = prevVal;
}

function applyTranslationsToDOM() {
  const loc = getLocale();
  document.documentElement.lang = loc;
  setSegmentedActive(els.langSwitchGroup, 'lang', loc);

  const matched = findMatchedVendorItem();
  if (matched) {
    state.itemName = loc === 'de' && matched.nameDE ? matched.nameDE : matched.name;
    els.itemNameInput.value = state.itemName;
  }

  document.querySelectorAll('[data-i18n]').forEach((el) => {
    el.textContent = t(el.dataset.i18n);
  });
  document.querySelectorAll('[data-i18n-placeholder]').forEach((el) => {
    el.placeholder = t(el.dataset.i18nPlaceholder);
  });
  document.querySelectorAll('[data-i18n-title]').forEach((el) => {
    el.title = t(el.dataset.i18nTitle);
  });

  populatePresetDropdown();
  if (state.activePresetId) {
    const rawPreset = SIMULATOR_PRESETS.find((p) => p.id === state.activePresetId);
    if (rawPreset) els.presetDesc.textContent = localizePreset(rawPreset).description;
  }

  if (cockpitState.parsedDB) {
    const parsed = cockpitState.parsedDB;
    const realm = parsed.meta.realm || 'Local Export';
    const scanned = parsed.meta.totalAuctionsScanned
      ? ` · ${t('auctionsLabel', { count: Number(parsed.meta.totalAuctionsScanned).toLocaleString() })}`
      : '';
    els.dbMetaBadge.textContent = `${realm} (${parsed.items.length} items${scanned})`;
    els.parseStatus.textContent = t('loadedItemsStatus', {
      count: parsed.items.length,
      source: cockpitState.lastSourceLabel || 'SavedVariables',
    });
  }
}

function initEvents() {
  els.exportCsvBtn?.addEventListener('click', exportCurrentCockpitCsv);

  els.langSwitchGroup.addEventListener('click', (e) => {
    const btn = e.target.closest('.seg-btn');
    if (!btn || !btn.dataset.lang) return;
    setLocale(btn.dataset.lang);
    applyTranslationsToDOM();
    render();
  });

  populatePresetDropdown();

  els.presetSelect.addEventListener('change', (e) => applyPreset(e.target.value));

  /**
   * Binds a numeric input to a state field, clamping to the same bounds the engine uses and writing the
   * clamped value back so the field never shows a number the engine quietly replaces.
   * An empty field is left alone while the user is retyping; the state keeps the clamped value.
   */
  const bindNum = (el, key, min = 0, onUpdate = null, max = MAX_COPPER) => {
    el.addEventListener('input', () => {
      const clamped = toSafeInt(el.value, { min, max, fallback: min });
      state[key] = clamped;
      if (el.value.trim() !== '' && String(clamped) !== el.value.trim()) {
        el.value = String(clamped);
      }
      if (key === 'maxStackSize' && state.targetPostingSize > state.maxStackSize) {
        state.targetPostingSize = state.maxStackSize;
        els.postingSizeInput.value = state.targetPostingSize;
      }
      if (key === 'targetPostingSize' && state.targetPostingSize > state.maxStackSize) {
        state.targetPostingSize = state.maxStackSize;
        el.value = state.targetPostingSize;
      }
      if (onUpdate) onUpdate();
      render();
    });
  };

  const bindGscGroup = (gEl, sEl, cEl, copperInputEl, stateKey) => {
    const syncFromGsc = () => {
      const total = gscToCopper(gEl.value, sEl.value, cEl.value);
      state[stateKey] = total;
      copperInputEl.value = total;
      render();
    };
    gEl.addEventListener('input', syncFromGsc);
    sEl.addEventListener('input', syncFromGsc);
    cEl.addEventListener('input', syncFromGsc);
  };

  els.itemNameInput.addEventListener('input', () => {
    state.itemName = els.itemNameInput.value;
    render();
  });

  bindNum(els.baseCostInput, 'baseCost', 0, () =>
    syncGscInputs(state.baseCost, els.baseCostG, els.baseCostS, els.baseCostC),
  );
  bindGscGroup(els.baseCostG, els.baseCostS, els.baseCostC, els.baseCostInput, 'baseCost');

  bindNum(els.unitBuyoutInput, 'unitBuyoutPrice', 0, () =>
    syncGscInputs(state.unitBuyoutPrice, els.buyoutG, els.buyoutS, els.buyoutC),
  );
  bindGscGroup(els.buyoutG, els.buyoutS, els.buyoutC, els.unitBuyoutInput, 'unitBuyoutPrice');

  bindNum(els.totalQtyInput, 'totalQuantity', 1, null, MAX_QUANTITY);
  bindNum(els.maxStackInput, 'maxStackSize', 1, null, MAX_QUANTITY);
  bindNum(els.postingSizeInput, 'targetPostingSize', 1, null, MAX_QUANTITY);
  bindNum(els.vendorSellInput, 'vendorSell', 0, () => {
    if (state.depositMode === 'classic_formula') {
      state.depositUnitCost = deriveClassicDepositUnitCost(state.vendorSell);
      els.depositUnitInput.value = state.depositUnitCost;
    }
  });
  bindNum(els.depositUnitInput, 'depositUnitCost', 0);
  bindNum(els.minDepositInput, 'minAuctionDeposit', 0);
  bindNum(els.targetRoiInput, 'targetRoiPct', 0, null, MAX_ROI_PCT);
  bindNum(els.riskPeriodsInput, 'riskPeriods', 0, null, Math.min(RISK_PERIODS_MAX, MAX_RISK_PERIODS));

  els.depositModeGroup.addEventListener('click', (e) => {
    const btn = e.target.closest('.seg-btn');
    if (!btn) return;
    state.depositMode = btn.dataset.mode === 'classic_formula' ? 'classic_formula' : 'manual';
    if (state.depositMode === 'classic_formula') {
      state.depositUnitCost = deriveClassicDepositUnitCost(state.vendorSell ?? 0);
    }
    setSegmentedActive(els.depositModeGroup, 'mode', state.depositMode);
    els.depositUnitInput.readOnly = state.depositMode === 'classic_formula';
    els.depositUnitInput.value = state.depositUnitCost;
    render();
  });

  els.pinActiveItemBtn.addEventListener('click', () => {
    const matched = findMatchedVendorItem();
    const id = state.activeVendorItemId || (matched ? matched.itemID : null);
    if (id) toggleWatchlistItem(id);
  });

  els.watchlistItems.addEventListener('click', (e) => {
    const removeBtn = e.target.closest('[data-watch-remove]');
    if (removeBtn) {
      toggleWatchlistItem(Number(removeBtn.dataset.watchRemove));
      return;
    }
    const loadBtn = e.target.closest('[data-watch-load]');
    if (!loadBtn) return;
    const id = Number(loadBtn.dataset.watchLoad);
    const scanned = cockpitState.parsedDB?.items?.find((x) => x.itemID === id);
    const vendor = VENDOR_BY_ID[id];
    if (scanned) {
      state.activeVendorItemId = scanned.vendorBuy > 0 ? scanned.itemID : null;
      state.itemName = scanned.name;
      state.baseCost = scanned.vendorBuy > 0 ? scanned.vendorBuy : scanned.vendorSell;
      state.vendorSell = scanned.vendorSell;
      state.unitBuyoutPrice = scanned.minBuyout;
      state.maxStackSize = scanned.maxStackSize;
      state.targetPostingSize = scanned.maxStackSize;
      state.totalQuantity = scanned.maxStackSize;
      state.depositUnitCost = scanned.depositUnitCost;
      syncInputsFromState();
      render();
      scrollToTop();
    } else if (vendor) {
      selectVendorItem(vendor);
      scrollToTop();
    }
  });

  els.repDiscountGroup.addEventListener('click', (e) => {
    const btn = e.target.closest('.seg-btn');
    if (!btn) return;
    state.repDiscountPct = Number(btn.dataset.rep);
    setSegmentedActive(els.repDiscountGroup, 'rep', state.repDiscountPct);
    render();
  });

  els.ahCutGroup.addEventListener('click', (e) => {
    const btn = e.target.closest('.seg-btn');
    if (!btn) return;
    state.ahCutPct = Number(btn.dataset.cut);
    setSegmentedActive(els.ahCutGroup, 'cut', state.ahCutPct);
    render();
  });

  els.durationGroup.addEventListener('click', (e) => {
    const btn = e.target.closest('.seg-btn');
    if (!btn) return;
    state.durationMultiplier = Number(btn.dataset.dur);
    setSegmentedActive(els.durationGroup, 'dur', state.durationMultiplier);
    render();
  });

  els.snapFullStacksBtn.addEventListener('click', () => {
    const fullQty = Math.floor(state.totalQuantity / state.targetPostingSize) * state.targetPostingSize;
    if (fullQty > 0) {
      state.totalQuantity = fullQty;
      els.totalQtyInput.value = fullQty;
      render();
    }
  });

  els.test61Btn.addEventListener('click', () => applyPreset('rune_teleportation_61'));
  els.reset62Btn.addEventListener('click', () => applyPreset('rune_teleportation'));

  // SavedVariables.lua FileReader & Drag-and-Drop
  const chooseLuaFile = () => {
    // Clearing the value lets the same file fire `change` again when it is picked twice.
    els.luaFileInput.value = '';
    els.luaFileInput.click();
  };

  const readFile = (file) => {
    if (!file) return;

    if (file.size > MAX_FILE_BYTES) {
      els.parseStatus.textContent = '';
      els.parseErrorBanner.textContent = t('fileTooLarge', {
        name: file.name,
        limitMb: Math.round(MAX_FILE_BYTES / (1024 * 1024)),
      });
      els.parseErrorBanner.classList.remove('hidden');
      return;
    }

    const reader = new FileReader();
    reader.onload = (ev) => {
      const luaText = String(ev.target?.result || '');
      // Parsing is synchronous, so the status has to be in the DOM and painted before the work starts.
      els.parseStatus.textContent = t('parsingStatus', { name: file.name });
      els.parseErrorBanner.classList.add('hidden');
      let started = false;
      const runParse = () => {
        if (started) return;
        started = true;
        loadLuaText(luaText, file.name);
      };
      // Two frames give the browser time to paint the status; the timeout is the fallback for a
      // background/hidden tab, where requestAnimationFrame does not fire at all.
      if (typeof window.requestAnimationFrame === 'function') {
        window.requestAnimationFrame(() => window.setTimeout(runParse, 0));
      }
      window.setTimeout(runParse, 50);
    };
    reader.onerror = () => {
      els.parseStatus.textContent = '';
      els.parseErrorBanner.textContent = t('readErrorPrefix', { name: file.name });
      els.parseErrorBanner.classList.remove('hidden');
    };
    reader.readAsText(file);
  };

  els.luaFileInput.addEventListener('change', (e) => readFile(e.target.files?.[0]));
  els.chooseFileBtn.addEventListener('click', chooseLuaFile);
  els.loadDemoDataBtn.addEventListener('click', () =>
    loadLuaText(DEMO_SAVED_VARIABLES_LUA, 'WoW: Forever Demo Data'),
  );

  // The dropzone is focusable, so a keyboard-only user must be able to open the picker from it.
  // Enter/Space on the buttons inside the dropzone stays with those buttons.
  els.luaDropzone.addEventListener('keydown', (e) => {
    if (e.target !== els.luaDropzone) return;
    if (e.key !== 'Enter' && e.key !== ' ' && e.key !== 'Spacebar') return;
    e.preventDefault();
    chooseLuaFile();
  });

  els.luaDropzone.addEventListener('dragover', (e) => {
    e.preventDefault();
    els.luaDropzone.classList.add('drag-over');
  });
  els.luaDropzone.addEventListener('dragleave', () => {
    els.luaDropzone.classList.remove('drag-over');
  });
  els.luaDropzone.addEventListener('drop', (e) => {
    e.preventDefault();
    els.luaDropzone.classList.remove('drag-over');
    readFile(e.dataTransfer?.files?.[0]);
  });

  // Cockpit tabs, debounced search, pagination, sorting, and row "Simulate" action
  els.cockpitTabs.addEventListener('click', (e) => {
    const btn = e.target.closest('.tab-btn');
    if (!btn) return;
    cockpitState.activeTab = btn.dataset.tab;
    cockpitState.currentPage = 1;
    for (const tabBtn of els.cockpitTabs.querySelectorAll('.tab-btn')) {
      tabBtn.classList.toggle('active', tabBtn === btn);
    }
    renderCockpit();
  });

  let searchTimer = null;
  els.marketSearchInput.addEventListener('input', () => {
    if (searchTimer) clearTimeout(searchTimer);
    searchTimer = setTimeout(() => {
      cockpitState.searchQuery = els.marketSearchInput.value;
      cockpitState.currentPage = 1;
      renderCockpit();
    }, 75);
  });

  els.prevPageBtn.addEventListener('click', () => {
    if (cockpitState.currentPage > 1) {
      cockpitState.currentPage -= 1;
      renderCockpit();
    }
  });
  els.nextPageBtn.addEventListener('click', () => {
    cockpitState.currentPage += 1;
    renderCockpit();
  });

  const sortHeaders = [...document.querySelectorAll('th.sortable')];

  /** Mirrors the active sort into `aria-sort` so screen readers announce the state. */
  const syncSortHeaders = () => {
    for (const th of sortHeaders) {
      if (th.dataset.sort !== cockpitState.sortKey) {
        th.setAttribute('aria-sort', 'none');
        continue;
      }
      th.setAttribute('aria-sort', cockpitState.sortDir === 'asc' ? 'ascending' : 'descending');
    }
  };
  syncSortHeaders();

  for (const th of sortHeaders) {
    // The <button> inside the header triggers this through bubbling, so mouse and keyboard both work.
    th.addEventListener('click', () => {
      const key = th.dataset.sort;
      if (cockpitState.sortKey === key) {
        cockpitState.sortDir = cockpitState.sortDir === 'desc' ? 'asc' : 'desc';
      } else {
        cockpitState.sortKey = key;
        cockpitState.sortDir = key === 'name' ? 'asc' : 'desc';
      }
      cockpitState.currentPage = 1;
      syncSortHeaders();
      renderCockpit();
    });
  }

  els.cockpitTableBody.addEventListener('click', (e) => {
    const pinBtn = e.target.closest('.pin-btn');
    if (pinBtn) {
      toggleWatchlistItem(Number(pinBtn.dataset.pinId));
      return;
    }

    const vendorBtn = e.target.closest('.simulate-vendor-btn');
    if (vendorBtn) {
      const vItem = VENDOR_BY_ID[Number(vendorBtn.dataset.itemId)];
      if (vItem) {
        selectVendorItem(vItem);
        scrollToTop();
      }
      return;
    }

    const btn = e.target.closest('.simulate-item-btn');
    if (!btn || !cockpitState.parsedDB) return;
    const itemID = Number(btn.dataset.itemId);
    const item = cockpitState.parsedDB.items.find((x) => x.itemID === itemID);
    if (!item) return;

    state.activeVendorItemId = item.vendorBuy > 0 ? item.itemID : null;
    state.itemName = item.name;
    state.baseCost = item.vendorBuy > 0 ? item.vendorBuy : item.vendorSell;
    state.vendorSell = item.vendorSell;
    state.unitBuyoutPrice = item.minBuyout;
    state.maxStackSize = item.maxStackSize;
    state.targetPostingSize = item.maxStackSize;
    state.totalQuantity = item.maxStackSize;
    state.depositUnitCost = item.depositUnitCost;
    syncInputsFromState();
    render();
    scrollToTop();
  });

  // Quick-search NPC vendor autocomplete + keyboard ergonomics (/, ArrowDown, ArrowUp, Enter, Escape)
  const updateAutocompleteHighlight = () => {
    const options = els.vendorAutocomplete.querySelectorAll('.vendor-option[data-item-id]');
    options.forEach((opt, idx) => {
      opt.classList.toggle('highlighted', idx === cockpitState.highlightedAutocompleteIdx);
    });
  };

  const renderVendorDropdown = () => {
    const q = els.vendorSearchInput.value.trim();
    cockpitState.highlightedAutocompleteIdx = -1;
    if (!q) {
      els.vendorAutocomplete.classList.add('hidden');
      els.vendorAutocomplete.innerHTML = '';
      return;
    }
    const hits = searchVendorDatabase(q, { limit: 12 });
    if (hits.length === 0) {
      els.vendorAutocomplete.classList.remove('hidden');
      els.vendorAutocomplete.innerHTML =
        `<div class="vendor-option"><span>${escapeHTML(t('noMatchingVendorAutocomplete'))}</span></div>`;
      return;
    }

    const frag = document.createDocumentFragment();
    hits.forEach((v, idx) => {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = idx === 0 ? 'vendor-option highlighted' : 'vendor-option';
      btn.dataset.itemId = String(v.itemID);
      const isDE = getLocale() === 'de';
      const primary = isDE ? v.nameDE : v.name;
      const secondary = isDE ? v.name : v.nameDE;
      btn.innerHTML = `
        <div>
          <strong>${escapeHTML(primary)}</strong> <span class="field-hint">(${escapeHTML(secondary)})</span>
          <div class="vendor-option-sub">${v.isLimited ? t('limitedTag') : t('unlimitedTag')} · ${escapeHTML(v.vendors)}</div>
        </div>
        <div class="num">${formatCopperHTML(v.baseCost)}</div>
      `;
      frag.appendChild(btn);
    });
    cockpitState.highlightedAutocompleteIdx = 0;
    els.vendorAutocomplete.replaceChildren(frag);
    els.vendorAutocomplete.classList.remove('hidden');
  };

  els.vendorSearchInput.addEventListener('input', renderVendorDropdown);
  els.vendorSearchInput.addEventListener('focus', () => {
    if (els.vendorSearchInput.value.trim()) renderVendorDropdown();
  });
  els.vendorSearchInput.addEventListener('keydown', (e) => {
    const options = els.vendorAutocomplete.querySelectorAll('.vendor-option[data-item-id]');
    if (e.key === 'Escape') {
      els.vendorAutocomplete.classList.add('hidden');
      return;
    }
    if (options.length === 0 || els.vendorAutocomplete.classList.contains('hidden')) return;

    if (e.key === 'ArrowDown') {
      e.preventDefault();
      cockpitState.highlightedAutocompleteIdx = (cockpitState.highlightedAutocompleteIdx + 1) % options.length;
      updateAutocompleteHighlight();
    } else if (e.key === 'ArrowUp') {
      e.preventDefault();
      cockpitState.highlightedAutocompleteIdx =
        cockpitState.highlightedAutocompleteIdx <= 0
          ? options.length - 1
          : cockpitState.highlightedAutocompleteIdx - 1;
      updateAutocompleteHighlight();
    } else if (e.key === 'Enter') {
      e.preventDefault();
      const target = options[Math.max(0, cockpitState.highlightedAutocompleteIdx)] || options[0];
      if (target?.dataset?.itemId) {
        selectVendorItem(VENDOR_BY_ID[Number(target.dataset.itemId)]);
      }
    }
  });
  els.vendorAutocomplete.addEventListener('click', (e) => {
    const opt = e.target.closest('.vendor-option');
    if (!opt || !opt.dataset.itemId) return;
    selectVendorItem(VENDOR_BY_ID[Number(opt.dataset.itemId)]);
  });
  document.addEventListener('keydown', (e) => {
    if (e.key !== '/') return;
    const tag = document.activeElement?.tagName;
    if (tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT') return;
    e.preventDefault();
    els.vendorSearchInput.focus();
    els.vendorSearchInput.select();
  });
  document.addEventListener('click', (e) => {
    if (!e.target.closest('.vendor-search-wrap')) {
      els.vendorAutocomplete.classList.add('hidden');
    }
  });

  els.catalogCategorySelect.addEventListener('change', () => {
    cockpitState.catalogCategory = els.catalogCategorySelect.value;
    cockpitState.currentPage = 1;
    renderCockpit();
  });
}

initEvents();
applyTranslationsToDOM();
if (loadStateFromStorage()) {
  els.presetDesc.textContent = t('restoredSessionDesc');
  syncInputsFromState();
  render();
} else {
  applyPreset('rune_teleportation');
}
