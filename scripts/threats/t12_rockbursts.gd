extends BandThreat
## Band 12, Starstone Deeps: ROCK BURSTS.
## Starstone is pressure rock. Every tile dug in the band loads PRESSURE into the rock round the dig front
## (a ring round the front fills cyan -> red); it bleeds off slowly by itself. Dig too fast (a held drill,
## many diggers) and the ring fills: the walls crackle and glow for a beat (telegraph), then the rock
## BURSTS - shards fly, ants nearby are stunned, one standing right at it can be lost, and loose
## starstone falls back into the tunnel (a few cracked tiles to clear).
## Answers:
##   tactic   controlled bites: a PERFECT strike (on the timing ring) eases the pressure instead of adding
##   build    Rock Brace (Build tool): bursts within 6 cells are absorbed, pressure bleeds faster near it
##   upgrade  Relief Bores (Shop): I pressure bleeds twice as fast, II and builds half as fast
##   caste    Diggers read the rock: their digging adds no pressure and each one at the front bleeds it
## Resolved: an answer in use and no burst while the colony digs on -> "The Starstone is calm".

const KEY := "t12_burst"
const DIG_ADD := 0.012       ## pressure per tile dug in the band by the ants (they widen slowly)
const HELD_ADD := 0.05       ## per held / off-beat strike of the player's drill (whatever it breaks)
const PERFECT_EASE := 0.07   ## a perfect strike takes this much off
const BLEED := 0.03          ## per second, on its own
const BRACE_R := 6.0
const STUN_T := 5.0
const CRACKLE_T := 2.0
const CALM_FOR := 45.0

var pressure := 0.0
var braces: Array[Vector2i] = []   ## placed Rock Braces (ThreatDirector.placed, refreshed each tick)
var bursts := 0
var absorbed := 0
var perfects := 0
var lost := 0
var phase := 0
var resolved := false
var _gate := 3900
var _last := 4539
var _t := 0.0
var _calm_t := 0.0
var _crackle := -1.0          ## > 0: seconds into the pre-burst crackle
var _burst_at := Vector2i(-1, -1)
var _shards: Array[Dictionary] = []   ## {p, v, t, col}
var _stunned := {}            ## Ant -> seconds left
var _flash := {}              ## brace cell -> time it absorbed a burst
var _told_fast := false
var _ease_pop := 0.0
var _over: Node2D
var _boom := {}               ## {p, t}: the last burst's flash
var _fallen := {}             ## cell -> time loose starstone fell there (outlined for a few seconds)

func _init() -> void:
	id = "rockburst"
	band_tier = 12
	title = "Rock bursts"
	blurb = "Starstone is under pressure: dig it too fast and the walls burst, stunning ants and refilling tunnels."
	answers = [
		{"kind": "tactic", "name": "Bite on the beat", "how": "PERFECT strikes ease the pressure; a held drill builds it"},
		{"kind": "build", "name": "Rock Brace", "how": "Absorbs bursts within 6 cells; pressure bleeds faster near it"},
		{"kind": "upgrade", "name": "Relief Bores", "how": "Pressure bleeds off twice as fast; tier II: builds half as fast"},
		{"kind": "caste", "name": "Diggers", "how": "They read the rock: no pressure from their digging"},
	]

func setup(m: Node) -> void:
	super.setup(m)
	var r := CThreatKit.band_rows(band_tier)
	_gate = r.x
	_last = r.y
	_register_build()
	CThreatIcons.register()
	_over = CThreatKit.overlay(self, _draw_over)
	world.tile_dug.connect(_on_dug)
	if main.strike != null:
		main.strike.struck.connect(_on_struck)

func accent() -> Color:
	return Color("8fb0ff")

func urgency() -> float:
	if _crackle >= 0.0:
		return 1.0
	return clampf(pressure, 0.1, 0.9) if phase >= 2 and not resolved else 0.1

func focus_cell() -> Vector2i:
	return CThreatKit.front(main)

## A cracked boulder throwing shards.
func draw_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	var pts := PackedVector2Array()
	for i in 8:
		var ang := i * TAU / 8.0
		pts.append(c + Vector2(cos(ang), sin(ang)) * s * (0.3 if i % 2 == 0 else 0.26))
	ci.draw_colored_polygon(pts, Color(0.2, 0.24, 0.45))
	ci.draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0.7, 0.8, 1.0), maxf(1.5, s * 0.04))
	ci.draw_line(c + Vector2(-0.1, -0.2) * s, c + Vector2(0.05, 0.02) * s, Color(0.95, 0.97, 1.0), maxf(1.5, s * 0.05))
	ci.draw_line(c + Vector2(0.05, 0.02) * s, c + Vector2(-0.04, 0.22) * s, Color(0.95, 0.97, 1.0), maxf(1.5, s * 0.05))
	for i in 4:
		var ang := -PI * 0.15 + i * PI * 0.45
		var d := Vector2(cos(ang), sin(ang))
		ci.draw_line(c + d * s * 0.36, c + d * s * 0.48, Color(0.85, 0.9, 1.0), maxf(1.5, s * 0.05))

func status() -> String:
	if _crackle >= 0.0:
		return "The rock is about to burst!"
	if resolved and _calm_t >= CALM_FOR:   # (a burst starts the wait for calm again)
		return "The Starstone is calm"
	if phase >= 2:
		return "Rock pressure %d%%" % roundi(pressure * 100.0)
	return ""

func relief() -> int:
	return Game.level("relief")

func _in_band(c: Vector2i) -> bool:
	return c.y >= _gate + 2 and c.y <= _last

const BUILD_ID := "rock_brace"
const BRACE_COST := {"stone": 16, "amber": 6}

func _register_build() -> void:
	ThreatDirector.add_build(BUILD_ID, "Rock Brace", _brace_icon, BRACE_COST, _can_brace, _place_brace,
		_draw_brace, "Absorbs rock bursts within 6 cells", band_tier)

func _can_brace(c: Vector2i) -> String:
	return CThreatKit.build_spot(world, c, Vector2i(_gate - 10, SliceDeepBands.CORE_BOTTOM))

func _place_brace(c: Vector2i) -> Variant:
	CThreatKit.floater(main, "braced", WorldData.cell_to_pos(c) + Vector2(0, -16), Color("ffd27a"))
	CThreatKit.sfx(main, "thunk", 1.0, -2.0)
	return {}

func _brace_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	_brace_shape(ci, c, s / 16.0, 1.0)

func _brace_shape(ci: CanvasItem, p: Vector2, k: float, a: float) -> void:
	ci.draw_line(p + Vector2(-4, 7) * k, p + Vector2(-2, -6) * k, Color(Color("8a6a3a"), a), 3.0 * k)
	ci.draw_line(p + Vector2(4, 7) * k, p + Vector2(2, -6) * k, Color(Color("8a6a3a"), a), 3.0 * k)
	ci.draw_line(p + Vector2(-7, -6) * k, p + Vector2(7, -6) * k, Color(Color("b0b4bc"), a), 3.0 * k)
	ci.draw_line(p + Vector2(-6, 7) * k, p + Vector2(6, 7) * k, Color(Color("b0b4bc"), a), 2.0 * k)

func _draw_brace(ci: CanvasItem, c: Vector2i, data: Dictionary) -> void:
	var p := WorldData.cell_to_pos(c)
	var a := 0.6 if bool(data.get("ghost", false)) else 1.0
	var fl := clampf(1.0 - (_t - float(_flash.get(c, -10.0))) / 0.8, 0.0, 1.0)
	ci.draw_arc(p, BRACE_R * CThreatKit.T, 0, TAU, 48, Color(1.0, 0.82, 0.45, (0.2 + 0.6 * fl) * a), 1.5 + 2.0 * fl)
	_brace_shape(ci, p, 1.0, a)

func _braced(c: Vector2i) -> Vector2i:
	for b in braces:
		if Vector2(c - b).length() <= BRACE_R:
			return b
	return Vector2i(-1, -1)

# ------------------------------------------------------------------ pressure in

func _gain_k() -> float:
	return 0.5 if relief() >= 2 else 1.0

func _on_dug(c: Vector2i, _old: int) -> void:
	if phase < 2 or not _in_band(c):
		return
	var f := CThreatKit.front(main)
	if absi(c.x - f.x) <= 2 and absi(c.y - f.y) <= 3:
		return   # the player's own bite: counted per strike (_on_struck)
	# who dug it? a Digger caste ant standing beside it reads the rock: no pressure
	for a: Ant in main.js.ants:
		if is_instance_valid(a) and a.caste == "digger" and Vector2(a.cell - c).length() <= 1.6:
			return
	pressure += DIG_ADD * _gain_k()

func _on_struck(c: Vector2i, broke: bool, perfect: bool) -> void:
	if phase < 2 or not _in_band(c):
		return
	if perfect:
		pressure = maxf(0.0, pressure - PERFECT_EASE)
		perfects += 1
		if _t - _ease_pop > 1.2:
			_ease_pop = _t
			CThreatKit.floater(main, "pressure eased", WorldData.cell_to_pos(c) + Vector2(0, -16), Color("8fe0ff"))
	else:
		pressure += HELD_ADD * _gain_k() * (1.0 if broke else 0.5)
		if pressure > 0.6 and not _told_fast:
			_told_fast = true
			MsgLine.say("Pressure builds: bite on the beat (PERFECT) or brace the rock", MsgLine.HIGH, 3.6, Color("8fb8ff"), "info")

# ------------------------------------------------------------------ tick

func tick(delta: float) -> void:
	_t += delta
	var f := CThreatKit.front(main)
	braces = CThreatKit.placed_cells(BUILD_ID)
	if phase == 0 and f.y >= _gate - 60 and f.y < _last:
		phase = 1
		ThreatDirector.announce(self)
		MsgLine.say("Starstone ahead is under pressure: dig it too fast and it bursts", MsgLine.HIGH, 3.6, Color("8fb8ff"), "info")
	if phase <= 1 and _in_band(f):
		phase = 2
		active = true
	if phase >= 2:
		var bleed := BLEED * (2.0 if relief() >= 1 else 1.0)
		if _braced(f).x >= 0 or _near_brace(f, 10.0):
			bleed += 0.03
		for a: Ant in CThreatKit.ants(main, Vector2i(f.y - 6, f.y + 6)):
			if a.caste == "digger" and absi(a.cell.x - f.x) <= 6:
				bleed += 0.01
		pressure = maxf(0.0, pressure - bleed * delta)
		if _in_band(f) and pressure >= 1.0 and _crackle < 0.0:
			_crackle = 0.0
			_burst_at = _pick_wall(f)
			CThreatKit.sfx(main, "crunch", 0.6, 0.0)
			MsgLine.say("The starstone groans...", MsgLine.HIGH, 1.6, Color("aac4ff"), "info")
		if _crackle >= 0.0:
			_crackle += delta
			if _crackle >= CRACKLE_T:
				_crackle = -1.0
				_burst(_burst_at)
	for a in _stunned.keys():
		if not is_instance_valid(a):
			_stunned.erase(a)
			continue
		_stunned[a] = float(_stunned[a]) - delta
		if float(_stunned[a]) <= 0.0:
			_stunned.erase(a)
			CThreatKit.slow(a, KEY)
	for s in _shards:
		s.t += delta
		s.p += (s.v as Vector2) * delta
		s.v += Vector2(0, 260) * delta
	_shards = _shards.filter(func(s: Dictionary) -> bool: return float(s.t) < 0.9)
	_tick_resolve(delta, f)
	queue_redraw()
	_over.queue_redraw()

func _near_brace(c: Vector2i, r: float) -> bool:
	for b in braces:
		if Vector2(c - b).length() <= r:
			return true
	return false

## A solid wall cell beside the tunnel near the front (where the burst comes out of).
func _pick_wall(f: Vector2i) -> Vector2i:
	var cands: Array[Vector2i] = []
	for dy in range(-6, 3):
		for dx in range(-5, 6):
			var c := f + Vector2i(dx, dy)
			if not world.in_bounds(c) or not world.is_solid(c) or not _in_band(c):
				continue
			if world.get_tile(c) == Tiles.BEDROCK:
				continue
			for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP]:
				if world.is_open(c + d):
					cands.append(c)
					break
	if cands.is_empty():
		return f
	return cands[randi() % cands.size()]

func _burst(at: Vector2i) -> void:
	var p := WorldData.cell_to_pos(at)
	var b := _braced(at)
	pressure = 0.35
	if b.x >= 0:
		absorbed += 1
		_flash[b] = _t
		CThreatKit.sfx(main, "clink", 0.7, 0.0)
		CThreatKit.shake(main, 0.15, Vector2(0, 2))
		CThreatKit.floater(main, "BRACED!", WorldData.cell_to_pos(b) + Vector2(0, -16), Color("ffd27a"))
		for i in 10:
			_shards.append({"p": p, "v": Vector2(randf_range(-60, 60), randf_range(-90, -20)), "t": 0.3, "col": Color("ffd27a")})
		return
	bursts += 1
	_calm_t = 0.0
	_boom = {"p": p, "t": _t}
	CThreatKit.sfx(main, "boom", 1.3, 2.0)
	CThreatKit.shake(main, 0.55, Vector2(randf_range(-6, 6), 5))
	for i in 40:
		var ang := randf() * TAU
		_shards.append({"p": p, "v": Vector2(cos(ang), sin(ang)) * randf_range(80, 240), "t": 0.0, "col": Color(0.75, 0.82, 1.0)})
	# ants nearby are knocked flat; one right at the wall may be lost
	var killed := false
	for a: Ant in CThreatKit.ants(main):
		var d := Vector2(a.cell - at).length()
		if d > 4.5:
			continue
		if d <= 1.5 and not killed and randf() < 0.5:
			killed = true
			lost += 1
			_stunned.erase(a)
			CThreatKit.floater(main, "crushed!", a.position + Vector2(0, -12), Color("ff8a6a"))
			CThreatKit.lose(main, a, "rock")
			continue
		_stunned[a] = STUN_T
		CThreatKit.slow(a, KEY, 0.05, 0.05)
		CThreatKit.floater(main, "stunned", a.position + Vector2(0, -12), Color("c8d4ff"))
	# loose starstone falls back into the tunnel round the burst
	var filled := 0
	for dy in range(-2, 3):
		for dx in range(-3, 4):
			var c := at + Vector2i(dx, dy)
			if filled >= 5 or not CThreatKit.can_fill(main, c) or randf() < 0.45:
				continue
			CThreatKit.fill_rubble(main, c, Tiles.STARSTONE)
			_fallen[c] = _t
			filled += 1
	if bursts == 1:
		MsgLine.say("ROCK BURST! Bite on the beat, place a Rock Brace, or buy Relief Bores", MsgLine.ALARM, 4.0, Color("aac4ff"), "info")

func _tick_resolve(delta: float, f: Vector2i) -> void:
	if phase < 2 or not _in_band(f):
		return
	handled = relief() >= 1 or not braces.is_empty() or perfects >= 6
	if not handled:
		for a: Ant in main.js.ants:
			if is_instance_valid(a) and a.caste == "digger":
				handled = true
				break
	if not handled:
		return
	_calm_t += delta
	if _calm_t >= CALM_FOR and not resolved:
		resolved = true
		Game.add_res("amber", 10)
		Game.add_res("sugar", 10)
		MsgLine.say("The Starstone is calm! Loose diamonds: +10 amber, +10 sugar", MsgLine.HIGH, 3.6, Color("9be07e"), "check")
		CThreatKit.sfx(main, "chime", 1.0, 0.0)

# ------------------------------------------------------------------ draw

func _draw() -> void:
	var v := CThreatKit.view(main)
	var T := float(CThreatKit.T)
	var f := CThreatKit.front(main)
	# telegraph: pressure glints twinkle in the starstone ahead
	if phase >= 1:
		var y0 := maxi(int(v.position.y / T), _gate)
		var y1 := mini(int(v.end.y / T), _last)
		var x0 := int(v.position.x / T)
		var x1 := int(v.end.x / T)
		for y in range(y0, y1 + 1, 3):
			for x in range(x0, x1 + 1, 3):
				var hsh := (x * 73856093) ^ (y * 19349663)
				if hsh % 7 != 0:
					continue
				var c := Vector2i(x, y)
				if not world.in_bounds(c) or world.get_tile(c) != Tiles.STARSTONE:
					continue
				var tw := 0.5 + 0.5 * sin(_t * (1.5 + (hsh % 5) * 0.4) + hsh)
				var p := Vector2(c) * T + Vector2(6, 6)
				var a := 0.15 + 0.5 * tw * (0.4 + pressure)
				draw_line(p - Vector2(2.5, 0), p + Vector2(2.5, 0), Color(0.75, 0.85, 1.0, a), 1.0)
				draw_line(p - Vector2(0, 2.5), p + Vector2(0, 2.5), Color(0.75, 0.85, 1.0, a), 1.0)

## Above the ants: the pressure ring, the pre-burst crackle, stunned ants, shards, the Diggers' calm tick.
func _draw_over() -> void:
	var o := _over
	var v := CThreatKit.view(main)
	var f := CThreatKit.front(main)
	# the pressure ring round the dig front
	if phase >= 2 and _in_band(f):
		var p := WorldData.cell_to_pos(f)
		var col := Color(0.45, 0.85, 1.0).lerp(Color(1.0, 0.3, 0.2), clampf(pressure, 0.0, 1.0))
		o.draw_arc(p, 22.0, 0, TAU, 40, Color(0, 0, 0, 0.35), 4.0)
		if pressure > 0.01:
			o.draw_arc(p, 22.0, -PI / 2, -PI / 2 + TAU * clampf(pressure, 0.0, 1.0), 40, col, 3.0)
	# pre-burst crackle: the wall glows and cracks spread
	if _crackle >= 0.0 and _burst_at.x >= 0:
		var p := WorldData.cell_to_pos(_burst_at)
		var k := _crackle / CRACKLE_T
		o.draw_circle(p, 8.0 + 14.0 * k, Color(0.7, 0.8, 1.0, 0.18 + 0.3 * k))
		for i in 7:
			var ang := i * TAU / 7.0 + 0.3
			o.draw_line(p, p + Vector2(cos(ang), sin(ang)) * (5.0 + 16.0 * k), Color(0.9, 0.95, 1.0, 0.8), 1.2)
	# Diggers reading the rock: a calm blue tick over each digger in the band
	if phase >= 2:
		for a: Ant in CThreatKit.ants(main, Vector2i(_gate, _last)):
			if a.caste == "digger" and v.has_point(a.position):
				o.draw_arc(a.position + Vector2(0, -12), 3.5, PI, TAU, 8, Color(0.55, 0.9, 1.0, 0.8), 1.5)
	for a in _stunned:
		if is_instance_valid(a) and v.has_point(a.position):
			for i in 3:
				var ang := _t * 5.0 + i * TAU / 3.0
				o.draw_circle(a.position + Vector2(cos(ang) * 6.0, -10 + sin(ang) * 2.0), 1.5, Color(1, 1, 0.7, 0.9))
	if not _boom.is_empty() and _t - float(_boom.t) < 1.2:
		var k := (_t - float(_boom.t)) / 1.2
		var bp: Vector2 = _boom.p
		o.draw_circle(bp, 10.0 + 50.0 * k, Color(0.8, 0.88, 1.0, 0.35 * (1.0 - k)))
		o.draw_arc(bp, 14.0 + 70.0 * k, 0, TAU, 40, Color(1, 1, 1, 0.8 * (1.0 - k)), 3.0)
	for c: Vector2i in _fallen.keys():
		var age := _t - float(_fallen[c])
		if age > 4.0 or not world.is_solid(c):
			_fallen.erase(c)
			continue
		var r := Rect2(Vector2(c) * CThreatKit.T, Vector2.ONE * CThreatKit.T).grow(-1)
		o.draw_rect(r, Color(0.8, 0.88, 1.0, 0.7 * (1.0 - age / 4.0)), false, 1.5)
	for s in _shards:
		var k := float(s.t) / 0.9
		var sp: Vector2 = s.p
		var sv: Vector2 = s.v
		o.draw_line(sp, sp - sv.normalized() * 4.0, Color(s.col as Color, 1.0 - k), 2.0)

func _exit_tree() -> void:
	CThreatKit.clear_key(main, KEY)

## Pacing bot: Relief Bores, a Rock Brace by the front every ~30 rows; it eases off the drill while the
## pressure ring is nearly full (hold_drill).
func bot_act(_bot: Node) -> String:
	var f := CThreatKit.front(main)
	if phase < 2 or not _in_band(f):
		return ""
	return CThreatKit.bot_answer(main, "relief", BUILD_ID, f + Vector2i(0, -3), 9.0)

func hold_drill() -> bool:
	if phase < 2 or not _in_band(CThreatKit.front(main)):
		return false
	if pressure > 0.88 or _crackle >= 0.0:
		_bot_rest = true
	elif pressure < 0.55:
		_bot_rest = false
	return _bot_rest

var _bot_rest := false
