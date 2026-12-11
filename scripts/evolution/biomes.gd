class_name Biomes
## Biome registry: the ordered list of biome bands and world generation that applies them.

static var _list: Array[Biome] = []

static func all() -> Array[Biome]:
	if _list.is_empty():
		_list = [RootweaveBiome.new(), RustveinBiome.new()]
	return _list

static func reset(new_list: Array[Biome] = []) -> void:
	_list = new_list

static func at_row(wd: WorldData, row: int) -> Biome:
	for b in all():
		if b.contains_row(wd, row):
			return b
	return null

## Baseline WorldGen then every biome's apply() in order (top to bottom).
static func generate(seed_val := 1337) -> WorldData:
	var wd := WorldGen.generate(60, 220, 12, seed_val)
	for b in all():
		b.seed_val = seed_val
		b.apply(wd)
	return wd
