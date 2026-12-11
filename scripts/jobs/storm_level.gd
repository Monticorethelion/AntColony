class_name JobsStormLevel
extends RefCounted
## The jobs demo level, Lemmings-style: one screen, one colony, two threats, no stored dirt.
##  - A storm will pour into the nest: rain runs down a funnel-shaped crater into the open shaft,
##    and the west slope's runoff also finds an old root crack that drips straight onto the brood.
##  - A raider beetle will come up the east burrow for the sugar store. Its tunnel dips through a
##    U-shaped hollow, lower than the hall floor; only a thin sill of earth keeps the hall's water
##    from running into it.
## The store holds no dirt, so every wall has to be dug for first. There is no single answer:
##  - wall both inlets (dig dirt first) and hold the tunnel with guards;
##  - cut the sill: the hall drains into the raider's hollow and the flood turns the beetle back,
##    and the spoil from the cut is the dirt for a wall;
##  - cut the long spillway west into the old sinkhole and guard the store;
##  - carry the brood up to dry ground and ride the flood out.
## Nothing is pre-solved: every fix comes from the player's orders.

const W := 28
const H := 40
const SURFACE := 10

const SHAFT_X0 := 12
const SHAFT_X1 := 13
const SHAFT_TOP := 10         ## first open row of the shaft (crater lip)
const CHAMBER := Rect2i(6, 17, 14, 5)     ## x 6..19, rows 17..21; floor is row 22
const FLOOR_Y := 21                       ## row ants stand on in the chamber
const BROOD_CELLS: Array[Vector2i] = [Vector2i(9, 21), Vector2i(10, 21), Vector2i(11, 21)]
const DEPOT := Vector2i(16, 21)
const REST := Vector2i(9, 21)             ## where idle ants rest (west end of the hall, by the brood)
const CRACK_X := 7                        ## the old root crack: a 1-wide channel down from the slope
const CRACK_BOTTOM := 11                  ## ...then it jogs east and drops into the hall roof
const CRACK_BEND: Array[Vector2i] = [Vector2i(8, 11), Vector2i(8, 12), Vector2i(8, 13), Vector2i(8, 14),
	Vector2i(8, 15), Vector2i(8, 16)]
## The raider's tunnel: out of the hall (one step up over the sill), down a leg, under a clay core
## through a one-cell-high trough, and up the far leg to the burrow.
const EXIT := Rect2i(20, 19, 2, 2)        ## x 20..21, rows 19..20 (its floor is the sill)
const SILL: Array[Vector2i] = [Vector2i(20, 21), Vector2i(21, 21)]
const DOWN_LEG := Rect2i(22, 19, 2, 6)    ## x 22..23, rows 19..24
const CORE := Rect2i(24, 19, 1, 6)        ## x 24, rows 19..24: solid
const TROUGH := Rect2i(22, 25, 5, 1)      ## x 22..26, row 25 (floor row 26): the low point
const UP_LEG := Rect2i(25, 19, 2, 6)      ## x 25..26, rows 19..24
const BURROW := Vector2i(26, 20)          ## where the raider comes from
const EAST_TUNNEL := Rect2i(20, 19, 7, 7) ## bounding box of the raider's tunnel
const SPILL_X0 := 3                       ## spillway: earth between the chamber and the sinkhole
const SPILL_X1 := 5
const SPILL_Y0 := 20
const SPILL_Y1 := 21
const SINK_X0 := 1                        ## an old sinkhole that falls into the cave
const SINK_X1 := 2
const SINK_TOP := 18
const CAVE_TOP := 29

static func ground_row(x: int) -> int:
	# a crater that funnels runoff into the shaft (x 12..14)
	var d := absf(x - 13.0)
	if d <= 1.5:
		return SHAFT_TOP
	return clampi(SURFACE - int((d - 1.5) / 2.6) - 1, 5, SURFACE)

static func build() -> WorldData:
	var wd := WorldData.new(W, H, SURFACE)
	var n := FastNoiseLite.new()
	n.seed = 21
	n.frequency = 0.16
	for y in H:
		for x in W:
			var c := Vector2i(x, y)
			var t := Tiles.SOIL
			if x == 0 or x == W - 1 or y == H - 1:
				t = Tiles.BEDROCK
			elif y < ground_row(x):
				t = Tiles.AIR
			elif n.get_noise_2d(x, y) > 0.3 and y > SURFACE + 2:
				t = Tiles.CLAY
			elif y > CAVE_TOP + 6 and n.get_noise_2d(x * 1.7, y) > 0.0:
				t = Tiles.ROCK
			wd.tiles[wd.idx(c)] = t
	# shaft from the crater down into the chamber
	_box(wd, SHAFT_X0, SHAFT_TOP, SHAFT_X1, CHAMBER.position.y - 1, Tiles.AIR)
	_box(wd, CHAMBER.position.x, CHAMBER.position.y, CHAMBER.end.x - 1, CHAMBER.end.y - 1, Tiles.AIR)
	# a domed roof: knock the top corners back in so the chamber reads as a dug hall
	for c in [Vector2i(6, 17), Vector2i(6, 18), Vector2i(7, 17), Vector2i(19, 17), Vector2i(18, 17), Vector2i(19, 18)]:
		wd.tiles[wd.idx(c)] = Tiles.SOIL
	# the root crack: an old root rotted away, leaving a thin channel from the west slope to the roof
	for c in crack_cells():
		wd.tiles[wd.idx(c)] = Tiles.AIR
	# the raider's U-tunnel (the sill under the exit stays plain soil: two quick bites open it)
	for r in [EXIT, DOWN_LEG, TROUGH, UP_LEG]:
		_box(wd, r.position.x, r.position.y, r.end.x - 1, r.end.y - 1, Tiles.AIR)
	# the hollow and the crack are lined with clay (old water courses): water stands in them rather
	# than soaking away, which is what makes them work as a moat / a leak
	var lined: Array[Vector2i] = crack_cells()
	for r in [DOWN_LEG, TROUGH, UP_LEG]:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				lined.append(Vector2i(x, y))
	for c in lined:
		for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.UP]:
			var nb: Vector2i = c + d
			if wd.in_bounds(nb) and wd.tiles[wd.idx(nb)] == Tiles.SOIL:
				wd.tiles[wd.idx(nb)] = Tiles.CLAY
	for c in SILL:
		wd.tiles[wd.idx(c)] = Tiles.SOIL
	_box(wd, CORE.position.x, CORE.position.y, CORE.position.x, CORE.end.y - 1, Tiles.CLAY)
	# the spillway route is plain earth with a clay core, so it takes a crew a little while
	for y in range(SPILL_Y0, SPILL_Y1 + 1):
		for x in range(SPILL_X0, SPILL_X1 + 1):
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.CLAY if x == 4 else Tiles.SOIL
	# the old cave: a wide, irregular void well below the nest
	var cn := FastNoiseLite.new()
	cn.seed = 5
	cn.frequency = 0.22
	for y in range(CAVE_TOP, H - 2):
		for x in range(2, W - 3):
			var e := Vector2((x - 12.5) / 11.0, (y - 32.5) / 3.6)
			if e.length() + cn.get_noise_2d(x, y) * 0.28 < 1.0:
				wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.AIR
	# the sinkhole: a narrow natural shaft from just beside the nest down into the cave
	_box(wd, SINK_X0, SINK_TOP, SINK_X1, 33, Tiles.AIR)
	_box(wd, SINK_X0, 31, 6, 33, Tiles.AIR)
	# a few roots near the surface for texture (they're never in the way)
	for c in [Vector2i(3, 11), Vector2i(23, 10), Vector2i(19, 12)]:
		wd.tiles[wd.idx(c)] = Tiles.ROOT
	for i in wd.flags.size():
		wd.flags[i] |= WorldData.FLAG_DISCOVERED
	return wd

static func _box(wd: WorldData, x0: int, y0: int, x1: int, y1: int, t: int) -> void:
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			wd.tiles[wd.idx(Vector2i(x, y))] = t

## Wall cells that seal the shaft at the crater lip.
static func seal_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for x in range(SHAFT_X0, SHAFT_X1 + 1):
		out.append(Vector2i(x, SHAFT_TOP))
	return out

## The shaft's bottom row, where it opens into the hall roof (the short climb for builders).
static func shaft_foot_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for x in range(SHAFT_X0, SHAFT_X1 + 1):
		out.append(Vector2i(x, CHAMBER.position.y - 1))
	return out

## Cells to mark for the spillway (row by row, chamber side first).
static func spill_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in range(SPILL_Y0, SPILL_Y1 + 1):
		for x in range(SPILL_X1, SPILL_X0 - 1, -1):
			out.append(Vector2i(x, y))
	return out

static func crack_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in range(ground_row(CRACK_X), CRACK_BOTTOM + 1):
		out.append(Vector2i(CRACK_X, y))
	out.append_array(CRACK_BEND)
	return out

## Ways water gets into the hall. Each has "cuts": sets of cells that, all walled, shut it.
static func inlets() -> Array:
	var shaft: Array = []
	for y in range(SHAFT_TOP, CHAMBER.position.y):
		var row: Array[Vector2i] = []
		for x in range(SHAFT_X0, SHAFT_X1 + 1):
			row.append(Vector2i(x, y))
		shaft.append(row)
	var crack: Array = []
	for c in crack_cells():
		crack.append([c])
	return [{"name": "shaft", "cuts": shaft}, {"name": "crack", "cuts": crack}]
