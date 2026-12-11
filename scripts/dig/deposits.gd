class_name DigDeposits
extends RefCounted
## Per-stratum deposit rules, shared by the dig showcase and the slice world (SliceWorld._deep):
##  - every stratum gets its own visible deposits (pockets of ore in the bulk earth), and the deeper
##    the stratum, the bigger and more valuable the pockets (sugar crumbs up top; iron seams and amber
##    nodules lower down; big amber/iron lodes in the deepest bands);
##  - ore is also worth more the deeper it lies: each tile of sugar / iron / amber dug in stratum N
##    yields N extra pieces (install() hooks this onto WorldData.tile_dug; DigFx shows "Iron x3").
## Strata come from Strata.BANDS (depth in tiles below WorldData.surface_y), so a scene that swaps in
## its own bands gets its own richness ladder for free.

const ORES := [Tiles.ORE_SUGAR, Tiles.ORE_IRON, Tiles.ORE_AMBER]
## Bulk materials a pocket may replace (never air, other ore, roots, built walls, gardens or bedrock).
const BULK := [Tiles.SOIL, Tiles.CLAY, Tiles.ROCK, Tiles.GRANITE, Tiles.BASALT]

## Deposit recipe per stratum index: [tile, pockets per 100 tiles of earth, min size, max size].
## Pocket sizes grow with depth so deeper strata visibly hold more.
const RECIPES := [
	[[Tiles.ORE_SUGAR, 0.55, 2, 4], [Tiles.ORE_IRON, 0.2, 2, 3]],
	[[Tiles.ORE_IRON, 0.75, 3, 6], [Tiles.ORE_AMBER, 0.4, 2, 4], [Tiles.ORE_SUGAR, 0.35, 3, 5]],
	[[Tiles.ORE_IRON, 0.7, 5, 9], [Tiles.ORE_AMBER, 0.55, 3, 6], [Tiles.ORE_SUGAR, 0.25, 4, 6]],
	[[Tiles.ORE_AMBER, 0.75, 5, 10], [Tiles.ORE_IRON, 0.55, 6, 10]],
	# deeper strata of the main world (SliceWorld): grottoes (honeydew, fungus, a little amber) and the
	# mantle (fat iron lodes, fire-amber)
	[[Tiles.ORE_SUGAR, 0.6, 4, 7], [Tiles.FUNGUS, 0.5, 4, 7], [Tiles.ORE_AMBER, 0.3, 3, 5]],
	[[Tiles.ORE_IRON, 0.8, 6, 12], [Tiles.ORE_AMBER, 0.5, 4, 8]],
]

static var rich_yield := true   ## deeper strata pay extra per ore tile (see install())

## Extra pieces an ore tile dug at `row` yields (0 in the first stratum, +1 per stratum below it).
static func bonus(wd: WorldData, tile: int, row: int) -> int:
	if not rich_yield or not ORES.has(tile):
		return 0
	return clampi(Strata.band_at(float(row - wd.surface_y)), 0, 3)

## Total pieces a tile dug at `cell` drops.
static func yield_of(wd: WorldData, tile: int, cell: Vector2i) -> int:
	if not Tiles.DROP.has(tile):
		return 0
	return int(Tiles.DROP[tile][1]) + bonus(wd, tile, cell.y)

## Hook the depth bonus onto a world: call AFTER Game.setup_world (whose tile_dug handler creates the
## pickup this tops up). Safe to call more than once per world.
static func install(wd: WorldData) -> void:
	if wd.has_meta("dig_rich_yield"):
		return
	wd.set_meta("dig_rich_yield", true)
	wd.tile_dug.connect(func(c: Vector2i, old: int) -> void:
		var extra := bonus(wd, old, c.y)
		if extra <= 0 or Game.pickups == null or Game.pickups.items.is_empty():
			return
		# the pickup Game.setup_world just made for this tile is the newest one of its resource
		var res: String = Tiles.DROP[old][0]
		for i in range(Game.pickups.items.size() - 1, maxi(Game.pickups.items.size() - 4, -1), -1):
			var it: Dictionary = Game.pickups.items[i]
			if it.res == res and not it.claimed and int(it.amount) == int(Tiles.DROP[old][1]):
				it.amount = int(it.amount) + extra
				return)

## Scatter each stratum's deposits over rows [row0, row1] and columns [col0, col1].
## `keep_out(cell) -> bool` (optional) protects cells such as a shaft, a cave or a garden.
## Returns every cell that became ore.
## `bands` defaults to Strata.BANDS (pass a scene's own table if it is built before it is installed).
static func enrich(wd: WorldData, row0: int, row1: int, col0: int, col1: int, seed_val: int, keep_out := Callable(), bands: Array = []) -> Array[Vector2i]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var out: Array[Vector2i] = []
	if bands.is_empty():
		bands = Strata.BANDS
	for b in bands.size():
		var top: int = wd.surface_y + int(bands[b][0])
		var bot: int = wd.height - 2 if b + 1 >= bands.size() else wd.surface_y + int(bands[b + 1][0]) - 1
		var y0 := maxi(top, row0)
		var y1 := mini(bot, row1)
		if y1 < y0:
			continue
		var area := float((y1 - y0 + 1) * (col1 - col0 + 1))
		for r: Array in RECIPES[clampi(b, 0, RECIPES.size() - 1)]:
			var n := int(round(area / 100.0 * float(r[1])))
			for k in n:
				var at := Vector2i(rng.randi_range(col0, col1), rng.randi_range(y0, y1))
				out.append_array(pocket(wd, at, int(r[0]), rng.randi_range(int(r[2]), int(r[3])), rng, keep_out, Vector2i(y0, y1)))
	return out

## One ore pocket: a short wandering cluster of `size` tiles grown from `at` (lumpy, never a straight
## line), only replacing bulk earth. Rows outside `rows` (if given) are left alone.
static func pocket(wd: WorldData, at: Vector2i, tile: int, size: int, rng: RandomNumberGenerator, keep_out := Callable(), rows := Vector2i(-1, -1)) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var p := at
	var tries := 0
	while out.size() < size and tries < size * 4:
		tries += 1
		if _ok(wd, p, keep_out, rows):
			wd.tiles[wd.idx(p)] = tile
			out.append(p)
		# wander mostly sideways (seams run with the bedding), sometimes double up vertically
		var step := Vector2i(rng.randi_range(-1, 1), 0) if rng.randf() < 0.65 else Vector2i(0, rng.randi_range(-1, 1))
		if step == Vector2i.ZERO:
			step = Vector2i(1 if rng.randf() < 0.5 else -1, 0)
		p += step
	return out

static func _ok(wd: WorldData, c: Vector2i, keep_out: Callable, rows: Vector2i) -> bool:
	if c.x <= 0 or c.x >= wd.width - 1 or c.y <= wd.surface_y or c.y >= wd.height - 1:
		return false
	if rows.x >= 0 and (c.y < rows.x or c.y > rows.y):
		return false
	if not BULK.has(wd.get_tile(c)):
		return false
	return not (keep_out.is_valid() and keep_out.call(c))
