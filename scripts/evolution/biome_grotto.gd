class_name GrottoBiome
extends Biome
## Sporelight Grottoes (main world, below the basalt sill): damp, soft loam hollowed into round grotto
## caverns whose floors are thick fungus beds under giant glowing mushrooms. Mycelium cords (fiber)
## thread the earth between the grottoes, honeydew sugar crusts drip from their ceilings, and the
## lowest grottoes hold still underground lakes (aquifers) that flood whatever tunnel breaks into them.
## Good for: fungus and fiber (double here), sugar.

var grottoes: Array[Vector2i] = []   ## centres of carved grottoes (cells)
var lakes: Array[Vector2i] = []      ## open cells that start full of water (the scene fills them)

func _init() -> void:
	id = "grotto"
	name = "Sporelight Grottoes"
	tagline = "Glowing fungus forests in damp grottoes. Mycelium cords and hidden lakes."
	top_depth = 244
	bottom_depth = 334
	accent = Color("7fe0b0")
	weights = {"fungus": 3, "fiber": 3, "sugar": 2}
	palette = {Tiles.SOIL: Color("3a3a2c"), Tiles.CLAY: Color("5c6648"), Tiles.ROCK: Color("4c5450"),
		Tiles.FUNGUS: Color("7a9a58"), Tiles.ROOT: Color("c8c0a0"), Tiles.ORE_SUGAR: Color("f0f0d0"),
		Tiles.ORE_IRON: Color("3e3430"), Tiles.ORE_AMBER: Color("d98c1e"), Tiles.GRANITE: Color("444650")}
	wall = Color("14201a")
	exposure = 0.7
	swatch = [Tiles.FUNGUS, Tiles.ROOT, Tiles.SOIL, Tiles.ORE_SUGAR]

func apply(wd: WorldData) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val + 404
	var body := FastNoiseLite.new()
	body.seed = seed_val + 41
	body.frequency = 0.07
	var knots := FastNoiseLite.new()
	knots.seed = seed_val + 43
	knots.frequency = 0.12
	var top := wd.surface_y + top_depth
	var bot := mini(wd.surface_y + bottom_depth, wd.height - 1)
	# 1. damp loam with mossy clay and stone knots
	for y in range(top - 8, mini(bot + 8, wd.height - 1)):
		for x in range(1, wd.width - 1):
			var c := Vector2i(x, y)
			if not owns(c):
				continue
			var t := Tiles.SOIL
			var n := body.get_noise_2d(x * 0.7, y * 1.4)
			if n > 0.3:
				t = Tiles.CLAY
			elif knots.get_noise_2d(x, y) > 0.5:
				t = Tiles.ROCK
			put(wd, c, t)
	# 2. grottoes: round caverns scattered by rejection sampling, fungus floors, mushrooms, honeydew
	grottoes.clear()
	lakes.clear()
	var placed: Array[Vector3] = []
	var tries := 0
	while placed.size() < 9 and tries < 300:
		tries += 1
		var rx := rng.randf_range(4.0, 7.5)
		var ry := rng.randf_range(2.6, 4.0)
		var x := rng.randf_range(rx + 3, wd.width - rx - 3)
		var y := rng.randf_range(top + 8, bot - 8)
		var ok := true
		for q in placed:
			if Vector2(x, y).distance_to(Vector2(q.x, q.y)) < q.z + rx + 6.0:
				ok = false
		if not ok:
			continue
		placed.append(Vector3(x, y, rx))
		_grotto(wd, rng, Vector2(x, y), rx, ry, placed.size() % 3 == 0)
	# 3. mycelium cords: wandering fiber strands linking neighbouring grottoes
	for i in range(1, placed.size()):
		var a := Vector2(placed[i - 1].x, placed[i - 1].y)
		var b := Vector2(placed[i].x, placed[i].y)
		var p := a
		for k in 80:
			var d := b - p
			if d.length() < 1.5:
				break
			p += d.normalized() + Vector2(rng.randf_range(-0.8, 0.8), rng.randf_range(-0.6, 0.6))
			var c := Vector2i(p.round())
			if owns(c) and wd.get_tile(c) != Tiles.AIR and wd.get_tile(c) != Tiles.FUNGUS:
				put(wd, c, Tiles.ROOT)

## One grotto: a lumpy dome with a flat fungus floor. `lake`: its lower part starts flooded.
func _grotto(wd: WorldData, rng: RandomNumberGenerator, ctr: Vector2, rx: float, ry: float, lake: bool) -> void:
	var h1 := rng.randf_range(0.06, 0.16)
	var p1 := rng.randf() * TAU
	var floor_y := int(ctr.y + ry * 0.7)
	var cells: Array[Vector2i] = []
	for y in range(int(ctr.y - ry) - 2, floor_y + 1):
		for x in range(int(ctr.x - rx) - 2, int(ctr.x + rx) + 3):
			var c := Vector2i(x, y)
			if not owns(c):
				continue
			var v := Vector2(x - ctr.x, y - ctr.y)
			var wob := 1.0 + h1 * sin(v.angle() * 3.0 + p1)
			if Vector2(v.x / rx, v.y / ry).length() / wob <= 1.0:
				put(wd, c, Tiles.AIR)
				cells.append(c)
	if cells.is_empty():
		return
	grottoes.append(Vector2i(ctr.round()))
	# fungus beds on the floor, two deep, and mycelium creeping a little up the walls
	for c in cells:
		var below := c + Vector2i(0, 1)
		if wd.get_tile(below) != Tiles.AIR and owns(below):
			put(wd, below, Tiles.FUNGUS)
			if rng.randf() < 0.6:
				put(wd, below + Vector2i(0, 1), Tiles.FUNGUS)
			if not lake and rng.randf() < 0.22:
				add_decor("mushroom", c, {"h": rng.randf_range(0.8, 2.4), "w": rng.randf_range(0.7, 1.4), "hue": rng.randf()})
		var above := c + Vector2i(0, -1)
		if wd.get_tile(above) not in [Tiles.AIR, Tiles.FUNGUS] and owns(above) and rng.randf() < 0.3:
			put(wd, above, Tiles.ORE_SUGAR)   # honeydew crust dripping from the ceiling
	if lake:
		for c in cells:
			if c.y >= int(ctr.y):
				lakes.append(c)
