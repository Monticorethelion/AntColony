extends BandThreat
## Band 14, Lodestone Shell: MAGNETIC DRIFT.
## The core's iron shell hums. Every so often a MAGNETIC STORM builds (telegraph: field lines swirl round
## the dig front, compass needles spin, a line on the message bar), then for a while ants in the band
## LOSE THEIR WAY: an ant setting off on an errand through winding tunnels wanders off on a detour first
## (a spinning "?" over it, a little slower). The colony's work in the band slows to a crawl.
## Answers:
##   build    Pheromone Beacon: ants starting or ending a trip within 9 cells of one keep their way
##   upgrade  Lodestone Compass (Shop): I half the ants are affected, II none
##   caste    Carriers (long-haul sense) and Tunnel Sense diggers never lose their way
##   tactic   straight shafts: a trip straight up or down one shaft never drifts (side galleries do)
## Resolved: a storm passes with an answer in place and (almost) nobody lost -> "Your ants hold their bearing".

const KEY := "t14_drift"
const CALM := Vector2(38.0, 60.0)
const WARN_T := 10.0
const STORM_T := 18.0
const BEACON_R := 9.0
const CONFUSED_T := 7.0
const BEACON := "phero_beacon"
const BEACON_COST := {"iron": 14, "amber": 6}

var stage := 0                  ## 0 calm, 1 storm building, 2 storm
var clock := 28.0
var confused := {}              ## Ant -> seconds left
var detours := 0                ## detours in this storm
var total_detours := 0
var kept := 0                   ## trips that would have drifted but an answer kept them on course
var storms := 0
var phase := 0
var resolved := false
var _gate := 5200
var _last := 5799
var _t := 0.0
var _guard := false
var _last_detour := -10.0
var _beacons: Array[Vector2i] = []
var _wander: Array[Dictionary] = []   ## {from, to, t}: detour arrows drawn for a moment
var _kept_pop := {}                   ## beacon cell -> time it last kept an ant on course

func _init() -> void:
	id = "drift"
	band_tier = 14
	title = "Magnetic drift"
	blurb = "Magnetic storms make ants lose their way: on winding trips they wander off on detours."
	answers = [
		{"kind": "build", "name": "Pheromone Beacon", "how": "Ants starting or ending a trip near it keep their way"},
		{"kind": "upgrade", "name": "Lodestone Compass", "how": "Half the ants drift; tier II: none"},
		{"kind": "caste", "name": "Carriers", "how": "Their long-haul sense ignores the storm (Tunnel Sense diggers too)"},
		{"kind": "tactic", "name": "Straight shafts", "how": "Trips straight up or down one shaft never drift; side galleries do"},
	]

func setup(m: Node) -> void:
	super.setup(m)
	var r := CThreatKit.band_rows(band_tier)
	_gate = r.x
	_last = r.y
	CThreatIcons.register()
	ThreatDirector.add_build(BEACON, "Pheromone Beacon", _beacon_icon, BEACON_COST, _can_build, _place_beacon,
		_draw_beacon, "Ants near it keep their way in magnetic storms", band_tier)
	if Game.nav != null:
		Game.nav.path_hook = _hook

func _exit_tree() -> void:
	if Game.nav != null and Game.nav.path_hook == Callable(self, "_hook"):
		Game.nav.path_hook = Callable()
	CThreatKit.clear_key(main, KEY)

func accent() -> Color:
	return Color("a8b4d8")

## Answered, and the last storm (or the one under way) led hardly anybody astray.
func _on_course() -> bool:
	return resolved and detours <= 2

func urgency() -> float:
	if _on_course():
		return 0.1
	return [0.2, 0.7, 1.0][stage] if phase >= 2 else 0.1

func focus_cell() -> Vector2i:
	return CThreatKit.front(main)

func compass() -> int:
	return Game.level("compass")

func status() -> String:
	if phase < 1:
		return ""
	if stage == 2:
		return "Magnetic storm: %d ants lost their way" % detours if not _on_course() else "Magnetic storm (ants hold course)"
	if stage == 1:
		return "Magnetic storm in %ds!" % ceili(clock)
	if _on_course():
		return "Ants hold their bearing"
	return "Next magnetic storm in %ds" % ceili(clock) if phase >= 2 else "The rock hums"

## A compass with a wobbling needle and a question mark.
func draw_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	ci.draw_circle(c, s * 0.42, Color(0.18, 0.19, 0.24))
	ci.draw_arc(c, s * 0.42, 0, TAU, 28, Color(0.75, 0.8, 0.95), maxf(2.0, s * 0.05))
	var ang := sin(_t * 3.0) * 0.9
	var d := Vector2(sin(ang), -cos(ang))
	var n := Vector2(-d.y, d.x)
	ci.draw_colored_polygon(PackedVector2Array([c + d * s * 0.34, c + n * s * 0.08, c - n * s * 0.08]), Color(0.95, 0.3, 0.25))
	ci.draw_colored_polygon(PackedVector2Array([c - d * s * 0.34, c + n * s * 0.08, c - n * s * 0.08]), Color(0.9, 0.9, 0.95))

func _in_band(c: Vector2i) -> bool:
	return c.y >= _gate + 2 and c.y <= _last

# ------------------------------------------------------------------ builds

func _can_build(c: Vector2i) -> String:
	return CThreatKit.build_spot(world, c, Vector2i(_gate - 10, SliceDeepBands.CORE_BOTTOM))

func _place_beacon(c: Vector2i) -> Variant:
	CThreatKit.sfx(main, "chime", 0.9, -3.0)
	CThreatKit.floater(main, "scent trail laid", WorldData.cell_to_pos(c) + Vector2(0, -16), Color("b8f07a"))
	return {}

func _beacon_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	ci.draw_line(c + Vector2(0, 0.4) * s, c + Vector2(0, -0.2) * s, Color("8a6a3a"), maxf(2.0, s * 0.08))
	ci.draw_circle(c + Vector2(0, -0.24) * s, s * 0.14, Color(0.7, 1.0, 0.45))
	for k in 2:
		ci.draw_arc(c + Vector2(0, -0.24) * s, s * (0.24 + 0.12 * k), 0, TAU, 20, Color(0.7, 1.0, 0.45, 0.6 - 0.25 * k), maxf(1.5, s * 0.04))

func _draw_beacon(ci: CanvasItem, c: Vector2i, data: Dictionary) -> void:
	var a := 0.6 if bool(data.get("ghost", false)) else 1.0
	var p := WorldData.cell_to_pos(c)
	var T := float(CThreatKit.T)
	var kp := clampf(1.0 - (_t - float(_kept_pop.get(c, -10.0))) / 0.8, 0.0, 1.0)
	ci.draw_circle(p, BEACON_R * T, Color(0.6, 1.0, 0.4, (0.04 + 0.08 * kp) * a))
	for k in 2:
		var ph := fmod(_t * 0.5 + k * 0.5, 1.0)
		ci.draw_arc(p, BEACON_R * T * ph, 0, TAU, 40, Color(0.7, 1.0, 0.45, 0.35 * (1.0 - ph) * a), 1.5)
	ci.draw_arc(p, BEACON_R * T, 0, TAU, 48, Color(0.7, 1.0, 0.45, (0.25 + 0.5 * kp) * a), 1.2)
	ci.draw_line(p + Vector2(0, 6), p + Vector2(0, -4), Color(Color("8a6a3a"), a), 2.0)
	ci.draw_circle(p + Vector2(0, -5), 3.0 + 0.6 * sin(_t * 4.0), Color(0.75, 1.0, 0.5, a))

# ------------------------------------------------------------------ the drift (ColonyNav.path_hook)

func _immune(a: Ant) -> bool:
	return a.caste == "carrier" or (a.caste == "digger" and Castes.is_unlocked("tunnel_sense"))

## Called for every path request. Returns a detour path (a -> wander -> b) for a drifting ant, else [].
var dbg := {}   ## (debug) why path requests in a storm did or did not drift

func _d(k: String) -> void:
	dbg[k] = int(dbg.get(k, 0)) + 1

func _hook(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var none: Array[Vector2i] = []
	if _guard or stage != 2 or not active:
		return none
	# the field acts on trips that start or end in the band; it scrambles the bearing near that end
	var piv := a if _in_band(a) else b
	if not _in_band(piv):
		_d("out")
		return none
	if _t - _last_detour < 0.3:
		_d("rate")
		return none
	# which ant is asking? (one standing on the start cell, not already wandering)
	var ant: Ant = null
	for x: Ant in main.js.ants:
		if is_instance_valid(x) and x.cell == a and not confused.has(x):
			ant = x
			break
	if ant == null:
		_d("noant")
		return none
	_guard = true
	var p0: Array[Vector2i] = Game.nav.find_path(a, b)
	_guard = false
	if p0.size() < 6:
		_d("short")
		return none
	# a trip straight up or down one shaft keeps its bearing (the field runs along it)
	var x0 := a.x
	var x1 := a.x
	for c in p0:
		x0 = mini(x0, c.x)
		x1 = maxi(x1, c.x)
	# a trip straight along one shaft is half as easy to knock off course (the field runs along it)
	var straight := x1 - x0 <= 3
	if straight and randf() < 0.5:
		_d("straight")
		return none
	var why := ""
	if _immune(ant):
		why = "caste"
	var bc := _beacon_near(a, b)
	if why == "" and bc.x >= 0:
		why = "beacon"
	if why == "" and randf() >= [0.6, 0.3, 0.0][clampi(compass(), 0, 2)]:
		why = "compass" if compass() > 0 else "luck"
	if why != "":
		_d(why)
		if why != "luck":
			kept += 1
			if why == "beacon":
				_kept_pop[bc] = _t
		return none
	# wander: a walkable cell 5..10 cells off in a random direction, reachable both ways
	var w := Vector2i(-1, -1)
	for tries in 6:
		var ang := randf() * TAU
		var r := randf_range(5.0, 10.0)
		var c := piv + Vector2i(roundi(cos(ang) * r), roundi(sin(ang) * r * 0.6))
		var n: Vector2i = main.js.nearest_walkable(c, 3)
		if n.x >= 0 and n != a and n != b:
			w = n
			break
	if w.x < 0:
		_d("nowander")
		return none
	_guard = true
	var p1: Array[Vector2i] = Game.nav.find_path(a, w)
	var p2: Array[Vector2i] = Game.nav.find_path(w, b) if not p1.is_empty() else none
	_guard = false
	if p1.is_empty() or p2.is_empty() or p1.size() + p2.size() > p0.size() + 40:
		return none
	var out: Array[Vector2i] = p1.duplicate()
	for i in range(1, p2.size()):
		out.append(p2[i])
	_last_detour = _t
	_d("drift")
	detours += 1
	total_detours += 1
	confused[ant] = CONFUSED_T
	_wander.append({"from": WorldData.cell_to_pos(piv), "to": WorldData.cell_to_pos(w), "t": 0.0})
	return out

func _beacon_near(a: Vector2i, b: Vector2i) -> Vector2i:
	for c in _beacons:
		if Vector2(a - c).length() <= BEACON_R or Vector2(b - c).length() <= BEACON_R:
			return c
	return Vector2i(-1, -1)

# ------------------------------------------------------------------ tick

func tick(delta: float) -> void:
	_t += delta
	var f := CThreatKit.front(main)
	_beacons = CThreatKit.placed_cells(BEACON)
	if Game.nav != null and not Game.nav.path_hook.is_valid():
		Game.nav.path_hook = _hook
	if phase == 0 and f.y >= _gate - 60 and f.y < _last:
		phase = 1
		ThreatDirector.announce(self)
		MsgLine.say("The Lodestone hums: in its magnetic storms ants lose their way", MsgLine.HIGH, 3.6, Color("b8c4e8"), "info")
	if phase <= 1 and _in_band(f):
		phase = 2
	if phase >= 2:
		clock -= delta
		match stage:
			0:
				if clock <= 0.0:
					stage = 1
					clock = WARN_T
					MsgLine.say("A magnetic storm is building: ants will lose their way", MsgLine.HIGH, 3.0, Color("b8c4e8"), "info")
					CThreatKit.sfx(main, "chime", 0.5, -4.0)
			1:
				if clock <= 0.0:
					stage = 2
					clock = STORM_T
					detours = 0
					storms += 1
					CThreatKit.shake(main, 0.12, Vector2(2, 0))
			2:
				if clock <= 0.0:
					stage = 0
					clock = randf_range(CALM.x, CALM.y)
					_storm_over()
	for a in confused.keys():
		if not is_instance_valid(a):
			confused.erase(a)
			continue
		confused[a] = float(confused[a]) - delta
		CThreatKit.slow(a, KEY, 0.8 if float(confused[a]) > 0.0 else 1.0)
		if float(confused[a]) <= 0.0:
			confused.erase(a)
	for wv in _wander:
		wv.t = float(wv.t) + delta
	_wander = _wander.filter(func(wv: Dictionary) -> bool: return float(wv.t) < 2.5)
	queue_redraw()

func _storm_over() -> void:
	if OS.get_cmdline_user_args().has("--threat-log"):
		print("THREAT drift storm over: ", dbg)
	dbg = {}
	handled = compass() >= 1 or not _beacons.is_empty() or detours <= 2
	if detours > 2:
		MsgLine.say("The storm passed: %d ants lost their way. Beacons, a Compass or Carriers keep them on course" % detours, MsgLine.HIGH, 4.0, Color("b8c4e8"), "info")
	elif not resolved:
		resolved = true
		Game.add_res("iron", 12)
		Game.add_res("amber", 8)
		MsgLine.say("Your ants hold their bearing through the storm! +12 iron, +8 amber", MsgLine.HIGH, 3.6, Color("9be07e"), "check")
		CThreatKit.sfx(main, "chime", 1.0, 0.0)

# ------------------------------------------------------------------ draw

func _draw() -> void:
	var v := CThreatKit.view(main)
	var f := CThreatKit.front(main)
	# field lines: faint arcs in the band; swirling while a storm builds / rages
	if phase >= 1:
		var fp := WorldData.cell_to_pos(f)
		var k: float = [0.25, 0.6, 1.0][stage]
		var spin := _t * (0.2 + 1.4 * float(stage))
		for i in 7:
			var r := 40.0 + i * 26.0
			var a0 := spin * (1.0 if i % 2 == 0 else -1.0) + i * 0.7
			draw_arc(fp, r, a0, a0 + PI * 0.6, 24, Color(0.7, 0.78, 1.0, 0.08 * k + 0.05), 1.5)
			draw_arc(fp, r, a0 + PI, a0 + PI * 1.6, 24, Color(0.7, 0.78, 1.0, 0.08 * k + 0.05), 1.5)
	for wv in _wander:
		var a := 1.0 - float(wv.t) / 2.5
		var p0: Vector2 = wv.from
		var p1: Vector2 = wv.to
		if v.has_point(p0):
			draw_dashed_line(p0, p1, Color(0.8, 0.85, 1.0, 0.5 * a), 1.2, 4.0)
			draw_circle(p1, 2.0, Color(0.8, 0.85, 1.0, 0.6 * a))
	for a in confused:
		if not is_instance_valid(a) or not v.has_point(a.position):
			continue
		var p: Vector2 = a.position + Vector2(0, -14)
		draw_circle(p, 6.0, Color(0.1, 0.1, 0.18, 0.7))
		draw_string(ThemeDB.fallback_font, p + Vector2(-3.5, 4.5), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.85, 0.9, 1.0))
		var ang := _t * 6.0
		draw_arc(p, 8.0, ang, ang + PI * 1.2, 12, Color(0.75, 0.82, 1.0, 0.8), 1.2)
	# carriers / tunnel-sense diggers in the storm: a steady little needle over them (immune)
	if stage == 2:
		for a: Ant in CThreatKit.ants(main, Vector2i(_gate, _last)):
			if _immune(a) and v.has_point(a.position):
				draw_line(a.position + Vector2(0, -18), a.position + Vector2(0, -11), Color(0.95, 0.35, 0.3, 0.9), 2.0)

## Pacing bot: the Lodestone Compass, a Pheromone Beacon by the front every ~40 rows.
func bot_act(_bot: Node) -> String:
	var f := CThreatKit.front(main)
	if phase < 2 or not _in_band(f):
		return ""
	return CThreatKit.bot_answer(main, "compass", BEACON, f + Vector2i(0, -3), 40.0)
