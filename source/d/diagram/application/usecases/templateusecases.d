/// Use cases: user-defined templates (global or per project).
module d.diagram.application.usecases.templateusecases;

import std.algorithm : filter, sort, startsWith;
import std.array : array;
import std.uni : toLower;

import d.diagram.application.dtos;
import d.diagram.application.usecases.common;
import d.diagram.domain;
import d.diagram.ports;

/// Start content for a diagram or template: a built-in template name,
/// "custom:<id>" of a template usable in `projectId` (empty: only global ones)
/// or "plugin:<plugin>/<template>" of an enabled diagram type plugin.
DiagramDocument resolveTemplateDocument(Repositories repos, string name, string projectId, string lang)
{
	if (name.startsWith(pluginTemplatePrefix))
	{
		import std.string : indexOf;

		auto rest = name[pluginTemplatePrefix.length .. $];
		auto slash = rest.indexOf('/');
		auto p = slash > 0 ? findPlugin(rest[0 .. slash]) : null;
		auto t = p !is null && p.enabled ? p.findTemplate(rest[slash + 1 .. $]) : null;
		if (t is null)
			throw new ValidationException("templateName", "error.unknownTemplate", name);
		auto doc = t.document(lang);
		return DiagramDocument(doc.shapes.dup, doc.edges.dup, doc.background, doc.grid, doc.gridSize);
	}
	if (name.startsWith(customTemplatePrefix))
	{
		auto t = repos.templates.findById(name[customTemplatePrefix.length .. $]);
		if (t.isNull || !t.get.availableIn(projectId))
			throw new ValidationException("templateName", "error.unknownTemplate", name);
		return t.get.document;
	}
	return templateDocument(parseEnum!DiagramTemplate(name.length ? name : "blank", "templateName"), lang);
}

class TemplateUseCases : IManageTemplates
{
	private Repositories repos;
	private IEventPublisher events;

	this(Repositories repos, IEventPublisher events)
	{
		this.repos = repos;
		this.events = events;
	}

	CustomTemplate[] listTemplates(string query = null)
	{
		auto list = repos.templates.findAll().filter!(t => matches(query, t.name, t.description)).array;
		list.sort!((a, b) => a.projectId != b.projectId ? a.projectId < b.projectId : a.name.toLower < b.name.toLower);
		return list;
	}

	CustomTemplate[] availableTemplates(string projectId)
	{
		return listTemplates().filter!(t => t.availableIn(projectId)).array;
	}

	CustomTemplate[] projectTemplates(string projectId)
	{
		return listTemplates().filter!(t => projectId.length && t.projectId == projectId).array;
	}

	CustomTemplate getTemplate(string id)
	{
		auto t = repos.templates.findById(id);
		if (t.isNull)
			throw new NotFoundException("template", id);
		return t.get;
	}

	CustomTemplate createTemplate(TemplateInput input, string base, string lang)
	{
		CustomTemplate t;
		t.id = newId();
		t.createdAt = nowIso();
		// a project template may start from that project's templates, a global one only from global ones
		t.document = resolveTemplateDocument(repos, base, input.projectId, lang);
		apply(t, input);
		repos.templates.save(t);
		events.emit("created", "template", t.id, t.name);
		return t;
	}

	CustomTemplate templateFromDiagram(string diagramId, TemplateInput input)
	{
		auto d = repos.diagrams.findById(diagramId);
		if (d.isNull)
			throw new NotFoundException("diagram", diagramId);
		CustomTemplate t;
		t.id = newId();
		t.createdAt = nowIso();
		t.document = d.get.document;
		apply(t, input);
		repos.templates.save(t);
		events.emit("created", "template", t.id, t.name);
		return t;
	}

	CustomTemplate updateTemplate(string id, TemplateInput input)
	{
		auto t = getTemplate(id);
		apply(t, input);
		repos.templates.save(t);
		events.emit("updated", "template", t.id, t.name);
		return t;
	}

	CustomTemplate saveDocument(string id, DiagramDocument document, long expectedRevision)
	{
		auto t = getTemplate(id);
		t.replaceDocument(document, expectedRevision);
		t.updatedAt = nowIso();
		repos.templates.save(t);
		events.emit("saved", "template", t.id, t.name);
		return t;
	}

	void deleteTemplate(string id)
	{
		auto t = getTemplate(id);
		repos.templates.remove(id);
		events.emit("deleted", "template", id, t.name);
	}

	private void apply(ref CustomTemplate t, TemplateInput i)
	{
		if (i.projectId.length && repos.projects.findById(i.projectId).isNull)
			throw new ValidationException("projectId", "error.unknownProject", i.projectId);
		t.name = i.name;
		t.description = i.description;
		t.projectId = i.projectId.length ? i.projectId : null;
		t.updatedAt = nowIso();
		t.validate();
	}
}

unittest
{
	import d.diagram.persistence : createRepositories;

	auto repos = createRepositories("memory", "");
	auto uc = new TemplateUseCases(repos, null);
	repos.projects.save(Project("p1", "Eins"));
	repos.projects.save(Project("p2", "Zwei"));

	auto g = uc.createTemplate(TemplateInput("Global", "", ""), "flowchart", "de");
	assert(g.isGlobal && g.document.shapes.length > 0);
	auto p = uc.createTemplate(TemplateInput("Projekt", "", "p1"), customTemplatePrefix ~ g.id, "de");
	assert(p.projectId == "p1" && p.document.shapes.length == g.document.shapes.length);

	assert(uc.availableTemplates("p1").length == 2 && uc.availableTemplates("p2").length == 1);
	assert(uc.projectTemplates("p1").length == 1 && uc.projectTemplates("").length == 0);
	assert(uc.listTemplates()[0].id == g.id); // global first

	// a global template must not start from a project template; other projects cannot use it
	foreach (args; [["", p.id], ["p2", p.id]])
	{
		try
		{
			uc.createTemplate(TemplateInput("X", "", args[0]), customTemplatePrefix ~ args[1], "de");
			assert(false);
		}
		catch (ValidationException e)
			assert(e.key == "error.unknownTemplate");
	}
	try
	{
		uc.createTemplate(TemplateInput("X", "", "nope"), "blank", "de");
		assert(false);
	}
	catch (ValidationException e)
		assert(e.key == "error.unknownProject");

	// scope change and content save
	auto moved = uc.updateTemplate(p.id, TemplateInput("Projekt neu", "Beschreibung", ""));
	assert(moved.isGlobal && moved.name == "Projekt neu");
	auto doc = moved.document;
	doc.shapes = doc.shapes[0 .. 1];
	doc.edges = null;
	assert(uc.saveDocument(p.id, doc, 0).revision == 1);
	try
	{
		uc.saveDocument(p.id, doc, 0);
		assert(false);
	}
	catch (ConflictException) {}
	uc.deleteTemplate(p.id);
	assert(uc.listTemplates().length == 1);
}
