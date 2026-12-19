/// A modelling project: frames one architecture model, has a lead and a team.
module uim.diagramm.domain.entities.project;

import std.algorithm : canFind, remove, countUntil;

import uim.diagramm.domain.enumerations;
import uim.diagramm.domain.exceptions;
import uim.diagramm.domain.types;

struct Project
{
	string id;
	string name;
	string code; // Kurzbezeichnung
	string description;
	ProjectStatus status = ProjectStatus.planned;
	string startDate;
	string endDate;
	string leadId;
	string[] memberIds;
	string createdAt;
	string updatedAt;

	bool hasMember(string personId) const pure @safe
	{
		return memberIds.canFind(personId);
	}

	bool involves(string personId) const pure @safe
	{
		return leadId == personId || hasMember(personId);
	}

	void addMember(string personId) pure @safe
	{
		if (personId.length && !hasMember(personId))
			memberIds ~= personId;
	}

	/// Removes every reference to a person; returns true if something changed.
	bool forgetPerson(string personId) @safe
	{
		bool changed;
		if (leadId == personId)
		{
			leadId = null;
			changed = true;
		}
		auto i = memberIds.countUntil(personId);
		if (i >= 0)
		{
			memberIds = memberIds.remove(i);
			changed = true;
		}
		return changed;
	}

	void validate() @safe
	{
		import std.uni : toUpper;

		name = name.normalized;
		code = code.normalized.toUpper;
		if (!name.length)
			throw new ValidationException("name", "error.required");
		if (name.length > 150)
			throw new ValidationException("name", "error.tooLong");
		if (code.length > 20)
			throw new ValidationException("code", "error.tooLong");
		if (!startDate.isValidIsoDate)
			throw new ValidationException("startDate", "error.date");
		if (!endDate.isValidIsoDate)
			throw new ValidationException("endDate", "error.date");
		if (isAfter(startDate, endDate))
			throw new ValidationException("endDate", "error.endBeforeStart");
	}
}

unittest
{
	auto p = Project("1", "  Führungsinformationssystem ", "fis");
	p.validate();
	assert(p.name == "Führungsinformationssystem" && p.code == "FIS");
	p.leadId = "a";
	p.addMember("b");
	p.addMember("b");
	assert(p.memberIds == ["b"]);
	assert(p.forgetPerson("a") && p.leadId is null);
	assert(p.forgetPerson("b") && p.memberIds.length == 0);
	auto q = Project("2", "X", "", "", ProjectStatus.planned, "2027-01-01", "2026-01-01");
	try
	{
		q.validate();
		assert(false);
	}
	catch (ValidationException e)
		assert(e.key == "error.endBeforeStart");
}
