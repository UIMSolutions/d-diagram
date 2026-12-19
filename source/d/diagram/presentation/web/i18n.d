/// German/English UI texts. One table keeps both languages side by side.
module d.diagram.presentation.web.i18n;

import std.algorithm : startsWith;
import std.string : indexOf, replace, split, strip, toLower;

enum supportedLanguages = ["de", "en"];

private static immutable string[3][] entries = [
	// app & navigation
	["app.name", "Diagramm", "Diagramm"],
	["app.tagline", "Diagramme zeichnen, Projekte und Personen verwalten", "Draw diagrams, manage projects and people"],
	["nav.dashboard", "Übersicht", "Dashboard"],
	["nav.projects", "Projekte", "Projects"],
	["nav.persons", "Personen", "People"],
	["nav.diagrams", "Diagramme", "Diagrams"],
	["nav.templates", "Vorlagen", "Templates"],
	["nav.plugins", "Diagrammarten", "Diagram types"],
	["nav.help", "Hilfe", "Help"],
	["nav.language", "Sprache", "Language"],
	["nav.search", "Suchen …", "Search …"],
	["lang.de", "Deutsch", "German"],
	["lang.en", "Englisch", "English"],

	// common actions
	["action.new", "Neu", "New"],
	["action.create", "Anlegen", "Create"],
	["action.save", "Speichern", "Save"],
	["action.cancel", "Abbrechen", "Cancel"],
	["action.edit", "Bearbeiten", "Edit"],
	["action.delete", "Löschen", "Delete"],
	["action.open", "Öffnen", "Open"],
	["action.back", "Zurück", "Back"],
	["action.duplicate", "Duplizieren", "Duplicate"],
	["action.export", "Exportieren", "Export"],
	["action.import", "Importieren", "Import"],
	["action.filter", "Filtern", "Filter"],
	["action.all", "Alle", "All"],
	["action.close", "Schließen", "Close"],
	["confirm.delete", "Wirklich löschen?", "Really delete?"],
	["confirm.deleteProject", "Projekt mit allen Diagrammen löschen?", "Delete project with all diagrams?"],
	["confirm.deletePerson", "Person löschen? Alle Zuordnungen werden entfernt.", "Delete person? All assignments are removed."],
	["confirm.deleteDiagram", "Diagramm löschen?", "Delete diagram?"],
	["confirm.deletePlugin", "Plugin deinstallieren? Vorhandene Diagramme zeigen seine Formen danach als einfache Grundformen.",
		"Uninstall plugin? Existing diagrams then show its shapes as plain basic shapes."],
	["confirm.deleteTemplate", "Vorlage löschen? Bestehende Diagramme bleiben erhalten.", "Delete template? Existing diagrams are kept."],
	["common.none", "– keine –", "– none –"],
	["common.noEntries", "Keine Einträge vorhanden.", "No entries yet."],
	["common.noResults", "Keine Treffer.", "No matches."],
	["common.updated", "Geändert", "Updated"],
	["common.created", "Angelegt", "Created"],
	["common.actions", "Aktionen", "Actions"],
	["common.description", "Beschreibung", "Description"],
	["common.name", "Name", "Name"],
	["common.optional", "optional", "optional"],
	["common.saved", "Gespeichert.", "Saved."],
	["common.deleted", "Gelöscht.", "Deleted."],
	["common.recentActivity", "Letzte Aktivitäten", "Recent activity"],

	// dashboard
	["dash.title", "Übersicht", "Dashboard"],
	["dash.welcome", "Willkommen bei Diagramm", "Welcome to Diagramm"],
	["dash.intro", "Legen Sie ein Projekt an, ordnen Sie Personen zu und zeichnen Sie Diagramme – Flussdiagramme, Organigramme, Netzpläne und mehr.",
		"Create a project, assign people and draw diagrams – flowcharts, org charts, network plans and more."],
	["dash.recentDiagrams", "Zuletzt bearbeitete Diagramme", "Recently edited diagrams"],
	["dash.recentProjects", "Aktuelle Projekte", "Recent projects"],
	["dash.byStatus", "Projekte nach Status", "Projects by status"],
	["dash.shapes", "Formen", "Shapes"],
	["dash.loadDemo", "Beispieldaten laden", "Load example data"],
	["dash.demoLoaded", "Beispieldaten wurden angelegt.", "Example data has been created."],

	// projects
	["project.title", "Projekte", "Projects"],
	["project.new", "Neues Projekt", "New project"],
	["project.edit", "Projekt bearbeiten", "Edit project"],
	["project.name", "Projektname", "Project name"],
	["project.code", "Kürzel", "Code"],
	["project.status", "Status", "Status"],
	["project.start", "Beginn", "Start"],
	["project.end", "Ende", "End"],
	["project.lead", "Projektleitung", "Project lead"],
	["project.members", "Team", "Team"],
	["project.membersHint", "Mehrfachauswahl mit Strg/Cmd", "Multiple selection with Ctrl/Cmd"],
	["project.diagrams", "Diagramme", "Diagrams"],
	["project.noDiagrams", "Dieses Projekt hat noch keine Diagramme.", "This project has no diagrams yet."],
	["project.exportJson", "Projekt exportieren (JSON)", "Export project (JSON)"],
	["project.import", "Projekt importieren", "Import project"],
	["project.importHint", "JSON-Datei aus einem Projektexport wählen.", "Choose a JSON file from a project export."],
	["project.imported", "Projekt wurde importiert.", "Project has been imported."],
	["project.period", "Zeitraum", "Period"],
	["status.planned", "Geplant", "Planned"],
	["status.active", "Aktiv", "Active"],
	["status.review", "In Prüfung", "In review"],
	["status.completed", "Abgeschlossen", "Completed"],
	["status.archived", "Archiviert", "Archived"],

	// persons
	["person.title", "Personen", "People"],
	["person.new", "Neue Person", "New person"],
	["person.edit", "Person bearbeiten", "Edit person"],
	["person.firstName", "Vorname", "First name"],
	["person.lastName", "Nachname", "Last name"],
	["person.rank", "Titel / Anrede", "Title"],
	["person.jobTitle", "Funktion", "Job title"],
	["person.organization", "Organisation", "Organisation"],
	["person.email", "E-Mail", "E-mail"],
	["person.phone", "Telefon", "Phone"],
	["person.notes", "Notizen", "Notes"],
	["person.leads", "Leitet", "Leads"],
	["person.memberOf", "Arbeitet mit in", "Member of"],
	["person.owns", "Verantwortet Diagramme", "Responsible for diagrams"],
	["person.noInvolvement", "Keine Zuordnungen.", "No assignments."],

	// diagrams
	["diagram.title", "Diagramme", "Diagrams"],
	["diagram.new", "Neues Diagramm", "New diagram"],
	["diagram.edit", "Eigenschaften bearbeiten", "Edit properties"],
	["diagram.owner", "Verantwortlich", "Responsible"],
	["diagram.project", "Projekt", "Project"],
	["diagram.template", "Vorlage", "Template"],
	["diagram.shapes", "Formen", "Shapes"],
	["diagram.edges", "Verbindungen", "Connectors"],
	["diagram.revision", "Version", "Revision"],
	["diagram.openEditor", "Im Editor öffnen", "Open in editor"],
	["diagram.exportSvg", "Als SVG herunterladen", "Download as SVG"],
	["diagram.exportJson", "Als JSON herunterladen", "Download as JSON"],
	["diagram.exportDrawio", "Als draw.io herunterladen", "Download as draw.io"],
	["diagram.exportPptx", "Als PowerPoint herunterladen", "Download as PowerPoint"],
	["diagram.exportVsdx", "Als Visio herunterladen", "Download as Visio"],
	["project.exportJson", "Projekt als JSON", "Project as JSON"],
	["project.exportDrawio", "Alle Diagramme als draw.io", "All diagrams as draw.io"],
	["diagram.importDrawio", "draw.io importieren", "Import draw.io"],
	["diagram.importDrawioHint", "Datei aus draw.io / diagrams.net wählen (.drawio, .xml oder .drawio.svg). Jede Seite wird ein eigenes Diagramm.",
		"Choose a draw.io / diagrams.net file (.drawio, .xml or .drawio.svg). Each page becomes a diagram."],
	["diagram.importedFrom", "Importiert aus", "Imported from"],
	["diagram.imported", "draw.io-Datei wurde importiert.", "The draw.io file has been imported."],
	["diagram.importedPartial", "draw.io-Datei wurde importiert; einige Elemente (z. B. Verbindungen ohne Start oder Ziel) wurden übersprungen.",
		"The draw.io file has been imported; some elements (e.g. connectors without both ends) were skipped."],
	["template.blank", "Leer", "Blank"],
	["template.flowchart", "Flussdiagramm", "Flowchart"],
	["template.orgchart", "Organigramm", "Org chart"],
	["template.network", "Netzplan", "Network"],
	["template.builtin", "Mitgeliefert", "Built-in"],
	["template.custom", "Eigene Vorlagen", "Your templates"],

	// user templates
	// diagram type plugins
	["plugin.title", "Diagrammarten", "Diagram types"],
	["plugin.intro", "Diagrammarten werden als Plugins bereitgestellt. Ein Plugin bringt Formen, Verbinder-Stile und Beispielvorlagen mit – etwa für UML oder BPMN. Aktivierte Plugins erscheinen in der Formenpalette des Editors und bei der Vorlagenauswahl.",
		"Diagram types are provided as plugins. A plugin brings shapes, connector styles and example templates – for example for UML or BPMN. Enabled plugins appear in the editor's shape palette and in the template choice."],
	["plugin.install", "Plugin installieren", "Install plugin"],
	["plugin.installHint", "Plugin-Datei (.json, Format d-diagram-plugin/1). Ein vorhandenes eigenes Plugin mit derselben ID wird aktualisiert.",
		"Plugin file (.json, format d-diagram-plugin/1). An installed plugin with the same id is updated."],
	["plugin.file", "Plugin-Datei", "Plugin file"],
	["plugin.reload", "Neu laden", "Reload"],
	["plugin.reloadHint", "Plugin-Dateien neu einlesen", "Read the plugin files again"],
	["plugin.none", "Keine Plugins installiert.", "No plugins installed."],
	["plugin.loadErrors", "Diese Plugin-Dateien konnten nicht geladen werden", "These plugin files could not be loaded"],
	["plugin.version", "Version", "Version"],
	["plugin.id", "ID", "Id"],
	["plugin.author", "Autor", "Author"],
	["plugin.license", "Lizenz", "License"],
	["plugin.homepage", "Webseite", "Website"],
	["plugin.status", "Status", "Status"],
	["plugin.builtin", "Mitgeliefert", "Built-in"],
	["plugin.installed", "Installiert", "Installed"],
	["plugin.enabled", "Aktiv", "Enabled"],
	["plugin.disabledBadge", "Deaktiviert", "Disabled"],
	["plugin.enable", "Aktivieren", "Enable"],
	["plugin.disable", "Deaktivieren", "Disable"],
	["plugin.disabledHint", "Deaktivierte Plugins erscheinen nicht in der Palette und Vorlagenauswahl. Vorhandene Diagramme werden weiterhin korrekt dargestellt.",
		"Disabled plugins are not shown in the palette and template choice. Existing diagrams are still drawn correctly."],
	["plugin.uninstall", "Deinstallieren", "Uninstall"],
	["plugin.download", "Plugin-Datei", "Plugin file"],
	["plugin.shapes", "Formen", "shapes"],
	["plugin.connectors", "Verbinder", "connectors"],
	["plugin.templates", "Vorlagen", "Templates"],
	["plugin.usedIn", "Verwendet in", "Used in"],
	["plugin.usedInHint", "Diagrammen/Vorlagen", "diagrams/templates"],
	["plugin.flashInstalled", "Plugin wurde installiert und aktiviert.", "The plugin has been installed and enabled."],
	["plugin.updated", "Plugin wurde aktualisiert.", "The plugin has been updated."],
	["plugin.flashEnabled", "Plugin wurde aktiviert.", "The plugin has been enabled."],
	["plugin.flashDisabled", "Plugin wurde deaktiviert.", "The plugin has been disabled."],
	["plugin.reloaded", "Plugins wurden neu geladen.", "Plugins have been reloaded."],

	["tpl.title", "Vorlagen", "Templates"],
	["tpl.new", "Neue Vorlage", "New template"],
	["tpl.edit", "Vorlage bearbeiten", "Edit template"],
	["tpl.properties", "Eigenschaften", "Properties"],
	["tpl.openEditor", "Im Editor öffnen", "Open in editor"],
	["tpl.global", "Übergreifend", "Global"],
	["tpl.globalHint", "In allen Projekten nutzbar", "Usable in all projects"],
	["tpl.project", "Projektvorlage", "Project template"],
	["tpl.projectTemplates", "Projektvorlagen", "Project templates"],
	["tpl.scope", "Gültig für", "Available in"],
	["tpl.scopeHint", "Übergreifende Vorlagen stehen in jedem Projekt zur Auswahl, Projektvorlagen nur in ihrem Projekt.",
		"Global templates can be chosen in every project, project templates only in their project."],
	["tpl.base", "Ausgangsinhalt", "Start from"],
	["tpl.saveAs", "Als Vorlage speichern", "Save as template"],
	["tpl.saveAsHint", "Der aktuell gespeicherte Inhalt des Diagramms wird als Vorlage übernommen. Das Diagramm selbst bleibt unverändert.",
		"The diagram's saved content becomes the template. The diagram itself is not changed."],
	["tpl.use", "Diagramm daraus erstellen", "New diagram from template"],
	["tpl.chooseProject", "Projekt wählen", "Choose project"],
	["tpl.none", "Noch keine eigenen Vorlagen. Lege eine neue an oder speichere ein Diagramm als Vorlage.",
		"No templates yet. Create one or save a diagram as a template."],
	["tpl.noneProject", "Dieses Projekt hat noch keine eigenen Vorlagen.", "This project has no templates of its own yet."],
	["tpl.created", "Vorlage wurde angelegt.", "The template has been created."],
	["tpl.editorHint", "Du bearbeitest eine Vorlage. Neue Diagramme übernehmen den gespeicherten Stand.",
		"You are editing a template. New diagrams start with its saved content."],

	// editor
	["ed.shapes", "Formen", "Shapes"],
	["ed.basic", "Allgemein", "General"],
	["ed.flowchart", "Flussdiagramm", "Flowchart"],
	["ed.misc", "Sonstiges", "Misc"],
	["ed.format", "Format", "Format"],
	["ed.arrange", "Anordnen", "Arrange"],
	["ed.diagram", "Diagramm", "Diagram"],
	["ed.undo", "Rückgängig", "Undo"],
	["ed.redo", "Wiederholen", "Redo"],
	["ed.zoomIn", "Vergrößern", "Zoom in"],
	["ed.zoomOut", "Verkleinern", "Zoom out"],
	["ed.zoomFit", "Einpassen", "Fit"],
	["ed.zoomReset", "100 %", "100 %"],
	["ed.grid", "Raster", "Grid"],
	["ed.snap", "Am Raster ausrichten", "Snap to grid"],
	["ed.toFront", "Nach vorne", "Bring to front"],
	["ed.toBack", "Nach hinten", "Send to back"],
	["ed.fill", "Füllung", "Fill"],
	["ed.noFill", "Keine Füllung", "No fill"],
	["ed.stroke", "Linie", "Line"],
	["ed.strokeWidth", "Linienstärke", "Line width"],
	["ed.dashed", "Gestrichelt", "Dashed"],
	["ed.textColor", "Schriftfarbe", "Font colour"],
	["ed.fontSize", "Schriftgröße", "Font size"],
	["ed.bold", "Fett", "Bold"],
	["ed.italic", "Kursiv", "Italic"],
	["ed.opacity", "Deckkraft", "Opacity"],
	["ed.text", "Text", "Text"],
	["ed.label", "Beschriftung", "Label"],
	["ed.link", "Link", "Link"],
	["ed.position", "Position", "Position"],
	["ed.size", "Größe", "Size"],
	["ed.width", "Breite", "Width"],
	["ed.height", "Höhe", "Height"],
	["ed.routing", "Verlauf", "Routing"],
	["ed.straight", "Gerade", "Straight"],
	["ed.orthogonal", "Rechtwinklig", "Orthogonal"],
	["ed.curved", "Gebogen", "Curved"],
	["ed.startArrow", "Anfang", "Start"],
	["ed.endArrow", "Ende", "End"],
	["ed.arrowNone", "Keine", "None"],
	["ed.arrowArrow", "Pfeil", "Arrow"],
	["ed.arrowOpen", "Offen", "Open"],
	["ed.arrowDiamond", "Raute", "Diamond"],
	["ed.arrowCircle", "Kreis", "Circle"],
	["ed.arrowDot", "Punkt", "Dot"],
	["ed.arrowTriangle", "Dreieck (hohl)", "Triangle (hollow)"],
	["ed.arrowDiamondOpen", "Raute (hohl)", "Diamond (hollow)"],
	["ed.arrowEr", "ER (Krähenfuß)", "ER (crow's foot)"],
	["ed.arrow.erOne", "eins", "one"],
	["ed.arrow.erMandOne", "genau eins", "exactly one"],
	["ed.arrow.erMany", "viele", "many"],
	["ed.arrow.erOneMany", "eins bis viele", "one or many"],
	["ed.arrow.erZeroOne", "null oder eins", "zero or one"],
	["ed.arrow.erZeroMany", "null bis viele", "zero or many"],
	["ed.connectorPreset", "Verbinder-Stil für neue Verbindungen (erneut klicken: Standard). Ausgewählte Verbindungen werden angepasst.",
		"Connector style for new connectors (click again: default). Selected connectors are changed."],
	["ed.managePlugins", "Diagrammarten verwalten", "Manage diagram types"],
	["ed.background", "Hintergrund", "Background"],
	["ed.noSelection", "Nichts ausgewählt. Klicken Sie auf eine Form oder Verbindung, um sie zu formatieren.",
		"Nothing selected. Click a shape or connector to format it."],
	["ed.multiSelection", "Mehrere Elemente ausgewählt", "Several items selected"],
	["ed.saved", "Gespeichert", "Saved"],
	["ed.saving", "Speichert …", "Saving …"],
	["ed.unsaved", "Ungespeicherte Änderungen", "Unsaved changes"],
	["ed.saveFailed", "Speichern fehlgeschlagen", "Saving failed"],
	["ed.conflict", "Das Diagramm wurde inzwischen an anderer Stelle geändert. Seite neu laden?",
		"The diagram was changed elsewhere in the meantime. Reload the page?"],
	["ed.autosave", "Automatisch speichern", "Autosave"],
	["ed.exportPng", "PNG-Bild", "PNG image"],
	["ed.exportSvg", "SVG-Grafik", "SVG graphic"],
	["ed.exportJson", "JSON-Datei", "JSON file"],
	["ed.exportDrawio", "draw.io-Datei", "draw.io file"],
	["ed.exportPptx", "PowerPoint-Folie", "PowerPoint slide"],
	["ed.exportVsdx", "Visio-Zeichnung", "Visio drawing"],
	["ed.exportFailed", "Der Export ist fehlgeschlagen.", "The export failed."],
	["ed.importJson", "Importieren (JSON, draw.io) …", "Import (JSON, draw.io) …"],
	["ed.importPages", "Die Datei enthält mehrere Seiten; importiert wurde die erste. Alle Seiten lassen sich über die Projektseite importieren.",
		"The file has several pages; the first one was imported. Import all pages from the project page."],
	["ed.importSkipped", "Einige Elemente (z. B. Verbindungen ohne Start oder Ziel) wurden übersprungen.",
		"Some elements (e.g. connectors without both ends) were skipped."],
	["ed.importReplace", "Aktuellen Inhalt durch die Datei ersetzen?", "Replace the current content with the file?"],
	["ed.importFailed", "Die Datei konnte nicht gelesen werden.", "The file could not be read."],
	["ed.shortcuts", "Tastenkürzel", "Keyboard shortcuts"],
	["ed.leaveUnsaved", "Es gibt ungespeicherte Änderungen.", "There are unsaved changes."],
	["ed.newText", "Text", "Text"],
	["ed.editText", "Text bearbeiten", "Edit text"],
	["ed.nudge", "Auswahl verschieben (Shift: 10 px)", "Move selection (Shift: 10 px)"],
	["ed.zoom", "Zoomen", "Zoom"],
	["ed.pan", "Ansicht verschieben (auch mittlere Maustaste)", "Pan the view (or middle mouse button)"],
	["ed.deselect", "Auswahl aufheben / Bearbeiten beenden", "Clear selection / stop editing"],
	["ed.selectAll", "Alles auswählen", "Select all"],
	["ed.copy", "Kopieren", "Copy"],
	["ed.paste", "Einfügen", "Paste"],
	["ed.hintConnect", "Tipp: Ziehen Sie einen blauen Pfeil auf eine andere Form, um sie zu verbinden. Ein Klick auf den Pfeil legt eine verbundene Kopie an.",
		"Tip: drag a blue arrow onto another shape to connect them. Clicking the arrow adds a connected copy."],

	// shape names
	["shape.rectangle", "Rechteck", "Rectangle"],
	["shape.rounded", "Abgerundet", "Rounded"],
	["shape.ellipse", "Ellipse", "Ellipse"],
	["shape.diamond", "Entscheidung", "Decision"],
	["shape.triangle", "Dreieck", "Triangle"],
	["shape.hexagon", "Sechseck", "Hexagon"],
	["shape.parallelogram", "Ein-/Ausgabe", "Input/output"],
	["shape.terminator", "Start/Ende", "Start/end"],
	["shape.process", "Unterprozess", "Subprocess"],
	["shape.document", "Dokument", "Document"],
	["shape.cylinder", "Datenbank", "Database"],
	["shape.cloud", "Wolke", "Cloud"],
	["shape.note", "Notiz", "Note"],
	["shape.actor", "Akteur", "Actor"],
	["shape.text", "Text", "Text"],

	// help
	["help.title", "Hilfe", "Help"],
	["help.contents", "Inhalt", "Contents"],

	// errors
	["error.title", "Fehler", "Error"],
	["error.required", "Pflichtfeld", "Required field"],
	["error.tooLong", "Eingabe ist zu lang", "Input is too long"],
	["error.email", "Ungültige E-Mail-Adresse", "Invalid e-mail address"],
	["error.date", "Ungültiges Datum (JJJJ-MM-TT)", "Invalid date (YYYY-MM-DD)"],
	["error.endBeforeStart", "Das Ende liegt vor dem Beginn", "End is before start"],
	["error.invalidValue", "Ungültiger Wert", "Invalid value"],
	["error.duplicateCode", "Kürzel ist bereits vergeben", "Code is already in use"],
	["error.unknownPerson", "Unbekannte Person", "Unknown person"],
	["error.importFormat", "Unbekanntes Dateiformat", "Unknown file format"],
	["error.tooManyShapes", "Zu viele Elemente im Diagramm", "Too many items in the diagram"],
	["error.color", "Ungültige Farbe", "Invalid colour"],
	["error.shapeType", "Ungültiger Formtyp", "Invalid shape type"],
	["error.pluginFormat", "Keine gültige Plugin-Datei (JSON im Format d-diagram-plugin/1 erwartet)", "Not a valid plugin file (JSON in format d-diagram-plugin/1 expected)"],
	["error.pluginTooLarge", "Plugin ist zu groß", "Plugin is too large"],
	["error.pluginId", "Ungültige Plugin-ID (Kleinbuchstaben, Ziffern, Bindestrich; beginnt mit Buchstabe)", "Invalid plugin id (lower-case letters, digits, hyphen; starts with a letter)"],
	["error.pluginEmpty", "Plugin enthält weder Formen noch Verbinder", "Plugin contains neither shapes nor connectors"],
	["error.pluginShape", "Ungültige Form im Plugin", "Invalid shape in plugin"],
	["error.pluginConnector", "Ungültiger Verbinder im Plugin", "Invalid connector in plugin"],
	["error.pluginGroup", "Ungültige Palettengruppe im Plugin", "Invalid palette group in plugin"],
	["error.pluginTemplate", "Ungültige Vorlage im Plugin", "Invalid template in plugin"],
	["error.pluginPath", "Ungültiger Pfad einer Form", "Invalid shape path"],
	["error.pluginFormula", "Ungültige Formel", "Invalid formula"],
	["error.pluginBuiltinId", "Diese ID gehört zu einem mitgelieferten Plugin", "This id belongs to a built-in plugin"],
	["error.pluginBuiltin", "Mitgelieferte Plugins können nur deaktiviert werden", "Built-in plugins can only be disabled"],
	["error.notFound.plugin", "Plugin nicht gefunden", "Plugin not found"],
	["error.shapeId", "Ungültige oder doppelte Element-ID", "Invalid or duplicate item id"],
	["error.geometry", "Ungültige Position oder Größe", "Invalid position or size"],
	["error.edgeEnds", "Verbindung ohne gültige Formen", "Connector without valid shapes"],
	["error.revisionConflict", "Das Diagramm wurde inzwischen geändert", "The diagram has been changed in the meantime"],
	["error.notFound.person", "Person nicht gefunden", "Person not found"],
	["error.notFound.project", "Projekt nicht gefunden", "Project not found"],
	["error.notFound.diagram", "Diagramm nicht gefunden", "Diagram not found"],
	["error.notFound.template", "Vorlage nicht gefunden", "Template not found"],
	["error.unknownTemplate", "Vorlage ist in diesem Projekt nicht verfügbar", "Template is not available in this project"],
	["error.unknownProject", "Unbekanntes Projekt", "Unknown project"],
	["error.notFound.page", "Seite nicht gefunden", "Page not found"],
	["error.forbidden", "Anfrage abgelehnt", "Request rejected"],
	["error.internal", "Ein interner Fehler ist aufgetreten", "An internal error occurred"],
	["error.badRequest", "Ungültige Anfrage", "Bad request"],

	// activity log
	["event.created", "angelegt", "created"],
	["event.updated", "geändert", "updated"],
	["event.saved", "gespeichert", "saved"],
	["event.deleted", "gelöscht", "deleted"],
	["event.duplicated", "dupliziert", "duplicated"],
	["event.imported", "importiert", "imported"],
	["entity.person", "Person", "Person"],
	["entity.project", "Projekt", "Project"],
	["entity.diagram", "Diagramm", "Diagram"],
	["entity.template", "Vorlage", "Template"],
	["entity.plugin", "Diagrammart", "Diagram type"],
	["event.installed", "installiert", "installed"],
	["event.enabled", "aktiviert", "enabled"],
	["event.disabled", "deaktiviert", "disabled"],
	["entity.task", "Aufgabe", "Task"],
	["entity.comment", "Kommentar", "Comment"],
	["entity.attachment", "Anhang", "Attachment"],

	// tasks
	["task.title", "Titel", "Title"],
	["task.title.plural", "Aufgaben", "Tasks"],
	["task.add", "Hinzufügen", "Add"],
	["task.titlePlaceholder", "Neue Aufgabe …", "New task …"],
	["task.descriptionPlaceholder", "Beschreibung (optional)", "Description (optional)"],
	["task.assignee", "Zuständig", "Assignee"],
	["task.noAssignee", "– niemand zuständig –", "– no assignee –"],
	["task.dueDate", "Fällig am", "Due date"],
	["task.priority", "Priorität", "Priority"],
	["task.priority.low", "Niedrig", "Low"],
	["task.priority.normal", "Normal", "Normal"],
	["task.priority.high", "Hoch", "High"],
	["task.status", "Status", "Status"],
	["task.status.open", "Offen", "Open"],
	["task.status.inProgress", "In Arbeit", "In progress"],
	["task.status.done", "Erledigt", "Done"],
	["task.diagram", "Diagramm", "Diagram"],
	["task.wholeProject", "Ganzes Projekt", "Whole project"],
	["task.none", "Noch keine Aufgaben.", "No tasks yet."],
	["task.markDone", "Als erledigt markieren", "Mark as done"],
	["task.reopen", "Wieder öffnen", "Reopen"],
	["task.openCount", "Offene Aufgaben", "Open tasks"],
	["task.overdue", "Überfällige Aufgaben", "Overdue tasks"],
	["task.assigned", "Zugewiesene Aufgaben", "Assigned tasks"],
	["confirm.deleteTask", "Aufgabe löschen?", "Delete task?"],

	// comments
	["comment.title.plural", "Kommentare", "Comments"],
	["comment.placeholder", "Kommentar schreiben …", "Write a comment …"],
	["comment.text", "Kommentar", "Comment"],
	["comment.author", "Verfasser", "Author"],
	["comment.noAuthor", "– ohne Namen –", "– anonymous –"],
	["comment.add", "Senden", "Post"],
	["comment.none", "Noch keine Kommentare.", "No comments yet."],
	["comment.unknownAuthor", "Unbekannt", "Unknown"],
	["comment.edited", "bearbeitet", "edited"],
	["confirm.deleteComment", "Kommentar löschen?", "Delete comment?"],

	["action.more", "Weitere Aktionen", "More actions"],
	["common.loading", "Wird geladen …", "Loading …"],
	["error.unknownDiagram", "Das Diagramm gehört nicht zu diesem Projekt", "The diagram does not belong to this project"],
	["error.unknownElement", "Element nicht gefunden – bitte zuerst speichern", "Element not found – please save first"],
	["error.fileTooLarge", "Datei ist zu groß (höchstens 15 MB)", "File is too large (at most 15 MB)"],
	["error.tooManyAttachments", "Zu viele Anhänge an diesem Element", "Too many attachments on this element"],
	["error.notFound.task", "Aufgabe nicht gefunden", "Task not found"],
	["error.notFound.comment", "Kommentar nicht gefunden", "Comment not found"],
	["error.notFound.attachment", "Anhang nicht gefunden", "Attachment not found"],

	// editor: notes, attachments, collaboration
	["ed.collab", "Aufgaben und Kommentare", "Tasks and comments"],
	["ed.notes", "Notizen", "Notes"],
	["ed.notesPlaceholder", "Notizen zu diesem Element …", "Notes on this element …"],
	["ed.attachments", "Anhänge", "Attachments"],
	["ed.attachAdd", "Datei anhängen", "Attach file"],
	["ed.attachHint", "Höchstens 15 MB je Datei. Ungespeicherte Änderungen werden vorher gespeichert.", "At most 15 MB per file. Unsaved changes are saved first."],
	["ed.attachUploading", "Wird hochgeladen …", "Uploading …"],
	["ed.attachFailed", "Anhang fehlgeschlagen", "Attachment failed"],
	["ed.attachDeleteConfirm", "Anhang „%s“ löschen?", "Delete attachment “%s”?"],
	["ed.orphanAttachments", "Anhänge ohne Element", "Attachments without element"],
	["ed.orphanHint", "Ihr Element wurde gelöscht. Mit Rückgängig kommt es zurück.", "Their element was deleted. Undo brings it back."],
];

private __gshared string[string][string] tables;

shared static this()
{
	foreach (ref e; entries)
	{
		tables["de"][e[0]] = e[1];
		tables["en"][e[0]] = e[2];
	}
}

/// Translator bound to one language.
struct Translator
{
	string lang = "de";

	string opCall(string key) const
	{
		if (auto t = lang in tables)
			if (auto v = key in *t)
				return *v;
		return key;
	}

	/// All texts with the given key prefix (for the editor's JSON bundle).
	string[string] withPrefix(string[] prefixes...) const
	{
		string[string] r;
		foreach (k, v; tables[lang])
			foreach (p; prefixes)
				if (k.startsWith(p))
					r[k] = v;
		return r;
	}
}

/// Picks the language: explicit value → cookie → Accept-Language → default.
string chooseLanguage(string explicit, string cookie, string acceptLanguage, string fallback)
{
	bool ok(string l)
	{
		foreach (s; supportedLanguages)
			if (s == l)
				return true;
		return false;
	}

	if (ok(explicit))
		return explicit;
	if (ok(cookie))
		return cookie;
	foreach (part; acceptLanguage.split(","))
	{
		auto tag = part.strip.toLower;
		auto semi = tag.indexOf(';');
		if (semi >= 0)
			tag = tag[0 .. semi];
		if (tag.length >= 2 && ok(tag[0 .. 2]))
			return tag[0 .. 2];
	}
	return ok(fallback) ? fallback : "de";
}

unittest
{
	auto t = Translator("en");
	assert(t("nav.projects") == "Projects");
	assert(Translator("de")("nav.projects") == "Projekte");
	assert(t("missing.key") == "missing.key");
	assert(chooseLanguage("", "", "en-US,en;q=0.9,de;q=0.8", "de") == "en");
	assert(chooseLanguage("de", "en", "en", "en") == "de");
	assert(chooseLanguage("", "", "fr", "en") == "en");
	assert(t.withPrefix("shape.").length == 15);
	// every key exists in both languages
	foreach (ref e; entries)
		assert(e[1].length && e[2].length, e[0]);
}
