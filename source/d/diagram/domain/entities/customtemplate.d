/// A user-defined diagram template: either global (usable in every project)
/// or belonging to one project.
module d.diagram.domain.entities.customtemplate;

import d.diagram.domain.exceptions;
import d.diagram.domain.types;

struct CustomTemplate
{
	string id;
	/// Empty: global template; otherwise the project the template belongs to.
	string projectId;
	string name;
	string description;
	DiagramDocument document;
	/// Incremented on every content save (optimistic locking in the editor).
	long revision;
	string createdAt;
	string updatedAt;

	bool isGlobal() const pure nothrow @safe
	{
		return !projectId.length;
	}

	/// Usable when creating a diagram in `project`.
	bool availableIn(string project) const pure nothrow @safe
	{
		return isGlobal || projectId == project;
	}

	void validate() @safe
	{
		name = name.normalized;
		if (!name.length)
			throw new ValidationException("name", "error.required");
		if (name.length > 120)
			throw new ValidationException("name", "error.tooLong");
		if (description.length > 2000)
			throw new ValidationException("description", "error.tooLong");
		document.validate();
	}

	/// Replaces the content if `expectedRevision` matches; otherwise throws ConflictException.
	void replaceDocument(DiagramDocument doc, long expectedRevision) @safe
	{
		import std.conv : to;

		if (expectedRevision != revision)
			throw new ConflictException("error.revisionConflict", revision.to!string);
		doc.validate();
		document = doc;
		revision++;
	}
}

unittest
{
	auto t = CustomTemplate("1", "", "  Ablauf  ");
	t.validate();
	assert(t.name == "Ablauf" && t.isGlobal && t.availableIn("p1"));
	t.projectId = "p1";
	assert(!t.isGlobal && t.availableIn("p1") && !t.availableIn("p2"));
	DiagramDocument doc;
	doc.shapes = [Shape("s")];
	t.replaceDocument(doc, 0);
	assert(t.revision == 1);
	try
	{
		t.replaceDocument(doc, 0);
		assert(false);
	}
	catch (ConflictException) {}
	auto bad = CustomTemplate("2", "", " ");
	try
	{
		bad.validate();
		assert(false);
	}
	catch (ValidationException e)
		assert(e.field == "name");
}
