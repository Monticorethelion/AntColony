extends BandThreat
## Band 13, Ironfall Reaches: IRON RAIN.
## Molten iron seeps through the ceilings of every open space taller than two cells. Each DRIP POINT
## shows a glowing bead swelling on the ceiling (telegraph: you can see where it will fall), then a
## white-hot drop falls straight down. An ant it hits is burned: stunned, and without armour it can be
## lost. A drop that hits the floor leaves a glowing slag splash that slows ants until it cools.
## Answers:
##   build    Iron Awning: a sloped plate that catches every drop over 7 columns; they hiss off harmlessly
##   build    Ingot Mold: set under a drip point it catches the drops as iron (+2 iron each): it PAYS
##   upgrade  Ironhide (Shop): I burns only stun, never kill; II drops roll off (no harm)
##   tactic   avoid open ceilings: drips only form over spaces 3+ cells tall; the 2-wide bore is safe
## Resolved: an answer in place and no burn for a while -> "The iron rain is tamed" (+iron).

const KEY := "t13_iron"
const MAX_DRIPS := 7
const SCAN_R := Vector2i(26, 34)    ## cells round the front scanned for drip points
const BEAD_T := 3.2                 ## seconds a bead swells before it falls
const GAP_T := Vector2(4.0, 9.0)    ## seconds between drops at one point
const FALL := 190.0                 ## px / s
const STUN_T := 4.0
const SLAG_T := 6.0
const AWN_HALF := 3                 ## an awning covers its column +- this
const MOLD_HALF := 1
const CALM_FOR := 45.0
const AWNING := "iron_awning"
const MOLD := "ingot_mold"
const AWNING_COST := {"iron": 16, "amber": 4}
const MOLD_COST := {"iron": 10, "amber": 6}

var drips := {}                     ## ceiling-hung cell -> {t, next}
var drops: Array[Dictionary] = []   ## {x, y (px), cell_x, stop_y (px), what: "floor"/"awning"/"mold", at}
var slag := {}                      ## floor cell -> seconds left
var sparks: Array[Dictionary] = []  ## {p, v, t, col}
var _stunned := {}
var burns := 0
var lost := 0
var caught := 0
var phase := 0
var resolved := false
var _gate := 4540
var _last := 5199
var _t := 0.0
var _scan_t := 0.0
var _calm_t := 0.0
var _told_burn := false
var _told_mold := false
var _aw: Array[Vector2i] = []
var _mo: Array[Vector2i] = []
var _over: Node2D

func _init() -> void:
	id = "ironrain"
	band_tier = 13
	title = "Iron rain"
	blurb = "Molten iron drips from tall ceilings. Glowing beads show where; a drop burns the ant it hits."
	answers = [
		{"kind": "build", "name": "Iron Awning", "how": "Catches every drop over 7 columns"},
		{"kind": "build", "name": "Ingot Mold", "how": "Set under a drip: catches the drops as iron (+2 each)"},
		{"kind": "upgrade", "name": "Ironhide", "how": "Burns only stun; tier II: drops roll off"},
		{"kind": "tactic", "name": "Low ceilings", "how": "Drips only form over spaces 3+ cells tall; the bore is safe"},
	]

func setup(m: Node) -> void:
	super.setup(m)
	var r := CThreatKit.band_rows(band_tier)
	_gate = r.x
	_last = r.y
	CThreatIcons.register()
	_over = CThreatKit.overlay(self, _draw_over)
	ThreatDirector.add_build(AWNING, "Iron Awning", _awning_icon, AWNING_COST, _can_build, _place_awning,
		_draw_awning, "Catches molten drops over 7 columns", band_tier)
	ThreatDirector.add_build(MOLD, "Ingot Mold", _mold_icon, MOLD_COST, _can_mold, _place_mold,
		_draw_mold, "Under a drip: turns the drops into iron", band_tier, ThreatDirector.on_floor)

func accent() -> Color:
	return Color("ff9a3a")

## Answered, and nobody burned since for a good while (a burn makes the sign warn again).
func _tame() -> bool:
	return resolved and _calm_t >= CALM_FOR

func urgency() -> float:
	if _tame() or phase < 2:
		return 0.1
	return 0.8 if not _stunned.is_empty() else 0.45

func focus_cell() -> Vector2i:
	var f := CThreatKit.front(main)
	var best := Vector2i(-1, -1)
	var bd := INF
	for c: Vector2i in drips:
		var d := Vector2(c - f).length()
		if d < bd:
			bd = d
			best = c
	return best if best.x >= 0 else f

func status() -> String:
	if _tame():
		return "Iron rain tamed (%d iron caught)" % (caught * 2) if caught > 0 else "Iron rain tamed"
	if phase < 2:
		return ""
	if not _stunned.is_empty():
		return "%d ants burned!" % _stunned.size()
	if caught > 0:
		return "Molds caught %d iron" % (caught * 2)
	return "Iron drips: %d nearby" % drips.size()

## A glowing drop over a cracked ceiling line.
func draw_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	ci.draw_rect(Rect2(c + Vector2(-0.42, -0.44) * s, Vector2(0.84, 0.16) * s), Color(0.35, 0.18, 0.12))
	ci.draw_circle(c + Vector2(0, -0.22) * s, s * 0.07, Color(1.0, 0.7, 0.3))
	var d := c + Vector2(0, 0.14) * s
	ci.draw_circle(d, s * 0.2, Color(1.0, 0.55, 0.15))
	ci.draw_colored_polygon(PackedVector2Array([d + Vector2(-0.17, -0.1) * s, d + Vector2(0.17, -0.1) * s, d + Vector2(0, -0.36) * s]), Color(1.0, 0.55, 0.15))
	ci.draw_circle(d + Vector2(-0.05, -0.04) * s, s * 0.07, Color(1.0, 0.95, 0.7))

func ironhide() -> int:
	return Game.level("ironhide")

func _in_band(c: Vector2i) -> bool:
	return c.y >= _gate + 2 and c.y <= _last

# ------------------------------------------------------------------ builds

func _can_build(c: Vector2i) -> String:
	return CThreatKit.build_spot(world, c, Vector2i(_gate - 10, SliceDeepBands.CORE_BOTTOM))

func _can_mold(c: Vector2i) -> String:
	var why := _can_build(c)
	if why != "":
		return why
	if world.is_open(c + Vector2i(0, 1)):
		return "A mold stands on the floor"
	return ""

func _place_awning(c: Vector2i) -> Variant:
	CThreatKit.sfx(main, "clink", 0.9, -2.0)
	return {}

func _place_mold(c: Vector2i) -> Variant:
	CThreatKit.sfx(main, "clink", 1.1, -2.0)
	return {}

func _awning_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	ci.draw_line(c + Vector2(-0.42, -0.05) * s, c + Vector2(0.42, -0.2) * s, Color("c0c4cc"), maxf(3.0, s * 0.12))
	ci.draw_line(c + Vector2(-0.3, -0.04) * s, c + Vector2(-0.3, 0.36) * s, Color("8a6a3a"), maxf(2.0, s * 0.06))
	ci.draw_line(c + Vector2(0.3, -0.16) * s, c + Vector2(0.3, 0.36) * s, Color("8a6a3a"), maxf(2.0, s * 0.06))
	ci.draw_circle(c + Vector2(0, -0.36) * s, s * 0.08, Color(1.0, 0.55, 0.15))

func _mold_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	var r := Rect2(c + Vector2(-0.36, -0.06) * s, Vector2(0.72, 0.32) * s)
	ci.draw_rect(r, Color("4a4a52"))
	ci.draw_rect(Rect2(r.position + Vector2(0.06, 0.04) * s, Vector2(0.6, 0.14) * s), Color(1.0, 0.55, 0.15))
	ci.draw_circle(c + Vector2(0, -0.3) * s, s * 0.08, Color(1.0, 0.55, 0.15))

func _draw_awning(ci: CanvasItem, c: Vector2i, data: Dictionary) -> void:
	var a := 0.6 if bool(data.get("ghost", false)) else 1.0
	var T := float(CThreatKit.T)
	var p := WorldData.cell_to_pos(c)
	var l := p + Vector2(-(AWN_HALF + 0.5) * T, -T * 0.25)
	var r := p + Vector2((AWN_HALF + 0.5) * T, -T * 0.55)
	if bool(data.get("ghost", false)):
		ci.draw_rect(Rect2(Vector2((c.x - AWN_HALF) * T, (c.y - 12) * T), Vector2((AWN_HALF * 2 + 1) * T, 12 * T)), Color(0.75, 0.8, 0.9, 0.1))
	ci.draw_line(l + Vector2(0, 2), r + Vector2(0, 2), Color(0, 0, 0, 0.4 * a), 4.0)
	ci.draw_line(l, r, Color(Color("c0c4cc"), a), 3.0)
	ci.draw_line(l + Vector2(0, -1.5), r + Vector2(0, -1.5), Color(1, 1, 1, 0.5 * a), 1.0)
	for sx: float in [-AWN_HALF * T * 0.8, AWN_HALF * T * 0.8]:
		var top := l.lerp(r, (sx + (AWN_HALF + 0.5) * T) / ((AWN_HALF * 2 + 1) * T))
		ci.draw_line(top, Vector2(top.x, p.y + T * 0.5), Color(Color("8a6a3a"), a), 2.0)

func _draw_mold(ci: CanvasItem, c: Vector2i, data: Dictionary) -> void:
	var a := 0.6 if bool(data.get("ghost", false)) else 1.0
	var T := float(CThreatKit.T)
	var p := WorldData.cell_to_pos(c)
	var r := Rect2(p + Vector2(-(MOLD_HALF + 0.4) * T, T * 0.05), Vector2((MOLD_HALF * 2 + 0.8) * T, T * 0.45))
	ci.draw_rect(r, Color(Color("4a4a52"), a))
	ci.draw_rect(r, Color(Color("9a9aa4"), a), false, 1.0)
	var fill := clampf(float(int(data.get("n", 0)) % 5) / 5.0, 0.0, 1.0)
	if fill > 0.0:
		ci.draw_rect(Rect2(r.position + Vector2(2, r.size.y * (1.0 - fill * 0.8) - 1), Vector2((r.size.x - 4), r.size.y * fill * 0.8)), Color(1.0, 0.55, 0.15, a))

# ------------------------------------------------------------------ tick

func tick(delta: float) -> void:
	_t += delta
	var f := CThreatKit.front(main)
	_aw = CThreatKit.placed_cells(AWNING)
	_mo = CThreatKit.placed_cells(MOLD)
	if phase == 0 and f.y >= _gate - 60 and f.y < _last:
		phase = 1
		ThreatDirector.announce(self)
		MsgLine.say("Ironfall ahead: molten iron drips from tall ceilings", MsgLine.HIGH, 3.6, Color("ffa04a"), "info")
	if phase <= 1 and _in_band(f):
		phase = 2
	if phase >= 1:
		_scan_t -= delta
		if _scan_t <= 0.0:
			_scan_t = 1.5
			_scan_drips(f)
		_tick_drips(delta)
	_tick_drops(delta)
	for c in slag.keys():
		slag[c] = float(slag[c]) - delta
		if float(slag[c]) <= 0.0:
			slag.erase(c)
	for a: Ant in CThreatKit.ants(main, Vector2i(_gate, _last + 40)):
		if _stunned.has(a):
			continue
		CThreatKit.slow(a, KEY + "_slag", 0.5 if slag.has(a.cell) or slag.has(a.cell + Vector2i(0, 1)) else 1.0)
	for a in _stunned.keys():
		if not is_instance_valid(a):
			_stunned.erase(a)
			continue
		_stunned[a] = float(_stunned[a]) - delta
		if float(_stunned[a]) <= 0.0:
			_stunned.erase(a)
			CThreatKit.slow(a, KEY)
	for s in sparks:
		s.t += delta
		s.p += (s.v as Vector2) * delta
		s.v += Vector2(0, 300) * delta
	sparks = sparks.filter(func(s: Dictionary) -> bool: return float(s.t) < 0.7)
	_tick_resolve(delta)
	queue_redraw()
	_over.queue_redraw()

## Ceiling drip points round the front: an open cell under solid rock with 3+ open cells below it.
func _scan_drips(f: Vector2i) -> void:
	for c in drips.keys():
		if Vector2(c - f).length() > 48.0 or not world.is_open(c) or world.is_open(c + Vector2i(0, -1)):
			drips.erase(c)
	if drips.size() >= MAX_DRIPS:
		return
	var cands: Array[Vector2i] = []
	for dy in range(-SCAN_R.y, SCAN_R.y + 1):
		for dx in range(-SCAN_R.x, SCAN_R.x + 1):
			var c := f + Vector2i(dx, dy)
			if not _in_band(c) or not world.in_bounds(c) or not world.is_open(c):
				continue
			if world.is_open(c + Vector2i(0, -1)) or drips.has(c):
				continue
			if CThreatKit.span_h(world, c + Vector2i(0, 2), 3) < 3 or not world.is_open(c + Vector2i(0, 1)):
				continue   # too low a ceiling: no room for a drop to fall
			var near := false
			for o: Vector2i in drips:
				if absi(o.x - c.x) <= 3 and absi(o.y - c.y) <= 6:
					near = true
					break
			if not near:
				cands.append(c)
	cands.shuffle()
	for c in cands:
		if drips.size() >= MAX_DRIPS:
			break
		var clash := false
		for o: Vector2i in drips:
			if absi(o.x - c.x) <= 3 and absi(o.y - c.y) <= 6:
				clash = true
				break
		if not clash:
			var fy := c.y
			while fy < c.y + 60 and world.is_open(Vector2i(c.x, fy + 1)):
				fy += 1
			drips[c] = {"t": 0.0, "next": randf_range(1.0, GAP_T.y), "fy": fy}

func _tick_drips(delta: float) -> void:
	for c: Vector2i in drips:
		var d: Dictionary = drips[c]
		d.t = float(d.t) + delta
		if float(d.t) >= float(d.next) + BEAD_T:
			d.t = 0.0
			d.next = randf_range(GAP_T.x, GAP_T.y)
			_release(c)

## A drop leaves the bead: where will it stop? (first awning / mold / floor below it)
func _release(c: Vector2i) -> void:
	var T := float(CThreatKit.T)
	var y := c.y
	var what := "floor"
	var at := Vector2i(-1, -1)
	while true:   # (from the bead's own row: the marker points there, so an awning often stands in it)
		var hit := false
		for a in _aw:
			if a.y == y and absi(a.x - c.x) <= AWN_HALF:
				what = "awning"
				at = a
				hit = true
				break
		if hit or y >= c.y + 60 or not world.is_open(Vector2i(c.x, y + 1)):
			break
		y += 1
	if what == "floor":
		for m2 in _mo:
			if absi(m2.x - c.x) <= MOLD_HALF and absi(m2.y - y) <= 1:
				what = "mold"
				at = m2
				break
	var stop_y := (float(y) + (0.0 if what == "awning" else 0.85)) * T
	if what == "awning":
		stop_y = (float(y) - 0.4) * T
	drops.append({"x": (c.x + 0.5) * T, "y": minf((c.y + 0.6) * T, stop_y), "cx": c.x, "stop": stop_y, "what": what, "at": at, "v": 30.0})

func _tick_drops(delta: float) -> void:
	var keep: Array[Dictionary] = []
	for d in drops:
		d.v = minf(float(d.v) + 600.0 * delta, FALL * 2.0)
		d.y = float(d.y) + float(d.v) * delta
		var p := Vector2(float(d.x), float(d.y))
		# an ant in the way is hit first
		var hit_ant: Ant = null
		for a: Ant in CThreatKit.ants(main, Vector2i(int(p.y / CThreatKit.T) - 1, int(p.y / CThreatKit.T) + 1)):
			if a.position.distance_to(p) < 6.0:
				hit_ant = a
				break
		if hit_ant != null:
			_burn(hit_ant, p)
			continue
		if float(d.y) >= float(d.stop):
			_land(d)
			continue
		keep.append(d)
	drops = keep

func _burn(a: Ant, p: Vector2) -> void:
	_splash(p, Color(1.0, 0.6, 0.2), 8)
	var lv := ironhide()
	if lv >= 2:
		CThreatKit.floater(main, "rolls off", p + Vector2(0, -10), Color("d0d4dc"))
		return
	burns += 1
	_calm_t = 0.0
	CThreatKit.sfx(main, "puff", 0.7, 0.0)
	if lv == 0 and randf() < 0.3:
		lost += 1
		_stunned.erase(a)
		CThreatKit.floater(main, "burned!", p + Vector2(0, -12), Color("ff6a2a"))
		CThreatKit.lose(main, a, "iron")
	else:
		_stunned[a] = STUN_T * (0.7 if lv >= 1 else 1.0)
		CThreatKit.slow(a, KEY, 0.05, 0.05)
		CThreatKit.floater(main, "scorched", p + Vector2(0, -12), Color("ffa060"))
	if not _told_burn:
		_told_burn = true
		MsgLine.say("Molten iron burned an ant! Awnings, Ingot Molds or Ironhide stop it", MsgLine.ALARM, 4.0, Color("ffa04a"), "info")

func _land(d: Dictionary) -> void:
	var T := float(CThreatKit.T)
	var p := Vector2(float(d.x), float(d.stop))
	match str(d.what):
		"awning":
			_splash(p, Color(0.95, 0.9, 0.8), 5)
			CThreatKit.sfx(main, "puff", 1.5, -10.0)
		"mold":
			caught += 1
			Game.add_res("iron", 2)
			_splash(p, Color(1.0, 0.75, 0.3), 6)
			CThreatKit.floater(main, "+2 iron", p + Vector2(0, -12), Color("ffb070"))
			for e: Dictionary in ThreatDirector.placed(MOLD):
				if (e.cell as Vector2i) == (d.at as Vector2i):
					e.data["n"] = int(e.data.get("n", 0)) + 1
			if not _told_mold:
				_told_mold = true
				MsgLine.say("The Ingot Mold catches the iron rain: +2 iron a drop", MsgLine.HIGH, 3.0, Color("ffb070"), "iron")
		_:
			_splash(p, Color(1.0, 0.55, 0.15), 7)
			var c := WorldData.pos_to_cell(p - Vector2(0, T * 0.5))
			slag[c] = SLAG_T

func _splash(p: Vector2, col: Color, n: int) -> void:
	for i in n:
		sparks.append({"p": p, "v": Vector2(randf_range(-70, 70), randf_range(-110, -30)), "t": 0.0, "col": col})

func _tick_resolve(delta: float) -> void:
	if phase < 2:
		return
	handled = ironhide() >= 1 or not _aw.is_empty() or not _mo.is_empty()
	if not handled:
		return
	_calm_t += delta
	if _calm_t >= CALM_FOR and not resolved:
		resolved = true
		Game.add_res("iron", 14)
		MsgLine.say("The iron rain is tamed! Spilt iron gathered: +14 iron", MsgLine.HIGH, 3.6, Color("9be07e"), "check")
		CThreatKit.sfx(main, "chime", 1.0, 0.0)

# ------------------------------------------------------------------ draw

func _draw() -> void:
	var v := CThreatKit.view(main)
	var T := float(CThreatKit.T)
	# drip points: a glowing seep stain on the ceiling, a bead swelling under it, and (as it gets ready
	# to fall) a dashed plumb line showing where it will land
	for c: Vector2i in drips:
		var top := Vector2((c.x + 0.5) * T, c.y * T)
		if not v.has_point(top):
			continue
		var d: Dictionary = drips[c]
		var k := clampf((float(d.t) - float(d.next)) / BEAD_T, 0.0, 1.0)
		var flick := 0.85 + 0.15 * sin(_t * 9.0 + c.x)
		CThreatKit.glow(self, top + Vector2(0, 1), 10.0 + 12.0 * k, Color(1.0, 0.45, 0.1, (0.55 + 0.4 * k) * flick), 4)
		draw_colored_polygon(PackedVector2Array([top + Vector2(-5, 0), top + Vector2(5, 0), top + Vector2(0, 4.0 + 3.0 * k)]), Color(0.75, 0.3, 0.1))
		draw_circle(top + Vector2(0, 3.0 + 5.0 * k), 2.0 + 3.0 * k, Color(1.0, 0.65 + 0.3 * k, 0.25 + 0.55 * k))
		var fall := 0.12 + 0.4 * k
		var floor_y := (float(d.get("fy", c.y + 5)) + 1.0) * T
		draw_dashed_line(top + Vector2(0, 10), Vector2(top.x, floor_y - 2.0), Color(1.0, 0.6, 0.2, fall * 0.6), 1.0, 4.0)
		draw_line(Vector2(top.x - 4, floor_y - 1), Vector2(top.x + 4, floor_y - 1), Color(1.0, 0.55, 0.2, fall), 1.5)
	for c: Vector2i in slag:
		var p := WorldData.cell_to_pos(c) + Vector2(0, T * 0.35)
		if not v.has_point(p):
			continue
		var k := clampf(float(slag[c]) / SLAG_T, 0.0, 1.0)
		draw_rect(Rect2(p + Vector2(-T * 0.6, -1.5), Vector2(T * 1.2, 3.0)), Color(1.0, 0.4 + 0.3 * k, 0.1, 0.35 + 0.5 * k))

## Above the ants: falling drops, burned ants, sparks.
func _draw_over() -> void:
	var o := _over
	var v := CThreatKit.view(main)
	for d in drops:
		var p := Vector2(float(d.x), float(d.y))
		if not v.has_point(p):
			continue
		o.draw_line(p - Vector2(0, 9), p, Color(1.0, 0.6, 0.2, 0.7), 2.5)
		o.draw_circle(p, 3.0, Color(1.0, 0.92, 0.6))
	for a in _stunned:
		if is_instance_valid(a) and v.has_point(a.position):
			o.draw_circle(a.position, 8.0, Color(1.0, 0.4, 0.1, 0.25))
			for i in 2:
				var ph := fmod(_t * 1.5 + i * 0.5, 1.0)
				o.draw_circle(a.position + Vector2(sin(_t * 4.0 + i) * 3.0, -6.0 - ph * 12.0), 1.5 + ph * 2.5, Color(0.6, 0.55, 0.5, 0.5 * (1.0 - ph)))
	for s in sparks:
		var k := float(s.t) / 0.7
		o.draw_circle(s.p, 1.4, Color(s.col as Color, 1.0 - k))

func _exit_tree() -> void:
	CThreatKit.clear_key(main, KEY)
	CThreatKit.clear_key(main, KEY + "_slag")

## Pacing bot: Ironhide, and an Ingot Mold under the nearest drip (it pays).
func bot_act(_bot: Node) -> String:
	var f := CThreatKit.front(main)
	if phase < 2 or not _in_band(f):
		return ""
	var note := CThreatKit.bot_answer(main, "ironhide", "", f, 0.0)
	if note != "":
		return note
	for c: Vector2i in drips:
		if Vector2(c - f).length() > 20.0:
			continue
		var y := c.y
		while y < c.y + 40 and world.is_open(Vector2i(c.x, y + 1)):
			y += 1
		var fl := Vector2i(c.x, y)
		if not CThreatKit.build_near(MOLD, fl, 1.5) and _can_mold(fl) == "" and CThreatKit.leaves_half(MOLD_COST):
			if ThreatDirector.inst.place_now(MOLD, fl) == "":
				return "built Ingot Mold under a drip at %s" % fl
	return ""
