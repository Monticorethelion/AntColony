class_name SliceWorld
extends RefCounted
## The main game's world: from the surface down through five biomes to the Heart of the Earth.
## Built with the evolution piece's Biomes (Rootweave, Rustvein, Amberdeep, Sporelight Grottoes, Cinder
## Mantle; wavy borders, each biome's own formations), then stamped with the progression structure.
## Every biome sits behind a full-width GATE band that needs the next Mandibles tier:
##   rows 12..16   nest mouth (a narrow neck you can seal against rain) and the nest hall
##   rows 16..19   stockpile galleries either side of the hall (carved by the Economy piece)
##   rows 17..25   starter shaft down to the brood chamber (queen + niches) on its right
##   rows 26..35   soft loam with a clay lens and sugar crumbs: the first dig (Mandibles I cost)
##   rows 36..37   SLATE SHELF (rock, Mandibles I) - the first hard band
##   rows 38..45   a sealed crystal cave right under it (DigCaveBreach): iron, sugar, roots, amber
##   rows 46..71   deep Rootweave: pebble beds, roots, iron seams, nectar pools, a garden, ore pockets
##   rows 72..73   AMBER SEAM (Mandibles II)
##   rows 74..163  Rustvein Caverns: iron (double here) and clay, wide caverns, a flooded cave
##   rows 164..165 GNEISS WALL (granite, Mandibles III)
##   rows 166..253 Amberdeep Hollows: amber (double here) geodes and resin rivers in pale rock
##   rows 254..255 BASALT SILL (Mandibles IV)
##   rows 256..343 Sporelight Grottoes: fungus and fiber (double here), glowing mushroom grottoes, lakes
##   rows 344..345 OBSIDIAN CRUST (Mandibles V)
##   rows 346..479 Cinder Mantle: iron and stone (double here) in lava-lit basalt, the Ember Geode vault
##   rows 480..    the deep world (SliceDeepBands / SliceDeepGen): ten more bands behind Mandibles VI..XV,
##                 generated in chunks ahead of the dig, down to the Heart of the Earth at row ~5905
## Off the main shaft line every band also holds sealed pockets (hidden hollows lined with that band's
## riches, broken open like the crystal cave: `pockets`) and open side caves to dig over to.
## All x positions of the opening are the original 60-wide slice's plus OX (the world grew wider).

const W := 72
const H := 480
const OX := 6                             ## the opening's columns moved right by this when the world widened
const SURFACE := 12
const NEST := Vector2i(30 + OX, 14)
const NECK_X := Vector2i(29 + OX, 31 + OX)  ## open columns of the nest mouth (3 wide: one seal closes it)
const SHAFT_X := 30 + OX                  ## starter shaft is SHAFT_X .. SHAFT_X + 1
const SHAFT_END := 25
const CHAMBER := Rect2i(34 + OX, 22, 13, 4)    ## brood chamber interior (BroodChamber.carve)
const BROOD_EXIT := Vector2i(32 + OX, 25)
const BAND := 36                          ## slate shelf rows BAND, BAND + 1
const CAVE_C := Vector2(30.5 + OX, 41.6)
const CAVE_R := Vector2(9.8, 3.9)
const CAVE_FLOOR := 45
const PILLAR_X := 33 + OX
const DEEP_BAND := 72                     ## amber seam rows DEEP_BAND, DEEP_BAND + 1
const GOAL_ROW := 75                      ## first row of Rustvein proper: the first deep layer reached
const BURROW := Vector2i(3, 11)           ## raider beetles come in along the surface from here
const GARDENS := [Vector2i(12 + OX, 28), Vector2i(47 + OX, 55), Vector2i(13 + OX, 63)]

## Gate bands, top to bottom: [first row, tile, Mandibles tier]. Each is two rows, full width.
const GATES := [[BAND, Tiles.ROCK, 1], [DEEP_BAND, Tiles.ORE_AMBER, 2], [164, Tiles.GRANITE, 3],
	[254, Tiles.BASALT, 4], [344, Tiles.OBSIDIAN, 5]]
## Arrival rows: the first dug tile at or below a row "reaches" that layer (banner + card):
## [row, Biomes index, card title, card line]. The last one is the end of the dig.
const LAYERS := [
	[GOAL_ROW, 1, "FIRST DEEP LAYER REACHED", "Rustvein Caverns: iron crusts every wall"],
	[167, 2, "AMBERDEEP HOLLOWS", "Amber geodes in pale rock: amber pays double"],
	[257, 3, "SPORELIGHT GROTTOES", "Fungus forests and hidden lakes"],
	[347, 4, "CINDER MANTLE", "Lava light below: iron and stone pay double"],
]
const HEART_C := Vector2(36.0, 463.0)     ## the Ember Geode, the Mantle's great vault (the Heart is at the core now)
const HEART_R := Vector2(13.0, 6.0)

## Strata names/tints for the depth HUD and the terrain shader (tiles below the surface); the 5th
## entry picks the terrain shader's band look (0 plain, 1 sediment, 2 seams, 3 molten veins); the 6th its
## biome light (Strata.look_image: amber resin glow, sporelight mycelium, lava light).
const BANDS := [
	[0, "Rootweave Loam", Color(0.5, 0.45, 0.4), Color("5e4434"), 0],
	[24, "Rootweave Deeps", Color(0.55, 0.47, 0.39), Color("8a6a40"), 1],
	[60, "Rustvein Caverns", Color(0.66, 0.38, 0.32), Color("a0452e"), 2, "rust"],
	[152, "Amberdeep Hollows", Color(0.62, 0.52, 0.42), Color("c08a30"), 0, "amber"],
	[242, "Sporelight Grottoes", Color(0.42, 0.56, 0.54), Color("3f9a78"), 1, "spore"],
	[332, "Cinder Mantle", Color(0.62, 0.36, 0.32), Color("d0502a"), 3, "lava"],
]

var world: WorldData
var hollow := {}        ## cave cells (AIR in the world) -> tile painted over them while sealed
var disguise := {}      ## solid cave features -> plain earth painted while sealed
var roof: Array[Vector2i] = []
var cave_spots: Array[Vector2i] = []   ## one tile per cave deposit (tap marks its vein)
## Sealed pockets deeper down (each breaks open like the crystal cave): {hollow, disguise, label, heart}
var pockets: Array[Dictionary] = []
var lakes: Array[Vector2i] = []        ## open cells that start full of water (aquifers; main fills them)
var _protect: Array[Rect2i] = []       ## pocket/lake areas the deposit scatter leaves alone

func build(seed_val := 1337) -> WorldData:
	Biomes.reset([RootweaveBiome.new(), RustveinBiome.new(), AmberdeepBiome.new(), GrottoBiome.new(), EmberBiome.new()])
	Biomes.build_blend = false   # TerrainView tints by Strata rows; the per-cell blend is never read here
	Biomes.max_amp = 1.5         # borders wave a little either side of their gate, not a dozen rows
	var bl := Biomes.all()
	var rw: RootweaveBiome = bl[0]
	rw.garden_sites.clear()
	for g in GARDENS:
		rw.garden_sites.append(g)
	rw.avoid_x = Vector2i(22 + OX, 38 + OX)
	# biome bands line up with the gates: each biome starts two rows under its gate band
	rw.bottom_depth = 62
	bl[1].top_depth = 62
	bl[1].bottom_depth = 154
	bl[2].top_depth = 154
	bl[2].bottom_depth = 244
	bl[3].top_depth = 244
	bl[3].bottom_depth = 334
	bl[4].top_depth = 334
	bl[4].bottom_depth = H - SURFACE
	var wd := Biomes.generate(seed_val, W, H, SURFACE)
	world = wd
	_nest(wd)
	_first_dig(wd)
	_shelf(wd)
	_carve_cave(wd)
	_deep(wd)
	_deep_band(wd)
	_lower_bands(wd)
	_side_caves(wd)
	_grotto_beds(wd)
	_pockets(wd)
	_heart(wd)
	DigDeposits.enrich(wd, CAVE_FLOOR + 4, wd.height - 2, 2, W - 3, 4713, _keep_out, BANDS)
	_gates(wd)
	_prune_decor(wd)
	return wd

## Formations recorded by the biomes that the stamping above buried (a gate, a pocket rind) go.
func _prune_decor(wd: WorldData) -> void:
	for b in Biomes.all():
		var keep: Array[Dictionary] = []
		for d in b.decor:
			var c: Vector2i = d["cell"]
			var ok := wd.is_solid(c) if d["kind"] == "fossil" else wd.is_open(c)
			if ok:
				keep.append(d)
		b.decor = keep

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
		for x in range(25 + OX, 49 + OX):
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
		for x in range(27 + OX, 35 + OX):
			var d := Vector2((x - 30.5 - OX) / 4.2, (y - 28.6) / 1.9).length()
			if d < 1.0:
				_put(wd, Vector2i(x, y), Tiles.CLAY)
	for c in [Vector2i(23, 22), Vector2i(24, 22), Vector2i(23, 23), Vector2i(24, 23), Vector2i(25, 23),
			Vector2i(37, 31), Vector2i(38, 31), Vector2i(38, 32), Vector2i(39, 32)]:
		_put(wd, c + Vector2i(OX, 0), Tiles.ORE_SUGAR)

# ------------------------------------------------------------------ hard band + hidden cave

func _shelf(wd: WorldData) -> void:
	for y in [BAND, BAND + 1]:
		for x in range(1, wd.width - 1):
			_put(wd, Vector2i(x, y), Tiles.ROCK)
	for x in [9, 17, 22, 40, 45, 52]:
		_put(wd, Vector2i(x + OX, BAND + 1), Tiles.ORE_IRON)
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
		for x in range(17 + OX, 45 + OX):
			var c := Vector2i(x, y)
			var t := wd.get_tile(c)
			if Tiles.tier(t) > 0 or t == Tiles.ORE_SUGAR or t == Tiles.AIR:
				_put(wd, c, Tiles.CLAY if (x + y) % 3 == 0 else Tiles.SOIL)
	for y in range(BAND + 2, CAVE_FLOOR + 1):
		for x in range(18 + OX, 44 + OX):
			# (noise sampled at the original slice's columns so the cave keeps its exact shape)
			var d := Vector2((x - CAVE_C.x) / CAVE_R.x, (y - CAVE_C.y) / CAVE_R.y).length()
			if d + n.get_noise_2d(x - OX, y) * 0.16 < 1.0 or (y == BAND + 2 and absi(x - SHAFT_X) <= 4):
				var c := Vector2i(x, y)
				hollow[c] = wd.get_tile(c)
				_put(wd, c, Tiles.AIR)
	for x in range(25 + OX, 37 + OX):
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
	for c: Vector2i in _wall_cells(wd, hollow):
		if c.y <= BAND + 1 or c.x == PILLAR_X or wd.get_tile(c) == Tiles.ORE_IRON:
			continue
		var x0 := c.x - OX   # the original slice's column
		var t := -1
		if c.y > CAVE_FLOOR and x0 >= 25 and x0 <= 36:
			t = Tiles.ROCK
		elif x0 <= 23 and c.y >= 42 and iron_l.size() < 5:
			t = Tiles.ORE_IRON
			iron_l.append(c)
		elif x0 >= 38 and c.y >= 42 and iron_r.size() < 4:
			t = Tiles.ORE_IRON
			iron_r.append(c)
		elif x0 >= 40 and c.y >= 40 and amber.size() < 2:
			t = Tiles.ORE_AMBER
			amber.append(c)
		elif c.y <= BAND + 2 and (x0 <= 25 or x0 >= 36):
			t = Tiles.ROOT
			roots.append(c)
		elif c.y <= 41 and (x0 <= 23 or x0 >= 37) and (x0 * 7 + c.y * 3) % 4 != 0:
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

## Solid cells 4-touching a hollow, bottom rows first.
func _wall_cells(wd: WorldData, cells: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var seen := {}
	for c: Vector2i in cells:
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nc := c + d
			if not seen.has(nc) and not cells.has(nc) and wd.is_solid(nc):
				seen[nc] = true
				out.append(nc)
	out.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y > b.y if a.y != b.y else a.x < b.x)
	return out

# ------------------------------------------------------------------ deep Rootweave + deep gate

## Every layer gets something worth glinting at: iron seams, stone beds and amber lures deep down.
func _deep(wd: WorldData) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4711
	var o := Vector2i(OX, 0)
	var seams := [Vector2i(8, 50), Vector2i(41, 52), Vector2i(24, 57), Vector2i(50, 61), Vector2i(17, 66), Vector2i(36, 68)]
	for s: Vector2i in seams:
		var p := s + o
		for k in rng.randi_range(5, 8):
			_put(wd, p, Tiles.ORE_IRON)
			if rng.randf() < 0.5:
				_put(wd, p + Vector2i(0, 1), Tiles.ORE_IRON)
			p += Vector2i(1, rng.randi_range(-1, 1))
	# pebble beds (stone) along the way down
	# (dense enough that Mandibles II's 30 stone is a few minutes of digging, not a hunt)
	# (+ two beds low by the shaft, so a player held up at the amber seam bites stone right there)
	for s: Vector2i in [Vector2i(28, 49), Vector2i(31, 58), Vector2i(26, 64), Vector2i(37, 53), Vector2i(23, 68), Vector2i(38, 66)]:
		for dy in range(-1, 2):
			for dx in range(-4, 5):
				if absi(dx) == 4 and dy != 0 or rng.randf() < 0.25:
					continue
				var c := s + o + Vector2i(dx, dy)
				if wd.get_tile(c) in [Tiles.SOIL, Tiles.CLAY]:
					_put(wd, c, Tiles.ROCK)
	# sugar crumbs so food keeps coming
	for s: Vector2i in [Vector2i(20, 48), Vector2i(44, 47), Vector2i(34, 54), Vector2i(10, 58)]:
		for k in 4:
			var c := s + o + Vector2i(rng.randi_range(-1, 2), rng.randi_range(0, 1))
			if wd.get_tile(c) in [Tiles.SOIL, Tiles.CLAY]:
				_put(wd, c, Tiles.ORE_SUGAR)
	# amber lures (need Mandibles II)
	for c in [Vector2i(14, 54), Vector2i(15, 54), Vector2i(45, 63), Vector2i(46, 64)]:
		_put(wd, c + o, Tiles.ORE_AMBER)

## Cells the deposit scatter leaves alone: the main shaft line, the gates, gardens, pockets, lakes.
func _keep_out(c: Vector2i) -> bool:
	if c.x >= SHAFT_X - 3 and c.x <= SHAFT_X + 4:
		return true   # the shaft every player (and the pacing bot) digs straight down
	for g: Array in GATES:
		if c.y >= int(g[0]) - 1 and c.y <= int(g[0]) + 2:
			return true   # gate bands stay clean
	for g: Vector2i in GARDENS:
		if Vector2(c - g).length() < 6.0:
			return true
	for r in _protect:
		if r.has_point(c):
			return true
	return false

func _deep_band(wd: WorldData) -> void:
	# ...right under the amber seam, a first Rustvein hall with iron-crusted walls to break into
	var n := FastNoiseLite.new()
	n.seed = 9
	n.frequency = 0.2
	for y in range(DEEP_BAND + 3, DEEP_BAND + 9):
		for x in range(20 + OX, 42 + OX):
			var d := Vector2((x - 31.0 - OX) / 10.0, (y - (DEEP_BAND + 6.0)) / 3.0).length()
			if d + n.get_noise_2d(x - OX, y) * 0.2 < 1.0:
				_put(wd, Vector2i(x, y), Tiles.AIR)
			elif d < 1.45 and wd.get_tile(Vector2i(x, y)) != Tiles.AIR:
				# Rustvein's riches crust the hall: iron seams with pale clay lenses between them
				# (both pay double in Rustvein: BiomeYield)
				_put(wd, Vector2i(x, y), Tiles.CLAY if (x * 3 + y) % 5 == 0 else Tiles.ORE_IRON)

# ------------------------------------------------------------------ the deep bands

## Amberdeep's granite body becomes pale rock (Mandibles I) with granite knots, so the gneiss wall is
## the band's real gate (a granite body would read as one locked mass behind it). The first stretch
## under each gate is kept free of open caverns, so every gate seals cleanly.
func _lower_bands(wd: WorldData) -> void:
	var knots := FastNoiseLite.new()
	knots.seed = 77
	knots.frequency = 0.13
	for y in range(int(GATES[2][0]) + 2, int(GATES[3][0])):
		for x in range(1, W - 1):
			var c := Vector2i(x, y)
			if wd.get_tile(c) == Tiles.GRANITE and knots.get_noise_2d(x, y) < 0.35:
				_put(wd, c, Tiles.ROCK)

## Fungus beds across the shaft line in the Sporelight Grottoes (Mandibles V is paid in fungus), so a
## player biting straight down meets them on the way to the obsidian crust; a few root knots too.
func _grotto_beds(wd: WorldData) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2601
	for s: Vector2i in [Vector2i(SHAFT_X - 1, 290), Vector2i(SHAFT_X + 2, 308), Vector2i(SHAFT_X, 326), Vector2i(SHAFT_X + 1, 338)]:
		for dy in range(-1, 2):
			for dx in range(-3, 4):
				if absi(dx) == 3 and dy != 0 or rng.randf() < 0.2:
					continue
				var c := s + Vector2i(dx, dy)
				if wd.get_tile(c) in [Tiles.SOIL, Tiles.CLAY]:
					_put(wd, c, Tiles.FUNGUS if (dx + dy) % 4 != 0 else Tiles.ROOT)

## The two rows of every gate (full width), with the rows touching it closed so nothing opens past it.
func _gates(wd: WorldData) -> void:
	for g: Array in GATES:
		var y0 := int(g[0])
		if y0 == BAND:
			continue   # the slate shelf is stamped by _shelf (with its iron studs)
		for y in [y0, y0 + 1]:
			for x in range(1, W - 1):
				_put(wd, Vector2i(x, y), int(g[1]))
		for x in range(1, W - 1):
			for y in [y0 - 1, y0 + 2]:
				var c := Vector2i(x, y)
				if wd.get_tile(c) == Tiles.AIR and not lakes.has(c):
					_put(wd, c, Tiles.CLAY)

## Open side caves off the shaft line in the deep bands (some flooded: aquifers), so there is always
## something to dig over to. Flooded caves get a clay rind so they hold their water.
func _side_caves(wd: WorldData) -> void:
	var gro := Biomes.by_id("grotto") as GrottoBiome
	if gro != null:
		for c in gro.lakes:
			if c.y > int(GATES[3][0]) + 3 and c.y < int(GATES[4][0]) - 2:
				lakes.append(c)
	# a flooded Rustvein cave and a flooded Amberdeep cave (water waits behind the wall)
	_lake(wd, Vector2(56, 128), 5.5, 3.0, Tiles.CLAY)
	_lake(wd, Vector2(17, 226), 5.0, 2.8, Tiles.CLAY)
	_lake(wd, Vector2(54, 300), 6.0, 3.0, Tiles.CLAY)

func _lake(wd: WorldData, ctr: Vector2, rx: float, ry: float, rind: int) -> void:
	_protect.append(Rect2i(int(ctr.x - rx) - 3, int(ctr.y - ry) - 3, int(rx * 2) + 7, int(ry * 2) + 7))
	for y in range(int(ctr.y - ry) - 2, int(ctr.y + ry) + 3):
		for x in range(int(ctr.x - rx) - 2, int(ctr.x + rx) + 3):
			var c := Vector2i(x, y)
			var d := Vector2((x - ctr.x) / rx, (y - ctr.y) / ry).length()
			if d <= 1.0:
				_put(wd, c, Tiles.AIR)
				if y >= int(ctr.y - ry * 0.2):
					lakes.append(c)
			elif d <= 1.55:
				_put(wd, c, rind)

## Sealed pockets: one or two per deep band, off the shaft line, each lined with its band's riches.
func _pockets(wd: WorldData) -> void:
	var I := Tiles.ORE_IRON
	var A := Tiles.ORE_AMBER
	var S := Tiles.ORE_SUGAR
	var F := Tiles.FUNGUS
	var R := Tiles.ROOT
	_pocket(wd, Vector2(62, 66), 4.5, 2.4, [S, R, I], Tiles.SOIL, "A sealed nectar vault", 11)
	_pocket(wd, Vector2(13, 104), 6.0, 3.0, [I, I, Tiles.CLAY], Tiles.SOIL, "A sealed iron vault", 12)
	_pocket(wd, Vector2(60, 146), 5.0, 2.6, [I, A, I], Tiles.ROCK, "A sealed iron vault", 13)
	_pocket(wd, Vector2(14, 196), 5.5, 3.2, [A, A, Tiles.GRANITE], Tiles.ROCK, "An amber geode", 14)
	_pocket(wd, Vector2(58, 236), 5.0, 2.8, [A, I, A], Tiles.ROCK, "An amber geode", 15)
	_pocket(wd, Vector2(13, 280), 5.5, 3.0, [S, F, R], Tiles.SOIL, "A honeydew vault", 16)
	_pocket(wd, Vector2(60, 326), 5.0, 2.6, [F, S, F], Tiles.CLAY, "A honeydew vault", 17)
	_pocket(wd, Vector2(14, 378), 5.5, 3.0, [I, A, I], Tiles.BASALT, "A fire-amber vault", 18)
	_pocket(wd, Vector2(58, 420), 5.5, 3.0, [A, I, A], Tiles.BASALT, "A fire-amber vault", 19)

## The Ember Geode: the Cinder Mantle's great sealed chamber (once the end of the dig; the Heart of the
## Earth now lies at the true core, SliceDeepBands.HEART_C, ~600 m down).
func _heart(wd: WorldData) -> void:
	_pocket(wd, HEART_C, HEART_R.x, HEART_R.y, [Tiles.ORE_AMBER, Tiles.ORE_IRON, Tiles.ORE_AMBER, Tiles.ORE_SUGAR],
		Tiles.BASALT, "The Ember Geode: the Mantle's hidden hoard", 23)

## One sealed pocket: plain band material around it (so no cavern touches it), a lumpy hollow (AIR in
## the world, painted over by DigCaveBreach until breached) and its walls studded with `lining`.
func _pocket(wd: WorldData, ctr: Vector2, rx: float, ry: float, lining: Array, bulk: int, label: String, seed_val: int, heart := false) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var n := FastNoiseLite.new()
	n.seed = seed_val
	n.frequency = 0.25
	var area := Rect2i(int(ctr.x - rx) - 3, int(ctr.y - ry) - 3, int(rx * 2) + 7, int(ry * 2) + 7)
	_protect.append(area)
	var cells := {}
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var c := Vector2i(x, y)
			if c.x <= 1 or c.x >= W - 2 or c.y >= wd.height - 2:
				continue
			var d := Vector2((x - ctr.x) / rx, (y - ctr.y) / ry).length() + n.get_noise_2d(x, y) * 0.18
			if d < 1.0:
				cells[c] = bulk
				_put(wd, c, Tiles.AIR)
			elif d < 1.9:
				_put(wd, c, bulk)
	# the seal paints most of the lining as plain ground; a few studs show through as a hint
	var dis := {}
	for c: Vector2i in _wall_cells(wd, cells):
		if rng.randf() < (0.75 if heart else 0.5):
			_put(wd, c, int(lining[rng.randi() % lining.size()]))
			if rng.randf() < 0.85:
				dis[c] = bulk
	pockets.append({"hollow": cells, "disguise": dis, "label": label, "heart": heart})
