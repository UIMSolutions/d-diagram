/// Driven ports for low-level data stores.
module d.diagram.ports.storages;

import vibe.data.json : Json;

/// Stores named collections as JSON arrays.
interface IDocumentStorage
{
	/// Returns the stored array or an empty array.
	Json load(string collection);
	void store(string collection, Json documents);
	/// Human readable location (for logs / health).
	string location();
}

/// Stores opaque byte blobs (attachment contents) under a key.
interface IBlobStore
{
	void put(string key, const(ubyte)[] data);
	/// Throws if the blob does not exist.
	immutable(ubyte)[] get(string key);
	bool has(string key);
	void remove(string key);
}
