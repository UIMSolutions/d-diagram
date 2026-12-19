# D-Diagram

A draw.io-style diagram editor with a **D / vibe.d 0.10.7** backend (clean/hexagonal architecture), **tabler.io + htmx** UI, and optional native **WebView** desktop window. Manage projects and people, draw and export diagrams in German or English, and extend shape libraries via JSON plugins.

## Key Features

* **SVG Editor (`public/js/editor.js`)**
* **15 built-in shapes**: General (rectangle, rounded, ellipse, triangle, hexagon, cloud, text), Flowchart (start/end, subprocess, decision, I/O, document, database), Misc (note, actor) via click or drag & drop.
* **Canvas & tools**: Click/Shift/marquee select, 8 resize handles, snap-to-grid, zoom (Ctrl+wheel, fit), pan (Space/middle mouse), direct text edit (double-click/F2, auto-wrap), undo/redo, cross-diagram copy/paste/duplicate, z-order.
* **Connectors**: Drag blue arrows to link shapes or click to spawn a connected copy; straight/orthogonal/curved routing, arrowheads, labels.
* **Formatting & saving**: Fill, stroke, dash, font, opacity, position/size, link, background; auto-save or Ctrl+S with revision checking (no silent overwrites).
* **Import / Export**: Export PNG, SVG, JSON, draw.io, PowerPoint (`.pptx`), and Visio (`.vsdx`). Import JSON and draw.io (`.drawio`, `.xml`, `.drawio.svg`).


* **Projects & People**
* **Projects**: Name, unique code, description, status, timeframe, lead, team; htmx search/status filter; JSON export/import (includes diagrams, people, tasks, comments, attachments).
* **People**: Title, name, role, organization, contact, notes, and assignment overview; deleting unassigns without deleting projects/diagrams.


* **Tasks, Comments, Notes & Attachments**
* **Tasks & comments**: Project- and diagram-level tasks (open/in progress/done, priority, assignee, due date) and authored comments; overdue tasks on overview, assigned tasks on person page, sidebar in editor.
* **Element metadata**: Per-shape/connector notes (stored in diagram) and attachments (up to 15 MB each in `<dataDir>/attachments/`), marked with editor indicators.


* **Templates & Plugins**
* **Built-in & custom templates (`/templates`)**: Blank, flowchart, org chart, network map, plus global or project-scoped custom templates editable in the editor ("Save as template" or new). Project templates cascade-delete and export with the project.
* **Plugin system (`/plugins`)**: Bundled JSON plugins for UML (class, use case, activity, state, sequence, component, deployment), BPMN 2.0, ERD (crow's foot & Chen), C4, ArchiMate 3.2, Venn, Mind Map, and Ishikawa. Upload, toggle, update, or uninstall custom JSON plugins defining formula paths, connectors, palettes, and templates ([docs/plugins.md](https://www.google.com/search?q=docs/plugins.md)).


* **draw.io Import**: Multi-page import on the project page (shapes, colors, text, links, connectors; no images, rotations, or control points).
* **Platform**: Overview dashboard (metrics, recent diagrams, status, activity), built-in help (`/help`), German/English i18n, and REST API (`/api/v1`, `/health`, `/metrics`).

## Getting Started

**Prerequisites:** `dmd` or `ldc2`, `dub`. Desktop mode also requires GTK3/WebKitGTK (`sudo apt install libgtk-3-dev libwebkit2gtk-4.1-dev`).

```bash
dub run -- --demo --open                 # Browser UI at http://127.0.0.1:8097 with sample data
dub run -- --storage memory --port 9000  # In-memory storage only
dub run -c desktop                       # Native WebView desktop window
dub test                                 # Unit tests across all layers
dub build && tests/smoke.sh              # End-to-end tests (pages, forms, htmx, save, REST)

```

Outputs: `build/bin/diagramm` and `build/bin/diagramm-desktop`. All frontend assets (tabler.io, Tabler Icons, htmx) are vendored in `public/vendor/` for offline use.

## Configuration

Precedence (low → high): code defaults → `config/default.json` → `~/.config/diagramm/config.json` → `--config <file>` → env vars → CLI flags.

| Env Variable | CLI Flag | Purpose | Default |
| --- | --- | --- | --- |
| `DIAGRAMM_HOST` | `--host` | Bind address | `127.0.0.1` |
| `DIAGRAMM_PORT` | `--port` | HTTP port | `8097` |
| `DIAGRAMM_STORAGE` | `--storage` | `file` or `memory` | `file` |
| `DIAGRAMM_DATA_DIR` | `--data-dir` | Data directory | `data` |
| `DIAGRAMM_LANG` | `--lang` | Default UI language (`de`/`en`) | `de` |
| `DIAGRAMM_LOG_LEVEL` | `--log-level` | `debug`/`info`/`warn`/`error` | `info` |
| `DIAGRAMM_API_TOKEN` | – | Bearer token for write `/api/v1` calls | – |
| `DIAGRAMM_TLS_CERT`, `DIAGRAMM_TLS_KEY` | – | Enable HTTPS | – |

UI language resolution: cookie (top-right switcher) → `Accept-Language` → config `language`.

## Architecture

```text
source/uim/diagramm/
├── domain/          Entities (Person, Project, Diagram, CustomTemplate, Task, Comment, Attachment),
│                    value types (DiagramDocument, Shape, Edge, Color, ISO date), enums, pure services, exceptions
├── application/     Use cases, services (stats, SVG renderer, sample data), DTOs
├── ports/           Driving (usecases, services) · Driven (repositories, storages, messaging, gateways)
├── infrastructure/  Config, logging, security (headers, CSRF, token), draw.io import, exporters
│                    (draw.io, PPTX, VSDX), plugin manifest, monitoring, event bus, serialization, clients
├── persistence/     Memory/file repositories, JSON/memory/blob storages, mappers, records
├── presentation/    Web (Diet, tabler.io, htmx, i18n), REST (vibe.d), HTTP (middleware, static, health, errors), CLI, WebView
└── bootstrap.d      Composition root
plugins/             Bundled diagram types (UML, BPMN, ERD, C4, ArchiMate, Venn, Mindmap, Ishikawa)
views/               Diet templates (pages, htmx partials, editor, de/en help)
public/              CSS, JS (app.js, editor.js), images, vendor assets

```

Dependencies point strictly inward (`presentation`/`persistence`/`infrastructure` → `application`/`ports` → `domain`); the domain has zero vibe.d or JSON dependencies.

**Maintainer note:** Built-in shape geometry is defined in three places that must be updated together: `domain/services/geometry.d` (server SVG), `domain/services/shapepaths.d` (PPTX/VSDX paths), and `public/js/editor.js` (browser). The plugin shape formula language is implemented in both `domain/services/shapeformula.d` and `editor.js`; installed plugins register in `domain/services/shaperegistry.d`.

See also [docs/naf.md](https://www.google.com/search?q=docs/naf.md) (NAF v4) and [docs/uml.md](https://www.google.com/search?q=docs/uml.md) (class/component diagrams).

## Security

* Binds to `127.0.0.1` by default; optional HTTPS via TLS cert/key.
* CSP without inline scripts, `X-Frame-Options`, `nosniff`, and origin-based CSRF checks on form/htmx POSTs.
* Optional Bearer token for write REST endpoints.
* Server-side validation for all diagram content (IDs, geometry, colors, limits).

## Known Limitations

* **Single-user / trusted environment**: No login system; comment authors are picked from the people list (persisted via cookie).
* **Export scope**: Notes and attachments are included in JSON and project exports, not in draw.io, PPTX, or VSDX exports.
* **Connectors**: Automatic routing only (no manual waypoints).
* **Office exports**: PowerPoint connectors are not glued to shapes; Visio connector labels have no background. Tested with LibreOffice only, not Microsoft Office.
* **Dependencies**: `uim-framework` is unavailable locally and therefore not linked.
