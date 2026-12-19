/// A file attached to an element (shape or connector) of a diagram.
/// The bytes live in a blob store under the attachment's id.
module d.diagram.domain.entities.attachment;

import d.diagram.domain.exceptions;
import d.diagram.domain.types;

/// Largest accepted attachment (bytes).
enum maxAttachmentSize = 15 * 1024 * 1024;
/// Most attachments per element.
enum maxAttachmentsPerElement = 50;

struct Attachment
{
	string id;
	string projectId;
	string diagramId;
	/// Id of the shape or connector in the diagram document.
	string elementId;
	/// Original file name (without directories).
	string name;
	string mimeType;
	ulong size;
	string createdAt;

	void validate() @safe
	{
		name = cleanFileName(name);
		if (!projectId.length || !diagramId.length)
			throw new ValidationException("diagramId", "error.required");
		if (!elementId.length || elementId.length > 64)
			throw new ValidationException("elementId", "error.required");
		if (!name.length)
			throw new ValidationException("file", "error.required");
		if (size > maxAttachmentSize)
			throw new ValidationException("file", "error.fileTooLarge");
		if (!isPlausibleMimeType(mimeType))
			mimeType = "application/octet-stream";
	}
}

/// File name without path parts and control characters, at most 200 characters.
string cleanFileName(string s) pure @safe
{
	import std.string : lastIndexOf, strip;
	import std.utf : byChar, byDchar;
	import std.conv : to;

	auto slash = s.lastIndexOf('/');
	auto back = s.lastIndexOf('\\');
	auto cut = slash > back ? slash : back;
	if (cut >= 0)
		s = s[cut + 1 .. $];
	dstring outp;
	foreach (dchar c; s.byDchar)
		if (c >= 0x20 && c != 0x7f && c != '"')
			outp ~= c;
	if (outp.length > 200)
		outp = outp[$ - 200 .. $];
	auto r = outp.to!string.strip;
	return r == "." || r == ".." ? "" : r;
}

/// "type/subtype" made of token characters.
bool isPlausibleMimeType(string s) pure nothrow @safe
{
	import std.string : indexOf;

	if (s.length < 3 || s.length > 100)
		return false;
	auto slash = s.indexOf('/');
	if (slash <= 0 || slash == cast(ptrdiff_t) s.length - 1)
		return false;
	foreach (i, c; s)
	{
		if (i == slash)
			continue;
		if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')
				|| c == '-' || c == '+' || c == '.' || c == '_'))
			return false;
	}
	return true;
}

unittest
{
	assert(cleanFileName("C:\\Users\\x\\Plan v2.pdf") == "Plan v2.pdf");
	assert(cleanFileName("../../etc/passwd") == "passwd");
	assert(cleanFileName("a\"b\nc.txt") == "abc.txt");
	assert(cleanFileName("..") == "");
	assert(isPlausibleMimeType("image/png") && isPlausibleMimeType("application/vnd.ms-excel"));
	assert(!isPlausibleMimeType("text/html; charset=x") && !isPlausibleMimeType("png"));

	auto a = Attachment("1", "p", "d", "s1", "/tmp/bild.png", "image/png", 10);
	a.validate();
	assert(a.name == "bild.png");
	a.mimeType = "<script>";
	a.validate();
	assert(a.mimeType == "application/octet-stream");
	a.size = maxAttachmentSize + 1;
	try
	{
		a.validate();
		assert(false);
	}
	catch (ValidationException e)
		assert(e.key == "error.fileTooLarge");
}
