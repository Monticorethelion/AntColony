class_name RustveinBiome
extends Biome
## Rustvein Caverns (~62 to ~140 rows): dense, laminated red clay hollowed into wide caverns. Iron
## seeps out of the clay and crusts every cavern wall (the signature formation), ridged iron veins cut
## through solid ground, rust-stained stalactites drip into rusty pools on the cavern floors.

var showcase: Array[Vector2i] = []   ## extra guaranteed caverns (cells), e.g. for a demo camera stop
var caverns: Array[Vector2i] = []    ## centres of generated caverns (for tours / ambient life)

func _init() -> void:
	id = "rustvein"
	name = "Rustvein Caverns"
	tagline = "Red clay hollowed into caverns. Iron crusts every cavern wall."
	top_depth = 62
	bottom_depth = 140
	accent = Color("e0734a")
	weights = {"iron": 3, "clay": 3}
	palette = {Tiles.CLAY: Color("9a4a2c"), Tiles.SOIL: Color("7a3e28"), Tiles.ROCK: Color("6e5650"),
		Tiles.ORE_IRON: Color("4a2e28"), Tiles.ROOT: Color("8a6440"), Tiles.ORE_SUGAR: Color("e8d8c0"),
		Tiles.ORE_AMBER: Color("d98c1e"), Tiles.GRANITE: Color("5a4a4c"), Tiles.FUNGUS: Color("6a6a40")}
	wall = Color("2e140e")
	exposure = 0.86
	swatch = [Tiles.CLAY, Tiles.ORE_IRON, Tiles.CLAY, Tiles.ROCK]

func apply(wd: WorldData) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val + 202
	var knots := FastNoiseLite.new()
	knots.seed = seed_val + 21
	knots.frequency = 0.11
	var cav := FastNoiseLite.new()
	cav.seed = seed_val + 23
	cav.frequency = 0.05
	cav.fractal_octaves = 3
	var vein := FastNoiseLite.new()
	vein.seed = seed_val + 29
	vein.frequency = 0.06
	var top := wd.surface_y + top_depth
	var bot := wd.surface_y + bottom_depth
	# 1. clay body with stony knots; caverns where the cavern noise is high (stretched wide)
	for y in range(top - 8, mini(bot + 8, wd.height - 1)):
		var edge := minf(float(y - top), float(bot - 1 - y)) / 9.0   # caverns fade out near band edges
		for x in range(1, wd.width - 1):
			var c := Vector2i(x, y)
			if not owns(c):
				continue
			var t := Tiles.CLAY
			if knots.get_noise_2d(x, y) > 0.4:
				t = Tiles.ROCK
			var cn := cav.get_noise_2d(x * 0.65, y * 1.45)
			if cn > 0.16 + 0.35 * (1.0 - clampf(edge, 0.0, 1.0)) and x > 1 and x < wd.width - 2:
				t = Tiles.AIR
			elif absf(vein.get_noise_2d(x + y * 0.6, y)) < 0.035:
				t = Tiles.ORE_IRON
			put(wd, c, t)
	for s in showcase:
		carve_ellipse(wd, Vector2(s), 9.0, 4.0)
		carve_ellipse(wd, Vector2(s) + Vector2(5, 2), 6.0, 3.0)
		# give the showcase a flat floor
		for x in range(s.x - 8, s.x + 11):
			put(wd, Vector2i(x, s.y + 4), Tiles.CLAY)
	# 2. rust bloom: iron crust on solid cells that face cavern air (thicker on floors and walls)
	var crust: Array[Vector2i] = []
	for y in range(top, bot):
		for x in range(1, wd.width - 1):
			var c := Vector2i(x, y)
			if not owns(c):
				continue
			var t := wd.get_tile(c)
			if t != Tiles.CLAY and t != Tiles.ROCK:
				continue
			var open_n := 0
			for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
				if wd.is_open(c + d) and (c + d).y >= top - 2:
					open_n += 1
			if open_n > 0 and rng.randf() < 0.55:
				crust.append(c)
	for c in crust:
		put(wd, c, Tiles.ORE_IRON)
	# 3. formations: stalactites hang from ceilings, stalagmites rise from floors, rusty pools pond in dips
	caverns.clear()
	for y in range(top, bot):
		var run := 0
		for x in range(1, wd.width - 1):
			var c := Vector2i(x, y)
			if not owns(c):
				run = 0
				continue
			if is_ceiling(wd, c) and wd.is_open(c + Vector2i(0, 1)) and rng.randf() < 0.42:
				add_decor("stalactite", c, {"len": rng.randf_range(0.6, 1.0) * (2.0 if wd.is_open(c + Vector2i(0, 2)) else 1.0), "w": rng.randf_range(0.55, 0.95)})
			if is_floor(wd, c) and wd.is_open(c + Vector2i(0, -1)) and rng.randf() < 0.16:
				add_decor("stalagmite", c, {"len": rng.randf_range(0.5, 1.1), "w": rng.randf_range(0.6, 1.0)})
			# floor runs: a long flat floor gets a rusty pool
			if is_floor(wd, c) and wd.is_open(c + Vector2i(0, -1)):
				run += 1
			else:
				if run >= 4 and rng.randf() < 0.7:
					add_decor("rustpool", Vector2i(x - run, y), {"len": run})
					caverns.append(Vector2i(x - run / 2, y - 2))
				run = 0
