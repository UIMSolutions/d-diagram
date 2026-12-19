/// Persistence layer: repository implementations, storages, mappers, records.
module uim.diagramm.persistence;

public import uim.diagramm.persistence.repositories;
public import uim.diagramm.persistence.storages;
public import uim.diagramm.persistence.mappers;
public import uim.diagramm.persistence.records;

import uim.diagramm.domain.entities;
import uim.diagramm.ports.repositories;

/// Creates all repositories: `file` (JSON in dataDir) or `memory`.
Repositories createRepositories(string storage, string dataDir)
{
	Repositories r;
	if (storage == "memory")
	{
		r.persons = new MemoryRepository!Person;
		r.projects = new MemoryRepository!Project;
		r.diagrams = new MemoryRepository!Diagram;
	}
	else
	{
		auto st = new JsonFileStorage(dataDir);
		r.persons = new FileRepository!Person(st, Collection.persons);
		r.projects = new FileRepository!Project(st, Collection.projects);
		r.diagrams = new FileRepository!Diagram(st, Collection.diagrams);
	}
	return r;
}
