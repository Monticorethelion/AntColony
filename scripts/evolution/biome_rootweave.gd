class_name RootweaveBiome
extends Biome
## Rootweave Loam: soft, dark topsoil threaded with living roots. Plants leak sugar where their root
## tips end, so sugar pockets sit at root ends and forks; wide garden caves have fungus beds on their floors.

var garden_sites: Array[Vector2i] = []   ## cave centres (cells); random if empty. Filled after apply().
var garden_caves: Array[Rect2i] = []     ## resulting cave bounds, for FungusGarden / demo

func _init() -> void:
	id = "rootweave"
	name = "Rootweave Loam"
	tagline = "Soft loam laced with living roots. Sugar pools at root tips; fungus thrives in garden caves."
	top_depth = 0
	bottom_depth = 44
	tint = Color(1.0, 0.97, 0.88)
	palette = {Tiles.SOIL: Color("5f4229"), Tiles.CLAY: Color("7a5236"), Tiles.ROOT: Color("a07a44"),
		Tiles.FUNGUS: Color("7f8c4c"), Tiles.ROCK: Color("6a625a")}
	air_color = Color("3b2a1e")
	accent = Color("b5c45a")
	weights = {"sugar": 3, "fungus": 3, "fiber": 2}

func apply(wd: WorldData) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val + 101
	var lens := FastNoiseLite.new()
	lens.seed = seed_val + 11
	lens.frequency = 0.09
	var top := top_row(wd)
	var bot := bottom_row(wd)
	# 1. base loam: soil with clay lenses and the odd pebble; clear old ore so sugar only comes from roots
	for y in range(top, bot):
		for x in range(1, wd.width - 1):
			var c := Vector2i(x, y)
			if wd.get_tile(c) == Tiles.AIR or not owns(wd, x, y, rng, 5):
				continue
			var n := lens.get_noise_2d(x, y * 1.6)
			var t := Tiles.SOIL
			if n > 0.42:
				t = Tiles.CLAY
			elif rng.randf() < 0.012 and y > top + 6:
				t = Tiles.ROCK
			put(wd, c, t)
	# 2. root systems hanging from the surface
	var nroots := 6
	for i in nroots:
		var x0 := int(lerpf(4, wd.width - 5, (i + rng.randf_range(0.1, 0.9)) / nroots))
		_grow_root(wd, rng, Vector2i(x0, top), rng.randi_range(14, 30), 0)
	# 3. fungus garden caves
	if garden_sites.is_empty():
		for i in 3:
			garden_sites.append(Vector2i(rng.randi_range(8, wd.width - 9), top + rng.randi_range(12, bottom_depth - 8)))
	garden_caves.clear()
	for s in garden_sites:
		_garden(wd, rng, s)

func _grow_root(wd: WorldData, rng: RandomNumberGenerator, start: Vector2i, length: int, depth: int) -> void:
	var p := start
	var drift := rng.randi_range(-1, 1)
	for step in length:
		if p.y >= bottom_row(wd) - 2:
			break
		put(wd, p, Tiles.ROOT)
		# thin rootlets sometimes make the strand 2 wide
		if rng.randf() < 0.08:
			put(wd, p + Vector2i(signi(drift) if drift != 0 else 1, 0), Tiles.ROOT)
		# root exudate: an occasional sugar crumb right beside the root
		if rng.randf() < 0.025:
			put(wd, p + Vector2i(1 if rng.randf() < 0.5 else -1, 0), Tiles.ORE_SUGAR)
		if rng.randf() < 0.3:
			drift = clampi(drift + rng.randi_range(-1, 1), -1, 1)
		p += Vector2i(drift if rng.randf() < 0.45 else 0, 1)
		p.x = clampi(p.x, 2, wd.width - 3)
		if depth < 2 and step > 3 and rng.randf() < 0.1:
			_grow_root(wd, rng, p + Vector2i(1 if rng.randf() < 0.5 else -1, 0), int(length * 0.5), depth + 1)
			if rng.randf() < 0.4:
				_sugar_pocket(wd, rng, p, 1)   # forks pool sugar too
	if depth == 0 or rng.randf() < 0.5:
		_sugar_pocket(wd, rng, p, 2 if depth == 0 else 1)

func _sugar_pocket(wd: WorldData, rng: RandomNumberGenerator, at: Vector2i, r: int) -> void:
	for dy in range(-r, r + 2):
		for dx in range(-r - 1, r + 2):
			var c := at + Vector2i(dx, dy)
			if Vector2(dx, dy * 1.2).length() <= r + 0.6 and rng.randf() < 0.75 and wd.get_tile(c) != Tiles.ROOT and wd.get_tile(c) != Tiles.AIR:
				put(wd, c, Tiles.ORE_SUGAR)

func _garden(wd: WorldData, rng: RandomNumberGenerator, s: Vector2i) -> void:
	var rx := rng.randf_range(5.0, 6.5)
	var ry := rng.randf_range(2.3, 3.0)
	carve_ellipse(wd, Vector2(s), rx, ry)
	# flatten the floor so ants can stand on the fungus beds
	var floor_y := int(s.y + ry)
	for x in range(int(s.x - rx) + 1, int(s.x + rx)):
		put(wd, Vector2i(x, floor_y), Tiles.AIR)
		put(wd, Vector2i(x, floor_y + 1), Tiles.FUNGUS)
		if rng.randf() < 0.6:
			put(wd, Vector2i(x, floor_y + 2), Tiles.FUNGUS)
	# a few fungus patches creeping up the walls
	for y in range(int(s.y - ry), floor_y + 1):
		for x in [int(s.x - rx) - 1, int(s.x + rx) + 1]:
			if wd.get_tile(Vector2i(x, y)) != Tiles.AIR and rng.randf() < 0.35:
				put(wd, Vector2i(x, y), Tiles.FUNGUS)
	garden_caves.append(Rect2i(int(s.x - rx), int(s.y - ry), int(rx * 2) + 1, floor_y - int(s.y - ry) + 1))
