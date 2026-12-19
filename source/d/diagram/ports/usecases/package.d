/// Driving ports: what the presentation layer may ask the application to do.
module d.diagram.ports.usecases;

import d.diagram.application.dtos;
import d.diagram.domain.entities;
import d.diagram.domain.types : DiagramDocument;
import d.diagram.ports.repositories : PluginLoadError;

interface IManagePersons
{
	Person[] listPersons(string query = null);
	Person getPerson(string id);
	Person createPerson(PersonInput input);
	Person updatePerson(string id, PersonInput input);
	/// Deletes the person and removes it from projects and diagram ownership.
	void deletePerson(string id);
	PersonInvolvementDto involvement(string id);
}

interface IManageProjects
{
	Project[] listProjects(string query = null, string status = null);
	Project getProject(string id);
	Project createProject(ProjectInput input);
	Project updateProject(string id, ProjectInput input);
	/// Deletes the project including its diagrams.
	void deleteProject(string id);
	ProjectExportDto exportProject(string id);
	Project importProject(ProjectExportDto data);
}

interface IManageDiagrams
{
	/// Diagrams of a project, or of all projects if projectId is empty.
	Diagram[] listDiagrams(string projectId, string query = null);
	Diagram getDiagram(string id);
	/// Creates a diagram from a template ("blank", "flowchart", …) with texts in `lang`.
	Diagram createDiagram(string projectId, DiagramInput input, string lang);
	/// Creates a diagram with the given content (e.g. converted from a draw.io file).
	Diagram importDiagram(string projectId, DiagramInput input, DiagramDocument document);
	/// Changes name, description and owner (not the content).
	Diagram updateDiagram(string id, DiagramInput input);
	/// Saves new content; throws ConflictException if `expectedRevision` is outdated.
	Diagram saveDocument(string id, DiagramDocument document, long expectedRevision);
	Diagram duplicateDiagram(string id, string newName);
	void deleteDiagram(string id);
}

/// Diagram type plugins (UML, BPMN, …): shapes, connectors and templates.
interface IManagePlugins
{
	/// All installed plugins, built-in ones first.
	DiagramPlugin[] listPlugins();
	/// Enabled plugins (palette, templates).
	DiagramPlugin[] enabledPlugins();
	DiagramPlugin getPlugin(string id);
	/// Installs a validated plugin or replaces the user plugin with the same id.
	DiagramPlugin installPlugin(DiagramPlugin plugin);
	/// Removes a user plugin; diagrams keep its shapes (drawn as their base shape).
	void uninstallPlugin(string id);
	DiagramPlugin setEnabled(string id, bool enabled);
	/// Plugin files that could not be loaded (source, message key).
	PluginLoadError[] loadErrors();
	/// Number of diagrams and templates that use shapes of the plugin.
	size_t usageCount(string id);
	/// Re-reads all plugin files.
	void reload();
}

interface IManageTemplates
{
	/// All templates, global ones first, then by project and name.
	CustomTemplate[] listTemplates(string query = null);
	/// Templates usable in a project: the global ones and the project's own.
	CustomTemplate[] availableTemplates(string projectId);
	/// Only the templates that belong to the project.
	CustomTemplate[] projectTemplates(string projectId);
	CustomTemplate getTemplate(string id);
	/// New template whose content comes from `base` (built-in name or "custom:<id>").
	CustomTemplate createTemplate(TemplateInput input, string base, string lang);
	/// New template with the content of an existing diagram.
	CustomTemplate templateFromDiagram(string diagramId, TemplateInput input);
	/// Changes name, description and scope (not the content).
	CustomTemplate updateTemplate(string id, TemplateInput input);
	/// Saves new content; throws ConflictException if `expectedRevision` is outdated.
	CustomTemplate saveDocument(string id, DiagramDocument document, long expectedRevision);
	void deleteTemplate(string id);
}
