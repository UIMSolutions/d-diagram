/// Driven port for domain events (activity log, later e.g. a message broker).
module uim.diagramm.ports.messaging;

struct DomainEvent
{
	string time;   // ISO timestamp
	string action; // created / updated / saved / deleted / duplicated / imported
	string entity; // person / project / diagram
	string id;
	string name;
}

interface IEventPublisher
{
	void publish(DomainEvent e);
	/// Most recent events, newest first.
	DomainEvent[] recent(size_t max = 20);
}
