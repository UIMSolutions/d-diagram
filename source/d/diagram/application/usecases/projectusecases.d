/// Use cases: manage projects (incl. export/import).
module d.diagram.application.usecases.projectusecases;

import std.algorithm : canFind, filter, sort;
import std.array : array;
import std.base64 : Base64;

import d.diagram.application.dtos;
import d.diagram.application.usecases.common;
import d.diagram.application.usecases.collaborationusecases : removeProjectCollaboration;
import d.diagram.domain;
import d.diagram.ports;

class ProjectUseCases : IManageProjects
{
	private Repositories repos;
	private IEventPublisher events;

	this(Repositories repos, IEventPublisher events)
	{
		this.repos = repos;
		this.events = events;
	}

	Project[] listProjects(string query = null, string status = null)
	{
		auto list = repos.projects.findAll()
			.filter!(p => (!status.length || p.status == status)
					&& matches(query, p.name, p.code, p.description))
			.array;
		list.sort!((a, b) => a.updatedAt > b.updatedAt);
		return list;
	}

	Project getProject(string id)
	{
		auto p = repos.projects.findById(id);
		if (p.isNull)
			throw new NotFoundException("project", id);
		return p.get;
	}

	Project createProject(ProjectInput input)
	{
		Project p;
		p.id = newId();
		p.createdAt = nowIso();
		apply(p, input);
		repos.projects.save(p);
		events.emit("created", "project", p.id, p.name);
		return p;
	}

	Project updateProject(string id, ProjectInput input)
	{
		auto p = getProject(id);
		apply(p, input);
		repos.projects.save(p);
		events.emit("updated", "project", p.id, p.name);
		return p;
	}

	void deleteProject(string id)
	{
		auto p = getProject(id);
		removeProjectCollaboration(repos, id);
		repos.diagrams.removeWhere((ref const Diagram d) => d.projectId == id);
		repos.templates.removeWhere((ref const CustomTemplate t) => t.projectId == id);
		repos.projects.remove(id);
		events.emit("deleted", "project", id, p.name);
	}

	ProjectExportDto exportProject(string id)
	{
		ProjectExportDto d;
		d.project = getProject(id);
		d.diagrams = repos.diagrams.findAll().filter!(x => x.projectId == id).array;
		d.templates = repos.templates.findAll().filter!(x => x.projectId == id).array;
		d.tasks = repos.tasks.findAll().filter!(x => x.projectId == id).array;
		d.comments = repos.comments.findAll().filter!(x => x.projectId == id).array;
		foreach (a; repos.attachments.findAll())
			if (a.projectId == id && repos.blobs.has(a.id))
				d.attachments ~= AttachmentExport(a, Base64.encode(repos.blobs.get(a.id)).idup);
		string[] personIds = d.project.memberIds.dup;
		foreach (x; d.tasks)
			if (x.assigneeId.length)
				personIds ~= x.assigneeId;
		foreach (x; d.comments)
			if (x.authorId.length)
				personIds ~= x.authorId;
		if (d.project.leadId.length)
			personIds ~= d.project.leadId;
		foreach (x; d.diagrams)
			if (x.ownerId.length)
				personIds ~= x.ownerId;
		d.persons = repos.persons.findAll().filter!(p => personIds.canFind(p.id)).array;
		return d;
	}

	/// Imports as a new project with fresh ids; persons are matched by id or created.
	Project importProject(ProjectExportDto d)
	{
		if (d.format != "diagramm/1")
			throw new ValidationException("file", "error.importFormat", d.format);
		string[string] personMap;
		foreach (p; d.persons)
		{
			if (!repos.persons.findById(p.id).isNull)
				personMap[p.id] = p.id;
			else
			{
				auto old = p.id;
				p.id = newId();
				p.validate();
				repos.persons.save(p);
				personMap[old] = p.id;
			}
		}
		string mapPerson(string id)
		{
			if (auto m = id in personMap)
				return *m;
			return null;
		}

		auto pr = d.project;
		pr.id = newId();
		pr.leadId = mapPerson(pr.leadId);
		string[] members;
		foreach (m; pr.memberIds)
			if (auto x = mapPerson(m))
				members ~= x;
		pr.memberIds = members;
		pr.createdAt = pr.updatedAt = nowIso();
		pr.validate();

		Diagram[] diagrams;
		string[string] diagramMap;
		foreach (x; d.diagrams)
		{
			diagramMap[x.id] = newId();
			x.id = diagramMap[x.id];
			x.projectId = pr.id;
			x.ownerId = mapPerson(x.ownerId);
			x.document.dropDanglingEdges();
			x.validate();
			diagrams ~= x;
		}
		CustomTemplate[] templates;
		foreach (t; d.templates)
		{
			t.id = newId();
			t.projectId = pr.id;
			t.revision = 0;
			t.document.dropDanglingEdges();
			t.validate();
			templates ~= t;
		}
		string mapDiagram(string id)
		{
			if (auto m = id in diagramMap)
				return *m;
			return null;
		}

		Task[] tasks;
		foreach (t; d.tasks)
		{
			t.id = newId();
			t.projectId = pr.id;
			t.diagramId = mapDiagram(t.diagramId);
			t.assigneeId = mapPerson(t.assigneeId);
			t.validate();
			tasks ~= t;
		}
		Comment[] comments;
		foreach (c; d.comments)
		{
			c.id = newId();
			c.projectId = pr.id;
			c.diagramId = mapDiagram(c.diagramId);
			c.authorId = mapPerson(c.authorId);
			c.validate();
			comments ~= c;
		}
		Attachment[] attachments;
		immutable(ubyte)[][] blobs;
		foreach (x; d.attachments)
		{
			auto a = x.meta;
			a.diagramId = mapDiagram(a.diagramId);
			if (!a.diagramId.length)
				continue;
			immutable(ubyte)[] bytes;
			try
				bytes = Base64.decode(x.data).idup;
			catch (Exception)
				throw new ValidationException("file", "error.importFormat", a.name);
			a.id = newId();
			a.projectId = pr.id;
			a.size = bytes.length;
			a.validate();
			attachments ~= a;
			blobs ~= bytes;
		}
		repos.projects.save(pr);
		repos.diagrams.saveAll(diagrams);
		repos.templates.saveAll(templates);
		repos.tasks.saveAll(tasks);
		repos.comments.saveAll(comments);
		foreach (i, a; attachments)
			repos.blobs.put(a.id, blobs[i]);
		repos.attachments.saveAll(attachments);
		events.emit("imported", "project", pr.id, pr.name);
		return pr;
	}

	private void apply(ref Project p, ProjectInput i)
	{
		p.name = i.name;
		p.code = i.code;
		p.description = i.description;
		p.status = parseEnum!ProjectStatus(i.status.length ? i.status : "planned", "status");
		p.startDate = i.startDate;
		p.endDate = i.endDate;
		p.leadId = i.leadId.length ? requirePerson(i.leadId, "leadId") : null;
		p.memberIds = null;
		foreach (m; i.memberIds)
			if (m.length && m != p.leadId)
				p.addMember(requirePerson(m, "memberIds"));
		p.updatedAt = nowIso();
		p.validate();
		auto code = p.code;
		auto pid = p.id;
		if (code.length && repos.projects.findAll().canFind!(o => o.id != pid && o.code == code))
			throw new ValidationException("code", "error.duplicateCode", code);
	}

	private string requirePerson(string id, string field)
	{
		if (repos.persons.findById(id).isNull)
			throw new ValidationException(field, "error.unknownPerson", id);
		return id;
	}
}
