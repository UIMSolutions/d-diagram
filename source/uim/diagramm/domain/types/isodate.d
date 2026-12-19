/// ISO 8601 calendar date (YYYY-MM-DD) as a value object; empty means "not set".
module uim.diagramm.domain.types.isodate;

import std.datetime.date : Date;

/// Validates a date string; returns true for "" (optional value).
bool isValidIsoDate(string s) @safe nothrow
{
	if (s.length == 0)
		return true;
	try
	{
		Date.fromISOExtString(s);
		return true;
	}
	catch (Exception)
		return false;
}

/// Compares two optional ISO dates; true if both set and a > b.
bool isAfter(string a, string b) @safe nothrow
{
	if (!a.length || !b.length)
		return false;
	try
		return Date.fromISOExtString(a) > Date.fromISOExtString(b);
	catch (Exception)
		return false;
}

unittest
{
	assert(isValidIsoDate(""));
	assert(isValidIsoDate("2026-12-19"));
	assert(!isValidIsoDate("2026-13-01"));
	assert(isAfter("2027-01-01", "2026-12-31"));
	assert(!isAfter("", "2026-12-31"));
}
