/// Colour value object: "#rrggbb" or "none".
module uim.diagramm.domain.types.color;

bool isValidColor(string c) pure nothrow @safe
{
	import std.ascii : isHexDigit;

	if (c == "none")
		return true;
	if (c.length != 7 || c[0] != '#')
		return false;
	foreach (ch; c[1 .. $])
		if (!isHexDigit(ch))
			return false;
	return true;
}

unittest
{
	assert(isValidColor("#1a2B3c") && isValidColor("none"));
	assert(!isValidColor("red") && !isValidColor("#12345"));
}
