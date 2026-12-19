/// Driven ports for low-level data stores.
module uim.diagramm.ports.storages;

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
