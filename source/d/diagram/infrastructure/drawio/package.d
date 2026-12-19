/// Reads draw.io / diagrams.net files (.drawio, .xml, .drawio.svg) into DiagramDocuments.
///
/// Supported: uncompressed and compressed pages (raw deflate + base64 + URI encoding),
/// several pages, layers, groups/containers (relative coordinates), UserObject wrappers
/// (label, link), HTML labels, edge labels, common shape styles and colours.
/// Not representable in the diagram model and therefore approximated or skipped:
/// images, rotation, waypoints, connectors without a source or target shape.
module d.diagram.infrastructure.drawio;

import std.algorithm : among, canFind, endsWith, max, min, startsWith;
import std.array : appender, split;
import std.conv : to;
import std.math : isFinite;
import std.string : indexOf, lastIndexOf, strip, toLower;

import dxml.dom;
import dxml.util : decodeXML;

import d.diagram.domain;

/// One page of a draw.io file.
struct DrawioPage
{
	string name;
	DiagramDocument document;
	/// Elements that could not be converted (e.g. connectors without both ends).
	size_t skipped;
}

class DrawioFormatException : Exception
{
	this(string msg, string file = __FILE__, size_t line = __LINE__) @safe pure nothrow
	{
		super(msg, file, line);
	}
}

/// True if the text looks like a draw.io document (or an SVG with an embedded one).
bool looksLikeDrawio(string text) @safe
{
	auto head = text[0 .. min($, 4096)];
	return head.canFind("<mxfile") || head.canFind("<mxGraphModel")
		|| (head.canFind("<svg") && text.canFind("mxfile"));
}

/// Parses a draw.io file; throws DrawioFormatException if it is not one or is damaged.
DrawioPage[] readDrawio(string text) @trusted
{
	if (text.startsWith("\uFEFF"))
		text = text[3 .. $];
	DOMEntity!string root;
	try
		root = parseDOM!simpleXML(stripDoctype(text));
	catch (Exception e)
		throw new DrawioFormatException("not an XML document: " ~ e.msg);
	auto top = firstElement(root);
	if (top is null)
		throw new DrawioFormatException("empty document");

	switch (top.name)
	{
	case "mxfile":
		DrawioPage[] pages;
		foreach (ref d; top.children)
			if (d.type == EntityType.elementStart && d.name == "diagram")
				pages ~= readPage(d, attr(d, "name", "Page " ~ (pages.length + 1).to!string));
		if (!pages.length)
			throw new DrawioFormatException("no pages");
		return pages;
	case "mxGraphModel":
		return [convertModel(*top, "Page 1")];
	case "svg":
		// draw.io SVG export: the original file is stored in the `content` attribute
		auto content = attr(*top, "content");
		if (!content.length)
			throw new DrawioFormatException("SVG without embedded draw.io content");
		return readDrawio(content);
	default:
		throw new DrawioFormatException("unknown root element " ~ top.name);
	}
}

// ------------------------------------------------------------------- pages

private DrawioPage readPage(ref DOMEntity!string diagram, string name)
{
	foreach (ref c; diagram.children)
		if (c.type == EntityType.elementStart && c.name == "mxGraphModel")
			return convertModel(c, name);
	string packed;
	foreach (ref c; diagram.children)
		if (c.type == EntityType.text)
			packed ~= c.text;
	packed = packed.strip;
	if (!packed.length)
		throw new DrawioFormatException("page '" ~ name ~ "' is empty");
	auto xml = unpackPage(packed);
	DOMEntity!string dom;
	try
		dom = parseDOM!simpleXML(xml);
	catch (Exception e)
		throw new DrawioFormatException("page '" ~ name ~ "' is damaged: " ~ e.msg);
	auto model = firstElement(dom);
	if (model is null || model.name != "mxGraphModel")
		throw new DrawioFormatException("page '" ~ name ~ "' has no graph model");
	return convertModel(*model, name);
}

/// Compressed page: base64 → raw deflate → URI-encoded XML.
private string unpackPage(string packed)
{
	import std.base64 : Base64;
	import std.uri : decodeComponent;

	ubyte[] raw;
	try
		raw = Base64.decode(packed.removeWhitespace);
	catch (Exception)
		throw new DrawioFormatException("page is neither XML nor compressed data");
	auto xml = cast(string) rawInflate(raw);
	if (xml.startsWith("%"))
	{
		try
			xml = decodeComponent(xml);
		catch (Exception)
			throw new DrawioFormatException("page has invalid URI encoding");
	}
	return xml;
}

private string removeWhitespace(string s) pure @safe
{
	auto r = appender!string;
	foreach (ch; s)
		if (!ch.among(' ', '\n', '\r', '\t'))
			r.put(ch);
	return r.data;
}

private ubyte[] rawInflate(const(ubyte)[] input) @trusted
{
	import etc.c.zlib;

	enum maxSize = 64 * 1024 * 1024;
	z_stream zs;
	if (inflateInit2(&zs, -15) != Z_OK)
		throw new DrawioFormatException("zlib init failed");
	scope (exit)
		inflateEnd(&zs);
	zs.next_in = cast(ubyte*) input.ptr;
	zs.avail_in = cast(uint) input.length;
	ubyte[] output;
	ubyte[16 * 1024] buf;
	while (true)
	{
		zs.next_out = buf.ptr;
		zs.avail_out = cast(uint) buf.length;
		auto rc = inflate(&zs, Z_NO_FLUSH);
		if (rc != Z_OK && rc != Z_STREAM_END)
			throw new DrawioFormatException("compressed page is damaged");
		output ~= buf[0 .. buf.length - zs.avail_out];
		if (output.length > maxSize)
			throw new DrawioFormatException("page is too large");
		if (rc == Z_STREAM_END || (zs.avail_in == 0 && zs.avail_out != 0))
			break;
	}
	return output;
}

// ------------------------------------------------------------------- model

private struct Cell
{
	string id, parent, value, style, link, source, target;
	bool vertex, edge, hidden, hasGeometry;
	double x = 0, y = 0, w = 0, h = 0;
}

private DrawioPage convertModel(ref DOMEntity!string model, string name)
{
	DrawioPage page;
	page.name = name.strip.length ? name.strip : "Page";
	auto bg = color(attr(model, "background"), "#ffffff");
	page.document.background = bg == "none" ? "#ffffff" : bg;
	page.document.grid = attr(model, "grid", "1") != "0";
	page.document.gridSize = clampInt(attr(model, "gridSize", "10"), 2, 100, 10);

	Cell[] cells;
	size_t[string] index;
	foreach (ref r; model.children)
		if (r.type == EntityType.elementStart && r.name == "root")
			foreach (ref c; r.children)
				if (c.type == EntityType.elementStart || c.type == EntityType.elementEmpty)
				{
					auto cell = readCell(c);
					if (!cell.id.length || cell.id in index)
						continue;
					index[cell.id] = cells.length;
					cells ~= cell;
				}

	// absolute position of a cell (children of vertices are relative to their parent)
	bool resolve(string id, out double ax, out double ay, int depth = 0)
	{
		ax = ay = 0;
		auto i = id in index;
		if (i is null || depth > 50)
			return true;
		auto c = &cells[*i];
		if (c.hidden)
			return false;
		double px, py;
		if (!resolve(c.parent, px, py, depth + 1))
			return false;
		if (c.vertex)
		{
			ax = px + c.x;
			ay = py + c.y;
		}
		else
		{
			ax = px;
			ay = py;
		}
		return true;
	}

	string[string] shapeIds; // draw.io id → shape id
	bool[string] usedIds;
	string uniqueId(string want)
	{
		auto id = want;
		if (!id.length || id.length > 64 || id in usedIds)
		{
			size_t n = usedIds.length;
			do
				id = "dio" ~ (n++).to!string;
			while (id in usedIds);
		}
		usedIds[id] = true;
		return id;
	}

	string[][string] edgeLabels; // labels that are child vertices of an edge
	foreach (ref c; cells)
	{
		if (!c.vertex)
			continue;
		auto p = c.parent in index;
		if (p !is null && cells[*p].edge)
		{
			auto t = labelText(c);
			if (t.length)
				edgeLabels[c.parent] ~= t;
			continue;
		}
		double ax, ay;
		auto st = Style(c.style);
		if (!c.hasGeometry || !resolve(c.id, ax, ay) || st.has("group") && !c.value.length)
			continue;
		if (page.document.shapes.length >= maxShapes)
		{
			page.skipped++;
			continue;
		}
		Shape s;
		s.id = uniqueId(c.id);
		s.kind = shapeKind(st);
		// shapes of diagram type plugins, written by our own draw.io export
		if (auto def = findShapeDef(st.get("ddiagramType")))
		{
			s.type = def.type;
			s.kind = def.base;
		}
		s.x = clampCoord(ax);
		s.y = clampCoord(ay);
		s.w = max(4.0, min(c.w, cast(double) coordLimit));
		s.h = max(4.0, min(c.h, cast(double) coordLimit));
		s.text = truncate(labelText(c), maxText);
		auto transparent = s.kind == ShapeKind.text ? "none" : null;
		s.fill = color(st.get("fillColor"), transparent.length ? transparent : "#ffffff");
		s.stroke = color(st.get("strokeColor"), transparent.length ? transparent : "#000000");
		s.strokeWidth = toNumber(st.get("strokeWidth"), 1);
		s.dashed = st.get("dashed") == "1";
		s.textColor = color(st.get("fontColor"), "#000000");
		if (s.textColor == "none")
			s.textColor = "#000000";
		s.fontSize = clampInt(st.get("fontSize"), 6, 96, 11);
		auto fs = clampInt(st.get("fontStyle"), 0, 255, 0);
		s.bold = (fs & 1) != 0;
		s.italic = (fs & 2) != 0;
		s.opacity = toNumber(st.get("opacity"), 100) / 100.0;
		if (c.link.length && c.link.length <= 500 && !c.link.startsWith("data:"))
			s.link = c.link;
		shapeIds[c.id] = s.id;
		page.document.shapes ~= s;
	}

	foreach (ref c; cells)
	{
		if (!c.edge)
			continue;
		double ax, ay;
		if (!resolve(c.id, ax, ay))
			continue;
		auto src = c.source in shapeIds;
		auto dst = c.target in shapeIds;
		if (src is null || dst is null || page.document.edges.length >= maxEdges)
		{
			page.skipped++;
			continue;
		}
		auto st = Style(c.style);
		Edge e;
		e.id = uniqueId(c.id);
		e.sourceId = *src;
		e.targetId = *dst;
		auto parts = [labelText(c)] ~ edgeLabels.get(c.id, null);
		string label;
		foreach (p; parts)
			if (p.length)
				label ~= (label.length ? "\n" : "") ~ p;
		e.label = truncate(label, 500);
		e.routing = routing(st);
		e.endArrow = arrow(st.get("endArrow", "classic"), st.get("endFill", "1") == "0");
		e.startArrow = arrow(st.get("startArrow", "none"), st.get("startFill", "1") == "0");
		auto stroke = color(st.get("strokeColor"), "#000000");
		e.stroke = stroke == "none" ? "#000000" : stroke;
		e.strokeWidth = toNumber(st.get("strokeWidth"), 1);
		e.dashed = st.get("dashed") == "1";
		e.fontSize = clampInt(st.get("fontSize"), 6, 96, 11);
		page.document.edges ~= e;
	}

	page.document.validate();
	return page;
}

private Cell readCell(ref DOMEntity!string e)
{
	Cell c;
	if (e.name == "mxCell")
		fillCell(c, e);
	else if (e.name.among("UserObject", "object"))
	{
		// wrapper: id, label and link on the wrapper, the rest on the inner mxCell
		foreach (ref inner; e.children)
			if (inner.type.among(EntityType.elementStart, EntityType.elementEmpty) && inner.name == "mxCell")
				fillCell(c, inner);
		c.id = attr(e, "id");
		c.value = attr(e, "label");
		c.link = attr(e, "link");
	}
	return c;
}

private void fillCell(ref Cell c, ref DOMEntity!string e)
{
	c.id = attr(e, "id");
	c.parent = attr(e, "parent");
	c.value = attr(e, "value");
	c.style = attr(e, "style");
	c.source = attr(e, "source");
	c.target = attr(e, "target");
	c.vertex = attr(e, "vertex") == "1";
	c.edge = attr(e, "edge") == "1";
	c.hidden = attr(e, "visible") == "0";
	if (e.type != EntityType.elementStart)
		return;
	foreach (ref g; e.children)
		if (g.type.among(EntityType.elementStart, EntityType.elementEmpty) && g.name == "mxGeometry")
		{
			c.hasGeometry = true;
			c.x = toNumber(attr(g, "x"), 0);
			c.y = toNumber(attr(g, "y"), 0);
			c.w = toNumber(attr(g, "width"), 0);
			c.h = toNumber(attr(g, "height"), 0);
		}
}

private string labelText(ref const Cell c)
{
	string v = c.value;
	if (Style(c.style).get("html") == "1" || v.canFind('<') || v.canFind('&'))
		v = htmlToText(v);
	return v.strip;
}

// ------------------------------------------------------------------- styles

/// draw.io style string: "ellipse;whiteSpace=wrap;fillColor=#fff2cc;".
private struct Style
{
	string[string] values;
	string[] names;

	this(string s)
	{
		foreach (part; s.split(';'))
		{
			auto p = part.strip;
			if (!p.length)
				continue;
			auto eq = p.indexOf('=');
			if (eq < 0)
				names ~= p;
			else
				values[p[0 .. eq].strip] = p[eq + 1 .. $].strip;
		}
	}

	string get(string key, string def = null) const
	{
		auto v = key in values;
		return v is null ? def : *v;
	}

	bool has(string name) const
	{
		return names.canFind(name);
	}
}

private ShapeKind shapeKind(ref const Style st)
{
	auto shape = st.get("shape");
	if (!shape.length)
		foreach (n; st.names)
			if (!n.among("html", "whiteSpace"))
			{
				shape = n;
				break;
			}
	switch (shape)
	{
	case "ellipse", "doubleEllipse", "mxgraph.flowchart.start_1", "mxgraph.flowchart.on-page_reference",
			"mxgraph.basic.oval", "mxgraph.flowchart.or", "mxgraph.flowchart.summing_function":
		return ShapeKind.ellipse;
	case "rhombus", "mxgraph.flowchart.decision", "mxgraph.flowchart.sort":
		return ShapeKind.diamond;
	case "triangle", "mxgraph.flowchart.extract_or_measurement", "mxgraph.flowchart.merge_or_storage":
		return ShapeKind.triangle;
	case "hexagon", "mxgraph.basic.polygon", "mxgraph.flowchart.preparation":
		return ShapeKind.hexagon;
	case "parallelogram", "mxgraph.flowchart.data", "trapezoid":
		return ShapeKind.parallelogram;
	case "process", "mxgraph.flowchart.predefined_process":
		return ShapeKind.process;
	case "document", "mxgraph.flowchart.document", "mxgraph.flowchart.multi-document", "tape":
		return ShapeKind.document;
	case "cylinder", "cylinder2", "cylinder3", "datastore", "mxgraph.flowchart.database",
			"mxgraph.flowchart.direct_data", "mxgraph.flowchart.stored_data":
		return ShapeKind.cylinder;
	case "cloud", "mxgraph.basic.cloud_callout":
		return ShapeKind.cloud;
	case "note", "note2", "card", "mxgraph.flowchart.card", "mxgraph.flowchart.paper_tape":
		return ShapeKind.note;
	case "umlActor", "actor", "mxgraph.basic.person":
		return ShapeKind.actor;
	case "mxgraph.flowchart.terminator", "mxgraph.flowchart.start_2", "mxgraph.flowchart.delay":
		return ShapeKind.terminator;
	case "text", "label", "edgeLabel":
		return ShapeKind.text;
	default:
		if (st.get("rounded") == "1")
			return toNumber(st.get("arcSize"), 0) >= 40 ? ShapeKind.terminator : ShapeKind.rounded;
		return ShapeKind.rectangle;
	}
}

private EdgeRouting routing(ref const Style st)
{
	if (st.get("curved") == "1")
		return EdgeRouting.curved;
	auto es = st.get("edgeStyle");
	if (es.length && es != "none")
		return EdgeRouting.orthogonal;
	return EdgeRouting.straight;
}

private ArrowHead arrow(string v, bool hollow = false)
{
	switch (v)
	{
	case "block", "blockThin":
		return hollow ? ArrowHead.triangle : ArrowHead.arrow;
	case "diamond", "diamondThin":
		return hollow ? ArrowHead.diamondOpen : ArrowHead.diamond;
	case "none", "":
		return ArrowHead.none;
	case "open", "openThin", "openAsync", "async", "dash", "halfCircle":
		return ArrowHead.open;
	case "ERone": return ArrowHead.erOne;
	case "ERmandOne": return ArrowHead.erMandOne;
	case "ERmany": return ArrowHead.erMany;
	case "ERoneToMany": return ArrowHead.erOneMany;
	case "ERzeroToOne": return ArrowHead.erZeroOne;
	case "ERzeroToMany": return ArrowHead.erZeroMany;
	case "oval":
		return hollow ? ArrowHead.circle : ArrowHead.dot;
	case "circle", "circlePlus":
		return ArrowHead.circle;
	default:
		return ArrowHead.arrow; // classic, block, blockThin, …
	}
}

/// Normalises a draw.io colour to "#rrggbb" or "none"; unknown values give `def`.
private string color(string v, string def)
{
	v = v.strip.toLower;
	if (v.startsWith("light-dark("))
	{
		auto inner = v["light-dark(".length .. $];
		auto comma = inner.indexOf(',');
		v = (comma >= 0 ? inner[0 .. comma] : inner).strip;
	}
	if (!v.length || v.among("default", "inherit", "swimlane", "indicated"))
		return def;
	if (v.among("none", "transparent"))
		return "none";
	if (v.length == 4 && v[0] == '#')
		v = ['#', v[1], v[1], v[2], v[2], v[3], v[3]].idup;
	if (isValidColor(v))
		return v;
	switch (v)
	{
	case "white": return "#ffffff";
	case "black": return "#000000";
	case "red": return "#ff0000";
	case "green": return "#008000";
	case "blue": return "#0000ff";
	case "yellow": return "#ffff00";
	case "gray", "grey": return "#808080";
	case "orange": return "#ffa500";
	default: return def;
	}
}

// ------------------------------------------------------------------- text

/// Converts an HTML label to plain text with line breaks.
string htmlToText(string html) @safe
{
	auto r = appender!string;
	size_t i;
	while (i < html.length)
	{
		if (html[i] == '<')
		{
			auto end = html.indexOf('>', i);
			if (end < 0)
				break;
			auto tag = html[i + 1 .. end].strip.toLower;
			auto tagName = tag.split(' ');
			auto n = tagName.length ? tagName[0] : "";
			if (n.among("br", "br/", "/div", "/p", "/li", "/tr", "/h1", "/h2", "/h3", "/h4"))
				r.put('\n');
			i = end + 1;
		}
		else if (html[i] == '&')
		{
			auto end = html.indexOf(';', i);
			if (end < 0 || end - i > 10)
			{
				r.put('&');
				i++;
				continue;
			}
			r.put(entity(html[i + 1 .. end]));
			i = end + 1;
		}
		else
			r.put(html[i++]);
	}
	// collapse blank lines and trailing spaces
	auto lines = r.data.split('\n');
	string text;
	foreach (l; lines)
	{
		auto t = l.strip;
		if (t.length || (text.length && !text.endsWith("\n\n")))
			text ~= t ~ "\n";
	}
	return text.strip;
}

private string entity(string name) @safe
{
	import std.utf : encode;

	switch (name)
	{
	case "amp": return "&";
	case "lt": return "<";
	case "gt": return ">";
	case "quot": return "\"";
	case "apos": return "'";
	case "nbsp": return " ";
	case "auml": return "ä";
	case "ouml": return "ö";
	case "uuml": return "ü";
	case "Auml": return "Ä";
	case "Ouml": return "Ö";
	case "Uuml": return "Ü";
	case "szlig": return "ß";
	case "euro": return "€";
	case "copy": return "©";
	case "ndash": return "–";
	case "mdash": return "—";
	case "hellip": return "…";
	case "bull": return "•";
	default:
		if (name.length > 1 && name[0] == '#')
		{
			try
			{
				auto code = name[1] == 'x' || name[1] == 'X' ? name[2 .. $].to!uint(16) : name[1 .. $].to!uint;
				char[4] buf;
				return buf[0 .. encode(buf, cast(dchar) code)].idup;
			}
			catch (Exception)
				return "";
		}
		return "&" ~ name ~ ";";
	}
}

// ------------------------------------------------------------------- helpers

private string attr(E)(ref E e, string name, string def = null)
{
	foreach (a; e.attributes)
		if (a.name == name)
		{
			try
				return decodeXML(a.value);
			catch (Exception)
				return a.value;
		}
	return def;
}

private DOMEntity!string* firstElement(ref DOMEntity!string dom)
{
	foreach (ref c; dom.children)
		if (c.type == EntityType.elementStart || c.type == EntityType.elementEmpty)
			return &c;
	return null;
}

/// dxml does not parse DTDs; draw.io SVG exports contain a plain DOCTYPE line.
private string stripDoctype(string s) @safe
{
	auto i = s.indexOf("<!DOCTYPE");
	if (i < 0)
		return s;
	auto end = s.indexOf('>', i);
	return end < 0 ? s : s[0 .. i] ~ s[end + 1 .. $];
}

private double toNumber(string s, double def) @safe
{
	if (!s.length)
		return def;
	try
	{
		auto v = s.strip.to!double;
		return isFinite(v) ? v : def;
	}
	catch (Exception)
		return def;
}

private int clampInt(string s, int lo, int hi, int def) @safe
{
	auto v = toNumber(s, def);
	return cast(int) (v < lo ? lo : (v > hi ? hi : v));
}

private double clampCoord(double v) @safe
{
	return v < -coordLimit ? -coordLimit : (v > coordLimit ? coordLimit : v);
}

private string truncate(string s, size_t n) @safe
{
	import std.utf : stride;

	if (s.length <= n)
		return s;
	size_t i;
	while (i < s.length && i + stride(s, i) <= n)
		i += stride(s, i);
	return s[0 .. i];
}

// ------------------------------------------------------------------- tests

version (unittest) private string packPage(string xml)
{
	import std.base64 : Base64;
	import std.uri : encodeComponent;
	import etc.c.zlib;

	auto src = cast(ubyte[]) encodeComponent(xml).dup;
	z_stream zs;
	deflateInit2(&zs, 9, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY);
	ubyte[] buf = new ubyte[src.length + 1024];
	zs.next_in = src.ptr;
	zs.avail_in = cast(uint) src.length;
	zs.next_out = buf.ptr;
	zs.avail_out = cast(uint) buf.length;
	deflate(&zs, Z_FINISH);
	auto n = buf.length - zs.avail_out;
	deflateEnd(&zs);
	return Base64.encode(buf[0 .. n]).idup;
}

unittest
{
	enum model = `<mxGraphModel background="#F5F5F5" gridSize="20"><root><mxCell id="0"/><mxCell id="1" parent="0"/>`
		~ `<mxCell id="s" value="Start" style="ellipse;whiteSpace=wrap;html=1;" vertex="1" parent="1">`
		~ `<mxGeometry x="160" y="20" width="120" height="50" as="geometry"/></mxCell>`
		~ `<mxCell id="d" value="Freigabe&lt;br&gt;n&amp;ouml;tig?" style="rhombus;html=1;fillColor=#fff2cc;fontStyle=1" vertex="1" parent="1">`
		~ `<mxGeometry x="160" y="120" width="120" height="80" as="geometry"/></mxCell>`
		~ `<mxCell id="g" value="" style="group" vertex="1" connectable="0" parent="1">`
		~ `<mxGeometry x="400" y="100" width="200" height="200" as="geometry"/></mxCell>`
		~ `<mxCell id="db" value="ERP" style="shape=cylinder3;strokeColor=light-dark(#6c8ebf,#fff);" vertex="1" parent="g">`
		~ `<mxGeometry x="10" y="20" width="60" height="80" as="geometry"/></mxCell>`
		~ `<UserObject label="Wiki" link="https://example.org" id="u"><mxCell style="text;html=1;" vertex="1" parent="1">`
		~ `<mxGeometry x="0" y="300" width="80" height="20" as="geometry"/></mxCell></UserObject>`
		~ `<mxCell id="h" value="hidden" vertex="1" visible="0" parent="1"><mxGeometry width="10" height="10" as="geometry"/></mxCell>`
		~ `<mxCell id="e1" style="edgeStyle=orthogonalEdgeStyle;endArrow=open;dashed=1;" edge="1" parent="1" source="s" target="d">`
		~ `<mxGeometry relative="1" as="geometry"/></mxCell>`
		~ `<mxCell id="lbl" value="ja" style="edgeLabel;html=1;" vertex="1" connectable="0" parent="e2">`
		~ `<mxGeometry x="-0.2" relative="1" as="geometry"/></mxCell>`
		~ `<mxCell id="e2" edge="1" parent="1" source="d" target="db"><mxGeometry relative="1" as="geometry"/></mxCell>`
		~ `<mxCell id="e3" edge="1" parent="1" source="d"><mxGeometry relative="1" as="geometry"><mxPoint x="1" y="2" as="targetPoint"/></mxGeometry></mxCell>`
		~ `</root></mxGraphModel>`;

	void check(DrawioPage p)
	{
		auto d = p.document;
		assert(d.background == "#f5f5f5" && d.gridSize == 20);
		assert(d.shapes.length == 4, d.shapes.length.to!string); // group and hidden cell dropped
		assert(d.shapes[0].kind == ShapeKind.ellipse && d.shapes[0].text == "Start");
		assert(d.shapes[1].kind == ShapeKind.diamond && d.shapes[1].text == "Freigabe\nnötig?");
		assert(d.shapes[1].fill == "#fff2cc" && d.shapes[1].bold && d.shapes[1].fontSize == 11);
		assert(d.shapes[2].kind == ShapeKind.cylinder && d.shapes[2].x == 410 && d.shapes[2].y == 120);
		assert(d.shapes[2].stroke == "#6c8ebf");
		assert(d.shapes[3].kind == ShapeKind.text && d.shapes[3].text == "Wiki"
				&& d.shapes[3].link == "https://example.org" && d.shapes[3].fill == "none");
		assert(d.edges.length == 2 && p.skipped == 1); // e3 has no target
		assert(d.edges[0].routing == EdgeRouting.orthogonal && d.edges[0].endArrow == ArrowHead.open && d.edges[0].dashed);
		assert(d.edges[1].routing == EdgeRouting.straight && d.edges[1].endArrow == ArrowHead.arrow);
		assert(d.edges[1].label == "ja" && d.edges[1].targetId == "db");
	}

	// uncompressed, inside <mxfile>
	auto pages = readDrawio(`<?xml version="1.0"?><mxfile host="app.diagrams.net"><diagram name="Freigabe" id="p1">`
			~ model ~ `</diagram></mxfile>`);
	assert(pages.length == 1 && pages[0].name == "Freigabe");
	check(pages[0]);

	// bare graph model
	check(readDrawio(model)[0]);

	// compressed pages
	auto packed = packPage(model);
	pages = readDrawio(`<mxfile><diagram name="A">` ~ packed ~ `</diagram><diagram name="B">` ~ packed ~ `</diagram></mxfile>`);
	assert(pages.length == 2 && pages[1].name == "B");
	check(pages[1]);

	// SVG export with embedded file
	import std.array : replace;

	auto file = `<mxfile><diagram name="S">` ~ packed ~ `</diagram></mxfile>`;
	auto esc = file.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace(`"`, "&quot;");
	pages = readDrawio(`<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" `
			~ `"http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd"><svg xmlns="http://www.w3.org/2000/svg" content="`
			~ esc ~ `"><g/></svg>`);
	assert(pages.length == 1 && pages[0].name == "S");
	check(pages[0]);

	assert(looksLikeDrawio(file) && !looksLikeDrawio(`{"shapes":[]}`));
	foreach (bad; [`{"a":1}`, `<mxfile></mxfile>`, `<mxfile><diagram name="x">%%%</diagram></mxfile>`, `<html/>`])
	{
		try
		{
			readDrawio(bad);
			assert(false, bad);
		}
		catch (DrawioFormatException)
		{
		}
	}
	assert(htmlToText(`<div>a&nbsp;b</div><div><b>c</b></div>&#8364;`) == "a b\nc\n€");
}
