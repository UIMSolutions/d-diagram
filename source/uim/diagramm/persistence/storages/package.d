/// Document storages: JSON files on disk or a pure in-memory store.
module uim.diagramm.persistence.storages;

import std.file : exists, mkdirRecurse, readText, rename, write;
import std.path : absolutePath, buildPath;

import vibe.core.log : logWarn;
import vibe.data.json;

import uim.diagramm.ports.storages;

/// One pretty-printed `<collection>.json` per collection; writes are atomic (temp + rename).
class JsonFileStorage : IDocumentStorage
{
	private string dir;

	this(string dir)
	{
		this.dir = dir.absolutePath;
		if (!this.dir.exists)
			mkdirRecurse(this.dir);
	}

	Json load(string collection)
	{
		auto file = buildPath(dir, collection ~ ".json");
		if (!file.exists)
			return Json.emptyArray;
		try
		{
			auto j = parseJsonString(readText(file), file);
			return j.type == Json.Type.array ? j : Json.emptyArray;
		}
		catch (Exception e)
		{
			logWarn("Cannot read %s: %s – starting empty, file is kept as .broken", file, e.msg);
			rename(file, file ~ ".broken");
			return Json.emptyArray;
		}
	}

	void store(string collection, Json documents)
	{
		auto file = buildPath(dir, collection ~ ".json");
		auto tmp = file ~ ".tmp";
		write(tmp, documents.toPrettyString());
		rename(tmp, file);
	}

	string location()
	{
		return dir;
	}
}

/// Keeps data only for the lifetime of the process.
class MemoryStorage : IDocumentStorage
{
	private Json[string] data;

	Json load(string collection)
	{
		if (auto p = collection in data)
			return p.clone;
		return Json.emptyArray;
	}

	void store(string collection, Json documents)
	{
		data[collection] = documents.clone;
	}

	string location()
	{
		return "memory";
	}
}
