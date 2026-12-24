class_name EconIcons
## Procedural resource icons. Each icon is a stack of unit-space polygon layers (built once, cached),
## drawn with a transform so the same art serves the HUD (30 px), flying pickups and pile chunks (6 px).

const ORDER: Array[String] = ["dirt", "clay", "stone", "fiber", "sugar", "iron", "amber", "fungus"]
const COLOR := {
	"dirt": Color("a0703f"), "clay": Color("d0764c"), "stone": Color("a9a9b0"), "fiber": Color("dcbc72"),
	"sugar": UiColors.TEXT, "iron": Color("c7684c"), "amber": Color("f7a928"), "fungus": Color("aac87c"),
}
const LABEL := {
	"dirt": "Dirt", "clay": "Clay", "stone": "Stone", "fiber": "Fiber",
	"sugar": "Sugar", "iron": "Iron", "amber": "Amber", "fungus": "Fungus",
}

static var _cache := {} ## res -> its triangles, see _shape()

static func color(res: String) -> Color:
	return COLOR.get(res, Color.WHITE)

## Draw icon `res` centred at c with width ~s, on a canvas item or a ShapeBatch. Resets its draw
## transform afterwards.
static func draw(ci, res: String, c: Vector2, s: float, rot := 0.0, a := 1.0, outline := true) -> void:
	var d: Dictionary = _shape(res)
	var pts: PackedVector2Array = d.pts if outline else d.plain
	var cols: PackedColorArray = d.cols if outline else d.plain_cols
	if a < 1.0:
		cols = cols.duplicate()
		for i in cols.size():
			cols[i].a *= a
	ci.draw_set_transform(c, rot, Vector2(s, s))
	if ci is ShapeBatch:
		ci.add_triangles(pts, cols)
	else:
		RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), d.order if outline else d.plain_order, pts, cols)
	ci.draw_set_transform(Vector2.ZERO)

## The whole icon as triangles, built once: with its dark outline, and plain (tiny pile chunks).
static func _shape(res: String) -> Dictionary:
	if not _cache.has(res):
		var layers := _build(res)
		var d := {"pts": PackedVector2Array(), "cols": PackedColorArray(), "plain": PackedVector2Array(), "plain_cols": PackedColorArray()}
		for l: Array in layers:
			if l.size() > 2 and l[2]:
				for p in Geometry2D.offset_polygon(l[0], 0.07, Geometry2D.JOIN_ROUND):
					_tris(d.pts, d.cols, p, Color(0.07, 0.04, 0.03, 0.92))
		for l: Array in layers:
			_tris(d.pts, d.cols, l[0], l[1])
			_tris(d.plain, d.plain_cols, l[0], l[1])
		d.order = PackedInt32Array(range(d.pts.size()))
		d.plain_order = PackedInt32Array(range(d.plain.size()))
		_cache[res] = d
	return _cache[res]

static func _tris(pts: PackedVector2Array, cols: PackedColorArray, poly: PackedVector2Array, col: Color) -> void:
	for i in Geometry2D.triangulate_polygon(poly):
		pts.append(poly[i])
		cols.append(col)

# ---------- shape helpers (unit space, icon spans roughly -0.45..0.45) ----------

static func _blob(n: int, r: float, wob: float, sd: float, off := Vector2.ZERO, sx := 1.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n:
		var ang := TAU * i / n
		var rr := r * (1.0 + wob * sin(i * 2.37 + sd) + wob * 0.5 * cos(i * 4.1 + sd * 1.7))
		out.append(off + Vector2(cos(ang) * sx, sin(ang)) * rr)
	return out

static func _circle(c: Vector2, r: float, n := 10) -> PackedVector2Array:
	return _blob(n, r, 0.0, 0.0, c)

static func _poly(arr: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in arr:
		out.append(p)
	return out

## Thick ribbon polygon along a centre line.
static func _ribbon(line: PackedVector2Array, w: float) -> PackedVector2Array:
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in line.size():
		var a := line[maxi(i - 1, 0)]
		var b := line[mini(i + 1, line.size() - 1)]
		var nrm := (b - a).normalized().orthogonal() * w * 0.5
		left.append(line[i] + nrm)
		right.append(line[i] - nrm)
	right.reverse()
	left.append_array(right)
	return left

static func _rrect(r: Rect2, rad: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var cs := [r.position + Vector2(r.size.x - rad, rad), r.end - Vector2(rad, rad),
		Vector2(r.position.x + rad, r.end.y - rad), r.position + Vector2(rad, rad)]
	for k in 4:
		for j in 4:
			var ang := -PI * 0.5 + (k + j / 3.0) * PI * 0.5
			out.append(cs[k] + Vector2(cos(ang), sin(ang)) * rad)
	return out

static func _rot(pts: PackedVector2Array, a: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(p.rotated(a))
	return out

## Layers: [polygon, colour, is_body(for outline)]
static func _build(res: String) -> Array:
	var c := color(res)
	match res:
		"dirt":
			return [
				[_blob(11, 0.33, 0.13, 1.0, Vector2(-0.05, 0.02)), c, true],
				[_blob(8, 0.17, 0.12, 4.0, Vector2(0.24, 0.2)), c.darkened(0.12), true],
				[_blob(9, 0.22, 0.12, 3.0, Vector2(0.03, 0.1)), c.darkened(0.25)],
				[_blob(7, 0.12, 0.15, 5.0, Vector2(-0.14, -0.1)), c.lightened(0.22)],
				[_circle(Vector2(0.12, -0.1), 0.04, 6), c.darkened(0.5)],
				[_circle(Vector2(-0.2, 0.16), 0.035, 6), c.darkened(0.5)],
				[_circle(Vector2(0.22, 0.24), 0.03, 6), c.darkened(0.55)],
			]
		"clay":
			var slab := _rot(_rrect(Rect2(-0.42, -0.25, 0.84, 0.5), 0.15), -0.18)
			var top := _rot(_rrect(Rect2(-0.36, -0.21, 0.72, 0.17), 0.08), -0.18)
			return [
				[slab, c, true],
				[_rot(_rrect(Rect2(-0.4, 0.04, 0.8, 0.19), 0.09), -0.18), c.darkened(0.22)],
				[top, c.lightened(0.2)],
				[_rot(_ribbon(_poly([Vector2(-0.22, 0.0), Vector2(0.0, 0.03), Vector2(0.2, 0.0)]), 0.04), -0.18), c.darkened(0.35)],
			]
		"stone":
			var hull := _poly([Vector2(-0.4, 0.06), Vector2(-0.22, -0.3), Vector2(0.12, -0.38), Vector2(0.39, -0.1),
				Vector2(0.34, 0.25), Vector2(0.0, 0.37), Vector2(-0.31, 0.28)])
			return [
				[hull, c, true],
				[_poly([Vector2(0.04, -0.02), Vector2(0.39, -0.1), Vector2(0.34, 0.25), Vector2(0.0, 0.37)]), c.darkened(0.25)],
				[_poly([Vector2(-0.22, -0.3), Vector2(0.12, -0.38), Vector2(0.39, -0.1), Vector2(0.04, -0.02)]), c.lightened(0.25)],
				[_poly([Vector2(-0.4, 0.06), Vector2(-0.22, -0.3), Vector2(0.04, -0.02), Vector2(-0.31, 0.28)]), c],
				[_ribbon(_poly([Vector2(-0.12, 0.1), Vector2(0.0, 0.18), Vector2(0.06, 0.3)]), 0.035), c.darkened(0.45)],
			]
		"fiber":
			var out := []
			var shades := [c.darkened(0.15), c.lightened(0.1), c, c.darkened(0.05)]
			for k in 4:
				var line := PackedVector2Array()
				for i in 7:
					var t := i / 6.0
					line.append(Vector2(-0.42 + t * 0.84, -0.2 + k * 0.13 + sin(t * 3.0 + k) * 0.05 - t * 0.06))
				out.append([_ribbon(line, 0.1), shades[k], true])
			out.append([_rot(_rrect(Rect2(-0.07, -0.3, 0.14, 0.62), 0.05), 0.15), Color("8c4a2c"), true])
			out.append([_rot(_rrect(Rect2(-0.05, -0.28, 0.04, 0.58), 0.02), 0.15), Color("b56a3e")])
			return out
		"sugar":
			var hull := _poly([Vector2(0, -0.42), Vector2(0.37, -0.21), Vector2(0.37, 0.2), Vector2(0, 0.41),
				Vector2(-0.37, 0.2), Vector2(-0.37, -0.21)])
			return [
				[hull, c, true],
				[_poly([Vector2(-0.37, -0.21), Vector2(0, 0.0), Vector2(0, 0.41), Vector2(-0.37, 0.2)]), Color("ddd5bf")],
				[_poly([Vector2(0, 0.0), Vector2(0.37, -0.21), Vector2(0.37, 0.2), Vector2(0, 0.41)]), Color("bdb397")],
				[_poly([Vector2(0, -0.42), Vector2(0.37, -0.21), Vector2(0, 0.0), Vector2(-0.37, -0.21)]), Color("ffffff")],
				[_poly([Vector2(0.2, -0.36), Vector2(0.235, -0.27), Vector2(0.32, -0.24), Vector2(0.235, -0.21),
					Vector2(0.2, -0.12), Vector2(0.165, -0.21), Vector2(0.08, -0.24), Vector2(0.165, -0.27)]), Color("fff7c8")],
			]
		"iron":
			var body := _blob(9, 0.36, 0.16, 7.0)
			return [
				[body, Color("6e3426"), true],
				[_blob(8, 0.25, 0.14, 2.0, Vector2(0.06, 0.1)), Color("5a2a1f")],
				[_poly([Vector2(-0.28, -0.02), Vector2(0.0, -0.27), Vector2(0.27, -0.2), Vector2(0.02, 0.06)]), Color("9fb0c2")],
				[_poly([Vector2(-0.16, -0.06), Vector2(0.02, -0.2), Vector2(0.14, -0.17), Vector2(-0.02, -0.02)]), Color("d7e2ee")],
				[_circle(Vector2(0.16, 0.16), 0.05, 6), c],
				[_circle(Vector2(-0.18, 0.14), 0.04, 6), c.lightened(0.1)],
			]
		"amber":
			var drop := PackedVector2Array()
			drop.append(Vector2(0.02, -0.45))
			for i in 13:
				var ang := deg_to_rad(-40.0 + i * 260.0 / 12.0)
				drop.append(Vector2(0, 0.1) + Vector2(cos(ang), sin(ang)) * 0.31)
			return [
				[drop, c, true],
				[_blob(9, 0.19, 0.1, 1.0, Vector2(0.02, 0.13)), Color("d9780c")],
				[_circle(Vector2(0.04, 0.15), 0.045, 6), Color("4a2a10")],
				[_ribbon(_poly([Vector2(-0.02, 0.1), Vector2(0.04, 0.15), Vector2(0.1, 0.12)]), 0.02), Color("4a2a10")],
				[_blob(8, 0.07, 0.0, 0.0, Vector2(-0.12, -0.02), 0.6), Color(UiColors.TEXT, 0.85)],
				[_circle(Vector2(-0.04, -0.22), 0.03, 6), Color(UiColors.TEXT, 0.8)],
			]
		"fungus":
			var cap := PackedVector2Array()
			for i in 13:
				var ang := PI + PI * i / 12.0
				cap.append(Vector2(0, 0.04) + Vector2(cos(ang) * 0.44, sin(ang) * 0.36))
			cap.append(Vector2(0.3, 0.1))
			cap.append(Vector2(-0.3, 0.1))
			var stalk := _poly([Vector2(-0.1, 0.04), Vector2(0.1, 0.04), Vector2(0.13, 0.4), Vector2(-0.13, 0.4)])
			return [
				[stalk, Color("e9e1c9"), true],
				[cap, c, true],
				[_poly([Vector2(-0.44, 0.04), Vector2(0.44, 0.04), Vector2(0.3, 0.1), Vector2(-0.3, 0.1)]), c.darkened(0.3)],
				[_circle(Vector2(-0.17, -0.12), 0.065, 7), Color("e4f2c4")],
				[_circle(Vector2(0.1, -0.21), 0.05, 7), Color("e4f2c4")],
				[_circle(Vector2(0.23, -0.04), 0.04, 6), Color("e4f2c4")],
				[_poly([Vector2(-0.1, 0.1), Vector2(-0.04, 0.1), Vector2(-0.05, 0.38), Vector2(-0.12, 0.38)]), Color("c9bfa3")],
			]
	return [[_circle(Vector2.ZERO, 0.35), c, true]]

## One price, written the same way everywhere: a pill with the icon and have/need, green when there is enough.
## `at` is the middle of its left edge; `deny` (0..1) lights it up after a refused tap; `brief` leaves out what the bank holds. Returns its width.
static func price(ci: CanvasItem, at: Vector2, res: String, need: int, fs := UiType.BODY, a := 1.0, deny := 0.0, brief := false) -> float:
	var have := Game.get_res(res)
	var ok := have >= need
	var w := price_w(res, need, fs, brief)
	var bg := Color(UiColors.YES_BG if ok else UiColors.NO_BG, 0.75 * a)
	if deny > 0.0 and not ok:
		bg = bg.lerp(Color(UiColors.ALARM, 0.9), deny)
	EconDraw.panel(ci, Rect2(at.x, at.y - 21.0, w, 42.0), bg, UiShape.CHIP, Color(color(res), 0.5 * a), 1)
	var ic := at + Vector2(18, 0)
	ci.draw_circle(ic, 16.0, Color(color(res).darkened(0.55), a))
	draw(ci, res, ic, 30.0, 0.0, a)
	EconDraw.text(ci, at + Vector2(37, 0), str(need) if brief else "%d/%d" % [mini(have, 9999), need], fs, Color(UiColors.MINT if ok else UiColors.PEACH, a), 3)
	return w

static func price_w(res: String, need: int, fs := UiType.BODY, brief := false) -> float:
	return 47.0 + EconDraw.text_width(str(need) if brief else "%d/%d" % [mini(Game.get_res(res), 9999), need], fs)
