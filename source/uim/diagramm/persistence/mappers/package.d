/// Converters between stored JSON records and domain entities.
module uim.diagramm.persistence.mappers;

import vibe.data.json;

import uim.diagramm.infrastructure.serialization;
import uim.diagramm.persistence.records;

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
	import uim.diagramm.domain;

	auto d = Diagram("1", "p", "N");
	d.document.shapes = [Shape("s", ShapeKind.cloud)];
	d.document.edges = [Edge("e", "s", "s")];
	auto r = toRecord(d);
	assert(r["document"]["shapes"][0]["kind"].get!string == "cloud");
	r["document"]["shapes"][0].remove("fill");
	auto back = fromRecord!Diagram(r);
	assert(back.document.shapes[0].kind == ShapeKind.cloud && back.document.shapes[0].fill == "#ffffff");
	assert(back.document.edges[0].endArrow == ArrowHead.arrow);
}
