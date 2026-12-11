class_name JobsStormLevel
extends RefCounted
## The jobs demo level, Lemmings-style: one screen, one colony, two threats.
##  - A storm will pour into the open nest shaft (a funnel-shaped crater feeds it).
##  - A raider beetle will come up the east burrow, past the brood, for the sugar store.
## The answer is a job split: builders wall the shaft top, diggers cut a spillway from
## the chamber floor into an old sinkhole that falls to the cave, guards hold a rally flag in the
## east tunnel. Nothing is pre-solved: every fix comes from the player's orders.

const W := 28
const H := 40
const SURFACE := 10

const SHAFT_X0 := 12
const SHAFT_X1 := 14
const SHAFT_TOP := 10         ## first open row of the shaft (crater lip)
const CHAMBER := Rect2i(8, 17, 14, 5)     ## x 8..21, rows 17..21; floor is row 22
const FLOOR_Y := 21                       ## row ants stand on in the chamber
const BROOD_CELLS: Array[Vector2i] = [Vector2i(18, 21), Vector2i(19, 21), Vector2i(20, 21)]
const DEPOT := Vector2i(16, 21)
const EAST_TUNNEL := Rect2i(22, 20, 4, 2) ## x 22..25, rows 20..21
const BURROW := Vector2i(25, 21)          ## where the raider comes from
const SPILL_X0 := 4                       ## spillway: earth between the chamber and the sinkhole
const SPILL_X1 := 7
const SPILL_Y0 := 20
const SPILL_Y1 := 21
const SINK_X0 := 2                        ## an old sinkhole that falls into the cave
const SINK_X1 := 3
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
	for c in [Vector2i(8, 17), Vector2i(9, 17), Vector2i(8, 18), Vector2i(21, 17), Vector2i(20, 17), Vector2i(21, 18)]:
		wd.tiles[wd.idx(c)] = Tiles.SOIL
	_box(wd, EAST_TUNNEL.position.x, EAST_TUNNEL.position.y, EAST_TUNNEL.end.x - 1, EAST_TUNNEL.end.y - 1, Tiles.AIR)
	# the spillway route is plain earth with a clay core, so it takes a crew a little while
	for y in range(SPILL_Y0, SPILL_Y1 + 1):
		for x in range(SPILL_X0, SPILL_X1 + 1):
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.CLAY if x == 5 else Tiles.SOIL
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

## Cells to mark for the spillway (row by row, chamber side first).
static func spill_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in range(SPILL_Y0, SPILL_Y1 + 1):
		for x in range(SPILL_X1, SPILL_X0 - 1, -1):
			out.append(Vector2i(x, y))
	return out
