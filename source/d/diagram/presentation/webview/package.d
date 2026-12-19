/// Desktop shell: shows the web UI in a native window (webview / WebKitGTK).
/// Only compiled in the `desktop` dub configuration (version DiagrammDesktop).
module d.diagram.presentation.webview;

version (DiagrammDesktop):

import core.atomic : atomicLoad, atomicStore;
import core.sync.semaphore : Semaphore;
import core.time : msecs;
import core.thread : Thread;
import std.string : toStringz;

import vibe.core.core : runEventLoop, setTimer;
import vibe.core.log : logError, logInfo;

import webview;

import d.diagram.infrastructure.configuration;

version (linux) private extern (C) nothrow @nogc
{
	void g_set_prgname(const(char)* prgname);
	void g_set_application_name(const(char)* name);
}

private __gshared webview_t window;

private shared bool stopRequested;

private extern (C) void terminateWindow(webview_t w, void* arg)
{
	webview_terminate(w);
}

/// Async-signal-safe: only sets a flag, the server thread acts on it.
private extern (C) void onStopSignal(int) nothrow @nogc
{
	atomicStore(stopRequested, true);
}

private void installStopHandlers()
{
	version (Posix)
	{
		import core.sys.posix.signal : sigaction, sigaction_t, sigemptyset, SIGINT, SIGTERM;

		sigaction_t sa;
		sa.sa_handler = &onStopSignal;
		sigemptyset(&sa.sa_mask);
		sigaction(SIGINT, &sa, null);
		sigaction(SIGTERM, &sa, null);
	}
}

/// Runs the vibe.d server on a background thread (own event loop) and the
/// native webview on the main thread (GTK requires the main thread).
int runDesktop(AppConfig cfg, void delegate() startServer)
{
	auto ready = new Semaphore(0);
	shared bool failed;

	auto serverThread = new Thread({
		try
			startServer();
		catch (Exception e)
		{
			logError("Server start failed: %s", e.msg);
			failed = true;
			ready.notify();
			return;
		}
		ready.notify();
		// close the window when SIGTERM/SIGINT arrives
		setTimer(200.msecs, {
			if (atomicLoad(stopRequested) && window !is null)
				webview_dispatch(window, &terminateWindow, null);
		}, true);
		runEventLoop();
		// vibe.d ended its loop (e.g. SIGTERM/SIGINT): close the window as well
		if (window !is null)
			webview_dispatch(window, &terminateWindow, null);
	});
	serverThread.isDaemon = true;
	serverThread.start();
	ready.wait();
	if (failed)
		return 1;

	version (linux)
	{
		// Under Flatpak the Wayland app id must match the .desktop file (= FLATPAK_ID).
		import std.process : environment;

		g_set_prgname(environment.get("FLATPAK_ID", appId).toStringz);
		g_set_application_name(appName.toStringz);
	}
	auto w = webview_create(cfg.desktop.debugMode ? 1 : 0, null);
	window = w;
	installStopHandlers();
	if (w is null)
	{
		logError("Could not create the WebView (is WebKitGTK installed?)");
		return 1;
	}
	scope (exit)
	{
		window = null;
		webview_destroy(w);
	}
	webview_set_title(w, cfg.desktop.title.toStringz);
	webview_set_size(w, cfg.desktop.width, cfg.desktop.height, webview_hint_t.WEBVIEW_HINT_NONE);
	webview_navigate(w, (cfg.baseUrl ~ "/").toStringz);
	logInfo("Desktop window opened: %s", cfg.baseUrl);
	webview_run(w);
	return 0;
}
