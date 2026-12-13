# WoW: Forever — AH Profit, Risk & Arbitrage Suite

A high-performance, 100% local, dual-component Auction House analytics, arbitrage, and deposit-risk suite tailored for **World of Warcraft: Forever** (Classic-based ruleset with custom AH/deposit dynamics).

## Components

1. **`/web` — Zero-Telemetry Web Cockpit & Risk Simulator**
   - Pure ES2026+ modular JavaScript + HTML5/CSS3 (zero runtime dependencies, zero trackers, zero external CDNs).
   - Interactive **Batch, Stack-Splitting & Deposit Risk Simulator** pre-loaded with the `62x Rune of Teleportation` benchmark.
   - Client-side **`SavedVariables.lua` Drag-and-Drop Parser** (`FileReader` API) with NPC-to-AH Arbitrage, Vendor Shuffle (zero-risk gold), and Full Market Explorer tables.

2. **`/addon/ForeverAHProfit` — ToS-Compliant WoW Lua Addon**
   - Pure Lua sandbox, zero global namespace pollution (only `ForeverAHProfitDB`).
   - Hardware-event-gated full scans (`GetAll`) with strict `CanSendAuctionQuery()` and 15-minute cooldown enforcement.
   - Coroutine + frame-budgeted batch scanner (`<= 300` auctions or `< 3.5ms` per tick) + passive live-search hooking (`< 0.2ms`).
   - `MERCHANT_SHOW` auto-learner with faction reputation normalization and limited-supply profit alerts.
   - Cached `GameTooltip` profit/risk/break-even overlay.

3. **`/addon/ShutTheClamUp` — Standalone Auto-Clam Mini-Addon (DE/EN)**
   - Independent ToS-compliant clam shucker, bag unclogger, and pearl tracker (`/stcu`, `/shuttheclamup`, `/clam`, `/shuck`).
   - Default **ON** with strict interaction safety guards (pauses in combat or when Merchant/AH/Bank/Mail/Trade/Profession frames are open) and double-loot deduplication.
   - Draggable Mini-HUD widget, selectable funny persona themes (*Shut the Clam Up!*, *Silence of the Clams*, *Clam Slam*, *Clamageddon*, *Mother of Pearl!*, *Shuck Around & Find Out*), and toggleable pun mode.

4. **`/addon/ForeverRoll` — Animated d100 Roll Stage & Dungeon Loot History (DE/EN)**
   - Full replacement for Blizzard's default Need/Greed/Disenchant/Pass roll frames with custom animated d100 dice (`AnimationGroup` + custom 128×128 `.tga` textures).
   - Tracks item rolls, `/roll` custom ranges, automatic **Deathroll** chains, and direct dungeon loot grouped per instance run (`/fr`, `/froll`, `/foreverroll`, `/rolls`).
   - Split stage (default, can be switched off): the roll that waits for your choice stands alone in an action field in the middle, the others wait behind it as a "+N" mark or as small rows; after your choice the card goes to a results list in a top corner. Both parts are moved apart (`/fr move`, Edit Mode).
   - Item value on the card: the vendor price and the auction value (TSM's average sale price, otherwise Auctioneer, otherwise Auctionator); the icon shows the normal item tooltip.
   - Includes a 3-tab History & Statistics browser, a 4-tab customization UI (themes, scale, alpha, animation speed, sounds, position), and solo test simulators.

5. **`/addon/GoldClock` — Gold per Hour (DE/EN)**
   - Counts the money and items you pick up: passively per session (from login) and with a stopwatch (start, pause, reset) that takes your money and bags as they are at Start.
   - Each item is worth its vendor price or its auction price, whichever is higher; soulbound items only at the vendor price. The auction price is TSM's average sale price, otherwise Auctioneer's market value, otherwise Auctionator (a scan is only a snapshot).
   - Money counts only where it was picked up: from a loot window, with a loot line in the chat, or at a quest. Money from a vendor, the mail, a trade or the auction house never counts, also when the client sends no window event. Vendor, trade, mail, bank and auction windows (also through the interaction manager of newer clients) hold the items still, and a moment after closing: selling a picked-up item never counts twice. `/goldclock status` says what holds the items and how the last money was counted.
   - Loot money and quest money are counted apart, junk (grey items) is one part of its own; a profession window does not count either (crafted items were not picked up).
   - Settings behind the gear next to the close button (or `/goldclock settings`): money as coin symbols, letters or coloured letters, silver and copper shown or hidden, idle pause, lock.
   - The grip at the bottom right sizes the window: the width reflows everything, the height is the most the details and the history take (they grow and shrink with their content up to it); right click on the grip for the default size.
   - An instance tab: a run starts by itself in a dungeon or raid, stands still outside and begins anew with a new instance (another map, the reset message, or a new instance number in the GUID of its creatures); the last run goes into the history.
   - A finished stopwatch run goes into a history with its main zone; the history tab ranks the zones by gold per hour and lists the recent runs.
   - An optional goal (`/goldclock goal 100g`) with a progress bar and the time left at the current rate; an optional idle pause (`/goldclock idle`, off by default) leaves out time after 5 minutes without a pickup.
   - Slim draggable window with gold per hour, time and total; the details add a donut chart of where the gold came from (loot money, quest money, items, junk) and a table with the value of one piece and the total per item (`/goldclock`, `/gclock`). Own saved variable `GoldClockDB`; no link to the other addons.

---

## Architecture

```
+-------------------------------------------------------------+
| WoW Client (Forever / Classic / Era)                        |
|  /addon/ForeverAHProfit/                                    |
|   - Core.lua        (DB defaults, /fah slash commands)      |
|   - VendorData.lua  (Static DB + MERCHANT_SHOW learner)     |
|   - Calculator.lua  (Integer-copper profit & risk math)     |
|   - Scanner.lua     (Passive hook + coroutine GetAll scan)  |
|   - TooltipAndUI.lua(Cached tooltip + AH scan bar)          |
+----------------------------+--------------------------------+
                             | SavedVariables/ForeverAHProfit.lua
                             v (100% local FileReader dropzone)
+-------------------------------------------------------------+
| Local Browser (/web)                                        |
|   - js/currency.js  (Exact copper -> G/S/C + inline SVGs)   |
|   - js/engine.js    (Stack-splitting, ROI, Break-Even)      |
|   - js/luaParser.js (Client-side Lua table tokenizer)       |
|   - js/presets.js   (Classic/Forever test scenarios)        |
|   - js/app.js       (Reactive UI + Arbitrage Cockpit)       |
+-------------------------------------------------------------+
```

---

## Core Financial Mathematics (Integer Copper Precision)

All calculations run strictly in **Integer Copper (`c`)** (`1g = 100s = 10,000c`) to avoid IEEE-754 floating-point drift:

- **Effective Unit Cost:**
  $$\text{EffectiveUnitCost} = \left\lfloor \frac{\text{BaseCost} \times (100 - \text{RepDiscountPct})}{100} \right\rfloor$$
- **Stack-Splitting & Deposit Floor:**
  - $\text{FullStacks} = \lfloor Q / S \rfloor$, $\text{Remainder} = Q \bmod S$
  - $\text{StackDeposit} = \max(\text{MinAuctionDeposit}, \text{StackQty} \times \text{UnitDeposit})$
- **Net Profit & Risk-Adjusted Break-Even ($R$ Expirations):**
  - $\text{BreakEven}_{0} = \left\lceil \frac{\text{EffectiveUnitCost}}{1 - \text{ahCutRate}} \right\rceil$
  - $\text{BreakEven}_{R} = \left\lceil \frac{\text{TotalCost} + (R \times \text{TotalDeposit})}{1 - \text{ahCutRate}} \right\rceil$
  - $\text{RecoveryRatio} = \frac{\text{TotalDeposit}}{\text{NetProfit}_{0}}$

---

## Quick Start

### 1. Run the Web App Locally
Requires Node.js (for the built-in zero-dependency static server and unit tests):

```bash
npm start
# Open http://127.0.0.1:4173 in your browser
```

### 2. Run Unit Tests
```bash
npm test
```

### 3. Install the WoW Addon
Copy `addon/ForeverAHProfit` into your World of Warcraft client folder:
```
<WoW>/_classic_era_/Interface/AddOns/ForeverAHProfit
```
(or `_classic_` / `_retail_` depending on your client). Use `/fah help` in-game for commands.

---

## Blizzard ToS Compliance
- **No external memory reading, DLL injection, or input automation.**
- **Hardware event protection:** Full AH scans (`QueryAuctionItems` / `ReplicateItems`) only execute from a direct user button click (`OnClick`).
- **Server throttle enforcement:** Always checks `CanSendAuctionQuery()` and enforces the 15-minute `GetAll` cooldown.
- **Data bridge:** Exclusively via standard `SavedVariables` disk persistence written by the WoW client on `/reload` or logout.
