# KoalaWoW — addons for World of Warcraft: Forever

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Four independent addons for **World of Warcraft: Forever** (Classic-based ruleset; primary TOC
`16001`, Classic Era `11503` as a secondary target), plus a local, zero-telemetry web cockpit for
the auction-house data one of them collects.

Everything here runs inside the client's own Lua sandbox: no memory reading, no DLL injection, no
input automation, no network calls from the game, no telemetry, no external CDNs. The addons only
touch what the client offers an addon — its frames, its events and its `SavedVariables`.

## Addons

| Addon | What it does | Slash commands |
|---|---|---|
| [**ForeverAHProfit**](addon/ForeverAHProfit) | Auction-house profit, deposit risk, stack splitting and arbitrage analysis, with a cached tooltip overlay and a vendor-price learner. | `/fah` |
| [**ForeverRoll**](addon/ForeverRoll) | Animated d100 roll stage that replaces the Blizzard loot-roll frames, plus Deathroll tournaments, soft reserve, dungeon loot history, statistics and achievements. | `/fr`, `/froll`, `/foreverroll`, `/rolls` |
| [**Koala Gold**](addon/KoalaGold) | Gold per hour: counts picked-up money and items per session and with a stopwatch, with a loot/quest/junk breakdown and a per-zone history. Bright green suit, pot of gold included. | `/koalagold`, `/kg`, `/goldclock`, `/gclock` |
| [**Shut the Clam Up!**](addon/ShutTheClamUp) | Clam shucker, bag unclogger and pearl counter — one click per clam, with interaction safety guards and an optional pun generator. | `/stcu`, `/shuttheclamup`, `/clam`, `/shuck` |

Each addon is self-contained: its own folder, its own `.toc`, its own saved variable, no required
dependencies on the others. Optional integrations (TSM, Auctionator, Auctioneer) are only read when
those addons are present.

## Documentation

| File | For |
|---|---|
| this README | what the suite is, install, what each addon does, privacy, development |
| [CONTRIBUTING.md](CONTRIBUTING.md) | how to send a change: setup, tests, commits, bug reports |
| [AGENTS.md](AGENTS.md) | technical map for coding agents and contributors: layout, test harness, conventions, product rules, per-addon notes |
| [addon/GoldClock/README.md](addon/GoldClock/README.md) | GoldClock in depth: counting model, the profession panel, price sources, the update-prices button |
| [addon/ForeverRoll/ROADMAP.md](addon/ForeverRoll/ROADMAP.md) | open ForeverRoll features and the list of checks that need the real game |
| [research/translate-chat](research/translate-chat) | TranslateChat proof of concept, design notes, measurements ([README](research/translate-chat/README.md), [RESEARCH](research/translate-chat/RESEARCH.md), [probe](research/translate-chat/probe/README.md)) |

CurseForge releases: in preparation — the links will be added here and in each `.toc` as
`## X-Website` once the projects exist.

## Installation

**Manual (works today):** copy the addon folder you want into
`<WoW>/_forever_/Interface/AddOns/` (Forever's client folder; `_retail_`, `_classic_era_` or
`_classic_` for other clients), restart the client, enable the addon on the character-select screen. In game,
type the addon's command with `help` for its options, e.g. `/fr help`.

**CurseForge:** addons will be published there as separate projects, so you can install and
update them individually.

## ForeverAHProfit

- Pure Lua, one global (`ForeverAHProfitDB`).
- Full scans (`GetAll`) are hardware-event gated: they only run from a real button click and only
  when `CanSendAuctionQuery()` allows it, with the 15-minute cooldown enforced.
- Coroutine and frame-budgeted scan loop (≤ 300 auctions or < 3.5 ms per tick), passive live-search
  hooking (< 0.2 ms).
- `MERCHANT_SHOW` vendor learner with faction reputation normalisation and limited-supply alerts.
- Cached `GameTooltip` profit / risk / break-even overlay.
- Exports its data as `SavedVariables` for the web cockpit below — written by the client on
  `/reload` or logout, read locally in the browser.

## ForeverRoll

- Drop-in replacement for the default Need/Greed/Disenchant/Pass frames, with an animated d100
  die (`AnimationGroup` + custom textures).
- Tracks item rolls, custom `/roll` ranges, Deathroll chains and dungeon loot grouped per instance
  run.
- Split stage (default, can be disabled): the roll that waits for your choice stands alone in the
  middle, the rest queue behind it as a "+N" mark or as small rows; after your choice the card
  moves to a results list in a corner. Both parts are movable (`/fr move`).
- Item value on the card: vendor price plus auction value (TSM average sale price, otherwise
  Auctioneer, otherwise Auctionator); the icon shows the normal item tooltip.
- History and statistics browser, four-tab options window (themes, scale, alpha, animation speed,
  sounds, position), solo test simulators.
- `/fr trace` prints the last roll events with the reason behind them (which place, which mode, card
  shown or not) plus the switches that decided it — for the case where a card does not appear.
- Own words and own die (`Texts & die` page): the text on the die before you roll (`d100` by default),
  its colour, its size and its face (a texture from LibSharedMedia), the card's status lines — while
  the roll runs, for a winner (with `%s` for the name and the choice), when everybody passed and
  instead of the countdown (`%d` seconds) — and all nine pop-up words (rare/epic/legendary new, your
  100, one point decided it, a tie, your 1, a 1 against a high roll, an item of the wish list). Empty
  keeps the shipped text; a text without placeholders is shown exactly as typed and a placeholder that
  does not fit never breaks the card.
- Lines that announce a loot roll name the item, not the roll. On Forever the loot id is the
  encounter id, so when two rolls for the same item are open a line that says *you* chose or
  rolled is ignored rather than applied to the wrong roll — that one would take the choice off a
  roll you could still answer. Result lines and the loot history API still reach the history.
- The card folds the picks: the winner and your own roll keep their own line, everybody else is one line per
  choice with the count and the names ("Greed ×4: Mira, Lena, Joran, Kurt") and, once the roll is over, a
  grey line names who never picked at all. One item no longer takes five lines, so the results corner
  stays readable when the group is big or somebody never reacts.
- Deliberately no auto-roll and no inspecting other players. Open work is tracked in
  [ROADMAP.md](addon/ForeverRoll/ROADMAP.md).

## Koala Gold

Details: [addon/KoalaGold/README.md](addon/KoalaGold/README.md).

The folder and the TOC are called `KoalaGold`; the saved variables keep their old name `GoldClockDB`, so the
counted sessions, the price book and the profession settings of an older install are simply there. The old slash
commands still work.

- Counts money and items you actually pick up: per session (from login) and with a stopwatch that
  snapshots money and bags when you start it.
- Each item counts at its vendor price or its auction price, whichever is higher; soulbound items
  at vendor price only. Auction price: TSM average sale price, otherwise Auctioneer market value,
  otherwise Auctionator.
- Money counts only where it was picked up — from a loot window, a loot line in chat, or a quest.
  Vendor, mail, trade and auction money never counts; those windows (and a moment after closing
  them) hold the items still, so selling something you looted never counts twice.
- Loot money, quest money and junk are counted separately; a profession window does not count.
- Settings behind the gear next to the close button (`/goldclock settings`): coin display, idle
  pause, lock, window size, profession panel on/off.
- Instance tab: a run starts and ends with the instance by itself; finished runs go into a history
  ranked by gold per hour. Optional goal (`/goldclock goal 100g`) with progress and time left.
- **Profession panel**: a flat panel under the profession window shows the selected recipe with profit
  per hour, per craft, reagent cost and sale value — one column per price source — plus the best
  learned recipes by profit per hour. Time per craft is the recipe's cast time; the auction cut is 5%
  (`/goldclock craft cut 15`). Columns: **TSM** (market value), **Auctionator**, **Auctioneer** (only with
  Auc-Advanced) and **Safe** (with TSM and Auctionator: reagents at Auctionator's price now, the result at
  TSM's average sale price). Recipes with a TSM sale rate below 0.25 are not rated
  (`/goldclock craft rate 0.5`, `rate 0` shows all); cooldown recipes get no hourly rate; `~` marks
  estimated prices.
- **Update prices** button (or `/goldclock craft scan`, at an open auction house, Auctionator only):
  one Auctionator search over the items of your recipes (results and reagents; names the client does not
  know yet are loaded first), started by your click; the chat line says how many results, reagents and
  unnamed items it covered. Shift-click: only the selected recipe.
- **Amount of crafts** (`x5`, `x20`, ... button): total profit, time and reagent cost for that many crafts (bought through the offers seen in the last listing you opened, cheapest first, not price x amount; a last row says how many crafts pay off before the dearer offers eat the profit), and a
  "Search reagents" button that searches them with Auctionator in the amounts needed. The update button turns
  amber when the prices of the selected recipe are 3+ days old; a click on a recipe of the best list opens it.
- **MAX** is a switch, not a one-shot: switched on, every recipe you open is set to what your gold buys at the
  current prices (less the buffer), so you click the recipe and the amount is right — no clicking MAX on
  every row. Click it again to stop; the MAX button on a row still sets that one recipe, and `/koalagold
  craft max on|off` does the same as the switch. A recipe it could not plan (no prices yet, no gold) is
  retried later instead of being skipped. It plans; it buys nothing. `/goldclock craft qty 250` sets any number.
- **AH** next to the amount (and on every row of the best list): a plain search at the auction house for what
  the recipe makes, and the chat line says what the last pieces seen cost for the amount set — so "x100" tells
  you what 100 pieces cost before you buy anything. Needs the auction house open; nothing is bought or posted.
- **Sorting by column**: a click on a heading of the best list sorts by that column (name, or any price
  source), a second click turns the direction around; the active heading carries an arrow and the choice
  survives a reload. In "my gold" mode one heading walks through its numbers (profit → crafts → return → time
  → cost), shift-click turns the direction.
- **Only favourites** (★, only where the client knows recipe stars): the list shows just the recipes you starred
  in the client's own profession window — in both modes — and the setting is remembered
  (`/goldclock craft fav`). The classic client has no stars, so the button is not there and the filter stays off.
- **Where the numbers come from:** hover a price column's heading and the tooltip names the figures behind
  it (sale value and reagents with the source that answered, marked when a price is only the vendor's or
  when it is approximate). `/koalagold craft prices` prints the same for every item of the open recipe:
  TSM market, TSM region, Auctionator and vendor price per piece — a dash means that source has no price.
  A price of zero from a price addon counts as no price, so an unknown item can never look free. A reagent
  costs the cheaper of vendor and auction house — a vendor that asks 20 g for a herb the house sells at 11 s
  is not the price you pay.
- **At a merchant** (tooltip on anything the merchant sells): what it costs here per piece, what the sale at the
  auction house leaves after the cut (5 %, `/goldclock craft cut 15` for another rate) and the margin in copper and
  in percent — green for a profit, red for a loss. The sale price is TSM's average sale price first, then its market
  value, then Auctionator, then Auctioneer; the line says whose number it is. A merchant slot that sells a stack is
  priced per piece. Nothing is bought. `/goldclock merchant off` switches it off.
- **Recipe tooltip** (hovering a recipe in the profession window): one line per price source with the profit of a
  single craft and the margin on the reagent cost, after the cut — TSM, Auctionator, Auctioneer, whichever are
  loaded. It works for a recipe you have *not* learned yet, which is exactly where a price addon's own tooltip stays
  empty: the reagents are in the recipe tooltip anyway, so the cost can be priced. Unpriced reagents or an output
  without an auction price are said in grey instead of a made-up number; a recipe that makes no item gets no line.
- **List mode** "my gold": instead of the best recipes per hour, the best use of the gold you carry (less a
  10% buffer, `/goldclock craft buffer N`): how many crafts it buys through the offers seen, cost, profit and time.
- **Price book**: prices seen at Auctionator are kept for good (per realm and faction) with the time they
  were seen, so the age shows to the hour and prices survive Auctionator forgetting them (`/goldclock craft
  prices`). Buying prices of reagents (Auctionator and Safe columns) are the average of the cheapest 10 pieces
  once you have opened the item's listing at the auction house, so one cheap offer cannot skew the result;
  `?` marks an unchecked price, `!` a thin market (fewer than 10 pieces).
- The panel is hidden without a price addon and for linked, guild and NPC crafting windows. It reads the
  window and does not replace the cost line of Auctionator or TSM; its numbers can differ from theirs.
  Works with the Retail-style (`C_TradeSkillUI`) and the Classic window.
- Own saved variable (`GoldClockDB`), no link to the other addons.

## Shut the Clam Up!

- Shucks clams, unclogs the bags and counts pearls. One click opens one clam (HUD button, settings
  button, `/stcu shuck`); the automatic mode is an explicit opt-in (`/stcu auto on`) and capped per session.
- Strict interaction guards: never in combat, and never while the merchant, auction house, bank, mail,
  trade or profession frame is open; pearls are counted from the bags, so the client's auto-loot does not
  break the statistics.
- Draggable mini HUD, selectable persona themes, toggleable pun mode.

## Web cockpit (`/web`)

A local, zero-dependency page for the auction-house data: drop the exported `SavedVariables.lua`
onto it and it parses the file in the browser (`FileReader`, no upload, no server round-trip).

- Batch, stack-splitting and deposit-risk simulator, pre-loaded with a `62x Rune of Teleportation`
  benchmark.
- NPC-to-AH arbitrage, vendor shuffle and a full market explorer.
- Pure ES modules, no runtime dependencies, no trackers, no CDN.

### Precision

All money math runs in integer copper (`1g = 100s = 10,000c`) to avoid floating-point drift:

- effective unit cost: `floor(baseCost × (100 − repDiscountPct) / 100)`
- stack deposit: `max(minDeposit, stackQty × unitDeposit)`
- break-even: `ceil(cost / (1 − ahCutRate))`, risk-adjusted with `R` expected expirations
- recovery ratio: `totalDeposit / netProfit₀`

### Layout

```
+-------------------------------------------------------------+
| WoW client (Forever / Classic / Era)                        |
|  addon/ForeverAHProfit/                                     |
|   Core.lua  Locales.lua  VendorData.lua  Calculator.lua     |
|   Scanner.lua  TooltipAndUI.lua  ConfigUI.lua               |
+----------------------------+--------------------------------+
                             | SavedVariables/ForeverAHProfit.lua
                             v  (local drag & drop, FileReader)
+-------------------------------------------------------------+
| web/                                                        |
|   js/currency.js   copper -> g/s/c, inline SVG              |
|   js/engine.js     stack splitting, ROI, break-even         |
|   js/luaParser.js  client-side Lua table tokenizer          |
|   js/presets.js    Classic/Forever scenarios                |
|   js/app.js        reactive UI, arbitrage cockpit           |
+-------------------------------------------------------------+
```

## Privacy and compliance

- No memory reading, no DLL injection, no input automation, no client patching.
- Auction-house queries only from a real user click (`OnClick`), always behind
  `CanSendAuctionQuery()` and the 15-minute cooldown (ForeverAHProfit). GoldClock's "update prices"
  hands a plain search to Auctionator on a click or slash command; it never buys, posts or sells.
- Data leaves the game only through the client's own `SavedVariables` file, which the client writes
  on `/reload` or logout — and it stays on disk, in the browser.
- No analytics, no telemetry, no outbound requests, no external fonts or scripts.

## Development

Requires Node.js (the web cockpit has no runtime dependencies; Node runs the static server and the
tests; `npm install` pulls `fengari`, the Lua VM of the addon tests). Python 3 is needed only for the
research tooling.

```bash
npm install             # once
npm start               # serve the web cockpit on http://127.0.0.1:4173
npm test                # everything (a few minutes)
npm run build:vendors   # rebuild the vendor database from the game data export
node --test --test-concurrency=1 web/tests/goldclock.test.mjs   # one file
```

The addon sources are plain Lua. There is no linter: the tests load the real files in TOC order on a
mock client (`web/tests/helpers/wow-mock.lua`, run in `fengari`) for both clients (Forever `16001`,
Era `11503`) and both languages (enUS, deDE), drive them through events and buttons, and fail on leaked
globals and on events or APIs the real client does not have. Textures of ForeverRoll are generated by
`scripts/generate-roll-textures.mjs`. What only the real game can show is not covered; see the open
in-game checks in the ForeverRoll roadmap and the "unverified" notes in the GoldClock README.

```
addon/<Name>/   the addon (.toc, Lua, Locales.lua)        web/tests/     all tests, mock client, fixtures
web/            cockpit (index.html, js/, styles/)        scripts/       generators for data and textures
research/       notes and proofs of concept                docs/          local analysis reports
```

## Research

[`research/translate-chat`](research/translate-chat) holds a proof of concept and design notes for
live in-game chat translation that uses the client's load-on-demand addon loading as a mailbox. It
is research, not a shipped addon.

## Contributing

Issues and pull requests are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md) for the workflow and
[AGENTS.md](AGENTS.md) for the technical map. In short: keep one folder per addon, no dependencies on the
other addons, no new globals beyond the addon's saved variable, slash entries and frames, English in
code and docs, German and English for user-visible strings, and run the tests before opening a PR.

## License

MIT — see [LICENSE](LICENSE).
