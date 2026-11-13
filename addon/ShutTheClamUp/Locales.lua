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

    CFG_SEC_AUTO = "1. Auto-Clam Engine (ToS-Compliant, Default ON)",
    CFG_ENABLE = "Enable Auto-Shucking on loot/bag updates (ON by default)",
    CFG_ENABLE_TT = "Automatically opens whitelisted clams via UseContainerItem when safe.",
    CFG_AUTOLOOT = "Auto-loot opened clam meat & pearls",
    CFG_AUTOLOOT_TT = "Automatically loots clam contents even without holding auto-loot modifier.",
    CFG_COMBAT = "Pause shucking during combat lockdown",
    CFG_COMBAT_TT = "Waits safely until combat ends before opening clams in your bags.",
    CFG_PEARLS = "Announce valuable Pearl drops in chat",
    CFG_PEARLS_TT = "Prints a highlighted alert (and ForeverAHProfit price if installed) on pearl drops.",
    CFG_VERBOSE = "Verbose chat log on every clam opened",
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
    CFG_RESET_DEFAULTS = "Reset All Defaults",
    CFG_CLOSE = "Close",

    HUD_LABEL = "Clams: %d | Pearls: %d [%s]",
    HUD_TT_HINT_1 = "Left-Click: Shuck next clam (or toggle if empty)",
    HUD_TT_HINT_2 = "Shift+Left-Click: Toggle Auto-Shuck ON/OFF",
    HUD_TT_HINT_3 = "Right-Click: Open Settings & Themes",

    MSG_LOADED = "Loaded v%s (Auto-Shuck: %s, Lang: %s). Type /stcu config or /clam.",
    MSG_ENABLED = "Auto-Shucking: |cff10b981ENABLED|r",
    MSG_DISABLED = "Auto-Shucking: |cfff43f5eDISABLED|r",
    MSG_BLOCKED_WINDOW = "Close Merchant/AH/Bank/Mail before shucking clams.",
    MSG_NO_SLOTS = "Paused Auto-Shuck: need at least %d free bag slot(s) for pearls.",
    MSG_OPENING = "Shucking %s...",
    MSG_NOTHING_TO_SHUCK = "No whitelisted clams found in your bags right now.",
    MSG_PEARL_DROP = "|cff10b981[PEARL DROP!]|r %s%s",
    MSG_HUD_POS_RESET = "Mini-HUD position reset.",
    MSG_DEFAULTS_RESET = "All ShutTheClamUp settings reset to defaults.",
    MSG_PERSONA_SET = "Theme switched to: |cff38bdf8%s|r — %s",
    MSG_LANG_SET = "Language set to: %s",
    MSG_LANG_USAGE = "Usage: /stcu lang [auto|en|de]",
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

    CFG_SEC_AUTO = "1. Auto-Muschel-Engine (ToS-konform, Standard AN)",
    CFG_ENABLE = "Auto-Knacken beim Looten aktivieren (Standard AN)",
    CFG_ENABLE_TT = "Öffnet erlaubte Muscheln automatisch per UseContainerItem, sobald es sicher ist.",
    CFG_AUTOLOOT = "Muschelfleisch & Perlen automatisch looten",
    CFG_AUTOLOOT_TT = "Lootet Muschelinhalte automatisch, auch ohne Auto-Loot-Taste.",
    CFG_COMBAT = "Während des Kampfes pausieren",
    CFG_COMBAT_TT = "Wartet sicher, bis der Kampf endet, bevor Muscheln geöffnet werden.",
    CFG_PEARLS = "Wertvolle Perlen-Funde im Chat melden",
    CFG_PEARLS_TT = "Meldet Perlen inkl. bekanntem AH-Preis (falls ForeverAHProfit aktiv ist).",
    CFG_VERBOSE = "Jede geöffnete Muschel im Chat protokollieren",
    CFG_VERBOSE_TT = "Gibt bei jeder geöffneten Muschel eine Chat-Zeile aus.",
    CFG_PUNS = "Lustige Flachwitze & Sprüche aktivieren",
    CFG_PUNS_TT = "Fügt charmante Muschel-Sprüche zu Öffnungs- und Perlenmeldungen hinzu.",
    CFG_SOUND = "Klangsignal bei Perlen-Fund abspielen",
    CFG_SOUND_TT = "Spielt einen kurzen Sound-Effekt ab, wenn eine Perle droppt.",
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
    CFG_RESET_DEFAULTS = "Alle Standards zurücksetzen",
    CFG_CLOSE = "Schließen",

    HUD_LABEL = "Muscheln: %d | Perlen: %d [%s]",
    HUD_TT_HINT_1 = "Linksklick: Nächste Muschel knacken (oder umschalten)",
    HUD_TT_HINT_2 = "Shift+Linksklick: Auto-Knacken AN/AUS",
    HUD_TT_HINT_3 = "Rechtsklick: Einstellungen & witzige Namen öffnen",

    MSG_LOADED = "Geladen v%s (Auto-Knacken: %s, Sprache: %s). /stcu config oder /clam.",
    MSG_ENABLED = "Auto-Knacken: |cff10b981AKTIVIERT|r",
    MSG_DISABLED = "Auto-Knacken: |cfff43f5eDEAKTIVIERT|r",
    MSG_BLOCKED_WINDOW = "Schließe Händler/AH/Bank/Post, bevor Muscheln geknackt werden.",
    MSG_NO_SLOTS = "Auto-Knacken pausiert: mindestens %d freie(r) Taschenplatz/-plätze nötig.",
    MSG_OPENING = "Knacke %s...",
    MSG_NOTHING_TO_SHUCK = "Aktuell keine erlaubten Muscheln in deinen Taschen.",
    MSG_PEARL_DROP = "|cff10b981[PERLEN-DROP!]|r %s%s",
    MSG_HUD_POS_RESET = "Mini-HUD-Position zurückgesetzt.",
    MSG_DEFAULTS_RESET = "Alle ShutTheClamUp-Einstellungen auf Standard zurückgesetzt.",
    MSG_PERSONA_SET = "Stil gewechselt auf: |cff38bdf8%s|r — %s",
    MSG_LANG_SET = "Sprache geändert auf: %s",
    MSG_LANG_USAGE = "Verwendung: /stcu lang [auto|en|de]",
    ON = "AN",
    OFF = "AUS",
})
