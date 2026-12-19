/// Data handed to the Diet templates.
module d.diagram.presentation.web.viewmodels;

import std.array : split;
import std.datetime.systime : SysTime;
import std.format : format;

import d.diagram.domain;
import d.diagram.infrastructure.configuration : appVersion;
import d.diagram.presentation.web.i18n;

/// Per-request page context (language, title, navigation, flash message).
struct PageContext
{
	Translator t;
	string lang = "de";
	string title;
	string nav;
	string path = "/";
	string flash;
	string flashKind = "success";
	string version_ = appVersion;
	string query;

	string statusLabel(ProjectStatus s) const
	{
		return t("status." ~ cast(string) s);
	}

	string statusColor(ProjectStatus s) const
	{
		return d.diagram.domain.enumerations.projectstatus.statusColor(s);
	}

	/// ISO date → localized date.
	string date(string iso) const
	{
		if (iso.length < 10)
			return iso.length ? iso : "–";
		auto d = iso[0 .. 10];
		return lang == "de" ? format("%s.%s.%s", d[8 .. 10], d[5 .. 7], d[0 .. 4]) : d;
	}

	/// ISO timestamp → localized date and time (UTC → local).
	string dateTime(string iso) const
	{
		if (!iso.length)
			return "–";
		try
		{
			auto t = SysTime.fromISOExtString(iso).toLocalTime;
			return lang == "de"
				? format("%02d.%02d.%04d %02d:%02d", t.day, cast(int) t.month, t.year, t.hour, t.minute)
				: format("%04d-%02d-%02d %02d:%02d", t.year, cast(int) t.month, t.day, t.hour, t.minute);
		}
		catch (Exception)
			return iso;
	}

	/// URL of the same page in the other language.
	string langUrl(string code) const
	{
		import std.uri : encodeComponent;

		return "/lang/" ~ code ~ "?back=" ~ encodeComponent(path);
	}

	string errorText(const FormError e) const
	{
		return e.key.length ? t(e.key) ~ (e.arg.length ? " (" ~ e.arg ~ ")" : "") : "";
	}
}

/// Validation error shown next to a form field.
struct FormError
{
	string field;
	string key;
	string arg;

	bool on(string f) const
	{
		return field == f;
	}

	bool any() const
	{
		return key.length > 0;
	}
}

/// Header data of the editor page, which edits diagrams and templates.
struct EditorView
{
	string title;
	string subtitle;
	string backUrl;
	/// Target of "Save as template"; empty hides the menu item.
	string saveTemplateUrl;
	bool isTemplate;
}

/// Templates of one scope on the templates page: global (empty projectId) or one project.
struct TemplateGroup
{
	string projectId;
	string projectName;
	CustomTemplate[] items;
}

/// Groups templates (sorted global first, then by project) by scope.
TemplateGroup[] groupTemplates(CustomTemplate[] list, string[string] projectNames)
{
	TemplateGroup[] groups;
	foreach (t; list)
	{
		if (!groups.length || groups[$ - 1].projectId != t.projectId)
			groups ~= TemplateGroup(t.projectId, projectNames.get(t.projectId, t.projectId));
		groups[$ - 1].items ~= t;
	}
	return groups;
}

unittest
{
	auto g = groupTemplates([CustomTemplate("a"), CustomTemplate("b", "p1"), CustomTemplate("c", "p1")], ["p1": "Eins"]);
	assert(g.length == 2 && g[0].projectId == "" && g[1].projectName == "Eins" && g[1].items.length == 2);
}

/// Person id → display name, for listing names next to ids.
string[string] nameMap(Person[] persons)
{
	string[string] m;
	foreach (p; persons)
		m[p.id] = p.displayName;
	return m;
}

/// Safe embedding of JSON inside a <script type="application/json"> element.
string scriptSafeJson(string json)
{
	import std.array : replace;

	return json.replace("</", "<\\/").replace("<!--", "<\\!--");
}
