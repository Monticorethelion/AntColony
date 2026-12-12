class_name BThreatArt
## Procedural icons for the deep threats VI..X (THREATS B): threat glyphs (chip, card), build icons
## (Menu > Build) and shop upgrade icons (EconUpgradeIcons.custom). Each draws centred at c, ~s across.

static func _w(s: float, k := 0.08) -> float:
	return maxf(1.5, s * k)

# ------------------------------------------------------------------ VI cave-ins

static func cavein_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	var rock := Color("b8a8ee")
	var dark := Color(0.08, 0.05, 0.12)
	# a broken roof slab: two halves tipping in, a jagged crack, blocks falling below
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.48, -0.42) * s, c + Vector2(-0.04, -0.42) * s,
		c + Vector2(-0.1, -0.2) * s, c + Vector2(-0.48, -0.26) * s]), rock)
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0.04, -0.42) * s, c + Vector2(0.48, -0.42) * s,
		c + Vector2(0.48, -0.26) * s, c + Vector2(0.1, -0.16) * s]), rock)
	ci.draw_polyline(PackedVector2Array([c + Vector2(0, -0.46) * s, c + Vector2(-0.06, -0.32) * s, c + Vector2(0.04, -0.24) * s, c + Vector2(-0.02, -0.12) * s]), dark, _w(s, 0.05))
	for e: Array in [[Vector2(-0.14, 0.02), 0.13], [Vector2(0.12, 0.16), 0.11], [Vector2(-0.02, 0.36), 0.15]]:
		var p: Vector2 = c + (e[0] as Vector2) * s
		var h: float = float(e[1]) * s
		ci.draw_rect(Rect2(p - Vector2(h, h) * 0.5, Vector2(h, h)), Color("f0e4c8"))
		ci.draw_rect(Rect2(p - Vector2(h, h) * 0.5, Vector2(h, h)), dark, false, maxf(1.0, s * 0.025))
	for x: float in [-0.3, 0.3]:
		ci.draw_line(c + Vector2(x, -0.1) * s, c + Vector2(x, 0.06) * s, Color(1, 1, 1, 0.6), _w(s, 0.03))

static func prop_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	ci.draw_rect(Rect2(c + Vector2(-0.42, -0.44) * s, Vector2(0.84, 0.12) * s), Color("6a6288"))
	ci.draw_line(c + Vector2(0, -0.32) * s, c + Vector2(0, 0.4) * s, Color(0.18, 0.11, 0.06), _w(s, 0.2))
	ci.draw_line(c + Vector2(0, -0.32) * s, c + Vector2(0, 0.4) * s, Color("c89a5a"), _w(s, 0.13))
	ci.draw_rect(Rect2(c + Vector2(-0.2, -0.33) * s, Vector2(0.4, 0.07) * s), Color("8a6a3a"))
	ci.draw_rect(Rect2(c + Vector2(-0.2, 0.36) * s, Vector2(0.4, 0.07) * s), Color("8a6a3a"))
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.08, -0.26) * s, c + Vector2(0.08, -0.26) * s, c + Vector2(0, -0.12) * s]), Color("c8b8ff"))

static func shoring_icon(ci: CanvasItem, c: Vector2, s: float, lvl: int, a := 1.0) -> void:
	ci.draw_rect(Rect2(c + Vector2(-0.44, -0.4) * s, Vector2(0.88, 0.14) * s), Color(0.42, 0.38, 0.55, a))
	var wood := Color(0.78, 0.6, 0.35, a)
	ci.draw_line(c + Vector2(-0.4, -0.24) * s, c + Vector2(0.4, -0.24) * s, wood, _w(s, 0.08))
	for x: float in [-0.3, 0.0, 0.3]:
		ci.draw_line(c + Vector2(x - 0.12, -0.24) * s, c + Vector2(x, -0.08) * s, wood, _w(s, 0.05))
		ci.draw_line(c + Vector2(x + 0.12, -0.24) * s, c + Vector2(x, -0.08) * s, wood, _w(s, 0.05))
		ci.draw_line(c + Vector2(x, -0.08) * s, c + Vector2(x, 0.4) * s, wood, _w(s, 0.07))
	if lvl >= 2:
		ci.draw_line(c + Vector2(-0.4, 0.14) * s, c + Vector2(0.4, 0.14) * s, Color(0.95, 0.85, 0.5, a), _w(s, 0.06))

# ------------------------------------------------------------------ VII bone mites

static func mite(ci: CanvasItem, p: Vector2, r: float, col: Color, ang := 0.0) -> void:
	for i in 4:
		for sd: float in [-1.0, 1.0]:
			var la := ang + sd * (0.6 + i * 0.32)
			ci.draw_line(p, p + Vector2(cos(la), sin(la)) * r * 1.8, Color(col.darkened(0.4), col.a), maxf(1.0, r * 0.28))
	ci.draw_circle(p, r, col)
	ci.draw_circle(p + Vector2(cos(ang), sin(ang)) * r * 0.9, r * 0.5, col.darkened(0.25))
	ci.draw_circle(p + Vector2(-0.3, -0.35) * r, r * 0.3, Color(1, 1, 1, 0.5 * col.a))

static func mites_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	# a bone with mites on it
	var bone := Color("e8dcc0")
	ci.draw_line(c + Vector2(-0.32, 0.22) * s, c + Vector2(0.32, -0.22) * s, bone, _w(s, 0.14))
	for e: Vector2 in [Vector2(-0.32, 0.22), Vector2(0.32, -0.22)]:
		ci.draw_circle(c + (e + Vector2(-0.06, -0.06)) * s, 0.09 * s, bone)
		ci.draw_circle(c + (e + Vector2(0.06, 0.06)) * s, 0.09 * s, bone)
	mite(ci, c + Vector2(-0.16, -0.2) * s, 0.1 * s, Color("d0c8a0"), 0.8)
	mite(ci, c + Vector2(0.2, 0.22) * s, 0.1 * s, Color("d0c8a0"), -2.0)
	mite(ci, c + Vector2(0.02, 0.02) * s, 0.08 * s, Color("ff9a6a"), 2.4)

static func larder_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	var pot := Color("b8a888")
	ci.draw_rect(Rect2(c + Vector2(-0.3, -0.18) * s, Vector2(0.6, 0.56) * s), pot)
	ci.draw_circle(c + Vector2(0, 0.08) * s, 0.12 * s, Color("f4efd8"))
	ci.draw_rect(Rect2(c + Vector2(-0.38, -0.32) * s, Vector2(0.76, 0.14) * s), Color("8a6a3a"))
	ci.draw_rect(Rect2(c + Vector2(-0.06, -0.42) * s, Vector2(0.12, 0.1) * s), Color("8a6a3a"))
	ci.draw_line(c + Vector2(-0.3, 0.38) * s, c + Vector2(0.3, 0.38) * s, Color(0, 0, 0, 0.4), _w(s, 0.05))

static func pit_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	ci.draw_rect(Rect2(c + Vector2(-0.46, -0.06) * s, Vector2(0.92, 0.48) * s), Color("8a7a60"))
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.3, -0.06) * s, c + Vector2(0.3, -0.06) * s, c + Vector2(0.18, 0.32) * s, c + Vector2(-0.18, 0.32) * s]), Color(0.08, 0.05, 0.03))
	for x: float in [-0.12, 0.0, 0.12]:
		ci.draw_colored_polygon(PackedVector2Array([c + Vector2(x - 0.04, 0.32) * s, c + Vector2(x + 0.04, 0.32) * s, c + Vector2(x, 0.14) * s]), Color("e8dcc0"))
	mite(ci, c + Vector2(0.0, -0.26) * s, 0.09 * s, Color("d0c8a0"), 1.57)

static func repellent_icon(ci: CanvasItem, c: Vector2, s: float, _lvl := 1, a := 1.0) -> void:
	for k in 3:
		ci.draw_arc(c + Vector2(0, -0.05) * s, (0.22 + k * 0.1) * s, PI * 1.1, PI * 1.9, 10, Color(0.6, 1, 0.55, (0.7 - k * 0.2) * a), _w(s, 0.04))
	ci.draw_rect(Rect2(c + Vector2(-0.14, -0.04) * s, Vector2(0.28, 0.44) * s), Color(0.45, 0.75, 0.35, a))
	ci.draw_rect(Rect2(c + Vector2(-0.08, -0.14) * s, Vector2(0.16, 0.1) * s), Color(0.55, 0.4, 0.25, a))
	ci.draw_line(c + Vector2(-0.3, 0.42) * s, c + Vector2(0.3, 0.02) * s, Color(1, 0.4, 0.3, a), _w(s, 0.06))

# ------------------------------------------------------------------ VIII pressure breaches

static func breach_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	ci.draw_rect(Rect2(c + Vector2(-0.46, -0.44) * s, Vector2(0.3, 0.88) * s), Color("2e4a52"))
	ci.draw_polyline(PackedVector2Array([c + Vector2(-0.16, -0.2) * s, c + Vector2(-0.24, -0.06) * s, c + Vector2(-0.16, 0.04) * s]), Color(0.02, 0.04, 0.06), _w(s, 0.06))
	var w := Color("72c8ff")
	for k in 4:
		var y := (-0.14 + k * 0.08)
		ci.draw_line(c + Vector2(-0.16, -0.06) * s, c + Vector2(0.44, y) * s, Color(w, 0.9 - k * 0.15), _w(s, 0.07))
	for p: Vector2 in [Vector2(0.3, 0.2), Vector2(0.16, 0.32), Vector2(0.38, 0.36)]:
		ci.draw_circle(c + p * s, 0.05 * s, w)

static func bulkhead_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	ci.draw_circle(c, 0.4 * s, Color("3a4048"))
	ci.draw_circle(c, 0.32 * s, Color("7a8a94"))
	ci.draw_arc(c, 0.32 * s, 0, TAU, 24, Color("2a3038"), _w(s, 0.04))
	for i in 8:
		var ang := i * TAU / 8.0
		ci.draw_circle(c + Vector2(cos(ang), sin(ang)) * 0.36 * s, 0.03 * s, Color("c0c8d0"))
	ci.draw_line(c + Vector2(-0.18, 0) * s, c + Vector2(0.18, 0) * s, Color("2a3038"), _w(s, 0.07))
	ci.draw_line(c + Vector2(0, -0.18) * s, c + Vector2(0, 0.18) * s, Color("2a3038"), _w(s, 0.07))

# ------------------------------------------------------------------ IX brine thirst

static func drop(ci: CanvasItem, p: Vector2, r: float, col: Color) -> void:
	ci.draw_circle(p, r, col)
	ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-r * 0.86, -r * 0.5), p + Vector2(r * 0.86, -r * 0.5), p + Vector2(0, -r * 2.1)]), col)
	ci.draw_circle(p + Vector2(-r * 0.35, -r * 0.2), r * 0.28, Color(1, 1, 1, 0.55 * col.a))

static func thirst_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	# salt crystals and an empty drop
	var salt := Color("e8d4d4")
	for p: Vector2 in [Vector2(-0.26, 0.2), Vector2(-0.06, 0.26), Vector2(0.18, 0.22)]:
		var q := c + p * s
		ci.draw_colored_polygon(PackedVector2Array([q + Vector2(0, -0.2) * s, q + Vector2(0.1, 0) * s, q + Vector2(0, 0.12) * s, q + Vector2(-0.1, 0) * s]), salt)
	var d := c + Vector2(0.08, -0.1) * s
	ci.draw_arc(d, 0.16 * s, 0, TAU, 18, Color("72c8ff"), _w(s, 0.06))
	ci.draw_line(d + Vector2(-0.14, -0.08) * s, d + Vector2(0, -0.34) * s, Color("72c8ff"), _w(s, 0.06))
	ci.draw_line(d + Vector2(0.14, -0.08) * s, d + Vector2(0, -0.34) * s, Color("72c8ff"), _w(s, 0.06))
	ci.draw_line(d + Vector2(-0.12, 0.12) * s, d + Vector2(0.12, -0.12) * s, Color("ff8a6a"), _w(s, 0.06))

static func humidifier_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.4, 0.06) * s, c + Vector2(0.4, 0.06) * s, c + Vector2(0.28, 0.4) * s, c + Vector2(-0.28, 0.4) * s]), Color("8a7a6a"))
	ci.draw_rect(Rect2(c + Vector2(-0.34, 0.02) * s, Vector2(0.68, 0.08) * s), Color("6fb06a"))
	for k in 3:
		var x := (-0.2 + k * 0.2)
		ci.draw_arc(c + Vector2(x, -0.14 - k * 0.04) * s, 0.12 * s, PI, TAU, 10, Color(0.7, 0.9, 1, 0.8), _w(s, 0.05))
	drop(ci, c + Vector2(0, -0.32) * s, 0.07 * s, Color("72c8ff"))

static func cuticle_icon(ci: CanvasItem, c: Vector2, s: float, _lvl := 1, a := 1.0) -> void:
	ci.draw_circle(c + Vector2(0, 0.08) * s, 0.34 * s, Color(0.72, 0.36, 0.2, a))
	ci.draw_arc(c + Vector2(0, 0.08) * s, 0.34 * s, PI * 1.1, PI * 1.6, 10, Color(1, 0.95, 0.95, 0.9 * a), _w(s, 0.08))
	for p: Vector2 in [Vector2(-0.12, 0.1), Vector2(0.1, 0.18), Vector2(0.06, -0.06)]:
		ci.draw_rect(Rect2(c + (p - Vector2(0.04, 0.04)) * s, Vector2(0.08, 0.08) * s), Color(0.95, 0.88, 0.88, a))
	drop(ci, c + Vector2(0.3, -0.24) * s, 0.08 * s, Color(0.45, 0.8, 1, a))

# ------------------------------------------------------------------ X gas pockets

static func gas_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	var g := Color(0.55, 0.85, 0.3, 0.85)
	for p: Vector2 in [Vector2(-0.2, 0.06), Vector2(0.08, -0.08), Vector2(0.24, 0.12), Vector2(-0.02, 0.18)]:
		ci.draw_circle(c + p * s, 0.2 * s, g)
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.06, -0.12) * s, c + Vector2(0.08, -0.12) * s, c + Vector2(0.02, -0.44) * s]), Color("ffb040"))
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.03, -0.12) * s, c + Vector2(0.05, -0.12) * s, c + Vector2(0.01, -0.3) * s]), Color("fff0a0"))

static func vent_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	ci.draw_rect(Rect2(c + Vector2(-0.46, -0.44) * s, Vector2(0.3, 0.88) * s), Color("5e7038"))
	ci.draw_rect(Rect2(c + Vector2(0.16, -0.44) * s, Vector2(0.3, 0.88) * s), Color("5e7038"))
	ci.draw_rect(Rect2(c + Vector2(-0.16, -0.44) * s, Vector2(0.32, 0.88) * s), Color(0.06, 0.06, 0.04))
	for k in 3:
		var y := 0.3 - k * 0.3
		ci.draw_arc(c + Vector2(0, y) * s, 0.1 * s, 0, PI * 1.5, 10, Color(0.6, 0.95, 0.4, 0.9), _w(s, 0.05))
	ci.draw_line(c + Vector2(0, -0.2) * s, c + Vector2(0, -0.46) * s, Color(0.8, 1, 0.7), _w(s, 0.05))
	ci.draw_line(c + Vector2(0, -0.46) * s, c + Vector2(-0.08, -0.36) * s, Color(0.8, 1, 0.7), _w(s, 0.05))
	ci.draw_line(c + Vector2(0, -0.46) * s, c + Vector2(0.08, -0.36) * s, Color(0.8, 1, 0.7), _w(s, 0.05))

static func gaspump_icon(ci: CanvasItem, c: Vector2, s: float, lvl := 1, a := 1.0) -> void:
	ci.draw_circle(c, 0.38 * s, Color(0.25, 0.3, 0.2, a))
	for i in 4:
		var ang := i * TAU / 4.0 + 0.3
		var p := c + Vector2(cos(ang), sin(ang)) * 0.2 * s
		ci.draw_line(c, p + Vector2(cos(ang + 1.0), sin(ang + 1.0)) * 0.1 * s, Color(0.75, 0.95, 0.55, a), _w(s, 0.1))
	ci.draw_circle(c, 0.07 * s, Color(0.9, 0.9, 0.8, a))
	ci.draw_arc(c, 0.38 * s, 0, TAU, 24, Color(0.6, 0.85, 0.3, a), _w(s, 0.05))
	if lvl >= 2:
		ci.draw_arc(c, 0.46 * s, -0.6, 0.6, 8, Color(0.6, 0.95, 0.4, a), _w(s, 0.04))
