# TranslateChat Probe — the five-minute test that decides the design

One tiny addon, no bridge, no files written, no network. It answers four questions that decide
whether live in-game chat translation is possible at all. If the answers are bad, building a pixel
strip or a fancier bridge is wasted work.

## Install

Copy `TranslateChatProbe/` next to `TranslateChat/` in `<WoW>/_forever_/Interface/AddOns/`, restart
the client, enable it on the character select screen. It must be a direct child of `Interface/AddOns`.

The sound check expects `TranslateChat/sig/_empty.wav` and `_valid.wav` from the PoC folder. Without
them the sound test reports an error instead of a result — nothing breaks.

## Test 1 — can an addon read chat at all (the gate)

```
/probe api
/probe chat
```
Write one line each in `/p`, `/s` and `/g`.

What you want to see:
```
[PROBE] PARTY text: readable len=37 match=true
[PROBE] PARTY author: readable len=5 match=true
[PROBE] PARTY first12: hej, moge ta
```
- `readable len=…` → chat text is normal data, the whole project is viable.
- `SECRET`, `SECRET/error (…)` or `nil` → the client hands out secret values. The addon cannot see
  the text, so a pixel strip cannot work there. Chat log filler (Test 5) and OCR do not read the
  string in Lua.

Repeat the same test **inside a dungeon/raid group** — that is the case where secret values would
show up first. Also test a whisper.

## Test 2 — is a sound file a usable signal?

```
/probe sound
```
Expected:
```
[PROBE] 0-byte file : ok=true returned=false
[PROBE] valid file  : ok=true returned=true
[PROBE] different return values — usable as a one-bit signal
```
This is the "wake up, a new slot is waiting" bit for the addon. Same return value for both files
means the sound cannot be used as a trigger and the inbound side needs another source of truth.

## Test 3 — can a slot be refilled after it was used?

Two steps, done by hand on the PC (no bridge needed):

1. `/probe slots TC_S001` → note the printed `seq=` and `first=` (comes from the file on disk).
2. `/probe slots TC_S002` → note `seq=` and `first=` again.
3. Now edit `TC_S001/Inbox.lua` in a text editor: change `seq = 1` to `seq = 99` and the text to
   `edited`.
4. `/probe slots TC_S001` → **the answer we are looking for**: does it print `seq=99` (the file was
   read again) or the old `seq=1` (the client cached the file)?
5. `/reload`, then `/probe slots TC_S001` again and repeat step 4.

Why it matters: 200 slots are only a meaningful budget if each slot can be refilled. If the client
caches a loaded file for the whole session, a slot can deliver **once per client start**, `/tc
reload` buys nothing, and the design has to live with a hard cap of *N publish bursts per session*.

## Test 4 — can Lua force the chat log to flush?

Run the PowerShell size watcher from §0 of the parent README, then:
```
/probe log
```
It calls `LoggingChat()` off/on/on and adds one padding line to the chat frame. Watch the file:
- size jumps after `/probe log` → the log is a usable (slow) channel after all,
- nothing moves → the 48 KiB block behaviour is confirmed, the log stays dead as a live channel.

## Test 5 — does filler push the chat log to disk?

Outside a group, with the PowerShell size watcher from §0 running and `/chatlog` on:

1. `/probe fill` → does the file grow **immediately** by about 48 KiB? Then filler reaches the log.
2. `/say testzeile`, then `/probe fill` → is `testzeile` in the file right away?
3. `/probe auto` → filler follows every incoming chat line without reading it.
4. `/probe hide` hides the filler in the chat window; repeat step 1, because hidden lines may not be
   logged.

To simulate the dungeon restriction in town (reported by
[WhatsAHanzi](https://github.com/ParogDev/WhatsAHanzi), not verified by us):
`/console addonChatRestrictionsForced 1`, then `/probe chat`. Set it back to `0` afterwards.

If Test 5 works, a failed Test 1 is **not** the end: the client writes the chat line into the log
itself and the addon only needs the event. See [`../RESEARCH.md`](../RESEARCH.md).

## What the answers mean

- **Test 1 fails** → the pixel strip is out in that place. Check Test 5 (or OCR) before giving up.
- **Test 1 ok, Test 3 shows a fresh read** → the slot mailbox works as designed; build the outbound
  channel (pixel strip) next.
- **Test 1 ok, Test 3 shows a cached read** → inbound is capped per client start; decide whether
  that cap is acceptable before writing more code.
- **Test 2 fails** → inbound needs a different trigger than a sound file (for example a font or
  texture swap check), which is more work.

Report the exact `[PROBE]` lines back — they decide the next step, guesses are worthless here.
