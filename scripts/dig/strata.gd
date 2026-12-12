class_name Strata
extends RefCounted
## Depth bands of the earth: original names, tint colours and depth helpers.
## Depth is measured in tiles below WorldData.surface_y. One tile = 10 cm of ant-scale earth.

const METERS_PER_TILE := 0.1

## [start_depth_tiles, name, tint, gauge colour]. Tint is a multiplier around 0.5 = neutral (shader doubles it).
const DEFAULT_BANDS := [
	[0, "Rootmat Loam", Color(0.47, 0.44, 0.42), Color("5e4434")],
	[25, "Ochre Clayrun", Color(0.84, 0.62, 0.26), Color("c8902e")],
	[70, "Slatebone Deeps", Color(0.36, 0.47, 0.68), Color("4f6690")],
	[140, "Ember Gneiss", Color(0.64, 0.32, 0.38), Color("843c58")],
]

## Live band table (a game scene may swap in its own biome-specific bands before building views;
## call reset_bands() to restore the dig piece's defaults).
static var BANDS: Array = DEFAULT_BANDS.duplicate(true)

static func reset_bands() -> void:
	BANDS = DEFAULT_BANDS.duplicate(true)

## Index of the band at a depth (tiles below surface).
static func band_at(depth: float) -> int:
	var b := 0
	for i in BANDS.size():
		if depth >= BANDS[i][0]:
			b = i
	return b

static func name_at(depth: float) -> String:
	if depth < 0:
		return "Open Sky"
	return BANDS[band_at(depth)][1]

static func meters(depth_tiles: float) -> float:
	return depth_tiles * METERS_PER_TILE

## Smoothly blended strata tint with depth darkness, used by the terrain shader (one texel per row).
static func row_tint(depth: float) -> Color:
	if depth < 0:
		return Color(0.5, 0.5, 0.5)
	var b := band_at(depth)
	var col: Color = BANDS[b][2]
	# blend toward next band over the 6 rows before it, so strata seams are soft
	if b + 1 < BANDS.size():
		var next_start: float = BANDS[b + 1][0]
		var t := clampf((depth - (next_start - 6.0)) / 6.0, 0.0, 1.0)
		col = col.lerp(BANDS[b + 1][2], t * 0.5)
	if b > 0:
		var start: float = BANDS[b][0]
		var t2 := clampf((start + 6.0 - depth) / 6.0, 0.0, 1.0)
		col = col.lerp(BANDS[b - 1][2], t2 * 0.5)
	# darkness grows with depth, flattening out so deep layers stay readable
	var dark := 1.0 - 0.28 * (1.0 - exp(-depth / 70.0))
	return Color(col.r * dark, col.g * dark, col.b * dark)

## Terrain-shader look of band b (0 plain, 1 sediment banding, 2 pale bedding seams, 3 molten veins):
## an optional 5th entry of the band row, else the band's index (the dig piece's four bands).
static func style(b: int) -> float:
	var row: Array = BANDS[clampi(b, 0, BANDS.size() - 1)]
	return float(row[4]) if row.size() > 4 else float(b)

## Continuous band-look coordinate (0..3) that ramps over the 6 rows before each boundary.
static func band_coord(depth: float) -> float:
	var b := band_at(depth)
	var k := style(b)
	if b + 1 < BANDS.size():
		var next_start: float = BANDS[b + 1][0]
		k += clampf((depth - (next_start - 6.0)) / 6.0, 0.0, 1.0) * 0.5 * (style(b + 1) - style(b))
	if b > 0:
		var start: float = BANDS[b][0]
		k -= clampf((start + 6.0 - depth) / 6.0, 0.0, 1.0) * 0.5 * (style(b) - style(b - 1))
	return clampf(k, 0.0, 3.0)

## Builds a 1 x height RGBA image of row tints for the shader; alpha carries band_coord / 3.
static func tint_image(wd: WorldData) -> Image:
	var img := Image.create(1, wd.height, false, Image.FORMAT_RGBA8)
	for y in wd.height:
		var d := float(y - wd.surface_y)
		var col := row_tint(d)
		col.a = band_coord(maxf(d, 0.0)) / 3.0
		img.set_pixel(0, y, col)
	return img

## Optional biome look of band b: a 6th entry of the band row, "amber" / "spore" / "lava" / "rust" (or "").
static func look(b: int) -> String:
	var row: Array = BANDS[clampi(b, 0, BANDS.size() - 1)]
	return str(row[5]) if row.size() > 5 else ""

const LOOK_CH := {"amber": 0, "spore": 1, "lava": 2, "rust": 3}

## 1 x height image of biome-look weights for the terrain shader (r amber, g spore, b lava, a rust), ramped
## over a few rows at each band boundary.
static func look_image(wd: WorldData) -> Image:
	var img := Image.create(1, wd.height, false, Image.FORMAT_RGBA8)
	for y in wd.height:
		var d := float(y - wd.surface_y)
		var w := [0.0, 0.0, 0.0, 0.0]
		if d >= 0.0:
			var b := band_at(d)
			var k := 1.0
			var start: float = BANDS[b][0]
			k = minf(k, clampf((d - start + 2.0) / 6.0, 0.0, 1.0))
			if b + 1 < BANDS.size():
				k = minf(k, clampf((float(BANDS[b + 1][0]) - d + 2.0) / 6.0, 0.0, 1.0))
			var lk := look(b)
			if LOOK_CH.has(lk):
				w[LOOK_CH[lk]] = k
		img.set_pixel(0, y, Color(w[0], w[1], w[2], w[3]))
	return img

## Fog colour for undiscovered earth at a depth: a deep shade of the band's own colour, so unexplored
## strata still read as distinct layers instead of one black void.
static func fog_color(depth: float) -> Color:
	var b := band_at(maxf(depth, 0.0))
	var col: Color = BANDS[b][3]
	return col.darkened(0.72)

## Extra material names (tile -> name) a game adds for its own layers (the deep world's gates).
static var EXTRA_NAMES := {}

## Display name for the material that forms a hard layer.
static func material_name(t: int) -> String:
	if EXTRA_NAMES.has(t):
		return str(EXTRA_NAMES[t])
	match t:
		Tiles.ROCK: return "Slate shelf"
		Tiles.GRANITE: return "Gneiss wall"
		Tiles.ROOT: return "Root snarl"
		Tiles.ORE_IRON: return "Iron seam"
		Tiles.ORE_AMBER: return "Amber seam"
		Tiles.BEDROCK: return "Mantle crust"
		Tiles.BASALT: return "Basalt sill"
		Tiles.OBSIDIAN: return "Obsidian crust"
	return "Hard earth"
