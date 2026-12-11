class_name Strata
extends RefCounted
## Depth bands of the earth: original names, tint colours and depth helpers.
## Depth is measured in tiles below WorldData.surface_y. One tile = 10 cm of ant-scale earth.

const METERS_PER_TILE := 0.1

## [start_depth_tiles, name, tint, gauge colour]. Tint is a multiplier around 0.5 = neutral (shader doubles it).
const BANDS := [
	[0, "Rootmat Loam", Color(0.54, 0.50, 0.44), Color("7a5232")],
	[25, "Ochre Clayrun", Color(0.60, 0.46, 0.38), Color("a0603a")],
	[70, "Slatebone Deeps", Color(0.40, 0.45, 0.52), Color("5a6474")],
	[140, "Ember Gneiss", Color(0.50, 0.38, 0.46), Color("6a4a66")],
]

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
	var dark := 1.0 - 0.38 * (1.0 - exp(-depth / 70.0))
	return Color(col.r * dark, col.g * dark, col.b * dark)

## Builds a 1 x height RGBA image of row tints for the shader.
static func tint_image(wd: WorldData) -> Image:
	var img := Image.create(1, wd.height, false, Image.FORMAT_RGBA8)
	for y in wd.height:
		img.set_pixel(0, y, row_tint(float(y - wd.surface_y)))
	return img

## Display name for the material that forms a hard layer.
static func material_name(t: int) -> String:
	match t:
		Tiles.ROCK: return "Slate shelf"
		Tiles.GRANITE: return "Gneiss wall"
		Tiles.ROOT: return "Root snarl"
		Tiles.ORE_IRON: return "Iron seam"
		Tiles.ORE_AMBER: return "Amber pocket"
		Tiles.BEDROCK: return "Mantle crust"
	return "Hard earth"
