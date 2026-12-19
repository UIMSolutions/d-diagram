/// Application layer: use cases, application services and DTOs.
module d.diagram.application;

public import d.diagram.application.dtos;
public import d.diagram.application.usecases;
public import d.diagram.application.services;

import d.diagram.ports;

/// All driving ports, wired with their implementations.
struct Application
{
	IManagePersons persons;
	IManageProjects projects;
	IManageDiagrams diagrams;
	IManageTemplates templates;
	IManagePlugins plugins;
	IManageTasks tasks;
	IManageComments comments;
	IManageAttachments attachments;
	IStatisticsService statistics;
	IDiagramRenderer renderer;
	DemoDataService demo;
	IEventPublisher events;
}

Application createApplication(Repositories repos, IEventPublisher events)
{
	Application a;
	a.events = events;
	a.persons = new PersonUseCases(repos, events);
	a.projects = new ProjectUseCases(repos, events);
	a.diagrams = new DiagramUseCases(repos, events);
	a.templates = new TemplateUseCases(repos, events);
	a.plugins = new PluginUseCases(repos, events);
	a.tasks = new TaskUseCases(repos, events);
	a.comments = new CommentUseCases(repos, events);
	a.attachments = new AttachmentUseCases(repos, events);
	a.statistics = new StatisticsService(repos);
	a.renderer = new SvgRenderer;
	a.demo = new DemoDataService(a.persons, a.projects, a.diagrams);
	return a;
}

unittest
{
	import std.algorithm : canFind;
	import d.diagram.domain;
	import d.diagram.persistence : createRepositories;

	auto repos = createRepositories("memory", "");
	auto app = createApplication(repos, null);
	assert(app.demo.seedIfEmpty("en"));
	assert(!app.demo.seedIfEmpty("en"));
	auto p = app.projects.listProjects(null, "active")[0];
	auto ds = app.diagrams.listDiagrams(p.id);
	assert(ds.length == 2);

	// saving checks the revision
	auto dg = ds[0];
	auto doc = dg.document;
	doc.shapes ~= Shape("new", ShapeKind.note, 10, 10);
	auto saved = app.diagrams.saveDocument(dg.id, doc, dg.revision);
	assert(saved.revision == dg.revision + 1);
	try
	{
		app.diagrams.saveDocument(dg.id, doc, dg.revision);
		assert(false);
	}
	catch (ConflictException) {}

	// deleting the lead removes all references
	auto lead = p.leadId;
	app.persons.deletePerson(lead);
	assert(app.projects.getProject(p.id).leadId is null);
	assert(!app.diagrams.listDiagrams(null).canFind!(x => x.ownerId == lead));

	// templates: from a diagram, used for a new diagram
	auto tpl = app.templates.templateFromDiagram(dg.id, TemplateInput("Vorlage", "", p.id));
	auto fromTpl = app.diagrams.createDiagram(p.id, DiagramInput("Neu", "", "", customTemplatePrefix ~ tpl.id), "de");
	assert(fromTpl.document.shapes.length == tpl.document.shapes.length);
	auto other = app.projects.listProjects(null, "planned")[0];
	try
	{
		app.diagrams.createDiagram(other.id, DiagramInput("X", "", "", customTemplatePrefix ~ tpl.id), "de");
		assert(false);
	}
	catch (ValidationException e)
		assert(e.key == "error.unknownTemplate");

	// export / import round trip (with the project's templates)
	auto ex = app.projects.exportProject(p.id);
	assert(ex.templates.length == 1);
	auto copy = app.projects.importProject(ex);
	assert(copy.id != p.id && app.diagrams.listDiagrams(copy.id).length == 3);
	assert(app.templates.projectTemplates(copy.id).length == 1);

	// deleting a project deletes its diagrams and templates
	app.projects.deleteProject(p.id);
	assert(app.diagrams.listDiagrams(null).length == 4);
	assert(app.templates.listTemplates().length == 1);
}

unittest
{
	import std.algorithm : canFind, filter;
	import std.array : array;
	import d.diagram.domain;
	import d.diagram.persistence : createRepositories;

	auto repos = createRepositories("memory", "");
	auto app = createApplication(repos, null);
	app.demo.seedIfEmpty("de");
	auto p = app.projects.listProjects(null, "active")[0];
	auto dg = app.diagrams.listDiagrams(p.id)[0];
	auto other = app.projects.listProjects(null, "planned")[0];
	auto person = app.persons.listPersons()[0];

	// tasks: project and diagram scope, status, sort order, foreign diagram rejected
	auto t1 = app.tasks.createTask(p.id, TaskInput("Review", "", "open", "normal", person.id, "2020-01-01"));
	auto t2 = app.tasks.createTask(p.id, TaskInput("Legende ergänzen", "", "open", "high", "", "", dg.id));
	assert(app.tasks.listTasks(p.id).length == 2 && app.tasks.listTasks(p.id, dg.id).length == 1);
	assert(app.tasks.listTasks(p.id)[0].id == t1.id); // due date first
	assert(app.tasks.setTaskStatus(t1.id, "done").completedAt.length);
	assert(app.tasks.listTasks(p.id)[0].id == t2.id);
	try
	{
		app.tasks.createTask(other.id, TaskInput("X", "", "open", "normal", "", "", dg.id));
		assert(false);
	}
	catch (ValidationException e)
		assert(e.key == "error.unknownDiagram");
	assert(app.persons.involvement(person.id).tasks.length == 1);

	// comments
	auto c1 = app.comments.addComment(p.id, CommentInput("Bitte prüfen", person.id, dg.id));
	app.comments.addComment(p.id, CommentInput("Projekt-Kommentar"));
	assert(app.comments.listComments(p.id).length == 2 && app.comments.listComments(p.id, dg.id).length == 1);
	assert(app.comments.updateComment(c1.id, "Erledigt").text == "Erledigt");

	// attachments: element must exist, content round trip
	auto elem = dg.document.shapes[0].id;
	auto a = app.attachments.addAttachment(dg.id, elem, "plan.txt", "text/plain", cast(const(ubyte)[]) "Hallo");
	assert(cast(string) app.attachments.content(a.id) == "Hallo" && a.size == 5);
	try
	{
		app.attachments.addAttachment(dg.id, "nope", "x.txt", "text/plain", [1]);
		assert(false);
	}
	catch (ValidationException e)
		assert(e.key == "error.unknownElement");

	// duplicating copies attachments, deleting the copy removes them again
	auto copy = app.diagrams.duplicateDiagram(dg.id, "Kopie");
	assert(app.attachments.listAttachments(copy.id).length == 1);
	app.diagrams.deleteDiagram(copy.id);
	assert(app.attachments.listAttachments(copy.id).length == 0 && repos.attachments.count == 1);

	// export / import keeps tasks, comments and attachments
	auto ex = app.projects.exportProject(p.id);
	assert(ex.tasks.length == 2 && ex.comments.length == 2 && ex.attachments.length == 1);
	auto imported = app.projects.importProject(ex);
	auto newDiagrams = app.diagrams.listDiagrams(imported.id);
	auto itasks = app.tasks.listTasks(imported.id);
	assert(itasks.length == 2 && itasks.canFind!(t => t.diagramId.length && newDiagrams.canFind!(d => d.id == t.diagramId)));
	auto ia = repos.attachments.findAll().filter!(x => x.projectId == imported.id).array;
	assert(ia.length == 1 && cast(string) app.attachments.content(ia[0].id) == "Hallo");

	// deleting a person clears assignee and author; deleting the project removes everything
	app.persons.deletePerson(person.id);
	assert(!app.tasks.getTask(t1.id).assigneeId.length && !app.comments.getComment(c1.id).authorId.length);
	app.projects.deleteProject(p.id);
	assert(!repos.tasks.findAll().canFind!(t => t.projectId == p.id));
	assert(!repos.blobs.has(a.id) && repos.attachments.count == 1);
}
