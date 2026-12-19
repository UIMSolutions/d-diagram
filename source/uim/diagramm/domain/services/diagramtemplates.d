/// Starter content for new diagrams.
module uim.diagramm.domain.services.diagramtemplates;

import uim.diagramm.domain.enumerations;
import uim.diagramm.domain.types;

enum DiagramTemplate : string
{
	blank = "blank",
	flowchart = "flowchart",
	orgchart = "orgchart",
	network = "network",
}

/// Builds the document for a template; texts in German ("de") or English.
DiagramDocument templateDocument(DiagramTemplate t, string lang) @safe
{
	immutable de = lang == "de";
	string tr(string g, string e) { return de ? g : e; }

	DiagramDocument d;
	Shape sh(string id, ShapeKind k, double x, double y, double w, double h, string text, string fill = "#ffffff")
	{
		auto s = Shape(id, k, x, y, w, h, text);
		s.fill = fill;
		return s;
	}

	Edge ed(string id, string s, string t, string label = "")
	{
		auto e = Edge(id, s, t, label);
		return e;
	}

	final switch (t)
	{
	case DiagramTemplate.blank:
		break;
	case DiagramTemplate.flowchart:
		d.shapes = [
			sh("s1", ShapeKind.terminator, 240, 40, 140, 50, tr("Start", "Start"), "#d1fae5"),
			sh("s2", ShapeKind.parallelogram, 230, 130, 160, 60, tr("Eingabe lesen", "Read input")),
			sh("s3", ShapeKind.diamond, 240, 230, 140, 90, tr("Gültig?", "Valid?"), "#fef3c7"),
			sh("s4", ShapeKind.process, 230, 370, 160, 60, tr("Verarbeiten", "Process")),
			sh("s5", ShapeKind.rounded, 450, 245, 150, 60, tr("Fehler melden", "Report error"), "#fee2e2"),
			sh("s6", ShapeKind.terminator, 240, 470, 140, 50, tr("Ende", "End"), "#d1fae5"),
		];
		d.edges = [
			ed("e1", "s1", "s2"), ed("e2", "s2", "s3"), ed("e3", "s3", "s4", tr("ja", "yes")),
			ed("e4", "s3", "s5", tr("nein", "no")), ed("e5", "s4", "s6"), ed("e6", "s5", "s2"),
		];
		break;
	case DiagramTemplate.orgchart:
		d.shapes = [
			sh("o1", ShapeKind.rounded, 300, 40, 180, 60, tr("Leitung", "Management"), "#dbeafe"),
			sh("o2", ShapeKind.rounded, 60, 170, 180, 60, tr("Abteilung A", "Department A")),
			sh("o3", ShapeKind.rounded, 300, 170, 180, 60, tr("Abteilung B", "Department B")),
			sh("o4", ShapeKind.rounded, 540, 170, 180, 60, tr("Abteilung C", "Department C")),
			sh("o5", ShapeKind.rectangle, 80, 290, 140, 50, tr("Team A1", "Team A1")),
			sh("o6", ShapeKind.rectangle, 320, 290, 140, 50, tr("Team B1", "Team B1")),
		];
		foreach (i, pair; [["o1", "o2"], ["o1", "o3"], ["o1", "o4"], ["o2", "o5"], ["o3", "o6"]])
		{
			auto e = ed("oe" ~ cast(char)('1' + i), pair[0], pair[1]);
			e.endArrow = ArrowHead.none;
			d.edges ~= e;
		}
		break;
	case DiagramTemplate.network:
		d.shapes = [
			sh("n1", ShapeKind.cloud, 300, 30, 180, 100, "Internet", "#e0f2fe"),
			sh("n2", ShapeKind.rectangle, 315, 190, 150, 50, "Firewall", "#fee2e2"),
			sh("n3", ShapeKind.rounded, 110, 300, 150, 60, tr("Webserver", "Web server")),
			sh("n4", ShapeKind.rounded, 520, 300, 150, 60, tr("Anwendung", "Application")),
			sh("n5", ShapeKind.cylinder, 530, 420, 130, 90, tr("Datenbank", "Database"), "#ede9fe"),
			sh("n6", ShapeKind.actor, 30, 40, 60, 90, tr("Nutzer", "User")),
		];
		d.edges = [
			ed("ne1", "n6", "n1"), ed("ne2", "n1", "n2"), ed("ne3", "n2", "n3", "HTTPS"),
			ed("ne4", "n3", "n4", "REST"), ed("ne5", "n4", "n5", "SQL"),
		];
		foreach (ref e; d.edges)
			e.routing = EdgeRouting.straight;
		break;
	}
	return d;
}

unittest
{
	foreach (t; [DiagramTemplate.blank, DiagramTemplate.flowchart, DiagramTemplate.orgchart, DiagramTemplate.network])
	{
		auto d = templateDocument(t, "en");
		d.validate();
	}
	assert(templateDocument(DiagramTemplate.flowchart, "de").shapes[0].text == "Start");
}
