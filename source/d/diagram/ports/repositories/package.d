/// Driven ports for business data access.
module d.diagram.ports.repositories;

import std.typecons : Nullable;

import d.diagram.domain.entities;
import d.diagram.ports.storages : IBlobStore;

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
alias ITaskRepository = IRepository!Task;
alias ICommentRepository = IRepository!Comment;
alias IAttachmentRepository = IRepository!Attachment;

/// Bundle of all repositories, handed to the application layer.
struct Repositories
{
	IPersonRepository persons;
	IProjectRepository projects;
	IDiagramRepository diagrams;
	ITemplateRepository templates;
	ITaskRepository tasks;
	ICommentRepository comments;
	/// Attachment metadata; the bytes are in `blobs`.
	IAttachmentRepository attachments;
	IBlobStore blobs;
	IPluginStore plugins;
}

/// A plugin file that could not be loaded.
struct PluginLoadError
{
	string source;
	string message;
}

/// Driven port: installed diagram type plugins (built-in and user-installed).
interface IPluginStore
{
	/// All loadable plugins with their enabled state; built-in ones first.
	DiagramPlugin[] loadAll();
	/// Problems found by the last loadAll.
	PluginLoadError[] loadErrors();
	/// Installs or replaces a user plugin.
	void save(const ref DiagramPlugin plugin);
	/// Removes a user plugin; built-in plugins cannot be removed.
	void remove(string id);
	void setEnabled(string id, bool enabled);
}
