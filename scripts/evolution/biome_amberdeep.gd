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
	# 2. resin rivers: a few thick, tapering amber flows that once oozed downward through the granite
	for i in 3:
		var p := Vector2(rng.randf_range(8, wd.width - 8), rng.randf_range(top + 4, top + 40) + i * 30)
		var dir := Vector2.from_angle(PI * 0.5 + rng.randf_range(-0.7, 0.7))
		var steps := rng.randi_range(14, 26)
		for k in steps:
			var w := lerpf(1.6, 0.4, float(k) / steps) + rng.randf_range(-0.2, 0.3)
			carve_ellipse(wd, p, w, w * 0.8, Tiles.ORE_AMBER)
			p += dir
			dir = dir.rotated(rng.randf_range(-0.35, 0.35)).lerp(Vector2.DOWN, 0.15).normalized()
	# 3. resin geodes: hollow chambers with an amber rind and fossils frozen in it. Scattered by
	# rejection sampling (no grid), each with its own size, tilt and lumpy outline; some are sealed
	# nodules of solid amber, some have a small twin budding off them.
	geodes.clear()
	geodes_v.clear()
	var placed: Array[Vector3] = []   # x, y, radius
	var tries := 0
	while placed.size() < 8 and tries < 200:
		tries += 1
		var big := placed.size() < 2 or rng.randf() < 0.3
		var rx := rng.randf_range(5.0, 6.8) if big else rng.randf_range(2.2, 4.0)
		var x := rng.randf_range(rx + 4, wd.width - rx - 4)
		var y := rng.randf_range(top + 10, mini(wd.height, wd.surface_y + bottom_depth) - 12)   # stay in the band
		var ok := true
		for q in placed:
			if Vector2(x, y).distance_to(Vector2(q.x, q.y)) < q.z + rx + 7.0:
				ok = false
		if not ok:
			continue
		placed.append(Vector3(x, y, rx))
		var sealed := not big and rng.randf() < 0.35
		_geode(wd, rng, Vector2(x, y), rx, rng.randf_range(0.45, 0.75) * rx, rng.randf_range(-0.5, 0.5), sealed)
		if big and rng.randf() < 0.6:
			var a := rng.randf() * TAU
			var r2 := rng.randf_range(1.8, 2.6)
			_geode(wd, rng, Vector2(x, y) + Vector2.from_angle(a) * (rx + r2 + 0.6), r2, r2 * 0.75, rng.randf_range(-0.6, 0.6), false)
	# biggest first: the demo camera visits geodes[0]
	geodes_v.sort_custom(func(a, b): return a.z > b.z)
	for g in geodes_v:
		geodes.append(Vector2i(roundi(g.x), roundi(g.y)))

## Lumpy, tilted resin geode. Outline radius is modulated by a few random harmonics.
func _geode(wd: WorldData, rng: RandomNumberGenerator, ctr: Vector2, rx: float, ry: float, rot: float, sealed: bool) -> void:
	var h1 := rng.randf_range(0.08, 0.2)
	var h2 := rng.randf_range(0.04, 0.12)
	var p1 := rng.randf() * TAU
	var p2 := rng.randf() * TAU
	var rind := rng.randf_range(1.35, 1.75)
	var R := maxf(rx, ry) * rind + 2.0
	for y in range(int(ctr.y - R) - 1, int(ctr.y + R) + 2):
		for x in range(int(ctr.x - R) - 1, int(ctr.x + R) + 2):
			var c := Vector2i(x, y)
			if not owns(c):
				continue
			var v := (Vector2(x, y) - ctr).rotated(-rot)
			var ang := v.angle()
			var wob := 1.0 + h1 * sin(ang * 2.0 + p1) + h2 * sin(ang * 3.0 + p2)
			var d := Vector2(v.x / rx, v.y / ry).length() / wob
			if d <= 1.0 and not sealed:
				put(wd, c, Tiles.AIR)
			elif d <= rind:
				put(wd, c, Tiles.ORE_AMBER)
				if d > 1.08 and rng.randf() < (0.16 if not sealed else 0.08):
					add_decor("fossil", c, {"flip": rng.randf() < 0.5, "rot": rng.randf_range(-0.6, 0.6)})
	if not sealed:
		geodes_v.append(Vector3(ctr.x, ctr.y, rx))
		add_decor("geode", Vector2i(ctr.round()), {"rx": rx * 1.25, "ry": maxf(ry, rx * 0.8) * 1.25})

var geodes_v: Array[Vector3] = []
