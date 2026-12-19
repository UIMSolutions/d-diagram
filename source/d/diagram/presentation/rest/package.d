/// REST API (vibe.d REST interface) under /api/v1.
module d.diagram.presentation.rest;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import vibe.web.rest;
import vibe.inet.url : URL;

import d.diagram.application;
import d.diagram.domain;
import d.diagram.infrastructure;

@path("/api/v1")
interface IDiagrammApi
{
@safe:
	@path("/persons") @method(HTTPMethod.GET)
	Json listPersons(string q = "");

	@path("/persons/:id") @method(HTTPMethod.GET)
	Json readPerson(string _id);

	@path("/persons") @method(HTTPMethod.POST)
	Json addPerson(string lastName, string firstName = "", string rank = "", string jobTitle = "",
			string organization = "", string email = "", string phone = "", string notes = "");

	@path("/persons/:id") @method(HTTPMethod.DELETE)
	void removePerson(string _id);

	@path("/projects") @method(HTTPMethod.GET)
	Json listProjects(string q = "", string status = "");

	@path("/projects/:id") @method(HTTPMethod.GET)
	Json readProject(string _id);

	@path("/projects") @method(HTTPMethod.POST)
	Json addProject(string name, string code = "", string description = "", string status = "planned",
			string startDate = "", string endDate = "", string leadId = "", string[] memberIds = null);

	@path("/projects/:id") @method(HTTPMethod.DELETE)
	void removeProject(string _id);

	@path("/projects/:id/diagrams") @method(HTTPMethod.GET)
	Json listProjectDiagrams(string _id);

	@path("/projects/:id/diagrams") @method(HTTPMethod.POST)
	Json addDiagram(string _id, string name, string description = "", string ownerId = "",
			string templateName = "blank", string lang = "en");

	@path("/diagrams/:id") @method(HTTPMethod.GET)
	Json readDiagram(string _id);

	/// Replaces the content; `revision` must be the current revision.
	@path("/diagrams/:id") @method(HTTPMethod.PUT)
	Json replaceDiagram(string _id, Json document, long revision);

	@path("/diagrams/:id") @method(HTTPMethod.DELETE)
	void removeDiagram(string _id);

	/// Installed diagram type plugins (summary).
	@path("/plugins") @method(HTTPMethod.GET)
	Json listPlugins();

	/// Manifest of a plugin.
	@path("/plugins/:id") @method(HTTPMethod.GET)
	Json readPlugin(string _id);
}

/// Adapter: maps the REST interface onto the use cases and domain errors onto HTTP codes.
class DiagrammApi : IDiagrammApi
{
	private Application app;

	this(Application app)
	{
		this.app = app;
	}

	private static Json guard(scope Json delegate() action) @trusted
	{
		try
			return action();
		catch (NotFoundException e)
			throw new HTTPStatusException(HTTPStatus.notFound, e.key);
		catch (ConflictException e)
			throw new HTTPStatusException(HTTPStatus.conflict, e.key);
		catch (ValidationException e)
			throw new HTTPStatusException(HTTPStatus.badRequest, e.key ~ (e.field.length ? " [" ~ e.field ~ "]" : ""));
	}

	Json listPersons(string q) @trusted { return guard(() => serializeToJson(app.persons.listPersons(q))); }
	Json readPerson(string id) @trusted { return guard(() => serializeToJson(app.persons.getPerson(id))); }

	Json addPerson(string lastName, string firstName, string rank, string jobTitle, string organization,
			string email, string phone, string notes) @trusted
	{
		return guard(() => serializeToJson(app.persons.createPerson(PersonInput(firstName, lastName, rank, jobTitle,
				organization, email, phone, notes))));
	}

	void removePerson(string id) @trusted { guard(() { app.persons.deletePerson(id); return Json.undefined; }); }

	Json listProjects(string q, string status) @trusted { return guard(() => serializeToJson(app.projects.listProjects(q, status))); }
	Json readProject(string id) @trusted { return guard(() => serializeToJson(app.projects.getProject(id))); }

	Json addProject(string name, string code, string description, string status, string startDate,
			string endDate, string leadId, string[] memberIds) @trusted
	{
		return guard(() => serializeToJson(app.projects.createProject(ProjectInput(name, code, description, status,
				startDate, endDate, leadId, memberIds))));
	}

	void removeProject(string id) @trusted { guard(() { app.projects.deleteProject(id); return Json.undefined; }); }

	Json listProjectDiagrams(string id) @trusted { return guard(() => serializeToJson(app.diagrams.listDiagrams(id))); }

	Json addDiagram(string id, string name, string description, string ownerId, string templateName, string lang) @trusted
	{
		return guard(() => serializeToJson(app.diagrams.createDiagram(id, DiagramInput(name, description, ownerId,
				templateName), lang)));
	}

	Json readDiagram(string id) @trusted { return guard(() => serializeToJson(app.diagrams.getDiagram(id))); }

	Json replaceDiagram(string id, Json document, long revision) @trusted
	{
		return guard(() => serializeToJson(app.diagrams.saveDocument(id, fromJsonLenient!DiagramDocument(document), revision)));
	}

	void removeDiagram(string id) @trusted { guard(() { app.diagrams.deleteDiagram(id); return Json.undefined; }); }

	Json listPlugins() @trusted
	{
		return guard(() {
			auto a = Json.emptyArray;
			foreach (p; app.plugins.listPlugins())
			{
				auto o = Json.emptyObject;
				o["id"] = p.id;
				o["version"] = p.version_;
				o["name"] = serializeToJson(p.name);
				o["builtin"] = p.builtin;
				o["enabled"] = p.enabled;
				o["shapes"] = p.shapes.length;
				o["connectors"] = p.connectors.length;
				o["templates"] = p.templates.length;
				a ~= o;
			}
			return a;
		});
	}

	Json readPlugin(string id) @trusted
	{
		return guard(() {
			auto p = app.plugins.getPlugin(id);
			auto j = parseJsonString(pluginManifest(p));
			j["builtin"] = p.builtin;
			j["enabled"] = p.enabled;
			return j;
		});
	}
}

void registerApi(URLRouter r, Application app, AppConfig cfg)
{
	// write access needs the bearer token if one is configured
	r.any("/api/v1/*", (HTTPServerRequest req, HTTPServerResponse res) {
		if (req.method != HTTPMethod.GET && !hasValidToken(req, cfg.apiToken))
			throw new HTTPStatusException(HTTPStatus.unauthorized, "error.forbidden");
	});
	auto settings = new RestInterfaceSettings;
	settings.baseURL = URL("http://localhost/");
	r.registerRestInterface(new DiagrammApi(app), settings);
}
