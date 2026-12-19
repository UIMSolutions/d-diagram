/// Use cases: manage persons.
module d.diagram.application.usecases.personusecases;

import std.algorithm : filter, sort;
import std.array : array;

import d.diagram.application.dtos;
import d.diagram.application.usecases.common;
import d.diagram.application.usecases.collaborationusecases : forgetPersonInCollaboration, taskBefore;
import d.diagram.domain;
import d.diagram.ports;

class PersonUseCases : IManagePersons
{
	private Repositories repos;
	private IEventPublisher events;

	this(Repositories repos, IEventPublisher events)
	{
		this.repos = repos;
		this.events = events;
	}

	Person[] listPersons(string query = null)
	{
		auto list = repos.persons.findAll()
			.filter!(p => matches(query, p.firstName, p.lastName, p.rank, p.jobTitle, p.organization, p.email))
			.array;
		list.sort!((a, b) => a.lastName == b.lastName ? a.firstName < b.firstName : a.lastName < b.lastName);
		return list;
	}

	Person getPerson(string id)
	{
		auto p = repos.persons.findById(id);
		if (p.isNull)
			throw new NotFoundException("person", id);
		return p.get;
	}

	Person createPerson(PersonInput input)
	{
		auto p = fromInput(newId(), input);
		repos.persons.save(p);
		events.emit("created", "person", p.id, p.displayName);
		return p;
	}

	Person updatePerson(string id, PersonInput input)
	{
		getPerson(id);
		auto p = fromInput(id, input);
		repos.persons.save(p);
		events.emit("updated", "person", p.id, p.displayName);
		return p;
	}

	void deletePerson(string id)
	{
		auto p = getPerson(id);
		Project[] changed;
		foreach (pr; repos.projects.findAll())
			if (pr.forgetPerson(id))
				changed ~= pr;
		if (changed.length)
			repos.projects.saveAll(changed);
		Diagram[] owned;
		foreach (d; repos.diagrams.findAll())
			if (d.ownerId == id)
			{
				d.ownerId = null;
				owned ~= d;
			}
		if (owned.length)
			repos.diagrams.saveAll(owned);
		forgetPersonInCollaboration(repos, id);
		repos.persons.remove(id);
		events.emit("deleted", "person", id, p.displayName);
	}

	PersonInvolvementDto involvement(string id)
	{
		PersonInvolvementDto d;
		d.person = getPerson(id);
		foreach (pr; repos.projects.findAll())
		{
			if (pr.leadId == id)
				d.leads ~= pr;
			else if (pr.hasMember(id))
				d.memberOf ~= pr;
		}
		d.owns = repos.diagrams.findAll().filter!(x => x.ownerId == id).array;
		d.tasks = repos.tasks.findAll().filter!(x => x.assigneeId == id).array;
		d.tasks.sort!taskBefore;
		return d;
	}

	private static Person fromInput(string id, PersonInput i)
	{
		auto p = Person(id, i.firstName, i.lastName, i.rank, i.jobTitle, i.organization, i.email, i.phone, i.notes);
		p.validate();
		return p;
	}
}
