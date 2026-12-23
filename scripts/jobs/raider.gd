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
var flooded_out := false      ## gave up because the flood blocked its way
var _wade_t := 0.0
var _slots := {}              ## guard Ant -> offset cell it attacks from
var _knock := Vector2.ZERO    ## drawn offset after a knock-back (decays to 0)
var _sparks: Array = []       ## {p (world), t}
var _spark_cd := {}           ## guard Ant -> seconds to its next spark
var wade_give_up := 5.0       ## seconds held up by deep water before it turns back
## Where deep water stops the beetle (its own low tunnel). Empty = anywhere. Outside it the heavy
## beetle wades on through, slowed: a flooded hall does not send it home, only a flooded burrow.
var fear_zone := Rect2i()
## When true deep water only slows it, it never turns back (a scenario turns this off when a torrent
## is let into its tunnel).
var swims := false
## Sides a guard can attack from: either flank on the floor, then from the roof above it.
const SLOTS: Array[Vector2i] = [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, -1), Vector2i(1, -1),
	Vector2i(-2, 0), Vector2i(2, 0)]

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

## What the beetle is doing, in a few words. The ONE source for the banner, the inspector and the
## toasts, so they can never contradict each other.
func status_line() -> String:
	match state:
		S.EMERGE:
			return "climbing out of its burrow"
		S.ADVANCE:
			return "stuck at the water's edge" if wading else "heading for the sugar store"
		S.FIGHT:
			if biters >= 2:
				return "%d guards are shoving it back" % biters
			return "dragging a lone guard toward the store"
		S.STEAL:
			return "stealing sugar (%d taken)" % loot
		S.ROUTED:
			return "routed, fleeing home"
		S.LEAVE when flooded_out:
			return "its tunnel flooded: turning back"
		S.LEAVE:
			return "escaping with %d sugar" % loot
	return "gone"

func describe() -> String:
	return "Raider beetle: " + status_line()

static func _floor_pos(c: Vector2i) -> Vector2:
	return WorldData.cell_to_pos(c) + Vector2(0, Tiles.TILE_SIZE * 0.5 - 4.5 * DRAW_SCALE)

func _physics_process(dt: float) -> void:
	_t += dt
	_flash = maxf(0.0, _flash - dt * 4.0)
	_knock = _knock.move_toward(Vector2.ZERO, dt * 40.0)
	for sp in _sparks:
		sp.t += dt
	_sparks = _sparks.filter(func(sp): return sp.t < 0.3)
	match state:
		S.EMERGE:
			_anim += dt / 0.9
			if _anim >= 1.0:
				_anim = 1.0
				state = S.ADVANCE
				_set_course(goal)
		S.ADVANCE:
			if _count_biters() > 0:
				state = S.FIGHT
				_moving = false
				if biters >= 2:
					js.toast.emit("%d guards caught the raider!" % biters, 2)
				else:
					js.toast.emit("A lone guard caught the raider: it can't hold it alone!", 1)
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

## The cell a guard should stand on to bite: its own side of the beetle (closest free one).
func attack_cell(a: Ant) -> Vector2i:
	var used := {}
	for o in _slots.keys():
		if not is_instance_valid(o) or not js.ants.has(o) or js.brains[o].foe != self:
			_slots.erase(o)
		elif o != a:
			used[_slots[o]] = true
	var off: Vector2i = _slots.get(a, Vector2i(99, 99))
	if off == Vector2i(99, 99) or not js.nav.is_walkable(cell + off):
		var best := Vector2i(99, 99)
		var bd := INF
		for i in SLOTS.size():
			var o: Vector2i = SLOTS[i]
			if used.has(o) or not js.nav.is_walkable(cell + o):
				continue
			var d := Vector2(cell + o - a.cell).length() + i * 0.6
			if d < bd:
				bd = d
				best = o
		if best == Vector2i(99, 99):
			return js.nearest_walkable(cell, 2)
		off = best
		_slots[a] = off
	return cell + off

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
			state = S.ADVANCE
			_set_course(goal)
		return
	_free_t = 0.0
	var dmg := 0.0
	for a in js.ants:
		if a.job == JobsDef.GUARD and a.position.distance_to(position) <= REACH + 2.0:
			dmg += GUARD_DPS * float(a.stats.get("fight", 1.0))
			# a spark where each guard's jaws land
			var cd: float = _spark_cd.get(a, randf() * 0.3) - dt
			if cd <= 0.0:
				cd = randf_range(0.28, 0.45)
				_sparks.append({"p": position.lerp(a.position, 0.55) + Vector2(randf_range(-2, 2), randf_range(-3, 1)), "t": 0.0})
				_flash = maxf(_flash, 0.6)
			_spark_cd[a] = cd
	hp -= dmg * dt
	_shove_t -= dt
	if n >= 2:
		# surrounded: every second the guards heave it one cell back toward its burrow
		if _shove_t <= 0.0:
			_shove_t = 1.0
			var back := js.nav.find_path(cell, burrow)
			if back.size() >= 2:
				var old := position
				cell = back[1]
				position = _floor_pos(cell)
				_knock = old - position
				js.floater.emit("shoved back!", position + Vector2(0, -14), Color("ffd27a"), null)
				_path.clear()
	else:
		# one guard can't hold it: the beetle drags it along toward the store, and steals there
		_shove_t = maxf(_shove_t, 0.3)
		if _path.is_empty() and cell != goal:
			_set_course(goal)
		if state == S.FIGHT and (cell == goal or _move(dt, SPEED * 0.3)):
			_steal(dt)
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

func _give_up() -> void:
	wading = false
	flooded_out = true
	state = S.LEAVE
	js.toast.emit("The flood turned the raider back!", 2)
	Game.emit_event("raider_flooded_out", {"cell": cell})
	_set_course(burrow)

func _set_course(to: Vector2i) -> void:
	_path = js.nav.find_path(cell, to)
	if not _path.is_empty() and _path[0] == cell:
		_path.remove_at(0)
	_moving = true
	if _path.is_empty() and to == goal and cell != goal:
		# no way in (e.g. the nest mouth is sealed): it sniffs around and goes home
		state = S.LEAVE
		js.toast.emit("The raider found no way in and turned back.", 2)
		_set_course(burrow)

## Advance along the path; returns true on arrival.
func _move(dt: float, spd: float) -> bool:
	if _path.is_empty():
		_moving = false
		return true
	# walled or sealed since it set out (or the wall came down right on it): look for another way
	if js.world.is_solid(_path[0]) or (is_threat() and js.world.is_solid(cell)):
		_set_course(goal if is_threat() else burrow)
		return false
	# beetles hate deep water: it waits at the edge of a flood (unless it is running for home), and
	# if the water doesn't drop it gives up and goes home: flooding its tunnel is a defence too
	var deep := js.water_at(_path[0]) >= 0.6 or js.water_at(cell) >= 0.75
	if deep and (swims or (fear_zone.size != Vector2i.ZERO and not (fear_zone.has_point(cell) or fear_zone.has_point(_path[0])))):
		deep = false
		spd *= 0.45   # wading through a flooded hall: slow, but on it comes
	if (state == S.ADVANCE or state == S.FIGHT) and deep:
		wading = true
		_wade_t += dt
		if _wade_t >= wade_give_up:
			_give_up()
		return false
	wading = false
	_wade_t = maxf(0.0, _wade_t - dt * 0.5)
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
	var ko := _knock / DRAW_SCALE
	draw_set_transform(Vector2(0, sink) + ko, rock, Vector2(facing, 1.0))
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
	draw_set_transform(Vector2(-1.5, -3.0 + sink) + ko, rock, Vector2(facing * 1.0, 0.68))
	draw_circle(Vector2.ZERO, 8.2, Color("0e1216"))
	draw_circle(Vector2(0, -0.4), 7.4, shell)
	draw_set_transform(Vector2(-1.5, -3.0 + sink) + ko, rock, Vector2(facing, 1.0))
	draw_line(Vector2(-7.0, -1.2), Vector2(4.6, -1.4), Color(0, 0, 0, 0.55), 0.8)
	draw_arc(Vector2(0, 1.5), 6.2, PI * 1.15, PI * 1.6, 10, Color(hi, 0.75 - fl * 0.4), 1.3)
	draw_arc(Vector2(0.5, 2.0), 5.0, PI * 1.2, PI * 1.45, 8, Color(0.85, 0.95, 1.0, 0.45), 0.8)
	# pronotum + head + sickle jaws
	draw_set_transform(Vector2(0, sink) + ko, rock, Vector2(facing, 1.0))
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
	# bite sparks: short white-gold star bursts where guards' jaws land
	for sp in _sparks:
		var k: float = sp.t / 0.3
		var c: Vector2 = (sp.p - position) / DRAW_SCALE
		var r := 1.5 + k * 4.0
		var col := Color(1.0, 0.95, 0.7, 1.0 - k)
		for i in 4:
			var d := Vector2.from_angle(i * PI * 0.5 + 0.4)
			draw_line(c + d * r * 0.4, c + d * r, col, 0.9)
		draw_circle(c, 1.2 * (1.0 - k), col)
	# a dust puff behind it when it is shoved back
	if _knock.length() > 0.5:
		var kk := _knock.length() / Tiles.TILE_SIZE
		for i in 4:
			draw_circle(Vector2(-6.0 - i * 2.5, 3.0 - i * 0.8) * Vector2(-signf(_knock.x) if _knock.x != 0 else 1.0, 1.0), 1.8 + i * 0.4, Color(0.55, 0.42, 0.3, 0.5 * kk))
