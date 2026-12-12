class_name EmberBiome
extends Biome
## Cinder Mantle (main world, below the obsidian crust, down to the bottom): hot black basalt near the
## centre of the earth. Lava light glows up through narrow fissures, iron sits in fat magma-forged lodes
## and fire-amber nodules glint in the granite pods. At the very bottom lies the Heart, a vast sealed
## chamber (the scene carves and seals it). Good for: iron and stone (double here), amber.

var fissures: Array[Vector2i] = []   ## glowing crack cells (decor anchors)

func _init() -> void:
	id = "ember"
	name = "Cinder Mantle"
	tagline = "Black basalt lit by lava from below. Fat iron lodes and fire-amber."
	top_depth = 334
	bottom_depth = 470
	accent = Color("ff7040")
	weights = {"iron": 3, "stone": 3, "amber": 2}
	palette = {Tiles.BASALT: Color("2c2726"), Tiles.GRANITE: Color("4a3a40"), Tiles.ROCK: Color("4a403e"),
		Tiles.ORE_IRON: Color("5a3028"), Tiles.ORE_AMBER: Color("ff9a2a"), Tiles.SOIL: Color("3a2a26"),
		Tiles.CLAY: Color("5a3a30"), Tiles.ORE_SUGAR: Color("e0d0c0"), Tiles.OBSIDIAN: Color("1c1624")}
	wall = Color("1a0a08")
	exposure = 0.6
	swatch = [Tiles.BASALT, Tiles.ORE_IRON, Tiles.OBSIDIAN, Tiles.ORE_AMBER]

func apply(wd: WorldData) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val + 505
	var body := FastNoiseLite.new()
	body.seed = seed_val + 51
	body.frequency = 0.06
	var lode := FastNoiseLite.new()
	lode.seed = seed_val + 53
	lode.frequency = 0.09
	var cav := FastNoiseLite.new()
	cav.seed = seed_val + 55
	cav.frequency = 0.05
	var top := wd.surface_y + top_depth
	var bot := wd.height - 1
	# 1. basalt body with granite pods; iron lodes where the lode noise peaks; open lava-lit vaults
	for y in range(top - 8, bot):
		var edge := clampf(float(y - top) / 10.0, 0.0, 1.0)
		for x in range(1, wd.width - 1):
			var c := Vector2i(x, y)
			if not owns(c):
				continue
			var t := Tiles.BASALT
			if body.get_noise_2d(x, y) > 0.35:
				t = Tiles.GRANITE
			var l := lode.get_noise_2d(x * 1.3, y)
			if l > 0.52:
				t = Tiles.ORE_IRON
			elif t == Tiles.GRANITE and l < -0.55:
				t = Tiles.ORE_AMBER
			if cav.get_noise_2d(x * 0.8, y * 1.5) > 0.3 + 0.4 * (1.0 - edge) and x > 2 and x < wd.width - 3:
				t = Tiles.AIR
			put(wd, c, t)
	# 2. fissures: narrow, mostly vertical cracks that glow from below (decor), with iron at their lips
	fissures.clear()
	for i in 10:
		var p := Vector2(rng.randf_range(4, wd.width - 4), rng.randf_range(top + 6, bot - 14))
		var steps := rng.randi_range(5, 11)
		for k in steps:
			var c := Vector2i(p.round())
			if not owns(c):
				break
			put(wd, c, Tiles.AIR)
			if k % 2 == 0:
				fissures.append(c)
				add_decor("ember", c, {"r": rng.randf_range(0.6, 1.2), "ph": rng.randf() * TAU})
			var side := c + Vector2i(1 if rng.randf() < 0.5 else -1, 0)
			if owns(side) and rng.randf() < 0.35:
				put(wd, side, Tiles.ORE_IRON)
			p += Vector2(rng.randf_range(-0.7, 0.7), 1.0)
	# 3. vault floors glow too
	for y in range(top + 2, bot - 1):
		for x in range(2, wd.width - 2):
			var c := Vector2i(x, y)
			if owns(c) and is_floor(wd, c) and rng.randf() < 0.07:
				add_decor("ember", c, {"r": rng.randf_range(0.8, 1.6), "ph": rng.randf() * TAU})
