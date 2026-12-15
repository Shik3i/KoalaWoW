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
| [**GoldClock**](addon/GoldClock) | Gold per hour: counts picked-up money and items per session and with a stopwatch, with a loot/quest/junk breakdown and a per-zone history. | `/goldclock`, `/gclock` |
| [**Shut the Clam Up!**](addon/ShutTheClamUp) | Automatic clam shucker, bag unclogger and pearl counter, with interaction safety guards and an optional pun generator. | `/stcu`, `/shuttheclamup`, `/clam`, `/shuck` |

Each addon is self-contained: its own folder, its own `.toc`, its own saved variable, no required
dependencies on the others. Optional integrations (TSM, Auctionator, Auctioneer) are only read when
those addons are present.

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
- Deliberately no auto-roll and no inspecting other players. Open work is tracked in
  [ROADMAP.md](addon/ForeverRoll/ROADMAP.md).

## GoldClock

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
  pause, lock, window size.
- Instance tab: a run starts and ends with the instance by itself; finished runs go into a history
  ranked by gold per hour. Optional goal (`/goldclock goal 100g`) with progress and time left.
- Profession window: a flat panel under it shows the selected recipe with profit per hour, profit per
  craft, reagent cost and sale value, one column per installed price source (TSM, Auctionator,
  Auctioneer), plus the best learned recipes by profit per hour with a bar per rate. Time per craft
  is the recipe's cast time. Reagents cost the vendor price where Auctionator knows a vendor, else
  the auction price. The auction house cut is 5% (`/goldclock craft cut 15`).
- TSM column: today's market value (`DBMarket`, else the region sale average); recipes whose result
  has a TSM sale rate below 0.25 are not rated (`/goldclock craft rate 0.5`, `rate 0` shows all).
- "Safe" column (when TSM and Auctionator are both installed): reagents at Auctionator's price now
  (update the prices first; its heading shows how old they are), the result at TSM's average sale
  price (`DBRegionSaleAvg`, else `DBHistorical`) - what you make buying today's cheapest and selling
  at the long-run price. Slow sellers are not rated there either. Keep in mind that the cheapest
  offer is the price of the first few pieces only. Each heading explains itself when pointed at.
- Prices are asked of the price addons once per item and kept for 30 seconds, shared by the columns,
  the selected recipe and the best list (recipes share reagents).
- "Update prices" button (or `/goldclock craft scan`, at an open auction house, Auctionator only):
  searches every item of your recipes (results and reagents; names the client does not know yet are
  loaded first) with Auctionator so its prices are current (the chat line says how many results, reagents and unnamed items); Shift-click only
  the selected recipe. Auctionator's column shows how old its price of the result is.
- Cooldown recipes (transmutes, Mooncloth) get no hourly rate; with no price addon the panel stays
  hidden, as it is for linked, guild and NPC crafting windows (`/goldclock craft off` or the switch in the
  settings hides it, `/goldclock craft` tells what it found). It reads the
  window and does not replace the cost and profit line of Auctionator or TSM; its numbers can differ
  from theirs. Supports the Retail-style (`C_TradeSkillUI`) and the Classic window.
- Own saved variable (`GoldClockDB`), no link to the other addons.

## Shut the Clam Up!

- Shucks clams, unclogs the bags and counts pearls; on by default.
- Strict interaction guards: pauses in combat and while the merchant, auction house, bank, mail,
  trade or profession frame is open, with double-loot deduplication.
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
  `CanSendAuctionQuery()` and the 15-minute cooldown.
- Data leaves the game only through the client's own `SavedVariables` file, which the client writes
  on `/reload` or logout — and it stays on disk, in the browser.
- No analytics, no telemetry, no outbound requests, no external fonts or scripts.

## Development

Requires Node.js (the web cockpit has no runtime dependencies; Node is used for the static server
and the tests) and Python 3 only for the research tooling.

```bash
npm start          # serve the web cockpit on http://127.0.0.1:4173
npm test           # unit tests
npm run build:vendors   # rebuild the vendor database from the game data export
```

The addon sources are plain Lua, checked with `luacheck`-style syntax checks and the in-repo Lua
tests; textures are generated by `scripts/generate-roll-textures.mjs`.

## Research

[`research/translate-chat`](research/translate-chat) holds a proof of concept and design notes for
live in-game chat translation that uses the client's load-on-demand addon loading as a mailbox. It
is research, not a shipped addon.

## Contributing

Issues and pull requests are welcome. Please keep the shape of the project: one folder per addon,
no new globals beyond that addon's saved variable, no dependencies on the other addons, English in
code and docs, German and English for user-visible strings. Run `npm test` before opening a PR.

## License

MIT — see [LICENSE](LICENSE).
