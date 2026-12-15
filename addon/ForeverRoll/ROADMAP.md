# ForeverRoll — Roadmap

Open features from the second audit (status: the code of `main`; features not listed here are done). Q1–Q9 are done, and from phase 1 also M2, M6 and M8.

Standing rules:
- No auto-rolling.
- No inspecting other players (that is why M5 "upgrade for whom?" was dropped).
- Chat only on click, through `GroupChat:Send`.
- Local data only, no group sync.

Effort: S up to about 1 day, M 2–4 days, L more than a week.

## Next (medium)

- [ ] **M1 Set progress on the card** (M): "part 3/8 of set X — you have 2". Uses `setID` from
  `GetItemInfo` (return value 16). *Verify in game that both clients fill it.*
- [x] **M2 Alt overview** *(done: Statistics → "compare characters")* (M): all your characters side
  by side with rolls, wins, luck and recent runs. The data is already there (`run.char`).
- [ ] **M3 Statistics per raid ID and week** (M): based on `GetSavedInstanceInfo`. The weekly
  comparison starts on the reset day. *Verify instance IDs and reset times on Forever in game.*
- [ ] **M4 Trade-window reminder for bind-on-trade loot** (M):
  - Reads `BIND_TRADE_TIME_REMAINING` from the tooltip and shows "1:42 h left to trade" when
    trading with that player.
  - The player puts items into the window; the addon never does.
  - *Verify in game whether the client lets bound loot be traded at all.*
- [x] **M6 Look presets and LibSharedMedia** *(done: presets on "Look", card texture, sounds per
  event)* (M): ready-made combinations "Classic", "Compact", "Minimal" and "Colorful", plus
  textures and sounds from LibSharedMedia when it is loaded.
- [x] **M8 Deathroll seasons** *(done: season button in statistics, monthly balance on the Deathroll
  card)* (S–M): balance and leaderboard per month, next to "all time".
- [ ] **M9 Data archive** (M):
  - Old runs are condensed into monthly summaries.
  - An export is offered first; condensing takes two clicks.
  - Cross-check against the numbers of the dry run.

## Later (large)

- [ ] **V1 Local points light** (DKP replacement for guild leaders, L)
- [ ] **V2 Run planner:** "where is the next run worth it?" (M, builds on Q5)
- [ ] **V3 BiS list import** into the wish list (L) — *partly done: text import (Wowhead address, item links, ID list; `/fr wish import`) and the stars of Forever Leveling BiS as a wish-list source. Open: a real BiS-site import and per-spec lists.*

## Open in-game checks

- Edit mode and `/fr move`.
- Wish list text import (wish tab, "Import", or `/fr wish import`): does pasting a Wowhead address, item links and an ID list
  work in the real edit box, and do the names fill in after a moment?
- Leveling BiS wish list: do the stars (BiS, pre-BiS, account lists) give the golden card on Forever, and does a card show
  "Wish list (Leveling BiS)"?
- Pop-up words (RARE!/EPIC!, CLOSE!): position over the die, readability on the light theme, the pop and the light
  behind the big ones on both clients, a LibSharedMedia font, the tone for an epic item.
- The badge with FlareUI and `/fr owner`.
- The raid tooltip.
- Dice skins, animations and sounds.
- The width of the tabs in the people tab, the guild and friend filters.
- The options window: text widths, scrolling, the entry in the game menu, taint.
- Master looter assignment.
- Package 8: do the presets work? Are LibSharedMedia textures and sounds found? Is the alt view
  readable?
- Package 7:
  - Does Q1 detect ElvUI's `lootRoll` setting?
  - What does the tour look like?
  - Does the data bar show up in Titan Panel or ElvUI?
  - Does Q4 recognise "already known" on Era through the scan tooltip?
  - Does the text-to-speech output (Q9) work on both clients?
- The audit round: the note box of a person (is the text saved when the box loses the focus, does the box come back on
  its row after a redraw), the checkbox rows of the options window (is the whole label clickable), the clamped windows
  (history, wish import, soft reserve, tournament) and the default place of the tournament window on a 1024x768 client.
