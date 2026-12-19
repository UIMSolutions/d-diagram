/// A task (to-do) of a project, optionally tied to one of its diagrams.
module d.diagram.domain.entities.task;

import d.diagram.domain.enumerations;
import d.diagram.domain.exceptions;
import d.diagram.domain.types;

struct Task
{
	string id;
	string projectId;
	/// Empty: task of the whole project.
	string diagramId;
	string title;
	string description;
	TaskStatus status = TaskStatus.open;
	TaskPriority priority = TaskPriority.normal;
	string assigneeId;
	/// ISO date (YYYY-MM-DD), optional.
	string dueDate;
	string createdAt;
	string updatedAt;
	/// Set when the task is done.
	string completedAt;

	bool isDone() const pure nothrow @safe
	{
		return status == TaskStatus.done;
	}

	/// Not done and the due date (ISO) is before `today` (ISO).
	bool isOverdue(string today) const pure nothrow @safe
	{
		return !isDone && dueDate.length == 10 && today.length >= 10 && dueDate < today[0 .. 10];
	}

	/// Changes the status and keeps `completedAt` in step.
	void setStatus(TaskStatus s, string now) pure nothrow @safe
	{
		if (s == TaskStatus.done && status != TaskStatus.done)
			completedAt = now;
		else if (s != TaskStatus.done)
			completedAt = null;
		status = s;
	}

	void validate() @safe
	{
		title = title.normalized;
		if (!projectId.length)
			throw new ValidationException("projectId", "error.required");
		if (!title.length)
			throw new ValidationException("title", "error.required");
		if (title.length > 200)
			throw new ValidationException("title", "error.tooLong");
		if (description.length > 5000)
			throw new ValidationException("description", "error.tooLong");
		if (!dueDate.isValidIsoDate)
			throw new ValidationException("dueDate", "error.date");
	}
}

unittest
{
	auto t = Task("1", "p", "", "  Prüfen ");
	t.validate();
	assert(t.title == "Prüfen");
	t.dueDate = "2026-01-10";
	assert(t.isOverdue("2026-01-11T08:00:00Z") && !t.isOverdue("2026-01-10"));
	t.setStatus(TaskStatus.done, "now");
	assert(t.completedAt == "now" && !t.isOverdue("2027-01-01"));
	t.setStatus(TaskStatus.open, "later");
	assert(t.completedAt is null);
	auto bad = Task("2", "p", "", "x");
	bad.dueDate = "morgen";
	try
	{
		bad.validate();
		assert(false);
	}
	catch (ValidationException e)
		assert(e.field == "dueDate");
}
