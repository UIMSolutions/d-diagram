/// Server-rendered web UI (Diet templates, tabler.io, htmx).
module d.diagram.presentation.web.webcontroller;

import std.algorithm : canFind, filter, startsWith;
import std.array : array;
import std.conv : to;
import std.string : strip;
import std.uri : encodeComponent;

import vibe.core.log : logError, logInfo;
import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import vibe.inet.webform : FilePart;

import d.diagram.application;
import d.diagram.domain;
import d.diagram.infrastructure;
import d.diagram.presentation.web.i18n;
import d.diagram.presentation.web.viewmodels;

/// Flash message keys accepted from the `msg` query parameter.
private immutable flashKeys = ["common.saved", "common.deleted", "dash.demoLoaded", "project.imported",
	"diagram.imported", "diagram.importedPartial"];

class WebController
{
	private Application app;
	private AppConfig cfg;

	this(Application app, AppConfig cfg)
	{
		this.app = app;
		this.cfg = cfg;
	}

	void register(URLRouter r)
	{
		r.get("/", wrap(&dashboard));
		r.post("/demo", wrap(&loadDemo));
		r.get("/lang/:code", &switchLanguage);
		r.get("/help", wrap(&help));

		r.get("/projects", wrap(&projects));
		r.get("/projects/new", wrap(&newProject));
		r.post("/projects", wrap(&createProject));
		r.post("/projects/import", wrap(&importProject));
		r.get("/projects/:id", wrap(&project));
		r.get("/projects/:id/edit", wrap(&editProject));
		r.post("/projects/:id", wrap(&updateProject));
		r.post("/projects/:id/delete", wrap(&deleteProject));
		r.get("/projects/:id/export.json", wrap(&exportProject));
		r.get("/projects/:id/diagrams/new", wrap(&newDiagram));
		r.post("/projects/:id/diagrams", wrap(&createDiagram));
		r.post("/projects/:id/diagrams/import", wrap(&importDrawio));
		r.post("/import/drawio", wrap(&convertDrawio));

		r.get("/persons", wrap(&persons));
		r.get("/persons/new", wrap(&newPerson));
		r.post("/persons", wrap(&createPerson));
		r.get("/persons/:id", wrap(&person));
		r.get("/persons/:id/edit", wrap(&editPerson));
		r.post("/persons/:id", wrap(&updatePerson));
		r.post("/persons/:id/delete", wrap(&deletePerson));

		r.get("/diagrams", wrap(&diagrams));
		r.get("/diagrams/:id", wrap(&editor));
		r.get("/diagrams/:id/edit", wrap(&editDiagram));
		r.post("/diagrams/:id", wrap(&updateDiagram));
		r.post("/diagrams/:id/content", wrap(&saveContent));
		r.post("/diagrams/:id/duplicate", wrap(&duplicateDiagram));
		r.post("/diagrams/:id/delete", wrap(&deleteDiagram));
		r.get("/diagrams/:id/preview.svg", wrap(&previewSvg));
		r.get("/diagrams/:id/export.svg", wrap(&exportSvg));
		r.get("/diagrams/:id/export.json", wrap(&exportDiagramJson));
		r.get("/diagrams/:id/export.drawio", wrap(&exportDiagramFile!"drawio"));
		r.get("/diagrams/:id/export.pptx", wrap(&exportDiagramFile!"pptx"));
		r.get("/diagrams/:id/export.vsdx", wrap(&exportDiagramFile!"vsdx"));
		r.post("/diagrams/:id/export/:format", wrap(&exportEditorContent));
		r.get("/projects/:id/export.drawio", wrap(&exportProjectDrawio));
	}

	// ---------------------------------------------------------------- helpers

	private alias Handler = void delegate(HTTPServerRequest, HTTPServerResponse);

	/// Maps domain "not found" to HTTP 404 (the error page handler renders it).
	private Handler wrap(Handler h)
	{
		return (HTTPServerRequest req, HTTPServerResponse res) {
			try
				h(req, res);
			catch (NotFoundException e)
				throw new HTTPStatusException(HTTPStatus.notFound, e.key);
			catch (ConflictException e)
				throw new HTTPStatusException(HTTPStatus.conflict, e.key);
		};
	}

	PageContext context(HTTPServerRequest req, string titleKey, string nav)
	{
		PageContext c;
		c.lang = chooseLanguage(req.query.get("lang", ""), req.cookies.get("lang", ""),
				req.headers.get("Accept-Language", ""), cfg.language);
		c.t = Translator(c.lang);
		c.title = c.t(titleKey);
		c.nav = nav;
		c.path = req.requestURI;
		c.query = req.query.get("q", "");
		auto msg = req.query.get("msg", "");
		if (flashKeys.canFind(msg))
			c.flash = c.t(msg);
		return c;
	}

	private static bool isHtmx(HTTPServerRequest req)
	{
		return req.headers.get("HX-Request", "") == "true";
	}

	/// Redirect that also works for htmx requests.
	private static void go(HTTPServerRequest req, HTTPServerResponse res, string url)
	{
		if (isHtmx(req))
		{
			res.headers["HX-Redirect"] = url;
			res.writeBody("");
		}
		else
			res.redirect(url, HTTPStatus.seeOther);
	}

	private static string field(HTTPServerRequest req, string name)
	{
		return req.form.get(name, "").strip;
	}

	// -------------------------------------------------------------- dashboard

	void dashboard(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto ctx = context(req, "dash.title", "dashboard");
		auto stats = app.statistics.dashboard();
		auto events = app.events.recent(8);
		auto projectNames = projectNameMap();
		res.render!("index.dt", ctx, stats, events, projectNames);
	}

	void loadDemo(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto ctx = context(req, "dash.title", "dashboard");
		app.demo.seedIfEmpty(ctx.lang);
		go(req, res, "/?msg=dash.demoLoaded");
	}

	void switchLanguage(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto code = req.params["code"];
		if (supportedLanguages.canFind(code))
		{
			auto c = res.setCookie("lang", code);
			c.path = "/";
			c.maxAge = 365 * 24 * 3600;
			c.sameSite = Cookie.SameSite.lax;
		}
		auto back = req.query.get("back", "/");
		// only local paths, never "//host"
		if (!back.startsWith("/") || back.startsWith("//"))
			back = "/";
		res.redirect(back, HTTPStatus.seeOther);
	}

	void help(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto ctx = context(req, "help.title", "help");
		res.render!("help.dt", ctx);
	}

	// --------------------------------------------------------------- projects

	private string[string] projectNameMap()
	{
		string[string] m;
		foreach (p; app.projects.listProjects())
			m[p.id] = p.name;
		return m;
	}

	void projects(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto ctx = context(req, "project.title", "projects");
		auto status = req.query.get("status", "");
		auto list = app.projects.listProjects(ctx.query, status);
		auto names = nameMap(app.persons.listPersons());
		size_t[string] diagramCounts;
		foreach (d; app.diagrams.listDiagrams(null))
			diagramCounts[d.projectId]++;
		if (isHtmx(req))
			res.render!("projectrows.dt", ctx, list, names, diagramCounts);
		else
			res.render!("projects.dt", ctx, list, names, diagramCounts, status);
	}

	void project(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto p = app.projects.getProject(req.params["id"]);
		auto ctx = context(req, "project.title", "projects");
		ctx.title = p.name;
		auto names = nameMap(app.persons.listPersons());
		auto list = app.diagrams.listDiagrams(p.id);
		auto projectNames = [p.id: p.name];
		res.render!("project.dt", ctx, p, names, list, projectNames);
	}

	private void renderProjectForm(HTTPServerRequest req, HTTPServerResponse res, string id,
			ProjectInput values, FormError error)
	{
		auto ctx = context(req, id.length ? "project.edit" : "project.new", "projects");
		auto people = app.persons.listPersons();
		if (error.any)
			res.statusCode = HTTPStatus.unprocessableEntity;
		res.render!("projectform.dt", ctx, id, values, error, people);
	}

	void newProject(HTTPServerRequest req, HTTPServerResponse res)
	{
		renderProjectForm(req, res, null, ProjectInput.init, FormError.init);
	}

	void editProject(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto p = app.projects.getProject(req.params["id"]);
		renderProjectForm(req, res, p.id, ProjectInput(p.name, p.code, p.description, cast(string) p.status,
				p.startDate, p.endDate, p.leadId, p.memberIds), FormError.init);
	}

	private ProjectInput projectInput(HTTPServerRequest req)
	{
		string[] members;
		foreach (m; req.form.getAll("memberIds"))
			if (m.length)
				members ~= m;
		return ProjectInput(field(req, "name"), field(req, "code"), field(req, "description"), field(req, "status"),
				field(req, "startDate"), field(req, "endDate"), field(req, "leadId"), members);
	}

	void createProject(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto input = projectInput(req);
		try
		{
			auto p = app.projects.createProject(input);
			go(req, res, "/projects/" ~ p.id ~ "?msg=common.saved");
		}
		catch (ValidationException e)
			renderProjectForm(req, res, null, input, FormError(e.field, e.key, e.arg));
	}

	void updateProject(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto id = req.params["id"];
		auto input = projectInput(req);
		try
		{
			app.projects.updateProject(id, input);
			go(req, res, "/projects/" ~ id ~ "?msg=common.saved");
		}
		catch (ValidationException e)
			renderProjectForm(req, res, id, input, FormError(e.field, e.key, e.arg));
	}

	void deleteProject(HTTPServerRequest req, HTTPServerResponse res)
	{
		app.projects.deleteProject(req.params["id"]);
		if (isHtmx(req) && req.query.get("row", "") == "1")
			res.writeBody("");
		else
			go(req, res, "/projects?msg=common.deleted");
	}

	void exportProject(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto data = app.projects.exportProject(req.params["id"]);
		auto name = data.project.code.length ? data.project.code : "project";
		res.headers["Content-Disposition"] = `attachment; filename="` ~ safeFileName(name) ~ `.json"`;
		res.writeBody(serializeToJson(data).toPrettyString(), "application/json; charset=utf-8");
	}

	void importProject(HTTPServerRequest req, HTTPServerResponse res)
	{
		import std.file : readText;

		auto f = "file" in req.files;
		if (f is null)
			throw new HTTPStatusException(HTTPStatus.badRequest, "error.badRequest");
		ProjectExportDto data;
		try
			data = fromJsonLenient!ProjectExportDto(parseJsonString(readText(f.tempPath.toString)));
		catch (Exception)
			throw new HTTPStatusException(HTTPStatus.badRequest, "error.importFormat");
		try
		{
			auto p = app.projects.importProject(data);
			go(req, res, "/projects/" ~ p.id ~ "?msg=project.imported");
		}
		catch (ValidationException e)
			throw new HTTPStatusException(HTTPStatus.badRequest, e.key);
	}

	// ---------------------------------------------------------------- persons

	void persons(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto ctx = context(req, "person.title", "persons");
		auto list = app.persons.listPersons(ctx.query);
		if (isHtmx(req))
			res.render!("personrows.dt", ctx, list);
		else
			res.render!("persons.dt", ctx, list);
	}

	void person(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto inv = app.persons.involvement(req.params["id"]);
		auto ctx = context(req, "person.title", "persons");
		ctx.title = inv.person.displayName;
		res.render!("person.dt", ctx, inv);
	}

	private void renderPersonForm(HTTPServerRequest req, HTTPServerResponse res, string id, PersonInput values, FormError error)
	{
		auto ctx = context(req, id.length ? "person.edit" : "person.new", "persons");
		if (error.any)
			res.statusCode = HTTPStatus.unprocessableEntity;
		res.render!("personform.dt", ctx, id, values, error);
	}

	void newPerson(HTTPServerRequest req, HTTPServerResponse res)
	{
		renderPersonForm(req, res, null, PersonInput.init, FormError.init);
	}

	void editPerson(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto p = app.persons.getPerson(req.params["id"]);
		renderPersonForm(req, res, p.id, PersonInput(p.firstName, p.lastName, p.rank, p.jobTitle,
				p.organization, p.email, p.phone, p.notes), FormError.init);
	}

	private PersonInput personInput(HTTPServerRequest req)
	{
		return PersonInput(field(req, "firstName"), field(req, "lastName"), field(req, "rank"), field(req, "jobTitle"),
				field(req, "organization"), field(req, "email"), field(req, "phone"), field(req, "notes"));
	}

	void createPerson(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto input = personInput(req);
		try
		{
			auto p = app.persons.createPerson(input);
			go(req, res, "/persons/" ~ p.id ~ "?msg=common.saved");
		}
		catch (ValidationException e)
			renderPersonForm(req, res, null, input, FormError(e.field, e.key, e.arg));
	}

	void updatePerson(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto id = req.params["id"];
		auto input = personInput(req);
		try
		{
			app.persons.updatePerson(id, input);
			go(req, res, "/persons/" ~ id ~ "?msg=common.saved");
		}
		catch (ValidationException e)
			renderPersonForm(req, res, id, input, FormError(e.field, e.key, e.arg));
	}

	void deletePerson(HTTPServerRequest req, HTTPServerResponse res)
	{
		app.persons.deletePerson(req.params["id"]);
		if (isHtmx(req) && req.query.get("row", "") == "1")
			res.writeBody("");
		else
			go(req, res, "/persons?msg=common.deleted");
	}

	// --------------------------------------------------------------- diagrams

	void diagrams(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto ctx = context(req, "diagram.title", "diagrams");
		auto list = app.diagrams.listDiagrams(null, ctx.query);
		auto projectNames = projectNameMap();
		auto names = nameMap(app.persons.listPersons());
		if (isHtmx(req))
			res.render!("diagramcards.dt", ctx, list, projectNames, names);
		else
			res.render!("diagrams.dt", ctx, list, projectNames, names);
	}

	private void renderDiagramForm(HTTPServerRequest req, HTTPServerResponse res, Project p, string id,
			DiagramInput values, FormError error)
	{
		auto ctx = context(req, id.length ? "diagram.edit" : "diagram.new", "diagrams");
		auto people = app.persons.listPersons();
		if (error.any)
			res.statusCode = HTTPStatus.unprocessableEntity;
		res.render!("diagramform.dt", ctx, p, id, values, error, people);
	}

	private DiagramInput diagramInput(HTTPServerRequest req)
	{
		return DiagramInput(field(req, "name"), field(req, "description"), field(req, "ownerId"),
				req.form.get("templateName", "blank"));
	}

	void newDiagram(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto p = app.projects.getProject(req.params["id"]);
		renderDiagramForm(req, res, p, null, DiagramInput.init, FormError.init);
	}

	void createDiagram(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto p = app.projects.getProject(req.params["id"]);
		auto input = diagramInput(req);
		auto ctx = context(req, "diagram.new", "diagrams");
		try
		{
			auto d = app.diagrams.createDiagram(p.id, input, ctx.lang);
			go(req, res, "/diagrams/" ~ d.id);
		}
		catch (ValidationException e)
			renderDiagramForm(req, res, p, null, input, FormError(e.field, e.key, e.arg));
	}

	/// Creates one diagram per page of an uploaded draw.io file.
	void importDrawio(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto p = app.projects.getProject(req.params["id"]);
		auto f = "file" in req.files;
		if (f is null)
			throw new HTTPStatusException(HTTPStatus.badRequest, "error.badRequest");
		auto pages = readUploadedDrawio(*f);
		auto ctx = context(req, "", "");
		auto fileName = f.filename.name;
		auto base = drawioBaseName(fileName);
		size_t skipped;
		Diagram first;
		foreach (i, pg; pages)
		{
			auto name = pages.length == 1 ? base : base ~ " – " ~ pg.name;
			auto input = DiagramInput(shorten(name, 120), ctx.t("diagram.importedFrom") ~ " " ~ fileName);
			try
			{
				auto d = app.diagrams.importDiagram(p.id, input, pg.document);
				if (i == 0)
					first = d;
			}
			catch (ValidationException e)
				throw new HTTPStatusException(HTTPStatus.badRequest, e.key);
			skipped += pg.skipped;
		}
		if (pages.length == 1 && !skipped)
			go(req, res, "/diagrams/" ~ first.id);
		else
			go(req, res, "/projects/" ~ p.id ~ "?msg=" ~ (skipped ? "diagram.importedPartial" : "diagram.imported"));
	}

	/// Editor import: converts the first page of a draw.io file to a document (JSON).
	void convertDrawio(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto t = context(req, "", "").t;
		auto f = "file" in req.files;
		DrawioPage[] pages;
		try
		{
			if (f is null)
				throw new HTTPStatusException(HTTPStatus.badRequest, "error.importFormat");
			pages = readUploadedDrawio(*f);
		}
		catch (HTTPStatusException e)
		{
			res.writeJsonBody(["error": Json(t("error.importFormat"))], HTTPStatus.badRequest);
			return;
		}
		auto j = Json.emptyObject;
		j["document"] = serializeToJson(pages[0].document);
		j["pages"] = pages.length;
		j["skipped"] = pages[0].skipped;
		res.writeJsonBody(j);
	}

	private static DrawioPage[] readUploadedDrawio(ref const FilePart f)
	{
		import std.file : getSize, readText;

		try
		{
			if (getSize(f.tempPath.toString) > 20 * 1024 * 1024)
				throw new HTTPStatusException(HTTPStatus.badRequest, "error.importFormat");
			return readDrawio(readText(f.tempPath.toString));
		}
		catch (HTTPStatusException e)
			throw e;
		catch (Exception e)
		{
			logInfo("draw.io import failed: %s", e.msg);
			throw new HTTPStatusException(HTTPStatus.badRequest, "error.importFormat");
		}
	}

	void editDiagram(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto d = app.diagrams.getDiagram(req.params["id"]);
		auto p = app.projects.getProject(d.projectId);
		renderDiagramForm(req, res, p, d.id, DiagramInput(d.name, d.description, d.ownerId), FormError.init);
	}

	void updateDiagram(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto d = app.diagrams.getDiagram(req.params["id"]);
		auto input = diagramInput(req);
		try
		{
			app.diagrams.updateDiagram(d.id, input);
			go(req, res, "/projects/" ~ d.projectId ~ "?msg=common.saved");
		}
		catch (ValidationException e)
			renderDiagramForm(req, res, app.projects.getProject(d.projectId), d.id, input, FormError(e.field, e.key, e.arg));
	}

	void duplicateDiagram(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto d = app.diagrams.duplicateDiagram(req.params["id"], null);
		go(req, res, "/projects/" ~ d.projectId ~ "?msg=common.saved");
	}

	void deleteDiagram(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto d = app.diagrams.getDiagram(req.params["id"]);
		app.diagrams.deleteDiagram(d.id);
		if (isHtmx(req) && req.query.get("card", "") == "1")
			res.writeBody("");
		else
			go(req, res, "/projects/" ~ d.projectId ~ "?msg=common.deleted");
	}

	/// The editor page.
	void editor(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto d = app.diagrams.getDiagram(req.params["id"]);
		auto p = app.projects.getProject(d.projectId);
		auto ctx = context(req, "diagram.title", "diagrams");
		ctx.title = d.name;
		auto payload = Json.emptyObject;
		payload["id"] = d.id;
		payload["name"] = d.name;
		payload["revision"] = d.revision;
		payload["document"] = serializeToJson(d.document);
		payload["saveUrl"] = "/diagrams/" ~ d.id ~ "/content";
		payload["exportUrl"] = "/diagrams/" ~ d.id ~ "/export/";
		auto diagramJson = scriptSafeJson(payload.toString);
		auto i18nJson = scriptSafeJson(serializeToJson(ctx.t.withPrefix("ed.", "shape.", "error.", "action.")).toString);
		res.render!("editor.dt", ctx, d, p, diagramJson, i18nJson);
	}

	/// Saves editor content: body {"revision": n, "document": {...}} → {"revision": n+1}.
	void saveContent(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto body_ = req.json;
		if (body_.type != Json.Type.object || body_["document"].type != Json.Type.object)
			throw new HTTPStatusException(HTTPStatus.badRequest, "error.badRequest");
		auto doc = fromJsonLenient!DiagramDocument(body_["document"]);
		auto rev = body_["revision"].type == Json.Type.int_ ? body_["revision"].get!long : -1;
		auto t = context(req, "", "").t;
		try
		{
			auto d = app.diagrams.saveDocument(req.params["id"], doc, rev);
			res.writeJsonBody(["revision": Json(d.revision), "updatedAt": Json(d.updatedAt)]);
		}
		catch (ConflictException e)
			res.writeJsonBody(["error": Json(t(e.key)), "key": Json(e.key)], HTTPStatus.conflict);
		catch (ValidationException e)
			res.writeJsonBody(["error": Json(t(e.key) ~ (e.arg.length ? " (" ~ e.arg ~ ")" : "")), "key": Json(e.key)],
					HTTPStatus.unprocessableEntity);
	}

	void previewSvg(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto d = app.diagrams.getDiagram(req.params["id"]);
		res.headers["Cache-Control"] = "no-cache";
		res.writeBody(app.renderer.toSvg(d, 12), "image/svg+xml; charset=utf-8");
	}

	void exportSvg(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto d = app.diagrams.getDiagram(req.params["id"]);
		res.headers["Content-Disposition"] = `attachment; filename="` ~ safeFileName(d.name) ~ `.svg"`;
		res.writeBody(`<?xml version="1.0" encoding="UTF-8"?>` ~ "\n" ~ app.renderer.toSvg(d), "image/svg+xml; charset=utf-8");
	}

	/// Saved diagram as draw.io, PowerPoint or Visio file.
	void exportDiagramFile(string format)(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto d = app.diagrams.getDiagram(req.params["id"]);
		sendExport(res, format, d.name, d.document);
	}

	/// Editor export of the current (possibly unsaved) content: body {"document": {...}}.
	void exportEditorContent(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto d = app.diagrams.getDiagram(req.params["id"]);
		auto body_ = req.json;
		if (body_.type != Json.Type.object || body_["document"].type != Json.Type.object)
			throw new HTTPStatusException(HTTPStatus.badRequest, "error.badRequest");
		auto doc = fromJsonLenient!DiagramDocument(body_["document"]);
		try
			doc.validate();
		catch (ValidationException e)
			throw new HTTPStatusException(HTTPStatus.unprocessableEntity, e.key);
		sendExport(res, req.params["format"], d.name, doc);
	}

	/// All diagrams of a project as one draw.io file, one page per diagram.
	void exportProjectDrawio(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto p = app.projects.getProject(req.params["id"]);
		string[] names;
		DiagramDocument[] docs;
		foreach (d; app.diagrams.listDiagrams(p.id))
		{
			names ~= d.name;
			docs ~= d.document;
		}
		res.headers["Content-Disposition"] = `attachment; filename="` ~ safeFileName(p.code.length ? p.code : p.name) ~ `.drawio"`;
		res.writeBody(writeDrawio(names, docs), "application/vnd.jgraph.mxfile; charset=utf-8");
	}

	private static void sendExport(HTTPServerResponse res, string format, string name, const ref DiagramDocument doc)
	{
		ubyte[] data;
		string mime;
		switch (format)
		{
		case "drawio":
			data = cast(ubyte[]) writeDrawio(name, doc).dup;
			mime = "application/vnd.jgraph.mxfile; charset=utf-8";
			break;
		case "pptx":
			data = writePptx(name, doc);
			mime = "application/vnd.openxmlformats-officedocument.presentationml.presentation";
			break;
		case "vsdx":
			data = writeVsdx(name, doc);
			mime = "application/vnd.ms-visio.drawing";
			break;
		default:
			throw new HTTPStatusException(HTTPStatus.notFound, "error.notFound");
		}
		res.headers["Content-Disposition"] = `attachment; filename="` ~ safeFileName(name) ~ "." ~ format ~ `"`;
		res.writeBody(data, mime);
	}

	void exportDiagramJson(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto d = app.diagrams.getDiagram(req.params["id"]);
		auto j = Json.emptyObject;
		j["format"] = "diagramm-diagram/1";
		j["name"] = d.name;
		j["description"] = d.description;
		j["document"] = serializeToJson(d.document);
		res.headers["Content-Disposition"] = `attachment; filename="` ~ safeFileName(d.name) ~ `.json"`;
		res.writeBody(j.toPrettyString(), "application/json; charset=utf-8");
	}
}

/// Diagram name from an uploaded file name: "Ablauf.drawio.svg" → "Ablauf".
string drawioBaseName(string fileName)
{
	import std.path : baseName;
	import std.uni : toLower;

	auto n = baseName(fileName);
	foreach (ext; [".drawio.svg", ".drawio.xml", ".drawio", ".xml", ".svg", ".dio"])
		if (n.length > ext.length && n[$ - ext.length .. $].toLower == ext)
		{
			n = n[0 .. $ - ext.length];
			break;
		}
	n = n.strip;
	return n.length ? n : "draw.io";
}

/// Cuts a text to at most `n` characters (not bytes).
string shorten(string s, size_t n)
{
	import std.range : take;
	import std.utf : byDchar;
	import std.conv : text;

	return s.byDchar.take(n).text;
}

/// File name without characters that are unsafe in headers or file systems.
string safeFileName(string s)
{
	import std.ascii : isAlphaNum;

	string r;
	foreach (dchar c; s)
		r ~= (isAlphaNum(c) || c == '-' || c == '_') ? c : '_';
	return r.length ? r : "diagram";
}

unittest
{
	assert(safeFileName("Ablauf \"1\"/2") == "Ablauf__1__2");
	assert(drawioBaseName("/tmp/Ablauf.drawio.SVG") == "Ablauf" && drawioBaseName(".drawio") == ".drawio");
	assert(shorten("äöü", 2) == "äö");
}
