extends SceneTree
## A lake the colony passed long ago pours out when its wall is opened, far above the rows where water moves.
##   godot --headless --path . -s res://scripts/fluids/tests/frozen_lake_check.gd
## Bare FluidSim: two still lakes beside a bore, the live band at its bottom, and a tunnel dug to the upper lake.
## The lake nobody opened has to stay asleep (it costs nothing). Ends with "FROZEN PASS" or "FROZEN FAIL".

const OPENED := Rect2i(3, 10, 5, 3)
const SHUT := Rect2i(3, 16, 5, 3)
const BORE := Rect2i(12, 5, 2, 51)

var wd: WorldData
var sim: FluidSim
var ok := true

func _initialize() -> void:
	wd = WorldData.new(20, 60, 2)
	wd.tiles.fill(Tiles.ROCK)
	for r: Rect2i in [OPENED, SHUT, BORE]:
		for c in _cells(r):
			wd.tiles[wd.idx(c)] = Tiles.AIR
	sim = FluidSim.new()
	sim.setup(wd)
	for r: Rect2i in [OPENED, SHUT]:
		for c in _cells(r):
			sim.add_water(c, 1.0)
	_play(5.0)
	sim.keep_top = 4
	sim.set_band(Vector2i(40, 58))
	_play(2.0)
	var full := _water(OPENED)
	var other := _water(SHUT)
	_check("both lakes stand still behind their walls", _awake(OPENED) + _awake(SHUT) == 0)
	for x in range(11, 7, -1):
		wd.set_tile(Vector2i(x, 12), Tiles.AIR)
	var most_awake := 0
	for i in 100:
		_play(0.1)
		most_awake = maxi(most_awake, _awake(SHUT))
	_check("the opened lake runs out: %.1f of %.1f left" % [_water(OPENED), full], _water(OPENED) < full * 0.2)
	_check("its water is at the bottom of the bore: %.1f" % _water(BORE), _water(BORE) > full * 0.8)
	_check("the other lake is as it was, no cell of it at work", is_equal_approx(_water(SHUT), other) and most_awake == 0)
	print("FROZEN ", "PASS" if ok else "FAIL")
	sim.free()
	quit(0 if ok else 1)

func _play(secs: float) -> void:
	for i in int(secs * 60.0):
		sim.step(1.0 / 60.0)

func _cells(r: Rect2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			out.append(Vector2i(x, y))
	return out

func _water(r: Rect2i) -> float:
	var s := 0.0
	for c in _cells(r):
		s += sim.water_at(c)
	return s

## Cells of r the next step works on.
func _awake(r: Rect2i) -> int:
	var n := 0
	for c in _cells(r):
		n += int(sim._next.has(wd.idx(c)))
	return n

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good
