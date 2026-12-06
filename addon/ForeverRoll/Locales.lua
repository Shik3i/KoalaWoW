local _, Addon = ...

local format, tostring, select = string.format, tostring, select

local LOCALES = {
    enUS = {
        ADDON_TITLE = "ForeverRoll",
        ADDON_SUBTITLE = "Animated d100 Roll Stage & Dungeon Loot History",

        -- Roll types & outcomes
        ROLL_NEED = "Need",
        ROLL_GREED = "Greed",
        ROLL_DE = "Disenchant",
        ROLL_PASS = "Pass",
        ROLL_PENDING = "Rolling...",
        ROLL_ALL_PASSED = "All Passed",
        ROLL_DIRECT_LOOT = "Direct Loot",
        ROLL_CUSTOM = "Custom Roll",
        ROLL_DEATHROLL = "Deathroll",
        ROLL_WINNER = "Winner",
        ROLL_TIEBREAK = "Tie-Break",
        ROLL_WON_BY = "Won by %s (%s)",
        ROLL_WON_SIMPLE = "Won by %s",
        ROLL_LOST_DEATHROLL = "%s hit 1 — Lost!",
        ROLL_NEXT_LIMIT = "Next: 1-%d",
        ROLL_SECONDS_LEFT = "%ds left",
        ROLL_WAITING_PLAYERS = "Waiting for rolls...",

        -- Buttons & tooltips
        BTN_NEED_TT = "Roll Need on this item",
        BTN_GREED_TT = "Roll Greed on this item",
        BTN_DE_TT = "Roll Disenchant on this item",
        BTN_PASS_TT = "Pass on this item",
        BTN_UNAVAILABLE = "Not eligible for this roll option",
        BTN_CLOSE = "Dismiss card",

        -- Stage / Anchor
        STAGE_ANCHOR = "ForeverRoll Stage (Drag to move)",
        STAGE_LOCKED_MSG = "Roll stage locked.",
        STAGE_UNLOCKED_MSG = "Roll stage unlocked. Drag the green bar to move.",
        STAGE_POS_RESET = "Roll stage position reset.",

        -- Minimap
        MINIMAP_TT_TITLE = "ForeverRoll",
        MINIMAP_TT_LMB = "Left-Click: Open Loot & Roll History",
        MINIMAP_TT_RMB = "Right-Click: Open Settings",
        MINIMAP_TT_SHIFT = "Shift-Click: Lock / Unlock Roll Stage",

        -- Tabs (Config)
        TAB_BEHAVIOR = "Behavior",
        TAB_APPEARANCE = "Appearance",
        TAB_POSITION = "Position & Test",
        TAB_HISTORY = "History & Profile",

        -- Config: Behavior
        SEC_GENERAL = "General & Blizzard Replacement",
        CFG_ENABLED = "Enable ForeverRoll",
        CFG_ENABLED_TT = "Master toggle for live roll tracking and animations.",
        CFG_REPLACE_BLIZZ = "Replace Blizzard Roll Frames",
        CFG_REPLACE_BLIZZ_TT = "Hides default Blizzard Need/Greed popups and lets you roll directly inside ForeverRoll cards.",
        CFG_AUTOCONFIRM_BOP = "Auto-confirm Bind on Pickup rolls",
        CFG_AUTOCONFIRM_BOP_TT = "Automatically confirms BoP roll dialogs when clicking Need/Greed/Disenchant.",
        CFG_HIDE_COMBAT = "Hide stage during combat",
        CFG_HIDE_COMBAT_TT = "Temporarily hides active roll cards while in combat (rolls are still recorded).",

        SEC_TRACKING = "Tracked Events & Filters",
        CFG_SHOW_ITEM_ROLLS = "Show Item Rolls (Need/Greed/Pass)",
        CFG_SHOW_ITEM_ROLLS_TT = "Shows animated roll cards whenever a group item roll starts.",
        CFG_SHOW_CUSTOM_ROLLS = "Show /roll & Custom Ranges",
        CFG_SHOW_CUSTOM_ROLLS_TT = "Displays animated cards for /roll 100 and custom range rolls.",
        CFG_SHOW_DEATHROLLS = "Show Deathroll Chains",
        CFG_SHOW_DEATHROLLS_TT = "Detects and tracks 1-N -> R -> ... -> 1 Deathroll chains live.",
        CFG_TRACK_DIRECT_LOOT = "Save Direct Dungeon Loot (without rolls)",
        CFG_TRACK_DIRECT_LOOT_TT = "Records items looted directly without a group roll into dungeon history.",
        CFG_MIN_QUALITY = "Min Direct Loot Quality",
        CFG_MIN_QUALITY_TT = "Minimum item quality required to log direct loot.",
        CFG_GROUP_FILTER = "Context Filter",
        CFG_GROUP_FILTER_TT = "Choose whether ForeverRoll is active everywhere, only in groups/raids, or only in instances.",
        CFG_AUTOHIDE_SEC = "Card Auto-Hide Delay",
        CFG_AUTOHIDE_SEC_TT = "Seconds before a settled card fades away (0 = keep until closed manually).",
        CFG_DEATHROLL_TIMEOUT = "Deathroll Chain Timeout",
        CFG_DEATHROLL_TIMEOUT_TT = "Maximum seconds between consecutive Deathroll turns before a chain expires.",

        SEC_SOUNDS = "Sound Effects",
        CFG_SOUND_ENABLED = "Enable Sound Effects",
        CFG_SOUND_ENABLED_TT = "Master toggle for all ForeverRoll sound effects.",
        CFG_SOUND_WIN = "Play sound when you win an item",
        CFG_SOUND_WIN_TT = "Plays a celebratory sound when you win a loot roll.",
        CFG_SOUND_CRIT100 = "Play sound on 100 Crit roll",
        CFG_SOUND_CRIT100_TT = "Plays a special sound when someone rolls a natural 100.",
        CFG_SOUND_FAIL1 = "Play sound on 1 / Deathroll loss",
        CFG_SOUND_FAIL1_TT = "Plays an alert sound on a natural 1 or Deathroll loss.",

        -- Config: Appearance
        SEC_STYLE = "Theme & Dimensions",
        CFG_THEME = "Visual Theme",
        CFG_THEME_TT = "Switches the color palette of roll cards.",
        CFG_SCALE = "Stage Scale",
        CFG_SCALE_TT = "Scales the roll stage and all active cards.",
        CFG_ALPHA = "Card Opacity",
        CFG_ALPHA_TT = "Controls background opacity of roll cards.",
        CFG_CARD_WIDTH = "Card Width",
        CFG_CARD_WIDTH_TT = "Adjusts horizontal width of roll cards in pixels.",
        CFG_COMPACT = "Compact Mode (minimal padding)",
        CFG_COMPACT_TT = "Reduces vertical spacing between cards and lines.",
        CFG_GROW_DIR = "Stack Direction",
        CFG_GROW_DIR_TT = "Choose whether new cards stack downwards or upwards from the anchor.",
        CFG_MAX_CARDS = "Max Visible Cards",
        CFG_MAX_CARDS_TT = "Maximum number of roll cards shown simultaneously.",

        SEC_ANIM = "d100 Die & Details",
        CFG_ANIM_DUR = "Dice Animation Duration",
        CFG_ANIM_DUR_TT = "Duration of the d100 spin and number scramble before locking in.",
        CFG_DIE_SPIN = "Enable d100 Spin & Ring Animation",
        CFG_DIE_SPIN_TT = "Enables the rotating polyhedral die, arcane ring, and settle bounce.",
        CFG_GLOW = "Enable Winner & Crit Glow",
        CFG_GLOW_TT = "Adds a radial glow halo for winners, 100 crits, and Deathroll losses.",
        CFG_CLASS_COLORS = "Use Class Colors for Player Names",
        CFG_CLASS_COLORS_TT = "Colors player names by their WoW class in cards and history.",
        CFG_PARTICIPANTS = "Show All Participant Rolls on Card",
        CFG_PARTICIPANTS_TT = "Lists every player's Need/Greed/DE/Pass choice and roll directly on the card.",

        -- Config: Position & Tests
        SEC_POS = "Stage Position & HUD",
        CFG_STAGE_LOCKED = "Lock Roll Stage Position",
        CFG_STAGE_LOCKED_TT = "Hides the green drag bar and locks the roll stage in place.",
        CFG_MINIMAP_BTN = "Show Minimap Button",
        CFG_MINIMAP_BTN_TT = "Toggles the draggable d100 button around your minimap.",
        BTN_NUDGE_LEFT = "X -10",
        BTN_NUDGE_RIGHT = "X +10",
        BTN_NUDGE_UP = "Y +10",
        BTN_NUDGE_DOWN = "Y -10",
        BTN_RESET_POS = "Reset Position",

        SEC_TESTS = "Live Simulator (Solo Testing)",
        BTN_TEST_ITEM = "Simulate Item Roll",
        BTN_TEST_CUSTOM = "Simulate /roll 100",
        BTN_TEST_DEATHROLL = "Simulate Deathroll",
        BTN_OPEN_HISTORY = "Open History Browser",

        -- Config: History & Profile
        SEC_LOCALE = "Language & Storage",
        CFG_LOCALE = "Addon Language",
        CFG_MAX_RUNS = "Max Saved Dungeon Runs",
        CFG_MAX_CUSTOM = "Max Saved Custom Rolls",
        BTN_PRUNE_NOW = "Prune Old Entries",
        BTN_CLEAR_HISTORY = "Clear All History",
        BTN_CLEAR_CONFIRM = "Click again to confirm!",
        BTN_RESET_DEFAULTS = "Reset Settings to Defaults",
        CFG_LOCALE_TT = "Switches the addon UI language immediately.",
        CFG_MAX_RUNS_TT = "Maximum number of dungeon runs kept in SavedVariables.",
        CFG_MAX_CUSTOM_TT = "Maximum number of /roll and Deathroll sessions kept.",
        MSG_HISTORY_PRUNED = "Old history entries pruned.",
        MSG_HISTORY_CLEARED = "All roll & dungeon loot history cleared.",
        MSG_SETTINGS_RESET = "All settings reset to defaults.",

        -- Enum labels
        FILTER_ALL = "Everywhere",
        FILTER_GROUP = "Group / Raid Only",
        FILTER_INSTANCE = "Dungeons & Raids Only",
        GROW_DOWN = "Downwards",
        GROW_UP = "Upwards",
        THEME_MIDNIGHT = "Midnight Slate",
        THEME_CLASSIC_GOLD = "Classic Gold",
        THEME_ARCANE = "Arcane Violet",
        THEME_EMERALD = "Emerald Loot",
        LOCALE_AUTO = "Auto (Client)",
        LOCALE_DE = "Deutsch",
        LOCALE_EN = "English",
        QUALITY_0 = "Poor (Gray)",
        QUALITY_1 = "Common (White)",
        QUALITY_2 = "Uncommon (Green)",
        QUALITY_3 = "Rare (Blue)",
        QUALITY_4 = "Epic (Purple)",

        -- History UI
        HIST_TITLE = "ForeverRoll — Loot & Dice History",
        HIST_TAB_RUNS = "Dungeon Runs",
        HIST_TAB_CUSTOM = "Custom & Deathrolls",
        HIST_TAB_STATS = "Statistics",
        HIST_SEARCH = "Search:",
        HIST_ALL_QUALITIES = "All Qualities",
        HIST_ALL_TYPES = "All Types",
        HIST_NO_RUNS = "No dungeon runs or loot recorded yet.\nUse 'Simulate Item Roll' in Settings to preview!",
        HIST_NO_CUSTOM = "No custom /roll or Deathroll sessions recorded yet.",
        HIST_SELECT_RUN = "Select a run on the left to inspect all items and rolls.",
        HIST_SELECT_CUSTOM = "Select a roll session on the left to inspect details.",
        HIST_RUN_ITEMS = "%d items",
        HIST_OPEN_WORLD = "Open World / City",
        HIST_BOSS_UNKNOWN = "Trash / Chest",
        HIST_PARTICIPANTS = "Participants:",
        HIST_STATS_TITLE = "Your Roll & Loot Summary",
        HIST_STAT_RUNS = "Saved Runs",
        HIST_STAT_ITEMS = "Total Logged Items",
        HIST_STAT_WINS = "Items Won (Rolls)",
        HIST_STAT_AVG_ROLL = "Average d100 Roll",
        HIST_STAT_CRIT100 = "Natural 100s",
        HIST_STAT_FAIL1 = "Natural 1s",
        HIST_STAT_DEATHROLL = "Deathrolls (Won / Lost)",

        -- Slash help
        HELP_HEADER = "ForeverRoll commands:",
        HELP_CONFIG = "/fr config — Open customization settings",
        HELP_HISTORY = "/fr history — Open dungeon & roll history",
        HELP_LOCK = "/fr lock | unlock — Lock or unlock the roll stage",
        HELP_TEST = "/fr test | testitem | testroll | testdeathroll — Trigger live animations",
        HELP_RESET = "/fr resetpos — Reset roll stage position",
    },

    deDE = {
        ADDON_TITLE = "ForeverRoll",
        ADDON_SUBTITLE = "Animiertes d100-Roll-Overlay & Dungeon-Loot-Historie",

        -- Roll types & outcomes
        ROLL_NEED = "Bedarf",
        ROLL_GREED = "Gier",
        ROLL_DE = "Entzaubern",
        ROLL_PASS = "Verzicht",
        ROLL_PENDING = "Würfelt...",
        ROLL_ALL_PASSED = "Alle verzichtet",
        ROLL_DIRECT_LOOT = "Direktloot",
        ROLL_CUSTOM = "Custom-Roll",
        ROLL_DEATHROLL = "Deathroll",
        ROLL_WINNER = "Gewinner",
        ROLL_TIEBREAK = "Gleichstand",
        ROLL_WON_BY = "Gewonnen: %s (%s)",
        ROLL_WON_SIMPLE = "Gewonnen: %s",
        ROLL_LOST_DEATHROLL = "%s würfelt 1 — Verloren!",
        ROLL_NEXT_LIMIT = "Nächster: 1-%d",
        ROLL_SECONDS_LEFT = "Noch %ds",
        ROLL_WAITING_PLAYERS = "Warte auf Würfe...",

        -- Buttons & tooltips
        BTN_NEED_TT = "Bedarf auf diesen Gegenstand würfeln",
        BTN_GREED_TT = "Gier auf diesen Gegenstand würfeln",
        BTN_DE_TT = "Entzaubern auf diesen Gegenstand würfeln",
        BTN_PASS_TT = "Auf diesen Gegenstand verzichten",
        BTN_UNAVAILABLE = "Für diesen Wurf nicht berechtigt",
        BTN_CLOSE = "Karte schließen",

        -- Stage / Anchor
        STAGE_ANCHOR = "ForeverRoll Bühne (Ziehen zum Verschieben)",
        STAGE_LOCKED_MSG = "Roll-Bühne gesperrt.",
        STAGE_UNLOCKED_MSG = "Roll-Bühne entsperrt. Ziehe die grüne Leiste zum Verschieben.",
        STAGE_POS_RESET = "Position der Roll-Bühne zurückgesetzt.",

        -- Minimap
        MINIMAP_TT_TITLE = "ForeverRoll",
        MINIMAP_TT_LMB = "Linksklick: Loot- & Roll-Historie öffnen",
        MINIMAP_TT_RMB = "Rechtsklick: Einstellungen öffnen",
        MINIMAP_TT_SHIFT = "Shift-Klick: Roll-Bühne sperren / entsperren",

        -- Tabs (Config)
        TAB_BEHAVIOR = "Verhalten",
        TAB_APPEARANCE = "Aussehen",
        TAB_POSITION = "Position & Test",
        TAB_HISTORY = "Historie & Profil",

        -- Config: Behavior
        SEC_GENERAL = "Allgemein & Blizzard-Ersatz",
        CFG_ENABLED = "ForeverRoll aktivieren",
        CFG_ENABLED_TT = "Hauptschalter für Live-Roll-Tracking und Animationen.",
        CFG_REPLACE_BLIZZ = "Blizzard-Rollfenster komplett ersetzen",
        CFG_REPLACE_BLIZZ_TT = "Blendet die Standard-Bedarf/Gier-Fenster aus und zeigt Buttons direkt in den ForeverRoll-Karten.",
        CFG_AUTOCONFIRM_BOP = "Seelengebunden (BoP) automatisch bestätigen",
        CFG_AUTOCONFIRM_BOP_TT = "Bestätigt BoP-Dialoge automatisch beim Klick auf Bedarf/Gier/Entzaubern.",
        CFG_HIDE_COMBAT = "Bühne im Kampf ausblenden",
        CFG_HIDE_COMBAT_TT = "Versteckt aktive Roll-Karten im Kampf (Ereignisse werden weiter aufgezeichnet).",

        SEC_TRACKING = "Aufzeichnung & Filter",
        CFG_SHOW_ITEM_ROLLS = "Item-Rolls anzeigen (Bedarf/Gier/Verzicht)",
        CFG_SHOW_ITEM_ROLLS_TT = "Zeigt animierte Karten bei jedem Gruppen-Item-Roll.",
        CFG_SHOW_CUSTOM_ROLLS = "/roll & Custom-Bereiche anzeigen",
        CFG_SHOW_CUSTOM_ROLLS_TT = "Zeigt animierte Karten für /roll 100 und beliebige Custom-Bereiche.",
        CFG_SHOW_DEATHROLLS = "Deathroll-Ketten anzeigen",
        CFG_SHOW_DEATHROLLS_TT = "Erkennt und verfolgt 1-N -> R -> ... -> 1 Deathroll-Ketten live.",
        CFG_TRACK_DIRECT_LOOT = "Direktloot im Dungeon speichern (ohne Roll)",
        CFG_TRACK_DIRECT_LOOT_TT = "Speichert Items, die direkt ohne Würfeln gelootet wurden, in der Run-Historie.",
        CFG_MIN_QUALITY = "Min. Qualität für Direktloot",
        CFG_MIN_QUALITY_TT = "Mindest-Qualität für das Speichern von Direktloot.",
        CFG_GROUP_FILTER = "Kontext-Filter",
        CFG_GROUP_FILTER_TT = "Legt fest, ob ForeverRoll überall, nur in Gruppe/Raid oder nur in Instanzen aktiv ist.",
        CFG_AUTOHIDE_SEC = "Auto-Ausblenden nach Ergebnis",
        CFG_AUTOHIDE_SEC_TT = "Sekunden bis eine fertige Karte ausgeblendet wird (0 = manuell schließen).",
        CFG_DEATHROLL_TIMEOUT = "Deathroll-Ketten-Timeout",
        CFG_DEATHROLL_TIMEOUT_TT = "Maximale Sekunden zwischen zwei Deathroll-Zügen, bevor eine Kette endet.",

        SEC_SOUNDS = "Soundeffekte",
        CFG_SOUND_ENABLED = "Soundeffekte aktivieren",
        CFG_SOUND_ENABLED_TT = "Hauptschalter für alle ForeverRoll-Soundeffekte.",
        CFG_SOUND_WIN = "Sound bei gewonnenem Item",
        CFG_SOUND_WIN_TT = "Spielt einen Sound ab, wenn du einen Item-Roll gewinnst.",
        CFG_SOUND_CRIT100 = "Sound bei einer gewürfelten 100",
        CFG_SOUND_CRIT100_TT = "Spielt einen besonderen Sound bei einer natürlichen 100.",
        CFG_SOUND_FAIL1 = "Sound bei einer 1 / Deathroll-Niederlage",
        CFG_SOUND_FAIL1_TT = "Spielt einen Warnton bei einer 1 oder verlorener Deathroll-Runde.",

        -- Config: Appearance
        SEC_STYLE = "Theme & Größe",
        CFG_THEME = "Farb-Theme",
        CFG_THEME_TT = "Wechselt die Farbpalette der Roll-Karten.",
        CFG_SCALE = "Skalierung",
        CFG_SCALE_TT = "Skaliert die Roll-Bühne und alle aktiven Karten.",
        CFG_ALPHA = "Transparenz",
        CFG_ALPHA_TT = "Steuert die Hintergrund-Deckkraft der Roll-Karten.",
        CFG_CARD_WIDTH = "Kartenbreite",
        CFG_CARD_WIDTH_TT = "Passt die Breite der Roll-Karten in Pixeln an.",
        CFG_COMPACT = "Kompaktmodus (weniger Abstand)",
        CFG_COMPACT_TT = "Verringert vertikale Abstände zwischen Karten und Zeilen.",
        CFG_GROW_DIR = "Wachstumsrichtung",
        CFG_GROW_DIR_TT = "Bestimmt, ob neue Karten nach unten oder oben gestapelt werden.",
        CFG_MAX_CARDS = "Max. sichtbare Karten",
        CFG_MAX_CARDS_TT = "Maximale Anzahl gleichzeitig angezeigter Roll-Karten.",

        SEC_ANIM = "d100-Würfel & Details",
        CFG_ANIM_DUR = "Würfel-Animationsdauer",
        CFG_ANIM_DUR_TT = "Dauer der d100-Drehung und des Zahlendurchlaufs bis zum Einrasten.",
        CFG_DIE_SPIN = "d100-Drehung & Runenring aktivieren",
        CFG_DIE_SPIN_TT = "Aktiviert den drehenden d100-Würfel, Runenring und Einrast-Bounce.",
        CFG_GLOW = "Gewinner- & Crit-Glow aktivieren",
        CFG_GLOW_TT = "Zeigt einen Leucht-Halo bei Gewinnern, 100er-Crits und Deathroll-Niederlagen.",
        CFG_CLASS_COLORS = "Klassenfarben für Spielernamen",
        CFG_CLASS_COLORS_TT = "Färbt Spielernamen in Karten und Historie nach ihrer Klasse ein.",
        CFG_PARTICIPANTS = "Alle Teilnehmer-Würfe auf Karte zeigen",
        CFG_PARTICIPANTS_TT = "Zeigt Bedarf/Gier/Entzaubern/Verzicht und Würfelzahl jedes Spielers direkt an.",

        -- Config: Position & Tests
        SEC_POS = "Position & Minimap",
        CFG_STAGE_LOCKED = "Position der Roll-Bühne sperren",
        CFG_STAGE_LOCKED_TT = "Blendet die grüne Zieh-Leiste aus und fixiert die Roll-Bühne.",
        CFG_MINIMAP_BTN = "Minimap-Button anzeigen",
        CFG_MINIMAP_BTN_TT = "Blendet den verschiebbaren d100-Button an der Minimap ein oder aus.",
        BTN_NUDGE_LEFT = "X -10",
        BTN_NUDGE_RIGHT = "X +10",
        BTN_NUDGE_UP = "Y +10",
        BTN_NUDGE_DOWN = "Y -10",
        BTN_RESET_POS = "Position zurücksetzen",

        SEC_TESTS = "Live-Simulator (Solo-Test)",
        BTN_TEST_ITEM = "Item-Roll simulieren",
        BTN_TEST_CUSTOM = "/roll 100 simulieren",
        BTN_TEST_DEATHROLL = "Deathroll simulieren",
        BTN_OPEN_HISTORY = "Historie öffnen",

        -- Config: History & Profile
        SEC_LOCALE = "Sprache & Speicher",
        CFG_LOCALE = "Addon-Sprache",
        CFG_MAX_RUNS = "Max. gespeicherte Dungeon-Runs",
        CFG_MAX_CUSTOM = "Max. gespeicherte Custom-Rolls",
        BTN_PRUNE_NOW = "Alte Einträge bereinigen",
        BTN_CLEAR_HISTORY = "Gesamte Historie löschen",
        BTN_CLEAR_CONFIRM = "Nochmal klicken zum Bestätigen!",
        BTN_RESET_DEFAULTS = "Einstellungen zurücksetzen",
        CFG_LOCALE_TT = "Wechselt die Sprache der Addon-Oberfläche sofort.",
        CFG_MAX_RUNS_TT = "Maximale Anzahl gespeicherter Dungeon-Runs in SavedVariables.",
        CFG_MAX_CUSTOM_TT = "Maximale Anzahl gespeicherter /roll- und Deathroll-Runden.",
        MSG_HISTORY_PRUNED = "Alte Historien-Einträge bereinigt.",
        MSG_HISTORY_CLEARED = "Gesamte Roll- & Dungeon-Historie gelöscht.",
        MSG_SETTINGS_RESET = "Alle Einstellungen auf Standard zurückgesetzt.",

        -- Enum labels
        FILTER_ALL = "Überall",
        FILTER_GROUP = "Nur Gruppe / Raid",
        FILTER_INSTANCE = "Nur Dungeons & Raids",
        GROW_DOWN = "Nach unten",
        GROW_UP = "Nach oben",
        THEME_MIDNIGHT = "Midnight Slate",
        THEME_CLASSIC_GOLD = "Classic Gold",
        THEME_ARCANE = "Arkan-Violett",
        THEME_EMERALD = "Smaragd-Loot",
        LOCALE_AUTO = "Auto (Client)",
        LOCALE_DE = "Deutsch",
        LOCALE_EN = "English",
        QUALITY_0 = "Schlecht (Grau)",
        QUALITY_1 = "Gewöhnlich (Weiß)",
        QUALITY_2 = "Ungewöhnlich (Grün)",
        QUALITY_3 = "Selten (Blau)",
        QUALITY_4 = "Episch (Lila)",

        -- History UI
        HIST_TITLE = "ForeverRoll — Loot- & Würfel-Historie",
        HIST_TAB_RUNS = "Dungeon-Runs",
        HIST_TAB_CUSTOM = "Custom & Deathrolls",
        HIST_TAB_STATS = "Statistiken",
        HIST_SEARCH = "Suche:",
        HIST_ALL_QUALITIES = "Alle Qualitäten",
        HIST_ALL_TYPES = "Alle Typen",
        HIST_NO_RUNS = "Noch keine Dungeon-Runs oder Items aufgezeichnet.\nNutze 'Item-Roll simulieren' in den Einstellungen für eine Vorschau!",
        HIST_NO_CUSTOM = "Noch keine Custom-/Deathrolls aufgezeichnet.",
        HIST_SELECT_RUN = "Wähle links einen Run, um alle Items und Würfe anzuzeigen.",
        HIST_SELECT_CUSTOM = "Wähle links einen Wurf-Eintrag für Details.",
        HIST_RUN_ITEMS = "%d Items",
        HIST_OPEN_WORLD = "Offene Welt / Stadt",
        HIST_BOSS_UNKNOWN = "Trash / Truhe",
        HIST_PARTICIPANTS = "Teilnehmer:",
        HIST_STATS_TITLE = "Deine Würfel- & Loot-Statistik",
        HIST_STAT_RUNS = "Gespeicherte Runs",
        HIST_STAT_ITEMS = "Erfasste Items gesamt",
        HIST_STAT_WINS = "Gewonnene Item-Rolls",
        HIST_STAT_AVG_ROLL = "Durchschnittlicher d100-Wurf",
        HIST_STAT_CRIT100 = "Gewürfelte 100er",
        HIST_STAT_FAIL1 = "Gewürfelte 1er",
        HIST_STAT_DEATHROLL = "Deathrolls (Sieg / Niederlage)",

        -- Slash help
        HELP_HEADER = "ForeverRoll Befehle:",
        HELP_CONFIG = "/fr config — Einstellungen öffnen",
        HELP_HISTORY = "/fr history — Dungeon- & Roll-Historie öffnen",
        HELP_LOCK = "/fr lock | unlock — Roll-Bühne sperren oder entsperren",
        HELP_TEST = "/fr test | testitem | testroll | testdeathroll — Live-Animation testen",
        HELP_RESET = "/fr resetpos — Position der Roll-Bühne zurücksetzen",
    },
}

function Addon:GetLocale()
    local cfg = ForeverRollDB and ForeverRollDB.config
    local choice = cfg and cfg.locale or "AUTO"
    if choice == "deDE" or choice == "enUS" then
        return choice
    end
    local client = GetLocale and GetLocale() or "enUS"
    if client == "deDE" then
        return "deDE"
    end
    return "enUS"
end

function Addon:L(key, ...)
    local loc = self:GetLocale()
    local tbl = LOCALES[loc] or LOCALES.enUS
    local str = tbl[key] or LOCALES.enUS[key] or key
    if select("#", ...) > 0 then
        return format(str, ...)
    end
    return str
end
