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
}
