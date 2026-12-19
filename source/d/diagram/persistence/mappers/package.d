/// Converters between stored JSON records and domain entities.
module d.diagram.persistence.mappers;

import vibe.data.json;

import d.diagram.infrastructure.serialization;
import d.diagram.persistence.records;

/// Entity → record.
Json toRecord(T)(const T entity)
{
	auto j = serializeToJson(entity);
	j["_v"] = schemaVersion;
	return j;
}

/// Record → entity. Unknown fields are ignored, missing fields keep their defaults.
T fromRecord(T)(Json record)
{
	return fromJsonLenient!T(record);
}

unittest
{
	import d.diagram.domain;

	auto dg = Diagram("1", "p", "N");
	dg.document.shapes = [Shape("s", ShapeKind.cloud)];
	dg.document.edges = [Edge("e", "s", "s")];
	auto r = toRecord(dg);
	assert(r["document"]["shapes"][0]["kind"].get!string == "cloud");
	r["document"]["shapes"][0].remove("fill");
	auto back = fromRecord!Diagram(r);
	assert(back.document.shapes[0].kind == ShapeKind.cloud && back.document.shapes[0].fill == "#ffffff");
	assert(back.document.edges[0].endArrow == ArrowHead.arrow);
}
