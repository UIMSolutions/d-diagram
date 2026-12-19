/// Technical storage schema: collection names and record envelope version.
module d.diagram.persistence.records;

enum schemaVersion = 1;

enum Collection : string
{
	persons = "persons",
	projects = "projects",
	diagrams = "diagrams",
	templates = "templates",
	tasks = "tasks",
	comments = "comments",
	attachments = "attachments",
}
