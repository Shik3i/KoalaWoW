# ForeverRoll – Produkt-, Feature- und Polish-Report

Stand: 11.12.2026, Commit `435b256` (alle Zeilenangaben beziehen sich darauf). Nur Analyse, kein Code geändert.

## Grundlage und Belege

| Kürzel | Bedeutung |
|---|---|
| **[R]** | Headless reproduziert: Original-Lua des Addons mit gemockter WoW-API und den echten GlobalStrings ausgeführt |
| **[D]** | Zusätzlich in einem realen deDE-Datensatz vom Forever-Client sichtbar (21 Runs, 118 Items, nur anonym ausgezählt) |
| **[Q]** | Im Blizzard-UI-Source belegt (Forever 1.60.1 bzw. Era 1.15.9) |
| **[C]** | Aus dem Code gelesen, nicht ausgeführt |
| **API prüfen** | Existiert laut Source, das Verhalten im Spiel ist aber ungeprüft |

**Nichts davon wurde im Spiel getestet.** Die Mocks bilden Event-Reihenfolge, Frames und Timer nur vereinfacht nach.

**Wichtigste Randbedingung:** Die beiden Interface-Nummern der TOC sind zwei verschiedene Lootsysteme.

| | 11503 (Era 1.15.x) | 16001 (Forever 1.60.x) |
|---|---|---|
| Wer öffnet Roll-Frames? | `UIParent` (`START_LOOT_ROLL`) | interner, namenloser Event-Frame in `Blizzard_Game` |
| Öffnen-Funktion | `GroupLootFrame_OpenNewFrame` | `GroupLootContainer_AddRoll` (die Era-Funktion fehlt) |
| Loot-History-API | `C_LootHistory.GetItem` / `GetPlayerInfo` | `C_LootHistory.GetSortedInfoForDrop` u. a. |
| ID in `\|HlootHistory:ID\|h` | **rollID** | **encounterID** |
| `GetItemInfo`, `GetItemQualityColor` | als Deprecated-Shim vorhanden | nur noch unter `C_Item.*` |
| Zusatz-Events | `LOOT_HISTORY_ROLL_CHANGED` / `_COMPLETE` | `LOOT_HISTORY_UPDATE_DROP`, `MAIN_SPEC_NEED_ROLL`, `CONFIRM_DISENCHANT_ROLL`, `CANCEL_ALL_LOOT_ROLLS` |

---

## A. Kurzfazit

**Stärken**
- Klare Identität: animierter d100, Deathroll-Erkennung und Run-Historie in einem Paket. Diese Kombination ist das Alleinstellungsmerkmal.
- Sauberes Fundament: ein Namespace, keine Libraries, Karten-Pool, `OnUpdate` ohne Closures, vollständige DE/EN-Parität, Simulatoren im Spiel.
- Die Historie speichert pro Item alle Würfe. Daraus lassen sich Glück, Fairness und „schon mal gesehen“ ableiten, ohne neue Daten zu erfassen.

**Schwächen**
- **Die Datenbasis ist lückenhaft.** Pässe, „Alle haben gepasst“, Direktloot und ein Teil der eigenen Siege kommen nicht an. Im Realdatensatz: 0 Pässe, 0 Direktloot, 12 von 45 eigenen Siegen unter dem Namen „Euch“. Statistik und Party-Badges sind damit falsch.
- **Der Würfel ist fast nie zu sehen.** Die nächste Chat-Zeile bricht die eigene Animation sofort ab.
- **Die Absicherung „nie ein unsichtbarer Wurf“ ist noch nicht dicht**, und auf Forever führt der letzte Fix zu doppelten Fenstern.
- 36 grüne Tests, aber keiner führt Lua aus. Deshalb ist nichts davon aufgefallen.

**Die 3 wichtigsten Hebel**
1. **Datenquelle wechseln:** `C_LootHistory` statt Chat-Parsing (G2). Das ist sprachunabhängig, liefert Klasse, Wurf und Gewinner strukturiert und behebt B1–B4 und B17 an der Wurzel.
2. **Eine zentrale Roll-Garantie:** Ein Modul besitzt die Invariante „jeder offene Wurf hat genau ein klickbares Frame“ (G3). Behebt B5–B9.
3. **Den Würfel zur Bühne machen:** Animations-Queue mit Reveal (D2) und echten Verhaltenstests (G1) als Netz darunter.

---

## B. Bugs und Risiken

### B.1 Würfe unsichtbar, unbedienbar oder doppelt

**B5 – Forever: jeder Wurf erscheint doppelt** · [R][Q] · hoch
`Core.lua:315-350`, `RollEngine.lua:257-311`
- `UIParent:UnregisterEvent("START_LOOT_ROLL")` wirkt auf Forever nicht, weil dort ein anderer Frame das Event verarbeitet. Blizzard öffnet sein Fenster also immer.
- Seit `435b256` werden nur Blizzard-Frames versteckt, deren Wurf schon in `activeItemRolls` steht. Beim ersten Aufruf (Zeile 260) fehlt er dort noch, der zweite (308-311) läuft nur bei `not wasSuppressed`. `wasSuppressed` ist aber seit dem Login `true`.
- Szenario: Boss stirbt, es droppt ein Schwert. ForeverRoll-Karte **und** Blizzard-Fenster stehen gleichzeitig da. Gemessen: 1 Karte + 1 sichtbares Blizzard-Frame, auf Era 1 + 0.
- `OpenBlizzardRollFrame` (354-376) ist auf Forever wirkungslos, weil `GroupLootFrame_OpenNewFrame` dort fehlt.
- **Vor dem nächsten Ausrollen beheben.** Die Vorversion `fb6d9af` versteckte bei jedem Wurf pauschal alle Blizzard-Frames und dürfte dieses Problem deshalb nicht gehabt haben (aus dem Code gelesen, hängt an der Event-Reihenfolge). Dafür griff dort B6 auch auf Forever.

**B6 – Das X auf einer offenen Karte macht den Wurf unbedienbar** · [R] · kritisch
`RollStageUI.lua:116-120`, `288-296`
- Szenario: Trash-Karte überdeckt das Kampfgeschehen, Spieler klickt X. Die Karte ist weg, das Blizzard-Fenster auf Era unterdrückt, der Wurf läuft ab und zählt als Passen. Gemessen auf Era: 0 Karten, 0 Blizzard-Frames.
- Auf Forever verdeckt B5 das Problem gerade. **Wer nur B5 behebt, öffnet B6 auf Forever wieder.** Beide gehören in denselben Fix.
- Lösung: Bei offenem Wurf minimiert X die Karte zum Chip (D1), statt sie zu entfernen.

**B7 – Kartenstapel läuft aus dem Bildschirm** · [R] · hoch
`RollStageUI.lua:621-633`, `706`, `839`
- Offene Karten dürfen das Limit jetzt überschreiten (richtig so), aber `SetClampedToScreen` gilt nur für den Anker, nicht für die Karten.
- Rechnung: Offene Karte 90 + 8 Abstand. Der Anker sitzt bei Mitte +140. Bei 768 Einheiten UI-Höhe passen **5 Karten**, die sechste ragt unten heraus. Acht offene Würfe sind 784 Einheiten hoch.
- Szenario: AoE-Pull mit sechs grünen Items. Wurf 6 ist nicht klickbar.
- Lösung: Ab N offenen Würfen automatisch in kompakte Zeilen umschalten, zusätzlich Wachstumsrichtung anhand der Ankerposition umkehren.

**B8 – `/reload` mitten im Wurf** · [C][Q] · mittel
`RollEngine.lua:804-817`
- `START_LOOT_ROLL` kommt nach dem Reload nicht erneut. Blizzard stellt offene Würfe über `GetActiveLootRollIDs()` wieder her, ForeverRoll nutzt diese Funktion nicht.
- Der Wurf bleibt seit `435b256` über das Blizzard-Fenster klickbar. Er bekommt aber keine Karte, und sein Ergebnis fehlt in Historie und Badges.
- Lösung: Bei `PLAYER_ENTERING_WORLD` fehlende Sessions aus `GetActiveLootRollIDs()` und `GetLootRollTimeLeft()` aufbauen.

**B9 – Karten rutschen unter dem Mauszeiger weg** · [C] · hoch
`RollStageUI.lua:652-676`, `511-513`
- Jede Aktualisierung ändert Kartenhöhen und ordnet den Stapel neu. Auto-Hide entfernt obere Karten.
- Szenario: Du zielst auf „Verzicht“ bei Karte 2, Karte 1 verschwindet, du klickst „Bedarf“ auf Karte 3. Beim BoP-Item mit aktivem Auto-Confirm ist das endgültig.
- Lösung: Reflow pausieren, solange die Maus über der Bühne ist, und Roll-Buttons nach jeder Verschiebung 0,25 s sperren.

**B29 – Konflikt mit FlareUIs eigenem Loot-Roll-Fenster** · [Q] · mittel
- FlareUI bringt ein optionales Modul `LootRolls` mit (Standard: aus). Ist es an, zeigen beide Addons Karten für denselben Wurf.
- Lösung: Beim Login erkennen und einmalig fragen, wer zuständig ist. Danach nur die Historie mitschreiben.

### B.2 Falsche oder fehlende Daten

**B1 – Auswahl-, Pass- und „Alle passen“-Meldungen werden nie erkannt** · [R][D] · hoch
`RollEngine.lua:362-371`, `444-469`
- Fast alle dieser Strings beginnen mit `|HlootHistory:%d|h[Beute]|h:`. Die ID ist damit der erste Capture. `m[1]` wird aber als Item bzw. Spieler gelesen. Der WON- und der ROLLED-Zweig können damit umgehen, diese beiden nicht.
- Gemessen: In allen vier Kombinationen (Forever/Era × deDE/enUS) bleiben Need/Greed/Pass-Meldungen wirkungslos.
- Folgen:
  - Das Badge zeigt immer `P:0%`.
  - Die Live-Anzeige, wer schon gewählt hat, bleibt leer.
  - Haben alle gepasst, hängt die Karte bis Ablauf + 20 s.

**B2 – Eigene Siege werden einem Spieler „Euch“, „Ihr“ oder „You“ gutgeschrieben** · [R][D] · hoch
`RollEngine.lua:105-114`, `374-400`
- Das Muster für Fremde (`%s won: %s`) steht vor dem für dich (`You won: %s`) und passt auch auf „You won“.
- enUS: Auf beiden Clients sind alle getesteten YOU_WON-Meldungen betroffen. deDE auf Forever: „Gewonnen von Euch“ und „Ihr (Gier – 84) Gewonnen“.
- Folgen: Kein grüner Rahmen, kein Sieg-Sound, kein Eintrag in deinen Siegen. Außerdem ein zusätzlicher Teilnehmer: Im Realdatensatz haben 10 Items **sechs** Teilnehmer in einer Fünfergruppe.
- Sofortfix: SELF-Muster zuerst prüfen. Bestehende Einträge per Migration reparieren (G5).

**B3 – Off-Spec-Siege und geratene Ergebnisse** · [R] · mittel
`RollEngine.lua:105-114`, `317-339`, `237-240`
- `LOOT_ROLL_*_NO_SPAM_NEED_OFF_SPEC` fehlt. Der Wurf bleibt offen, bis der Fallback nach Ablauf + 20 s greift. Sind keine Würfe bekannt, speichert er **„Alle verzichtet“** für ein gewonnenes Item.
- Der Fallback schreibt Schätzungen wie Fakten in die Historie. Sie brauchen ein Feld `inferred = true` und eine sichtbare Markierung.
- `recordedInHistory` verhindert, dass ein später erkannter Gewinner den „Alle verzichtet“-Eintrag korrigiert.

**B4 – Era enUS verliert Wurfart und Zahl** · [R] · niedrig
`RollEngine.lua:106-108`
`LOOT_ROLL_WON` steht vor den NO_SPAM-Varianten und schluckt `… won: [Item] (Need - 84)`. Lösung: vom spezifischsten zum allgemeinsten Muster prüfen.

**B10 – Direktloot wird mit Standard-Einstellungen nie gespeichert** · [R][D] · hoch
`RollEngine.lua:486`
- `local name, _, quality = GetItemInfo and GetItemInfo(link)` liefert in Lua nur **einen** Wert, weil `and` den Aufruf kürzt. `quality` ist immer `nil`, wird zu 1 und fällt unter die Mindestqualität 2. Auf Forever fehlt `GetItemInfo` zusätzlich ganz.
- Realdatensatz: Option an, Schwelle „Ungewöhnlich“, **0** Einträge. Ein im Test gelootetes Episch wurde ebenfalls nicht erfasst.
- Dasselbe Muster bei `UnitClass and UnitClass(...)` in `History.lua:45`, `PartyTracker.lua:153`, `RollEngine.lua:662, 732, 759`: Die Klasse ist immer `nil`. Tooltips bleiben ohne Klassenfarbe, die Simulatoren zeigen dich als feste Ersatzklasse.

**B11 – Badge zählt jeden grauen Gegenstand als „Direktloot“** · [R] · mittel
`RollEngine.lua:486-490`, `PartyTracker.lua:274-281`
Der Zähler läuft vor dem Qualitätsfilter und vor der Dublettenprüfung. Gewonnene Würfe zählen als Sieg *und* als Direktloot. Lösung: `RecordDirectLoot` gibt zurück, ob gespeichert wurde, und nur dann wird gezählt.

**B13 – Deathroll-Erkennung kapert normale Würfe** · [R] · hoch
`RollEngine.lua:518-553`, `607-633`
- Jeder Wurf ab 1–20 wird zum möglichen Deathroll-Start. Würfelt jemand eine **100** bei `/roll 100`, gilt das nächste `/roll 100` als Fortsetzung, auch von Unbeteiligten.
- Gemessen: Würfe 100, 42, 77 werden zu „Deathroll 100, 42“ und „Custom 100, 77“. Die 42 fehlt im Vergleich.
- Im Raid mit `/roll 100` um Loot kann die Karte dadurch den falschen Stand zeigen.
- Lösung: Fortsetzung nur bei anderem Spieler als zuletzt, fester Zweierpaarung ab Zug 2 und `maxVal` ungleich der laufenden Custom-Gruppe. Expliziter Modus siehe C5.

**B15 – Ein Dungeon zerfällt in mehrere Runs, leere Runs verdrängen echte** · [R][D] · hoch
`History.lua:65-122`, `300-307`
- `EnsureActiveRun` vergleicht nur mit dem aktiven und dem obersten Eintrag. Nach dem Geisterlauf ist „Offene Welt“ oben, und das Betreten erzeugt einen neuen Dungeon-Run. Gemessen: 2 neue Einträge pro Tod.
- Auch Städte und Solo-Reisen legen Einträge an. Realdatensatz: 14 von 21 Runs sind „offene Welt“, **11 sind leer**. Sie zählen gegen `maxRuns = 150` und stehen in der Statistik als „Gespeicherte Runs“.
- Lösung: Run erst beim ersten Item speichern, beim Wiedereintritt die letzten Runs derselben Instanz mit ähnlichem Roster suchen.

**B16 – Umgekehrt verschmelzen zwei echte Runs** · [C] · mittel
`History.lua:87-103`
Zweimal Todesminen innerhalb von 60–90 Minuten mit neuer Gruppe oder nach Reset ergibt einen Run. Trenner: `INSTANCE_RESET_SUCCESS` im Systemchat, dazu deutlich anderer Roster.

**B17 – Zwei gleiche Items gleichzeitig werden vermischt** · [R] · mittel
`RollEngine.lua:158-180`
Die Zuordnung läuft über Item-ID und `pairs()`. Gemessen: alle vier Würfe landen bei einem der beiden Drops, spätere überschreiben frühere. Auf Era löst die rollID im `lootHistory`-Link das eindeutig, auf Forever `encounterID` + `lootListKey`.

**B18 – Boss-Zuordnung klebt** · [R] · niedrig
`History.lua:128-134`
`success` wird ignoriert: Auch ein Wipe setzt den Boss. `lastBoss` wird nie gelöscht, also läuft der gesamte Trash danach unter dem letzten Boss. Der vorbereitete Text `HIST_BOSS_UNKNOWN` („Trash / Truhe“) wird nirgends benutzt. Lösung: nur bei Kill setzen und nach etwa 3 Minuten oder beim nächsten Kampf verwerfen.

**B19 – Gleicher Vorname = gleicher Spieler** · [R][Q] · mittel
`Core.lua:193-207`
`NormalizePlayerKey` vergleicht nur das erste Wort. „Koala Fremd“ gilt als „Koala Bär“: grüner Sieg-Rahmen für einen Fremden, gemeinsame Zähler. `UnitName` liefert auf Forever Vor- und Nachnamen als zwei Rückgabewerte. Schlüssel: GUID, wenn vorhanden, sonst Vollname. Vorname nur, wenn er in der Gruppe eindeutig ist.

**B23 – Simulator verfälscht echte Daten** · [R] · mittel
`History.lua:149`, `RollEngine.lua:749, 781`
`PartyTracker` ignoriert simulierte Würfe, `History` nicht. Jeder Klick auf „Item-Roll simulieren“ erhöht Items und oft deine Siege. Der Leertext `HIST_NO_RUNS` fordert sogar dazu auf.

**B25 – Deathroll-Eröffnung zählt doppelt** · [R] · niedrig
`RollEngine.lua:588-633`, `History.lua:354-369`
Der erste Wurf steht in CUSTOM und DEATHROLL. Eine einzige 1000 bei `/roll 1000` ergibt zwei „Gewürfelte 100er“.

### B.3 Anzeige und Verhalten

**B12 – Eigene Würfelanimation bricht sofort ab** · [R] · hoch
`RollStageUI.lua:463-483`, `RollEngine.lua:437`
Der Server schickt am Ende alle Würfe praktisch gleichzeitig. Deine Zeile startet die Animation, die nächste ruft `UpdateCard(session, nil)` auf, das führt zu `SetStaticState` und `StopAll()`. Gemessen: animiert nach eigener Zeile `true`, nach der nächsten `false`. Sichtbar bleibt nur der Würfel beim eigenen Sieg, und den verhindert oft B2.

**B14 – Abgebrochener Deathroll bleibt ewig stehen** · [R] · mittel
`RollEngine.lua:518-553`
`ScheduleAutoHide` läuft nur bei einer gewürfelten 1. Steigt der Gegner aus, steht die Karte nach 10 Minuten noch da. Lösung: bei Timeout als „abgebrochen“ beenden.

**B20 – Eigener Sieg ohne Karte** · [R] · mittel
`RollStageUI.lua:621-650`
Nach der Wahl darf die Karte verdrängt werden. `UpdateCard` findet sie dann nicht, und der Sieg wird nur als Sound gemeldet. Lösung: Bei eigenem Sieg `ShowCard` aufrufen.

**B21 – Historie öffnet leer oder veraltet** · [R] · hoch
`HistoryUI.lua:46-54`, `155-156`
`Toggle` ruft erst `Refresh()`, dann `Show()`. `Refresh` bricht aber ab, solange das Fenster nicht sichtbar ist. Gemessen: 4 Runs in der DB, 0 Zeilen nach dem Öffnen. Ob das Suchfeld im Client beim ersten Anzeigen zufällig ein Refresh auslöst, ist ungeprüft. Fix: zwei Zeilen tauschen.

**B22 – „Im Kampf ausblenden“ greift nicht bei Kampfbeginn** · [R], Timing: API prüfen · mittel
`RollStageUI.lua:738-747`, `RollEngine.lua` (Handler `PLAYER_REGEN_DISABLED`)
Während `PLAYER_REGEN_DISABLED` liefert `InCombatLockdown()` üblicherweise noch `false`. Fertige Karten verschwinden erst bei der nächsten Aktualisierung. Lösung: Zustand aus dem Event ableiten.

**B24 – BoP-Auto-Bestätigung unvollständig** · [C][Q] · mittel
`RollEngine.lua` (Handler `CONFIRM_LOOT_ROLL`), `Locales.lua:62, 290`
- Blizzards `StaticPopup` öffnet sich trotzdem, und bei unterdrücktem Blizzard-Frame schließt es auf Era niemand. Es fehlt `StaticPopup_Hide("CONFIRM_LOOT_ROLL", rollID)`.
- Der Tooltip verspricht auch „Entzaubern“. Dafür gibt es auf Forever das eigene Event `CONFIRM_DISENCHANT_ROLL`, das nicht registriert ist.

**B26 – Schlachtzugswarnung bei jeder fremden 1** · [R][Q] · mittel
`Core.lua:283-284`, `RollEngine.lua:434-438, 636-638`
`SOUNDKIT.IG_QUEST_ABANDON` existiert in keinem der beiden Clients. Es greift der Fallback `RAID_WARNING`. Im Raid spielt damit **jede 1 von irgendwem** das Raidwarnungs-Geräusch, auch mitten im Kampf.

**B27 – Secret Values im Chat- und Roster-Pfad** · [Q], API prüfen · mittel
`RollEngine.lua:497-501`, `History.lua:35-40`
Laut Forever-Doku ist der Text von `CHAT_MSG_SYSTEM` im „Chat Messaging Lockdown“ ein Secret Value, und `UnitName` kann ebenfalls geschützt sein. `string.match` darauf wirft einen Fehler. Nur `PartyTracker` hat mit `SafeRead` einen Schutz. Besonders unangenehm: `SettleItemSession` ruft die Historie **vor** dem Karten-Update auf. Ein Fehler dort lässt die Karte stehen. Lösung: `SafeRead` nach `Core.lua` ziehen und in allen Event-Eingängen nutzen. Wann der Lockdown auf Forever greift, muss im Spiel geprüft werden.

**B28 – Kleinkram**

| Stelle | Befund |
|---|---|
| `ConfigUI.lua:55-71`, `199-205` | [R][D] Schon der Login verändert `alpha` von 0,94 auf 0,95, weil `SetValue` den Schreib-Callback auslöst |
| `Locales.lua:328` | „Transparenz“ bei 100 % = undurchsichtig. Gemeint ist „Deckkraft“ |
| `ConfigUI.lua:321`, `HistoryUI.lua:322`, `RollStageUI.lua:594` | Nicht lokalisiert: `Off`, `rolls`, `[BOOM]` |
| `HistoryUI.lua:285` | Filter ohne Treffer meldet „Noch keine Dungeon-Runs aufgezeichnet“ |
| `HistoryUI.lua:265-269` | Feste Zeilenhöhe 74, im Raid läuft die Teilnehmerliste über die nächste Zeile |
| `PartyTracker.lua:210-224` | Zähler liegen nur im Speicher, `/reload` setzt sie zurück |
| `RollStageUI.lua:489` | Höchstens fünf Teilnehmer, unsortiert, ohne „+N“. Der Tooltip verspricht „jedes Spielers“ |
| `Core.lua:60, 141`, `RollStageUI.lua:226` | Ungenutzt: `schemaVersion`, `ForeverRollDB.stats`, `outcomeText`, vier Locale-Keys |
| `RollEngine.lua:274` | Forever liefert `canTransmog` und Wurftyp 4. Ob Forever solche Würfe vergibt: API prüfen. Falls ja, fehlt der Button |

---

## C. Neue Features

Aufwand: **S** bis ca. 1 Tag, **M** 2–4 Tage, **L** über 1 Woche.

### C.1 Loot-Fairness und Glück

**C1 – Glücksindex statt Durchschnittswurf** · S
- **Nutzen:** „Du hast 9 Items gewonnen, erwartbar waren 6,2. Glück: +45 %.“ Beantwortet die Frage, die sich jeder stellt. Ein Durchschnittswurf tut das nicht.
- **Umsetzung:** In `History:GetStats()` pro Item die Gewinnchance aufsummieren: `1/n` bei n Würfen der höchsten Stufe, 0, wenn jemand höher gewählt hat. Funktioniert rückwirkend mit gespeicherten Teilnehmern.
- **Risiko:** Erst nach B2 korrekt. Unter 20 Würfen „zu wenig Daten“ anzeigen.

**C2 – Déjà-vu-Zeile auf der Karte** · S
- **Nutzen:** „7× gesehen · 3× gewürfelt · 0× bekommen“ direkt beim Wurf. Emotional und hilfreich bei der Entscheidung.
- **Umsetzung:** Index `itemID → {seen, rolled, won}` beim Login einmal aus `ForeverRollDB.runs` bauen und in `RecordItemRoll` fortschreiben. Anzeige in `PopulateCard`.
- **Risiko:** Gering. Index nie pro Frame berechnen.

**C3 – Bedarfs-Hinweis** · M
- **Nutzen:** Neutrales Symbol, wenn jemand Bedarf auf etwas würfelt, das seine Klasse nicht tragen kann (Magier auf Platte).
- **Umsetzung:** `C_Item.GetItemInfoInstant` (classID/subclassID) gegen eine statische Tabelle Klasse → Rüstung/Waffe. Neues `ItemRules.lua`, Anzeige in der Teilnehmerzeile.
- **Risiko:** Kann Streit anheizen. Deshalb: nur lokal, kein Chat-Post, Formulierung „für Klasse ungewöhnlich“, Standard aus. BoE und Twink-Bedarf sind legitim.

**C4 – Run-Recap beim Verlassen der Instanz** · M
- **Nutzen:** Abschlusskarte: Items, höchster Wurf, Pechvogel, Glückspilz, Goldwert (C13). Der teilbare Moment des Addons.
- **Umsetzung:** In `History:OnZoneOrInstanceChanged`, neuer Session-Typ `RECAP` in `RollStageUI`. Button „In Gruppenchat posten“.
- **Risiko:** Braucht B15, sonst erscheint der Recap bei jedem Geisterlauf. Nie automatisch posten.

### C.2 Deathroll und Social

**C5 – Deathroll-Duell mit Einsatz und „Dein Zug“-Button** · M
- **Nutzen:** `/fr duel 100` auf das Ziel. Die Karte zeigt beide Spieler, Einsatz und einen großen Button „Würfeln 1–437“. Kein Tippen mehr.
- **Umsetzung:** Button-`OnClick` → `RandomRoll(1, dr.nextMax)`, ein Klick = ein Wurf. In `OnChatMsgSystem` feste Paarung, damit verschwindet B13 für Duelle. Funktioniert auch, wenn der Gegner das Addon nicht hat.
- **Risiko:** Nur als Spiel unter Freunden: keine öffentliche Werbung, kein Hausanteil, kein Massen-Matchmaking. Blizzards Haltung zu Glücksspiel-Angeboten vor Release prüfen.

**C6 – Schuldenbuch** · M
- **Nutzen:** „Offen: 150 g an Mira“. Erledigt sich beim Handel von selbst und verhindert den häufigsten Deathroll-Streit.
- **Umsetzung:** `ForeverRollDB.ledger[GUID]`. Bei `TRADE_SHOW` Hinweis am Handelsfenster, `GetPlayerTradeMoney`/`GetTargetTradeMoney` bei `TRADE_ACCEPT_UPDATE` merken, nach Abschluss verrechnen. Neues `Ledger.lua`.
- **Risiko:** Gold gibt immer der Spieler selbst ein. Erkennung eines *erfolgreichen* Handels: API prüfen.

**C7 – Rivalen und Serien** · S
- **Nutzen:** „Gegen Torben: 7–4, drei Siege in Folge“ auf der Deathroll-Karte und im Statistik-Tab.
- **Umsetzung:** Auswertung über `customRolls` mit `kind == "DEATHROLL"`, zwischengespeichert pro Gegner.
- **Risiko:** Schlüssel muss nach B19 eindeutig sein.

**C8 – Achievements mit Galgenhumor** · M
- **Nutzen:** „Knapp daneben“ (mit 99 verloren), „Gier ist gut“ (10 Gier-Siege), „Seelenverwandte“ (gleicher Wurf), „Sudden Death“ (1 beim ersten Zug).
- **Umsetzung:** Tabelle `{id, locale-Key, check(entry)}` in neuem `Achievements.lua`, Aufruf nach `RecordItemRoll` und `RecordCustomRollSession`, Toast über die vorhandene Bühne.
- **Risiko:** Toasts im Kampf sammeln. Jeder Eintrag braucht DE und EN.

**C9 – Stechen und Turnierbaum** · S (Stechen) / L (Turnier)
- **Nutzen:** Bei Gleichstand zeigt die Karte „Stechen: Mira vs. Torben“ und wertet nur deren nächsten Wurf.
- **Umsetzung:** In `OnChatMsgSystem` beim Ermitteln von `best` (Zeilen 598-605) Gleichstände sammeln. Der Text `ROLL_TIEBREAK` existiert schon ungenutzt. Das Turnier baut darauf auf.
- **Risiko:** Aktuell gewinnt bei Gleichstand stillschweigend, wer zuerst gewürfelt hat. Das Stechen ist daher auch eine Korrektur.

### C.3 Raid und Plündermeister

**C10 – Raid-Roll-Modus** · M
- **Nutzen:** Leiter startet `/fr raid [Item] 15`. Alle sehen eine Karte mit Main-Spec (1–100) und Off-Spec (1–99) getrennt, Countdown, Doppelwürfe markiert.
- **Umsetzung:** Custom-Gruppen bekommen `itemLink`, `endsAt` und `firstRollOnly`. `RollStageUI` braucht eine sortierte Top-5-Ansicht mit „+N“.
- **Risiko:** Ohne C16 sehen nur Leiter und lokale Nutzer die Item-Zuordnung. Ansage per Button, Raidwarnung nur mit Rechten.

**C11 – Vergabeliste und Plündermeister-Hilfe** · L
- **Nutzen:** Nach dem Roll „An Mira vergeben“ mit Protokoll, wer wann was mit welchem Wurf bekam.
- **Umsetzung:** `GetMasterLootCandidate` und `GiveMasterLoot` nur per Klick bei offenem Lootfenster. `C_PartyInfo.GetLootMethod` auf beiden Clients, `DoMasterLootRoll` nur Forever. Neues `MasterLoot.lua`.
- **Risiko:** Falsche Vergabe ist nicht rückgängig zu machen, daher Bestätigung mit Name und Item. API prüfen.

**C12 – Soft-Reserve-Import** · L
- **Nutzen:** CSV einfügen, Karte zeigt „Reserviert: Mira, Torben“ und wertet nur deren Würfe.
- **Umsetzung:** Mehrzeilige EditBox, Parser, Tabelle `itemID → Spieler`, Anzeige in `PopulateCard`.
- **Risiko:** Namensabgleich mit Nachnamen (B19). Nicht erkannte Zeilen ausdrücklich melden.

### C.4 Wert, Wünsche, Gruppe

**C13 – AH-Wert auf der Karte** · S
- **Nutzen:** „≈ 12 g“ neben dem Itemnamen und Goldwert pro Run. Hilft bei Gier oder Passen.
- **Umsetzung:** Neues `PriceSource.lua` mit fester Reihenfolge: `ForeverAHProfitDB.items[id].minBuyout`, `Auctionator.API.v1.GetAuctionPriceByItemID("ForeverRoll", id)`, `TSM_API.GetCustomPriceValue("DBMinBuyout", "i:"..id)`. `## OptionalDeps` in der TOC ergänzen.
- **Risiko:** Schwesteraddon-TOC nennt nur `11503`, auf Forever gilt es als veraltet. Direkter DB-Zugriff ist spröde, besser dort eine kleine öffentliche Funktion anbieten. Preisalter anzeigen, BoP ohne AH-Preis.

**C14 – Wunschliste mit Sternkarte** · M
- **Nutzen:** Item per Alt-Klick markieren. Droppt es, pulsiert die Karte golden, rückt nach oben und spielt einen eigenen Sound.
- **Umsetzung:** `ForeverRollDB.char[GUID].wishlist[itemID]`, Haken in `OnStartLootRoll`, Sortierung in `ReflowCards`, vierter Tab in `HistoryUI`.
- **Risiko:** Modifier-Konflikte mit anderen Addons. `/fr wish [Link]` als Alternative.

**C15 – Upgrade-Vergleich auf der Karte** · M
- **Nutzen:** „Item-Level +6 ggü. angelegt“ und Pfeil, ohne Tooltip.
- **Umsetzung:** `C_Item.GetItemInfoInstant` → Slot, `GetInventoryItemLink("player", slot)`, `C_Item.GetDetailedItemLevelInfo`. Ist Pawn installiert, dessen Bewertung nutzen (Schnittstelle: API prüfen).
- **Risiko:** Item-Level ist im Classic-Regelwerk nur ein Anhaltspunkt. Bei Ringen und Schmuck das schwächere Teil vergleichen.

**C16 – Gruppen-Sync über Addon-Messages** · L
- **Nutzen:** Interesse-Signal („brauche ich wirklich“), Duell-Einladungen, gemeinsame Raid-Rolls, Ergänzung fehlender Würfe.
- **Umsetzung:** `C_ChatInfo.RegisterAddonMessagePrefix("FRoll1")`, `SendAddonMessage`, Versions-Handshake bei Gruppenbeitritt, Warteschlange mit Rate-Limit. Neues `Comms.lua`.
- **Risiko:** Auf Forever kann `C_ChatInfo.InChatMessagingLockdown()` das Senden in Instanzen sperren. **Vor Baubeginn im Spiel prüfen**, sonst trägt die Idee dort nicht. Fremde Daten nie als eigene Wahrheit speichern.

**C17 – Export und Web-Dashboard** · S (Export) / M (Web)
- **Nutzen:** Run als Text für Discord. Dazu ein „Loot-Cockpit“ in `/web` mit Glückskurve, Drop-Tabelle und Deathroll-Bilanz.
- **Umsetzung:** Im Spiel eine EditBox mit vormarkiertem Text (CSV/Markdown). Im Web existiert der SavedVariables-Parser schon: `web/js/luaParser.js` braucht nur einen zweiten Extraktor für `ForeverRollDB`.
- **Risiko:** Enthält Namen anderer Spieler. Option „Namen anonymisieren“, Verarbeitung bleibt lokal.

**C18 – Persönliche Drop-Tabelle** · M
- **Nutzen:** „Todesminen, 12 Runs: Grausamer Widerhaken 2×, du 0×“. Macht aus dem Protokoll ein Nachschlagewerk.
- **Umsetzung:** Gruppierung über `instanceID → boss → itemID`, neue Ansicht in `HistoryUI`.
- **Risiko:** Braucht B15 und B18. Als eigene Beobachtung kennzeichnen, nicht als Droprate.

**C19 – Mitspieler-Notiz** · M
- **Nutzen:** Beim Gruppenbeitritt: „Mit Mira schon 3 Runs gespielt, zuletzt vor 2 Wochen“ und eine eigene Notiz.
- **Umsetzung:** Auswertung von `run.roster` in `PartyTracker:OnGroupRosterUpdate`, Anzeige im Badge-Tooltip.
- **Risiko:** Keine Ninja-Listen und kein Teilen. Nur lokal, Notizen löschbar.

---

## D. Polish bestehender Features

**D1 – Karten-Layout** · M · `CreateCard`, `PopulateCard`

| Vorher | Nachher |
|---|---|
| Anzahl und BoP werden geladen, aber nie gezeigt (`session.count`, `session.bop`) | „×3“ am Icon, kleines Schloss bei BoP |
| Vier gleich große Buttons, Passen klebt an Entzaubern | Passen abgesetzt, nicht verfügbare Buttons ausgeblendet statt blass |
| Buttons verschwinden nach dem Klick ohne Rückmeldung | Gewählte Option bleibt als Chip stehen: „Du: Bedarf“ |
| Teilnehmer in Chat-Reihenfolge, maximal fünf | Sortiert nach Bedarf > Gier > Passen, dann Wurf; „+N weitere“, Pässe zusammengefasst |
| X entfernt die Karte (B6) | X minimiert offene Würfe zum Chip mit Icon und Restzeit |
| Timer immer blau | Blau → gelb → rot, in den letzten 5 s pulsierend |

**D2 – Würfel und Reveal** · M · `DiceWidget:PlayRoll`, `PopulateCard`
- **Vorher:** Animation wird abgebrochen (B12). Text und grüner Rahmen verraten das Ergebnis, während der Würfel noch rollt.
- **Nachher:** Datenupdates und Animation sind getrennt. Solange `scrambleActive` gilt, aktualisiert `PopulateCard` nur Text und Höhe. Ablauf: dein Würfel rollt → rastet ein → Teilnehmerzeilen blättern mit 80 ms Abstand auf → Gewinner leuchtet. Gesamt höchstens `animDuration + 0,6 s`.
- Auf Forever liefert `MAIN_SPEC_NEED_ROLL` den eigenen Bedarfswurf mit `roll` und `isWinning` **direkt nach dem Klick**. Damit kann der Würfel sofort rollen statt erst am Ende. Das ist der größte Einzelgewinn für das Spielgefühl.
- Der Scramble zeigt auch bei 4 von 100 große Zahlen. Besser auf die Endzahl zulaufen und bei 95+ kurz verzögern.

**D3 – Kartenübergänge** · S · `ShowCard`, `ReleaseCard`, `ReflowCards`
- **Vorher:** Karten erscheinen und verschwinden hart, der Stapel springt.
- **Nachher:** 0,15 s Einblenden, 0,25 s Ausblenden, gleitender Reflow. Option „Reduzierte Bewegung“ schaltet alles ab.

**D4 – History-UI** · M · `HistoryUI.lua`

| Vorher | Nachher |
|---|---|
| Aktiver Tab nicht erkennbar | Aktiver Tab hervorgehoben (ebenso in `ConfigUI:SelectTab`) |
| Suche nur im gewählten Run | Suche über alle Runs mit Trefferzahl pro Run |
| Filterleiste steht wirkungslos im Custom-Tab | Dort eigene Filter: Deathroll/Custom, Gegner |
| Ein Frame und eine neue Closure pro Run bei jedem Refresh, bis 500 Zeilen | ~12 wiederverwendete Zeilen mit Scroll-Offset, Klick liest `self.runId` |
| Jeder Tastendruck baut alles neu | 0,2 s Verzögerung |
| Datum `2026-12-11 02:51` | „Heute, 02:51“, dazu Dauer und Gruppengröße |

**D5 – Statistiken** · M · `RenderStats`, `GetStats`
- **Vorher:** Neun Textzeilen. „Durchschnittlicher d100-Wurf“ mischt Loot-Würfe mit `/roll`.
- **Nachher:** Kacheln (Siege, Glücksindex C1, beste Serie), 10er-Balken der Wurfverteilung aus einfachen Texturen, Filter nach Charakter und Zeitraum. Loot und `/roll` getrennt.

**D6 – Party-Counter** · S · `PartyTracker:UpdateBadge`
- **Vorher:** `3 | N:40% G:60% P:0%` ist 130 px breit, die Buchstaben sind auch im deutschen Client englisch, und bei einem Wurf steht „100 %“.
- **Nachher:** Standard kompakt `🏆3 · 12 Würfe` mit Textur statt Emoji, Prozente erst im Tooltip und ab 5 Würfen. Buchstaben lokalisiert (B/G/V).
- Technisch: `FindUnitFrame` durchläuft bei jedem Wurf für fünf Units alle `ClickCastFrames`. Gefundenes Frame zwischenspeichern und nur bei Rosterwechsel neu suchen.

**D7 – Config-UI** · M · `ConfigUI.lua`
- **Vorher:** Vier volle Tabs, Durchklick-Buttons, Vorschau nur über Simulator-Buttons im dritten Tab.
- **Nachher:** Dauerhafte Vorschaukarte neben dem Fenster, die jede Änderung sofort zeigt. Auswahlmenüs statt Durchklicken. Abhängige Optionen ausgegraut (Einzel-Sounds bei ausgeschaltetem Ton). „Zurücksetzen“ mit derselben Zwei-Klick-Sicherung wie „Historie löschen“.
- Config und Historie erst beim ersten Öffnen erzeugen statt beim Login (`RollEngine.lua`, Handler `ADDON_LOADED`).

**D8 – Minimap-Button** · S · `RollStageUI.lua:749-830`
- **Vorher:** Fester Radius 80, passt nicht zu anderen Minimap-Größen oder eckigen Minimaps. Tooltip zeigt nur Bedienhinweise.
- **Nachher:** Radius aus `Minimap:GetWidth()/2 + 10`, `GetMinimapShape` beachten. Tooltip mit „Heute: 3 Siege, 11 Würfe, 1 offener Wurf“. Auf Forever zusätzlich Eintrag im Addon-Menü über `## AddonCompartmentFunc`.

**D9 – Sounds** · S · `Addon:PlayRollSound`
- **Vorher:** Raidwarnung bei jeder 1 (B26), Sounds für alle Spieler, kein Hinweis auf neue Würfe.
- **Nachher:** Existierende SoundKit-IDs. 100 und 1 standardmäßig nur für eigene Würfe. Dezenter Ton bei neuem Wurf, Warnton 5 s vor Ablauf, höchstens ein Sound je 0,5 s.

**D10 – Skalieren ohne Wandern** · S · `RollStageUI.lua:690-707`
- **Vorher:** Offsets gelten im skalierten Raum. Beim Ändern der Skalierung wandert die Bühne.
- **Nachher:** Position in UIParent-Koordinaten speichern und beim Anwenden durch den Faktor teilen.

---

## E. Fehlende Settings und Customization

| ID | Option | Default | Begründung und Andockpunkt |
|---|---|---|---|
| E1 | Profile (global / pro Charakter) | global | Zielklasse und Raid-Twink brauchen andere Layouts. `GetConfig()` ist der einzige Zugriffspunkt, daher günstig umzusetzen |
| E2 | Verhalten je Kontext (Welt / Dungeon / Raid) | überall volle Karten, Raid kompakt | Ersetzt `groupModeFilter`. `IsContextAllowed` gibt einen Modus statt ja/nein zurück: `FULL`, `COMPACT`, `BLIZZARD`, `OFF` |
| E3 | Mindestqualität für große Karten | Ungewöhnlich | Darunter kompakte Zeile, **nie** unsichtbar (sonst neue Variante von B6) |
| E4 | Schriftart | Blizzard-Standard | Namen mit Umlauten und Kyrillisch brauchen passende Fonts. LibSharedMedia nur optional lesen, keine eigene Library |
| E5 | Schriftgröße (80–140 %) | 100 % | Barrierefreiheit. Kartenhöhe rechnet heute fest mit 14 px je Zeile (`RollStageUI.lua:512`) |
| E6 | Eigene Akzentfarbe + Theme „Custom“ | aus | `THEMES` ist schon datengetrieben. ColorPicker-Aufruf: API prüfen |
| E7 | Farbenblind-Modus | aus | Blau/Gelb/Lila plus Symbole. Sieg nicht nur über Grün vermitteln |
| E8 | Sound-Auswahl je Ereignis + „Test“ | aktuelle, korrigierte Sounds | Behebt B26 für jeden Geschmack |
| E9 | Sounds nur für eigene Würfe | **an** | Im Raid sonst Dauerbeschallung |
| E10 | Tonkanal (SFX / Master) | SFX | Viele spielen mit stummem SFX. `"SFX"` ist in `Core.lua` fest verdrahtet |
| E11 | Reduzierte Bewegung | aus | Schaltet Spin, Bounce und Übergänge gemeinsam ab |
| E12 | Auto-Ausblenden getrennt (Sieg / verloren / alle gepasst) | 12 / 5 / 3 s | Eigene Siege will man sehen, fremde nicht |
| E13 | Deathroll-Mindestgrenze | 100 | Heute fest 20 (`RollEngine.lua:608`), fördert B13 |
| E14 | Custom-Zeitfenster | 20 s | Im Raid sind 20 s knapp (`RollEngine.lua:565`) |
| E15 | Badge-Inhalt (Siege / Siege+Würfe / Prozente) | Siege+Würfe | Siehe D6 |
| E16 | Offene Welt protokollieren | aus | Behebt den Füllmüll aus B15 |
| E17 | Entzaubern-Button anzeigen | automatisch | Nur, wenn verfügbar. Spart Breite auf 280-px-Karten |
| E18 | Aufbewahrung nach Alter / seltene Items behalten | aus | `PruneHistory` kennt nur Anzahl. Epische Siege sollten nicht still verschwinden |

---

## F. QoL – kleine Dinge, große Wirkung

| ID | Vorschlag | Andockpunkt | Aufwand |
|---|---|---|---|
| F1 | **Tastenbelegung** für Bedarf/Gier/Passen auf der *obersten* offenen Karte, mit Markierung der Zielkarte. Ein Tastendruck = ein Wurf | neue `Bindings.xml`, `CastLootRoll` | M |
| F2 | **„Rest passen“**: ein Klick passt auf alle *gerade sichtbaren* offenen Würfe, vorher Liste im Tooltip. Mehrere `RollOnLoot`-Aufrufe pro Klick: API prüfen | `RollStageUI`, `RollOnLoot(id, 0)` | S |
| F3 | **Pass-Vorschläge statt Auto-Pass**: Regeln (grau/weiß, nicht tragbar, schon vorhanden) markieren die Karte und wählen Passen vor. Der Klick bleibt beim Spieler | `OnStartLootRoll`, `ItemRules.lua` | M |
| F4 | **Bedarf-Sicherung**: bei BoP und Bedarf zweiter Klick, wenn Auto-Confirm aktiv ist | `CreateRollActionButton` | S |
| F5 | **Item-Vergleich** bei gedrückter Shift-Taste auch auf der Karte (`GameTooltip_ShowCompareItem`, in beiden Clients vorhanden) | `iconBtn` `OnEnter` | S |
| F6 | **Gesamte Titelzeile klickbar**: Shift = Chat-Link, Strg = Anprobe. Heute nur das 38-px-Icon | `CreateCard` | S |
| F7 | **Ergebnis verlinken**: Shift-Klick auf fertige Karte fügt „[Item] → Mira, Bedarf 84“ in die Chatzeile ein, ohne zu senden | `RollStageUI` | S |
| F8 | **Letzte Karte zurückholen**: `/fr last` oder Rechtsklick auf den Anker | `recentItemSessions` existiert schon | S |
| F9 | **Rückgängig beim Löschen**: gelöschte Historie bis zum Logout behalten, „Rückgängig“ für 30 s | `History:ClearHistory` | S |
| F10 | **Einzelne Einträge löschen und anheften** per Rechtsklick | `HistoryUI` | S |
| F11 | **Spieler-Tooltip** in Teilnehmerzeilen: Siege, Würfe, Rivalenstand | `card.lines` als Buttons | M |
| F12 | **`/fr status`**: aktiver Modus, unterdrückte Frames, offene Würfe, erkannte Loot-Addons. Ersetzt Rätselraten bei Bugmeldungen | `HandleSlashCommand` | S |
| F13 | **Bühne per Alt-Ziehen bewegen**, ohne vorher zu entsperren | Anker und Karten-`OnDragStart` | S |
| F14 | **Blinkendes Taskleistensymbol** bei offenem Wurf, wenn das Spiel im Hintergrund ist (`FlashClientIcon`, API prüfen) | `OnStartLootRoll` | S |
| F15 | **Fehlende Befehle in der Hilfe**: `hist`, `log`, `partyreset`, `testdr` sowie die Aliase `/froll`, `/rolls` | `Locales.lua`, `HandleSlashCommand` | S |

---

## G. Technische Schulden und Testbarkeit

**G1 – Headless-Verhaltenstests** · M · **zuerst umsetzen**

Für diesen Bericht bereits erprobt, außerhalb des Repos: `fengari` (Lua-VM in JavaScript) führt alle neun Addon-Dateien in TOC-Reihenfolge aus. Darunter liegt ein Mock von rund 80 Zeilen: generische Frames per Metatable, Event-Verteiler, steuerbare Uhr, `C_Timer`.

Vorschlag für `web/tests/`:
- `fixtures/globalstrings.{forever,era}.{enUS,deDE}.json`: nur die etwa 50 Loot- und Roll-Strings.
- `helpers/wow-env.mjs`: Mock mit `fire(event, …)`, `advance(sek)` und Client-Schalter Forever/Era.
- `forever-roll.behavior.test.mjs`: fährt die Matrix **2 Clients × 2 Sprachen**.

Erste Testfälle, alle heute rot:

| Test | Deckt ab |
|---|---|
| Jede Loot-Meldung ergibt erwarteten Spieler, Typ, Wurf und Gewinner | B1–B4 |
| Nach jedem Event hat jeder offene Wurf **genau ein** klickbares Frame | B5, B6, B8 |
| Wurf-Burst lässt die eigene Animation zu Ende laufen | B12 |
| Episches Direktloot wird gespeichert | B10 |
| 100 bei `/roll 100` startet keinen Deathroll | B13 |
| Geisterlauf bleibt ein Run | B15 |
| Historie zeigt nach `Toggle()` Zeilen | B21 |
| Simulator verändert `GetStats()` nicht | B23 |

Einschränkungen: `fengari` ist Lua 5.3, WoW nutzt 5.1. Unterschiede bei `string.format("%d", 1.5)`, `unpack` und `math.atan2` beachten. Es wäre die erste Dev-Dependency des Repos. Optik, Taint und echtes Event-Timing bleiben Handarbeit im Client. Die bisherigen Regex-Tests prüfen nur, ob Text im Quellcode steht. Sie sollten schrittweise ersetzt werden.

**G2 – `LootSource`-Adapter** · L · ermöglicht C1, C2, C10, D2
- Schnittstelle: `OnRollUpdate(rollKey, {item, rolls[], winner, allPassed})`.
- Forever: `LOOT_HISTORY_UPDATE_DROP` → `C_LootHistory.GetSortedInfoForDrop`. Liefert GUID, Klasse, `isSelf`, Wurf, `isWinner`, `isTied` und `allPassed`.
- Era: `LOOT_HISTORY_ROLL_CHANGED` / `_COMPLETE` → `GetItem` / `GetPlayerInfo`.
- Chat bleibt Fallback und Quelle für Direktloot.
- API prüfen: Abdeckung von Trash-Drops und Zuordnung rollID ↔ `encounterID`/`lootListKey`. FlareUIs Loot-Modul arbeitet auf Forever mit derselben API, der Weg trägt also grundsätzlich.

**G3 – `RollFrameGuard`** · M · ermöglicht E2, E3 sicher
- Ein Modul entscheidet pro rollID zwischen Karte, Kompaktzeile und Blizzard-Frame und protokolliert das für F12.
- Auf Forever Blizzard-Frames nicht direkt verstecken: `GroupLootContainer` führt eine eigene Liste (`rollFrames`) und eine Warteschlange ab dem fünften Wurf. Ein direktes `Hide()` lässt beides inkonsistent zurück. Optionen: `GroupLootContainer_RemoveFrame` nutzen oder Frames unsichtbar und klickdurchlässig schalten. Taint im Kampf prüfen.

**G4 – Kompatibilitätsschicht `Compat.lua`** · S
- `GetItemInfo`, `GetItemQualityColor`, `SafeRead` und Klassenabfrage an einer Stelle. Als Funktionen, nicht als `X and X()`, damit B10 nicht wiederkommt.
- Ein Regex-Test kann das Muster `local a, b = F and F(` künftig verbieten.

**G5 – Schema v2 mit Migration** · M
- `schemaVersion` endlich auswerten. Migration: Pronomen-Gewinner („Euch“, „You“, „Ihr“) dem passenden Teilnehmer zuordnen, leere Runs löschen, `sim_*` entfernen.
- Neue Felder: `charGUID` pro Run, `inferred` pro Eintrag. Heute erkennt die accountweite Statistik nur den eingeloggten Charakter, Siege der Twinks fallen weg (`History.lua:340`).
- Vorher Kopie unter `ForeverRollDB.backupV1` anlegen und nach einigen Logins löschen. Uneindeutige Fälle unverändert lassen.

**G6 – UI und Logik trennen** · M
- `PopulateCard` hat rund 250 Zeilen und mischt Daten, Layout und Animation. Aufteilen in `BuildCardModel(session)` (reine Daten, testbar), `LayoutCard` und `AnimateCard`. Voraussetzung für D1 und D2.
- `SettleItemSession` zuerst das Karten-Update, dann Historie und Badges (B27).

**G7 – Öffentliche Preis-Schnittstelle im Schwesteraddon** · S
- `ForeverAHProfit_GetPrice(itemID)` statt Zugriff auf die fremde Datenbank, TOC um `16001` ergänzen. Voraussetzung für ein stabiles C13.

---

## H. Priorisierte Roadmap

Impact 1–5. Innerhalb jeder Stufe nach Impact/Aufwand sortiert.

| Stufe | ID | Vorschlag | Impact | Aufwand |
|---|---|---|---|---|
| **Quick Win** | B5 + B6 | Doppelte Frames auf Forever und X-Falle **gemeinsam** beheben | 5 | S |
| Quick Win | B2 | SELF-Muster zuerst prüfen | 5 | S |
| Quick Win | B1 | `lootHistory`-Präfix bei Auswahl und „Alle passen“ | 5 | S |
| Quick Win | B10 | Direktloot: `and`-Falle beseitigen | 5 | S |
| Quick Win | B12 | Laufende Animation nicht abbrechen | 5 | S |
| Quick Win | B21 | Historie: `Show` vor `Refresh` | 5 | S |
| Quick Win | B13 | Deathroll-Kapern verhindern | 4 | S |
| Quick Win | B26 | Raidwarnung bei jeder 1 entfernen | 4 | S |
| Quick Win | B9 | Reflow-Pause und Klicksperre | 4 | S |
| Quick Win | B23 | Simulator aus der Historie halten | 3 | S |
| Quick Win | B20 | Sieg-Karte immer zeigen | 3 | S |
| Quick Win | B14 | Abgebrochene Deathrolls beenden | 3 | S |
| Quick Win | B3, B4 | Off-Spec, Musterreihenfolge, `inferred` | 3 | S |
| Quick Win | B22, B24 | Kampf-Ausblenden, BoP-Popup | 3 | S |
| Quick Win | B11, B18, B25 | Zähler und Boss-Zuordnung korrigieren | 3 | S |
| Quick Win | G4 | `Compat.lua` | 3 | S |
| Quick Win | E9 | Sounds nur für eigene Würfe | 3 | S |
| Quick Win | F12 | `/fr status` | 3 | S |
| Quick Win | B28, F15 | Texte, Hilfe, toter Code | 2 | S |
| **v1.1** | G1 | Headless-Verhaltenstests (parallel zu den Quick Wins beginnen) | 5 | M |
| v1.1 | C2 | Déjà-vu-Zeile | 4 | S |
| v1.1 | C1 | Glücksindex | 4 | S |
| v1.1 | C13, G7 | AH-Wert auf der Karte | 4 | S |
| v1.1 | F2 | „Rest passen“ | 4 | S |
| v1.1 | F5, F6 | Vergleich und klickbare Titelzeile | 4 | S |
| v1.1 | D9 | Neue Sound-Logik | 4 | S |
| v1.1 | B7 | Stapel-Überlauf, Kompaktzeilen | 5 | M |
| v1.1 | B15, B16, E16 | Saubere Run-Trennung | 5 | M |
| v1.1 | G3 | `RollFrameGuard` | 5 | M |
| v1.1 | D2 | Würfel-Reveal mit `MAIN_SPEC_NEED_ROLL` | 5 | M |
| v1.1 | B8 | Offene Würfe nach `/reload` | 3 | S |
| v1.1 | B19 | Eindeutige Spielerschlüssel | 3 | S |
| v1.1 | B27 | Secret-Value-Schutz | 3 | S |
| v1.1 | B29 | FlareUI-Erkennung | 3 | S |
| v1.1 | D6, E15 | Kompakte Badges | 3 | S |
| v1.1 | D8 | Minimap-Button | 3 | S |
| v1.1 | D3, E11 | Übergänge und reduzierte Bewegung | 3 | S |
| v1.1 | F4, F7, F8, F13 | Bedarf-Sicherung, Ergebnis-Link, letzte Karte, Alt-Ziehen | 3 | S |
| v1.1 | E12, E13, E14, E17 | Zeiten, Deathroll-Grenze, Entzaubern-Button | 3 | S |
| v1.1 | G6 | `PopulateCard` aufteilen (vor D1 und D2) | 4 | M |
| v1.1 | D1 | Neues Karten-Layout | 4 | M |
| v1.1 | G5 | Schema v2 mit Migration | 4 | M |
| v1.1 | D10 | Skalieren ohne Wandern | 2 | S |
| v1.1 | E10, F14 | Tonkanal, Taskleisten-Hinweis | 2 | S |
| **v1.2** | C7 | Rivalen und Serien | 4 | S |
| v1.2 | C5 | Deathroll-Duell mit „Dein Zug“ | 5 | M |
| v1.2 | C14 | Wunschliste | 4 | M |
| v1.2 | C4 | Run-Recap | 4 | M |
| v1.2 | E2, E3 | Verhalten je Kontext und Qualität | 4 | M |
| v1.2 | F1 | Tastenbelegung | 4 | M |
| v1.2 | D4 | History-UI | 4 | M |
| v1.2 | D5 | Grafische Statistik | 3 | M |
| v1.2 | D7 | Config mit Live-Vorschau | 3 | M |
| v1.2 | C9a | Stechen bei Gleichstand | 3 | S |
| v1.2 | C17a | Textexport | 3 | S |
| v1.2 | E5, E7, E8 | Schriftgröße, Farbenblind-Modus, Sound-Auswahl | 3 | S |
| v1.2 | F9, F10, E18 | Rückgängig, Anheften, Aufbewahrung | 3 | S |
| v1.2 | C15 | Upgrade-Vergleich | 3 | M |
| v1.2 | C6 | Schuldenbuch | 3 | M |
| v1.2 | F3, C3 | Pass-Vorschläge und Bedarfs-Hinweis (gemeinsame `ItemRules.lua`) | 3 | M |
| v1.2 | E1 | Profile | 3 | M |
| v1.2 | F11, C19 | Spieler-Tooltip und Mitspieler-Notiz | 2 | M |
| v1.2 | E4, E6 | Schriftart, eigene Farben | 2 | S |
| v1.2 | G2, B17 | `LootSource`-Adapter, eindeutige Drop-Zuordnung | 5 | L |
| **Visionär** | C10 | Raid-Roll-Modus | 4 | M |
| Visionär | C18 | Persönliche Drop-Tabelle | 3 | M |
| Visionär | C17b | Web-Dashboard in `/web` | 3 | M |
| Visionär | C8 | Achievements | 3 | M |
| Visionär | C16 | Gruppen-Sync (erst Lockdown prüfen) | 4 | L |
| Visionär | C11 | Plündermeister-Hilfe | 3 | L |
| Visionär | C12 | Soft-Reserve-Import | 3 | L |
| Visionär | C9b | Deathroll-Turnier | 2 | L |

**Empfohlene Reihenfolge der ersten Schritte**
1. B5 + B6 als ein Fix, danach auf Forever mit echtem Gruppenloot prüfen.
2. G1-Grundgerüst mit den Parser-Tests, dann B1–B4 und B10 dagegen beheben.
3. B12 und D2: erst ab hier wirkt das Addon so, wie der Name verspricht.

**Im Spiel zu klären, bevor daran gebaut wird**
- Deckt `C_LootHistory` auf Forever auch Trash-Würfe ab? (G2)
- Greift der Chat-Messaging-Lockdown in Forever-Instanzen? (B27, C16)
- Vergibt Forever Transmog-Würfe? (B28)
- Kommt `MAIN_SPEC_NEED_ROLL` bei jedem Bedarfswurf? (D2)
