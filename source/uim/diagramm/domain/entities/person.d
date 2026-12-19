/// A person who leads, works on or is responsible for architecture work.
module uim.diagramm.domain.entities.person;

import uim.diagramm.domain.exceptions;
import uim.diagramm.domain.types;

struct Person
{
	string id;
	string firstName;
	string lastName;
	string rank;         // Dienstgrad / Titel
	string jobTitle;     // Funktion
	string organization; // Dienststelle / Organisation
	string email;
	string phone;
	string notes;

	string displayName() const pure @safe
	{
		auto n = (firstName.length ? firstName ~ " " : "") ~ lastName;
		return rank.length ? rank ~ " " ~ n : n;
	}

	string initials() const pure @safe
	{
		string s;
		if (firstName.length)
			s ~= firstName[0];
		if (lastName.length)
			s ~= lastName[0];
		return s;
	}

	/// Normalizes input and enforces the invariants.
	void validate() @safe
	{
		firstName = firstName.normalized;
		lastName = lastName.normalized;
		rank = rank.normalized;
		jobTitle = jobTitle.normalized;
		organization = organization.normalized;
		email = email.normalized;
		phone = phone.normalized;
		if (!lastName.length)
			throw new ValidationException("lastName", "error.required");
		if (lastName.length > 100 || firstName.length > 100)
			throw new ValidationException("lastName", "error.tooLong");
		if (!email.isPlausibleEmail)
			throw new ValidationException("email", "error.email");
	}
}

unittest
{
	auto p = Person("1", " Anna ", "Berg", "Oberstleutnant");
	p.validate();
	assert(p.displayName == "Oberstleutnant Anna Berg");
	assert(p.initials == "AB");
	auto bad = Person("2", "X", "");
	try
	{
		bad.validate();
		assert(false);
	}
	catch (ValidationException e)
		assert(e.field == "lastName");
}
