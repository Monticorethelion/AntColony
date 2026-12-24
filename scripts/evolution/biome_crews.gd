class_name BiomeCrews
extends Node2D
## Dig-site expeditions: "biome X is good for Y, Y buys caste Z" as something you watch happen.
## Each biome has one dig site, a gallery whose walls hold that biome's own material (Rootweave nectar
## crystals, Rustvein iron nuggets, Amberdeep amber). Sending a crew takes three workers off their
## chores; each walks down to the site, chips a deposit tile out of the wall (shards fly, the tile
## cracks, then breaks and really leaves the world), picks the chunk up (deep biomes pay double for
## their specialty: BiomeYield), carries it home and hands it in. The scene turns each hand-in into a
## chunk that flies to the HUD counter (see `delivered`). A crew keeps hauling until its site is mined
## out, then the workers go back to their chores.

signal delivered(res: String, amount: int, screen_pos: Vector2)
signal crew_sent(site_id: String)
signal site_mined_out(site_id: String)

const DIG_RATE := 3.4          ## dig damage / s at stats.dig 1 (iron ~1.2 s, amber ~1.5 s)
const LIFT_TIME := 0.26
const DROP_TIME := 0.2
const CREW_SIZE := 3

var world: WorldData
var home := Vector2i.ZERO      ## store-room cell the crews haul to
var crew_speed := 62.0         ## px/s while on an expedition
var dig_boost := 1.0           ## demo pacing: multiplies the chip rate
## site id (biome id) -> {"biome": Biome, "res": String, "tile": int, "ore": Array[Vector2i], "entry": Vector2i}
var sites := {}
## func(n: int) -> Array: hands over up to n idle workers; func(ant): gives one back when its site is done
var borrow: Callable
var give_back: Callable

var _crew: Array[Dictionary] = []   ## {ant, site, state, target, stand, t, res, amount, speed0}
var _claimed := {}                  ## ore cell -> ant
var _shards: Array[Dictionary] = []
var _floaters: Array[Dictionary] = []
var _rings: Array[Dictionary] = []
var _t := 0.0
var debug_log := false
var _pile: Array[String] = []       ## chunks handed in at home (drawn as a growing heap)

enum { GO, CHIP, LIFT, HOME, DROP, LEAVE }

func setup(wd: WorldData, home_cell: Vector2i) -> void:
	world = wd
	home = home_cell
	z_index = 3
	Game.event.connect(_on_event)

## Register a dig site: `ore` are the deposit cells a crew may chip out.
func add_site(b: Biome, res: String, tile: int, ore: Array[Vector2i], entry: Vector2i) -> void:
	sites[b.id] = {"biome": b, "res": res, "tile": tile, "ore": ore, "entry": entry}

func ore_left(id: String) -> int:
	var n := 0
	for c: Vector2i in sites[id]["ore"]:
		if world.get_tile(c) == int(sites[id]["tile"]):
			n += 1
	return n

func ore_total(id: String) -> int:
	return (sites[id]["ore"] as Array).size()

func crew_count(id: String) -> int:
	var n := 0
	for m in _crew:
		if m["site"] == id and m["state"] != LEAVE:
			n += 1
	return n

## Haul a site's yield per tile (base drop + biome bonus), for UI ("Iron x2 here").
func yield_per_tile(id: String) -> int:
	var s: Dictionary = sites[id]
	var c: Vector2i = (s["ore"] as Array)[0]
	return int(Tiles.DROP[s["tile"]][1]) + BiomeYield.bonus(c, s["tile"])

## Send a crew to a site. Returns how many workers went (0: none free / mined out / already there).
func send(id: String) -> int:
	if not sites.has(id) or ore_left(id) == 0 or crew_count(id) > 0 or not borrow.is_valid():
		return 0
	var ants: Array = borrow.call(CREW_SIZE)
	for i in ants.size():
		var a: Ant = ants[i]
		var m := {"ant": a, "site": id, "state": GO, "target": Vector2i(-1, -1), "stand": Vector2i(-1, -1),
			"t": -0.1 * i, "res": "", "amount": 0, "speed0": a.speed}
		a.speed = crew_speed
		a.stop()
		_crew.append(m)
	if not ants.is_empty():
		crew_sent.emit(id)
	return ants.size()

func _on_event(kind: String, data: Dictionary) -> void:
	if kind == "biome_bonus":
		var b := Biomes.by_id(str(data["biome"]))
		_floaters.append({"p": WorldData.cell_to_pos(data["cell"]) + Vector2(0, -10 - 9 * (_floaters.size() % 3)), "t": 0.0,
			"text": "%s x2" % ResIcons.label(str(data["res"])), "col": b.accent if b else Color.WHITE})

# ---------------------------------------------------------------- crew brains

func _pick_target(m: Dictionary) -> bool:
	var s: Dictionary = sites[m["site"]]
	var a: Ant = m["ant"]
	var best := Vector2i(-1, -1)
	var best_stand := Vector2i(-1, -1)
	var bd := INF
	for c: Vector2i in s["ore"]:
		if world.get_tile(c) != int(s["tile"]) or (_claimed.has(c) and _claimed[c] != a):
			continue
		var st := Game.nav.stand_cell_for(c, a.cell)
		if st.x < 0:
			continue
		# spread the crew along the face: avoid standing where a mate already stands
		var crowd := 0.0
		for o in _crew:
			if o != m and (o["stand"] == st or (o["target"].x >= 0 and absi(o["target"].x - c.x) + absi(o["target"].y - c.y) <= 1)):
				crowd = 40.0
		var d := Vector2(st - a.cell).length() + crowd
		if d < bd:
			bd = d
			best = c
			best_stand = st
	if best.x < 0:
		return false
	_claimed.erase(m["target"])
	m["target"] = best
	m["stand"] = best_stand
	_claimed[best] = a
	if not a.go_to(best_stand, Game.nav):
		_unstick(a)
		return a.go_to(best_stand, Game.nav)
	return true

## Put an ant that stands somewhere unwalkable (mid-air in a room) onto the nearest walkable cell.
func _unstick(a: Ant) -> void:
	for r in range(1, 4):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := a.cell + Vector2i(dx, dy)
				if Game.nav.is_walkable(c):
					# a short hop/drop onto it (the core Ant snaps on place(), so tween the position after)
					var from := a.position
					a.place(c)
					a.position = from
					create_tween().tween_property(a, "position", WorldData.cell_to_pos(c), 0.14)
					return

func _physics_process(dt: float) -> void:
	_t += dt
	for i in range(_crew.size() - 1, -1, -1):
		var m := _crew[i]
		var a: Ant = m["ant"]
		if not is_instance_valid(a):
			_crew.remove_at(i)
			continue
		m["t"] += dt
		match m["state"]:
			GO:
				if m["t"] < 0.0:
					continue
				if m["target"].x < 0:
					if not _pick_target(m):
						_leave(m)
					continue
				if world.get_tile(m["target"]) != int(sites[m["site"]]["tile"]):
					m["target"] = Vector2i(-1, -1)   # a mate got it first
					continue
				if not a.moving and a.cell == m["stand"]:
					m["state"] = CHIP
					m["t"] = 0.0
				elif not a.moving:
					a.go_to(m["stand"], Game.nav)
			CHIP:
				_chip(m, dt)
			LIFT:
				var tp := WorldData.cell_to_pos(m["target"])
				a.heading = (tp - a.position).normalized()
				if m["t"] >= LIFT_TIME:
					_pick_up(m)
			HOME:
				if not a.moving:
					if a.cell == home:
						m["state"] = DROP
						m["t"] = 0.0
					elif not a.go_to(home, Game.nav):
						if debug_log:
							print("[crew] no path home from ", a.cell, " walkable=", Game.nav.is_walkable(a.cell), " home walk=", Game.nav.is_walkable(home))
						_unstick(a)
			DROP:
				if m["t"] >= DROP_TIME:
					_hand_in(m)
			LEAVE:
				if not a.moving:
					a.speed = m["speed0"]
					_crew.remove_at(i)
					if give_back.is_valid():
						give_back.call(a)
	_tick_fx(dt)
	queue_redraw()
	if debug_log and Engine.get_physics_frames() % 30 == 0 and not _crew.is_empty():
		var parts: Array[String] = []
		for m in _crew:
			parts.append("%s@%s->%s st%d mv%s" % [["GO", "CHIP", "LIFT", "HOME", "DROP", "LEAVE"][m["state"]], m["ant"].cell, m["target"], m["state"], m["ant"].moving])
		print("[crew] f%d " % Engine.get_physics_frames(), " | ".join(parts))

func _chip(m: Dictionary, dt: float) -> void:
	var a: Ant = m["ant"]
	var c: Vector2i = m["target"]
	var s: Dictionary = sites[m["site"]]
	if world.get_tile(c) != int(s["tile"]):
		m["state"] = GO
		m["target"] = Vector2i(-1, -1)
		return
	var tp := WorldData.cell_to_pos(c)
	var dir := (tp - a.position).normalized()
	# head-down bite rhythm: the ant lunges at the face and pulls back
	a.heading = dir.rotated(sin(m["t"] * 22.0) * 0.18)
	a.queue_redraw()
	var prev := fmod(m["t"] - dt, 0.2)
	if fmod(m["t"], 0.2) < prev:
		_spray(tp - dir * 5.0, -dir, s["res"], 3)
	if world.apply_dig(c, DIG_RATE * dig_boost * float(a.stats.get("dig", 1.0)) * Game.dig_power * dt, maxi(Game.dig_tier, 3)):
		_spray(tp, -dir, s["res"], 12)
		_rings.append({"p": tp, "t": 0.0, "c": ResIcons.color(s["res"])})
		_claimed.erase(c)
		m["state"] = LIFT
		m["t"] = 0.0

func _pick_up(m: Dictionary) -> void:
	var a: Ant = m["ant"]
	var c: Vector2i = m["target"]
	var res: String = sites[m["site"]]["res"]
	var amount := 0
	for it in Game.pickups.items.duplicate():
		if it.cell == c and it.res == res:
			amount += int(it.amount)
			Game.pickups.take(it)
	m["res"] = res
	m["amount"] = maxi(amount, 1)
	m["state"] = HOME
	m["t"] = 0.0
	if not Game.nav.is_walkable(a.cell):
		_unstick(a)   # its floor was the tile it just dug out
	else:
		a.go_to(home, Game.nav)

func _hand_in(m: Dictionary) -> void:
	var a: Ant = m["ant"]
	var sp := a.get_global_transform_with_canvas() * _jaw(a)
	delivered.emit(m["res"], m["amount"], sp)
	_pile.append(m["res"])
	if _pile.size() > 9:
		_pile.pop_front()
	_rings.append({"p": a.position + _jaw(a), "t": 0.0, "c": ResIcons.color(m["res"])})
	m["res"] = ""
	m["amount"] = 0
	m["target"] = Vector2i(-1, -1)
	m["t"] = 0.0
	if ore_left(m["site"]) == 0 and _site_crew_done(m["site"], m):
		site_mined_out.emit(m["site"])
	m["state"] = GO

func _site_crew_done(id: String, except: Dictionary) -> bool:
	for o in _crew:
		if o != except and o["site"] == id and o["amount"] > 0:
			return false
	return true

func _leave(m: Dictionary) -> void:
	_claimed.erase(m["target"])
	m["state"] = LEAVE
	var a: Ant = m["ant"]
	if a.cell != home:
		a.go_to(home, Game.nav)

## Where the carried chunk sits: in the jaws, a little ahead of and above the body centre.
func _jaw(a: Ant) -> Vector2:
	var fx := 1.0 if a.heading.x >= 0.0 else -1.0
	return Vector2(7.5 * fx, -4.0)

# ---------------------------------------------------------------- fx

func _spray(p: Vector2, n: Vector2, res: String, count: int) -> void:
	var col := ResIcons.color(res)
	for k in count:
		var v := n.rotated(randf_range(-1.1, 1.1)) * randf_range(30, 85) + Vector2(0, -randf_range(10, 40))
		var spark := res == "iron" and k % 3 == 0
		_shards.append({"p": p + Vector2(randf_range(-3, 3), randf_range(-3, 3)), "v": v, "t": 0.0,
			"life": randf_range(0.35, 0.6), "c": Color(1, 0.95, 0.75) if spark else col.lerp(Color.WHITE, randf() * 0.3),
			"s": randf_range(0.9, 1.8), "rot": randf() * TAU})

func _tick_fx(dt: float) -> void:
	for s in _shards:
		s["t"] += dt
		s["v"] += Vector2(0, 220) * dt
		s["p"] += s["v"] * dt
		s["rot"] += dt * 9.0
	_shards = _shards.filter(func(s): return s["t"] < s["life"])
	for f in _floaters:
		f["t"] += dt
	_floaters = _floaters.filter(func(f): return f["t"] < 1.3)
	for r in _rings:
		r["t"] += dt
	_rings = _rings.filter(func(r): return r["t"] < 0.45)

func _draw() -> void:
	# each site: its deposit tiles get a soft pulsing outline (stronger while a crew works it), and a
	# little pennant in the biome's colour with the resource on it marks the gallery
	for id in sites:
		var st: Dictionary = sites[id]
		var col := ResIcons.color(st["res"])
		var busy := crew_count(id) > 0
		var any := false
		for c: Vector2i in st["ore"]:
			if world.get_tile(c) != int(st["tile"]):
				continue
			any = true
			# a soft glint per deposit tile (no boxes): a twinkle that comes and goes, brighter while worked
			var p := WorldData.cell_to_pos(c)
			var hsh := float((c.x * 73 + c.y * 151) % 97) / 97.0
			var tw := maxf(0.0, sin(_t * (3.0 if busy else 1.6) + hsh * TAU))
			var a := tw * tw * (0.85 if busy else 0.5)
			if a > 0.05:
				var sp := p + Vector2(hsh * 6.0 - 3.0, fmod(hsh * 7.0, 1.0) * 6.0 - 3.0)
				draw_circle(sp, 3.5, Color(col.lightened(0.4), a * 0.25))
				var L := 2.0 + 2.5 * tw
				draw_line(sp - Vector2(L, 0), sp + Vector2(L, 0), Color(1, 1, 0.95, a), 0.8, true)
				draw_line(sp - Vector2(0, L), sp + Vector2(0, L), Color(1, 1, 0.95, a), 0.8, true)
		if any:
			_pennant(WorldData.cell_to_pos(st["entry"]) + Vector2(-20, 2), st["biome"].accent, st["res"])
	# home: the store-room heap of everything the crews have brought back
	if not _pile.is_empty() or not _crew.is_empty():
		var hp0 := WorldData.cell_to_pos(home) + Vector2(-16, 5)
		draw_colored_polygon(PackedVector2Array([hp0 + Vector2(-9, 1), hp0 + Vector2(-5, -3), hp0 + Vector2(5, -3), hp0 + Vector2(9, 1)]), Color(0.18, 0.12, 0.08, 0.8))
		for i in _pile.size():
			var row := 0 if i < 4 else (1 if i < 7 else 2)
			var idx: int = i - [0, 4, 7][row]
			var q := hp0 + Vector2(-6 + idx * 4.2 + row * 2.0, -2 - row * 3.4)
			ResIcons.draw(self, _pile[i], q, 4.6)
	# cracks over every tile a crew is chipping, deepening with the damage done
	for m in _crew:
		if m["state"] == CHIP:
			var c: Vector2i = m["target"]
			var hp := Tiles.hp(world.get_tile(c))
			var k := clampf(world.damage[world.idx(c)] / maxf(hp, 0.01), 0.0, 1.0)
			_cracks(WorldData.cell_to_pos(c), k, c.x * 7 + c.y * 13)
	for m in _crew:
		var a: Ant = m["ant"]
		if not is_instance_valid(a):
			continue
		var p := a.position + _jaw(a)
		if m["state"] == LIFT:
			# the chunk pops out of the wall into the jaws
			var u := clampf(m["t"] / LIFT_TIME, 0.0, 1.0)
			var from := WorldData.cell_to_pos(m["target"])
			p = from.lerp(p, u) + Vector2(0, -8.0 * sin(u * PI))
			_chunk(p, sites[m["site"]]["res"], 1)
		elif m["state"] == HOME or m["state"] == DROP:
			p += Vector2(0, sin(_t * 12.0 + a.position.x) * 0.6)
			_chunk(p, m["res"], m["amount"])
	for r in _rings:
		var k: float = r["t"] / 0.45
		draw_arc(r["p"], 3.0 + k * 14.0, 0, TAU, 20, Color(r["c"], 1.0 - k), 2.0 * (1.0 - k) + 0.5, true)
	for s in _shards:
		var a := 1.0 - float(s["t"]) / float(s["life"])
		var q: Vector2 = s["p"]
		var sz: float = s["s"]
		var pts := PackedVector2Array([q + Vector2(sz, 0).rotated(s["rot"]), q + Vector2(-sz * 0.6, sz * 0.8).rotated(s["rot"]), q + Vector2(-sz * 0.6, -sz * 0.8).rotated(s["rot"])])
		draw_colored_polygon(pts, Color(s["c"], a))
	var z := maxf(0.5, get_viewport().get_canvas_transform().get_scale().x)
	for f in _floaters:
		var u: float = f["t"] / 1.3
		var a2 := clampf((1.0 - u) * 3.0, 0.0, 1.0)
		var pos: Vector2 = f["p"] + Vector2(0, -18.0 * u)
		draw_set_transform(pos, 0.0, Vector2.ONE / z)
		var txt: String = f["text"]
		var w := UiKit.text_width(txt, UiType.LEAD, true) + 26.0
		UiKit.panel(self, Rect2(-w * 0.5, -22, w, 36), Color(0.08, 0.05, 0.04, 0.85 * a2), UiShape.PILL, Color(f["col"], a2), 2)
		UiKit.text(self, Vector2(-w * 0.5, 4), txt, UiType.LEAD, Color(f["col"], a2).lightened(0.25), HORIZONTAL_ALIGNMENT_CENTER, w, true)
		draw_set_transform(Vector2.ZERO)

## A carried chunk: the resource icon on a dark backing disc, bigger for a double load.
func _chunk(p: Vector2, res: String, amount: int) -> void:
	var s := 7.0 if amount <= 2 else 8.5
	draw_circle(p, s * 0.62, Color(0, 0, 0, 0.45))
	ResIcons.draw(self, res, p, s)
	if res == "iron" or res == "amber":
		var tw := 0.5 + 0.5 * sin(_t * 7.0 + p.x)
		draw_circle(p + Vector2(-s * 0.2, -s * 0.25), 0.7 + tw * 0.5, Color(1, 1, 1, 0.6 + 0.4 * tw))

## Radiating fracture lines over a tile (k: 0 = intact, 1 = about to break).
func _cracks(c: Vector2, k: float, seed_i: int) -> void:
	if k <= 0.02:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i
	var col := Color(0.04, 0.02, 0.02, 0.85)
	for i in 5:
		var ang := rng.randf() * TAU
		var p := c + Vector2(rng.randf_range(-1.5, 1.5), rng.randf_range(-1.5, 1.5))
		var len := (3.0 + rng.randf() * 4.0) * k
		var q := p
		for j in 3:
			var nq := q + Vector2.from_angle(ang + rng.randf_range(-0.6, 0.6)) * len / 3.0
			draw_line(q, nq, col, 0.9, true)
			q = nq
	if k > 0.6:
		draw_circle(c, 5.0 * (k - 0.6), Color(1, 0.9, 0.7, 0.25 * (k - 0.6) / 0.4))

## Dig-site marker: a twig pole planted on the gallery floor with a leaf pennant bearing the resource.
func _pennant(base: Vector2, acc: Color, res: String) -> void:
	var top := base + Vector2(0, -22)
	draw_line(base, top, Color(0.25, 0.16, 0.1), 1.6, true)
	var wave := sin(_t * 3.0) * 1.2
	var flag := PackedVector2Array([top, top + Vector2(15, 3 + wave * 0.5), top + Vector2(13, 7 + wave), top + Vector2(0, 10)])
	draw_colored_polygon(flag, acc.darkened(0.15))
	draw_polyline(PackedVector2Array([flag[0], flag[1], flag[2], flag[3]]), Color(0.1, 0.05, 0.03), 0.8, true)
	ResIcons.draw(self, res, top + Vector2(6.5, 5 + wave * 0.5), 6.5)
