/// Lifecycle status of a modelling project.
module uim.diagramm.domain.enumerations.projectstatus;

enum ProjectStatus : string
{
	planned = "planned",
	active = "active",
	review = "review",
	completed = "completed",
	archived = "archived",
}

/// Tabler colour used to show a status.
string statusColor(ProjectStatus s) pure nothrow @safe
{
	final switch (s)
	{
	case ProjectStatus.planned: return "secondary";
	case ProjectStatus.active: return "green";
	case ProjectStatus.review: return "orange";
	case ProjectStatus.completed: return "blue";
	case ProjectStatus.archived: return "dark";
	}
}
