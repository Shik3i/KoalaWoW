local _, Addon = ...

local format, select, pairs, ipairs, type, tostring, random =
    string.format, select, pairs, ipairs, type, tostring, math.random

Addon.Locales = Addon.Locales or {}
Addon.SupportedLocales = { "AUTO", "enUS", "deDE" }
Addon.SupportedPersonas = { "STCU", "SILENCE", "CLAMSLAM", "CLAMAGEDDON", "MOTHER", "SHUCK" }

Addon.CLAM_CATALOG = {
    [5523] = { name = "Small Barnacled Clam", nameDE = "Kleine bärtige Muschel" },
    [5524] = { name = "Thick-shelled Clam", nameDE = "Dickschalige Muschel" },
    [7973] = { name = "Big-mouth Clam", nameDE = "Großmaulmuschel" },
    [15874] = { name = "Soft-shelled Clam", nameDE = "Weichschalige Muschel" },
    [24476] = { name = "Jaggal Clam", nameDE = "Jaggalmuschel" },
}

Addon.PEARL_CATALOG = {
    [5498] = { name = "Small Lustrous Pearl", nameDE = "Kleine schimmernde Perle" },
    [5500] = { name = "Iridescent Pearl", nameDE = "Schillernde Perle" },
    [7971] = { name = "Black Pearl", nameDE = "Schwarze Perle" },
    [13926] = { name = "Golden Pearl", nameDE = "Goldene Perle" },
    [24478] = { name = "Jaggal Pearl", nameDE = "Jaggalperle" },
    [24479] = { name = "Shadow Pearl", nameDE = "Schattenperle" },
}

Addon.Personas = {
    STCU = {
        enUS = {
            title = "Shut the Clam Up!",
            prefix = "[ShutTheClamUp]",
            tagline = "Your bags called. They want their slots back.",
        },
        deDE = {
            title = "Shut the Clam Up! — Klappe zu, Muschel tot!",
            prefix = "[KlappeZuMuschel]",
            tagline = "Dein Rucksack hat angerufen. Er will seine Plätze zurück.",
        },
    },
    SILENCE = {
        enUS = {
            title = "Silence of the Clams",
            prefix = "[SilenceOfTheClams]",
            tagline = "Hello, Clarice... another clam has stopped screaming.",
        },
        deDE = {
            title = "Das Schweigen der Muscheln",
            prefix = "[SchweigenDerMuscheln]",
            tagline = "Hallo Clarice... schon wieder eine Muschel verstummt.",
        },
    },
    CLAMSLAM = {
        enUS = {
            title = "Clam Slam — Get Shucked!",
            prefix = "[ClamSlam]",
            tagline = "No mercy for mollusks. Straight into the frying pan.",
        },
        deDE = {
            title = "Clam Slam — Ausgeperlt!",
            prefix = "[ClamSlam]",
            tagline = "Keine Gnade für Schalentiere. Ab in die Pfanne.",
        },
    },
    CLAMAGEDDON = {
        enUS = {
            title = "Clamageddon: Shell Shocked",
            prefix = "[Clamageddon]",
            tagline = "Tactical bag-clearing ordinance deployed.",
        },
        deDE = {
            title = "Clamageddon: Schalen-Schock",
            prefix = "[Clamageddon]",
            tagline = "Taktische Rucksack-Räumung erfolgreich eingeleitet.",
        },
    },
    MOTHER = {
        enUS = {
            title = "Mother of Pearl!",
            prefix = "[MotherOfPearl]",
            tagline = "99% Tangy Clam Meat, 1% pure Golden Pearl hopium.",
        },
        deDE = {
            title = "Perlen vor die Murlocs!",
            prefix = "[PerlenVorMurlocs]",
            tagline = "99% Würziges Muschelfleisch, 1% reines Goldperlen-Hopium.",
        },
    },
    SHUCK = {
        enUS = {
            title = "Shuck Around & Find Out",
            prefix = "[ShuckAround]",
            tagline = "Uninvited clams get crack-a-lackin' immediately.",
        },
        deDE = {
            title = "Muschel dich nicht ein!",
            prefix = "[MuschelDichNichtEin]",
            tagline = "Wer den Beutel verstopft, wird gnadenlos aufgehebelt.",
        },
    },
}

Addon.Puns = {
    OPEN = {
        enUS = {
            "Another mollusk silenced.",
            "Shell yeah! Reclaiming bag real estate.",
            "Shucked and loaded.",
            "Keep calm and clam on.",
            "Evicting squatters from Bag #1.",
        },
        deDE = {
            "Wieder ein Schalentier zum Schweigen gebracht.",
            "Klappe zu, Perle her!",
            "Knack und back — Platz im Beutel!",
            "Murlocs hassen diesen einfachen Trick.",
            "Zwangsräumung im Rucksack erfolgreich.",
        },
    },
    PEARL = {
        enUS = {
            "Oooooh, shiny!",
            "Quit your day job, we're pearl diving now!",
            "Shell-ebration time!",
            "RNGesus smiled upon thy seafood.",
        },
        deDE = {
            "Glänzt besser als meine Rüstung!",
            "Kündige den Farmjob — wir sind jetzt Perlentaucher!",
            "Schalentier-Jackpot geknackt!",
            "Der Meeresboden liefert ab!",
        },
    },
}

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
    local cfg = ShutTheClamUpDB and ShutTheClamUpDB.config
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

function Addon:GetPersonaInfo()
    local cfg = ShutTheClamUpDB and ShutTheClamUpDB.config
    local id = (cfg and cfg.persona) or "STCU"
    local entry = self.Personas[id] or self.Personas.STCU
    local loc = self:IsGerman() and "deDE" or "enUS"
    return entry[loc] or entry.enUS
end

function Addon:GetRandomPun(kind)
    local group = self.Puns[kind]
    if not group then
        return nil
    end
    local loc = self:IsGerman() and "deDE" or "enUS"
    local list = group[loc] or group.enUS
    if not list or #list == 0 then
        return nil
    end
    return list[random(1, #list)]
end

function Addon:GetLocalizedClamName(itemID)
    local info = self.CLAM_CATALOG[itemID]
    if not info then
        return "Item #" .. tostring(itemID)
    end
    if self:IsGerman() and info.nameDE then
        return info.nameDE
    end
    return info.name
end

function Addon:GetLocalizedPearlName(itemID)
    local info = self.PEARL_CATALOG[itemID]
    if not info then
        return "Pearl #" .. tostring(itemID)
    end
    if self:IsGerman() and info.nameDE then
        return info.nameDE
    end
    return info.name
end

-- ================= ENGLISH (DEFAULT / FALLBACK) =================
Addon:RegisterLocale("enUS", {
    CFG_TITLE = "|cff38bdf8%s|r — Settings & Shucking Desk",
    CFG_LANG_BTN = "Lang",
    CFG_PERSONA_BTN = "Theme",
    LANG_AUTO = "Auto (Client)",
    LANG_EN = "English",
    LANG_DE = "Deutsch",

    CFG_SEC_AUTO = "1. Clam Engine",
    CFG_ENABLE = "Engine on (a click opens a clam)",
    CFG_ENABLE_TT = "While the engine is on, the HUD button, the button here and /stcu shuck may open a whitelisted clam. Nothing opens by itself unless the automatic mode is switched on below.",
    CFG_AUTO_OPEN = "Automatic mode: open on bag updates",
    CFG_AUTO_OPEN_TT = "Off by default. An addon that uses items without a click is what the addon policy forbids, so this is an explicit opt-in and capped per session. While it runs, every open still waits for a safe moment (no window, no combat, no cast, no loot open).",
    CFG_AUTO_LIMIT = "Auto limit",
    CFG_AUTOLOOT = "Loot the opened clam for me",
    CFG_AUTOLOOT_TT = "Takes the contents out of the clam's loot window. Off: the window stays open for you.",
    CFG_PEARLS = "Announce pearls in chat",
    CFG_PEARLS_TT = "Prints a highlighted line when pearls arrive in the bags.",
    CFG_VERBOSE = "Chat line for every clam opened",
    CFG_VERBOSE_TT = "Prints a chat line each time a clam is opened.",
    CFG_PUNS = "Funny pun & flavor-text quips",
    CFG_PUNS_TT = "Adds cheeky clam jokes to shucking & pearl announcements.",
    CFG_SOUND = "Play chime sound on Pearl drop",
    CFG_SOUND_TT = "Plays a pleasant audio chime whenever a pearl is looted.",
    CFG_MIN_SLOTS = "Min Free Slots",
    CFG_SHUCK_NOW = "Shuck Now!",
    CFG_STATS = "|cff94a3b8Clams In Bags:|r %d   |   |cff94a3b8Shucked Total:|r %d   |   |cff10b981Pearls Looted:|r %d",

    CFG_SEC_WHITELIST = "2. Clam Whitelist Filter",
    CFG_SEC_HUD = "3. Mini-HUD Widget UI/UX",
    CFG_HUD_SHOW = "Show Mini-HUD Button",
    CFG_HUD_SHOW_TT = "Shows a compact draggable button displaying bag clams & pearls.",
    CFG_HUD_LOCK = "Lock HUD Position",
    CFG_HUD_LOCK_TT = "Prevents accidental dragging of the Mini-HUD button.",
    CFG_HUD_HIDE_EMPTY = "Auto-hide HUD when 0 clams in bags",
    CFG_HUD_HIDE_EMPTY_TT = "Keeps your screen spotless until a clam enters your bags.",
    CFG_HUD_SCALE = "HUD Scale",
    CFG_HUD_ALPHA = "HUD Opacity",
    CFG_HUD_RESET_POS = "Reset HUD Position",
    CFG_RESET_DEFAULTS = "Reset Settings",
    CFG_CLOSE = "Close",

    HUD_LABEL = "Clams: %d | Pearls: %d [%s]",
    HUD_TT_HINT_1 = "Left-Click: open one clam",
    HUD_TT_HINT_2 = "Shift+Left-Click: engine ON/OFF",
    HUD_TT_HINT_3 = "Right-Click: settings & themes",

    MSG_LOADED = "Loaded v%s (engine: %s, auto: %s, lang: %s). /stcu config",
    MSG_ENABLED = "Engine: |cff10b981ON|r",
    MSG_DISABLED = "Engine: |cfff43f5eOFF|r",
    MSG_AUTO_ON = "Automatic mode: |cfff59e0bON|r (capped per session)",
    MSG_AUTO_OFF = "Automatic mode: |cfff43f5eOFF|r — one clam per click",
    MSG_AUTO_LIMIT = "Automatic mode stopped after %d clams this session. Click to continue, or /stcu auto on.",
    MSG_AUTO_LIMIT_SET = "Automatic mode limit: %d clams per session.",
    MSG_AUTO_USAGE = "Usage: /stcu auto [on|off|<number>]",
    MSG_BLOCKED_WINDOW = "Close Merchant/AH/Bank/Mail before shucking clams.",
    MSG_BLOCKED_COMBAT = "Not in combat — a clam is only opened outside a fight.",
    MSG_NO_SLOTS = "Paused: need at least %d free bag slot(s) for the contents.",
    MSG_OPENING = "Shucking %s...",
    MSG_NOTHING_TO_SHUCK = "No whitelisted clams found in your bags right now.",
    MSG_GIVE_UP = "%s cannot be opened — giving up on that slot until it changes.",
    MSG_PEARL_DROP = "|cff10b981[PEARL DROP!]|r %s%s",
    MSG_HUD_POS_RESET = "Mini-HUD position reset.",
    MSG_DEFAULTS_RESET = "Settings reset to defaults (your clam list and layout stay).",
    MSG_PERSONA_SET = "Theme switched to: |cff38bdf8%s|r — %s",
    MSG_LANG_SET = "Language set to: %s",
    MSG_LANG_USAGE = "Usage: /stcu lang [auto|en|de]",
    MSG_MIN_SLOTS_SET = "Min free bag slots: %d",
    MSG_MIN_SLOTS_USAGE = "Usage: /stcu slots <0-4>",
    MSG_ADD_OK = "Item #%d added to the clam list.",
    MSG_ADD_REFUSED = "Item #%d is not a container — only containers can be opened.",
    MSG_ADD_UNKNOWN = "Item #%d is not known to the client yet. Hover it in your bags once, then try again.",
    MSG_ADD_USAGE = "Usage: /stcu add <itemID>",
    MSG_REMOVED = "Item #%d removed from the clam list.",
    MSG_PUNS_STATE = "Puns: %s",
    MSG_STATS_LINE = "Opened: %d clams | Pearls: %d | In bags: %d",
    MSG_CMDS = "Commands: /stcu [config|on|off|auto on|off|N|shuck|theme|puns|hud|lang <auto|en|de>|slots <0-4>|stats]",
    AUTO_TAG = "AUTO",
    ON = "ON",
    OFF = "OFF",
})

-- ================= DEUTSCH (GERMAN) =================
Addon:RegisterLocale("deDE", {
    CFG_TITLE = "|cff38bdf8%s|r — Einstellungen & Knack-Zentrale",
    CFG_LANG_BTN = "Sprache",
    CFG_PERSONA_BTN = "Name/Stil",
    LANG_AUTO = "Auto (Client)",
    LANG_EN = "English",
    LANG_DE = "Deutsch",

    CFG_SEC_AUTO = "1. Muschel-Engine",
    CFG_ENABLE = "Engine an (ein Klick öffnet eine Muschel)",
    CFG_ENABLE_TT = "Solange die Engine an ist, dürfen der HUD-Knopf, der Knopf hier und /stcu shuck eine erlaubte Muschel öffnen. Von allein passiert nichts, außer du schaltest unten den Automatikmodus ein.",
    CFG_AUTO_OPEN = "Automatikmodus: bei Beutel-Update öffnen",
    CFG_AUTO_OPEN_TT = "Standardmäßig aus. Ein Addon, das Items ohne Klick benutzt, ist genau das, was die Addon-Richtlinie verbietet — deshalb ist es ein ausdrückliches Opt-in und je Sitzung begrenzt. Auch dann wartet jeder Öffnungsversuch auf einen sicheren Moment (kein Fenster, kein Kampf, kein Cast, kein offenes Lootfenster).",
    CFG_AUTO_LIMIT = "Auto-Limit",
    CFG_AUTOLOOT = "Inhalt der Muschel für mich looten",
    CFG_AUTOLOOT_TT = "Nimmt den Inhalt aus dem Lootfenster der Muschel. Aus: das Fenster bleibt für dich offen.",
    CFG_PEARLS = "Perlen im Chat melden",
    CFG_PEARLS_TT = "Meldet gut sichtbar, wenn Perlen im Beutel landen.",
    CFG_VERBOSE = "Chat-Zeile zu jeder geöffneten Muschel",
    CFG_VERBOSE_TT = "Gibt bei jeder geöffneten Muschel eine Chat-Zeile aus.",
    CFG_PUNS = "Lustige Flachwitze & Sprüche aktivieren",
    CFG_PUNS_TT = "Fügt charmante Muschel-Sprüche zu Öffnungs- und Perlenmeldungen hinzu.",
    CFG_SOUND = "Klangsignal bei Perlen-Fund abspielen",
    CFG_SOUND_TT = "Spielt einen kurzen Sound-Effekt ab, wenn eine Perle gelootet wird.",
    CFG_MIN_SLOTS = "Min. freie Plätze",
    CFG_SHUCK_NOW = "Jetzt knacken!",
    CFG_STATS = "|cff94a3b8Im Beutel:|r %d   |   |cff94a3b8Gesamt geknackt:|r %d   |   |cff10b981Perlen gelootet:|r %d",

    CFG_SEC_WHITELIST = "2. Muschel-Whitelist-Filter",
    CFG_SEC_HUD = "3. Mini-HUD Widget UI/UX",
    CFG_HUD_SHOW = "Mini-HUD Button anzeigen",
    CFG_HUD_SHOW_TT = "Zeigt einen verschiebbaren Knopf mit Muscheln im Beutel & Perlen-Zähler.",
    CFG_HUD_LOCK = "HUD-Position sperren",
    CFG_HUD_LOCK_TT = "Verhindert versehentliches Verschieben des Mini-HUDs.",
    CFG_HUD_HIDE_EMPTY = "HUD ausblenden bei 0 Muscheln",
    CFG_HUD_HIDE_EMPTY_TT = "Versteckt das Mini-HUD automatisch, bis du wieder Muscheln lootest.",
    CFG_HUD_SCALE = "HUD-Größe",
    CFG_HUD_ALPHA = "HUD-Deckkraft",
    CFG_HUD_RESET_POS = "HUD-Position zurücksetzen",
    CFG_RESET_DEFAULTS = "Einstellungen zurücksetzen",
    CFG_CLOSE = "Schließen",

    HUD_LABEL = "Muscheln: %d | Perlen: %d [%s]",
    HUD_TT_HINT_1 = "Linksklick: eine Muschel öffnen",
    HUD_TT_HINT_2 = "Shift+Linksklick: Engine AN/AUS",
    HUD_TT_HINT_3 = "Rechtsklick: Einstellungen & Namen",

    MSG_LOADED = "Geladen v%s (Engine: %s, Auto: %s, Sprache: %s). /stcu config",
    MSG_ENABLED = "Engine: |cff10b981AN|r",
    MSG_DISABLED = "Engine: |cfff43f5eAUS|r",
    MSG_AUTO_ON = "Automatikmodus: |cfff59e0bAN|r (je Sitzung begrenzt)",
    MSG_AUTO_OFF = "Automatikmodus: |cfff43f5eAUS|r — eine Muschel pro Klick",
    MSG_AUTO_LIMIT = "Automatikmodus nach %d Muscheln in dieser Sitzung gestoppt. Klicke weiter oder /stcu auto on.",
    MSG_AUTO_LIMIT_SET = "Grenze des Automatikmodus: %d Muscheln pro Sitzung.",
    MSG_AUTO_USAGE = "Verwendung: /stcu auto [on|off|<Zahl>]",
    MSG_BLOCKED_WINDOW = "Schließe Händler/AH/Bank/Post, bevor Muscheln geknackt werden.",
    MSG_BLOCKED_COMBAT = "Nicht im Kampf — eine Muschel wird nur außerhalb eines Kampfes geöffnet.",
    MSG_NO_SLOTS = "Pausiert: mindestens %d freie(r) Taschenplatz/-plätze für den Inhalt nötig.",
    MSG_OPENING = "Knacke %s...",
    MSG_NOTHING_TO_SHUCK = "Aktuell keine erlaubten Muscheln in deinen Taschen.",
    MSG_GIVE_UP = "%s lässt sich nicht öffnen — dieser Platz bleibt unangetastet, bis sich sein Inhalt ändert.",
    MSG_PEARL_DROP = "|cff10b981[PERLEN-DROP!]|r %s%s",
    MSG_HUD_POS_RESET = "Mini-HUD-Position zurückgesetzt.",
    MSG_DEFAULTS_RESET = "Einstellungen zurückgesetzt (Muschelliste und Layout bleiben erhalten).",
    MSG_PERSONA_SET = "Stil gewechselt auf: |cff38bdf8%s|r — %s",
    MSG_LANG_SET = "Sprache geändert auf: %s",
    MSG_LANG_USAGE = "Verwendung: /stcu lang [auto|en|de]",
    MSG_MIN_SLOTS_SET = "Min. freie Taschenplätze: %d",
    MSG_MIN_SLOTS_USAGE = "Verwendung: /stcu slots <0-4>",
    MSG_ADD_OK = "Item #%d zur Muschelliste hinzugefügt.",
    MSG_ADD_REFUSED = "Item #%d ist kein Behälter — nur Behälter lassen sich öffnen.",
    MSG_ADD_UNKNOWN = "Item #%d kennt der Client noch nicht. Fahre es einmal im Beutel an und versuche es erneut.",
    MSG_ADD_USAGE = "Verwendung: /stcu add <ItemID>",
    MSG_REMOVED = "Item #%d aus der Muschelliste entfernt.",
    MSG_PUNS_STATE = "Flachwitze: %s",
    MSG_STATS_LINE = "Geöffnet: %d Muscheln | Perlen: %d | Im Beutel: %d",
    MSG_CMDS = "Befehle: /stcu [config|on|off|auto on|off|N|shuck|theme|puns|hud|lang <auto|en|de>|slots <0-4>|stats]",
    AUTO_TAG = "AUTO",
    ON = "AN",
    OFF = "AUS",
})
