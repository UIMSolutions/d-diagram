/// General HTTP concerns: middleware, static files, health/metrics, error pages.
module uim.diagramm.presentation.http;

import std.algorithm : startsWith;
import std.conv : to;

import vibe.data.json;
import vibe.http.fileserver;
import vibe.http.router;
import vibe.http.server;

import uim.diagramm.application;
import uim.diagramm.infrastructure;
import uim.diagramm.presentation.web.i18n;
import uim.diagramm.presentation.web.viewmodels;

/// Runs before every route: metrics, security headers, CSRF origin check.
void registerMiddleware(URLRouter r, Metrics metrics)
{
	r.any("*", (HTTPServerRequest req, HTTPServerResponse res) {
		metrics.countRequest();
		addSecurityHeaders(res);
		if (!isSameOrigin(req))
			throw new HTTPStatusException(HTTPStatus.forbidden, "error.forbidden");
	});
}

void registerStatic(URLRouter r)
{
	auto pub = resolveResourceDir("public");
	auto fs = new HTTPFileServerSettings;
	fs.maxAge = 1.hours;
	foreach (prefix; ["/vendor/*", "/css/*", "/js/*", "/img/*"])
		r.get(prefix, serveStaticFiles(pub, fs));
	r.get("/favicon.ico", (HTTPServerRequest req, HTTPServerResponse res) {
		res.redirect("/img/favicon.svg");
	});
}

private import core.time : hours;

void registerHealth(URLRouter r, Application app, Metrics metrics, AppConfig cfg)
{
	r.get("/health", (HTTPServerRequest req, HTTPServerResponse res) {
		auto j = Json.emptyObject;
		j["status"] = "ok";
		j["app"] = appName;
		j["version"] = appVersion;
		j["storage"] = cfg.storage;
		res.writeJsonBody(j);
	});
	r.get("/metrics", (HTTPServerRequest req, HTTPServerResponse res) {
		auto s = app.statistics.dashboard();
		auto j = Json.emptyObject;
		j["requests"] = metrics.requests;
		j["errors"] = metrics.errors;
		j["uptimeSeconds"] = metrics.uptimeSeconds;
		j["projects"] = s.projects;
		j["persons"] = s.persons;
		j["diagrams"] = s.diagrams;
		j["shapes"] = s.shapes;
		res.writeJsonBody(j);
	});
	r.get("/api/v1/activity", (HTTPServerRequest req, HTTPServerResponse res) {
		res.writeJsonBody(serializeToJson(app.events.recent(50)));
	});
}

/// Renders a localized error page (HTML) or a JSON error for API/fetch clients.
void delegate(HTTPServerRequest, HTTPServerResponse, HTTPServerErrorInfo) @safe errorHandler(Metrics metrics, AppConfig cfg)
{
	return (HTTPServerRequest req, HTTPServerResponse res, HTTPServerErrorInfo info) @trusted {
		if (info.code >= 500)
			metrics.countError();
		PageContext ctx;
		try
		{
			ctx.lang = chooseLanguage(req.query.get("lang", ""), req.cookies.get("lang", ""),
					req.headers.get("Accept-Language", ""), cfg.language);
		}
		catch (Exception)
			ctx.lang = cfg.language;
		ctx.t = Translator(ctx.lang);
		string key = info.message;
		if (!key.startsWith("error."))
			key = info.code == 404 ? "error.notFound.page" : (info.code >= 500 ? "error.internal"
					: (info.code == 403 ? "error.forbidden" : "error.badRequest"));
		auto message = ctx.t(key);
		auto wantsJson = req.requestURI.startsWith("/api/") || req.headers.get("Accept", "").startsWith("application/json");
		if (wantsJson)
		{
			res.writeJsonBody(["error": Json(message), "key": Json(key), "code": Json(info.code)], info.code);
			return;
		}
		ctx.title = ctx.t("error.title");
		auto code = info.code;
		res.render!("error.dt", ctx, code, message);
	};
}
