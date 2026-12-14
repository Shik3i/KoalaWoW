# TranslateChat — research log

Desk research from 2026-12-14. Only the chat log timing was measured by us (README §0); everything
else is taken from the linked sources or inferred, and is marked that way. Nothing here was tried
in game.

## 1. The constraint that decides: chat is secret inside instances

- The [Secret Values](https://warcraft.wiki.gg/wiki/Secret_Values) wiki page lists
  `SecretInChatMessagingLockdown`: values are secret during encounter / challenge mode / PvP
  restrictions and on communication-restricted maps such as dungeons and raids. *(documented)*
- [WhatsAHanzi](https://github.com/ParogDev/WhatsAHanzi) (`docs/limits.md`) reports that on Forever
  chat text in dungeons, raids and battlegrounds is a secret value, and names
  `/console addonChatRestrictionsForced 1` to reproduce it in town. *(their observation)*
- Consequence: an addon can probably not re-encode party chat inside a dungeon (pixel strip, memory
  buffer, own log lines). Outside instances it can. *(inferred)*
- The client still **renders** and presumably **logs** that chat. Methods that never read the text in
  Lua are therefore the ones that can work in a dungeon. *(inferred)*

## 2. Ways to get chat out of the game

| method | reads text in Lua? | expected in dungeons | latency | main catch |
|---|---|---|---|---|
| A. chat log + padding | no, only needs the event | likely | seconds | filler per burst, grows the log |
| B. OCR of the chat window | no | likely | ~1–2 s | OCR errors, small fonts, Cyrillic/CJK |
| C. pixel strip | yes | probably not | < 1 s | secret values |
| D. memory read (BabelChat) | yes (own buffer) | unclear | 0.25 s poll | ToS / anti-cheat; rejected |

### A. Chat log plus padding

[rdimascio/wowgpt#32](https://github.com/rdimascio/wowgpt/pull/32): the addon writes about 50 KB of
filler lines into the log so the 48 KiB buffer is flushed. The PR says `SendSystemMessage` lines are
local *(author's claim; API not confirmed in code)*. Measured by the author on macOS Forever only.

For us *(inferred)*: on an incoming party message the addon adds filler; the client's own log line
for that message goes out with the flush. The addon never needs the text. At 10–40 bursts per hour
this is about 0.5–2 MB of log per hour. The PR removes its filler on macOS only.

Open: do the filler lines reach the log on Windows, can they be hidden from the chat frame, are
dungeon party lines logged.

### B. OCR of the rendered chat

Either the bridge captures the screen area of the chat window, or the addon calls
[`Screenshot()`](https://warcraft.wiki.gg/wiki/API_Screenshot) when a chat event fires and the bridge
reads the new file from `Screenshots\` (wowgpt uses `Screenshot()` for its pixel strip).
Proposed in [BabelChat#19](https://github.com/Yumash/BabelChat/issues/19), never built.

Open: recognition quality with the game font; whether `Screenshot()` needs a hardware event, shows a
"screenshot taken" message or causes a stutter.

### C. Pixel strip

[wow-ai architecture](https://github.com/chelinho139/wow-ai/blob/main/docs/ARCHITECTURE.md): 4×4 px
cells in 8 colours, top-left corner, about 3.2 KB per frame, captured with GDI. Exclusive fullscreen
blocks the capture; an overlapping window probably corrupts frames *(inferred)*. Fine for open-world
and city chat, but probably useless for dungeon party chat.

### D. Memory read

[BabelChat](https://github.com/Yumash/BabelChat) reads an addon buffer with `ReadProcessMemory`. Its
own README quotes Blizzard's EULA and anti-cheat terms against this and says to use it at your own
risk. Rejected.

## 3. Inbound channel (translation back into the game)

The LoadOnDemand slot mailbox with WAV signals is prior art
([wow-ai](https://github.com/chelinho139/wow-ai/blob/main/docs/ARCHITECTURE.md)). Its document says
loaded files and raised signals stay cached until the client restarts, even across `/reload`.
The alternative without that machinery is an overlay outside the game (ruled out by the owner).

## 4. Chat log buffer, other reports

- [BabelChat](https://github.com/Yumash/BabelChat): about 4 KB and 1–5+ minutes (claim, retail).
- [wowgpt#32](https://github.com/rdimascio/wowgpt/pull/32): 48 KiB, macOS Forever (measured).
- Ours: 48 KiB, Windows Forever (measured, README §0).
- Old reports of flush only on logout/reload:
  [WoWInterface](https://www.wowinterface.com/forums/showthread.php?t=43380),
  [Warmane](https://forum.warmane.com/showthread.php?t=432732).

## 5. Next tests (in this order, the first two work without a group)

1. `/console addonChatRestrictionsForced 1`, then check with a small addon whether `/say` text is
   secret. Set it back to `0` afterwards.
2. Small addon: write ~50 KB of filler and watch whether the log grows right away.
3. In a real dungeon: does the party line appear in the log after the filler?
4. Only if A fails: screenshot a chat window with PL/RU text and try OCR on it.
