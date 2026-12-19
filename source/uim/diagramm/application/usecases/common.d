/// Shared helpers of the use cases.
module uim.diagramm.application.usecases.common;

import std.datetime.systime : Clock;
import std.traits : EnumMembers;
import std.uni : toLower;
import std.algorithm : canFind;

import uim.diagramm.domain.exceptions;
import uim.diagramm.ports.messaging;

/// Parses an enum from its string value or throws a ValidationException.
E parseEnum(E)(string value, string field)
{
	foreach (m; [EnumMembers!E])
		if (value == cast(string) m)
			return m;
	throw new ValidationException(field, "error.invalidValue", value);
}

string nowIso()
{
	return Clock.currTime.toUTC.toISOExtString;
}

/// Case-insensitive substring match over several fields.
bool matches(string query, string[] fields...)
{
	if (!query.length)
		return true;
	auto q = query.toLower;
	foreach (f; fields)
		if (f.toLower.canFind(q))
			return true;
	return false;
}

void emit(IEventPublisher events, string action, string entity, string id, string name)
{
	if (events !is null)
		events.publish(DomainEvent(nowIso, action, entity, id, name));
}

unittest
{
	import uim.diagramm.domain.enumerations : ProjectStatus;

	assert(parseEnum!ProjectStatus("active", "s") == ProjectStatus.active);
	assert(matches("berg", "Anna", "Berger"));
	assert(!matches("x", "Anna"));
}
