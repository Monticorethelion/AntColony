class_name Biome
extends RefCounted
## A biome is a depth band of the world with its own materials, signature formations and plentiful
## resources. Biomes.generate() decides which biome owns every cell (with wavy, interfingered borders)
## and then calls each biome's apply() to fill its cells and grow its formations.

var id := ""
var name := ""
var tagline := ""
var index := 0                  ## position in Biomes.all(), also the channel in the biome-weight texture
var top_depth := 0              ## first row of the band, measured below WorldData.surface_y
var bottom_depth := 40          ## nominal row after the last one (the real edge waves around this)
var accent := Color("d9a066")   ## UI colour (banner, legend)
var weights := {}               ## resource id -> 1..3, how plentiful it is here (drives the legend)
var seed_val := 1337

## Material colours for the terrain shader: Tiles id -> Color. Missing ids fall back to Tiles.BASE_COLOR.
var palette := {}
var wall := Color("2a1d14")     ## cave back-wall colour (what you see through dug tunnels)
var exposure := 1.0             ## ambient light multiplier (deep biomes are darker so glows pop)
var swatch: Array[int] = []     ## 4 tile ids shown in the banner swatch

## Formations recorded by apply(), used by the decoration and ambient-life layers.
var decor: Array[Dictionary] = []  ## {"kind": String, "cell": Vector2i, ...}
var root_w := {}                   ## Vector2i -> root thickness in px (Rootweave)
var root_edges: Array = []         ## [Vector2i, Vector2i] strand segments, parent -> child

func top_row(wd: WorldData) -> int:
	return wd.surface_y + top_depth

func bottom_row(wd: WorldData) -> int:
	return mini(wd.surface_y + bottom_depth, wd.height - 1)

## Nominal band test (used for the banner); per-cell ownership is Biomes.index_at().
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
	return palette.get(t, Tiles.BASE_COLOR.get(t, Color.MAGENTA))

## Fill this biome's cells and grow its formations. Override.
func apply(_wd: WorldData) -> void:
	pass

# --- helpers for subclasses -------------------------------------------------

func owns(c: Vector2i) -> bool:
	return Biomes.index_at(c) == index

## Set a tile directly (no signals: generation time). Never touches the bedrock frame or the sky.
func put(wd: WorldData, c: Vector2i, t: int) -> void:
	if c.x <= 0 or c.y < wd.surface_y or c.x >= wd.width - 1 or c.y >= wd.height - 1:
		return
	wd.tiles[wd.idx(c)] = t

func carve_ellipse(wd: WorldData, c: Vector2, rx: float, ry: float, t := Tiles.AIR) -> void:
	for y in range(int(c.y - ry) - 1, int(c.y + ry) + 2):
		for x in range(int(c.x - rx) - 1, int(c.x + rx) + 2):
			var d := Vector2((x - c.x) / rx, (y - c.y) / ry)
			if d.length_squared() <= 1.0:
				put(wd, Vector2i(x, y), t)

func add_decor(kind: String, c: Vector2i, extra := {}) -> void:
	var d := {"kind": kind, "cell": c}
	d.merge(extra)
	decor.append(d)

## Cells in this biome whose tile is AIR with solid ground directly above (ceilings) / below (floors).
func is_ceiling(wd: WorldData, c: Vector2i) -> bool:
	return wd.is_open(c) and wd.is_solid(c + Vector2i(0, -1)) and c.y > wd.surface_y + 1

func is_floor(wd: WorldData, c: Vector2i) -> bool:
	return wd.is_open(c) and wd.is_solid(c + Vector2i(0, 1)) and c.y >= wd.surface_y
