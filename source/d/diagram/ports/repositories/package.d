/// Driven ports for business data access.
module d.diagram.ports.repositories;

import std.typecons : Nullable;

import d.diagram.domain.entities;

/// Generic repository for entities with a string `id` field.
interface IRepository(T)
{
	T[] findAll();
	Nullable!T findById(string id);
	/// Inserts or replaces the entity with the same id.
	void save(T entity);
	/// Saves many entities in one write.
	void saveAll(T[] entities);
	bool remove(string id);
	/// Removes all entities matching the predicate; returns how many were removed.
	size_t removeWhere(bool delegate(ref const T) pred);
	size_t count();
}

alias IPersonRepository = IRepository!Person;
alias IProjectRepository = IRepository!Project;
alias IDiagramRepository = IRepository!Diagram;
alias ITemplateRepository = IRepository!CustomTemplate;

/// Bundle of all repositories, handed to the application layer.
struct Repositories
{
	IPersonRepository persons;
	IProjectRepository projects;
	IDiagramRepository diagrams;
	ITemplateRepository templates;
}
