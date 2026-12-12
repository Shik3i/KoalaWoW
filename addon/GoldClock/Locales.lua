local _, GC = ...

local L = {}
GC.L = L

L.enUS = {
    TITLE_SESSION = "GoldClock · Session",
    TITLE_WATCH = "GoldClock · Stopwatch",
    PER_HOUR = "%s / h",
    TIME_TOTAL = "%s  ·  %s",
    BTN_START = "Start",
    BTN_PAUSE = "Pause",
    BTN_RESET = "Reset",
    BTN_RESET_SURE = "Sure?",
    BTN_DETAILS = "Details",
    TAB_SESSION = "Session",
    TAB_WATCH = "Stopwatch",
    BTN_LESS = "Less",
    LEGEND_LOOT = "Loot money",
    LEGEND_QUEST = "Quest money",
    COL_ITEM = "Picked up",
    COL_EACH = "Each",
    COL_TOTAL = "Total",
    SRC_NOTE = "Each: |cff7dd3fcblue|r = auction price, white = vendor price (the higher one counts).",
    LEGEND_REST = "%d more items",
    SHARE = "%d%%",
    BUSY_SHORT = "not counting",
    TT_SESSION = "The session counts by itself since you logged in.",
    TT_WATCH = "The stopwatch counts only while it runs. Start takes your money and bags as they are now.",
    TT_DRAG = "Drag to move (unless locked with /goldclock lock).",
    ITEM_LINE = "%s x%d",
    SRC_VENDOR = "vendor",
    SRC_AUCTION = "AH",
    NO_VALUE = "%d item(s) without a known value",
    MORE = "+%d more",
    NOTHING = "Nothing picked up yet.",
    PAUSED = "paused",
    BUSY = "Vendor, trade, mail, bank or auction window open: not counted.",
    SLASH_HELP = "/goldclock [show | hide | start | pause | reset | details | session | watch | lock | unlock | report]",
    REPORT_HEAD = "%s: %s in %s (%s / h)",
    REPORT_MONEY = "  Loot money: %s, quest money: %s",
    REPORT_ITEM = "  %s x%d = %s (each %s, %s)",
    LOCKED = "Window locked.",
    UNLOCKED = "Window unlocked: drag it with the left mouse button.",
    RESET_DONE = "Stopwatch reset.",
    SESSION_RESET_DONE = "Session reset.",
}

L.deDE = {
    TITLE_SESSION = "GoldClock · Sitzung",
    TITLE_WATCH = "GoldClock · Stoppuhr",
    PER_HOUR = "%s / h",
    TIME_TOTAL = "%s  ·  %s",
    BTN_START = "Start",
    BTN_PAUSE = "Pause",
    BTN_RESET = "Zurücksetzen",
    BTN_RESET_SURE = "Sicher?",
    BTN_DETAILS = "Details",
    TAB_SESSION = "Sitzung",
    TAB_WATCH = "Stoppuhr",
    BTN_LESS = "Weniger",
    LEGEND_LOOT = "Beutegeld",
    LEGEND_QUEST = "Questgold",
    COL_ITEM = "Aufgehoben",
    COL_EACH = "Stück",
    COL_TOTAL = "Gesamt",
    SRC_NOTE = "Stück: |cff7dd3fcblau|r = Auktionspreis, weiß = Händlerpreis (der höhere zählt).",
    LEGEND_REST = "%d weitere Items",
    SHARE = "%d%%",
    BUSY_SHORT = "zählt nicht",
    TT_SESSION = "Die Sitzung zählt von selbst ab dem Einloggen.",
    TT_WATCH = "Die Stoppuhr zählt nur, solange sie läuft. Start nimmt Geld und Taschen so, wie sie gerade sind.",
    TT_DRAG = "Ziehen zum Verschieben (außer gesperrt mit /goldclock lock).",
    ITEM_LINE = "%s x%d",
    SRC_VENDOR = "Händler",
    SRC_AUCTION = "AH",
    NO_VALUE = "%d Item(s) ohne bekannten Wert",
    MORE = "+%d weitere",
    NOTHING = "Noch nichts aufgehoben.",
    PAUSED = "pausiert",
    BUSY = "Händler, Handel, Post, Bank oder Auktionshaus offen: zählt nicht.",
    SLASH_HELP = "/goldclock [show | hide | start | pause | reset | details | session | watch | lock | unlock | report]",
    REPORT_HEAD = "%s: %s in %s (%s / h)",
    REPORT_MONEY = "  Beutegeld: %s, Questgold: %s",
    REPORT_ITEM = "  %s x%d = %s (Stück %s, %s)",
    LOCKED = "Fenster gesperrt.",
    UNLOCKED = "Fenster entsperrt: mit der linken Maustaste ziehen.",
    RESET_DONE = "Stoppuhr zurückgesetzt.",
    SESSION_RESET_DONE = "Sitzung zurückgesetzt.",
}

local active = (GetLocale and L[GetLocale()]) or L.enUS

function GC:L(key, ...)
    local s = active[key] or L.enUS[key] or key
    if select("#", ...) > 0 then
        return string.format(s, ...)
    end
    return s
end
