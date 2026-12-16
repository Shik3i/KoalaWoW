# Audit KoalaWoW — Fehler, Edge Cases, UI, A11y, ToS, Performance, Best Practices

Stand: 15.12.2026 · Grundlage: Arbeitsbaum `main`, HEAD `ff69f7f`, plus untracked `docs/`.
Umfang: 4 Addons (32,1k Zeilen Lua), Web-Cockpit (10 Dateien), Testsuite.
Methode: 7 parallele Reader, je ein Datei-Slice, alle Dimensionen pro Slice; jede Aussage mit `file:line`.

## 1. Ergebnis auf einen Blick

- **249 Befunde** (5 Dubletten zwischen den Slices zusammengeführt).
- **4 kritisch**, **22 hoch**, **111 mittel**, **112 niedrig**.

| Addon | kritisch | hoch | mittel | niedrig | Kurzurteil |
|---|---|---|---|---|---|
| ForeverAHProfit | 2 | 5 | 15 | 9 | Rechnung sauber (Copper-Integer, Break-even-Loop geprüft), aber der **Scan** ist auf beiden Clients defekt — auf 11503 liest er eine Seite und meldet Erfolg. |
| GoldClock | 0 | 1 | 18 | 17 | Diszipliniert (jede Division geguardet, jede Fremd-API in pcall). Die Kernzahl „Gewinn/Stunde" hängt aber an einem Rezept-ID/Spell-ID-Fehler, und das Preisbuch wächst unbegrenzt. |
| ShutTheClamUp & Policy-Review | 2 | 6 | 13 | 11 | Das einzige Addon mit echtem Policy-Risiko (Automatik ohne Klick, `/stcu add` für beliebige Items) und den meisten Funktionsfehlern (Loot-Reihenfolge, Statistik, Retry-Schleife). |
| ForeverRoll (Core & Daten) | 0 | 2 | 11 | 22 | Datenmodell und Migration sind gut, die Ränder nicht: neuere DB wird beschrieben und gekürzt, Migration ist nicht pcall-gesichert, Statistik wird pro Zugriff neu gerechnet. |
| ForeverRoll (Engine & Loot) | 0 | 3 | 17 | 18 | Roll-Parser ist gegen alle vier Matrizen geprüft und wählt die richtigen Muster — aber eine `/roll`-Gruppe wird **nie geschlossen**, und die Zuordnung Item↔Spieler hängt an `|Hitem:`. |
| ForeverRoll (UI) | 0 | 3 | 20 | 19 | Viel Sorgfalt (reduzierte Bewegung, virtuelle Listen, keine OnUpdate-Leiche) — drei High-Treffer sind Layout/Textverlust: Turnierfenster off-screen, Notiztext weg, deutsche Buttons zu Initialen gekürzt. |
| Web-Cockpit | 0 | 2 | 17 | 16 | Mathe und XSS-Lage geprüft und in Ordnung; die zwei High-Treffer sind 46-MB-Parsing ohne Limit/Worker und ein maus-only-Dateiimport. |

**ToS-/Policy-Verdikt (Detail in §3):** Drei der vier Addons sind clean — kein Auto-Roll, kein Auto-Kauf, keine Addon-Nachrichten, keine Monetarisierung, keine Datei- oder Netzwerkzugriffe, jede Chat-Zeile aus einem Klick. **ShutTheClamUp ist der einzige Kandidat für ein Policy-Problem**: es öffnet Muscheln ohne Hardware-Event, ist standardmäßig an, öffnet weiter bis die Tasche leer ist, und `/stcu add <id>` macht daraus einen Auto-Verbraucher für beliebige Items. Der Ausweg ist klein: Klick-Gate + Validierung + die Selbstauskunft „ToS-compliant" streichen.

## 1a. Umsetzungsstand (15.12.2026)

Alle vier Addons und das Web-Cockpit sind überarbeitet. Jede Änderung wurde vorher am Quelltext geprüft und
mit Tests belegt; am Ende lief die komplette Suite: **2440 Tests, 0 fail** (894 s).

| Bereich | Stand | Commits |
|---|---|---|
| GoldClock | 12 + 8 Befunde behoben, Testgruppe `GoldClock/37` | `17ba2bb`, `26a78d1` |
| ShutTheClamUp | Policy-Fix (Klick-Gate, Auto als Opt-in) + 20 Befunde, 16 neue Verhaltenstests | `7cc4b52`, `cd327e3` |
| ForeverAHProfit | 2 kritische + 4 hohe + weitere behoben (Scan, Cooldown, Item-Daten, Markt-Trennung) | `2a6bd19` |
| ForeverRoll | 16 Befunde (Rollen, Historie, Notizen, Panel), 8 neue Regressionstests | `766d154` |
| Web-Cockpit | Pfad-Containment, CSV-Härtung, 32-MB-Cap, Parser-Formen, a11y/Kontrast | `6d49738` |
| **Nachmeldung 16.12.** | **Vollscan lief in Endlosschleife** (`REPLICATE_ITEM_LIST_UPDATE` feuert auch bei den eigenen Refreshes des Hauses, der Handler startete darauf einen neuen Scan: 12 s Scan, Meldung, nächster Scan). Jetzt nur auf Anfrage, mit Verfallszeit für unbeantwortete Anfragen; Cooldown erst bei tatsächlich verbuchten Auktionen. Test `web/tests/forever-ah-scan.test.mjs` reproduziert die Schleife am alten Code (`no second scan: got 3, want 1`) | `fix(ForeverAHProfit)` |

**Bewusst offen** (in §3/§5 mit Begründung geführt):

- **AH-Vollscan über mehrere Seiten**: braucht ein Schreiben in Blizzards Browse-Frame, das AGENTS.md verbietet.
  Der Scan sagt jetzt ehrlich „N von M — eine Seite" statt den Markt zu behaupten; echtes Paging ist eine
  In-Game-Aufgabe.
- **Cast-Zeit auf 16001**: Rezept- und Spell-ID werden jetzt beide probiert, ein Restrisiko bleibt nur, wenn der
  Client beides gar nicht liefert — am Berufsfenster prüfbar.
- **`/roll`-Gruppe „alle haben gewürfelt"**: geschlossen wird über die Wiederholung und das Zeitfenster; ein
  verlässliches Roster-Signal mitten in der Runde gibt es nicht.
- **Raid-Runde, in der man selbst nicht gewürfelt hat**: landet erst am Ende in der Historie (Preis dafür, nicht
  pro Zeile in die SavedVariables zu schreiben). Ein `/reload` mitten in so einer Runde verliert sie.
- **A11y-Rest**: GoldClock hat weiter keinen Tastaturpfad und keine Bindings; ForeverRolls `fontScale` erreicht
  die textlastigen Fenster nur teilweise; einige Ziele bleiben unter 20 px.
- **`.gitattributes`**: absichtlich nicht angelegt — es würde beim nächsten Checkout jede Datei anfassen.

### GoldClock im Detail

Der Nutzer wollte zuerst GoldClock. Alle Befunde dieses Addons wurden vor der Änderung am Quelltext geprüft
(§2 nennt die Prüfungen), dann umgesetzt und mit der Testgruppe `GoldClock/37` abgesichert.
Ergebnis: `web/tests/goldclock.test.mjs` **143 Tests grün**.

| Behoben | Wo | Was jetzt gilt |
|---|---|---|
| Preis-Cache konnte nie geleert werden | `Core.lua` (`PriceKey`), `InvalidatePrices` | Ein Key für Schreiben und Leeren; `InvalidatePrices(id)` wirkt, ebenso nach „Preise aktualisieren" |
| Zielprüfung wertete bei jeder Münze alle Items | `Core.lua` `CheckGoal` | Geld deckt das Ziel → keine Bewertung; sonst höchstens alle 5 s statt bei jedem Pickup |
| Eine kaputte Zeile in der Historie riss das Fenster mit | `Core.lua` `InitDB`/`RecentRuns`, `UI.lua` `RenderHead`/`HistoryLines` | Nicht-Tabellen werden beim Login verworfen, Zeilen ohne lesbare Zeit werden ohne Datum gelistet |
| Historie-Reiter rechnete jede Sekunde ein volles Ergebnis | `UI.lua` `Refresh` | Auf dem Historie-Reiter wird kein Tracker-Ergebnis mehr bewertet |
| Best-Liste zählte unerlernte Rezepte gegen das Limit von 400 | `Profession.lua` `CraftBestJob` | Limit 1200 zählt nur tatsächlich bewertete Rezepte |
| Erlös nur aus dem Händlerpreis wurde als „bester“ Stundenertrag gelistet | `Profession.lua` `CraftEstimate`/`CraftBestJob`/`CraftBudgetPlan`/`CellText` | Ohne Auktionspreis kein Listenplatz und kein „mein Gold“-Plan; in der Tabelle ein `~` wie bei geschätzten Kosten |
| Leere Best-Liste versteckte den Umschalter „pro Stunde / mein Gold“ | `Profession.lua` `Render`, `Locales.lua` (`CRAFT_BEST_NONE`) | Kopf und Umschalter bleiben, darunter steht, warum nichts bewertet ist |
| Bewertungslauf arbeitete weiter, während das Panel versteckt war | `Profession.lua` `Panel:OnUpdate` | Kein Schritt, solange das Panel nicht sichtbar ist |
| 4-ms-Budget wurde erst nach einem ganzen Rezept geprüft | `Profession.lua` `StepJob` | Prüfung vor jedem Rezept; ohne `debugprofilestop` ein Batch pro Frame |
| Preisbuch wuchs unbegrenzt (600er-Ladder je Item, kein Cap) | `Profession.lua` (`BOOK_ITEMS`), README | Höchstens 600 Items je Realm/Fraktion, das am längsten nicht gesehene weicht |
| `GetItemInfo(0)` und Ladeanfragen für Nicht-Items | `Profession.lua` `ItemMeta` | ID 0/fehlend → kein Lookup, keine Ladeanfrage |
| Eine von Auctionator abgelehnte Suche meldete „suche N Items“ | `Profession.lua` `CraftScan` | `false` gilt als Fehlschlag, `CRAFT_SCAN_FAIL` wird gedruckt |

**Bewusst nicht geändert** (weiter offen, in §5 geführt): Rezept-ID vs. Spell-ID bei Cast-Zeit/Cooldown (nur im
Spiel entscheidbar — eine Änderung ohne Client-Beleg könnte es verschlimmern), Spaltenüberlauf bei schmalem
Berufsfenster, Classic-Rezept-Identität über Listenposition, nie abgeschlossene Instanz-Runs ohne Folgelauf,
Offline-Zeit bei Relog innerhalb von 5 Minuten, sowie die A11y-Punkte (14–18-px-Ziele, Farbe-only, kein
Tastaturpfad) und fehlende `schemaVersion`.

## 2. Verifikation

Die sieben Reader sind Selbstauskünfte; die folgenden Aussagen habe ich selbst am Quelltext nachgeprüft, bevor sie als kritisch/hoch eingestuft wurden:

| Behauptung | Prüfung | Ergebnis |
|---|---|---|
| Vollscan liest nur eine Seite | `Scanner.lua:321-327` | `numBatch, totalAuctions = GetNumAuctionItems("list")`, danach `StartCoroutineScan(numBatch, …)` — `totalAuctions` wird nie benutzt. **bestätigt** |
| `GetAuctionSellItemInfo` falsch destrukturiert | `TooltipAndUI.lua:362` | 11 Variablen; `itemID` steht an Position 17, Position 11 ist `bidAmount`. **bestätigt** |
| Bare `GetItemInfo` fehlt auf beiden Clients | `globalapi.era.json` / `globalapi.forever.json` | Nur `C_Item.GetItemInfo` vorhanden, kein `GetItemInfo`; `GetAuctionSellItemInfo`/`CalculateAuctionDeposit` nur in `era`. **bestätigt** |
| `/roll`-Gruppe wird nie geschlossen | `RollEngine.lua:1044,1058,1103` | Gruppen entstehen mit `finished = false`, `g.finished = true` existiert für Custom-Gruppen nirgends (nur `dr.finished` beim Deathroll). **bestätigt** |
| Loot-Slot-Index verschiebt sich | `ShutTheClamUp/Core.lua:366-402` | `for slot = 1, numLoot do LootSlot(slot)` — nach dem Looten rückt die Liste nach. **bestätigt** |
| `totalOpened` vor dem Öffnen | `ShutTheClamUp/Core.lua:327-339` | Zähler steigt vor `UseBagSlot`, Rückgabewert verworfen. **bestätigt** |
| Doppelte Locale-Keys | `ForeverRoll/Locales.lua` | `TOUR_TITLE` 698/791 (de 1791/1884), `HELP_TOUR` 711/790 (de 1804/1883). **bestätigt** |
| Checkbox-Label nicht klickbar | `ConfigUI.lua:263-271` | `cb:SetSize(22,22)` + FontString-Label, kein Klickpfad. **bestätigt** |
| Turnierfenster startet off-screen | `TournamentUI.lua:275` | Default `SetPoint("CENTER", UIParent, "CENTER", -470, 0)` bei 480 px Breite. **bestätigt** |
| Notiztext geht verloren | `HistoryUI.lua:1885` | `OnEditFocusLost` → `CloseNote()` statt `SaveNote()`. **bestätigt** |
| Pfad-Containment zu kurz | `web/server.mjs:26` | `startsWith(WEB_ROOT)` ohne Pfadtrenner. **bestätigt** |
| BOM bricht den Import | `web/js/luaParser.js:66-208` | Whitespace-Branch kennt nur 32/9/10/13, danach `throw`. **bestätigt** |
| Cast-Zeit mit Rezept-ID | `GoldClock/Profession.lua:128-129` | `CastSeconds(id)`/`HasCooldown(id)` mit der ID aus `GetAllRecipeIDs()`. **Codepfad bestätigt**, ob der Client Rezept- und Spell-IDs teilt: im Spiel prüfen |

Nicht bestätigt und deshalb mit „im Spiel prüfen" markiert: alles, was Frame-Namen, Taint, echte Layouts, Replicate-Tupel des Forever-Clients oder Daten fremder Addons (Auctionator/TSM/Auctioneer) betrifft.

Zusammengeführte Dubletten (zweimal gemeldet, einmal geführt): ForeverAHProfit relies only on the legacy GetItemInfo, which the Forever client does not define; No LICENSE file inside any of the four addon folders; TOC metadata: no Category or IconTexture anywhere, and the 16001 interface target is unverified; HELP_TOUR is defined twice and the help block prints it twice - the tournament help line is missing; autoConfirmBoP confirms a roll dialog without a click, from insecure code.

### Testsuite

`npm test` (fengari, `--test-concurrency=1`): **2440 Tests, 2440 pass, 0 fail, 894 s** — nach allen Änderungen.
Die drei Querschnittsdateien (`addon`, `data-integrity`, `audit-edge-cases`) allein: **39 Tests, 0 fail, 0,4 s**.

Beides grün — und trotzdem sagt es nichts über die Befunde oben. Wichtiger als die Zahl ist, *was* die Suite prüft:
sie sichert Vorhandensein und Buchhaltung (TOC-Listen, Locale-Parität, geleakte Globals, Handler vorhanden),
nicht Verhalten am Client. Ein Beispiel aus dem Lauf: `static Lua audit confirms mid-scan abort, async item cache,
extendedCost guard, and zero duplicate tooltips` und `new-auction deposit hook` sind **grün**, obwohl der Scan auf
11503 nur eine Seite liest und der Deposit-Hook auf 16001 gar nicht existiert (`GetAuctionSellItemInfo`/`
CalculateAuctionDeposit` fehlen dort). Genau solche Static-Assertions sind die Falle: sie prüfen, dass die Zeile im
File steht, nicht dass der Pfad erreichbar ist.

Nicht abgedeckt und deshalb offen: Eindeutigkeit der Locale-Keys, Loot-Reihenfolge (`LootSlot`-Shift), Auto-Loot
ohne Loot-Fenster, `/roll`-Rundentrennung, Cooldown bei Abbruch, Parser-Formen (BOM, `DB = DB or {}`),
Fensterpositionen auf 1024×768.


## 3. Kritisch und hoch

### CRITICAL · ForeverAHProfit · Bug — A 'Full AH Scan' on 11503 only ever reads the current page, then reports it as the full result

`addon/ForeverAHProfit/Scanner.lua:321-327, 189-203` · Konfidenz: belegt

OnAuctionListUpdate does `local numBatch, totalAuctions = GetNumAuctionItems("list")` (L321) and then `self:StartCoroutineScan(numBatch, "classic")` (L327). numBatch is the number of rows in the CURRENT page of the browse list; totalAuctions (the real number of matching auctions) is bound and never used anywhere in the file. The coroutine then loops `for i = 1, totalItems` calling `GetAuctionItemInfo("list", i)` (L228-242), so it re-reads exactly the rows already on screen. Nothing walks `AuctionFrameBrowse.page` or re-issues QueryAuctionItems per page, so a GetAll request for thousands of auctions aggregates ~50 of them, and FinishBatchScan then writes `ForeverAHProfitDB.meta.totalAuctionsScanned = totalProcessed` and prints SCAN_COMPLETE_CHAT ("aggregated %d auctions with zero frame drops") with that page size (L198-203). The user is told the market was fully scanned when one page was.

**Fix:** Drive the coroutine over totalAuctions, not numBatch, and page the list (set AuctionFrameBrowse.page / call QueryAuctionItems for each page, or read C_AuctionHouse.RequestMoreBrowseResults on the modern client) until every row is consumed; only then commit and report. Until that exists, rename the feature to 'scan current page' and report numBatch, not totalProcessed, as parsed rows.

### CRITICAL · ForeverAHProfit · Bug — Scan cooldown is consumed before the query succeeds and survives aborts, locking the user out for 15 minutes

`addon/ForeverAHProfit/Scanner.lua:89-114, 125-147, 53-64` · Konfidenz: belegt

In both branches `ForeverAHProfitDB.meta.lastFullScan = time()` is written BEFORE the query is issued (L93 for ReplicateItems, L111 before `QueryAuctionItems(...)` at L112). GetCooldownRemaining (L53-64) trusts that timestamp unconditionally, and OnAuctionHouseClosed (L125-147) aborts the scan without clearing it. So: opening the AH, clicking Scan, and closing the window (or the query being dropped by the server) costs the user the full 900 s cooldown with zero data. `/fah reset` only does `wipe(ForeverAHProfitDB.items)` (Core.lua L346) and never touches meta.lastFullScan, so there is no user-side recovery path either.

**Fix:** Set lastFullScan only once the first result batch has actually arrived (in OnAuctionListUpdate/OnReplicateListUpdate when pendingFullScan is true), clear it on abort, and add `/fah scan cooldown reset` or clear it in `/fah reset`.

### CRITICAL · ShutTheClamUp & Policy-Review · ToS/Policy — Opens every clam in the bags with no hardware event, on by default, and keeps going until the bags are empty

`addon/ShutTheClamUp/Core.lua:316-347, 410-417, 566-567` · Konfidenz: belegt

ScanAndOpenNext is reached from BAG_UPDATE / BAG_UPDATE_DELAYED / PLAYER_REGEN_ENABLED (566-567) and from a C_Timer.After callback (267-271), never from a click, then calls UseBagSlot(bag, slot) -> C_Container.UseContainerItem (157-167, 339). enabled = true by default (15), and LOOT_CLOSED re-arms the engine for the next item (self:ScheduleScan(0.22), 415), so a bag of 40 clams clears itself at the 0.20 s spacing (303) with zero player input.

**Fix:** Make the open click-gated: one HUD button press or one key press = exactly one clam, the pattern ForeverRoll already uses for rolls. If unattended operation is kept, ship it default-off, require an explicit opt-in and cap opens per session.

### CRITICAL · ShutTheClamUp & Policy-Review · ToS/Policy — /stcu add <id> turns the clam opener into an auto-user for arbitrary items

`addon/ShutTheClamUp/Core.lua:502-509, 321, 339` · Konfidenz: belegt

cfg.clamWhitelist[floor(id)] = true with no validation of the item at all; the scan then opens any unlocked slot whose itemID is truthy in the whitelist (321) and calls UseContainerItem on it (339). Adding a potion, flask, food, bandage or quest item ID makes the addon consume or use it automatically; adding a container with BoP contents loots into the unhandled LOOT_BIND_CONFIRM popup. This is the part a reviewer would call automation of gameplay rather than a convenience.

**Fix:** Only accept IDs whose C_Item.GetItemInfo class is a container (or that exist in CLAM_CATALOG), refuse everything else with a chat message, and drop /stcu add entirely if the automation is removed.

### HIGH · ForeverAHProfit · Bug — GetAuctionSellItemInfo() is destructured as 11 values: itemID receives bidAmount, so deposit data is written onto item 0

`addon/ForeverAHProfit/TooltipAndUI.lua:362, 378-400` · Konfidenz: belegt

`local name, _, count, _, _, _, _, _, _, buyoutPrice, itemID = GetAuctionSellItemInfo()` (L362). The API returns name, texture, count, qualityID, usable, level, levelColHeader, minBid, minIncrement, buyoutPrice, bidAmount, highBidder, bidderFullName, owner, ownerFullName, saleStatus, itemID - itemID is the 17th value, and the 11th is bidAmount. With no bid on the player's own auction bidAmount is 0, and 0 is truthy in Lua, so `local resolvedID = itemID or ResolveSellSlotItemID(name)` (L378) resolves to 0 and the block at L382-400 creates/modifies `ForeverAHProfitDB.items[0]`, stamping `observedStackDeposit`, `depositUnit` and `verifiedLive = true` on a phantom item id while the real item learns nothing. When there IS a bid, the deposit is written onto whichever item id equals the bid copper amount.

**Fix:** Read all 17 values (`local name, _, count, _, _, _, _, _, _, buyoutPrice, _, _, _, _, _, _, itemID = GetAuctionSellItemInfo()`) or prefer GetAuctionItemLink/GetItemInfo on the sell slot; guard with `if not resolvedID or resolvedID <= 0 then resolvedID = nil end` before writing.

### HIGH · ForeverAHProfit · Bug — On 16001 the entire sell-slot advisor and live deposit capture are dead, and the bar shows a prompt that never resolves

`addon/ForeverAHProfit/TooltipAndUI.lua:357-360, 371-375` · Konfidenz: belegt

`if not GetAuctionSellItemInfo then return end` (L358) and `if CalculateAuctionDeposit then` (L373) are the only entry points for the advisor. globalapi.era.json contains both globals; globalapi.forever.json contains neither - but it does contain `C_AuctionHouse.CalculateItemDeposit` (and GoldClock/Profession.lua already uses that namespace as the modern path). Result on the Forever client: OnNewAuctionUpdate returns immediately, so `self.sellAdvisorText` is never written and the bar keeps showing BAR_SELL_EMPTY ('Place an item in the Auction sell slot...') forever, plus `observedStackDeposit`/`verifiedLive` are never captured. Two of the addon's advertised features silently do nothing on one of the two required clients.

**Fix:** Add the modern branch: derive duration via C_AuctionHouse.GetQuoteDurationRemaining / the sell frame's duration and call C_AuctionHouse.CalculateItemDeposit(itemID or itemLocation) under pcall, then reuse the same presenter. Keep the classic branch behind `if GetAuctionSellItemInfo then`. When neither path exists, hide the advisor strip rather than showing an unreachable prompt.

### HIGH · ForeverAHProfit · Bug — Replicate-mode scan destructures the modern API with the classic 17-value layout, so the 16001 scan records nothing yet reports success

`addon/ForeverAHProfit/Scanner.lua:230-250` · Konfidenz: im Spiel prüfen

`local rName, _, rCount, _, _, _, _, _, _, rBuyout, _, _, _, _, _, _, rItemID = C_AuctionHouse.GetReplicateItemInfo(i - 1)` (L231-232) copies the GetAuctionItemInfo signature (buyout at #10, itemID at #17). The modern replicated-item record is not that tuple - in this repo the modern AH results are consumed as keyed tables (`info.quantity`, `info.unitPrice`, addon/GoldClock/Profession.lua L439-443), and C_AuctionHouse.GetReplicateItemInfo exposes the item key/id near the front of the return list, not at position 17. With `rItemID` nil the guard `if itemID and buyoutPrice and buyoutPrice > 0` (L252) rejects every row, yet the coroutine still reaches FinishBatchScan and prints 'Scan complete: aggregated %d auctions'. The `i - 1` index base is also inconsistent with GetReplicateItemLink(i - 1) (L238) and with GetNumReplicateItems (1-based in every addon I could compare against).

**Fix:** Read the modern record by field (itemKey / itemID / unitPrice / quantity) as GoldClock does, verify the index base against the live client, and add a hard failure when zero rows were parsed instead of reporting success.

### HIGH · ForeverAHProfit · Bug — All item metadata is resolved through the bare GetItemInfo global, which neither client exposes

`addon/ForeverAHProfit/Core.lua:376-379 (also Scanner.lua 257-258, 351-352; TooltipAndUI.lua 61-62, 337-338; VendorData.lua 263-264)` · Konfidenz: wahrscheinlich

Every enrichment path is behind `if GetItemInfo then`: Core.lua L376-379, Scanner.lua L257-258/L351-352, TooltipAndUI.lua L61-62/L337-338, VendorData.lua L263-264. globalapi.era.json and globalapi.forever.json both contain `C_Item.GetItemInfo` and contain no plain `GetItemInfo` entry at all, so on both clients these guards fail: scanned entries keep `name = "Item #" .. itemID`, `vendorSell = 0`, `maxStackSize` falls back to 1, and depositUnit falls back to 1c. The sibling addon already uses the portable form: `local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo` (addon/GoldClock/Profession.lua L874). This is also why the stack-split in the tooltip treats every non-vendor item as maxStack 1 (see the separate finding).

**Fix:** Add one resolver at the top of Core.lua - `local GetItem = (C_Item and C_Item.GetItemInfo) or GetItemInfo` - and use it everywhere (still pcall'd). Then log a one-time warning at ADDON_LOADED if neither exists so a client change is visible instead of silent.

### HIGH · ForeverAHProfit · Bug — One account-wide items table for every realm and faction, while the realm/faction are only stored as metadata

`addon/ForeverAHProfit/Core.lua:139-144 (writer: Scanner.lua 153-186)` · Konfidenz: belegt

EnsureDB records `ForeverAHProfitDB.meta.realm = GetRealmName()` and `meta.faction = UnitFactionGroup("player")` (L139-144) but never uses them; CommitItemAggregate writes into the flat `ForeverAHProfitDB.items[itemID]` (Scanner.lua L153-186). Because SavedVariables are per-account, a player with a Horde alt on a second realm will see realm A / Alliance prices - including the 'AH Min Buyout' number, the staleness badge and the bait alert - on realm B, and Horde vs Alliance auction houses are separate markets in this ruleset. The data is not wrong in isolation, it is attributed to the wrong market, which is worse for a profit tool.

**Fix:** Partition the cache: `ForeverAHProfitDB.markets[realmKey][itemID]` with realmKey = GetRealmName().."-"..(UnitFactionGroup("player") or "?"), migrate the existing flat `items` table into the current key once at ADDON_LOADED (that is also the migration hook the version stamp is missing), and show the key in `/fah stats`.

### HIGH · GoldClock · Bug — Cast time and cooldown are looked up with the recipe ID where the client expects a spell ID

`addon/GoldClock/Profession.lua:128-129 (with 72-97)` · Konfidenz: wahrscheinlich

Retail.Recipe does `r.castSec = CastSeconds(id)` (128) and `r.cooldown = HasCooldown(id)` (129) where `id` comes from `C_TradeSkillUI.GetAllRecipeIDs()` (135), i.e. a recipeID. CastSeconds passes that number to `C_Spell.GetSpellInfo(spellID)` (75) and `GetSpellInfo(spellID)`, HasCooldown passes the same number to `GetSpellBaseCooldown(spellID)` (87) and to `C_TradeSkillUI.GetRecipeCooldown(spellID)` (93) - one number handed to two spell APIs and one recipe API, so at least one namespace must be wrong. Recipe IDs and spell IDs are separate namespaces in the Retail client; the mock keys `RECIPES` by the same number for both (goldclock.test.mjs CRAFT_PRE line 1011-1024), so groups 23-30 cannot see it. Consequence on Forever: `est.sec` falls back to `DEFAULT_CAST = 2` for every recipe and `HasCooldown` never fires, so the headline 'profit per hour' column uses 2 s instead of the real cast time and transmutes/Mooncloth (spell cooldown > 30 s) get an hourly rate the README explicitly forbids.

**Fix:** Keep the two identifiers apart: pass the recipeID only to C_TradeSkillUI.GetRecipeCooldown and resolve the spell (or just the cast time) through the recipe's spell id - GetRecipeInfo/GetRecipeSchematic on Forever, GetTradeSkillRecipeLink on Classic - then verify one recipe with a long cast time against the window's own cast bar in game.

### HIGH · ShutTheClamUp & Policy-Review · Bug — LootSlot index shift: roughly half of the clam contents are skipped and pearls are misattributed

`addon/ShutTheClamUp/Core.lua:366-402` · Konfidenz: belegt

The loop is `for slot = 1, numLoot do ... LootSlot(slot) end`. LootSlot(1) re-indexes the list, so the following LootSlot(2) hits the third original item, LootSlot(3) the fifth, and so on; GetLootSlotLink(slot) read in the same pass can describe a different item than the one looted, so pearls can be counted for the wrong slot or missed. Worse, items are left in the window, IsEnvironmentSafe then reports "busy" (217) and the engine stalls until the player clicks.

**Fix:** Loot the head until the window is empty (`while GetNumLootItems() > 0 do LootSlot(1) end`), or iterate downwards from numLoot to 1 and read GetLootSlotInfo(1) immediately before each LootSlot(1).

### HIGH · ShutTheClamUp & Policy-Review · Bug — totalOpened counts attempts, not successes

`addon/ShutTheClamUp/Core.lua:327-339` · Konfidenz: belegt

ShutTheClamUpDB.stats.totalOpened is incremented before UseBagSlot is called, and the return value of UseBagSlot is discarded (339). If the use is refused (protected item, silent client failure, no container API) the counter still rises, once per retry, so /stcu stats and the HUD overstate both "Shucked Total" and the per-session progress.

**Fix:** Count the open when it demonstrably happened: on LOOT_OPENED for the clam, or when the slot no longer holds lastOpenedClamID on the next BAG_UPDATE. Do not touch stats in the attempt path.

### HIGH · ShutTheClamUp & Policy-Review · Bug — Pearls are invisible when the client auto-loots: no stats, no announcement, no sound

`addon/ShutTheClamUp/Core.lua:355-372` · Konfidenz: wahrscheinlich

Counting depends entirely on the open loot window: `local numLoot = GetNumLootItems and GetNumLootItems() or 0` returns 0 when auto-loot already moved the items, and lootProcessedForCurrentClam is set true anyway (359), so the guard blocks any later attempt. Nothing watches BAG_UPDATE_DELAYED or CHAT_MSG_LOOT for pearls, which is why totalPearls can sit at 0 through a whole fishing session.

**Fix:** Derive pearls from bag deltas (BAG_UPDATE_DELAYED diff of the PEARL_CATALOG item IDs) or from CHAT_MSG_LOOT, and treat the loot window as a hint rather than the source of truth.

### HIGH · ShutTheClamUp & Policy-Review · Edge Case — A stale openingClamActive auto-loots unrelated loot windows and counts pearls from them

`addon/ShutTheClamUp/Core.lua:299-302, 355-359, 399-401` · Konfidenz: wahrscheinlich

openingClamActive is cleared only in OnLootClosed (410-417) or after 2 s inside the next ScanAndOpenNext (299-302) — which requires another bag event to run at all. If a whitelisted item is never usable, no loot window opens, LOOT_CLOSED never fires and the flag stays true; the next corpse or chest loot window then hits OnLootReady, passes the flag check, and calls LootSlot for every slot (399-401) — auto-looting mob loot and crediting its pearls to the clam stats.

**Fix:** Arm a C_Timer.After(2, ...) timeout when the use is issued that clears both flags unconditionally, and verify the opened window belongs to a clam (the loot source itemID equals lastOpenedClamID) before looting.

### HIGH · ShutTheClamUp & Policy-Review · Bug — An unusable whitelisted item is retried forever at up to 5 attempts per second

`addon/ShutTheClamUp/Core.lua:303-304, 316-347, 547` · Konfidenz: belegt

There is no per-slot attempt counter, no backoff and no blacklist. A slot that cannot be used stays in the bag, every BAG_UPDATE re-enters ScanAndOpenNext, and the only brake is `if not forceManual and (now - self.lastOpenTime) < 0.20 then self:ScheduleScan(0.25); return false end` (303-304) — which merely re-schedules. Result: an unbounded retry loop for as long as the item sits in the bag, each pass also inflating stats (328) and re-running the bag scan.

**Fix:** Remember (bag, slot, itemID) failures with a count, stop after 2-3 attempts until the slot content changes, and print one line so the user knows why nothing happens.

### HIGH · ShutTheClamUp & Policy-Review · Performance — Every BAG_UPDATE costs a full bag sweep before the coalescing guard runs

`addon/ShutTheClamUp/Core.lua:252-264` · Konfidenz: belegt

ScheduleScan calls ConfigUI:UpdateHUD() first (253-255) and only then checks self.pendingScan (261). UpdateHUD calls Addon.AutoClam:CountClamsInBags() (ConfigUI.lua:110) before its own hudEnabled early-out (ConfigUI.lua:112), so each BAG_UPDATE (registered at 547, fired per item moved and per loot slot) sweeps all bags and slots with GetSlotInfo even when the HUD is switched off. Each successful open adds two more full sweeps (UpdateHUD + RefreshStatsOnly, 340-343).

**Fix:** Move `if self.pendingScan then return end` to the top of ScheduleScan, cache the clam count and recompute it only on BAG_UPDATE_DELAYED, and return early from UpdateHUD when hudEnabled is false.

### HIGH · ForeverRoll (Core & Daten) · Bug — A database written by a newer addon version is still written to and pruned

`Migration.lua:224-227 (and Core.lua:364, History.lua:94-102, 581-624)` · Konfidenz: belegt

MigrateDB sets `self.dbFromNewerVersion = true` (Migration.lua:225) and returns, but that flag is only honoured by Achievements.lua:147. Everything else keeps writing into the newer database: Core.lua:364 `CopyDefaults(ForeverRollDB.config, DEFAULT_CONFIG)` rewrites config keys and adds `contextMigrated`/`badgeShortMigrated`; History:CommitRun (History.lua:100) inserts new runs; History:PruneHistory (History.lua:581-624) *removes* runs and custom rolls down to the old client's `maxRuns`/`maxCustomRolls`; Ledger/Wishlist/Notes/People write as usual. `MarkRuns`+`PushUndo` do give the prune an undo, but the undo stack lives only until logout, so a downgrade that records a few rolls silently cuts a newer history and the newer version then reads a truncated log with its own schemaVersion intact.

**Fix:** Gate every write and every prune on `Addon.dbFromNewerVersion` (a single `Addon:IsDBReadOnly()` used in EnsureDB, CommitRun, PruneHistory, RecordItemRoll/RecordDirectLoot, RecordCustomRollSession, Ledger:Add, Wishlist, Notes), and show one line at login ('written by a newer ForeverRoll - read only') so the state is visible.

### HIGH · ForeverRoll (Core & Daten) · Bug — Migration is not pcall-guarded and assumes every stored element is a table; one bad entry kills the whole login

`Migration.lua:169-199, 212-244 (caller RollEngine.lua:1387-1399)` · Konfidenz: belegt

MigrateToV2 (182-199), ClaimOldRuns (169) and the roster rewrite (78-88 in History.lua) index stored data without type checks: `local run = ForeverRollDB.runs[i]`, `run.items or {}`, `pairs(run.roster)`, `key:find("%s")`. A partially written or hand-edited SavedVariables (a number/string in `runs`, `roster = "x"`, `items` as a string) raises, and `Addon:MigrateDB()` is called unguarded from the ADDON_LOADED handler (RollEngine.lua:1389), so the rest of that handler never runs - ApplyBlizzardRollFrameVisibility, History:EnsureActiveRun, RaidRoll/MasterLoot/Tournament/PartyTracker/RollStageUI/LootSource:Initialize are skipped and the addon stays half-loaded with no message. Worse, line 222 sets `self.dbMigrated = true` *before* the work, so nothing is retried and Achievements:Ready() (Achievements.lua:167) starts scanning runs that were never claimed.

**Fix:** Sanitize the containers in EnsureDB (drop non-table elements from `runs`, `customRolls`, `ledger`; coerce `run.roster`/`run.items` to tables) or wrap the body of MigrateDB/ClaimOldRuns in pcall with the dmigrated flag set only on success, and report the failure with Addon:Print.

### HIGH · ForeverRoll (Engine & Loot) · Bug — A /roll group is never closed, so the next round of the same range is merged into it and all of its rolls are discarded

`addon/ForeverRoll/RollEngine.lua:1042-1048, 1050-1065, 1081-1083` · Konfidenz: belegt

A new roll joins any group with the same min/max whose last roll is <customRollWindow (20 s) old: `if not g.finished and g.minVal == minVal and g.maxVal == maxVal and (now - (g.updatedAt or 0)) <= (cfg.customRollWindow or 20)`. Nothing in the addon ever sets `finished` on a custom group (grep: activeCustomGroups is only created in OnChatMsgSystem and only read via g.finished), so a group stays open forever and `updatedAt` is refreshed on every roll. Two 'everyone /roll 100' rounds for two items in a row therefore land in ONE group, and the second round's rolls all hit `newRoll.ignored = true` because the player already rolled (line 1082) — the card keeps the first round's winner and the second round shows nothing but grey 'extra' markers.

**Fix:** Close the group explicitly: mark `targetGroup.finished = true` (and drop it from the list) once every member has rolled and the winner is announced, or start a new group when the previous one already has a computed winner and the incoming roll is from a player who already rolled; alternatively key the group by a monotonic round id and only reuse it while no roll has been marked ignored.

### HIGH · ForeverRoll (Engine & Loot) · Bug — Capture-to-role resolution needs `|Hitem:` in the item argument; otherwise the line is dropped or the item is stored as the player

`addon/ForeverRoll/RollEngine.lua:82-98 (esp. 90-95)` · Konfidenz: im Spiel prüfen

ReadCaptures assigns roles by content: `elseif type(raw) == "string" and find(raw, "|Hitem:", 1, true) then cap.item = cap.item or raw elseif ... cap.player = cap.player or gsub(raw, ...)`. If the item argument of a loot line carries no `|Hitem:` (e.g. a bare name, or only the `|HlootHistory:%d|h[Item]|h` link the comment on line 93 mentions), then (a) with an item-then-player string the ITEM becomes cap.player and the real player is discarded by the `or`, and (b) with a player-then-item string (LOOT_ROLL_WON, LOOT_ROLL_PASSED, LOOT_ROLL_DISENCHANT) cap.item stays nil, so `HandleLootLine` calls FindSessionByItemLink(nil) which returns nil (line 203) and the win/pass/choice line is silently ignored. My fixture run reproduces exactly this: with the item as plain text every one of the 26 patterns yields cap.item == nil. The existing tests always format with a real item link, so this path is untested. Whether the live clients always pass an item link is unverified in game.

**Fix:** Decide the roles by position/semantics, not by content: compile the GlobalString with an explicit role map per argument (player/item/id/roll) instead of inferring from `|Hitem:`, and only fall back to the content heuristic when the pattern has two untyped strings; when cap.item is nil, still try to resolve by itemName/GetItemIDFromLink of the captured name instead of returning early.

### HIGH · ForeverRoll (Engine & Loot) · Bug — Two identical items rolling at once: roll/choice lines can attach to the wrong session (pairs() order, and DISENCHANT has no rollID at all)

`addon/ForeverRoll/RollEngine.lua:202-236 (esp. 221-225)` · Konfidenz: belegt

Without a usable lootID the session is chosen by `for _, session in pairs(RollEngine.activeItemRolls) do if not session.settled and (session.itemLink == itemLink or (targetID and session.itemID == targetID)) then return session end` — `pairs()` order over a numeric-keyed table is arbitrary, so with two rolls of the same item open the first match wins by chance. On Era the lootID branch is only taken for lines that carry `|HlootHistory:%d`; per the fixtures LOOT_ROLL_DISENCHANT ('%s has selected Disenchant for: %s'), LOOT_ROLL_ROLLED_DE, LOOT_ROLL_ROLLED_NEED_ROLE_BONUS and the forever LOOT_ROLL_PASSED_AUTO strings have no such prefix, so those lines are always resolved by item only. Result: a Disenchant choice or a roll number can be booked onto the other, still-open roll of the same item, and the wrong participant list settles.

**Fix:** Walk the open sessions in a deterministic order (ascending rollID) and, when more than one unsettled session matches the item, prefer the one whose startedAt is closest to the line and that does not yet have a value for that player; if several still match, ignore the line instead of guessing (the history API corrects it later).

### HIGH · ForeverRoll (UI) · Bug — Tournament window opens with ~40% of itself off-screen at 1024x768 and saves that position

`addon/ForeverRoll/TournamentUI.lua:269-277, 291-302` · Konfidenz: belegt

ApplyPosition() falls back to `self.frame:SetPoint("CENTER", UIParent, "CENTER", -470, 0)` (line 275) for a 480px wide frame (W=480, line 16). At UIParent width 1024 / UIScale 1.0 the frame centre lands at x=42, so its left edge is at -198: the whole left column (name field, limit field, Add/Go/Cancel buttons at local x 0-342) is off-screen. The frame is created with `f:SetMovable(true)` but never `SetClampedToScreen` (compare RollStageUI:3492, ConfigUI:1427, Extras:88/428, ChoiceMenu:59, AchievementsUI:35 - all clamped), and the position is persisted through SavePosition() -> cfg.tournamentPoint (264-267) and re-applied on every build, so the bad position survives /reload. A user can only recover by dragging the visible sliver or by 'Reset all settings' (ResetConfigToDefaults, Core:393, clears tournamentPoint).

**Fix:** Clamp the default: `SetPoint("CENTER", UIParent, "CENTER", -min(470, (UIParent:GetWidth() - W) / 2 - 24), 0)` or simply anchor to the stage anchor instead of a raw pixel offset, and add `f:SetClampedToScreen(true)` in Build() (it also protects the persisted position after a resolution change).

### HIGH · ForeverRoll (UI) · Bug — Typed note text is silently thrown away on focus loss or on any refresh

`addon/ForeverRoll/HistoryUI.lua:844-861, 1883-1885, 891, 1086` · Konfidenz: belegt

The note box closes without saving: `noteBox:SetScript("OnEditFocusLost", function() self:CloseNote() end)` (1885) and CloseNote() only hides the box and drops `nb.person` (844-848) - the text is never committed, and nothing tells the player. Clicking any other row, the search box, a filter button or the tab row therefore destroys whatever was typed. It is worse because Refresh() calls `self:CloseNote()` (1086) and BindRightWindow() does the same (891), and the search box schedules a debounced Refresh 0.2s after the last keystroke (1766-1783) - so a pending search timer or any History.lua RefreshUI() (History.lua:552-556) closes the box under the cursor while the player is still writing.

**Fix:** Commit on OnEditFocusLost (call SaveNote() instead of CloseNote()) - the save path already handles an empty text and 'had' correctly (864-877) - and keep the box open across Refresh (remember the open person key, re-open after re-bind) instead of unconditional CloseNote() in Refresh/BindRightWindow.

### HIGH · ForeverRoll (UI) · UI — German roll buttons collapse to initials/dots on the card, even at the default width

`addon/ForeverRoll/RollStageUI.lua:1306-1334, 1337-1363, 1437-1449` · Konfidenz: wahrscheinlich

deDE labels are 'Bedarf', 'Gier', 'Entzaubern', 'Verzicht' (Locales.lua:1104-1107). LayoutButtonsFull gives each of the four buttons `floor((max(160, width-102) - 4*3 - 12)/4)` px: 58px at the default cardWidth 360 (50px for the text after FitLabel's `+8`), 38px at the slider minimum 280 (30px text). FitLabel then truncates with a dot until it fits ('Entzaubern' -> 'Entzau.' and shorter) and appends a count badge (`" |cfffbbf24"..count.."|r"`, 1320-1325) which eats another ~10px. English 'Disenchant'/'Pass' fit; German does not, so the primary decision UI for German players reads as abbreviations. The full word exists only in the tooltip (CreateRollActionButton:148), which is mouse-only.

**Fix:** Give the button row the real remaining width and a per-language minimum (or wrap the row into two lines when a label would drop below ~6 characters), and drop the numeric badge into the button's corner overlay instead of into the label text so it cannot steal width. Alternatively size the four buttons from their measured labels (FitText-style) and only shrink the longest one.

### HIGH · Web-Cockpit · Performance — Parsing an untrusted SavedVariables file is synchronous, unbounded, and costs ~20x the input size in RAM

`web/js/luaParser.js:61-208 (tokenizeLua), web/js/app.js:1160-1169 (readAsText)` · Konfidenz: belegt

tokenizeLua materialises one {type,value} object per token into a single `tokens` array, then parseLuaTokens builds a second full tree before parseSavedVariablesLua builds a third (items array of fresh objects). Measured with node: a 46.2 MB / 200,000-item export took 2152 ms to parse and drove RSS to 916 MB; a second 178 ms was then spent in analyzeMarketDatabase. Linear extrapolation puts a 100 MB file (allowed by the audit brief) at ~4-5 GB RSS, i.e. an out-of-memory tab crash on 64-bit Chrome, and the 2-5 s parse runs on the main thread inside the FileReader onload (app.js:1163) with no progress indication, so the page is frozen and looks dead. There is no file-size check, no token streaming, and no Web Worker.

**Fix:** Reject files over a sane cap (e.g. 32 MB) with a localized message before reading, run tokenize+parse in a Worker (postMessage the text, transfer the normalized items back), and cut peak memory by parsing directly from the scanner (no token array: parse on demand from an index) or by interning short strings. At minimum show a 'parsing…' state and yield between phases so the tab stays responsive.

### HIGH · Web-Cockpit · A11y — A keyboard-only user cannot load a SavedVariables file at all

`web/index.html:313 (dropzone tabindex=0), 319-320 (label + hidden file input), web/js/app.js:1171-1187` · Konfidenz: belegt

The dropzone is focusable (`<div id="luaDropzone" class="dropzone" tabindex="0">`, index.html:313) but no keydown/keyup handler exists for it, so focus lands on a control that does nothing. The actual picker is `<input id="luaFileInput" type="file" ... hidden />` (index.html:320) activated only by clicking `<label class="btn" for="luaFileInput">` (index.html:319); a hidden input is not focusable and a label is not an interactive element, so neither Enter nor Space can open the OS picker. Dragover/drop handlers (app.js:1176-1187) are pointer- and drag-only. Net effect: the cockpit's primary feature is unreachable without a mouse; the only keyboard-reachable path is the demo-data button.

**Fix:** Replace the label/hidden-input pair with a real `<button type="button">` that calls `els.luaFileInput.click()`, keep tabindex="0" on the dropzone only if you add a keydown handler for Enter/Space that forwards to the same click(), and add `aria-describedby` pointing at the drop instructions.

## 4. Mittel

### ForeverAHProfit (15)

| Befund | Stelle | Fix |
|---|---|---|
| pendingItemInfo is cleared before the DB entry exists, so late item info is dropped permanently | `addon/ForeverAHProfit/Core.lua:371-394` | Keep the pending flag until an entry exists and was actually updated: clear it inside the `if ahEntry then` branch (and in the vendorBuy branch), or resolve item info directly at commit time in Commi… |
| The 'VENDOR IT!' verdict compares the raw AH buyout against vendor sell, ignoring the AH cut | `addon/ForeverAHProfit/Calculator.lua:222-224` | Compare `netUnit0 > vendorSell` for the AH branch and `vendorSell > (ahMin - RoundPctCopper(ahMin, cfg.ahCutPct))` for the VENDOR IT! branch, so both sides are net-to-pocket. |
| Ordinary page browsing overwrites full-scan aggregates (numListings, second-min, volume, timestamp) with one page of data | `addon/ForeverAHProfit/Scanner.lua:326-370` | Merge instead of overwrite: keep the scan-derived aggregate and only lower minBuyout / raise counts when the new observation is better, or tag entries with a source ('full_scan' vs 'page') and only l… |
| Stack count is written after OnTooltipSetItem already fired, so bag/merchant/AH tooltips always render qty = 1 | `addon/ForeverAHProfit/TooltipAndUI.lua:256-289 (reader: 237-247, 46)` | Capture the count without relying on post-hooks: read C_Container.GetContainerItemInfo / GetMerchantItemInfo / GetAuctionItemInfo from inside the OnTooltipSetItem handler using the tooltip's own data… |
| Scan abort test ORs both auction frames, so a hidden legacy frame cancels a scan on an open AH | `addon/ForeverAHProfit/Scanner.lua:296` | Use one shared helper `function Addon:IsAuctionHouseOpen() local a,b=_G.AuctionFrame,_G.AuctionHouseFrame return (a and a.IsShown and a:IsShown()) or (b and b.IsShown and b:IsShown()) or false end` a… |
| StartCoroutineScan has no re-entrancy guard and wipes the shared scratch tables that a running scan is still filling | `addon/ForeverAHProfit/Scanner.lua:206-220 (callers 327, 383)` | Guard the top of StartCoroutineScan with `if self.isScanning then return end`, and give the passive page path its own local buffers (or run it only when `not self.isScanning`) so the two paths never… |
| Three different deposit formulas for the same item; the 15c floor contradicts the calculator and the documented engine | `addon/ForeverAHProfit/Core.lua:387-390 (vs Calculator.lua 43-46, VendorData.lua 284, web/js/engine.js 18-21)` | Delete the two max(15, ...) variants and the static depositUnit column; call Calculator:DeriveClassicDepositUnit everywhere (it is already the parity function), and treat the static table as name/ven… |
| The default 'Min Slot Dep' of 100c imposes a floor the game does not have, inflating deposits on cheap goods | `addon/ForeverAHProfit/Calculator.lua:117, 52, 58-60 (also TooltipAndUI.lua 198-199)` | Default minAuctionDeposit to 1 (or 0 and skip the floor entirely), and label the control 'Manual deposit floor (game minimum is 1c)' so a non-zero value is an explicit user choice. When depositMode i… |
| Unknown maxStack is coerced to 1, so stack-split deposit/break-even are computed for one-item auctions | `addon/ForeverAHProfit/Calculator.lua:188-189, 213-216` | Derive posting size from the item's real max stack (C_Item.GetItemInfo / GetItemInfoInstant at commit time), and when it is unknown use a conservative single-auction model for BOTH the displayed depo… |
| A large block of user-visible text bypasses Locales.lua entirely (English-only on deDE) | `addon/ForeverAHProfit/Core.lua:190, 195, 201, 224, 227, 232, 237, 239, 243, 316, 318, 350, 354 (also TooltipAndUI.lua 107-119)` | Move these to keys (MSG_BAR_LOCKED, MSG_USAGE_TOOLTIP, TT_COMPACT_AH, TT_COMPACT_NET, TT_COMPACT_BE, ...) in both tables; the parity check then covers them automatically. |
| Config window cannot be closed with ESC, has no screen clamp and no scroll | `addon/ForeverAHProfit/ConfigUI.lua:150-158, 292-295` | Add `f:SetClampedToScreen(true)`, `tinsert(UISpecialFrames, f:GetName() or give it a global name)` for ESC, and put the control area in a UIPanelScrollFrame (or at least compute the height from the l… |
| Bar text has no width limit, no clamp, and may be parented to a hidden legacy frame on 16001 | `addon/ForeverAHProfit/TooltipAndUI.lua:510-517, 542-546, 569-575` | Parent to the frame that is actually shown (`Addon:IsAuctionHouseOpen()`-style selection), SetClampedToScreen(true) on the bar, give both FontStrings an explicit width (e.g. 400/540) with SetWordWrap… |
| Ambiguous controls (Risk Periods, Min Slot Dep, Target ROI, AH Cut) have no tooltips or units | `addon/ForeverAHProfit/ConfigUI.lua:200-236, 35-77` | Give CreateCycleButton an optional tooltipKey (same OnEnter pattern as the checkboxes) and add one-sentence keys for all eight cycle controls; append the unit ('% of deposit lost per unsold period',… |
| No keyboard path to the Scan or Config buttons and no independent font scaling | `addon/ForeverAHProfit/TooltipAndUI.lua:548-567 (fonts 569-575)` | Add a key binding (Bindings.xml + SetBindingClick on the scan button) or at minimum document /fah scan in the help output; add a 'Bar font size' cycle (small/normal/large) that switches the FontStrin… |
| No pcall around any C_AuctionHouse call, and GetAuctionItemInfo is called after only checking GetNumAuctionItems | `addon/ForeverAHProfit/Scanner.lua:230-250, 338-339, 378-384` | Wrap each foreign call in pcall with a typed result check (as GoldClock does) and add a single capability table resolved at ADDON_LOADED ('classic' vs 'modern' vs 'none') so the branches stop probing… |

### GoldClock (18)

| Befund | Stelle | Fix |
|---|---|---|
| Recipes whose product has no auction price are ranked by their vendor sell price, unmarked | `addon/GoldClock/Profession.lua:631-637, 670-677, 1197-1223` | Mark a vendor-valued result (e.g. `V` or the same `~` used for costs), and exclude or demote such recipes from the per-hour ranking - or require an auction price for `outId` before `perHour` is set. |
| The best-list job keeps running at full budget while the panel is hidden | `addon/GoldClock/Profession.lua:1523-1537` | `if not self.frame:IsShown() then return end` before StepJob (or `self.job = nil` in the hide branch), and re-arm the job on the next Render. |
| The '~4 ms per frame' budget is a soft check that can be overrun by one recipe, and is unmeasured without debugprofilestop | `addon/GoldClock/Profession.lua:1492-1505` | Check the elapsed time at the top of each iteration (break before starting another recipe), fall back to one recipe per frame instead of 15, and expose the last measured cost on the panel so a test c… |
| Item price cache can never be invalidated: string key written, number key cleared | `addon/GoldClock/Core.lua:717-751` | Build the key once in a helper (`local function k(id, b) return tostring(id) .. (b and "b" or "") end`) and use it in both places; call `GC:InvalidatePrices()` at the end of `GC:CraftScan` so a searc… |
| The saved price book grows without bound, including 600-number ladders per item | `addon/GoldClock/Profession.lua:25, 316-331, 450-469, 494-518` | Cap the book per realm (e.g. newest N items, drop the oldest beyond that), store depth/pieces plus a short ladder (~20-40 pieces, which covers qty 100 of a 1-2 reagent recipe after merging), and add… |
| CheckGoal builds the full result (all items, two sorts) on every bag update and money pickup | `addon/GoldClock/Core.lua:546-558, 629, 892-902` | Keep a running total (money + itemValue + junkValue) updated incrementally, or check the goal only when the total has actually grown, and throttle the goal check to once per second. |
| The history tab computes and throws away a full session Result every second | `addon/GoldClock/UI.lua:809-811 (with Core.lua:25)` | Skip `GC:Result` when `self:IsHistory()` (pass a dummy or nil) and only compute it for the session/watch/instance views. |
| The best list silently stops at 400 recipe IDs - and unlearned recipes are counted first | `addon/GoldClock/Profession.lua:35, 807-812` | Count only recipes actually rated (or raise the cap well above `GetAllRecipeIDs` sizes), and print or show `/goldclock craft` a line when the pass was truncated. |
| Mode button and empty state disappear together: no way from 'per hour' to 'my gold' when the list is empty | `addon/GoldClock/Profession.lua:1380-1405, 1407-1412` | Show the separator, title and mode button whenever the panel is not folded (independent of `#top`), and show CRAFT_BUDGET_NONE or a 'no recipe rated yet' line in the empty case. |
| Columns overflow the panel on a narrow profession window, and the name runs under the buttons | `addon/GoldClock/Profession.lua:1231-1239, 1260-1276` | Below a threshold width drop the Safe column (and then the Auctioneer column) or move the labels above the numbers, call `f:SetClipsChildren(true)`, and give the panel a minimum width instead of the… |
| One corrupt history entry kills the window: unvalidated iteration plus date() on a non-number | `addon/GoldClock/UI.lua:706, 726-729` | Filter history entries through one validator (as BestZones already does), skip bad ones, clamp `at` with `tonumber(e.at) or GC:Now()`, and add a schema version/migration point so a format change cann… |
| Classic recipe IDs are list indices: typing in the skill window's search renumbers them | `addon/GoldClock/Profession.lua:163-198, 1466-1472` | Identify a Classic recipe by a stable key (the spell/enchant id from GetTradeSkillRecipeLink, plus the product item id and name) and resolve the current index at click time; or drop the click-to-open… |
| An instance run is never finished if you never enter another instance | `addon/GoldClock/Core.lua:426-461` | Finish (and save) an instance run on PLAYER_ENTERING_WORLD outside after a short grace, or when the player leaves the instance and the run has been idle for a while; keep the manual Finish as the ove… |
| A relog within five minutes counts the offline time into the session | `addon/GoldClock/Core.lua:15, 830-846` | Use the second argument of PLAYER_ENTERING_WORLD to tell a UI reload from a login and only continue the session on a real reload (keep the time heuristic for clients that do not pass it). |
| The one-minute save claims crash safety it cannot provide | `addon/GoldClock/Core.lua:867-872, 877-890` | Correct the comment to say the tick only books zone time, drop the no-op elapsed rewrite, and if crash resilience is wanted, save more often via a second, explicitly flushed SavedVariable - or state… |
| Two different price sanity caps: Core drops anything over 100k gold, the profession panel accepts it | `addon/GoldClock/Core.lua:19, 35-39` | Use one cap for both files, and when a price is rejected mark the item as unvalued (`noValue`) rather than quietly using the vendor price. |
| ItemMeta asks the client for unknown items on every call, and requests item 0 for every output-less recipe | `addon/GoldClock/Profession.lua:61-70, 894` | Keep a session-wide `requested` set (like GC.pendingInfo), request each id at most once, skip id 0, and re-render from GET_ITEM_INFO_RECEIVED as the panel already does. |
| The whole best list is recomputed every 30 s whether or not anything changed | `addon/GoldClock/Profession.lua:1373-1375, 1475-1478, 807-834` | Re-run only on a real trigger (TRADE_SKILL_* events, memo expiry, a new price, the mode button, a settings change), and memoise `api.Recipe(id)` per recipe id for the session so the schema calls are… |

### ShutTheClamUp & Policy-Review (13)

Dieser Block enthält neben den ShutTheClamUp-Befunden auch die querschnittliche Policy-Prüfung aller vier Addons
(Hidden Communication, Monetarisierung, Taint, Automation, TOC-Hygiene) — deshalb stehen hier einzelne ForeverRoll-Zeilen.

| Befund | Stelle | Fix |
|---|---|---|
| Bag 5 (reagent bag) is never scanned, counted or opened | `addon/ShutTheClamUp/Core.lua:130, 236, 317` | Iterate the engine's own constants (NUM_BAG_SLOTS / the reagent bag id) instead of a literal 4, and use C_Container.CalculateTotalNumberOfFreeBagSlots for the free-slot gate. |
| 'ToS-compliant' is asserted in metadata, UI strings and code comments | `addon/ShutTheClamUp/ShutTheClamUp.toc:4-5` | Delete the claim everywhere and describe behaviour factually ("opens one clam per click" once the design is click-gated). |
| The combat pause is a user checkbox, so the documented guard can be switched off | `addon/ShutTheClamUp/Core.lua:200-207` | Make the combat check unconditional (it is free) and keep the setting only as an extra 'also pause outside combat' option. |
| UseContainerItem and LootSlot are not pcall-wrapped and LOOT_BIND_CONFIRM is unhandled | `addon/ShutTheClamUp/Core.lua:157-167, 399-402` | pcall both calls, log one line on failure, and either handle LOOT_BIND_CONFIRM with ConfirmLootSlot or refuse to loot containers with bind-on-pickup contents. |
| The settings window can be lost: no screen clamp, no ESC handling, no position reset | `addon/ShutTheClamUp/ConfigUI.lua:301-309, 476-483` | f:SetClampedToScreen(true), register the frame name in UISpecialFrames, and persist the point so the existing 'Reset HUD Position' button can reset it too. |
| The HUD can be dragged off-screen and there is no on-screen way back | `addon/ShutTheClamUp/ConfigUI.lua:121-133, 179-185` | hud:SetClampedToScreen(true) and validate the restored point against UIParent's rect on load, falling back to the default TOP anchor. |
| Left-clicking the HUD with zero clams silently toggles the whole addon | `addon/ShutTheClamUp/ConfigUI.lua:201-208` | Never change enabled from the shuck click; print a line and leave the state alone, or require the documented Shift+click only. |
| HUD text is small, translucent and colour-coded, with no size or contrast option | `addon/ShutTheClamUp/ConfigUI.lua:112-119, 135, 169` | Add a font-size cycle (GameFontHighlightSmall / Normal / Large), raise the alpha floor to 0.8, and keep the ON/OFF word as the primary signal rather than the colour. |
| German labels overflow the fixed-width controls | `addon/ShutTheClamUp/ConfigUI.lua:370-372, 429-434` | Size buttons from GetStringWidth, shorten the DE strings, or reflow the window into two stacked sections inside a UIPanelScrollFrame. |
| Slash-command output is hard-coded English and bypasses the locale table | `addon/ShutTheClamUp/Core.lua:474, 496, 499, 506, 514, 520, 523` | Add the missing keys to both locale tables and use Addon:L for every user-visible line. |
| Three independent hard-coded clam ID lists that can drift apart | `addon/ShutTheClamUp/Core.lua:32-38` | Use one table (id -> { en, de }) as the single source and generate the defaults, the checkboxes and the name lookup from it. |
| ForeverRoll answers the BoP loot-roll confirmation from an event, without a click | `addon/ForeverRoll/RollEngine.lua:643-655, 1446-1447` | Keep it opt-in with an explicit warning in the option tooltip, or remove it and let the player click the confirmation. |
| Muting Blizzard's roll frame can leave the player with an invisible, unclickable roll | `addon/ForeverRoll/Core.lua:997-1012` | Only mute when the covering card frame is shown and mouse-enabled, and unmute on a short timer or on any RollStageUI error. |

### ForeverRoll (Core & Daten) (11)

| Befund | Stelle | Fix |
|---|---|---|
| The version ladder has no step for schemaVersion 1: such a database is treated as current and never cleaned | `Migration.lua:219, 224-244` | Use `local version = tonumber(db.schemaVersion) or 0` and a real ladder (`if version < 1 then ...v1 cleanup... end; if version < CURRENT_SCHEMA then ... end`) instead of testing `not version`. |
| Pruning custom rolls (including tournaments and award records) has no undo and no protection | `History.lua:619-623 (contradicts 529-531)` | Collect the removed custom rolls into `removed` and push a single `{ kind = "CUSTOM_PRUNE", entries = removed }` undo op (Undo re-inserts them in order), and call InvalidateRivals() once after the lo… |
| keepEpicWins makes maxRuns a soft cap - history can grow without bound | `History.lua:569-579, 588-596` | Count the protected runs and either cap them (e.g. keep at most N protected runs, or drop the *item* mark instead of the whole run) or print a one-time notice that the limit is exceeded by protected… |
| Undo of a prune pins every restored run permanently | `History.lua:739-745` | Restore without pinning and instead record the prune as 'declined' for that run for this session only (e.g. `run.pruneHold = true` cleared on logout), or ask the player whether the restored runs shou… |
| GetConfig() re-runs the whole EnsureDB (CopyDefaults over ~140 keys) on every call while the character key is unknown | `Core.lua:382, 405-411` | Set the cache key from the resolved profile name (`self.cfgKey = CharKey() and self:GetProfileName() or nil`, compared in GetConfig) and, once migrated, skip the CopyDefaults/flag work with a `self.d… |
| Statistics are recomputed from the whole history on every access, and the alt overview is quadratic | `History.lua:807-885, 994-1082, 1212-1243 (GetStatsEx at 1234); HistoryUI.lua:1566, 1623, 1630` | Cache GetStats/GetStatsEx results in `self.statsCache[ownerChar\|days]` keyed on `self.version` (the pattern Notes/Drops/People already use), and compute the alt overview from one pass that groups by… |
| A failed history scan is recorded as done, so the achievements it would have unlocked are lost permanently | `Achievements.lua:178-182` | Set `store.scan = VERSION` only when `ok` is true (and keep the retry bounded, e.g. `store.scanTries`), so the next login retries; report the error once as today. |
| On Forever a bare first name becomes a note key of its own - the note can never be found again | `Notes.lua:38-53, 80-99 (contrast Achievements.lua:38-49)` | In Notes:Set/Key, refuse (or resolve through the roster first and refuse when ambiguous) a name that is not a full name when `Addon.GetSurnameSeparator()` is set - the same rule Achievements uses - a… |
| Unvalidated SavedVariables values raise inside the read paths that are documented as safe | `Notes.lua:105-110 (and History.lua:56-59, 78-88)` | Filter to tables in the accessors (`if type(e) == "table"` in Notes:List, `local roster = type(run.roster) == "table" and run.roster or {}` in History), or normalise once in EnsureDB. |
| The 20-entry undo stack is shared by unrelated operations, so a note edit can throw away the only undo for a pruned history | `History.lua:533-543, 722-771 (used by Notes.lua:74/95, Ledger.lua:67/76, Wishlist.lua:246)` | Keep at least one 'structural' op (PRUNE/CLEAR/RUN/ENTRY) pinned at the bottom of the stack when trimming, or give the player data (notes/debts/wishes) its own stack. |
| Numeric limits read from the config are not coerced, so one hand-edited value breaks the settle path | `History.lua:585, 599, 619-620, 320` | `local maxRuns = math.max(1, tonumber(cfg.maxRuns) or 150)` (same for maxCustomRolls, minDirectLootQuality), or clamp the values once in EnsureDB. |

### ForeverRoll (Engine & Loot) (17)

| Befund | Stelle | Fix |
|---|---|---|
| Era: the realm is stripped from chat rolls, so two same-named players from different realms are one participant in /roll groups and deathrolls | `addon/ForeverRoll/RollEngine.lua:952, 1080-1087, 873-896` | Store `full = fullName` (already done for each roll) and use `Addon.RaidRoll.IdentityKey(player, full)` as the keyOf for RollEngine.ResolveGroup in the custom-group path and in CanContinueDeathroll,… |
| A session opened without GetLootRollItemLink gets a fake 'link' and can never be matched by later chat lines | `addon/ForeverRoll/RollEngine.lua:479-491` | Keep `itemName`/rollID as matching keys in addition to itemLink/itemID (compare on the stripped `[name]` when either side has no id), and resolve the link lazily via GetLootRollItemLink(rollID) at ma… |
| PriceSource never produces an age, so the 'old price' display and IsStale() are dead code | `addon/ForeverRoll/PriceSource.lua:35, 43, 61, 97, 105-107, 132-137` | Either drop the age field, IsStale, STALE_SECONDS and PRICE_APPROX_OLD, or fill it from a source that really knows: Auctionator exposes its last scan time (AUCTIONATOR_LAST_SCAN_TIME / Auctionator.AP… |
| MasterLoot:Evaluate does up to 40 pcall'd GetMasterLootCandidate calls plus one pcall per loot slot on every card refresh | `addon/ForeverRoll/MasterLoot.lua:105-115, 125-144, 147-152` | Cache the evaluation per (session, loot-window generation): recompute only on LOOT_OPENED/LOOT_SLOT_CHANGED/UPDATE_MASTER_LOOT_LIST, and break out of the candidate loop as soon as `found > 1` (the on… |
| Every UI_ERROR_MESSAGE triggers a MasterLoot refresh and a HistoryUI rebuild | `addon/ForeverRoll/MasterLoot.lua:399-429 (esp. 411-427, 428)` | Return early when `self.pending` is nil for UI_ERROR_MESSAGE (it is only interesting while an award is on its way) and only call Refresh when something actually changed (open state, pending state, aw… |
| RaidRoll:Changed writes the whole round into SavedVariables on every single roll | `addon/ForeverRoll/RaidRoll.lua:278-291, 349-359` | Record once per state transition instead: on phase change (RUNNING→TIEBREAK→ENDED) and on the local player's own roll, and let a dirty flag flush the final state on End; or pass a `light` argument th… |
| SoftRes rebuilds the whole group index for every unreserved roll during a raid round | `addon/ForeverRoll/SoftRes.lua:493-528, 661-672; addon/ForeverRoll/RaidRoll.lua:344-346` | Build the index once per roster change (cache it, invalidate in SoftRes:OnGroupChanged) and reuse it in LateMatch; also stop calling LateMatch once the round has ended. |
| Forever loot-history import is O(drops²): each drop re-queries the whole encounter's drop list | `addon/ForeverRoll/LootSource.lua:195-201, 91-130 (esp. 108-123)` | Fetch the per-encounter drop list once per event (or per Rescan) and pass it down as a parameter to SessionForDrop so the ranking is computed from an already-loaded list. |
| PartyTracker treats a new group as 'the same session' if a single member name overlaps | `addon/ForeverRoll/PartyTracker.lua:380-401` | Require a stronger match: the saved roster minus the current roster must be empty (or at least all of the saved *members with counters* must still be present) before reusing the session; otherwise st… |
| PartyTracker.members grows without bound and is persisted in SavedVariables | `addon/ForeverRoll/PartyTracker.lua:24-45, 318-322, 457-463` | Prune on StartSession (keep at most the current roster plus the top N by totalChoices) and, in RecordItemRollResult, only EnsureMember for keys that are actually in the group (Addon.RaidRoll.GroupHas… |
| Forever drop↔roll pairing is positional and can silently pair the wrong two identical items | `addon/ForeverRoll/LootSource.lua:1-13, 102-129` | Prefer the encounter/lootListKey-independent evidence that already exists: compare the drop's rollInfos (player names + roll values) with the candidate sessions' participants and only bind when at le… |
| Tournament round names are wrong for odd brackets (a 3-player round is called 'Semifinal') | `addon/ForeverRoll/Tournament.lua:569-577` | Name rounds by their distance from the end using the actual number of rounds of this bracket (r == total → Final, r == total-1 → Semifinal, else 'Round r'), and stop counting bye matches in RoundName. |
| The 'next duel' announcement can never be posted if the START announcement was skipped | `addon/ForeverRoll/Tournament.lua:650-660, 685-703` | Decouple the two flags: treat 'START posted' as a one-time banner and let DUEL be announced for every match independently (`t.posted["M"..round.."."..m.."."..restarts]`), i.e. return "DUEL" whenever… |
| A stalled tournament duel has no timeout of its own — the leader must click, or nothing happens until the 6 h STALE close | `addon/ForeverRoll/Tournament.lua:377-382, 515-535` | Set `t.updatedAt = Now()` on stall and arm a second, longer timer (e.g. 3× the chain timeout) that either marks the tournament stalled-abortable in the UI or, as the comment promises, only asks the l… |
| RaidRoll only blocks duels at 100/99 when the round starts; a duel already running can narrow into that range and lose its rolls | `addon/ForeverRoll/RaidRoll.lua:142-145, 112-114; addon/ForeverRoll/RollEngine.lua:968-1034` | In RaidRoll:Start (and in Tournament:StartMatch) also refuse to open/hold a round while a duel or pair chain is live and its current nextMax falls in {MAIN_MAX, OFF_MAX}, or let the chain claim its o… |
| Rolls in the other range during a tie-break fall through to the custom-roll tracker and pop a second card | `addon/ForeverRoll/RaidRoll.lua:328-341; addon/ForeverRoll/RollEngine.lua:977-1134` | Return true (consume, but mark `ignored` with a reason) instead of false for any 1-100/1-99 roll while phase is TIEBREAK, so the raid round owns the range for its whole lifetime. |
| Recap marks the run as shown before the card exists; a failed render loses the recap for good | `addon/ForeverRoll/Recap.lua:151-169 (esp. 158-166)` | Set `run.recapShown` only after ShowCard returned without error (pcall it, and keep a `run.recapShownAt` for the once-per-run check), or keep a pending recap object and retry on the next ZONE_CHANGED… |

### ForeverRoll (UI) (20)

| Befund | Stelle | Fix |
|---|---|---|
| A slider change never re-evaluates dependent options - keepEpicWins stays greyed out | `addon/ForeverRoll/ConfigUI.lua:337-344, 272-278, 637-654, 1354-1357` | Add `ConfigUI:ApplyDependencies(Addon:GetConfig())` at the end of the Slider OnValueChanged handler (and in Layout:Cycle's Apply), or set a dirty flag and call it from OnMouseUp of the slider. |
| TOUR_TITLE is defined twice - the first-start tour is titled 'Deathroll Tournament' | `addon/ForeverRoll/Extras.lua:127 (Locales.lua:698 vs 791, deDE 1791 vs 1884)` | Rename one key (e.g. INTRO_TITLE for Extras/Tour) and update Extras.lua:127; add a test that scans LOCALES tables for duplicate keys so this cannot recur. |
| HELP_TOUR duplicate hides /fr intro from the help text and prints the tournament line twice | `addon/ForeverRoll/Core.lua:1353, 1366 (Locales.lua:711/790, 1804/1883)` | Use distinct keys (HELP_INTRO and HELP_TOUR), print each once, and add a duplicate-key assertion over LOCALES plus a test that every HELP_* row has a matching branch in HandleSlashCommand. |
| Checkbox labels are not clickable - only the 22x22 box toggles the option | `addon/ForeverRoll/ConfigUI.lua:263-271, 303-306` | Create the check button as wide as the row (`cb:SetSize(w, 22)` in place()), or add a transparent Button over label+box with an OnClick that calls `cb:Click()`. An explicit hit area also fixes the <2… |
| Sliders are 14px tall, cannot be keyboard-driven and have no numeric entry | `addon/ForeverRoll/ConfigUI.lua:312-370` | Height 22-24px, keep the thumb 12x18 unreduced, add OnMouseWheel and an arrow-key OnKeyDown path, and make the value text an EditBox (or add +/- micro-buttons) so an exact value is reachable without… |
| ChoiceMenu hides entries behind wheel-only paging with no scrollbar and caps width at 320px | `addon/ForeverRoll/ChoiceMenu.lua:9, 41-44, 77-109` | Add a slim slider or fade/arrow affordance when #list > MAX_ROWS, allow the menu to grow to ~40% of screen width, and register the menu frame for ESC (UISpecialFrames or an OnKeyDown that hides it). |
| The key-binding target is marked only by a 3px coloured bar - no text alternative | `addon/ForeverRoll/RollStageUI.lua:269-276, 2983-2994` | Add a text chip ('N', 'G', 'E', 'P' + item short name) or a bright border plus a "keys act on this card" line under the title, and route the bar colour through the colourblind palette. |
| Win flash is a bright multi-element burst with only the all-or-nothing reduced-motion opt-out | `addon/ForeverRoll/WinFx.lua:204-219, 163-185, 96-132 (DiceWidget.lua:162-178, 219-229)` | Add a separate 'flashes' toggle (glow flare + pulse + shimmer) independent of reducedMotion, cap the glow ramp (e.g. 0.15->0.5 over 0.4s), and never run pulse and confetti in the same 1s window for t… |
| fontScale only reaches the roll card - the text-heavy windows ignore it | `addon/ForeverRoll/RollStageUI.lua:1545-1558 (Core.lua:535-552; WinFx.lua:103; ConfigUI.lua:596-599)` | Call ApplyFont on the fixed font strings of the other windows after RefreshLocale (or walk them once per locale/font change), and raise the floor to 100% so the option can only enlarge - 80% makes th… |
| Everything except the four roll actions is mouse-only: no keyboard path to history rows, filters or scroll | `addon/ForeverRoll/HistoryUI.lua:266-307, 931-939, 1862-1872` | Give the two lists Up/Down/PageUp/PageDown + Enter (a focused invisible button is enough) and make the tabs/filters reachable with a second binding (`BINDING`-free: bind them to Tab order via OnKeyDo… |
| Fixed-height font strings clip German text in achievements, soft-reserve and tournament windows | `addon/ForeverRoll/AchievementsUI.lua:251-266 (SoftResUI.lua:439-450, TournamentUI.lua:330-345, 372-404)` | Measure with GetStringHeight (as ConfigUI does) and size the row/window from it, or clamp to 2 lines with an explicit ellipsis and a tooltip carrying the full text. |
| History item rows are sized from a character-count estimate, not the wrapped height | `addon/ForeverRoll/HistoryUI.lua:436-445, 1912-1913` | Set the details width, fill the text, then use `row.details:GetStringHeight()` (one frame pass per bound row is cheap for 8 rows) instead of the estimate, and rebuild rightTop/rightTotal from those h… |
| History search does not fold case or umlauts, unlike the config search | `addon/ForeverRoll/HistoryUI.lua:454-460, 476-479, 490-505` | Lift ConfigUI.Fold into Core (or a shared util) and use it on both sides of every history/drops/custom/people comparison (454, 460, 476, 491, 498, 501, 503) - the config version is already tested in… |
| FitLabel rebuilds a UTF-8 table and re-SetTexts up to N times per button on every populate | `addon/ForeverRoll/RollStageUI.lua:1306-1334, 1292-1301, 1337-1363, 1437-1449` | Cache the measured label width per (labelKey, fontScale, button width) and shorten by binary search over the character table (2-3 SetText calls instead of N); compute the 'others chose' count once pe… |
| ReflowCards runs at 5Hz while the mouse rests on the stage, re-anchoring every card | `addon/ForeverRoll/RollStageUI.lua:2577-2586, 2825-2937` | Drive the deferred case off a completion condition (the mouse leaving) instead of a periodic full reflow: keep one cheap OnUpdate that only tests IsMouseOnStage and call ReflowCards once when it turn… |
| The action field keeps an OnUpdate running for the whole time a roll waits (up to 60s) doing nothing | `addon/ForeverRoll/RollStageUI.lua:2724-2734, 2799-2803` | Use `C_Timer.NewTicker(0.5, ...)` started when the queue becomes non-empty and cancelled when it empties (both clients have C_Timer.NewTicker per the fixtures), so nothing is called while the field i… |
| Soft-reserve search re-scans the group roster on every keystroke and every wheel tick | `addon/ForeverRoll/SoftResUI.lua:197-245, 420-424, 486-489` | Split the pass: filter+rows on keystroke/scroll, and cache the MatchNames result keyed by `#items .. rosterVersion` (recompute on GROUP_ROSTER_UPDATE or after Apply), like History.lua caches itemInde… |
| OnUpdate-driven reveal and die scramble freeze while the frame is hidden; only retire has a timer backstop | `addon/ForeverRoll/RollStageUI.lua:362-382, 2160-2181, 2773-2774, 865-878` | Add the same C_Timer backstop the retire path has: on BeginReveal and on PlayRoll schedule `After(REVEAL_TOTAL + 0.2)` / `After(dur + 0.2)` that calls EndReveal / dice:Complete() if still pending, an… |
| ChatFrameUtil helpers have no fallback, so two mouse shortcuts fail silently | `addon/ForeverRoll/RollStageUI.lua:419-421, 3090-3101` | Route both through one helper that tries ChatFrameUtil.*, then `ChatEdit_InsertLink`, then `ChatFrame_OpenChat`; when none exists, Print a one-line explanation instead of returning silently. |
| The stats rival line has no width, so long German text overflows the history window | `addon/ForeverRoll/HistoryUI.lua:1534-1536, 1614-1622` | Set `p.rivalText:SetWidth(668)` and wrap, and truncate the name with an ellipsis (a Short() helper already exists in TournamentUI:44-48). |

### Web-Cockpit (17)

| Befund | Stelle | Fix |
|---|---|---|
| Path containment check is a bare startsWith on a separator-less root, so sibling directories whose name starts with 'web' are reachable | `web/server.mjs:26-32` | Use `const rel = path.relative(WEB_ROOT, resolvedPath); if (rel.startsWith('..') \|\| path.isAbsolute(rel)) return 403;` and additionally reject any path segment starting with '.' and any realpath th… |
| CSV export is vulnerable to formula injection from untrusted item names | `web/js/app.js:855-858 (esc helper), 879-891 (row serialisation)` | Prefix any cell whose first character is one of `= + - @ \t \r` with a single quote (or a tab) before quoting, and always quote. Also prepend a UTF-8 BOM so Excel renders the German umlauts in nameDE… |
| A UTF-8 BOM on byte 0 aborts the whole import | `web/js/luaParser.js:66-68, 204, 332-340` | Strip a leading `\uFEFF` in parseSavedVariablesLua before tokenizing, and treat U+FEFF as whitespace in tokenizeLua. Optionally sniff the first bytes and warn when the file is not UTF-8. |
| Any non-literal top-level value (e.g. the common `DB = DB or {}` guard) fails the entire file | `web/js/luaParser.js:312-325` | Either skip unparsable top-level statements (advance to the next line starting with an identifier followed by '=') or explicitly document 'pure serialized data only' and add a clearer error ('line N:… |
| Array-shaped `items` tables are silently turned into one bogus item; non-numeric keys are silently dropped | `web/js/luaParser.js:360-365, 423-424` | Detect the shape: if rawItems is an Array (or has only integer keys 1..n) read `entry.itemID`/`entry.id` from each record and error out when it is absent, and collect keys that are not positive integ… |
| Two different 'classic 15% deposit' formulas disagree for the same item | `web/js/luaParser.js:389-399 vs web/js/engine.js:18-21, 465-470` | Export one function (deriveClassicDepositUnitCost) and call it from luaParser instead of duplicating the formula; pick one floor value for sell=0 and document it. |
| Simulator inputs accept values the engine silently clamps, so the displayed input and the computed result disagree | `web/js/app.js:1016-1031 (bindNum), web/js/engine.js:250, 279-281` | Clamp in the input layer with the same constants the engine uses (import MAX_QUANTITY / MAX_COPPER / 10000) and write the clamped value back to the element, and mirror the constants into the max attr… |
| Items with no price data are still charged the full min-slot deposit | `web/js/engine.js:499-508` | Only apply the floor when a deposit is actually payable (AH price > 0 and the item is postable) and show '—' for the 1x columns when depositUnitCost is unknown rather than inventing 0/100. |
| Muted text colour fails WCAG AA where it carries real data (3.35-4.03:1) | `web/styles/main.css:11 (--text-muted #64748b), 215-219 (.field-hint), 623-627 (.mini-stat-sub), 910-918 (.watchlist-remove-btn), 924-932 (.pin-btn)` | Raise --text-muted to at least #8b9bb0 (>=4.5 on all three surfaces) or restrict it to >=18.66px text, and give .badge-loss a darker rose background or lighter rose text so the pair clears 4.5:1. |
| Sortable column headers are mouse-only and expose no sort state | `web/index.html:369-377 (th.sortable), web/js/app.js:1222-1234` | Wrap the label in a `<button>` inside the th (or give the th tabindex=0 + keydown for Enter/Space) and set `aria-sort="ascending\|descending\|none"` in the click handler. |
| Recomputed KPI values are silent for screen readers (no live region anywhere) | `web/index.html:205-247 (kpi-grid, pricing-strip), grep: aria-live = 0` | Add `aria-live="polite"` to a dedicated status line (e.g. #summaryHeadline or a visually-hidden summariser) that announces the net profit and break-even after each change, debounced ~300ms; announce… |
| Segmented controls, tabs and the vendor autocomplete use ARIA patterns their markup does not implement | `web/index.html:51 (role=listbox), 99-104/127-131/164-167/172-176 (role=group, class-only selection), 335-348 (role=tablist)` | Give autocomplete options role="option" + aria-selected and wire aria-expanded/aria-activedescendant on the input; use aria-pressed on the segmented buttons (or convert to radiogroup + radio); conver… |
| Coin amounts lose their unit for assistive tech (icons are aria-hidden, only bare digits remain) | `web/js/currency.js:84-116 (SVG_GOLD/SILVER/COPPER, formatCopperHTML)` | Add a visually-hidden span (or aria-label) with the plain formatCopperText value next to each amount, and keep the icon markup aria-hidden. |
| Every simulator keystroke rebuilds the whole cockpit table and writes localStorage synchronously | `web/js/app.js:394-395 (saveStateToStorage at top of render), 543 (renderCockpit at end of render), 711 + 729 (renderWatchlistBar twice), 731-736 (two full filter passes even on the catalog tab)` | Split the render pipeline: debounce state persistence (or write on change/blur only), and have simulator inputs call a simulator-only render. Compute the two tab counters inside ensureAnalyzedItems (… |
| The cockpit table cannot fit on screen because every cell is nowrap | `web/styles/main.css:506-512 (th, td { white-space: nowrap })` | Allow wrapping in the first column (`.table-wrap td:first-child { white-space: normal; min-width: 18rem }`), keep nowrap only for the numeric columns, and clamp the vendor line with `text-overflow: e… |
| i18n is complete between EN/DE but untranslated strings are baked into the engine, the CSV and the HTML | `web/js/engine.js:229-236 (formatRoiLabel), 33/45/56/64 (evaluateScanAge badges), 94-95 (warning strings); web/js/app.js:860-872, 889 (CSV headers/verdict); web/index.html:6, 32, 74, 87, 302, 350, 391` | Move the ROI labels and CSV headers into LOCALES with placeholders, pass localizeVerdict() output to the CSV, delete the dead English badge/label fields from evaluateScanAge, and pull the aria-labels… |
| Pin button stays enabled for a stale active item and silently pins the wrong item | `web/js/app.js:305-312 (updatePinActiveButton), 1087-1091 (click handler), 258-271 (findMatchedVendorItem)` | Derive the pin target from `matched` only (or from the currently loaded cockpit row), and clear state.activeVendorItemId whenever the item-name field is edited by hand. |

## 5. Niedrig

### ForeverAHProfit (9)

| Befund | Stelle |
|---|---|
| medianPrice is never a median | `addon/ForeverAHProfit/Scanner.lua:156-173` |
| Schema version is written but never compared - no migration path exists | `addon/ForeverAHProfit/Core.lua:133-145` |
| items/vendorBuy only ever grow; no pruning or expiry | `addon/ForeverAHProfit/Scanner.lua:153-186` |
| TSM's stored price is substituted for 'AH Min Buyout' without a source badge | `addon/ForeverAHProfit/Scanner.lua:66-74 (consumer Calculator.lua 178-181)` |
| TOC lacks IconTexture/Category/OptionalDeps, no LICENSE in the addon folder, mixed CRLF and LF | `addon/ForeverAHProfit/ForeverAHProfit.toc:1-9` |
| Unreachable branches, unused config keys, unused locals and a shipped debug command | `addon/ForeverAHProfit/Scanner.lua (also Core.lua, Calculator.lua, ConfigUI.lua):326; Core.lua 282-307, 12-53; Calculator.lua 110-118; ConfigUI.lua 231-236` |
| Comments promise zero-GC 40k-auction scans; the code allocates per item and per tooltip | `addon/ForeverAHProfit/Scanner.lua:17, 316 (also Calculator.lua 172, TooltipAndUI.lua 14, 104-122)` |
| 3.5 ms of work per 10 ms ticker, plus a global cache invalidation on every page update | `addon/ForeverAHProfit/Scanner.lua:221-222, 295-313, 372-374 (also TooltipAndUI.lua 17-20)` |
| Custom fields are written onto Blizzard's GameTooltip instead of a weak-keyed side table | `addon/ForeverAHProfit/TooltipAndUI.lua:48-51, 244-253, 270-285` |

### GoldClock (17)

| Befund | Stelle |
|---|---|
| Rates and money are rounded half-up, against the repository's floor rule | `addon/GoldClock/Core.lua:38, 511, 542, 575, 805` |
| PIM_KIND is dead code with enum values that do not match the client | `addon/GoldClock/Core.lua:931-943` |
| GC:CraftBest runs the whole best-list pass in a single frame and nothing calls it | `addon/GoldClock/Profession.lua:851-855` |
| Helpers duplicated across files, and two different 'now' clocks under the same name | `addon/GoldClock/UI.lua:20, 39, 63-74, 411-414 (Profession.lua:53, 990, 1008, 1019-1030)` |
| User-visible strings outside Locales.lua, including the panel's time units | `addon/GoldClock/Profession.lua:1000-1013, 1202-1207, 1269-1276 (UI.lua:230, 704)` |
| Click targets of 14-18 px | `addon/GoldClock/UI.lua:111, 226-234, 283-285 (Profession.lua:1035, 1424)` |
| Auction vs vendor value is coded in colour only | `addon/GoldClock/UI.lua:30, 73, 672-675` |
| The meaning of ? ! ^ ~ and of each price column lives only in tooltips | `addon/GoldClock/Profession.lua:1112-1128, 1197-1223` |
| No keyboard path at all: no bindings, no keyboard-enabled frames | `addon/GoldClock/GoldClock.toc:12-15` |
| Long recipe names are cut to 164 px with no way to read them | `addon/GoldClock/Profession.lua:1426-1428 (with 1022)` |
| The panel is never clamped to the screen when it flips above the window | `addon/GoldClock/Profession.lua:1507-1521, 1446` |
| A declined Auctionator search still reports 'Searching N items' | `addon/GoldClock/Profession.lua:962-980` |
| Inconsistent guarding of foreign and client calls | `addon/GoldClock/Profession.lua:340-351, 540-543, 163-186` |
| No schema version or migration hook, and a history field nobody reads | `addon/GoldClock/Core.lua:92-116, 390-394` |
| Only one unexplained money rise is remembered | `addon/GoldClock/Core.lua:635-666` |
| Clicking a best recipe changes a Blizzard window; in combat it may silently do nothing | `addon/GoldClock/Profession.lua:150-155, 195-198, 1466-1472` |
| CraftBookInfo recomputes the realm key per stored item, and VendorBuy is the one price call without a memo | `addon/GoldClock/Profession.lua:494-511, 316-338, 1315-1321, 1452-1464` |

### ShutTheClamUp & Policy-Review (11)

| Befund | Stelle |
|---|---|
| ForeverRoll writes into Blizzard's GroupLootContainer from inside its own secure hook | `addon/ForeverRoll/Core.lua:1016-1028, 1045-1048` |
| GroupChat's fallback send function does not exist on either client | `addon/ForeverRoll/GroupChat.lua:96-98` |
| ForeverRoll names an addon that does not exist in OptionalDeps | `addon/ForeverRoll/ForeverRoll.toc:8` |
| Two helper functions leak into the global namespace | `addon/ForeverRoll/Core.lua:226` |
| No instance awareness, and no state reset when a loading screen eats the loot window | `addon/ShutTheClamUp/Core.lua:185-222, 544-573` |
| Double pearl count possible when LOOT_READY fires again after LOOT_CLOSED | `addon/ShutTheClamUp/Core.lua:355-359, 410-411` |
| Whitelist completeness: the five IDs are plausible Classic clams, but the list has gaps and an Outland entry | `addon/ShutTheClamUp/Core.lua:32-38` |
| Localized names are hand-written instead of read from the client | `addon/ShutTheClamUp/Locales.lua:10-25` |
| ResetConfigToDefaults silently deletes user-added whitelist entries | `addon/ShutTheClamUp/Core.lua:73-83` |
| A guided tour window opens itself eight seconds after the first login | `addon/ForeverRoll/Extras.lua:155-168` |
| Verified clean: no hidden communication, no monetisation, no file IO, no telemetry, no input injection | `addon/:n/a` |

### ForeverRoll (Core & Daten) (22)

| Befund | Stelle |
|---|---|
| RecordDirectLoot reports success although nothing was stored | `History.lua:351-361 (caller RollEngine.lua:791-793)` |
| Localized text is persisted in the run data and used for identity | `History.lua:19, 115, 133, 156 (displayed at HistoryUI.lua:575, 1340)` |
| /fr undo can get stuck: an ENTRY undo whose run is gone is pushed back and reported as 'nothing to undo' | `History.lua:722-733 (message at Core.lua:1317-1319)` |
| Options whose default is nil cannot be reset, because nil keys do not exist in DEFAULT_CONFIG | `Core.lua:86-202 (e.g. 114, 176-179, 186), used by 205-216 and 393-403` |
| A fallback display name is persisted as the recording character | `Core.lua:778-780` |
| Deleting the 'Default' profile reports 'missing' | `Core.lua:1243-1252` |
| The slash dispatcher guards some modules and dereferences others | `Core.lua:1198, 1219, 1222, 1325-1335` |
| The '100' statistic means two different things for item rolls and for /roll groups | `History.lua:840-841 and 864 (same split in 1019-1020 vs 1068)` |
| Three strings contain a bare percent sign, which Addon:L would pass to string.format | `Locales.lua:149, 1073, 2166 (formatter 2212-2219)` |
| Missing QUALITY_5..7 make Addon:L return the raw key into the UI | `Locales.lua:214-218 (QUALITY_0..4 only); used dynamically at ConfigUI.lua:1146/1408 and HistoryUI.lua:1134/1810/2004` |
| The FlareUI hand-over question cannot be dismissed with the keyboard or ESC and has no 'later' | `Integration.lua:47-90 (shown from RollEngine.lua:1417)` |
| Text recolouring only understands \|cffRRGGBB, not the named quality escapes the Forever links use | `Look.lua:125-134 (link format at Compat.lua:39)` |
| German strings up to 3.3x the English length on fixed-width controls | `Locales.lua:e.g. TOUR_BTN_ADD (Add / Hinzufügen), TAB_LOOK (Look / Darstellung), HIST_PIN (Pin / Anheften), CFG_FONT_FACE (Font / Schriftart), PEOPLE_YOU_WON (%s won / %s hat gewonnen)` |
| The per-player index is rebuilt on every history version change and is asked for on every participant tooltip | `Notes.lua:117-156, 152-156, 189-202` |
| The drop table is rebuilt per character and the whole cache is dropped on every version change | `Drops.lua:226-242 (Build 132-190)` |
| The guild filter rescans the roster up to 5000 entries per render and is never cached when the status is not OK | `People.lua:410-421, 478-490` |
| Opening one person scans the whole history twice | `People.lua:692-732` |
| Any pasted line of digits becomes item IDs, although the comment says pasted guide text is never taken | `Wishlist.lua:139-146 (comment 118-120)` |
| One client-constant heuristic decides every identity key in the addon | `Compat.lua:89-99 (used by Core.lua:710-716, 726-769, Achievements.lua:41-50, People.lua:350-367)` |
| The quality fallback table is unreachable and incomplete | `Compat.lua:54-74` |
| The debt book is the only player-data table with no bound and no automatic cleanup | `Ledger.lua:20-46, 84-90` |
| A second genuine drop of the same item to the same player within two minutes is merged away | `Drops.lua:15, 96-122` |

### ForeverRoll (Engine & Loot) (18)

| Befund | Stelle |
|---|---|
| Recap counts 'this run's open rolls' by object identity, which breaks when the active run is replaced | `addon/ForeverRoll/Recap.lua:63-71; addon/ForeverRoll/RollEngine.lua:527` |
| CutBytes can return an empty string, and the caller only sees 'false' with no reason | `addon/ForeverRoll/GroupChat.lua:21-63 (esp. 58-62), 93-99` |
| SoftRes.NameList always keeps the first name even when it does not fit the budget | `addon/ForeverRoll/SoftRes.lua:594-604; addon/ForeverRoll/RaidRoll.lua:453-465` |
| ItemRules.IsKnown caches a negative answer permanently for the session | `addon/ForeverRoll/ItemRules.lua:171-184 (esp. 182)` |
| CompileGlobalString mis-maps argument indices when a translation mixes positional and plain placeholders | `addon/ForeverRoll/RollEngine.lua:33-45` |
| A literal '%%' in a translated GlobalString would be parsed as a string placeholder | `addon/ForeverRoll/RollEngine.lua:33-45, 47-54` |
| CleanText's fast path uses the obscure pattern '[^ -{}-~]' and leaves '}' outside the allowed ASCII range | `addon/ForeverRoll/SoftRes.lua:54-63` |
| SoftRes name folding covers only Latin-1 and Latin Extended-A | `addon/ForeverRoll/SoftRes.lua:118-139` |
| Direct loot is counted once per line, ignoring the stack count | `addon/ForeverRoll/PartyTracker.lua:476-483; addon/ForeverRoll/RollEngine.lua:783-793` |
| Two uncancelled RefreshAll timers per roster event | `addon/ForeverRoll/PartyTracker.lua:408-417, 694-698` |
| LootSource.bound is never pruned | `addon/ForeverRoll/LootSource.lua:19, 95-129` |
| Forever: a winner table without a playerName is treated as 'done' but settles nothing | `addon/ForeverRoll/LootSource.lua:152-159, 718-740` |
| Tournament:Valid() does not validate bracket references, so a damaged save can silently produce a wrong bracket | `addon/ForeverRoll/Tournament.lua:502-512, 279-298` |
| RaidRoll timing mixes GetTime with C_Timer, so the countdown can expire early after a loading screen | `addon/FeverRoll/RaidRoll.lua:158, 167-178, 323-324, 442-450` |
| EditMode state is only correct if IsEditModeActive exists; the OnShow safety net silently reports 'closed' | `addon/ForeverRoll/EditMode.lua:15-22, 42-57` |
| MasterLoot:Confirm dereferences Addon.History without the guard used everywhere else in the file | `addon/ForeverRoll/MasterLoot.lua:329-369 (esp. 349)` |
| The 80-second fallback timer settles a guess and is never cancelled per roll | `addon/ForeverRoll/RollEngine.lua:559-574` |
| The recap chat text is cut mid-line with no ellipsis and can lose its value/gold facts entirely | `addon/ForeverRoll/Recap.lua:146-149` |

### ForeverRoll (UI) (19)

| Befund | Stelle |
|---|---|
| hideTimers grows for the whole session and is never pruned | `addon/ForeverRoll/RollStageUI.lua:12, 993-1018` |
| DiceWidget's contrast-chosen number colour is overwritten by SetFontObject | `addon/ForeverRoll/DiceWidget.lua:279-283, 291-302, 344-347` |
| No dt clamp in the die scramble - a stall jumps the roll straight to its result | `addon/ForeverRoll/DiceWidget.lua:41-58, 46-49` |
| Pass-all signature is rebuilt by string concatenation on every reflow | `addon/ForeverRoll/RollStageUI.lua:3028-3040` |
| Config search re-folds four localised strings per control per keystroke | `addon/ForeverRoll/ConfigUI.lua:891-928, 1024-1041, 1473-1478` |
| Selection is silently replaced when a filter hides the selected run | `addon/ForeverRoll/HistoryUI.lua:1222-1229, 1381-1389, 1251-1259` |
| Four windows are movable without SetClampedToScreen; the tournament one also persists its position | `addon/ForeverRoll/HistoryUI.lua:1651-1659 (AchievementsUI.lua:180-188, SoftResUI.lua:310-318, TournamentUI.lua:291-302)` |
| 'Clear list' in the soft-reserve window is a single click while every other destructive action is two-step | `addon/ForeverRoll/SoftResUI.lua:501-508, 244` |
| The soft-reserve report box is an editable EditBox that reverts on every change | `addon/ForeverRoll/SoftResUI.lua:387-399` |
| Scroll thumbs are fixed-size textures, so long lists give no proportional feedback | `addon/ForeverRoll/HistoryUI.lua:952-970, 921-929` |
| Dead code: SUSPENSE_SECONDS and RollStageUI:IsClickLocked are never used | `addon/ForeverRoll/RollStageUI.lua:42, 2552-2554` |
| Duplicated helpers and a duplicated comment block across the UI files | `addon/ForeverRoll/RollStageUI.lua:2939-2943 (HistoryUI.lua:63-72/83-87/1027-1037, SoftResUI.lua:20-32, TournamentUI.lua:22-34, ConfigUI.lua:79-85)` |
| Magic pixel constants in three windows where the rest of the addon measures | `addon/ForeverRoll/TournamentUI.lua:16-17, 330-436 (AchievementsUI.lua:17-18, 242-291; HistoryUI.lua:42-47)` |
| Click targets below 20px on the roll card, the queue badge and the soft-reserve rows | `addon/ForeverRoll/RollStageUI.lua:528-533, 2695-2701 (SoftResUI.lua:451-455, ChoiceMenu.lua:98)` |
| Soft-reserve rows ignore the addon font scale and clip long item names with the id appended | `addon/ForeverRoll/SoftResUI.lua:429-450, 229` |
| Dice number font is chosen by string length, so the same value renders in two sizes | `addon/ForeverRoll/DiceWidget.lua:291-302` |
| Config window position is stored outside the profile while every other setting is per profile | `addon/ForeverRoll/ConfigUI.lua:1056-1072` |
| Achievements window swallows index errors via pcall and then shows stale or empty data | `addon/ForeverRoll/AchievementsUI.lua:122-172` |
| History maxRuns can be set to 500 while the search rebuilds the whole run list per keystroke | `addon/ForeverRoll/HistoryUI.lua:452-471 (ConfigUI.lua:1352)` |

### Web-Cockpit (16)

| Befund | Stelle |
|---|---|
| No live XSS, but 15 innerHTML sinks make the escaping a convention rather than a guarantee | `web/js/app.js:297-302, 348-351, 481-498, 508, 525-541, 665-687, 723, 776, 806-828, 1306-1312; web/js/currency.js:99-116` |
| Static server sends no nosniff/CSP/Referrer-Policy and falls back to application/octet-stream | `web/server.mjs:41-46` |
| no-cache is set correctly for development but without validators, so it never produces a 304 | `web/server.mjs:42-45` |
| HOST/PORT are env-overridable with no warning, so the cockpit can be exposed beyond loopback by accident | `web/server.mjs:8-9, 51-56` |
| Per-unit profit is rounded from the stack total, so a losing stack can render as green '0c' | `web/js/engine.js:528-529, rendered at web/js/app.js:789-790 and 675` |
| The 'zero float drift' guarantee does not hold above 2^53, which the accepted input range allows | `web/js/engine.js:293 (totalMaterialCost), 301 (grossRevenue), web/js/currency.js:8 and 10` |
| Re-picking the same SavedVariables file after editing it does nothing | `web/js/app.js:1160-1171` |
| A failed parse leaves the previous dataset on screen with no stale marker | `web/js/app.js:905-945` |
| Parser edge forms: byte-order/encoding, deep nesting, '1.', '-0x', '\65' escapes and huge literals | `web/js/luaParser.js:142-152 (escapes), 166-181 (number scanning), 220-241 (recursion)` |
| No color-scheme declaration, so native controls stay light inside a dark UI | `web/styles/main.css:1-30 (:root), 221-233 (inputs), 241-245 (range)` |
| Focus indication is stripped from inputs/selects and there is no :focus-visible rule | `web/styles/main.css:235-239 (input:focus, select:focus { outline: none })` |
| Motion and smooth scrolling ignore prefers-reduced-motion | `web/styles/main.css:232, 267, 295, 640 (transitions), web/js/app.js:1116, 1119, 1248, 1270 (scrollTo behavior smooth)` |
| HTML validity and ARIA misuse: labels without controls, aria-label on plain divs, per-selector .hidden utility | `web/index.html:74, 87, 95, 123, 163, 171, 276, 278, 325` |
| Dead code and duplicated logic in the render and scan-age paths | `web/js/app.js:283-288 (unused trustBadge/supplyBadge), 46 (unused splitCopper import? see detail), 731-732; web/js/engine.js:28-69 vs 531-545` |
| Restored session state can leave the preset dropdown blank and the segmented controls with nothing selected | `web/js/app.js:191-203 (loadStateFromStorage), 205-210, 239-241, 947-958` |
| No noscript fallback and no busy indication while a large file is being parsed | `web/index.html:393 (module script), 325 (parseStatus)` |

## 6. Muster hinter den Einzelbefunden

**Client-Portabilität ist der größte Einzelrisiko-Faktor.** ForeverAHProfit ist für 11503 geschrieben und nur notdürftig für 16001 gegated: `GetAuctionSellItemInfo`/`CalculateAuctionDeposit` gibt es nur dort, `C_AuctionHouse.GetReplicateItemInfo` wird mit dem klassischen 17er-Tupel gelesen, und alle drei Addons außer GoldClock prüfen auf das globale `GetItemInfo`, das keiner der beiden Clients führt. Der Fix ist ein Adapter pro Addon (GoldClock zeigt das Muster in `Profession.lua:874`).

**Zeit- und Zählerlogik ist die zweithäufigste Bug-Klasse.** Zähler vor der Aktion (`totalOpened`, `lastFullScan`), `LOOT_READY` mit 0 Slots, `GetTime` vs. `C_Timer` im Countdown, Offline-Zeit in der Session, Mitternacht in GoldClock/Recap. Gemeinsame Regel: erst nach dem Effekt zählen, eine Uhr pro Zeitraum.

**SavedVariables ohne Obergrenze an vier Stellen:** `ForeverAHProfitDB.items`/`vendorBuy`, `GoldClockDB.prices` (inkl. 600-stelliger Ladder), `PartyTracker.members`, `Ledger` (settled). Dazu drei fehlende oder halbe Schema-Versionen. Das ist die Stelle, an der ein Addon nach Monaten Ladezeit und WTF-Größe kostet.

**Doppelte Locale-Keys sind ein systematisches Risiko, kein Einzelfall.** Zwei Kollisionen in ForeverRoll (`TOUR_TITLE`, `HELP_TOUR`) verschieben Fenstertitel und Hilfetext. Ein Test, der die Tabellen auf doppelte Keys prüft, ist billiger als jede weitere Sichtprüfung — die Parität ist bereits getestet, die Eindeutigkeit nicht.

**A11y ist durchgehend „Farbe plus Tooltip".** Alle A11y-Befunde sind vom selben Typ: Information nur in der Farbe (Gewinn/Verlust, AH vs. Vendor, gebundene Taste), Erklärung nur im Tooltip, Ziele unter 20 px, keine Tastaturpfade außer den vier Roll-Aktionen, `fontScale` erreicht nur die Karte, HUD bei 0.6 Alpha in GameFontHighlightSmall. Ein Paket aus drei Entscheidungen (Text zusätzlich zur Farbe, Mindestgröße 20 px, Tastatur für Listen) erledigt den größten Teil.

**Performance-Hotspots liegen in Events, nicht in OnUpdate.** `UI_ERROR_MESSAGE` → HistoryUI-Rebuild, `BAG_UPDATE` → kompletter Taschen-Sweep, `CheckGoal` → zwei Sorten pro Münze, `RaidRoll:Changed` → SavedVariables-Schreiben pro Wurf, SoftRes-Index pro Wurf. Die vorhandenen Budgets (4 ms GoldClock, 3,5 ms ForeverAHProfit) sind weiche Checks und messen ohne `debugprofilestop` gar nicht.

**Packaging ist einheitlich unvollständig:** kein `## Category`, kein `## IconTexture`, kein `LICENSE` in den Addon-Ordnern, kein `.gitattributes` (CRLF und LF gemischt), `## Version` doppelt gepflegt (TOC und `Addon.version`). Klein, aber es ist der erste Eindruck im Addon-Menü.

## 7. Nur im Spiel prüfbar

- ForeverAHProfit: Replicate-Scan auf 16001 (Tupel-Layout, Indexbasis), Sell-Slot-Advisor, Tooltip-Stackzahl.
- GoldClock: Cast-Zeit/Cooldown je Rezept am Berufsfenster, Panel-Breite mit allen drei Preis-Addons.
- ShutTheClamUp: Verhalten mit aktivem Auto-Loot, `LOOT_BIND_CONFIRM` bei BoP-Inhalt, Instanz-Fall.
- ForeverRoll: Roll-Karten bei 1024×768 und UIScale 0.64/1.15, deutsche Buttonbreiten, Taint im Kampf, FlareUI-Übergabe, Turnierfenster-Position nach `/reload`.
- Web-Cockpit: 46-MB-Export im echten Browser (Speicher, Tab-Verhalten).

## 8. QoL- und Feature-Ideen

Streng getrennt von den Bugs oben: nichts davon ist ein Fix. Reihenfolge innerhalb der Blöcke =
Nutzen pro Aufwand. Aufwand S ≈ 1 Tag, M ≈ 2–4 Tage, L > 1 Woche. Die bereits offenen Punkte aus
`docs/ForeverRoll-Feature-Audit-2.md` (Q1–Q9, M1–M9, V1–V3) und `addon/ForeverRoll/ROADMAP.md`
sind **nicht** wiederholt; wo eine Idee dort schon steht, ist es vermerkt.

### 8.1 Querschnitt (gilt für alle vier Addons)

| # | Idee | Warum | Aufwand |
|---|---|---|---|
| X1 | **Eine gemeinsame optionale Lib** (`LibStub("KoalaCore-1.0", true)`): Money-Format, CopyDefaults/DeepMerge, Locale-Helper, API-Adapter (`C_Item.GetItemInfo` vs. Alt), Safe-Number-Guard | `CopyDefaults` steht dreimal fast identisch im Repo, `FormatCopper` zweimal, der GetItemInfo-Adapter existiert in GoldClock und fehlt in ForeverAHProfit — genau daraus entstand ein High-Finding. Ohne LibStub fällt jedes Addon auf seine lokale Kopie zurück. | M |
| X2 | **`Dev.lua` je Addon** für Debug-Kommandos (`/fah test62`), im Release nicht in der TOC | Das Test-Kommando ist heute im Release sichtbar; ein eigenes Dev-File hält die Produktionsdatei sauber. | S |
| X3 | **Einheitliche „destruktive Aktion"-Regel**: zwei Klicks + Undo oder StaticPopup | Heute ist „Liste leeren" im Soft-Reserve-Fenster ein Klick, während „Reset" anderswo zwei braucht; History-Prune hat Undo, Custom-Roll-Prune nicht. | S |
| X4 | **Addon-übergreifender „Was ist neu"-Hinweis** nach `/reload` beim ersten Start einer neuen Version (ein Chat-Satz, kein Fenster) | Nach Updates fehlt die Orientierung; kostet 30 Zeilen. | S |
| X5 | **Ein gemeinsames `SchemaVersion`-Muster** mit Migration + „nur lesen"-Modus bei neuerer DB | ForeverRoll macht es vor, GoldClock/ForeverAHProfit haben gar keins — der Bug-Abschnitt zeigt die Folgen. | S |

### 8.2 ForeverAHProfit

| # | Idee | Warum | Aufwand |
|---|---|---|---|
| A1 | **Markt-Tabs pro Realm/Fraktion**, mit sichtbarem Marktschlüssel in `/fah stats` | Aus dem Datenmodell-Bug wird ein Feature: Preise vergleichen statt mischen. | S–M |
| A2 | **Seitenweiser Vollscan mit echtem Fortschritt** (Seite X/Y, Restzeit, Pause/Weiter, Abbrechen ohne Cooldown-Verlust) | Der Scan ist heute eine Seite; ein ehrlicher Fortschritt macht den 15-Minuten-Cooldown erträglich. | M |
| A3 | **Preisverlauf pro Item** (Min/Median der letzten N Scans als Sparkline im Tooltip, „letzte 7 Beobachtungen") | Die Daten sind schon da (nur der letzte Stand); Verlauf trennt Ausreißer von Trend. | M |
| A4 | **„Rucksack-Rechner"**: alle Items in den Taschen nach Netto-Erlös (AH minus Cut minus Deposit) gegen Vendor sortiert, ein Klick holt fehlende Preise | Beantwortet die einzige Frage, die man beim Händler wirklich hat, statt Item-für-Item-Tooltips. | M |
| A5 | **Verkaufsraten-Risiko**: „Bei 3 Auktionsrunden ohne Verkauf kostet dich das X" direkt im Tooltip, mit Break-even-Verkaufsrate | Deposit-Risiko ist heute eine Ja/Nein-Warnung ohne Zahl. | S |
| A6 | **Watchlist mit Zielpreis** + Chat-Zeile beim Öffnen des AH („Unter 2g: 3 Angebote") | Reine Lesefunktion beim AH-Öffnen, kein Auto-Kauf — passt zur Produktregel. | M |
| A7 | **Auktionshaus-Cut automatisch bestimmen** (Testposten im neutralen AH) statt Handwahl 5/15 % | Zwei Händler, zwei Sätze; ein Fehlgriff verschiebt jede Gewinnrechnung. | S |
| A8 | **Daten-Hygiene**: Einträge > 30 Tage verfallen lassen, Größe in `/fah stats`, Export nach CSV/Clipboard (Pfad + fertiger Text) | `items`/`vendorBuy` wachsen nur; und der Web-Cockpit braucht heute eine Dateisuche. | S |

### 8.3 GoldClock

| # | Idee | Warum | Aufwand |
|---|---|---|---|
| G1 | **Ziel-Presets pro Charakter** („Mount 1k", „Reparaturkasse 200g") mit Fortschritts-Toast beim Erreichen | Das Ziel existiert, aber nur als eine Zahl; Presets machen es benutzbar. | S |
| G2 | **Netto nach Ausgaben**: Reparatur, AH-Gebühren, Vendor-Käufe als Gegenposten (heute zählt es nur Einnahmen) | „Gold pro Stunde" ohne Ausgaben ist bei Farm-Sessions mit Reparaturen geschönt. | M |
| G3 | **Top-Quellen der Session** (welcher Erz-/Kräuter-/Mob-Typ am meisten brachte, aus Loot-Zeilen) | Zeigt, was sich überhaupt lohnt, statt nur wie viel. | M |
| G4 | **Account-/Alt-Übersicht**: Gold pro Stunde je Charakter, „wer verdient am besten" | Daten liegen kontoweit vor; ein Reiter, keine neue Quelle. | M |
| G5 | **„Was lohnt sich mit meinen Materialien?"**: Bag-Abgleich gegen die Rezeptliste, Klick öffnet das Rezept | Die Berufstabelle kennt Rezepte und Preise, aber nicht, was du schon hast. Bleibt Klick-only. | M |
| G6 | **Ladder-Depth als kleine Grafik** („ab Stück 3 steigt der Preis") statt Textzeile | Die Depth-Daten sind der spannendste Teil des Preisbuchs und werden als Zahl vergeudet. | S–M |
| G7 | **Session-Export** (CSV/Clipboard: Zeit, Betrag, Quelle) | Für Leute, die ihre Farm-Auswertung selbst machen wollen; kein Netzwerk. | S |
| G8 | **Idle/AFK ehrlich trennen**: „aktiv" nur mit Bewegung/Loot, sonst „AFK-Zeit" separat ausweisen | Der Idle-Pause-Schalter existiert, die Anzeige unterscheidet die Zeit aber nicht. | S |

### 8.4 ShutTheClamUp

| # | Idee | Warum | Aufwand |
|---|---|---|---|
| S1 | **Klick-Modus als Standard** (ein Klick/eine Taste = eine Muschel), „Auto" als bewusstes Opt-in mit Sitzungslimit | Löst das ToS-kritische Finding und ist für die meisten Spieler ohnehin angenehmer, weil sie den Beutel sehen wollen. | S |
| S2 | **Verlässliche Perlenzählung über Bag-Diff + Loot-Zeilen** statt Loot-Fenster | Funktioniert dann auch mit aktivem Auto-Loot — der Normalfall. | S |
| S3 | **Perlenwert in der HUD** („Session: 3 Perlen ≈ 42g", Vendor oder AH je nach Quelle) | Eine Zahl, die den Nutzen des Addons sofort zeigt. | S |
| S4 | **Angel-Kontext**: nur nach einem Fang / mit ausgerüsteter Rute öffnen, optional „nach jedem Wurf" | Trifft den echten Anwendungsfall (Fischen) statt „immer". | S |
| S5 | **Fehlversuchs-Blacklist** mit Chat-Hinweis („Item X lässt sich nicht öffnen, 2× versucht") | Ersetzt den stillen Dauer-Retry durch eine Erklärung. | S |
| S6 | **Statistik pro Tag/Session** + „Perlen pro Stunde" | Macht aus dem Zähler eine Auswertung. | S |
| S7 | **HUD-Kompaktmodus + Schriftgröße/Kontrast-Optionen** | Zugleich die Antwort auf die A11y-Findings (klein, 0.6 Alpha, farbcodiert). | S |
| S8 | **Reset nur für Benutzerdaten behalten** (Whitelist, Sprache, HUD-Position überleben „Reset All Defaults") | Heute löscht der Knopf auch selbst hinzugefügte Items. | S |

### 8.5 ForeverRoll

| # | Idee | Warum | Aufwand |
|---|---|---|---|
| R1 | **Notiz-Autosave + Notizfeld auf der Roll-Karte** | Heute geht getippter Text beim Fokusverlust verloren (High-Finding); ein Feld direkt an der Karte ist der natürliche Ort. | S |
| R2 | **Getrennte Flash-/Bewegungs-Schalter** (Glow, Puls, Konfetti einzeln) | `reducedMotion` ist heute alles-oder-nichts; ein Zwischenschritt nimmt Photosensibilität ernst, ohne die ganze Rückmeldung zu opfern. | S |
| R3 | **`fontScale` in allen Fenstern** (Historie, Optionen, Soft-Reserve, Turnier, Erfolge), Untergrenze 100 % | Das Versprechen „80–140 %" gilt heute nur für die Karte. | S–M |
| R4 | **Tastaturpfad komplett**: Listen mit ↑/↓/Bild↑/Bild↓/Enter, Tabs per Tab-Taste, ESC überall | Heute sind nur die vier Roll-Aktionen bindbar; alles andere ist Maus. | M |
| R5 | **Prune-Dialog mit Vorschau** („12 Runs, 3 Turniere betroffen — sichern?") + Undo auch für Custom-Rolls | Aus der stillen Kürzung wird eine Entscheidung. | S |
| R6 | **Teilbare Run-Karte als Text** (ASCII-Zusammenfassung oder Markdown, Copy-Button) | Export gibt es, aber nicht als „das poste ich in Discord". Kein Datei-IO, nur Clipboard. | S |
| R7 | **Glücks-Index mit Stichprobengröße** („+12 % bei 34 Würfen") statt nackter Prozentzahl | Verhindert Fehlinterpretationen bei 3 Würfen. | S |
| R8 | **Wunschliste: Priorität + „diesen Run noch offen"-Badge auf der Karte** | Verbindet die vorhandene Wunschliste mit der Entscheidung, die gerade ansteht. | M |
| R9 | **Barrierefreie Ergebnis-Kodierung**: Gewinn/Verlust zusätzlich als Symbol + Wort, nicht nur Farbe | Betrifft Karten, Historie, Erfolge und die 3-px-Markierung der Tasten-Karte. | S |
| R10 | **Aussehen-Presets + LibSharedMedia** (steht als M6 in Audit 2, weiterhin offen) | Ein Klick „Klassisch/Kompakt/Minimal/Bunt". | M |

### 8.6 Web-Cockpit

| # | Idee | Warum | Aufwand |
|---|---|---|---|
| W1 | **Import im Web Worker + Größenlimit + Fortschritt** | 46 MB kosten heute 2,1 s Blockade und ~900 MB RAM; ohne Worker bleibt die Seite stehen. | M |
| W2 | **Vollständiger Tastaturpfad** (Datei-Button, Sortierung mit `aria-sort`, Fokus sichtbar) | Der primäre Import ist heute mausonly — für ein Analysewerkzeug ein Ausschluss. | S |
| W3 | **CSV-Härtung**: Formel-Prefix neutralisieren, UTF-8-BOM, immer quoten | Item-Namen kommen aus einer fremden SavedVariables-Datei; Excel-Formeln sind der klassische Weg. | S |
| W4 | **Scan-Vergleich (Diff zweier Exporte)**: „Preis −23 % seit letztem Scan", Sortierung nach Veränderung | Zwei Dateien zu laden ist billiger als eine Historie im Addon und beantwortet „was hat sich bewegt". | M |
| W5 | **Spaltenauswahl + gemerkte Ansicht**, „nur Arbitrage"-Filter | Die Tabelle ist breit und scrollt horizontal; eine Auswahl macht sie lesbar. | S |
| W6 | **Break-even-Heatmap im Simulator** (Gewinn über Verkaufsrate × Posting-Größe) | Zeigt die riskante Ecke, die eine einzelne Zahl verbirgt. | M |
| W7 | **Permalink mit Presets im URL-Hash** (lokal, kein Server) | Szenarien wiederverwendbar, ohne localStorage zu missbrauchen. | S |
| W8 | **Parser-Diagnose im UI**: übersprungene Einträge, Schema-Version, „Datei sieht aus wie Version X" | Heute werden falsche Formen still zu plausiblen falschen Zahlen. | S |

### 8.7 Was ich bewusst *nicht* vorschlage

- **Gruppen-Sync / Addon-Nachrichten** — würde die Produktregel „local data only" brechen und die
  Addon-Policy-Frage neu aufwerfen (Hidden Communication).
- **Auto-Need/Auto-Pass nach Regeln, Auto-Kauf, Auto-Craft** — Automation; widerspricht AGENTS.md
  und ist der Punkt, an dem ein Audit „nicht mehr clean" sagen müsste.
- **Inspect-basierte Empfehlungen** — bereits bewusst gestrichen (Audit 2, M5).
- **Cloud-Backup der Historie** — Netzwerk, Telemetrie-Verdacht, Account-Daten.

### 8.8 Empfohlene Reihenfolge

| Schritt | Inhalt | Begründung |
|---|---|---|
| 0 | ToS-Paket: Klick-Gate in ShutTheClamUp, `'ToS-compliant'`-Behauptungen entfernen, `/stcu add` validieren | Einziger Punkt mit echtem Policy-Risiko. |
| 1 | ForeverAHProfit: Scan-Wahrheit (Seite vs. Vollscan), Cooldown, `GetAuctionSellItemInfo`-Destrukturierung, `GetItemInfo`-Adapter | Zwei Critical + drei High, alle klein und lokal begrenzt. |
| 2 | GoldClock: Rezept-ID vs. Spell-ID, Preisbuch-Cap, Panel-Budget, Cache-Key | Ein High mit großer Wirkung auf die Kernzahl (Gewinn/Stunde). |
| 3 | ForeverRoll: `/roll`-Gruppe schließen, Notiz-Verlust, Turnier-Position, doppelte Locale-Keys | Vier High/Medium mit direkt sichtbarem Effekt. |
| 4 | Web: Worker + Größenlimit, Tastatur-Import, CSV-Härtung, Pfad-Containment | Sicherheit und Bedienbarkeit des eigenen Werkzeugs. |
| 5 | QoL-Pakete S1–S3 (Clam), A1/A2 (AH), G1/G2 (Gold), R1–R3 (Roll) | Kleine Pakete, hoher Alltagsnutzen. |
| 6 | Tests für die gefundenen Klassen: Bag-Diff-Statistik, `/roll`-Rundentrennung, Parser-Formen, Cooldown-Abbruch | Die Suite kann diese Fälle heute nicht sehen — sonst kehren sie zurück. |

