/// Technical storage schema: collection names and record envelope version.
module uim.diagramm.persistence.records;

enum schemaVersion = 1;

enum Collection : string
{
	persons = "persons",
	projects = "projects",
	diagrams = "diagrams",
}
