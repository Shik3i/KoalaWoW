# ForeverRoll – Feature-Audit 2 (Stand nach Paket 6c)

Grundlage: der Code auf `feat/foreverroll-roadmap` nach den Paketen 6a–6d und 6c. Alle Punkte aus dem ersten Report (`ForeverRoll-Feature-Report.md`) sind umgesetzt. Ausnahme ist C16 (Gruppen-Sync), den du gestrichen hast. Dieser Audit sammelt, was **darüber hinaus** sinnvoll wäre.

Aufwand: **S** bis ca. 1 Tag, **M** 2–4 Tage, **L** über 1 Woche. Impact 1–5.

Für alle Vorschläge gilt weiter:
- Keine Automatisierung ohne Klick.
- Blizzard-Rollframes nie verstecken.
- Chat nur über `GroupChat:Send`.
- Daten nur lokal, kein Sync.

---

## A. Zuerst: im Spiel prüfen

Folgendes kann der Mock nicht zeigen. Vor neuen Features lohnt ein kurzer Testabend:

1. **Edit Mode und Verschieben:** Zeigt Edit Mode die Bühnenleiste? Ist sie außerhalb davon weg? Funktioniert `/fr move` mit Fertig-Knopf und ESC?
2. **FlareUI:** Wird das eigene Bilanz-Badge am Spielerrahmen gefunden? Bringt `/fr owner forever` die Karten zurück?
3. **Raid-Tooltip:** Zeigt er auf Forever und Era den Sitzungszähler, nur bei Gruppenmitgliedern?
4. **Aussehen:** Wie wirken Würfel-Skins, Roll- und Gewinn-Animationen und Konfetti? Stimmen die Sounds (Münze, Boss, Legendär)?
5. **Personen-Reiter:**
   - Passen die sieben Reiter in die Breite?
   - Welches Namensformat liefern Gilde und Freunde auf Forever?
   - Treffen die Filter „Gilde“ und „Freunde“ die richtigen Leute?
6. **Optionsfenster:**
   - Werden Texte bei 80–140 % Schrift abgeschnitten? Laufen Scrollbar und Mausrad sauber?
   - Erscheint der Eintrag „ForeverRoll“ im Spielmenü?
   - Taint im oder nach dem Kampf?
   - Bleibt die Fensterposition nach `/reload` erhalten?
7. **Plündermeister:** Wie lauten die Kandidatennamen und die Fehlermeldungen? Ist die Vergabe im echten Raid sicher?

---

## B. Quick Wins

**Q1 – Konflikt-Zentrale für Loot-Addons** · S · Impact 5
- **Nutzen:** Dein FlareUI-Fall verallgemeinert. Ganz oben auf „Allgemein“ eine Zeile je erkanntem Addon (FlareUI, ElvUI-Lootroll, XLoot, LootAlert) mit „Zeigt die Würfe: FlareUI · [Zu ForeverRoll wechseln]“. Auch in `/fr status`.
- **Umsetzung:**
  - `C_AddOns.IsAddOnLoaded` beziehungsweise `IsAddOnLoaded` aus `Compat.lua`.
  - Je Addon eine Erkennungsregel in `Integration.lua`. FlareUI hat schon eine.
  - Der Wechsel-Knopf nutzt denselben Pfad wie `/fr owner`.
- **Risiko:** Fremde Addons ändern Namen und Optionen. Nur anzeigen und auf deren Optionen verweisen, dort nie etwas umschalten.

**Q2 – Erste-Schritte-Tour** · S · Impact 4
- **Nutzen:** Drei Karten beim ersten Start:
  1. „Hier erscheinen Würfe – verschieben im Edit Mode oder mit `/fr move`“.
  2. „Wer zeigt die Würfe?“
  3. „Optionen: `/fr` oder Spielmenü“.

  Spart genau die Fragen, die du dir gestellt hast.
- **Umsetzung:** Flag `tourDone` in `DEFAULT_CONFIG`. Die Bühne zeigt Test-Karten mit eigenem Text. Wiederholbar über „Allgemein“.
- **Risiko:** Gering. Erscheint nie im Kampf, nie in einer Instanz.

**Q3 – Datenleiste (LibDataBroker)** · S · Impact 4
- **Nutzen:** Sitzungsbilanz und Glück als Text in Titan Panel, ElvUI-Datatext oder Bazooka. Klick öffnet die Historie, Rechtsklick die Optionen. Ergänzt das Badge am Spielerrahmen für Leute mit eigenem UI.
- **Umsetzung:** Nur aktiv, wenn `LibStub("LibDataBroker-1.1", true)` existiert. Keine eingebettete Bibliothek nötig: ohne LDB fällt das Feature einfach weg.
- **Risiko:** Gering.

**Q4 – „Rezept/Spielzeug bekannt“ als Pass-Hinweis** · S · Impact 3
- **Nutzen:** Die Karte zeigt „Bereits bekannt“ bei Rezepten, Haustieren und Reittieren, die du schon hast. Ein häufiger Fehlwurf weniger.
- **Umsetzung:**
  - Tooltip-Scan auf `ITEM_SPELL_KNOWN` über `C_TooltipInfo`, wo vorhanden, sonst über einen versteckten Scan-Tooltip.
  - Läuft in `ItemRules.lua` neben den bestehenden Pass-Hinweisen.
- **Risiko:** Bei Secret Values im Tooltip nur `SafeRead`. Ergebnis je itemID zwischenspeichern.

**Q5 – Fundort an der Wunschliste** · S · Impact 4
- **Nutzen:** Im Wunsch-Reiter steht neben jedem Item: „Droppt bei Boss X in Y – du hast ihn 3× gesehen, 0× bekommen“. Verknüpft Wunschliste und Drop-Tabelle.
- **Umsetzung:** Index `itemID → {instance, boss}` aus den `Drops`-Daten, der schon gebaut wird.
- **Risiko:** Nur eigene Beobachtung. Ohne Eintrag „noch nicht gesehen“.

**Q6 – Streamer-Modus** · S · Impact 3
- **Nutzen:** Fremde Namen auf Karten, Badges und in der Historie werden zu „Spieler 1“, „Spieler 2“. Gut für Screenshots und Streams. Der Export hat das schon, die Anzeige noch nicht.
- **Umsetzung:**
  - Eine zentrale Funktion `Addon:DisplayName(name)` an allen Anzeigestellen.
  - Die Zuordnung wird pro Sitzung festgelegt und nicht gespeichert.
- **Risiko:** Viele Anzeigestellen. Ein Test listet alle `SetText`-Pfade mit Namen.

**Q7 – Gold-Aufteilung für Gold-Runs** · S · Impact 3
- **Nutzen:** „Run-Gold 412 g ÷ 5 = 82 g 40 s je Person“. Der Knopf „Im Gruppenchat posten“ postet das, ein Klick.
- **Umsetzung:** Geldänderung über `PLAYER_MONEY` je Run summieren, Anzeige im Recap. Das Schuldenbuch kann daraus offene Posten anlegen.
- **Risiko:** Geld aus Handel und Händlern herausrechnen oder klar als „Geldänderung im Run“ benennen.

**Q8 – Einstellungen teilen** · S · Impact 3
- **Nutzen:** Aussehen und Optionen als Text exportieren und einfügen, etwa um einem Freund dein Theme zu geben.
- **Umsetzung:**
  - Serialisierung nur der `DEFAULT_CONFIG`-Schlüssel, mit Version und Prüfsumme.
  - Der Import zeigt vorher, was sich ändert.
  - Liegt auf der Seite „Historie & Daten“ beim Profil.
- **Risiko:** Unbekannte Schlüssel und falsche Typen verwerfen. Positionen nicht übernehmen.

**Q9 – Sprachausgabe für eigene Gewinne** · S · Impact 2
- **Nutzen:** „Gewonnen: Grausamer Widerhaken“ per Text-to-Speech. Für Leute, die beim Loot gerade wegschauen.
- **Umsetzung:** `C_VoiceChat.SpeakText`, falls auf beiden Clients vorhanden (API prüfen). Standard aus, nur eigene Gewinne.
- **Risiko:** Stimme und Lautstärke hängen am Spiel. Dauerfeuer bei Massenloot drosseln.

---

## C. Mittelgroße Features

**M1 – Set-Fortschritt auf der Karte** · M · Impact 4
- **Nutzen:** „Teil 3/8 von Set X – du hast 2“. Hilft beim Bedarf-Entscheid.
- **Umsetzung:**
  - `setID` aus `GetItemInfo`/`C_Item.GetItemInfo` (Rückgabe 16).
  - Eigene Teile aus angelegter Ausrüstung und Taschen zählen, je setID zwischenspeichern.
  - Auf Forever liefert `GetItemInfo` nichts global, daher über `Compat.lua`.
- **Risiko:** API prüfen, ob `setID` auf beiden Clients befüllt ist.

**M2 – Alt-Übersicht** · M · Impact 4
- **Nutzen:** Alle eigenen Charaktere nebeneinander: Würfe, Gewinne, Glück, letzte Runs. Die Daten liegen kontoweit schon vor.
- **Umsetzung:** Neuer Bereich im Statistik-Reiter, Gruppierung über den Charakterschlüssel.
- **Risiko:** Gering. Nur eigene Charaktere anzeigen.

**M3 – Statistik je Raid-ID/Woche** · M · Impact 3
- **Nutzen:** „Diese ID: 3 Bosse, 2 Items, Glück +12 %“, dazu ein Wochenvergleich.
- **Umsetzung:**
  - `GetSavedInstanceInfo` beim Betreten speichern.
  - Runs mit derselben ID zusammenfassen.
  - Die Woche läuft ab dem Reset-Tag des Clients.
- **Risiko:** Forever-Instanz-IDs und Reset-Zeiten im Spiel prüfen.

**M4 – Handelsfenster-Erinnerung für gebundene Beute** · M · Impact 4
- **Nutzen:** „Noch 1:42 h handelbar – an Mira geben?“ Gedacht für Items, die du gewonnen hast, aber jemand anderem gönnen willst.
- **Umsetzung:**
  - Tooltip-Text `BIND_TRADE_TIME_REMAINING` lesen.
  - Beim Öffnen des Handelsfensters mit dieser Person zeigt ein Hinweis auf das Item. Ins Fenster legen musst du es selbst, per Klick.
- **Risiko:** Ob der Client gebundenen Loot handeln lässt: API prüfen. Nie selbst Items ins Handelsfenster legen.

**M5 – Upgrade für wen? (Inspect-basiert)** · M–L · Impact 3
- **Nutzen:** Auf der Karte „Upgrade für: Mira (+9), Torben (+3)“ für Gruppenmitglieder, deren Ausrüstung du inspiziert hast.
- **Umsetzung:**
  - `NotifyInspect` mit Warteschlange und Drosselung.
  - Nur außerhalb des Kampfs und nur, wenn die Person in Reichweite ist.
  - Ergebnisse je GUID für die Sitzung zwischenspeichern.
- **Risiko:**
  - Inspect ist gedrosselt und stört andere Addons, die ebenfalls inspizieren.
  - Kann Streit anheizen, deshalb Standard aus und nur lokal.

**M6 – Aussehen-Presets und LibSharedMedia** · M · Impact 4
- **Nutzen:**
  - Ein Klick auf „Klassisch“, „Kompakt“, „Minimal“ oder „Bunt“ setzt Theme, Rahmen, Skin, Animation und Schrift zusammen.
  - Dazu Statusbar- und Rahmen-Texturen und eigene Sounds aus LibSharedMedia.
- **Umsetzung:**
  - Presets sind Tabellen über bestehende Schlüssel.
  - LSM-Listen kommen in die vorhandenen Auswahlmenüs, nur wenn LSM geladen ist.
- **Risiko:** Fehlende Medien eines deinstallierten Addons fallen auf den Standard zurück.

**M7 – Personen-Ansicht im Web-Cockpit** · M · Impact 3
- **Nutzen:** Dieselbe Sortierung nach Personen wie im Addon, aber groß. Dazu Filter und Verläufe: „mit wem am meisten gewürfelt“ und „Glück gegen wen“.
- **Umsetzung:** `web/js` hat den Parser schon. Die Auswertung aus `People.lua` wird in JS gespiegelt und mit denselben Testdaten wie `web_dry` geprüft.
- **Risiko:** Gilde und Freunde fehlen im Web, weil sie nie gespeichert werden. Bleibt bewusst so.

**M8 – Deathroll-Saisons** · S–M · Impact 3
- **Nutzen:** Rivalen-Bilanz und Bestenliste je Saison, etwa pro Monat, mit „Allzeit“ daneben. Hält den Wettkampf frisch.
- **Umsetzung:** Ein Saisonstempel an jedem Deathroll-Eintrag. Die Auswertung filtert danach, alte Daten bleiben.
- **Risiko:** Gering.

**M9 – Daten-Archiv für große SavedVariables** · M · Impact 3
- **Nutzen:** Alte Runs werden zu Monatszusammenfassungen verdichtet. Statistik und Glück bleiben, Ladezeit und Dateigröße sinken.
- **Umsetzung:**
  - Ein Archiv-Schritt in `History:PruneHistory`.
  - Die Statistik liest Rohdaten und Archiv.
  - `/fr status` zeigt die geschätzte Größe.
- **Risiko:** Verdichtung ist endgültig. Deshalb vorher Export anbieten, zwei Klicks, Test gegen die Dry-Run-Zahlen.

---

## D. Visionär

**V1 – Lokale Punkte-Light (DKP/EPGP-Ersatz)** · L · Impact 3
- **Nutzen:** Ein Gildenleiter führt Punkte je Spieler. Die Raid-Roll-Karte zeigt Punkte neben dem Wurf, die Vergabeliste bucht ab.
- **Risiko:**
  - Ohne Sync gilt nur die Kopie des Leiters. Export und Import nur als Text.
  - Klar als Hilfsmittel des Leiters kennzeichnen.

**V2 – Run-Planer** · M · Impact 3
- **Nutzen:** „Wo lohnt sich der nächste Run?“ Instanzen sortiert nach offenen Wunschlisten-Items und eigener Drop-Beobachtung.
- **Risiko:** Nur eigene Beobachtung, keine Droprate. Braucht Q5.

**V3 – BiS-Listen-Import** · L · Impact 3
- **Nutzen:** Eine Liste aus einem Guide einfügen, daraus wird die Wunschliste mit Prioritäten.
- **Risiko:** Formate wechseln, Datenpflege liegt beim Nutzer. Parser mit klarer Fehlermeldung je Zeile, wie beim Soft-Res-Import.

---

## E. Bewusst nicht

- **Gruppen-Sync:** von dir gestrichen. Alles oben funktioniert ohne.
- **Auto-Pass oder Auto-Need nach Regeln:** Würfe nur per Klick (ToS).
- **Einsätze oder Hausanteil bei Deathroll:** Das Schuldenbuch bleibt reine Notiz unter Freunden.
- **Spieler-Bewertungen oder „Ninja-Listen“ zum Teilen:** Notizen bleiben lokal.

---

## F. Empfohlene Reihenfolge

| Schritt | IDs | Warum zuerst |
|---|---|---|
| 1 | Spieltest aus A | Die Pakete 6a–6c sind nur im Mock geprüft |
| 2 | Q1, Q2 | Beantworten genau die Bedienfragen, die zu 6a/6c geführt haben |
| 3 | Q3, Q5, Q4 | Viel Nutzen, kleines Risiko, auf vorhandenen Daten |
| 4 | M6, Q8 | Customization abrunden: Presets und Teilen |
| 5 | M2, M1, M8 | Statistik-Ausbau ohne neue Spiel-APIs (M1: API prüfen) |
| 6 | Q6, Q7, Q9 | Kleine Extras |
| 7 | M3, M4, M9, M7 | Brauchen jeweils eine Prüfung im Spiel oder Web-Arbeit |
| 8 | M5, V1–V3 | Größer, mit sozialem Risiko oder Datenpflege |
