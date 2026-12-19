/// Dashboard figures.
module d.diagram.application.services.statisticsservice;

import std.algorithm : count, sort;
import std.traits : EnumMembers;

import d.diagram.application.dtos;
import d.diagram.domain;
import d.diagram.ports;

class StatisticsService : IStatisticsService
{
	private Repositories repos;

	this(Repositories repos)
	{
		this.repos = repos;
	}

	DashboardDto dashboard()
	{
		DashboardDto d;
		auto projects = repos.projects.findAll();
		auto diagrams = repos.diagrams.findAll();
		d.projects = projects.length;
		d.persons = repos.persons.count;
		d.diagrams = diagrams.length;
		foreach (ref x; diagrams)
			d.shapes += x.document.shapes.length;
		foreach (s; [EnumMembers!ProjectStatus])
			d.byStatus ~= StatusCount(s, projects.count!(p => p.status == s));
		projects.sort!((a, b) => a.updatedAt > b.updatedAt);
		diagrams.sort!((a, b) => a.updatedAt > b.updatedAt);
		d.recentProjects = projects.length > 5 ? projects[0 .. 5] : projects;
		d.recentDiagrams = diagrams.length > 6 ? diagrams[0 .. 6] : diagrams;
		import d.diagram.application.usecases.common : nowIso;
		import d.diagram.application.usecases.collaborationusecases : taskBefore;

		auto today = nowIso();
		foreach (t; repos.tasks.findAll())
		{
			if (t.isDone)
				continue;
			d.openTasks++;
			if (t.isOverdue(today))
				d.overdueTasks ~= t;
		}
		d.overdueTasks.sort!taskBefore;
		if (d.overdueTasks.length > 8)
			d.overdueTasks = d.overdueTasks[0 .. 8];
		return d;
	}
}
