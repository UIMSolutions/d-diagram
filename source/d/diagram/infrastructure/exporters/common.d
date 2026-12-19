/// Helpers shared by the exporters.
module d.diagram.infrastructure.exporters.common;

import std.array : appender;
import std.format : format;

import d.diagram.domain;

/// Escapes text for XML content and attributes.
string esc(string s) pure @safe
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
		case '\'': a ~= "&apos;"; break;
		case '\n': a ~= "&#10;"; break;
		case '\r', '\t': a ~= ' '; break;
		default:
			// characters not allowed in XML 1.0
			if (c < 0x20)
				break;
			a ~= c;
		}
	}
	return a[];
}

/// Number without needless digits ("12", "0.5", "1.2346").
string num(double v, int digits = 4) @safe
{
	import std.math : isFinite, round;
	import std.conv : to;

	if (!isFinite(v))
		return "0";
	immutable f = 10.0 ^^ digits;
	auto r = round(v * f) / f;
	auto s = format("%.*f", digits, r);
	import std.string : indexOf;

	if (s.indexOf('.') >= 0)
	{
		while (s[$ - 1] == '0')
			s = s[0 .. $ - 1];
		if (s[$ - 1] == '.')
			s = s[0 .. $ - 1];
	}
	return s == "-0" || s == "" ? "0" : s;
}

/// Bounding box of all shapes incl. labels outside of them (actor, plugin shapes); [x0, y0, x1, y1].
double[4] exportBounds(const ref DiagramDocument doc) @safe
{
	if (!doc.shapes.length)
		return [0, 0, 200, 100];
	import std.algorithm : max, min;

	auto b = doc.bounds;
	foreach (ref s; doc.shapes)
	{
		auto e = shapeExtent(s);
		b = [min(b[0], e[0]), min(b[1], e[1]), max(b[2], e[2]), max(b[3], e[3])];
	}
	return b;
}

/// Shape by id or null.
const(Shape)* findShape(return ref const DiagramDocument doc, string id) @trusted
{
	foreach (ref s; doc.shapes)
		if (s.id == id)
			return &s;
	return null;
}

/// Hyperlink that may be written into an Office file (absolute web or mail address).
bool isExternalLink(string link) pure @safe
{
	import std.algorithm : startsWith;

	return link.startsWith("http://") || link.startsWith("https://") || link.startsWith("mailto:");
}

/// Builds a ZIP (OOXML package) from path → content.
ubyte[] buildZip(string[2][] files) @trusted
{
	import std.datetime.systime : Clock;
	import std.zip : ArchiveMember, CompressionMethod, ZipArchive;

	auto zip = new ZipArchive;
	foreach (f; files)
	{
		auto m = new ArchiveMember;
		m.name = f[0];
		m.expandedData = cast(ubyte[]) f[1].dup;
		m.compressionMethod = CompressionMethod.deflate;
		m.time = Clock.currTime;
		zip.addMember(m);
	}
	return cast(ubyte[]) zip.build();
}

/// Core document properties (docProps/core.xml).
string coreProps(string title) @safe
{
	import std.datetime.systime : Clock;

	auto now = Clock.currTime.toUTC.toISOExtString;
	if (now.length > 19)
		now = now[0 .. 19];
	return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>`
		~ `<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" `
		~ `xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" `
		~ `xmlns:dcmitype="http://purl.org/dc/dcmitype/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">`
		~ `<dc:title>` ~ esc(title) ~ `</dc:title><dc:creator>D-Diagram</dc:creator>`
		~ `<dcterms:created xsi:type="dcterms:W3CDTF">` ~ now ~ `Z</dcterms:created>`
		~ `<dcterms:modified xsi:type="dcterms:W3CDTF">` ~ now ~ `Z</dcterms:modified>`
		~ `</cp:coreProperties>`;
}

unittest
{
	assert(esc("a<b>&\"c\"\n") == "a&lt;b&gt;&amp;&quot;c&quot;&#10;");
	assert(num(1.23456789) == "1.2346" && num(2.0) == "2" && num(-0.00001) == "0");
	assert(num(50, 0) == "50" && num(120.5, 0) == "121" && num(100) == "100");
	assert(isExternalLink("https://x") && !isExternalLink("javascript:alert(1)"));
}
