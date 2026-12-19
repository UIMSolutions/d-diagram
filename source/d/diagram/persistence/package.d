/// Persistence layer: repository implementations, storages, mappers, records.
module d.diagram.persistence;

public import d.diagram.persistence.repositories;
public import d.diagram.persistence.storages;
public import d.diagram.persistence.mappers;
public import d.diagram.persistence.records;

import d.diagram.domain.entities;
import d.diagram.ports.repositories;

/// Creates all repositories: `file` (JSON in dataDir) or `memory`. Built-in
/// diagram type plugins are read from `pluginDir` (may be empty).
Repositories createRepositories(string storage, string dataDir, string pluginDir = null)
{
	import std.path : buildPath;

	Repositories r;
	r.plugins = new PluginStore(pluginDir, storage == "memory" ? null : buildPath(dataDir, "plugins"));
	if (storage == "memory")
	{
		r.persons = new MemoryRepository!Person;
		r.projects = new MemoryRepository!Project;
		r.diagrams = new MemoryRepository!Diagram;
		r.templates = new MemoryRepository!CustomTemplate;
		r.tasks = new MemoryRepository!Task;
		r.comments = new MemoryRepository!Comment;
		r.attachments = new MemoryRepository!Attachment;
		r.blobs = new MemoryBlobStore;
	}
	else
	{
		auto st = new JsonFileStorage(dataDir);
		r.persons = new FileRepository!Person(st, Collection.persons);
		r.projects = new FileRepository!Project(st, Collection.projects);
		r.diagrams = new FileRepository!Diagram(st, Collection.diagrams);
		r.templates = new FileRepository!CustomTemplate(st, Collection.templates);
		r.tasks = new FileRepository!Task(st, Collection.tasks);
		r.comments = new FileRepository!Comment(st, Collection.comments);
		r.attachments = new FileRepository!Attachment(st, Collection.attachments);
		r.blobs = new FileBlobStore(buildPath(dataDir, "attachments"));
	}
	return r;
}
