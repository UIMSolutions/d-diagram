/// Identifier helpers.
module uim.diagramm.domain.types.ids;

import std.uuid : randomUUID;

/// Creates a new, globally unique identifier.
string newId() @safe
{
	return randomUUID().toString();
}

/// True if `id` looks like a value produced by `newId`.
bool isValidId(string id) pure nothrow @safe
{
	import std.ascii : isHexDigit;

	if (id.length != 36)
		return false;
	foreach (i, c; id)
	{
		if (i == 8 || i == 13 || i == 18 || i == 23)
		{
			if (c != '-')
				return false;
		}
		else if (!isHexDigit(c))
			return false;
	}
	return true;
}

unittest
{
	assert(isValidId(newId()));
	assert(!isValidId("x"));
}
