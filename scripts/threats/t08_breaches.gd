extends BThreat
## Band VIII, Abyssal Aquifer - PRESSURE BREACHES. The sea in the rock pushes on the walls of the bore:
## near the dig front a wall starts to weep, then bursts into a spring that pours water into the tunnels
## for half a minute (it floods the dig face; ants under water too long are swept away).
##   TELEGRAPH  a wall beside the tunnel weeps: a dark wet stain, drips, a hiss, "BULKHEAD IT" (11 s)
##   EVENT      the wall bursts (boom, jet of water): a spring pours ~2.6 water/s for 22 s
##   ANSWERS    build   Bulkhead    an iron hatch on the weeping wall or the spring: it holds / caps it
##              upgrade Bore Pumps   (exists; IV is sold here) pumps the flood off the dig front
##              caste   Diver        a Diver swims to the spring and plugs it
##              build   Cistern      Menu > Water tools > Drain below the bore banks the water (sugar)
##              tactic  Seal it off  the Water tools' Seal closes the tunnel above the spring
##   RESOLVED   a weeping wall bulkheaded in time, or a spring capped / plugged: "+clay" (the burst's mud)

const FIRST_AFTER := 16.0
const GAP := Vector2(55.0, 80.0)
const WARN := 16.0
const RATE := 6.0                 ## water mass per second from a spring (a real gush: it fills the bore)
const BULK_DY := 6                ## a bulkhead braces the walls this many rows above and below it ...
const BULK_DX := 3                ## ... and this many columns either side (both walls of the bore)
const HOLD_T := 3.0               ## s a braced wall weeps before the bulkhead visibly holds it
const SPRING_T := 22.0
const DIVER_PLUG := 5.0           ## seconds a diver needs at the spring
const BULK_COST := {"stone": 10, "iron": 8}   ## not clay/fungus: the Mandibles IX gate needs them

var _clock := FIRST_AFTER
var weep := Vector2i(-1, -1)      ## the weeping wall cell
var _weep_t := -1.0
var spring := Vector2i(-1, -1)    ## the open spring cell
var _spring_t := -1.0
var _pour := 0.0                  ## water poured by the current spring
var _diver_t := 0.0
var _diver: Ant = null
var bursts := 0
var capped := 0
var _jets: Array[Dictionary] = []
var _drips: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _banked0 := 0.0
var _wet_t := 0.0                 ## seconds of this spring the dig front stood flooded
var _held_by := Vector2i(-1, -1)  ## the bulkhead bracing the weeping wall (it will hold), or (-1,-1)

func _init() -> void:
	id = "breaches"
	band_tier = 8
	title = "Pressure breaches"
	blurb = "The sea in the rock bursts through the walls and floods the bore"
	answers = [
		{"kind": "build", "name": "Bulkhead", "how": "An iron hatch on a bore wall: braces the walls around it (build ahead!), caps a spring"},
		{"kind": "upgrade", "name": "Bore Pumps", "how": "Shop: pump the flood off the dig front"},
		{"kind": "caste", "name": "Diver", "how": "A Diver swims to the spring and plugs it", "where": "Menu > Evolve, Brood"},
		{"kind": "build", "name": "Cistern", "how": "A Drain below the bore banks the water", "where": "Menu > Water tools"},
		{"kind": "tactic", "name": "Seal it off", "how": "Seal the tunnel between the spring and the dig", "where": "Menu > Water tools"},
	]

func setup(_main: Node) -> void:
	super.setup(_main)
	_rng.seed = 8008
	ThreatDirector.add_build("bulkhead", "Bulkhead", _icon_bulk, BULK_COST, bulk_why, _place_bulk, _draw_bulk,
		"Iron hatch on a bore wall: braces nearby walls", band_tier)

func _icon_bulk(ci: CanvasItem, c: Vector2, sz: float) -> void:
	BThreatArt.bulkhead_icon(ci, c, sz)

func accent() -> Color:
	return Color("72c8ff")

func draw_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	BThreatArt.breach_icon(ci, c, s)

func urgency() -> float:
	if spring.x >= 0:
		return 1.0
	return 0.4 + 0.5 * clampf((t - _weep_t) / WARN, 0.0, 1.0) if weep.x >= 0 else 0.0

func focus_cell() -> Vector2i:
	return spring if spring.x >= 0 else weep

func marker_text() -> String:
	if spring.x >= 0:
		return "SPRING! %ds" % ceili(maxf(0.0, _spring_t + SPRING_T - t))
	if weep.x >= 0:
		return "BULKHEAD HOLDING" if _held_by.x >= 0 else "BURSTS IN %ds" % ceili(maxf(0.0, _weep_t + WARN - t))
	return ""

func status() -> String:
	if weep.x >= 0 and _held_by.x >= 0:
		return "Wall weeping: your bulkhead braces it"
	if spring.x >= 0:
		return "Spring pouring %ds" % ceili(maxf(0.0, _spring_t + SPRING_T - t)) + (" (Diver on it)" if _diver != null else "")
	if weep.x >= 0:
		return "Wall weeping: bursts in %ds" % ceili(maxf(0.0, _weep_t + WARN - t))
	return ""

func tick(delta: float) -> void:
	super.tick(delta)
	if _frozen:
		return
	handled = Game.level("pumps") >= 4 or caste_count("diver") > 0 or not ThreatDirector.placed("bulkhead").is_empty()
	_tick_particles(delta)
	if weep.x >= 0:
		phase = "telegraph"
		if _rng.randf() < delta * 6.0:
			_drips.append({"p": WorldData.cell_to_pos(weep) + Vector2(_rng.randf_range(-5, 5), 4), "v": Vector2(_side(weep) * 10.0, 0), "t": 0.0})
		if fmod(t, 1.3) < delta:
			sfx("puff", 0.6 + 0.3 * (t - _weep_t) / WARN, -12.0)
		if _held_by.x < 0:
			_held_by = _brace_for(weep)   # (a bulkhead built while it weeps braces it too)
		if _held_by.x >= 0 and t - _weep_t >= HOLD_T:
			var hb := _held_by
			_held_by = Vector2i(-1, -1)
			fx("burst", WorldData.cell_to_pos(hb), Color("9be07e"), 1.0, "", 34.0)
			fx("text", WorldData.cell_to_pos(weep) + Vector2(0, -14), Color("9be07e"), 1.6, "HELD!")
			shake(0.3)
			_cap("Your bulkhead held the sea back", weep)
			return
		if world.is_open(weep) and t - _weep_t < WARN:   # the player dug the weeping wall: it bursts now
			_burst()
		elif t - _weep_t >= WARN:
			_burst()
		return
	if spring.x >= 0:
		phase = "event"
		_tick_spring(delta)
		return
	if phase == "event":
		phase = "calm"
	if not front_in_band(0):
		return
	_clock -= delta
	if _clock <= 0.0:
		_start_weep()

func _side(c: Vector2i) -> float:
	if world.is_open(c + Vector2i.LEFT):
		return -1.0
	if world.is_open(c + Vector2i.RIGHT):
		return 1.0
	return 0.0

func _start_weep() -> void:
	var f := front()
	var reach: Dictionary = main.js.reach()
	var best := Vector2i(-1, -1)
	var bs := -INF
	for i in 300:
		var c := f + Vector2i(_rng.randi_range(-8, 8), _rng.randi_range(-22, -4))
		if not in_band(c) or not reach.has(c):
			continue
		for dir: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT]:
			var w := c + dir
			var tl := world.get_tile(w)
			if tl == Tiles.AIR or tl == Tiles.BEDROCK or tl == Tiles.BUILT_WALL or Tiles.tier(tl) > band_tier:
				continue
			if world.has_flag(w, WorldData.FLAG_STRUCTURE):
				continue
			var s := -absf(float(f.y - 12 - c.y)) + _rng.randf() * 3.0
			if s > bs:
				bs = s
				best = w
	if best.x < 0:
		_clock = 6.0
		return
	weep = best
	_weep_t = t
	_held_by = _brace_for(best)
	announce()
	if _held_by.x >= 0:
		say("A wall weeps: sea pressure. Your bulkhead braces it", MsgLine.HIGH, 3.0, accent(), "storm")
	else:
		say("The wall weeps: sea pressure! Bulkhead it before it bursts", MsgLine.ALARM, 3.6, accent(), "storm")

func _burst() -> void:
	var c := weep
	weep = Vector2i(-1, -1)
	if world.is_solid(c):
		world.set_tile(c, Tiles.AIR)
	spring = c
	_spring_t = t
	_pour = 0.0
	_diver_t = 0.0
	_banked0 = main.sim.total_drained
	_wet_t = 0.0
	bursts += 1
	phase = "event"
	shake(0.7)
	sfx("boom", 1.3, -2.0)
	fx("burst", WorldData.cell_to_pos(c), accent(), 0.9, "", 30.0)
	say("Breach! Sea water pours into the bore", MsgLine.ALARM, 3.0, accent(), "storm")

func _tick_spring(delta: float) -> void:
	var p := WorldData.cell_to_pos(spring)
	# a Diver swims to the spring and plugs it
	if _diver == null or not is_instance_valid(_diver):
		_diver = null
		var d := nearest_ant(p, "diver")
		summon(d, spring, 50.0)   # a Diver back up the shaft hurries down (off screen)
		if d != null and d.position.distance_to(p) < 60.0 * TS:
			_diver = d
	if _diver != null:
		_diver_t += delta
		if _diver_t >= DIVER_PLUG:
			_cap("A Diver plugged the spring", Vector2i(-1, -1))
			return
	if t - _spring_t >= SPRING_T:
		var banked: float = main.sim.total_drained - _banked0
		spring = Vector2i(-1, -1)
		phase = "calm"
		_clock = _rng.randf_range(GAP.x, GAP.y)
		if banked > 6.0:
			resolved_n += 1
			phase = "resolved"
			say("The spring ran dry. Your cisterns banked %d of its water" % roundi(banked), MsgLine.HIGH, 3.2, Color("9be07e"), "check")
		elif _wet_t < SPRING_T * 0.25 and Game.level("pumps") > 0:
			resolved_n += 1
			phase = "resolved"
			say("The spring ran dry. Your pumps kept the dig front clear", MsgLine.HIGH, 3.2, Color("9be07e"), "check")
		else:
			say("The spring ran dry", MsgLine.NORMAL, 2.4, accent(), "info")
		return
	var out := spring + Vector2i(int(_side_open(spring)), 0)
	if not world.is_open(out):
		out = spring
	main.sim.add_water(out, RATE * delta)
	_pour += RATE * delta
	if _front_wet():
		_wet_t += delta
	for i in 4:
		_jets.append({"p": p, "v": Vector2(_side_open(spring) * _rng.randf_range(50, 110), _rng.randf_range(-40, 10)), "t": 0.0})

func _side_open(c: Vector2i) -> float:
	var s := _side(c)
	if s == 0.0:
		for d in [Vector2i(-1, 1), Vector2i(1, 1)]:
			if world.is_open(c + d):
				return float(d.x)
	return s if s != 0.0 else 1.0

## Bulkhead placed / diver plugged: the threat is answered.
func _cap(msg: String, at: Vector2i) -> void:
	var c := spring if spring.x >= 0 else weep
	if at.x >= 0:
		c = at
	spring = Vector2i(-1, -1)
	weep = Vector2i(-1, -1)
	capped += 1
	resolved_n += 1
	phase = "resolved"
	_clock = _rng.randf_range(GAP.x, GAP.y)
	_diver = null
	Game.add_res("clay", 6)
	var p := WorldData.cell_to_pos(c)
	floater("+6 clay", p + Vector2(0, -20), Color("c27a4e"))
	fx("ring", p, Color("9be07e"), 0.9, "", 22.0)
	say("%s (+6 clay from the mud)" % msg, MsgLine.HIGH, 3.0, Color("9be07e"), "check")
	sfx("clink", 0.8, -2.0)

# ------------------------------------------------------------------ bulkhead (Build tool)

func bulk_why(c: Vector2i) -> String:
	if c.y < top_row - 8 or c.y > bot_row:
		return "Bulkheads hold Aquifer walls"
	if _bulk_target(c).x >= 0:
		return ""
	var tl := world.get_tile(c)
	if tl == Tiles.AIR or tl == Tiles.BEDROCK or world.has_flag(c, WorldData.FLAG_STRUCTURE):
		return "Tap a wall of the bore"
	if not _wall_of_tunnel(c):
		return "Tap a wall beside a tunnel"
	for e: Dictionary in ThreatDirector.placed("bulkhead"):
		var w: Vector2i = e.data.get("wall", e.cell)
		if absi(w.x - c.x) <= 1 and absi(w.y - c.y) <= 2:
			return "A bulkhead already braces this wall"
	return ""

## A solid cell with an open tunnel beside it (left/right/up/down), not a cave nobody has found.
func _wall_of_tunnel(c: Vector2i) -> bool:
	if not world.is_solid(c):
		return false
	for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		if world.is_open(c + d) and not main._not_found(c + d):
			return true
	return false

func _bulk_target(c: Vector2i) -> Vector2i:
	for k: Vector2i in [weep, spring]:
		if k.x >= 0 and absi(k.x - c.x) <= 1 and absi(k.y - c.y) <= 1:
			return k
	return Vector2i(-1, -1)

## The bulkhead bracing wall cell w (BULK_DY rows, BULK_DX columns around it), or (-1, -1).
func _brace_for(w: Vector2i) -> Vector2i:
	for e: Dictionary in ThreatDirector.placed("bulkhead"):
		var b: Vector2i = e.data.get("wall", e.cell)
		if absi(b.x - w.x) <= BULK_DX and absi(b.y - w.y) <= BULK_DY:
			return b
	return Vector2i(-1, -1)

func _place_bulk(c: Vector2i) -> Variant:
	if bulk_why(c) != "":
		return null
	var tgt := _bulk_target(c)
	if tgt.x < 0:   # built ahead of time on a plain bore wall: it braces the walls around it
		fx("ring", WorldData.cell_to_pos(c), Color("9be07e"), 1.0, "", BULK_DY * TS)
		return {"wall": c}
	var was_spring := tgt == spring
	if world.is_open(tgt):
		main.sim.add_water(tgt, -main.sim.water_at(tgt))
		world.set_tile(tgt, Tiles.BUILT_WALL)
	_held_by = Vector2i(-1, -1)
	_cap("Bulkhead holds: the spring is capped" if was_spring else "Bulkhead holds: the wall won't burst", tgt)
	return {"wall": tgt}

func _draw_bulk(ci: CanvasItem, c: Vector2i, d: Dictionary) -> void:
	var tgt: Vector2i = d.get("wall", c)
	if d.get("ghost", false):
		var g := _bulk_target(c)
		tgt = g if g.x >= 0 else c
	var p := WorldData.cell_to_pos(tgt)
	var a := 0.55 if d.get("ghost", false) else 1.0
	# the stretch of bore it braces: iron straps up and down the wall
	var span := Rect2(Vector2(tgt.x - BULK_DX, tgt.y - BULK_DY) * TS, Vector2(BULK_DX * 2 + 1, BULK_DY * 2 + 1) * TS)
	if d.get("ghost", false):
		ci.draw_rect(span, Color(0.6, 1, 0.5, 0.1) if d.get("ok", false) else Color(1, 0.4, 0.3, 0.1))
		ci.draw_rect(span, Color(0.6, 1, 0.5, 0.6) if d.get("ok", false) else Color(1, 0.4, 0.3, 0.6), false, 1.5)
	else:
		for dy in [-BULK_DY, BULK_DY]:
			var q := p + Vector2(0, dy * TS)
			ci.draw_line(p, q, Color(0.55, 0.62, 0.68, 0.45), 2.0)
			ci.draw_circle(q, 2.5, Color(0.7, 0.76, 0.82, 0.7))
	ci.draw_circle(p, 10.5, Color(0.05, 0.06, 0.08, 0.8 * a))
	ci.draw_circle(p, 9.0, Color(0.23, 0.25, 0.28, a))
	ci.draw_circle(p, 7.2, Color(0.55, 0.62, 0.68, a))
	for i in 8:
		var ang := i * TAU / 8.0
		ci.draw_circle(p + Vector2(cos(ang), sin(ang)) * 8.1, 1.0, Color(0.85, 0.88, 0.92, a))
	ci.draw_line(p + Vector2(-4.5, 0), p + Vector2(4.5, 0), Color(0.16, 0.19, 0.22, a), 2.0)
	ci.draw_line(p + Vector2(0, -4.5), p + Vector2(0, 4.5), Color(0.16, 0.19, 0.22, a), 2.0)

# ------------------------------------------------------------------ drawing

func _tick_particles(delta: float) -> void:
	for j: Dictionary in _jets:
		j.t = float(j.t) + delta
		j.v = Vector2(j.v) + Vector2(0, 220) * delta
		j.p = Vector2(j.p) + Vector2(j.v) * delta
	_jets = _jets.filter(func(j: Dictionary) -> bool: return float(j.t) < 0.6)
	for d: Dictionary in _drips:
		d.t = float(d.t) + delta
		d.v = Vector2(d.v) + Vector2(0, 160) * delta
		d.p = Vector2(d.p) + Vector2(d.v) * delta
	_drips = _drips.filter(func(d: Dictionary) -> bool: return float(d.t) < 0.7)

func _draw() -> void:
	if world == null:
		return
	if weep.x >= 0:
		var k := clampf((t - _weep_t) / WARN, 0.0, 1.0)
		var p := WorldData.cell_to_pos(weep)
		var sd := _side(weep)
		# dark wet stain spreading over the wall, cracks, a bulging seam
		draw_circle(p, 12.0 + 10.0 * k, Color(0.3, 0.75, 1.0, 0.1 + 0.12 * k))
		draw_circle(p, 8.0 + 8.0 * k, Color(0.05, 0.12, 0.2, 0.5 + 0.25 * k))
		draw_circle(p, 5.0 + 4.0 * k, Color(0.2, 0.55, 0.75, 0.5 + 0.3 * k))
		var rng := RandomNumberGenerator.new()
		rng.seed = weep.x * 131 + weep.y
		for i in int(3 + 6 * k):
			var a := rng.randf() * TAU
			draw_line(p, p + Vector2(cos(a), sin(a)) * rng.randf_range(4, 9 + 6 * k), Color(0.6, 0.9, 1.0, 0.6), 1.0)
		var bulge := Vector2(sd * (1.0 + 2.0 * k) * (0.7 + 0.3 * sin(t * 18.0)), 0)
		draw_circle(p + Vector2(sd * TS * 0.5, 0) + bulge, 2.5 + 2.0 * k, Color(0.45, 0.8, 1.0, 0.8))
		if _held_by.x >= 0:   # a bulkhead braces it: a green strap from the hatch to the weeping wall
			var hp := WorldData.cell_to_pos(_held_by)
			draw_line(hp, p, Color(0.6, 1.0, 0.5, 0.5 + 0.4 * sin(t * 8.0)), 3.0)
			draw_arc(p, 14.0, 0, TAU, 24, Color(0.6, 1.0, 0.5, 0.9), 2.5)
		else:
			warn_pin(p + Vector2(sd * TS * 0.5, -2), accent(), "", k)
	if spring.x >= 0:
		var p2 := WorldData.cell_to_pos(spring)
		# the gush: a thick white-blue jet out of the wall into the bore
		var dir := _side_open(spring)
		for i in 5:
			var ph := t * 9.0 + i * 1.3
			var a0 := p2 + Vector2(0, (i - 2) * 1.6)
			var a1 := a0 + Vector2(dir * (22.0 + 6.0 * sin(ph)), 10.0 + i * 3.0)
			var a2 := a1 + Vector2(dir * 8.0, 20.0)
			draw_polyline(PackedVector2Array([a0, a1, a2]), Color(0.75, 0.93, 1.0, 0.8 - i * 0.1), 3.5 - i * 0.4)
		draw_circle(p2, 7.5 + 1.5 * sin(t * 20.0), Color(0.85, 0.97, 1.0, 0.95))
		draw_arc(p2, 11.0, 0, TAU, 24, Color(0.1, 0.2, 0.3, 0.8), 2.5)
		if _diver != null and is_instance_valid(_diver):
			var k2 := clampf(_diver_t / DIVER_PLUG, 0.0, 1.0)
			var n := int(_diver.position.distance_to(p2) / 8.0)
			for i in n:
				if (i + int(t * 6.0)) % 2 == 0:
					draw_circle(_diver.position.lerp(p2, float(i) / maxf(1.0, n)), 1.4, Color(0.7, 0.95, 1.0, 0.7))
			draw_arc(p2, 11.0, -PI * 0.5, -PI * 0.5 + TAU * k2, 24, Color("72e2ff"), 2.5)
			text_at("Diver plugging", p2 + Vector2(0, 20), Color("72e2ff"), 9)
	for j: Dictionary in _jets:
		draw_circle(j.p, 2.8, Color(0.75, 0.93, 1.0, 0.95 - float(j.t)))
	for d: Dictionary in _drips:
		draw_circle(d.p, 1.3, Color(0.55, 0.85, 1.0, 0.8))
	draw_fx()

# ------------------------------------------------------------------ pacing bot

## A sensible player: bulkhead a weeping wall (or a spring) in view.
func bot_act(_bot: Node) -> String:
	var tgt := weep if weep.x >= 0 else spring
	if tgt.x < 0 or not Game.can_afford(BULK_COST):
		return ""
	if weep.x >= 0 and (t - _weep_t < 3.0 or _held_by.x >= 0):
		return ""   # a player needs a moment to notice (and a braced wall needs nothing)
	if build_now("bulkhead", tgt) == "":
		return "bulkheaded a %s" % ("weeping wall" if tgt != spring else "spring")
	return ""

## The dig front stands in water (what the Bore Pumps fight).
func _front_wet() -> bool:
	var f := front()
	if f.x < 0:
		return false
	return main.front_space(1, 2, 0).keys().any(func(c: Vector2i) -> bool: return main.sim.water_at(c) > 0.5)
