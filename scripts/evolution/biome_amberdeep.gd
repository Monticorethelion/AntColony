class_name AmberdeepBiome
extends Biome
## Amberdeep Hollows (~140 rows to the bottom): cold, dark granite where ancient resin has pooled into
## glowing amber. Resin geodes (hollow chambers lined with amber, ancestor ants fossilised inside) are
## the signature formation; thin amber seams thread the granite between them. Amber is the evolution
## currency, so this is where a colony goes to breed its rarest castes.

var geodes: Array[Vector2i] = []

func _init() -> void:
	id = "amberdeep"
	name = "Amberdeep Hollows"
	tagline = "Dark granite veined with ancient amber. Resin geodes hold fossil ancestors."
	top_depth = 140
	bottom_depth = 260
	accent = Color("f0a830")
	weights = {"amber": 3, "stone": 2}
	palette = {Tiles.GRANITE: Color("3e3a48"), Tiles.ROCK: Color("55505e"), Tiles.CLAY: Color("5a3a34"),
		Tiles.SOIL: Color("4a3a34"), Tiles.ORE_AMBER: Color("e08a1a"), Tiles.ORE_IRON: Color("3e2c2a"),
		Tiles.ORE_SUGAR: Color("d8d0c0"), Tiles.ROOT: Color("6a5440"), Tiles.FUNGUS: Color("50583a")}
	wall = Color("15121c")
	exposure = 0.62
	swatch = [Tiles.GRANITE, Tiles.ORE_AMBER, Tiles.ROCK, Tiles.ORE_AMBER]

func apply(wd: WorldData) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val + 303
	var body := FastNoiseLite.new()
	body.seed = seed_val + 31
	body.frequency = 0.07
	var seam := FastNoiseLite.new()
	seam.seed = seed_val + 37
	seam.frequency = 0.045
	var top := wd.surface_y + top_depth
	# 1. granite body with paler rock patches and thin resin seams
	for y in range(top - 8, wd.height - 1):
		for x in range(1, wd.width - 1):
			var c := Vector2i(x, y)
			if not owns(c):
				continue
			var t := Tiles.GRANITE
			if body.get_noise_2d(x, y) > 0.3:
				t = Tiles.ROCK
			if absf(seam.get_noise_2d(x * 1.2, y * 0.8 + x * 0.3)) < 0.022 and y > top + 2:
				t = Tiles.ORE_AMBER
			put(wd, c, t)
	# 2. fissures: narrow cracks you can see into
	for i in 5:
		var p := Vector2(rng.randf_range(6, wd.width - 6), rng.randf_range(top + 6, wd.height - 10))
		var dir := Vector2.from_angle(rng.randf_range(0.3, 0.9) * (1 if rng.randf() < 0.5 else -1) + PI * 0.5)
		for s in rng.randi_range(6, 12):
			put(wd, Vector2i(p.round()), Tiles.AIR)
			p += dir
			dir = dir.rotated(rng.randf_range(-0.4, 0.4))
	# 3. resin geodes: hollow chambers with an amber rind and fossils frozen in it
	geodes.clear()
	var n := 4
	for i in n:
		var y := int(lerpf(top + 10, wd.height - 12, (i + rng.randf_range(0.2, 0.8)) / n))
		var x := rng.randi_range(9, wd.width - 10)
		_geode(wd, rng, Vector2i(x, y))

func _geode(wd: WorldData, rng: RandomNumberGenerator, s: Vector2i) -> void:
	var rx := rng.randf_range(3.5, 5.0)
	var ry := rng.randf_range(2.4, 3.2)
	var ctr := Vector2(s)
	for y in range(int(ctr.y - ry) - 3, int(ctr.y + ry) + 4):
		for x in range(int(ctr.x - rx) - 3, int(ctr.x + rx) + 4):
			var c := Vector2i(x, y)
			if not owns(c):
				continue
			var d := Vector2((x - ctr.x) / rx, (y - ctr.y) / ry).length()
			if d <= 1.0:
				put(wd, c, Tiles.AIR)
			elif d <= 1.55:
				put(wd, c, Tiles.ORE_AMBER)
				if d > 1.1 and rng.randf() < 0.2:
					add_decor("fossil", c, {"flip": rng.randf() < 0.5, "rot": rng.randf_range(-0.6, 0.6)})
	# a flat floor so ants could stand in it
	for x in range(int(ctr.x - rx * 0.7), int(ctr.x + rx * 0.7) + 1):
		put(wd, Vector2i(x, int(ctr.y + ry * 0.75) + 1), Tiles.ORE_AMBER)
	geodes.append(s)
	add_decor("geode", s, {"rx": rx, "ry": ry})
