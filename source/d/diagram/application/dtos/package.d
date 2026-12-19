/// Request/response models between presentation and application layer.
module d.diagram.application.dtos;

import d.diagram.domain.entities;
import d.diagram.domain.enumerations;

struct PersonInput
{
	string firstName;
	string lastName;
	string rank;
	string jobTitle;
	string organization;
	string email;
	string phone;
	string notes;
}

struct ProjectInput
{
	string name;
	string code;
	string description;
	string status = "planned";
	string startDate;
	string endDate;
	string leadId;
	string[] memberIds;
}

struct DiagramInput
{
	string name;
	string description;
	string ownerId;
	/// Built-in template ("blank", "flowchart", …) or "custom:<template id>".
	string templateName = "blank";
}

struct TemplateInput
{
	string name;
	string description;
	/// Empty: global template; otherwise the owning project.
	string projectId;
}

struct TaskInput
{
	string title;
	string description;
	string status = "open";
	string priority = "normal";
	string assigneeId;
	string dueDate;
	/// Empty: task of the project; otherwise a diagram of the project.
	string diagramId;
}

struct CommentInput
{
	string text;
	string authorId;
	/// Empty: comment on the project; otherwise a diagram of the project.
	string diagramId;
}

/// Attachment with its content (project export).
struct AttachmentExport
{
	Attachment meta;
	/// Base64 encoded file content.
	string data;
}

/// Prefix of DiagramInput.templateName for user-defined templates.
enum customTemplatePrefix = "custom:";
/// Template of a diagram type plugin: "plugin:<pluginId>/<templateId>".
enum pluginTemplatePrefix = "plugin:";

/// Everything a person is involved in.
struct PersonInvolvementDto
{
	Person person;
	Project[] leads;
	Project[] memberOf;
	Diagram[] owns;
	/// Tasks assigned to the person (open ones first).
	Task[] tasks;
}

/// Lossless export of one project with its diagrams and the persons it references.
struct ProjectExportDto
{
	string format = "diagramm/1";
	Project project;
	Person[] persons;
	Diagram[] diagrams;
	/// Templates of the project (global templates are not exported).
	CustomTemplate[] templates;
	Task[] tasks;
	Comment[] comments;
	AttachmentExport[] attachments;
}

struct StatusCount
{
	ProjectStatus status;
	size_t count;
}

struct DashboardDto
{
	size_t projects;
	size_t persons;
	size_t diagrams;
	size_t shapes;
	StatusCount[] byStatus;
	Project[] recentProjects;
	Diagram[] recentDiagrams;
	size_t openTasks;
	/// Open tasks whose due date has passed.
	Task[] overdueTasks;
}
