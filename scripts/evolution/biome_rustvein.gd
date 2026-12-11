class_name RustveinBiome
extends Biome
## Rustvein Caverns: a deeper band of dense red clay hollowed into wide caverns. Iron seeps out of the
## clay and crusts the cavern walls, and ridged iron veins run through the solid ground. Rare amber
## nodules hide in stony knots.

var showcase: Array[Vector2i] = []   ## extra guaranteed caverns (cells), e.g. for a demo camera stop

func _init() -> void:
	id = "rustvein"
	name = "Rustvein Caverns"
	tagline = "Dense red clay hollowed into caverns. Iron crusts every cavern wall."
	top_depth = 44
	bottom_depth = 108
	tint = Color(1.0, 0.86, 0.8)
	palette = {Tiles.CLAY: Color("8e4a30"), Tiles.SOIL: Color("6e4030"), Tiles.ROCK: Color("5e5250"),
		Tiles.ORE_IRON: Color("6d5a58")}
	air_color = Color("341a15")
	accent = Color("e0734a")
	weights = {"iron": 3, "clay": 3, "amber": 1}

func apply(wd: WorldData) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val + 202
	var knots := FastNoiseLite.new()
	knots.seed = seed_val + 21
	knots.frequency = 0.1
	var cav := FastNoiseLite.new()
	cav.seed = seed_val + 23
	cav.frequency = 0.055
	cav.fractal_octaves = 3
	var vein := FastNoiseLite.new()
	vein.seed = seed_val + 29
	vein.frequency = 0.07
	var top := top_row(wd)
	var bot := bottom_row(wd)
	# 1. clay body with stony knots; caverns where the cavern noise is high (stretched wide)
	for y in range(top, bot):
		var edge := minf(float(y - top), float(bot - 1 - y)) / 8.0   # fade caverns out near band edges
		for x in range(1, wd.width - 1):
			if not owns(wd, x, y, rng, 6):
				continue
			var c := Vector2i(x, y)
			var t := Tiles.CLAY
			if knots.get_noise_2d(x, y) > 0.32:
				t = Tiles.ROCK
			var cn := cav.get_noise_2d(x * 0.7, y * 1.5)
			if cn > 0.2 + 0.25 * (1.0 - clampf(edge, 0.0, 1.0)):
				t = Tiles.AIR
			elif absf(vein.get_noise_2d(x, y)) < 0.04:
				t = Tiles.ORE_IRON
			elif t == Tiles.ROCK and rng.randf() < 0.035:
				t = Tiles.ORE_AMBER
			put(wd, c, t)
	for s in showcase:
		carve_ellipse(wd, Vector2(s), 9.0, 4.0)
		carve_ellipse(wd, Vector2(s) + Vector2(5, 2), 6.0, 3.0)
	# 2. rust bloom: iron crust on solid cells that face cavern air; clay drips from ceilings
	var crust: Array[Vector2i] = []
	for y in range(top + 1, bot - 1):
		for x in range(1, wd.width - 1):
			var c := Vector2i(x, y)
			var t := wd.get_tile(c)
			if t != Tiles.CLAY and t != Tiles.ROCK:
				continue
			var open_n := 0
			for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
				if wd.get_tile(c + d) == Tiles.AIR:
					open_n += 1
			if open_n > 0 and rng.randf() < 0.3:
				crust.append(c)
	for c in crust:
		put(wd, c, Tiles.ORE_IRON)
	for y in range(top + 2, bot - 2):
		for x in range(2, wd.width - 2):
			var c := Vector2i(x, y)
			if wd.get_tile(c) == Tiles.AIR and wd.get_tile(c + Vector2i(0, -1)) != Tiles.AIR and rng.randf() < 0.1:
				var n := rng.randi_range(1, 2)
				for k in n:
					if wd.get_tile(c + Vector2i(0, k + 1)) == Tiles.AIR:
						put(wd, c + Vector2i(0, k), Tiles.CLAY)
