# Diagramm – Diagramm-Editor mit vibe.d, tabler.io und WebView

Zeichenwerkzeug für Diagramme im Stil von draw.io: Formen aus der Palette ziehen, verbinden,
beschriften und formatieren. Diagramme gehören zu **Projekten**; Projekten und Diagrammen werden
**Personen** zugeordnet. Backend in **D / vibe.d 0.10.7** nach Clean-/Hexagonal-Architektur,
Oberfläche mit **tabler.io + htmx**, **Deutsch und Englisch**, eingebaute **Hilfe** (`/help`).
Läuft im Browser oder als Desktop-App im nativen **WebView**-Fenster.

*English summary:* a draw.io-style diagram editor. Manage projects and people, draw diagrams with
shapes and connectors, export SVG/PNG/JSON. vibe.d backend (hexagonal architecture), tabler.io/htmx
UI in German and English, built-in help, runs in a browser or as a WebView desktop app.

## Funktionen

- **Editor** (SVG, `public/js/editor.js`)
  - 15 Formen in drei Gruppen: Allgemein (Rechteck, abgerundet, Ellipse, Dreieck, Sechseck, Wolke,
    Text), Flussdiagramm (Start/Ende, Unterprozess, Entscheidung, Ein-/Ausgabe, Dokument, Datenbank),
    Sonstiges (Notiz, Akteur) – per Klick oder Drag & Drop
  - Auswählen (Klick, Shift, Auswahlrahmen), Verschieben, 8 Griffe zur Größenänderung, Raster und
    Einrasten, Zoom (Strg+Mausrad, Einpassen), Verschieben der Ansicht (Leertaste/mittlere Maustaste)
  - Verbindungen: blaue Pfeile einer Form auf eine andere ziehen; Klick auf einen Pfeil legt eine
    verbundene Kopie an; Verlauf gerade/rechtwinklig/gebogen, Pfeilspitzen, Beschriftung
  - Text direkt bearbeiten (Doppelklick, F2), automatischer Zeilenumbruch
  - Format-Panel: Füllung, Linie, Strichart, Schrift, Deckkraft, Position/Größe, Link, Hintergrund
  - Rückgängig/Wiederholen, Kopieren/Einfügen/Duplizieren (auch zwischen Diagrammen), Reihenfolge
  - Speichern (automatisch oder Strg+S) mit Revisionsprüfung – keine stillen Überschreibungen
  - Export als PNG, SVG, JSON, draw.io, PowerPoint (`.pptx`) und Visio (`.vsdx`);
    Import von JSON und draw.io (`.drawio`, `.xml`, `.drawio.svg`)
- **Projekte**: Name, Kürzel (eindeutig), Beschreibung, Status, Zeitraum, Leitung, Team; Suche und
  Statusfilter (htmx), Projekt-Export/-Import als JSON (inkl. Diagramme, Personen, Aufgaben,
  Kommentare und Anhänge)
- **Aufgaben und Kommentare** für Projekte und Diagramme: Aufgaben mit Status (offen, in Arbeit,
  erledigt), Priorität, Zuständigkeit und Fälligkeit; Kommentare mit Verfasser. Auf der Projektseite
  (Reiter, mit den Einträgen aller Diagramme), im Editor als Seitenleiste; überfällige Aufgaben auf der
  Übersicht, zugewiesene auf der Personenseite
- **Notizen und Anhänge** an jeder Form und jedem Verbinder (Editor, Formatbereich): Notizen sind Teil
  des Diagramms, Anhänge (bis 15 MB je Datei) liegen unter `<dataDir>/attachments/`; Elemente mit
  Notizen oder Anhängen tragen im Editor eine Markierung
- **Personen**: Titel, Name, Funktion, Organisation, Kontakt, Notizen; Personenseite mit allen
  Zuordnungen; Löschen entfernt die Zuordnungen, Projekte und Diagramme bleiben erhalten
- **draw.io-Import** auf der Projektseite: jede Seite einer draw.io-/diagrams.net-Datei wird ein
  Diagramm (Formen, Farben, Texte, Links, Verbindungen; keine Bilder, Drehungen, Stützpunkte)
- **Diagramme**: Vorlagen (leer, Flussdiagramm, Organigramm, Netzplan), Vorschaubilder,
  Duplizieren, serverseitiger SVG-Export
- **Eigene Vorlagen** (`/templates`): übergreifend oder je Projekt; neu anlegen (aus einer
  mitgelieferten oder eigenen Vorlage) oder ein Diagramm „Als Vorlage speichern“; Inhalt im Editor
  bearbeiten; beim Anlegen eines Diagramms wählbar. Projektvorlagen werden mit dem Projekt gelöscht
  und im Projekt-Export mitgeführt
- **Diagrammarten als Plugins** (`/plugins`): mitgeliefert sind UML (Klassen-, Anwendungsfall-,
  Aktivitäts-, Zustands-, Sequenz-, Komponenten- und Verteilungsdiagramme), BPMN 2.0,
  Entity-Relationship (Krähenfuß- und Chen-Notation), C4-Modell (Systemkontext, Container,
  Komponenten), ArchiMate 3.2 (alle Schichten, Motivation, Migration), Venn-Diagramm, Mindmap
  und Ishikawa (Fischgräte). Eigene Plugins werden als JSON-Datei hochgeladen und lassen sich aktivieren, deaktivieren, aktualisieren und
  deinstallieren. Ein Plugin beschreibt Formen (Pfade mit Formeln, Textbereich, Format), Verbinder-Stile,
  Palettengruppen und Beispielvorlagen; Format in [docs/plugins.md](docs/plugins.md)
- **Übersicht** mit Kennzahlen, letzten Diagrammen, Status und Aktivitäten
- **REST-API** unter `/api/v1`, `/health`, `/metrics`

## Start

Voraussetzungen: `dmd` oder `ldc2`, `dub`; für die Desktop-App GTK3/WebKitGTK
(`sudo apt install libgtk-3-dev libwebkit2gtk-4.1-dev`).

```bash
dub run -- --demo --open                 # Browser, http://127.0.0.1:8097, mit Beispieldaten
dub run -- --storage memory --port 9000  # nur im Arbeitsspeicher
dub run -c desktop                       # Desktop-Fenster (WebView)
dub test                                 # Unittests aller Schichten
dub build && tests/smoke.sh              # End-to-End-Test (Seiten, Formulare, htmx, Speichern, REST)
```

Binaries: `build/bin/diagramm`, `build/bin/diagramm-desktop`. tabler.io, Tabler Icons und htmx
liegen in `public/vendor/` – die App funktioniert offline.

## Konfiguration

Reihenfolge (niedrig → hoch): Defaults im Code → `config/default.json` →
`~/.config/diagramm/config.json` → `--config <datei>` → Umgebungsvariablen → Kommandozeile.

| Variable | CLI | Bedeutung | Default |
|---|---|---|---|
| `DIAGRAMM_HOST` | `--host` | Bind-Adresse | `127.0.0.1` |
| `DIAGRAMM_PORT` | `--port` | HTTP-Port | `8097` |
| `DIAGRAMM_STORAGE` | `--storage` | `file` oder `memory` | `file` |
| `DIAGRAMM_DATA_DIR` | `--data-dir` | Datenverzeichnis | `data` |
| `DIAGRAMM_LANG` | `--lang` | Standardsprache `de`/`en` | `de` |
| `DIAGRAMM_LOG_LEVEL` | `--log-level` | `debug`/`info`/`warn`/`error` | `info` |
| `DIAGRAMM_API_TOKEN` | – | Bearer-Token für schreibende `/api/v1`-Aufrufe | – |
| `DIAGRAMM_TLS_CERT`, `DIAGRAMM_TLS_KEY` | – | HTTPS aktivieren | – |

Die Sprache der Oberfläche richtet sich nach Cookie (Umschalter oben rechts), dann
`Accept-Language`, dann `language` aus der Konfiguration.

## Architektur

```
source/uim/diagramm/
├── domain/          Entities (Person, Project, Diagram, CustomTemplate, Task, Comment, Attachment), Value Types (DiagramDocument, Shape, Edge,
│                    Color, ISO-Datum), Enumerationen, reine Services (Geometrie, Vorlagen), Exceptions
├── application/     Use Cases (Personen, Projekte, Diagramme, Vorlagen, Aufgaben, Kommentare, Anhänge), Services (Statistik, SVG-Renderer,
│                    Beispieldaten), DTOs
├── ports/           usecases, services (treibend) · repositories, storages, messaging, gateways (getrieben)
├── infrastructure/  configuration, logging, security (Header, CSRF-Origin-Check, API-Token), drawio (Import),
│                    exporters (draw.io, PowerPoint, Visio), plugins (Manifest-Format),
│                    monitoring, workers (Event-Bus), serialization, clients
├── persistence/     repositories (Memory, File), storages (JSON-Dateien, Memory, Blob-Speicher für Anhänge),
│                    mappers, records
├── presentation/    web (Diet + tabler.io + htmx, i18n), rest (vibe.d REST-Interface), http
│                    (Middleware, statische Dateien, Health, Fehlerseiten), cli, webview (Desktop)
└── bootstrap.d      Composition Root
plugins/             Mitgelieferte Diagrammarten (UML, BPMN, ERD, C4, ArchiMate, Venn, Mindmap, Ishikawa)
views/               Diet-Templates (Seiten, htmx-Partials, Editor, Hilfe de/en)
public/              CSS, JS (app.js, editor.js), Bilder, vendor (tabler, icons, htmx)
```

Abhängigkeiten zeigen nur nach innen: `presentation`/`persistence`/`infrastructure` → `application`/`ports`
→ `domain`. Die Domäne kennt weder vibe.d noch JSON. Die Formgeometrie existiert dreimal –
`domain/services/geometry.d` (Server-SVG für Vorschau und Export), `domain/services/shapepaths.d`
(Pfadsegmente für PowerPoint/Visio) und `public/js/editor.js` (Browser); alle müssen gemeinsam
geändert werden. Formen aus Plugins beschreibt eine Formelsprache, die zweimal implementiert ist:
in `domain/services/shapeformula.d` und in `editor.js`. Die Registry der installierten Plugins liegt in
`domain/services/shaperegistry.d`.

Weitere Dokumentation: [docs/naf.md](docs/naf.md) (NAF-v4-Beschreibung), [docs/uml.md](docs/uml.md)
(Klassen- und Komponentendiagramme).

## Sicherheit

- Bindet standardmäßig nur an `127.0.0.1`; HTTPS über TLS-Zertifikat konfigurierbar
- Content-Security-Policy ohne Inline-Skripte, `X-Frame-Options`, `nosniff`
- Formular-/htmx-POSTs von fremden Origins werden abgelehnt (CSRF-Schutz)
- Optionales Bearer-Token für schreibende REST-Aufrufe
- Alle Diagramminhalte werden serverseitig validiert (IDs, Geometrie, Farben, Grenzen)

## Bekannte Einschränkungen

- Kein Mehrbenutzer-Login; gedacht für lokale bzw. vertrauenswürdige Umgebungen. Den Verfasser eines
  Kommentars wählt man aus der Personenliste (die Auswahl wird per Cookie gemerkt)
- Notizen und Anhänge gehen nicht in die Exporte nach draw.io, PowerPoint und Visio; das JSON-Format und
  der Projekt-Export enthalten sie
- Verbindungen haben keine frei setzbaren Stützpunkte (Routing automatisch)
- PowerPoint- und Visio-Export: Verbindungen in PowerPoint sind nicht an die Formen angeklebt;
  Visio-Beschriftungen von Verbindern haben keinen Hintergrund. Getestet mit LibreOffice, nicht mit
  Microsoft Office.
- `uim-framework 26.12.1` ist lokal nicht verfügbar und wird daher nicht eingebunden
