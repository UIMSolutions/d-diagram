/// Pure shape geometry: outlines as SVG path data, connector anchors and routes.
/// public/js/editor.js mirrors these functions so the browser and server-side
/// SVG export draw the same picture.
module d.diagram.domain.services.geometry;

import std.algorithm : max, min;
import std.format : format;
import std.math : abs, sqrt;

import d.diagram.domain.enumerations;
import d.diagram.domain.services.shapepaths : segsToSvg;
import d.diagram.domain.services.shaperegistry : findShapeDef, ShapeDef;
import d.diagram.domain.types;

package string n(double v) @safe
{
	import std.math : round;

	auto r = round(v * 100) / 100;
	auto s = format("%.2f", r);
	// trim trailing zeros
	while (s.length && s[$ - 1] == '0')
		s = s[0 .. $ - 1];
	if (s.length && s[$ - 1] == '.')
		s = s[0 .. $ - 1];
	return s == "-0" ? "0" : s;
}

/// Main outline (filled) of a shape.
string outlinePath(const ref Shape s) @safe
{
	if (auto def = findShapeDef(s.type))
		return pluginPathData(def, s, true);
	immutable x = s.x, y = s.y, w = s.w, h = s.h, cx = x + w / 2, cy = y + h / 2;
	final switch (s.kind)
	{
	case ShapeKind.rectangle, ShapeKind.process, ShapeKind.text:
		return format("M%s %sH%sV%sH%sZ", n(x), n(y), n(x + w), n(y + h), n(x));
	case ShapeKind.rounded:
		immutable r = min(12.0, w / 4, h / 4);
		return format("M%s %sH%sA%s %s 0 0 1 %s %sV%sA%s %s 0 0 1 %s %sH%sA%s %s 0 0 1 %s %sV%sA%s %s 0 0 1 %s %sZ",
				n(x + r), n(y), n(x + w - r), n(r), n(r), n(x + w), n(y + r), n(y + h - r), n(r), n(r),
				n(x + w - r), n(y + h), n(x + r), n(r), n(r), n(x), n(y + h - r), n(y + r), n(r), n(r), n(x + r), n(y));
	case ShapeKind.ellipse:
		return format("M%s %sA%s %s 0 1 1 %s %sA%s %s 0 1 1 %s %sZ", n(x), n(cy), n(w / 2), n(h / 2),
				n(x + w), n(cy), n(w / 2), n(h / 2), n(x), n(cy));
	case ShapeKind.diamond:
		return format("M%s %sL%s %sL%s %sL%s %sZ", n(cx), n(y), n(x + w), n(cy), n(cx), n(y + h), n(x), n(cy));
	case ShapeKind.triangle:
		return format("M%s %sL%s %sL%s %sZ", n(cx), n(y), n(x + w), n(y + h), n(x), n(y + h));
	case ShapeKind.hexagon:
		immutable d = w * 0.2;
		return format("M%s %sL%s %sL%s %sL%s %sL%s %sL%s %sZ", n(x + d), n(y), n(x + w - d), n(y),
				n(x + w), n(cy), n(x + w - d), n(y + h), n(x + d), n(y + h), n(x), n(cy));
	case ShapeKind.parallelogram:
		immutable d = w * 0.2;
		return format("M%s %sL%s %sL%s %sL%s %sZ", n(x + d), n(y), n(x + w), n(y), n(x + w - d), n(y + h), n(x), n(y + h));
	case ShapeKind.terminator:
		immutable r = min(h / 2, w / 2);
		return format("M%s %sH%sA%s %s 0 0 1 %s %sH%sA%s %s 0 0 1 %s %sZ", n(x + r), n(y), n(x + w - r),
				n(r), n(r), n(x + w - r), n(y + h), n(x + r), n(r), n(r), n(x + r), n(y));
	case ShapeKind.document:
		return format("M%s %sH%sV%sQ%s %s %s %sT%s %sZ", n(x), n(y), n(x + w), n(y + h * 0.85),
				n(x + w * 0.75), n(y + h * 0.7), n(cx), n(y + h * 0.85), n(x), n(y + h * 0.85));
	case ShapeKind.cylinder:
		immutable ry = min(h * 0.15, 20.0);
		return format("M%s %sA%s %s 0 0 1 %s %sV%sA%s %s 0 0 1 %s %sZ", n(x), n(y + ry), n(w / 2), n(ry),
				n(x + w), n(y + ry), n(y + h - ry), n(w / 2), n(ry), n(x), n(y + h - ry));
	case ShapeKind.cloud:
		static immutable double[] u = [0.25, 0.85, 0.04, 0.85, 0.0, 0.55, 0.18, 0.5, 0.1, 0.22, 0.4, 0.1,
			0.5, 0.25, 0.62, 0.02, 0.92, 0.12, 0.86, 0.42, 1.04, 0.5, 1.0, 0.85, 0.78, 0.85];
		string d = format("M%s %s", n(x + u[0] * w), n(y + u[1] * h));
		for (size_t i = 2; i + 5 < u.length; i += 6)
			d ~= format("C%s %s %s %s %s %s", n(x + u[i] * w), n(y + u[i + 1] * h), n(x + u[i + 2] * w),
					n(y + u[i + 3] * h), n(x + u[i + 4] * w), n(y + u[i + 5] * h));
		return d ~ "Z";
	case ShapeKind.note:
		immutable f = min(16.0, w / 4, h / 4);
		return format("M%s %sH%sL%s %sV%sH%sZ", n(x), n(y), n(x + w - f), n(x + w), n(y + f), n(y + h), n(x));
	case ShapeKind.actor:
		immutable r = min(w, h) * 0.14;
		immutable hy = y + r + 1;
		return format("M%s %sA%s %s 0 1 1 %s %sA%s %s 0 1 1 %s %sZ", n(cx - r), n(hy), n(r), n(r), n(cx + r), n(hy),
				n(r), n(r), n(cx - r), n(hy));
	}
}

/// Additional stroke-only lines (inner details); empty if none.
string decorationPath(const ref Shape s) @safe
{
	if (auto def = findShapeDef(s.type))
		return pluginPathData(def, s, false);
	immutable x = s.x, y = s.y, w = s.w, h = s.h, cx = x + w / 2;
	switch (s.kind)
	{
	case ShapeKind.process:
		return format("M%s %sV%sM%s %sV%s", n(x + w * 0.1), n(y), n(y + h), n(x + w * 0.9), n(y), n(y + h));
	case ShapeKind.cylinder:
		immutable ry = min(h * 0.15, 20.0);
		return format("M%s %sA%s %s 0 0 0 %s %s", n(x), n(y + ry), n(w / 2), n(ry), n(x + w), n(y + ry));
	case ShapeKind.note:
		immutable f = min(16.0, w / 4, h / 4);
		return format("M%s %sV%sH%s", n(x + w - f), n(y), n(y + f), n(x + w));
	case ShapeKind.actor:
		immutable r = min(w, h) * 0.14;
		immutable neck = y + 2 * r + 2, hip = y + h * 0.65;
		return format("M%s %sV%sM%s %sH%sM%s %sL%s %sM%s %sL%s %s", n(cx), n(neck), n(hip), n(x + w * 0.15),
				n(neck + (hip - neck) * 0.3), n(x + w * 0.85), n(cx), n(hip), n(x + w * 0.2), n(y + h), n(cx),
				n(hip), n(x + w * 0.8), n(y + h));
	default:
		return "";
	}
}

/// Filled (outline) or stroke-only paths of a plugin shape in page coordinates.
private string pluginPathData(const ShapeDef def, const ref Shape s, bool filled) @safe
{
	string d;
	foreach (p; def.paths(s.w, s.h))
		if (p.filled == filled && !p.strokeFill)
			d ~= segsToSvg(p.segs, s.x, s.y);
	return d;
}

/// Point on the outline of `s` in the direction of (px, py).
double[2] anchorToward(const ref Shape s, double px, double py) pure nothrow @safe
{
	immutable cx = s.x + s.w / 2, cy = s.y + s.h / 2;
	immutable dx = px - cx, dy = py - cy;
	if (abs(dx) < 1e-9 && abs(dy) < 1e-9)
		return [cx, cy];
	immutable a = s.w / 2, b = s.h / 2;
	double t;
	switch (s.kind)
	{
	case ShapeKind.ellipse, ShapeKind.cloud:
		t = 1 / sqrt((dx * dx) / (a * a) + (dy * dy) / (b * b));
		break;
	case ShapeKind.diamond:
		t = 1 / (abs(dx) / a + abs(dy) / b);
		break;
	default:
		t = min(abs(dx) > 1e-9 ? a / abs(dx) : double.infinity, abs(dy) > 1e-9 ? b / abs(dy) : double.infinity);
	}
	return [cx + dx * t, cy + dy * t];
}

/// Path data of a connector from `a` to `b` with the given routing.
string edgePath(const ref Shape a, const ref Shape b, EdgeRouting routing) @safe
{
	immutable acx = a.x + a.w / 2, acy = a.y + a.h / 2, bcx = b.x + b.w / 2, bcy = b.y + b.h / 2;
	final switch (routing)
	{
	case EdgeRouting.straight:
		auto p = anchorToward(a, bcx, bcy), q = anchorToward(b, acx, acy);
		return format("M%s %sL%s %s", n(p[0]), n(p[1]), n(q[0]), n(q[1]));
	case EdgeRouting.orthogonal, EdgeRouting.curved:
		immutable horizontal = abs(bcx - acx) - (a.w + b.w) / 2 >= abs(bcy - acy) - (a.h + b.h) / 2;
		double[2] p, q;
		if (horizontal)
		{
			immutable dir = bcx >= acx ? 1 : -1;
			p = [acx + dir * a.w / 2, acy];
			q = [bcx - dir * b.w / 2, bcy];
		}
		else
		{
			immutable dir = bcy >= acy ? 1 : -1;
			p = [acx, acy + dir * a.h / 2];
			q = [bcx, bcy - dir * b.h / 2];
		}
		if (routing == EdgeRouting.curved)
		{
			immutable k = horizontal ? abs(q[0] - p[0]) / 2 : abs(q[1] - p[1]) / 2;
			immutable sx = horizontal ? (q[0] >= p[0] ? k : -k) : 0, sy = horizontal ? 0 : (q[1] >= p[1] ? k : -k);
			return format("M%s %sC%s %s %s %s %s %s", n(p[0]), n(p[1]), n(p[0] + sx), n(p[1] + sy),
					n(q[0] - sx), n(q[1] - sy), n(q[0]), n(q[1]));
		}
		if (horizontal)
		{
			immutable mx = (p[0] + q[0]) / 2;
			return format("M%s %sH%sV%sH%s", n(p[0]), n(p[1]), n(mx), n(q[1]), n(q[0]));
		}
		immutable my = (p[1] + q[1]) / 2;
		return format("M%s %sV%sH%sV%s", n(p[0]), n(p[1]), n(my), n(q[0]), n(q[1]));
	}
}

/// Midpoint used to place a connector label.
double[2] edgeLabelPoint(const ref Shape a, const ref Shape b) pure nothrow @safe
{
	return [(a.x + a.w / 2 + b.x + b.w / 2) / 2, (a.y + a.h / 2 + b.y + b.h / 2) / 2];
}

unittest
{
	auto r = Shape("r", ShapeKind.rectangle, 0, 0, 100, 50);
	assert(outlinePath(r) == "M0 0H100V50H0Z");
	auto p = anchorToward(r, 500, 25);
	assert(p == [100.0, 25.0]);
	auto e = Shape("e", ShapeKind.ellipse, 0, 0, 100, 100);
	auto q = anchorToward(e, 50, 500);
	assert(abs(q[1] - 100) < 1e-6);
	auto b = Shape("b", ShapeKind.rectangle, 300, 0, 100, 50);
	assert(edgePath(r, b, EdgeRouting.orthogonal) == "M100 25H200V25H300");
	assert(decorationPath(r) == "");
}
