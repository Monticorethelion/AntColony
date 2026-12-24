extends BThreat
## Band IX, Halite Cathedrals - BRINE THIRST. The salt air dries ants out: every ant working in the
## Cathedrals grows thirsty (a drop over its head turns from blue to orange), slows down past half, and
## faints for a while when it runs dry, unless fresh water is near.
##   TELEGRAPH  entering the band: the first drops appear over the ants, "the salt dries the ants out"
##   EVENT      thirsty ants slow, dry ones faint (8 s, salt-crusted), then crawl on a little refreshed
##   ANSWERS    build   Humidifier    a damp moss bowl near the front: ants within 9 tiles drink (relay)
##              caste   Carrier       Carriers bring water in their crops: ants near one are watered
##              upgrade Salt-hard Cuticle  I: dry out half as fast; II: never faint
##              tactic  Drink at water / Cistern  any pool or a full cistern near the front waters ants
##   RESOLVED   with an answer in place the crew at the front stays watered for 15 s: "thirst handled"

const DRY_T := 48.0               ## seconds from watered to dry in the salt
const DRINK := 0.6                ## thirst removed per second at water
const FAINT_T := 8.0
const HUMID_R := 9.0              ## tiles
const CARRIER_R := 4.0            ## tiles
const HUMID_COST := {"stone": 10, "clay": 6}   ## not fiber: the Mandibles X gate needs it
const SCAN := 0.25

var thirst := {}                  ## Ant -> 0..1
var fainted := {}                 ## Ant -> time it wakes
var _drinking := {}               ## Ant -> source pos (for the sip line)
var _scan_t := 0.0
var _told := false
var _good_t := 0.0
var faints := 0
var _rng := RandomNumberGenerator.new()
var _sips: Array[Dictionary] = []
var _crew_n := 0
var _avg := 0.0

func _init() -> void:
	id = "brine"
	band_tier = 9
	title = "Brine thirst"
	blurb = "Salt dries the ants out: away from fresh water they slow and faint, and your jaws refill slower"
	answers = [
		{"kind": "build", "name": "Humidifier", "how": "A damp moss bowl near the front: ants drink"},
		{"kind": "caste", "name": "Carrier", "how": "Carriers bring water in their crops to the crew", "where": "Menu > Evolve, Brood"},
		{"kind": "upgrade", "name": "Salt-hard Cuticle", "how": "Shop: dry out half as fast (II: never faint)"},
		{"kind": "tactic", "name": "Drink at water", "how": "Any pool or full cistern near the front waters ants"},
	]

func setup(_main: Node) -> void:
	super.setup(_main)
	_rng.seed = 9009
	ThreatDirector.add_build("humidifier", "Humidifier", _icon_humid, HUMID_COST, humid_why, _place_humid, _draw_humid,
		"Damp moss bowl: ants within 9 tiles drink", band_tier, _humid_stands)

func _icon_humid(ci: CanvasItem, c: Vector2, sz: float) -> void:
	BThreatArt.humidifier_icon(ci, c, sz)


func accent() -> Color:
	return Color("e8c4c4")

func draw_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	BThreatArt.thirst_icon(ci, c, s)

func urgency() -> float:
	if not fainted.is_empty():
		return 0.9
	return clampf((_avg - 0.3) * 1.5, 0.0, 0.8)

func focus_cell() -> Vector2i:
	drop_dead(fainted)
	for a: Ant in fainted:
		if is_instance_valid(a):
			return a.cell
	return front()

func status() -> String:
	if _crew_n == 0:
		return ""
	var s := "Thirst %d%%" % roundi(_avg * 100.0)
	if _jaw_drag > 0.05:
		s += ", jaws -%d%%" % roundi(_jaw_drag * 100.0)
	if not fainted.is_empty():
		s += ", %d fainted" % fainted.size()
	return s

func dry_rate() -> float:
	return 1.0 / DRY_T * (0.5 if Game.level("cuticle") >= 1 else 1.0)

var _jaw_drag := 0.0   ## 0..0.8: share of the jaws' energy refill a thirsty crew costs

func tick(delta: float) -> void:
	super.tick(delta)
	if _frozen:
		return
	if _jaw_drag > 0.0 and main.strike != null and main.strike.energy < float(DigStrike.MAX_ENERGY):
		main.strike.energy = maxf(0.0, main.strike.energy - delta / DigStrike.REGEN * _jaw_drag)
	handled = Game.level("cuticle") > 0 or caste_count("carrier") > 0 or not ThreatDirector.placed("humidifier").is_empty()
	_sips = _sips.filter(func(e: Dictionary) -> bool: return t - float(e.t) < 0.8)
	_scan_t -= delta
	if _scan_t > 0.0:
		return
	var dt := SCAN - _scan_t
	_scan_t = SCAN
	var _u0 := Time.get_ticks_usec()
	_tick_thirst(dt)
	prof_add(Time.get_ticks_usec() - _u0)

func _tick_thirst(dt: float) -> void:
	var humids: Array[Vector2] = []
	for e: Dictionary in ThreatDirector.placed("humidifier"):
		humids.append(WorldData.cell_to_pos(e.cell))
	var carriers: Array[Vector2] = []
	var fr := front()
	for a: Ant in roster():
		if is_instance_valid(a) and a.caste == "carrier":
			if fr.x >= 0 and in_band(fr):
				summon(a, fr, 16.0)   # carriers back up the shaft hurry down to the crew (off screen)
			carriers.append(a.position)
	var never_faint := Game.level("cuticle") >= 2
	var sum := 0.0
	var n := 0
	for a: Ant in ants():
		if not is_instance_valid(a):
			continue
		var th: float = thirst.get(a, 0.0)
		var in_salt := in_band(a.cell) and (a.caste != "carrier" or is_crew(a))
		var src := _water_near(a, humids, carriers)
		_drinking.erase(a)
		if src.x > -9000.0:
			th = maxf(0.0, th - DRINK * dt)
			_drinking[a] = src
			if th > 0.05 and _rng.randf() < dt * 3.0:
				_sips.append({"a": src, "b": a.position, "t": t})
		elif in_salt:
			th = minf(1.0, th + dry_rate() * dt)
		else:
			th = maxf(0.0, th - 0.1 * dt)   # out of the salt: slowly better
		if th <= 0.0 and not in_salt:
			thirst.erase(a)
		else:
			thirst[a] = th
		if in_salt:
			sum += th
			n += 1
		# effects: slower past half, faint when dry
		if fainted.has(a):
			if t >= float(fainted[a]):
				fainted.erase(a)
				thirst[a] = 0.7
				set_mul(a, "thirst", 0.65)
			continue
		if th >= 1.0 and not never_faint:
			fainted[a] = t + FAINT_T
			faints += 1
			set_mul(a, "thirst", 0.0)
			floater("fainted!", a.position + Vector2(0, -12), Color("ff9a7a"))
			if not _told:
				_told = true
				say("Ants faint from thirst! Water them: Humidifier, Carriers, or a pool", MsgLine.ALARM, 3.6, accent(), "lock")
			continue
		var k := 1.0 if th < 0.5 else lerpf(1.0, 0.45, (th - 0.5) / 0.5)
		set_mul(a, "thirst", k)
		if th > 0.4:
			announce()
	_crew_n = n
	_avg = sum / n if n > 0 else 0.0
	_jaw_drag = 0.0
	if n > 0 and front_in_band():
		# a thirsty crew can't keep the face clear: the player's jaws refill slower
		_jaw_drag = clampf((_avg - 0.4) / 0.6, 0.0, 1.0) * 0.45 + float(fainted.size()) / float(n) * 0.35
	if n > 0 and phase == "calm":
		phase = "telegraph"
		say("The salt air dries the ants out: keep fresh water near the front", MsgLine.HIGH, 3.4, accent(), "info")
	if n > 0:
		if not fainted.is_empty():
			phase = "event"
		elif phase == "event" and fainted.is_empty():
			phase = "telegraph"
	# resolved: an answer in place keeps the crew watered for a while
	if n > 0 and handled and _avg < 0.35 and fainted.is_empty():
		_good_t += dt
		if _good_t >= 15.0 and phase != "resolved":
			phase = "resolved"
			resolved_n += 1
			Game.add_res("sugar", 6)
			var f := WorldData.cell_to_pos(front())
			floater("+6 sugar", f + Vector2(0, -20), Color("f4efd8"))
			say("The crew stays watered: thirst handled. Brine shrimp in the moss (+6 sugar)", MsgLine.HIGH, 3.2, Color("9be07e"), "check")
	else:
		_good_t = 0.0
		if phase == "resolved" and _avg > 0.5:
			phase = "telegraph"
	drop_dead(thirst)
	drop_dead(fainted)
	for a: Ant in thirst.keys():
		if not is_instance_valid(a):
			thirst.erase(a)
			fainted.erase(a)

## Where the ant can drink: a humidifier, a carrier, a pool, a full cistern near it (world pos), or a
## far-off sentinel.
func _water_near(a: Ant, humids: Array[Vector2], carriers: Array[Vector2]) -> Vector2:
	for h: Vector2 in humids:
		if h.distance_to(a.position) <= HUMID_R * TS:
			return h
	if a.caste != "carrier" or is_crew(a):
		for cp: Vector2 in carriers:
			if cp.distance_to(a.position) <= CARRIER_R * TS:
				return cp
	var sim: FluidSim = main.sim
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var c := a.cell + Vector2i(dx, dy)
			if world.is_open(c) and sim.water_at(c) >= 0.25:
				return WorldData.cell_to_pos(c)
	for i: int in sim.drain_store:
		if float(sim.drain_store[i]) < 2.0:
			continue
		var dc := Vector2i(i % world.width, i / world.width)
		if Vector2(dc - a.cell).length() <= HUMID_R:
			return WorldData.cell_to_pos(dc)
	return Vector2(-99999, -99999)

# ------------------------------------------------------------------ humidifier (Build tool)

## A humidifier stands on a floor or hangs on a wall.
func _held_up(c: Vector2i) -> bool:
	return world.is_solid(c + Vector2i.DOWN) or world.is_solid(c + Vector2i.LEFT) or world.is_solid(c + Vector2i.RIGHT)

func _humid_stands(e: Dictionary) -> bool:
	return _held_up(e.cell)

func humid_why(c: Vector2i) -> String:
	if not in_band(c):
		return "Humidifiers water Cathedral crews"
	if not world.is_open(c) or not _held_up(c):
		return "Tap a tunnel floor or wall"
	for e: Dictionary in ThreatDirector.placed("humidifier"):
		if Vector2(Vector2i(e.cell) - c).length() < HUMID_R:
			return "Another humidifier waters this spot"
	return ""

func _place_humid(c: Vector2i) -> Variant:
	if humid_why(c) != "":
		return null
	fx("ring", WorldData.cell_to_pos(c), Color(0.6, 0.9, 1.0), 1.0, "", HUMID_R * TS)
	return {"t": t}

func _draw_humid(ci: CanvasItem, c: Vector2i, d: Dictionary) -> void:
	var p := WorldData.cell_to_pos(c) + Vector2(0, TS * 0.5)
	var ghost: bool = d.get("ghost", false)
	var a := 0.55 if ghost else 1.0
	if ghost:
		ci.draw_arc(p, HUMID_R * TS, 0, TAU, 40, Color(0.6, 1, 0.5, 0.4) if d.get("ok", false) else Color(1, 0.4, 0.3, 0.4), 1.5)
	else:
		ci.draw_arc(p, HUMID_R * TS, 0, TAU, 40, Color(0.55, 0.85, 1.0, 0.14 + 0.05 * sin(t * 2.0)), 1.2)
	ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-9, -7), p + Vector2(9, -7), p + Vector2(6, 0), p + Vector2(-6, 0)]), Color(0.54, 0.48, 0.42, a))
	ci.draw_rect(Rect2(p + Vector2(-8, -9), Vector2(16, 3)), Color(0.43, 0.69, 0.42, a))
	if not ghost:
		for k in 3:   # mist curling up
			var ph := fmod(t * 0.6 + k * 0.33, 1.0)
			var q := p + Vector2(-5 + k * 5 + sin(t * 2.0 + k) * 2.0, -10 - ph * 16.0)
			ci.draw_circle(q, 2.5 + ph * 3.0, Color(0.85, 0.95, 1.0, 0.35 * (1.0 - ph)))

# ------------------------------------------------------------------ drawing

func _draw() -> void:
	if world == null:
		return
	drop_dead(thirst)
	var vr := view_rect()
	for e: Dictionary in _sips:
		var k := (t - float(e.t)) / 0.8
		var q: Vector2 = Vector2(e.a).lerp(e.b, k)
		BThreatArt.drop(self, q + Vector2(0, -4), 1.6, Color(0.5, 0.85, 1.0, 1.0 - k * 0.5))
	for a: Ant in thirst:
		if not is_instance_valid(a) or not vr.has_point(a.position):
			continue
		var th: float = thirst[a]
		var p := a.position + Vector2(0, -13)
		if fainted.has(a):
			# salt crust and a dizzy ring
			for i in 4:
				var q := a.position + Vector2(_hash(a, i) * 8.0 - 4.0, _hash(a, i + 5) * 5.0 - 3.0)
				draw_rect(Rect2(q, Vector2(2, 2)), Color(0.96, 0.92, 0.92, 0.9))
			for i in 3:
				var ang := t * 4.0 + i * TAU / 3.0
				draw_circle(p + Vector2(cos(ang) * 6.0, sin(ang) * 2.0), 1.5, Color("fff2a0"))
			text_at("z", p + Vector2(6, -6 - fmod(t * 8.0, 6.0)), Color(1, 1, 1, 0.8), 8)
			continue
		if th < 0.35:
			continue
		# the drop: blue when watered, orange as it runs dry, it empties from the top
		var col := Color(0.45, 0.8, 1.0).lerp(Color(1.0, 0.55, 0.3), clampf((th - 0.35) / 0.6, 0.0, 1.0))
		BThreatArt.drop(self, p, 2.6, Color(0, 0, 0, 0.55))
		BThreatArt.drop(self, p, 2.0, Color(col, 0.35))
		var fill := 1.0 - th
		draw_circle(p + Vector2(0, 0.6), 2.0 * clampf(fill * 1.4, 0.2, 1.0), col)
		if th > 0.8 and fmod(t, 0.5) < 0.25:
			draw_arc(p, 4.5, 0, TAU, 12, Color(1, 0.5, 0.3, 0.8), 1.0)
	draw_fx()

func _hash(a: Ant, i: int) -> float:
	return fmod(float((a.get_instance_id() * 31 + i * 977) % 1000) / 1000.0, 1.0)

# ------------------------------------------------------------------ pacing bot

## A sensible player: a humidifier by the dig front once the crew gets thirsty (a relay every ~16 rows).
func bot_act(_bot: Node) -> String:
	if _crew_n == 0 or _avg < 0.3 or not Game.can_afford(HUMID_COST):
		return ""
	var f := front()
	for dy in range(-2, -12, -1):
		for dx in [0, -1, 1, -2, 2]:
			var c := f + Vector2i(dx, dy)
			if humid_why(c) == "" and build_now("humidifier", c) == "":
				return "built a humidifier by the front"
	return ""
