class_name AntArt
## Procedural ant art used by the evolution UI and the brood chamber.
## draw_profile(): side-view portrait whose proportions come from Castes art params, so every caste has
## a distinct silhouette (soldier = huge head + shears, digger = stocky + scoop jaws, carrier = swollen
## gaster on stilts, diver = sleek with an air film). draw_badge(): small round caste glyph.

## Extra transform applied under every profile (draw_profile sets its own transform, which would
## otherwise replace a caller's draw_set_transform). Set it, draw, then reset to IDENTITY.
static var base_xf := Transform2D.IDENTITY

const QUEEN_ART := {"head": 0.30, "jaw": 0.16, "jaw_curve": 0.5, "thorax": 0.80, "gaster": 0.80, "legs": 0.62, "bulk": 1.15, "stance": 0.50}

static func ellipse_pts(c: Vector2, rx: float, ry: float, rot := 0.0, n := 24, ex := 2.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var cr := cos(rot)
	var sr := sin(rot)
	for i in n:
		var a := TAU * i / n
		var ca := cos(a)
		var sa := sin(a)
		# superellipse: exponent > 2 squares the shape off (used for the soldier's helmet head)
		var x := signf(ca) * pow(absf(ca), 2.0 / ex) * rx
		var y := signf(sa) * pow(absf(sa), 2.0 / ex) * ry
		pts.append(c + Vector2(x * cr - y * sr, x * sr + y * cr))
	return pts

static func _blob(ci: ShapeBatch, pts: PackedVector2Array, fill: Color, outline: Color, ow: float) -> void:
	ci.draw_colored_polygon(pts, fill)
	if ow > 0.0:
		var closed := pts.duplicate()
		closed.append(pts[0])
		ci.draw_polyline(closed, outline, ow, true)

## Tapered curved limb/jaw polygon along a quadratic bezier.
static func _tapered(a: Vector2, ctrl: Vector2, b: Vector2, w0: float, w1: float, n := 8) -> PackedVector2Array:
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in n + 1:
		var u := float(i) / n
		var p := a.lerp(ctrl, u).lerp(ctrl.lerp(b, u), u)
		var d := (ctrl - a).lerp(b - ctrl, u).normalized()
		var nrm := Vector2(-d.y, d.x)
		var w := lerpf(w0, w1, u) * 0.5
		left.append(p + nrm * w)
		right.append(p - nrm * w)
	right.reverse()
	left.append_array(right)
	return left

static func draw_caste(ci, ground: Vector2, s: float, id: String, t := 0.0, reveal := 1.0, sil := Color(0.08, 0.06, 0.06), walk := -1.0, flip := false) -> void:
	var d := Castes.info(id)
	draw_profile(ci, ground, s, art_for(id), d["color"], d["accent"], id, t, reveal, sil, walk, flip)

## Art proportions of a caste including visible trait features (Shield Head adds the face plate).
static func art_for(id: String) -> Dictionary:
	var art: Dictionary = Castes.info(id)["art"]
	if id == "soldier" and Castes.is_unlocked("shield_head"):
		art = art.duplicate()
		art["shield"] = true
	return art

## ground: point on the floor under the thorax. s: pixels per ant unit (~body length 2.6 units).
## reveal 0 = flat silhouette (locked), 1 = full colour. walk < 0 = idle pose, else gait phase (radians).
static func draw_profile(on, ground: Vector2, s: float, art: Dictionary, base: Color, accent: Color,
		kind: String, t := 0.0, reveal := 1.0, sil := Color(0.08, 0.06, 0.06), walk := -1.0, flip := false) -> void:
	var xf := Transform2D(0.0, Vector2(-s if flip else s, s), 0.0, ground)
	var ci: ShapeBatch = on if on is ShapeBatch else ShapeBatch.new(on)
	if ci != on:
		on.draw_set_transform_matrix(Transform2D.IDENTITY)
	ci.draw_set_transform_matrix(base_xf * xf)
	var col := sil.lerp(base, reveal)
	var far := sil.lerp(base.darkened(0.35), reveal)
	var line := sil.lerp(base.darkened(0.7), reveal)
	var hi := Color(1, 1, 1, 0.2 * reveal)
	var ow := 0.03
	var bulk: float = art["bulk"]
	var h: float = art["stance"]
	var tl: float = art["thorax"]
	var g: float = art["gaster"]
	var hr: float = art["head"]
	var legs: float = art["legs"]
	var breathe := sin(t * 2.2) * 0.01
	var thc := Vector2(0, -h + breathe)
	var hc := thc + Vector2(tl * 0.5 + 0.04 + hr * 0.92, -0.04 - hr * 0.22 + sin(t * 1.3) * 0.008)
	var pet := thc + Vector2(-tl * 0.5 - 0.06, 0.03)
	var grx := g * 1.12
	var gry := g * 0.86 * sqrt(bulk)
	var gc := pet + Vector2(-0.07 - grx * 0.95, 0.02 - breathe)
	var hip_y := thc.y + tl * 0.22 * bulk
	var hips := [Vector2(thc.x + tl * 0.28, hip_y), Vector2(thc.x - tl * 0.02, hip_y + 0.02), Vector2(thc.x - tl * 0.3, hip_y)]

	# far side (darker, slightly offset up/back): legs, antenna, mandible
	_legs(ci, hips, legs, far, bulk, kind, walk + PI if walk >= 0.0 else -1.0, Vector2(0.07, -0.025), true)
	_antenna(ci, hc + Vector2(-0.04, -0.02), hr, t + 0.7, far)
	_jaw(ci, hc, hr, art, far, far, kind, Vector2(0.04, -0.03), t)

	# gaster with tergite bands
	var gpts := ellipse_pts(gc, grx, gry, -0.12, 30)
	_blob(ci, gpts, col, line, ow)
	if kind == "carrier":
		ci.draw_colored_polygon(ellipse_pts(gc + Vector2(0.03, 0.01), grx * 0.82, gry * 0.72, -0.12, 24), Color(accent, 0.45 * reveal))
		_bands(ci, gc, grx, gry, Color(accent.lightened(0.3), 0.8 * reveal), 0.045)
	else:
		_bands(ci, gc, grx, gry, Color(line, 0.5), 0.028)
	ci.draw_colored_polygon(ellipse_pts(gc + Vector2(grx * 0.12, -gry * 0.52), grx * 0.55, gry * 0.18, -0.2, 14), hi)
	# petiole: waist node with a small scale on top
	_blob(ci, ellipse_pts(pet, 0.085, 0.1 * bulk, 0.0, 12), col, line, ow)
	ci.draw_colored_polygon(PackedVector2Array([pet + Vector2(-0.06, -0.06), pet + Vector2(0.0, -0.2 * bulk), pet + Vector2(0.06, -0.06)]), col)
	# thorax: propodeum + raised pronotum hump
	_blob(ci, ellipse_pts(thc, tl * 0.5, tl * 0.24 * bulk, 0.08, 24), col, line, ow)
	_blob(ci, ellipse_pts(thc + Vector2(tl * 0.17, -tl * 0.07 * bulk), tl * 0.3, tl * 0.24 * bulk, -0.15, 20), col, line, ow)
	ci.draw_colored_polygon(ellipse_pts(thc + Vector2(tl * 0.12, -tl * 0.2 * bulk), tl * 0.2, tl * 0.06, -0.2, 12), hi)
	if kind == "soldier":
		for sx in [-0.3, -0.08]:
			var b := thc + Vector2(sx * tl, -tl * 0.2 * bulk)
			ci.draw_colored_polygon(PackedVector2Array([b + Vector2(-0.06, 0.04), b + Vector2(-0.13, -0.2), b + Vector2(0.06, 0.03)]), col)
	if kind == "queen":
		# wing scars
		ci.draw_colored_polygon(ellipse_pts(thc + Vector2(-0.05, -tl * 0.3), 0.26, 0.07, -0.35, 12), Color(1, 1, 1, 0.22 * reveal))
	# head
	var hex := 3.4 if kind == "soldier" else 2.0
	_blob(ci, ellipse_pts(hc, hr * 1.04, hr * 0.86, 0.22, 30, hex), col, line, ow)
	if kind == "soldier":
		ci.draw_arc(hc + Vector2(-hr * 0.35, 0.0), hr * 0.75, -PI * 0.45, PI * 0.1, 10, Color(line, 0.55), 0.03, true)
		if art.get("shield", false):
			_shield_plate(ci, hc, hr, col, accent, line, reveal)
	ci.draw_colored_polygon(ellipse_pts(hc + Vector2(-hr * 0.12, -hr * 0.5), hr * 0.5, hr * 0.15, 0.0, 14), hi)
	var eye := hc + Vector2(hr * 0.3, -hr * 0.16)
	ci.draw_circle(eye, maxf(0.06, hr * 0.17), sil.lerp(Color(0.06, 0.04, 0.04), reveal))
	ci.draw_circle(eye + Vector2(0.02, -0.025), maxf(0.02, hr * 0.06), Color(1, 1, 1, 0.85 * reveal))
	# near side
	_jaw(ci, hc, hr, art, col, line, kind, Vector2.ZERO, t)
	_antenna(ci, hc, hr, t, col)
	_legs(ci, hips, legs, col, bulk, kind, walk, Vector2.ZERO, false)
	if kind == "diver":
		# plastron: silvery air film hugging gaster and thorax, with rising bubbles
		var film := ellipse_pts(gc + Vector2(-0.02, 0.0), grx * 1.22, gry * 1.3, -0.12, 30)
		ci.draw_colored_polygon(film, Color(0.85, 0.97, 1.0, 0.28 * reveal))
		ci.draw_colored_polygon(ellipse_pts(gc + Vector2(grx * 0.1, -gry * 0.75), grx * 0.6, gry * 0.18, -0.2, 14), Color(1, 1, 1, 0.55 * reveal))
		film.append(film[0])
		ci.draw_polyline(film, Color(accent, 0.9 * reveal), 0.05, true)
		var film2 := ellipse_pts(thc + Vector2(0.05, -0.04), tl * 0.62, tl * 0.36 * bulk, 0.0, 22)
		film2.append(film2[0])
		ci.draw_polyline(film2, Color(accent, 0.45 * reveal), 0.03, true)
		for i in 4:
			var ph := fmod(t * 0.6 + i * 0.27, 1.0)
			var bp := gc + Vector2(-grx * 0.4 + i * 0.2, -gry * 1.2 - ph * 0.8)
			ci.draw_arc(bp, 0.05 + 0.03 * float(i % 2), 0, TAU, 10, Color(accent, (1.0 - ph) * reveal), 0.022, true)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	if ci != on:
		ci.flush()

## Shield Head trait: the front of the soldier's head is a flat, thick armoured disc (seen edge-on in
## profile) with a bright rim and ridges, so it reads as a door that plugs a tunnel mouth.
static func _shield_plate(ci: ShapeBatch, hc: Vector2, hr: float, col: Color, accent: Color, line: Color, reveal: float) -> void:
	var x0 := hc.x + hr * 0.62
	var x1 := hc.x + hr * 1.02
	var y0 := hc.y - hr * 1.12
	var y1 := hc.y + hr * 0.78
	var plate := PackedVector2Array([Vector2(x0, y0 + hr * 0.12), Vector2(x0 + hr * 0.12, y0), Vector2(x1, y0 + hr * 0.08),
		Vector2(x1 + hr * 0.05, (y0 + y1) * 0.5), Vector2(x1, y1 - hr * 0.08), Vector2(x0 + hr * 0.12, y1), Vector2(x0, y1 - hr * 0.12)])
	var fill := col.darkened(0.25).lerp(accent.darkened(0.45), 0.35 * reveal)
	_blob(ci, plate, fill, line, 0.03)
	# polished rim along the outer face and two growth ridges
	ci.draw_line(Vector2(x1 - hr * 0.02, y0 + hr * 0.12), Vector2(x1 + hr * 0.02, y1 - hr * 0.12), Color(accent.lightened(0.35), 0.9 * reveal), 0.045, true)
	for k in 2:
		var xx := lerpf(x0, x1, 0.35 + k * 0.25)
		ci.draw_line(Vector2(xx, y0 + hr * 0.2), Vector2(xx, y1 - hr * 0.2), Color(line, 0.55), 0.022, true)
	ci.draw_circle(Vector2(lerpf(x0, x1, 0.6), y0 + hr * 0.35), hr * 0.07, Color(1, 1, 1, 0.45 * reveal))

## Curved tergite seams across the gaster.
static func _bands(ci: ShapeBatch, gc: Vector2, rx: float, ry: float, col: Color, w: float) -> void:
	for k in 3:
		var bx := rx * (0.35 - k * 0.32)
		var span := ry * sqrt(maxf(0.0, 1.0 - pow(bx / rx, 2))) * 0.92
		var pts := PackedVector2Array()
		for i in 7:
			var u := (i / 6.0) * 2.0 - 1.0
			pts.append(gc + Vector2(bx - (1.0 - u * u) * rx * 0.12, u * span).rotated(0.0))
		ci.draw_polyline(pts, col, w, true)

static func _jaw(ci: ShapeBatch, hc: Vector2, hr: float, art: Dictionary, col: Color, line: Color, kind: String, off: Vector2, t: float) -> void:
	var L: float = art["jaw"]
	var cv: float = art["jaw_curve"]
	var b := hc + Vector2(hr * 0.8, hr * 0.38) + off
	if kind == "digger":
		# huge shovel jaws: broad blades curving down and forward, flat cutting edge
		var tip := b + Vector2(L * 0.75, L * 0.62)
		var poly := _tapered(b, b + Vector2(L * 0.85, -L * 0.05), tip, L * 0.36, L * 0.16, 12)
		_blob(ci, poly, col, line, 0.025)
		ci.draw_line(tip + Vector2(-L * 0.12, -L * 0.04), tip + Vector2(L * 0.08, L * 0.02), line, 0.03, true)
		return
	var open: float = art.get("jaw_open", 0.07 * sin(t * 1.7)) if kind == "soldier" else 0.0
	var tip2 := b + Vector2(L * (1.0 - 0.3 * cv), L * (0.12 + 0.5 * cv) + open)
	var ctrl := b + Vector2(L * 0.9, -L * 0.18 + open)
	_blob(ci, _tapered(b, ctrl, tip2, 0.05 + L * 0.2, 0.012, 12), col, line, 0.022)
	if kind == "soldier":
		for i in 4:
			var u := 0.25 + i * 0.16
			var p := b.lerp(ctrl, u).lerp(ctrl.lerp(tip2, u), u)
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-0.035, 0.02), p + Vector2(0.03, 0.02), p + Vector2(-0.02, 0.1)]), col)

static func _antenna(ci: ShapeBatch, hc: Vector2, hr: float, t: float, col: Color) -> void:
	var base := hc + Vector2(hr * 0.5, -hr * 0.5)
	var wig := sin(t * 3.1) * 0.1 + sin(t * 7.3) * 0.04
	var elbow := base + Vector2.from_angle(-1.35 + wig * 0.4) * (0.16 + hr * 0.45)
	var tip := elbow + Vector2.from_angle(-0.45 + wig) * 0.46
	ci.draw_polyline(PackedVector2Array([base, elbow]), col, 0.045, true)
	var mid := elbow.lerp(tip, 0.5) + Vector2(0, -0.03)
	ci.draw_polyline(PackedVector2Array([elbow, mid, tip]), col, 0.035, true)
	ci.draw_circle(tip, 0.04, col)

static func _legs(ci: ShapeBatch, hips: Array, L: float, col: Color, bulk: float, kind: String, walk: float, off: Vector2, _far: bool) -> void:
	var reach := [0.8, 0.08, -0.9]
	for i in 3:
		var hip: Vector2 = hips[i] + off
		var ph := 0.0
		var lift := 0.0
		if walk >= 0.0:
			var w := walk + (PI if i == 1 else 0.0)
			ph = sin(w) * 0.2
			lift = maxf(0.0, cos(w)) * 0.1
		var foot := Vector2(hip.x + reach[i] * L + ph, off.y - lift)
		var knee := Vector2(lerpf(hip.x, foot.x, 0.55), hip.y - L * 0.26)
		var w0 := 0.05 * bulk
		if kind == "digger" and i == 0:
			w0 = 0.1 * bulk
		ci.draw_line(hip, knee, col, w0, true)
		ci.draw_line(knee, foot, col, w0 * 0.75, true)
		ci.draw_circle(knee, w0 * 0.5, col)
		ci.draw_line(foot, foot + Vector2(0.09 * signf(reach[i] + 0.01), 0.0), col, w0 * 0.5, true)
		if kind == "diver" and i == 2:
			var mid := knee.lerp(foot, 0.55)
			ci.draw_colored_polygon(ellipse_pts(mid, 0.15, 0.045, (foot - knee).angle(), 12), col)

## Round caste badge with a glyph, readable at small sizes (world markers, chips).
static func draw_badge(on, c: Vector2, id: String, r: float, alpha := 1.0) -> void:
	var ci: ShapeBatch = on if on is ShapeBatch else ShapeBatch.new(on)
	var d := Castes.info(id)
	var base: Color = d["color"]
	var acc: Color = d["accent"]
	ci.draw_circle(c, r + maxf(1.0, r * 0.14), Color(0.05, 0.03, 0.02, 0.85 * alpha))
	ci.draw_circle(c, r, Color(base.lightened(0.1), alpha))
	ci.draw_arc(c, r, 0, TAU, 24, Color(acc, alpha), maxf(1.0, r * 0.16), true)
	var w := Color(1, 0.96, 0.88, alpha)
	var lw := maxf(1.0, r * 0.18)
	match id:
		"worker":
			for k in 3:
				ci.draw_circle(c + Vector2((k - 1) * r * 0.42, 0), r * (0.2 if k != 1 else 0.15), w)
		"soldier":
			ci.draw_arc(c + Vector2(-r * 0.2, r * 0.05), r * 0.5, -1.2, 1.2, 8, w, lw, true)
			ci.draw_arc(c + Vector2(r * 0.2, r * 0.05), r * 0.5, PI - 1.2, PI + 1.2, 8, w, lw, true)
		"digger":
			ci.draw_line(c + Vector2(-r * 0.45, r * 0.45), c + Vector2(r * 0.2, -r * 0.2), w, lw, true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(r * 0.05, -r * 0.55), c + Vector2(r * 0.55, -r * 0.05), c + Vector2(r * 0.4, -r * 0.5)]), w)
		"carrier":
			ci.draw_rect(Rect2(c - Vector2(r * 0.42, r * 0.3), Vector2(r * 0.84, r * 0.66)), w, false, lw)
			ci.draw_line(c + Vector2(0, -r * 0.3), c + Vector2(0, -r * 0.55), w, lw, true)
		"diver":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r * 0.6), c + Vector2(r * 0.36, r * 0.05), c + Vector2(0, r * 0.45), c + Vector2(-r * 0.36, r * 0.05)]), w)
	if ci != on:
		ci.flush()

## Horizontal extent (min_x, max_x) of a profile in ant units, used to centre portraits.
static func span_x(art: Dictionary) -> Vector2:
	var tl: float = art["thorax"]
	var g: float = art["gaster"]
	var hr: float = art["head"]
	var rear := -tl * 0.5 - 0.13 - g * 2.2
	var front := tl * 0.5 + 0.04 + hr * 1.9 + float(art["jaw"]) * 0.8
	return Vector2(rear, front)
