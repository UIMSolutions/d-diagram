/// Content of a diagram: shapes and connectors (value objects, edited as a whole).
module uim.diagramm.domain.types.diagramdocument;

import std.algorithm : canFind;
import std.math : isFinite;

import uim.diagramm.domain.enumerations;
import uim.diagramm.domain.exceptions;
import uim.diagramm.domain.types.color;

enum maxShapes = 2000;
enum maxEdges = 4000;
enum maxText = 2000;
enum coordLimit = 100_000;

/// A node on the canvas. Array order is the z-order (last is on top).
struct Shape
{
	string id;
	ShapeKind kind = ShapeKind.rectangle;
	double x = 0;
	double y = 0;
	double w = 120;
	double h = 60;
	string text;
	string fill = "#ffffff";
	string stroke = "#1f2937";
	double strokeWidth = 1.5;
	bool dashed;
	string textColor = "#1f2937";
	int fontSize = 14;
	bool bold;
	bool italic;
	double opacity = 1;
	string link; // optional URL or reference
}

/// A connector between two shapes.
struct Edge
{
	string id;
	string sourceId;
	string targetId;
	string label;
	EdgeRouting routing = EdgeRouting.orthogonal;
	ArrowHead startArrow = ArrowHead.none;
	ArrowHead endArrow = ArrowHead.arrow;
	string stroke = "#1f2937";
	double strokeWidth = 1.5;
	bool dashed;
	int fontSize = 12;
}

struct DiagramDocument
{
	Shape[] shapes;
	Edge[] edges;
	string background = "#ffffff";
	bool grid = true;
	int gridSize = 10;

	bool hasShape(string id) const pure @safe
	{
		foreach (ref s; shapes)
			if (s.id == id)
				return true;
		return false;
	}

	/// Bounding box of all shapes: [minX, minY, maxX, maxY]; zero box if empty.
	double[4] bounds() const pure nothrow @safe
	{
		if (!shapes.length)
			return [0, 0, 0, 0];
		double[4] b = [shapes[0].x, shapes[0].y, shapes[0].x + shapes[0].w, shapes[0].y + shapes[0].h];
		foreach (ref s; shapes[1 .. $])
		{
			if (s.x < b[0]) b[0] = s.x;
			if (s.y < b[1]) b[1] = s.y;
			if (s.x + s.w > b[2]) b[2] = s.x + s.w;
			if (s.y + s.h > b[3]) b[3] = s.y + s.h;
		}
		return b;
	}

	/// Removes connectors whose shapes no longer exist; returns how many were removed.
	size_t dropDanglingEdges() pure @safe
	{
		Edge[] kept;
		foreach (e; edges)
			if (hasShape(e.sourceId) && hasShape(e.targetId))
				kept ~= e;
		auto n = edges.length - kept.length;
		edges = kept;
		return n;
	}

	/// Enforces limits and referential integrity.
	void validate() @safe
	{
		if (shapes.length > maxShapes)
			throw new ValidationException("document", "error.tooManyShapes");
		if (edges.length > maxEdges)
			throw new ValidationException("document", "error.tooManyShapes");
		if (!background.isValidColor)
			throw new ValidationException("background", "error.color", background);
		if (gridSize < 2 || gridSize > 100)
			gridSize = 10;
		string[] ids;
		foreach (ref s; shapes)
		{
			if (!s.id.length || s.id.length > 64 || ids.canFind(s.id))
				throw new ValidationException("document", "error.shapeId", s.id);
			ids ~= s.id;
			foreach (v; [s.x, s.y, s.w, s.h, s.strokeWidth, s.opacity])
				if (!isFinite(v))
					throw new ValidationException("document", "error.geometry", s.id);
			if (s.x < -coordLimit || s.x > coordLimit || s.y < -coordLimit || s.y > coordLimit
					|| s.w < 4 || s.h < 4 || s.w > coordLimit || s.h > coordLimit)
				throw new ValidationException("document", "error.geometry", s.id);
			if (!s.fill.isValidColor || !s.stroke.isValidColor || !s.textColor.isValidColor)
				throw new ValidationException("document", "error.color", s.id);
			if (s.text.length > maxText || s.link.length > 500)
				throw new ValidationException("document", "error.tooLong", s.id);
			s.fontSize = s.fontSize < 6 ? 6 : (s.fontSize > 96 ? 96 : s.fontSize);
			s.strokeWidth = s.strokeWidth < 0 ? 0 : (s.strokeWidth > 20 ? 20 : s.strokeWidth);
			s.opacity = s.opacity < 0.05 ? 0.05 : (s.opacity > 1 ? 1 : s.opacity);
		}
		foreach (ref e; edges)
		{
			if (!e.id.length || e.id.length > 64 || ids.canFind(e.id))
				throw new ValidationException("document", "error.shapeId", e.id);
			ids ~= e.id;
			if (!hasShape(e.sourceId) || !hasShape(e.targetId))
				throw new ValidationException("document", "error.edgeEnds", e.id);
			if (!e.stroke.isValidColor)
				throw new ValidationException("document", "error.color", e.id);
			if (e.label.length > 500)
				throw new ValidationException("document", "error.tooLong", e.id);
			e.fontSize = e.fontSize < 6 ? 6 : (e.fontSize > 96 ? 96 : e.fontSize);
			e.strokeWidth = e.strokeWidth < 0.5 ? 0.5 : (e.strokeWidth > 20 ? 20 : e.strokeWidth);
		}
	}
}

unittest
{
	DiagramDocument d;
	d.shapes = [Shape("a"), Shape("b", ShapeKind.ellipse, 200, 0)];
	d.edges = [Edge("e", "a", "b")];
	d.validate();
	assert(d.bounds == [0, 0, 320, 60]);

	auto bad = d;
	bad.edges = [Edge("e", "a", "x")];
	try
	{
		bad.validate();
		assert(false);
	}
	catch (ValidationException e)
		assert(e.key == "error.edgeEnds");
	assert(bad.dropDanglingEdges() == 1);

	auto dup = d;
	dup.shapes = [Shape("a"), Shape("a")];
	dup.edges = null;
	try
	{
		dup.validate();
		assert(false);
	}
	catch (ValidationException e)
		assert(e.key == "error.shapeId");
}
