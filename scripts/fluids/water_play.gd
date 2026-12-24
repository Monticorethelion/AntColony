class_name FluidWaterPlay
extends Node2D
## Water the player plays WITH in the main game (scenes/main.tscn), not only against:
##  - CISTERNS. The Water row's Cistern tool (FluidTools in cistern mode) builds a grate whose tank
##    keeps what it catches (FluidSim.keep_tanks). One can hang across a shaft with its tank cut into
##    the side wall, so the rain falling down the nest shaft is caught before it reaches the brood or
##    the dig front. A fungus garden in every tank drinks the water and pays sugar (and now and then
##    fungus): a storm with the mouth open over a cistern is income, until the tank is full - then the
##    rest pours on down and it is time to seal. Sealing everything is safe but earns nothing.
##  - LAKES BEHIND THE ROCK. Flooded caves (SliceWorld.lakes, the deep world's aquifers) are water you
##    can tap. The first tap on a wall with a lake behind it is held (this node sees touches before the
##    player's DigStrike and swallows that one) and a card says how much will pour in and how much the
##    cisterns can take; a second tap breaks in. Damp, dripping rock warns a few tiles ahead, and a held
##    finger stops drilling next to it. The colony's diggers never open a lake (lake_wall()), nor does
##    a PERFECT bite's carried force (main adds lake_wall to DigStrike.sealed). A Mark on such a wall is
##    held in the same way (hold_mark()).
##  - One line afterwards says what the cisterns caught (storm_caught(), and after a breach).
## Drawn in the world (tanks, gardens, seeping walls) plus one screen-space card for the breach.

const DRINK := 0.35          ## water per second a garden drinks from its cistern
const PER_SUGAR := 6.0       ## water a garden turns into one sugar
const FUNGUS_EVERY := 4      ## every Nth harvest of a garden also yields a fungus
const CONFIRM_T := 5.0       ## seconds a held breach waits for the confirming tap
const MIN_SPILL := 4.0       ## lakes that would spill less than this are not worth a warning
const SCAN_R := 4            ## tiles around the dig front checked for damp lake walls

var world: WorldData
var sim: FluidSim
var tools: FluidTools
var weather: FluidWeather
var mouth_sealed := Callable()       ## () -> bool: the nest mouth is sealed
var strike: DigStrike                ## the player's jaws (added to the tree BEFORE this node, so our _input runs first)
var lake_src: Array[Vector2i] = []   ## cells that started full of water (a live reference, it grows)
var front := Callable()              ## () -> Vector2i: the dig front (damp-rock warning)
var floater := Callable()            ## (text, world pos, colour) -> void
var on_breach := Callable()          ## (cell) -> void: shake / sound when a lake is broken into
var top_y := 112.0                   ## screen band the card stays inside
var bottom_y := 1000.0

var _lake := {}                      ## idx -> true for every lake cell seen so far
var _lake_n := 0
var _acc := {}                       ## drain idx -> water drunk toward the next harvest
var _harvests := {}                  ## drain idx -> harvests so far
var _grow := {}                      ## drain idx -> 0..1 garden growth (visual)
var _sip := {}                       ## drain idx -> 0..1 recent drinking (visual)
var _t := 0.0
var _armed := Vector2i(-1, -1)       ## a held breach waiting for the second tap
var _armed_t := -1.0
var _armed_spill := 0.0
var _armed_dir := Vector2i.ZERO
var _confirmed := {}                 ## idx -> lake walls the player chose to break: true by a bite, false by a mark (good while that mark stands)
var _yes := Vector2i(-1, -1)         ## the wall this touch's mark said yes to
var _damp: Array[Vector2i] = []      ## lake walls near the dig front (drip warning)
var _damp_t := 0.0
var _told := {}                      ## lake cell idx -> already said "damp rock"
var _breach_t := -1.0                ## seconds since a breach (report after a while)
var _breach_d0 := 0.0
var _storm_d0 := -1.0
var _eat := -1                       ## touch index whose drags / release we swallow (a held breach tap)
var _asked := false                  ## this touch has put the question about a lake already, or answered it
var _hold_off := false               ## we switched the strike's hold-to-drill off next to a lake
var _full_said := false
var _ui: CanvasLayer
var _card: Control

func setup(wd: WorldData, s: FluidSim, ft: FluidTools, lakes: Array[Vector2i]) -> void:
	world = wd
	sim = s
	tools = ft
	lake_src = lakes
	_ui = CanvasLayer.new()
	_ui.layer = 11
	add_child(_ui)
	_card = Control.new()
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_card.draw.connect(_draw_card)
	_ui.add_child(_card)
	_sync_lakes()

# ------------------------------------------------------------------ queries

## Cisterns built so far.
func count() -> int:
	return sim.drains.size()

## Water the cisterns hold / can still take.
func held() -> float:
	return sim.tank_total()

func room() -> float:
	return sim.drain_room()

## A cistern with room is working: rain through the open mouth is welcome (it may not reach it all).
func catching() -> bool:
	return count() > 0 and room() > 3.0

## "34/80" over all cisterns.
func fill_text() -> String:
	return "%d/%d" % [roundi(held()), roundi(sim.tank_cap * count())]

## A solid tile with lake water right behind it: the open neighbour holding it, else (-1, -1).
func lake_side(c: Vector2i) -> Vector2i:
	if not world.in_bounds(c) or not world.is_solid(c):
		return Vector2i(-1, -1)
	for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
		var n: Vector2i = c + d
		if world.in_bounds(n) and _lake.has(world.idx(n)) and world.is_open(n) and world.water[world.idx(n)] >= 0.25:
			return n
	return Vector2i(-1, -1)

## For the colony's own diggers (planner / sump cutters): never open a lake by themselves.
func lake_wall(c: Vector2i) -> bool:
	return lake_side(c).x >= 0

## Is c in a lake with rock all round? No cell the water there could run to is in `reach`, where ants can walk.
func shut_lake(c: Vector2i, reach: Dictionary) -> bool:
	var wet := false
	for p: Vector2i in sim.joined([c], Rect2i(c - Vector2i(20, 20), Vector2i(41, 41))):
		if reach.has(p):
			return false
		wet = wet or _lake.has(world.idx(p))
	return wet

## The open cell in the nest shaft (under the mouth) best for a rain cistern, or (-1, -1).
func rain_spot(shaft_x: int, from_y: int, to_y: int) -> Vector2i:
	for y in range(from_y, to_y):
		for x in [shaft_x, shaft_x + 1]:
			var c := Vector2i(x, y)
			if tools.shaft_side(c) != Vector2i.ZERO and not sim.is_drain(c):
				return c
	return Vector2i(-1, -1)

# ------------------------------------------------------------------ the held breach

## A tap the player's jaws would take on a lake wall: the first one is swallowed (the card asks for a
## second); the confirming tap goes on to DigStrike and breaks in.
func _input(e: InputEvent) -> void:
	if strike == null:
		return
	if e is InputEventScreenTouch:
		if e.pressed:
			_asked = false
			_yes = Vector2i(-1, -1)
			if _eat >= 0 or Economy.is_staging():
				return
			if (strike.allow.is_valid() and not strike.allow.call()) or (strike.screen_ok.is_valid() and not strike.screen_ok.call(e.position)):
				return
			var c := strike.pick(e.position)
			if c.x >= 0 and veto(c):
				_eat = e.index
				get_viewport().set_input_as_handled()
		elif e.index == _eat:
			_eat = -1
			get_viewport().set_input_as_handled()
	elif e is InputEventScreenDrag and e.index == _eat:
		get_viewport().set_input_as_handled()

## The player has already chosen to break this wall. A yes given with a mark is gone once the mark is taken back.
func _said_yes(c: Vector2i) -> bool:
	return _confirmed.has(world.idx(c)) and (_confirmed[world.idx(c)] or c == _yes or world.has_flag(c, WorldData.FLAG_DESIGNATED))

## Before the player's jaws bite tile c: true holds the bite. The first bite into a wall with a
## lake behind it is held and a card explains; a second tap on it within CONFIRM_T breaks in.
func veto(c: Vector2i) -> bool:
	var n := lake_side(c)
	if n.x < 0 or _said_yes(c):
		return false
	if c == _armed and _armed_t >= 0.0 and _armed_t < CONFIRM_T:
		_disarm()
		_confirmed[world.idx(c)] = true   # the next bites on it go through until it breaks (_tick_confirmed)
		return false
	var spill := _spill(c, n)
	if spill < MIN_SPILL:
		return false
	_armed = c
	_armed_t = 0.0
	_armed_spill = spill
	_armed_dir = n - c
	# the card (_draw_card) says it all: how much pours in, what the cisterns take, tap again
	return true

## A mark on tile c, treated like a bite there: true leaves it unmarked while the card asks, and a second tap
## on it marks it. A stroke over many of the lake's walls asks about the first one only, and never answers itself.
func hold_mark(c: Vector2i) -> bool:
	var n := lake_side(c)
	if n.x < 0 or _said_yes(c):
		return false
	if _asked:
		return _spill(c, n) >= MIN_SPILL
	_confirmed.erase(world.idx(c))
	var held := veto(c)
	if _confirmed.has(world.idx(c)):
		_confirmed[world.idx(c)] = false
		_yes = c
	_asked = held or c == _yes
	return held

func _disarm() -> void:
	_armed = Vector2i(-1, -1)
	_armed_t = -1.0

## Water that would run out of the lake if tile c were opened: the lake's water at or above c's row.
## 0 when the side we bite from is already part of that water (nothing new pours in).
func _spill(c: Vector2i, n: Vector2i) -> float:
	var seen := {}
	var todo: Array[Vector2i] = [n]
	var s := 0.0
	var steps := 0
	while not todo.is_empty() and steps < 4000:
		steps += 1
		var p: Vector2i = todo.pop_back()
		var i := world.idx(p)
		if seen.has(i):
			continue
		seen[i] = true
		var m := world.water[i]
		if p.y <= c.y:
			s += minf(m, 1.0)
		for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
			var q: Vector2i = p + d
			if world.in_bounds(q) and world.is_open(q) and not seen.has(world.idx(q)) and (world.water[world.idx(q)] > 0.03 or q.y < p.y):
				todo.append(q)
	for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
		var q: Vector2i = c + d
		# our side (an open neighbour outside the lake) is already part of that water: nothing new pours in
		if world.is_open(q) and not _lake.has(world.idx(q)) and seen.has(world.idx(q)):
			return 0.0
	return s

# ------------------------------------------------------------------ storms

func storm_started() -> void:
	_storm_d0 = sim.total_drained

## Water the cisterns caught since the storm started (and stop counting).
func storm_caught() -> float:
	if _storm_d0 < 0.0:
		return 0.0
	var v := sim.total_drained - _storm_d0
	_storm_d0 = -1.0
	return v

# ------------------------------------------------------------------ per frame

func _sync_lakes() -> void:
	while _lake_n < lake_src.size():
		var c: Vector2i = lake_src[_lake_n]
		if world.in_bounds(c):
			_lake[world.idx(c)] = true
		_lake_n += 1

func _process(delta: float) -> void:
	_t += delta
	_sync_lakes()
	_tick_gardens(delta)
	# a storm with the mouth open: fine while a cistern has room, an alarm once they are all full
	if weather != null and weather.is_raining() and count() > 0 and not (mouth_sealed.is_valid() and mouth_sealed.call()):
		if room() < 3.0 and not _full_said:
			_full_said = true
			MsgLine.say("Cisterns full! Seal the nest mouth, or the rain floods in", MsgLine.ALARM, 3.5, Color("ff9a7a"), "storm")
	elif weather != null and not weather.is_raining():
		_full_said = false
	for k in _confirmed.keys():   # a wall the player chose to break has opened: the lake pours in
		if world.tiles[k] == Tiles.AIR:
			_confirmed.erase(k)
			_breach_t = 0.0
			_breach_d0 = sim.total_drained
			if on_breach.is_valid():
				on_breach.call(Vector2i(k % world.width, k / world.width))
			MsgLine.say("The lake breaks in!" + (" It runs to your cisterns" if count() > 0 else ""), MsgLine.HIGH, 2.6, Color("8fd0ff"), "storm")
	if _armed_t >= 0.0:
		_armed_t += delta
		if _armed_t >= CONFIRM_T or world.is_open(_armed):
			_disarm()
	_damp_t -= delta
	if _damp_t <= 0.0:
		_damp_t = 0.5
		_scan_damp()
		# a held finger drilling next to a lake stops (each bite there is a tap the card can hold)
		var near := false
		var f: Vector2i = front.call() if front.is_valid() else Vector2i(-1, -1)
		for c in _damp:
			if absi(c.x - f.x) <= 2 and absi(c.y - f.y) <= 2:
				near = true
		if strike != null:
			if near and strike.hold_enabled:
				strike.hold_enabled = false
				_hold_off = true
			elif not near and _hold_off:
				strike.hold_enabled = true
				_hold_off = false
	if _breach_t >= 0.0:
		_breach_t += delta
		if _breach_t > 10.0:
			_breach_t = -1.0
			var got := sim.total_drained - _breach_d0
			if got >= 3.0:
				MsgLine.say("Your cisterns caught %d lake water: the gardens turn it into sugar" % roundi(got), MsgLine.NORMAL, 3.5, Color("8fd0ff"), "sugar")
	queue_redraw()
	_card.queue_redraw()

## Every garden sips its cistern; enough water makes a sugar (a fungus every few harvests).
func _tick_gardens(delta: float) -> void:
	for i in sim.drains:
		var got := sim.take_from_tank(i, DRINK * delta)
		var g: float = _grow.get(i, 0.0)
		_grow[i] = minf(g + delta / 40.0, 1.0) if got > 0.0 else maxf(g - delta / 240.0, 0.0)
		_sip[i] = lerpf(float(_sip.get(i, 0.0)), 1.0 if got > 0.0 else 0.0, minf(delta * 2.0, 1.0))
		if got <= 0.0:
			continue
		var a: float = float(_acc.get(i, 0.0)) + got
		if a >= PER_SUGAR:
			a -= PER_SUGAR
			var h: int = int(_harvests.get(i, 0)) + 1
			_harvests[i] = h
			Game.add_res("sugar", 1)
			var fungus := h % FUNGUS_EVERY == 0
			if fungus:
				Game.add_res("fungus", 1)
			if floater.is_valid():
				var c := Vector2i(i % world.width, i / world.width)
				floater.call("+1 sugar" + (" +1 fungus" if fungus else ""), _tank_rect(c).get_center() + Vector2(0, -8), Color("b8f07a"))
		_acc[i] = a
	for k in _acc.keys():   # cisterns that were removed
		if not sim.drains.has(k):
			_acc.erase(k)
			_grow.erase(k)
			_sip.erase(k)
			_harvests.erase(k)

## Lake walls within a few tiles of the dig front: they drip, and the first time one shows up it is said.
func _scan_damp() -> void:
	_damp.clear()
	var f: Vector2i = front.call() if front.is_valid() else Vector2i(-1, -1)
	if f.x < 0 or _lake.is_empty():
		return
	for dy in range(-SCAN_R, SCAN_R + 1):
		for dx in range(-SCAN_R, SCAN_R + 1):
			var c := f + Vector2i(dx, dy)
			var n := lake_side(c)
			if n.x < 0:
				continue
			_damp.append(c)
			var k := world.idx(n)
			if not _told.has(k) and absi(dx) + absi(dy) <= SCAN_R:
				_told[k] = true
				for dd in range(-8, 9):   # one word per lake, not per wall tile
					_told[k + dd] = true
				MsgLine.say("Damp rock: a lake lies behind it. Cistern first, then bite in" if count() == 0 else "Damp rock: a lake lies behind it", MsgLine.NORMAL, 3.2, Color("8fd0ff"), "storm")

# ------------------------------------------------------------------ drawing

## The tank of the cistern at cell c, in world px (under the floor, or cut into a shaft wall).
func _tank_rect(c: Vector2i) -> Rect2:
	var d: Vector2i = sim.tank_dir.get(world.idx(c), Vector2i(0, 1))
	if d.y == 0:
		return shaft_rects(world, c, d)[1]
	var ts := float(Tiles.TILE_SIZE)
	return Rect2(c.x * ts - ts * 0.8, (c.y + 1) * ts + ts * 0.8, ts * 2.6, ts * 1.9)

## [grate, tank] world rects of a shaft cistern at open cell c whose tank lies in the wall toward `side`.
static func shaft_rects(wd: WorldData, c: Vector2i, side: Vector2i) -> Array:
	var ts := float(Tiles.TILE_SIZE)
	var l := c.x
	var r := c.x
	while wd.is_open(Vector2i(l - 1, c.y)) and c.x - l < 4:
		l -= 1
	while wd.is_open(Vector2i(r + 1, c.y)) and r - c.x < 4:
		r += 1
	var grate := Rect2(l * ts, (c.y + 1) * ts - 4.0, (r - l + 1) * ts, 4.0)
	var wall_x := (r + 1) * ts if side.x > 0 else l * ts
	var tw := ts * 2.4
	var tank := Rect2(wall_x + ts * 0.35 if side.x > 0 else wall_x - ts * 0.35 - tw, c.y * ts - ts * 0.75, tw, ts * 2.5)
	return [grate, tank]

func _draw() -> void:
	if sim == null:
		return
	for i in sim.drains:
		_draw_cistern(Vector2i(i % world.width, i / world.width), i)
	_draw_damp()

func _draw_cistern(c: Vector2i, i: int) -> void:
	var ts := float(Tiles.TILE_SIZE)
	var d: Vector2i = sim.tank_dir.get(i, Vector2i(0, 1))
	var flow: float = sim.drain_flow.get(i, 0.0)
	var strength := clampf(flow / 2.0, 0.0, 1.0)
	var fill := sim.drain_fill(c)
	var tank := _tank_rect(c)
	var grate: Rect2
	var pipe: Rect2
	if d.y == 0:
		var rr := shaft_rects(world, c, d)
		grate = rr[0]
		var px := grate.end.x if d.x > 0 else tank.end.x
		pipe = Rect2(px, grate.position.y - 3.0, absf(tank.position.x - grate.end.x) if d.x > 0 else absf(grate.position.x - tank.end.x), 5.0)
	else:
		grate = Rect2(c.x * ts - 3.0, (c.y + 1) * ts - 3.5, ts + 6.0, 4.5)
		pipe = Rect2(c.x * ts + 3.0, (c.y + 1) * ts, ts - 6.0, tank.position.y - (c.y + 1) * ts)
	# the pipe, with water running through it while the grate swallows
	draw_rect(pipe.grow(1.2), Color("1a1512"))
	draw_rect(pipe, Color("3a3d40"))
	if strength > 0.03:
		for k in 4:
			var ph := fposmod(_t * 3.0 + k * 0.25, 1.0)
			var p := pipe.position + (Vector2(pipe.size.x * ph, pipe.size.y * 0.5) if d.y == 0 else Vector2(pipe.size.x * 0.5, pipe.size.y * ph))
			draw_circle(p, 1.3, Color(0.6, 0.85, 1.0, 0.9 * strength))
	# the tank: a clay-lined cistern in the rock, water level, and the garden on its shelf
	var shell := tank.grow(2.0)
	draw_rect(shell, Color("2a1d14"))
	draw_rect(tank, Color("120e0c"))
	var inner := tank.grow(-1.5)
	var lvl := inner.size.y * 0.72 * fill
	if lvl > 0.3:
		var wr := Rect2(inner.position.x, inner.end.y - lvl, inner.size.x, lvl)
		draw_rect(wr, Color(0.15, 0.42, 0.68, 0.95))
		var wy := wr.position.y + 0.5 + sin(_t * 2.5) * 0.4
		draw_line(Vector2(wr.position.x, wy), Vector2(wr.end.x, wy), Color(0.72, 0.92, 1.0, 0.95), 1.0)
		if strength > 0.03:   # ripples where the inflow lands
			var ix := wr.position.x + 3.0 if (d.y == 0 and d.x > 0) else (wr.end.x - 3.0 if d.y == 0 else wr.get_center().x)
			for k in 2:
				var ph := fposmod(_t * 1.6 + k * 0.5, 1.0)
				draw_arc(Vector2(ix, wy), 1.5 + ph * 5.0, PI, TAU, 10, Color(0.85, 0.95, 1.0, (1.0 - ph) * strength), 1.0)
	# fungus garden: caps along the shelf at the top of the tank, bigger the longer it has been watered
	var g: float = _grow.get(i, 0.0)
	var sip: float = _sip.get(i, 0.0)
	var shelf_y := inner.position.y + inner.size.y * 0.28
	draw_line(Vector2(inner.position.x, shelf_y), Vector2(inner.end.x, shelf_y), Color("5a4330"), 1.6)
	for k in 4:
		var x := inner.position.x + inner.size.x * (0.14 + 0.24 * k)
		var hgt := 1.5 + (3.0 + (k % 2) * 1.5) * g
		var bob := sin(_t * 2.0 + k) * 0.3 * sip
		draw_line(Vector2(x, shelf_y), Vector2(x, shelf_y - hgt), Color(0.85, 0.82, 0.7), 1.0)
		var capc := Color(0.55, 0.85, 0.42).lerp(Color(0.85, 1.0, 0.6), sip * (0.5 + 0.5 * sin(_t * 4.0 + k)))
		if g < 0.05:
			capc = Color(0.45, 0.4, 0.3)
		draw_circle(Vector2(x, shelf_y - hgt + bob), 1.2 + 1.6 * g, capc)
	var full := fill > 0.97
	draw_rect(shell, Color(1.0, 0.55, 0.35, 0.65 + 0.3 * sin(_t * 5.0)) if full else Color("8a6a4a"), false, 1.2)
	# the grate (a tilted catch grate across a shaft, running down into the pipe; or flush with a floor)
	if d.y == 0:
		var hi_x := grate.position.x if d.x > 0 else grate.end.x
		var lo_x := grate.end.x if d.x > 0 else grate.position.x
		var y0 := grate.position.y - 5.0
		var y1 := grate.end.y - 1.0
		draw_colored_polygon(PackedVector2Array([Vector2(hi_x, y0), Vector2(lo_x, y1 - 3.0), Vector2(lo_x, y1), Vector2(hi_x, y0 + 3.0)]), Color("aeb8bf"))
		for k in range(1, 5):
			var f := k / 5.0
			var px := lerpf(hi_x, lo_x, f)
			var py := lerpf(y0, y1 - 3.0, f)
			draw_line(Vector2(px, py + 0.6), Vector2(px, py + 2.4), Color("22272b"), 1.2)
		draw_line(Vector2(hi_x, y0), Vector2(lo_x, y1 - 3.0), Color("e8eef2"), 1.0)
		if strength > 0.03:   # a sheet of water sliding down the grate into the pipe
			for k in 3:
				var ph := fposmod(_t * 1.8 + k * 0.33, 1.0)
				draw_circle(Vector2(lerpf(hi_x, lo_x, ph), lerpf(y0, y1 - 3.0, ph) - 1.0), 1.4, Color(0.7, 0.9, 1.0, 0.9 * strength))
		return
	draw_rect(grate, Color("aeb8bf"))
	var slots := maxi(3, int(grate.size.x / 3.0))
	for k in slots:
		draw_rect(Rect2(grate.position.x + 1.0 + k * (grate.size.x - 2.0) / slots, grate.position.y + 1.0, 1.2, grate.size.y - 1.8), Color("22272b"))
	draw_rect(grate, Color("4a5258"), false, 1.0)

## Lake walls near the front: beads of water seep out of the rock and drip down the face.
func _draw_damp() -> void:
	var ts := float(Tiles.TILE_SIZE)
	for c in _damp:
		var r := Rect2(Vector2(c) * ts, Vector2(ts, ts))
		var armed := c == _armed
		var pulse := 0.5 + 0.5 * sin(_t * (9.0 if armed else 3.0))
		draw_rect(r, Color(0.25, 0.55, 0.9, (0.22 if not armed else 0.35) + 0.15 * pulse))
		for k in 3:
			var ph := fposmod(_t * 0.7 + k * 0.33 + c.x * 0.17, 1.0)
			var x := r.position.x + ts * (0.2 + 0.3 * k)
			draw_circle(Vector2(x, r.position.y + ts * 0.2 + ph * ts * 0.9), 1.0 + 0.4 * (1.0 - ph), Color(0.7, 0.9, 1.0, 0.85 * (1.0 - ph * 0.7)))
		if armed:
			draw_rect(r.grow(1.5), Color(0.6, 0.9, 1.0, 0.7 + 0.3 * pulse), false, 1.6)

## The held-breach card on screen, over the armed wall.
func _draw_card() -> void:
	if _armed.x < 0 or _armed_t < 0.0:
		return
	var sp: Vector2 = get_viewport().get_canvas_transform() * WorldData.cell_to_pos(_armed)
	var r := room()
	var lines: Array = [["WATER BEHIND THE ROCK", 24, Color(0.75, 0.92, 1.0)],
		["~%d water will pour in" % roundi(_armed_spill), 22, Color(1, 1, 1, 0.95)]]
	if count() == 0:
		lines.append(["No cistern: it floods the bore", 22, Color(1.0, 0.75, 0.6)])
	else:
		lines.append(["Cisterns take %d of it" % roundi(minf(r, _armed_spill)), 22, Color(0.75, 1.0, 0.7) if r >= _armed_spill else Color(1.0, 0.85, 0.6)])
	lines.append(["TAP AGAIN TO BREAK IN", 22, Color(1.0, 0.86, 0.4)])
	var w := 0.0
	for l in lines:
		w = maxf(w, EconDraw.text_width(l[0], l[1]))
	var size := Vector2(w + 36.0, 22.0 + 32.0 * lines.size())
	var pos := sp + Vector2(-size.x * 0.5, -size.y - 40.0)
	if pos.y < top_y + 60.0:
		pos.y = sp.y + 40.0
	pos.x = clampf(pos.x, 10.0, _card.size.x - size.x - 10.0)
	pos.y = clampf(pos.y, top_y + 60.0, bottom_y - size.y)
	var k := 0.5 + 0.5 * sin(_t * 6.0)
	EconDraw.panel(_card, Rect2(pos, size), Color(0.04, 0.12, 0.22, 0.94), 16, Color(0.5, 0.85, 1.0, 0.7 + 0.3 * k), 3)
	var y := pos.y + 26.0
	for l in lines:
		EconDraw.text_c(_card, Vector2(pos.x + size.x * 0.5, y), l[0], l[1], l[2])
		y += 32.0
	# the countdown ring for the confirm, and a pointer to the wall
	var tip := Vector2(clampf(sp.x, pos.x + 20.0, pos.x + size.x - 20.0), pos.y + size.y if pos.y < sp.y else pos.y)
	_card.draw_line(tip, sp, Color(0.6, 0.9, 1.0, 0.8), 2.0)
	_card.draw_arc(sp, 22.0, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - _armed_t / CONFIRM_T), 28, Color(1.0, 0.86, 0.4, 0.9), 3.0)
