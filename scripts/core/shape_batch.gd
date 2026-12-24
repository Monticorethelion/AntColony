class_name ShapeBatch
extends RefCounted
## Collects plain-coloured shapes and sends them to the canvas in ONE draw call (each draw_circle,
## draw_line or draw_colored_polygon on a node costs a call of its own, which adds up on phones).
## Same method names as CanvasItem, so a drawing helper that takes `ci` works with either. Points are in
## the node's own coordinates (a transform set on the node itself still applies on top):
##   var b := ShapeBatch.new(self)
##   b.draw_circle(...); b.draw_line(...)
##   b.flush()        # before any text, texture or panel that must lie on top, and at the end

const SEGS := [8, 12, 18, 28, 48]
## A thin line's soft edge, as CanvasItem's antialiased lines have it.
const FEATHER := 1.25

static var _discs := {}      ## segment count -> triangle corners of a unit circle
static var _order := PackedInt32Array()

var _ci: CanvasItem
var _xf := Transform2D()
var _plain := true
var _pts := PackedVector2Array()
var _cols := PackedColorArray()

func _init(ci: CanvasItem) -> void:
	_ci = ci

func draw_set_transform(pos: Vector2, rot := 0.0, scl := Vector2.ONE) -> void:
	draw_set_transform_matrix(Transform2D(rot, scl, 0.0, pos))

func draw_set_transform_matrix(xf: Transform2D) -> void:
	_xf = xf
	_plain = xf == Transform2D.IDENTITY

func draw_circle(c: Vector2, r: float, col: Color) -> void:
	var px := r * _xf.get_scale().abs().x if not _plain else r
	var n: int = SEGS[0 if px < 1.5 else (1 if px < 5.0 else (2 if px < 14.0 else (3 if px < 50.0 else 4)))]
	_add(Transform2D(0.0, Vector2(r, r), 0.0, c) * _disc(n), col)

func draw_rect(r: Rect2, col: Color, filled := true, w := 1.0) -> void:
	if filled:
		var q := r.abs()
		var a := q.position
		var b := q.end
		_add(PackedVector2Array([a, Vector2(b.x, a.y), b, a, b, Vector2(a.x, b.y)]), col)
		return
	var h := w * 0.5
	for e: Rect2 in [Rect2(r.position - Vector2(h, h), Vector2(r.size.x + w, w)),
			Rect2(Vector2(r.position.x - h, r.end.y - h), Vector2(r.size.x + w, w)),
			Rect2(Vector2(r.position.x - h, r.position.y + h), Vector2(w, r.size.y - w)),
			Rect2(Vector2(r.end.x - h, r.position.y + h), Vector2(w, r.size.y - w))]:
		draw_rect(e, col)

func draw_line(a: Vector2, b: Vector2, col: Color, w := 1.0, soft := false) -> void:
	if soft:
		draw_polyline(PackedVector2Array([a, b]), col, w, true)
		return
	var n := (b - a).normalized().orthogonal() * maxf(w, 0.0) * 0.5
	_add(PackedVector2Array([a + n, b + n, b - n, a + n, b - n, a - n]), col)

func draw_arc(c: Vector2, r: float, a0: float, a1: float, n: int, col: Color, w := 1.0, soft := false) -> void:
	var pts := PackedVector2Array()
	pts.resize(n)
	for i in n:
		pts[i] = c + Vector2.from_angle(lerpf(a0, a1, float(i) / (n - 1))) * r
	draw_polyline(pts, col, w, soft)

func draw_polyline(pts: PackedVector2Array, col: Color, w := 1.0, soft := false) -> void:
	var n := pts.size()
	if n < 2:
		return
	var closed := pts[0].is_equal_approx(pts[n - 1])
	# the sideways direction at each point: halfway between its two segments, longer on sharp corners
	var side := PackedVector2Array()
	side.resize(n)
	for i in n:
		var prv := pts[i] - pts[i - 1] if i > 0 else (pts[n - 1] - pts[n - 2] if closed else Vector2.ZERO)
		var nxt := pts[i + 1] - pts[i] if i < n - 1 else (pts[1] - pts[0] if closed else Vector2.ZERO)
		var o0 := prv.normalized().orthogonal()
		var o1 := nxt.normalized().orthogonal()
		var m := (o0 + o1).normalized()
		if m == Vector2.ZERO:
			m = o1 if o1 != Vector2.ZERO else o0
		var k := maxf(m.dot(o1 if o1 != Vector2.ZERO else o0), 0.5)
		side[i] = m / k
	var h := w * 0.5
	var tri := PackedVector2Array()
	for i in n - 1:
		var a := side[i] * h
		var b := side[i + 1] * h
		tri.append_array([pts[i] + a, pts[i + 1] + b, pts[i + 1] - b, pts[i] + a, pts[i + 1] - b, pts[i] - a])
	_add(tri, col)
	if not soft:
		return
	var f := h + FEATHER * minf(w, 1.0)
	var clear := Color(col, 0.0)
	var edge := PackedVector2Array()
	var ec := PackedColorArray()
	for i in n - 1:
		for s: float in [1.0, -1.0]:
			var a0 := pts[i] + side[i] * h * s
			var b0 := pts[i + 1] + side[i + 1] * h * s
			var a1 := pts[i] + side[i] * f * s
			var b1 := pts[i + 1] + side[i + 1] * f * s
			edge.append_array([a0, b0, b1, a0, b1, a1])
			ec.append_array([col, col, clear, col, clear, clear])
	add_triangles(edge, ec)

func draw_colored_polygon(pts: PackedVector2Array, col: Color) -> void:
	var idx := Geometry2D.triangulate_polygon(pts)
	if idx.is_empty():
		return
	var tri := PackedVector2Array()
	tri.resize(idx.size())
	for i in idx.size():
		tri[i] = pts[idx[i]]
	_add(tri, col)

## Everything collected so far goes to the canvas; what is drawn next lies on top of it.
func flush() -> void:
	var n := _pts.size()
	if n == 0:
		return
	while _order.size() < n:
		_order.append(_order.size())
	RenderingServer.canvas_item_add_triangle_array(_ci.get_canvas_item(), _order.slice(0, n), _pts, _cols)
	_pts = PackedVector2Array()
	_cols = PackedColorArray()

## Ready-made triangles (three corners each, one colour per corner), moved by the current transform.
func add_triangles(tri: PackedVector2Array, cols: PackedColorArray) -> void:
	_pts.append_array(tri if _plain else _xf * tri)
	_cols.append_array(cols)

func _add(tri: PackedVector2Array, col: Color) -> void:
	_pts.append_array(tri if _plain else _xf * tri)
	var c := PackedColorArray()
	c.resize(tri.size())
	c.fill(col)
	_cols.append_array(c)

static func _disc(n: int) -> PackedVector2Array:
	if not _discs.has(n):
		var tri := PackedVector2Array()
		for i in n:
			tri.append_array([Vector2.ZERO, Vector2.from_angle(TAU * i / n), Vector2.from_angle(TAU * (i + 1) / n)])
		_discs[n] = tri
	return _discs[n]
