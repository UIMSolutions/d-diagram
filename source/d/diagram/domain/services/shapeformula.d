/// Small formula language for plugin shapes. public/js/editor.js implements the
/// same grammar so that the browser and the server draw the same picture.
///
/// Expression: numbers (pixels), `w` and `h` (shape size), + - * / , parentheses,
/// `min(a,b)` and `max(a,b)`, e.g. `w-16`, `h/2`, `min(w,h)*0.3`.
///
/// Path: commands separated by blanks, each followed by its expressions:
///   M x y · L x y · H x · V y · C x1 y1 x2 y2 x y · Q x1 y1 x y · Z
///   E cx cy rx ry (full ellipse) · R x y w h r (rectangle, corner radius r)
/// Further argument groups repeat the command (after M: L), as in SVG.
module d.diagram.domain.services.shapeformula;

import std.math : isFinite;

import d.diagram.domain.exceptions;
import d.diagram.domain.services.shapepaths;

private enum Op : ubyte
{
	num,
	w,
	h,
	add,
	sub,
	mul,
	div,
	neg,
	min,
	max,
}

private struct Instr
{
	Op op;
	double v = 0;
}

/// Compiled expression (postfix).
struct Formula
{
	private Instr[] code;

	/// Value for a shape of size w × h; non-finite results become 0.
	double eval(double w, double h) const pure nothrow @safe
	{
		double[32] st;
		size_t sp;
		foreach (ref i; code)
		{
			final switch (i.op)
			{
			case Op.num: st[sp++] = i.v; break;
			case Op.w: st[sp++] = w; break;
			case Op.h: st[sp++] = h; break;
			case Op.neg: st[sp - 1] = -st[sp - 1]; break;
			case Op.add: sp--; st[sp - 1] += st[sp]; break;
			case Op.sub: sp--; st[sp - 1] -= st[sp]; break;
			case Op.mul: sp--; st[sp - 1] *= st[sp]; break;
			case Op.div: sp--; st[sp - 1] /= st[sp]; break;
			case Op.min: sp--; st[sp - 1] = st[sp] < st[sp - 1] ? st[sp] : st[sp - 1]; break;
			case Op.max: sp--; st[sp - 1] = st[sp] > st[sp - 1] ? st[sp] : st[sp - 1]; break;
			}
		}
		immutable r = sp ? st[0] : 0;
		return isFinite(r) ? r : 0;
	}
}

private struct Parser
{
@safe:
	string s;
	size_t i;
	Instr[] code;
	int depth;
	int stack, maxStack;

	noreturn fail()
	{
		throw new ValidationException("plugin", "error.pluginFormula", s);
	}

	void emit(Op op, double v = 0)
	{
		code ~= Instr(op, v);
		if (op <= Op.h)
			stack++;
		else if (op != Op.neg)
			stack--;
		if (stack > maxStack)
			maxStack = stack;
	}

	void skip()
	{
		while (i < s.length && (s[i] == ' ' || s[i] == '\t'))
			i++;
	}

	bool eat(char c)
	{
		skip();
		if (i < s.length && s[i] == c)
		{
			i++;
			return true;
		}
		return false;
	}

	void expr()
	{
		if (++depth > 24)
			fail();
		term();
		for (;;)
		{
			if (eat('+')) { term(); emit(Op.add); }
			else if (eat('-')) { term(); emit(Op.sub); }
			else break;
		}
		depth--;
	}

	void term()
	{
		factor();
		for (;;)
		{
			if (eat('*')) { factor(); emit(Op.mul); }
			else if (eat('/')) { factor(); emit(Op.div); }
			else break;
		}
	}

	void factor()
	{
		import std.conv : to;

		skip();
		if (i >= s.length)
			fail();
		if (eat('-'))
		{
			factor();
			emit(Op.neg);
			return;
		}
		if (eat('('))
		{
			expr();
			if (!eat(')'))
				fail();
			return;
		}
		immutable c = s[i];
		if ((c >= '0' && c <= '9') || c == '.')
		{
			immutable start = i;
			while (i < s.length && ((s[i] >= '0' && s[i] <= '9') || s[i] == '.'))
				i++;
			double v;
			try
				v = s[start .. i].to!double;
			catch (Exception)
				fail();
			emit(Op.num, v);
			return;
		}
		immutable start = i;
		while (i < s.length && s[i] >= 'a' && s[i] <= 'z')
			i++;
		switch (s[start .. i])
		{
		case "w": emit(Op.w); return;
		case "h": emit(Op.h); return;
		case "min", "max":
			immutable op = s[start .. i] == "min" ? Op.min : Op.max;
			if (!eat('('))
				fail();
			expr();
			if (!eat(','))
				fail();
			expr();
			if (!eat(')'))
				fail();
			emit(op);
			return;
		default:
			fail();
		}
	}
}

/// Compiles an expression; throws ValidationException("plugin", "error.pluginFormula").
Formula parseFormula(string text) @safe
{
	if (!text.length || text.length > 200)
		throw new ValidationException("plugin", "error.pluginFormula", text);
	auto p = Parser(text);
	p.expr();
	p.skip();
	if (p.i != text.length || p.maxStack > 32)
		p.fail();
	return Formula(p.code);
}

/// Formula of a constant.
Formula constFormula(double v) pure nothrow @safe
{
	return Formula([Instr(Op.num, v)]);
}

private struct Cmd
{
	char c;
	Formula[] args;
}

/// Compiled path of a plugin shape.
struct ShapeFormulaPath
{
	private Cmd[] cmds;

	/// Segments in shape-local coordinates for a shape of size w × h.
	Seg[] eval(double w, double h) const @safe
	{
		PathBuilder b;
		double v(size_t k, const ref Cmd c) { return c.args[k].eval(w, h); }
		foreach (ref c; cmds)
		{
			switch (c.c)
			{
			case 'M': b.M(v(0, c), v(1, c)); break;
			case 'L': b.L(v(0, c), v(1, c)); break;
			case 'H': b.L(v(0, c), b.cur[1]); break;
			case 'V': b.L(b.cur[0], v(0, c)); break;
			case 'C': b.C(v(0, c), v(1, c), v(2, c), v(3, c), v(4, c), v(5, c)); break;
			case 'Q': b.Q(v(0, c), v(1, c), v(2, c), v(3, c)); break;
			case 'Z': b.Z(); break;
			case 'E': b.ellipse(v(0, c), v(1, c), v(2, c), v(3, c)); break;
			case 'R': b.rect(v(0, c), v(1, c), v(2, c), v(3, c), v(4, c)); break;
			default: assert(false);
			}
		}
		return b.segs;
	}
}

private size_t arity(char c) pure nothrow @safe
{
	switch (c)
	{
	case 'M', 'L': return 2;
	case 'H', 'V': return 1;
	case 'C': return 6;
	case 'Q', 'E': return 4;
	case 'R': return 5;
	case 'Z': return 0;
	default: return size_t.max;
	}
}

/// Splits at blanks outside parentheses.
private string[] tokens(string d) @safe
{
	string[] r;
	int depth;
	size_t start = size_t.max;
	foreach (i, ch; d)
	{
		immutable blank = (ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r') && depth == 0;
		if (ch == '(')
			depth++;
		else if (ch == ')')
			depth--;
		if (blank)
		{
			if (start != size_t.max)
				r ~= d[start .. i];
			start = size_t.max;
		}
		else if (start == size_t.max)
			start = i;
	}
	if (start != size_t.max)
		r ~= d[start .. $];
	return r;
}

/// Compiles a path; throws ValidationException("plugin", "error.pluginPath").
ShapeFormulaPath parseShapePath(string d) @safe
{
	if (!d.length || d.length > 4000)
		throw new ValidationException("plugin", "error.pluginPath", d.length > 60 ? d[0 .. 60] ~ "…" : d);
	auto toks = tokens(d);
	ShapeFormulaPath p;
	size_t i;
	bool started;
	void bad()
	{
		throw new ValidationException("plugin", "error.pluginPath", d.length > 60 ? d[0 .. 60] ~ "…" : d);
	}

	while (i < toks.length)
	{
		auto t = toks[i];
		if (t.length != 1 || arity(t[0]) == size_t.max)
			bad();
		char c = t[0];
		i++;
		if (!started && c != 'M' && c != 'E' && c != 'R')
			bad();
		started = true;
		immutable n = arity(c);
		bool first = true;
		do
		{
			Formula[] args;
			foreach (k; 0 .. n)
			{
				if (i >= toks.length || (toks[i].length == 1 && arity(toks[i][0]) != size_t.max))
					bad();
				try
					args ~= parseFormula(toks[i]);
				catch (ValidationException)
					bad();
				i++;
			}
			p.cmds ~= Cmd(!first && c == 'M' ? 'L' : c, args);
			first = false;
			if (p.cmds.length > 500)
				bad();
		}
		while (n > 0 && i < toks.length && !(toks[i].length == 1 && arity(toks[i][0]) != size_t.max));
	}
	if (!p.cmds.length)
		bad();
	return p;
}

unittest
{
	assert(parseFormula("w-16").eval(100, 50) == 84);
	assert(parseFormula("min(w,h)*0.5 + 2").eval(100, 50) == 27);
	assert(parseFormula("-(h/2)").eval(10, 8) == -4);
	assert(parseFormula("max(10, w / 0)").eval(10, 8) == 0); // infinity → 0
	assert(parseFormula("2*(w+h)").eval(1, 2) == 6);
	foreach (bad; ["", "w+", "x", "min(w)", "(w", "1..2", "w h"])
	{
		try
		{
			parseFormula(bad);
			assert(false, bad);
		}
		catch (ValidationException e)
			assert(e.key == "error.pluginFormula");
	}

	auto p = parseShapePath("M 0 0 L w 0 w h 0 h Z");
	auto segs = p.eval(100, 50);
	assert(segs.length == 5 && segs[2].pts[0] == [100.0, 50.0] && segs[4].kind == SegKind.close);
	auto e = parseShapePath("E w/2 h/2 min(w,h)/2 min(w,h)/2").eval(40, 40);
	assert(e.length == 6 && e[0].pts[0] == [0.0, 20.0]);
	auto r = parseShapePath("R 0 0 w h 10 M 0 26 H w").eval(100, 60);
	assert(r[$ - 1].pts[0] == [100.0, 26.0]);
	assert(segsToSvg(parseShapePath("M 0 0 L 10 0").eval(1, 1), 5, 5) == "M5 5L15 5");
	foreach (bad; ["L 0 0", "M 0", "M 0 0 X 1", "M 0 0 L 1 2 3", "M a b"])
	{
		try
		{
			parseShapePath(bad);
			assert(false, bad);
		}
		catch (ValidationException e)
			assert(e.key == "error.pluginPath");
	}
}
