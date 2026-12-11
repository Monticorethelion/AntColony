class_name RootweaveBiome
extends Biome
## Rootweave Loam (surface to ~62 rows): dark crumbly loam under living plants. Every surface tree and
## bush sends a root system down through the whole band; where a tap root ends it leaks sugar into a
## glistening nectar pool ringed with sugar crystals (the signature formation). Wide garden caves carry
## fungus beds. Deeper down the loam turns heavier, with clay lenses and pebble beds.

var garden_sites: Array[Vector2i] = []   ## cave centres (cells); random if empty
var garden_caves: Array[Rect2i] = []     ## resulting cave bounds
var pools: Array[Dictionary] = []        ## {"cell": centre, "tip": root tip cell, "rx": half width}
var plants: Array[Dictionary] = []       ## {"x": column, "kind": "tree"/"bush", "size": 0..1}
var avoid_x := Vector2i(26, 34)          ## keep big trees off this column range (the nest mouth)

func _init() -> void:
	id = "rootweave"
	name = "Rootweave Loam"
	tagline = "Living roots lace the loam. Sugar pools at every root tip; fungus thrives in garden caves."
	top_depth = 0
	bottom_depth = 62
	accent = Color("b5c45a")
	weights = {"sugar": 3, "fungus": 3, "fiber": 2}
	palette = {Tiles.SOIL: Color("5a3d26"), Tiles.CLAY: Color("8c6438"), Tiles.ROOT: Color("b08850"),
		Tiles.FUNGUS: Color("6f7d45"), Tiles.ROCK: Color("7a7068"), Tiles.ORE_SUGAR: Color("efe6c8"),
		Tiles.ORE_IRON: Color("5a3a30"), Tiles.ORE_AMBER: Color("d98c1e"), Tiles.GRANITE: Color("57504e")}
	wall = Color("2c1e13")
	exposure = 1.0
	swatch = [Tiles.SOIL, Tiles.ROOT, Tiles.ORE_SUGAR, Tiles.FUNGUS]

func apply(wd: WorldData) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val + 101
	var lens := FastNoiseLite.new()
	lens.seed = seed_val + 11
	lens.frequency = 0.085
	var peb := FastNoiseLite.new()
	peb.seed = seed_val + 13
	peb.frequency = 0.16
	pools.clear()
	plants.clear()
	# 1. loam body: clay lenses grow more common with depth; pebble beds in the heavy lower loam
	for y in range(wd.surface_y, wd.height - 1):
		var d := y - wd.surface_y
		for x in range(1, wd.width - 1):
			var c := Vector2i(x, y)
			if not owns(c):
				continue
			var t := Tiles.SOIL
			var n := lens.get_noise_2d(x, y * 1.8)
			var clay_th := lerpf(0.55, 0.28, clampf(d / 60.0, 0.0, 1.0))
			if d > 3 and n > clay_th:
				t = Tiles.CLAY
			elif d > 24 and peb.get_noise_2d(x, y) > 0.5 and rng.randf() < 0.55:
				t = Tiles.ROCK
			put(wd, c, t)
	# 2. surface plants and their root systems (trees reach the bottom of the band)
	var slots := 7
	for i in slots:
		var x0 := int(lerpf(4, wd.width - 5, (i + rng.randf_range(0.15, 0.85)) / slots))
		var big := i % 2 == 0 and (x0 < avoid_x.x or x0 > avoid_x.y)
		var size := rng.randf_range(0.75, 1.0) if big else rng.randf_range(0.35, 0.6)
		plants.append({"x": x0, "kind": "tree" if big else "bush", "size": size})
		var length := int(lerpf(16, bottom_depth - 6, size)) + rng.randi_range(-2, 2)
		_grow_root(wd, rng, Vector2i(x0, wd.surface_y), length, 0, 9.0 if big else 5.5)
	# 3. fungus garden caves
	if garden_sites.is_empty():
		for i in 3:
			garden_sites.append(Vector2i(rng.randi_range(8, wd.width - 9), wd.surface_y + rng.randi_range(14, bottom_depth - 10)))
	garden_caves.clear()
	for s in garden_sites:
		_garden(wd, rng, s)
	for p in pools:
		add_decor("pool", p["cell"], p)

func _grow_root(wd: WorldData, rng: RandomNumberGenerator, start: Vector2i, length: int, depth: int, w0: float) -> void:
	var p := start
	var drift := rng.randi_range(-1, 1)
	var last := p
	for step in length:
		if not owns(p) or p.y >= wd.surface_y + bottom_depth - 4:
			break
		var w := lerpf(w0, 2.6, pow(float(step) / maxf(1.0, length), 0.7))
		if wd.get_tile(p) != Tiles.AIR:
			put(wd, p, Tiles.ROOT)
			root_w[p] = maxf(root_w.get(p, 0.0), w)
			if step > 0:
				root_edges.append([last, p])
		last = p
		if rng.randf() < 0.3:
			drift = clampi(drift + rng.randi_range(-1, 1), -1, 1)
		p += Vector2i(drift if rng.randf() < 0.4 else 0, 1)
		p.x = clampi(p.x, 2, wd.width - 3)
		# lateral roots fork off; their tips leave sugar crumbs
		if depth < 2 and step > 3 and rng.randf() < 0.07:
			var side := 1 if rng.randf() < 0.5 else -1
			_grow_lateral(wd, rng, last, side, int(length * 0.35) + 3, w * 0.6)
	if depth == 0 and length > 14:
		_sugar_pool(wd, rng, last)

## Side roots run more sideways than down.
func _grow_lateral(wd: WorldData, rng: RandomNumberGenerator, start: Vector2i, side: int, length: int, w0: float) -> void:
	var last := start
	var p := start + Vector2i(side, 1 if rng.randf() < 0.5 else 0)
	for step in length:
		if not owns(p) or p.x <= 2 or p.x >= wd.width - 3:
			return
		if wd.get_tile(p) != Tiles.AIR:
			put(wd, p, Tiles.ROOT)
			root_w[p] = maxf(root_w.get(p, 0.0), lerpf(w0, 1.5, float(step) / length))
			root_edges.append([last, p])
			last = p
		p += Vector2i(side if rng.randf() < 0.6 else 0, 1 if rng.randf() < 0.5 else 0)
		if p == last:
			p.y += 1
	# root-hair tip: a few sugar crumbs
	for k in 2:
		var c := p + Vector2i(rng.randi_range(-1, 1), rng.randi_range(0, 1))
		if owns(c) and wd.get_tile(c) != Tiles.AIR and wd.get_tile(c) != Tiles.ROOT:
			put(wd, c, Tiles.ORE_SUGAR)

## The signature formation: a nectar pocket at a tap-root tip, ringed with sugar crystals.
func _sugar_pool(wd: WorldData, rng: RandomNumberGenerator, tip: Vector2i) -> void:
	var rx := rng.randf_range(2.0, 2.6)
	var ctr := Vector2(tip.x + 0.0, tip.y + 1.7)
	for y in range(int(ctr.y - 3), int(ctr.y + 4)):
		for x in range(int(ctr.x - rx) - 2, int(ctr.x + rx) + 3):
			var c := Vector2i(x, y)
			if not owns(c) or c == tip:
				continue
			var d := Vector2((x - ctr.x) / rx, (y - ctr.y) / 1.3).length()
			if d <= 1.0:
				put(wd, c, Tiles.AIR)
			elif d <= 1.9 and wd.get_tile(c) != Tiles.ROOT and rng.randf() < (0.95 if y >= ctr.y - 0.5 else 0.6):
				put(wd, c, Tiles.ORE_SUGAR)
	pools.append({"cell": Vector2i(int(ctr.x), int(round(ctr.y))), "tip": tip, "rx": rx})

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
	# mycelium creeping up the walls
	for y in range(int(s.y - ry), floor_y + 1):
		for x in [int(s.x - rx) - 1, int(s.x + rx) + 1]:
			if wd.get_tile(Vector2i(x, y)) != Tiles.AIR and rng.randf() < 0.35:
				put(wd, Vector2i(x, y), Tiles.FUNGUS)
	garden_caves.append(Rect2i(int(s.x - rx), int(s.y - ry), int(rx * 2) + 1, floor_y - int(s.y - ry) + 1))
