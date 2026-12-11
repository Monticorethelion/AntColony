extends SceneTree
## Headless checks for FluidSim: mass conservation, U-bend levelling, drains, gutters.
## Run: godot --headless --path . -s res://scripts/fluids/fluid_selftest.gd

func _initialize() -> void:
	var ok := true
	ok = _test_conservation() and ok
	ok = _test_ubend() and ok
	ok = _test_drain() and ok
	ok = _test_gutter() and ok
	ok = _test_dam_break() and ok
	ok = _test_pocket_drains() and ok
	ok = _test_slope_catches() and ok
	print("FLUID SELFTEST ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _box(w: int, h: int) -> WorldData:
	var wd := WorldData.new(w, h, 2)
	for y in h:
		for x in w:
			var solid := x == 0 or y == 0 or x == w - 1 or y == h - 1
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.ROCK if solid else Tiles.AIR
	return wd

func _sim(wd: WorldData) -> FluidSim:
	var s := FluidSim.new()
	s.setup(wd)
	return s

func _test_conservation() -> bool:
	var wd := _box(30, 20)
	var s := _sim(wd)
	for x in range(3, 8):
		for y in range(2, 10):
			s.add_water(Vector2i(x, y), 1.0)
	var before := s.total_mass()
	var t0 := Time.get_ticks_usec()
	for i in 600:
		s.step(1.0 / 60.0)
	var after := s.total_mass()
	print("conservation: before %.4f after %.4f  (%.2f ms/step)" % [before, after, (Time.get_ticks_usec() - t0) / 600000.0])
	# surface should be level: compare top-row masses across the floor
	var row := 18
	var lo := 9.0
	var hi := 0.0
	for x in range(1, 29):
		lo = minf(lo, s.water_at(Vector2i(x, row)))
		hi = maxf(hi, s.water_at(Vector2i(x, row)))
	print("  floor row spread %.3f..%.3f, asleep cells active=%d" % [lo, hi, s._next.size()])
	s.free()
	return absf(before - after) < 0.01

func _test_ubend() -> bool:
	# U tube: two 1-wide arms joined at the bottom
	var wd := WorldData.new(12, 30, 2)
	for i in wd.tiles.size():
		wd.tiles[i] = Tiles.ROCK
	for y in range(2, 27):
		wd.tiles[wd.idx(Vector2i(2, y))] = Tiles.AIR
		wd.tiles[wd.idx(Vector2i(9, y))] = Tiles.AIR
	for x in range(2, 10):
		wd.tiles[wd.idx(Vector2i(x, 27))] = Tiles.AIR
	var s := _sim(wd)
	for y in range(5, 27):
		s.add_water(Vector2i(2, y), 1.0)
	for k in 6:
		for i in 1000:
			s.step(1.0 / 60.0)
		print("  u-bend t=%d: %.2f %.2f" % [k, s.depth_at(Vector2i(2, 27)), s.depth_at(Vector2i(9, 27))])
	var hl := s.depth_at(Vector2i(2, 27))
	var hr := s.depth_at(Vector2i(9, 27))
	print("u-bend: left column %.2f, right column %.2f" % [hl, hr])
	var line := ""
	for y in range(14, 28):
		line += "%d: %.3f %.3f | " % [y, s.water_at(Vector2i(2, y)), s.water_at(Vector2i(9, y))]
	print(line)
	var row := ""
	for x in range(2, 10):
		row += "%.3f " % s.water_at(Vector2i(x, 27))
	print(row)
	s.free()
	return absf(hl - hr) < 2.5

func _test_drain() -> bool:
	var wd := _box(20, 12)
	var s := _sim(wd)
	for x in range(1, 19):
		for y in range(7, 11):
			s.add_water(Vector2i(x, y), 1.0)
	s.add_drain(Vector2i(10, 10), 9.0)
	var before := s.total_mass()
	for i in 600:
		s.step(1.0 / 60.0)
	var after := s.total_mass()
	var fill := s.drain_fill(Vector2i(10, 10))
	print("drain: %.2f -> %.2f (drained %.2f, tank %.0f%%)" % [before, after, s.total_drained, fill * 100.0])
	# a drain swallows until its soak tank is full, then only as fast as the tank seeps away
	var bound := FluidSim.DRAIN_CAP + FluidSim.DRAIN_SOAK * 10.0
	var ok := s.total_drained > FluidSim.DRAIN_CAP * 0.9 and s.total_drained <= bound + 0.01 and fill > 0.9 \
		and absf(before - after - s.total_drained - s.total_absorbed) < 0.01
	s.free()
	return ok

func _test_gutter() -> bool:
	var wd := _box(20, 20)
	for y in range(12, 19):
		wd.tiles[wd.idx(Vector2i(10, y))] = Tiles.ROCK  # divider between two basins
	var s := _sim(wd)
	s.add_gutter(Vector2i(10, 8), 1)
	s.add_gutter(Vector2i(9, 8), 1)
	for i in 200:
		s.add_water(Vector2i(9, 3), 0.05)
		s.step(1.0 / 60.0)
	for i in 200:
		s.step(1.0 / 60.0)
	var left := 0.0
	var right := 0.0
	for x in range(1, 19):
		var v := s.water_at(Vector2i(x, 18))
		if x < 10:
			left += v
		else:
			right += v
	print("gutter: floor left of gutter end %.2f, right %.2f" % [left, right])
	s.free()
	return right > left * 5.0

## Mean free-surface height (rows counted up from the floor) over columns x0..x1.
func _level(s: FluidSim, wd: WorldData, x0: int, x1: int) -> float:
	var tot := 0.0
	for x in range(x0, x1 + 1):
		for y in range(1, wd.height - 1):
			tot += minf(s.water_at(Vector2i(x, y)), 1.0)
	return tot / float(x1 - x0 + 1)

## Remove a dam with deep water on one side and dry floor on the other: both sides
## must reach one shared level within 2 seconds of game time (240 steps at 2x).
func _test_dam_break() -> bool:
	var wd := _box(40, 16)
	for y in range(1, 15):
		wd.tiles[wd.idx(Vector2i(20, y))] = Tiles.BUILT_WALL
	var s := _sim(wd)
	for x in range(1, 20):
		for y in range(3, 15):
			s.add_water(Vector2i(x, y), 1.0)
	for i in 120:
		s.step(1.0 / 60.0)
	for k in range(1, 15):
		wd.set_tile(Vector2i(20, k), Tiles.AIR)
	var n := 0
	var gap := 99.0
	while n < 240:
		s.step(1.0 / 60.0)
		n += 1
		gap = absf(_level(s, wd, 2, 8) - _level(s, wd, 32, 38))
		if n > 30 and gap < 0.35:
			break
	print("dam break: sides within %.2f rows after %d steps" % [gap, n])
	s.free()
	return gap < 0.35

## A full side gallery beside a full shaft: when the shaft empties (its floor is
## opened onto a big dry basin) the gallery must pour out into it, not stand full.
func _test_pocket_drains() -> bool:
	var wd := WorldData.new(40, 32, 2)
	for i in wd.tiles.size():
		wd.tiles[i] = Tiles.ROCK
	for y in range(2, 21):
		for x in range(9, 11):
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.AIR   # shaft
	for y in range(6, 9):
		for x in range(11, 20):
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.AIR   # side gallery
	for y in range(22, 31):
		for x in range(1, 39):
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.AIR   # dry basin, sealed off by row 21
	var s := _sim(wd)
	for y in range(2, 21):
		for x in range(9, 20):
			s.add_water(Vector2i(x, y), 1.0)
	for i in 120:
		s.step(1.0 / 60.0)
	var pocket0 := _region(s, 11, 6, 19, 8)
	wd.set_tile(Vector2i(9, 21), Tiles.AIR)
	wd.set_tile(Vector2i(10, 21), Tiles.AIR)
	var n := 0
	var pocket := pocket0
	while n < 360:
		s.step(1.0 / 60.0)
		n += 1
		pocket = _region(s, 11, 6, 19, 8)
		if pocket < pocket0 * 0.05:
			break
	print("pocket beside shaft: %.1f -> %.2f after %d steps" % [pocket0, pocket, n])
	s.free()
	return pocket < pocket0 * 0.05

func _region(s: FluidSim, x0: int, y0: int, x1: int, y1: int) -> float:
	var t := 0.0
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			t += s.water_at(Vector2i(x, y))
	return t

## A slope across a shaft, feeding a side tunnel: while the tunnel still has room,
## nothing may leak down the shaft past the slope.
func _test_slope_catches() -> bool:
	var wd := WorldData.new(30, 34, 2)
	for i in wd.tiles.size():
		wd.tiles[i] = Tiles.ROCK
	for y in range(2, 32):
		for x in range(5, 7):
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.AIR   # shaft
	for y in range(12, 15):
		for x in range(7, 25):
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.AIR   # side tunnel, floor at row 15
	var s := _sim(wd)
	s.add_gutter(Vector2i(5, 14), 1)
	s.add_gutter(Vector2i(6, 14), 1)
	var poured := 0.0
	var n := 0
	while _region(s, 7, 12, 24, 14) < 18.0 * 3.0 * 0.85 and n < 3000:
		s.add_water(Vector2i(5, 3), 0.3)
		s.add_water(Vector2i(6, 3), 0.3)
		poured += 0.6
		s.step(1.0 / 60.0)
		n += 1
	var leaked := _region(s, 5, 15, 6, 31)
	print("slope: tunnel %.1f after pouring %.1f, leaked below slope %.2f" % [_region(s, 7, 12, 24, 14), poured, leaked])
	s.free()
	return leaked < 0.5 and n < 3000
