extends SceneTree
## Headless checks for FluidSim: mass conservation, U-bend levelling, drains, gutters.
## Run: godot --headless --path . -s res://scripts/fluids/fluid_selftest.gd

func _initialize() -> void:
	var ok := true
	ok = _test_conservation() and ok
	ok = _test_ubend() and ok
	ok = _test_drain() and ok
	ok = _test_gutter() and ok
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
	print("drain: %.2f -> %.2f (drained %.2f)" % [before, after, s.total_drained])
	var ok := after < before * 0.3 and absf(before - after - s.total_drained - s.total_absorbed) < 0.01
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
