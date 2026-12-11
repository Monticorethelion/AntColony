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
	palette = {Tiles.CLAY: Color("9a4a2c"), Tiles.SOIL: Color("6a3020"), Tiles.ROCK: Color("6e5650"),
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
	var warp := FastNoiseLite.new()   # bends the clay laminae and cavern shapes so nothing repeats
	warp.seed = seed_val + 27
	warp.frequency = 0.035
	var rifts := FastNoiseLite.new()  # tall, narrow rift caverns (vertical stretch) mixed with wide halls
	rifts.seed = seed_val + 25
	rifts.frequency = 0.07
	var top := wd.surface_y + top_depth
	var bot := wd.surface_y + bottom_depth
	# 1. clay body with stony knots; caverns where the cavern noise is high (stretched wide)
	for y in range(top - 8, mini(bot + 8, wd.height - 1)):
		var edge := minf(float(y - top), float(bot - 1 - y)) / 9.0   # caverns fade out near band edges
		for x in range(1, wd.width - 1):
			var c := Vector2i(x, y)
			if not owns(c):
				continue
			var w := warp.get_noise_2d(x, y)
			# laminated clay: wavy bands of red clay and darker silty clay, the biome's fingerprint
			var lam := sin((y + w * 9.0 + sin(x * 0.13) * 1.5) * 0.62)
			var t := Tiles.CLAY if lam < 0.35 else Tiles.SOIL
			if knots.get_noise_2d(x, y) > 0.42:
				t = Tiles.ROCK
			var wx := x + w * 7.0
			var wy := y + warp.get_noise_2d(x + 300, y) * 5.0
			var cn := maxf(cav.get_noise_2d(wx * 0.8, wy * 1.3), rifts.get_noise_2d(wx * 1.6, wy * 0.45) - 0.12)
			if cn > 0.2 + 0.35 * (1.0 - clampf(edge, 0.0, 1.0)) and x > 1 and x < wd.width - 2:
				t = Tiles.AIR
			elif absf(vein.get_noise_2d(x + y * 0.6, y)) < 0.035:
				t = Tiles.ORE_IRON
			put(wd, c, t)
	for s in showcase:
		# an irregular hall built from overlapping lobes of different sizes, with a sagging floor
		carve_ellipse(wd, Vector2(s), 7.5, 3.6)
		carve_ellipse(wd, Vector2(s) + Vector2(6, 1.5), 4.5, 3.2)
		carve_ellipse(wd, Vector2(s) + Vector2(-6, -1.5), 3.5, 2.6)
		carve_ellipse(wd, Vector2(s) + Vector2(2, -3.5), 3.0, 2.0)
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
			if open_n > 0 and rng.randf() < 0.38:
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
			if is_ceiling(wd, c) and wd.is_open(c + Vector2i(0, 1)) and rng.randf() < 0.3:
				# mostly stubby, a few long ones where there is drop below; width follows length
				var room := 0
				while room < 5 and wd.is_open(c + Vector2i(0, room + 1)):
					room += 1
				var L := 0.35 + pow(rng.randf(), 2.2) * minf(3.2, room * 0.75)
				add_decor("stalactite", c, {"len": L, "w": clampf(0.35 + L * 0.22 + rng.randf_range(-0.1, 0.15), 0.35, 1.1)})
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
