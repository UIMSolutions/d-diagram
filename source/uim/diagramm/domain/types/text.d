/// Small text value helpers used by entity validation.
module uim.diagramm.domain.types.text;

import std.string : strip;

/// Trims and collapses the input; returns the normalized value.
string normalized(string s) pure @safe
{
	return s.strip;
}

/// Very small e-mail plausibility check (empty allowed).
bool isPlausibleEmail(string s) pure @safe
{
	import std.string : indexOf, lastIndexOf;

	if (s.length == 0)
		return true;
	auto at = s.indexOf('@');
	if (at <= 0 || at != s.lastIndexOf('@'))
		return false;
	auto dot = s.lastIndexOf('.');
	return dot > at + 1 && dot < cast(ptrdiff_t) s.length - 1;
}

unittest
{
	assert(isPlausibleEmail(""));
	assert(isPlausibleEmail("a.b@bundeswehr.org"));
	assert(!isPlausibleEmail("a@b"));
	assert(!isPlausibleEmail("@b.de"));
}
