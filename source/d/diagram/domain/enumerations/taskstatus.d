/// Workflow state and priority of a task.
module d.diagram.domain.enumerations.taskstatus;

enum TaskStatus : string
{
	open = "open",
	inProgress = "inProgress",
	done = "done",
}

enum TaskPriority : string
{
	low = "low",
	normal = "normal",
	high = "high",
}

/// Tabler colour used to show a task status.
string taskStatusColor(TaskStatus s) pure nothrow @safe
{
	final switch (s)
	{
	case TaskStatus.open: return "secondary";
	case TaskStatus.inProgress: return "blue";
	case TaskStatus.done: return "green";
	}
}

/// Tabler colour used to show a task priority.
string taskPriorityColor(TaskPriority p) pure nothrow @safe
{
	final switch (p)
	{
	case TaskPriority.low: return "secondary";
	case TaskPriority.normal: return "azure";
	case TaskPriority.high: return "red";
	}
}
