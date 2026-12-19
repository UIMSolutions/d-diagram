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
