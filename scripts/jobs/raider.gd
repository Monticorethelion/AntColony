class_name JobsRaider
extends Node2D
## A raider beetle (original design: a squat, glossy "scrap beetle" with sickle jaws) that crawls out
## of a burrow and heads for the colony store to steal sugar, scattering workers on the way.
## Guards that touch it wear it down; at 0 hp it is routed, drops its loot and flees home.
## It only uses Game.nav for paths and the JobsSystem roster to find guards, so it needs no special
## support from the brains: guards charge it by reflex, workers flee it by reflex.

signal routed
signal escaped

enum S { HIDDEN, EMERGE, ADVANCE, FIGHT, STEAL, ROUTED, LEAVE, GONE }

const REACH := 26.0          ## px: a guard this close is biting it (the beetle is big)
const SPEED := 30.0          ## px / s
const MAX_HP := 9.0
const GUARD_DPS := 1.0       ## hp per second per biting guard (x the guard's fight stat)
const STEAL_EVERY := 0.9
const MAX_LOOT := 5
const DRAW_SCALE := 1.4       ## drawn bigger than an ant so it reads as a threat at a glance

var js: JobsSystem
var burrow := Vector2i.ZERO
var goal := Vector2i.ZERO
var cell := Vector2i.ZERO
var state := S.HIDDEN
var hp := MAX_HP
var loot := 0
var facing := -1.0
var biters := 0               ## guards currently biting
var _path: Array[Vector2i] = []
var _gait := 0.0
var _t := 0.0
var _anim := 0.0              ## emerge / sink progress
var _flash := 0.0
var _steal_t := 0.0
var _free_t := 0.0
var _shove_t := 0.0
var _moving := false
var wading := false           ## held up at the edge of deep water

func setup(sys: JobsSystem, burrow_cell: Vector2i, goal_cell: Vector2i) -> void:
	js = sys
	burrow = burrow_cell
	goal = goal_cell
	cell = burrow
	scale = Vector2.ONE * DRAW_SCALE
	position = _floor_pos(burrow)
	visible = false
	js.raiders.append(self)

func emerge() -> void:
	if state != S.HIDDEN:
		return
	state = S.EMERGE
	_anim = 0.0
	visible = true
	Game.emit_event("raider_spotted", {"cell": burrow})

func is_threat() -> bool:
	return state == S.EMERGE or state == S.ADVANCE or state == S.FIGHT or state == S.STEAL

func visible_in_world() -> bool:
	return visible and state != S.HIDDEN and state != S.GONE

func hp_frac() -> float:
	return clampf(hp / MAX_HP, 0.0, 1.0)

func describe() -> String:
	match state:
		S.EMERGE, S.ADVANCE:
			return "Raider beetle: waiting for the flood to drop" if wading else "Raider beetle: heading for the sugar store"
		S.FIGHT:
			return "Raider beetle: fighting %d guard%s" % [biters, "" if biters == 1 else "s"]
		S.STEAL:
			return "Raider beetle: stealing sugar (%d taken)" % loot
		S.ROUTED:
			return "Raider beetle: routed, fleeing home"
		S.LEAVE:
			return "Raider beetle: escaping with %d sugar" % loot
	return "Raider beetle"

static func _floor_pos(c: Vector2i) -> Vector2:
	return WorldData.cell_to_pos(c) + Vector2(0, Tiles.TILE_SIZE * 0.5 - 4.5 * DRAW_SCALE)

func _physics_process(dt: float) -> void:
	_t += dt
	_flash = maxf(0.0, _flash - dt * 4.0)
	match state:
		S.EMERGE:
			_anim += dt / 0.9
			if _anim >= 1.0:
				_anim = 1.0
				_set_course(goal)
				state = S.ADVANCE
		S.ADVANCE:
			if _count_biters() > 0:
				state = S.FIGHT
				_moving = false
				js.toast.emit("Guards caught the raider!", 2)
			elif _move(dt, SPEED):
				state = S.STEAL
				_steal_t = 0.4
		S.FIGHT:
			_fight(dt)
		S.STEAL:
			if _count_biters() > 0:
				state = S.FIGHT
			else:
				_steal(dt)
		S.ROUTED, S.LEAVE:
			if _move(dt, SPEED * (1.9 if state == S.ROUTED else 1.2)):
				_anim -= dt / 0.7
				if _anim <= 0.0:
					var was := state
					state = S.GONE
					visible = false
					js.raiders.erase(self)
					if was == S.ROUTED:
						routed.emit()
					else:
						escaped.emit()
	queue_redraw()

func _count_biters() -> int:
	biters = 0
	for a in js.ants:
		if a.job == JobsDef.GUARD and a.position.distance_to(position) <= REACH + 2.0:
			biters += 1
	return biters

func _fight(dt: float) -> void:
	var n := _count_biters()
	if n == 0:
		_free_t += dt
		if _free_t > 0.5:
			_free_t = 0.0
			_set_course(goal)
			state = S.ADVANCE
		return
	_free_t = 0.0
	var dmg := 0.0
	for a in js.ants:
		if a.job == JobsDef.GUARD and a.position.distance_to(position) <= REACH + 2.0:
			dmg += GUARD_DPS * float(a.stats.get("fight", 1.0))
	hp -= dmg * dt
	_flash = maxf(_flash, 0.35 + 0.25 * sin(_t * 18.0))
	# it thrashes: face whichever guard bit last, and rock back and forth
	_shove_t -= dt
	if _shove_t <= 0.0:
		_shove_t = 1.2
		js.floater.emit("clack!", position + Vector2(0, -10), Color("ffe08a"), self)
	if hp <= 0.0:
		hp = 0.0
		_rout()

func _rout() -> void:
	state = S.ROUTED
	_flash = 1.0
	if loot > 0:
		for i in loot:
			Game.pickups.add(cell, "sugar", 1)
		js.floater.emit("dropped %d sugar" % loot, position + Vector2(0, -12), Color("fff4d0"), null)
		loot = 0
	js.toast.emit("Raider routed! It drops what it stole.", 2)
	Game.emit_event("raider_routed", {"cell": cell})
	_set_course(burrow)

func _steal(dt: float) -> void:
	_steal_t -= dt
	if _steal_t > 0.0:
		return
	_steal_t = STEAL_EVERY
	if Game.get_res("sugar") <= 0 or loot >= MAX_LOOT:
		state = S.LEAVE
		js.toast.emit("The raider got away with %d sugar." % loot, 1)
		_set_course(burrow)
		return
	Game.add_res("sugar", -1)
	loot += 1
	js.floater.emit("-1 sugar", position + Vector2(0, -12), Color("ff8a6b"), null)

func _set_course(to: Vector2i) -> void:
	_path = js.nav.find_path(cell, to)
	if not _path.is_empty() and _path[0] == cell:
		_path.remove_at(0)
	_moving = true

## Advance along the path; returns true on arrival.
func _move(dt: float, spd: float) -> bool:
	if _path.is_empty():
		_moving = false
		return true
	# beetles hate deep water: it waits at the edge of a flood (unless it is running for home)
	if state == S.ADVANCE and js.water_at(_path[0]) >= 0.6:
		wading = true
		return false
	wading = false
	var tp := _floor_pos(_path[0])
	var to := tp - position
	var step := spd * dt
	_gait += step * 0.55
	if absf(to.x) > 0.5:
		facing = signf(to.x)
	if to.length() <= step:
		position = tp
		cell = _path[0]
		_path.remove_at(0)
	else:
		position += to.normalized() * step
	return false

# ---------------------------------------------------------------- drawing

func _draw() -> void:
	if state == S.HIDDEN or state == S.GONE:
		return
	var rise := clampf(_anim, 0.0, 1.0) if (state == S.EMERGE or ((state == S.ROUTED or state == S.LEAVE) and _path.is_empty())) else 1.0
	if rise < 1.0:
		# dirt spray at the burrow mouth while it climbs out / digs back in
		for i in 6:
			var a := _t * 7.0 + i * 1.05
			draw_circle(Vector2(cos(a) * 7.0, 3.0 - absf(sin(a * 1.3)) * 6.0), 1.2, Color("7a5434"))
	var sink := (1.0 - rise) * 9.0
	var rock := 0.0
	if state == S.FIGHT:
		rock = sin(_t * 16.0) * 0.12
	draw_set_transform(Vector2(0, sink), rock, Vector2(facing, 1.0))
	var leg := Color("15100e")
	var walking := _moving and state != S.FIGHT
	# legs: three pairs, alternating tripod swing
	for i in 3:
		var hx := -4.0 + i * 4.0
		var sw := sin(_gait + i * PI) * 2.2 if walking else sin(_t * 20.0 + i) * 0.8 * (1.0 if state == S.FIGHT else 0.0)
		draw_polyline(PackedVector2Array([Vector2(hx, 0.5), Vector2(hx + sw - 2.5, 3.0), Vector2(hx + sw * 1.4 - 3.5, 4.5)]), leg, 1.1)
		draw_polyline(PackedVector2Array([Vector2(hx, 0.0), Vector2(hx - sw + 2.0, 2.6), Vector2(hx - sw * 1.4 + 3.2, 4.5)]), leg.lightened(0.08), 1.0)
	var shell := Color("35505f")
	var hi := Color("8fc4d8")
	var fl := _flash
	shell = shell.lerp(Color("fff2d8"), fl * 0.7)
	# elytra (big domed back) with a seam and a sheen stripe
	draw_set_transform(Vector2(-1.5, -3.0 + sink), rock, Vector2(facing * 1.0, 0.68))
	draw_circle(Vector2.ZERO, 8.2, Color("0e1216"))
	draw_circle(Vector2(0, -0.4), 7.4, shell)
	draw_set_transform(Vector2(-1.5, -3.0 + sink), rock, Vector2(facing, 1.0))
	draw_line(Vector2(-7.0, -1.2), Vector2(4.6, -1.4), Color(0, 0, 0, 0.55), 0.8)
	draw_arc(Vector2(0, 1.5), 6.2, PI * 1.15, PI * 1.6, 10, Color(hi, 0.75 - fl * 0.4), 1.3)
	draw_arc(Vector2(0.5, 2.0), 5.0, PI * 1.2, PI * 1.45, 8, Color(0.85, 0.95, 1.0, 0.45), 0.8)
	# pronotum + head + sickle jaws
	draw_set_transform(Vector2(0, sink), rock, Vector2(facing, 1.0))
	draw_circle(Vector2(6.6, -2.4), 3.4, Color("0e1216"))
	draw_circle(Vector2(6.6, -2.7), 2.9, shell.lightened(0.06))
	draw_circle(Vector2(9.6, -1.6), 2.0, Color("12171b"))
	var bite := 0.0
	if state == S.FIGHT or state == S.STEAL:
		bite = absf(sin(_t * 11.0)) * 0.6
	var jaw := Color("3a2418")
	draw_polyline(PackedVector2Array([Vector2(10.8, -2.6), Vector2(13.2, -3.4 - bite), Vector2(14.4, -1.6 - bite)]), jaw, 1.2)
	draw_polyline(PackedVector2Array([Vector2(10.8, -0.6), Vector2(13.2, 0.4 + bite), Vector2(14.4, -1.0 + bite * 0.5)]), jaw, 1.2)
	# clubbed antennae
	var aw := sin(_t * 6.0) * 0.6
	draw_polyline(PackedVector2Array([Vector2(10.0, -3.2), Vector2(11.6, -6.0 + aw), Vector2(13.4, -6.8 + aw)]), leg, 0.8)
	draw_circle(Vector2(13.6, -6.8 + aw), 1.0, leg)
	# eye glint
	draw_circle(Vector2(10.3, -2.4), 0.55, Color(1, 0.75, 0.4, 0.9))
	if loot > 0:
		draw_circle(Vector2(15.0, -1.2), 1.7, Color("f4efd8"))
	draw_set_transform(Vector2.ZERO)
