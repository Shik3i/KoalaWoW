local _, Addon = ...

local format, select, pairs, ipairs, type, tostring = string.format, select, pairs, ipairs, type, tostring

Addon.Locales = Addon.Locales or {}
Addon.SupportedLocales = { "AUTO", "enUS", "deDE" }

function Addon:RegisterLocale(localeCode, stringsTable)
    if type(localeCode) ~= "string" or type(stringsTable) ~= "table" then
        return
    end
    if type(self.Locales[localeCode]) ~= "table" then
        self.Locales[localeCode] = {}
    end
    local target = self.Locales[localeCode]
    for k, v in pairs(stringsTable) do
        target[k] = v
    end

    local exists = false
    for _, code in ipairs(self.SupportedLocales) do
        if code == localeCode then
            exists = true
            break
        end
    end
    if not exists then
        self.SupportedLocales[#self.SupportedLocales + 1] = localeCode
    end
end

function Addon:GetEffectiveLocale()
    local cfg = ForeverAHProfitDB and ForeverAHProfitDB.config
    local pref = (cfg and cfg.locale) or "AUTO"

    if pref == "AUTO" then
        local clientLocale = (GetLocale and GetLocale()) or "enUS"
        if clientLocale == "deDE" then
            return "deDE"
        end
        if self.Locales[clientLocale] then
            return clientLocale
        end
        return "enUS"
    end

    if self.Locales[pref] then
        return pref
    end
    return "enUS"
end

function Addon:IsGerman()
    return self:GetEffectiveLocale() == "deDE"
end

function Addon:L(key, ...)
    local loc = self:GetEffectiveLocale()
    local tbl = self.Locales[loc]
    local fallback = self.Locales["enUS"]
    local val = (tbl and tbl[key]) or (fallback and fallback[key]) or key
    if select("#", ...) > 0 and type(val) == "string" then
        return format(val, ...)
    end
    return val
end

local VERDICT_KEY_MAP = {
    ["NO AH DATA"] = "VERDICT_NO_AH_DATA",
    ["VENDOR IT!"] = "VERDICT_VENDOR_IT",
    ["HIGH DEPOSIT RISK"] = "VERDICT_HIGH_DEPOSIT_RISK",
    ["NPC ARBITRAGE"] = "VERDICT_NPC_ARBITRAGE",
    ["AH PROFIT"] = "VERDICT_AH_PROFIT",
    ["LOSS / OVERPRICED"] = "VERDICT_LOSS_OVERPRICED",
}

function Addon:LocalizeVerdict(verdict)
    local key = VERDICT_KEY_MAP[verdict]
    if key then
        return self:L(key)
    end
    return tostring(verdict or "")
end

function Addon:GetLocalizedClamName(itemID)
    local info = self.AutoClam and self.AutoClam.CLAM_CATALOG and self.AutoClam.CLAM_CATALOG[itemID]
    if not info then
        return "Item #" .. tostring(itemID)
    end
    if self:IsGerman() and info.nameDE then
        return info.nameDE
    end
    return info.name or ("Item #" .. tostring(itemID))
end

-- ================= ENGLISH (DEFAULT / FALLBACK) =================
Addon:RegisterLocale("enUS", {
    -- Verdicts
    VERDICT_NO_AH_DATA = "NO AH DATA",
    VERDICT_VENDOR_IT = "VENDOR IT!",
    VERDICT_HIGH_DEPOSIT_RISK = "HIGH DEPOSIT RISK",
    VERDICT_NPC_ARBITRAGE = "NPC ARBITRAGE",
    VERDICT_AH_PROFIT = "AH PROFIT",
    VERDICT_LOSS_OVERPRICED = "LOSS / OVERPRICED",

    -- Tooltip
    TT_VENDOR_SELL = "Vendor Sell:",
    TT_VENDOR_BUY = "Vendor Buy (Base / -%d%% Rep):",
    TT_SOURCE = "Source:",
    TT_LIMITED = "LIMITED SUPPLY",
    TT_UNLIMITED = "Unlimited",
    TT_LIVE_VERIFIED = "LIVE VERIFIED",
    TT_STATIC_DB = "STATIC DB",
    TT_AH_BUYOUT = "AH Min Buyout:",
    TT_AH_BUYOUT_STALE = "AH Min Buyout |cfff43f5e[STALE >2h]|r:",
    TT_AH_BUYOUT_AGING = "AH Min Buyout |cfff59e0b[Aging]|r:",
    TT_NET_PROFIT = "Net Profit (%d%% cut):",
    TT_STACK_PROFIT = "Stack Net (1x Risk, %dx):",
    TT_PURE_FARM = "Pure Farm",
    TT_BREAK_EVEN_1X = "1x-Risk Break-Even:",
    TT_TARGET_ROI_1X = "Target %d%% ROI (1x):",
    TT_EST_DEPOSIT = "Est. Deposit (%dx):",
    TT_LOW_LIQUIDITY = "|cfff59e0b[LOW LIQUIDITY: Only 1 listing!]|r",
    TT_BAIT_ALERT = "|cfff43f5e[SNIPE / BAIT ALERT: -%d%% vs 2nd/Med]|r",
    TT_COMPACT_FARM = "Farm",
    TT_COMPACT_VENDOR = "VendorSell %s",

    -- AH Overlay Bar & Scanner
    BAR_FULL_SCAN = "Full AH Scan",
    BAR_CLAM_ON = "Clam: ON",
    BAR_CLAM_OFF = "Clam: OFF",
    BAR_CONFIG = "Config",
    BAR_READY = "Ready (ToS-Safe Scanner)",
    BAR_GETALL_CD = "GetAll CD: %dm %02ds",
    BAR_SCAN_ABORTED = "Scan aborted (AH closed)",
    BAR_SCAN_COMPLETE = "Scan complete (%d auctions)",
    BAR_SCANNING = "Scanning: %d / %d...",
    BAR_SELL_EMPTY = "Place an item in the Auction sell slot for live deposit & break-even advice.",
    BAR_SELL_ADVISOR = "Sell Slot (%dx): Exact Deposit %s | Floor (0x): %s | Safe (1x): %s | Net: %s (%.1f%% ROI)",
    SCAN_ALREADY_RUNNING = "A batch scan is already running.",
    SCAN_ON_COOLDOWN = "Full scan on cooldown (%dm %ds remaining).",
    SCAN_REPLICATE_STARTED = "Full AH replication requested (ToS-compliant).",
    SCAN_GETALL_THROTTLED = "Server GetAll query is currently throttled. Please wait for cooldown.",
    SCAN_QUERY_BUSY = "Auction query busy; try again in a moment.",
    SCAN_GETALL_STARTED = "Full GetAll AH query sent. Processing will run asynchronously across frames...",
    SCAN_OPEN_AH_FIRST = "Open the Auction House window first to scan.",
    SCAN_ABORTED_CLOSED = "Auction House closed mid-scan; batch scan safely aborted.",
    SCAN_COMPLETE_CHAT = "Scan complete: aggregated %d auctions with zero frame drops.",
    SCAN_ERROR = "Scan error: %s",
    MSG_VENDOR_ARBITRAGE = "|cff38bdf8[%s]|r %s: Buy %s -> AH %s (Net +%s, %.1f%% ROI)",
    ARB_TAG_LIMITED = "LIMITED ARBITRAGE",
    ARB_TAG_NPC = "NPC ARBITRAGE",

    -- Config UI
    CFG_TITLE = "|cfff5c542Forever AH Profit|r — Customization & Auto-Clam Control Center",
    CFG_LANG_BTN = "Lang",
    LANG_AUTO = "Auto (Client)",
    LANG_EN = "English",
    LANG_DE = "Deutsch",

    CFG_SEC_CLAM = "1. Auto-Clam Opener (ToS-Compliant, Default ON)",
    CFG_CLAM_ENABLE = "Enable Auto-Clam Opener (ON by default)",
    CFG_CLAM_ENABLE_TT = "Automatically opens whitelisted clams via UseContainerItem after looting.",
    CFG_CLAM_AUTOLOOT = "Auto-loot opened clam meat & pearls",
    CFG_CLAM_AUTOLOOT_TT = "Automatically loots clam contents even without holding auto-loot modifier.",
    CFG_CLAM_COMBAT = "Pause opening during combat lockdown",
    CFG_CLAM_COMBAT_TT = "Waits safely until combat ends before opening clams in your bags.",
    CFG_CLAM_PEARLS = "Announce valuable Pearl drops in chat",
    CFG_CLAM_PEARLS_TT = "Prints a highlighted alert with known AH price when a Pearl drops.",
    CFG_CLAM_VERBOSE = "Verbose chat log on each clam opened",
    CFG_CLAM_VERBOSE_TT = "Prints a chat line each time a clam is opened.",
    CFG_CLAM_MIN_SLOTS = "Min Free Slots",
    CFG_OPEN_CLAMS_NOW = "Open Clams Now",
    CFG_CLAM_STATS = "|cff94a3b8Clams In Bags:|r %d   |   |cff94a3b8Opened Total:|r %d   |   |cff10b981Pearls Looted:|r %d",
    CFG_SEC_WHITELIST = "Clam Whitelist Filter",

    CFG_SEC_ENGINE = "2. Profit, Reputation & Deposit Risk Engine",
    CFG_REP_DISCOUNT = "Rep Discount",
    CFG_AH_CUT = "AH Cut",
    CFG_DEP_MODE = "Deposit Mode",
    DEP_MODE_CLASSIC = "Classic 15%",
    DEP_MODE_MANUAL = "Manual/Custom",
    CFG_TARGET_ROI = "Target ROI",
    CFG_RISK_PERIODS = "Risk Periods",
    CFG_RISK_PERIODS_VAL = "%dx Exp",
    CFG_MIN_DEPOSIT = "Min Slot Dep",
    CFG_CHAT_ARBITRAGE = "Vendor Arbitrage Chat Alerts",
    CFG_CHAT_ARBITRAGE_TT = "Prints profitable vendor deals in chat when opening merchants.",

    CFG_SEC_TOOLTIP = "3. Tooltip UI/UX Customization",
    CFG_TT_ENABLE = "Enable Profit Tooltips",
    CFG_TT_COMPACT = "Compact 1-Line Tooltip Mode",
    CFG_TT_COMPACT_TT = "Shows Verdict, AH Price, Net Profit, and 1x Break-Even on a single clean line.",
    CFG_TT_MOD = "Modifier Key",
    MOD_NONE = "NONE",
    CFG_TT_VERDICT = "Show Verdict Header Tag",
    CFG_TT_VENDOR_SELL = "Show Vendor Sell Price",
    CFG_TT_VENDOR_BUY = "Show NPC Vendor Buy Cost",
    CFG_TT_VENDOR_SRC = "Show NPC Source & Trust Badge",
    CFG_TT_AH_BUYOUT = "Show AH Min Buyout & Scan Age",
    CFG_TT_NET_PROFIT = "Show Net Profit & ROI %",
    CFG_TT_BREAK_EVEN = "Show 1x-Risk Break-Even",
    CFG_TT_TARGET_PRICE = "Show Target ROI Price",
    CFG_TT_DEPOSIT = "Show Estimated Stack Deposit",
    CFG_TT_ALERTS = "Show Low-Liquidity / Bait Alerts",

    CFG_SEC_BAR = "4. AH Overlay Bar UI/UX Customization",
    CFG_BAR_SHOW = "Show Auction House Bar",
    CFG_BAR_LOCK = "Lock Dragging",
    CFG_BAR_ADVISOR = "Show Live Sell Advisor Strip",
    CFG_BAR_CLAM_BTN = "Clam Toggle Btn",
    CFG_BAR_SCAN_BTN = "Scan Button",
    CFG_BAR_SCALE = "Bar Scale",
    CFG_BAR_ALPHA = "Opacity",

    CFG_RESET_BAR_POS = "Reset AH Bar Position",
    CFG_RESET_DEFAULTS = "Reset All Defaults",
    CFG_CLOSE = "Close",

    -- Chat & Alerts
    MSG_LOADED = "Loaded v%s (ToS-compliant, Auto-Clam: %s, Lang: %s). Type /fah config for UI.",
    MSG_CLAM_ENABLED = "Auto-Clam Opener: |cff10b981ENABLED|r",
    MSG_CLAM_DISABLED = "Auto-Clam Opener: |cfff43f5eDISABLED|r",
    MSG_CLAM_BLOCKED_WINDOW = "Close Merchant/AH/Bank/Mail before opening clams.",
    MSG_CLAM_NO_SLOTS = "Paused Auto-Clam: need at least %d free bag slot(s) for pearls.",
    MSG_CLAM_OPENING = "Opening clam: %s",
    MSG_PEARL_DROP = "|cff10b981[PEARL DROP!]|r %s%s",
    MSG_BAR_POS_RESET = "AH Overlay Bar position reset.",
    MSG_DEFAULTS_RESET = "All settings reset to defaults (Auto-Clam: ON).",
    MSG_LANG_SET = "Language set to: %s",
    MSG_LANG_USAGE = "Usage: /fah lang [auto|en|de]",
    ON = "ON",
    OFF = "OFF",
})

-- ================= DEUTSCH (GERMAN) =================
Addon:RegisterLocale("deDE", {
    -- Verdicts
    VERDICT_NO_AH_DATA = "KEINE AH-DATEN",
    VERDICT_VENDOR_IT = "AN HÄNDLER!",
    VERDICT_HIGH_DEPOSIT_RISK = "HOHES ANZAHLUNGSRISIKO",
    VERDICT_NPC_ARBITRAGE = "HÄNDLER-ARBITRAGE",
    VERDICT_AH_PROFIT = "AH-GEWINN",
    VERDICT_LOSS_OVERPRICED = "VERLUST / ÜBERTEUERT",

    -- Tooltip
    TT_VENDOR_SELL = "Händlerverkauf:",
    TT_VENDOR_BUY = "Händlerkauf (Basis / -%d%% Ruf):",
    TT_SOURCE = "Quelle:",
    TT_LIMITED = "LIMITIERTER VORRAT",
    TT_UNLIMITED = "Unbegrenzt",
    TT_LIVE_VERIFIED = "LIVE GEPRÜFT",
    TT_STATIC_DB = "STATISCHE DB",
    TT_AH_BUYOUT = "AH Min-Sofortkauf:",
    TT_AH_BUYOUT_STALE = "AH Min-Sofortkauf |cfff43f5e[VERALTET >2h]|r:",
    TT_AH_BUYOUT_AGING = "AH Min-Sofortkauf |cfff59e0b[Alternd]|r:",
    TT_NET_PROFIT = "Reingewinn (%d%% Gebühr):",
    TT_STACK_PROFIT = "Stack-Netto (1x Risiko, %dx):",
    TT_PURE_FARM = "Reiner Farm",
    TT_BREAK_EVEN_1X = "1x-Risiko Break-Even:",
    TT_TARGET_ROI_1X = "Ziel %d%% ROI (1x):",
    TT_EST_DEPOSIT = "Gesch. Anzahlung (%dx):",
    TT_LOW_LIQUIDITY = "|cfff59e0b[GERINGE LIQUIDITÄT: Nur 1 Auktion!]|r",
    TT_BAIT_ALERT = "|cfff43f5e[SNIPE / KÖDER-WARNUNG: -%d%% vs 2./Med]|r",
    TT_COMPACT_FARM = "Farm",
    TT_COMPACT_VENDOR = "HändlerVK %s",

    -- AH Overlay Bar & Scanner
    BAR_FULL_SCAN = "Voll-AH-Scan",
    BAR_CLAM_ON = "Muscheln: AN",
    BAR_CLAM_OFF = "Muscheln: AUS",
    BAR_CONFIG = "Optionen",
    BAR_READY = "Bereit (ToS-konformer Scanner)",
    BAR_GETALL_CD = "GetAll Cooldown: %dm %02ds",
    BAR_SCAN_ABORTED = "Scan abgebrochen (AH geschlossen)",
    BAR_SCAN_COMPLETE = "Scan fertig (%d Auktionen)",
    BAR_SCANNING = "Scanne: %d / %d...",
    BAR_SELL_EMPTY = "Lege ein Item in den AH-Verkaufsslot für Live-Anzahlung & Break-Even.",
    BAR_SELL_ADVISOR = "Slot (%dx): Exakte Anzahlung %s | Boden (0x): %s | Sicher (1x): %s | Netto: %s (%.1f%% ROI)",
    SCAN_ALREADY_RUNNING = "Es läuft bereits ein Batch-Scan.",
    SCAN_ON_COOLDOWN = "Voll-Scan im Cooldown (%dm %ds verbleibend).",
    SCAN_REPLICATE_STARTED = "Voll-AH-Replikation angefordert (ToS-konform).",
    SCAN_GETALL_THROTTLED = "Server-GetAll-Abfrage wird noch gedrosselt. Bitte warte auf den Cooldown.",
    SCAN_QUERY_BUSY = "AH-Abfrage beschäftigt; versuche es gleich erneut.",
    SCAN_GETALL_STARTED = "Voll-GetAll-Abfrage gesendet. Verarbeitung läuft frame-schonend im Hintergrund...",
    SCAN_OPEN_AH_FIRST = "Öffne zuerst das Auktionshaus-Fenster zum Scannen.",
    SCAN_ABORTED_CLOSED = "Auktionshaus während des Scans geschlossen; Scan sicher abgebrochen.",
    SCAN_COMPLETE_CHAT = "Scan abgeschlossen: %d Auktionen ohne FPS-Einbruch ausgewertet.",
    SCAN_ERROR = "Scan-Fehler: %s",
    MSG_VENDOR_ARBITRAGE = "|cff38bdf8[%s]|r %s: Einkauf %s -> AH %s (Netto +%s, %.1f%% ROI)",
    ARB_TAG_LIMITED = "LIMITIERTE ARBITRAGE",
    ARB_TAG_NPC = "HÄNDLER-ARBITRAGE",

    -- Config UI
    CFG_TITLE = "|cfff5c542Forever AH Profit|r — Anpassung & Auto-Muschel-Zentrale",
    CFG_LANG_BTN = "Sprache",
    LANG_AUTO = "Auto (Client)",
    LANG_EN = "English",
    LANG_DE = "Deutsch",

    CFG_SEC_CLAM = "1. Auto-Muschel-Öffner (ToS-konform, Standard AN)",
    CFG_CLAM_ENABLE = "Auto-Muschel-Öffner aktivieren (Standard AN)",
    CFG_CLAM_ENABLE_TT = "Öffnet erlaubte Muscheln automatisch nach dem Looten per UseContainerItem.",
    CFG_CLAM_AUTOLOOT = "Muschel-Inhalt & Perlen automatisch looten",
    CFG_CLAM_AUTOLOOT_TT = "Lootet Muschelinhalte automatisch, auch ohne Auto-Loot-Taste.",
    CFG_CLAM_COMBAT = "Während des Kampfes pausieren",
    CFG_CLAM_COMBAT_TT = "Wartet sicher, bis der Kampf endet, bevor Muscheln geöffnet werden.",
    CFG_CLAM_PEARLS = "Wertvolle Perlen-Funde im Chat melden",
    CFG_CLAM_PEARLS_TT = "Zeigt beim Perlen-Drop eine hervorgehobene Chat-Meldung inkl. AH-Preis.",
    CFG_CLAM_VERBOSE = "Jede geöffnete Muschel im Chat protokollieren",
    CFG_CLAM_VERBOSE_TT = "Gibt bei jeder geöffneten Muschel eine Chat-Zeile aus.",
    CFG_CLAM_MIN_SLOTS = "Min. freie Plätze",
    CFG_OPEN_CLAMS_NOW = "Muscheln jetzt öffnen",
    CFG_CLAM_STATS = "|cff94a3b8Im Beutel:|r %d   |   |cff94a3b8Gesamt geöffnet:|r %d   |   |cff10b981Perlen gelootet:|r %d",
    CFG_SEC_WHITELIST = "Muschel-Whitelist-Filter",

    CFG_SEC_ENGINE = "2. Gewinn-, Ruf- & Anzahlungsrisiko-Engine",
    CFG_REP_DISCOUNT = "Rufrabatt",
    CFG_AH_CUT = "AH-Gebühr",
    CFG_DEP_MODE = "Anzahlungs-Modus",
    DEP_MODE_CLASSIC = "Classic 15%",
    DEP_MODE_MANUAL = "Manuell/Custom",
    CFG_TARGET_ROI = "Ziel-ROI",
    CFG_RISK_PERIODS = "Risikoperioden",
    CFG_RISK_PERIODS_VAL = "%dx Ablauf",
    CFG_MIN_DEPOSIT = "Min. Anzahlung",
    CFG_CHAT_ARBITRAGE = "Händler-Arbitrage-Chat-Hinweise",
    CFG_CHAT_ARBITRAGE_TT = "Meldet profitable Händler-Deals im Chat beim Öffnen von Händlern.",

    CFG_SEC_TOOLTIP = "3. Tooltip UI/UX-Anpassung",
    CFG_TT_ENABLE = "Profit-Tooltips aktivieren",
    CFG_TT_COMPACT = "Kompakter 1-Zeilen-Tooltip-Modus",
    CFG_TT_COMPACT_TT = "Zeigt Urteil, AH-Preis, Reingewinn und 1x Break-Even auf einer Zeile.",
    CFG_TT_MOD = "Zusatztaste",
    MOD_NONE = "KEINE",
    CFG_TT_VERDICT = "Urteil-Kopfzeile anzeigen",
    CFG_TT_VENDOR_SELL = "Händlerverkaufspreis anzeigen",
    CFG_TT_VENDOR_BUY = "Händlerkaufpreis anzeigen",
    CFG_TT_VENDOR_SRC = "Händlerquelle & Vertrauens-Badge anzeigen",
    CFG_TT_AH_BUYOUT = "AH Min-Sofortkauf & Scan-Alter anzeigen",
    CFG_TT_NET_PROFIT = "Reingewinn & ROI % anzeigen",
    CFG_TT_BREAK_EVEN = "1x-Risiko Break-Even anzeigen",
    CFG_TT_TARGET_PRICE = "Ziel-ROI-Preis anzeigen",
    CFG_TT_DEPOSIT = "Geschätzte Stack-Anzahlung anzeigen",
    CFG_TT_ALERTS = "Warnungen (Liquidität / Köder) anzeigen",

    CFG_SEC_BAR = "4. AH-Leiste UI/UX-Anpassung",
    CFG_BAR_SHOW = "Auktionshaus-Leiste anzeigen",
    CFG_BAR_LOCK = "Position sperren",
    CFG_BAR_ADVISOR = "Live-Verkaufsberater anzeigen",
    CFG_BAR_CLAM_BTN = "Muschel-Schalter",
    CFG_BAR_SCAN_BTN = "Scan-Button",
    CFG_BAR_SCALE = "Skalierung",
    CFG_BAR_ALPHA = "Deckkraft",

    CFG_RESET_BAR_POS = "AH-Leiste zurücksetzen",
    CFG_RESET_DEFAULTS = "Alle Standards zurücksetzen",
    CFG_CLOSE = "Schließen",

    -- Chat & Alerts
    MSG_LOADED = "Geladen v%s (ToS-konform, Auto-Muscheln: %s, Sprache: %s). /fah config für UI.",
    MSG_CLAM_ENABLED = "Auto-Muschel-Öffner: |cff10b981AKTIVIERT|r",
    MSG_CLAM_DISABLED = "Auto-Muschel-Öffner: |cfff43f5eDEAKTIVIERT|r",
    MSG_CLAM_BLOCKED_WINDOW = "Schließe Händler/AH/Bank/Post, bevor Muscheln geöffnet werden.",
    MSG_CLAM_NO_SLOTS = "Auto-Muschel pausiert: mindestens %d freie(r) Taschenplatz/-plätze nötig.",
    MSG_CLAM_OPENING = "Öffne Muschel: %s",
    MSG_PEARL_DROP = "|cff10b981[PERLEN-DROP!]|r %s%s",
    MSG_BAR_POS_RESET = "Position der AH-Leiste zurückgesetzt.",
    MSG_DEFAULTS_RESET = "Alle Einstellungen auf Standard zurückgesetzt (Auto-Muscheln: AN).",
    MSG_LANG_SET = "Sprache geändert auf: %s",
    MSG_LANG_USAGE = "Verwendung: /fah lang [auto|en|de]",
    ON = "AN",
    OFF = "AUS",
})
