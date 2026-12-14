#!/usr/bin/env python3
"""TranslateChat bridge.

Reads the WoW chat log, translates non-DE/EN chat lines with a free API and
pushes the result into the game through LoadOnDemand slot addons.

    python bridge.py --addons-dir "C:\\...\\Interface\\AddOns" --chatlog "C:\\...\\Logs\\WoWChatLog.txt"

Nothing is read from or written to the game's memory; the only channels used are
the client's own chat log (out) and its own addon file loading (in).
"""
import argparse
import hashlib
import json
import os
import re
import struct
import sys
import time
import unicodedata
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
CONF_PATH = os.path.join(HERE, "config.json")
CACHE_PATH = os.path.join(HERE, "cache.json")
USER_AGENT = "Mozilla/5.0 (Windows NT 10.0; Win64; x64)"

DEFAULTS = {
    "addons_dir": "",
    "chatlog": "",
    "target": "de",
    "channels": ["PARTY", "INSTANCE_CHAT"],
    "self_name": "",
    "min_words": 3,
    "debounce": 0.45,
    "poll": 0.4,
    "api": "gtx",
    "max_cache": 4000,
    "slots": 200,
    "min_publish_interval": 4.0,
    "backlog_max": 25,
}

# German client channel names -> canonical
CHANNELS = {
    "party": "PARTY", "gruppe": "PARTY",
    "instance": "INSTANCE_CHAT", "instanz": "INSTANCE_CHAT", "instance_chat": "INSTANCE_CHAT",
    "raid": "RAID", "schlachtzug": "RAID",
    "raid leader": "RAID_LEADER", "schlachtzugsleiter": "RAID_LEADER",
    "guild": "GUILD", "gilde": "GUILD", "gildenchat": "GUILD",
    "officer": "OFFICER", "offizier": "OFFICER",
    "say": "SAY", "sagen": "SAY",
    "yell": "YELL", "rufen": "YELL",
    "whisper": "WHISPER", "flüstern": "WHISPER", "fluestern": "WHISPER",
    "general": "CHANNEL", "allgemein": "CHANNEL", "trade": "CHANNEL", "handel": "CHANNEL",
    "localdefense": "CHANNEL", "verteidigung": "CHANNEL",
    "lookingforgroup": "CHANNEL", "suche nach gruppe": "CHANNEL",
}

LINE_RE = re.compile(r"^(?P<date>\d+/\d+)\s+(?P<time>\d+:\d+:\d+)\.\d+\s+(?P<rest>.*)$")
COLOR_RE = re.compile(r"\|c[0-9a-fA-F]{8}|\|r")
LINK_RE = re.compile(r"\|H[^|]*\|h")

SKIP_LANGS = {"de", "en"}

DE_HINTS = (" der ", " die ", " das ", " und ", " nicht ", " ist ", " ich ", " wir ", " bitte",
            " noch ", " mal ", "ä", "ö", "ü", "ß", " nicht", " geht", " kommt", " hab")
EN_HINTS = (" the ", " and ", " you ", " need ", " pls", "please", "dont", "don't", "is ",
            "are ", "with ", "can ", "we ", "wait", "ready", " gg", " ty ", " omw ", " sec",
            "inv", "pull", "heal me", "where", "why", "how")

SILENT_WAV = (b"RIFF" + struct.pack("<I", 4 + 8 + 16 + 8 + 64) + b"WAVEfmt " +
              struct.pack("<IHHIIHH", 16, 1, 1, 8000, 8000, 1, 8) +
              b"data" + struct.pack("<I", 64) + b"\x80" * 64)


# --------------------------------------------------------------------- helpers
def load_json(path, default):
    try:
        with open(path, "r", encoding="utf-8") as fh:
            return json.load(fh)
    except Exception:
        return default


def save_json(path, data):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False)
    os.replace(tmp, path)


def has_foreign_script(text):
    """True when the text uses a script that is neither Latin nor a known DE/EN glyph."""
    latin_extra = set("äöüßÄÖÜáàâãåéèêëíìîïóòôõúùûýÿñçœæ")
    for ch in text:
        if ch in latin_extra or ord(ch) < 0x250:
            continue
        try:
            name = unicodedata.name(ch)
        except ValueError:
            continue
        return True
    return False


def plausible_other_language(text, min_words):
    """Cheap pre-filter: is this worth an API round trip at all?"""
    if has_foreign_script(text):
        return True
    words = [w for w in re.split(r"\s+", text) if w]
    if len(words) < min_words:
        return False
    low = " " + text.lower() + " "
    if any(h in low for h in DE_HINTS):
        return False
    if any(h in low for h in EN_HINTS):
        return False
    return True


def translate_gtx(text, target):
    q = urllib.parse.urlencode({"client": "gtx", "sl": "auto", "tl": target, "dt": "t", "q": text})
    req = urllib.request.Request("https://translate.googleapis.com/translate_a/single?" + q,
                                 headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=12) as resp:
        data = json.loads(resp.read().decode("utf-8", "replace"))
    out = "".join(seg[0] for seg in data[0] if seg and seg[0])
    detected = data[2] if len(data) > 2 and isinstance(data[2], str) else ""
    return out, detected


TRANSLATORS = {"gtx": translate_gtx}


# Terms the free engines mangle in every source language. They are replaced by a
# neutral token (XQ1, XQ2, ...), which survives translation untouched, and restored
# afterwards — the engine may still inflect the article around it.
GLOSSARY = ["dispel", "tank", "healer", "heal", "dps", "pull", "aggro", "buff", "debuff",
            "taunt", "kite", "proc", "aoe", "gcd", "mana", "threat", "dungeon", "raid",
            "boss", "mob", "trash", "wipe", "loot", "greed", "roll", "stealth",
            "interrupt", "kick", "summon", "portal"]

_GLOSS_RE = re.compile(r"(?<![\w])((?:" + "|".join(sorted(GLOSSARY, key=len, reverse=True)) +
                       r"))\w{0,4}(?![\w])", re.I)
_TOKEN_RE = re.compile(r"XQ(\d+)")


def mask_glossary(text):
    terms = []

    def repl(m):
        terms.append(m.group(1).lower())
        return "XQ%d" % len(terms)

    return _GLOSS_RE.sub(repl, text), terms


def unmask_glossary(text, terms):
    def repl(m):
        i = int(m.group(1))
        return terms[i - 1] if 0 < i <= len(terms) else m.group(0)

    return _TOKEN_RE.sub(repl, text)

# --------------------------------------------------------------------- chatlog
def parse_line(raw, self_name=""):
    raw = COLOR_RE.sub("", raw).strip()
    m = LINE_RE.match(raw)
    if not m:
        return None
    rest = LINK_RE.sub("", m.group("rest")).replace("|h", "").strip()
    if not rest.startswith("["):
        return None
    close = rest.find("]")
    if close < 0:
        return None
    chan_raw = rest[1:close].strip()
    chan = CHANNELS.get(chan_raw.lower())
    if not chan:
        chan = CHANNELS.get(re.sub(r"^\d+\.\s*", "", chan_raw.lower()))
    if not chan:
        return None
    body = rest[close + 1:].strip()
    if ":" not in body:
        return None
    name, text = body.split(":", 1)
    name, text = name.strip(), text.strip()
    if not text or (self_name and name.lower() == self_name.lower()):
        return None
    return {"chan": chan, "name": name, "text": text, "time": m.group("time")}


class Follower:
    """Tail a growing text file, survive truncation/rotation."""

    def __init__(self, path, from_start=False):
        self.path = path
        self.offset = 0 if from_start else None
        self.inode = None

    def read_new(self):
        try:
            st = os.stat(self.path)
        except OSError:
            return []
        if self.offset is None:
            self.offset = st.st_size
            self.inode = st.st_ino
            return []
        if self.inode != st.st_ino and self.inode is not None:
            self.offset = 0
            self.inode = st.st_ino
        if st.st_size < self.offset:
            self.offset = 0
        if st.st_size == self.offset:
            return []
        with open(self.path, "r", encoding="utf-8", errors="replace") as fh:
            fh.seek(self.offset)
            chunk = fh.read()
            self.offset = fh.tell()
        return chunk.splitlines()


# --------------------------------------------------------------------- publish
class Publisher:
    def __init__(self, addons_dir, slots=200, backlog_max=25):
        self.addons_dir = addons_dir
        self.sig_dir = os.path.join(addons_dir, "TranslateChat", "sig")
        self.backlog_path = os.path.join(addons_dir, "TranslateChat", "Inbox.lua")
        # slot addons are siblings of TranslateChat/: the client only looks one level deep
        self.slot_root = addons_dir
        self.slots = slots
        self.backlog_max = backlog_max
        self.seq = 0
        self.last_entries = None
        self.exhausted = False

    def left(self):
        return max(0, self.slots - self.seq)

    def _slot_lua(self, entries):
        def esc(s):
            return (str(s).replace("\\", "\\\\").replace('"', '\\"')
                    .replace("\r", " ").replace("\n", " "))

        parts = []
        for e in entries:
            parts.append('{chan="%s", name="%s", text="%s", orig="%s"}' % (
                esc(e["chan"]), esc(e["name"]), esc(e["text"]), esc(e.get("orig", ""))))
        return ("-- generated by bridge.py\n"
                "TranslateChatSlot = { seq = %d, left = %d, entries = { %s } }\n"
                "if TranslateChat_OnSlot then TranslateChat_OnSlot(TranslateChatSlot) end\n"
                "TranslateChatSlot = nil\n" % (self.seq, self.left(), ", ".join(parts)))

    def _atomic_write(self, path, text):
        tmp = path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as fh:
            fh.write(text)
        os.replace(tmp, path)

    def publish(self, entries):
        """One publish = one slot load. Only called when there is new content."""
        if not entries:
            return False
        signature = "\x1f".join(e["name"] + "\x1e" + e["text"] for e in entries)
        if signature == self.last_entries:
            return False
        if self.seq >= self.slots:
            # reload mode: keep the backlog fresh so /reload or the next login shows it
            self._atomic_write(self.backlog_path, self._slot_lua(entries[-self.backlog_max:]))
            if not self.exhausted:
                self.exhausted = True
                print("[publish] Budget aufgebraucht (%d/%d) — reload mode, /tc reload im Spiel"
                      % (self.seq, self.slots))
            return True
        self.seq += 1
        self.last_entries = signature
        body = self._slot_lua(entries)
        written = 0
        for i in range(1, self.slots + 1):
            d = os.path.join(self.slot_root, "TC_S%03d" % i)
            if not os.path.isdir(d):
                continue
            try:
                self._atomic_write(os.path.join(d, "Inbox.lua"), body)
                written += 1
            except OSError as exc:
                # a locked or vanished folder must not end the session
                print("[publish] Schreibfehler in %s: %s" % (d, exc))
        if not written:
            self.seq -= 1
            self.last_entries = None
            print("[publish] kein Slot-Ordner unter %s — make-slots.py laufen lassen"
                  % self.slot_root)
            return False
        # backlog: read by the addon at login and on /reload — nothing is lost when slots run out
        back = entries[-self.backlog_max:]
        try:
            self._atomic_write(self.backlog_path, self._slot_lua(back))
        except OSError as exc:
            print("[publish] Backlog nicht geschrieben: %s" % exc)
        idx = ((self.seq - 1) % self.slots) + 1
        sig = os.path.join(self.sig_dir, "%03d.wav" % idx)
        tmp = sig + ".tmp"
        with open(tmp, "wb") as fh:
            fh.write(SILENT_WAV)
        os.replace(tmp, sig)
        print("[publish] #%d/%d -> sig/%03d.wav, %d Zeile(n), Budget %d"
              % (self.seq, self.slots, idx, len(entries), self.left()))
        return True


# --------------------------------------------------------------------- main
def find_chatlog(addons_dir):
    root = os.path.abspath(os.path.join(addons_dir, "..", "..", ".."))
    for base in (root, os.path.dirname(addons_dir)):
        for dirpath, dirnames, filenames in os.walk(base):
            if dirpath.count(os.sep) - base.count(os.sep) > 3:
                dirnames[:] = []
                continue
            for fn in filenames:
                if fn.lower() == "wowchatlog.txt":
                    return os.path.join(dirpath, fn)
    return ""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--addons-dir")
    ap.add_argument("--chatlog")
    ap.add_argument("--from-start", action="store_true", help="bestehende Zeilen mitlesen")
    ap.add_argument("--once", action="store_true", help="nur einen Durchlauf (Test)")
    ap.add_argument("--slots", type=int, help="Slot-Anzahl ueberschreiben (muss zu make-slots.py passen)")
    args = ap.parse_args()

    conf = dict(DEFAULTS)
    conf.update(load_json(CONF_PATH, {}))
    if args.addons_dir:
        conf["addons_dir"] = args.addons_dir
    if args.chatlog:
        conf["chatlog"] = args.chatlog
    if args.slots:
        conf["slots"] = args.slots
    if not conf["addons_dir"] or not os.path.isdir(os.path.join(conf["addons_dir"], "TranslateChat")):
        sys.exit("addons_dir fehlt/falsch: %r (muss .../Interface/AddOns sein)" % conf["addons_dir"])
    if not conf["chatlog"]:
        conf["chatlog"] = find_chatlog(conf["addons_dir"])
    if not conf["chatlog"] or not os.path.exists(conf["chatlog"]):
        sys.exit("Kein WoWChatLog.txt gefunden — /chatlog im Spiel aktivieren und Pfad setzen.")
    conf.setdefault("channels", DEFAULTS["channels"])

    cache = load_json(CACHE_PATH, {})
    follow = Follower(conf["chatlog"], from_start=args.from_start)
    publisher = Publisher(conf["addons_dir"], int(conf.get("slots", 200)),
                          int(conf.get("backlog_max", 25)))
    translator = TRANSLATORS[conf.get("api", "gtx")]
    channels = {c.upper() for c in conf["channels"]}

    print("chatlog: %s" % conf["chatlog"])
    print("slots:   %s" % publisher.slot_root)
    print("kanäle:  %s  ziel: %s" % (",".join(sorted(channels)), conf["target"]))

    pending = []
    hold = []
    last_line = 0.0
    last_publish = 0.0
    errors = 0

    while True:
        for raw in follow.read_new():
            msg = parse_line(raw, conf.get("self_name", ""))
            if not msg or msg["chan"] not in channels:
                continue
            pending.append(msg)
            last_line = time.time()
            print("[chat] %s %s: %s" % (msg["chan"], msg["name"], msg["text"]))

        if pending and (args.once or time.time() - last_line >= conf["debounce"]):
            for msg in pending:
                text = msg["text"]
                if not plausible_other_language(text, conf["min_words"]):
                    continue
                key = hashlib.sha1(text.encode("utf-8")).hexdigest()
                hit = cache.get(key)
                if hit is None:
                    try:
                        masked, terms = mask_glossary(text)
                        translated, detected = translator(masked, conf["target"])
                        translated = unmask_glossary(translated, terms)
                        errors = 0
                    except Exception as exc:
                        errors += 1
                        print("[api] %s: %s" % (type(exc).__name__, exc))
                        if errors >= 3:
                            print("[api] drei Fehler in Folge — 30 s Pause")
                            time.sleep(30)
                            errors = 0
                        continue
                    if detected in SKIP_LANGS:
                        cache[key] = ""
                        continue
                    hit = translated
                    cache[key] = hit
                    time.sleep(0.12)
                if not hit:
                    continue
                hold.append({"chan": msg["chan"], "name": msg["name"], "text": hit, "orig": text})
            pending = []
            if len(cache) > conf["max_cache"]:
                for k in list(cache)[: len(cache) - conf["max_cache"]]:
                    cache.pop(k, None)
            save_json(CACHE_PATH, cache)

        # coalesce: at most one slot per min_publish_interval, and only with new content
        now = time.time()
        interval = float(conf.get("min_publish_interval", 4.0))
        left = publisher.left()
        if left <= 30:
            interval *= 2.5          # keep the last slots for the important lines
        elif left <= 80:
            interval *= 1.5
        if hold and (args.once or now - last_publish >= interval):
            if publisher.publish(hold):
                hold = []
                last_publish = now

        if args.once:
            break
        time.sleep(conf["poll"])


if __name__ == "__main__":
    main()
