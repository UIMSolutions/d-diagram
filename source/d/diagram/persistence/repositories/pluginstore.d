/// Plugin store: built-in manifests from the resource folder `plugins/`, user
/// plugins as `<dataDir>/plugins/<id>.json`, enabled states in `<dataDir>/plugins.json`.
/// Without a data folder (memory storage) installed plugins live only in memory.
module d.diagram.persistence.repositories.pluginstore;

import std.algorithm : canFind, sort;
import std.file : dirEntries, exists, isDir, mkdirRecurse, readText, removeFile = remove, rename, SpanMode, write;
import std.path : baseName, buildPath, extension;

import vibe.core.log : logWarn;
import vibe.data.json;

import d.diagram.domain;
import d.diagram.infrastructure.plugins : parsePluginManifest, pluginManifest;
import d.diagram.ports.repositories;

class PluginStore : IPluginStore
{
	private string builtinDir;
	private string userDir; // empty: memory only
	private string[string] memoryManifests; // id → manifest (memory mode)
	private bool[string] memoryStates;
	private PluginLoadError[] errors;

	/// builtinDir may be empty or missing; userDir empty keeps installs in memory.
	this(string builtinDir, string userDir)
	{
		this.builtinDir = builtinDir;
		this.userDir = userDir;
	}

	DiagramPlugin[] loadAll()
	{
		errors = null;
		DiagramPlugin[] builtins, users;
		foreach (f; manifestFiles(builtinDir))
			if (auto p = load(readText(f), f, true))
				builtins ~= *p;
		if (userDir.length)
		{
			foreach (f; manifestFiles(userDir))
				if (auto p = load(readText(f), f, false))
					users ~= *p;
		}
		else
			foreach (id, m; memoryManifests)
				if (auto p = load(m, id, false))
					users ~= *p;
		DiagramPlugin[] all = builtins;
		foreach (ref u; users)
		{
			if (all.canFind!(x => x.id == u.id))
			{
				errors ~= PluginLoadError(u.id, "error.pluginBuiltinId");
				continue;
			}
			all ~= u;
		}
		auto states = loadStates();
		foreach (ref p; all)
			if (auto s = p.id in states)
				p.enabled = *s;
		sort!((a, b) => a.builtin != b.builtin ? a.builtin : a.id < b.id)(all);
		return all;
	}

	PluginLoadError[] loadErrors()
	{
		return errors;
	}

	void save(const ref DiagramPlugin plugin)
	{
		auto text = pluginManifest(plugin);
		if (!userDir.length)
		{
			memoryManifests[plugin.id] = text;
			return;
		}
		if (!userDir.exists)
			mkdirRecurse(userDir);
		auto file = buildPath(userDir, plugin.id ~ ".json");
		write(file ~ ".tmp", text);
		rename(file ~ ".tmp", file);
	}

	void remove(string id)
	{
		if (!userDir.length)
		{
			memoryManifests.remove(id);
		}
		else
		{
			auto file = buildPath(userDir, id ~ ".json");
			if (file.exists)
				removeFile(file);
		}
		auto states = loadStates();
		states.remove(id);
		storeStates(states);
	}

	void setEnabled(string id, bool enabled)
	{
		auto states = loadStates();
		states[id] = enabled;
		storeStates(states);
	}

	private DiagramPlugin* load(string text, string source, bool builtin)
	{
		try
		{
			auto p = new DiagramPlugin;
			*p = parsePluginManifest(text, builtin);
			return p;
		}
		catch (ValidationException e)
		{
			logWarn("Plugin %s not loaded: %s", source, e.msg);
			errors ~= PluginLoadError(baseName(source), e.key ~ (e.arg.length ? " (" ~ e.arg ~ ")" : ""));
		}
		catch (Exception e)
		{
			logWarn("Plugin %s not loaded: %s", source, e.msg);
			errors ~= PluginLoadError(baseName(source), e.msg);
		}
		return null;
	}

	private static string[] manifestFiles(string dir)
	{
		string[] r;
		if (!dir.length || !dir.exists || !dir.isDir)
			return r;
		foreach (e; dirEntries(dir, SpanMode.shallow))
			if (e.isFile && e.name.extension == ".json")
				r ~= e.name;
		sort(r);
		return r;
	}

	private string stateFile()
	{
		import std.path : dirName;

		return userDir.length ? buildPath(dirName(userDir), "plugins.json") : null;
	}

	private bool[string] loadStates()
	{
		if (!userDir.length)
			return memoryStates.dup;
		bool[string] r;
		auto f = stateFile();
		if (!f.exists)
			return r;
		try
		{
			auto j = parseJsonString(readText(f));
			if (j["enabled"].type == Json.Type.object)
				foreach (string k, v; j["enabled"])
					if (v.type == Json.Type.bool_)
						r[k] = v.get!bool;
		}
		catch (Exception e)
			logWarn("Cannot read %s: %s", f, e.msg);
		return r;
	}

	private void storeStates(bool[string] states)
	{
		if (!userDir.length)
		{
			memoryStates = states;
			return;
		}
		auto j = Json.emptyObject;
		auto en = Json.emptyObject;
		foreach (k, v; states)
			en[k] = v;
		j["enabled"] = en;
		auto f = stateFile();
		auto dir = userDir;
		import std.path : dirName;

		if (!dirName(dir).exists)
			mkdirRecurse(dirName(dir));
		write(f ~ ".tmp", j.toPrettyString());
		rename(f ~ ".tmp", f);
	}
}

unittest
{
	import std.file : tempDir, rmdirRecurse;
	import std.conv : to;
	import std.process : thisProcessID;

	auto root = buildPath(tempDir, "ddiagram-plugins-" ~ thisProcessID.to!string);
	scope (exit)
		if (root.exists)
			rmdirRecurse(root);
	auto bdir = buildPath(root, "builtin");
	mkdirRecurse(bdir);
	write(buildPath(bdir, "a.json"), `{"format": "d-diagram-plugin/1", "id": "alpha", "name": "Alpha",
		"shapes": [{"id": "s", "paths": ["R 0 0 w h 0"]}]}`);
	write(buildPath(bdir, "broken.json"), `{"format": "nope"}`);

	auto store = new PluginStore(bdir, buildPath(root, "data", "plugins"));
	auto all = store.loadAll();
	assert(all.length == 1 && all[0].builtin && all[0].enabled);
	assert(store.loadErrors().length == 1 && store.loadErrors()[0].source == "broken.json");

	auto user = parsePluginManifest(`{"format": "d-diagram-plugin/1", "id": "beta", "name": "Beta",
		"connectors": [{"id": "c"}]}`);
	store.save(user);
	store.setEnabled("alpha", false);
	all = new PluginStore(bdir, buildPath(root, "data", "plugins")).loadAll();
	assert(all.length == 2 && !all[0].enabled && all[1].id == "beta" && !all[1].builtin);

	// a user plugin may not replace a built-in one
	auto clash = parsePluginManifest(`{"format": "d-diagram-plugin/1", "id": "alpha", "name": "X", "connectors": [{"id": "c"}]}`);
	store.save(clash);
	all = store.loadAll();
	assert(all.length == 2 && all[0].name.en == "Alpha" && store.loadErrors().length == 2);
	store.remove("alpha");
	store.remove("beta");
	assert(store.loadAll().length == 1);

	auto mem = new PluginStore(null, null);
	mem.save(user);
	mem.setEnabled("beta", false);
	assert(mem.loadAll().length == 1 && !mem.loadAll()[0].enabled);
}
