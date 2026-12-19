/// In-memory repository (insertion ordered). Base for the file repository.
module uim.diagramm.persistence.repositories.memoryrepository;

import core.sync.mutex : Mutex;
import std.algorithm : countUntil, remove;
import std.typecons : Nullable, nullable;

import uim.diagramm.ports.repositories;

class MemoryRepository(T) : IRepository!T
{
	protected T[] items;
	protected Mutex mtx;

	this()
	{
		mtx = new Mutex;
	}

	T[] findAll()
	{
		synchronized (mtx)
			return items.dup;
	}

	Nullable!T findById(string id)
	{
		synchronized (mtx)
		{
			auto i = items.countUntil!(e => e.id == id);
			return i < 0 ? Nullable!T.init : nullable(items[i]);
		}
	}

	void save(T entity)
	{
		synchronized (mtx)
		{
			upsert(entity);
			persist();
		}
	}

	void saveAll(T[] entities)
	{
		synchronized (mtx)
		{
			foreach (e; entities)
				upsert(e);
			persist();
		}
	}

	bool remove(string id)
	{
		synchronized (mtx)
		{
			auto i = items.countUntil!(e => e.id == id);
			if (i < 0)
				return false;
			items = items.remove(i);
			persist();
			return true;
		}
	}

	size_t removeWhere(bool delegate(ref const T) pred)
	{
		synchronized (mtx)
		{
			auto before = items.length;
			T[] kept;
			foreach (ref e; items)
				if (!pred(e))
					kept ~= e;
			items = kept;
			if (before != items.length)
				persist();
			return before - items.length;
		}
	}

	size_t count()
	{
		synchronized (mtx)
			return items.length;
	}

	private void upsert(T entity)
	{
		auto i = items.countUntil!(e => e.id == entity.id);
		if (i < 0)
			items ~= entity;
		else
			items[i] = entity;
	}

	/// Hook for durable subclasses; called with the lock held.
	protected void persist()
	{
	}
}

unittest
{
	import uim.diagramm.domain.entities : Person;

	auto r = new MemoryRepository!Person;
	r.save(Person("1", "A", "B"));
	r.save(Person("1", "A", "C"));
	r.save(Person("2", "X", "Y"));
	assert(r.count == 2 && r.findById("1").get.lastName == "C");
	assert(r.removeWhere((ref const Person p) => p.lastName == "Y") == 1);
	assert(r.remove("1") && r.findById("1").isNull);
}
