/// In-process event publisher keeping a bounded activity log.
module uim.diagramm.infrastructure.workers.inprocesseventbus;

import core.sync.mutex : Mutex;

import vibe.core.log : logDebug;

import uim.diagramm.ports.messaging;

class InProcessEventBus : IEventPublisher
{
	private DomainEvent[] events;
	private size_t capacity;
	private Mutex mtx;

	this(size_t capacity = 200)
	{
		this.capacity = capacity;
		mtx = new Mutex;
	}

	void publish(DomainEvent e)
	{
		synchronized (mtx)
		{
			events ~= e;
			if (events.length > capacity)
				events = events[$ - capacity .. $].dup;
		}
		logDebug("event %s %s %s", e.action, e.entity, e.id);
	}

	DomainEvent[] recent(size_t max = 20)
	{
		synchronized (mtx)
		{
			DomainEvent[] r;
			foreach_reverse (e; events)
			{
				if (r.length >= max)
					break;
				r ~= e;
			}
			return r;
		}
	}
}

unittest
{
	auto b = new InProcessEventBus(2);
	b.publish(DomainEvent("t", "created", "person", "1"));
	b.publish(DomainEvent("t", "created", "person", "2"));
	b.publish(DomainEvent("t", "created", "person", "3"));
	auto r = b.recent();
	assert(r.length == 2 && r[0].id == "3");
}
