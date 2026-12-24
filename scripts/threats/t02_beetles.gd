extends BandThreat
## Band 2, Rustvein Caverns: BEETLE NESTS.
## Raider beetles breed in hives in the Rustvein walls, off the bore line.
##   TELEGRAPH  once the colony is near a nest, the beetles tunnel toward the closest colony tunnel: a
##              glowing hive, a scratching tunnel head and a dotted line to the spot they will break in
##              ("!"), several seconds per cell, so there is time to get ready.
##   EVENT      they break in; from then on the nest sends a raider beetle (JobsRaider) every ~45 s up
##              their tunnel to the colony's stash, stealing sugar and scattering workers.
##   ANSWERS    Guards + a Rally flag at the breach (job): guards bite it, two shove it back, it is routed
##              Shield Head soldier posted in their tunnel (caste): a living door (ShieldPosts)
##              Chitin Armour (shop): guards bite harder (III: beetles turn back by themselves)
##              Beetle gate (build): bars across a tunnel; ants pass, beetles ram it and give up
##              Dig to the hive and smash it (tactic): the nest is gone for good, its chitin pays iron
##              (or wall their tunnel shut: the nest gives up when it finds no way in)
##   RESOLVED   every nearby nest smashed or sealed off: "Beetle nests handled" + a reward.

const NEST_ROWS := [98, 124, 150]
const WAKE := 24              ## rows: a nest starts tunnelling once the colony's deepest tunnel is this close
const DIG_EVERY := 2.6        ## s per cell of beetle tunnel
const MAX_TUNNEL := 34        ## longest tunnel a nest digs (cells)
const FIRST_RAID := 6.0
const RAID_GAP := Vector2(38.0, 52.0)
const GATE_HP := 26.0
const GATE_GIVE_UP := 9.0     ## s a beetle rams a gate before it gives up
const IRON_GATE_T := 2.5      ## s a beetle is out before Chitin Armour III turns it back (the surface raider's, SliceLateGame)
const SEALED_FOR := 12.0      ## s a breached nest finds no way to the colony before it gives up
const TURNED_TO_QUIT := 2     ## beetles turned back by gates before the nest gives up on that tunnel
const CHITIN := {"iron": 10, "amber": 2}

const SHELL := Color("6a2c1c")
const SHELL_HI := Color("d0703a")
const ACC := Color("ff7a4a")

var js: JobsSystem
var nests: Array[Dictionary] = []
var raiders: Array = []       ## [{r: JobsRaider, nest: Dictionary}]
var _held := {}               ## JobsRaider -> {gate: Dictionary, t: float}
var _t := 0.0
var _done_said := false
var _rng := RandomNumberGenerator.new()

func _init() -> void:
	id = "beetles"
	band_tier = 2
	title = "Beetle nests"
	blurb = "Raider beetles breed in hives in the Rustvein walls. They tunnel to your bore, then raid it for sugar and scatter your workers."
	answers = [
		{"kind": "caste", "name": "Guards at the breach", "how": "Give ants the Guard job and plant the Rally flag where they break in", "where": "Guard card + Rally tool"},
		{"kind": "build", "name": "Beetle gate", "how": "Bars across their tunnel: ants pass, beetles ram it and give up"},
		{"kind": "tactic", "name": "Smash the hive", "how": "Bite your way to the nest and break it: gone for good, its chitin pays iron"},
		{"kind": "upgrade", "name": "Chitin Armour", "how": "Guards bite harder; a Shield Head soldier can plug their tunnel"},
	]

func accent() -> Color:
	return ACC

func setup(main: Node) -> void:
	super.setup(main)
	js = main.js
	_rng.seed = 2207
	ThreatDirector.add_build("beetle_gate", "Beetle gate", _gate_icon, {"iron": 10, "stone": 8}, _gate_ok, _gate_place, _gate_draw,
		"Ants pass, beetles don't", 2, _spans)
	world.tile_dug.connect(_on_dug)
	for i in NEST_ROWS.size():
		var n := _make_nest(int(NEST_ROWS[i]), 1 if i % 2 == 0 else -1)
		if not n.is_empty():
			nests.append(n)

# ------------------------------------------------------------------ nests

func _blocked(c: Vector2i) -> bool:
	if not world.in_bounds(c) or c.x < 3 or c.x > world.width - 4:
		return true
	var t := world.get_tile(c)
	if t == Tiles.BEDROCK or t == Tiles.BUILT_WALL or Tiles.tier(t) >= 3:
		return true
	if main.deep_flood.blocked.is_valid() and main.deep_flood.blocked.call(c):
		return true
	return main.sim.water_at(c) > 0.05

func _make_nest(row: int, side: int) -> Dictionary:
	for attempt in 60:
		var s := side if attempt % 2 == 0 else -side
		var x := SliceWorld.SHAFT_X + s * _rng.randi_range(12, 26)
		var y := row + _rng.randi_range(-10, 10)
		var ok := true
		for dy in range(-3, 3):
			for dx in range(-4, 5):
				var q := Vector2i(x + dx, y + dy)
				if _blocked(q) or world.is_open(q):   # solid rock all round: the hive starts cut off
					ok = false
		if not ok:
			continue
		# a small chamber (5 x 3) with the hive in its far wall
		for dy in range(-2, 1):
			for dx in range(-2, 3):
				world.set_tile(Vector2i(x + dx, y + dy), Tiles.AIR)
		for dx in range(-2, 3):
			if world.is_open(Vector2i(x + dx, y + 1)):
				world.set_tile(Vector2i(x + dx, y + 1), Tiles.ROCK)
		var far := x + s * 3
		var core: Array[Vector2i] = [Vector2i(far, y), Vector2i(far, y - 1)]
		for c in core:
			world.set_tile(c, Tiles.ROCK)
		return {"core": core, "mouth": Vector2i(x + s * 2, y), "center": Vector2i(x, y - 1), "side": s,
			"state": "sleep", "path": [] as Array[Vector2i], "dug": 0, "dig_t": 0.0, "raid_t": FIRST_RAID,
			"sent": 0, "turned": 0, "cut_t": 0.0, "breach": Vector2i(-1, -1), "said": false}
	return {}

## Plan the beetles' tunnel: from the chamber toward the nearest tunnel the colony uses.
func _plan(n: Dictionary) -> bool:
	var mouth: Vector2i = n.mouth
	var best := Vector2i(-1, -1)
	var bd := INF
	for c: Vector2i in js.reach():
		var d := absf(c.x - mouth.x) + absf(c.y - mouth.y) * 1.3
		if d < bd and absi(c.y - mouth.y) < 30:
			bd = d
			best = c
	if best.x < 0:
		return false
	var path: Array[Vector2i] = []
	var cur: Vector2i = n.center
	var guard := 0
	while guard < 120:
		guard += 1
		var d := best - cur
		if d == Vector2i.ZERO:
			break
		# mostly sideways (beetles chew along the strata), dropping or climbing as they go
		var step := Vector2i(signi(d.x), 0) if (absi(d.x) > absi(d.y) or (guard % 3 != 0 and d.x != 0)) else Vector2i(0, signi(d.y))
		if (n.core as Array).has(cur + step):
			step = Vector2i(0, -1)   # over the hive, never through it
		cur += step
		if world.is_open(cur):
			if js.reach().has(cur) or _touches_reach(cur):
				break
			continue
		if _blocked(cur):
			return false
		path.append(cur)
		if _touches_reach(cur):
			break
	if path.is_empty() or path.size() > MAX_TUNNEL:
		return false
	n.path = path
	n.dug = 0
	n.breach = path[path.size() - 1]
	return true

func _touches_reach(c: Vector2i) -> bool:
	var r := js.reach()
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if r.has(c + d):
			return true
	return false

func _connected(n: Dictionary) -> bool:
	return js.reach().has(n.mouth)

func _goal() -> Vector2i:
	return js.stash if js.stash != JobsSystem.NO_CELL else js.depot

# ------------------------------------------------------------------ tick

func tick(dt: float) -> void:
	_t += dt
	var deep := ThreatDirector.deepest()
	for n in nests:
		match str(n.state):
			"sleep":
				if deep >= int(n.mouth.y) - WAKE:
					if _connected(n):
						_breach(n)
					elif _plan(n):
						n.state = "dig"
						ThreatDirector.announce(self)
						ThreatDirector.say("Scratching in the rock: beetles are tunnelling toward you", MsgLine.HIGH, ACC, "info", 3.5)
			"dig":
				if _connected(n):
					_breach(n)
					continue
				n.dig_t = float(n.dig_t) + dt
				if float(n.dig_t) >= DIG_EVERY:
					n.dig_t = 0.0
					_dig_step(n)
			"open":
				_tick_open(n, dt)
	_tick_raiders(dt)
	_tick_done()
	queue_redraw()

## The nests send no more beetles, but one still out is held, bitten and let go like any other.
func rest(dt: float) -> void:
	_t += dt
	_tick_raiders(dt)

func _dig_step(n: Dictionary) -> void:
	var path: Array[Vector2i] = n.path
	while int(n.dug) < path.size() and world.is_open(path[int(n.dug)]):
		n.dug = int(n.dug) + 1
	if int(n.dug) >= path.size():
		if not path.is_empty():
			n.breach = path[path.size() - 1]
		_breach(n)
		return
	var c: Vector2i = path[int(n.dug)]
	if world.get_tile(c) == Tiles.BUILT_WALL:
		return   # walled: the beetles scratch at it and wait
	world.set_tile(c, Tiles.AIR)
	n.dug = int(n.dug) + 1
	if int(n.dug) >= path.size() or _touches_reach(c):
		n.breach = c
		n.path = path.slice(0, int(n.dug))
		_breach(n)

func _breach(n: Dictionary) -> void:
	n.state = "open"
	n.raid_t = FIRST_RAID
	ThreatDirector.announce(self)
	main.fx.punch(0.35, Vector2(0, 3))
	main.fx.sfx.play("crunch", 0.7, -2.0)
	ThreatDirector.say("Beetles broke into your tunnels! Guards to the breach", MsgLine.ALARM, ACC, "lock", 3.5)

func _tick_open(n: Dictionary, dt: float) -> void:
	var out := false
	for e: Dictionary in raiders:
		if e.nest == n:
			out = true
	if out:
		return
	# no way in for a while (walled off, or their tunnel caved in): the nest gives up
	n.chk_t = float(n.get("chk_t", 0.0)) - dt
	if float(n.chk_t) <= 0.0:
		n.chk_t = 1.0
		n.way = not Game.nav.find_path(n.mouth, _goal()).is_empty()
	if not n.get("way", true):
		n.cut_t = float(n.cut_t) + dt
		if float(n.cut_t) >= SEALED_FOR:
			_resolve(n, "sealed", "The beetle nest is walled off: no way in, they give up")
		return
	n.cut_t = 0.0
	n.raid_t = float(n.raid_t) - dt
	if float(n.raid_t) <= 0.0:
		n.raid_t = _rng.randf_range(RAID_GAP.x, RAID_GAP.y)
		_send(n)

func _send(n: Dictionary) -> void:
	var r := JobsRaider.new()
	r.name = "NestRaider"
	main.add_child(r)
	main.move_child(r, main.colony.get_index() + 1)
	r.setup(js, n.mouth, _goal())
	r.emerge()
	raiders.append({"r": r, "nest": n})
	n.sent = int(n.sent) + 1
	ThreatDirector.say("A raider beetle crawls out of its nest", MsgLine.HIGH, ACC, "lock", 2.6)

func _tick_raiders(dt: float) -> void:
	var lv := Game.level("armour")
	for e: Dictionary in raiders.duplicate():
		var r: JobsRaider = e.r
		if not is_instance_valid(r) or r.state == JobsRaider.S.GONE:
			if is_instance_valid(r):
				r.queue_free()
			raiders.erase(e)
			_held.erase(r)
			continue
		var gate := _gate_ahead(r)
		e.t = float(e.get("t", 0.0)) + dt
		if _held.has(r):
			_hold(r, e, dt)
		elif lv >= 3 and float(e.t) > IRON_GATE_T and r.is_threat() and r.is_physics_processing():   # (a Shield Head's catch is hers)
			r.state = JobsRaider.S.LEAVE
			r._set_course(r.burrow)
			ThreatDirector.say("The iron gate turns the raider back", MsgLine.NORMAL, Color("ffb08a"), "check", 2.4)
		elif not gate.is_empty() and (r.state == JobsRaider.S.ADVANCE or r.state == JobsRaider.S.FIGHT):
			_held[r] = {"gate": gate, "t": 0.0}
			r.set_physics_process(false)
			js.floater.emit("BLOCKED!", r.position + Vector2(0, -16), Color("ffd27a"), null)
			main.fx.sfx.play("clink", 0.6, -2.0)
		elif lv > 0 and r.state == JobsRaider.S.FIGHT:
			var nb := _biters(r)
			r.hp -= JobsRaider.GUARD_DPS * nb * [0.0, 0.4, 1.0, 2.2][clampi(lv, 0, 3)] * dt

func _biters(r: JobsRaider) -> int:
	var nb := 0
	for a in js.ants:
		if a.job == JobsDef.GUARD and a.position.distance_to(r.position) <= JobsRaider.REACH + 2.0:
			nb += 1
	return nb

## A beetle held at a gate rams it; guards on the near side can still bite it.
func _hold(r: JobsRaider, e: Dictionary, dt: float) -> void:
	var h: Dictionary = _held[r]
	var g: Dictionary = h.gate
	h.t = float(h.t) + dt
	var ram := absf(sin(float(h.t) * 5.0))
	r._knock = Vector2(r.facing * ram * 3.0, 0)
	r._flash = maxf(r._flash, ram * 0.3)
	r.queue_redraw()
	if not ThreatDirector.placed("beetle_gate").has(g):
		r.set_physics_process(true)
		_held.erase(r)
		return
	g.data.hp = float(g.data.hp) - dt * (1.0 if ram > 0.6 else 0.3)
	g.data.hit = _t
	var nb := _biters(r)
	if nb > 0:
		r.hp -= JobsRaider.GUARD_DPS * nb * (1.0 + 0.6 * Game.level("armour")) * dt
	if r.hp <= 0.0:
		r.hp = 0.0
		r.set_physics_process(true)
		_held.erase(r)
		r._rout()
		return
	if float(g.data.hp) <= 0.0:
		ThreatDirector.remove_placed(g)
		main.fx.sfx.play("crunch", 0.9, 0.0)
		ThreatDirector.say("The beetle broke through your gate!", MsgLine.ALARM, ACC, "lock", 2.6)
		r.set_physics_process(true)
		_held.erase(r)
		return
	if float(h.t) >= GATE_GIVE_UP:
		r.set_physics_process(true)
		_held.erase(r)
		r.state = JobsRaider.S.LEAVE
		r._set_course(r.burrow)
		js.floater.emit("gave up!", r.position + Vector2(0, -16), Color("9be07e"), null)
		var n: Dictionary = e.nest
		n.turned = int(n.turned) + 1
		ThreatDirector.say("The gate holds: the beetle gives up", MsgLine.HIGH, Color("9be07e"), "check", 2.4)
		if int(n.turned) >= TURNED_TO_QUIT and n.state == "open":
			_resolve(n, "sealed", "Your gate holds: the beetles give up on that tunnel")

func _gate_ahead(r: JobsRaider) -> Dictionary:
	var ahead: Array[Vector2i] = []
	if not r._path.is_empty():
		ahead.append(r._path[0])
	ahead.append(r.cell)
	for g: Dictionary in ThreatDirector.placed("beetle_gate"):
		for c: Vector2i in g.data.cells:
			if ahead.has(c):
				return g
	return {}

func _on_dug(c: Vector2i, _old: int) -> void:
	for n in nests:
		if n.state == "dead":
			continue
		if (n.core as Array).has(c):
			for k: Vector2i in n.core:
				if world.is_solid(k):
					world.set_tile(k, Tiles.AIR)
			for e: Dictionary in raiders:
				if e.nest == n and is_instance_valid(e.r) and (e.r as JobsRaider).is_threat():
					(e.r as JobsRaider)._rout()
			for k: String in CHITIN:
				Game.add_res(k, int(CHITIN[k]))
			js.floater.emit("Nest smashed! +%d iron" % int(CHITIN.iron), WorldData.cell_to_pos(c) + Vector2(0, -14), Color("9be07e"), null)
			main.fx.punch(0.5, Vector2(0, 4))
			main.fx.sfx.play("fanfare", 1.2, -4.0)
			_resolve(n, "dead", "Beetle nest smashed! Its chitin pays %d iron" % int(CHITIN.iron))

func _resolve(n: Dictionary, how: String, line: String) -> void:
	if n.state == "dead" or (n.state == "sealed" and how == "sealed"):
		return
	n.state = how
	ThreatDirector.say(line, MsgLine.HIGH, Color("9be07e"), "check", 3.2)

func _tick_done() -> void:
	if handled:
		return
	var deep := ThreatDirector.deepest()
	var near := 0
	var left := 0
	for n in nests:
		if deep >= int(n.mouth.y) - WAKE:
			near += 1
			if n.state != "dead" and n.state != "sealed":
				left += 1
	if near > 0 and left == 0 and near == nests.size():
		handled = true
		Game.add_res("iron", 6)
		ThreatDirector.say("Rustvein's beetle nests are handled: +6 iron", MsgLine.HIGH, Color("9be07e"), "check", 3.5)

# ------------------------------------------------------------------ status / chip

func status() -> String:
	var digging := 0
	var raiding := 0
	var done := 0
	var out := 0
	for n in nests:
		match str(n.state):
			"dig": digging += 1
			"open": raiding += 1
			"dead", "sealed": done += 1
	for e: Dictionary in raiders:
		if is_instance_valid(e.r) and (e.r as JobsRaider).is_threat():
			out += 1
	if out > 0:
		return "Beetle raid! %s" % ("held at a gate" if not _held.is_empty() else "guards to it")
	if digging > 0:
		var n := _dig_nest()
		return "Beetles tunnelling: %d cells to go" % maxi(0, (n.path as Array).size() - int(n.dug))
	if raiding > 0:
		return "%d beetle nest%s raiding" % [raiding, "" if raiding == 1 else "s"]
	if done > 0 and not handled:
		return "Nests handled: %d of %d" % [done, nests.size()]
	return ""

## The world callout (the chip says the rest): one word for what is happening at the marker.
func callout() -> String:
	for e: Dictionary in raiders:
		if is_instance_valid(e.r) and (e.r as JobsRaider).is_threat():
			return "BEETLE RAID"
	for n in nests:
		if n.state == "dig":
			return "BREAK-IN HERE"
	return "BEETLE NEST"

func _dig_nest() -> Dictionary:
	for n in nests:
		if n.state == "dig":
			return n
	return {}

func urgency() -> float:
	for e: Dictionary in raiders:
		if is_instance_valid(e.r) and (e.r as JobsRaider).is_threat():
			return 1.0
	for n in nests:
		if n.state == "dig":
			return 0.6
		if n.state == "open":
			return 0.5
	return 0.1

func focus_cell() -> Vector2i:
	for e: Dictionary in raiders:
		if is_instance_valid(e.r) and (e.r as JobsRaider).is_threat():
			return (e.r as JobsRaider).cell
	for n in nests:
		if n.state == "dig":
			return n.breach
	for n in nests:
		if n.state == "open":
			return n.mouth
	return Vector2i(-1, -1)

func draw_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	# a beetle seen from above: domed shell, seam, head, jaws
	var k := s / 40.0
	ci.draw_circle(c + Vector2(0, 3) * k, 13 * k, Color("12161a"))
	ci.draw_circle(c + Vector2(0, 3) * k, 11 * k, Color("35505f"))
	ci.draw_line(c + Vector2(0, -6) * k, c + Vector2(0, 14) * k, Color(0, 0, 0, 0.6), 2 * k)
	ci.draw_circle(c + Vector2(0, -11) * k, 6 * k, Color("1d272e"))
	ci.draw_line(c + Vector2(-3, -15) * k, c + Vector2(-7, -21) * k, ACC, 2.5 * k)
	ci.draw_line(c + Vector2(3, -15) * k, c + Vector2(7, -21) * k, ACC, 2.5 * k)
	ci.draw_arc(c + Vector2(-2, 1) * k, 7 * k, PI * 1.1, PI * 1.5, 6, Color("8fc4d8"), 2 * k)

# ------------------------------------------------------------------ world drawing

func _draw() -> void:
	var ts := float(Tiles.TILE_SIZE)
	for n in nests:
		var st := str(n.state)
		if st == "sleep" and ThreatDirector.deepest() < int(n.mouth.y) - WAKE - 10:
			continue
		var core: Array = n.core
		var cp := (WorldData.cell_to_pos(core[0]) + WorldData.cell_to_pos(core[1])) * 0.5
		if st == "dead":
			for i in 5:
				var a := i * 1.3
				draw_colored_polygon(PackedVector2Array([cp + Vector2(cos(a), sin(a)) * 9, cp + Vector2(cos(a + 0.4), sin(a + 0.4)) * 13, cp + Vector2(cos(a + 0.2), sin(a + 0.2)) * 4]), Color(0.3, 0.2, 0.17, 0.8))
			continue
		var live := st == "dig" or st == "open"
		var pulse := 0.5 + 0.5 * sin(_t * 3.0)
		if live:
			draw_circle(cp, 22 + 3 * pulse, Color(1, 0.35, 0.15, 0.10 + 0.08 * pulse))
		# the hive: a lumpy chitin mound across the two core cells, dotted with brood holes
		var mound := PackedVector2Array()
		for i in 18:
			var a := TAU * i / 18.0
			var rr := 10.0 + 1.6 * sin(a * 3.0 + 1.0)
			mound.append(cp + Vector2(cos(a) * rr * 0.9, sin(a) * rr * 1.25))
		draw_colored_polygon(mound, SHELL if st != "sealed" else SHELL.darkened(0.4))
		draw_polyline(mound + PackedVector2Array([mound[0]]), Color(0.1, 0.03, 0.02), 1.2)
		for i in 4:
			var hp := cp + Vector2(-3.0 + (i % 2) * 6.0, -6.0 + i * 4.0)
			draw_circle(hp, 1.9, Color(0.05, 0.02, 0.02))
			if live:
				draw_circle(hp, 0.9, Color(1, 0.55, 0.2, 0.5 + 0.5 * sin(_t * 5.0 + i)))
		draw_arc(cp + Vector2(-2, -3), 7, PI * 1.1, PI * 1.5, 6, Color(SHELL_HI, 0.8), 1.4)
		if st == "sealed":
			continue
		# the tunnel they are digging: cracks ahead, a dusty head, a dotted line to the breach with a "!"
		if st == "dig":
			var path: Array = n.path
			var head := int(n.dug)
			var prev := WorldData.cell_to_pos(n.center)
			for i in path.size():
				var p := WorldData.cell_to_pos(path[i])
				if i >= head and int(_t * 4.0 + i) % 2 == 0:
					draw_line(prev, p, Color(1, 0.45, 0.25, 0.55), 1.6)
				prev = p
			if head < path.size():
				var hp2 := WorldData.cell_to_pos(path[head])
				for i in 6:
					var a := _t * 9.0 + i * 1.1
					draw_circle(hp2 + Vector2(cos(a), sin(a * 1.3)) * 4.0, 1.1, Color(0.6, 0.42, 0.3, 0.8))
				draw_line(hp2 + Vector2(-4, -4), hp2 + Vector2(4, 4), Color(1, 0.8, 0.6, 0.7 * pulse), 1.0)
			var bp := WorldData.cell_to_pos(n.breach)
			draw_circle(bp, 9 + 2 * pulse, Color(1, 0.3, 0.1, 0.25))
			draw_arc(bp, 9 + 2 * pulse, 0, TAU, 20, Color(1, 0.5, 0.25, 0.95), 1.6)
			draw_line(bp + Vector2(0, -5), bp + Vector2(0, 1.5), Color(1, 0.95, 0.85), 2.0)
			draw_circle(bp + Vector2(0, 4), 1.1, Color(1, 0.95, 0.85))
		elif st == "open":
			var mp := WorldData.cell_to_pos(n.mouth)
			draw_arc(mp, 8 + pulse * 2, PI, TAU, 10, Color(1, 0.45, 0.2, 0.6), 1.4)

# ------------------------------------------------------------------ the Beetle gate (build)

## The tunnel's narrow cross-section through c: the shorter of its horizontal and vertical open runs.
func _span(c: Vector2i) -> Array[Vector2i]:
	var hz: Array[Vector2i] = [c]
	var vt: Array[Vector2i] = [c]
	for dir in [-1, 1]:
		var k := 1
		while k <= 4 and world.is_open(c + Vector2i(dir * k, 0)):
			hz.append(c + Vector2i(dir * k, 0))
			k += 1
		k = 1
		while k <= 4 and world.is_open(c + Vector2i(0, dir * k)):
			vt.append(c + Vector2i(0, dir * k))
			k += 1
	return hz if hz.size() <= vt.size() else vt

func _spans(e: Dictionary) -> bool:
	return _span(e.cell).size() <= 4

func _gate_ok(c: Vector2i) -> String:
	if not world.is_open(c):
		return "Gates go in an open tunnel"
	if c.y < SliceWorld.SURFACE + 2:
		return "Gates go underground"
	if not _on_route(c):
		return "Gates go on the beetles' way in: their tunnel or the breach"
	var s := _span(c)
	if s.size() > 4:
		return "Too wide here: pick a narrow tunnel"
	for g: Dictionary in ThreatDirector.placed("beetle_gate"):
		if (g.data.cells as Array).has(c):
			return "There is a gate here already"
	return ""

func build_focus(_build_id: String) -> Array:
	return []   # (_on_route says exactly where a gate helps)

## Only where beetles actually come: in (or beside) a nest's dug tunnel, a few cells round its breach,
## or next to a raider on the move. (Not every tunnel in the band - the green marks say where it helps.)
func _on_route(c: Vector2i) -> bool:
	for n in nests:
		var st := str(n.state)
		if st != "dig" and st != "open":
			continue
		var path: Array = n.path
		var dug := path.size() if st == "open" else int(n.dug)
		for i in dug:
			var p: Vector2i = path[i]
			if absi(p.x - c.x) + absi(p.y - c.y) <= 1:
				return true
		var b: Vector2i = n.breach
		if b.x >= 0 and absi(b.x - c.x) <= 3 and absi(b.y - c.y) <= 3:
			return true
		var mo: Vector2i = n.mouth
		if st == "open" and absi(mo.x - c.x) <= 2 and absi(mo.y - c.y) <= 2:
			return true
	for e: Dictionary in raiders:
		if is_instance_valid(e.r):
			var rc: Vector2i = (e.r as JobsRaider).cell
			if absi(rc.x - c.x) <= 3 and absi(rc.y - c.y) <= 3:
				return true
	return false

func _gate_place(c: Vector2i) -> Variant:
	if _gate_ok(c) != "":
		return null
	var s := _span(c)
	return {"cells": s, "hp": GATE_HP + 8.0 * Game.level("armour"), "max": GATE_HP + 8.0 * Game.level("armour"), "hit": -9.0, "vertical": s.size() > 1 and s[1].x == c.x}

func _gate_draw(ci: CanvasItem, c: Vector2i, data: Dictionary) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var cells: Array = data.get("cells", [c])
	if data.get("ghost", false):
		cells = _span(c) if world.is_open(c) else [c]
	var ghost: bool = data.get("ghost", false)
	var a := 0.55 if ghost else 1.0
	var tint := (Color(0.6, 1, 0.5) if data.get("ok", true) else Color(1, 0.45, 0.35)) if ghost else Color(1, 1, 1)
	var bar := Color(Color("4a3a34") * tint, a)
	var rim := Color(Color("c7684c") * tint, a)
	var shake := Vector2.ZERO
	if not ghost and _t - float(data.get("hit", -9.0)) < 0.2:
		shake = Vector2(randf_range(-1, 1), 0)
	var vert := cells.size() > 1 and (cells[1] as Vector2i).x == (cells[0] as Vector2i).x
	for k: Vector2i in cells:
		var p := WorldData.cell_to_pos(k) + shake
		var r := Rect2(p - Vector2(ts, ts) * 0.5, Vector2(ts, ts))
		if ghost:
			ci.draw_rect(r, Color(tint, 0.3))
			ci.draw_rect(r, Color(tint, 0.9), false, 1.2)
		if vert:   # the gate spans a vertical run (a sideways tunnel): bars stand across it
			ci.draw_rect(Rect2(r.position.x + ts * 0.35, r.position.y, ts * 0.3, ts), bar)
		else:
			for i in 3:
				var x := r.position.x + 2.0 + i * 4.0
				ci.draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), bar, 2.2)
			ci.draw_line(Vector2(r.position.x, r.position.y + ts * 0.3), Vector2(r.end.x, r.position.y + ts * 0.3), rim, 1.6)
			ci.draw_line(Vector2(r.position.x, r.end.y - ts * 0.3), Vector2(r.end.x, r.end.y - ts * 0.3), rim, 1.6)
		ci.draw_circle(p, 1.4, rim)
	if not ghost and float(data.get("hp", 1.0)) < float(data.get("max", 1.0)):
		var p0 := WorldData.cell_to_pos(cells[0]) + Vector2(-ts * 0.5, -ts * 0.5 - 5)
		var f := clampf(float(data.hp) / float(data.max), 0.0, 1.0)
		ci.draw_rect(Rect2(p0, Vector2(ts, 3)), Color(0, 0, 0, 0.7))
		ci.draw_rect(Rect2(p0, Vector2(ts * f, 3)), Color(1.0 - f, 0.4 + 0.5 * f, 0.2))

func _gate_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	var k := s / 48.0
	ci.draw_rect(Rect2(c + Vector2(-16, -18) * k, Vector2(32, 36) * k), Color(0.15, 0.1, 0.08), true)
	for i in 4:
		var x := -12.0 + i * 8.0
		ci.draw_line(c + Vector2(x, -18) * k, c + Vector2(x, 18) * k, Color("8a6a5a"), 3.5 * k)
	ci.draw_line(c + Vector2(-17, -9) * k, c + Vector2(17, -9) * k, Color("c7684c"), 3 * k)
	ci.draw_line(c + Vector2(-17, 9) * k, c + Vector2(17, 9) * k, Color("c7684c"), 3 * k)

# ------------------------------------------------------------------ pacing bot

var _bot_flagged := {}
var _bot_guard_t := -99.0
## The pacing bot answers like a sensible player: two or three guards with the Rally flag at the breach,
## and a Beetle gate in the beetles' tunnel once it can pay for one.
func bot_act(_bot: Node) -> String:
	for n in nests:
		if n.state != "open" and n.state != "dig":
			continue
		# guards only while beetles are actually out (the bot's own raid logic stands guards down
		# again when there is no surface raider, so assigning them early just ping-pongs)
		if js.count(JobsDef.GUARD) < 2 and not raiders.is_empty() and _t - _bot_guard_t > 30.0:
			if js.assign_nearest(JobsDef.GUARD) != null:
				_bot_guard_t = _t
				return "guard assigned for the beetle nest"
		if n.state == "open" and not _bot_flagged.has(n.mouth):
			_bot_flagged[n.mouth] = true
			js.set_guard_flag(n.breach)
			return "rally flag at the beetle breach %s" % str(n.breach)
		var path: Array = n.path
		var dug: Array = path.slice(0, int(n.dug))
		if dug.size() >= 2 and not _gate_on(dug) and Game.can_afford(ThreatDirector.BUILDS["beetle_gate"].cost):
			var c: Vector2i = dug[dug.size() / 2]
			if ThreatDirector.inst.place_now("beetle_gate", c) == "":
				return "beetle gate at %s" % str(c)
	return ""

func _gate_on(cells: Array) -> bool:
	for g: Dictionary in ThreatDirector.placed("beetle_gate"):
		for c in g.data.cells:
			if cells.has(c):
				return true
	return false
