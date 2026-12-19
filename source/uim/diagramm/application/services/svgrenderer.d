/// Server-side SVG rendering of a diagram (export, previews).
module uim.diagramm.application.services.svgrenderer;

import std.array : appender, split;
import std.format : format;

import uim.diagramm.domain;
import uim.diagramm.ports.services;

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
	final switch (h)
	{
	case ArrowHead.none: return "";
	case ArrowHead.arrow: shape = format(`<path d="M0 0L10 5L0 10Z" fill="%s"/>`, color); break;
	case ArrowHead.open: shape = format(`<path d="M0 0L10 5L0 10" fill="none" stroke="%s" stroke-width="1.5"/>`, color); break;
	case ArrowHead.diamond: shape = format(`<path d="M0 5L5 0L10 5L5 10Z" fill="%s"/>`, color); break;
	case ArrowHead.circle: shape = format(`<circle cx="5" cy="5" r="4" fill="#ffffff" stroke="%s" stroke-width="1.5"/>`, color); break;
	}
	return format(`<marker id="%s" viewBox="0 0 10 10" refX="%s" refY="5" markerWidth="9" markerHeight="9" orient="%s" markerUnits="userSpaceOnUse">%s</marker>`,
			markerId(h, color, start), h == ArrowHead.circle ? "5" : "9", start ? "auto-start-reverse" : "auto", shape);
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
string textBlock(string text, double cx, double cy, int fontSize, string color, bool bold, bool italic, double maxWidth = 0) @safe
{
	if (!text.length)
		return "";
	auto lines = maxWidth > 0 ? wrapLines(text, maxWidth, fontSize) : text.split("\n");
	immutable lh = fontSize * 1.2;
	immutable top = cy - (lines.length - 1) * lh / 2;
	auto a = appender!string;
	a ~= format(`<text x="%s" y="%s" font-family="Inter, Segoe UI, Helvetica, Arial, sans-serif" font-size="%s" fill="%s" text-anchor="middle" dominant-baseline="central"%s%s>`,
			cx, top, fontSize, color, bold ? ` font-weight="bold"` : "", italic ? ` font-style="italic"` : "");
	foreach (i, l; lines)
		a ~= format(`<tspan x="%s" dy="%s">%s</tspan>`, cx, i == 0 ? 0 : lh, xmlEscape(l));
	a ~= "</text>";
	return a[];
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
			if (s.kind == ShapeKind.actor && s.text.length && s.y + s.h + s.fontSize * 2 > b[3])
				b[3] = s.y + s.h + s.fontSize * 2;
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
			if (s.kind != ShapeKind.text)
				a ~= format(`<path d="%s" fill="%s" stroke="%s" stroke-width="%s"%s/>`, outlinePath(s), s.fill,
						s.stroke, s.strokeWidth, s.dashed ? ` stroke-dasharray="6 4"` : "");
			auto deco = decorationPath(s);
			if (deco.length)
				a ~= format(`<path d="%s" fill="none" stroke="%s" stroke-width="%s"/>`, deco, s.stroke, s.strokeWidth);
			immutable ty = s.kind == ShapeKind.actor ? s.y + s.h + s.fontSize : s.y + s.h / 2;
			import std.algorithm : max;

			immutable tw = s.kind == ShapeKind.actor ? max(s.w * 3, 120.0) : max(s.w - 10, 10.0);
			a ~= textBlock(s.text, s.x + s.w / 2, ty, s.fontSize, s.textColor, s.bold, s.italic, tw);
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
