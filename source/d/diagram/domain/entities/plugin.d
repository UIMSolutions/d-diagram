/// A diagram type plugin (e.g. UML, BPMN): shapes, connector styles, palette
/// groups and example templates, described declaratively (see docs/plugins.md).
module d.diagram.domain.entities.plugin;

import std.algorithm : canFind;

import d.diagram.domain.enumerations;
import d.diagram.domain.exceptions;
import d.diagram.domain.types;

enum maxPluginShapes = 300;
enum maxPluginConnectors = 100;
enum maxPluginTemplates = 50;
enum maxShapePaths = 20;

/// Text in German and English; falls back to the other language.
struct LocalizedText
{
	string de;
	string en;

	string get(string lang) const pure nothrow @safe
	{
		if (lang == "de")
			return de.length ? de : en;
		return en.length ? en : de;
	}

	bool empty() const pure nothrow @safe
	{
		return !de.length && !en.length;
	}
}

/// How a path of a plugin shape is filled.
enum PathFill : string
{
	shape = "shape", // with the shape's fill colour
	none = "none", // stroke only
	stroke = "stroke", // with the stroke colour (black symbols)
}

/// One outline, detail line or symbol of a plugin shape.
struct PluginPath
{
	string d;
	PathFill fill = PathFill.shape;
	bool dashed;
}

/// Text area of a shape in shape-local formulas, with alignment.
struct PluginTextArea
{
	string x = "0";
	string y = "0";
	string w = "w";
	string h = "h";
	string align_ = "center"; // left | center | right
	string valign = "middle"; // top | middle | bottom
}

/// Default formatting of a new shape.
struct ShapeStyle
{
	string fill = "#ffffff";
	string stroke = "#1f2937";
	double strokeWidth = 1.5;
	bool dashed;
	string textColor = "#1f2937";
	int fontSize = 14;
	bool bold;
	bool italic;
	double opacity = 1;
}

struct PluginShape
{
	string id;
	LocalizedText name;
	/// Built-in kind used for connector anchors and as fallback when the plugin is missing.
	ShapeKind base = ShapeKind.rectangle;
	double w = 120;
	double h = 60;
	PluginPath[] paths;
	PluginTextArea text;
	ShapeStyle style;
	/// Default text of a new shape.
	LocalizedText label;
	/// Optional draw.io style used by the draw.io export.
	string drawio;
}

/// Preset for connectors (e.g. UML generalization, BPMN message flow).
struct PluginConnector
{
	string id;
	LocalizedText name;
	EdgeRouting routing = EdgeRouting.orthogonal;
	ArrowHead startArrow = ArrowHead.none;
	ArrowHead endArrow = ArrowHead.arrow;
	bool dashed;
	double strokeWidth = 1.5;
	LocalizedText label;
}

/// Palette section: shapes and connectors shown together.
struct PluginGroup
{
	string id;
	LocalizedText name;
	string[] shapes;
	string[] connectors;
}

/// Example content offered when creating a diagram.
struct PluginTemplate
{
	string id;
	LocalizedText name;
	LocalizedText description;
	DiagramDocument documentDe;
	DiagramDocument documentEn;

	ref const(DiagramDocument) document(string lang) const pure nothrow @safe return
	{
		if (lang == "de")
			return documentDe.shapes.length ? documentDe : documentEn;
		return documentEn.shapes.length ? documentEn : documentDe;
	}
}

struct DiagramPlugin
{
	string id;
	string version_ = "1.0.0";
	LocalizedText name;
	LocalizedText description;
	string author;
	string homepage;
	string license;
	/// Tabler icon name for lists, e.g. "schema".
	string icon = "puzzle";
	PluginGroup[] groups;
	PluginShape[] shapes;
	PluginConnector[] connectors;
	PluginTemplate[] templates;

	/// Shipped with the application (cannot be uninstalled).
	bool builtin;
	bool enabled = true;

	/// Shape type stored in Shape.type, e.g. "uml.class".
	string shapeType(string shapeId) const pure @safe
	{
		return id ~ "." ~ shapeId;
	}

	const(PluginShape)* findShape(string shapeId) const pure nothrow @safe return
	{
		foreach (i; 0 .. shapes.length)
			if (shapes[i].id == shapeId)
				return &shapes[i];
		return null;
	}

	const(PluginTemplate)* findTemplate(string templateId) const pure nothrow @safe return
	{
		foreach (i; 0 .. templates.length)
			if (templates[i].id == templateId)
				return &templates[i];
		return null;
	}

	/// Checks ids, limits, colors and compiles all formulas (throws ValidationException).
	void validate() const @safe
	{
		import d.diagram.domain.services.shapeformula : parseFormula, parseShapePath;

		if (!isPluginId(id))
			throw new ValidationException("id", "error.pluginId", id);
		if (name.empty)
			throw new ValidationException("name", "error.required");
		if (version_.length > 30 || author.length > 200 || homepage.length > 500 || license.length > 100
				|| name.de.length > 80 || name.en.length > 80 || description.de.length > 2000 || description.en.length > 2000)
			throw new ValidationException("plugin", "error.tooLong");
		if (!shapes.length && !connectors.length)
			throw new ValidationException("plugin", "error.pluginEmpty");
		if (shapes.length > maxPluginShapes || connectors.length > maxPluginConnectors || templates.length > maxPluginTemplates)
			throw new ValidationException("plugin", "error.pluginTooLarge");
		string[] seen;
		foreach (ref s; shapes)
		{
			if (!isPluginId(s.id) || seen.canFind(s.id))
				throw new ValidationException("shapes", "error.pluginShape", s.id);
			seen ~= s.id;
			if (s.base == ShapeKind.text || s.base == ShapeKind.actor)
				throw new ValidationException("shapes", "error.pluginShape", s.id ~ ": base");
			if (!(s.w >= 4 && s.w <= 2000 && s.h >= 4 && s.h <= 2000))
				throw new ValidationException("shapes", "error.pluginShape", s.id ~ ": size");
			if (!s.paths.length || s.paths.length > maxShapePaths)
				throw new ValidationException("shapes", "error.pluginShape", s.id ~ ": paths");
			foreach (ref p; s.paths)
				parseShapePath(p.d);
			foreach (f; [s.text.x, s.text.y, s.text.w, s.text.h])
				parseFormula(f);
			if (!["left", "center", "right"].canFind(s.text.align_) || !["top", "middle", "bottom"].canFind(s.text.valign))
				throw new ValidationException("shapes", "error.pluginShape", s.id ~ ": text");
			if (!(s.style.opacity >= 0.05 && s.style.opacity <= 1))
				throw new ValidationException("shapes", "error.pluginShape", s.id ~ ": opacity");
			if (!s.style.fill.isValidColor || !s.style.stroke.isValidColor || !s.style.textColor.isValidColor)
				throw new ValidationException("shapes", "error.color", s.id);
			if (s.label.de.length > maxText || s.label.en.length > maxText || s.drawio.length > 2000)
				throw new ValidationException("shapes", "error.tooLong", s.id);
		}
		string[] cseen;
		foreach (ref c; connectors)
		{
			if (!isPluginId(c.id) || cseen.canFind(c.id))
				throw new ValidationException("connectors", "error.pluginConnector", c.id);
			cseen ~= c.id;
		}
		string[] gseen;
		foreach (ref g; groups)
		{
			if (!isPluginId(g.id) || gseen.canFind(g.id))
				throw new ValidationException("groups", "error.pluginGroup", g.id);
			gseen ~= g.id;
			foreach (s; g.shapes)
				if (!seen.canFind(s))
					throw new ValidationException("groups", "error.pluginGroup", g.id ~ ": " ~ s);
			foreach (c; g.connectors)
				if (!cseen.canFind(c))
					throw new ValidationException("groups", "error.pluginGroup", g.id ~ ": " ~ c);
		}
		string[] tseen;
		foreach (ref t; templates)
		{
			if (!isPluginId(t.id) || tseen.canFind(t.id) || t.name.empty)
				throw new ValidationException("templates", "error.pluginTemplate", t.id);
			tseen ~= t.id;
			foreach (ref const src; [t.documentDe, t.documentEn])
			{
				auto doc = DiagramDocument(src.shapes.dup, src.edges.dup, src.background, src.grid, src.gridSize);
				try
					doc.validate();
				catch (ValidationException e)
					throw new ValidationException("templates", "error.pluginTemplate", t.id ~ ": " ~ e.msg);
			}
		}
	}
}

/// Lower-case id: letter, then letters, digits or '-' (max. 32).
bool isPluginId(string s) pure nothrow @safe
{
	if (!s.length || s.length > 32 || !(s[0] >= 'a' && s[0] <= 'z'))
		return false;
	foreach (c; s)
		if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-'))
			return false;
	return true;
}

unittest
{
	DiagramPlugin p;
	p.id = "uml";
	p.name = LocalizedText("UML", "UML");
	p.shapes = [PluginShape("class", LocalizedText("Klasse", "Class"))];
	p.shapes[0].paths = [PluginPath("R 0 0 w h 0"), PluginPath("M 0 26 H w", PathFill.none)];
	p.connectors = [PluginConnector("generalization")];
	p.groups = [PluginGroup("class", LocalizedText("Klassen", "Classes"), ["class"], ["generalization"])];
	p.validate();
	assert(p.shapeType("class") == "uml.class" && p.findShape("class") !is null);
	assert(p.name.get("en") == "UML" && LocalizedText("", "x").get("de") == "x");

	auto bad = p;
	bad.groups = [PluginGroup("g", LocalizedText("G"), ["nope"])];
	try
	{
		bad.validate();
		assert(false);
	}
	catch (ValidationException e)
		assert(e.key == "error.pluginGroup");
	bad = p;
	bad.shapes = [PluginShape("x", LocalizedText("X"))];
	bad.shapes[0].paths = [PluginPath("M 0 0 L w")];
	try
	{
		bad.validate();
		assert(false);
	}
	catch (ValidationException e)
		assert(e.key == "error.pluginPath");
	assert(isPluginId("bpmn-2") && !isPluginId("Bpmn") && !isPluginId("2x") && !isPluginId("a.b"));
}
