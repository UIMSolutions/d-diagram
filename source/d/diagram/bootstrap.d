/// Composition root: loads configuration and wires all layers together.
module d.diagram.bootstrap;

import std.stdio : stderr;

import vibe.core.core : runApplication;
import vibe.core.log;
import vibe.http.router;
import vibe.http.server;
import vibe.stream.tls : createTLSContext, TLSContextKind;

import d.diagram.application;
import d.diagram.infrastructure;
import d.diagram.persistence;
import d.diagram.presentation;

int run(string[] args)
{
	auto cfg = loadConfig();
	CliOptions opts;
	try
		opts = parseCommandLine(args, cfg);
	catch (Exception e)
	{
		stderr.writeln("Error: ", e.msg);
		return 2;
	}
	if (opts.exit)
		return 0;
	if (auto p = cfg.problem)
	{
		stderr.writeln("Configuration error: ", p);
		return 2;
	}
	configureLogging(cfg.logLevel);

	auto repos = createRepositories(cfg.storage, cfg.dataDir, resolveResourceDir("plugins"));
	auto events = new InProcessEventBus;
	auto app = createApplication(repos, events);
	if (cfg.demo && app.demo.seedIfEmpty(cfg.language))
		logInfo("Example data created");

	auto metrics = new Metrics;
	HTTPListener listener;

	void startServer()
	{
		auto router = new URLRouter;
		registerMiddleware(router, metrics);
		registerStatic(router);
		registerHealth(router, app, metrics, cfg);
		registerApi(router, app, cfg);
		new WebController(app, cfg).register(router);

		auto settings = new HTTPServerSettings;
		settings.port = cfg.port;
		settings.bindAddresses = [cfg.host];
		settings.maxRequestSize = 20 * 1024 * 1024;
		settings.errorPageHandler = errorHandler(metrics, cfg);
		settings.serverString = null;
		if (cfg.tls.enabled)
		{
			settings.tlsContext = createTLSContext(TLSContextKind.server);
			settings.tlsContext.useCertificateChainFile(cfg.tls.certFile);
			settings.tlsContext.usePrivateKeyFile(cfg.tls.keyFile);
		}
		listener = listenHTTP(settings, router);
		logInfo("%s %s listening on %s (storage: %s)", appName, appVersion, cfg.baseUrl,
				cfg.storage == "file" ? cfg.dataDir : "memory");
	}

	version (DiagrammDesktop)
	{
		return runDesktop(cfg, &startServer);
	}
	else
	{
		startServer();
		if (opts.openBrowser)
		{
			import std.process : spawnProcess, Config;

			try
				spawnProcess(["xdg-open", cfg.baseUrl], null, Config.detached);
			catch (Exception e)
				logWarn("Could not open browser: %s", e.msg);
		}
		auto rc = runApplication(&args);
		listener.stopListening();
		return rc;
	}
}
