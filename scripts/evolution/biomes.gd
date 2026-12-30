class_name Biomes
## Biome registry and world generation. Biomes.generate() owns the WHOLE depth range: every underground
## row belongs to exactly one biome (Rootweave Loam -> Rustvein Caverns -> Amberdeep Hollows), the
## borders between them wave and interfinger instead of being straight lines, and each biome stamps its
## own materials and signature formations.
##
## Read-only hooks for other renderers (e.g. the dig piece's TerrainView):
##   Biomes.at_cell(c)     -> Biome owning a cell (null above ground / no world generated)

const SEAM := 3.5          ## how far (rows) borders wander up/down

static var _list: Array[Biome] = []
static var map := PackedByteArray()     ## biome index per cell (255 = sky / none)
static var map_w := 0
static var map_h := 0
static var surface_y := 12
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

static func index_at(c: Vector2i) -> int:
	if c.x < 0 or c.y < 0 or c.x >= map_w or c.y >= map_h:
		return 255
	return map[c.y * map_w + c.x]

static func at_cell(c: Vector2i) -> Biome:
	var i := index_at(c)
	return all()[i] if i < all().size() else null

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
