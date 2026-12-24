extends BThreat
## Band VII, Bonebed Strata - BONE MITES. Fossil vaults in the walls near the dig front hatch swarms of
## pale mites that run the tunnels to the colony's food at the dig-front stash and carry it off.
##   TELEGRAPH  a fossil vault in a tunnel wall starts to rattle and glow (12 s): "Bone mites stir"
##   EVENT      a swarm (7+) pours out, follows the tunnels to the stash and steals sugar / fungus
##              (each mite carries off up to 3), then crawls back into the vault
##   ANSWERS    build   Sealed Larder  a lidded jar over the stash: mites can't get at the food
##              build   Pit Trap       a pit in a tunnel floor: mites that cross it fall in (bone meal)
##              caste   Guards         Guard job / Soldiers near the stash bite mites dead (Rally flag)
##              upgrade Mite Repellent I: mites shun the stash; II: mites flee any ant they meet
##              tactic  Crack the vault bite the rattling vault before it hatches: no swarm (+stone)
##                      (or wall the tunnel off with the Wall tool: mites can't find a way and go back)
##   RESOLVED   the swarm is dead / turned back with little stolen: "Mites beaten" + bone meal

const FIRST_AFTER := 18.0         ## seconds in the band before the first vault stirs
const GAP := Vector2(70.0, 100.0) ## seconds between swarms
const WARN := 12.0
const SPEED := 40.0               ## px / s
const STEAL_EVERY := 1.2
const CARRY := 3
const GUARD_R := 46.0             ## px: a guard lunges at a mite this close
const LARDER_RANGE := 60          ## rows: a larder covers the stash this far away
const LARDER_COST := {"stone": 14, "sugar": 4}
const PIT_COST := {"stone": 8}
const FOOD := ["sugar", "fungus"]

var _clock := FIRST_AFTER
var vault := Vector2i(-1, -1)     ## the stirring / hatching vault (a wall cell)
var _vault_open := Vector2i(-1, -1) ## the open tunnel cell beside it (where mites come out)
var _warn_t := -1.0
var mites: Array[Dictionary] = [] ## {p, path, i, state, carry, t, ang}
var _to_spawn := 0
var _spawn_t := 0.0
var stolen := 0                   ## food stolen this wave
var killed := 0                   ## mites killed this wave
var waves := 0
var _wave_n := 0
var _pits := {}                   ## Vector2i -> caught count
var _bite_fx: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _gave_up_said := false
var _wave_t := 0.0

func _init() -> void:
	id = "mites"
	band_tier = 7
	title = "Bone mites"
	blurb = "Swarms hatch from fossil vaults and steal food from the stash"
	answers = [
		{"kind": "build", "name": "Sealed Larder", "how": "Build it by the stash: mites can't get the food"},
		{"kind": "build", "name": "Pit Trap", "how": "A pit in the tunnel floor: crossing mites fall in"},
		{"kind": "caste", "name": "Guards", "how": "Plant the Rally flag by the stash: Guards and Soldiers hurry down and bite mites dead", "where": "Job cards + Rally flag"},
		{"kind": "upgrade", "name": "Mite Repellent", "how": "Shop: mites shun the stash (II: flee ants)"},
		{"kind": "tactic", "name": "Crack the vault", "how": "Bite the rattling vault before it hatches"},
	]

func setup(_main: Node) -> void:
	super.setup(_main)
	_rng.seed = 7007
	world.tile_dug.connect(_on_dug)
	ThreatDirector.add_build("larder", "Sealed Larder", _icon_larder, LARDER_COST, larder_why, _place_larder, _draw_larder,
		"Lidded jar by the stash: mites can't steal", band_tier, ThreatDirector.on_floor)
	ThreatDirector.add_build("pit", "Pit Trap", _icon_pit, PIT_COST, pit_why, _place_pit, _draw_pit,
		"A pit in a tunnel floor: mites fall in", band_tier, ThreatDirector.on_floor)

func _icon_larder(ci: CanvasItem, c: Vector2, sz: float) -> void:
	BThreatArt.larder_icon(ci, c, sz)

func _icon_pit(ci: CanvasItem, c: Vector2, sz: float) -> void:
	BThreatArt.pit_icon(ci, c, sz)


func _place_larder(c: Vector2i) -> Variant:
	if larder_why(c) != "":
		return null
	fx("ring", WorldData.cell_to_pos(c), Color(0.6, 1, 0.5), 0.8, "", 20.0)
	return {"y": c.y}

func accent() -> Color:
	return Color("e8dcc0")

func draw_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	BThreatArt.mites_icon(ci, c, s)

func urgency() -> float:
	if not mites.is_empty() or _to_spawn > 0:
		return 1.0
	return 0.6 if _warn_t >= 0.0 else 0.0

func focus_cell() -> Vector2i:
	if vault.x >= 0:
		return vault
	return stash()

func status() -> String:
	if _warn_t >= 0.0:
		return "Mite vault rattling %ds" % ceili(maxf(0.0, _warn_t + WARN - t))
	if not mites.is_empty() or _to_spawn > 0:
		return "Bone mites: %d raiding, %d food lost" % [mites.size() + _to_spawn, stolen]
	return ""

## Where the colony's food lies at the front: the dig-front stash, or the front itself.
func stash() -> Vector2i:
	var s: Vector2i = EconStash.cell
	var f := front()
	if s.x >= 0 and f.x >= 0 and absi(s.y - f.y) < 120:
		return s
	return f

func larder_cover() -> bool:
	var s := stash()
	for e: Dictionary in ThreatDirector.placed("larder"):
		if absi(int(e.cell.y) - s.y) <= LARDER_RANGE:
			return true
	return false

# ------------------------------------------------------------------ tick

func tick(delta: float) -> void:
	super.tick(delta)
	if _frozen:
		return
	handled = larder_cover() or Game.level("repellent") > 0 or not ThreatDirector.placed("pit").is_empty() or main.js.count(JobsDef.GUARD) > 0
	var _u0 := Time.get_ticks_usec()
	if (_warn_t >= 0.0 or not mites.is_empty()) and fmod(t, 1.0) < delta:
		_call_guards()
	_tick_mites(delta)
	prof_add(Time.get_ticks_usec() - _u0)
	_bite_fx = _bite_fx.filter(func(e: Dictionary) -> bool: return t - float(e.t) < 0.5)
	if _to_spawn > 0:
		_spawn_t -= delta
		if _spawn_t <= 0.0:
			_spawn_t = 0.35
			_spawn_one()
	if _warn_t >= 0.0:
		phase = "telegraph"
		if fmod(t, 0.9) < delta:
			sfx("clink", 1.6 + _rng.randf() * 0.4, -14.0)
		if not world.is_solid(vault):   # gone, but not by jaws (_on_dug): nothing is left to hatch
			_warn_t = -1.0
			phase = "calm"
			_clock = _rng.randf_range(GAP.x, GAP.y)
			vault = Vector2i(-1, -1)
			return
		if t - _warn_t >= WARN:
			_hatch()
		return
	if not mites.is_empty() or _to_spawn > 0:
		phase = "event"
		_wave_t += delta
		if _wave_t > 100.0:   # stragglers give up and crawl off into the rock
			mites.clear()
			_to_spawn = 0
		return
	_wave_t = 0.0
	if phase == "event":
		_wave_over()
	if not front_in_band(0):
		return
	_clock -= delta
	if _clock <= 0.0:
		_stir()

## No vault hatches any more, and mites that are out turn back to theirs: the food has moved on.
func rest(delta: float) -> void:
	if mites.is_empty() and _to_spawn == 0 and _warn_t < 0.0 and _bite_fx.is_empty() and _fx.is_empty():
		return
	super.tick(delta)
	if _frozen:
		return
	_warn_t = -1.0
	_to_spawn = 0
	for mt: Dictionary in mites:
		if str(mt.state) in ["go", "steal"]:
			_turn_back(mt, "")
	_tick_mites(delta)
	_bite_fx = _bite_fx.filter(func(e: Dictionary) -> bool: return t - float(e.t) < 0.5)

func _stir() -> void:
	var v := _find_vault()
	if v.is_empty():
		_clock = 8.0
		return
	vault = v[0]
	_vault_open = v[1]
	_warn_t = t
	announce()
	say("Bone mites stir in a fossil vault: guard the stash, or crack the vault first!", MsgLine.ALARM, 3.6, accent(), "lock")
	sfx("crunch", 1.4, -6.0)

## A wall cell beside a colony tunnel 14..40 tiles from the stash, in this band: [wall, open] or [].
func _find_vault() -> Array:
	var s := stash()
	if s.x < 0:
		return []
	var reach: Dictionary = main.js.reach()
	var best: Array = []
	var bs := -INF
	for i in 400:
		var c := s + Vector2i(_rng.randi_range(-30, 30), _rng.randi_range(-40, 12))
		if not in_band(c) or not reach.has(c):
			continue
		var d := Vector2(c - s).length()
		if d < 14.0 or d > 42.0:
			continue
		for dir: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP]:
			var w := c + dir
			var tl := world.get_tile(w)
			if tl == Tiles.AIR or tl == Tiles.BEDROCK or tl == Tiles.BUILT_WALL or Tiles.tier(tl) > band_tier or world.has_flag(w, WorldData.FLAG_DESIGNATED):
				continue
			if Game.nav.find_path(c, s).is_empty():
				continue
			var score := -absf(d - 24.0) + _rng.randf() * 4.0
			if score > bs:
				bs = score
				best = [w, c]
		if best.size() > 0 and i > 60:
			break
	return best

func _hatch() -> void:
	_warn_t = -1.0
	waves += 1
	_wave_n = 7 + mini(waves, 5)
	_to_spawn = _wave_n
	_spawn_t = 0.0
	stolen = 0
	killed = 0
	_gave_up_said = false
	phase = "event"
	say("Bone mites! A swarm runs for the food", MsgLine.ALARM, 3.0, Color("ff9a6a"), "lock")
	sfx("crunch", 1.8, -2.0)
	shake(0.2)

func _spawn_one() -> void:
	if _vault_open.x < 0:
		_to_spawn = 0
		return
	_to_spawn -= 1
	var p := WorldData.cell_to_pos(_vault_open) + Vector2(_rng.randf_range(-3, 3), _rng.randf_range(-2, 3))
	var m := {"p": p, "path": [], "i": 0, "state": "go", "carry": 0, "t": 0.0, "ang": 0.0, "steal": STEAL_EVERY, "repath": 0.0, "off": Vector2(_rng.randf_range(-3, 3), _rng.randf_range(-2, 2))}
	_route(m, stash())
	mites.append(m)

func _route(mt: Dictionary, to: Vector2i) -> void:
	var from := WorldData.pos_to_cell(mt.p)
	if not world.is_open(from):
		from = _vault_open
	mt.path = Game.nav.find_path(from, to) if Game.nav != null else []
	mt.i = 0
	mt.goal = to

func _wave_over() -> void:
	phase = "resolved" if stolen <= _wave_n else "calm"
	_clock = _rng.randf_range(GAP.x, GAP.y)
	var at := WorldData.cell_to_pos(stash())
	if stolen <= _wave_n:
		resolved_n += 1
		var meal := 2 + killed
		Game.add_res("fungus", meal)
		floater("+%d fungus (bone meal)" % meal, at + Vector2(0, -24), Color("9db86a"))
		say("Mites beaten: only %d food lost. Bone meal feeds the gardens (+%d fungus)" % [stolen, meal], MsgLine.HIGH, 3.4, Color("9be07e"), "check")
		sfx("chime", 1.0, -4.0)
	else:
		say("The mites got away with %d food. Seal a larder, dig pits or post guards" % stolen, MsgLine.HIGH, 3.6, Color("ffb08a"), "info")
	vault = Vector2i(-1, -1)
	_vault_open = Vector2i(-1, -1)

## The player bit the vault: before it hatched, the brood is crushed.
func _on_dug(c: Vector2i, _old: int) -> void:
	if c != vault or _warn_t < 0.0:
		return
	_warn_t = -1.0
	resolved_n += 1
	phase = "resolved"
	_clock = _rng.randf_range(GAP.x, GAP.y)
	var p := WorldData.cell_to_pos(c)
	Game.add_res("stone", 6)
	floater("Vault cracked! +6 stone", p + Vector2(0, -16), Color("e8dcc0"))
	fx("burst", p, accent(), 0.8, "", 22.0)
	say("Vault cracked before it hatched: no swarm this time", MsgLine.HIGH, 3.0, Color("9be07e"), "check")
	sfx("chime", 1.2, -4.0)
	vault = Vector2i(-1, -1)

# ------------------------------------------------------------------ mites

func _tick_mites(delta: float) -> void:
	if mites.is_empty():
		return
	var st := stash()
	var stash_p := WorldData.cell_to_pos(st)
	var sealed := larder_cover()
	var rep := Game.level("repellent")
	var guards := []
	for a: Ant in ants():
		if is_instance_valid(a) and (a.job == JobsDef.GUARD or a.caste == "soldier"):
			guards.append(a)
	var dead: Array[Dictionary] = []
	for mt: Dictionary in mites:
		mt.t = float(mt.t) + delta
		# guards and soldiers bite mites in reach
		for g: Ant in guards:
			if g.position.distance_to(mt.p) < GUARD_R and fmod(mt.t + float(g.get_instance_id() % 7) * 0.1, 0.6 if g.caste == "soldier" else 0.9) < delta:
				dead.append(mt)
				_bite_fx.append({"p": mt.p, "t": t})
				floater("crunch!", mt.p + Vector2(0, -8), Color("ff8a6a"))
				sfx("crunch", 2.0, -10.0)
				break
		if dead.has(mt):
			continue
		# pits on the way
		var c := WorldData.pos_to_cell(mt.p)
		for pc: Vector2i in _pit_cells():
			if absi(pc.x - c.x) <= 1 and absi(pc.y - c.y) <= 1 and mt.state != "fallen":
				mt.state = "fallen"
				mt.t = 0.0
				mt.pit = pc
				_pits[pc] = int(_pits.get(pc, 0)) + 1
				floater("caught!", WorldData.cell_to_pos(pc) + Vector2(0, -10), Color("e8dcc0"))
				sfx("thunk", 1.6, -8.0)
		if mt.state == "fallen":
			mt.p = Vector2(mt.p).lerp(WorldData.cell_to_pos(mt.pit) + Vector2(0, 3), minf(1.0, delta * 8.0))
			if float(mt.t) > 0.5:
				dead.append(mt)
			continue
		# repellent II: mites flee any ant they meet
		if rep >= 2 and mt.state == "go":
			for a: Ant in ants():
				if is_instance_valid(a) and a.position.distance_to(mt.p) < 22.0:
					_turn_back(mt, "flee")
					break
		match str(mt.state):
			"go":
				var d := Vector2(mt.p).distance_to(stash_p)
				if rep >= 1 and d < 5.5 * TS:
					_turn_back(mt, "scent")
				elif d < 14.0:
					mt.state = "steal"
				elif int(mt.i) >= (mt.path as Array).size():
					# arrived where the stash was (it moves with the front), or no way there: look again
					mt.repath = float(mt.repath) + delta
					mt.p = Vector2(mt.p) + Vector2(sin(float(mt.t) * 5.0), cos(float(mt.t) * 4.0)) * 8.0 * delta
					if float(mt.repath) > 7.0:
						_turn_back(mt, "walled")
					elif fmod(float(mt.t), 0.8) < delta:
						_route(mt, st)
						if not (mt.path as Array).is_empty():
							mt.repath = 0.0
				else:
					_step(mt, delta)
			"steal":
				mt.p = Vector2(mt.p) + Vector2(sin(float(mt.t) * 9.0), cos(float(mt.t) * 7.0)) * 6.0 * delta
				if Vector2(mt.p).distance_to(stash_p) > 30.0:   # the stash moved on down the bore
					mt.state = "go"
					_route(mt, st)
					continue
				if sealed:
					_turn_back(mt, "sealed")
					continue
				mt.steal = float(mt.steal) - delta
				if float(mt.steal) <= 0.0:
					mt.steal = STEAL_EVERY
					var res := _food()
					if res == "":
						_turn_back(mt, "")
						continue
					Game.add_res(res, -1)
					stolen += 1
					mt.carry = int(mt.carry) + 1
					mt.res = res
					floater("-1 %s" % res, stash_p + Vector2(_rng.randf_range(-8, 8), -10), Color("ff8a6a"))
					if int(mt.carry) >= CARRY:
						_turn_back(mt, "")
			"back":
				if (mt.path as Array).is_empty() or int(mt.i) >= (mt.path as Array).size():
					mt.p = Vector2(mt.p).move_toward(WorldData.cell_to_pos(_vault_open if _vault_open.x >= 0 else c), SPEED * delta)
					if float(mt.t) > 1.0 and (_vault_open.x < 0 or Vector2(mt.p).distance_to(WorldData.cell_to_pos(_vault_open)) < 4.0):
						mt.state = "gone"
						dead.append(mt)
				else:
					_step(mt, delta)
	for d2 in dead:
		if str(d2.state) != "gone":
			killed += 1
		mites.erase(d2)

func _turn_back(mt: Dictionary, why: String) -> void:
	if str(mt.state) == "back":
		return
	mt.state = "back"
	mt.t = 0.0
	if why == "sealed" and fmod(t, 1.0) < 0.5:
		floater("sealed!", Vector2(mt.p) + Vector2(0, -10), Color("9be07e"))
	elif why == "scent":
		fx("ring", Vector2(mt.p), Color(0.6, 1, 0.5), 0.6, "", 8.0)
	elif why == "walled" and not _gave_up_said:
		_gave_up_said = true
		say("The mites find no way through and turn back", MsgLine.NORMAL, 2.6, Color("9be07e"), "check")
	if _vault_open.x >= 0:
		_route(mt, _vault_open)

func _step(mt: Dictionary, delta: float) -> void:
	var path: Array = mt.path
	var i := int(mt.i)
	if i >= path.size():
		return
	if world.is_solid(path[i]):   # walled since it set out: look for another way
		_route(mt, mt.goal)
		return
	var goal := WorldData.cell_to_pos(path[i]) + Vector2(mt.off)
	var p: Vector2 = mt.p
	var np := p.move_toward(goal, SPEED * delta)
	if np.distance_to(goal) < 1.0:
		mt.i = i + 1
	if np != p:
		mt.ang = (np - p).angle()
	mt.p = np

func _food() -> String:
	for r: String in FOOD:
		if Game.get_res(r) > 0:
			return r
	return ""

# ------------------------------------------------------------------ builds

func larder_why(c: Vector2i) -> String:
	if not in_band(c):
		return "Larders keep Bonebed food safe"
	if not world.is_open(c) or not world.is_solid(c + Vector2i.DOWN):
		return "Tap a tunnel floor"
	var s := stash()
	if s.x < 0 or Vector2(c - s).length() > 8.0:
		return "Build it by the stash (the food heap)"
	for e: Dictionary in ThreatDirector.placed("larder"):
		if absi(int(e.cell.y) - s.y) <= LARDER_RANGE:
			return "The stash already has a larder"
	return ""

func pit_why(c: Vector2i) -> String:
	if not in_band(c):
		return "Pits catch Bonebed mites"
	if not world.is_open(c) or not world.is_solid(c + Vector2i.DOWN):
		return "Tap a tunnel floor"
	var t2 := world.get_tile(c + Vector2i.DOWN)
	if Tiles.tier(t2) > Game.dig_tier or t2 == Tiles.BEDROCK:
		return "Rock too hard to pit"
	for pc: Vector2i in _pit_cells():
		if absi(pc.x - c.x) <= 1 and absi(pc.y - c.y) <= 1:
			return "A pit is already here"
	return ""

func _place_pit(c: Vector2i) -> Variant:
	if pit_why(c) != "":
		return null
	_pits[c] = 0
	fx("ring", WorldData.cell_to_pos(c), Color("e8dcc0"), 0.7, "", 12.0)
	return {"n": 0}

func _pit_cells() -> Array:
	var out := []
	for e: Dictionary in ThreatDirector.placed("pit"):
		out.append(e.cell)
	return out

func _draw_larder(ci: CanvasItem, c: Vector2i, d: Dictionary) -> void:
	var p := WorldData.cell_to_pos(c) + Vector2(0, TS * 0.5)
	var a := 1.0
	if d.get("ghost", false):
		a = 0.55
	var pot := Color(0.72, 0.66, 0.53, a)
	ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-8, 0), p + Vector2(8, 0), p + Vector2(10, -12), p + Vector2(-10, -12)]), pot)
	ci.draw_rect(Rect2(p + Vector2(-11, -16), Vector2(22, 4)), Color(0.54, 0.42, 0.23, a))
	ci.draw_rect(Rect2(p + Vector2(-2, -19), Vector2(4, 3)), Color(0.54, 0.42, 0.23, a))
	ci.draw_circle(p + Vector2(0, -6), 3.0, Color(0.96, 0.94, 0.85, a))
	if d.get("ghost", false):
		var s := stash()
		if s.x >= 0:
			ci.draw_arc(WorldData.cell_to_pos(s), 8.0 * TS, 0, TAU, 32, Color(0.6, 1, 0.5, 0.35) if d.get("ok", false) else Color(1, 0.4, 0.3, 0.35), 1.5)
	elif absi(c.y - stash().y) <= LARDER_RANGE:
		ci.draw_arc(p + Vector2(0, -8), 15.0 + sin(t * 3.0), 0, TAU, 20, Color(0.6, 1, 0.5, 0.35), 1.2)

func _draw_pit(ci: CanvasItem, c: Vector2i, d: Dictionary) -> void:
	var p := WorldData.cell_to_pos(c) + Vector2(0, TS * 0.5)
	var a := 0.55 if d.get("ghost", false) else 1.0
	ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-9, -1), p + Vector2(9, -1), p + Vector2(6, 7), p + Vector2(-6, 7)]), Color(0.05, 0.03, 0.02, a))
	for x: float in [-4.0, 0.0, 4.0]:
		ci.draw_colored_polygon(PackedVector2Array([p + Vector2(x - 1.5, 7), p + Vector2(x + 1.5, 7), p + Vector2(x, 2)]), Color(0.9, 0.86, 0.75, a))
	ci.draw_line(p + Vector2(-11, -1), p + Vector2(11, -1), Color(0.55, 0.47, 0.35, a), 2.0)
	var n := int(_pits.get(c, 0))
	if n > 0 and not d.get("ghost", false):
		text_at_ci(ci, "%d" % n, p + Vector2(0, -8), Color("e8dcc0"))

func text_at_ci(ci: CanvasItem, s: String, p: Vector2, col: Color) -> void:
	var f := ThemeDB.fallback_font
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	ci.draw_string_outline(f, p - Vector2(w * 0.5, -3), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, 3, Color(0, 0, 0, 0.8))
	ci.draw_string(f, p - Vector2(w * 0.5, -3), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, col)

# ------------------------------------------------------------------ drawing

func _draw() -> void:
	if world == null:
		return
	if vault.x >= 0 and _warn_t >= 0.0:
		var k := clampf((t - _warn_t) / WARN, 0.0, 1.0)
		var p := WorldData.cell_to_pos(vault)
		var jit := Vector2(sin(t * 40.0), cos(t * 33.0)) * (0.6 + 1.6 * k)
		# the fossil vault: a skull in the rock, glowing from inside
		draw_circle(p, 13.0 + 4.0 * k, Color(1.0, 0.75, 0.45, 0.16 + 0.22 * k))
		draw_circle(p + jit, 7.5, Color(0.1, 0.05, 0.02, 0.8))
		draw_circle(p + jit, 6.5, Color("eee2c4"))
		draw_rect(Rect2(p + jit + Vector2(-4.5, 4), Vector2(9, 4)), Color("eee2c4"))
		for i in 3:
			draw_line(p + jit + Vector2(-3 + i * 3, 4), p + jit + Vector2(-3 + i * 3, 8), Color(0.15, 0.08, 0.04), 1.0)
		draw_circle(p + jit + Vector2(-2.5, -0.5), 2.0, Color(0.15, 0.08, 0.04))
		draw_circle(p + jit + Vector2(2.5, -0.5), 2.0, Color(0.15, 0.08, 0.04))
		draw_circle(p + jit + Vector2(-2.5, -0.5), 0.8, Color(1.0, 0.5, 0.2, 0.5 + 0.5 * k))
		draw_circle(p + jit + Vector2(2.5, -0.5), 0.8, Color(1.0, 0.5, 0.2, 0.5 + 0.5 * k))
		for i in int(3 + 6 * k):   # mites crawling over it
			var ang := t * (2.0 + i * 0.3) + i
			BThreatArt.mite(self, p + Vector2(cos(ang) * 7.0, sin(ang * 1.3) * 6.0), 1.6, Color("d0c8a0"), ang + PI * 0.5)
		warn_pin(p + Vector2(0, -4), Color("ffb08a"), "BITE IT %ds" % ceili(maxf(0.0, _warn_t + WARN - t)), k)
		# where they will run: a faint dotted trail to the stash
		var s := WorldData.cell_to_pos(stash())
		var n := int(p.distance_to(s) / 10.0)
		for i in n:
			if (i + int(t * 4.0)) % 3 == 0:
				draw_circle(p.lerp(s, float(i) / maxf(1.0, n)), 1.2, Color(1, 0.6, 0.4, 0.5))
	# repellent: a scent ring round the stash
	var rep := Game.level("repellent")
	if rep > 0 and front_in_band(0):
		var sp := WorldData.cell_to_pos(stash())
		for k2 in 3:
			var r := 5.5 * TS * (0.7 + 0.15 * k2) + sin(t * 2.0 + k2) * 2.0
			draw_arc(sp, r, 0, TAU, 36, Color(0.6, 1, 0.5, 0.12 + 0.05 * k2), 1.2)
	for mt: Dictionary in mites:
		var col := Color("d8d0b0")
		if int(mt.carry) > 0:
			col = Color("f0e0b0")
		draw_circle(mt.p, 4.2, Color(0.05, 0.03, 0.02, 0.55))
		BThreatArt.mite(self, mt.p, 3.0, col, float(mt.ang) + sin(float(mt.t) * 20.0) * 0.2)
		if int(mt.carry) > 0:
			draw_circle(Vector2(mt.p) + Vector2(0, -3), 1.8, JobsDef.res_color(str(mt.get("res", "sugar"))))
	for e: Dictionary in _bite_fx:
		var k3 := (t - float(e.t)) / 0.5
		draw_arc(e.p, 4.0 + 8.0 * k3, 0, TAU, 12, Color(1, 0.5, 0.35, 1.0 - k3), 2.0)
	draw_fx()

# ------------------------------------------------------------------ pacing bot

## A sensible player: a larder by the stash once the first swarm shows; crack a stirring vault in view.
func bot_act(_bot: Node) -> String:
	if not front_in_band(0):
		return ""
	if (_warn_t >= 0.0 or waves > 0) and not larder_cover() and Game.can_afford(LARDER_COST):
		var s := stash()
		for d in [Vector2i(0, 0), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(-2, 0), Vector2i(2, 0), Vector2i(0, -1), Vector2i(0, 1)]:
			var c: Vector2i = s + d
			if larder_why(c) == "" and build_now("larder", c) == "":
				return "built a larder by the stash"
	return ""

## The Rally flag planted near the stash calls the guards (Guard job, Soldiers) down to it: far ones
## hurry down off screen and walk the rest (they hold the flag; mites in reach get bitten).
func _call_guards() -> void:
	var fl: Vector2i = main.js.guard_flag
	if fl == JobsSystem.NO_CELL or Vector2(fl - stash()).length() > 30.0:
		return
	for a: Ant in roster():
		if is_instance_valid(a) and (a.job == JobsDef.GUARD or a.caste == "soldier"):
			summon(a, fl, 12.0)
