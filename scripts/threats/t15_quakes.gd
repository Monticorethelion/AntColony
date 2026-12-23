extends BandThreat
## Band 15, Heart of the Earth: HEART QUAKES - the finale that tests everything.
## The Heart beats (a golden pulse ring round the dig front, a soft thump). Every ~half minute the beat
## quickens (telegraph: faster, brighter rings, a countdown on the chip), then a QUAKE shakes the band:
##   * loose rock falls from the ceilings of every WIDE space near the front (cracked corestone to clear)
##     and knocks down the ants under it;
##   * a face you are biting DURING the quake caves in on your jaws;
##   * and the quake wakes every deep band's threat at once - a heat flash (Furnace), a rock burst if you
##     were drilling hard (Starstone), molten spatter (Ironfall), a magnetic jolt (Lodestone). Each echo is
##     stopped by that band's own answer (Heat Shield / Cooling Vent, Relief Bores / Rock Brace, Ironhide /
##     Iron Awning, Lodestone Compass / Pheromone Beacon) - after each quake a report over the front shows
##     which answers held.
## Answers:
##   build    Quake Prop: no rock falls within 6 cells of it
##   upgrade  Quake Sense (Shop): I ants brace before each quake (no knock-downs), II half the loose rock
##   tactic   dig between the quakes: bite in the calm, lift your finger when the beat races
##   build    every earlier answer still works down here (their echoes)
## Resolved: the Heart is reached (the ending) - or, earlier, a quake where every answer held.

const KEY := "t15_quake"
const BEAT := 1.5
const EVERY := Vector2(26.0, 34.0)
const WARN_T := 10.0
const QUAKE_T := 3.0
const PROP_R := 6.0
const STUN_T := 4.0
const REACH := Vector2i(26, 22)       ## cells round the front the quake reaches
const PROP := "quake_prop"
const PROP_COST := {"amber": 14, "iron": 10}

var stage := 0                         ## 0 calm, 1 beat racing (warning), 2 quaking
var clock := 20.0
var quakes := 0
var fallen := 0
var held_all := 0                      ## quakes where every echo was answered and nothing fell on an ant
var phase := 0
var resolved := false
var report: Array[Dictionary] = []     ## [{name, ok}] after the last quake
var report_t := -10.0
var _gate := 5800
var _last := 5998
var _t := 0.0
var _beat_t := 0.0
var _beats: Array[float] = []          ## times of recent thumps (rings)
var _stunned := {}
var _strikes: Array[Dictionary] = []   ## recent player strikes {t, perfect}
var _caved := false
var _dust: Array[Dictionary] = []
var _props: Array[Vector2i] = []
var _knocked := 0

func _init() -> void:
	id = "quakes"
	band_tier = 15
	title = "Heart quakes"
	blurb = "The Heart beats. When the beat races, a quake drops rock in wide halls and wakes every deep threat at once."
	answers = [
		{"kind": "build", "name": "Quake Prop", "how": "No rock falls within 6 cells of it"},
		{"kind": "upgrade", "name": "Quake Sense", "how": "Ants brace before each quake; tier II: half the rock"},
		{"kind": "tactic", "name": "Dig between quakes", "how": "Bite in the calm; a face bitten during a quake caves in"},
		{"kind": "build", "name": "Every earlier answer", "how": "Vents, braces, awnings, beacons and their upgrades stop the echoes", "where": "Menu > Build / Shop"},
	]

func setup(m: Node) -> void:
	super.setup(m)
	var r := CThreatKit.band_rows(band_tier)
	_gate = r.x
	_last = r.y
	CThreatIcons.register()
	ThreatDirector.add_build(PROP, "Quake Prop", _prop_icon, PROP_COST, _can_build, _place_prop,
		_draw_prop, "No rock falls within 6 cells in a quake", band_tier)
	if main.strike != null:
		main.strike.struck.connect(_on_struck)

func _exit_tree() -> void:
	CThreatKit.clear_key(main, KEY)

func accent() -> Color:
	return Color("ffc040")

func urgency() -> float:
	if resolved:
		return 0.1
	return [0.3, 0.9, 1.0][stage] if phase >= 2 else 0.2

func focus_cell() -> Vector2i:
	return CThreatKit.front(main)

func sense() -> int:
	return Game.level("quakesense")

func status() -> String:
	if phase < 1:
		return ""
	if resolved and stage == 0:
		return "The Heart is calm"
	match stage:
		1:
			return "QUAKE in %ds - stop biting!" % ceili(clock)
		2:
			return "QUAKE!"
	return "Next quake in %ds" % ceili(clock) if phase >= 2 else "The Heart is beating"

## A heart-gold disc with a heartbeat line.
func draw_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	var pulse := 1.0 + 0.08 * maxf(0.0, sin(_t * TAU / BEAT))
	ci.draw_circle(c, s * 0.4 * pulse, Color(1.0, 0.7, 0.2))
	ci.draw_circle(c, s * 0.3 * pulse, Color(1.0, 0.85, 0.45))
	var pts := PackedVector2Array([c + Vector2(-0.34, 0.04) * s, c + Vector2(-0.12, 0.04) * s, c + Vector2(-0.04, -0.22) * s,
		c + Vector2(0.06, 0.24) * s, c + Vector2(0.14, -0.04) * s, c + Vector2(0.34, -0.04) * s])
	ci.draw_polyline(pts, Color(0.45, 0.15, 0.05), maxf(2.0, s * 0.07))

func _in_band(c: Vector2i) -> bool:
	return c.y >= _gate + 2 and c.y <= _last

# ------------------------------------------------------------------ builds

func _can_build(c: Vector2i) -> String:
	return CThreatKit.build_spot(world, c, Vector2i(_gate - 10, SliceDeepBands.CORE_BOTTOM))

func _place_prop(c: Vector2i) -> Variant:
	CThreatKit.sfx(main, "thunk", 0.8, -2.0)
	return {}

func _prop_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	ci.draw_rect(Rect2(c + Vector2(-0.4, -0.42) * s, Vector2(0.8, 0.12) * s), Color("c8a060"))
	ci.draw_rect(Rect2(c + Vector2(-0.08, -0.3) * s, Vector2(0.16, 0.62) * s), Color("8a6a3a"))
	ci.draw_rect(Rect2(c + Vector2(-0.3, 0.32) * s, Vector2(0.6, 0.1) * s), Color("c8a060"))

func _draw_prop(ci: CanvasItem, c: Vector2i, data: Dictionary) -> void:
	var a := 0.6 if bool(data.get("ghost", false)) else 1.0
	var p := WorldData.cell_to_pos(c)
	var T := float(CThreatKit.T)
	# a post from floor to ceiling (up to 4 cells), capped top and bottom
	var top := c.y
	while top > c.y - 4 and world.is_open(Vector2i(c.x, top - 1)):
		top -= 1
	var y0 := top * T + 1.0
	var y1 := p.y + T * 0.5
	ci.draw_arc(p, PROP_R * T, 0, TAU, 48, Color(1.0, 0.8, 0.4, (0.2 + (0.35 if stage >= 1 else 0.0)) * a), 1.5)
	ci.draw_rect(Rect2(p.x - 2.0, y0, 4.0, y1 - y0), Color(Color("8a6a3a"), a))
	ci.draw_rect(Rect2(p.x - 6.0, y0, 12.0, 3.0), Color(Color("c8a060"), a))
	ci.draw_rect(Rect2(p.x - 6.0, y1 - 3.0, 12.0, 3.0), Color(Color("c8a060"), a))

# ------------------------------------------------------------------ strikes (the timing tactic)

func _on_struck(c: Vector2i, _broke: bool, perfect: bool) -> void:
	if phase < 2:
		return
	_strikes.append({"t": _t, "perfect": perfect})
	if stage == 2 and not _caved and _in_band(c):
		_caved = true
		var n := 0
		for d: Vector2i in [Vector2i(0, -1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 0), Vector2i(1, 0)]:
			var o := c + d
			if n < 3 and CThreatKit.can_fill(main, o):
				CThreatKit.fill_rubble(main, o, Tiles.CORESTONE)
				n += 1
		_dust_at(WorldData.cell_to_pos(c), 14)
		CThreatKit.sfx(main, "crunch", 0.7, 0.0)
		CThreatKit.floater(main, "the face caves in!", WorldData.cell_to_pos(c) + Vector2(0, -18), Color("ffc060"))
		MsgLine.say("You bit during the quake: the face caved in. Bite in the calm between quakes", MsgLine.HIGH, 3.4, Color("ffc040"), "info")

# ------------------------------------------------------------------ tick

func tick(delta: float) -> void:
	_t += delta
	var f := CThreatKit.front(main)
	_props = CThreatKit.placed_cells(PROP)
	if phase == 0 and f.y >= _gate - 60:
		phase = 1
		ThreatDirector.announce(self)
		MsgLine.say("You can feel the Heart beating: quakes ahead", MsgLine.HIGH, 3.6, Color("ffc040"), "info")
	if phase <= 1 and _in_band(f):
		phase = 2
	if m_heart_open():
		stage = 0   # (the clock below stands still from now on: a quake under way ends here)
		if not resolved:
			resolved = true
			handled = true
	# the beat: faster while a quake builds
	var beat := BEAT * (0.45 if stage == 1 else (0.3 if stage == 2 else 1.0))
	_beat_t -= delta
	if phase >= 1 and _beat_t <= 0.0:
		_beat_t = beat
		_beats.append(_t)
		CThreatKit.sfx(main, "thunk", 0.5 if stage == 0 else 0.62, -14.0 if stage == 0 else -6.0)
		if stage >= 1:
			CThreatKit.shake(main, 0.06 if stage == 1 else 0.2, Vector2(0, 1.5))
	_beats = _beats.filter(func(b: float) -> bool: return _t - b < 1.6)
	if phase >= 2 and not (resolved and m_heart_open()):
		clock -= delta
		match stage:
			0:
				if clock <= 0.0:
					stage = 1
					clock = WARN_T
					MsgLine.say("The Heart races: a quake is coming! Stop biting", MsgLine.ALARM, 3.0, Color("ffc040"), "info")
					if sense() >= 1:
						for a: Ant in _near_ants(f):
							CThreatKit.floater(main, "brace!", a.position + Vector2(0, -12), Color("ffe090"))
							break
			1:
				if clock <= 0.0:
					stage = 2
					clock = QUAKE_T
					_caved = false
					_quake(f)
			2:
				if clock <= 0.0:
					stage = 0
					clock = randf_range(EVERY.x, EVERY.y)
	for a in _stunned.keys():
		if not is_instance_valid(a):
			_stunned.erase(a)
			continue
		_stunned[a] = float(_stunned[a]) - delta
		if float(_stunned[a]) <= 0.0:
			_stunned.erase(a)
			CThreatKit.slow(a, KEY)
	_strikes = _strikes.filter(func(s: Dictionary) -> bool: return _t - float(s.t) < 5.0)
	for d in _dust:
		d.t = float(d.t) + delta
		d.p = (d.p as Vector2) + (d.v as Vector2) * delta
	_dust = _dust.filter(func(d: Dictionary) -> bool: return float(d.t) < 1.2)
	queue_redraw()

func m_heart_open() -> bool:
	return main.late != null and main.late.heart_open

func _near_ants(f: Vector2i) -> Array[Ant]:
	var out: Array[Ant] = []
	for a: Ant in CThreatKit.ants(main, Vector2i(f.y - REACH.y, f.y + REACH.y)):
		if absi(a.cell.x - f.x) <= REACH.x:
			out.append(a)
	return out

func _stun(a: Ant, secs: float, label: String, col: Color) -> void:
	_stunned[a] = maxf(float(_stunned.get(a, 0.0)), secs)
	CThreatKit.slow(a, KEY, 0.1, 0.1)
	CThreatKit.floater(main, label, a.position + Vector2(0, -12), col)
	_knocked += 1

func _near_build(id2: String, c: Vector2i, r: float) -> bool:
	for e: Dictionary in ThreatDirector.placed(id2):
		if Vector2((e.cell as Vector2i) - c).length() <= r:
			return true
	return false

## The quake itself: falling rock in wide spaces + the echoes of every deep band's threat.
func _quake(f: Vector2i) -> void:
	quakes += 1
	_knocked = 0
	CThreatKit.sfx(main, "boom", 0.55, 3.0)
	CThreatKit.shake(main, 0.7, Vector2(6, 4))
	var braced := sense() >= 1
	var near := _near_ants(f)
	# 1. loose rock from the ceilings of wide spaces (props hold it)
	var cap := 4 if sense() >= 2 else 8
	var cands: Array[Vector2i] = []
	var held := 0
	for dy in range(-REACH.y, REACH.y + 1):
		for dx in range(-REACH.x, REACH.x + 1):
			var c := f + Vector2i(dx, dy)
			if not _in_band(c) or not world.in_bounds(c) or not world.is_open(c) or world.is_open(c + Vector2i(0, -1)):
				continue
			if CThreatKit.span_w(world, c, 4) < 3:
				continue
			var propped := false
			for p in _props:
				if Vector2(c - p).length() <= PROP_R:
					propped = true
					break
			if propped:
				held += 1
				continue
			if CThreatKit.can_fill(main, c):
				cands.append(c)
	cands.shuffle()
	var dropped := 0
	for c in cands:
		if dropped >= cap:
			break
		CThreatKit.fill_rubble(main, c, Tiles.CORESTONE)
		_dust_at(WorldData.cell_to_pos(c), 6)
		dropped += 1
		fallen += 1
		for a in near:
			if not braced and Vector2(a.cell - c).length() <= 1.6:
				_stun(a, STUN_T, "knocked down", Color("ffd080"))
	# 2. the echoes of the deep bands above (each stopped by its own answers)
	report = []
	var fc := f
	# heat flash (Furnace)
	var heat_ok := Game.level("heatshield") >= 1 or _near_build("cool_vent", fc, 9.0)
	if not heat_ok:
		for a in near:
			if Vector2(a.cell - fc).length() <= 10.0 and randf() < 0.5:
				_stun(a, 3.0, "heat flash!", Color("ff8a4a"))
	report.append({"name": "Heat", "ok": heat_ok})
	# rock burst (Starstone): only if the jaws were biting hard and off the beat
	var hard := 0
	for s in _strikes:
		if not bool(s.perfect):
			hard += 1
	var burst_ok := hard < 3 or Game.level("relief") >= 1 or _near_build("rock_brace", fc, 8.0)
	if not burst_ok:
		for a in near:
			if Vector2(a.cell - fc).length() <= 4.5:
				_stun(a, STUN_T, "rock burst!", Color("c8d4ff"))
		var n := 0
		for d: Vector2i in [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, -2), Vector2i(1, -2)]:
			if n < 2 and CThreatKit.can_fill(main, fc + d):
				CThreatKit.fill_rubble(main, fc + d, Tiles.CORESTONE)
				n += 1
	report.append({"name": "Burst", "ok": burst_ok})
	# molten spatter (Ironfall)
	var iron_ok := Game.level("ironhide") >= 1 or _near_build("iron_awning", fc, 8.0)
	if not iron_ok:
		var hit := 0
		for a in near:
			if hit < 2 and randf() < 0.4:
				hit += 1
				_stun(a, 3.0, "spattered!", Color("ffa060"))
	report.append({"name": "Iron", "ok": iron_ok})
	# magnetic jolt (Lodestone)
	var lode_ok := Game.level("compass") >= 1 or _near_build("phero_beacon", fc, 10.0)
	if not lode_ok:
		var hit := 0
		for a in near:
			if hit < 3 and a.caste != "carrier" and randf() < 0.5:
				hit += 1
				_stunned[a] = maxf(float(_stunned.get(a, 0.0)), 2.5)
				CThreatKit.slow(a, KEY, 0.3, 0.5)
				CThreatKit.floater(main, "dizzy?", a.position + Vector2(0, -12), Color("c0c8ff"))
	report.append({"name": "Drift", "ok": lode_ok})
	report.append({"name": "Rock", "ok": dropped == 0 or braced})
	report_t = _t
	var all_ok := true
	for r in report:
		all_ok = all_ok and bool(r.ok)
	handled = all_ok or braced or not _props.is_empty()
	if all_ok:
		held_all += 1
		if not resolved:
			resolved = true
			Game.add_res("amber", 16)
			Game.add_res("iron", 16)
			MsgLine.say("Every answer held through the quake! +16 amber, +16 iron", MsgLine.HIGH, 3.6, Color("9be07e"), "check")
	elif quakes == 1:
		MsgLine.say("QUAKE! Props, Quake Sense and every earlier answer blunt the next one", MsgLine.ALARM, 4.0, Color("ffc040"), "info")

func _dust_at(p: Vector2, n: int) -> void:
	for i in n:
		_dust.append({"p": p + Vector2(randf_range(-5, 5), randf_range(-5, 2)), "v": Vector2(randf_range(-20, 20), randf_range(10, 50)), "t": 0.0})

# ------------------------------------------------------------------ draw

func _draw() -> void:
	var v := CThreatKit.view(main)
	var f := CThreatKit.front(main)
	var fp := WorldData.cell_to_pos(f)
	# heartbeat rings out of the dig front (gold; hot orange while a quake builds)
	if phase >= 1:
		for b in _beats:
			var k := (_t - b) / 1.6
			var col := Color(1.0, 0.78, 0.3) if stage == 0 else Color(1.0, 0.45, 0.15)
			draw_arc(fp, 18.0 + 120.0 * k, 0, TAU, 48, Color(col, 0.35 * (1.0 - k)), 2.0 + 2.0 * (1.0 - k))
	if stage >= 1:
		# the countdown ring round the front: biting is unsafe while it is red
		var k := clampf(clock / (WARN_T if stage == 1 else QUAKE_T), 0.0, 1.0)
		draw_arc(fp, 24.0, 0, TAU, 40, Color(0, 0, 0, 0.4), 5.0)
		draw_arc(fp, 24.0, -PI / 2, -PI / 2 + TAU * k, 40, Color(1.0, 0.35, 0.15, 0.9), 3.5)
		if stage == 2 and WorldLabels.ask("quake_hold", WorldLabels.TUTOR, WorldLabels.world_rect(self, fp + Vector2(0, -34), 32, 14)):
			draw_string(ThemeDB.fallback_font, fp + Vector2(-14, -30), "HOLD", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.5, 0.3))
	for d in _dust:
		var k := float(d.t) / 1.2
		draw_circle(d.p, 1.5 + 2.0 * k, Color(0.85, 0.7, 0.45, 0.6 * (1.0 - k)))
	for a in _stunned:
		if is_instance_valid(a) and v.has_point(a.position):
			for i in 3:
				var ang := _t * 5.0 + i * TAU / 3.0
				draw_circle(a.position + Vector2(cos(ang) * 6.0, -10 + sin(ang) * 2.0), 1.4, Color(1, 0.9, 0.5, 0.9))
	# the quake report: which answers held (over the front, a few seconds)
	var age := _t - report_t
	if age < 4.5 and not report.is_empty():
		var a := clampf(1.0 - (age - 3.5), 0.0, 1.0)
		var w := report.size() * 30.0
		var o := fp + Vector2(-w * 0.5, -58)
		draw_rect(Rect2(o + Vector2(-4, -12), Vector2(w + 8, 30)), Color(0.05, 0.04, 0.03, 0.75 * a))
		for i in report.size():
			var r: Dictionary = report[i]
			var p := o + Vector2(i * 30.0 + 15.0, 0)
			var ok := bool(r.ok)
			draw_circle(p, 6.0, Color(0.45, 0.85, 0.35, a) if ok else Color(0.95, 0.35, 0.25, a))
			if ok:
				draw_polyline(PackedVector2Array([p + Vector2(-3, 0), p + Vector2(-1, 2.5), p + Vector2(3.5, -2.5)]), Color(1, 1, 1, a), 1.5)
			else:
				draw_line(p + Vector2(-2.5, -2.5), p + Vector2(2.5, 2.5), Color(1, 1, 1, a), 1.5)
				draw_line(p + Vector2(2.5, -2.5), p + Vector2(-2.5, 2.5), Color(1, 1, 1, a), 1.5)
			draw_string(ThemeDB.fallback_font, p + Vector2(-13, 15), str(r.name), HORIZONTAL_ALIGNMENT_CENTER, 26, 8, Color(1, 0.95, 0.85, a))

## Pacing bot: Quake Sense, a Quake Prop by the front; it lifts its finger while the beat races
## (hold_drill: the timing tactic).
func bot_act(_bot: Node) -> String:
	var f := CThreatKit.front(main)
	if phase < 2 or not _in_band(f):
		return ""
	return CThreatKit.bot_answer(main, "quakesense", PROP, f + Vector2i(0, -3), 20.0)

func hold_drill() -> bool:
	return phase >= 2 and stage >= 1
