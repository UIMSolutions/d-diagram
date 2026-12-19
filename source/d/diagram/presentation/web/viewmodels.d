/// Data handed to the Diet templates.
module d.diagram.presentation.web.viewmodels;

import std.array : split;
import std.datetime.systime : SysTime;
import std.format : format;

import d.diagram.application.dtos : CommentInput, TaskInput;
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

	string taskStatusLabel(TaskStatus s) const
	{
		return t("task.status." ~ cast(string) s);
	}

	string taskStatusColor(TaskStatus s) const
	{
		return d.diagram.domain.enumerations.taskstatus.taskStatusColor(s);
	}

	string priorityLabel(TaskPriority p) const
	{
		return t("task.priority." ~ cast(string) p);
	}

	string priorityColor(TaskPriority p) const
	{
		return taskPriorityColor(p);
	}

	/// File size for people: "820 B", "14 KB", "2,3 MB".
	string fileSize(ulong bytes) const
	{
		import std.array : replace;

		if (bytes < 1024)
			return format("%s B", bytes);
		if (bytes < 1024 * 1024)
			return format("%s KB", (bytes + 512) / 1024);
		auto s = format("%.1f MB", bytes / (1024.0 * 1024.0));
		return lang == "de" ? s.replace(".", ",") : s;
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
	/// "/diagrams/<id>": tasks, comments and attachments; empty for templates.
	string collabBase;
	size_t openTasks;
	size_t comments;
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

/// Tasks and comments of a project (all, incl. diagram ones) or of one diagram, as htmx panels.
struct CollabView
{
	string projectId;
	/// Set: panel of one diagram (editor); empty: panel of the project.
	string diagramId;
	Task[] tasks;
	Comment[] comments;
	Person[] people;
	string[string] names;
	/// Diagrams of the project (diagram select and badges in the project panel).
	Diagram[] diagrams;
	/// ISO timestamp of "now" (overdue check).
	string today;
	/// Preselected comment author (cookie).
	string authorId;
	/// Rejected input, shown again with its error.
	TaskInput taskDraft;
	CommentInput commentDraft;
	FormError error;
	/// Which form the error belongs to: "task", "task:<id>", "comment" or "comment:<id>".
	string errorForm;
	/// htmx response: also update the counters (#taskCount, #commentCount) out of band.
	bool oob;

	/// URL prefix of the panel's scope.
	string base() const
	{
		return diagramId.length ? "/diagrams/" ~ diagramId : "/projects/" ~ projectId;
	}

	/// "d" (diagram panel) or "p" (project panel), sent back by edit forms.
	string scope_() const
	{
		return diagramId.length ? "d" : "p";
	}

	string diagramName(string id) const
	{
		foreach (ref d; diagrams)
			if (d.id == id)
				return d.name;
		return "";
	}

	/// Initials of a person, "?" if unknown.
	string initials(string personId) const
	{
		foreach (ref p; people)
			if (p.id == personId)
				return p.initials;
		return "?";
	}

	size_t openTasks() const
	{
		size_t n;
		foreach (ref t; tasks)
			if (!t.isDone)
				n++;
		return n;
	}
}
