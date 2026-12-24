class_name CThreatIcons
## Shop icons for the deep threat upgrades of bands 11-15 (EconUpgradeIcons.custom), and the place where
## every band's are registered. ThreatDirector calls register() at the start: the Shop lists an answer as soon
## as its Mandibles are bought, often long before the threat it answers is loaded.

static func register() -> void:
	var c: Dictionary = EconUpgradeIcons.custom
	c["filters"] = Callable(load(ThreatDirector.FILES[4]), "_filters_icon")
	c["carapace"] = Callable(load(ThreatDirector.FILES[5]), "_carapace_icon")
	c["shoring"] = BThreatArt.shoring_icon
	c["repellent"] = BThreatArt.repellent_icon
	c["cuticle"] = BThreatArt.cuticle_icon
	c["gaspump"] = BThreatArt.gaspump_icon
	c["heatshield"] = heatshield
	c["relief"] = relief
	c["ironhide"] = ironhide
	c["compass"] = compass
	c["quakesense"] = quakesense

static func _w(s: float, k := 0.05) -> float:
	return maxf(2.0, s * k)

## A shield with a flame crossed out by a cool blue wave.
static func heatshield(ci: CanvasItem, c: Vector2, s: float, lvl: int, a := 1.0) -> void:
	var sh := PackedVector2Array([c + Vector2(-0.34, -0.38) * s, c + Vector2(0.34, -0.38) * s, c + Vector2(0.3, 0.08) * s,
		c + Vector2(0, 0.44) * s, c + Vector2(-0.3, 0.08) * s])
	ci.draw_colored_polygon(sh, Color(0.25, 0.45, 0.6, a))
	ci.draw_polyline(sh + PackedVector2Array([sh[0]]), Color(0.7, 0.92, 1.0, a), _w(s))
	var fl := PackedVector2Array([c + Vector2(0, -0.26) * s, c + Vector2(0.14, 0.02) * s, c + Vector2(0.06, 0.2) * s,
		c + Vector2(-0.06, 0.2) * s, c + Vector2(-0.14, 0.02) * s])
	ci.draw_colored_polygon(fl, Color(1.0, 0.55, 0.15, a))
	for k in mini(lvl, 2):
		var y := (0.0 + 0.16 * k) * s
		var pts := PackedVector2Array()
		for i in 7:
			var x := (-0.26 + i * 0.087) * s
			pts.append(c + Vector2(x, y + sin(i * 1.4) * s * 0.04))
		ci.draw_polyline(pts, Color(0.75, 0.95, 1.0, a), _w(s, 0.06))

## A pressure gauge with a bore hole letting it out.
static func relief(ci: CanvasItem, c: Vector2, s: float, lvl: int, a := 1.0) -> void:
	ci.draw_circle(c, s * 0.38, Color(0.15, 0.17, 0.3, a))
	ci.draw_arc(c, s * 0.38, 0, TAU, 32, Color(0.75, 0.85, 1.0, a), _w(s))
	ci.draw_arc(c, s * 0.28, PI * 0.8, PI * 2.2, 20, Color(0.45, 0.85, 1.0, a), _w(s, 0.07))
	var ang := PI * (1.6 - 0.35 * lvl)
	ci.draw_line(c, c + Vector2(cos(ang), sin(ang)) * s * 0.3, Color(1, 0.4, 0.3, a), _w(s, 0.06))
	ci.draw_circle(c, s * 0.05, Color(1, 1, 1, a))
	for i in 3:
		ci.draw_circle(c + Vector2(0.2 + 0.08 * i, -0.36 - 0.06 * i) * s, s * (0.04 + 0.015 * i), Color(0.8, 0.9, 1.0, 0.8 * a))

## An ant's back plate with a molten drop sliding off it.
static func ironhide(ci: CanvasItem, c: Vector2, s: float, lvl: int, a := 1.0) -> void:
	ci.draw_arc(c + Vector2(0, 0.2) * s, s * 0.36, PI, TAU, 20, Color(0.55, 0.55, 0.6, a), _w(s, 0.14))
	ci.draw_arc(c + Vector2(0, 0.2) * s, s * 0.36, PI, TAU, 20, Color(0.85, 0.85, 0.9, a), _w(s, 0.04))
	for k in lvl:
		ci.draw_line(c + Vector2(-0.2 + 0.2 * k, 0.02) * s, c + Vector2(-0.14 + 0.2 * k, -0.08) * s, Color(1, 1, 1, 0.7 * a), _w(s, 0.03))
	var d := c + Vector2(0.3, -0.3) * s
	ci.draw_circle(d, s * 0.1, Color(1.0, 0.5, 0.15, a))
	ci.draw_colored_polygon(PackedVector2Array([d + Vector2(-0.08, -0.04) * s, d + Vector2(0.08, -0.04) * s, d + Vector2(0, -0.22) * s]), Color(1.0, 0.5, 0.15, a))

## A compass needle pointing true.
static func compass(ci: CanvasItem, c: Vector2, s: float, lvl: int, a := 1.0) -> void:
	ci.draw_circle(c, s * 0.4, Color(0.2, 0.2, 0.24, a))
	ci.draw_arc(c, s * 0.4, 0, TAU, 32, Color(0.85, 0.85, 0.9, a), _w(s))
	var wob := 0.0 if lvl >= 2 else 0.35
	var d := Vector2(sin(wob), -cos(wob))
	var n := Vector2(-d.y, d.x)
	ci.draw_colored_polygon(PackedVector2Array([c + d * s * 0.34, c + n * s * 0.08, c - n * s * 0.08]), Color(0.95, 0.3, 0.25, a))
	ci.draw_colored_polygon(PackedVector2Array([c - d * s * 0.34, c + n * s * 0.08, c - n * s * 0.08]), Color(0.9, 0.9, 0.95, a))
	ci.draw_circle(c, s * 0.05, Color(0.2, 0.2, 0.2, a))

## A heartbeat line over a cracked ground line.
static func quakesense(ci: CanvasItem, c: Vector2, s: float, lvl: int, a := 1.0) -> void:
	ci.draw_circle(c, s * 0.4, Color(0.3, 0.18, 0.08, a))
	var pts := PackedVector2Array([c + Vector2(-0.36, 0.02) * s, c + Vector2(-0.14, 0.02) * s, c + Vector2(-0.06, -0.24) * s,
		c + Vector2(0.04, 0.24) * s, c + Vector2(0.12, -0.06) * s, c + Vector2(0.36, -0.06) * s])
	ci.draw_polyline(pts, Color(1.0, 0.75, 0.3, a), _w(s, 0.06))
	if lvl >= 1:
		ci.draw_arc(c, s * 0.4, 0, TAU, 32, Color(1.0, 0.8, 0.4, a), _w(s))
