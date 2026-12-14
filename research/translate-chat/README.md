# TranslateChat — live in-game chat translation (PoC + design notes)

**Status (2026-12-14, 13:46): the outbound channel works — chat log plus filler**, see
[§0.2](#02-in-game-result-filler-makes-the-log-live-2026-12-14). §0 (plain log is not live) still
holds; where older sections contradict §0.2, §0.2 wins.

---

## 0. Test result: the chat log is not live (2026-12-14)

### Setup

WoW: Forever on Windows 11, `_forever_\Logs\WoWChatLog.txt`, logging switched on with `/chatlog`.
A PowerShell loop read the file size every 500 ms through a shared read handle:

```powershell
$f='D:\Games\World of Warcraft\_forever_\Logs\WoWChatLog.txt'; $last=0; while($true){ if(Test-Path $f){ $s=[IO.File]::Open($f,'Open','Read','ReadWrite'); $n=$s.Length; $s.Close(); if($n -ne $last){ '{0:HH:mm:ss}  +{1} Bytes  (total {2})' -f (Get-Date),($n-$last),$n; $last=$n } }; Start-Sleep -Milliseconds 500 }
```

### Measured

| time | observation |
|---|---|
| 10:16:08 | `/chatlog` on, file created, 0 bytes |
| 10:19:30 | first write, **+49157 bytes** (778 lines, the oldest 3 min 22 s old) |
| 10:21:52 – 10:21:57 | `/chatlog` off and on again (visible as a gap in the line timestamps) |
| 10:22:10 | file unchanged: **the toggle flushed nothing** |
| 10:22:13 | second write, **+49156 bytes** |

### Conclusion

- The client writes the log in blocks of about **48 KiB**. The expected 1–2 s latency is wrong.
- This was a best case: a busy spot full of profession spam (about 250–300 B/s). Only two of the
  first 778 lines were actual player chat. In a quiet dungeon group a block can easily take half
  an hour or more to fill (estimate, not measured).
- `/chatlog` off/on does not force a write.
- **Rejected:** tailing the plain chat log, i.e. step 1 of the test plan (§8) fails.
- The same 48 KiB figure was reported earlier for Forever on macOS
  ([rdimascio/wow-ai#32](https://github.com/rdimascio/wow-ai/pull/32)).

Not tested: `LoggingChat()` called from Lua, `/reload` as a flush, padding the log, anything
inside an instance.

### Alternatives for the outbound channel

Full notes and sources: [RESEARCH.md](RESEARCH.md). Short version: inside dungeons chat text is
reportedly a secret value for addons, so a pixel strip would probably only work outside instances.

1. **Chat log plus padding** — the addon only reacts to the chat event and writes filler so the
   client flushes its own log. Test this first.
2. **OCR of the chat window** — fallback, independent of addon restrictions.
3. Pixel strip — open world only. Memory reading — rejected (ToS, anti-cheat).

---

### Code review findings (static review, not tested in game)

Still relevant for the inbound side:

- Slot addons are nested in `AddOns/TranslateChatSlots/`. The client only discovers addons directly
  under `Interface/AddOns`, so they must be generated as siblings of `TranslateChat/`.
- `Inbox.lua` runs before SavedVariables are loaded; with entries in it, `ns.Add` →
  `BuildDisplay` indexes a nil `TranslateChatDB` at login.
- Prior art says loaded files and raised sound signals stay cached until the client restarts, even
  across `/reload`
  ([wow-ai architecture](https://github.com/chelinho139/wow-ai/blob/main/docs/ARCHITECTURE.md)).
  `/tc reload` would then not refill the pool, and already raised signals would be consumed again.
- `seq` is never synchronised between bridge and addon: after a bridge restart new messages are
  dropped as stale.
- The backlog keeps only the current burst, not the last 25 lines.
- The polling fallback still requires the signal, so it never loads a slot without one.
- `publish()` has no error handling; one locked file ends the bridge.
- Script gate and glossary misfire (Swedish with `ä` treated as German, `procent` → `proc`,
  no Cyrillic terms).
- Paths in docs and config say `_retail_`; Forever installs to `_forever_`.

### Fixed after this review (2026-12-14)

- **Slot folders are siblings now.** `make-slots.py` and `bridge.py` write
  `Interface/AddOns/TC_S001…TC_S200` instead of `AddOns/TranslateChatSlots/TC_Sxxx`, and
  `make-slots.py` deletes the legacy nested tree on the next run. Cost: 200 folders in the addon
  directory, all `LoadOnDemand`, so they never load on their own.
- **Paths point at `_forever_`** in `config.example.json` and in the test plan.

- **No `seq` gate any more.** The addon dedupes by content (name + text of the burst), so a
  restarted bridge that starts counting at 1 again is not thrown away as stale. `seq` is now only
  the budget counter in the bridge.
- **`publish()` survives broken folders.** Missing slot folders are skipped, `OSError` on a single
  write is logged and the loop continues, a publish that reaches no folder is not counted against
  the budget, and the backlog write has its own guard. `--slots N` overrides the config value so
  bridge and `make-slots.py` cannot drift apart silently.

Verified here (no game client): `make-slots.py --slots 3` creates siblings and deletes the legacy
`TranslateChatSlots/` tree; a `--once` run against the test log publishes 4 lines into `TC_S001…`
and writes `sig/001.wav`; after removing a slot folder the run skips it instead of crashing. Lua
parses (fengari).

Still open from the list above: the SavedVariables ordering (`Inbox.lua` can run before
`TranslateChatDB` has defaults — the DB defaults are applied when `Core.lua` loads, which should
cover it, but this is a game-side check), the glossary script gate, the reload/caching question
from the prior-art note, and the whole outbound channel.

---

## 0.1 Gating questions and design verdict (2026-12-14)

Nothing else gets built until these four answers exist. They are cheap to measure and they decide
the architecture — or kill the idea. The probe addon in [`probe/`](probe) measures them without the
bridge; run sheet and decision matrix are in [`probe/README.md`](probe/README.md).

> **Correction (2026-12-14, after [RESEARCH.md](RESEARCH.md)):** a "no" on question 1 does not end
> the project, and the pixel strip is not the only live candidate. Chat log filler and OCR never read
> the string in Lua: the client renders and logs the line itself. Both are untested. The probe got a
> fifth test (`/probe fill`) for the filler; test that before building a pixel strip, which probably
> fails inside dungeons.

### The four questions

1. **Is incoming chat readable data?** `/probe chat` in party and inside a dungeon. If the client
   hands out [secret values](https://warcraft.wiki.gg/wiki/Secret_Values) instead of strings, the
   addon never sees the text — and **no outbound channel can rescue that**, because a pixel strip, a
   log line and the translator all need the same string first. Answer is no ⇒ project stops, no
   workaround, and it is better to know after five minutes than after weeks.
2. **Is a sound file a usable one-bit signal?** `/probe sound`: a 0-byte file must return `false`
   and a valid WAV `true`. Same return value for both ⇒ the wake-up bit is gone and the inbound side
   needs a different trigger, which is more work of the fiddly kind the owner already rejected once
   (font metrics).
3. **Can a consumed slot be refilled?** `/probe slots` plus a hand edit of `TC_S001/Inbox.lua`, then
   again after `/reload`. Prior art (see §0) says a loaded Lua file stays cached until the client
   restarts — if that holds on Forever, `/tc reload` buys nothing and the budget is **N publishes
   per client start**, not per session. This is the finding that would make the whole design feel
   cramped rather than the optics.
4. **Can Lua force the chat log to flush?** `/probe log` while a size watcher runs. Green would give
   back a slow but simple outbound path; red confirms §0.

### Design verdict, stated plainly

- **There is no seamless solution.** The sandbox has no network and no file access, so both
  directions need a side channel. That is the architecture, not a defect to be removed later.
- **Chat log as live outbound: dead** (§0, measured: ~48 KiB blocks).
- **Pixel strip: the only viable live outbound.** Visibility can be driven close to zero — the strip
  only exists while a burst is transmitted (roughly 100–200 ms per publish) and sits under the action
  bar. Built as a protocol (fixed cell size, palette, checksum, frame marker) it is engineering, not
  pixel soup. Cost: the game window must be visible and the client must not be minimised.
- **OCR of the chat frame: rejected.** Invisible, but it fails silently on outlined fonts, class
  colours and UI scale — the kind of solution that looks patched-on a week later.
- **Slot folders are cosmetic.** 200 sibling addons show up in the addon list and nowhere in play.
  Acceptable; not worth optimising.
- **Batching changes once the strip exists.** 4–6 s was a workaround for the slot budget. With an
  outbound channel that is not the bottleneck, 1–2 s is the right window for chat.
- **The end result stays a dev tool**, not a polished product: it has a visible edge and a per-client
  budget. If that is not acceptable, cancelling is the honest option.

---

## 0.2 In-game result: filler makes the log live (2026-12-14)

Measured on Windows, WoW: Forever, in a real dungeon group, with [`probe/`](probe):

- `/probe fill` (249 `SendSystemMessage` lines, ~55 KB) at 13:43:33: eleven seconds later the file
  had grown by ~48 KiB and contained all earlier lines. Only the player sees the filler.
- With `/probe auto` (filler after each chat event, at most every 5 s), other players' party lines
  were in the file when checked; the newest (13:45:48) was there at 13:45:54 at the latest.
- Filtering system messages out of the active chat tab did not stop the filler reaching the log.
- Party chat was readable to the addon (`InChatMessagingLockdown: false`). Not tested during a boss
  encounter. The log route does not need to read it anyway.
- Line format: `12/14 13:45:48.187  |Hchannel:PARTY|h[Gruppe]|h Perni Sup: pat`. The PoC parser
  handled all 6 party lines. Names contain spaces and carry no realm suffix.

For the real addon:

- Filler after the *last* line needs a trailing timer: the probe's 5 s throttle drops the fill for a
  line that arrives inside the window.
- Each fill adds ~55 KB to the log (roughly 0.5-2 MB per hour at 10-40 bursts).
- Not measured: exact latency, a hitch from printing 249 lines, say/whisper formats, leader lines.

---

## Current state and next steps

| part | state |
|---|---|
| out: chat log + filler | **works in game** (§0.2) |
| chat text readable by addons in a dungeon | yes outside encounters; boss fight untested, not needed for the log route |
| in: sound file as signal (`/probe sound`) | untested |
| in: slot load and refill, also after `/reload` (`/probe slots`) | untested |
| translation backend | `gtx` only; unofficial endpoint, sends other players' chat to Google |
| real addon sends filler itself | not built, only the probe does it |

Next:

1. Install `TranslateChat` and the slots (`make-slots.py --addons-dir <AddOns>`, game closed), restart,
   run `/probe sound` and `/probe slots`.
2. Move the filler into `TranslateChat`, with a trailing timer so the last line is never left behind.
3. Fix the open PoC points: Follower drops half lines, backlog keeps only the current burst, polling
   fallback never loads, language gate and glossary (see the review list in §0).
4. Run bridge and addon together in a group.

The probe's `match=` field always prints `err` (the pattern is `"%%a"` where `"%a"` was meant);
harmless.

---

## TL;DR

- Goal: show foreign-language party chat **live in game**, translated — no overlay, no `/reload`.
- A WoW addon has no network, no `io`, no `loadfile`. The only live inbound channel is addon
  loading: **load-on-demand slots as a mailbox**.
- Outbound is the client's own chat log (`Logs/WoWChatLog.txt`, `/chatlog`).
- 200 slots = 200 publishes per session, **not** 200 messages: one publish carries every line of a
  burst. Coalescing window 4–6 s (`min_publish_interval`; 5 s as suggested is fine).
- Built and measured: Python bridge (stdlib only), addon `TranslateChat`, 200 slot addons
  `TC_S001…TC_S200`, generator `make-slots.py`.
- Open and **only verifiable in game**: (1) does the client write incoming party lines to the log,
  (2) does `PlaySoundFile` return the 0-byte/valid difference (signal channel), (3) does
  `C_AddOns.LoadAddOn` read the rewritten `Inbox.lua` fresh from disk.
- Test plan: §8. Font-metric encoding was considered and dropped as too fiddly (owner decision).

---

## 1. What this is

`TranslateChat` translates chat lines that are not in the player's language and shows them in
a small movable in-game window. Party and instance chat by default; other channels are enabled
in the bridge config. The addon itself never touches the network — a companion process on the
same machine (the *bridge*) does the translation and hands the result back into the game.

Target client: **WoW: Forever** (TOC `16001`), Classic Era (`11503`) as a secondary target.

## 2. Why a companion process is required

The WoW Lua sandbox is Lua 5.1 with the standard library cut down:

- no `io`, no sockets, no `os.execute`, no `require`, no `loadfile`, no `package`;
- SavedVariables are written by the client **only** on `/reload`, logout or exit, and read only
  at login — they are not a live channel in either direction;
- nothing an addon writes reaches the disk except those SavedVariables.

So the addon cannot fetch anything. Two things *do* cross the boundary:

1. **Outbound:** the client writes its own chat log (`Logs/WoWChatLog.txt`) including incoming
   and outgoing lines, once `/chatlog` is active.
2. **Inbound:** the client reads addon code from disk when it loads an addon. Load-on-demand
   addons are loaded at runtime, so a file that the bridge rewrites becomes the carrier.

That second channel is the whole trick. It reads no memory, patches no client and injects
nothing — the client only reads its own addon files, which is exactly what it is designed to do.

## 3. The inbound channel: a LoadOnDemand mailbox

`TC_S001 … TC_S200` are minimal addons, each a direct child of `Interface/AddOns/`:

```
TC_S001/
  TC_S001.toc        ## Interface: 16001, 11503
                     ## Title: TranslateChat slot 001
                     ## LoadOnDemand: 1
  Inbox.lua          -- overwritten by the bridge
```

Rules that the design depends on (see §11 for prior art):

- **`## LoadWith:` must never be used.** With it, all slots would load at login and the budget
  would be gone before the first message. Slots must stay load-on-demand only.
- A slot can be loaded **once per UI session**; `/reload` refills the whole pool. That is why
  the pool is finite and why a publish costs one slot.
- The client reads the file **at load time**, so the bridge can rewrite `Inbox.lua` while the
  game runs, as long as the file (and the folder) existed when the client started. Folders
  created after start are not discovered.
- A sound that was played once stays "playable" for the rest of the client process even if the
  file is emptied again. A 0-byte WAV is not playable. So *"file exists but is empty"* vs
  *"bridge wrote a valid silent WAV"* is a free one-way signal that costs no slot.
- The bridge writes the **same payload into all slots** and raises one signal file, so it does
  not matter which index the addon happens to read.

Payload written by the bridge:

```lua
TranslateChatSlot = { seq = 7, left = 193, entries = {
  {chan="PARTY", name="Grzmot", text="<translated>", orig="<original>"} } }
if TranslateChat_OnSlot then TranslateChat_OnSlot(TranslateChatSlot) end
TranslateChatSlot = nil
```

`seq` lets the addon ignore stale payloads, `left` lets it warn before the pool is empty.

## 4. The outbound channel: the chat log

> **Superseded by §0 (2026-12-14):** the client writes the log in ~48 KiB blocks, so this channel is
> not live. Kept because the parser still runs and because the reasoning below explains why the log
> looked attractive in the first place.

Format (German client locale):

```
12/14 21:03:11.456  [Gruppe] Grzmot: hej, moge tankowac ale potrzebuje dispella
```

Channel names are localized — `[Gruppe]`, `[Schlachtzug]`, `[Gilde]`, `[Sagen]`, `[Flüstern]`,
`[Instanz]`. The parser maps them to canonical names (`PARTY`, `RAID`, `GUILD`, `SAY`,
`WHISPER`, `INSTANCE_CHAT`) and also accepts the English spelling, because the client locale
decides.

## 5. Architecture and files

```
probe/                           the gating probe addon + run sheet (start here)
poc/
  TranslateChat/                 the addon (window, slot polling, slash commands)
  TC_S001 … TC_S200/             generated by make-slots.py (not committed)
  make-slots.py                  creates the slot pool, the signal wavs and Slots.lua
  bridge.py                      chat log tailer + translator + slot publisher
  config.example.json            copy to config.json and fill in the paths
  testdata/WoWChatLog.txt        sample log in client format (PL/RU/DE/EN mix)
```

Data flow:

```
chat line ──> WoWChatLog.txt ──> bridge: parse, filter, gate
                                        │
                                        ├─ cache hit?  ── yes ──> reuse
                                        └─ no ──> mask jargon ──> translate ──> unmask
                                        │
                         coalesce burst (4–6 s) ──> one publish
                                        │
                     Inbox.lua in all 200 slots + silent WAV signal
                                        │
              addon ticker (0.4 s) ──> PlaySoundFile? ──> LoadAddOn("TC_Sxxx")
                                        │
                              TranslateChat window shows the line
```

Measured latency from log line to window is expected to be 1–2 s; unverified in-game.

## 6. Best practices

### 6.1 Batch bursts, never publish per message

One publish costs one slot, regardless of how many lines it carries. So the unit of cost is the
*burst*, not the message.

- Coalesce with a quiet window (`min_publish_interval`, default 4.0 s, the owner's suggestion was
  5 s — that is fine, it only trades ~1 s of latency for fewer publishes).
- Publish **only when the payload differs** from the last one (signature over `name`+`text`).
  Re-publishing identical content burns slots for nothing.
- Measured on the PoC: 18 foreign-language lines in 25 s — one line every 1.4 s, far denser than
  any real party — produced **4 publishes**. A normal group produces one publish per burst,
  realistically 10–40 per hour.
- Keep a `backlog_max` of ~25 entries: the bridge also writes the newest entries into
  `TranslateChat/Inbox.lua`, which the addon loads at login and on `/reload`. Nothing is ever
  lost, it can only be late.

### 6.2 Budget policy

- Track the remaining budget in the bridge and ship it in every payload (`left`).
- Stretch the interval when the pool runs low: ×1.5 below 80 slots left, ×2.5 below 30. The last
  slots should go to the lines that matter.
- At 0 the bridge switches to **reload mode**: it keeps the backlog file fresh and stops spending
  slots. In-game `/tc reload` (a slash handler calling `ReloadUI()`, which is hardware-gated the
  same way the built-in `/reload` is) refills the pool in about a second and keeps the window
  position.
- Pool size is a config choice: `python make-slots.py --slots 1000` (game must be closed). Each
  slot is two tiny files; 1000 slots ≈ 2000 files, ~1.2 MB, 5× budget. Costs: startup scan time
  and 1000 entries in the addon list — Forever does not know `ShowInAddOnList`, so they cannot be
  hidden.
- Do not silently spend slots on polling. Polling without a signal that a slot holds data costs
  one slot per poll (20 s polling = 66 minutes per 200 slots).

### 6.3 Jargon masking is mandatory

Free engines mangle WoW vocabulary, and it is not subtle. Verified against
`translate.googleapis.com` (PL→DE):

| input | raw translation | verdict |
|---|---|---|
| `potrzebuje dispella` | „ich brauche eine **Bannung**" | wrong |
| `moge tankowac` | „ich kann **auftanken**" | wrong |
| `кто идет в подземелье` | „wer geht in den **Kerker**" | wrong |

Fix: replace known terms with a neutral token before the request and restore them afterwards.
`XQ1`, `XQ2`, … survive translation untouched, and the engine still inflects the article around
them correctly („ich brauche einen **XQ1**").

- match stems with up to 4 extra word characters, otherwise inflected forms slip through
  (`tankowac`, `dispella`, `bossa`);
- restore by index (`XQ(\d+)`), not by re-translating the token;
- bracket variants (`<term>`, `{{term}}`) survive too, but private-use characters (U+E000) are
  swallowed — do not use them;
- keep the list short and WoW-specific (dispel, tank, healer, dps, pull, aggro, buff, debuff,
  taunt, kite, proc, aoe, gcd, mana, threat, dungeon, raid, boss, mob, trash, wipe, loot, greed,
  roll, stealth, interrupt, kick, summon, portal).

### 6.4 Cost and noise control

- Script gate: Cyrillic, Greek, CJK, Hangul, Thai, Arabic always qualify. Latin text needs
  `min_words` (3) words and no German/English stop words.
- After the translation, check the `detected` language from the API response and drop the line if
  it is already the target language. Never touch `ok`, `gg`, `1`, `^^`.
- Cache by SHA1 of the source text (chat is highly repetitive, expect 60–80 % hits).
- Never translate the player's own lines (`self_name`) — the API would mangle the name too.

### 6.5 Payload and I/O safety

- Write atomically: temp file + `os.replace`, for `Inbox.lua` and for the signal WAV. A half
  written Lua file would throw a load error inside the client.
- Escape backslashes, double quotes and newlines when generating Lua; strip control characters.
- In the addon, neutralise `|` in foreign text (`gsub("|", "¦")`) before handing it to a
  font string — otherwise chat text can inject colour codes or item links into the UI.
- Never read or write the game's memory, never inject, never patch the client, no external CDNs.
  Everything here stays inside "the client reads its own addon files" and "the client writes its
  own log".

### 6.6 Failure policy

- Timeout, 429, garbage response: skip that line and keep going. A missing translation must never
  block the queue.
- Three consecutive API errors: back off 30 s.
- Slot exhaustion: reload mode, never an error dialog.
- Chat log missing: say so and exit with the path it looked for, instead of running blind.

### 6.7 Addon conventions (repo rules)

- Pure Lua, no global namespace pollution beyond `TranslateChatDB` plus the
  `TranslateChatSlotCount` / `TranslateChat_OnSlot` the bridge payload needs.
- `## Interface: 16001, 11503`; slot TOCs `## Interface: 16001, 11503` and `## LoadOnDemand: 1`.
- DE/EN localization for every user-visible string.
- `ScrollingMessageFrame` instead of a tooltip/frame hack; colour textures instead of
  `BackdropTemplate` (not available on 11503); `SetTimeVisible(0)`, `SetFading(false)`,
  `SetMaxLines(400)`.
- No `/run` based probes in this client: once an addon has touched the chat frame, `/run` is
  blocked with `ADDON_ACTION_BLOCKED`. Slash handlers only.

## 7. What is verified

Bridge side, real runs (Python 3.14, real gtx API, sample log in client format):

- channel whitelist: `PARTY` translated, `GUILD`/`SAY`/`RAID` skipped, own lines filtered;
- DE/EN lines dropped, PL/RU translated;
- jargon masking: before „ich brauche eine Bannung", after „ich brauche dispel";
- batching: 18 lines / 25 s → 4 publishes (`#1/300` … `#4/300`, `Budget 296`);
- budget: with `slots=3` and `slots=1` the counter, the interval stretch, the reload-mode switch
  and the backlog file all behave as designed;
- generated Lua compiles (checked with fengari, Lua 5.3 parser — the code itself stays 5.1
  compatible).

## 8. Not verified — the in-game test plan

Run in this order, stop at the first failure and report which step died.

**Step 1 — does the client write the log?**
`/chatlog` in game, then have someone (or a second account) write into party chat.
Expected: new line in `_forever_/Logs/WoWChatLog.txt` shaped like
`MM/DD HH:MM:SS.mmm  [Gruppe] Name: text`, and it appears within a second.
Failure ⇒ outbound channel dead; report the client locale and what the file does contain.

**Step 2 — signal channel.**
Install both addons, restart the client (mandatory: the slot folders must exist at start), log in,
`/tc status`.
Expected chat line: `TranslateChat geladen — 0/200 Slots, /tc help` and `sound=true`.
If it says `Signal-Kanal nicht nutzbar (empty=…, valid=…)` the WAV trick does not work here ⇒
fallback is polling (the ticker already drops to 20 s), but then the pool must be much larger
(`--slots 1000`).

**Step 3 — first publish.**
With the bridge running (`python bridge.py --once` after one foreign party line), the bridge log
must show `[publish] #1/200 -> sig/001.wav, N Zeile(n), Budget 199`.
Expected in game within ~2 s: window appears with the translated line (plus the original below it,
grey, `showOrig`).

**Step 4 — freshness.** Write a second line. The bridge publishes `#2` and raises `sig/002.wav`.
If the window shows the *old* text again, the client caches `Inbox.lua` content ⇒ report; the
design needs a per-publish file then.

**Step 5 — many messages.** Write 20 lines in a burst, 1 s apart.
Expected: ~3–5 publishes, all lines visible, order preserved, no duplicates.

**Step 6 — budget.** `/tc status` shows `geladen N/200` and `laut Bridge noch M`.
Force exhaustion with `--slots 2` in `config.json`, then `/tc reload` and check the pool is full
again, the window keeps its position and the backlog appears.

**Step 7 — rough edges.** `/reload` while the bridge runs (must not break), client restart with a
stale `Inbox.lua` on disk (must not spam the last story twice), combat (no protected-frame
errors), Cyrillic/Chinese originals (font coverage — if boxes appear, bundle a font with the
needed glyph range or hide `showOrig` by default).

Report back: exact client version, `sound` flag, publish/`seq` numbers, what the window showed
per step, and the client's own error output (`/console scriptErrors 1`).

## 9. Config reference (`config.json` next to `bridge.py`)

- `addons_dir` — `…/Interface/AddOns` (must contain `TranslateChat/`).
- `chatlog` — full path to `WoWChatLog.txt`; auto-detected next to `addons_dir` if empty.
- `channels` — `["PARTY", "INSTANCE_CHAT"]` by default; add `RAID`, `GUILD`, `WHISPER`,
  `SAY`, `YELL`, `CHANNEL`, `OFFICER` as wanted.
- `target` — `de`.
- `self_name` — character name, so own lines are skipped.
- `min_words` — 3 (latin script gate).
- `min_publish_interval` — 4.0 s quiet/coalescing window (5.0 is fine).
- `debounce` — 0.45 s, wait for a burst to finish before translating it.
- `poll` — 0.4 s log polling.
- `slots` — must match `make-slots.py --slots`.
- `backlog_max` — 25 lines kept in `TranslateChat/Inbox.lua`.
- `cache` / `max_cache` — SHA1 cache in `cache.json`.

CLI: `python bridge.py [--addons-dir DIR] [--chatlog FILE] [--once] [--from-start]`.

## 10. Open questions

- Can a spent slot be recycled without `/reload` (e.g. `C_AddOns.DisableAddOn` + `LoadAddOn`)?
  Untested. If yes, the pool limit disappears.
- Does the client read a *modified* `Inbox.lua` for a slot it has never loaded? The design assumes
  yes (content is read at load time).
- Does the client pick up slot folders created while it is running? Assume no, hence "game closed".
- Font-metric encoding (widths of a generated font as a data channel) would remove the pool limit
  entirely; considered too fiddly, dropped by owner decision.

## 11. Prior art

- `chelinho139/wow-ai` — architecture notes on the sandbox, the load-on-demand slot mailbox and
  the sound signal (the same 200-slot pool).
- `rdimascio/wowgpt` — transport alternatives; same constraints, pixel-strip outbound channel.

Both channels used here (chat log out, addon loading in) are the client's own documented
behaviour; nothing is injected, hooked or patched.
