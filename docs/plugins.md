# Diagrammarten als Plugins

Eine Diagrammart, etwa UML oder BPMN, ist ein **Plugin**: eine JSON-Datei, die Folgendes beschreibt:

- **Formen** (Umriss, Detaillinien, Symbole, Textbereich, Standardformat),
- **Verbinder-Stile** (Pfeilspitzen, gestrichelt, Routing, Standardbeschriftung),
- **Palettengruppen** (welche Formen und Verbinder der Editor zusammen anzeigt) und
- **Vorlagen** (Beispieldiagramme für „Neues Diagramm“).

Plugins sind rein deklarativ. Sie enthalten keinen ausführbaren Code und lassen sich deshalb gefahrlos
hochladen. Editor, Server-SVG, PNG-Export und die Exporte nach draw.io, PowerPoint und Visio verwenden
dieselbe Beschreibung.

## Verwaltung

Die Verwaltung liegt unter **Diagrammarten** (`/plugins`):

| Aktion | Wirkung |
|---|---|
| Installieren | Lädt eine `.json`-Datei hoch. Ein eigenes Plugin mit gleicher ID wird aktualisiert. |
| Aktivieren/Deaktivieren | Deaktivierte Plugins fehlen in Palette und Vorlagenauswahl. Bestehende Diagramme werden weiter korrekt gezeichnet. |
| Deinstallieren | Nur für eigene Plugins. Diagramme behalten die Formen, die dann als Grundform (`base`) erscheinen. Nach einer erneuten Installation sind sie wieder vollständig. |
| Plugin-Datei | Lädt das Manifest herunter, z. B. als Ausgangspunkt für ein eigenes Plugin. |
| Neu laden | Liest alle Plugin-Dateien erneut ein. |

Ablageorte:

- **Mitgelieferte Plugins** liegen im Ressourcenordner `plugins/` (neben `public/`, im Flatpak unter
  `/app/share/diagramm/plugins`). Sie können nur deaktiviert, nicht gelöscht werden.
- **Installierte Plugins** landen in `<dataDir>/plugins/<id>.json`, der Aktiv-Status in
  `<dataDir>/plugins.json`. Mit `--storage memory` bleiben Installationen nur bis zum Programmende erhalten.

Lesend per REST: `GET /api/v1/plugins` (Übersicht) und `GET /api/v1/plugins/<id>` (Manifest).

## Format `d-diagram-plugin/1`

```json
{
  "format": "d-diagram-plugin/1",
  "id": "uml",
  "version": "1.0.0",
  "name": {"de": "UML", "en": "UML"},
  "description": {"de": "…", "en": "…"},
  "author": "…", "license": "Apache-2.0", "homepage": "https://…",
  "icon": "sitemap",
  "groups": [ … ], "shapes": [ … ], "connectors": [ … ], "templates": [ … ]
}
```

- `id`: Kleinbuchstaben, Ziffern und `-`, beginnt mit einem Buchstaben, höchstens 32 Zeichen.
  Mitgelieferte IDs (`uml`, `bpmn`) sind reserviert.
- Texte sind entweder ein String oder `{"de": "…", "en": "…"}`.
- `icon` ist ein [Tabler-Icon](https://tabler.io/icons)-Name.
- Fehlt `groups`, zeigt der Editor eine einzige Gruppe mit allen Formen und Verbindern.

### Formen

```json
{
  "id": "class",
  "name": {"de": "Klasse", "en": "Class"},
  "base": "rectangle",
  "size": [180, 110],
  "paths": [
    "R 0 0 w h 0",
    {"d": "M 0 28 H w", "fill": false},
    {"d": "E w/2 h/2 6 6", "fill": "stroke"},
    {"d": "M w/2 40 V h", "fill": false, "dashed": true}
  ],
  "text": {"x": 0, "y": 0, "w": "w", "h": 28, "align": "center", "valign": "middle"},
  "style": {"fill": "#ffffff", "stroke": "#1f2937", "strokeWidth": 1.5, "dashed": false,
            "textColor": "#1f2937", "fontSize": 13, "bold": true, "italic": false, "opacity": 1},
  "label": {"de": "Klasse", "en": "Class"},
  "drawio": "swimlane;startSize=28;html=1;"
}
```

| Feld | Bedeutung |
|---|---|
| `base` | Eingebaute Grundform (`rectangle`, `rounded`, `ellipse`, `diamond`, …; nicht `text`/`actor`). Sie bestimmt, wo Verbindungen andocken, und dient als Ersatz, wenn das Plugin fehlt. |
| `size` | Standardgröße in Pixeln. |
| `paths` | Pfade in Zeichenreihenfolge. `fill`: `true` bzw. `"shape"` (Füllfarbe der Form, Standard), `false` bzw. `"none"` (nur Linie), `"stroke"` (in Linienfarbe gefüllt, z. B. schwarze Symbole). `dashed: true` strichelt nur diesen Pfad. |
| `text` | Textbereich relativ zur Form. Er darf außerhalb liegen, etwa `"y": "h+4"` für Beschriftungen unter Ereignissen. `align`: `left`, `center`, `right`; `valign`: `top`, `middle`, `bottom`. |
| `style` | Format neuer Formen; der Anwender kann es danach ändern. `opacity` (0,05–1) macht Formen durchscheinend, z. B. Venn-Kreise. |
| `label` | Text neuer Formen. |
| `drawio` | Optionaler draw.io-Stil für den Export. Ohne ihn wird die Form als draw.io-Stencil exportiert und sieht dort genauso aus. |

Gespeichert wird eine Plugin-Form mit `type: "<plugin>.<form>"` (z. B. `uml.class`). `kind` enthält dabei
die Grundform.

#### Pfadsprache

Befehle werden durch Leerzeichen getrennt, ihre Argumente sind Formeln (siehe unten):

| Befehl | Argumente | Bedeutung |
|---|---|---|
| `M` | x y | Startpunkt. Weitere Koordinatenpaare werden zu Linien. |
| `L` | x y | Linie |
| `H` / `V` | x / y | waagerechte / senkrechte Linie |
| `C` | x1 y1 x2 y2 x y | kubische Bézierkurve |
| `Q` | x1 y1 x y | quadratische Bézierkurve |
| `Z` | – | Pfad schließen |
| `E` | cx cy rx ry | vollständige Ellipse |
| `R` | x y w h r | Rechteck mit Eckradius r (0 = eckig) |

Ein Pfad muss mit `M`, `E` oder `R` beginnen. Weitere Argumentgruppen wiederholen den Befehl, wie in SVG.

#### Formeln

Zahlen sind Pixel. `w` und `h` stehen für Breite und Höhe der Form. Erlaubt sind `+ - * /`, Klammern,
`min(a,b)` und `max(a,b)`. Innerhalb einer Formel sind keine Leerzeichen erlaubt, außer in Klammern.

Beispiele: `w/2`, `h-14`, `min(w*0.4,90)`, `28+(h-28)/2`.

Feste Pixelwerte bleiben beim Vergrößern gleich, etwa eine 28 px hohe Kopfzeile. Werte mit `w`/`h`
wachsen mit der Form.

### Verbinder

```json
{"id": "generalization", "name": {"de": "Generalisierung", "en": "Generalization"},
 "routing": "orthogonal", "startArrow": "none", "endArrow": "triangle", "dashed": false,
 "strokeWidth": 1.5, "label": {"de": "", "en": ""}}
```

Mögliche Werte:

- `routing`: `straight`, `orthogonal`, `curved`
- Pfeilspitzen: `none`, `arrow` (gefüllt), `open`, `triangle` (hohl), `diamond` (gefüllt),
  `diamondOpen` (hohl), `circle`, `dot` (gefüllter Kreis)
- Krähenfuß-Notation (ERD): `erOne` (eins), `erMandOne` (genau eins), `erMany` (viele),
  `erOneMany` (eins bis viele), `erZeroOne` (null oder eins), `erZeroMany` (null bis viele)

Im Editor wählt ein Klick auf einen Verbinder in der Palette den Stil für neue Verbindungen. Ein zweiter
Klick schaltet zurück auf den Standard. Sind Verbindungen ausgewählt, ändert der Klick zusätzlich deren Stil.

### Gruppen

```json
{"id": "class", "name": {"de": "Klassendiagramm", "en": "Class diagram"},
 "shapes": ["class", "interface"], "connectors": ["generalization"]}
```

Eine Form darf in mehreren Gruppen vorkommen.

### Vorlagen

```json
{"id": "class-diagram", "name": {"de": "UML-Klassendiagramm", "en": "UML class diagram"},
 "description": {"de": "…", "en": "…"},
 "document": {"de": { "shapes": […], "edges": […] }, "en": { … }}}
```

`document` ist entweder ein einzelnes Dokument oder je ein Dokument pro Sprache. Für Formen und Kanten
gelten zwei Kurzformen:

- Eine Form mit `"type": "class"` oder `"uml.class"` übernimmt Grundform, Größe, Format und Text der
  Plugin-Form. Angegebene Felder wie `x`, `y` oder `text` überschreiben diese Werte.
- Eine Kante mit `"connector": "generalization"` übernimmt den Verbinder-Stil.

Beim Anlegen eines Diagramms erscheinen die Vorlagen aktivierter Plugins unter ihrem Plugin-Namen
(Schlüssel `plugin:<id>/<vorlage>`).

## Grenzen

- Höchstens 300 Formen, 100 Verbinder und 50 Vorlagen pro Plugin.
- Höchstens 20 Pfade pro Form, 4000 Zeichen pro Pfad und 2 MiB pro Datei.
- Formen haben genau einen Textbereich. Mehrere Abteile, wie bei einer UML-Klasse, entstehen über
  Trennlinien und mehrzeiligen Text. Ein Beispiel ist die Form `uml.class-members`.
- Krähenfuß-Enden gibt es nur in SVG, PNG und draw.io. PowerPoint und Visio zeigen bei „viele“ eine offene
  Pfeilspitze und lassen „eins“ weg.
- PowerPoint kennt keine hohlen Pfeilspitzen und keine Strichelung einzelner Pfade. Pfade mit
  `fill: "stroke"` werden dort abgedunkelt statt in Linienfarbe gefüllt. Visio füllt sie mit der Füllfarbe.

Mitgeliefert sind `uml`, `bpmn`, `erd`, `c4`, `archimate`, `venn`, `mindmap` und `ishikawa` (Ordner `plugins/`). Sie
sind vollständige Beispiele für das Format.
