/// Writes a diagram as a PowerPoint presentation (.pptx) with one 16:9 slide.
/// Shapes become editable PowerPoint shapes (preset geometries), straight
/// connectors become connector lines, routed connectors become freeform lines.
module d.diagram.infrastructure.exporters.pptx;

import std.algorithm : max, min;
import std.array : Appender, appender, split;
import std.conv : to;
import std.format : format;
import std.math : abs, round;

import d.diagram.domain;
import d.diagram.infrastructure.exporters.common;

private enum stdW = 12_192_000L; // 16:9 slide, 13.333 in
private enum stdH = 6_858_000L; // 7.5 in
private enum maxSide = 51_206_400L; // PowerPoint limit: 56 in
private enum margin = 365_760L; // 0.4 in
private enum emuPerPx = 9525.0; // 96 dpi

private enum nsA = "http://schemas.openxmlformats.org/drawingml/2006/main";
private enum nsR = "http://schemas.openxmlformats.org/officeDocument/2006/relationships";
private enum nsP = "http://schemas.openxmlformats.org/presentationml/2006/main";
private enum relBase = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/";

/// Page coordinates → slide EMU.
private struct Mapper
{
	double scale; // EMU per px
	double ox, oy; // EMU offset
	double bx, by; // px origin
	long slideW = stdW, slideH = stdH;

	long x(double px) const @safe { return cast(long) round(ox + (px - bx) * scale); }
	long y(double py) const @safe { return cast(long) round(oy + (py - by) * scale); }
	long len(double px) const @safe { return max(1L, cast(long) round(px * scale)); }
	/// font size in 1/100 pt (px * 0.75 pt), scaled with the drawing
	int font(int px) const @safe { return max(100, cast(int) round(px * 75 * scale / emuPerPx / 50) * 50); }
	/// line width in EMU (px * 0.75 pt * 12700)
	long line(double px) const @safe { return max(3175L, cast(long) round(px * scale)); }
}

private Mapper makeMapper(const ref DiagramDocument doc) @safe
{
	auto b = exportBounds(doc);
	immutable bw = max(b[2] - b[0], 1.0), bh = max(b[3] - b[1], 1.0);
	Mapper m;
	m.bx = b[0];
	m.by = b[1];
	immutable fit = min((stdW - 2 * margin) / (bw * emuPerPx), (stdH - 2 * margin) / (bh * emuPerPx));
	if (fit >= 0.5)
	{
		// fits a 16:9 slide without becoming unreadable
		m.scale = min(1.0, fit) * emuPerPx;
	}
	else
	{
		// large drawing: slide in the drawing's own size (1:1, at most 56 in per side)
		immutable natW = bw * emuPerPx + 2 * margin, natH = bh * emuPerPx + 2 * margin;
		immutable k = min(1.0, maxSide / natW, maxSide / natH);
		m.scale = emuPerPx * k;
		m.slideW = max(914_400L, cast(long) round(natW * k));
		m.slideH = max(914_400L, cast(long) round(natH * k));
	}
	m.ox = (m.slideW - bw * m.scale) / 2;
	m.oy = (m.slideH - bh * m.scale) / 2;
	return m;
}

private string hex(string color) @safe
{
	import std.uni : toUpper;

	return color.length == 7 ? color[1 .. $].toUpper : "000000";
}

private string solidFill(string color, double opacity = 1) @safe
{
	if (color == "none")
		return "<a:noFill/>";
	auto alpha = opacity < 1 ? format(`<a:alpha val="%s"/>`, cast(int) round(opacity * 100_000)) : "";
	return format(`<a:solidFill><a:srgbClr val="%s">%s</a:srgbClr></a:solidFill>`, hex(color), alpha);
}

private string lineXml(string color, double widthPx, bool dashed, const ref Mapper m, string ends = "") @safe
{
	if (color == "none" || widthPx <= 0)
		return "<a:ln><a:noFill/></a:ln>";
	return format(`<a:ln w="%s">%s%s<a:round/>%s</a:ln>`, m.line(widthPx), solidFill(color),
			dashed ? `<a:prstDash val="dash"/>` : "", ends);
}

private string presetFor(ShapeKind k) @safe
{
	final switch (k)
	{
	case ShapeKind.rectangle, ShapeKind.text: return "rect";
	case ShapeKind.rounded: return "roundRect";
	case ShapeKind.ellipse: return "ellipse";
	case ShapeKind.diamond: return null; // custom geometry: the preset's text area is only half as wide
	case ShapeKind.triangle: return "triangle";
	case ShapeKind.hexagon: return "hexagon";
	case ShapeKind.parallelogram: return "parallelogram";
	case ShapeKind.terminator: return "flowChartTerminator";
	case ShapeKind.process: return "flowChartPredefinedProcess";
	case ShapeKind.document: return "flowChartDocument";
	case ShapeKind.cylinder: return "can";
	case ShapeKind.cloud: return "cloud";
	case ShapeKind.note: return "foldedCorner";
	case ShapeKind.actor: return null; // custom geometry
	}
}

/// Adjust values so the preset matches our geometry.
private string presetAdjust(const ref Shape s) @safe
{
	immutable shortSide = min(s.w, s.h);
	switch (s.kind)
	{
	case ShapeKind.rounded:
		return format(`<a:gd name="adj" fmla="val %s"/>`, cast(int) round(min(12.0, s.w / 4, s.h / 4) / shortSide * 100_000));
	case ShapeKind.hexagon:
		return format(`<a:gd name="adj" fmla="val %s"/><a:gd name="vf" fmla="val 115470"/>`, cast(int) round(s.w * 0.2 / shortSide * 100_000));
	case ShapeKind.parallelogram:
		return format(`<a:gd name="adj" fmla="val %s"/>`, cast(int) round(s.w * 0.2 / shortSide * 100_000));
	case ShapeKind.cylinder:
		return format(`<a:gd name="adj" fmla="val %s"/>`, cast(int) round(min(s.h * 0.15, 20.0) * 2 / shortSide * 100_000));
	case ShapeKind.note:
		return format(`<a:gd name="adj" fmla="val %s"/>`, cast(int) round(min(16.0, s.w / 4, s.h / 4) / shortSide * 100_000));
	default:
		return "";
	}
}

/// Custom geometry from shape paths (actor, diamond, plugin shapes).
private string customGeometry(const ref Shape s, const ref Mapper m) @safe
{
	immutable w = m.len(s.w), h = m.len(s.h);
	auto a = appender!string;
	a ~= `<a:custGeom><a:avLst/><a:gdLst/><a:ahLst/><a:cxnLst/><a:rect l="0" t="0" r="r" b="b"/><a:pathLst>`;
	foreach (p; shapePaths(s))
	{
		a ~= format(`<a:path w="%s" h="%s"%s>`, w, h, !p.filled ? ` fill="none"` : p.strokeFill ? ` fill="darken"` : "");
		foreach (sg; p.segs)
		{
			string pts;
			foreach (pt; sg.pts)
				pts ~= format(`<a:pt x="%s" y="%s"/>`, cast(long) round(pt[0] * w / s.w), cast(long) round(pt[1] * h / s.h));
			final switch (sg.kind)
			{
			case SegKind.move: a ~= "<a:moveTo>" ~ pts ~ "</a:moveTo>"; break;
			case SegKind.line: a ~= "<a:lnTo>" ~ pts ~ "</a:lnTo>"; break;
			case SegKind.cubic: a ~= "<a:cubicBezTo>" ~ pts ~ "</a:cubicBezTo>"; break;
			case SegKind.quad: a ~= "<a:quadBezTo>" ~ pts ~ "</a:quadBezTo>"; break;
			case SegKind.close: a ~= "<a:close/>"; break;
			}
		}
		a ~= "</a:path>";
	}
	a ~= "</a:pathLst></a:custGeom>";
	return a[];
}

/// Paragraphs of a text body.
private string paragraphs(string text, int sz, string color, bool bold, bool italic, string algn = "ctr") @safe
{
	auto a = appender!string;
	auto rpr = format(`lang="de-DE" sz="%s"%s%s dirty="0"`, sz, bold ? ` b="1"` : "", italic ? ` i="1"` : "");
	auto fill = color == "none" ? "" : solidFill(color);
	foreach (line; text.split("\n"))
	{
		a ~= `<a:p><a:pPr algn="` ~ algn ~ `"/>`;
		if (line.length)
			a ~= format(`<a:r><a:rPr %s>%s<a:latin typeface="Calibri"/></a:rPr><a:t>%s</a:t></a:r>`, rpr, fill, esc(line));
		a ~= format(`<a:endParaRPr %s/></a:p>`, rpr);
	}
	return a[];
}

private string textBody(string text, int sz, string color, bool bold, bool italic, string anchor = "ctr", bool wrap = true,
		string algn = "ctr", long[4] insets = [45720, 22860, 45720, 22860]) @safe
{
	return format(`<p:txBody><a:bodyPr wrap="%s" lIns="%s" tIns="%s" rIns="%s" bIns="%s" rtlCol="0" anchor="%s"><a:noAutofit/></a:bodyPr><a:lstStyle/>%s</p:txBody>`,
			wrap ? "square" : "none", insets[0], insets[1], insets[2], insets[3], anchor,
			paragraphs(text.length ? text : "", sz, color, bold, italic, algn));
}

private string pptAlign(string a) pure @safe
{
	return a == "left" ? "l" : a == "right" ? "r" : "ctr";
}

private string pptAnchor(string v) pure @safe
{
	return v == "top" ? "t" : v == "bottom" ? "b" : "ctr";
}

private struct SlideBuilder
{
@safe:
	Mapper m;
	int nextId = 2;
	string[] hyperlinks; // relationship targets, rId = index + 2
	string[string] idMap; // shape id → PowerPoint shape id
	Appender!string xml; // shapes
	Appender!string below; // connectors and their labels (drawn under the shapes)

	void shape(const ref Shape s)
	{
		immutable id = idMap[s.id].to!int;
		string link;
		if (s.link.length && isExternalLink(s.link))
		{
			hyperlinks ~= s.link;
			link = format(`<a:hlinkClick r:id="rId%s"/>`, hyperlinks.length + 1);
		}
		auto def = findShapeDef(s.type);
		auto preset = def !is null ? null : presetFor(s.kind);
		auto geom = preset is null ? customGeometry(s, m)
			: format(`<a:prstGeom prst="%s"><a:avLst>%s</a:avLst></a:prstGeom>`, preset, presetAdjust(s));
		immutable isText = s.kind == ShapeKind.text, isActor = s.kind == ShapeKind.actor;
		auto fill = isText ? "<a:noFill/>" : solidFill(s.fill, s.opacity);
		auto ln = isText ? "<a:ln><a:noFill/></a:ln>" : lineXml(s.stroke, s.strokeWidth, s.dashed, m);
		xml ~= format(`<p:sp><p:nvSpPr><p:cNvPr id="%s" name="%s %s"%s>%s</p:cNvPr><p:cNvSpPr/><p:nvPr/></p:nvSpPr>`,
				id, esc(cast(string) s.kind), id, s.text.length ? format(` descr="%s"`, esc(s.text)) : "", link);
		xml ~= format(`<p:spPr><a:xfrm><a:off x="%s" y="%s"/><a:ext cx="%s" cy="%s"/></a:xfrm>%s%s%s</p:spPr>`,
				m.x(s.x), m.y(s.y), m.len(s.w), m.len(s.h), geom, fill, ln);
		auto tb = shapeTextBox(s);
		immutable outside = def !is null && !tb.inside(s);
		if (isActor || outside)
			xml ~= textBody("", m.font(s.fontSize), s.textColor, s.bold, s.italic);
		else if (def !is null)
		{
			// text area of the plugin shape as insets
			long ins(double px) { return cast(long) round(max(0.0, px) * m.scale); }
			long[4] insets = [ins(tb.x - s.x + 4), ins(tb.y - s.y + 2), ins(s.x + s.w - tb.x - tb.w + 4), ins(s.y + s.h - tb.y - tb.h + 2)];
			xml ~= textBody(s.text, m.font(s.fontSize), s.textColor, s.bold, s.italic, pptAnchor(tb.valign), true,
					pptAlign(tb.align_), insets);
		}
		else
		{
			import std.algorithm : canFind;

			// preset text areas can be narrower than the shape: do not break single words
			xml ~= textBody(s.text, m.font(s.fontSize), s.textColor, s.bold, s.italic, "ctr", s.text.canFind(' '));
		}
		xml ~= "</p:sp>";
		if (outside && s.text.length)
			textBox(xml, s.text, tb.x, tb.y, tb.w, tb.h, s.fontSize, s.textColor, s.bold, s.italic, "none", pptAnchor(tb.valign));
		else if (isActor && s.text.length)
		{
			// label below the figure, like in the editor
			immutable tw = max(s.w * 3, 120.0);
			textBox(xml, s.text, s.x + s.w / 2 - tw / 2, s.y + s.h + 2, tw, s.fontSize * 2.4, s.fontSize, s.textColor, s.bold, s.italic, "none", "t");
		}
	}

	void textBox(ref Appender!string xml, string text, double x, double y, double w, double h, int fontSize, string color, bool bold,
			bool italic, string fill, string anchor = "ctr")
	{
		immutable id = nextId++;
		xml ~= format(`<p:sp><p:nvSpPr><p:cNvPr id="%s" name="Text %s"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>`, id, id);
		xml ~= format(`<p:spPr><a:xfrm><a:off x="%s" y="%s"/><a:ext cx="%s" cy="%s"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom>%s<a:ln><a:noFill/></a:ln></p:spPr>`,
				m.x(x), m.y(y), m.len(w), m.len(h), solidFill(fill, fill == "none" ? 1 : 0.9));
		xml ~= textBody(text, m.font(fontSize), color, bold, italic, anchor);
		xml ~= "</p:sp>";
	}

	void edge(const ref Edge e, const ref Shape a, const ref Shape b, string background)
	{
		immutable id = nextId++;
		auto route = edgeRoute(a, b, e.routing);
		auto stroke = e.stroke == "none" ? "#000000" : e.stroke;
		auto ends = arrowEnd("headEnd", e.startArrow) ~ arrowEnd("tailEnd", e.endArrow);
		auto ln = lineXml(stroke, e.strokeWidth, e.dashed, m, ends);
		double x0 = double.max, y0 = double.max, x1 = -double.max, y1 = -double.max;
		foreach (p; route.points)
		{
			x0 = min(x0, p[0]); y0 = min(y0, p[1]);
			x1 = max(x1, p[0]); y1 = max(y1, p[1]);
		}
		if (!route.curved && route.points.length == 2)
		{
			// straight: connector shape
			auto p = route.points[0], q = route.points[1];
			// not glued (stCxn/endCxn): connection site indices differ per preset and
			// PowerPoint would re-route the line to the wrong site
			below ~= format(`<p:cxnSp><p:nvCxnSpPr><p:cNvPr id="%s" name="Connector %s"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr>`,
					id, id);
			below ~= format(`<p:spPr><a:xfrm%s%s><a:off x="%s" y="%s"/><a:ext cx="%s" cy="%s"/></a:xfrm><a:prstGeom prst="straightConnector1"><a:avLst/></a:prstGeom><a:noFill/>%s</p:spPr></p:cxnSp>`,
					q[0] < p[0] ? ` flipH="1"` : "", q[1] < p[1] ? ` flipV="1"` : "", m.x(x0), m.y(y0),
					max(0L, m.x(x1) - m.x(x0)), max(0L, m.y(y1) - m.y(y0)), ln);
		}
		else
		{
			// orthogonal / curved: open freeform path
			immutable w = max(1L, m.x(x1) - m.x(x0)), h = max(1L, m.y(y1) - m.y(y0));
			string path;
			long px(double v) { return m.x(v) - m.x(x0); }
			long py(double v) { return m.y(v) - m.y(y0); }
			path ~= format(`<a:moveTo><a:pt x="%s" y="%s"/></a:moveTo>`, px(route.points[0][0]), py(route.points[0][1]));
			if (route.curved)
			{
				path ~= "<a:cubicBezTo>";
				foreach (p; route.points[1 .. $])
					path ~= format(`<a:pt x="%s" y="%s"/>`, px(p[0]), py(p[1]));
				path ~= "</a:cubicBezTo>";
			}
			else
				foreach (p; route.points[1 .. $])
					path ~= format(`<a:lnTo><a:pt x="%s" y="%s"/></a:lnTo>`, px(p[0]), py(p[1]));
			below ~= format(`<p:sp><p:nvSpPr><p:cNvPr id="%s" name="Connector %s"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>`, id, id);
			below ~= format(`<p:spPr><a:xfrm><a:off x="%s" y="%s"/><a:ext cx="%s" cy="%s"/></a:xfrm><a:custGeom><a:avLst/><a:gdLst/><a:ahLst/><a:cxnLst/><a:rect l="0" t="0" r="r" b="b"/><a:pathLst><a:path w="%s" h="%s" fill="none">%s</a:path></a:pathLst></a:custGeom><a:noFill/>%s</p:spPr>`,
					m.x(x0), m.y(y0), w, h, w, h, path, ln);
			below ~= `<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:endParaRPr lang="de-DE"/></a:p></p:txBody></p:sp>`;
		}
		if (e.label.length)
		{
			auto c = edgeLabelPoint(a, b);
			size_t longest;
			foreach (l; e.label.split("\n"))
				longest = max(longest, l.length);
			immutable lines = e.label.split("\n").length;
			immutable lw = longest * e.fontSize * 0.6 + 12, lh = lines * e.fontSize * 1.3 + 6;
			textBox(below, e.label, c[0] - lw / 2, c[1] - lh / 2, lw, lh, e.fontSize, stroke, false, false,
					background == "none" ? "#ffffff" : background);
		}
	}
}

private string arrowEnd(string tag, ArrowHead h) @safe
{
	final switch (h)
	{
	case ArrowHead.none: return "";
	case ArrowHead.arrow: return format(`<a:%s type="triangle" w="med" len="med"/>`, tag);
	case ArrowHead.open: return format(`<a:%s type="arrow" w="med" len="med"/>`, tag);
	case ArrowHead.diamond: return format(`<a:%s type="diamond" w="med" len="med"/>`, tag);
	case ArrowHead.circle, ArrowHead.dot: return format(`<a:%s type="oval" w="med" len="med"/>`, tag);
	// PowerPoint has no hollow line ends
	case ArrowHead.triangle: return format(`<a:%s type="triangle" w="med" len="med"/>`, tag);
	case ArrowHead.diamondOpen: return format(`<a:%s type="diamond" w="med" len="med"/>`, tag);
	// no crow's foot line ends in PowerPoint
	case ArrowHead.erOne, ArrowHead.erMandOne, ArrowHead.erZeroOne: return "";
	case ArrowHead.erMany, ArrowHead.erOneMany, ArrowHead.erZeroMany: return format(`<a:%s type="arrow" w="med" len="med"/>`, tag);
	}
}

/// The .pptx file as bytes.
ubyte[] writePptx(string title, const ref DiagramDocument doc) @safe
{
	SlideBuilder sb;
	sb.m = makeMapper(doc);
	foreach (ref s; doc.shapes)
	{
		sb.idMap[s.id] = (sb.nextId++).to!string;
	}
	foreach (ref s; doc.shapes)
		sb.shape(s);
	foreach (ref e; doc.edges)
	{
		auto a = findShape(doc, e.sourceId), b = findShape(doc, e.targetId);
		if (a !is null && b !is null)
			sb.edge(e, *a, *b, doc.background);
	}

	auto bg = doc.background == "none" || doc.background == "#ffffff" ? ""
		: format(`<p:bg><p:bgPr>%s<a:effectLst/></p:bgPr></p:bg>`, solidFill(doc.background));
	auto slide = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>`
		~ format(`<p:sld xmlns:a="%s" xmlns:r="%s" xmlns:p="%s"><p:cSld name="%s">%s<p:spTree>`, nsA, nsR, nsP, esc(title), bg)
		~ `<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>`
		~ `<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>`
		~ sb.below[] ~ sb.xml[] ~ `</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>`;

	auto slideRels = appender!string;
	slideRels ~= `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">`;
	slideRels ~= `<Relationship Id="rId1" Type="` ~ relBase ~ `slideLayout" Target="../slideLayouts/slideLayout1.xml"/>`;
	foreach (i, h; sb.hyperlinks)
		slideRels ~= format(`<Relationship Id="rId%s" Type="%shyperlink" Target="%s" TargetMode="External"/>`, i + 2, relBase, esc(h));
	slideRels ~= `</Relationships>`;

	return buildZip([
		["[Content_Types].xml", contentTypes],
		["_rels/.rels", rootRels],
		["docProps/core.xml", coreProps(title)],
		["docProps/app.xml", appProps],
		["ppt/presentation.xml", presentationXml(sb.m.slideW, sb.m.slideH)],
		["ppt/_rels/presentation.xml.rels", presentationRels],
		["ppt/presProps.xml", presProps],
		["ppt/viewProps.xml", viewProps],
		["ppt/tableStyles.xml", tableStyles],
		["ppt/slides/slide1.xml", slide],
		["ppt/slides/_rels/slide1.xml.rels", slideRels[]],
		["ppt/slideLayouts/slideLayout1.xml", slideLayout],
		["ppt/slideLayouts/_rels/slideLayout1.xml.rels", slideLayoutRels],
		["ppt/slideMasters/slideMaster1.xml", slideMaster],
		["ppt/slideMasters/_rels/slideMaster1.xml.rels", slideMasterRels],
		["ppt/theme/theme1.xml", theme],
	]);
}

// ------------------------------------------------------------------- package parts

private enum xmlHead = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>`;

private enum contentTypes = xmlHead
	~ `<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">`
	~ `<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>`
	~ `<Default Extension="xml" ContentType="application/xml"/>`
	~ `<Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>`
	~ `<Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"/>`
	~ `<Override PartName="/ppt/slides/slide1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>`
	~ `<Override PartName="/ppt/presProps.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presProps+xml"/>`
	~ `<Override PartName="/ppt/viewProps.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.viewProps+xml"/>`
	~ `<Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>`
	~ `<Override PartName="/ppt/tableStyles.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.tableStyles+xml"/>`
	~ `<Override PartName="/ppt/slideLayouts/slideLayout1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/>`
	~ `<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>`
	~ `<Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>`
	~ `</Types>`;

private enum rootRels = xmlHead
	~ `<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">`
	~ `<Relationship Id="rId1" Type="` ~ relBase ~ `officeDocument" Target="ppt/presentation.xml"/>`
	~ `<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>`
	~ `<Relationship Id="rId3" Type="` ~ relBase ~ `extended-properties" Target="docProps/app.xml"/>`
	~ `</Relationships>`;

private enum appProps = xmlHead
	~ `<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties" `
	~ `xmlns:vt="http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes">`
	~ `<Application>D-Diagram</Application><Slides>1</Slides><PresentationFormat>Widescreen</PresentationFormat></Properties>`;

private string presentationXml(long w, long h) @safe
{
	return xmlHead
	~ `<p:presentation xmlns:a="` ~ nsA ~ `" xmlns:r="` ~ nsR ~ `" xmlns:p="` ~ nsP ~ `" saveSubsetFonts="1">`
	~ `<p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>`
	~ `<p:sldIdLst><p:sldId id="256" r:id="rId2"/></p:sldIdLst>`
	~ format(`<p:sldSz cx="%s" cy="%s"/><p:notesSz cx="6858000" cy="9144000"/>`, w, h)
	~ `<p:defaultTextStyle><a:defPPr><a:defRPr lang="de-DE"/></a:defPPr></p:defaultTextStyle>`
	~ `</p:presentation>`;
}

private enum presentationRels = xmlHead
	~ `<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">`
	~ `<Relationship Id="rId1" Type="` ~ relBase ~ `slideMaster" Target="slideMasters/slideMaster1.xml"/>`
	~ `<Relationship Id="rId2" Type="` ~ relBase ~ `slide" Target="slides/slide1.xml"/>`
	~ `<Relationship Id="rId3" Type="` ~ relBase ~ `presProps" Target="presProps.xml"/>`
	~ `<Relationship Id="rId4" Type="` ~ relBase ~ `viewProps" Target="viewProps.xml"/>`
	~ `<Relationship Id="rId5" Type="` ~ relBase ~ `theme" Target="theme/theme1.xml"/>`
	~ `<Relationship Id="rId6" Type="` ~ relBase ~ `tableStyles" Target="tableStyles.xml"/>`
	~ `</Relationships>`;

private enum presProps = xmlHead
	~ `<p:presentationPr xmlns:a="` ~ nsA ~ `" xmlns:r="` ~ nsR ~ `" xmlns:p="` ~ nsP ~ `"/>`;

private enum viewProps = xmlHead
	~ `<p:viewPr xmlns:a="` ~ nsA ~ `" xmlns:r="` ~ nsR ~ `" xmlns:p="` ~ nsP ~ `">`
	~ `<p:normalViewPr><p:restoredLeft sz="15620"/><p:restoredTop sz="94660"/></p:normalViewPr>`
	~ `<p:slideViewPr><p:cSldViewPr snapToGrid="0"><p:cViewPr varScale="1"><p:scale><a:sx n="100" d="100"/><a:sy n="100" d="100"/></p:scale><p:origin x="0" y="0"/></p:cViewPr><p:guideLst/></p:cSldViewPr></p:slideViewPr>`
	~ `<p:gridSpacing cx="72008" cy="72008"/></p:viewPr>`;

private enum tableStyles = xmlHead
	~ `<a:tblStyleLst xmlns:a="` ~ nsA ~ `" def="{5C22544A-7EE6-4342-B048-85BDC9FD1C3A}"/>`;

private enum emptyTree = `<p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>`
	~ `<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr></p:spTree>`;

private enum slideLayout = xmlHead
	~ `<p:sldLayout xmlns:a="` ~ nsA ~ `" xmlns:r="` ~ nsR ~ `" xmlns:p="` ~ nsP ~ `" type="blank" preserve="1">`
	~ `<p:cSld name="Blank">` ~ emptyTree ~ `</p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>`;

private enum slideLayoutRels = xmlHead
	~ `<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">`
	~ `<Relationship Id="rId1" Type="` ~ relBase ~ `slideMaster" Target="../slideMasters/slideMaster1.xml"/>`
	~ `</Relationships>`;

private enum levelStyle = `<a:lvl1pPr marL="0" algn="l" defTabSz="914400" rtl="0" eaLnBrk="1" latinLnBrk="0" hangingPunct="1">`
	~ `<a:defRPr sz="1800" kern="1200"><a:solidFill><a:schemeClr val="tx1"/></a:solidFill>`
	~ `<a:latin typeface="+mn-lt"/><a:ea typeface="+mn-ea"/><a:cs typeface="+mn-cs"/></a:defRPr></a:lvl1pPr>`;

private enum slideMaster = xmlHead
	~ `<p:sldMaster xmlns:a="` ~ nsA ~ `" xmlns:r="` ~ nsR ~ `" xmlns:p="` ~ nsP ~ `">`
	~ `<p:cSld><p:bg><p:bgRef idx="1001"><a:schemeClr val="bg1"/></p:bgRef></p:bg>` ~ emptyTree ~ `</p:cSld>`
	~ `<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" `
	~ `accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>`
	~ `<p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst>`
	~ `<p:txStyles><p:titleStyle>` ~ levelStyle ~ `</p:titleStyle><p:bodyStyle>` ~ levelStyle
	~ `</p:bodyStyle><p:otherStyle>` ~ levelStyle ~ `</p:otherStyle></p:txStyles></p:sldMaster>`;

private enum slideMasterRels = xmlHead
	~ `<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">`
	~ `<Relationship Id="rId1" Type="` ~ relBase ~ `slideLayout" Target="../slideLayouts/slideLayout1.xml"/>`
	~ `<Relationship Id="rId2" Type="` ~ relBase ~ `theme" Target="../theme/theme1.xml"/>`
	~ `</Relationships>`;

private enum solid = `<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>`;

private enum theme = xmlHead
	~ `<a:theme xmlns:a="` ~ nsA ~ `" name="D-Diagram"><a:themeElements>`
	~ `<a:clrScheme name="D-Diagram">`
	~ `<a:dk1><a:sysClr val="windowText" lastClr="000000"/></a:dk1><a:lt1><a:sysClr val="window" lastClr="FFFFFF"/></a:lt1>`
	~ `<a:dk2><a:srgbClr val="1F2937"/></a:dk2><a:lt2><a:srgbClr val="F3F4F6"/></a:lt2>`
	~ `<a:accent1><a:srgbClr val="206BC4"/></a:accent1><a:accent2><a:srgbClr val="F76707"/></a:accent2>`
	~ `<a:accent3><a:srgbClr val="2FB344"/></a:accent3><a:accent4><a:srgbClr val="F59F00"/></a:accent4>`
	~ `<a:accent5><a:srgbClr val="AE3EC9"/></a:accent5><a:accent6><a:srgbClr val="D63939"/></a:accent6>`
	~ `<a:hlink><a:srgbClr val="206BC4"/></a:hlink><a:folHlink><a:srgbClr val="7B5EA7"/></a:folHlink></a:clrScheme>`
	~ `<a:fontScheme name="Office"><a:majorFont><a:latin typeface="Calibri Light"/><a:ea typeface=""/><a:cs typeface=""/></a:majorFont>`
	~ `<a:minorFont><a:latin typeface="Calibri"/><a:ea typeface=""/><a:cs typeface=""/></a:minorFont></a:fontScheme>`
	~ `<a:fmtScheme name="Office"><a:fillStyleLst>` ~ solid ~ solid ~ solid ~ `</a:fillStyleLst>`
	~ `<a:lnStyleLst><a:ln w="6350">` ~ solid ~ `</a:ln><a:ln w="12700">` ~ solid ~ `</a:ln><a:ln w="19050">` ~ solid ~ `</a:ln></a:lnStyleLst>`
	~ `<a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst>`
	~ `<a:bgFillStyleLst>` ~ solid ~ solid ~ solid ~ `</a:bgFillStyleLst></a:fmtScheme>`
	~ `</a:themeElements><a:objectDefaults/><a:extraClrSchemeLst/></a:theme>`;

unittest
{
	import std.algorithm : canFind;
	import std.zip : ZipArchive;

	DiagramDocument doc;
	doc.shapes = [Shape("a", ShapeKind.rounded, 0, 0, 120, 60, "Start & Ende"), Shape("b", ShapeKind.actor, 300, 0, 40, 80, "Kunde"),
		Shape("c", ShapeKind.diamond, 0, 200, 120, 80, "Frage?")];
	doc.shapes[0].link = "https://example.org";
	doc.edges = [Edge("e1", "a", "b", "ja", EdgeRouting.straight), Edge("e2", "a", "c", "", EdgeRouting.orthogonal),
		Edge("e3", "b", "c", "", EdgeRouting.curved, ArrowHead.circle, ArrowHead.diamond)];
	doc.validate();
	auto bytes = writePptx("Test", doc);
	auto zip = new ZipArchive(bytes);
	foreach (part; ["[Content_Types].xml", "ppt/presentation.xml", "ppt/slides/slide1.xml", "ppt/theme/theme1.xml"])
		assert(part in zip.directory, part);
	auto slide = cast(string) zip.expand(zip.directory["ppt/slides/slide1.xml"]);
	assert(slide.canFind(`prst="roundRect"`) && slide.canFind("Start &amp; Ende") && slide.canFind("<a:custGeom>"));
	assert(slide.canFind("straightConnector1") && slide.canFind(`type="diamond"`));
	auto pres = cast(string) zip.expand(zip.directory["ppt/presentation.xml"]);
	assert(pres.canFind(`<p:sldSz cx="12192000" cy="6858000"/>`));
	auto rels = cast(string) zip.expand(zip.directory["ppt/slides/_rels/slide1.xml.rels"]);
	assert(rels.canFind(`Target="https://example.org" TargetMode="External"`));
}

unittest
{
	import std.algorithm : canFind;
	import std.zip : ZipArchive;

	// tall drawing: own slide size instead of a tiny 16:9 picture
	DiagramDocument doc;
	foreach (i; 0 .. 30)
		doc.shapes ~= Shape("s" ~ i.to!string, ShapeKind.rectangle, 0, i * 100.0, 120, 60, "Schritt");
	auto zip = new ZipArchive(writePptx("Lang", doc));
	auto pres = cast(string) zip.expand(zip.directory["ppt/presentation.xml"]);
	assert(!pres.canFind(`cx="12192000"`));
	auto slide = cast(string) zip.expand(zip.directory["ppt/slides/slide1.xml"]);
	assert(slide.canFind(`sz="1050"`)); // 14 px = 10.5 pt, unscaled
}
