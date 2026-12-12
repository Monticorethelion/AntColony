class_name SliceDeepCalm
extends Node2D
## Calms the deep layers' ore speckle so ants (and the veins that matter) read. Deep down nearly every
## wall is laced with ore, and each ore tile's bright shards turn the screen into orange-and-white
## noise. Ore buried in the rock (no open side) is washed toward the rock colour; ore with a face open
## to a tunnel or cave is left alone (it is what the ants can mine, and SliceOreHighlight lifts it).
## Strength fades in with depth (`strength`, 0..1, set by the game). Redrawn only when the view moves
## a tile or the world changes.

const ORES := [Tiles.ORE_IRON, Tiles.ORE_AMBER, Tiles.ORE_SUGAR]
const WASH := Color(0.16, 0.075, 0.055)   ## rust-rock tone the buried ore is pulled toward
const N4: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

var world: WorldData
var strength := 0.0:
	set(v):
		if absf(v - strength) > 0.02 or (v == 0.0) != (strength == 0.0):
			strength = v
			queue_redraw()
var _key := Rect2i()
var _dirty := true

func setup(wd: WorldData) -> void:
	world = wd
	world.tile_changed.connect(func(_c: Vector2i) -> void: _dirty = true)

func _process(_dt: float) -> void:
	if not ENABLED or strength <= 0.0:
		return
	var r := _view_cells()
	if r != _key or _dirty:
		_key = r
		_dirty = false
		queue_redraw()

func _view_cells() -> Rect2i:
	var inv := get_viewport().get_canvas_transform().affine_inverse()
	var vs := get_viewport_rect().size
	var a: Vector2 = inv * Vector2.ZERO
	var b: Vector2 = inv * vs
	var ts := float(Tiles.TILE_SIZE)
	var c0 := Vector2i(floori(a.x / ts) - 1, floori(a.y / ts) - 1)
	var c1 := Vector2i(ceili(b.x / ts) + 1, ceili(b.y / ts) + 1)
	return Rect2i(c0, c1 - c0)

## Retired: TerrainView now draws ore as outlined veins and shades buried ore itself (at compose time),
## so this per-tile wash only stamped grey squares over the veins. Kept as a no-op for main's wiring.
const ENABLED := false

func _draw() -> void:
	if not ENABLED or strength <= 0.0 or world == null:
		return
	var ts := float(Tiles.TILE_SIZE)
	var col := Color(WASH, 0.62 * strength)
	var r := _view_cells()
	for y in range(maxi(r.position.y, 0), mini(r.end.y, world.height)):
		var run0 := -1
		for x in range(maxi(r.position.x, 0), mini(r.end.x, world.width) + 1):
			var hit := false
			if x < world.width:
				var c := Vector2i(x, y)
				if ORES.has(world.get_tile(c)):
					hit = true
					for d in N4:
						if world.is_open(c + d):
							hit = false
							break
			if hit and run0 < 0:
				run0 = x
			elif not hit and run0 >= 0:
				draw_rect(Rect2(run0 * ts, y * ts, (x - run0) * ts, ts), col)   # one rect per run of buried ore
				run0 = -1
