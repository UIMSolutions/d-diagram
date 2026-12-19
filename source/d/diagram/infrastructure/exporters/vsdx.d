/// Writes a diagram as a Visio drawing (.vsdx, Visio 2013+ format) with one page.
/// Shapes carry their own geometry (relative coordinates, so they resize correctly);
/// connectors are 1-D shapes glued to their shapes (dynamic glue).
module d.diagram.infrastructure.exporters.vsdx;

import std.algorithm : max, min;
import std.array : Appender, appender, split;
import std.conv : to;
import std.format : format;

import d.diagram.domain;
import d.diagram.infrastructure.exporters.common;

private enum pxPerIn = 96.0;
private enum pad = 24.0; // px around the drawing
private enum ns = "http://schemas.microsoft.com/office/visio/2012/main";
private enum nsR = "http://schemas.openxmlformats.org/officeDocument/2006/relationships";
private enum visioRel = "http://schemas.microsoft.com/visio/2010/relationships/";

private struct Page
{
	double bx, by, w, h; // px origin, page size in inches

	double x(double px) const @safe { return (px - bx + pad) / pxPerIn; }
	double y(double py) const @safe { return h - (py - by + pad) / pxPerIn; }
}

private string cell(string name, double v, string unit = null) @safe
{
	return format(`<Cell N="%s" V="%s"%s/>`, name, num(v, 6), unit.length ? ` U="` ~ unit ~ `"` : "");
}

private string cell(string name, string v) @safe
{
	return format(`<Cell N="%s" V="%s"/>`, name, esc(v));
}

private string cellF(string name, double v, string formula) @safe
{
	return format(`<Cell N="%s" V="%s" F="%s"/>`, name, num(v, 6), esc(formula));
}

private void lineCells(ref Appender!string a, string color, double widthPx, bool dashed, double opacity = 1) @safe
{
	if (color == "none" || widthPx <= 0)
	{
		a ~= cell("LinePattern", 0);
		return;
	}
	a ~= cell("LineWeight", widthPx / pxPerIn, "PT");
	a ~= cell("LineColor", color);
	a ~= cell("LinePattern", dashed ? 2 : 1);
	if (opacity < 1)
		a ~= cell("LineColorTrans", 1 - opacity);
}

private void charSection(ref Appender!string a, int fontPx, string color, bool bold, bool italic, string align_ = "center") @safe
{
	a ~= `<Section N="Character"><Row IX="0">`;
	a ~= cell("Color", color == "none" ? "#000000" : color);
	a ~= cell("Size", fontPx / pxPerIn, "PT");
	a ~= cell("Style", (bold ? 1 : 0) | (italic ? 2 : 0));
	a ~= `</Row></Section><Section N="Paragraph"><Row IX="0">` ~ cell("HorzAlign", align_ == "left" ? 0 : align_ == "right" ? 2 : 1) ~ `</Row></Section>`;
}

private string geometrySection(const ref Shape s, ShapePath p, int ix, bool noFill, bool noLine) @safe
{
	auto a = appender!string;
	a ~= format(`<Section N="Geometry" IX="%s">`, ix);
	a ~= cell("NoFill", noFill ? 1 : 0) ~ cell("NoLine", noLine ? 1 : 0) ~ cell("NoShow", 0) ~ cell("NoSnap", 0);
	int row = 1;
	double[2] start = [0, 0];
	// relative coordinates: x / width, y measured from the bottom
	double rx(double v) { return v / s.w; }
	double ry(double v) { return 1 - v / s.h; }
	foreach (sg; p.segs)
	{
		final switch (sg.kind)
		{
		case SegKind.move:
			start = sg.pts[0];
			a ~= format(`<Row T="RelMoveTo" IX="%s">%s%s</Row>`, row++, cell("X", rx(sg.pts[0][0])), cell("Y", ry(sg.pts[0][1])));
			break;
		case SegKind.line:
			a ~= format(`<Row T="RelLineTo" IX="%s">%s%s</Row>`, row++, cell("X", rx(sg.pts[0][0])), cell("Y", ry(sg.pts[0][1])));
			break;
		case SegKind.cubic:
			a ~= format(`<Row T="RelCubBezTo" IX="%s">%s%s%s%s%s%s</Row>`, row++, cell("X", rx(sg.pts[2][0])),
					cell("Y", ry(sg.pts[2][1])), cell("A", rx(sg.pts[0][0])), cell("B", ry(sg.pts[0][1])),
					cell("C", rx(sg.pts[1][0])), cell("D", ry(sg.pts[1][1])));
			break;
		case SegKind.quad:
			a ~= format(`<Row T="RelQuadBezTo" IX="%s">%s%s%s%s</Row>`, row++, cell("X", rx(sg.pts[1][0])),
					cell("Y", ry(sg.pts[1][1])), cell("A", rx(sg.pts[0][0])), cell("B", ry(sg.pts[0][1])));
			break;
		case SegKind.close:
			// a filled Visio geometry must end where it started
			a ~= format(`<Row T="RelLineTo" IX="%s">%s%s</Row>`, row++, cell("X", rx(start[0])), cell("Y", ry(start[1])));
			break;
		}
	}
	a ~= "</Section>";
	return a[];
}

private string shapeXml(const ref Shape s, int id, const ref Page pg) @safe
{
	auto a = appender!string;
	immutable w = s.w / pxPerIn, h = s.h / pxPerIn;
	auto shapeName = esc(s.type.length ? s.type : cast(string) s.kind);
	a ~= format(`<Shape ID="%s" NameU="%s.%s" Name="%s.%s" Type="Shape" LineStyle="0" FillStyle="0" TextStyle="0">`,
			id, shapeName, id, shapeName, id);
	a ~= cell("PinX", pg.x(s.x + s.w / 2), "IN") ~ cell("PinY", pg.y(s.y + s.h / 2), "IN");
	a ~= cell("Width", w, "IN") ~ cell("Height", h, "IN");
	a ~= cellF("LocPinX", w / 2, "Width*0.5") ~ cellF("LocPinY", h / 2, "Height*0.5");
	a ~= cell("Angle", 0) ~ cell("FlipX", 0) ~ cell("FlipY", 0);
	immutable isText = s.kind == ShapeKind.text;
	if (isText)
		a ~= cell("LinePattern", 0) ~ cell("FillPattern", 0);
	else
	{
		lineCells(a, s.stroke, s.strokeWidth, s.dashed, s.opacity);
		if (s.fill == "none")
			a ~= cell("FillPattern", 0);
		else
		{
			a ~= cell("FillForegnd", s.fill) ~ cell("FillPattern", 1);
			if (s.opacity < 1)
				a ~= cell("FillForegndTrans", 1 - s.opacity);
		}
	}
	auto def = findShapeDef(s.type);
	auto tb = shapeTextBox(s);
	a ~= cell("VerticalAlign", def !is null ? (tb.valign == "top" ? 0 : tb.valign == "bottom" ? 2 : 1)
			: s.kind == ShapeKind.actor ? 0 : 1);
	if (def !is null)
	{
		// text block = text area of the plugin shape (Visio y axis points up)
		immutable tw = tb.w / pxPerIn, th = tb.h / pxPerIn;
		a ~= cell("TxtPinX", (tb.x - s.x + tb.w / 2) / pxPerIn, "IN") ~ cell("TxtPinY", (s.y + s.h - tb.y - tb.h / 2) / pxPerIn, "IN");
		a ~= cell("TxtWidth", tw, "IN") ~ cell("TxtHeight", th, "IN");
		a ~= cell("TxtLocPinX", tw / 2, "IN") ~ cell("TxtLocPinY", th / 2, "IN");
	}
	else if (s.kind == ShapeKind.actor && s.text.length)
	{
		// label below the figure
		immutable tw = max(s.w * 3, 120.0) / pxPerIn, th = s.fontSize * 2.4 / pxPerIn;
		a ~= cellF("TxtPinX", w / 2, "Width*0.5") ~ cell("TxtPinY", -th / 2 - 2 / pxPerIn, "IN");
		a ~= cell("TxtWidth", tw, "IN") ~ cell("TxtHeight", th, "IN");
		a ~= cell("TxtLocPinX", tw / 2, "IN") ~ cell("TxtLocPinY", th / 2, "IN");
	}
	charSection(a, s.fontSize, s.textColor, s.bold, s.italic, def !is null ? tb.align_ : "center");
	if (s.link.length && isExternalLink(s.link))
		a ~= `<Section N="Hyperlink"><Row N="Row_1">` ~ cell("Address", s.link) ~ cell("Default", 1) ~ `</Row></Section>`;
	foreach (i, p; shapePaths(s))
		a ~= geometrySection(s, p, cast(int) i, isText || !p.filled, isText);
	if (s.text.length)
		a ~= `<Text><cp IX="0"/><pp IX="0"/>` ~ esc(s.text) ~ `</Text>`;
	a ~= `</Shape>`;
	return a[];
}

private int arrowCode(ArrowHead h) @safe
{
	final switch (h)
	{
	case ArrowHead.none: return 0;
	case ArrowHead.arrow: return 4;
	case ArrowHead.open: return 1;
	case ArrowHead.diamond: return 11;
	case ArrowHead.circle: return 20;
	case ArrowHead.dot: return 10; // filled circle
	case ArrowHead.triangle: return 14; // hollow triangle
	case ArrowHead.diamondOpen: return 22; // hollow diamond
	// crow's foot: approximated (Visio's ER line ends are not in the standard set)
	case ArrowHead.erOne, ArrowHead.erMandOne, ArrowHead.erZeroOne: return 0;
	case ArrowHead.erMany, ArrowHead.erOneMany, ArrowHead.erZeroMany: return 1;
	}
}

private string connectorXml(const ref Edge e, const ref Shape a, const ref Shape b, int id, int idA, int idB,
		const ref Page pg) @safe
{
	auto route = edgeRoute(a, b, e.routing);
	auto pts = routePolyline(route);
	import std.math : atan2, cos, sin, sqrt;

	immutable bx = pg.x(pts[0][0]), by = pg.y(pts[0][1]);
	immutable ex = pg.x(pts[$ - 1][0]), ey = pg.y(pts[$ - 1][1]);
	// 1-D convention: the local x axis runs from Begin to End (Width = length, rotated by Angle)
	immutable len = sqrt((ex - bx) ^^ 2 + (ey - by) ^^ 2);
	immutable ang = len > 1e-9 ? atan2(ey - by, ex - bx) : 0.0;
	immutable ca = cos(ang), sa = sin(ang);
	double[2] local(double[2] p)
	{
		immutable dx = pg.x(p[0]) - bx, dy = pg.y(p[1]) - by;
		return [dx * ca + dy * sa, -dx * sa + dy * ca];
	}

	auto x = appender!string;
	x ~= format(`<Shape ID="%s" NameU="Dynamic connector.%s" Name="Dynamic connector.%s" Type="Shape" LineStyle="0" FillStyle="0" TextStyle="0">`, id, id, id);
	x ~= cellF("PinX", (bx + ex) / 2, "(BeginX+EndX)/2") ~ cellF("PinY", (by + ey) / 2, "(BeginY+EndY)/2");
	x ~= cellF("Width", len, "SQRT((EndX-BeginX)^2+(EndY-BeginY)^2)") ~ cell("Height", 0);
	x ~= cellF("LocPinX", len / 2, "Width*0.5") ~ cell("LocPinY", 0);
	x ~= cellF("Angle", ang, "ATAN2(EndY-BeginY,EndX-BeginX)") ~ cell("FlipX", 0) ~ cell("FlipY", 0);
	x ~= cellF("BeginX", bx, "_WALKGLUE(BegTrigger,EndTrigger,WalkPreference)");
	x ~= cellF("BeginY", by, "_WALKGLUE(BegTrigger,EndTrigger,WalkPreference)");
	x ~= cellF("EndX", ex, "_WALKGLUE(EndTrigger,BegTrigger,WalkPreference)");
	x ~= cellF("EndY", ey, "_WALKGLUE(EndTrigger,BegTrigger,WalkPreference)");
	x ~= cellF("BegTrigger", 2, format("_XFTRIGGER(Sheet.%s!EventXFMod)", idA));
	x ~= cellF("EndTrigger", 2, format("_XFTRIGGER(Sheet.%s!EventXFMod)", idB));
	x ~= cell("ObjType", 2);
	final switch (e.routing)
	{
	case EdgeRouting.straight: x ~= cell("ShapeRouteStyle", 16) ~ cell("ConLineRouteExt", 1); break;
	case EdgeRouting.orthogonal: x ~= cell("ShapeRouteStyle", 1) ~ cell("ConLineRouteExt", 1); break;
	case EdgeRouting.curved: x ~= cell("ShapeRouteStyle", 1) ~ cell("ConLineRouteExt", 2); break;
	}
	auto stroke = e.stroke == "none" ? "#000000" : e.stroke;
	lineCells(x, stroke, e.strokeWidth, e.dashed);
	x ~= cell("BeginArrow", arrowCode(e.startArrow)) ~ cell("EndArrow", arrowCode(e.endArrow));
	x ~= cell("BeginArrowSize", 2) ~ cell("EndArrowSize", 2);
	x ~= cell("FillPattern", 0);
	if (e.label.length)
	{
		// label at the middle, always upright (cells must precede the sections)
		size_t longest;
		foreach (line; e.label.split("\n"))
			longest = max(longest, line.length);
		immutable tw = (longest * e.fontSize * 0.6 + 12) / pxPerIn, th = (e.label.split("\n").length * e.fontSize * 1.3 + 6) / pxPerIn;
		x ~= cellF("TxtPinX", len / 2, "Width*0.5") ~ cell("TxtPinY", 0);
		x ~= cell("TxtWidth", tw, "IN") ~ cell("TxtHeight", th, "IN");
		x ~= cell("TxtLocPinX", tw / 2, "IN") ~ cell("TxtLocPinY", th / 2, "IN");
		x ~= cellF("TxtAngle", -ang, "-Angle");
	}
	charSection(x, e.fontSize, stroke, false, false);
	x ~= `<Section N="Geometry" IX="0">` ~ cell("NoFill", 1) ~ cell("NoLine", 0) ~ cell("NoShow", 0) ~ cell("NoSnap", 0);
	foreach (i, p; pts)
	{
		auto l = local(p);
		x ~= format(`<Row T="%s" IX="%s">%s%s</Row>`, i == 0 ? "MoveTo" : "LineTo", i + 1, cell("X", l[0], "IN"), cell("Y", l[1], "IN"));
	}
	x ~= `</Section>`;
	if (e.label.length)
		x ~= `<Text><cp IX="0"/><pp IX="0"/>` ~ esc(e.label) ~ `</Text>`;
	x ~= `</Shape>`;
	return x[];
}

/// The .vsdx file as bytes.
ubyte[] writeVsdx(string title, const ref DiagramDocument doc) @safe
{
	auto b = exportBounds(doc);
	Page pg;
	pg.bx = b[0];
	pg.by = b[1];
	pg.w = (b[2] - b[0] + 2 * pad) / pxPerIn;
	pg.h = (b[3] - b[1] + 2 * pad) / pxPerIn;

	auto shapes = appender!string, connects = appender!string;
	int[string] ids;
	int next = 1;
	foreach (ref s; doc.shapes)
		ids[s.id] = next++;
	// connectors first so they lie under the shapes
	foreach (ref e; doc.edges)
	{
		auto sa = findShape(doc, e.sourceId), sb = findShape(doc, e.targetId);
		if (sa is null || sb is null)
			continue;
		immutable id = next++, ia = ids[sa.id], ib = ids[sb.id];
		shapes ~= connectorXml(e, *sa, *sb, id, ia, ib, pg);
		connects ~= format(`<Connect FromSheet="%s" FromCell="BeginX" FromPart="9" ToSheet="%s" ToCell="PinX" ToPart="3"/>`, id, ia);
		connects ~= format(`<Connect FromSheet="%s" FromCell="EndX" FromPart="12" ToSheet="%s" ToCell="PinX" ToPart="3"/>`, id, ib);
	}
	foreach (ref s; doc.shapes)
		shapes ~= shapeXml(s, ids[s.id], pg);

	auto page = xmlHead ~ format(`<PageContents xmlns="%s" xmlns:r="%s" xml:space="preserve"><Shapes>%s</Shapes>%s</PageContents>`,
			ns, nsR, shapes[], connects[].length ? "<Connects>" ~ connects[] ~ "</Connects>" : "");

	auto pages = xmlHead ~ format(`<Pages xmlns="%s" xmlns:r="%s" xml:space="preserve"><Page ID="0" NameU="Page-1" Name="%s" ViewScale="-1" ViewCenterX="%s" ViewCenterY="%s">`
			~ `<PageSheet LineStyle="0" FillStyle="0" TextStyle="0">%s%s%s%s%s%s%s</PageSheet><Rel r:id="rId1"/></Page></Pages>`,
			ns, nsR, esc(title.length ? title : "Page-1"), num(pg.w / 2, 4), num(pg.h / 2, 4),
			cell("PageWidth", pg.w, "IN"), cell("PageHeight", pg.h, "IN"), cell("ShdwOffsetX", 0.125),
			cell("ShdwOffsetY", -0.125), cell("PageScale", 1, "IN"), cell("DrawingScale", 1, "IN"),
			cell("DrawingSizeType", 0) ~ cell("DrawingScaleType", 0) ~ cell("InhibitSnap", 0) ~ cell("UIVisibility", 0));

	auto windows = xmlHead ~ format(`<Windows ClientWidth="1600" ClientHeight="900" xmlns="%s" xmlns:r="%s" xml:space="preserve">`
			~ `<Window ID="0" WindowType="Drawing" WindowState="1073741824" WindowLeft="0" WindowTop="0" WindowWidth="1600" WindowHeight="900" `
			~ `ContainerType="Page" Page="0" ViewScale="-1" ViewCenterX="%s" ViewCenterY="%s"><ShowRulers>1</ShowRulers><ShowGrid>%s</ShowGrid>`
			~ `<ShowPageBreaks>0</ShowPageBreaks><ShowGuides>1</ShowGuides><ShowConnectionPoints>1</ShowConnectionPoints>`
			~ `<GlueSettings>9</GlueSettings><SnapSettings>65847</SnapSettings><SnapExtensions>34</SnapExtensions><SnapAngles/>`
			~ `<DynamicGridEnabled>1</DynamicGridEnabled><TabSplitterPos>0.5</TabSplitterPos></Window></Windows>`,
			ns, nsR, num(pg.w / 2, 4), num(pg.h / 2, 4), doc.grid ? 1 : 0);

	return buildZip([
		["[Content_Types].xml", contentTypes],
		["_rels/.rels", rootRels],
		["docProps/core.xml", coreProps(title)],
		["docProps/app.xml", appProps],
		["visio/document.xml", document],
		["visio/_rels/document.xml.rels", documentRels],
		["visio/windows.xml", windows],
		["visio/pages/pages.xml", pages],
		["visio/pages/_rels/pages.xml.rels", pagesRels],
		["visio/pages/page1.xml", page],
	]);
}

// ------------------------------------------------------------------- package parts

private enum xmlHead = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>`;

private enum contentTypes = xmlHead
	~ `<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">`
	~ `<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>`
	~ `<Default Extension="xml" ContentType="application/xml"/>`
	~ `<Override PartName="/visio/document.xml" ContentType="application/vnd.ms-visio.drawing.main+xml"/>`
	~ `<Override PartName="/visio/pages/pages.xml" ContentType="application/vnd.ms-visio.pages+xml"/>`
	~ `<Override PartName="/visio/pages/page1.xml" ContentType="application/vnd.ms-visio.page+xml"/>`
	~ `<Override PartName="/visio/windows.xml" ContentType="application/vnd.ms-visio.windows+xml"/>`
	~ `<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>`
	~ `<Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>`
	~ `</Types>`;

private enum rootRels = xmlHead
	~ `<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">`
	~ `<Relationship Id="rId1" Type="` ~ visioRel ~ `document" Target="visio/document.xml"/>`
	~ `<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>`
	~ `<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/>`
	~ `</Relationships>`;

private enum appProps = xmlHead
	~ `<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties" `
	~ `xmlns:vt="http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes"><Application>D-Diagram</Application></Properties>`;

private enum documentRels = xmlHead
	~ `<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">`
	~ `<Relationship Id="rId1" Type="` ~ visioRel ~ `pages" Target="pages/pages.xml"/>`
	~ `<Relationship Id="rId2" Type="` ~ visioRel ~ `windows" Target="windows.xml"/>`
	~ `</Relationships>`;

private enum pagesRels = xmlHead
	~ `<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">`
	~ `<Relationship Id="rId1" Type="` ~ visioRel ~ `page" Target="page1.xml"/>`
	~ `</Relationships>`;

private enum document = xmlHead
	~ `<VisioDocument xmlns="` ~ ns ~ `" xmlns:r="` ~ nsR ~ `" xml:space="preserve">`
	~ `<DocumentSettings TopPage="0" DefaultTextStyle="0" DefaultLineStyle="0" DefaultFillStyle="0" DefaultGuideStyle="0">`
	~ `<GlueSettings>9</GlueSettings><SnapSettings>65847</SnapSettings><SnapExtensions>34</SnapExtensions><SnapAngles/>`
	~ `<DynamicGridEnabled>1</DynamicGridEnabled><ProtectStyles>0</ProtectStyles><ProtectShapes>0</ProtectShapes>`
	~ `<ProtectMasters>0</ProtectMasters><ProtectBkgnds>0</ProtectBkgnds></DocumentSettings>`
	~ `<Colors><ColorEntry IX="0" RGB="#000000"/><ColorEntry IX="1" RGB="#FFFFFF"/></Colors>`
	~ `<FaceNames><FaceName NameU="Calibri" UnicodeRanges="-536859905 -1073732485 9 0" CharSets="536871423 0" Panose="2 15 5 2 2 2 4 3 2 4" Flags="325"/></FaceNames>`
	~ `<StyleSheets><StyleSheet ID="0" NameU="No Style" IsCustomNameU="1" Name="No Style" IsCustomName="1">`
	~ `<Cell N="EnableLineProps" V="1"/><Cell N="EnableFillProps" V="1"/><Cell N="EnableTextProps" V="1"/><Cell N="HideForApply" V="0"/>`
	~ `<Cell N="LineWeight" V="0.01041666666666667"/><Cell N="LineColor" V="0"/><Cell N="LinePattern" V="1"/><Cell N="Rounding" V="0"/>`
	~ `<Cell N="EndArrowSize" V="2"/><Cell N="BeginArrow" V="0"/><Cell N="EndArrow" V="0"/><Cell N="LineCap" V="0"/><Cell N="BeginArrowSize" V="2"/>`
	~ `<Cell N="LineColorTrans" V="0"/><Cell N="FillForegnd" V="1"/><Cell N="FillBkgnd" V="0"/><Cell N="FillPattern" V="1"/>`
	~ `<Cell N="FillForegndTrans" V="0"/><Cell N="FillBkgndTrans" V="0"/><Cell N="ShdwPattern" V="0"/>`
	~ `<Cell N="LeftMargin" V="0.05555555555555555"/><Cell N="RightMargin" V="0.05555555555555555"/>`
	~ `<Cell N="TopMargin" V="0.05555555555555555"/><Cell N="BottomMargin" V="0.05555555555555555"/>`
	~ `<Cell N="VerticalAlign" V="1"/><Cell N="TextBkgnd" V="0"/><Cell N="TextDirection" V="0"/>`
	~ `<Section N="Character"><Row IX="0"><Cell N="Font" V="Calibri"/><Cell N="Color" V="0"/><Cell N="Style" V="0"/>`
	~ `<Cell N="Case" V="0"/><Cell N="Pos" V="0"/><Cell N="FontScale" V="1"/><Cell N="Size" V="0.1666666666666667"/></Row></Section>`
	~ `<Section N="Paragraph"><Row IX="0"><Cell N="IndFirst" V="0"/><Cell N="IndLeft" V="0"/><Cell N="IndRight" V="0"/>`
	~ `<Cell N="SpLine" V="-1.2"/><Cell N="SpBefore" V="0"/><Cell N="SpAfter" V="0"/><Cell N="HorzAlign" V="1"/></Row></Section>`
	~ `</StyleSheet></StyleSheets></VisioDocument>`;

unittest
{
	import std.algorithm : canFind;
	import std.zip : ZipArchive;

	DiagramDocument doc;
	doc.shapes = [Shape("a", ShapeKind.ellipse, 0, 0, 120, 60, "Start & Ende"), Shape("b", ShapeKind.actor, 300, 0, 40, 80, "Kunde"),
		Shape("c", ShapeKind.process, 0, 200, 120, 80, "Schritt")];
	doc.shapes[0].link = "https://example.org";
	doc.edges = [Edge("e1", "a", "b", "ja", EdgeRouting.straight), Edge("e2", "a", "c", "", EdgeRouting.curved,
			ArrowHead.none, ArrowHead.open)];
	doc.validate();
	auto zip = new ZipArchive(writeVsdx("Test", doc));
	foreach (part; ["[Content_Types].xml", "visio/document.xml", "visio/pages/pages.xml", "visio/pages/page1.xml"])
		assert(part in zip.directory, part);
	auto page = cast(string) zip.expand(zip.directory["visio/pages/page1.xml"]);
	assert(page.canFind("Start &amp; Ende") && page.canFind(`T="RelCubBezTo"`) && page.canFind("https://example.org"));
	assert(page.canFind(`<Connect FromSheet="4" FromCell="BeginX" FromPart="9" ToSheet="1"`));
	assert(page.canFind(`<Cell N="EndArrow" V="1"/>`));
	// process: outline + two detail lines without fill
	assert(page.canFind(`<Section N="Geometry" IX="1"><Cell N="NoFill" V="1"/>`));
}
