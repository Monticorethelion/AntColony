class_name WorldData
extends RefCounted
## The single source of truth for the terrain grid. Pure data + signals; no rendering.
## Cell coordinates are Vector2i(x, y), y grows downward. Row 0 is the sky top.

signal tile_changed(cell: Vector2i)            ## any change to a tile type
signal tile_dug(cell: Vector2i, old_type: int) ## a solid tile became AIR by digging
signal tile_damaged(cell: Vector2i, frac: float) ## frac = remaining hp fraction
## The grid grew downward (a streamed deep world): rows old_h .. height-1 are new. Rows are stored
## row-major, so every existing cell keeps its index; listeners only extend their own per-cell data.
signal grown(old_h: int)

var width: int
var height: int
var surface_y: int            ## first underground row
var tiles: PackedByteArray
var damage: PackedFloat32Array ## accumulated damage per cell
## Water mass per cell (0..~1+); owned by the fluid system. Assign it after editing it in place
## (`world.water = m`): water_rev tells the sim that its spare buffer is out of date.
var water: PackedFloat32Array:
	set(v):
		water = v
		water_rev += 1
var water_rev := 0
var flags: PackedByteArray     ## bit flags per cell (see FLAG_*)

const FLAG_DESIGNATED := 1    ## player marked for digging
const FLAG_STRUCTURE := 2     ## has an engineering structure (drain, pump...)
const FLAG_DISCOVERED := 4    ## revealed (fog of war)

func _init(w: int = 60, h: int = 220, surface: int = 12) -> void:
	width = w
	height = h
	surface_y = surface
	tiles.resize(w * h)
	damage.resize(w * h)
	water.resize(w * h)
	flags.resize(w * h)

## Add rows at the bottom (filled with BEDROCK until a generator writes them). Emits nothing: call
## finish_grow(old_h) once the new rows hold their real tiles, so listeners see the final ground.
func grow_rows(new_h: int) -> int:
	var old_h := height
	if new_h <= height:
		return old_h
	var n := width * new_h
	tiles.resize(n)
	damage.resize(n)
	water.resize(n)
	flags.resize(n)
	for i in range(width * old_h, n):
		tiles[i] = Tiles.BEDROCK
	height = new_h
	return old_h

func finish_grow(old_h: int) -> void:
	grown.emit(old_h)

func idx(c: Vector2i) -> int:
	return c.y * width + c.x

func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < width and c.y < height

func get_tile(c: Vector2i) -> int:
	if not in_bounds(c):
		return Tiles.BEDROCK
	return tiles[idx(c)]

func set_tile(c: Vector2i, t: int) -> void:
	if not in_bounds(c):
		return
	var i := idx(c)
	if tiles[i] == t:
		return
	tiles[i] = t
	damage[i] = 0.0
	tile_changed.emit(c)

func is_open(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < width and c.y < height and tiles[c.y * width + c.x] == Tiles.AIR

func is_solid(c: Vector2i) -> bool:
	return c.x < 0 or c.y < 0 or c.x >= width or c.y >= height or tiles[c.y * width + c.x] != Tiles.AIR

func has_flag(c: Vector2i, f: int) -> bool:
	return in_bounds(c) and (flags[idx(c)] & f) != 0

func set_flag(c: Vector2i, f: int, on: bool) -> void:
	if not in_bounds(c):
		return
	var i := idx(c)
	flags[i] = (flags[i] | f) if on else (flags[i] & ~f)

## Can the colony's current tech dig this tile?
func can_dig(c: Vector2i, dig_tier: int) -> bool:
	var t := get_tile(c)
	return t != Tiles.AIR and Tiles.tier(t) <= dig_tier and Tiles.hp(t) < INF

## Apply dig damage. Returns true if the tile broke this call.
func apply_dig(c: Vector2i, amount: float, dig_tier: int) -> bool:
	if not can_dig(c, dig_tier):
		return false
	var i := idx(c)
	var t := tiles[i]
	damage[i] += amount
	var maxhp := Tiles.hp(t)
	if damage[i] >= maxhp:
		tiles[i] = Tiles.AIR
		damage[i] = 0.0
		set_flag(c, FLAG_DESIGNATED, false)
		tile_dug.emit(c, t)
		tile_changed.emit(c)
		return true
	tile_damaged.emit(c, 1.0 - damage[i] / maxhp)
	return false

## A cell an ant can stand in: open, and touching solid ground in any of its 8 neighbours
## (diagonals count, so ants can wrap around outside corners such as a tunnel lip).
func is_walkable(c: Vector2i) -> bool:
	if not is_open(c):
		return false
	if c.x == 0 or c.y == 0 or c.x == width - 1 or c.y == height - 1:
		return true   # everything outside the world is solid
	var i := c.y * width + c.x
	var up := i - width
	var dn := i + width
	return (tiles[dn] | tiles[i + 1] | tiles[i - 1] | tiles[up] | tiles[dn + 1] | tiles[dn - 1] | tiles[up + 1] | tiles[up - 1]) != Tiles.AIR

static func cell_to_pos(c: Vector2i) -> Vector2:
	return Vector2(c) * Tiles.TILE_SIZE + Vector2.ONE * Tiles.TILE_SIZE * 0.5

static func pos_to_cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / Tiles.TILE_SIZE), floori(p.y / Tiles.TILE_SIZE))
