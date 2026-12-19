/// Seeds example persons, projects and diagrams (only if no project exists yet).
module uim.diagramm.application.services.demodataservice;

import uim.diagramm.application.dtos;
import uim.diagramm.ports;

class DemoDataService
{
	private IManagePersons persons;
	private IManageProjects projects;
	private IManageDiagrams diagrams;

	this(IManagePersons persons, IManageProjects projects, IManageDiagrams diagrams)
	{
		this.persons = persons;
		this.projects = projects;
		this.diagrams = diagrams;
	}

	/// Returns true if demo data was created.
	bool seedIfEmpty(string lang = "de")
	{
		if (projects.listProjects().length)
			return false;
		immutable de = lang == "de";
		string tr(string g, string e) { return de ? g : e; }

		auto anna = persons.createPerson(PersonInput("Anna", "Berger", "Dr.", tr("Projektleiterin", "Project lead"),
				tr("Abteilung Digitalisierung", "Digitalisation department"), "anna.berger@example.org", "+49 228 000-101"));
		auto jonas = persons.createPerson(PersonInput("Jonas", "Keller", "", tr("Softwarearchitekt", "Software architect"),
				"IT-Services", "jonas.keller@example.org"));
		auto mira = persons.createPerson(PersonInput("Mira", "Lang", "", tr("Prozessanalystin", "Process analyst"),
				tr("Organisation", "Organisation"), "mira.lang@example.org"));
		persons.createPerson(PersonInput("Tobias", "Wendt", "", tr("Netzwerkadministrator", "Network administrator"),
				"IT-Services", "tobias.wendt@example.org"));

		auto p1 = projects.createProject(ProjectInput(tr("Onlineantrag Bürgerservice", "Online citizen service"),
				"OAB", tr("Antragsprozess digitalisieren: Abläufe, Organisation und Systemlandschaft.",
					"Digitalise the application process: workflows, organisation and system landscape."),
				"active", "2026-01-15", "2027-06-30", anna.id, [jonas.id, mira.id]));
		auto p2 = projects.createProject(ProjectInput(tr("Rechenzentrum Umzug", "Data centre migration"), "RZU",
				tr("Planung des Umzugs der Server in das neue Rechenzentrum.", "Planning the move of servers to the new data centre."),
				"planned", "2027-02-01", "", jonas.id, [anna.id]));

		diagrams.createDiagram(p1.id, DiagramInput(tr("Antragsprozess", "Application process"),
				tr("Ablauf von der Eingabe bis zur Bearbeitung.", "Flow from input to processing."), mira.id, "flowchart"), lang);
		diagrams.createDiagram(p1.id, DiagramInput(tr("Projektorganisation", "Project organisation"), "", anna.id, "orgchart"), lang);
		diagrams.createDiagram(p2.id, DiagramInput(tr("Zielarchitektur", "Target architecture"),
				tr("Netzwerk im neuen Rechenzentrum.", "Network in the new data centre."), jonas.id, "network"), lang);
		return true;
	}
}
