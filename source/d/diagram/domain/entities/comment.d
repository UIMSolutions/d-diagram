/// A comment on a project or on one of its diagrams.
module d.diagram.domain.entities.comment;

import d.diagram.domain.exceptions;
import d.diagram.domain.types;

struct Comment
{
	string id;
	string projectId;
	/// Empty: comment on the whole project.
	string diagramId;
	/// Person who wrote it (optional; removed if the person is deleted).
	string authorId;
	string text;
	string createdAt;
	string updatedAt;

	void validate() @safe
	{
		text = text.normalized;
		if (!projectId.length)
			throw new ValidationException("projectId", "error.required");
		if (!text.length)
			throw new ValidationException("text", "error.required");
		if (text.length > 5000)
			throw new ValidationException("text", "error.tooLong");
	}
}

unittest
{
	auto c = Comment("1", "p", "", "", "  Sieht gut aus \n");
	c.validate();
	assert(c.text == "Sieht gut aus");
	auto empty = Comment("2", "p");
	try
	{
		empty.validate();
		assert(false);
	}
	catch (ValidationException e)
		assert(e.field == "text");
}
