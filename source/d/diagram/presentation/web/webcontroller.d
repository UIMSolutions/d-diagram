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
	"diagram.imported", "diagram.importedPartial", "tpl.created", "plugin.flashInstalled", "plugin.updated",
	"plugin.flashEnabled", "plugin.flashDisabled", "plugin.reloaded"];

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
		r.get("/diagrams/:id/save-template", wrap(&newTemplateFromDiagram));
		r.post("/diagrams/:id/save-template", wrap(&createTemplateFromDiagram));

		r.get("/templates", wrap(&templates));
		r.get("/templates/new", wrap(&newTemplate));
		r.post("/templates", wrap(&createTemplate));
		r.get("/templates/:id", wrap(&templateEditor));
		r.get("/templates/:id/edit", wrap(&editTemplate));
		r.post("/templates/:id", wrap(&updateTemplate));
		r.post("/templates/:id/delete", wrap(&deleteTemplate));
		r.post("/templates/:id/content", wrap(&saveTemplateContent));
		r.get("/templates/:id/preview.svg", wrap(&templatePreviewSvg));
		r.get("/templates/:id/use", wrap(&useTemplate));
		r.post("/templates/:id/export/:format", wrap(&exportTemplateContent));

		r.get("/plugins", wrap(&plugins));
		r.post("/plugins", wrap(&installPlugin));
		r.post("/plugins/reload", wrap(&reloadPlugins));
		r.get("/plugins/:id", wrap(&plugin));
		r.post("/plugins/:id/enabled", wrap(&setPluginEnabled));
		r.post("/plugins/:id/delete", wrap(&uninstallPlugin));
		r.get("/plugins/:id/plugin.json", wrap(&exportPlugin));
		r.get("/plugins/:id/shapes/:shape/preview.svg", wrap(&pluginShapePreview));
		r.get("/plugins/:id/templates/:template/preview.svg", wrap(&pluginTemplatePreview));

		r.get("/projects/:id/tasks", wrap(&taskPanel!false));
		r.post("/projects/:id/tasks", wrap(&createTask!false));
		r.get("/diagrams/:id/tasks", wrap(&taskPanel!true));
		r.post("/diagrams/:id/tasks", wrap(&createTask!true));
		r.post("/tasks/:id", wrap(&updateTask));
		r.post("/tasks/:id/status", wrap(&setTaskStatus));
		r.post("/tasks/:id/delete", wrap(&deleteTask));
		r.get("/projects/:id/comments", wrap(&commentPanel!false));
		r.post("/projects/:id/comments", wrap(&createComment!false));
		r.get("/diagrams/:id/comments", wrap(&commentPanel!true));
		r.post("/diagrams/:id/comments", wrap(&createComment!true));
		r.post("/comments/:id", wrap(&updateComment));
		r.post("/comments/:id/delete", wrap(&deleteComment));

		r.post("/diagrams/:id/attachments", wrap(&uploadAttachment));
		r.get("/attachments/:id", wrap(&downloadAttachment));
		r.post("/attachments/:id/delete", wrap(&deleteAttachment));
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
		auto names = nameMap(app.persons.listPersons());
		res.render!("index.dt", ctx, stats, events, projectNames, names);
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
		auto tlist = app.templates.projectTemplates(p.id);
		auto v = collabView(req, p.id, "");
		res.render!("project.dt", ctx, p, names, list, projectNames, tlist, v);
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
		auto today = nowIso();
		res.render!("person.dt", ctx, inv, today);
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
		auto customs = id.length ? null : app.templates.availableTemplates(p.id);
		auto pluginList = id.length ? null : app.plugins.enabledPlugins();
		if (error.any)
			res.statusCode = HTTPStatus.unprocessableEntity;
		res.render!("diagramform.dt", ctx, p, id, values, error, people, customs, pluginList);
	}

	private DiagramInput diagramInput(HTTPServerRequest req)
	{
		return DiagramInput(field(req, "name"), field(req, "description"), field(req, "ownerId"),
				req.form.get("templateName", "blank"));
	}

	void newDiagram(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto p = app.projects.getProject(req.params["id"]);
		DiagramInput values;
		values.templateName = req.query.get("template", "");
		renderDiagramForm(req, res, p, null, values, FormError.init);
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
		payload["plugins"] = editorPlugins(app.plugins.listPlugins(), ctx.lang);
		payload["attachmentUrl"] = "/diagrams/" ~ d.id ~ "/attachments";
		payload["attachments"] = serializeToJson(app.attachments.listAttachments(d.id));
		auto diagramJson = scriptSafeJson(payload.toString);
		auto i18nJson = editorI18n(ctx);
		auto view = EditorView(d.name, p.name, "/projects/" ~ p.id, "/diagrams/" ~ d.id ~ "/save-template", false);
		view.collabBase = "/diagrams/" ~ d.id;
		foreach (t; app.tasks.listTasks(p.id, d.id))
			if (!t.isDone)
				view.openTasks++;
		view.comments = app.comments.listComments(p.id, d.id).length;
		res.render!("editor.dt", ctx, view, diagramJson, i18nJson);
	}

	private static string editorI18n(ref PageContext ctx)
	{
		return scriptSafeJson(serializeToJson(ctx.t.withPrefix("ed.", "shape.", "error.", "action.")).toString);
	}

	/// Body {"document": {...}} of an editor export request, validated.
	private static DiagramDocument postedDocument(HTTPServerRequest req)
	{
		auto body_ = req.json;
		if (body_.type != Json.Type.object || body_["document"].type != Json.Type.object)
			throw new HTTPStatusException(HTTPStatus.badRequest, "error.badRequest");
		auto doc = fromJsonLenient!DiagramDocument(body_["document"]);
		try
			doc.validate();
		catch (ValidationException e)
			throw new HTTPStatusException(HTTPStatus.unprocessableEntity, e.key);
		return doc;
	}

	/// Saves editor content: body {"revision": n, "document": {...}} → {"revision": n+1}.
	void saveContent(HTTPServerRequest req, HTTPServerResponse res)
	{
		saveEditorContent(req, res, (doc, rev) {
			auto d = app.diagrams.saveDocument(req.params["id"], doc, rev);
			return ["revision": Json(d.revision), "updatedAt": Json(d.updatedAt)];
		});
	}

	private void saveEditorContent(HTTPServerRequest req, HTTPServerResponse res,
			Json[string] delegate(DiagramDocument, long) save)
	{
		auto body_ = req.json;
		if (body_.type != Json.Type.object || body_["document"].type != Json.Type.object)
			throw new HTTPStatusException(HTTPStatus.badRequest, "error.badRequest");
		auto doc = fromJsonLenient!DiagramDocument(body_["document"]);
		auto rev = body_["revision"].type == Json.Type.int_ ? body_["revision"].get!long : -1;
		auto t = context(req, "", "").t;
		try
		{
			res.writeJsonBody(save(doc, rev));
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
		auto doc = postedDocument(req);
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

	// -------------------------------------------------------------- templates

	void templates(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto ctx = context(req, "tpl.title", "templates");
		auto groups = groupTemplates(app.templates.listTemplates(ctx.query), projectNameMap());
		res.render!("templates.dt", ctx, groups);
	}

	private TemplateInput templateInput(HTTPServerRequest req)
	{
		return TemplateInput(field(req, "name"), field(req, "description"), field(req, "projectId"));
	}

	/// mode: "new", "edit" or "diagram" (save a diagram as template).
	private void renderTemplateForm(HTTPServerRequest req, HTTPServerResponse res, string mode, string action,
			string cancelUrl, TemplateInput values, string base, FormError error)
	{
		auto ctx = context(req, mode == "edit" ? "tpl.edit" : mode == "diagram" ? "tpl.saveAs" : "tpl.new", "templates");
		auto projects = app.projects.listProjects();
		auto customs = mode == "new" ? app.templates.listTemplates() : null;
		auto projectNames = projectNameMap();
		if (error.any)
			res.statusCode = HTTPStatus.unprocessableEntity;
		res.render!("templateform.dt", ctx, mode, action, cancelUrl, values, base, error, projects, customs, projectNames);
	}

	private static string templateHome(string projectId)
	{
		return projectId.length ? "/projects/" ~ projectId : "/templates";
	}

	void newTemplate(HTTPServerRequest req, HTTPServerResponse res)
	{
		TemplateInput values;
		values.projectId = req.query.get("project", "");
		renderTemplateForm(req, res, "new", "/templates", templateHome(values.projectId), values, "blank", FormError.init);
	}

	void createTemplate(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto input = templateInput(req);
		auto base = req.form.get("base", "blank");
		auto ctx = context(req, "tpl.new", "templates");
		try
		{
			auto t = app.templates.createTemplate(input, base, ctx.lang);
			go(req, res, "/templates/" ~ t.id);
		}
		catch (ValidationException e)
			renderTemplateForm(req, res, "new", "/templates", templateHome(input.projectId), input, base,
					FormError(e.field, e.key, e.arg));
	}

	void newTemplateFromDiagram(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto d = app.diagrams.getDiagram(req.params["id"]);
		renderTemplateForm(req, res, "diagram", "/diagrams/" ~ d.id ~ "/save-template", "/diagrams/" ~ d.id,
				TemplateInput(d.name, d.description, d.projectId), null, FormError.init);
	}

	void createTemplateFromDiagram(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto d = app.diagrams.getDiagram(req.params["id"]);
		auto input = templateInput(req);
		try
		{
			auto t = app.templates.templateFromDiagram(d.id, input);
			go(req, res, templateHome(t.projectId) ~ "?msg=tpl.created");
		}
		catch (ValidationException e)
			renderTemplateForm(req, res, "diagram", "/diagrams/" ~ d.id ~ "/save-template", "/diagrams/" ~ d.id,
					input, null, FormError(e.field, e.key, e.arg));
	}

	void editTemplate(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto t = app.templates.getTemplate(req.params["id"]);
		renderTemplateForm(req, res, "edit", "/templates/" ~ t.id, templateHome(t.projectId),
				TemplateInput(t.name, t.description, t.projectId), null, FormError.init);
	}

	void updateTemplate(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto t = app.templates.getTemplate(req.params["id"]);
		auto input = templateInput(req);
		try
		{
			t = app.templates.updateTemplate(t.id, input);
			go(req, res, templateHome(t.projectId) ~ "?msg=common.saved");
		}
		catch (ValidationException e)
			renderTemplateForm(req, res, "edit", "/templates/" ~ t.id, templateHome(t.projectId), input, null,
					FormError(e.field, e.key, e.arg));
	}

	void deleteTemplate(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto t = app.templates.getTemplate(req.params["id"]);
		app.templates.deleteTemplate(t.id);
		if (isHtmx(req) && req.query.get("card", "") == "1")
			res.writeBody("");
		else
			go(req, res, templateHome(t.projectId) ~ "?msg=common.deleted");
	}

	/// The editor page for a template's content.
	void templateEditor(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto t = app.templates.getTemplate(req.params["id"]);
		auto ctx = context(req, "tpl.title", "templates");
		ctx.title = t.name;
		auto payload = Json.emptyObject;
		payload["id"] = t.id;
		payload["name"] = t.name;
		payload["revision"] = t.revision;
		payload["document"] = serializeToJson(t.document);
		payload["saveUrl"] = "/templates/" ~ t.id ~ "/content";
		payload["exportUrl"] = "/templates/" ~ t.id ~ "/export/";
		payload["plugins"] = editorPlugins(app.plugins.listPlugins(), ctx.lang);
		auto diagramJson = scriptSafeJson(payload.toString);
		auto i18nJson = editorI18n(ctx);
		auto scope_ = ctx.t("tpl.title") ~ " · " ~ (t.isGlobal ? ctx.t("tpl.global")
				: projectNameMap().get(t.projectId, t.projectId));
		auto view = EditorView(t.name, scope_, templateHome(t.projectId), null, true);
		res.render!("editor.dt", ctx, view, diagramJson, i18nJson);
	}

	void saveTemplateContent(HTTPServerRequest req, HTTPServerResponse res)
	{
		saveEditorContent(req, res, (doc, rev) {
			auto t = app.templates.saveDocument(req.params["id"], doc, rev);
			return ["revision": Json(t.revision), "updatedAt": Json(t.updatedAt)];
		});
	}

	void templatePreviewSvg(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto t = app.templates.getTemplate(req.params["id"]);
		Diagram d;
		d.id = t.id;
		d.name = t.name;
		d.document = t.document;
		res.headers["Cache-Control"] = "no-cache";
		res.writeBody(app.renderer.toSvg(d, 12), "image/svg+xml; charset=utf-8");
	}

	/// New diagram from a template: project templates go straight to the form,
	/// global ones first ask for the project (or take ?project=).
	void useTemplate(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto t = app.templates.getTemplate(req.params["id"]);
		auto pid = t.isGlobal ? req.query.get("project", "") : t.projectId;
		if (pid.length)
		{
			auto p = app.projects.getProject(pid);
			res.redirect("/projects/" ~ p.id ~ "/diagrams/new?template=" ~ encodeComponent(customTemplatePrefix ~ t.id),
					HTTPStatus.seeOther);
			return;
		}
		auto ctx = context(req, "tpl.chooseProject", "templates");
		auto projects = app.projects.listProjects();
		res.render!("templateuse.dt", ctx, t, projects);
	}

	void exportTemplateContent(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto t = app.templates.getTemplate(req.params["id"]);
		auto doc = postedDocument(req);
		sendExport(res, req.params["format"], t.name, doc);
	}

	// ---------------------------------------------------------------- plugins

	private void renderPlugins(HTTPServerRequest req, HTTPServerResponse res, string error = null)
	{
		auto ctx = context(req, "plugin.title", "plugins");
		auto list = app.plugins.listPlugins();
		auto loadErrors = app.plugins.loadErrors();
		size_t[string] usage;
		foreach (ref p; list)
			usage[p.id] = app.plugins.usageCount(p.id);
		if (error.length)
			res.statusCode = HTTPStatus.unprocessableEntity;
		res.render!("plugins.dt", ctx, list, loadErrors, usage, error);
	}

	void plugins(HTTPServerRequest req, HTTPServerResponse res)
	{
		renderPlugins(req, res);
	}

	/// Upload of a plugin manifest (form field "file").
	void installPlugin(HTTPServerRequest req, HTTPServerResponse res)
	{
		import std.file : getSize, readText;

		auto t = context(req, "", "").t;
		auto f = "file" in req.files;
		if (f is null)
			return renderPlugins(req, res, t("error.pluginFormat"));
		try
		{
			if (getSize(f.tempPath.toString) > maxManifestSize)
				throw new ValidationException("plugin", "error.pluginTooLarge");
			auto parsed = parsePluginManifest(readText(f.tempPath.toString));
			immutable update = app.plugins.listPlugins().canFind!(x => x.id == parsed.id);
			auto p = app.plugins.installPlugin(parsed);
			go(req, res, "/plugins/" ~ p.id ~ "?msg=" ~ (update ? "plugin.updated" : "plugin.flashInstalled"));
		}
		catch (ValidationException e)
			renderPlugins(req, res, t(e.key) ~ (e.arg.length ? " (" ~ e.arg ~ ")" : ""));
		catch (Exception e)
			renderPlugins(req, res, t("error.pluginFormat"));
	}

	void reloadPlugins(HTTPServerRequest req, HTTPServerResponse res)
	{
		app.plugins.reload();
		go(req, res, "/plugins?msg=plugin.reloaded");
	}

	void plugin(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto p = app.plugins.getPlugin(req.params["id"]);
		auto ctx = context(req, "plugin.title", "plugins");
		ctx.title = p.name.get(ctx.lang);
		auto usage = app.plugins.usageCount(p.id);
		res.render!("plugin.dt", ctx, p, usage);
	}

	void setPluginEnabled(HTTPServerRequest req, HTTPServerResponse res)
	{
		immutable on = req.form.get("enabled", "") == "1";
		auto p = app.plugins.setEnabled(req.params["id"], on);
		auto back = req.form.get("back", "") == "list" ? "/plugins" : "/plugins/" ~ p.id;
		go(req, res, back ~ "?msg=" ~ (on ? "plugin.flashEnabled" : "plugin.flashDisabled"));
	}

	void uninstallPlugin(HTTPServerRequest req, HTTPServerResponse res)
	{
		try
			app.plugins.uninstallPlugin(req.params["id"]);
		catch (ValidationException e)
			throw new HTTPStatusException(HTTPStatus.badRequest, e.key);
		go(req, res, "/plugins?msg=common.deleted");
	}

	void exportPlugin(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto p = app.plugins.getPlugin(req.params["id"]);
		res.headers["Content-Disposition"] = `attachment; filename="` ~ safeFileName(p.id) ~ `.json"`;
		res.writeBody(pluginManifest(p), "application/json; charset=utf-8");
	}

	void pluginShapePreview(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto p = app.plugins.getPlugin(req.params["id"]);
		auto ps = p.findShape(req.params["shape"]);
		if (ps is null)
			throw new HTTPStatusException(HTTPStatus.notFound, "error.notFound");
		auto lang = context(req, "", "").lang;
		Diagram d;
		d.name = ps.name.get(lang);
		d.document.background = "none";
		d.document.shapes = [pluginShapeInstance(p, *ps, lang)];
		res.headers["Cache-Control"] = "no-cache";
		res.writeBody(app.renderer.toSvg(d, 6), "image/svg+xml; charset=utf-8");
	}

	void pluginTemplatePreview(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto p = app.plugins.getPlugin(req.params["id"]);
		auto t = p.findTemplate(req.params["template"]);
		if (t is null)
			throw new HTTPStatusException(HTTPStatus.notFound, "error.notFound");
		auto lang = context(req, "", "").lang;
		Diagram d;
		d.name = t.name.get(lang);
		auto doc = t.document(lang);
		d.document = DiagramDocument(doc.shapes.dup, doc.edges.dup, doc.background, doc.grid, doc.gridSize);
		res.headers["Cache-Control"] = "no-cache";
		res.writeBody(app.renderer.toSvg(d, 12), "image/svg+xml; charset=utf-8");
	}

	// ------------------------------------------------------ tasks and comments

	private CollabView collabView(HTTPServerRequest req, string projectId, string diagramId)
	{
		CollabView v;
		v.projectId = projectId;
		v.diagramId = diagramId;
		v.tasks = app.tasks.listTasks(projectId, diagramId);
		v.comments = app.comments.listComments(projectId, diagramId);
		v.people = app.persons.listPersons();
		v.names = nameMap(v.people);
		v.diagrams = app.diagrams.listDiagrams(projectId);
		v.today = nowIso();
		v.authorId = req.cookies.get("author", "");
		return v;
	}

	/// Project id and diagram id of the panel addressed by `/projects/:id/…` or `/diagrams/:id/…`.
	private string[2] panelScope(bool diagram)(HTTPServerRequest req)
	{
		if (diagram)
		{
			auto d = app.diagrams.getDiagram(req.params["id"]);
			return [d.projectId, d.id];
		}
		return [app.projects.getProject(req.params["id"]).id, ""];
	}

	/// Re-renders a panel for htmx; plain form posts go back to the page.
	private void respondPanel(HTTPServerRequest req, HTTPServerResponse res, CollabView v, string which)
	{
		if (!isHtmx(req) && req.method != HTTPMethod.GET)
		{
			auto anchor = which == "task" ? "#tasks" : "#comments";
			res.redirect(v.diagramId.length ? "/diagrams/" ~ v.diagramId : "/projects/" ~ v.projectId ~ anchor,
					HTTPStatus.seeOther);
			return;
		}
		auto ctx = context(req, "", "");
		v.oob = true;
		if (which == "task")
			res.render!("taskpanel.dt", ctx, v);
		else
			res.render!("commentpanel.dt", ctx, v);
	}

	private TaskInput taskInput(HTTPServerRequest req, string diagramId)
	{
		return TaskInput(field(req, "title"), field(req, "description"), field(req, "status"), field(req, "priority"),
				field(req, "assigneeId"), field(req, "dueDate"), diagramId.length ? diagramId : field(req, "diagramId"));
	}

	void taskPanel(bool diagram)(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto sc = panelScope!diagram(req);
		respondPanel(req, res, collabView(req, sc[0], sc[1]), "task");
	}

	void createTask(bool diagram)(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto sc = panelScope!diagram(req);
		auto input = taskInput(req, sc[1]);
		try
			app.tasks.createTask(sc[0], input);
		catch (ValidationException e)
		{
			auto v = collabView(req, sc[0], sc[1]);
			v.taskDraft = input;
			v.error = FormError(e.field, e.key, e.arg);
			v.errorForm = "task";
			respondPanel(req, res, v, "task");
			return;
		}
		respondPanel(req, res, collabView(req, sc[0], sc[1]), "task");
	}

	/// Scope of the panel that sent a change to an existing task or comment.
	private string panelDiagram(HTTPServerRequest req, string diagramId)
	{
		return req.form.get("scope", "") == "d" ? diagramId : "";
	}

	void updateTask(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto t = app.tasks.getTask(req.params["id"]);
		auto diagramScope = panelDiagram(req, t.diagramId);
		auto input = taskInput(req, diagramScope);
		try
			app.tasks.updateTask(t.id, input);
		catch (ValidationException e)
		{
			auto v = collabView(req, t.projectId, diagramScope);
			v.error = FormError(e.field, e.key, e.arg);
			v.errorForm = "task:" ~ t.id;
			respondPanel(req, res, v, "task");
			return;
		}
		respondPanel(req, res, collabView(req, t.projectId, diagramScope), "task");
	}

	void setTaskStatus(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto t = app.tasks.getTask(req.params["id"]);
		try
			app.tasks.setTaskStatus(t.id, field(req, "status"));
		catch (ValidationException e)
			throw new HTTPStatusException(HTTPStatus.badRequest, e.key);
		respondPanel(req, res, collabView(req, t.projectId, panelDiagram(req, t.diagramId)), "task");
	}

	void deleteTask(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto t = app.tasks.getTask(req.params["id"]);
		app.tasks.deleteTask(t.id);
		respondPanel(req, res, collabView(req, t.projectId, panelDiagram(req, t.diagramId)), "task");
	}

	void commentPanel(bool diagram)(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto sc = panelScope!diagram(req);
		respondPanel(req, res, collabView(req, sc[0], sc[1]), "comment");
	}

	void createComment(bool diagram)(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto sc = panelScope!diagram(req);
		auto input = CommentInput(req.form.get("text", ""), field(req, "authorId"),
				sc[1].length ? sc[1] : field(req, "diagramId"));
		try
			app.comments.addComment(sc[0], input);
		catch (ValidationException e)
		{
			auto v = collabView(req, sc[0], sc[1]);
			v.commentDraft = input;
			v.error = FormError(e.field, e.key, e.arg);
			v.errorForm = "comment";
			respondPanel(req, res, v, "comment");
			return;
		}
		// remember the author for the next comment
		auto c = res.setCookie("author", input.authorId);
		c.path = "/";
		c.maxAge = input.authorId.length ? 365 * 24 * 3600 : 0;
		c.httpOnly = true;
		c.sameSite = Cookie.SameSite.lax;
		auto v = collabView(req, sc[0], sc[1]);
		v.authorId = input.authorId;
		respondPanel(req, res, v, "comment");
	}

	void updateComment(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto c = app.comments.getComment(req.params["id"]);
		auto diagramScope = panelDiagram(req, c.diagramId);
		try
			app.comments.updateComment(c.id, req.form.get("text", ""));
		catch (ValidationException e)
		{
			auto v = collabView(req, c.projectId, diagramScope);
			v.error = FormError(e.field, e.key, e.arg);
			v.errorForm = "comment:" ~ c.id;
			respondPanel(req, res, v, "comment");
			return;
		}
		respondPanel(req, res, collabView(req, c.projectId, diagramScope), "comment");
	}

	void deleteComment(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto c = app.comments.getComment(req.params["id"]);
		app.comments.deleteComment(c.id);
		respondPanel(req, res, collabView(req, c.projectId, panelDiagram(req, c.diagramId)), "comment");
	}

	// ------------------------------------------------------------ attachments

	/// Upload from the editor: multipart (file, elementId) → attachment as JSON.
	void uploadAttachment(HTTPServerRequest req, HTTPServerResponse res)
	{
		import std.file : getSize, read;

		auto t = context(req, "", "").t;
		auto d = app.diagrams.getDiagram(req.params["id"]);
		auto f = "file" in req.files;
		if (f is null)
		{
			res.writeJsonBody(["error": Json(t("error.required"))], HTTPStatus.badRequest);
			return;
		}
		if (getSize(f.tempPath.toString) > maxAttachmentSize)
		{
			res.writeJsonBody(["error": Json(t("error.fileTooLarge"))], HTTPStatus.unprocessableEntity);
			return;
		}
		auto bytes = cast(const(ubyte)[]) read(f.tempPath.toString);
		try
		{
			auto a = app.attachments.addAttachment(d.id, field(req, "elementId"), f.filename.name,
					f.headers.get("Content-Type", ""), bytes);
			res.writeJsonBody(serializeToJson(a));
		}
		catch (ValidationException e)
			res.writeJsonBody(["error": Json(t(e.key)), "key": Json(e.key)], HTTPStatus.unprocessableEntity);
	}

	/// Download; raster images and PDFs may be shown inline (`?inline=1`), everything else is a download.
	void downloadAttachment(HTTPServerRequest req, HTTPServerResponse res)
	{
		auto a = app.attachments.getAttachment(req.params["id"]);
		auto data = app.attachments.content(a.id);
		immutable inlineTypes = ["image/png", "image/jpeg", "image/gif", "image/webp", "application/pdf"];
		auto inline = req.query.get("inline", "") == "1" && inlineTypes.canFind(a.mimeType);
		res.headers["Content-Disposition"] = (inline ? "inline" : "attachment") ~ `; filename="`
			~ asciiFileName(a.name) ~ `"; filename*=UTF-8''` ~ encodeComponent(a.name);
		res.headers["Cache-Control"] = "private, no-cache";
		res.writeBody(data, inline ? a.mimeType : "application/octet-stream");
	}

	void deleteAttachment(HTTPServerRequest req, HTTPServerResponse res)
	{
		app.attachments.deleteAttachment(req.params["id"]);
		res.writeJsonBody(["ok": Json(true)]);
	}

}

/// Plugin data for the editor: palette groups, shape definitions and connector
/// presets with texts in `lang`. Disabled plugins are included (their shapes may
/// be used in the diagram) but not shown in the palette.
Json editorPlugins(DiagramPlugin[] list, string lang)
{
	auto arr = Json.emptyArray;
	foreach (ref p; list)
	{
		auto o = Json.emptyObject;
		o["id"] = p.id;
		o["name"] = p.name.get(lang);
		o["enabled"] = p.enabled;
		auto groups = Json.emptyArray;
		foreach (ref g; p.groups)
		{
			auto go = Json.emptyObject;
			go["id"] = p.id ~ "." ~ g.id;
			go["name"] = g.name.get(lang);
			auto shapes = Json.emptyArray;
			foreach (s; g.shapes)
				shapes ~= Json(p.shapeType(s));
			auto conns = Json.emptyArray;
			foreach (c; g.connectors)
				conns ~= Json(p.id ~ "." ~ c);
			go["shapes"] = shapes;
			go["connectors"] = conns;
			groups ~= go;
		}
		o["groups"] = groups;
		auto shapes = Json.emptyObject;
		foreach (ref s; p.shapes)
		{
			auto so = Json.emptyObject;
			so["name"] = s.name.get(lang);
			so["base"] = cast(string) s.base;
			so["w"] = s.w;
			so["h"] = s.h;
			auto paths = Json.emptyArray;
			foreach (ref pp; s.paths)
			{
				auto po = Json.emptyObject;
				po["d"] = pp.d;
				po["fill"] = cast(string) pp.fill;
				po["dashed"] = pp.dashed;
				paths ~= po;
			}
			so["paths"] = paths;
			auto t = Json.emptyObject;
			t["x"] = s.text.x;
			t["y"] = s.text.y;
			t["w"] = s.text.w;
			t["h"] = s.text.h;
			t["align"] = s.text.align_;
			t["valign"] = s.text.valign;
			so["text"] = t;
			so["style"] = serializeToJson(s.style);
			so["label"] = s.label.get(lang);
			shapes[p.shapeType(s.id)] = so;
		}
		o["shapes"] = shapes;
		auto conns = Json.emptyObject;
		foreach (ref c; p.connectors)
		{
			auto co = Json.emptyObject;
			co["name"] = c.name.get(lang);
			co["routing"] = cast(string) c.routing;
			co["startArrow"] = cast(string) c.startArrow;
			co["endArrow"] = cast(string) c.endArrow;
			co["dashed"] = c.dashed;
			co["strokeWidth"] = c.strokeWidth;
			co["label"] = c.label.get(lang);
			conns[p.id ~ "." ~ c.id] = co;
		}
		o["connectors"] = conns;
		arr ~= o;
	}
	return arr;
}

/// A new shape of a plugin shape type with its default size, style and text.
Shape pluginShapeInstance(const ref DiagramPlugin p, const ref PluginShape ps, string lang)
{
	Shape s;
	s.id = "preview";
	s.type = p.shapeType(ps.id);
	s.kind = ps.base;
	s.w = ps.w;
	s.h = ps.h;
	s.text = ps.label.get(lang);
	s.fill = ps.style.fill;
	s.stroke = ps.style.stroke;
	s.strokeWidth = ps.style.strokeWidth;
	s.dashed = ps.style.dashed;
	s.textColor = ps.style.textColor;
	s.fontSize = ps.style.fontSize;
	s.bold = ps.style.bold;
	s.italic = ps.style.italic;
	s.opacity = ps.style.opacity;
	return s;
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
/// ASCII fallback for Content-Disposition (keeps the extension).
string asciiFileName(string s)
{
	import std.ascii : isAlphaNum;

	string r;
	foreach (dchar c; s)
		r ~= (c < 0x80 && (isAlphaNum(c) || c == '-' || c == '_' || c == '.')) ? c : '_';
	return r.length ? r : "file";
}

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
