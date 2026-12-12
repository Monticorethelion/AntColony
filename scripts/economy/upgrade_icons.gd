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

## Icons registered by other pieces (threat upgrades): id -> Callable(ci, c, s, lvl, a).
static var custom := {}

static func draw(ci: CanvasItem, id: String, c: Vector2, s: float, lvl: int, a := 1.0) -> void:
	match id:
		"mandibles": mandibles(ci, c, s, lvl, a)
		"jaws": jaws(ci, c, s, lvl, a)
		"loads": loads(ci, c, s, lvl, a)
		"brood": brood(ci, c, s, lvl, a)
		"lanterns": lantern(ci, c, s, lvl, a)
		"pumps": pump(ci, c, s, lvl, a)
		"nursery": nursery(ci, c, s, lvl, a)
		"armour": armour(ci, c, s, lvl, a)
		_:   # threat upgrades register their own icon (scripts/threats): custom[id] = Callable(ci, c, s, lvl, a)
			if custom.has(id):
				(custom[id] as Callable).call(ci, c, s, lvl, a)

## Light colour of the biome a Lanterns tier lights (Rustvein, Amberdeep, Sporelight, Mantle).
static func lantern_col(lvl: int) -> Color:
	return [Color("ff9a5a"), Color("ffc24a"), Color("6ff0d8"), Color("ff6a2a")][clampi(lvl - 1, 0, 3)]

## A hanging glow lantern: halo, iron cage, glowing bulb in the lit biome's own colour.
static func lantern(ci: CanvasItem, c: Vector2, s: float, lvl: int, a := 1.0) -> void:
	var g := lantern_col(lvl)
	for k in 4:
		ci.draw_circle(c + Vector2(0, 0.08 * s), (0.46 - k * 0.09) * s, Color(g, 0.1 * a))
	var iron := Color(0.2, 0.15, 0.12, a)
	ci.draw_line(c + Vector2(0, -0.46 * s), c + Vector2(0, -0.26 * s), iron, maxf(s * 0.04, 2.0))
	ci.draw_arc(c + Vector2(0, -0.48 * s), 0.06 * s, 0, TAU, 12, iron, maxf(s * 0.03, 1.5))
	var body := Rect2(c + Vector2(-0.17, -0.26) * s, Vector2(0.34, 0.5) * s)
	ci.draw_rect(body.grow(0.03 * s), Color(0.05, 0.03, 0.02, a))
	ci.draw_rect(body, Color(g.lightened(0.3), a))
	ci.draw_circle(body.get_center(), 0.1 * s, Color(1, 1, 0.92, a))
	for i in 3:
		var x := body.position.x + body.size.x * (0.2 + 0.3 * i)
		ci.draw_line(Vector2(x, body.position.y), Vector2(x, body.end.y), iron, maxf(s * 0.025, 1.5))
	ci.draw_rect(Rect2(body.position + Vector2(-0.04 * s, -0.06 * s), Vector2(body.size.x + 0.08 * s, 0.07 * s)), iron)
	ci.draw_rect(Rect2(Vector2(body.position.x - 0.04 * s, body.end.y), Vector2(body.size.x + 0.08 * s, 0.07 * s)), iron)

## An iron hand pump spouting water.
static func pump(ci: CanvasItem, c: Vector2, s: float, lvl: int, a := 1.0) -> void:
	var iron := Color(0.55, 0.4, 0.32, a)
	var dark := Color(0.05, 0.03, 0.02, a)
	var water := Color(0.45, 0.75, 1.0, a)
	ci.draw_rect(Rect2(c + Vector2(-0.16, -0.2) * s, Vector2(0.3, 0.6) * s).grow(0.03 * s), dark)
	ci.draw_rect(Rect2(c + Vector2(-0.16, -0.2) * s, Vector2(0.3, 0.6) * s), iron)
	ci.draw_rect(Rect2(c + Vector2(-0.2, 0.34) * s, Vector2(0.38, 0.1) * s), iron.darkened(0.3))
	ci.draw_line(c + Vector2(0.14, -0.08) * s, c + Vector2(0.36, -0.08) * s, dark, maxf(s * 0.1, 3.0))
	ci.draw_line(c + Vector2(0.14, -0.08) * s, c + Vector2(0.34, -0.08) * s, iron, maxf(s * 0.06, 2.0))
	ci.draw_line(c + Vector2(-0.02, -0.22) * s, c + Vector2(-0.36, -0.42) * s, dark, maxf(s * 0.07, 2.5))
	for i in 2 + lvl:
		var p := c + Vector2(0.38 + 0.04 * i, -0.02 + 0.11 * i) * s
		ci.draw_circle(p, (0.07 - 0.008 * i) * s, water)
	ci.draw_circle(c + Vector2(-0.02, 0.06) * s, 0.06 * s, Color(1, 0.9, 0.6, a))

## Royal nursery: a clutch of eggs in a woven cradle under a little crown.
static func nursery(ci: CanvasItem, c: Vector2, s: float, lvl: int, a := 1.0) -> void:
	ci.draw_circle(c + Vector2(0, 0.06 * s), 0.46 * s, Color(1, 0.85, 0.5, 0.1 * a))
	var ol := Color(0.06, 0.04, 0.03, a)
	var eggs := [Vector2(-0.17, 0.04), Vector2(0.17, 0.04), Vector2(0.0, -0.06)]
	for k in 3:
		var ep: Vector2 = c + eggs[k] * s
		ci.draw_set_transform(ep, (k - 1) * 0.25, Vector2(0.72, 1.0))
		ci.draw_circle(Vector2.ZERO, 0.16 * s + 2.5, ol)
		ci.draw_circle(Vector2.ZERO, 0.16 * s, Color(0.98, 0.95, 0.86, a))
		ci.draw_circle(Vector2(-0.05, -0.06) * s, 0.04 * s, Color(1, 1, 1, a))
		ci.draw_set_transform(Vector2.ZERO)
	# the cradle: a bowl over the eggs' lower half, with weave lines
	var bowl := PackedVector2Array()
	for i in 13:
		var ang := PI * float(i) / 12.0
		bowl.append(c + Vector2(cos(ang) * 0.42, 0.1 + sin(ang) * 0.3) * s)
	for o in Geometry2D.offset_polygon(bowl, s * 0.03):
		ci.draw_colored_polygon(o, ol)
	ci.draw_colored_polygon(bowl, Color(0.62, 0.42, 0.24, a))
	for i in 3:
		var y := (0.16 + 0.08 * i) * s
		ci.draw_line(c + Vector2(-0.36 + 0.06 * i, y / s) * s, c + Vector2(0.36 - 0.06 * i, y / s) * s, Color(0.42, 0.27, 0.14, a), maxf(s * 0.025, 1.5))
	# crown pips: one point per tier
	var cr := c + Vector2(0, -0.36 * s)
	var n := maxi(lvl, 1) + 2
	var pts := PackedVector2Array([cr + Vector2(-0.18, 0.08) * s])
	for i in n:
		var fx := -0.18 + 0.36 * float(i) / float(n - 1)
		pts.append(cr + Vector2(fx, -0.08 if i % 2 == 0 else 0.0) * s)
	pts.append(cr + Vector2(0.18, 0.08) * s)
	ci.draw_colored_polygon(pts, Color(1, 0.8, 0.3, a))

## Chitin armour: a ridged shield plate.
static func armour(ci: CanvasItem, c: Vector2, s: float, lvl: int, a := 1.0) -> void:
	var pts := PackedVector2Array([c + Vector2(-0.34, -0.36) * s, c + Vector2(0.34, -0.36) * s, c + Vector2(0.3, 0.08) * s,
		c + Vector2(0, 0.44) * s, c + Vector2(-0.3, 0.08) * s])
	for o in Geometry2D.offset_polygon(pts, s * 0.04):
		ci.draw_colored_polygon(o, Color(0.05, 0.03, 0.02, a))
	ci.draw_colored_polygon(pts, Color(0.45, 0.28, 0.2, a))
	var col := tier_col(lvl)
	for i in 3:
		var y := (-0.24 + 0.17 * i) * s
		var hw := (0.28 - 0.06 * i) * s
		ci.draw_line(c + Vector2(-hw, y), c + Vector2(0, y + 0.08 * s), Color(col, a), maxf(s * 0.05, 2.0))
		ci.draw_line(c + Vector2(hw, y), c + Vector2(0, y + 0.08 * s), Color(col, a), maxf(s * 0.05, 2.0))
	ci.draw_line(c + Vector2(-0.22, -0.3) * s, c + Vector2(-0.1, -0.3) * s, Color(1, 1, 1, 0.5 * a), maxf(s * 0.03, 1.5))
