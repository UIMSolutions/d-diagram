/// Writes diagrams as draw.io / diagrams.net files (uncompressed .drawio XML).
module d.diagram.infrastructure.exporters.drawio;

import std.algorithm : min;
import std.array : appender, replace;
import std.format : format;

import d.diagram.domain;
import d.diagram.infrastructure.exporters.common;

/// One page per (name, document) pair.
string writeDrawio(string[] names, const(DiagramDocument)[] docs) @safe
in (names.length == docs.length)
{
	auto a = appender!string;
	a ~= `<?xml version="1.0" encoding="UTF-8"?>` ~ "\n";
	a ~= `<mxfile host="D-Diagram" type="device">`;
	foreach (i, ref doc; docs)
	{
		auto b = exportBounds(doc);
		a ~= format(`<diagram id="page-%s" name="%s">`, i + 1, esc(names[i].length ? names[i] : format("Page %s", i + 1)));
		a ~= format(`<mxGraphModel grid="%s" gridSize="%s" guides="1" tooltips="1" connect="1" arrows="1" fold="1" page="0" pageScale="1" pageWidth="%s" pageHeight="%s" background="%s" math="0" shadow="0">`,
				doc.grid ? 1 : 0, doc.gridSize, num(b[2] + 40, 0), num(b[3] + 40, 0),
				doc.background == "none" ? "none" : doc.background);
		a ~= `<root><mxCell id="0"/><mxCell id="1" parent="0"/>`;
		foreach (ref s; doc.shapes)
			a ~= shapeCell(s);
		foreach (ref e; doc.edges)
			if (findShape(doc, e.sourceId) !is null && findShape(doc, e.targetId) !is null)
				a ~= edgeCell(e);
		a ~= `</root></mxGraphModel></diagram>`;
	}
	a ~= `</mxfile>` ~ "\n";
	return a[];
}

/// Single diagram.
string writeDrawio(string name, const ref DiagramDocument doc) @safe
{
	return writeDrawio([name], [doc]);
}

private string cellId(string id) @safe
{
	// ids "0" and "1" are the root and the default layer
	return id == "0" || id == "1" ? "c" ~ id : id;
}

/// Plain text → draw.io HTML label.
private string htmlLabel(string text) @safe
{
	return esc(text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\n", "<br>"));
}

/// draw.io stencil (mxGraph shape XML, raw-deflated, base64) of a plugin shape.
private string drawioStencil(const ShapeDef def, const ref Shape s) @trusted
{
	import std.base64 : Base64;
	import std.zlib : compress;

	auto a = appender!string;
	a ~= format(`<shape w="%s" h="%s" aspect="variable" strokewidth="inherit"><foreground>`, num(s.w, 2), num(s.h, 2));
	foreach (p; def.paths(s.w, s.h))
	{
		if (p.dashed)
			a ~= `<dashed dashed="1"/>`;
		if (p.strokeFill)
			a ~= format(`<fillcolor color="%s"/>`, s.stroke == "none" ? "#000000" : s.stroke);
		a ~= "<path>";
		foreach (sg; p.segs)
		{
			auto q = sg.pts;
			final switch (sg.kind)
			{
			case SegKind.move: a ~= format(`<move x="%s" y="%s"/>`, num(q[0][0], 2), num(q[0][1], 2)); break;
			case SegKind.line: a ~= format(`<line x="%s" y="%s"/>`, num(q[0][0], 2), num(q[0][1], 2)); break;
			case SegKind.cubic:
				a ~= format(`<curve x1="%s" y1="%s" x2="%s" y2="%s" x3="%s" y3="%s"/>`, num(q[0][0], 2), num(q[0][1], 2),
						num(q[1][0], 2), num(q[1][1], 2), num(q[2][0], 2), num(q[2][1], 2));
				break;
			case SegKind.quad:
				a ~= format(`<quad x1="%s" y1="%s" x2="%s" y2="%s"/>`, num(q[0][0], 2), num(q[0][1], 2), num(q[1][0], 2), num(q[1][1], 2));
				break;
			case SegKind.close: a ~= "<close/>"; break;
			}
		}
		a ~= p.filled ? "</path><fillstroke/>" : "</path><stroke/>";
		if (p.strokeFill)
			a ~= format(`<fillcolor color="%s"/>`, s.fill);
		if (p.dashed)
			a ~= `<dashed dashed="0"/>`;
	}
	a ~= "</foreground></shape>";
	// zlib stream without its 2-byte header and 4-byte checksum = raw deflate
	auto z = compress(cast(const(void)[]) a[], 9);
	return "shape=stencil(" ~ cast(string) Base64.encode(cast(ubyte[]) z[2 .. $ - 4]) ~ ");";
}

/// Label placement of a plugin shape (text area inside the shape or below it).
private string drawioLabel(const ref Shape s) @safe
{
	auto t = shapeTextBox(s);
	if (!t.inside(s))
		return t.y >= s.y + s.h - 0.5 ? "verticalLabelPosition=bottom;verticalAlign=top;" : "";
	return format("align=%s;verticalAlign=%s;spacing=0;spacingLeft=%s;spacingTop=%s;spacingRight=%s;spacingBottom=%s;",
			t.align_, t.valign, num(t.x - s.x + 4, 1), num(t.y - s.y + 2, 1), num(s.x + s.w - t.x - t.w + 4, 1),
			num(s.y + s.h - t.y - t.h + 2, 1));
}

private string shapeStyle(const ref Shape s) @safe
{
	string st;
	if (auto def = findShapeDef(s.type))
	{
		import std.algorithm : endsWith;

		st = def.drawio.length ? def.drawio ~ (def.drawio.endsWith(";") ? "" : ";") : drawioStencil(def, s) ~ drawioLabel(s);
		st ~= "ddiagramType=" ~ def.type ~ ";";
	}
	else
	final switch (s.kind)
	{
	case ShapeKind.rectangle: st = "rounded=0;"; break;
	case ShapeKind.rounded: st = format("rounded=1;arcSize=%s;absoluteArcSize=1;", num(min(12.0, s.w / 4, s.h / 4) * 2, 1)); break;
	case ShapeKind.ellipse: st = "ellipse;"; break;
	case ShapeKind.diamond: st = "rhombus;"; break;
	case ShapeKind.triangle: st = "triangle;direction=north;"; break;
	case ShapeKind.hexagon: st = "shape=hexagon;perimeter=hexagonPerimeter2;size=0.2;fixedSize=0;"; break;
	case ShapeKind.parallelogram: st = "shape=parallelogram;perimeter=parallelogramPerimeter;size=0.2;fixedSize=0;"; break;
	case ShapeKind.terminator: st = "shape=mxgraph.flowchart.terminator;"; break;
	case ShapeKind.process: st = "shape=process;size=0.1;backgroundOutline=1;"; break;
	case ShapeKind.document: st = "shape=document;size=0.15;boundedLbl=1;"; break;
	case ShapeKind.cylinder: st = format("shape=cylinder3;boundedLbl=1;backgroundOutline=1;size=%s;", num(min(s.h * 0.15, 20.0), 1)); break;
	case ShapeKind.cloud: st = "ellipse;shape=cloud;"; break;
	case ShapeKind.note: st = format("shape=note;size=%s;", num(min(16.0, s.w / 4, s.h / 4), 1)); break;
	case ShapeKind.actor: st = "shape=umlActor;verticalLabelPosition=bottom;verticalAlign=top;outlineConnect=0;"; break;
	case ShapeKind.text: st = "text;align=center;verticalAlign=middle;"; break;
	}
	st ~= "whiteSpace=wrap;html=1;";
	st ~= "fillColor=" ~ (s.kind == ShapeKind.text ? "none" : s.fill) ~ ";";
	st ~= "strokeColor=" ~ (s.kind == ShapeKind.text ? "none" : s.stroke) ~ ";";
	st ~= "strokeWidth=" ~ num(s.strokeWidth, 2) ~ ";";
	if (s.dashed)
		st ~= "dashed=1;";
	st ~= "fontColor=" ~ s.textColor ~ ";";
	st ~= format("fontSize=%s;", s.fontSize);
	if (s.bold || s.italic)
		st ~= format("fontStyle=%s;", (s.bold ? 1 : 0) | (s.italic ? 2 : 0));
	if (s.opacity < 1)
		st ~= format("opacity=%s;textOpacity=%s;", num(s.opacity * 100, 0), num(s.opacity * 100, 0));
	return st;
}

private string shapeCell(const ref Shape s) @safe
{
	auto geo = format(`<mxGeometry x="%s" y="%s" width="%s" height="%s" as="geometry"/>`, num(s.x, 2), num(s.y, 2),
			num(s.w, 2), num(s.h, 2));
	auto style = esc(shapeStyle(s));
	if (s.link.length)
		return format(`<UserObject label="%s" link="%s" id="%s"><mxCell style="%s" vertex="1" parent="1">%s</mxCell></UserObject>`,
				htmlLabel(s.text), esc(s.link), esc(cellId(s.id)), style, geo);
	return format(`<mxCell id="%s" value="%s" style="%s" vertex="1" parent="1">%s</mxCell>`, esc(cellId(s.id)),
			htmlLabel(s.text), style, geo);
}

private string arrowStyle(ArrowHead h, string side) @safe
{
	final switch (h)
	{
	case ArrowHead.none: return side ~ "Arrow=none;";
	case ArrowHead.arrow: return side ~ "Arrow=classic;" ~ side ~ "Fill=1;";
	case ArrowHead.open: return side ~ "Arrow=open;" ~ side ~ "Fill=0;";
	case ArrowHead.diamond: return side ~ "Arrow=diamond;" ~ side ~ "Fill=1;";
	case ArrowHead.circle: return side ~ "Arrow=oval;" ~ side ~ "Fill=0;";
	case ArrowHead.dot: return side ~ "Arrow=oval;" ~ side ~ "Fill=1;";
	case ArrowHead.triangle: return side ~ "Arrow=block;" ~ side ~ "Fill=0;";
	case ArrowHead.diamondOpen: return side ~ "Arrow=diamondThin;" ~ side ~ "Fill=0;";
	case ArrowHead.erOne: return side ~ "Arrow=ERone;" ~ side ~ "Fill=0;";
	case ArrowHead.erMandOne: return side ~ "Arrow=ERmandOne;" ~ side ~ "Fill=0;";
	case ArrowHead.erMany: return side ~ "Arrow=ERmany;" ~ side ~ "Fill=0;";
	case ArrowHead.erOneMany: return side ~ "Arrow=ERoneToMany;" ~ side ~ "Fill=0;";
	case ArrowHead.erZeroOne: return side ~ "Arrow=ERzeroToOne;" ~ side ~ "Fill=0;";
	case ArrowHead.erZeroMany: return side ~ "Arrow=ERzeroToMany;" ~ side ~ "Fill=0;";
	}
}

private string edgeCell(const ref Edge e) @safe
{
	string st;
	final switch (e.routing)
	{
	case EdgeRouting.straight: st = "rounded=0;"; break;
	case EdgeRouting.orthogonal: st = "edgeStyle=orthogonalEdgeStyle;rounded=0;orthogonalLoop=1;"; break;
	case EdgeRouting.curved: st = "edgeStyle=orthogonalEdgeStyle;curved=1;orthogonalLoop=1;"; break;
	}
	st ~= "html=1;" ~ arrowStyle(e.endArrow, "end") ~ arrowStyle(e.startArrow, "start");
	st ~= "strokeColor=" ~ (e.stroke == "none" ? "#000000" : e.stroke) ~ ";";
	st ~= "strokeWidth=" ~ num(e.strokeWidth, 2) ~ ";";
	if (e.dashed)
		st ~= "dashed=1;";
	st ~= format("fontSize=%s;", e.fontSize);
	return format(`<mxCell id="%s" value="%s" style="%s" edge="1" parent="1" source="%s" target="%s"><mxGeometry relative="1" as="geometry"/></mxCell>`,
			esc(cellId(e.id)), htmlLabel(e.label), esc(st), esc(cellId(e.sourceId)), esc(cellId(e.targetId)));
}

unittest
{
	import d.diagram.infrastructure.drawio : readDrawio;

	DiagramDocument doc;
	doc.background = "#fafafa";
	doc.gridSize = 20;
	foreach (i, k; [ShapeKind.rectangle, ShapeKind.rounded, ShapeKind.ellipse, ShapeKind.diamond, ShapeKind.triangle,
			ShapeKind.hexagon, ShapeKind.parallelogram, ShapeKind.terminator, ShapeKind.process, ShapeKind.document,
			ShapeKind.cylinder, ShapeKind.cloud, ShapeKind.note, ShapeKind.actor, ShapeKind.text])
	{
		import std.conv : to;

		auto s = Shape("s" ~ i.to!string, k, i * 150.0, 10, 120, 60);
		s.text = "Text <" ~ i.to!string ~ ">\nZeile & mehr";
		doc.shapes ~= s;
	}
	doc.shapes[0].fill = "#fff2cc";
	doc.shapes[0].bold = true;
	doc.shapes[0].link = "https://example.org/?a=1&b=2";
	doc.shapes[1].id = "1"; // collides with the draw.io layer id
	doc.shapes[2].dashed = true;
	doc.shapes[2].opacity = 0.5;
	doc.edges = [Edge("e1", "s0", "1", "ja"), Edge("e2", "1", "s2", "", EdgeRouting.straight, ArrowHead.diamond,
			ArrowHead.open, "#ff0000", 2, true)];
	doc.validate();

	auto pages = readDrawio(writeDrawio(["Seite & 1"], [doc]));
	assert(pages.length == 1 && pages[0].name == "Seite & 1" && pages[0].skipped == 0);
	auto back = pages[0].document;
	assert(back.background == "#fafafa" && back.gridSize == 20);
	assert(back.shapes.length == doc.shapes.length);
	foreach (i, ref s; back.shapes)
	{
		assert(s.kind == doc.shapes[i].kind, cast(string) s.kind);
		assert(s.text == doc.shapes[i].text, s.text);
		assert(s.x == doc.shapes[i].x && s.w == doc.shapes[i].w);
	}
	assert(back.shapes[0].fill == "#fff2cc" && back.shapes[0].bold && back.shapes[0].link == doc.shapes[0].link);
	assert(back.shapes[1].id == "c1" && back.shapes[2].dashed && back.shapes[2].opacity == 0.5, back.shapes[1].id ~ " " ~ (back.shapes[2].dashed ? "d" : "-") ~ " " ~ num(back.shapes[2].opacity));
	assert(back.edges.length == 2 && back.edges[0].label == "ja" && back.edges[0].targetId == "c1");
	assert(back.edges[0].routing == EdgeRouting.orthogonal && back.edges[0].endArrow == ArrowHead.arrow);
	auto e2 = back.edges[1];
	assert(e2.routing == EdgeRouting.straight && e2.startArrow == ArrowHead.diamond && e2.endArrow == ArrowHead.open);
	assert(e2.stroke == "#ff0000" && e2.strokeWidth == 2 && e2.dashed);
}
