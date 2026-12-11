class_name SliceWorld
extends RefCounted
## The vertical slice's world: Rootweave Loam from the surface down to the first deep layer.
## Built with the evolution piece's Biomes (Rootweave over Rustvein, wavy borders, root systems, nectar
## pools, garden caves), then stamped with the slice's progression structure:
##   rows 12..16   nest mouth (a narrow neck you can seal against rain) and the nest hall
##   rows 16..19   stockpile galleries either side of the hall (carved by the Economy piece)
##   rows 17..25   starter shaft down to the brood chamber (queen + niches) on its right
##   rows 26..35   soft loam with a clay lens and sugar crumbs: the first dig (Mandibles I cost)
##   rows 36..37   SLATE SHELF: full-width rock band (needs Mandibles I) - the first hard band
##   rows 38..45   a sealed crystal cave right under it (DigCaveBreach): iron, sugar, roots, amber
##   rows 46..71   deep Rootweave: pebble beds (stone), roots (fiber), iron seams, nectar pools, a garden,
##                 plus DigDeposits' per-stratum ore pockets (iron, amber, sugar; richer deeper)
##   rows 72..73   AMBER SEAM: full-width amber band (needs Mandibles II) - the slice's deep gate
##   rows 74..94   Rustvein Caverns, the first deep layer (reaching it completes the slice)

const W := 60
const H := 96
const SURFACE := 12
const NEST := Vector2i(30, 14)
const NECK_X := Vector2i(29, 31)          ## open columns of the nest mouth (3 wide: one seal closes it)
const SHAFT_X := 30                       ## starter shaft is SHAFT_X .. SHAFT_X + 1
const SHAFT_END := 25
const CHAMBER := Rect2i(34, 22, 13, 4)    ## brood chamber interior (BroodChamber.carve)
const BROOD_EXIT := Vector2i(32, 25)
const BAND := 36                          ## slate shelf rows BAND, BAND + 1
const CAVE_C := Vector2(30.5, 41.6)
const CAVE_R := Vector2(9.8, 3.9)
const CAVE_FLOOR := 45
const PILLAR_X := 33
const DEEP_BAND := 72                     ## amber seam rows DEEP_BAND, DEEP_BAND + 1
const GOAL_ROW := 75                      ## first row of Rustvein proper: digging here ends the slice
const BURROW := Vector2i(3, 11)           ## raider beetles come in along the surface from here
const GARDENS := [Vector2i(12, 28), Vector2i(47, 55), Vector2i(13, 63)]

## Strata names/tints for the depth HUD and the terrain shader (tiles below the surface).
const BANDS := [
	[0, "Rootweave Loam", Color(0.5, 0.45, 0.4), Color("5e4434")],
	[24, "Rootweave Deeps", Color(0.55, 0.47, 0.39), Color("8a6a40")],
	[60, "Rustvein Caverns", Color(0.66, 0.38, 0.32), Color("a0452e")],
]

var world: WorldData
var hollow := {}        ## cave cells (AIR in the world) -> tile painted over them while sealed
var disguise := {}      ## solid cave features -> plain earth painted while sealed
var roof: Array[Vector2i] = []
var cave_spots: Array[Vector2i] = []   ## one tile per cave deposit (tap marks its vein)

func build(seed_val := 1337) -> WorldData:
	var rw: RootweaveBiome = Biomes.all()[0]
	rw.garden_sites.clear()
	for g in GARDENS:
		rw.garden_sites.append(g)
	rw.avoid_x = Vector2i(22, 38)
	var wd := Biomes.generate(seed_val, W, H, SURFACE)
	world = wd
	_nest(wd)
	_first_dig(wd)
	_shelf(wd)
	_carve_cave(wd)
	_deep(wd)
	_deep_band(wd)
	return wd

func _put(wd: WorldData, c: Vector2i, t: int) -> void:
	if c.x > 0 and c.x < wd.width - 1 and c.y >= 0 and c.y < wd.height - 1:
		wd.tiles[wd.idx(c)] = t

# ------------------------------------------------------------------ nest

func _nest(wd: WorldData) -> void:
	# narrow the generator's 7-wide nest mouth to a 3-wide neck (sealable in one go)
	for y in range(SURFACE, SURFACE + 2):
		for x in range(NEST.x - 3, NEST.x + 4):
			var open := x >= NECK_X.x and x <= NECK_X.y
			_put(wd, Vector2i(x, y), Tiles.AIR if open else Tiles.SOIL)
	# hall (the Economy piece carves it too; carving here keeps nav/fog right from the start)
	for y in range(NEST.y, NEST.y + 3):
		for x in range(NEST.x - 3, NEST.x + 4):
			_put(wd, Vector2i(x, y), Tiles.AIR)
	# starter shaft down to the brood chamber
	for y in range(NEST.y + 3, SHAFT_END + 1):
		for x in [SHAFT_X, SHAFT_X + 1]:
			_put(wd, Vector2i(x, y), Tiles.AIR)
	# keep the chamber walls and the ground around the shaft plain earth (no locked roots in the way)
	for y in range(NEST.y, BAND):
		for x in range(25, 49):
			var t := wd.get_tile(Vector2i(x, y))
			if Tiles.tier(t) > 0 and t != Tiles.BEDROCK:
				_put(wd, Vector2i(x, y), Tiles.SOIL)
	BroodChamber.carve(wd, CHAMBER, Tiles.CLAY)
	for x in range(SHAFT_X + 2, CHAMBER.position.x + 1):
		for y in [CHAMBER.end.y - 2, CHAMBER.end.y - 1]:
			_put(wd, Vector2i(x, y), Tiles.AIR)

## The first dig: loam with a clay lens right where the shaft goes, sugar crumbs either side.
func _first_dig(wd: WorldData) -> void:
	for y in range(27, 31):
		for x in range(27, 35):
			var d := Vector2((x - 30.5) / 4.2, (y - 28.6) / 1.9).length()
			if d < 1.0:
				_put(wd, Vector2i(x, y), Tiles.CLAY)
	for c in [Vector2i(23, 22), Vector2i(24, 22), Vector2i(23, 23), Vector2i(24, 23), Vector2i(25, 23),
			Vector2i(37, 31), Vector2i(38, 31), Vector2i(38, 32), Vector2i(39, 32)]:
		_put(wd, c, Tiles.ORE_SUGAR)

# ------------------------------------------------------------------ hard band + hidden cave

func _shelf(wd: WorldData) -> void:
	for y in [BAND, BAND + 1]:
		for x in range(1, wd.width - 1):
			_put(wd, Vector2i(x, y), Tiles.ROCK)
	for x in [9, 17, 22, 40, 45, 52]:
		_put(wd, Vector2i(x, BAND + 1), Tiles.ORE_IRON)
	# the soil right above the shelf stays soil so the band reads as one clean layer
	for x in range(1, wd.width - 1):
		var c := Vector2i(x, BAND - 1)
		if wd.get_tile(c) == Tiles.ROCK:
			_put(wd, c, Tiles.SOIL)

## A sealed hollow right under the shelf: AIR in the world from the start, hidden by DigCaveBreach
## until the shelf above it is bitten through, lined with deposits worth hauling.
func _carve_cave(wd: WorldData) -> void:
	var n := FastNoiseLite.new()
	n.seed = 5
	n.frequency = 0.25
	# plain earth around it so its deposits are the only treasure in sight
	for y in range(BAND + 2, CAVE_FLOOR + 3):
		for x in range(17, 45):
			var c := Vector2i(x, y)
			var t := wd.get_tile(c)
			if Tiles.tier(t) > 0 or t == Tiles.ORE_SUGAR or t == Tiles.AIR:
				_put(wd, c, Tiles.CLAY if (x + y) % 3 == 0 else Tiles.SOIL)
	for y in range(BAND + 2, CAVE_FLOOR + 1):
		for x in range(18, 44):
			var d := Vector2((x - CAVE_C.x) / CAVE_R.x, (y - CAVE_C.y) / CAVE_R.y).length()
			if d + n.get_noise_2d(x, y) * 0.16 < 1.0 or (y == BAND + 2 and absi(x - 30) <= 4):
				var c := Vector2i(x, y)
				hollow[c] = wd.get_tile(c)
				_put(wd, c, Tiles.AIR)
	for x in range(25, 37):
		if hollow.has(Vector2i(x, BAND + 2)):
			roof.append(Vector2i(x, BAND + 1))
	# a rock pillar under the breach: the crew's ladder down into the cave
	for y in range(BAND + 3, CAVE_FLOOR + 1):
		var c := Vector2i(PILLAR_X, y)
		disguise[c] = hollow.get(c, Tiles.SOIL)
		hollow.erase(c)
		_put(wd, c, Tiles.ROCK)
	var iron_l: Array[Vector2i] = []
	var iron_r: Array[Vector2i] = []
	var roots: Array[Vector2i] = []
	var amber: Array[Vector2i] = []
	for c: Vector2i in _wall_cells(wd):
		if c.y <= BAND + 1 or c.x == PILLAR_X or wd.get_tile(c) == Tiles.ORE_IRON:
			continue
		var t := -1
		if c.y > CAVE_FLOOR and c.x >= 25 and c.x <= 36:
			t = Tiles.ROCK
		elif c.x <= 23 and c.y >= 42 and iron_l.size() < 5:
			t = Tiles.ORE_IRON
			iron_l.append(c)
		elif c.x >= 38 and c.y >= 42 and iron_r.size() < 4:
			t = Tiles.ORE_IRON
			iron_r.append(c)
		elif c.x >= 40 and c.y >= 40 and amber.size() < 2:
			t = Tiles.ORE_AMBER
			amber.append(c)
		elif c.y <= BAND + 2 and (c.x <= 25 or c.x >= 36):
			t = Tiles.ROOT
			roots.append(c)
		elif c.y <= 41 and (c.x <= 23 or c.x >= 37) and (c.x * 7 + c.y * 3) % 4 != 0:
			t = Tiles.ORE_SUGAR
		if t >= 0:
			if t == Tiles.ROCK:
				disguise[c] = wd.get_tile(c)
			_put(wd, c, t)
	for group: Array[Vector2i] in [iron_r, iron_l, roots]:
		if not group.is_empty():
			cave_spots.append(group[0])
	if not amber.is_empty():
		cave_spots.append(amber[0])

func _wall_cells(wd: WorldData) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var seen := {}
	for c: Vector2i in hollow:
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nc := c + d
			if not seen.has(nc) and not hollow.has(nc) and wd.is_solid(nc):
				seen[nc] = true
				out.append(nc)
	out.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y > b.y if a.y != b.y else a.x < b.x)
	return out

# ------------------------------------------------------------------ deep Rootweave + deep gate

## Every layer gets something worth glinting at: iron seams, stone beds and amber lures deep down.
func _deep(wd: WorldData) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4711
	var seams := [Vector2i(8, 50), Vector2i(41, 52), Vector2i(24, 57), Vector2i(50, 61), Vector2i(17, 66), Vector2i(36, 68)]
	for s: Vector2i in seams:
		var p := s
		for k in rng.randi_range(5, 8):
			_put(wd, p, Tiles.ORE_IRON)
			if rng.randf() < 0.5:
				_put(wd, p + Vector2i(0, 1), Tiles.ORE_IRON)
			p += Vector2i(1, rng.randi_range(-1, 1))
	# pebble beds (stone) along the way down
	# (dense enough that Mandibles II's 30 stone is a few minutes of digging, not a hunt)
	for s: Vector2i in [Vector2i(28, 49), Vector2i(31, 58), Vector2i(26, 64), Vector2i(37, 53)]:
		for dy in range(-1, 2):
			for dx in range(-4, 5):
				if absi(dx) == 4 and dy != 0 or rng.randf() < 0.25:
					continue
				var c := s + Vector2i(dx, dy)
				if wd.get_tile(c) in [Tiles.SOIL, Tiles.CLAY]:
					_put(wd, c, Tiles.ROCK)
	# sugar crumbs so food keeps coming
	for s: Vector2i in [Vector2i(20, 48), Vector2i(44, 47), Vector2i(34, 54), Vector2i(10, 58)]:
		for k in 4:
			var c := s + Vector2i(rng.randi_range(-1, 2), rng.randi_range(0, 1))
			if wd.get_tile(c) in [Tiles.SOIL, Tiles.CLAY]:
				_put(wd, c, Tiles.ORE_SUGAR)
	# amber lures (need Mandibles II)
	for c in [Vector2i(14, 54), Vector2i(15, 54), Vector2i(45, 63), Vector2i(46, 64)]:
		_put(wd, c, Tiles.ORE_AMBER)
	# every stratum's own deposits (DigDeposits: richer and worth more the deeper they lie), kept off
	# the main shaft line, the gardens, the cave and the gates so the progression structure holds
	DigDeposits.enrich(wd, CAVE_FLOOR + 4, wd.height - 2, 2, W - 3, 4713, _keep_out, BANDS)

func _keep_out(c: Vector2i) -> bool:
	if c.x >= SHAFT_X - 3 and c.x <= SHAFT_X + 4:
		return true   # the shaft every player (and the pacing bot) digs straight down
	if c.y >= DEEP_BAND - 1 and c.y <= DEEP_BAND + 2:
		return true   # the amber seam gate stays a clean band
	for g: Vector2i in GARDENS:
		if Vector2(c - g).length() < 6.0:
			return true
	return false

func _deep_band(wd: WorldData) -> void:
	for y in [DEEP_BAND, DEEP_BAND + 1]:
		for x in range(1, wd.width - 1):
			_put(wd, Vector2i(x, y), Tiles.ORE_AMBER)
	# Rustvein's caverns must not reach above the amber seam (the gate has to seal)
	for x in range(1, wd.width - 1):
		var c := Vector2i(x, DEEP_BAND - 1)
		if wd.get_tile(c) == Tiles.AIR:
			_put(wd, c, Tiles.CLAY)
	# ...and right under it, a first Rustvein hall with iron-crusted walls to break into
	var n := FastNoiseLite.new()
	n.seed = 9
	n.frequency = 0.2
	for y in range(DEEP_BAND + 3, DEEP_BAND + 9):
		for x in range(20, 42):
			var d := Vector2((x - 31.0) / 10.0, (y - (DEEP_BAND + 6.0)) / 3.0).length()
			if d + n.get_noise_2d(x, y) * 0.2 < 1.0:
				_put(wd, Vector2i(x, y), Tiles.AIR)
			elif d < 1.45 and wd.get_tile(Vector2i(x, y)) != Tiles.AIR:
				# Rustvein's riches crust the hall: iron seams with pale clay lenses between them
				# (both pay double in Rustvein: BiomeYield)
				_put(wd, Vector2i(x, y), Tiles.CLAY if (x * 3 + y) % 5 == 0 else Tiles.ORE_IRON)
