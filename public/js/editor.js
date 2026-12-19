// Diagramm editor – a small draw.io-style SVG editor.
// Geometry mirrors source/uim/diagramm/domain/services/geometry.d so that the
// browser and the server-side SVG export draw the same picture.
(function () {
  "use strict";

  // ------------------------------------------------------------------ setup
  var data = JSON.parse(document.getElementById("diagram-data").textContent);
  var T = JSON.parse(document.getElementById("i18n-data").textContent);
  function t(k) { return T[k] || k; }

  var SVGNS = "http://www.w3.org/2000/svg";
  var svg = document.getElementById("canvas");
  var wrap = document.getElementById("canvasWrap");
  var textEditor = document.getElementById("textEditor");
  var statusEl = document.getElementById("saveStatus");
  var autosaveEl = document.getElementById("autosave");
  var snapEl = document.getElementById("snapToggle");

  var doc = normalizeDoc(data.document);
  var revision = data.revision;
  var selection = [];          // ids of selected shapes / edges
  var view = { x: 0, y: 0, zoom: 1 };
  var undoStack = [], redoStack = [];
  var lastChangeKey = null, lastChangeTime = 0;
  var dirty = false, saving = false, saveAgain = false, saveTimer = null;
  var clipboard = null;
  var mode = null;             // current pointer interaction
  var spaceDown = false;
  var editing = null;          // {id, kind: "shape"|"edge", original}
  var attachments = data.attachments || [];   // files attached to elements (not part of the undo history)
  var savedIds = elementIds(doc);             // element ids the server knows (attachments need a saved element)

  var SHAPES = [
    ["basic", ["rectangle", "rounded", "ellipse", "triangle", "hexagon", "cloud", "text"]],
    ["flowchart", ["terminator", "process", "diamond", "parallelogram", "document", "cylinder"]],
    ["misc", ["note", "actor"]]
  ];
  var DEFAULTS = {
    rectangle: [120, 60], rounded: [120, 60], ellipse: [120, 80], diamond: [120, 80], triangle: [100, 80],
    hexagon: [120, 70], parallelogram: [140, 60], terminator: [120, 50], process: [140, 60], document: [120, 70],
    cylinder: [80, 100], cloud: [140, 90], note: [120, 80], actor: [40, 70], text: [100, 30]
  };
  var DEFAULT_FILL = { note: "#fff9db", terminator: "#d3f9d8", diamond: "#fff3bf", cloud: "#e7f5ff", cylinder: "#f3f0ff" };

  // ------------------------------------------------------------ model utils
  function shapeDefaults() {
    return { id: "", kind: "rectangle", x: 0, y: 0, w: 120, h: 60, text: "", fill: "#ffffff", stroke: "#1f2937",
      strokeWidth: 1.5, dashed: false, textColor: "#1f2937", fontSize: 14, bold: false, italic: false, opacity: 1, link: "", type: "", notes: "" };
  }
  function edgeDefaults() {
    return { id: "", sourceId: "", targetId: "", label: "", routing: "orthogonal", startArrow: "none", endArrow: "arrow",
      stroke: "#1f2937", strokeWidth: 1.5, dashed: false, fontSize: 12, notes: "" };
  }
  function normalizeDoc(d) {
    d = d || {};
    var out = { shapes: [], edges: [], background: d.background || "#ffffff", grid: d.grid !== false, gridSize: d.gridSize || 10 };
    (d.shapes || []).forEach(function (s) { out.shapes.push(Object.assign(shapeDefaults(), s)); });
    var ids = {};
    out.shapes.forEach(function (s) { ids[s.id] = true; });
    (d.edges || []).forEach(function (e) {
      if (ids[e.sourceId] && ids[e.targetId]) out.edges.push(Object.assign(edgeDefaults(), e));
    });
    return out;
  }
  function elementIds(d) {
    var ids = {};
    d.shapes.forEach(function (s) { ids[s.id] = true; });
    d.edges.forEach(function (e) { ids[e.id] = true; });
    return ids;
  }
  function attachmentsOf(id) { return attachments.filter(function (a) { return a.elementId === id; }); }
  function newId(prefix) {
    var id;
    do { id = (prefix || "x") + Math.random().toString(36).slice(2, 10); } while (findShape(id) || findEdge(id));
    return id;
  }
  function findShape(id) { for (var i = 0; i < doc.shapes.length; i++) if (doc.shapes[i].id === id) return doc.shapes[i]; return null; }
  function findEdge(id) { for (var i = 0; i < doc.edges.length; i++) if (doc.edges[i].id === id) return doc.edges[i]; return null; }
  function selectedShapes() { return selection.map(findShape).filter(Boolean); }
  function selectedEdges() { return selection.map(findEdge).filter(Boolean); }
  function isSelected(id) { return selection.indexOf(id) >= 0; }

  // ---------------------------------------------------------------- history
  function snapshot() { return JSON.stringify(doc); }
  /// Applies fn as one undoable change; `key` coalesces rapid edits of the same property.
  function change(fn, key) {
    var before = snapshot();
    fn();
    var after = snapshot();
    if (before === after) { render(); return; }
    var now = Date.now();
    if (!(key && key === lastChangeKey && now - lastChangeTime < 1200)) {
      undoStack.push(before);
      if (undoStack.length > 200) undoStack.shift();
    }
    lastChangeKey = key || null;
    lastChangeTime = now;
    redoStack = [];
    markDirty();
    render();
  }
  /// For drags: remember the state at the start, push it at the end if anything changed.
  function beginGesture() { return snapshot(); }
  function endGesture(before) {
    if (snapshot() !== before) {
      undoStack.push(before);
      redoStack = [];
      lastChangeKey = null;
      markDirty();
    }
  }
  function undo() {
    if (!undoStack.length) return;
    redoStack.push(snapshot());
    doc = JSON.parse(undoStack.pop());
    afterHistory();
  }
  function redo() {
    if (!redoStack.length) return;
    undoStack.push(snapshot());
    doc = JSON.parse(redoStack.pop());
    afterHistory();
  }
  function afterHistory() {
    selection = selection.filter(function (id) { return findShape(id) || findEdge(id); });
    lastChangeKey = null;
    markDirty();
    render();
  }

  // ------------------------------------------------ diagram type plugins
  // Formula and path language of plugin shapes; mirrors
  // source/d/diagram/domain/services/shapeformula.d.
  function compileFormula(text) {
    var i = 0, code = [];
    function fail() { throw new Error("formula: " + text); }
    function skip() { while (i < text.length && (text[i] === " " || text[i] === "\t")) i++; }
    function eat(c) { skip(); if (text[i] === c) { i++; return true; } return false; }
    function expr() {
      term();
      for (;;) { if (eat("+")) { term(); code.push("+"); } else if (eat("-")) { term(); code.push("-"); } else break; }
    }
    function term() {
      factor();
      for (;;) { if (eat("*")) { factor(); code.push("*"); } else if (eat("/")) { factor(); code.push("/"); } else break; }
    }
    function factor() {
      skip();
      if (i >= text.length) fail();
      if (eat("-")) { factor(); code.push("neg"); return; }
      if (eat("(")) { expr(); if (!eat(")")) fail(); return; }
      var m = /^[0-9.]+/.exec(text.slice(i));
      if (m) { var v = parseFloat(m[0]); if (isNaN(v)) fail(); code.push(v); i += m[0].length; return; }
      m = /^[a-z]+/.exec(text.slice(i));
      if (!m) fail();
      i += m[0].length;
      if (m[0] === "w" || m[0] === "h") { code.push(m[0]); return; }
      if (m[0] !== "min" && m[0] !== "max") fail();
      if (!eat("(")) fail();
      expr(); if (!eat(",")) fail(); expr(); if (!eat(")")) fail();
      code.push(m[0]);
    }
    text = String(text);
    expr(); skip();
    if (i !== text.length) fail();
    return function (w, h) {
      var st = [];
      for (var k = 0; k < code.length; k++) {
        var c = code[k], b;
        if (typeof c === "number") st.push(c);
        else if (c === "w") st.push(w);
        else if (c === "h") st.push(h);
        else if (c === "neg") st.push(-st.pop());
        else {
          b = st.pop();
          var a = st.pop();
          st.push(c === "+" ? a + b : c === "-" ? a - b : c === "*" ? a * b : c === "/" ? a / b : c === "min" ? Math.min(a, b) : Math.max(a, b));
        }
      }
      var r = st.length ? st[0] : 0;
      return isFinite(r) ? r : 0;
    };
  }
  var ARITY = { M: 2, L: 2, H: 1, V: 1, C: 6, Q: 4, Z: 0, E: 4, R: 5 };
  function pathTokens(d) {
    var out = [], depth = 0, cur = "";
    for (var i = 0; i < d.length; i++) {
      var ch = d[i];
      if (ch === "(") depth++;
      else if (ch === ")") depth--;
      if (/\s/.test(ch) && depth === 0) { if (cur) out.push(cur); cur = ""; }
      else cur += ch;
    }
    if (cur) out.push(cur);
    return out;
  }
  function isCmd(tok) { return tok.length === 1 && ARITY.hasOwnProperty(tok); }
  /// Compiles a plugin path to a function (x, y, w, h) → SVG path data.
  function compilePath(d) {
    var toks = pathTokens(String(d)), i = 0, cmds = [];
    while (i < toks.length) {
      var c = toks[i++], first = true;
      if (!isCmd(c)) throw new Error("path: " + d);
      do {
        var args = [];
        for (var k = 0; k < ARITY[c]; k++) {
          if (i >= toks.length || isCmd(toks[i])) throw new Error("path: " + d);
          args.push(compileFormula(toks[i++]));
        }
        cmds.push({ c: !first && c === "M" ? "L" : c, a: args });
        first = false;
      } while (ARITY[c] > 0 && i < toks.length && !isCmd(toks[i]));
    }
    return function (x, y, w, h) {
      var out = "", cx = 0, cy = 0;
      function P(px, py) { cx = px; cy = py; return n(x + px) + " " + n(y + py); }
      cmds.forEach(function (cmd) {
        var v = cmd.a.map(function (f) { return f(w, h); });
        switch (cmd.c) {
          case "M": out += "M" + P(v[0], v[1]); break;
          case "L": out += "L" + P(v[0], v[1]); break;
          case "H": out += "L" + P(v[0], cy); break;
          case "V": out += "L" + P(cx, v[0]); break;
          case "C": out += "C" + n(x + v[0]) + " " + n(y + v[1]) + " " + n(x + v[2]) + " " + n(y + v[3]) + " " + P(v[4], v[5]); break;
          case "Q": out += "Q" + n(x + v[0]) + " " + n(y + v[1]) + " " + P(v[2], v[3]); break;
          case "Z": out += "Z"; break;
          case "E":
            out += "M" + P(v[0] - v[2], v[1]) + "A" + n(v[2]) + " " + n(v[3]) + " 0 1 1 " + P(v[0] + v[2], v[1]) +
              "A" + n(v[2]) + " " + n(v[3]) + " 0 1 1 " + P(v[0] - v[2], v[1]) + "Z";
            break;
          case "R":
            var rx = v[0], ry = v[1], rw = v[2], rh = v[3], r = Math.max(0, Math.min(v[4], rw / 2, rh / 2));
            if (r <= 0) { out += "M" + P(rx, ry) + "L" + P(rx + rw, ry) + "L" + P(rx + rw, ry + rh) + "L" + P(rx, ry + rh) + "Z"; break; }
            var A = "A" + n(r) + " " + n(r) + " 0 0 1 ";
            out += "M" + P(rx + r, ry) + "L" + P(rx + rw - r, ry) + A + P(rx + rw, ry + r) + "L" + P(rx + rw, ry + rh - r) + A + P(rx + rw - r, ry + rh) +
              "L" + P(rx + r, ry + rh) + A + P(rx, ry + rh - r) + "L" + P(rx, ry + r) + A + P(rx + r, ry) + "Z";
            break;
        }
      });
      return out;
    };
  }
  var PLUGINS = data.plugins || [], PSHAPES = {}, PCONN = {};
  PLUGINS.forEach(function (p) {
    Object.keys(p.shapes || {}).forEach(function (type) {
      var def = p.shapes[type];
      try {
        def.cpaths = def.paths.map(function (pp) { return { fn: compilePath(pp.d), fill: pp.fill, dashed: !!pp.dashed }; });
        def.ctext = { x: compileFormula(def.text.x), y: compileFormula(def.text.y), w: compileFormula(def.text.w),
          h: compileFormula(def.text.h), align: def.text.align, valign: def.text.valign };
        def.type = type;
        PSHAPES[type] = def;
      } catch (e) { if (window.console) console.warn(e); }
    });
    Object.keys(p.connectors || {}).forEach(function (k) { PCONN[k] = p.connectors[k]; });
  });
  function shapeDef(s) { return s.type ? PSHAPES[s.type] || null : null; }

  // --------------------------------------------------------------- geometry
  function n(v) { return Math.round(v * 100) / 100; }
  function outlinePath(s) {
    var x = s.x, y = s.y, w = s.w, h = s.h, cx = x + w / 2, cy = y + h / 2, r, d;
    switch (s.kind) {
      case "rounded":
        r = Math.min(12, w / 4, h / 4);
        return "M" + n(x + r) + " " + n(y) + "H" + n(x + w - r) + "A" + n(r) + " " + n(r) + " 0 0 1 " + n(x + w) + " " + n(y + r) +
          "V" + n(y + h - r) + "A" + n(r) + " " + n(r) + " 0 0 1 " + n(x + w - r) + " " + n(y + h) + "H" + n(x + r) +
          "A" + n(r) + " " + n(r) + " 0 0 1 " + n(x) + " " + n(y + h - r) + "V" + n(y + r) + "A" + n(r) + " " + n(r) + " 0 0 1 " + n(x + r) + " " + n(y) + "Z";
      case "ellipse":
        return "M" + n(x) + " " + n(cy) + "A" + n(w / 2) + " " + n(h / 2) + " 0 1 1 " + n(x + w) + " " + n(cy) +
          "A" + n(w / 2) + " " + n(h / 2) + " 0 1 1 " + n(x) + " " + n(cy) + "Z";
      case "diamond":
        return "M" + n(cx) + " " + n(y) + "L" + n(x + w) + " " + n(cy) + "L" + n(cx) + " " + n(y + h) + "L" + n(x) + " " + n(cy) + "Z";
      case "triangle":
        return "M" + n(cx) + " " + n(y) + "L" + n(x + w) + " " + n(y + h) + "L" + n(x) + " " + n(y + h) + "Z";
      case "hexagon":
        d = w * 0.2;
        return "M" + n(x + d) + " " + n(y) + "L" + n(x + w - d) + " " + n(y) + "L" + n(x + w) + " " + n(cy) + "L" + n(x + w - d) + " " + n(y + h) +
          "L" + n(x + d) + " " + n(y + h) + "L" + n(x) + " " + n(cy) + "Z";
      case "parallelogram":
        d = w * 0.2;
        return "M" + n(x + d) + " " + n(y) + "L" + n(x + w) + " " + n(y) + "L" + n(x + w - d) + " " + n(y + h) + "L" + n(x) + " " + n(y + h) + "Z";
      case "terminator":
        r = Math.min(h / 2, w / 2);
        return "M" + n(x + r) + " " + n(y) + "H" + n(x + w - r) + "A" + n(r) + " " + n(r) + " 0 0 1 " + n(x + w - r) + " " + n(y + h) +
          "H" + n(x + r) + "A" + n(r) + " " + n(r) + " 0 0 1 " + n(x + r) + " " + n(y) + "Z";
      case "document":
        return "M" + n(x) + " " + n(y) + "H" + n(x + w) + "V" + n(y + h * 0.85) + "Q" + n(x + w * 0.75) + " " + n(y + h * 0.7) + " " +
          n(cx) + " " + n(y + h * 0.85) + "T" + n(x) + " " + n(y + h * 0.85) + "Z";
      case "cylinder":
        r = Math.min(h * 0.15, 20);
        return "M" + n(x) + " " + n(y + r) + "A" + n(w / 2) + " " + n(r) + " 0 0 1 " + n(x + w) + " " + n(y + r) + "V" + n(y + h - r) +
          "A" + n(w / 2) + " " + n(r) + " 0 0 1 " + n(x) + " " + n(y + h - r) + "Z";
      case "cloud":
        var u = [0.25, 0.85, 0.04, 0.85, 0.0, 0.55, 0.18, 0.5, 0.1, 0.22, 0.4, 0.1, 0.5, 0.25, 0.62, 0.02, 0.92, 0.12, 0.86, 0.42,
          1.04, 0.5, 1.0, 0.85, 0.78, 0.85];
        d = "M" + n(x + u[0] * w) + " " + n(y + u[1] * h);
        for (var i = 2; i + 5 < u.length; i += 6)
          d += "C" + n(x + u[i] * w) + " " + n(y + u[i + 1] * h) + " " + n(x + u[i + 2] * w) + " " + n(y + u[i + 3] * h) + " " +
            n(x + u[i + 4] * w) + " " + n(y + u[i + 5] * h);
        return d + "Z";
      case "note":
        r = Math.min(16, w / 4, h / 4);
        return "M" + n(x) + " " + n(y) + "H" + n(x + w - r) + "L" + n(x + w) + " " + n(y + r) + "V" + n(y + h) + "H" + n(x) + "Z";
      case "actor":
        r = Math.min(w, h) * 0.14;
        var hy = y + r + 1;
        return "M" + n(cx - r) + " " + n(hy) + "A" + n(r) + " " + n(r) + " 0 1 1 " + n(cx + r) + " " + n(hy) +
          "A" + n(r) + " " + n(r) + " 0 1 1 " + n(cx - r) + " " + n(hy) + "Z";
      default: // rectangle, process, text
        return "M" + n(x) + " " + n(y) + "H" + n(x + w) + "V" + n(y + h) + "H" + n(x) + "Z";
    }
  }
  function decorationPath(s) {
    var x = s.x, y = s.y, w = s.w, h = s.h, cx = x + w / 2, r;
    switch (s.kind) {
      case "process":
        return "M" + n(x + w * 0.1) + " " + n(y) + "V" + n(y + h) + "M" + n(x + w * 0.9) + " " + n(y) + "V" + n(y + h);
      case "cylinder":
        r = Math.min(h * 0.15, 20);
        return "M" + n(x) + " " + n(y + r) + "A" + n(w / 2) + " " + n(r) + " 0 0 0 " + n(x + w) + " " + n(y + r);
      case "note":
        r = Math.min(16, w / 4, h / 4);
        return "M" + n(x + w - r) + " " + n(y) + "V" + n(y + r) + "H" + n(x + w);
      case "actor":
        r = Math.min(w, h) * 0.14;
        var neck = y + 2 * r + 2, hip = y + h * 0.65;
        return "M" + n(cx) + " " + n(neck) + "V" + n(hip) + "M" + n(x + w * 0.15) + " " + n(neck + (hip - neck) * 0.3) + "H" + n(x + w * 0.85) +
          "M" + n(cx) + " " + n(hip) + "L" + n(x + w * 0.2) + " " + n(y + h) + "M" + n(cx) + " " + n(hip) + "L" + n(x + w * 0.8) + " " + n(y + h);
      default:
        return "";
    }
  }
  function anchorToward(s, px, py) {
    var cx = s.x + s.w / 2, cy = s.y + s.h / 2, dx = px - cx, dy = py - cy, a = s.w / 2, b = s.h / 2, tt;
    if (Math.abs(dx) < 1e-9 && Math.abs(dy) < 1e-9) return [cx, cy];
    if (s.kind === "ellipse" || s.kind === "cloud") tt = 1 / Math.sqrt(dx * dx / (a * a) + dy * dy / (b * b));
    else if (s.kind === "diamond") tt = 1 / (Math.abs(dx) / a + Math.abs(dy) / b);
    else tt = Math.min(Math.abs(dx) > 1e-9 ? a / Math.abs(dx) : Infinity, Math.abs(dy) > 1e-9 ? b / Math.abs(dy) : Infinity);
    return [cx + dx * tt, cy + dy * tt];
  }
  function edgePath(a, b, routing) {
    var acx = a.x + a.w / 2, acy = a.y + a.h / 2, bcx = b.x + b.w / 2, bcy = b.y + b.h / 2, p, q, dir;
    if (routing === "straight") {
      p = anchorToward(a, bcx, bcy); q = anchorToward(b, acx, acy);
      return "M" + n(p[0]) + " " + n(p[1]) + "L" + n(q[0]) + " " + n(q[1]);
    }
    var horizontal = Math.abs(bcx - acx) - (a.w + b.w) / 2 >= Math.abs(bcy - acy) - (a.h + b.h) / 2;
    if (horizontal) {
      dir = bcx >= acx ? 1 : -1;
      p = [acx + dir * a.w / 2, acy]; q = [bcx - dir * b.w / 2, bcy];
    } else {
      dir = bcy >= acy ? 1 : -1;
      p = [acx, acy + dir * a.h / 2]; q = [bcx, bcy - dir * b.h / 2];
    }
    if (routing === "curved") {
      var k = horizontal ? Math.abs(q[0] - p[0]) / 2 : Math.abs(q[1] - p[1]) / 2;
      var sx = horizontal ? (q[0] >= p[0] ? k : -k) : 0, sy = horizontal ? 0 : (q[1] >= p[1] ? k : -k);
      return "M" + n(p[0]) + " " + n(p[1]) + "C" + n(p[0] + sx) + " " + n(p[1] + sy) + " " + n(q[0] - sx) + " " + n(q[1] - sy) + " " + n(q[0]) + " " + n(q[1]);
    }
    if (horizontal) {
      var mx = (p[0] + q[0]) / 2;
      return "M" + n(p[0]) + " " + n(p[1]) + "H" + n(mx) + "V" + n(q[1]) + "H" + n(q[0]);
    }
    var my = (p[1] + q[1]) / 2;
    return "M" + n(p[0]) + " " + n(p[1]) + "V" + n(my) + "H" + n(q[0]) + "V" + n(q[1]);
  }
  function labelPoint(a, b) { return [(a.x + a.w / 2 + b.x + b.w / 2) / 2, (a.y + a.h / 2 + b.y + b.h / 2) / 2]; }
  function contains(s, x, y) { return x >= s.x && x <= s.x + s.w && y >= s.y && y <= s.y + s.h; }
  /// Text area (same as shaperegistry.shapeTextBox).
  function textBox(s) {
    var def = shapeDef(s);
    if (def) {
      var t = def.ctext;
      return { x: s.x + t.x(s.w, s.h), y: s.y + t.y(s.w, s.h), w: t.w(s.w, s.h), h: t.h(s.w, s.h), align: t.align, valign: t.valign };
    }
    if (s.kind === "actor") {
      var tw = Math.max(s.w * 3, 120);
      return { x: s.x + s.w / 2 - tw / 2, y: s.y + s.h + s.fontSize * 0.4 - 4, w: tw, h: Math.max(s.fontSize * 2.4, 30), align: "center", valign: "top" };
    }
    return { x: s.x, y: s.y, w: s.w, h: s.h, align: "center", valign: "middle" };
  }
  function boxInside(t, s) { return t.x >= s.x - 0.5 && t.y >= s.y - 0.5 && t.x + t.w <= s.x + s.w + 0.5 && t.y + t.h <= s.y + s.h + 0.5; }
  /// Shape bounds including text outside of it.
  function extent(s) {
    var b = [s.x, s.y, s.x + s.w, s.y + s.h];
    if (!s.text) return b;
    if (s.kind === "actor" && !shapeDef(s)) { b[3] = Math.max(b[3], s.y + s.h + s.fontSize * 2); return b; }
    var t = textBox(s);
    if (boxInside(t, s)) return b;
    return [Math.min(b[0], t.x), Math.min(b[1], t.y), Math.max(b[2], t.x + t.w), Math.max(b[3], t.y + t.h)];
  }

  /// Greedy word wrap with an average glyph width (same heuristic as the server).
  function wrapLines(text, maxWidth, fontSize) {
    var cw = fontSize * 0.56, maxChars = Math.max(1, Math.floor(maxWidth / cw)), out = [];
    String(text).split("\n").forEach(function (para) {
      var words = para.split(" "), line = "";
      words.forEach(function (w) {
        while (w.length > maxChars) {
          if (line) { out.push(line); line = ""; }
          out.push(w.slice(0, maxChars)); w = w.slice(maxChars);
        }
        if (!line) line = w;
        else if ((line + " " + w).length <= maxChars) line += " " + w;
        else { out.push(line); line = w; }
      });
      out.push(line);
    });
    return out;
  }

  // ------------------------------------------------------------ SVG markup
  function esc(s) {
    return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&#39;");
  }
  function markerId(kind, color, start) { return "m-" + kind + "-" + color.replace("#", "") + "-" + (start ? "s" : "e"); }
  /// Crow's foot markers (same as edgerouting.erMarkerPath).
  var ER = { erOne: ["M14 0V12", 0], erMandOne: ["M10 0V12M15 0V12", 0], erMany: ["M9 6L20 0M9 6L20 12M9 6H20", 0],
    erOneMany: ["M5 0V12M9 6L20 0M9 6L20 12M9 6H20", 0], erZeroOne: ["M14 0V12", 5], erZeroMany: ["M9 6L20 0M9 6L20 12M9 6H20", 4.5] };
  function markerDef(kind, color, start) {
    var shape, er = ER[kind];
    if (er) {
      shape = '<path d="' + er[0] + '" fill="none" stroke="' + color + '" stroke-width="1.3"/>' +
        (er[1] ? '<circle cx="' + er[1] + '" cy="6" r="3.5" fill="#ffffff" stroke="' + color + '" stroke-width="1.3"/>' : "");
      return '<marker id="' + markerId(kind, color, start) + '" viewBox="0 0 20 12" refX="20" refY="6" markerWidth="20" markerHeight="12" orient="' +
        (start ? "auto-start-reverse" : "auto") + '" markerUnits="userSpaceOnUse">' + shape + "</marker>";
    }
    switch (kind) {
      case "arrow": shape = '<path d="M0 0L10 5L0 10Z" fill="' + color + '"/>'; break;
      case "open": shape = '<path d="M0 0L10 5L0 10" fill="none" stroke="' + color + '" stroke-width="1.5"/>'; break;
      case "diamond": shape = '<path d="M0 5L5 0L10 5L5 10Z" fill="' + color + '"/>'; break;
      case "circle": shape = '<circle cx="5" cy="5" r="4" fill="#ffffff" stroke="' + color + '" stroke-width="1.5"/>'; break;
      case "dot": shape = '<circle cx="5" cy="5" r="3.5" fill="' + color + '"/>'; break;
      case "triangle": shape = '<path d="M1 1L10 5L1 9Z" fill="#ffffff" stroke="' + color + '" stroke-width="1.2"/>'; break;
      case "diamondOpen": shape = '<path d="M0.5 5L5 1L9.5 5L5 9Z" fill="#ffffff" stroke="' + color + '" stroke-width="1.2"/>'; break;
      default: return "";
    }
    return '<marker id="' + markerId(kind, color, start) + '" viewBox="0 0 10 10" refX="' + (kind === "circle" || kind === "dot" ? 5 : kind === "diamondOpen" ? 9.5 : 9) +
      '" refY="5" markerWidth="9" markerHeight="9" orient="' + (start ? "auto-start-reverse" : "auto") + '" markerUnits="userSpaceOnUse">' + shape + "</marker>";
  }
  function markersMarkup(edges) {
    var seen = {}, out = "";
    edges.forEach(function (e) {
      var c = e.stroke === "none" ? "#000000" : e.stroke;
      [[e.startArrow, true], [e.endArrow, false]].forEach(function (p) {
        if (p[0] === "none") return;
        var id = markerId(p[0], c, p[1]);
        if (!seen[id]) { seen[id] = true; out += markerDef(p[0], c, p[1]); }
      });
    });
    return out;
  }
  function textMarkup(text, cx, cy, fontSize, color, bold, italic, maxWidth, anchor) {
    if (!text) return "";
    var lines = maxWidth ? wrapLines(text, maxWidth, fontSize) : String(text).split("\n");
    var lh = fontSize * 1.2, top = cy - (lines.length - 1) * lh / 2;
    var s = '<text x="' + n(cx) + '" y="' + n(top) + '" font-family="Inter, Segoe UI, Helvetica, Arial, sans-serif" font-size="' + fontSize +
      '" fill="' + color + '" text-anchor="' + (anchor || "middle") + '" dominant-baseline="central"' + (bold ? ' font-weight="bold"' : "") +
      (italic ? ' font-style="italic"' : "") + ' pointer-events="none">';
    lines.forEach(function (l, i) { s += '<tspan x="' + n(cx) + '" dy="' + (i === 0 ? 0 : n(lh)) + '">' + esc(l) + "</tspan>"; });
    return s + "</text>";
  }
  /// Text of a shape in its text area (same as svgrenderer.shapeText).
  function shapeTextMarkup(s) {
    if (!s.text) return "";
    var t = textBox(s), wrapW = Math.max(t.w - 10, 10);
    var lines = wrapLines(s.text, wrapW, s.fontSize), block = lines.length * s.fontSize * 1.2;
    var cy = t.valign === "top" ? t.y + 4 + block / 2 : t.valign === "bottom" ? t.y + t.h - 4 - block / 2 : t.y + t.h / 2;
    var x = t.align === "left" ? t.x + 5 : t.align === "right" ? t.x + t.w - 5 : t.x + t.w / 2;
    var anchor = t.align === "left" ? "start" : t.align === "right" ? "end" : "middle";
    return textMarkup(s.text, x, cy, s.fontSize, s.textColor, s.bold, s.italic, wrapW, anchor);
  }
  function pluginPathsMarkup(def, s, x, y, w, h, strokeWidth) {
    var out = "", sc = s.stroke === "none" ? "#000000" : s.stroke;
    def.cpaths.forEach(function (p) {
      var fill = p.fill === "none" ? "none" : p.fill === "stroke" ? sc : s.fill;
      out += '<path d="' + p.fn(x, y, w, h) + '" fill="' + fill + '" stroke="' + s.stroke + '" stroke-width="' + strokeWidth + '"' +
        (s.dashed || p.dashed ? ' stroke-dasharray="6 4"' : "") + "/>";
    });
    return out;
  }
  function shapeMarkup(s, interactive) {
    var out = '<g' + (interactive ? ' class="shape" data-id="' + esc(s.id) + '"' : "") + ' opacity="' + s.opacity + '">';
    if (interactive) out += '<rect class="shape-hit" x="' + n(s.x) + '" y="' + n(s.y) + '" width="' + n(s.w) + '" height="' + n(s.h) + '"/>';
    var def = shapeDef(s);
    if (def) out += pluginPathsMarkup(def, s, s.x, s.y, s.w, s.h, s.strokeWidth);
    else {
      if (s.kind !== "text")
        out += '<path d="' + outlinePath(s) + '" fill="' + s.fill + '" stroke="' + s.stroke + '" stroke-width="' + s.strokeWidth + '"' +
          (s.dashed ? ' stroke-dasharray="6 4"' : "") + "/>";
      var deco = decorationPath(s);
      if (deco) out += '<path d="' + deco + '" fill="none" stroke="' + s.stroke + '" stroke-width="' + s.strokeWidth + '"/>';
    }
    if (!(editing && editing.id === s.id)) out += shapeTextMarkup(s);
    if (interactive) out += badgesMarkup(s.id, s.notes, s.x + s.w - 12, s.y - 13);
    return out + "</g>";
  }
  /// Small markers (editor only) for elements with notes or attachments, right-aligned at (x, y).
  function badgesMarkup(id, notes, x, y) {
    var icons = [];
    if (notes) icons.push(["\ueb6e", t("ed.notes")]);
    var n = attachmentsOf(id).length;
    if (n) icons.push(["\ueb02", t("ed.attachments") + ": " + n]);
    var out = "";
    icons.forEach(function (ic, i) {
      var cx = x - i * 20, cy = y;
      out += '<g class="el-badges"><title>' + esc(ic[1]) + "</title>" +
        '<circle class="el-badge-bg" cx="' + n2(cx) + '" cy="' + n2(cy) + '" r="9"/>' +
        '<text class="el-badge" x="' + n2(cx) + '" y="' + n2(cy + 4.5) + '" text-anchor="middle">' + ic[0] + "</text></g>";
    });
    return out;
  }
  function n2(v) { return Math.round(v * 100) / 100; }
  function edgeMarkup(e, interactive, bg) {
    var a = findShape(e.sourceId), b = findShape(e.targetId);
    if (!a || !b) return "";
    var c = e.stroke === "none" ? "#000000" : e.stroke, d = edgePath(a, b, e.routing);
    var sel = interactive && isSelected(e.id);
    var out = '<g' + (interactive ? ' class="edge" data-id="' + esc(e.id) + '"' : "") + ">";
    out += '<path d="' + d + '" fill="none" stroke="' + (sel ? "#206bc4" : c) + '" stroke-width="' + (sel ? e.strokeWidth + 1 : e.strokeWidth) + '"' +
      (e.dashed ? ' stroke-dasharray="6 4"' : "") +
      (e.startArrow !== "none" ? ' marker-start="url(#' + markerId(e.startArrow, c, true) + ')"' : "") +
      (e.endArrow !== "none" ? ' marker-end="url(#' + markerId(e.endArrow, c, false) + ')"' : "") + "/>";
    if (interactive) out += '<path class="edge-hit" d="' + d + '"/>';
    if (e.label && !(editing && editing.id === e.id)) {
      var p = labelPoint(a, b), lw = e.label.length * e.fontSize * 0.6 + 8;
      out += '<rect x="' + n(p[0] - lw / 2) + '" y="' + n(p[1] - e.fontSize * 0.75) + '" width="' + n(lw) + '" height="' + n(e.fontSize * 1.5) +
        '" fill="' + (bg === "none" ? "#ffffff" : bg) + '" opacity="0.9"' + (interactive ? ' class="edge-label"' : "") + "/>";
      out += textMarkup(e.label, p[0], p[1], e.fontSize, c, false, false, 0);
    }
    if (interactive && (e.notes || attachmentsOf(e.id).length)) {
      var bp = labelPoint(a, b);
      out += badgesMarkup(e.id, e.notes, bp[0] + 10, bp[1] - (e.label ? e.fontSize + 6 : 12));
    }
    return out + "</g>";
  }

  /// Standalone SVG of the whole diagram (export).
  function exportSvgString() {
    var b = bounds(doc.shapes), pad = 20;
    if (!doc.shapes.length) b = [0, 0, 200, 100];
    var vx = b[0] - pad, vy = b[1] - pad, vw = b[2] - b[0] + 2 * pad, vh = b[3] - b[1] + 2 * pad;
    var savedEditing = editing; editing = null;
    var s = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="' + n(vx) + " " + n(vy) + " " + n(vw) + " " + n(vh) + '" width="' + n(vw) + '" height="' + n(vh) + '">';
    s += "<title>" + esc(data.name) + "</title><defs>" + markersMarkup(doc.edges) + "</defs>";
    if (doc.background !== "none") s += '<rect x="' + n(vx) + '" y="' + n(vy) + '" width="' + n(vw) + '" height="' + n(vh) + '" fill="' + doc.background + '"/>';
    doc.edges.forEach(function (e) { s += edgeMarkup(e, false, doc.background); });
    doc.shapes.forEach(function (sh) { s += shapeMarkup(sh, false); });
    editing = savedEditing;
    return s + "</svg>";
  }
  function bounds(shapes) {
    if (!shapes.length) return [0, 0, 0, 0];
    var b = [Infinity, Infinity, -Infinity, -Infinity];
    shapes.forEach(function (s) {
      var e = extent(s);
      b[0] = Math.min(b[0], e[0]); b[1] = Math.min(b[1], e[1]); b[2] = Math.max(b[2], e[2]); b[3] = Math.max(b[3], e[3]);
    });
    return b;
  }

  // ------------------------------------------------------------- rendering
  svg.innerHTML =
    '<defs><pattern id="gridPattern" patternUnits="userSpaceOnUse" width="10" height="10">' +
    '<path d="M10 0H0V10" fill="none" stroke="#dee2e6" stroke-width="0.6"/></pattern>' +
    '<pattern id="gridPatternMajor" patternUnits="userSpaceOnUse" width="50" height="50">' +
    '<rect width="50" height="50" fill="url(#gridPattern)"/><path d="M50 0H0V50" fill="none" stroke="#ced4da" stroke-width="0.8"/></pattern>' +
    '<g id="markerDefs"></g></defs>' +
    '<g id="viewport"><rect id="paper" x="-50000" y="-50000" width="100000" height="100000"/>' +
    '<rect id="gridRect" x="-50000" y="-50000" width="100000" height="100000" fill="url(#gridPatternMajor)" pointer-events="none"/>' +
    '<g id="edgeLayer"></g><g id="shapeLayer"></g><g id="overlay"></g></g>';
  var viewport = document.getElementById("viewport");
  var paper = document.getElementById("paper");
  var gridRect = document.getElementById("gridRect");
  var edgeLayer = document.getElementById("edgeLayer");
  var shapeLayer = document.getElementById("shapeLayer");
  var overlay = document.getElementById("overlay");
  var markerDefs = document.getElementById("markerDefs");

  function applyView() {
    viewport.setAttribute("transform", "matrix(" + view.zoom + ",0,0," + view.zoom + "," + (-view.x * view.zoom) + "," + (-view.y * view.zoom) + ")");
    document.getElementById("zoomLabel").textContent = Math.round(view.zoom * 100) + " %";
    renderOverlay();
  }

  function render() {
    paper.setAttribute("fill", doc.background === "none" ? "#ffffff" : doc.background);
    gridRect.style.display = doc.grid ? "" : "none";
    document.getElementById("gridBtn").classList.toggle("active", !!doc.grid);
    markerDefs.innerHTML = markersMarkup(doc.edges);
    var e = "";
    doc.edges.forEach(function (x) { e += edgeMarkup(x, true, doc.background); });
    edgeLayer.innerHTML = e;
    var s = "";
    doc.shapes.forEach(function (x) { s += shapeMarkup(x, true); });
    shapeLayer.innerHTML = s;
    renderOverlay();
    updateFormatPanel();
    updateToolbar();
  }

  function renderOverlay() {
    var z = view.zoom, out = "";
    var shapes = selectedShapes();
    shapes.forEach(function (s) {
      out += '<rect class="sel-box" x="' + n(s.x - 3 / z) + '" y="' + n(s.y - 3 / z) + '" width="' + n(s.w + 6 / z) + '" height="' + n(s.h + 6 / z) + '" stroke-width="' + n(1 / z) + '"/>';
    });
    if (shapes.length === 1 && selection.length === 1 && !editing) {
      var s = shapes[0], hs = 8 / z, cx = s.x + s.w / 2, cy = s.y + s.h / 2;
      var hp = { nw: [s.x, s.y], n: [cx, s.y], ne: [s.x + s.w, s.y], e: [s.x + s.w, cy], se: [s.x + s.w, s.y + s.h], s: [cx, s.y + s.h], sw: [s.x, s.y + s.h], w: [s.x, cy] };
      Object.keys(hp).forEach(function (k) {
        out += '<rect class="handle handle-' + k + '" data-handle="' + k + '" x="' + n(hp[k][0] - hs / 2) + '" y="' + n(hp[k][1] - hs / 2) +
          '" width="' + n(hs) + '" height="' + n(hs) + '" stroke-width="' + n(1.2 / z) + '"/>';
      });
      var off = 22 / z, a = 7 / z;
      var arrows = {
        n: [cx, s.y - off, "M" + n(cx) + " " + n(s.y - off - a) + "L" + n(cx + a) + " " + n(s.y - off + a * 0.6) + "L" + n(cx - a) + " " + n(s.y - off + a * 0.6) + "Z"],
        s: [cx, s.y + s.h + off, "M" + n(cx) + " " + n(s.y + s.h + off + a) + "L" + n(cx + a) + " " + n(s.y + s.h + off - a * 0.6) + "L" + n(cx - a) + " " + n(s.y + s.h + off - a * 0.6) + "Z"],
        e: [s.x + s.w + off, cy, "M" + n(s.x + s.w + off + a) + " " + n(cy) + "L" + n(s.x + s.w + off - a * 0.6) + " " + n(cy - a) + "L" + n(s.x + s.w + off - a * 0.6) + " " + n(cy + a) + "Z"],
        w: [s.x - off, cy, "M" + n(s.x - off - a) + " " + n(cy) + "L" + n(s.x - off + a * 0.6) + " " + n(cy - a) + "L" + n(s.x - off + a * 0.6) + " " + n(cy + a) + "Z"]
      };
      Object.keys(arrows).forEach(function (k) {
        out += '<path class="connect-arrow" data-connect="' + k + '" d="' + arrows[k][2] + '"/>';
      });
    }
    if (mode && mode.type === "rubber" && mode.rect) {
      var r = mode.rect;
      out += '<rect class="rubber" x="' + n(r[0]) + '" y="' + n(r[1]) + '" width="' + n(r[2]) + '" height="' + n(r[3]) + '" stroke-width="' + n(1 / z) + '"/>';
    }
    if (mode && mode.type === "connect" && mode.moved) {
      var src = findShape(mode.sourceId);
      if (mode.target) {
        var tg = findShape(mode.target);
        out += '<rect class="drop-target" x="' + n(tg.x - 4 / z) + '" y="' + n(tg.y - 4 / z) + '" width="' + n(tg.w + 8 / z) + '" height="' + n(tg.h + 8 / z) + '" stroke-width="' + n(3 / z) + '"/>';
      }
      var p = anchorToward(src, mode.cur[0], mode.cur[1]);
      out += '<path class="ghost-edge" d="M' + n(p[0]) + " " + n(p[1]) + "L" + n(mode.cur[0]) + " " + n(mode.cur[1]) + '" stroke-width="' + n(1.5 / z) + '"/>';
    }
    overlay.innerHTML = out;
  }

  function updateToolbar() {
    setDisabled("undo", !undoStack.length);
    setDisabled("redo", !redoStack.length);
    setDisabled("delete", !selection.length);
    setDisabled("duplicate", !selectedShapes().length);
    setDisabled("toFront", !selectedShapes().length);
    setDisabled("toBack", !selectedShapes().length);
  }
  function setDisabled(cmd, v) {
    document.querySelectorAll('[data-cmd="' + cmd + '"]').forEach(function (b) { b.disabled = v; });
  }

  // ----------------------------------------------------------- coordinates
  function toWorld(ev) {
    var r = svg.getBoundingClientRect();
    return [(ev.clientX - r.left) / view.zoom + view.x, (ev.clientY - r.top) / view.zoom + view.y];
  }
  function snap(v) {
    if (!snapEl.checked) return Math.round(v);
    var g = doc.gridSize || 10;
    return Math.round(v / g) * g;
  }
  function shapeAt(x, y, exclude) {
    for (var i = doc.shapes.length - 1; i >= 0; i--) {
      var s = doc.shapes[i];
      if (s.id !== exclude && contains(s, x, y)) return s;
    }
    return null;
  }
  function zoomAt(factor, sx, sy) {
    var nz = Math.min(4, Math.max(0.1, view.zoom * factor));
    var wx = sx / view.zoom + view.x, wy = sy / view.zoom + view.y;
    view.zoom = nz;
    view.x = wx - sx / nz;
    view.y = wy - sy / nz;
    applyView();
  }
  function zoomCenter(factor) {
    var r = svg.getBoundingClientRect();
    zoomAt(factor, r.width / 2, r.height / 2);
  }
  function zoomFit() {
    var r = svg.getBoundingClientRect();
    if (!doc.shapes.length) { view = { x: -40, y: -40, zoom: 1 }; applyView(); return; }
    var b = bounds(doc.shapes), pad = 40;
    var z = Math.min((r.width - 2 * pad) / Math.max(b[2] - b[0], 1), (r.height - 2 * pad) / Math.max(b[3] - b[1], 1), 2);
    z = Math.max(0.1, z);
    view.zoom = z;
    view.x = b[0] - (r.width / z - (b[2] - b[0])) / 2;
    view.y = b[1] - (r.height / z - (b[3] - b[1])) / 2;
    applyView();
  }
  function viewCenter() {
    var r = svg.getBoundingClientRect();
    return [view.x + r.width / 2 / view.zoom, view.y + r.height / 2 / view.zoom];
  }

  // ------------------------------------------------------------ operations
  /// Size of a new shape of a built-in kind or plugin type.
  function defaultSize(kind) {
    var def = PSHAPES[kind];
    return def ? [def.w, def.h] : DEFAULTS[kind] || [120, 60];
  }
  /// Adds a shape; `kind` is a built-in kind or a plugin shape type ("uml.class").
  function addShape(kind, cx, cy) {
    var def = PSHAPES[kind], size = defaultSize(kind);
    var s = Object.assign(shapeDefaults(), { id: newId("s"), kind: def ? def.base : kind, w: size[0], h: size[1] });
    if (def) {
      s.type = kind;
      ["fill", "stroke", "strokeWidth", "dashed", "textColor", "fontSize", "bold", "italic", "opacity"].forEach(function (k) {
        if (def.style[k] !== undefined) s[k] = def.style[k];
      });
      s.text = def.label || "";
    }
    s.x = snap(cx - s.w / 2);
    s.y = snap(cy - s.h / 2);
    if (!def && DEFAULT_FILL[kind]) s.fill = DEFAULT_FILL[kind];
    if (kind === "text") { s.fill = "none"; s.stroke = "none"; s.text = t("ed.newText"); }
    change(function () { doc.shapes.push(s); selection = [s.id]; });
    return s;
  }
  function deleteSelection() {
    if (!selection.length) return;
    change(function () {
      var del = {};
      selection.forEach(function (id) { del[id] = true; });
      doc.shapes = doc.shapes.filter(function (s) { return !del[s.id]; });
      doc.edges = doc.edges.filter(function (e) { return !del[e.id] && !del[e.sourceId] && !del[e.targetId]; });
      selection = [];
    });
  }
  function copySelection() {
    var shapes = selectedShapes();
    if (!shapes.length) return null;
    var ids = {};
    shapes.forEach(function (s) { ids[s.id] = true; });
    var edges = doc.edges.filter(function (e) { return ids[e.sourceId] && ids[e.targetId]; });
    clipboard = JSON.parse(JSON.stringify({ shapes: shapes, edges: edges }));
    try { localStorage.setItem("diagramm.clipboard", JSON.stringify(clipboard)); } catch (e) { /* ignore */ }
    return clipboard;
  }
  function paste(src, offset) {
    if (!src) {
      try { src = JSON.parse(localStorage.getItem("diagramm.clipboard") || "null"); } catch (e) { src = null; }
      src = src || clipboard;
    }
    if (!src || !src.shapes || !src.shapes.length) return;
    change(function () {
      var map = {};
      selection = [];
      src.shapes.forEach(function (s) {
        var c = Object.assign(shapeDefaults(), JSON.parse(JSON.stringify(s)));
        map[s.id] = c.id = newId("s");
        c.x += offset; c.y += offset;
        doc.shapes.push(c);
        selection.push(c.id);
      });
      (src.edges || []).forEach(function (e) {
        if (!map[e.sourceId] || !map[e.targetId]) return;
        var c = Object.assign(edgeDefaults(), JSON.parse(JSON.stringify(e)));
        c.id = newId("e"); c.sourceId = map[e.sourceId]; c.targetId = map[e.targetId];
        doc.edges.push(c);
      });
    });
    // shift the clipboard so repeated pastes cascade
    if (clipboard === src || !clipboard) clipboard = src;
    src.shapes.forEach(function (s) { s.x += offset; s.y += offset; });
    try { localStorage.setItem("diagramm.clipboard", JSON.stringify(src)); } catch (e) { /* ignore */ }
  }
  function duplicateSelection() {
    var c = copySelection();
    if (c) paste(JSON.parse(JSON.stringify(c)), 20);
  }
  function reorder(front) {
    var shapes = selectedShapes();
    if (!shapes.length) return;
    change(function () {
      var sel = {};
      shapes.forEach(function (s) { sel[s.id] = true; });
      var rest = doc.shapes.filter(function (s) { return !sel[s.id]; });
      var moved = doc.shapes.filter(function (s) { return sel[s.id]; });
      doc.shapes = front ? rest.concat(moved) : moved.concat(rest);
    });
  }
  var connectorPreset = null; // key of a plugin connector style for new connectors
  function applyPreset(e, key) {
    var c = PCONN[key];
    if (!c) return;
    e.routing = c.routing; e.startArrow = c.startArrow; e.endArrow = c.endArrow; e.dashed = !!c.dashed; e.strokeWidth = c.strokeWidth;
    if (c.label && !e.label) e.label = c.label;
  }
  function connect(sourceId, targetId) {
    if (sourceId === targetId) return;
    var e = Object.assign(edgeDefaults(), { id: newId("e"), sourceId: sourceId, targetId: targetId });
    if (connectorPreset) applyPreset(e, connectorPreset);
    doc.edges.push(e);
    return e;
  }
  /// Adds a copy of `s` next to it in direction `dir` and connects it.
  function cloneConnected(s, dir) {
    var gap = 60, c = Object.assign({}, s, { id: newId("s"), text: "" });
    if (dir === "e") c.x = s.x + s.w + gap;
    if (dir === "w") c.x = s.x - s.w - gap;
    if (dir === "s") c.y = s.y + s.h + gap;
    if (dir === "n") c.y = s.y - s.h - gap;
    change(function () {
      doc.shapes.push(c);
      connect(s.id, c.id);
      selection = [c.id];
    });
  }
  function nudge(dx, dy) {
    var shapes = selectedShapes();
    if (!shapes.length) return;
    change(function () { shapes.forEach(function (s) { s.x += dx; s.y += dy; }); }, "nudge");
  }

  // ---------------------------------------------------------- text editing
  function startEditing(id) {
    var s = findShape(id), e = s ? null : findEdge(id);
    if (!s && !e) return;
    var r = svg.getBoundingClientRect(), wr = wrap.getBoundingClientRect(), z = view.zoom, box, fs, value;
    var valign = "middle";
    textEditor.style.textAlign = "center";
    if (s) {
      var tb = textBox(s);
      box = [tb.x, tb.y, tb.w, tb.h];
      valign = tb.valign;
      textEditor.style.textAlign = tb.align;
      fs = s.fontSize; value = s.text;
      textEditor.style.color = s.textColor === "none" ? "#000" : s.textColor;
      textEditor.style.fontWeight = s.bold ? "bold" : "normal";
      textEditor.style.fontStyle = s.italic ? "italic" : "normal";
    } else {
      var a = findShape(e.sourceId), b = findShape(e.targetId), p = labelPoint(a, b);
      box = [p[0] - 80, p[1] - e.fontSize, 160, e.fontSize * 2.2];
      fs = e.fontSize; value = e.label;
      textEditor.style.color = e.stroke; textEditor.style.fontWeight = "normal"; textEditor.style.fontStyle = "normal";
    }
    editing = { id: id, kind: s ? "shape" : "edge", original: value };
    textEditor.hidden = false;
    textEditor.value = value;
    textEditor.style.left = (r.left - wr.left + (box[0] - view.x) * z) + "px";
    textEditor.style.top = (r.top - wr.top + (box[1] - view.y) * z) + "px";
    textEditor.style.width = Math.max(box[2] * z, 60) + "px";
    textEditor.style.height = Math.max(box[3] * z, fs * z * 1.6) + "px";
    textEditor.style.fontSize = (fs * z) + "px";
    var free = Math.max(0, box[3] * z - fs * z * 1.2 * Math.max(1, value.split("\n").length));
    textEditor.style.paddingTop = (valign === "top" ? Math.min(free, 4 * z) : valign === "bottom" ? free : free / 2) + "px";
    render();
    textEditor.focus();
    textEditor.select();
  }
  function stopEditing(commit) {
    if (!editing) return;
    var ed = editing, value = textEditor.value;
    editing = null;
    textEditor.hidden = true;
    if (commit && value !== ed.original) {
      change(function () {
        if (ed.kind === "shape") { var s = findShape(ed.id); if (s) s.text = value; }
        else { var e = findEdge(ed.id); if (e) e.label = value; }
      });
    } else render();
    wrap.focus();
  }
  textEditor.addEventListener("keydown", function (ev) {
    ev.stopPropagation();
    if (ev.key === "Escape") { ev.preventDefault(); stopEditing(false); }
    else if (ev.key === "Enter" && !ev.shiftKey) { ev.preventDefault(); stopEditing(true); }
  });
  textEditor.addEventListener("blur", function () { stopEditing(true); });

  // ------------------------------------------------------------- pointer
  svg.addEventListener("pointerdown", function (ev) {
    if (editing) stopEditing(true);
    wrap.focus();
    var w = toWorld(ev), target = ev.target;
    if (ev.button === 1 || (ev.button === 0 && spaceDown)) {
      mode = { type: "pan", sx: ev.clientX, sy: ev.clientY, vx: view.x, vy: view.y };
      wrap.classList.add("panning");
      svg.setPointerCapture(ev.pointerId);
      ev.preventDefault();
      return;
    }
    if (ev.button !== 0) return;
    var now = Date.now();
    var isDouble = now - lastDown.time < 400 && Math.abs(ev.clientX - lastDown.x) < 5 && Math.abs(ev.clientY - lastDown.y) < 5;
    lastDown = { time: isDouble ? 0 : now, x: ev.clientX, y: ev.clientY };
    if (isDouble) {
      mode = null;
      ev.preventDefault();
      handleDoubleClick(ev, target);
      return;
    }
    if (ev.ctrlKey || ev.metaKey) {
      // Ctrl/Cmd+click opens a shape link
      var linkEl = target.closest && target.closest(".shape");
      var ls = linkEl && findShape(linkEl.getAttribute("data-id"));
      if (ls && /^https?:\/\//.test(ls.link)) { window.open(ls.link, "_blank", "noopener"); return; }
    }
    var handle = target.getAttribute && target.getAttribute("data-handle");
    var conn = target.getAttribute && target.getAttribute("data-connect");
    var shapeEl = target.closest && target.closest(".shape");
    var edgeEl = target.closest && target.closest(".edge");
    if (handle) {
      var s = selectedShapes()[0];
      mode = { type: "resize", handle: handle, id: s.id, start: w, orig: { x: s.x, y: s.y, w: s.w, h: s.h }, before: beginGesture() };
    } else if (conn) {
      mode = { type: "connect", dir: conn, sourceId: selection[0], start: w, cur: w, moved: false, target: null };
    } else if (shapeEl) {
      var id = shapeEl.getAttribute("data-id");
      var toggled = false;
      if (ev.shiftKey) {
        if (isSelected(id)) { selection = selection.filter(function (x) { return x !== id; }); toggled = true; }
        else selection.push(id);
      } else if (!isSelected(id)) selection = [id];
      var origin = {};
      selectedShapes().forEach(function (s) { origin[s.id] = [s.x, s.y]; });
      mode = { type: "move", start: w, origin: origin, moved: false, before: beginGesture(), toggled: toggled };
      render();
    } else if (edgeEl) {
      var eid = edgeEl.getAttribute("data-id");
      if (ev.shiftKey) {
        if (isSelected(eid)) selection = selection.filter(function (x) { return x !== eid; });
        else selection.push(eid);
      } else selection = [eid];
      mode = null;
      render();
      return;
    } else {
      if (!ev.shiftKey) selection = [];
      mode = { type: "rubber", start: w, rect: null, base: selection.slice() };
      render();
    }
    svg.setPointerCapture(ev.pointerId);
    ev.preventDefault();
  });

  svg.addEventListener("pointermove", function (ev) {
    if (!mode) return;
    var w = toWorld(ev), dx = w[0] - (mode.start ? mode.start[0] : 0), dy = w[1] - (mode.start ? mode.start[1] : 0);
    switch (mode.type) {
      case "pan":
        view.x = mode.vx - (ev.clientX - mode.sx) / view.zoom;
        view.y = mode.vy - (ev.clientY - mode.sy) / view.zoom;
        applyView();
        break;
      case "move":
        if (!mode.moved && Math.abs(dx) * view.zoom < 3 && Math.abs(dy) * view.zoom < 3) return;
        mode.moved = true;
        Object.keys(mode.origin).forEach(function (id) {
          var s = findShape(id), o = mode.origin[id];
          if (!s) return;
          s.x = snap(o[0] + dx);
          s.y = snap(o[1] + dy);
        });
        renderLive();
        break;
      case "resize":
        resizeShape(findShape(mode.id), mode, dx, dy, ev.shiftKey);
        renderLive();
        break;
      case "connect":
        mode.cur = w;
        if (Math.abs(dx) * view.zoom > 4 || Math.abs(dy) * view.zoom > 4) mode.moved = true;
        var tg = shapeAt(w[0], w[1], mode.sourceId);
        mode.target = tg ? tg.id : null;
        renderOverlay();
        break;
      case "rubber":
        mode.rect = [Math.min(mode.start[0], w[0]), Math.min(mode.start[1], w[1]), Math.abs(dx), Math.abs(dy)];
        var r = mode.rect, sel = mode.base.slice();
        doc.shapes.forEach(function (s) {
          if (s.x >= r[0] && s.y >= r[1] && s.x + s.w <= r[0] + r[2] && s.y + s.h <= r[1] + r[3] && sel.indexOf(s.id) < 0) sel.push(s.id);
        });
        doc.edges.forEach(function (e) {
          if (sel.indexOf(e.sourceId) >= 0 && sel.indexOf(e.targetId) >= 0 && sel.indexOf(e.id) < 0) sel.push(e.id);
        });
        selection = sel;
        render();
        break;
    }
  });

  function finishPointer(ev) {
    if (!mode) return;
    var m = mode;
    mode = null;
    wrap.classList.remove("panning");
    try { svg.releasePointerCapture(ev.pointerId); } catch (e) { /* ignore */ }
    switch (m.type) {
      case "move":
      case "resize":
        endGesture(m.before);
        render();
        break;
      case "connect":
        var src = findShape(m.sourceId);
        if (!src) break;
        if (!m.moved) cloneConnected(src, m.dir);
        else if (m.target) change(function () { var e = connect(m.sourceId, m.target); selection = [e.id]; });
        else {
          // released on empty canvas: create a new shape of the same kind there
          var c = Object.assign({}, src, { id: newId("s"), text: "" });
          c.x = snap(m.cur[0] - c.w / 2);
          c.y = snap(m.cur[1] - c.h / 2);
          change(function () { doc.shapes.push(c); connect(src.id, c.id); selection = [c.id]; });
        }
        break;
      default:
        render();
    }
  }
  svg.addEventListener("pointerup", finishPointer);
  svg.addEventListener("pointercancel", finishPointer);

  /// Light re-render during drags (no format panel refresh).
  function renderLive() {
    var e = "";
    doc.edges.forEach(function (x) { e += edgeMarkup(x, true, doc.background); });
    edgeLayer.innerHTML = e;
    var s = "";
    doc.shapes.forEach(function (x) { s += shapeMarkup(x, true); });
    shapeLayer.innerHTML = s;
    renderOverlay();
  }

  function resizeShape(s, m, dx, dy, keepRatio) {
    var o = m.orig, h = m.handle, x = o.x, y = o.y, w = o.w, hh = o.h, min = 10;
    if (h.indexOf("e") >= 0) w = Math.max(min, o.w + dx);
    if (h.indexOf("s") >= 0) hh = Math.max(min, o.h + dy);
    if (h.indexOf("w") >= 0) { w = Math.max(min, o.w - dx); x = o.x + o.w - w; }
    if (h.indexOf("n") >= 0) { hh = Math.max(min, o.h - dy); y = o.y + o.h - hh; }
    if (keepRatio && h.length === 2) {
      var ratio = o.w / o.h;
      if (w / hh > ratio) w = hh * ratio; else hh = w / ratio;
      if (h.indexOf("w") >= 0) x = o.x + o.w - w;
      if (h.indexOf("n") >= 0) y = o.y + o.h - hh;
    }
    var x2 = snap(x + w), y2 = snap(y + hh);
    s.x = snap(x); s.y = snap(y);
    s.w = Math.max(min, h.indexOf("w") >= 0 ? o.x + o.w - s.x : x2 - s.x);
    s.h = Math.max(min, h.indexOf("n") >= 0 ? o.y + o.h - s.y : y2 - s.y);
    if (h.indexOf("w") < 0 && h.indexOf("e") < 0) { s.x = o.x; s.w = o.w; }
    if (h.indexOf("n") < 0 && h.indexOf("s") < 0) { s.y = o.y; s.h = o.h; }
  }

  /// Double click (detected in pointerdown: re-rendering removes the original
  /// target, so the browser would not fire click/dblclick reliably).
  function handleDoubleClick(ev, target) {
    var shapeEl = target.closest && target.closest(".shape");
    var edgeEl = target.closest && target.closest(".edge");
    if (shapeEl) startEditing(shapeEl.getAttribute("data-id"));
    else if (edgeEl) startEditing(edgeEl.getAttribute("data-id"));
    else if (!target.getAttribute("data-handle") && !target.getAttribute("data-connect")) {
      var w = toWorld(ev);
      var s = addShape("text", w[0], w[1]);
      startEditing(s.id);
    }
  }
  var lastDown = { time: 0, x: 0, y: 0 };

  wrap.addEventListener("wheel", function (ev) {
    ev.preventDefault();
    var r = svg.getBoundingClientRect();
    if (ev.ctrlKey || ev.metaKey) zoomAt(ev.deltaY < 0 ? 1.1 : 1 / 1.1, ev.clientX - r.left, ev.clientY - r.top);
    else {
      view.x += (ev.shiftKey ? ev.deltaY : ev.deltaX) / view.zoom;
      view.y += (ev.shiftKey ? 0 : ev.deltaY) / view.zoom;
      applyView();
    }
  }, { passive: false });

  // -------------------------------------------------------------- palette
  var palette = document.getElementById("palette");
  var collapsed = {};
  try { collapsed = JSON.parse(localStorage.getItem("diagramm.palette") || "{}") || {}; } catch (e) { collapsed = {}; }
  function pluginIcon(type) {
    var def = PSHAPES[type], w = def.w, h = def.h;
    // text placed outside (e.g. below events) does not count for the icon
    var sc = 32 / Math.max(w, h), sw = Math.max(1.2 / sc, 0.8);
    var s = Object.assign(shapeDefaults(), { fill: def.style.fill || "#ffffff", stroke: def.style.stroke || "#1f2937", dashed: !!def.style.dashed });
    if (s.stroke === "none") s.stroke = "#1f2937";
    var vb = n(-sw) + " " + n(-sw) + " " + n(w + 2 * sw) + " " + n(h + 2 * sw);
    return '<svg viewBox="' + vb + '" preserveAspectRatio="xMidYMid meet">' + pluginPathsMarkup(def, s, 0, 0, w, h, n(sw)) + "</svg>";
  }
  function connectorIcon(c) {
    var stroke = "#1f2937", m = "";
    var defs = '<defs>' + markerDef(c.startArrow, stroke, true) + markerDef(c.endArrow, stroke, false) + "</defs>";
    if (c.startArrow !== "none") m += ' marker-start="url(#' + markerId(c.startArrow, stroke, true) + ')"';
    if (c.endArrow !== "none") m += ' marker-end="url(#' + markerId(c.endArrow, stroke, false) + ')"';
    // markers in the palette use their own ids so they do not clash with the canvas
    defs = defs.replace(/id="m-/g, 'id="pm-'); m = m.replace(/#m-/g, "#pm-");
    return '<svg viewBox="0 0 40 40">' + defs + '<path d="M6 34L34 6" fill="none" stroke="' + stroke + '" stroke-width="1.5"' +
      (c.dashed ? ' stroke-dasharray="4 3"' : "") + m + "/></svg>";
  }
  function section(id, title, inner) {
    return '<details class="palette-section" data-section="' + esc(id) + '"' + (collapsed[id] ? "" : " open") + "><summary>" + esc(title) +
      "</summary>" + inner + "</details>";
  }
  function renderPalette() {
    var html = "";
    SHAPES.forEach(function (group) {
      var inner = '<div class="palette-grid">';
      group[1].forEach(function (kind) {
        var size = DEFAULTS[kind], sc = 32 / Math.max(size[0], size[1]);
        var s = Object.assign(shapeDefaults(), { kind: kind, x: 4 + (32 - size[0] * sc) / 2, y: 4 + (32 - size[1] * sc) / 2, w: size[0] * sc, h: size[1] * sc,
          fill: DEFAULT_FILL[kind] || "#ffffff", strokeWidth: 1.2 });
        var svgInner = kind === "text"
          ? '<text x="20" y="21" font-size="13" font-weight="bold" text-anchor="middle" dominant-baseline="central" fill="#1f2937">Aa</text>'
          : '<path d="' + outlinePath(s) + '" fill="' + s.fill + '" stroke="#1f2937" stroke-width="1.2"/>' +
            (decorationPath(s) ? '<path d="' + decorationPath(s) + '" fill="none" stroke="#1f2937" stroke-width="1.2"/>' : "");
        inner += '<button type="button" class="palette-item" draggable="true" data-kind="' + kind + '" title="' + esc(t("shape." + kind)) +
          '" aria-label="' + esc(t("shape." + kind)) + '"><svg viewBox="0 0 40 40">' + svgInner + "</svg></button>";
      });
      html += section(group[0], t("ed." + group[0]), inner + "</div>");
    });
    PLUGINS.forEach(function (p) {
      if (!p.enabled) return;
      (p.groups || []).forEach(function (g) {
        var inner = '<div class="palette-grid">';
        g.shapes.forEach(function (type) {
          var def = PSHAPES[type];
          if (!def) return;
          inner += '<button type="button" class="palette-item" draggable="true" data-kind="' + esc(type) + '" title="' + esc(def.name) +
            '" aria-label="' + esc(def.name) + '">' + pluginIcon(type) + "</button>";
        });
        g.connectors.forEach(function (key) {
          var c = PCONN[key];
          if (!c) return;
          inner += '<button type="button" class="palette-item palette-connector' + (connectorPreset === key ? " active" : "") + '" data-connector="' +
            esc(key) + '" title="' + esc(c.name + " – " + t("ed.connectorPreset")) + '" aria-label="' + esc(c.name) + '" aria-pressed="' +
            (connectorPreset === key) + '">' + connectorIcon(c) + "</button>";
        });
        html += section(g.id, p.name + " · " + g.name, inner + "</div>");
      });
    });
    html += '<a class="palette-manage small" href="/plugins" target="_blank"><i class="ti ti-puzzle me-1"></i>' + esc(t("ed.managePlugins")) + "</a>";
    palette.innerHTML = html;
  }
  renderPalette();
  palette.addEventListener("toggle", function (ev) {
    var d = ev.target;
    if (!d.dataset || !d.dataset.section) return;
    collapsed[d.dataset.section] = !d.open;
    try { localStorage.setItem("diagramm.palette", JSON.stringify(collapsed)); } catch (e) { /* ignore */ }
  }, true);
  palette.addEventListener("click", function (ev) {
    var cb = ev.target.closest(".palette-connector");
    if (cb) {
      var key = cb.dataset.connector;
      connectorPreset = connectorPreset === key ? null : key;
      var edges = selectedEdges();
      if (connectorPreset && edges.length) change(function () { edges.forEach(function (e) { applyPreset(e, key); }); });
      renderPalette();
      return;
    }
    var b = ev.target.closest(".palette-item");
    if (!b) return;
    var c = viewCenter();
    var sel = selectedShapes();
    // place next to the selected shape if there is one, otherwise in the centre
    if (sel.length === 1) {
      var s = sel[0];
      var size = defaultSize(b.dataset.kind);
      var ns = addShape(b.dataset.kind, s.x + s.w + 60 + size[0] / 2, s.y + s.h / 2);
      change(function () { connect(s.id, ns.id); }, null);
      return;
    }
    addShape(b.dataset.kind, c[0] + (Math.random() - 0.5) * 40, c[1] + (Math.random() - 0.5) * 40);
  });
  palette.addEventListener("dragstart", function (ev) {
    var b = ev.target.closest(".palette-item");
    if (!b || !b.dataset.kind) return;
    ev.dataTransfer.setData("text/plain", "shape:" + b.dataset.kind);
    ev.dataTransfer.effectAllowed = "copy";
  });
  wrap.addEventListener("dragover", function (ev) { ev.preventDefault(); ev.dataTransfer.dropEffect = "copy"; });
  wrap.addEventListener("drop", function (ev) {
    ev.preventDefault();
    var v = ev.dataTransfer.getData("text/plain") || "";
    if (v.indexOf("shape:") !== 0) return;
    var kind = v.slice(6);
    if (!DEFAULTS[kind] && !PSHAPES[kind]) return;
    var w = toWorld(ev);
    addShape(kind, w[0], w[1]);
    wrap.focus();
  });

  // --------------------------------------------------------- format panel
  var panel = document.getElementById("formatPanel");
  function showSection(id) {
    ["fmtNone", "fmtShape", "fmtEdge", "fmtMulti"].forEach(function (x) { document.getElementById(x).hidden = x !== id; });
    document.getElementById("fmtInfo").hidden = id !== "fmtShape" && id !== "fmtEdge";
  }
  var infoNotes = panel.querySelector("[data-info=notes]");
  var attachBox = document.getElementById("attachBox");
  var attachList = document.getElementById("attachList");
  var attachFile = document.getElementById("attachFile");
  var orphanBox = document.getElementById("orphanBox");
  var orphanList = document.getElementById("orphanList");
  function fileSize(b) {
    if (b < 1024) return b + " B";
    if (b < 1048576) return Math.round(b / 1024) + " KB";
    return (b / 1048576).toFixed(1) + " MB";
  }
  function attachItems(list, ul) {
    ul.innerHTML = "";
    list.forEach(function (a) {
      var li = document.createElement("li");
      var icon = document.createElement("i");
      icon.className = "ti " + (/^image\//.test(a.mimeType) ? "ti-photo" : a.mimeType === "application/pdf" ? "ti-file-type-pdf" : "ti-file");
      var link = document.createElement("a");
      link.className = "attach-name";
      link.href = "/attachments/" + encodeURIComponent(a.id);
      link.textContent = a.name;
      link.title = a.name;
      link.setAttribute("download", a.name);
      var size = document.createElement("span");
      size.className = "attach-size";
      size.textContent = fileSize(a.size);
      var del = document.createElement("button");
      del.type = "button";
      del.className = "btn btn-sm btn-ghost-danger btn-icon";
      del.title = t("action.delete");
      del.setAttribute("aria-label", t("action.delete") + ": " + a.name);
      del.innerHTML = '<i class="ti ti-trash"></i>';
      del.addEventListener("click", function () { deleteAttachment(a); });
      li.append(icon, link, size, del);
      ul.appendChild(li);
    });
  }
  function updateInfoPanel(el) {
    // another element: replace the text even while the field has the focus
    if (infoNotes.dataset.for !== el.id) { infoNotes.value = el.notes || ""; infoNotes.dataset.for = el.id; }
    else setInput(infoNotes, el.notes || "");
    attachBox.hidden = !data.attachmentUrl;
    if (data.attachmentUrl) attachItems(attachmentsOf(el.id), attachList);
  }
  function updateOrphans() {
    var ids = elementIds(doc);
    var orphans = attachments.filter(function (a) { return !ids[a.elementId]; });
    orphanBox.hidden = !orphans.length;
    attachItems(orphans, orphanList);
  }
  function deleteAttachment(a) {
    if (!window.confirm(t("ed.attachDeleteConfirm").replace("%s", a.name))) return;
    fetch("/attachments/" + encodeURIComponent(a.id) + "/delete", { method: "POST", credentials: "same-origin", headers: { "Accept": "application/json" } })
      .then(function (r) { if (!r.ok) throw new Error(r.status); })
      .then(function () {
        attachments = attachments.filter(function (x) { return x.id !== a.id; });
        render();
      })
      .catch(function () { window.alert(t("ed.attachFailed")); });
  }
  /// Resolves once nothing is unsaved (attachments need the element on the server).
  function whenSaved() {
    return new Promise(function (resolve, reject) {
      if (dirty || saving) save();
      var waited = 0;
      (function poll() {
        if (!dirty && !saving) return resolve();
        if ((waited += 100) > 15000) return reject(new Error("save"));
        setTimeout(poll, 100);
      })();
    });
  }
  function uploadFiles(elementId, files) {
    var max = 15 * 1024 * 1024;
    var tooBig = files.filter(function (f) { return f.size > max; });
    if (tooBig.length) window.alert(t("error.fileTooLarge") + ": " + tooBig.map(function (f) { return f.name; }).join(", "));
    files = files.filter(function (f) { return f.size <= max; });
    if (!files.length) return;
    setStatus("ed.attachUploading");
    whenSaved().then(function () {
      if (!savedIds[elementId]) throw new Error(t("ed.saveFailed"));
      return files.reduce(function (p, f) {
        return p.then(function () {
          var form = new FormData();
          form.append("elementId", elementId);
          form.append("file", f, f.name);
          return fetch(data.attachmentUrl, { method: "POST", body: form, credentials: "same-origin", headers: { "Accept": "application/json" } })
            .then(function (r) { return r.json().catch(function () { return {}; }).then(function (j) { return { ok: r.ok, body: j }; }); })
            .then(function (res) {
              if (!res.ok) throw new Error(res.body.error || t("ed.attachFailed"));
              attachments.push(res.body);
              render();
            });
        });
      }, Promise.resolve());
    }).then(function () { setStatus("ed.saved", "text-success"); })
      .catch(function (e) { setStatus("ed.attachFailed", "text-danger"); window.alert(t("ed.attachFailed") + (e && e.message ? ": " + e.message : "")); });
  }
  document.getElementById("attachAdd").addEventListener("click", function () { attachFile.click(); });
  attachFile.addEventListener("change", function () {
    var files = Array.prototype.slice.call(attachFile.files || []);
    attachFile.value = "";
    if (selection.length === 1 && files.length) uploadFiles(selection[0], files);
  });
  function setInput(el, v) {
    if (document.activeElement === el) return;
    if (el.type === "checkbox") el.checked = !!v;
    else if (el.type === "color") el.value = /^#[0-9a-f]{6}$/i.test(v) ? v : "#ffffff";
    else el.value = v === undefined || v === null ? "" : (typeof v === "number" ? Math.round(v * 100) / 100 : v);
  }
  function updateFormatPanel() {
    var shapes = selectedShapes(), edges = selectedEdges();
    if (!selection.length) {
      showSection("fmtNone");
      panel.querySelectorAll("[data-doc]").forEach(function (el) { setInput(el, doc[el.dataset.doc]); });
      updateOrphans();
    } else if (selection.length === 1 && shapes.length === 1) {
      showSection("fmtShape");
      var s = shapes[0];
      panel.querySelectorAll("[data-prop]").forEach(function (el) {
        if (el.hasAttribute("data-none")) el.checked = s[el.dataset.prop] === "none";
        else setInput(el, s[el.dataset.prop]);
      });
      updateInfoPanel(s);
    } else if (selection.length === 1 && edges.length === 1) {
      showSection("fmtEdge");
      var e = edges[0];
      panel.querySelectorAll("[data-eprop]").forEach(function (el) { setInput(el, e[el.dataset.eprop]); });
      updateInfoPanel(e);
    } else {
      showSection("fmtMulti");
    }
  }
  function readInput(el) {
    if (el.type === "checkbox") return el.checked;
    if (el.type === "number" || el.type === "range") {
      var v = parseFloat(el.value);
      return isNaN(v) ? null : v;
    }
    return el.value;
  }
  panel.addEventListener("input", function (ev) {
    var el = ev.target, v = readInput(el);
    if (v === null) return;
    if (el.dataset.doc) {
      change(function () { doc[el.dataset.doc] = v; }, "doc." + el.dataset.doc);
    } else if (el.dataset.prop) {
      var s = selectedShapes()[0];
      if (!s) return;
      var prop = el.dataset.prop;
      if (el.hasAttribute("data-none")) v = v ? "none" : "#ffffff";
      if (prop === "w" || prop === "h") v = Math.max(4, v);
      if (prop === "fontSize") v = Math.round(Math.min(96, Math.max(6, v)));
      change(function () { s[prop] = v; }, s.id + "." + prop);
    } else if (el.dataset.eprop) {
      var e = selectedEdges()[0];
      if (!e) return;
      var ep = el.dataset.eprop;
      change(function () { e[ep] = v; }, e.id + "." + ep);
    } else if (el.dataset.info) {
      var target = selectedShapes()[0] || selectedEdges()[0];
      if (!target) return;
      var ip = el.dataset.info;
      change(function () { target[ip] = v; }, target.id + "." + ip);
    } else if (el.dataset.multi) {
      var shapes = selectedShapes();
      change(function () { shapes.forEach(function (x) { x[el.dataset.multi] = v; }); }, "multi." + el.dataset.multi);
    }
  });
  // keep the panel from swallowing focus state after text inputs
  panel.addEventListener("change", function () { lastChangeKey = null; });

  // ------------------------------------------------------------- keyboard
  function inFormField(ev) {
    var tag = (ev.target.tagName || "").toLowerCase();
    return tag === "input" || tag === "textarea" || tag === "select";
  }
  document.addEventListener("keydown", function (ev) {
    var mod = ev.ctrlKey || ev.metaKey, k = ev.key;
    if (mod && (k === "s" || k === "S")) { ev.preventDefault(); save(); return; }
    if (inFormField(ev) || editing) return;
    if (k === " " && !spaceDown) { spaceDown = true; wrap.classList.add("space"); ev.preventDefault(); return; }
    if (mod && !ev.shiftKey && (k === "z" || k === "Z")) { ev.preventDefault(); undo(); }
    else if (mod && ((k === "y" || k === "Y") || (ev.shiftKey && (k === "z" || k === "Z")))) { ev.preventDefault(); redo(); }
    else if (mod && (k === "c" || k === "C")) { if (copySelection()) ev.preventDefault(); }
    else if (mod && (k === "x" || k === "X")) { if (copySelection()) { ev.preventDefault(); deleteSelection(); } }
    else if (mod && (k === "v" || k === "V")) { ev.preventDefault(); paste(null, 20); }
    else if (mod && (k === "d" || k === "D")) { ev.preventDefault(); duplicateSelection(); }
    else if (mod && (k === "a" || k === "A")) {
      ev.preventDefault();
      selection = doc.shapes.map(function (s) { return s.id; }).concat(doc.edges.map(function (e) { return e.id; }));
      render();
    }
    else if (mod && ev.shiftKey && (k === "h" || k === "H")) { ev.preventDefault(); zoomFit(); }
    else if (mod && (k === "+" || k === "=")) { ev.preventDefault(); zoomCenter(1.2); }
    else if (mod && k === "-") { ev.preventDefault(); zoomCenter(1 / 1.2); }
    else if (mod && k === "0") { ev.preventDefault(); view.zoom = 1; applyView(); }
    else if (k === "Delete" || k === "Backspace") { ev.preventDefault(); deleteSelection(); }
    else if (k === "Escape") { selection = []; render(); }
    else if ((k === "F2" || k === "Enter") && selection.length === 1) { ev.preventDefault(); startEditing(selection[0]); }
    else if (k.indexOf("Arrow") === 0 && selectedShapes().length) {
      ev.preventDefault();
      var step = ev.shiftKey ? 10 : 1;
      nudge(k === "ArrowLeft" ? -step : k === "ArrowRight" ? step : 0, k === "ArrowUp" ? -step : k === "ArrowDown" ? step : 0);
    }
  });
  document.addEventListener("keyup", function (ev) {
    if (ev.key === " ") { spaceDown = false; wrap.classList.remove("space"); }
  });

  // -------------------------------------------------------------- toolbar
  var commands = {
    undo: undo, redo: redo, delete: deleteSelection, duplicate: duplicateSelection,
    toFront: function () { reorder(true); }, toBack: function () { reorder(false); },
    zoomIn: function () { zoomCenter(1.2); }, zoomOut: function () { zoomCenter(1 / 1.2); },
    zoomReset: function () { var c = viewCenter(); view.zoom = 1; var r = svg.getBoundingClientRect(); view.x = c[0] - r.width / 2; view.y = c[1] - r.height / 2; applyView(); },
    zoomFit: zoomFit,
    grid: function () { change(function () { doc.grid = !doc.grid; }); },
    save: function () { save(); },
    exportSvg: function () { download(exportSvgString(), "image/svg+xml", fileName("svg")); },
    exportJson: function () {
      download(JSON.stringify({ format: "diagramm-diagram/1", name: data.name, document: doc }, null, 2), "application/json", fileName("json"));
    },
    exportPng: exportPng,
    exportDrawio: function () { exportServer("drawio"); },
    exportPptx: function () { exportServer("pptx"); },
    exportVsdx: function () { exportServer("vsdx"); },
    importJson: function () { document.getElementById("importFile").click(); }
  };
  document.querySelectorAll("[data-cmd]").forEach(function (b) {
    b.addEventListener("click", function (ev) {
      ev.preventDefault();
      var f = commands[b.dataset.cmd];
      if (f) f();
      if (b.dataset.cmd !== "importJson") wrap.focus();
    });
  });

  function fileName(ext) {
    return (data.name || "diagram").replace(/[^\w\-äöüÄÖÜß ]+/g, "_").trim().replace(/\s+/g, "_") + "." + ext;
  }
  function download(content, type, name) {
    var blob = content instanceof Blob ? content : new Blob([content], { type: type + ";charset=utf-8" });
    var url = URL.createObjectURL(blob);
    var a = document.createElement("a");
    a.href = url; a.download = name;
    document.body.appendChild(a);
    a.click();
    setTimeout(function () { URL.revokeObjectURL(url); a.remove(); }, 1000);
  }
  /// draw.io / PowerPoint / Visio: converted on the server from the current content.
  function exportServer(format) {
    fetch(data.exportUrl + format, {
      method: "POST", credentials: "same-origin",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ document: doc })
    })
      .then(function (r) { if (!r.ok) throw new Error(r.status); return r.blob(); })
      .then(function (blob) { download(blob, blob.type, fileName(format)); })
      .catch(function () { window.alert(t("ed.exportFailed")); });
  }
  function exportPng() {
    var svgText = exportSvgString();
    var m = /width="([\d.]+)" height="([\d.]+)"/.exec(svgText);
    var w = m ? parseFloat(m[1]) : 800, h = m ? parseFloat(m[2]) : 600, scale = 2;
    var img = new Image();
    var url = URL.createObjectURL(new Blob([svgText], { type: "image/svg+xml;charset=utf-8" }));
    img.onload = function () {
      var c = document.createElement("canvas");
      c.width = Math.ceil(w * scale); c.height = Math.ceil(h * scale);
      var g = c.getContext("2d");
      g.scale(scale, scale);
      g.drawImage(img, 0, 0, w, h);
      URL.revokeObjectURL(url);
      c.toBlob(function (b) { if (b) download(b, "image/png", fileName("png")); }, "image/png");
    };
    img.onerror = function () { URL.revokeObjectURL(url); window.alert(t("ed.saveFailed")); };
    img.src = url;
  }
  document.getElementById("importFile").addEventListener("change", function (ev) {
    var f = ev.target.files && ev.target.files[0];
    ev.target.value = "";
    if (!f) return;
    function apply(d) {
      if (!d || !Array.isArray(d.shapes)) { window.alert(t("ed.importFailed")); return false; }
      if (doc.shapes.length && !window.confirm(t("ed.importReplace"))) return false;
      change(function () { doc = normalizeDoc(d); selection = []; });
      zoomFit();
      return true;
    }
    var reader = new FileReader();
    reader.onload = function () {
      var text = String(reader.result).replace(/^\uFEFF/, "").trim();
      if (text.charAt(0) === "<") {
        // draw.io (.drawio, .xml, .drawio.svg): converted on the server
        var form = new FormData();
        form.append("file", f, f.name);
        fetch("/import/drawio", { method: "POST", body: form, credentials: "same-origin", headers: { "Accept": "application/json" } })
          .then(function (r) { return r.json().then(function (j) { return { ok: r.ok, body: j }; }); })
          .then(function (res) {
            if (!res.ok) { window.alert(res.body.error || t("ed.importFailed")); return; }
            if (!apply(res.body.document)) return;
            var notes = [];
            if (res.body.pages > 1) notes.push(t("ed.importPages"));
            if (res.body.skipped > 0) notes.push(t("ed.importSkipped"));
            if (notes.length) window.alert(notes.join("\n\n"));
          })
          .catch(function () { window.alert(t("ed.importFailed")); });
        return;
      }
      var parsed;
      try { parsed = JSON.parse(text); } catch (e) { window.alert(t("ed.importFailed")); return; }
      apply(parsed && parsed.document ? parsed.document : parsed);
    };
    reader.readAsText(f);
  });

  // ---------------------------------------------------------------- saving
  function setStatus(key, cls) {
    statusEl.textContent = t(key);
    statusEl.className = "small me-2 " + (cls || "text-secondary");
  }
  function markDirty() {
    dirty = true;
    setStatus("ed.unsaved", "text-warning");
    if (autosaveEl.checked) {
      clearTimeout(saveTimer);
      saveTimer = setTimeout(save, 1000);
    }
  }
  function save() {
    clearTimeout(saveTimer);
    if (saving) { saveAgain = true; return; }
    if (!dirty) { setStatus("ed.saved"); return; }
    saving = true;
    dirty = false;
    setStatus("ed.saving");
    var body = JSON.stringify({ revision: revision, document: doc });
    var sentIds = elementIds(doc);
    fetch(data.saveUrl, { method: "POST", headers: { "Content-Type": "application/json", "Accept": "application/json" }, body: body, credentials: "same-origin" })
      .then(function (r) { return r.json().catch(function () { return {}; }).then(function (j) { return { status: r.status, body: j }; }); })
      .then(function (res) {
        saving = false;
        if (res.status === 200) {
          revision = res.body.revision;
          savedIds = sentIds;
          if (dirty || saveAgain) { saveAgain = false; dirty = true; save(); }
          else setStatus("ed.saved", "text-success");
        } else if (res.status === 409) {
          dirty = true;
          setStatus("ed.saveFailed", "text-danger");
          autosaveEl.checked = false;
          if (window.confirm(t("ed.conflict"))) { dirty = false; window.location.reload(); }
        } else {
          dirty = true;
          setStatus("ed.saveFailed", "text-danger");
          autosaveEl.checked = false;
          window.alert(t("ed.saveFailed") + ": " + (res.body.error || res.status));
        }
      })
      .catch(function () {
        saving = false;
        dirty = true;
        setStatus("ed.saveFailed", "text-danger");
      });
  }
  autosaveEl.addEventListener("change", function () {
    try { localStorage.setItem("diagramm.autosave", autosaveEl.checked ? "1" : "0"); } catch (e) { /* ignore */ }
    if (autosaveEl.checked && dirty) save();
  });
  snapEl.addEventListener("change", function () {
    try { localStorage.setItem("diagramm.snap", snapEl.checked ? "1" : "0"); } catch (e) { /* ignore */ }
  });
  try {
    if (localStorage.getItem("diagramm.autosave") === "0") autosaveEl.checked = false;
    if (localStorage.getItem("diagramm.snap") === "0") snapEl.checked = false;
  } catch (e) { /* ignore */ }
  window.addEventListener("beforeunload", function (ev) {
    if (dirty || saving) { ev.preventDefault(); ev.returnValue = t("ed.leaveUnsaved"); return ev.returnValue; }
  });
  window.addEventListener("resize", function () { renderOverlay(); });

  // --------------------------------------------------------------- start
  render();
  zoomFit();
  setStatus("ed.saved");
  wrap.focus();

  // expose a tiny API for tests / debugging
  window.diagramEditor = {
    get document() { return doc; }, get selection() { return selection.slice(); }, get revision() { return revision; },
    addShape: addShape, select: function (ids) { selection = ids.slice(); render(); }, save: save, undo: undo, redo: redo,
    connect: function (a, b) { change(function () { connect(a, b); }); }, exportSvg: exportSvgString
  };
})();
