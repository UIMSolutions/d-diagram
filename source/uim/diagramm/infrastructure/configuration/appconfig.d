/// Type-safe application configuration.
/// Precedence (low → high): defaults → config/default.json → user config → environment → command line.
module uim.diagramm.infrastructure.configuration.appconfig;

import std.conv : to;
import std.file : exists, readText;
import std.format : format;
import std.path : buildPath, expandTilde;
import std.process : environment;

import vibe.data.json;

enum appName = "Diagramm";
enum appId = "diagramm";
enum appVersion = "1.0.0";

struct TlsConfig
{
	bool enabled;
	string certFile;
	string keyFile;
}

struct DesktopConfig
{
	string title = appName;
	int width = 1360;
	int height = 880;
	bool debugMode;
}

struct AppConfig
{
	string host = "127.0.0.1";
	ushort port = 8097;
	string storage = "file"; // file | memory
	string dataDir = "data";
	string language = "de";  // default UI language
	string logLevel = "info";
	string apiToken;         // optional bearer token for /api/v1 writes
	bool demo;
	TlsConfig tls;
	DesktopConfig desktop;

	string baseUrl() const
	{
		auto h = host == "0.0.0.0" ? "127.0.0.1" : host;
		return format("%s://%s:%s", tls.enabled ? "https" : "http", h, port);
	}

	/// Applies the values present in a JSON object.
	void applyJson(Json j)
	{
		if (j.type != Json.Type.object)
			return;
		string s(string k, string def)
		{
			return j[k].type == Json.Type.string ? j[k].get!string : def;
		}

		host = s("host", host);
		if (j["port"].type == Json.Type.int_)
			port = j["port"].get!long.to!ushort;
		storage = s("storage", storage);
		dataDir = s("dataDir", dataDir);
		language = s("language", language);
		logLevel = s("logLevel", logLevel);
		apiToken = s("apiToken", apiToken);
		auto t = j["tls"];
		if (t.type == Json.Type.object)
		{
			if (t["enabled"].type == Json.Type.bool_)
				tls.enabled = t["enabled"].get!bool;
			if (t["certFile"].type == Json.Type.string)
				tls.certFile = t["certFile"].get!string;
			if (t["keyFile"].type == Json.Type.string)
				tls.keyFile = t["keyFile"].get!string;
		}
		auto d = j["desktop"];
		if (d.type == Json.Type.object)
		{
			if (d["title"].type == Json.Type.string)
				desktop.title = d["title"].get!string;
			if (d["width"].type == Json.Type.int_)
				desktop.width = d["width"].get!int;
			if (d["height"].type == Json.Type.int_)
				desktop.height = d["height"].get!int;
			if (d["debug"].type == Json.Type.bool_)
				desktop.debugMode = d["debug"].get!bool;
		}
	}

	/// Applies DIAGRAMM_* environment variables.
	void applyEnvironment(string[string] env)
	{
		if (auto v = "DIAGRAMM_HOST" in env) host = *v;
		if (auto v = "DIAGRAMM_PORT" in env) port = (*v).to!ushort;
		if (auto v = "DIAGRAMM_STORAGE" in env) storage = *v;
		if (auto v = "DIAGRAMM_DATA_DIR" in env) dataDir = *v;
		if (auto v = "DIAGRAMM_LANG" in env) language = *v;
		if (auto v = "DIAGRAMM_LOG_LEVEL" in env) logLevel = *v;
		if (auto v = "DIAGRAMM_API_TOKEN" in env) apiToken = *v;
		if (auto v = "DIAGRAMM_TLS_CERT" in env) { tls.certFile = *v; tls.enabled = true; }
		if (auto v = "DIAGRAMM_TLS_KEY" in env) tls.keyFile = *v;
	}

	/// Checks the values; returns an error text or null.
	string problem() const
	{
		if (storage != "file" && storage != "memory")
			return "storage must be 'file' or 'memory'";
		if (language != "de" && language != "en")
			return "language must be 'de' or 'en'";
		if (tls.enabled && (!tls.certFile.exists || !tls.keyFile.exists))
			return "TLS enabled but certificate or key file not found";
		return null;
	}
}

private void applyFile(ref AppConfig cfg, string file)
{
	if (file.exists)
		cfg.applyJson(parseJsonString(readText(file), file));
}

/// Loads defaults, config files and environment. Command line is applied by the caller.
AppConfig loadConfig(string configFile = null)
{
	AppConfig cfg;
	import uim.diagramm.infrastructure.configuration.paths : resolveResourceDir;
	applyFile(cfg, buildPath(resolveResourceDir("config"), "default.json"));
	applyFile(cfg, expandTilde("~/.config/" ~ appId ~ "/config.json"));
	if (configFile.length)
		applyFile(cfg, configFile);
	cfg.applyEnvironment(environment.toAA);
	return cfg;
}

unittest
{
	AppConfig c;
	c.applyJson(parseJsonString(`{"port": 9001, "storage": "memory", "desktop": {"width": 800}}`));
	assert(c.port == 9001 && c.storage == "memory" && c.desktop.width == 800);
	c.applyEnvironment(["DIAGRAMM_PORT": "9100", "DIAGRAMM_LANG": "en"]);
	assert(c.port == 9100 && c.language == "en");
	assert(c.problem is null);
	assert(c.baseUrl == "http://127.0.0.1:9100");
}
