class_name FluidDeepFlood
extends Node
## The colony's answer to a flooded dig: a SUMP. Beside the low point of the water standing at the
## dig front, the diggers cut a small pocket one tile lower than the bore floor, tile by tile, and
## its floor becomes a soak pit (FluidSim.add_pit) into the porous deep rock. The water visibly runs
## sideways into the pocket and whirls down the pit; the flood is an event the player can end with
## one tap (or the colony ends by itself if the player leaves it), never a permanent state.
##
## The owner calls dig_sump(cell) (a tap on the flood chip) or lets auto_after seconds of a
## standing "dig flooded" pass (tick_flooded). Pure world/sim work: no UI of its own beyond the
## dig itself (DigFx reacts to tile_dug) and the pit art (FluidWaterView draws pits).

const DIG_EVERY := 0.55     ## seconds per tile of the sump pocket
const PIT_RATE := 1.6       ## mass per sim-second the pit drinks
const AUTO_AFTER := 12.0    ## seconds a dig front stands flooded before the colony cuts a sump itself

var world: WorldData
var sim: FluidSim
## Extra veto for cells the colony may not open (sealed caves / pockets): (Vector2i) -> bool.
var blocked := Callable()
## Tiles that hold up what the player built: never cut either. (Vector2i) -> bool.
var needed := Callable()
## (text) -> void: tells the player what the colony is doing (one line).
var say := Callable()

var _queue: Array[Vector2i] = []   ## pocket tiles still to cut, in order
var _pit := Vector2i(-1, -1)       ## the pocket's floor: becomes the pit once the pocket is open
var _t := 0.0
var _flooded_t := 0.0

func setup(wd: WorldData, s: FluidSim) -> void:
	world = wd
	sim = s

## A sump is being cut right now.
func busy() -> bool:
	return not _queue.is_empty() or _pit.x >= 0

## A working pit (or one being cut) within r tiles of c: the flood there is being dealt with.
func draining_near(c: Vector2i, r: int) -> bool:
	if busy() and absi(_pit.x - c.x) <= r and absi(_pit.y - c.y) <= r + 2:
		return true
	for i in sim.pits:
		var p := Vector2i(i % world.width, i / world.width)
		if absi(p.x - c.x) <= r and absi(p.y - c.y) <= r + 2 and float(sim.pit_flow.get(i, 0.0)) > 0.05:
			return true
	return false

## Feed every half second: whether the dig front at `front` is flooded now. After AUTO_AFTER
## seconds of standing water the colony cuts a sump on its own.
func tick_flooded(flooded: bool, front: Vector2i, dt: float) -> void:
	if not flooded or busy():
		_flooded_t = 0.0
		return
	_flooded_t += dt
	if _flooded_t >= AUTO_AFTER:
		_flooded_t = 0.0
		if dig_sump(front) and say.is_valid():
			MsgLine.clear("Water stops the dig")
			say.call("Diggers cut a sump beside the flooded bore")

## Plan and start a sump for the water standing around `near`. False if none is needed or possible.
func dig_sump(near: Vector2i) -> bool:
	if busy():
		return true
	var low := _low_point(near)
	if low.x < 0:
		return false
	for i in sim.pits:   # a pit already sits at this low point
		var p := Vector2i(i % world.width, i / world.width)
		if absi(p.x - low.x) <= 3 and absi(p.y - low.y) <= 3:
			return false
	var plan := _plan(low)
	_queue.assign(plan[0])
	_pit = plan[1]
	_t = 0.0
	if _queue.is_empty():
		_open_pit()
	return true

func _process(delta: float) -> void:
	if _queue.is_empty():
		return
	_t -= delta
	if _t > 0.0:
		return
	_t = DIG_EVERY
	var c: Vector2i = _queue.pop_front()
	if world.is_solid(c) and not (needed.is_valid() and needed.call(c)):   # (something may have been built since the plan)
		world.apply_dig(c, 1.0e6, 99)
	if _queue.is_empty():
		_open_pit()

func _open_pit() -> void:
	if _pit.x >= 0 and world.is_open(_pit):
		sim.add_pit(_pit, PIT_RATE)
	_pit = Vector2i(-1, -1)

## Lowest wet cell of the water body around `near` (the cell nearest `near` on that row), or (-1,-1).
func _low_point(near: Vector2i) -> Vector2i:
	var start := Vector2i(-1, -1)
	for r in 3:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := near + Vector2i(dx, dy)
				if start.x < 0 and world.is_open(c) and sim.water_at(c) >= 0.2:
					start = c
	if start.x < 0:
		return start
	var seen := {start: true}
	var q: Array[Vector2i] = [start]
	var best := start
	var i := 0
	while i < q.size() and q.size() < 600:
		var c := q[i]
		i += 1
		if c.y > best.y or (c.y == best.y and absi(c.x - near.x) < absi(best.x - near.x)):
			best = c
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if not seen.has(n) and world.is_open(n) and sim.water_at(n) >= 0.2:
				seen[n] = true
				q.append(n)
	return best

## [pocket tiles in dig order, pit cell]: a two-to-three tile pocket stepping down beside the low
## point (water runs sideways into it and drops to the pit), else straight down, else a pit
## right in the bore floor.
func _plan(low: Vector2i) -> Array:
	var sides := [1, -1]
	# prefer the side with more diggable earth
	if _ok(low + Vector2i(-1, 0)) and not _ok(low + Vector2i(1, 0)):
		sides = [-1, 1]
	for s: int in sides:
		var a := low + Vector2i(s, 0)
		var b := low + Vector2i(s, 1)
		if _ok(a) and _ok(b) and world.is_solid(b + Vector2i(0, 1)):
			var cells: Array[Vector2i] = [a, b]
			var c := b + Vector2i(s, 0)
			if _ok(c) and world.is_solid(c + Vector2i(0, 1)):
				cells.append(c)
			return [cells, b]
	var d1 := low + Vector2i(0, 1)
	var d2 := low + Vector2i(0, 2)
	if _ok(d1) and _ok(d2):
		return [[d1, d2], d2]
	return [[], low]

## The colony may cut this tile for a sump: solid, diggable with the current jaws, not sealed away.
func _ok(c: Vector2i) -> bool:
	if not world.in_bounds(c) or c.x <= 1 or c.x >= world.width - 2:
		return false
	var t := world.get_tile(c)
	if t == Tiles.AIR or t == Tiles.BEDROCK or t == Tiles.BUILT_WALL:
		return false
	if not world.can_dig(c, Game.dig_tier):
		return false
	return not (blocked.is_valid() and blocked.call(c)) and not (needed.is_valid() and needed.call(c))
