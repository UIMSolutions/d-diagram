# Diagramm – Architekturbeschreibung nach NAF v4

Kompakte Beschreibung der Anwendung entlang ausgewählter NAF-v4-Sichten.

## C1 – Fähigkeiten (Capability Taxonomy)

| Fähigkeit | Beschreibung |
|---|---|
| Diagramme erstellen | Formen und Verbindungen zeichnen, beschriften, formatieren |
| Diagramme verwalten | anlegen aus Vorlagen, duplizieren, exportieren/importieren, löschen |
| Projekte verwalten | Projekte mit Status, Zeitraum, Leitung und Team pflegen |
| Personen verwalten | Beteiligte pflegen und Zuständigkeiten nachvollziehen |
| Mehrsprachigkeit | Bedienung auf Deutsch und Englisch |
| Hilfe | eingebaute Anleitung, Tastenkürzel |
| Integration | REST-API, JSON-Austauschformat |

## C4 – Standardaktivitäten

1. Person anlegen → 2. Projekt anlegen, Leitung/Team zuordnen → 3. Diagramm aus Vorlage anlegen →
4. im Editor zeichnen (automatisches Speichern) → 5. exportieren (PNG/SVG/JSON) oder Projekt exportieren.

## L2 – Logisches Szenario (Akteure und Informationsflüsse)

| Von | Nach | Information |
|---|---|---|
| Anwender | Web-UI (Browser/WebView) | Eingaben, Zeichenoperationen |
| Web-UI | Web-Controller | Formulare (HTML), Diagramminhalt (JSON, mit Revision) |
| Fremdsystem | REST-API | Personen, Projekte, Diagramme (JSON, Bearer-Token) |
| Anwendung | Datenablage | `persons.json`, `projects.json`, `diagrams.json`, `templates.json` |

## L4 – Logische Aktivitäten

- *Diagramm speichern*: Inhalt validieren (IDs, Geometrie, Farben, Grenzen) → Revision prüfen →
  speichern → Revision erhöhen → Ereignis protokollieren
- *Person löschen*: Leitung/Team-Zuordnungen und Diagramm-Verantwortung entfernen → Person löschen
- *Projekt löschen*: alle Diagramme des Projekts löschen → Projekt löschen

## P1/P2 – Ressourcen und Struktur

| Ressource | Ausprägung |
|---|---|
| Laufzeit | ein Prozess (D, vibe.d 0.10.7); Desktop-Variante zusätzlich WebKitGTK-Fenster |
| Präsentation | Diet-Templates, tabler.io, htmx; SVG-Editor in Vanilla-JS |
| Persistenz | JSON-Dateien (atomar geschrieben) oder Arbeitsspeicher |
| Schnittstellen | HTTP(S), REST `/api/v1`, `/health`, `/metrics` |

## S1 – Dienste

| Dienst | Port (treibend) |
|---|---|
| Personenverwaltung | `IManagePersons` |
| Projektverwaltung | `IManageProjects` |
| Diagrammverwaltung | `IManageDiagrams` |
| Kennzahlen | `IStatisticsService` |
| Darstellung/Export | `IDiagramRenderer` |

## A – Metadaten

| Feld | Wert |
|---|---|
| Version | 1.0.0 |
| Stand | 2026-12-19 |
| Architekturstil | hexagonal / Clean Architecture |
| Lizenz | Apache-2.0 |
