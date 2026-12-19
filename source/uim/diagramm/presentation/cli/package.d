/// Command line: options that override the configuration, plus --help/--version.
module uim.diagramm.presentation.cli;

import std.getopt;
import std.stdio : writefln, writeln;

import uim.diagramm.infrastructure.configuration;

struct CliOptions
{
	bool exit;      // --help / --version handled
	bool openBrowser;
	string configFile;
}

/// Parses `args` into `cfg`. Returns options; `exit` is set if the program should stop.
CliOptions parseCommandLine(ref string[] args, ref AppConfig cfg)
{
	CliOptions o;
	string host, storage, dataDir, lang, logLevel;
	ushort port;
	bool demo, showVersion;
	auto info = getopt(args, std.getopt.config.passThrough,
			"host", "Bind address (DIAGRAMM_HOST)", &host,
			"port|p", "HTTP port (DIAGRAMM_PORT)", &port,
			"storage", "file | memory (DIAGRAMM_STORAGE)", &storage,
			"data-dir", "Directory for JSON data files (DIAGRAMM_DATA_DIR)", &dataDir,
			"lang", "Default UI language de | en (DIAGRAMM_LANG)", &lang,
			"log-level", "debug | info | warn | error", &logLevel,
			"config", "Additional JSON config file", &o.configFile,
			"demo", "Create example data if empty", &demo,
			"open", "Open the UI in the default browser", &o.openBrowser,
			"version", "Print version", &showVersion);
	if (info.helpWanted)
	{
		defaultGetoptPrinter(appName ~ " " ~ appVersion ~ " – diagram editor\nUsage: diagramm [options]", info.options);
		o.exit = true;
		return o;
	}
	if (showVersion)
	{
		writefln("%s %s", appName, appVersion);
		o.exit = true;
		return o;
	}
	if (o.configFile.length)
	{
		auto fileCfg = loadConfig(o.configFile);
		cfg = fileCfg;
	}
	if (host.length) cfg.host = host;
	if (port) cfg.port = port;
	if (storage.length) cfg.storage = storage;
	if (dataDir.length) cfg.dataDir = dataDir;
	if (lang.length) cfg.language = lang;
	if (logLevel.length) cfg.logLevel = logLevel;
	if (demo) cfg.demo = true;
	return o;
}
