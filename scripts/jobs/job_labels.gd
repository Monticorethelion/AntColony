class_name JobsLabels
extends Node2D
## Screen-space annotations drawn crisply at screen resolution (lives in a CanvasLayer):
## job pips over ants, grouped problem bubbles ("need dirt ×3"), rising floaters and
## assignment bursts. World positions are mapped through the viewport canvas transform.

var js: JobsSystem
var _floats: Array = []   ## {text, pos(world), col, t}
var _bursts: Array = []   ## {ant, col, t}
var font: Font

const BUBBLE_FS := 22
const FLOAT_FS := 24

func setup(sys: JobsSystem) -> void:
	js = sys
	font = ThemeDB.fallback_font
	js.floater.connect(_add_float)
	js.ant_assigned.connect(func(a: Ant, job: String):
		_bursts.append({"ant": a, "col": JobsDef.COLOR[job], "t": 0.0}))

## Stack floaters that spawn on top of each other instead of overprinting.
func _add_float(text: String, pos: Vector2, col: Color) -> void:
	for f in _floats:
		if f.t < 0.5 and (f.pos as Vector2).distance_to(pos) < 14.0:
			pos.y = minf(pos.y, f.pos.y) - 11.0
	_floats.append({"text": text, "pos": pos, "col": col, "t": 0.0})

func _process(delta: float) -> void:
	for f in _floats:
		f.t += delta
	_floats = _floats.filter(func(f): return f.t < 1.3)
	for b in _bursts:
		b.t += delta
	_bursts = _bursts.filter(func(b): return b.t < 0.5)
	queue_redraw()

func _to_screen(p: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * p

func _draw() -> void:
	if js == null:
		return
	var vr := get_viewport_rect().grow(40)
	var zoom := get_viewport().get_canvas_transform().get_scale().x
	var groups: Array = []   # {text, pos, n, col}
	for a in js.ants:
		var sp := _to_screen(a.position)
		if not vr.has_point(sp):
			continue
		var b: JobsBrain = js.brains[a]
		# pip: job colour dot above the ant (plus a small secondary dot when helping another job)
		var pp := sp + Vector2(0, -7.5 * zoom - 6)
		draw_circle(pp, 6.5, Color(0, 0, 0, 0.7))
		draw_circle(pp, 5.0, JobsDef.COLOR[a.job])
		if b.helping != "":
			draw_circle(pp + Vector2(8, -3), 4.5, Color(0, 0, 0, 0.7))
			draw_circle(pp + Vector2(8, -3), 3.2, JobsDef.COLOR[b.helping])
		if b.warn and b.status != "":
			var merged := false
			for g in groups:
				if g.text == b.status and g.pos.distance_to(pp) < 90.0:
					g.n += 1
					merged = true
					break
			if not merged:
				groups.append({"text": b.status, "pos": pp, "n": 1})
	for g in groups:
		_bubble(g.pos + Vector2(0, -10), g.text + ("  ×%d" % g.n if g.n > 1 else ""))
	for bu in _bursts:
		var a: Ant = bu.ant
		var k: float = bu.t / 0.5
		draw_arc(_to_screen(a.position), 8.0 + k * 34.0, 0, TAU, 32, Color(bu.col, 1.0 - k), 3.0 * (1.0 - k) + 1.0)
	for f in _floats:
		var k2: float = f.t / 1.3
		var p := _to_screen(f.pos) + Vector2(0, -44.0 * ease(k2, 0.5))
		var w := font.get_string_size(f.text, HORIZONTAL_ALIGNMENT_LEFT, -1, FLOAT_FS).x
		var col: Color = f.col
		col.a = 1.0 - clampf((k2 - 0.6) / 0.4, 0.0, 1.0)
		draw_string_outline(font, p - Vector2(w * 0.5, 0), f.text, HORIZONTAL_ALIGNMENT_LEFT, -1, FLOAT_FS, 6, Color(0, 0, 0, col.a * 0.85))
		draw_string(font, p - Vector2(w * 0.5, 0), f.text, HORIZONTAL_ALIGNMENT_LEFT, -1, FLOAT_FS, col)

func _bubble(anchor: Vector2, text: String) -> void:
	var sz := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, BUBBLE_FS)
	var r := Rect2(anchor - Vector2(sz.x * 0.5 + 10, sz.y + 8), Vector2(sz.x + 20, sz.y + 8))
	var col := Color("ffb347")
	if text.begins_with("too hard") or text.begins_with("no path") or text.begins_with("blocked"):
		col = Color("ff6b6b")
	draw_colored_polygon(PackedVector2Array([anchor + Vector2(-6, -1), anchor + Vector2(6, -1), anchor + Vector2(0, 7)]), Color(0.08, 0.06, 0.05, 0.92))
	JobsDef.draw_round_frame(self, r, 9, Color(0.08, 0.06, 0.05, 0.92), col, 2)
	draw_string(font, Vector2(r.position.x + 10, r.end.y - 9), text, HORIZONTAL_ALIGNMENT_LEFT, -1, BUBBLE_FS, col.lightened(0.3))
