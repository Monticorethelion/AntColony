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
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.update()
	for y in wd.height:
		for x in wd.width:
			_refresh(Vector2i(x, y))
	wd.tile_changed.connect(_on_tile_changed)

func _on_tile_changed(c: Vector2i) -> void:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			_refresh(c + Vector2i(dx, dy))

func _refresh(c: Vector2i) -> void:
	if world.in_bounds(c):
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
