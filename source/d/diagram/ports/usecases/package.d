/// Driving ports: what the presentation layer may ask the application to do.
module d.diagram.ports.usecases;

import d.diagram.application.dtos;
import d.diagram.domain.entities;
import d.diagram.domain.types : DiagramDocument;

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
