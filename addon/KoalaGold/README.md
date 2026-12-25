# Koala Gold

Gold per hour for **World of Warcraft: Forever** (TOC `16001`) and Classic Era (`11503`): what you pick
up, per session and with a stopwatch, and — at a profession window — the profit per hour of a recipe.
The folder and TOC are called `KoalaGold` (the addon was called GoldClock before); the saved variable keeps
its old name `GoldClockDB`, so nothing counted so far is lost. Slash commands: `/koalagold`, `/kg`,
`/goldclock`, `/gclock`. No dependency on the other KoalaWoW addons. Optional price addons:
TSM (`TradeSkillMaster`), Auctionator, Auctioneer (`Auc-Advanced`).

Install: copy this folder to `<WoW>/_forever_/Interface/AddOns/KoalaGold/`, `/reload`. Help: `/koalagold`.

## Slash commands

`/goldclock` (alias `/gclock`) `[show | hide | start | pause | reset | details | session | watch |
instance | history | settings | goal 100g | idle | coins icon/letters/color | silver | copper | lock |
unlock | craft | report | status]`

| Command | Effect |
|---|---|
| `craft` | status of the profession panel: switch, auction cut, price sources, API, window, sale-rate limit and whether TSM has sale-rate data |
| `craft on` / `craft off` | show / hide the panel (also a switch in the settings) |
| `craft tsm [on \| off]` (or `/kg tsm`) | enable or disable TSM prices everywhere (default: off when Auctionator is installed) |
| `craft depth` | check live AH offers (price tiers & exact quantities) for the selected product and non-vendor reagents |
| `craft cut N` | auction house cut in percent (default 5) |
| `craft rate X` | minimum TSM sale rate, `0` shows everything (default 0.25) |
| `craft budget` / `craft mode rate` | the list under the table shows the best use of your gold / the best recipes per hour (also the mode button) |
| `craft buffer N` | share of your gold that stays untouched in the budget mode (default 10) |
| `craft scan` | update prices, same as the button (auction house open, Auctionator only) |
| `craft prices` / `craft prices clear` | print every price source & orderbook volume for the selected recipe / delete saved prices |
| `craft book` | show how many items the realm orderbook holds and their age |

## How counting works (Core.lua)

A tracker remembers the bags when it starts (base); an item counts when you hold more of it than at
the start. Money counts only where it was picked up (loot window, loot line in chat, quest); vendor,
mail, trade and auction money never counts, and those windows hold the items still for a moment after
closing, so selling loot never counts twice. Items are valued at vendor price or auction price,
whichever is higher (soulbound: vendor only); auction price: TSM average sale price, else Auctioneer
market value, else Auctionator. This valuation is deliberately independent of the profession panel.

## The profession panel (Profession.lua)

A flat card under the profession window (`ProfessionsFrame` on Forever, `TradeSkillFrame` on Classic;
flips above the window when it would leave the screen). It reads the window and **never changes it**
and does not replace the cost/profit line of Auctionator or TSM — its numbers can differ from theirs.
Header: product icon, name, time per craft, auction cut. Body: one **column per price source**, rows
profit per hour (large) / profit per craft / reagent cost / sale value; below, "best learned recipes per
hour" with a bar per rate. Buttons: **x1** (amount of crafts), update prices, fold.

- **Amount of crafts**: the `x1` button cycles 1, 5, 10, 20, 50, 100 (saved in `craftQty`). From 2 on the table
  gets three rows - profit for that many crafts (with the total time at the cast time), the reagent cost, and
  "pays up to" - and a **Search reagents** button that hands the reagents of the selected recipe to Auctionator with the
  amounts needed (`quantity` = reagent count x crafts), a plain search like "Update prices".
  The cost is **not** "price x amount": for the Auctionator and Safe columns it buys through the **ladder of
  offers** of the last listing you opened (`GoldClockDB.prices[...][id][6]`: price, pieces, price, pieces ... up to
  600 pieces, valid 7 days): the cheapest pieces first, the dearer ones after (`GC:CraftBatch`). Marks: `?`
  a reagent without a listing counts every piece at the single lowest price, `!` more pieces needed than offers
  seen (the rest at the last known price). "Pays up to" walks craft by craft - the k-th craft costs the next n
  pieces of every reagent - and stops where one more craft would lose money (`price`) or where the offers seen end
  (`!`, `stock`). The TSM column has no ladder (flat market value) and shows no such amount. Not modelled:
  the sale price falling when you sell many pieces.
- **List mode** (button at the title of the list): "per hour" (default) or "my gold". The gold mode takes the
  money you carry less a buffer (`craft buffer`, 10 %), and for every learned recipe (priced at the Safe column,
  else Auctionator) walks craft after craft through the offers (the same ladder as above) until the gold would
  not reach, the offers seen end, or one more craft would lose money. It lists the five recipes with the most
  profit for that money: amount, cost, profit (and % of the cost), time at the cast time, and why it stops
  (`gold ends`, `price jump`, `offers end`, `limit` = 1000 crafts). One recipe per line, the budget is not split
  between recipes, and the money coming back from selling is not reinvested. A click opens the recipe.
- **Best list**: only recipes that were actually rated are counted against the pass limit (1200), and a rate that
  rests on the **vendor price alone** - no auction price is known for the product - does not enter the list: such a
  column shows `~` in the table instead. The list keeps its title and the **list mode** button even when nothing is
  rated, so the mode can always be switched from the panel; the line under it then says that no recipe was rated.
- **Stale prices**: the update button turns amber when the oldest auction price among the selected recipe's
  product and reagents is 3 days old or more (or was never seen); its tooltip says how old. When you open the
  auction house and all saved prices are at least 3 days old, one chat line says so.
- **Click in the best list** opens that recipe in the window (`C_TradeSkillUI.OpenRecipe` on the Retail-style
  window, `SelectTradeSkill` on the Classic one).

Columns (`SOURCES` in the file):

| Column | Result (sale value, less cut) | Price of a reagent not sold by a vendor |
|---|---|---|
| TSM | `DBMarket`, else `DBRegionSaleAvg` | the same TSM price |
| Auctionator | its AH price | its AH price |
| Auctioneer (only if Auc-Advanced is installed) | market value | market value |
| Safe (TSM **and** Auctionator) | TSM `DBRegionSaleAvg`, else `DBHistorical` | Auctionator's price now |

A reagent that Auctionator knows a vendor for costs the vendor's buy price in every column.

### The price book and the depth of the offers

- **Price book** (`GoldClockDB.prices[realm-faction][itemID] = { copper, seen, depth, pieces, depthSeen }`): every
  price the panel gets from Auctionator is kept for good with the time it was seen. Auctionator counts age in
  whole days and forgets after three weeks; the book shows the age to the hour and answers when Auctionator
  does not. A newer reading replaces an older one, an older reading never replaces a newer one. The book keeps at
  most 600 items per realm and faction (the one seen longest ago makes room for a new one), so it cannot grow
  without end. After
  "Update prices" the book reads Auctionator again at +4/12/30/90 s as the results arrive; a price of today
  that is read after a search counts as seen at that moment (Auctionator cannot tell finer than a day).
  Column heads show the age, coloured grey / amber (3 days) / red (7 days).
- **Depth.** Auctionator's database holds only the single lowest price, and the search results of a shopping
  list only the lowest price and the total quantity, so one absurdly cheap offer would make a reagent look
  cheap. A buying price (Auctionator and Safe columns, reagents only) is therefore the **average of the
  cheapest 10 pieces** whenever a listing of the item was looked at in the last 7 days. Two ways to get there:
  the panel listens to the game's own `COMMODITY_SEARCH_RESULTS_UPDATED/RECEIVED` and reads what the open
  listing shows (`C_AuctionHouse.GetCommoditySearchResult*`), and **"Search reagents" asks for it** — after its
  Auctionator search it sends one plain commodity search per reagent (at most 8, one at a time, each behind
  `CanSendAuctionQuery()`), reads the rows of each and prints the cheapest piece, how many pieces carry that
  price and the average of the cheapest 10 (`GC:CraftDepthCheck`, `GC:CraftDepthStep`, `GC:CraftDepthSeen`).
  A depth reading that is at least as new as the single price wins over it, even when it is **cheaper** —
  Auctionator's number is the lowest price of its *last* scan and must not cap a listing that was read after it.
  A listing only counts while the market has not moved away from it: once a later price shows another lowest
  offer than the listing's cheapest piece, the listing is history and its average no longer sets the cost (nor
  do the batch rows walk its ladder). Without a fitting listing the single price stands, marked `?`.
  Only items the panel has priced are written.
- Marks after the reagent cost: `?` only the lowest price is known (no listing seen), `!` fewer than 10 pieces
  on offer (thin market), `^` (Safe column) the lowest price was far below TSM's market value
  (< 60%), no listing was seen, so TSM's value is used instead. `~` (cost or time estimated) is as before.
- Selling prices are not depth-adjusted: the Safe column sells at TSM's average sale price anyway.

Rules in `GC:CraftEstimate(r, memo, key)`:
- value of the result = max(auction price net of cut, vendor sell price); soulbound results: vendor only;
- a reagent without a vendor or auction price falls back to its vendor sell price and the number is
  marked `~` (approximate); a recipe with a reagent that has no price at all is not rated;
- time per craft = the recipe's cast time (default 2 s when unknown);
- **cooldown recipes** (transmutes, Mooncloth; spell cooldown > 30 s) get no hourly rate;
- **slow sellers**: where TSM has a sale rate (`DBRegionSaleRate`, 0..1) below the limit the recipe is not
  rated (TSM and Safe columns); unknown rate hides nothing. `/goldclock craft` reports whether TSM has data;
- `perHour = floor(profit * 3600 / seconds)`.

Structure:
- Two adapters, `Retail` (`C_TradeSkillUI`: `GetRecipeSchematic`, `GetRecipeInfo`, `GetAllRecipeIDs`,
  selection via `ProfessionsFrame.CraftingPage.SchematicForm:GetRecipeInfo()`) and `Classic` (`GetTradeSkill*`),
  both producing `{ id, name, learned, outId, outMin, outMax, reagents = {{id, n}}, castSec, cooldown }`.
  `GC:CraftAPI()` picks one; the panel stays hidden for linked, guild and NPC crafting windows.
- Prices are asked through a memo (`Panel:Memo()`): once per item and source, kept 30 s (8 s within 10
  minutes after a price search), shared by the columns, the selected recipe and the best list.
- The best list is computed by `GC:CraftBestJob`, a resumable job stepped from `Panel:StepJob` with a
  ~4 ms budget per frame; the last finished list stays on screen while a new one is computed.
- Updates run from an `OnUpdate` on a child frame of the *profession window* (`f.driver`), because a
  hidden panel gets no `OnUpdate`; it hides itself when there is no API, no database or no price source.
- Events: `TRADE_SKILL_SHOW/CLOSE/LIST_UPDATE/DATA_SOURCE_CHANGED/UPDATE`, `GET_ITEM_INFO_RECEIVED`.

### "Update prices" (the button)

`GC:CraftScan(selectedOnly)`: with the auction house open and Auctionator installed, it builds one
search term per item of your learned recipes (results unless soulbound, plus all reagents, selected recipe
first, at most 150) and hands them to `Auctionator.API.v1.MultiSearchAdvanced("GoldClock", terms)` under
`pcall`. Names the client does not know yet are requested first (`C_Item.RequestLoadItemDataByID`) and
the search starts when they arrived (retry every 0.5 s, up to 10 times). The chat line reports
`N items: x results, y reagents, z without a known name`. Shift-click: only the selected recipe.
It is a plain Auctionator search (the same as its own shopping lists), started by the player's click or
slash command; it buys, posts and automates nothing.

Unverified in game: whether the click in the best list opens the recipe in the profession window (`OpenRecipe` is used by other Forever addons, not tried from here), whether `COMMODITY_SEARCH_RESULTS_*` carries the listing on Forever the way it does in the Retail client (the depth check relies on it, and so does the offer check of "Search reagents", which sends the item queries itself; Era's legacy listing is not read), whether the search refreshes Auctionator's price database on Forever (the legacy-AH
path writes it; the modern-AH path was only found for full and incremental scans), whether a search that
starts from the name-loading timer instead of the click is accepted, and the Retail frame names. The
Auctionator column shows the age of its price so a stale price is visible.

## Files

| File | Content |
|---|---|
| `Locales.lua` | all texts, enUS and deDE (identical key sets, tested) |
| `Core.lua` | counting model, session/stopwatch/instance runs, history, goal, price lookup for loot |
| `UI.lua` | main window, details, history, settings window, slash command |
| `Profession.lua` | the profession panel described above, `/goldclock craft` |

Tests: `web/tests/goldclock.test.mjs` (numbered groups 1–30 on the mock client, both clients × both
languages; groups 23–30 cover the profession panel). Run `node --test --test-concurrency=1 web/tests/goldclock.test.mjs`.
