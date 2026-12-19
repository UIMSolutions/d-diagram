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

	// GLib / GTK 3 / WebKitGTK 4.1 – for saving downloads (exports) with a file dialog
	alias GCallback = void function();
	c_ulong g_signal_connect_data(void* instance, const(char)* signal, GCallback handler, void* data,
			void* destroyData, int flags);
	void g_object_unref(void* obj);
	void g_free(void* mem);
	void* webkit_web_view_get_context(void* webView);
	void webkit_download_set_destination(void* download, const(char)* uri);
	void webkit_download_set_allow_overwrite(void* download, int allow);
	void webkit_download_cancel(void* download);
	void* gtk_file_chooser_native_new(const(char)* title, void* parent, int action, const(char)* accept, const(char)* cancel);
	int gtk_native_dialog_run(void* dialog);
	void gtk_file_chooser_set_current_name(void* chooser, const(char)* name);
	void gtk_file_chooser_set_do_overwrite_confirmation(void* chooser, int confirm);
	char* gtk_file_chooser_get_uri(void* chooser);
}

version (linux) import core.stdc.config : c_ulong;

private __gshared string dialogLanguage = "de";

/// "download-started" (WebKitWebContext): ask where to save the file.
version (linux) private extern (C) void onDownloadStarted(void* context, void* download, void* data) nothrow
{
	g_signal_connect_data(download, "decide-destination", cast(GCallback) &onDecideDestination, null, null, 0);
}

/// Shows a native save dialog (the file chooser portal under Flatpak).
version (linux) private extern (C) int onDecideDestination(void* download, const(char)* suggested, void* data) nothrow
{
	enum actionSave = 1, responseAccept = -3;
	immutable de = dialogLanguage == "de";
	auto chooser = gtk_file_chooser_native_new(de ? "Speichern unter" : "Save as", null, actionSave,
			de ? "_Speichern" : "_Save", de ? "_Abbrechen" : "_Cancel");
	if (chooser is null)
	{
		webkit_download_cancel(download);
		return 1;
	}
	scope (exit)
		g_object_unref(chooser);
	gtk_file_chooser_set_do_overwrite_confirmation(chooser, 1);
	if (suggested !is null)
		gtk_file_chooser_set_current_name(chooser, suggested);
	if (gtk_native_dialog_run(chooser) == responseAccept)
	{
		auto uri = gtk_file_chooser_get_uri(chooser);
		if (uri !is null)
		{
			webkit_download_set_allow_overwrite(download, 1); // already confirmed in the dialog
			webkit_download_set_destination(download, uri);
			g_free(uri);
			return 1;
		}
	}
	webkit_download_cancel(download);
	return 1;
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
	version (linux)
	{
		// downloads (PNG/SVG/JSON/draw.io/PowerPoint/Visio exports) → save dialog
		dialogLanguage = cfg.language;
		auto view = webview_get_native_handle(w, webview_native_handle_kind_t.WEBVIEW_NATIVE_HANDLE_KIND_BROWSER_CONTROLLER);
		if (view !is null)
		{
			auto ctx = webkit_web_view_get_context(view);
			if (ctx !is null)
				g_signal_connect_data(ctx, "download-started", cast(GCallback) &onDownloadStarted, null, null, 0);
		}
	}
	webview_set_title(w, cfg.desktop.title.toStringz);
	webview_set_size(w, cfg.desktop.width, cfg.desktop.height, webview_hint_t.WEBVIEW_HINT_NONE);
	webview_navigate(w, (cfg.baseUrl ~ "/").toStringz);
	logInfo("Desktop window opened: %s", cfg.baseUrl);
	webview_run(w);
	return 0;
}
