/**
 * Extensible Internationalization (i18n) Registry for WoW: Forever AH Profit.
 * Supports German ('de') and English ('en') out of the box, with registerLocale()
 * for adding any further language at runtime with automatic English fallback.
 */

const LANG_STORAGE_KEY = 'forever_ah_profit_lang_v1';

export const LOCALES = {
  en: {
    // Header & Trust Badges
    brandTitleSuffix: 'AH Profit & Deposit Risk Suite',
    brandSubtitle: 'Integer-copper precision, stack-split deposit risk modeling, and break-even pricing.',
    pillLocalPrivacy: '100% Local & Zero-Telemetry',
    pillIntegerEngine: 'Integer-Copper Engine',
    pillTosCompliant: 'Blizzard ToS Compliant',

    // Simulator Inputs
    simParamsTitle: 'Batch & Risk Parameters',
    simParamsSubtitle: 'All copper values calculate in < 1ms locally',
    vendorSearchLabel: 'Quick-Fill EN/DE NPC Vendor Catalog (Press / to search, ↑/↓/Enter)',
    vendorSearchPlaceholder: 'Search EN/DE (e.g. Teleportationsrune, Free Action, Crystal Vial)...',
    presetLabel: 'Scenario Preset',
    itemNameLabel: 'Item Name',
    baseCostLabel: 'Base Cost (c)',
    unitBuyoutLabel: 'AH Unit Buyout (c)',
    repDiscountLabel: 'Faction Reputation Discount',
    rep0: '0% Neutral',
    rep10: '10% Honored',
    rep15: '15% Revered',
    rep20: '20% Exalted',
    totalQtyLabel: 'Total Quantity',
    maxStackLabel: 'Max Stack Size',
    targetStackLabel: 'Target Stack Size',
    depositModeLabel: 'Deposit Calculation Mode',
    depModeManual: 'Manual / Server Rule',
    depModeClassic: 'Classic Formula (15% VendorSell)',
    vendorSellLabel: 'Vendor Sell (c)',
    depositUnitLabel: 'Deposit / Unit (c)',
    minDepositLabel: 'Min Slot Deposit (c)',
    targetRoiLabelInput: 'Target ROI (%)',
    ahCutLabel: 'Auction House Cut',
    ahCut5: '5% Faction',
    ahCut15: '15% Neutral',
    durationLabel: 'Duration Multiplier',
    dur1: '12h (1x)',
    dur2: '24h (2x)',
    dur4: '48h (4x)',
    riskPeriodsLabelPrefix: 'Risk Periods — Expirations Before Sale',

    // Simulator Live Analytics
    telemetryTitlePrefix: 'Financial & Risk Telemetry —',
    pinItemTitle: 'Pin current item to Watchlist',
    pinItem: '☆ Pin Item',
    pinnedItem: '★ Pinned',
    test61Btn: 'Test 61x Remainder Floor Trap',
    reset62Btn: 'Reset 62x Benchmark',
    kpiCapitalTitle: 'Capital Breakdown',
    kpiProfit0Title: 'Net Profit (0 Expirations)',
    kpiProfitRTitlePrefix: 'Net Profit (',
    kpiProfitRTitleSuffix: 'x Expiration Risk)',
    statBe0Title: 'Break-Even Unit (0x Risk)',
    statBeRTitlePrefix: 'Break-Even Unit (',
    statBeRTitleSuffix: 'x Risk)',
    statTargetTitlePrefix: 'Target ',
    statTargetTitleMid: '% ROI Price (',
    statTargetTitleSuffix: 'x)',
    statRecoveryTitle: 'Recovery Ratio',
    fullStacksTitle: 'Full Stacks',
    remainderStackTitle: 'Remainder Stack',
    matrixTitle: 'Multi-Period Risk Matrix (0x – 5x Expirations)',
    matrixSubtitle: 'Net profit, ROI, and required break-even buyout across repeated deposit forfeitures',
    thExpirations: 'Expirations',
    thLostDeposit: 'Lost Deposit',
    thNetProfit: 'Net Profit',
    thRoi: 'ROI %',
    thMargin: 'Margin %',
    thUnitBe: 'Unit Break-Even',
    thStackBe: 'Stack Break-Even',

    // Dynamic Simulator Strings
    customItem: 'Custom Item',
    effectiveUnitPrefix: 'Effective: {val} / unit',
    depModeAutoPreview: 'Auto: 15% of {sell} = {dep}/u',
    depModeCustomPreview: 'Custom unit rate',
    summaryHeadline:
      '{qty} units -> {auctions} auctions | Gross {gross} - {cutPct}% Per-Stack Cut ({cut}) = Net Payout {net}',
    capitalCostPrefix: 'Cost:',
    capitalDepositPrefix: 'Deposit:',
    profit0Sub: 'ROI: {roi} | Margin: {margin}% | {unit}c/unit',
    profitRSub: 'ROI: {roi} | Lost Deposits: {lost}',
    stackLabel: 'Stack ({size}x):',
    recoverySubOk: 'Successful batches to recover 1 expiration',
    recoverySubBad: 'Unprofitable even at 0 expirations',
    fullStackUnitsBadge: '{count} x {size} units',
    depositPerFullStack: 'Deposit per Full Stack',
    effectiveDepositPerUnit: 'Effective Deposit / Unit',
    subtotalDeposit: 'Subtotal Deposit',
    remainderBadgeCount: '1 x {count} units',
    remainderDepositLabel: 'Remainder Deposit',
    minFloorLabel: 'Min Floor ({floor})',
    penaltyHit: 'PENALTY HIT',
    optimalLabel: 'Optimal',
    noRemainderBadge: '0 remainder',
    cleanSplitLabel: 'Clean Split',
    zeroRemainderWaste: 'Zero leftover deposit waste',
    remainderWarningHtml:
      '<strong>Remainder Deposit Floor Warning:</strong> Posting a partial stack of <strong>{count}</strong> hits the {floor} minimum deposit floor ({unitDep}c/unit, +{pct}% risk per unit). Consider selling only full stacks or holding the remainder.',
    snapToFullStacks: 'Snap to Full Stacks ({qty})',
    instantSale: '(Instant Sale)',
    expiredSuffix: 'Expired',
    loadedFromVendorDb: 'Loaded from NPC Vendor Database ({category}).',
    restoredSessionDesc: 'Restored your last local simulator session.',

    // Vendor Source Badge
    badgeLiveVerified: '🟢 Live Verified',
    badgeStaticDb: '🟡 Static DB',
    badgeLimitedRespawn: 'LIMITED RESPAWN',
    badgeUnlimited: 'UNLIMITED',
    whereToBuy: 'Where to Buy:',
    soldInNpcStacks: 'Sold in {size}x NPC stacks ({cost})',
    noMatchingVendorAutocomplete: 'No matching EN/DE vendor items found.',

    // SavedVariables Cockpit
    cockpitTitle: 'SavedVariables.lua Drag-and-Drop Arbitrage Cockpit',
    cockpitSubtitle: 'Parsed 100% in local browser memory via HTML5 FileReader — zero uploads, zero telemetry',
    noDbLoaded: 'No SavedVariables loaded',
    dropTitle: 'Drop',
    dropFrom: 'here from',
    chooseFileBtn: 'Choose ForeverAHProfit.lua',
    loadDemoBtn: 'Load Realistic WoW: Forever Demo Data',
    watchlistLabel: '★ Pinned Watchlist:',
    watchlistEmpty: 'Click ☆ on any item to pin it here.',
    tabArbitrage: 'NPC-to-AH Arbitrage',
    tabShuffle: 'Vendor Shuffle — Zero-Risk',
    tabExplorer: 'Full Market Explorer',
    tabCatalog: 'NPC Vendor Catalog',
    catAll: 'All Categories',
    catReagent: 'Reagent',
    catCraftingSupply: 'Crafting Supply',
    catLimitedRecipe: 'Limited Recipe',
    catLimitedMaterial: 'Limited Material',
    catConsumable: 'Consumable',
    marketSearchPlaceholder: 'Filter by item EN/DE name, NPC, or ID...',
    thItem: 'Item',
    thCostBuy: 'Cost / Vendor Buy',
    thVendorSell: 'Vendor Sell',
    thAhMin: 'AH Min Buyout',
    thNetProfitUnit: 'Net Profit / Unit',
    thRoi0x: 'ROI % (0x)',
    thBe1x: '1x-Risk Break-Even',
    thVerdict: 'Verdict',
    thAction: 'Action',
    prevBtn: 'Previous',
    nextBtn: 'Next',
    simulateBtn: 'Simulate',
    pinTitle: 'Pin to Watchlist',
    unpinTitle: 'Unpin from Watchlist',
    loadWatchTitle: 'Load into Simulator',
    instantLabel: 'Instant',
    floorTag: '(Floor)',
    limitedTag: 'LIMITED',
    unlimitedTag: 'Unlimited',
    npcBatchTag: ' · NPC Batch {size}x',
    lowLiquidityTag: 'LOW LIQUIDITY (1 listing)',
    baitTag: 'SNIPE / BAIT (-{pct}%)',
    emptyNoDb:
      'Drop your <code>ForeverAHProfit.lua</code> SavedVariables file above, click <strong>Load Realistic WoW: Forever Demo Data</strong>, or switch to the <strong>NPC Vendor Catalog</strong> tab.',
    emptyCatalog: 'No NPC vendor items match your filter.',
    emptyView: 'No matching items in this view.',
    paginationCatalog: 'Showing {start}–{end} of {total} vendor items (Page {page} / {pages})',
    paginationItems: 'Showing {start}–{end} of {total} items (Page {page} / {pages})',
    loadedItemsStatus: 'Loaded {count} items from {source} in local memory.',
    parsingStatus: 'Parsing "{name}" in local memory…',
    fileTooLarge: 'File "{name}" is over the {limitMb} MB limit and was not loaded.',
    skippedKeysNote: '({count} entries skipped, not item IDs: {keys})',
    parseErrorPrefix: 'SavedVariables Parse Error ({source}): {msg}',
    readErrorPrefix: 'Could not read file "{name}".',
    auctionsLabel: '{count} auctions',
    exportCsvBtn: '⬇ Export CSV',

    // Scan Freshness Badges
    scanUnknown: '⚪ Unscanned',
    scanFresh: '🟢 Fresh ({mins}m)',
    scanAging: '🟡 Aging ({mins}m)',
    scanStale: '🔴 Stale ({hours}h+)',

    // Verdicts
    'VERDICT_NPC ARBITRAGE': 'NPC ARBITRAGE',
    'VERDICT_VENDOR IT!': 'VENDOR IT!',
    'VERDICT_AH PROFIT': 'AH PROFIT',
    'VERDICT_HIGH DEPOSIT RISK': 'HIGH DEPOSIT RISK',
    'VERDICT_LOSS / OVERPRICED': 'LOSS / OVERPRICED',
    'VERDICT_NO AH DATA': 'NO AH DATA',
    'VERDICT_LIMITED NPC': 'LIMITED NPC',
    'VERDICT_UNLIMITED NPC': 'UNLIMITED NPC',
  },

  de: {
    // Header & Trust Badges
    brandTitleSuffix: 'AH-Profit & Anzahlungsrisiko-Suite',
    brandSubtitle: 'Ganzzahlige Kupfer-Präzision, Stack-Split-Risikomodellierung und Break-Even-Preise.',
    pillLocalPrivacy: '100% Lokal & Ohne Telemetrie',
    pillIntegerEngine: 'Ganzzahl-Kupfer-Engine',
    pillTosCompliant: 'Blizzard ToS-konform',

    // Simulator Inputs
    simParamsTitle: 'Batch- & Risikoparameter',
    simParamsSubtitle: 'Alle Kupferwerte werden in < 1 ms lokal berechnet',
    vendorSearchLabel: 'Schnellsuche EN/DE NPC-Händlerkatalog (/ zum Suchen, ↑/↓/Enter)',
    vendorSearchPlaceholder: 'EN/DE suchen (z. B. Teleportationsrune, Freie Aktion, Kristallphiole)...',
    presetLabel: 'Szenario-Vorlage',
    itemNameLabel: 'Item-Name',
    baseCostLabel: 'Basispreis (c)',
    unitBuyoutLabel: 'AH-Sofortkauf / Stk. (c)',
    repDiscountLabel: 'Fraktions-Rufrabatt',
    rep0: '0% Neutral',
    rep10: '10% Wohlwollend',
    rep15: '15% Respektvoll',
    rep20: '20% Ehrfürchtig',
    totalQtyLabel: 'Gesamtmenge',
    maxStackLabel: 'Max. Stackgröße',
    targetStackLabel: 'Ziel-Stackgröße',
    depositModeLabel: 'Anzahlungs-Berechnung',
    depModeManual: 'Manuell / Server-Regel',
    depModeClassic: 'Classic-Formel (15% Händler-VK)',
    vendorSellLabel: 'Händlerverkauf (c)',
    depositUnitLabel: 'Anzahlung / Stk. (c)',
    minDepositLabel: 'Min. Slot-Anzahlung (c)',
    targetRoiLabelInput: 'Ziel-ROI (%)',
    ahCutLabel: 'Auktionshaus-Gebühr',
    ahCut5: '5% Fraktion',
    ahCut15: '15% Neutral',
    durationLabel: 'Laufzeit-Multiplikator',
    dur1: '12h (1x)',
    dur2: '24h (2x)',
    dur4: '48h (4x)',
    riskPeriodsLabelPrefix: 'Risikoperioden — Abbrüche/Abläufe vor Verkauf',

    // Simulator Live Analytics
    telemetryTitlePrefix: 'Finanz- & Risiko-Telemetrie —',
    pinItemTitle: 'Aktuelles Item an Watchlist anheften',
    pinItem: '☆ Merken',
    pinnedItem: '★ Gemerkt',
    test61Btn: '61x Rest-Minimum-Falle testen',
    reset62Btn: '62x Benchmark zurücksetzen',
    kpiCapitalTitle: 'Kapitalaufwand',
    kpiProfit0Title: 'Reingewinn (0 Abläufe)',
    kpiProfitRTitlePrefix: 'Reingewinn (',
    kpiProfitRTitleSuffix: 'x Ablaufrisiko)',
    statBe0Title: 'Break-Even / Stk. (0x Risiko)',
    statBeRTitlePrefix: 'Break-Even / Stk. (',
    statBeRTitleSuffix: 'x Risiko)',
    statTargetTitlePrefix: 'Ziel ',
    statTargetTitleMid: '% ROI Preis (',
    statTargetTitleSuffix: 'x)',
    statRecoveryTitle: 'Amortisationsrate',
    fullStacksTitle: 'Volle Stacks',
    remainderStackTitle: 'Rest-Stack',
    matrixTitle: 'Mehrperioden-Risikomatrix (0x – 5x Abläufe)',
    matrixSubtitle: 'Reingewinn, ROI und benötigter Break-Even-Sofortkauf bei wiederholtem Anzahlungsverlust',
    thExpirations: 'Abläufe',
    thLostDeposit: 'Verlorene Anzahlung',
    thNetProfit: 'Reingewinn',
    thRoi: 'ROI %',
    thMargin: 'Marge %',
    thUnitBe: 'Break-Even / Stk.',
    thStackBe: 'Break-Even / Stack',

    // Dynamic Simulator Strings
    customItem: 'Eigenes Item',
    effectiveUnitPrefix: 'Effektiv: {val} / Stk.',
    depModeAutoPreview: 'Auto: 15% von {sell} = {dep}/Stk.',
    depModeCustomPreview: 'Benutzerdefinierter Satz',
    summaryHeadline:
      '{qty} Stk. -> {auctions} Auktionen | Brutto {gross} - {cutPct}% Pro-Stack-Gebühr ({cut}) = Netto {net}',
    capitalCostPrefix: 'Material:',
    capitalDepositPrefix: 'Anzahlung:',
    profit0Sub: 'ROI: {roi} | Marge: {margin}% | {unit}c/Stk.',
    profitRSub: 'ROI: {roi} | Verlorene Anzahlung: {lost}',
    stackLabel: 'Stack ({size}x):',
    recoverySubOk: 'Erfolgreiche Batches für 1 Ablauf',
    recoverySubBad: 'Schon bei 0 Abläufen unrentabel',
    fullStackUnitsBadge: '{count} x {size} Stk.',
    depositPerFullStack: 'Anzahlung pro vollem Stack',
    effectiveDepositPerUnit: 'Effektive Anzahlung / Stk.',
    subtotalDeposit: 'Zwischensumme Anzahlung',
    remainderBadgeCount: '1 x {count} Stk.',
    remainderDepositLabel: 'Rest-Anzahlung',
    minFloorLabel: 'Min.-Limit ({floor})',
    penaltyHit: 'STRAF-LIMIT',
    optimalLabel: 'Optimal',
    noRemainderBadge: '0 Rest',
    cleanSplitLabel: 'Sauberer Split',
    zeroRemainderWaste: 'Keine verschwendete Rest-Anzahlung',
    remainderWarningHtml:
      '<strong>Rest-Anzahlungs-Warnung:</strong> Ein Teil-Stack von <strong>{count}</strong> trifft das {floor}-Minimum ({unitDep}c/Stk., +{pct}% Risiko pro Stück). Verkaufe besser nur volle Stacks oder behalte den Rest.',
    snapToFullStacks: 'Auf volle Stacks runden ({qty})',
    instantSale: '(Sofortverkauf)',
    expiredSuffix: 'Abgelaufen',
    loadedFromVendorDb: 'Aus NPC-Händlerdatenbank geladen ({category}).',
    restoredSessionDesc: 'Letzte lokale Simulator-Sitzung wiederhergestellt.',

    // Vendor Source Badge
    badgeLiveVerified: '🟢 Live Geprüft',
    badgeStaticDb: '🟡 Statische DB',
    badgeLimitedRespawn: 'LIMITIERTER RESPAWN',
    badgeUnlimited: 'UNBEGRENZT',
    whereToBuy: 'Kaufquelle:',
    soldInNpcStacks: 'Verkauft in {size}er NPC-Stacks ({cost})',
    noMatchingVendorAutocomplete: 'Keine passenden EN/DE Händler-Items gefunden.',

    // SavedVariables Cockpit
    cockpitTitle: 'SavedVariables.lua Drag-and-Drop Arbitrage-Cockpit',
    cockpitSubtitle: '100% lokal im Browser via HTML5 FileReader geparst — kein Upload, keine Telemetrie',
    noDbLoaded: 'Keine SavedVariables geladen',
    dropTitle: 'Lege',
    dropFrom: 'hier ab aus',
    chooseFileBtn: 'ForeverAHProfit.lua wählen',
    loadDemoBtn: 'Realistische WoW: Forever Demo-Daten laden',
    watchlistLabel: '★ Gemerkte Watchlist:',
    watchlistEmpty: 'Klicke bei einem Item auf ☆, um es hier anzuheften.',
    tabArbitrage: 'NPC-zu-AH Arbitrage',
    tabShuffle: 'Händler-Shuffle — Risikofrei',
    tabExplorer: 'Kompletter Markt-Explorer',
    tabCatalog: 'NPC-Händlerkatalog',
    catAll: 'Alle Kategorien',
    catReagent: 'Reagenz',
    catCraftingSupply: 'Handwerksbedarf',
    catLimitedRecipe: 'Limitiertes Rezept',
    catLimitedMaterial: 'Limitiertes Material',
    catConsumable: 'Verbrauchsgegenstand',
    marketSearchPlaceholder: 'Nach Item EN/DE, NPC oder ID filtern...',
    thItem: 'Item',
    thCostBuy: 'Kosten / Händlerkauf',
    thVendorSell: 'Händlerverkauf',
    thAhMin: 'AH Min-Sofortkauf',
    thNetProfitUnit: 'Reingewinn / Stk.',
    thRoi0x: 'ROI % (0x)',
    thBe1x: '1x-Risiko Break-Even',
    thVerdict: 'Urteil',
    thAction: 'Aktion',
    prevBtn: 'Zurück',
    nextBtn: 'Weiter',
    simulateBtn: 'Simulieren',
    pinTitle: 'An Watchlist heften',
    unpinTitle: 'Von Watchlist entfernen',
    loadWatchTitle: 'In Simulator laden',
    instantLabel: 'Sofort',
    floorTag: '(Boden)',
    limitedTag: 'LIMITIERT',
    unlimitedTag: 'Unbegrenzt',
    npcBatchTag: ' · NPC-Paket {size}x',
    lowLiquidityTag: 'GERINGE LIQUIDITÄT (1 Auktion)',
    baitTag: 'SNIPE / KÖDER (-{pct}%)',
    emptyNoDb:
      'Ziehe deine <code>ForeverAHProfit.lua</code> oben hinein, klicke auf <strong>Realistische WoW: Forever Demo-Daten laden</strong> oder wechsle zum Tab <strong>NPC-Händlerkatalog</strong>.',
    emptyCatalog: 'Keine NPC-Händler-Items passen zum Filter.',
    emptyView: 'Keine passenden Items in dieser Ansicht.',
    paginationCatalog: 'Zeige {start}–{end} von {total} Händler-Items (Seite {page} / {pages})',
    paginationItems: 'Zeige {start}–{end} von {total} Items (Seite {page} / {pages})',
    loadedItemsStatus: '{count} Items aus {source} lokal geladen.',
    parsingStatus: '"{name}" wird lokal im Speicher geparst…',
    fileTooLarge: 'Datei "{name}" überschreitet das Limit von {limitMb} MB und wurde nicht geladen.',
    skippedKeysNote: '({count} Einträge übersprungen, keine Item-IDs: {keys})',
    parseErrorPrefix: 'SavedVariables Parse-Fehler ({source}): {msg}',
    readErrorPrefix: 'Datei "{name}" konnte nicht gelesen werden.',
    auctionsLabel: '{count} Auktionen',
    exportCsvBtn: '⬇ CSV Export',

    // Scan Freshness Badges
    scanUnknown: '⚪ Ungescannt',
    scanFresh: '🟢 Frisch ({mins}m)',
    scanAging: '🟡 Alternd ({mins}m)',
    scanStale: '🔴 Veraltet ({hours}h+)',

    // Verdicts
    'VERDICT_NPC ARBITRAGE': 'HÄNDLER-ARBITRAGE',
    'VERDICT_VENDOR IT!': 'AN HÄNDLER!',
    'VERDICT_AH PROFIT': 'AH-GEWINN',
    'VERDICT_HIGH DEPOSIT RISK': 'HOHES ANZAHLUNGSRISIKO',
    'VERDICT_LOSS / OVERPRICED': 'VERLUST / ÜBERTEUERT',
    'VERDICT_NO AH DATA': 'KEINE AH-DATEN',
    'VERDICT_LIMITED NPC': 'LIMITIERTER NPC',
    'VERDICT_UNLIMITED NPC': 'UNBEGRENZTER NPC',
  },
};

const PRESET_TRANSLATIONS = {
  de: {
    rune_teleportation: {
      label: 'Rune der Teleportation (1s Basis, 10% Ruf, Stack 10, 62 Stk.)',
      description:
        'Klassischer Forever-Benchmark: 62 Runen aufgeteilt in 6x10 + 1x2 Stacks mit 0,5s/Stk. Anzahlung (31s Gesamtrisiko).',
    },
    rune_teleportation_61: {
      label: 'Rune der Teleportation — 61x Rest-Falle (6x10 + 1x1)',
      description:
        'Zeigt die 1s-Mindestanzahlungs-Strafe beim Einstellen einer einzelnen Rest-Rune (doppeltes Risiko pro Stück).',
    },
    rune_portals: {
      label: 'Rune der Portale (20s Basis, 10% Ruf, Stack 10, 40 Stk.)',
      description:
        'Hochpreisiges Magier-Reagenz mit 18s effektiven Kosten und 1s Anzahlungsrisiko pro Einheit.',
    },
    limited_recipe: {
      label: 'Limitiertes Händlerrezept (50s Basis, 15% Ruf, Stack 1, 2 Stk.)',
      description:
        'Limitiertes NPC-Rezept (z. B. Trank der freien Aktion / Schattenöl) mit hoher Marge und geringer Anzahlung.',
    },
    custom_farmed: {
      label: 'Gefarmter Stack (Traumblatt x20, Händlerpreis-Untergrenze)',
      description:
        'Selbst gefarmte Kräuter: Basispreis entspricht Händler-VK (5s/Stk.) bei 42s/Stk. im AH.',
    },
  },
};

function hasBrowserStorage() {
  return typeof window !== 'undefined' && typeof window.localStorage !== 'undefined';
}

function detectDefaultLocale() {
  try {
    if (hasBrowserStorage()) {
      const saved = window.localStorage.getItem(LANG_STORAGE_KEY);
      if (saved && LOCALES[saved]) return saved;
    }
    if (typeof navigator !== 'undefined' && typeof navigator.language === 'string') {
      if (navigator.language.toLowerCase().startsWith('de')) return 'de';
    }
  } catch {
    // Ignore storage/navigator errors in non-browser runtimes
  }
  return 'en';
}

let activeLocale = detectDefaultLocale();

export function registerLocale(localeCode, messages = {}) {
  if (!localeCode || typeof localeCode !== 'string') return;
  const code = localeCode.toLowerCase();
  if (!LOCALES[code]) {
    LOCALES[code] = {};
  }
  Object.assign(LOCALES[code], messages);
}

export function getSupportedLocales() {
  return Object.keys(LOCALES);
}

export function getLocale() {
  return activeLocale;
}

export function setLocale(localeCode) {
  const code = String(localeCode || '').toLowerCase();
  if (!LOCALES[code]) return activeLocale;
  activeLocale = code;
  try {
    if (hasBrowserStorage()) {
      window.localStorage.setItem(LANG_STORAGE_KEY, code);
    }
  } catch {
    // Ignore storage errors
  }
  return activeLocale;
}

export function t(key, vars = {}) {
  const dict = LOCALES[activeLocale] || LOCALES.en;
  let template = dict[key] ?? LOCALES.en[key] ?? key;
  if (typeof template !== 'string') return String(template);
  for (const [k, v] of Object.entries(vars)) {
    template = template.replaceAll(`{${k}}`, String(v));
  }
  return template;
}

export function localizeVerdict(verdict) {
  const key = `VERDICT_${verdict}`;
  const dict = LOCALES[activeLocale] || LOCALES.en;
  return dict[key] ?? LOCALES.en[key] ?? String(verdict || '');
}

export function localizeScanAgeBadge(ageEval) {
  if (!ageEval || ageEval.status === 'UNKNOWN') return t('scanUnknown');
  if (ageEval.status === 'FRESH') {
    const mins = Math.max(1, Math.floor((ageEval.ageSeconds || 0) / 60));
    return t('scanFresh', { mins });
  }
  if (ageEval.status === 'AGING') {
    const mins = Math.floor((ageEval.ageSeconds || 0) / 60);
    return t('scanAging', { mins });
  }
  const hours = Math.max(2, Math.floor((ageEval.ageSeconds || 0) / 3600));
  return t('scanStale', { hours });
}

export function localizeCategory(category) {
  const map = {
    ALL: 'catAll',
    Reagent: 'catReagent',
    'Crafting Supply': 'catCraftingSupply',
    'Limited Recipe': 'catLimitedRecipe',
    'Limited Material': 'catLimitedMaterial',
    Consumable: 'catConsumable',
  };
  const key = map[category];
  return key ? t(key) : category;
}

export function localizePreset(preset) {
  const loc = PRESET_TRANSLATIONS[activeLocale]?.[preset.id];
  if (loc) {
    return {
      ...preset,
      label: loc.label,
      description: loc.description,
    };
  }
  return preset;
}
