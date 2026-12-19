/// Lenient JSON ↔ D struct conversion: unknown fields are ignored, missing or
/// malformed fields keep their defaults. Used for stored records and API bodies.
module uim.diagramm.infrastructure.serialization;

import std.traits : FieldNameTuple, isSomeString;

import vibe.data.json;

T fromJsonLenient(T)(Json j)
{
	static if (is(T == struct))
	{
		T r;
		if (j.type != Json.Type.object)
			return r;
		static foreach (name; FieldNameTuple!T)
		{
			{
				auto v = j[name];
				if (v.type != Json.Type.undefined && v.type != Json.Type.null_)
					__traits(getMember, r, name) = fromJsonLenient!(typeof(__traits(getMember, r, name)))(v);
			}
		}
		return r;
	}
	else static if (is(T == E[], E) && !isSomeString!T)
	{
		T r;
		if (j.type == Json.Type.array)
			foreach (v; j)
				r ~= fromJsonLenient!E(v);
		return r;
	}
	else static if (is(T == double) || is(T == float))
	{
		if (j.type == Json.Type.int_)
			return cast(T) j.get!long;
		if (j.type == Json.Type.float_)
			return cast(T) j.get!double;
		return T.init;
	}
	else
	{
		try
			return deserializeJson!T(j);
		catch (Exception)
			return T.init;
	}
}

Json toJsonValue(T)(const T value)
{
	return serializeToJson(value);
}

unittest
{
	static struct In { int a = 1; double d = 2; string s; string[] l; }
	static struct Out { In i; In[] arr; }
	auto o = fromJsonLenient!Out(parseJsonString(`{"i":{"a":5,"d":3,"x":1},"arr":[{"s":"y","l":["a"]},{"a":"bad"}]}`));
	assert(o.i.a == 5 && o.i.d == 3.0 && o.arr.length == 2 && o.arr[0].l == ["a"] && o.arr[1].a == 0);
}
