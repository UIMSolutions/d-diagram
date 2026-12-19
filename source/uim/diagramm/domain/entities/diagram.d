/// A diagram belongs to a project and holds a document of shapes and connectors.
module uim.diagramm.domain.entities.diagram;

import uim.diagramm.domain.exceptions;
import uim.diagramm.domain.types;

struct Diagram
{
	string id;
	string projectId;
	string name;
	string description;
	string ownerId;
	DiagramDocument document;
	/// Incremented on every content save (optimistic locking).
	long revision;
	string createdAt;
	string updatedAt;

	void validate() @safe
	{
		name = name.normalized;
		if (!projectId.length)
			throw new ValidationException("projectId", "error.required");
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
	auto d = Diagram("1", "p", " Ablauf ");
	d.validate();
	assert(d.name == "Ablauf");
	DiagramDocument doc;
	doc.shapes = [Shape("s")];
	d.replaceDocument(doc, 0);
	assert(d.revision == 1 && d.document.shapes.length == 1);
	try
	{
		d.replaceDocument(doc, 0);
		assert(false);
	}
	catch (ConflictException e)
		assert(e.key == "error.revisionConflict");
}
