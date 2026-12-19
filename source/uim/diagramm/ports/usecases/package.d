/// Driving ports: what the presentation layer may ask the application to do.
module uim.diagramm.ports.usecases;

import uim.diagramm.application.dtos;
import uim.diagramm.domain.entities;
import uim.diagramm.domain.types : DiagramDocument;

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
	/// Changes name, description and owner (not the content).
	Diagram updateDiagram(string id, DiagramInput input);
	/// Saves new content; throws ConflictException if `expectedRevision` is outdated.
	Diagram saveDocument(string id, DiagramDocument document, long expectedRevision);
	Diagram duplicateDiagram(string id, string newName);
	void deleteDiagram(string id);
}
