/// Shape outlines and connector routes as path segments (move, line, cubic Bézier,
/// quadratic Bézier, close) for exporters that cannot use SVG path data
/// (PowerPoint, Visio). Same geometry as geometry.d / editor.js.
module d.diagram.domain.services.shapepaths;

import std.algorithm : min;
import std.math : abs;

import d.diagram.domain.enumerations;
import d.diagram.domain.types;

enum SegKind
{
	move,
	line,
	cubic, // c1, c2, end
	quad, // c, end
	close,
}

struct Seg
{
	SegKind kind;
	double[2][] pts; // control points followed by the end point
}

/// One path of a shape, in shape-local coordinates (0..w, 0..h, y down).
struct ShapePath
{
	Seg[] segs;
	bool filled = true; // false: stroke-only detail line
	bool strokeFill; // filled with the stroke colour (plugin symbols)
	bool dashed; // dashed although the shape is not (plugin shapes)
}

enum kappa = 0.5522847498; // cubic approximation of a quarter circle

/// Collects path segments (also used for plugin shapes).
struct PathBuilder
{
@safe:
	Seg[] segs;
	double[2] cur;

	void M(double x, double y)
	{
		segs ~= Seg(SegKind.move, [[x, y]]);
		cur = [x, y];
	}

	void L(double x, double y)
	{
		segs ~= Seg(SegKind.line, [[x, y]]);
		cur = [x, y];
	}

	void C(double x1, double y1, double x2, double y2, double x, double y)
	{
		segs ~= Seg(SegKind.cubic, [[x1, y1], [x2, y2], [x, y]]);
		cur = [x, y];
	}

	void Q(double x1, double y1, double x, double y)
	{
		segs ~= Seg(SegKind.quad, [[x1, y1], [x, y]]);
		cur = [x, y];
	}

	void Z()
	{
		segs ~= Seg(SegKind.close, null);
	}

	/// Quarter ellipse from the current point around centre (cx, cy) to (x, y).
	void quarter(double cx, double cy, double x, double y)
	{
		immutable sx = cur[0], sy = cur[1];
		// tangent at the start is perpendicular to its radius, parallel to the end radius
		C(sx + (x - cx) * kappa, sy + (y - cy) * kappa, x + (sx - cx) * kappa, y + (sy - cy) * kappa, x, y);
	}

	/// Full ellipse as four quarters, starting at the leftmost point.
	void ellipse(double cx, double cy, double rx, double ry)
	{
		M(cx - rx, cy);
		quarter(cx, cy, cx, cy - ry);
		quarter(cx, cy, cx + rx, cy);
		quarter(cx, cy, cx, cy + ry);
		quarter(cx, cy, cx - rx, cy);
		Z();
	}

	/// Rectangle, with rounded corners if r > 0.
	void rect(double x, double y, double w, double h, double r)
	{
		r = min(r, w / 2, h / 2);
		if (r <= 0)
		{
			M(x, y); L(x + w, y); L(x + w, y + h); L(x, y + h); Z();
			return;
		}
		M(x + r, y); L(x + w - r, y); quarter(x + w - r, y + r, x + w, y + r);
		L(x + w, y + h - r); quarter(x + w - r, y + h - r, x + w - r, y + h);
		L(x + r, y + h); quarter(x + r, y + h - r, x, y + h - r);
		L(x, y + r); quarter(x + r, y + r, x + r, y); Z();
	}
}

private alias Builder = PathBuilder;

/// SVG path data of segments, shifted by (ox, oy).
string segsToSvg(const(Seg)[] segs, double ox, double oy) @safe
{
	import std.array : appender;
	import d.diagram.domain.services.geometry : n;

	auto a = appender!string;
	foreach (ref sg; segs)
	{
		final switch (sg.kind)
		{
		case SegKind.move: a ~= "M"; break;
		case SegKind.line: a ~= "L"; break;
		case SegKind.cubic: a ~= "C"; break;
		case SegKind.quad: a ~= "Q"; break;
		case SegKind.close: a ~= "Z"; break;
		}
		foreach (i, pt; sg.pts)
		{
			if (i)
				a ~= " ";
			a ~= n(pt[0] + ox) ~ " " ~ n(pt[1] + oy);
		}
	}
	return a[];
}

/// Outline (filled) and detail lines of a shape in local coordinates.
ShapePath[] shapePaths(const ref Shape s) @safe
{
	import d.diagram.domain.services.shaperegistry : findShapeDef;

	if (auto def = findShapeDef(s.type))
		return def.paths(s.w, s.h);
	immutable w = s.w, h = s.h, cx = w / 2, cy = h / 2;
	Builder b;
	ShapePath[] details;

	final switch (s.kind)
	{
	case ShapeKind.rectangle, ShapeKind.text, ShapeKind.process:
		b.M(0, 0); b.L(w, 0); b.L(w, h); b.L(0, h); b.Z();
		if (s.kind == ShapeKind.process)
		{
			Builder d;
			d.M(w * 0.1, 0); d.L(w * 0.1, h);
			d.M(w * 0.9, 0); d.L(w * 0.9, h);
			details ~= ShapePath(d.segs, false);
		}
		break;
	case ShapeKind.rounded:
		immutable r = min(12.0, w / 4, h / 4);
		b.M(r, 0); b.L(w - r, 0); b.quarter(w - r, r, w, r);
		b.L(w, h - r); b.quarter(w - r, h - r, w - r, h);
		b.L(r, h); b.quarter(r, h - r, 0, h - r);
		b.L(0, r); b.quarter(r, r, r, 0); b.Z();
		break;
	case ShapeKind.ellipse:
		b.ellipse(cx, cy, w / 2, h / 2);
		break;
	case ShapeKind.diamond:
		b.M(cx, 0); b.L(w, cy); b.L(cx, h); b.L(0, cy); b.Z();
		break;
	case ShapeKind.triangle:
		b.M(cx, 0); b.L(w, h); b.L(0, h); b.Z();
		break;
	case ShapeKind.hexagon:
		immutable d = w * 0.2;
		b.M(d, 0); b.L(w - d, 0); b.L(w, cy); b.L(w - d, h); b.L(d, h); b.L(0, cy); b.Z();
		break;
	case ShapeKind.parallelogram:
		immutable d = w * 0.2;
		b.M(d, 0); b.L(w, 0); b.L(w - d, h); b.L(0, h); b.Z();
		break;
	case ShapeKind.terminator:
		immutable r = min(h / 2, w / 2);
		b.M(r, 0); b.L(w - r, 0);
		b.quarter(w - r, r, w, r); b.L(w, h - r); b.quarter(w - r, h - r, w - r, h);
		b.L(r, h);
		b.quarter(r, h - r, 0, h - r); b.L(0, r); b.quarter(r, r, r, 0); b.Z();
		break;
	case ShapeKind.document:
		b.M(0, 0); b.L(w, 0); b.L(w, h * 0.85);
		b.Q(w * 0.75, h * 0.7, cx, h * 0.85);
		b.Q(w * 0.25, h, 0, h * 0.85); b.Z();
		break;
	case ShapeKind.cylinder:
		immutable ry = min(h * 0.15, 20.0);
		b.M(0, ry); b.quarter(cx, ry, cx, 0); b.quarter(cx, ry, w, ry);
		b.L(w, h - ry); b.quarter(cx, h - ry, cx, h); b.quarter(cx, h - ry, 0, h - ry); b.Z();
		Builder d;
		d.M(0, ry); d.quarter(cx, ry, cx, 2 * ry); d.quarter(cx, ry, w, ry);
		details ~= ShapePath(d.segs, false);
		break;
	case ShapeKind.cloud:
		static immutable double[] u = [0.25, 0.85, 0.04, 0.85, 0.0, 0.55, 0.18, 0.5, 0.1, 0.22, 0.4, 0.1,
			0.5, 0.25, 0.62, 0.02, 0.92, 0.12, 0.86, 0.42, 1.04, 0.5, 1.0, 0.85, 0.78, 0.85];
		b.M(u[0] * w, u[1] * h);
		for (size_t i = 2; i + 5 < u.length; i += 6)
			b.C(u[i] * w, u[i + 1] * h, u[i + 2] * w, u[i + 3] * h, u[i + 4] * w, u[i + 5] * h);
		b.L(u[0] * w, u[1] * h);
		b.Z();
		break;
	case ShapeKind.note:
		immutable f = min(16.0, w / 4, h / 4);
		b.M(0, 0); b.L(w - f, 0); b.L(w, f); b.L(w, h); b.L(0, h); b.Z();
		Builder d;
		d.M(w - f, 0); d.L(w - f, f); d.L(w, f);
		details ~= ShapePath(d.segs, false);
		break;
	case ShapeKind.actor:
		immutable r = min(w, h) * 0.14;
		b.ellipse(cx, r + 1, r, r);
		immutable neck = 2 * r + 2, hip = h * 0.65;
		Builder d;
		d.M(cx, neck); d.L(cx, hip);
		d.M(w * 0.15, neck + (hip - neck) * 0.3); d.L(w * 0.85, neck + (hip - neck) * 0.3);
		d.M(cx, hip); d.L(w * 0.2, h);
		d.M(cx, hip); d.L(w * 0.8, h);
		details ~= ShapePath(d.segs, false);
		break;
	}
	return [ShapePath(b.segs, true)] ~ details;
}

/// Route of a connector in page coordinates.
struct EdgeRoute
{
	/// straight/orthogonal: polyline points; curved: start, control 1, control 2, end
	double[2][] points;
	bool curved;
}

/// Same route as geometry.edgePath.
EdgeRoute edgeRoute(const ref Shape a, const ref Shape b, EdgeRouting routing) @safe
{
	import d.diagram.domain.services.geometry : anchorToward;

	immutable acx = a.x + a.w / 2, acy = a.y + a.h / 2, bcx = b.x + b.w / 2, bcy = b.y + b.h / 2;
	final switch (routing)
	{
	case EdgeRouting.straight:
		return EdgeRoute([anchorToward(a, bcx, bcy), anchorToward(b, acx, acy)], false);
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
			return EdgeRoute([p, [p[0] + sx, p[1] + sy], [q[0] - sx, q[1] - sy], q], true);
		}
		if (horizontal)
		{
			immutable mx = (p[0] + q[0]) / 2;
			return EdgeRoute([p, [mx, p[1]], [mx, q[1]], q], false);
		}
		immutable my = (p[1] + q[1]) / 2;
		return EdgeRoute([p, [p[0], my], [q[0], my], q], false);
	}
}

/// Flattens a route to a polyline (curves sampled).
double[2][] routePolyline(const ref EdgeRoute r, int steps = 16) @safe
{
	if (!r.curved)
		return r.points.dup;
	double[2][] pts;
	foreach (i; 0 .. steps + 1)
	{
		immutable t = cast(double) i / steps, u = 1 - t;
		double[2] p;
		foreach (k; 0 .. 2)
			p[k] = u * u * u * r.points[0][k] + 3 * u * u * t * r.points[1][k] + 3 * u * t * t * r.points[2][k]
				+ t * t * t * r.points[3][k];
		pts ~= p;
	}
	return pts;
}

unittest
{
	foreach (k; [ShapeKind.rectangle, ShapeKind.rounded, ShapeKind.ellipse, ShapeKind.diamond, ShapeKind.triangle,
			ShapeKind.hexagon, ShapeKind.parallelogram, ShapeKind.terminator, ShapeKind.process, ShapeKind.document,
			ShapeKind.cylinder, ShapeKind.cloud, ShapeKind.note, ShapeKind.actor, ShapeKind.text])
	{
		auto s = Shape("s", k, 10, 20, 120, 60);
		auto ps = shapePaths(s);
		assert(ps.length >= 1 && ps[0].filled && ps[0].segs[0].kind == SegKind.move);
		foreach (p; ps)
			foreach (sg; p.segs)
				foreach (pt; sg.pts)
					assert(pt[0] >= -1 && pt[0] <= 125 && pt[1] >= -1 && pt[1] <= 61);
	}
	auto e = Shape("e", ShapeKind.ellipse, 0, 0, 100, 50);
	auto ep = shapePaths(e)[0].segs;
	assert(ep.length == 6 && ep[1].pts[2] == [50.0, 0.0] && ep[2].pts[2] == [100.0, 25.0]);

	auto a = Shape("a", ShapeKind.rectangle, 0, 0, 100, 50);
	auto b2 = Shape("b", ShapeKind.rectangle, 300, 0, 100, 50);
	auto r = edgeRoute(a, b2, EdgeRouting.orthogonal);
	assert(r.points == [[100.0, 25.0], [200.0, 25.0], [200.0, 25.0], [300.0, 25.0]]);
	auto c = edgeRoute(a, b2, EdgeRouting.curved);
	assert(c.curved && routePolyline(c).length == 17 && routePolyline(c)[$ - 1] == [300.0, 25.0]);
}
