/// Reads and writes plugin manifests (`plugin.json`, format "d-diagram-plugin/1").
/// See docs/plugins.md for the format.
module d.diagram.infrastructure.plugins;

import std.algorithm : canFind;
import std.traits : EnumMembers;

import vibe.data.json;

import d.diagram.domain;
import d.diagram.infrastructure.serialization : fromJsonLenient;

enum pluginFormat = "d-diagram-plugin/1";
enum maxManifestSize = 2 * 1024 * 1024;

/// Parses and validates a manifest; throws ValidationException (key "error.pluginFormat" etc.).
DiagramPlugin parsePluginManifest(string text, bool builtin = false)
{
	if (text.length > maxManifestSize)
		throw new ValidationException("plugin", "error.pluginTooLarge");
	Json j;
	try
		j = parseJsonString(text);
	catch (Exception e)
		throw new ValidationException("plugin", "error.pluginFormat", e.msg.length > 120 ? e.msg[0 .. 120] : e.msg);
	if (j.type != Json.Type.object || str(j["format"]) != pluginFormat)
		throw new ValidationException("plugin", "error.pluginFormat", pluginFormat);

	DiagramPlugin p;
	p.builtin = builtin;
	p.id = str(j["id"]);
	if (str(j["version"]).length)
		p.version_ = str(j["version"]);
	p.name = localized(j["name"]);
	p.description = localized(j["description"]);
	p.author = str(j["author"]);
	p.homepage = str(j["homepage"]);
	p.license = str(j["license"]);
	if (str(j["icon"]).length)
		p.icon = iconName(str(j["icon"]));

	foreach (s; arr(j["shapes"]))
		p.shapes ~= parseShape(s);
	foreach (c; arr(j["connectors"]))
		p.connectors ~= parseConnector(c);
	foreach (g; arr(j["groups"]))
	{
		PluginGroup grp;
		grp.id = str(g["id"]);
		grp.name = localized(g["name"]);
		foreach (x; arr(g["shapes"]))
			grp.shapes ~= str(x);
		foreach (x; arr(g["connectors"]))
			grp.connectors ~= str(x);
		p.groups ~= grp;
	}
	if (!p.groups.length && (p.shapes.length || p.connectors.length))
	{
		// one palette section with everything
		PluginGroup grp;
		grp.id = "all";
		grp.name = p.name;
		foreach (ref s; p.shapes)
			grp.shapes ~= s.id;
		foreach (ref c; p.connectors)
			grp.connectors ~= c.id;
		p.groups ~= grp;
	}
	// template shapes of this plugin get their base kind and defaults from the shape definitions
	foreach (t; arr(j["templates"]))
		p.templates ~= parseTemplate(t, p);
	p.validate();
	return p;
}

/// Manifest JSON of a plugin (as stored and downloaded).
string pluginManifest(const ref DiagramPlugin p)
{
	auto j = Json.emptyObject;
	j["format"] = pluginFormat;
	j["id"] = p.id;
	j["version"] = p.version_;
	j["name"] = toJson(p.name);
	if (!p.description.empty)
		j["description"] = toJson(p.description);
	foreach (k, v; ["author": p.author, "homepage": p.homepage, "license": p.license, "icon": p.icon])
		if (v.length)
			j[k] = v;
	auto groups = Json.emptyArray;
	foreach (ref g; p.groups)
	{
		auto o = Json.emptyObject;
		o["id"] = g.id;
		o["name"] = toJson(g.name);
		o["shapes"] = serializeToJson(g.shapes);
		o["connectors"] = serializeToJson(g.connectors);
		groups ~= o;
	}
	j["groups"] = groups;
	auto shapes = Json.emptyArray;
	foreach (ref s; p.shapes)
	{
		auto o = Json.emptyObject;
		o["id"] = s.id;
		o["name"] = toJson(s.name);
		o["base"] = cast(string) s.base;
		o["size"] = serializeToJson([s.w, s.h]);
		auto paths = Json.emptyArray;
		foreach (ref pp; s.paths)
		{
			auto po = Json.emptyObject;
			po["d"] = pp.d;
			if (pp.fill == PathFill.none)
				po["fill"] = false;
			else if (pp.fill == PathFill.stroke)
				po["fill"] = "stroke";
			if (pp.dashed)
				po["dashed"] = true;
			paths ~= po;
		}
		o["paths"] = paths;
		auto t = Json.emptyObject;
		t["x"] = s.text.x;
		t["y"] = s.text.y;
		t["w"] = s.text.w;
		t["h"] = s.text.h;
		t["align"] = s.text.align_;
		t["valign"] = s.text.valign;
		o["text"] = t;
		o["style"] = serializeToJson(s.style);
		if (!s.label.empty)
			o["label"] = toJson(s.label);
		if (s.drawio.length)
			o["drawio"] = s.drawio;
		shapes ~= o;
	}
	j["shapes"] = shapes;
	auto connectors = Json.emptyArray;
	foreach (ref c; p.connectors)
	{
		auto o = Json.emptyObject;
		o["id"] = c.id;
		o["name"] = toJson(c.name);
		o["routing"] = cast(string) c.routing;
		o["startArrow"] = cast(string) c.startArrow;
		o["endArrow"] = cast(string) c.endArrow;
		o["dashed"] = c.dashed;
		o["strokeWidth"] = c.strokeWidth;
		if (!c.label.empty)
			o["label"] = toJson(c.label);
		connectors ~= o;
	}
	j["connectors"] = connectors;
	auto templates = Json.emptyArray;
	foreach (ref t; p.templates)
	{
		auto o = Json.emptyObject;
		o["id"] = t.id;
		o["name"] = toJson(t.name);
		if (!t.description.empty)
			o["description"] = toJson(t.description);
		auto docs = Json.emptyObject;
		if (t.documentDe.shapes.length)
			docs["de"] = serializeToJson(t.documentDe);
		if (t.documentEn.shapes.length)
			docs["en"] = serializeToJson(t.documentEn);
		o["document"] = docs;
		templates ~= o;
	}
	j["templates"] = templates;
	return j.toPrettyString();
}

private string str(Json v)
{
	return v.type == Json.Type.string ? v.get!string : "";
}

private Json[] arr(Json v)
{
	Json[] r;
	if (v.type == Json.Type.array)
		foreach (x; v)
			r ~= x;
	return r;
}

private double numberOr(Json v, double def)
{
	if (v.type == Json.Type.int_)
		return v.get!long;
	if (v.type == Json.Type.float_)
		return v.get!double;
	return def;
}

/// "text" or {"de": "…", "en": "…"}.
private LocalizedText localized(Json v)
{
	if (v.type == Json.Type.string)
		return LocalizedText(v.get!string, v.get!string);
	if (v.type == Json.Type.object)
		return LocalizedText(str(v["de"]), str(v["en"]));
	return LocalizedText.init;
}

private Json toJson(const LocalizedText t)
{
	if (t.de == t.en)
		return Json(t.de);
	auto o = Json.emptyObject;
	if (t.de.length)
		o["de"] = t.de;
	if (t.en.length)
		o["en"] = t.en;
	return o;
}

/// Formula from a number or a string.
private string formula(Json v, string def)
{
	import std.format : format;

	if (v.type == Json.Type.string)
		return v.get!string;
	if (v.type == Json.Type.int_ || v.type == Json.Type.float_)
		return format("%s", numberOr(v, 0));
	return def;
}

private E enumValue(E)(Json v, E def, string field)
{
	if (v.type == Json.Type.undefined || v.type == Json.Type.null_)
		return def;
	auto s = str(v);
	foreach (m; [EnumMembers!E])
		if (s == cast(string) m)
			return m;
	throw new ValidationException(field, "error.invalidValue", s);
}

private string iconName(string s)
{
	foreach (c; s)
		if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-'))
			return "puzzle";
	return s.length && s.length <= 40 ? s : "puzzle";
}

private PluginShape parseShape(Json j)
{
	PluginShape s;
	s.id = str(j["id"]);
	s.name = localized(j["name"]);
	if (s.name.empty)
		s.name = LocalizedText(s.id, s.id);
	s.base = enumValue!ShapeKind(j["base"], ShapeKind.rectangle, "base");
	auto size = arr(j["size"]);
	if (size.length == 2)
	{
		s.w = numberOr(size[0], s.w);
		s.h = numberOr(size[1], s.h);
	}
	if (j["path"].type == Json.Type.string)
		s.paths ~= PluginPath(str(j["path"]));
	foreach (p; arr(j["paths"]))
	{
		if (p.type == Json.Type.string)
		{
			s.paths ~= PluginPath(p.get!string);
			continue;
		}
		auto pp = PluginPath(str(p["d"]));
		auto f = p["fill"];
		if (f.type == Json.Type.bool_)
			pp.fill = f.get!bool ? PathFill.shape : PathFill.none;
		else
			pp.fill = enumValue!PathFill(f, PathFill.shape, "fill");
		pp.dashed = p["dashed"].type == Json.Type.bool_ && p["dashed"].get!bool;
		s.paths ~= pp;
	}
	auto t = j["text"];
	if (t.type == Json.Type.object)
	{
		s.text.x = formula(t["x"], "0");
		s.text.y = formula(t["y"], "0");
		s.text.w = formula(t["w"], "w");
		s.text.h = formula(t["h"], "h");
		if (str(t["align"]).length)
			s.text.align_ = str(t["align"]);
		if (str(t["valign"]).length)
			s.text.valign = str(t["valign"]);
	}
	if (j["style"].type == Json.Type.object)
		s.style = fromJsonLenient!ShapeStyle(j["style"]);
	s.label = localized(j["label"]);
	s.drawio = str(j["drawio"]);
	return s;
}

private PluginConnector parseConnector(Json j)
{
	PluginConnector c;
	c.id = str(j["id"]);
	c.name = localized(j["name"]);
	if (c.name.empty)
		c.name = LocalizedText(c.id, c.id);
	c.routing = enumValue!EdgeRouting(j["routing"], c.routing, "routing");
	c.startArrow = enumValue!ArrowHead(j["startArrow"], c.startArrow, "startArrow");
	c.endArrow = enumValue!ArrowHead(j["endArrow"], c.endArrow, "endArrow");
	c.dashed = j["dashed"].type == Json.Type.bool_ && j["dashed"].get!bool;
	c.strokeWidth = numberOr(j["strokeWidth"], c.strokeWidth);
	c.label = localized(j["label"]);
	return c;
}

/// Shape of a template: plugin shapes ("type") start from their defaults.
private Shape templateShape(Json j, const ref DiagramPlugin p, string lang)
{
	import std.string : indexOf;

	auto type = str(j["type"]);
	if (type.length && type.indexOf('.') < 0)
		type = p.shapeType(type); // short form within the plugin
	auto ps = type.length > p.id.length && type[0 .. p.id.length + 1] == p.id ~ "." ? p.findShape(type[p.id.length + 1 .. $]) : null;
	if (ps is null)
		return fromJsonLenient!Shape(j);
	auto base = Json.emptyObject;
	base["kind"] = cast(string) ps.base;
	base["w"] = ps.w;
	base["h"] = ps.h;
	base["text"] = ps.label.get(lang);
	foreach (k, v; serializeToJson(ps.style).get!(Json[string]))
		base[k] = v;
	foreach (string k, v; j)
		base[k] = v;
	base["type"] = type;
	return fromJsonLenient!Shape(base);
}

/// Connector of a template: "connector": "<id>" applies the preset.
private Edge templateEdge(Json j, const ref DiagramPlugin p)
{
	auto e = fromJsonLenient!Edge(j);
	auto cid = str(j["connector"]);
	if (!cid.length)
		return e;
	foreach (ref c; p.connectors)
		if (c.id == cid)
		{
			if (j["routing"].type == Json.Type.undefined)
				e.routing = c.routing;
			if (j["startArrow"].type == Json.Type.undefined)
				e.startArrow = c.startArrow;
			if (j["endArrow"].type == Json.Type.undefined)
				e.endArrow = c.endArrow;
			if (j["dashed"].type == Json.Type.undefined)
				e.dashed = c.dashed;
			if (j["strokeWidth"].type == Json.Type.undefined)
				e.strokeWidth = c.strokeWidth;
		}
	return e;
}

private DiagramDocument templateDocument(Json j, const ref DiagramPlugin p, string lang)
{
	DiagramDocument d = fromJsonLenient!DiagramDocument(j);
	d.shapes = null;
	d.edges = null;
	foreach (s; arr(j["shapes"]))
		d.shapes ~= templateShape(s, p, lang);
	foreach (e; arr(j["edges"]))
		d.edges ~= templateEdge(e, p);
	return d;
}

private PluginTemplate parseTemplate(Json j, const ref DiagramPlugin p)
{
	PluginTemplate t;
	t.id = str(j["id"]);
	t.name = localized(j["name"]);
	t.description = localized(j["description"]);
	auto doc = j["document"];
	if (doc.type == Json.Type.object && doc["shapes"].type == Json.Type.undefined)
	{
		// {"de": {...}, "en": {...}}
		if (doc["de"].type == Json.Type.object)
			t.documentDe = templateDocument(doc["de"], p, "de");
		if (doc["en"].type == Json.Type.object)
			t.documentEn = templateDocument(doc["en"], p, "en");
	}
	else if (doc.type == Json.Type.object)
	{
		t.documentDe = templateDocument(doc, p, "de");
		t.documentEn = templateDocument(doc, p, "en");
	}
	return t;
}

unittest
{
	auto text = `{
		"format": "d-diagram-plugin/1", "id": "demo", "version": "2.0", "name": {"de": "Demo", "en": "Demo"},
		"shapes": [
			{"id": "box", "name": {"de": "Kasten", "en": "Box"}, "base": "rounded", "size": [100, 40],
			 "paths": ["R 0 0 w h 6", {"d": "M 0 20 H w", "fill": false}],
			 "text": {"h": 20, "valign": "top"}, "style": {"fill": "#eeeeee", "bold": true},
			 "label": {"de": "Kasten", "en": "Box"}}
		],
		"connectors": [{"id": "dep", "endArrow": "open", "dashed": true}],
		"templates": [{"id": "ex", "name": "Example", "document": {
			"shapes": [{"id": "a", "type": "box", "x": 10, "y": 10}, {"id": "b", "type": "demo.box", "x": 200, "y": 10, "text": "B"}],
			"edges": [{"id": "e", "sourceId": "a", "targetId": "b", "connector": "dep"}]}}]
	}`;
	auto p = parsePluginManifest(text);
	assert(p.id == "demo" && p.version_ == "2.0" && p.shapes.length == 1 && p.groups.length == 1);
	assert(p.shapes[0].base == ShapeKind.rounded && p.shapes[0].paths.length == 2 && p.shapes[0].paths[1].fill == PathFill.none);
	assert(p.shapes[0].text.h == "20" && p.shapes[0].text.valign == "top" && p.shapes[0].style.bold);
	assert(p.groups[0].shapes == ["box"] && p.groups[0].connectors == ["dep"]);
	auto d = p.templates[0].document("de");
	assert(d.shapes[0].type == "demo.box" && d.shapes[0].kind == ShapeKind.rounded && d.shapes[0].w == 100);
	assert(d.shapes[0].text == "Kasten" && d.shapes[0].fill == "#eeeeee" && d.shapes[1].text == "B");
	assert(d.edges[0].dashed && d.edges[0].endArrow == ArrowHead.open);
	assert(registeredPlugins().length == 0); // parsing does not install

	// round trip
	auto again = parsePluginManifest(pluginManifest(p));
	assert(again.shapes[0].paths == p.shapes[0].paths && again.templates[0].document("en").shapes.length == 2);

	foreach (bad; [`{}`, `[1]`, `{"format": "d-diagram-plugin/1", "id": "X"}`, `not json`,
			`{"format": "d-diagram-plugin/1", "id": "x", "name": "X", "shapes": [{"id": "s", "paths": ["M 0 0 L q 1"]}]}`,
			`{"format": "d-diagram-plugin/1", "id": "x", "name": "X", "connectors": [{"id": "c", "endArrow": "bogus"}]}`])
	{
		try
		{
			parsePluginManifest(bad);
			assert(false, bad);
		}
		catch (ValidationException) {}
	}
}

/// The shipped plugins (plugins/*.json) load, and their templates export.
unittest
{
	import std.algorithm : canFind, sort;
	import std.file : dirEntries, exists, readText, SpanMode;
	import d.diagram.infrastructure.exporters : writeDrawio, writePptx, writeVsdx;
	import d.diagram.infrastructure.drawio : readDrawio;

	if (!"plugins/uml.json".exists)
		return;
	DiagramPlugin[] all;
	foreach (f; dirEntries("plugins", "*.json", SpanMode.shallow))
		all ~= parsePluginManifest(readText(f.name), true);
	string[] ids;
	foreach (ref p; all)
		ids ~= p.id;
	sort(ids);
	assert(ids == ["archimate", "bpmn", "c4", "erd", "ishikawa", "mindmap", "uml", "venn"], ids[0]);
	registerPlugins(all);
	scope (exit)
		registerPlugins(null);
	foreach (p; all)
	{
		assert(p.templates.length, p.id);
		foreach (ref t; p.templates)
			foreach (lang; ["de", "en"])
			{
				auto doc = DiagramDocument(t.document(lang).shapes.dup, t.document(lang).edges.dup);
				doc.validate();
				assert(doc.shapes.length, t.id);
				size_t typed;
				foreach (ref s; doc.shapes)
					if (s.type.length)
					{
						assert(findShapeDef(s.type) !is null && shapePaths(s).length, s.type);
						typed++;
					}
				assert(typed, t.id);
				auto xml = writeDrawio(t.id, doc);
				assert(xml.canFind("ddiagramType="), t.id);
				assert(writePptx(t.id, doc).length > 1000 && writeVsdx(t.id, doc).length > 1000);
				// our own draw.io export comes back with the plugin shapes
				auto back = readDrawio(xml)[0].document;
				assert(back.shapes.length == doc.shapes.length, t.id);
				foreach (i, ref s; back.shapes)
					assert(s.type == doc.shapes[i].type, t.id ~ " " ~ s.type);
				foreach (i, ref e; back.edges)
					assert(e.startArrow == doc.edges[i].startArrow && e.endArrow == doc.edges[i].endArrow, t.id);
			}
	}
}
