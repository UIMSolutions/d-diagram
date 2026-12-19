/// Document storages: JSON files on disk or a pure in-memory store.
module d.diagram.persistence.storages;

import std.file : exists, mkdirRecurse, readText, rename, write;
import std.exception : enforce;
import core.sync.mutex : Mutex;
import std.path : absolutePath, buildPath;

import vibe.core.log : logWarn;
import vibe.data.json;

import d.diagram.ports.storages;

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

/// Blobs as files `<dir>/<key>`; keys must be ids (no path characters).
class FileBlobStore : IBlobStore
{
	private string dir;

	this(string dir)
	{
		this.dir = dir.absolutePath;
	}

	private string file(string key)
	{
		enforce(isSafeKey(key), "invalid blob key");
		return buildPath(dir, key);
	}

	void put(string key, const(ubyte)[] data)
	{
		auto f = file(key);
		if (!dir.exists)
			mkdirRecurse(dir);
		write(f ~ ".tmp", data);
		rename(f ~ ".tmp", f);
	}

	immutable(ubyte)[] get(string key)
	{
		import std.file : read;

		return cast(immutable(ubyte)[]) read(file(key));
	}

	bool has(string key)
	{
		return isSafeKey(key) && file(key).exists;
	}

	void remove(string key)
	{
		import std.file : removeFile = remove;

		if (has(key))
			removeFile(file(key));
	}
}

/// Blobs kept only for the lifetime of the process.
class MemoryBlobStore : IBlobStore
{
	private immutable(ubyte)[][string] data;
	private Mutex mtx;

	this()
	{
		mtx = new Mutex;
	}

	void put(string key, const(ubyte)[] bytes)
	{
		synchronized (mtx)
			data[key] = bytes.idup;
	}

	immutable(ubyte)[] get(string key)
	{
		synchronized (mtx)
		{
			auto p = key in data;
			enforce(p !is null, "blob not found");
			return *p;
		}
	}

	bool has(string key)
	{
		synchronized (mtx)
			return (key in data) !is null;
	}

	void remove(string key)
	{
		synchronized (mtx)
			data.remove(key);
	}
}

/// Letters, digits and '-' only (ids), so a key can never leave the blob directory.
bool isSafeKey(string key) pure nothrow @safe
{
	if (!key.length || key.length > 64)
		return false;
	foreach (c; key)
		if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-'))
			return false;
	return true;
}

unittest
{
	import std.file : tempDir, rmdirRecurse;
	import std.conv : to;
	import std.process : thisProcessID;

	assert(isSafeKey("0a1b-2c") && !isSafeKey("../x") && !isSafeKey("a/b") && !isSafeKey(""));
	auto dir = buildPath(tempDir, "ddiagram-blobs-" ~ thisProcessID.to!string);
	scope (exit)
		if (dir.exists)
			rmdirRecurse(dir);
	foreach (IBlobStore st; [cast(IBlobStore) new FileBlobStore(dir), new MemoryBlobStore])
	{
		st.put("k1", [1, 2, 3]);
		assert(st.has("k1") && st.get("k1") == [1, 2, 3]);
		st.remove("k1");
		assert(!st.has("k1") && !st.has("../etc"));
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
