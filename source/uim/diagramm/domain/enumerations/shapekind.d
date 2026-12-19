/// Shape kinds offered in the palette.
module uim.diagramm.domain.enumerations.shapekind;

enum ShapeKind : string
{
	rectangle = "rectangle",
	rounded = "rounded",
	ellipse = "ellipse",
	diamond = "diamond",
	triangle = "triangle",
	hexagon = "hexagon",
	parallelogram = "parallelogram",
	terminator = "terminator",
	process = "process",
	document = "document",
	cylinder = "cylinder",
	cloud = "cloud",
	note = "note",
	actor = "actor",
	text = "text",
}

/// Palette group of a shape kind.
string shapeCategory(ShapeKind k) pure nothrow @safe
{
	switch (k)
	{
	case ShapeKind.terminator, ShapeKind.process, ShapeKind.diamond, ShapeKind.parallelogram,
			ShapeKind.document, ShapeKind.cylinder:
		return "flowchart";
	case ShapeKind.actor, ShapeKind.note:
		return "misc";
	default:
		return "basic";
	}
}
