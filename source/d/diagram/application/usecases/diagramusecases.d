/// Use cases: manage diagrams and save their content.
module d.diagram.application.usecases.diagramusecases;

import std.algorithm : filter, sort;
import std.array : array;

import d.diagram.application.dtos;
import d.diagram.application.usecases.common;
import d.diagram.application.usecases.collaborationusecases : copyAttachments, removeDiagramCollaboration;
import d.diagram.application.usecases.templateusecases : resolveTemplateDocument;
import d.diagram.domain;
import d.diagram.ports;

class DiagramUseCases : IManageDiagrams
{
	private Repositories repos;
	private IEventPublisher events;

	this(Repositories repos, IEventPublisher events)
	{
		this.repos = repos;
		this.events = events;
	}

	Diagram[] listDiagrams(string projectId, string query = null)
	{
		if (projectId.length)
			requireProject(projectId);
		auto list = repos.diagrams.findAll()
			.filter!(d => (!projectId.length || d.projectId == projectId) && matches(query, d.name, d.description))
			.array;
		list.sort!((a, b) => a.updatedAt > b.updatedAt);
		return list;
	}

	Diagram getDiagram(string id)
	{
		auto d = repos.diagrams.findById(id);
		if (d.isNull)
			throw new NotFoundException("diagram", id);
		return d.get;
	}

	Diagram createDiagram(string projectId, DiagramInput input, string lang)
	{
		requireProject(projectId);
		Diagram d;
		d.id = newId();
		d.projectId = projectId;
		d.createdAt = nowIso();
		d.document = resolveTemplateDocument(repos, input.templateName, projectId, lang);
		apply(d, input);
		repos.diagrams.save(d);
		touchProject(projectId);
		events.emit("created", "diagram", d.id, d.name);
		return d;
	}

	Diagram importDiagram(string projectId, DiagramInput input, DiagramDocument document)
	{
		requireProject(projectId);
		document.validate();
		Diagram d;
		d.id = newId();
		d.projectId = projectId;
		d.createdAt = nowIso();
		d.document = document;
		apply(d, input);
		repos.diagrams.save(d);
		touchProject(projectId);
		events.emit("imported", "diagram", d.id, d.name);
		return d;
	}

	Diagram updateDiagram(string id, DiagramInput input)
	{
		auto d = getDiagram(id);
		apply(d, input);
		repos.diagrams.save(d);
		events.emit("updated", "diagram", d.id, d.name);
		return d;
	}

	Diagram saveDocument(string id, DiagramDocument document, long expectedRevision)
	{
		auto d = getDiagram(id);
		d.replaceDocument(document, expectedRevision);
		d.updatedAt = nowIso();
		repos.diagrams.save(d);
		touchProject(d.projectId);
		events.emit("saved", "diagram", d.id, d.name);
		return d;
	}

	Diagram duplicateDiagram(string id, string newName)
	{
		auto d = getDiagram(id);
		auto sourceId = d.id;
		d.id = newId();
		d.name = newName.length ? newName : d.name ~ " (2)";
		d.revision = 0;
		d.createdAt = d.updatedAt = nowIso();
		d.validate();
		repos.diagrams.save(d);
		copyAttachments(repos, sourceId, d.id, d.projectId);
		touchProject(d.projectId);
		events.emit("duplicated", "diagram", d.id, d.name);
		return d;
	}

	void deleteDiagram(string id)
	{
		auto d = getDiagram(id);
		removeDiagramCollaboration(repos, id);
		repos.diagrams.remove(id);
		touchProject(d.projectId);
		events.emit("deleted", "diagram", id, d.name);
	}

	private void apply(ref Diagram d, DiagramInput i)
	{
		d.name = i.name;
		d.description = i.description;
		if (i.ownerId.length && repos.persons.findById(i.ownerId).isNull)
			throw new ValidationException("ownerId", "error.unknownPerson", i.ownerId);
		d.ownerId = i.ownerId.length ? i.ownerId : null;
		d.updatedAt = nowIso();
		d.validate();
	}

	private Project requireProject(string id)
	{
		auto p = repos.projects.findById(id);
		if (p.isNull)
			throw new NotFoundException("project", id);
		return p.get;
	}

	private void touchProject(string id)
	{
		auto p = repos.projects.findById(id);
		if (p.isNull)
			return;
		auto pr = p.get;
		pr.updatedAt = nowIso();
		repos.projects.save(pr);
	}
}
