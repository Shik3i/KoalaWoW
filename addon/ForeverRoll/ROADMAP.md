# ForeverRoll – Roadmap

Offene Features aus dem zweiten Audit. Q1–Q9 sind umgesetzt, aus Phase 1 auch M2, M6 und M8.

Regeln wie bisher:
- Kein Auto-Würfeln.
- Chat nur per Klick über `GroupChat:Send`.
- Daten nur lokal, kein Gruppen-Sync.

Aufwand: S bis ca. 1 Tag, M 2–4 Tage, L über 1 Woche.

## Als Nächstes (mittel)

- [ ] **M1 Set-Fortschritt auf der Karte** (M): „Teil 3/8 von Set X – du hast 2“. Verwendet `setID` aus `GetItemInfo` (Rückgabe 16). *Im Spiel prüfen, ob beide Clients es füllen.*
- [x] **M2 Alt-Übersicht** *(erledigt: Statistik → „Charaktere vergleichen“)* (M): alle eigenen Charaktere nebeneinander mit Würfen, Gewinnen, Glück und letzten Runs. Die Daten liegen schon vor (`run.char`).
- [ ] **M3 Statistik je Raid-ID und Woche** (M): Grundlage ist `GetSavedInstanceInfo`. Der Wochenvergleich beginnt am Reset-Tag. *Instanz-IDs und Reset-Zeiten auf Forever im Spiel prüfen.*
- [ ] **M4 Handelsfenster-Erinnerung für gebundene Beute** (M):
  - Liest `BIND_TRADE_TIME_REMAINING` aus dem Tooltip und zeigt beim Handel mit der Person den Hinweis „Noch 1:42 h handelbar“.
  - Ins Fenster legt der Spieler selbst, das Addon legt nie etwas hinein.
  - *Im Spiel prüfen, ob der Client gebundene Beute überhaupt handeln lässt.*
- [ ] **M5 Upgrade für wen?** (M–L): zeigt Gruppenmitglieder, für die ein Item ein Upgrade wäre.
  - Liest deren Ausrüstung per `NotifyInspect`, mit Warteschlange und Drosselung, nur außerhalb des Kampfs.
  - Standardmäßig aus, Anzeige nur lokal.
- [x] **M6 Aussehen-Presets und LibSharedMedia** *(erledigt: Vorlagen auf „Aussehen“, Kartentextur, Sounds je Ereignis)* (M): fertige Kombinationen „Klassisch“, „Kompakt“, „Minimal“ und „Bunt“. Dazu Texturen und Sounds aus LibSharedMedia, wenn es geladen ist.
- [ ] **M7 Personen-Ansicht im Web-Cockpit** (M): die Auswertung aus `People.lua` in `web/js` nachbauen. Getestet wird mit denselben Daten wie beim Dry-Run (`web_dry`).
- [x] **M8 Deathroll-Saisons** *(erledigt: Saison-Knopf in der Statistik, Monatsbilanz auf der Deathroll-Karte)* (S–M): Bilanz und Bestenliste je Monat, daneben „Allzeit“.
- [ ] **M9 Daten-Archiv** (M):
  - Alte Runs werden zu Monatszusammenfassungen verdichtet.
  - Vorher wird ein Export angeboten, das Verdichten braucht zwei Klicks.
  - Gegenprobe mit den Zahlen des Dry-Runs.

## Später (groß)

- [ ] **V1 Lokale Punkte-Light** (DKP-Ersatz für Gildenleiter, L)
- [ ] **V2 Run-Planer:** „Wo lohnt sich der nächste Run?“ (M, baut auf Q5 auf)
- [ ] **V3 BiS-Listen-Import** in die Wunschliste (L)

## Offene Prüfungen im Spiel

- Edit Mode und `/fr move`.
- Das Badge mit FlareUI und `/fr owner`.
- Der Raid-Tooltip.
- Würfel-Skins, Animationen und Sounds.
- Die Breite der Reiter im Personen-Reiter, die Filter für Gilde und Freunde.
- Das Optionsfenster: Textbreiten, Scrollen, der Eintrag im Spielmenü, Taint.
- Die Plündermeister-Vergabe.
- Paket 8: Wirken die Vorlagen? Gibt es LibSharedMedia-Texturen und -Sounds? Ist die Alt-Ansicht lesbar?
- Paket 7:
  - Erkennt Q1 die ElvUI-Einstellung `lootRoll`?
  - Wie sieht die Tour aus?
  - Erscheint die Datenleiste in Titan Panel oder ElvUI?
  - Erkennt Q4 „Bereits bekannt“ auf Era über den Scan-Tooltip?
  - Funktioniert die Sprachausgabe (Q9) auf beiden Clients?
