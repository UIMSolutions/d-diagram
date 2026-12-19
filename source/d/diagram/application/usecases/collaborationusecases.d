/// Use cases: tasks and comments of projects and diagrams, attachments of diagram elements.
module d.diagram.application.usecases.collaborationusecases;

import std.algorithm : count, filter, sort;
import std.array : array;

import d.diagram.application.dtos;
import d.diagram.application.usecases.common;
import d.diagram.domain;
import d.diagram.ports;

/// Checks that `diagramId` (if set) is a diagram of the project.
private void requireDiagramOf(Repositories repos, string projectId, string diagramId, string field = "diagramId")
{
	if (!diagramId.length)
		return;
	auto d = repos.diagrams.findById(diagramId);
	if (d.isNull || d.get.projectId != projectId)
		throw new ValidationException(field, "error.unknownDiagram", diagramId);
}

private Project requireProject(Repositories repos, string id)
{
	auto p = repos.projects.findById(id);
	if (p.isNull)
		throw new NotFoundException("project", id);
	return p.get;
}

/// Order of task lists: open before done; then due date (unset last), priority, creation.
bool taskBefore(ref const Task a, ref const Task b) pure nothrow @safe
{
	if (a.isDone != b.isDone)
		return !a.isDone;
	if (a.isDone)
		return a.completedAt > b.completedAt;
	if (a.dueDate != b.dueDate)
	{
		if (!a.dueDate.length)
			return false;
		if (!b.dueDate.length)
			return true;
		return a.dueDate < b.dueDate;
	}
	static int rank(TaskPriority p) pure nothrow @safe
	{
		return p == TaskPriority.high ? 0 : p == TaskPriority.normal ? 1 : 2;
	}

	if (a.priority != b.priority)
		return rank(a.priority) < rank(b.priority);
	return a.createdAt < b.createdAt;
}

class TaskUseCases : IManageTasks
{
	private Repositories repos;
	private IEventPublisher events;

	this(Repositories repos, IEventPublisher events)
	{
		this.repos = repos;
		this.events = events;
	}

	Task[] listTasks(string projectId, string diagramId = null)
	{
		requireProject(repos, projectId);
		auto list = repos.tasks.findAll()
			.filter!(t => t.projectId == projectId && (!diagramId.length || t.diagramId == diagramId))
			.array;
		list.sort!taskBefore;
		return list;
	}

	Task[] tasksOfPerson(string personId)
	{
		auto list = repos.tasks.findAll().filter!(t => personId.length && t.assigneeId == personId).array;
		list.sort!taskBefore;
		return list;
	}

	Task getTask(string id)
	{
		auto t = repos.tasks.findById(id);
		if (t.isNull)
			throw new NotFoundException("task", id);
		return t.get;
	}

	Task createTask(string projectId, TaskInput input)
	{
		requireProject(repos, projectId);
		Task t;
		t.id = newId();
		t.projectId = projectId;
		t.createdAt = nowIso();
		apply(t, input);
		repos.tasks.save(t);
		events.emit("created", "task", t.id, t.title);
		return t;
	}

	Task updateTask(string id, TaskInput input)
	{
		auto t = getTask(id);
		apply(t, input);
		repos.tasks.save(t);
		events.emit("updated", "task", t.id, t.title);
		return t;
	}

	Task setTaskStatus(string id, string status)
	{
		auto t = getTask(id);
		t.setStatus(parseEnum!TaskStatus(status, "status"), nowIso());
		t.updatedAt = nowIso();
		repos.tasks.save(t);
		events.emit("updated", "task", t.id, t.title);
		return t;
	}

	void deleteTask(string id)
	{
		auto t = getTask(id);
		repos.tasks.remove(id);
		events.emit("deleted", "task", id, t.title);
	}

	private void apply(ref Task t, TaskInput i)
	{
		requireDiagramOf(repos, t.projectId, i.diagramId);
		if (i.assigneeId.length && repos.persons.findById(i.assigneeId).isNull)
			throw new ValidationException("assigneeId", "error.unknownPerson", i.assigneeId);
		t.diagramId = i.diagramId.length ? i.diagramId : null;
		t.title = i.title;
		t.description = i.description;
		t.priority = parseEnum!TaskPriority(i.priority.length ? i.priority : "normal", "priority");
		t.setStatus(parseEnum!TaskStatus(i.status.length ? i.status : "open", "status"), nowIso());
		t.assigneeId = i.assigneeId.length ? i.assigneeId : null;
		t.dueDate = i.dueDate;
		t.updatedAt = nowIso();
		t.validate();
	}
}

class CommentUseCases : IManageComments
{
	private Repositories repos;
	private IEventPublisher events;

	this(Repositories repos, IEventPublisher events)
	{
		this.repos = repos;
		this.events = events;
	}

	Comment[] listComments(string projectId, string diagramId = null)
	{
		requireProject(repos, projectId);
		auto list = repos.comments.findAll()
			.filter!(c => c.projectId == projectId && (!diagramId.length || c.diagramId == diagramId))
			.array;
		list.sort!((a, b) => a.createdAt > b.createdAt);
		return list;
	}

	Comment getComment(string id)
	{
		auto c = repos.comments.findById(id);
		if (c.isNull)
			throw new NotFoundException("comment", id);
		return c.get;
	}

	Comment addComment(string projectId, CommentInput input)
	{
		requireProject(repos, projectId);
		requireDiagramOf(repos, projectId, input.diagramId);
		if (input.authorId.length && repos.persons.findById(input.authorId).isNull)
			throw new ValidationException("authorId", "error.unknownPerson", input.authorId);
		Comment c;
		c.id = newId();
		c.projectId = projectId;
		c.diagramId = input.diagramId.length ? input.diagramId : null;
		c.authorId = input.authorId.length ? input.authorId : null;
		c.text = input.text;
		c.createdAt = c.updatedAt = nowIso();
		c.validate();
		repos.comments.save(c);
		events.emit("created", "comment", c.id, shortText(c.text));
		return c;
	}

	Comment updateComment(string id, string text)
	{
		auto c = getComment(id);
		c.text = text;
		c.updatedAt = nowIso();
		c.validate();
		repos.comments.save(c);
		events.emit("updated", "comment", c.id, shortText(c.text));
		return c;
	}

	void deleteComment(string id)
	{
		auto c = getComment(id);
		repos.comments.remove(id);
		events.emit("deleted", "comment", id, shortText(c.text));
	}

	private static string shortText(string s)
	{
		import std.range : take;
		import std.conv : to;
		import std.utf : byDchar;

		auto d = s.byDchar.take(60).array;
		return d.length < s.byDchar.count ? d.to!string ~ "…" : s;
	}
}

class AttachmentUseCases : IManageAttachments
{
	private Repositories repos;
	private IEventPublisher events;

	this(Repositories repos, IEventPublisher events)
	{
		this.repos = repos;
		this.events = events;
	}

	Attachment[] listAttachments(string diagramId)
	{
		auto list = repos.attachments.findAll().filter!(a => a.diagramId == diagramId).array;
		list.sort!((a, b) => a.createdAt < b.createdAt);
		return list;
	}

	Attachment getAttachment(string id)
	{
		auto a = repos.attachments.findById(id);
		if (a.isNull)
			throw new NotFoundException("attachment", id);
		return a.get;
	}

	immutable(ubyte)[] content(string id)
	{
		auto a = getAttachment(id);
		if (!repos.blobs.has(a.id))
			throw new NotFoundException("attachment", id);
		return repos.blobs.get(a.id);
	}

	Attachment addAttachment(string diagramId, string elementId, string name, string mimeType, const(ubyte)[] data)
	{
		auto d = repos.diagrams.findById(diagramId);
		if (d.isNull)
			throw new NotFoundException("diagram", diagramId);
		if (!d.get.document.hasElement(elementId))
			throw new ValidationException("elementId", "error.unknownElement", elementId);
		if (repos.attachments.findAll().count!(a => a.diagramId == diagramId && a.elementId == elementId)
				>= maxAttachmentsPerElement)
			throw new ValidationException("file", "error.tooManyAttachments");
		Attachment a;
		a.id = newId();
		a.projectId = d.get.projectId;
		a.diagramId = diagramId;
		a.elementId = elementId;
		a.name = name;
		a.mimeType = mimeType;
		a.size = data.length;
		a.createdAt = nowIso();
		a.validate();
		repos.blobs.put(a.id, data);
		repos.attachments.save(a);
		events.emit("created", "attachment", a.id, a.name);
		return a;
	}

	void deleteAttachment(string id)
	{
		auto a = getAttachment(id);
		repos.attachments.remove(id);
		repos.blobs.remove(id);
		events.emit("deleted", "attachment", id, a.name);
	}
}

// ------------------------------------------------- shared by other use cases

/// Removes tasks, comments and attachments (with their files) of a diagram.
void removeDiagramCollaboration(Repositories repos, string diagramId)
{
	repos.tasks.removeWhere((ref const Task t) => t.diagramId == diagramId);
	repos.comments.removeWhere((ref const Comment c) => c.diagramId == diagramId);
	foreach (a; repos.attachments.findAll())
		if (a.diagramId == diagramId)
			repos.blobs.remove(a.id);
	repos.attachments.removeWhere((ref const Attachment a) => a.diagramId == diagramId);
}

/// Removes tasks, comments and attachments (with their files) of a project.
void removeProjectCollaboration(Repositories repos, string projectId)
{
	repos.tasks.removeWhere((ref const Task t) => t.projectId == projectId);
	repos.comments.removeWhere((ref const Comment c) => c.projectId == projectId);
	foreach (a; repos.attachments.findAll())
		if (a.projectId == projectId)
			repos.blobs.remove(a.id);
	repos.attachments.removeWhere((ref const Attachment a) => a.projectId == projectId);
}

/// Copies the attachments of one diagram to another (same element ids).
void copyAttachments(Repositories repos, string fromDiagramId, string toDiagramId, string toProjectId)
{
	Attachment[] copies;
	foreach (a; repos.attachments.findAll())
	{
		if (a.diagramId != fromDiagramId || !repos.blobs.has(a.id))
			continue;
		auto c = a;
		c.id = newId();
		c.diagramId = toDiagramId;
		c.projectId = toProjectId;
		c.createdAt = nowIso();
		repos.blobs.put(c.id, repos.blobs.get(a.id));
		copies ~= c;
	}
	if (copies.length)
		repos.attachments.saveAll(copies);
}

/// Clears references to a deleted person (task assignee, comment author).
void forgetPersonInCollaboration(Repositories repos, string personId)
{
	Task[] tasks;
	foreach (t; repos.tasks.findAll())
		if (t.assigneeId == personId)
		{
			t.assigneeId = null;
			tasks ~= t;
		}
	if (tasks.length)
		repos.tasks.saveAll(tasks);
	Comment[] comments;
	foreach (c; repos.comments.findAll())
		if (c.authorId == personId)
		{
			c.authorId = null;
			comments ~= c;
		}
	if (comments.length)
		repos.comments.saveAll(comments);
}

unittest
{
	auto a = Task("a", "p", "", "A");
	auto b = Task("b", "p", "", "B");
	a.dueDate = "2026-02-01";
	assert(taskBefore(a, b) && !taskBefore(b, a));
	b.dueDate = "2026-01-01";
	assert(taskBefore(b, a));
	b.status = TaskStatus.done;
	assert(taskBefore(a, b));
	a.dueDate = b.dueDate = null;
	b.status = TaskStatus.open;
	a.priority = TaskPriority.high;
	assert(taskBefore(a, b));
}
