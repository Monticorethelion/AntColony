class_name Biomes
## Biome registry and world generation. Biomes.generate() owns the WHOLE depth range: every underground
## row belongs to exactly one biome (Rootweave Loam -> Rustvein Caverns -> Amberdeep Hollows), the
## borders between them wave and interfinger instead of being straight lines, and each biome stamps its
## own materials and signature formations.
##
## Read-only hooks for other renderers (e.g. the dig piece's TerrainView):
##   Biomes.at_cell(c)     -> Biome owning a cell (null above ground / no world generated)
##   Biomes.weights_at(c)  -> Vector3 smooth blend of the three biomes at a cell (sums to 1)
##   Biomes.tint_for(c)    -> Color multiplier that pushes a neutral terrain colour toward the biome look

const SEAM := 3.5          ## how far (rows) borders wander up/down
const BLEND_ROWS := 3      ## half-width of the soft colour blend across a border

static var _list: Array[Biome] = []
static var map := PackedByteArray()     ## biome index per cell (255 = sky / none)
static var blend := PackedVector3Array()## smoothed biome weights per cell
static var map_w := 0
static var map_h := 0
static var surface_y := 12
## The smoothed blend (weights_at / tint_for, used by BiomeView) costs ~20 lookups per cell; a big world
## whose renderer does not use it (the main game: TerrainView + Strata tints) turns it off.
static var build_blend := true
## Cap on how rough deep borders get (a tall world with many biomes keeps its borders near its gates).
static var max_amp := 99.0

static func all() -> Array[Biome]:
	if _list.is_empty():
		_list = [RootweaveBiome.new(), RustveinBiome.new(), AmberdeepBiome.new()]
		for i in _list.size():
			_list[i].index = i
	return _list

static func reset(new_list: Array[Biome] = []) -> void:
	_list = new_list
	for i in _list.size():
		_list[i].index = i

static func by_id(id: String) -> Biome:
	for b in all():
		if b.id == id:
			return b
	return null

## Biome whose nominal band contains a row (for banners / depth readouts).
static func at_row(wd: WorldData, row: int) -> Biome:
	if row < wd.surface_y:
		return all()[0] if row >= wd.surface_y - 4 else null
	for b in all():
		if b.contains_row(wd, row):
			return b
	return all()[all().size() - 1]

static func index_at(c: Vector2i) -> int:
	if c.x < 0 or c.y < 0 or c.x >= map_w or c.y >= map_h:
		return 255
	return map[c.y * map_w + c.x]

static func at_cell(c: Vector2i) -> Biome:
	var i := index_at(c)
	return all()[i] if i < all().size() else null

static func weights_at(c: Vector2i) -> Vector3:
	if c.x < 0 or c.y < 0 or c.x >= map_w or c.y >= map_h or blend.is_empty():
		return Vector3(1, 0, 0)
	return blend[c.y * map_w + c.x]

## Multiplier for a neutral terrain colour: Rootweave warm brown, Rustvein brick red, Amberdeep cold slate.
static func tint_for(c: Vector2i) -> Color:
	var w := weights_at(c)
	var tints := [Color(1.0, 0.96, 0.86), Color(1.18, 0.82, 0.70), Color(0.78, 0.80, 0.92)]
	var r: Color = tints[0] * w.x + tints[1] * w.y + tints[2] * w.z
	return Color(r.r, r.g, r.b, 1.0)

## Build the whole world: frame, sky, biome map, then every biome's apply() top to bottom.
static func generate(seed_val := 1337, w := 60, h := 220, surface := 12) -> WorldData:
	var wd := WorldData.new(w, h, surface)
	surface_y = surface
	_build_map(wd, seed_val)
	for y in h:
		for x in w:
			var t := Tiles.AIR if y < surface else Tiles.SOIL
			if x == 0 or x == w - 1 or y == h - 1:
				t = Tiles.BEDROCK
			wd.tiles[wd.idx(Vector2i(x, y))] = t
	for b in all():
		b.seed_val = seed_val
		b.decor.clear()
		b.root_w.clear()
		b.root_edges.clear()
		b.apply(wd)
	# starter nest mouth just under the surface, centre (same as WorldGen so other pieces can rely on it)
	var cx := w / 2
	for y in range(surface, surface + 3):
		for x in range(cx - 3, cx + 4):
			wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.AIR
	BiomeYield.install(wd)   # deep biomes pay double for their own specialty ore
	return wd

## Each border is a wavy line (two noise octaves per column) plus a per-cell jitter, which makes
## tongues of one biome reach into the next: borders read as transitions, not ruler lines.
static func _build_map(wd: WorldData, seed_val: int) -> void:
	map_w = wd.width
	map_h = wd.height
	map.resize(map_w * map_h)
	var wave := FastNoiseLite.new()
	wave.seed = seed_val + 501
	wave.frequency = 0.06
	var jit := FastNoiseLite.new()
	jit.seed = seed_val + 502
	jit.frequency = 0.22
	var bl := all()
	for y in map_h:
		for x in map_w:
			var i := 255
			if y >= wd.surface_y:
				i = 0
				for k in range(1, bl.size()):
					var amp := minf(1.0 + 0.5 * (k - 1), max_amp)   # deeper borders are rougher
					var edge := wd.surface_y + bl[k].top_depth + wave.get_noise_2d(x, k * 50.0) * SEAM * 1.4 * amp + wave.get_noise_2d(x * 3.1, k * 70.0) * 1.2 * amp
					if y + jit.get_noise_2d(x, y) * 2.6 * amp >= edge:
						i = k
			map[y * map_w + x] = i
	# smooth weights: box blur of one-hot biome ids, wider vertically
	if not build_blend:
		blend.clear()
		return
	blend.resize(map_w * map_h)
	for y in map_h:
		for x in map_w:
			var acc := Vector3.ZERO
			var n := 0.0
			for dy in range(-BLEND_ROWS, BLEND_ROWS + 1):
				for dx in [-1, 0, 1]:
					var i := index_at(Vector2i(clampi(x + dx, 0, map_w - 1), clampi(y + dy, 0, map_h - 1)))
					if i == 255:
						i = 0
					acc[mini(i, 2)] += 1.0   # three blend channels: extra biomes share the deepest one
					n += 1.0
			blend[y * map_w + x] = acc / n
