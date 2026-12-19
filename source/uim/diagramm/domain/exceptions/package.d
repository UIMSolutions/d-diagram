/// Business exceptions. `key` is a translatable message key, `arg` an optional detail.
module uim.diagramm.domain.exceptions;

class DomainException : Exception
{
	string key;
	string arg;

	this(string key, string arg = "", string file = __FILE__, size_t line = __LINE__) @safe pure nothrow
	{
		this.key = key;
		this.arg = arg;
		super(arg.length ? key ~ ": " ~ arg : key, file, line);
	}
}

/// Input does not satisfy a business rule.
class ValidationException : DomainException
{
	string field;

	this(string field, string key, string arg = "", string file = __FILE__, size_t line = __LINE__) @safe pure nothrow
	{
		this.field = field;
		super(key, arg, file, line);
	}
}

/// A referenced entity does not exist.
class NotFoundException : DomainException
{
	this(string what, string id, string file = __FILE__, size_t line = __LINE__) @safe pure nothrow
	{
		super("error.notFound." ~ what, id, file, line);
	}
}

/// The operation conflicts with existing data (e.g. duplicate name).
class ConflictException : DomainException
{
	this(string key, string arg = "", string file = __FILE__, size_t line = __LINE__) @safe pure nothrow
	{
		super(key, arg, file, line);
	}
}
