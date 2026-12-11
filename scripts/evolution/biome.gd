class_name Biome
extends RefCounted
## A biome is a depth band of the world with its own look and its own plentiful resources.
## Subclasses override apply(wd) to stamp their features into an already-generated WorldData.

var id := ""
var name := ""
var tagline := ""
var top_depth := 0              ## first row of the band, measured below WorldData.surface_y
var bottom_depth := 40          ## row after the last one
var tint := Color.WHITE         ## multiplied onto every tile colour in the band
var palette := {}               ## Tiles id -> Color override before tint
var air_color := Color("33251a")## tunnel/cave background
var accent := Color("d9a066")   ## UI colour (banner, legend)
var weights := {}               ## resource id -> 1..3, how plentiful it is here (drives the legend)
var seed_val := 1337

func top_row(wd: WorldData) -> int:
	return wd.surface_y + top_depth

func bottom_row(wd: WorldData) -> int:
	return mini(wd.surface_y + bottom_depth, wd.height - 1)

func contains_row(wd: WorldData, row: int) -> bool:
	return row >= top_row(wd) and row < bottom_row(wd)

## Resource ids sorted from most to least plentiful.
func specialties() -> Array[String]:
	var out: Array[String] = []
	for k in weights:
		out.append(k)
	out.sort_custom(func(a, b): return weights[a] > weights[b])
	return out

func tile_color(t: int) -> Color:
	var c: Color = palette.get(t, Tiles.BASE_COLOR.get(t, Color.MAGENTA))
	return Color(c.r * tint.r, c.g * tint.g, c.b * tint.b, c.a)

## Stamp this biome's terrain and features into wd. Override.
func apply(_wd: WorldData) -> void:
	pass

# --- helpers for subclasses -------------------------------------------------

## Set a tile directly (no signals: generation time). Never touches the bedrock frame.
func put(wd: WorldData, c: Vector2i, t: int) -> void:
	if c.x <= 0 or c.y <= 0 or c.x >= wd.width - 1 or c.y >= wd.height - 1:
		return
	wd.tiles[wd.idx(c)] = t

func get_t(wd: WorldData, c: Vector2i) -> int:
	return wd.get_tile(c)

## True if row y in this band should be written, with a dithered seam at the top edge so biomes blend.
func owns(wd: WorldData, x: int, y: int, rng: RandomNumberGenerator, seam := 4) -> bool:
	var top := top_row(wd)
	if y < top or y >= bottom_row(wd):
		return false
	var into := y - top
	if into < seam and top_depth > 0:
		return rng.randf() < float(into + 1) / float(seam + 1)
	return true

func carve_ellipse(wd: WorldData, c: Vector2, rx: float, ry: float, t := Tiles.AIR) -> void:
	for y in range(int(c.y - ry) - 1, int(c.y + ry) + 2):
		for x in range(int(c.x - rx) - 1, int(c.x + rx) + 2):
			var d := Vector2((x - c.x) / rx, (y - c.y) / ry)
			if d.length_squared() <= 1.0:
				put(wd, Vector2i(x, y), t)
