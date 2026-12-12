class_name ColonyNav
extends RefCounted
## Pathfinding over open cells. Ants can climb walls and ceilings, so any open cell that touches
## solid ground (WorldData.is_walkable) is walkable. Rebuilt incrementally on tile_changed.

var world: WorldData
var astar := AStarGrid2D.new()

func _init(wd: WorldData) -> void:
	world = wd
	astar.region = Rect2i(0, 0, wd.width, wd.height)
	astar.cell_size = Vector2.ONE
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ALWAYS
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.update()
	for y in wd.height:
		for x in wd.width:
			_refresh(Vector2i(x, y))
	wd.tile_changed.connect(_on_tile_changed)
	wd.grown.connect(_on_grown)

## Extra rows the grid is allocated past the world's bottom when the world grows (a streamed deep world
## grows in small steps; the AStar grid is only rebuilt when it runs out of slack).
var grow_slack := 768

## The world grew downward. Within the grid's slack only the new rows (and the old bottom row) are
## refreshed; past it the grid is reallocated and re-marked: all solid (native), then only open cells.
func _on_grown(old_h: int) -> void:
	if world.height > astar.region.size.y:
		astar.region = Rect2i(0, 0, world.width, world.height + grow_slack)
		astar.update()
		astar.fill_solid_region(astar.region, true)
		var t := world.tiles
		var i := t.find(Tiles.AIR)
		while i >= 0:
			var c := Vector2i(i % world.width, i / world.width)
			astar.set_point_solid(c, not world.is_walkable(c))
			i = t.find(Tiles.AIR, i + 1)
		return
	# new rows are already solid in the grid (allocated that way); only their open cells, and the old
	# bottom rows they now touch, need a look
	for y in range(maxi(old_h - 2, 0), mini(old_h + 1, world.height)):
		for x in world.width:
			_refresh(Vector2i(x, y))
	var t := world.tiles
	var i := t.find(Tiles.AIR, (old_h + 1) * world.width)
	while i >= 0:
		var c := Vector2i(i % world.width, i / world.width)
		astar.set_point_solid(c, not world.is_walkable(c))
		i = t.find(Tiles.AIR, i + 1)

func _on_tile_changed(c: Vector2i) -> void:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			_refresh(c + Vector2i(dx, dy))

func _refresh(c: Vector2i) -> void:
	if world.in_bounds(c) and c.y < astar.region.size.y:
		astar.set_point_solid(c, not world.is_walkable(c))

func is_walkable(c: Vector2i) -> bool:
	return world.in_bounds(c) and not astar.is_point_solid(c)

## Path of cells from a to b (inclusive). Empty if unreachable.
func find_path(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not is_walkable(a) or not is_walkable(b):
		return out
	for p in astar.get_id_path(a, b):
		out.append(p)
	return out

## Nearest walkable cell next to a solid target cell (where an ant stands to dig/build it).
func stand_cell_for(target: Vector2i, from: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := INF
	for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]:
		var c: Vector2i = target + d
		if is_walkable(c):
			var dd := Vector2(c - from).length()
			if dd < best_d:
				best_d = dd
				best = c
	return best
