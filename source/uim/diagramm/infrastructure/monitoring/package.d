/// Request metrics.
module uim.diagramm.infrastructure.monitoring;

import core.atomic;
import std.datetime.systime : Clock, SysTime;

class Metrics
{
	private shared ulong requests_;
	private shared ulong errors_;
	private SysTime started;

	this()
	{
		started = Clock.currTime;
	}

	void countRequest() { atomicOp!"+="(requests_, 1); }
	void countError() { atomicOp!"+="(errors_, 1); }
	ulong requests() const { return atomicLoad(requests_); }
	ulong errors() const { return atomicLoad(errors_); }
	long uptimeSeconds() const { return (Clock.currTime - started).total!"seconds"; }
}
