/// Persistence layer: repository implementations, storages, mappers, records.
module d.diagram.persistence;

public import d.diagram.persistence.repositories;
public import d.diagram.persistence.storages;
public import d.diagram.persistence.mappers;
public import d.diagram.persistence.records;

import d.diagram.domain.entities;
import d.diagram.ports.repositories;

/// Creates all repositories: `file` (JSON in dataDir) or `memory`.
Repositories createRepositories(string storage, string dataDir)
{
	Repositories r;
	if (storage == "memory")
	{
		r.persons = new MemoryRepository!Person;
		r.projects = new MemoryRepository!Project;
		r.diagrams = new MemoryRepository!Diagram;
		r.templates = new MemoryRepository!CustomTemplate;
	}
	else
	{
		auto st = new JsonFileStorage(dataDir);
		r.persons = new FileRepository!Person(st, Collection.persons);
		r.projects = new FileRepository!Project(st, Collection.projects);
		r.diagrams = new FileRepository!Diagram(st, Collection.diagrams);
		r.templates = new FileRepository!CustomTemplate(st, Collection.templates);
	}
	return r;
}
