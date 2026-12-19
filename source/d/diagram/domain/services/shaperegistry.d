/// Catalog of the installed diagram type plugins and their compiled shapes.
/// Geometry, SVG rendering and the exporters look up plugin shapes (Shape.type)
/// here; the plugin use cases keep it up to date.
module d.diagram.domain.services.shaperegistry;

import d.diagram.domain.entities.plugin;
import d.diagram.domain.enumerations;
import d.diagram.domain.services.shapeformula;
import d.diagram.domain.services.shapepaths;
import d.diagram.domain.types;

/// Placement of a shape's text in page coordinates.
struct TextBox
{
	double x, y, w, h;
	string align_ = "center"; // left | center | right
	string valign = "middle"; // top | middle | bottom

	/// True if the box lies within the shape (otherwise e.g. a label below it).
	bool inside(const ref Shape s) const pure nothrow @safe
	{
		return x >= s.x - 0.5 && y >= s.y - 0.5 && x + w <= s.x + s.w + 0.5 && y + h <= s.y + s.h + 0.5;
	}
}

private struct CompiledPath
{
	ShapeFormulaPath path;
	PathFill fill;
	bool dashed;
}

/// A plugin shape ready for drawing.
final class ShapeDef
{
	string type;
	string pluginId;
	ShapeKind base;
	string drawio;
	private CompiledPath[] compiled;
	private Formula tx, ty, tw, th;
	string align_, valign;

	this(const ref DiagramPlugin p, const ref PluginShape s) @safe
	{
		type = p.shapeType(s.id);
		pluginId = p.id;
		base = s.base;
		drawio = s.drawio;
		foreach (ref pp; s.paths)
			compiled ~= CompiledPath(parseShapePath(pp.d), pp.fill, pp.dashed);
		tx = parseFormula(s.text.x);
		ty = parseFormula(s.text.y);
		tw = parseFormula(s.text.w);
		th = parseFormula(s.text.h);
		align_ = s.text.align_;
		valign = s.text.valign;
	}

	/// Paths in shape-local coordinates.
	ShapePath[] paths(double w, double h) const @safe
	{
		ShapePath[] r;
		foreach (ref c; compiled)
			r ~= ShapePath(c.path.eval(w, h), c.fill != PathFill.none, c.fill == PathFill.stroke, c.dashed);
		return r;
	}

	TextBox textBox(const ref Shape s) const pure nothrow @safe
	{
		return TextBox(s.x + tx.eval(s.w, s.h), s.y + ty.eval(s.w, s.h), tw.eval(s.w, s.h), th.eval(s.w, s.h), align_, valign);
	}
}

private __gshared DiagramPlugin[] installed;
private __gshared ShapeDef[string] defs;

/// Replaces the catalog. Plugins that fail to compile are skipped.
void registerPlugins(DiagramPlugin[] plugins) @trusted
{
	ShapeDef[string] d;
	DiagramPlugin[] ok;
	foreach (ref p; plugins)
	{
		try
		{
			ShapeDef[] list;
			foreach (ref s; p.shapes)
				list ~= new ShapeDef(p, s);
			foreach (x; list)
				d[x.type] = x;
			ok ~= p;
		}
		catch (Exception)
			continue;
	}
	defs = d;
	installed = ok;
}

/// All installed plugins (enabled or not).
const(DiagramPlugin)[] registeredPlugins() @trusted nothrow
{
	return installed;
}

/// Compiled definition of a plugin shape type, or null (unknown or empty type).
const(ShapeDef) findShapeDef(string type) @trusted nothrow
{
	if (!type.length)
		return null;
	if (auto p = type in defs)
		return *p;
	return null;
}

/// Installed plugin by id, or null.
const(DiagramPlugin)* findPlugin(string id) @trusted nothrow
{
	foreach (ref p; installed)
		if (p.id == id)
			return &p;
	return null;
}

/// Text area of any shape: plugin definition, actor label below the figure, or the shape itself.
TextBox shapeTextBox(const ref Shape s) @safe nothrow
{
	import std.algorithm : max;

	if (auto def = findShapeDef(s.type))
		return def.textBox(s);
	if (s.kind == ShapeKind.actor)
	{
		immutable tw = max(s.w * 3, 120.0);
		// first line centred at y + h + fontSize, further lines below
		return TextBox(s.x + s.w / 2 - tw / 2, s.y + s.h + s.fontSize * 0.4 - 4, tw, max(s.fontSize * 2.4, 30.0), "center", "top");
	}
	return TextBox(s.x, s.y, s.w, s.h);
}

/// Bounds of a shape including text placed outside of it: [x0, y0, x1, y1].
double[4] shapeExtent(const ref Shape s) @safe nothrow
{
	import std.algorithm : max, min;

	double[4] b = [s.x, s.y, s.x + s.w, s.y + s.h];
	if (!s.text.length)
		return b;
	auto t = shapeTextBox(s);
	if (s.kind == ShapeKind.actor && !findShapeDef(s.type))
		return [b[0], b[1], b[2], max(b[3], s.y + s.h + s.fontSize * 2)];
	if (t.inside(s))
		return b;
	return [min(b[0], t.x), min(b[1], t.y), max(b[2], t.x + t.w), max(b[3], t.y + t.h)];
}

unittest
{
	DiagramPlugin p;
	p.id = "t";
	p.name = LocalizedText("T", "T");
	p.shapes = [PluginShape("box", LocalizedText("Box"), ShapeKind.rectangle)];
	p.shapes[0].paths = [PluginPath("R 0 0 w h 0"), PluginPath("M 0 20 H w", PathFill.none)];
	p.shapes[0].text = PluginTextArea("0", "0", "w", "20", "center", "middle");
	registerPlugins([p]);
	auto def = findShapeDef("t.box");
	assert(def !is null && findShapeDef("t.nope") is null && findShapeDef("") is null);
	auto s = Shape("s", ShapeKind.rectangle, 10, 10, 100, 60);
	s.type = "t.box";
	auto tb = shapeTextBox(s);
	assert(tb.x == 10 && tb.y == 10 && tb.w == 100 && tb.h == 20 && tb.inside(s));
	auto ps = shapePaths(s);
	assert(ps.length == 2 && !ps[1].filled && ps[1].segs[1].pts[0] == [100.0, 20.0]);
	assert(findPlugin("t") !is null);
	registerPlugins(null);
	assert(findShapeDef("t.box") is null);
}
