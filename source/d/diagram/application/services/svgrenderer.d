/// Server-side SVG rendering of a diagram (export, previews).
module d.diagram.application.services.svgrenderer;

import std.array : appender, split;
import std.format : format;

import d.diagram.domain;
import d.diagram.ports.services;

/// Escapes text for XML content and attributes.
string xmlEscape(string s) pure @safe
{
	auto a = appender!string;
	foreach (dchar c; s)
	{
		switch (c)
		{
		case '<': a ~= "&lt;"; break;
		case '>': a ~= "&gt;"; break;
		case '&': a ~= "&amp;"; break;
		case '"': a ~= "&quot;"; break;
		case '\'': a ~= "&#39;"; break;
		default: a ~= c;
		}
	}
	return a[];
}

private string markerId(ArrowHead h, string color, bool start) @safe
{
	return format("m-%s-%s-%s", cast(string) h, color[1 .. $], start ? "s" : "e");
}

private string markerDef(ArrowHead h, string color, bool start) @safe
{
	string shape;
	double cx;
	if (auto er = erMarkerPath(h, cx))
	{
		shape = format(`<path d="%s" fill="none" stroke="%s" stroke-width="1.3"/>`, er, color);
		if (cx > 0)
			shape ~= format(`<circle cx="%s" cy="6" r="3.5" fill="#ffffff" stroke="%s" stroke-width="1.3"/>`, cx, color);
		return format(`<marker id="%s" viewBox="0 0 20 12" refX="20" refY="6" markerWidth="20" markerHeight="12" orient="%s" markerUnits="userSpaceOnUse">%s</marker>`,
				markerId(h, color, start), start ? "auto-start-reverse" : "auto", shape);
	}
	switch (h)
	{
	default:
	case ArrowHead.none: return "";
	case ArrowHead.arrow: shape = format(`<path d="M0 0L10 5L0 10Z" fill="%s"/>`, color); break;
	case ArrowHead.open: shape = format(`<path d="M0 0L10 5L0 10" fill="none" stroke="%s" stroke-width="1.5"/>`, color); break;
	case ArrowHead.diamond: shape = format(`<path d="M0 5L5 0L10 5L5 10Z" fill="%s"/>`, color); break;
	case ArrowHead.circle: shape = format(`<circle cx="5" cy="5" r="4" fill="#ffffff" stroke="%s" stroke-width="1.5"/>`, color); break;
	case ArrowHead.dot: shape = format(`<circle cx="5" cy="5" r="3.5" fill="%s"/>`, color); break;
	case ArrowHead.triangle: shape = format(`<path d="M1 1L10 5L1 9Z" fill="#ffffff" stroke="%s" stroke-width="1.2"/>`, color); break;
	case ArrowHead.diamondOpen: shape = format(`<path d="M0.5 5L5 1L9.5 5L5 9Z" fill="#ffffff" stroke="%s" stroke-width="1.2"/>`, color); break;
	}
	return format(`<marker id="%s" viewBox="0 0 10 10" refX="%s" refY="5" markerWidth="9" markerHeight="9" orient="%s" markerUnits="userSpaceOnUse">%s</marker>`,
			markerId(h, color, start), h == ArrowHead.circle || h == ArrowHead.dot ? "5" : h == ArrowHead.diamondOpen ? "9.5" : "9", start ? "auto-start-reverse" : "auto", shape);
}

/// Greedy word wrap with an average glyph width (same heuristic as editor.js).
string[] wrapLines(string text, double maxWidth, int fontSize) @safe
{
	import std.algorithm : max;
	import std.conv : to;
	import std.utf : count;

	immutable maxChars = max(1, cast(int)(maxWidth / (fontSize * 0.56)));
	string[] result;
	foreach (para; text.split("\n"))
	{
		string line;
		foreach (word; para.split(" "))
		{
			dstring w = word.to!dstring;
			while (w.length > maxChars)
			{
				if (line.length)
				{
					result ~= line;
					line = null;
				}
				result ~= w[0 .. maxChars].to!string;
				w = w[maxChars .. $];
			}
			auto ws = w.to!string;
			if (!line.length)
				line = ws;
			else if (line.count + 1 + w.length <= maxChars)
				line ~= " " ~ ws;
			else
			{
				result ~= line;
				line = ws;
			}
		}
		result ~= line;
	}
	return result;
}

/// SVG `<text>` with one `<tspan>` per line, centred at (cx, cy); wraps if maxWidth > 0.
string textBlock(string text, double cx, double cy, int fontSize, string color, bool bold, bool italic, double maxWidth = 0,
		string anchor = "middle") @safe
{
	if (!text.length)
		return "";
	auto lines = maxWidth > 0 ? wrapLines(text, maxWidth, fontSize) : text.split("\n");
	immutable lh = fontSize * 1.2;
	immutable top = cy - (lines.length - 1) * lh / 2;
	auto a = appender!string;
	a ~= format(`<text x="%s" y="%s" font-family="Inter, Segoe UI, Helvetica, Arial, sans-serif" font-size="%s" fill="%s" text-anchor="%s" dominant-baseline="central"%s%s>`,
			cx, top, fontSize, color, anchor, bold ? ` font-weight="bold"` : "", italic ? ` font-style="italic"` : "");
	foreach (i, l; lines)
		a ~= format(`<tspan x="%s" dy="%s">%s</tspan>`, cx, i == 0 ? 0 : lh, xmlEscape(l));
	a ~= "</text>";
	return a[];
}

/// Paths of a plugin shape, one element each (fill mode and dashes per path).
string pluginShapeSvg(const ShapeDef def, const ref Shape s) @safe
{
	string r;
	immutable strokeColor = s.stroke == "none" ? "#000000" : s.stroke;
	foreach (p; def.paths(s.w, s.h))
	{
		auto fill = !p.filled ? "none" : p.strokeFill ? strokeColor : s.fill;
		r ~= format(`<path d="%s" fill="%s" stroke="%s" stroke-width="%s"%s/>`, segsToSvg(p.segs, s.x, s.y), fill,
				s.stroke, s.strokeWidth, s.dashed || p.dashed ? ` stroke-dasharray="6 4"` : "");
	}
	return r;
}

/// Text of a shape inside its text area (same placement as editor.js).
string shapeText(const ref Shape s) @safe
{
	import std.algorithm : max;

	if (!s.text.length)
		return "";
	auto t = shapeTextBox(s);
	immutable wrapW = max(t.w - 10, 10.0);
	auto lines = wrapLines(s.text, wrapW, s.fontSize);
	immutable lh = s.fontSize * 1.2, block = lines.length * lh;
	double cy = t.y + t.h / 2;
	if (t.valign == "top")
		cy = t.y + 4 + block / 2;
	else if (t.valign == "bottom")
		cy = t.y + t.h - 4 - block / 2;
	double x = t.x + t.w / 2;
	string anchor = "middle";
	if (t.align_ == "left")
	{
		x = t.x + 5;
		anchor = "start";
	}
	else if (t.align_ == "right")
	{
		x = t.x + t.w - 5;
		anchor = "end";
	}
	return textBlock(s.text, x, cy, s.fontSize, s.textColor, s.bold, s.italic, wrapW, anchor);
}

class SvgRenderer : IDiagramRenderer
{
	string toSvg(const ref Diagram d, double padding = 20)
	{
		auto doc = &d.document;
		auto b = doc.bounds;
		if (!doc.shapes.length)
			b = [0, 0, 200, 100];
		foreach (ref s; doc.shapes)
		{
			import std.algorithm : max, min;

			auto e = shapeExtent(s);
			b = [min(b[0], e[0]), min(b[1], e[1]), max(b[2], e[2]), max(b[3], e[3])];
		}
		immutable vx = b[0] - padding, vy = b[1] - padding;
		immutable vw = b[2] - b[0] + 2 * padding, vh = b[3] - b[1] + 2 * padding;

		auto a = appender!string;
		a ~= format(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="%s %s %s %s" width="%s" height="%s">`, vx, vy, vw, vh, vw, vh);
		a ~= format(`<title>%s</title>`, xmlEscape(d.name));
		// markers
		bool[string] seen;
		a ~= "<defs>";
		foreach (ref e; doc.edges)
			foreach (pair; [[cast(string) e.startArrow, "s"], [cast(string) e.endArrow, "e"]])
			{
				auto h = cast(ArrowHead) pair[0];
				if (h == ArrowHead.none)
					continue;
				auto id = markerId(h, e.stroke == "none" ? "#000000" : e.stroke, pair[1] == "s");
				if (id in seen)
					continue;
				seen[id] = true;
				a ~= markerDef(h, e.stroke == "none" ? "#000000" : e.stroke, pair[1] == "s");
			}
		a ~= "</defs>";
		if (doc.background != "none")
			a ~= format(`<rect x="%s" y="%s" width="%s" height="%s" fill="%s"/>`, vx, vy, vw, vh, doc.background);

		const(Shape)* shapeById(string id)
		{
			foreach (ref s; doc.shapes)
				if (s.id == id)
					return &s;
			return null;
		}

		foreach (ref e; doc.edges)
		{
			auto s = shapeById(e.sourceId), t = shapeById(e.targetId);
			if (s is null || t is null)
				continue;
			auto stroke = e.stroke == "none" ? "#000000" : e.stroke;
			a ~= format(`<path d="%s" fill="none" stroke="%s" stroke-width="%s"%s%s%s/>`, edgePath(*s, *t, e.routing),
					stroke, e.strokeWidth, e.dashed ? ` stroke-dasharray="6 4"` : "",
					e.startArrow != ArrowHead.none ? format(` marker-start="url(#%s)"`, markerId(e.startArrow, stroke, true)) : "",
					e.endArrow != ArrowHead.none ? format(` marker-end="url(#%s)"`, markerId(e.endArrow, stroke, false)) : "");
			if (e.label.length)
			{
				auto p = edgeLabelPoint(*s, *t);
				immutable lw = e.label.length * e.fontSize * 0.6 + 8;
				a ~= format(`<rect x="%s" y="%s" width="%s" height="%s" fill="%s" opacity="0.9"/>`, p[0] - lw / 2,
						p[1] - e.fontSize * 0.75, lw, e.fontSize * 1.5, doc.background == "none" ? "#ffffff" : doc.background);
				a ~= textBlock(e.label, p[0], p[1], e.fontSize, stroke, false, false);
			}
		}

		foreach (ref s; doc.shapes)
		{
			a ~= format(`<g opacity="%s">`, s.opacity);
			if (auto def = findShapeDef(s.type))
				a ~= pluginShapeSvg(def, s);
			else
			{
				if (s.kind != ShapeKind.text)
					a ~= format(`<path d="%s" fill="%s" stroke="%s" stroke-width="%s"%s/>`, outlinePath(s), s.fill,
							s.stroke, s.strokeWidth, s.dashed ? ` stroke-dasharray="6 4"` : "");
				auto deco = decorationPath(s);
				if (deco.length)
					a ~= format(`<path d="%s" fill="none" stroke="%s" stroke-width="%s"/>`, deco, s.stroke, s.strokeWidth);
			}
			a ~= shapeText(s);
			a ~= "</g>";
		}
		a ~= "</svg>";
		return a[];
	}
}

unittest
{
	import std.algorithm : canFind;

	auto d = Diagram("1", "p", "Test <1>");
	d.document = templateDocument(DiagramTemplate.flowchart, "en");
	auto svg = new SvgRenderer().toSvg(d);
	assert(svg.canFind("<svg") && svg.canFind("Test &lt;1&gt;") && svg.canFind("marker-end"));
	assert(textBlock("a\nb", 0, 0, 10, "#000000", false, false).canFind(`dy="12"`));
	assert(wrapLines("Fehler melden bitte", 60, 14) == ["Fehler", "melden", "bitte"]);
	assert(wrapLines("ab cd", 200, 14) == ["ab cd"]);
}
