/// How a connector is drawn between its two shapes.
module d.diagram.domain.enumerations.edgerouting;

enum EdgeRouting : string
{
	straight = "straight",
	orthogonal = "orthogonal",
	curved = "curved",
}

/// Marker at a connector end.
enum ArrowHead : string
{
	none = "none",
	arrow = "arrow",
	open = "open",
	diamond = "diamond",
	circle = "circle",
	triangle = "triangle", // hollow triangle (UML generalization)
	diamondOpen = "diamondOpen", // hollow diamond (UML aggregation)
	dot = "dot", // filled circle (ArchiMate assignment)
	// entity-relationship (crow's foot) notation
	erOne = "erOne", // |
	erMandOne = "erMandOne", // ||  exactly one
	erMany = "erMany", // crow's foot
	erOneMany = "erOneMany", // |<  one or many
	erZeroOne = "erZeroOne", // o|  zero or one
	erZeroMany = "erZeroMany", // o<  zero or many
}

/// Crow's foot marker in a 20 × 12 box (line from the left, shape at x = 20):
/// stroke path and optional circle centre x (0: none). Same in editor.js.
string erMarkerPath(ArrowHead h, out double circleX) pure nothrow @safe
{
	enum crow = "M9 6L20 0M9 6L20 12M9 6H20";
	circleX = 0;
	switch (h)
	{
	case ArrowHead.erOne: return "M14 0V12";
	case ArrowHead.erMandOne: return "M10 0V12M15 0V12";
	case ArrowHead.erMany: return crow;
	case ArrowHead.erOneMany: return "M5 0V12" ~ crow;
	case ArrowHead.erZeroOne: circleX = 5; return "M14 0V12";
	case ArrowHead.erZeroMany: circleX = 4.5; return crow;
	default: return null;
	}
}
