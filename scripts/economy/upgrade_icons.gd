class_name EconUpgradeIcons
## Procedural icons for upgrade cards and the shop button. Coordinates are unit space mapped by c + p*s.

static func _map(pts: Array, c: Vector2, s: float, flip := false) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Vector2 in pts:
		out.append(c + Vector2(-p.x if flip else p.x, p.y) * s)
	if flip:
		out.reverse()
	return out

## One curved mandible (right side), tip pointing up-left, with teeth on the inner edge.
const PINCER := [Vector2(0.06, 0.42), Vector2(0.27, 0.3), Vector2(0.4, 0.06), Vector2(0.38, -0.18),
	Vector2(0.26, -0.36), Vector2(0.06, -0.46), Vector2(0.02, -0.42), Vector2(0.14, -0.3),
	Vector2(0.1, -0.24), Vector2(0.2, -0.17), Vector2(0.15, -0.1), Vector2(0.23, -0.02),
	Vector2(0.18, 0.06), Vector2(0.21, 0.14), Vector2(0.08, 0.26)]
const PINCER_HI := [Vector2(0.27, 0.22), Vector2(0.34, 0.04), Vector2(0.32, -0.16), Vector2(0.24, -0.3),
	Vector2(0.27, -0.14), Vector2(0.28, 0.06)]

static func tier_col(lvl: int) -> Color:
	return EconLockOverlay.tier_color(clampi(lvl, 1, 3))

static func mandibles(ci: CanvasItem, c: Vector2, s: float, lvl: int, a := 1.0) -> void:
	var col := tier_col(lvl)
	col.a = a
	var dark := Color(0.06, 0.04, 0.03, 0.95 * a)
	for flip in [false, true]:
		var poly := _map(PINCER, c + Vector2(0, 0.02 * s), s, flip)
		for o in Geometry2D.offset_polygon(poly, s * 0.035):
			ci.draw_colored_polygon(o, dark)
	for flip in [false, true]:
		ci.draw_colored_polygon(_map(PINCER, c + Vector2(0, 0.02 * s), s, flip), col)
		var hi := col.lightened(0.35)
		ci.draw_colored_polygon(_map(PINCER_HI, c + Vector2(0, 0.02 * s), s, flip), hi)
	# head stub between the jaws
	ci.draw_circle(c + Vector2(0, 0.5 * s), 0.17 * s, dark)
	ci.draw_circle(c + Vector2(0, 0.5 * s), 0.13 * s, Color(0.25, 0.16, 0.1, a))
	# tier pips on the head
	for i in lvl:
		ci.draw_circle(c + Vector2((i - (lvl - 1) * 0.5) * 0.09 * s, 0.47 * s), 0.03 * s, Color(1, 0.95, 0.8, a))

static func jaws(ci: CanvasItem, c: Vector2, s: float, lvl: int, a := 1.0) -> void:
	# impact star behind a pair of short thick jaws
	var star := PackedVector2Array()
	for i in 16:
		var r := (0.46 if i % 2 == 0 else 0.24) * s
		var ang := i * TAU / 16.0 + 0.2
		star.append(c + Vector2(0.06 * s, -0.12 * s) + Vector2(cos(ang), sin(ang)) * r)
	ci.draw_colored_polygon(star, Color(1, 0.62, 0.2, 0.85 * a))
	mandibles(ci, c + Vector2(0, 0.08 * s), s * 0.78, maxi(lvl, 1), a)
	for i in 3:
		var y := (-0.2 + i * 0.16) * s
		ci.draw_line(c + Vector2(-0.48 * s, y), c + Vector2(-0.33 * s, y + 0.03 * s), Color(1, 0.9, 0.7, 0.8 * a), maxf(s * 0.035, 2.0))

static func loads(ci: CanvasItem, c: Vector2, s: float, lvl: int, a := 1.0) -> void:
	var body := Color(0.62, 0.42, 0.3, a)
	var base := c + Vector2(0, 0.28 * s)
	# stacked bundle on the ant's back: one more item per level
	var items := ["dirt", "stone", "sugar", "iron"]
	for i in mini(lvl + 1, 4):
		EconIcons.draw(ci, items[i], base + Vector2(-0.04 * s + (i % 2) * 0.08 * s, -0.2 * s - i * 0.2 * s), 0.34 * s, (i % 2) * 0.3 - 0.15, a)
	# side-view ant: gaster, petiole, thorax, head, legs (dark outline first)
	var ol := Color(0.05, 0.03, 0.02, a)
	ci.draw_circle(base + Vector2(-0.28 * s, 0.05 * s), 0.15 * s + 3.0, ol)
	ci.draw_circle(base + Vector2(0.0, 0.03 * s), 0.11 * s + 3.0, ol)
	ci.draw_circle(base + Vector2(0.25 * s, 0.0), 0.1 * s + 3.0, ol)
	ci.draw_circle(base + Vector2(-0.28 * s, 0.05 * s), 0.15 * s, body)
	ci.draw_circle(base + Vector2(0.0, 0.03 * s), 0.11 * s, body)
	ci.draw_circle(base + Vector2(0.25 * s, 0.0), 0.1 * s, body)
	for i in 3:
		var lx := (-0.08 + i * 0.1) * s
		ci.draw_line(base + Vector2(lx, 0.06 * s), base + Vector2(lx - 0.08 * s, 0.2 * s), body, maxf(s * 0.03, 1.5))
	ci.draw_line(base + Vector2(0.32 * s, -0.04 * s), base + Vector2(0.44 * s, -0.16 * s), body, maxf(s * 0.025, 1.5))

static func brood(ci: CanvasItem, c: Vector2, s: float, _lvl: int, a := 1.0) -> void:
	var pale := Color(0.97, 0.94, 0.85, a)
	var seg := Color(0.75, 0.68, 0.55, a)
	var spots := [Vector2(-0.2, 0.12), Vector2(0.18, 0.16), Vector2(0.0, -0.14)]
	for i in 3:
		var p: Vector2 = c + spots[i] * s
		var rot := i * 1.3 + 0.4
		# larva: a fat curled grub, drawn as a short arc of circles
		for k in 5:
			var ang := rot + k * 0.42
			var r := (0.11 - k * 0.012) * s
			ci.draw_circle(p + Vector2(cos(ang), sin(ang)) * 0.1 * s, r + 0.02 * s, Color(0.06, 0.04, 0.03, a))
		for k in 5:
			var ang2 := rot + k * 0.42
			var r2 := (0.11 - k * 0.012) * s
			var q := p + Vector2(cos(ang2), sin(ang2)) * 0.1 * s
			ci.draw_circle(q, r2, pale)
			ci.draw_arc(q, r2 * 0.8, ang2 + 1.2, ang2 + 2.2, 5, seg, maxf(s * 0.012, 1.0))
	var pc := Vector2(0.34, -0.32) * s + c
	ci.draw_circle(pc, 0.13 * s, Color(0.45, 0.75, 0.35, a))
	ci.draw_line(pc + Vector2(-0.07 * s, 0), pc + Vector2(0.07 * s, 0), Color(1, 1, 1, a), maxf(s * 0.04, 2.0))
	ci.draw_line(pc + Vector2(0, -0.07 * s), pc + Vector2(0, 0.07 * s), Color(1, 1, 1, a), maxf(s * 0.04, 2.0))

static func draw(ci: CanvasItem, id: String, c: Vector2, s: float, lvl: int, a := 1.0) -> void:
	match id:
		"mandibles": mandibles(ci, c, s, lvl, a)
		"jaws": jaws(ci, c, s, lvl, a)
		"loads": loads(ci, c, s, lvl, a)
		"brood": brood(ci, c, s, lvl, a)
