/// Durable repository: keeps the collection in memory and writes it through a document storage.
module uim.diagramm.persistence.repositories.filerepository;

import vibe.data.json;

import uim.diagramm.persistence.mappers;
import uim.diagramm.persistence.repositories.memoryrepository;
import uim.diagramm.ports.storages;

class FileRepository(T) : MemoryRepository!T
{
	private IDocumentStorage storage;
	private string collection;

	this(IDocumentStorage storage, string collection)
	{
		super();
		this.storage = storage;
		this.collection = collection;
		foreach (rec; storage.load(collection))
		{
			auto e = fromRecord!T(rec);
			if (e.id.length)
				items ~= e;
		}
	}

	protected override void persist()
	{
		auto arr = Json.emptyArray;
		foreach (ref e; items)
			arr ~= toRecord(e);
		storage.store(collection, arr);
	}
}

unittest
{
	import uim.diagramm.domain.entities : Person;
	import uim.diagramm.persistence.storages : MemoryStorage;

	auto st = new MemoryStorage;
	auto r = new FileRepository!Person(st, "persons");
	r.save(Person("1", "Anna", "Berg"));
	auto r2 = new FileRepository!Person(st, "persons");
	assert(r2.count == 1 && r2.findById("1").get.firstName == "Anna");
}
