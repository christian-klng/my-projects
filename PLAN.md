# My Projects – Plan

## 1. Entscheidungen

| Thema | Entscheidung |
|---|---|
| App | Native macOS-App in Swift 6 und SwiftUI, ab macOS 26 |
| Lokale Daten | SQLite auf dem Mac (GRDB); die App liest und schreibt immer zuerst hier |
| Datenbank | PostgreSQL, direkt aus der App (PostgresNIO), lokal oder auf einem Server |
| Offline | Alles ohne Internet bearbeitbar, automatischer Abgleich bei Verbindung |
| Verteilung | Öffentliches Repo `christian-klng/my-projects`, DMG über GitHub Releases |
| Signatur | Zuerst ad hoc, Notarisierung vorbereitet und später über Secrets aktivierbar |
| UI-Sprache | Englisch, möglichst nur Symbole; Tooltips und VoiceOver-Labels erklären sie |

**Voraussetzung: Xcode** (installiert). Die Command Line Tools allein reichen nicht, weil ihnen das
Plugin für SwiftUI-Makros fehlt.

## 2. Oberfläche

### Hauptseite
- Raster aus Bereichen; die Spaltenzahl folgt der Fensterbreite. Reihenfolge per Drag and Drop.
- Toolbar nur mit Symbolen: Bereich hinzufügen, Sync-Status (synchron, läuft, offline, Fehler).
  Ein Klick darauf gleicht sofort ab. Einstellungen über `⌘,`.
- Hell/Dunkel folgt dem System und lässt sich in den Einstellungen fest wählen.
- Primärfarbe Schwarz, im Dunkelmodus Weiß. Farbe kommt nur aus den Bereichen.

### Ein Bereich in drei Stufen
| Stufe | Wann | Inhalt |
|---|---|---|
| Groß | viel Platz | Kopf, GitHub-Zeile, bis zu 4 Listen mit allen Einträgen, Pflanze |
| Mittel | normal | Kopf, GitHub-Kurzinfo, Listen mit den obersten Einträgen und „+n“, Pflanze |
| Kompakt | wenig Platz | Logo, Titel, Pflanze, Zahl offener und dringender To-dos |

Die Stufe ergibt sich aus Fenstergröße und Anzahl der Bereiche. Ein Klick auf einen kompakten
Bereich öffnet ihn groß.

### Bearbeiten
- **Titel und Listennamen:** direkt anklicken und tippen.
- **To-do:** Kreis zum Abschließen, Emoji per macOS-Emoji-Auswahl, Dringend-Markierung, Löschen
  im Kontextmenü. Drag and Drop innerhalb und zwischen Listen, auch zwischen Bereichen.
- **Reihenfolge:** wie von dir sortiert. „Dringend“ hebt hervor, verschiebt aber nichts.
  Abgeschlossene To-dos wandern ans Ende und sind einklappbar.
- **Bereich:** Farbe aus den Apple-Systemfarben, Logo als SF Symbol oder eigenes Bild.

## 3. Pflanze

Zwölf Wachstumsstufen, als Vektorgrafik in SwiftUI gezeichnet und animiert.
Gezählt wird pro Kalenderwoche (Montag bis Sonntag):

| Erledigt in der Woche | Wirkung |
|---|---|
| 0 | schrumpft um 1 Stufe |
| 1 | bleibt gleich |
| 2, 3, 4 und mehr | wächst um 1, 2, höchstens 3 Stufen |

- Wachstum ist sofort sichtbar, geschrumpft wird erst nach Ablauf der Woche.
- Die Anlegewoche zählt nie negativ, Stufe 0 (Keimling) ist das Minimum.
- Die Stufe wird aus den Erledigt-Zeitpunkten berechnet. Sie stimmt also auch, wenn die App
  wochenlang zu war. Wieder geöffnete To-dos zählen nicht, gelöschte erledigte zählen weiter.

## 4. GitHub

Annahme: „GitHub-Projekt“ meint ein Repository. Je Bereich optional `owner/name`.

- **Immer:** letzte Release-Version, Tage seit dem letzten Commit.
- **Bei großer Ansicht:** offene Issues, offene Pull Requests, CI-Status des Hauptzweigs.
- Offline bleiben die zuletzt geladenen Angaben sichtbar.
- Klick öffnet die passende GitHub-Seite. Aktualisierung beim Start und alle 15 Minuten.
- Öffentliche Repos gehen ohne Token (60 Abfragen pro Stunde). Für private Repos ein
  Fine-grained Token mit reinen Leserechten.

## 5. Daten und Synchronisierung

### Tabellen (lokal und in PostgreSQL)

```
projects  id, title, color, symbol, logo (bytea), github_repo, position,
          created_at, deleted_at
lists     id, project_id, title, position, created_at, deleted_at
todos     id, list_id, title, emoji, is_urgent, position,
          completed_at, created_at, deleted_at
schema_migrations  version, applied_at
```

Dazu kommen Sync-Angaben: je Feld Änderungszeit und Gerät, lokal außerdem, ob das Feld noch zu
übertragen ist, und in PostgreSQL je Zeile eine fortlaufende Revision. In PostgreSQL liegt alles in
einem eigenen Schema `my_projects`, damit es keinen anderen Tabellen in die Quere kommt.

- Die App legt Tabellen beim ersten Verbinden an und führt spätere Migrationen selbst aus.
- Beim Löschen einer Liste oder eines Bereichs wird nur dieser selbst markiert. So zählen darin
  erledigte To-dos weiter für die Pflanze.
- IDs entstehen auf dem Mac (UUID), damit neue Einträge offline angelegt werden können.
- Höchstens 4 Listen pro Bereich, begrenzt in der App. Die Datenbank lehnt überzählige Listen
  nicht ab, damit ein Abgleich nie daran hängen bleibt.
- Verbindungsdaten in den Einstellungen; Datenbankpasswort und GitHub-Token nur im Schlüsselbund.

### Offline arbeiten
- Bereiche, Listen und To-dos lassen sich offline vollständig anlegen, bearbeiten, verschieben,
  abschließen und löschen. Auch die Pflanze rechnet lokal weiter.
- Jede Änderung wird zusammen mit dem Vermerk „noch zu übertragen“ in einem Schritt lokal gespeichert.
  Sie übersteht damit Neustart und Absturz.
- Die App funktioniert auch ganz ohne eingerichtete Datenbank. Wird später eine verbunden, werden
  lokale und vorhandene Einträge zusammengeführt.

### Abgleich
- **Mit Verbindung:** eigene Änderungen gehen sofort an die Datenbank. Änderungen von anderen Macs
  werden beim Aktivieren der App und alle 30 Sekunden geholt.
- **Nach einer Unterbrechung:** Der Abgleich startet von selbst, sobald die Datenbank wieder
  erreichbar ist. Bei Fehlern folgen neue Versuche mit wachsendem Abstand.
- **Keine Doppelungen:** Eine Änderung kann gefahrlos erneut gesendet werden. Sie gilt erst als
  übertragen, wenn die Datenbank sie bestätigt hat.
- **Neue oder zurückgesetzte Datenbank:** Die App erkennt das und gleicht alle Felder neu ab.
- **Konflikte auf mehreren Macs:** Verschiedene Felder desselben Eintrags werden zusammengeführt.
  Beim selben Feld gewinnt die spätere Änderung nach der Uhr des jeweiligen Macs. Wer eine Änderung
  schon gesehen hat und danach bearbeitet, gewinnt auch mit falsch gehender Uhr.
- **Löschen:** Einträge werden nur als gelöscht markiert, damit andere Macs davon erfahren.
  Löschen gewinnt gegen gleichzeitiges Bearbeiten.

**Coolify:** eigener Datenbanknutzer nur für diese Datenbank, TLS mit Zertifikatsprüfung (eigenes
CA-Zertifikat importierbar), Backups an. Am besten nur über VPN erreichbar statt über einen
öffentlichen Port. Mit importiertem CA-Zertifikat vertraut die App nur diesem und vergleicht den
Servernamen nicht, weil selbst ausgestellte Zertifikate ihn oft nicht enthalten.

## 6. App-Icon

Das Fenstersymbol wird als Vektor nachgebaut, weiß auf schwarz, in der macOS-Icon-Form. Mit Icon
Composer entstehen die Varianten für hell, dunkel und getönt.

## 7. Aufbau des Repos

```
MyProjects.xcodeproj
Support/           Info.plist
App/               Einstieg, Fenster, Einstellungen, Assets, Icon
Packages/Core/     Modelle, Pflanzenlogik, Layout, SQLite, Sync, PostgreSQL + Tests
.github/workflows/ ci.yml (Build + Tests), release.yml (Tag v* → DMG → Release)
scripts/           package.sh baut das DMG, lokal und in GitHub Actions
docker-compose.yml lokale Testdatenbank
README.md          Installation, Datenbank einrichten
```

## 8. Umsetzung

Stand 29.12.2026: Schritte 2 bis 6 sind umgesetzt. Bei Schritt 1 fehlt noch ein grüner CI-Lauf, weil
GitHub bisher keinen Mac-Rechner zugeteilt hat.

1. **Fundament:** Repo, Xcode-Projekt, Icon, CI. *Fertig, wenn die leere App startet und CI grün ist.*
2. **Lokale Daten:** SQLite, Migrationen, Warteschlange. *Fertig, wenn Tests jede Änderung nach einem Neustart wiederfinden.*
3. **Bereiche und To-dos:** anlegen, bearbeiten, sortieren, Emoji, Farbe, Logo. *Fertig, wenn alles offline funktioniert.*
4. **Synchronisierung:** PostgreSQL, Schlüsselbund, Abgleich, Konflikte, Statussymbol. *Fertig, wenn Tests mit zwei simulierten Macs, Verbindungsabbruch und doppeltem Senden gegen Postgres in Docker bestehen.*
5. **Responsives Layout:** drei Stufen, hell und dunkel. *Fertig, wenn schmal, mittel und Vollbild geprüft sind.*
6. **Pflanze:** Regeln mit Tests, Zeichnung, Animation. *Fertig, wenn auch Jahreswechsel und lange Pausen stimmen.*
7. **GitHub-Infos:** Abfrage, Zwischenspeicher, Token. *Fertig, wenn öffentliche und private Repos funktionieren.*
8. **Release 1.0:** DMG, README, Download-Test. *Fertig, wenn die geladene App auf deinem Mac startet.*

## 9. Bekannte Einschränkungen

- Ohne Notarisierung musst du die App nach dem Download in „Datenschutz & Sicherheit“ freigeben,
  bei Updates voraussichtlich erneut. Auch der Schlüsselbund kann nach Updates neu nachfragen.
- Ändern zwei Macs offline dasselbe Feld, bleibt nur die spätere Fassung erhalten.
- Nicht in 1.0: automatische Updates, mehrere Benutzer, iPhone-App.

## 10. Was du beisteuerst

- Postgres in Coolify anlegen (spätestens zu Schritt 8, entwickelt wird lokal mit Docker).
- Optional: GitHub-Token für private Repos, später Apple Developer Account.
