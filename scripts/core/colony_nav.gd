class_name ColonyNav
extends RefCounted
## Pathfinding over open cells. Ants can climb walls and ceilings, so any open cell that touches
## solid ground (WorldData.is_walkable) is walkable. Rebuilt incrementally on tile_changed.
##
## WINDOWED mode (a streamed deep world, enable_window): the AStar grids only cover
##   * `astar`: the top rows [0, split) - the nest, the surface and the main world (fixed size), and
##   * `win`:   a window of `win_rows` rows around the colony's dig front (track()), which slides down
##              with the front; the next window is built a few rows per frame (step()) and swapped in,
##              so neither memory nor any single frame grows with the depth of the world.
## The rows between the two (the GAP: tunnels the colony has left behind) have no grid: walkability
## there is read straight from the tiles, and paths through it follow a BFS tree over the gap's walkable
## cells, rooted on the top grid's last row (also built a slice per frame, rebuilt when the gap changes).

var world: WorldData
var astar := AStarGrid2D.new()

func _init(wd: WorldData) -> void:
	world = wd
	astar.region = Rect2i(0, 0, wd.width, wd.height)
	_setup_grid(astar)
	for y in wd.height:
		for x in wd.width:
			_refresh_grid(astar, Vector2i(x, y))
	wd.tile_changed.connect(_on_tile_changed)
	wd.grown.connect(_on_grown)

static func _setup_grid(g: AStarGrid2D) -> void:
	g.cell_size = Vector2.ONE
	g.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ALWAYS
	g.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	g.update()

## Extra rows the grid is allocated past the world's bottom when the world grows (a streamed deep world
## grows in small steps; the AStar grid is only rebuilt when it runs out of slack). Unwindowed mode only.
var grow_slack := 768

## The world grew downward. Within the grid's slack only the new rows (and the old bottom row) are
## refreshed; past it the grid is reallocated and re-marked: all solid (native), then only open cells.
func _on_grown(old_h: int) -> void:
	_forget()
	if split > 0:
		var y0 := maxi(old_h - 2, 0)
		for g: AStarGrid2D in [astar, win]:
			_mark_rows(g, y0, world.height)
		if _next != null:
			_mark_rows(_next, y0, mini(world.height, _next_row))
		return
	if world.height > astar.region.size.y:
		astar.region = Rect2i(0, 0, world.width, world.height + grow_slack)
		astar.update()
		astar.fill_solid_region(astar.region, true)   # the slack rows too (a fresh grid is all open)
		_mark_rows(astar, 0, world.height)
		return
	_mark_rows(astar, maxi(old_h - 2, 0), world.height)

## Re-mark rows [y0, y1) of grid g (clipped to its region): all solid, then every open walkable cell.
func _mark_rows(g: AStarGrid2D, y0: int, y1: int) -> void:
	if g == null:
		return
	var r := g.region
	y0 = maxi(y0, r.position.y)
	y1 = mini(mini(y1, r.end.y), world.height)
	if y1 <= y0:
		return
	g.fill_solid_region(Rect2i(0, y0, world.width, y1 - y0), true)
	var t := world.tiles
	var W := world.width
	var i := t.find(Tiles.AIR, y0 * W)
	var end := y1 * W
	while i >= 0 and i < end:
		var c := Vector2i(i % W, i / W)
		if world.is_walkable(c):
			g.set_point_solid(c, false)
		i = t.find(Tiles.AIR, i + 1)

func _on_tile_changed(c: Vector2i) -> void:
	_forget()
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			_refresh(c + Vector2i(dx, dy))
	if split > 0 and c.y >= split - 2 and c.y <= win_y0 + 1:
		_gap_changed()

func _refresh(c: Vector2i) -> void:
	if not world.in_bounds(c):
		return
	_refresh_grid(astar, c)
	if split > 0:
		_refresh_grid(win, c)
		if _next != null and c.y < _next_row:
			_refresh_grid(_next, c)

func _refresh_grid(g: AStarGrid2D, c: Vector2i) -> void:
	if g != null and g.region.has_point(c):
		g.set_point_solid(c, not world.is_walkable(c))

func is_walkable(c: Vector2i) -> bool:
	if not world.in_bounds(c):
		return false
	if split == 0:
		return c.y < astar.region.end.y and not astar.is_point_solid(c)
	if c.y < split:
		return not astar.is_point_solid(c)
	if win != null and win.region.has_point(c):
		return not win.is_point_solid(c)
	return world.is_walkable(c)

## Optional detour hook (threats: Lodestone magnetic drift): (a, b) -> Array[Vector2i]. A non-empty
## result replaces the path (it must run from a to b); empty = the normal path.
var path_hook: Callable

## The last path found: ants ask "can I get there?" and then for the way itself.
var _last_a := Vector2i(-1, -1)
var _last_b := Vector2i(-1, -1)
var _last_p: Array[Vector2i] = []
var walked := 0   ## cells of paths searched out since somebody last set this to 0 (a cheap, repeatable cost)

## Path of cells from a to b (inclusive). Empty if unreachable.
func find_path(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	if path_hook.is_valid():
		var hooked: Array[Vector2i] = path_hook.call(a, b)
		if not hooked.is_empty():
			return hooked
	if a != _last_a or b != _last_b:
		_last_p = _search(a, b)
		_last_a = a
		_last_b = b
		walked += _last_p.size() + 60
	return _last_p.duplicate()

func _forget() -> void:
	_last_a = Vector2i(-1, -1)

func _search(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not is_walkable(a) or not is_walkable(b):
		return out
	if split == 0:
		return _grid_path(astar, a, b)
	var za := _zone(a)
	var zb := _zone(b)
	if za < 0 or zb < 0:
		return out
	if za == zb and za != GAP:
		return _grid_path(astar if za == TOP else win, a, b)
	if za > zb:
		out = _cross(b, a, zb, za)
		out.reverse()
		return out
	return _cross(a, b, za, zb)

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

static func _grid_path(g: AStarGrid2D, a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if g == null:
		return out
	for p in g.get_id_path(a, b):
		out.append(p)
	return out

# ------------------------------------------------------------------ windowed mode

const TOP := 0
const GAP := 1
const WIN := 2
const ABOVE := 384        ## rows of window kept above the tracked row after a slide
const BELOW := 512        ## the window slides once fewer rows than this are left below the tracked row
const LOCAL_MAX := 2500   ## cells a local search (an ant off the gap tree) may visit

var split := 0            ## 0: off. Else the top grid covers rows [0, split)
var win: AStarGrid2D
var win_y0 := 0
var win_rows := 1280
var _next: AStarGrid2D    ## the window being built (step())
var _next_y0 := 0
var _next_row := 0        ## rows [_next_y0, _next_row) of _next are marked
var slides := 0
var build_ms := 0.0       ## (perf) wall time spent building windows / trees in step() so far

## Turn windowed mode on (a world that will grow very deep). The top grid keeps rows [0, top_rows).
func enable_window(top_rows: int, rows := 1280) -> void:
	split = top_rows
	win_rows = rows
	astar.region = Rect2i(0, 0, world.width, split)
	astar.update()
	astar.fill_solid_region(astar.region, true)   # rows the world has not grown into yet stay solid
	_mark_rows(astar, 0, split)
	win = AStarGrid2D.new()
	win_y0 = split
	win.region = Rect2i(0, win_y0, world.width, win_rows)
	_setup_grid(win)
	win.fill_solid_region(win.region, true)
	_mark_rows(win, win_y0, win_y0 + win_rows)
	_tree_start()
	while _tree_building:
		_tree_step(1 << 30)

## Total AStar cells allocated (perf probe).
func grid_cells() -> int:
	var n := astar.region.size.x * astar.region.size.y
	for g: AStarGrid2D in [win, _next]:
		if g != null:
			n += g.region.size.x * g.region.size.y
	return n

## The colony's dig front is at `row`: slide the window down once it nears the window's bottom.
## (It never slides back up: everything above the window is still reachable through the gap.)
func track(row: int, now := false) -> void:
	if split == 0 or _next != null or _tree_building and _tree_for_next:
		return
	if row + BELOW <= win_y0 + win_rows:
		return
	_next_y0 = maxi(split, (row - ABOVE) / 64 * 64)
	if _next_y0 <= win_y0:
		return
	var t0 := Time.get_ticks_usec()
	_next = AStarGrid2D.new()
	_next.region = Rect2i(0, _next_y0, world.width, win_rows)
	_setup_grid(_next)
	_next.fill_solid_region(_next.region, true)
	_next_row = _next_y0
	build_ms += (Time.get_ticks_usec() - t0) / 1000.0
	while now and (_next != null or _tree_building):   # (start-up: a dev bore far down)
		step(1 << 20, 1 << 30)

## Per-frame work: mark up to `rows` rows of the next window, or `cells` cells of a gap tree build.
func step(rows := 48, cells := 1000) -> void:
	if split == 0:
		return
	var t0 := Time.get_ticks_usec()
	if _next != null and _next_row < _next_y0 + win_rows:
		var y1 := mini(_next_row + rows, _next_y0 + win_rows)
		_mark_rows(_next, _next_row, y1)
		if y1 >= world.height:
			y1 = _next_y0 + win_rows   # rows past the world's bottom stay solid until it grows
		_next_row = y1
		if _next_row >= _next_y0 + win_rows:
			_tree_start(true)   # the window is ready: build the gap tree that goes with it
	elif _tree_building:
		_tree_step(cells)
	elif _tree_dirty and Time.get_ticks_msec() - _tree_dirty_ms > 3000:
		_tree_start()
	build_ms += (Time.get_ticks_usec() - t0) / 1000.0

func _zone(c: Vector2i) -> int:
	if c.y < split:
		return TOP
	if c.y < win_y0:
		return GAP
	if c.y < win_y0 + win_rows:
		return WIN
	return -1

## A path from zone za to zone zb (za <= zb, not both TOP / both WIN).
func _cross(a: Vector2i, b: Vector2i, za: int, zb: int) -> Array[Vector2i]:
	var none: Array[Vector2i] = []
	if za == GAP and zb == GAP:
		var local := _local(a, func(c: Vector2i) -> bool: return c == b)
		if not local.is_empty():
			return local
		return _tree_path(a, b)
	if zb == GAP:   # TOP -> GAP: down the tree from b's root
		var up := _to_tree(b)   # b .. root
		if up.is_empty():
			return none
		var p := _grid_path(astar, a, up[up.size() - 1])
		if p.is_empty():
			return none
		up.reverse()
		return _join(p, up)
	# -> WIN: through a window-top cell on the tree, nearest b's column first
	var tries := 0
	for w: Vector2i in _w_sorted(b.x):
		if tries >= 3:
			break
		tries += 1
		var tail := _grid_path(win, w, b)
		if tail.is_empty():
			continue
		var head: Array[Vector2i]
		if za == TOP:
			var up := _chain(w)   # w .. root
			if up.is_empty():
				continue
			head = _grid_path(astar, a, up[up.size() - 1])
			if head.is_empty():
				continue
			up.reverse()
			head = _join(head, up)
		else:
			head = _tree_path(a, w)
		if head.is_empty():
			continue
		return _join(head, tail)
	return none

static func _join(p: Array[Vector2i], q: Array[Vector2i]) -> Array[Vector2i]:
	if not p.is_empty() and not q.is_empty() and p[p.size() - 1] == q[0]:
		p.append_array(q.slice(1))
	else:
		p.append_array(q)
	return p

## Tree path between two gap / boundary cells: up to their common ancestor and back down, or (other
## roots) up to a's root, along the top grid's last rows to b's root, and down.
func _tree_path(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var none: Array[Vector2i] = []
	var ca := _to_tree(a)
	var cb := _to_tree(b)
	if ca.is_empty() or cb.is_empty():
		return none
	var at := {}
	for i in ca.size():
		at[ca[i]] = i
	for j in cb.size():
		if at.has(cb[j]):
			var p: Array[Vector2i] = ca.slice(0, int(at[cb[j]]) + 1)
			var q: Array[Vector2i] = cb.slice(0, j)
			q.reverse()
			p.append_array(q)
			return p
	var mid := _grid_path(astar, ca[ca.size() - 1], cb[cb.size() - 1])
	if mid.is_empty():
		return none
	cb.reverse()
	return _join(_join(ca, mid), cb)

## c's way up the tree to its root (c first), stepping on a short local search first if c is not on
## the tree (a cell opened since the last build). Empty if it cannot get there.
func _to_tree(c: Vector2i) -> Array[Vector2i]:
	var ch := _chain(c)
	if not ch.is_empty():
		return ch
	var hop := _local(c, func(n: Vector2i) -> bool: return n != c and not _chain(n).is_empty())
	if hop.is_empty():
		return hop
	return _join(hop, _chain(hop[hop.size() - 1]))

# --- the gap tree: parent of each walkable cell of rows [_t_y0, _t_y1] toward row _t_y0 (= split - 1)

var _tp := PackedInt32Array()     ## parent (world index) per cell, offset by _t_y0 * width; -1 none, -2 root
var _t_y0 := 0
var _t_y1 := 0
var _w_cells: Array[Vector2i] = []   ## tree cells on the window's top row
var _tree_dirty := false
var _tree_dirty_ms := 0
var _chains := {}                 ## cell -> validated chain (cleared whenever the gap changes)
# an incremental build
var _tree_building := false
var _tree_for_next := false       ## the build is for the next window (swapped in when it finishes)
var _bp := PackedInt32Array()
var _bq := PackedInt32Array()
var _bqi := 0
var _bqn := 0
var _b_y0 := 0
var _b_y1 := 0
var _b_dirty := false             ## the gap changed during the build: build again after it

func _gap_changed() -> void:
	_chains.clear()
	if not _tree_dirty:
		_tree_dirty_ms = Time.get_ticks_msec()
	_tree_dirty = true
	if _tree_building:
		_b_dirty = true

func _tree_start(for_next := false) -> void:
	_tree_building = true
	_tree_for_next = for_next
	_b_dirty = false
	_tree_dirty = false
	_b_y0 = split - 1
	_b_y1 = _next_y0 if for_next else win_y0
	var W := world.width
	var n := (_b_y1 - _b_y0 + 1) * W
	_bp = PackedInt32Array()
	_bp.resize(n)
	_bp.fill(-1)
	_bq = PackedInt32Array()
	_bq.resize(n)
	_bqi = 0
	_bqn = 0
	for x in W:
		var c := Vector2i(x, _b_y0)
		if world.is_walkable(c):
			_bp[x] = -2
			_bq[_bqn] = _b_y0 * W + x
			_bqn += 1

const _D8 := [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]

## Breadth-first over walkable cells, up to `budget` cells this call; swaps the tree in when done.
func _tree_step(budget: int) -> void:
	var W := world.width
	var off := _b_y0 * W
	var t := world.tiles
	var hmax := mini(_b_y1, world.height - 1)
	while _bqi < _bqn and budget > 0:
		budget -= 1
		var i := _bq[_bqi]
		_bqi += 1
		var cx := i % W
		var cy := i / W
		for d: Vector2i in _D8:
			var nx := cx + d.x
			var ny := cy + d.y
			if nx < 0 or nx >= W or ny < _b_y0 or ny > hmax:
				continue
			var k := ny * W + nx
			if _bp[k - off] != -1 or t[k] != Tiles.AIR:
				continue
			if not world.is_walkable(Vector2i(nx, ny)):
				_bp[k - off] = -3   # open but not walkable: never look again
				continue
			_bp[k - off] = i
			_bq[_bqn] = k
			_bqn += 1
	if _bqi < _bqn:
		return
	# done: swap in (with the next window, if this build was for it)
	_forget()
	_tree_building = false
	if _tree_for_next:
		win = _next
		win_y0 = _next_y0
		_next = null
		slides += 1
	_tp = _bp
	_t_y0 = _b_y0
	_t_y1 = _b_y1
	_bp = PackedInt32Array()
	_bq = PackedInt32Array()
	_chains.clear()
	_w_cells.clear()
	for x in W:
		var k := (_t_y1 - _t_y0) * W + x
		if _tp[k] >= 0 or _tp[k] == -2:
			_w_cells.append(Vector2i(x, _t_y1))
	if _b_dirty or _tree_for_next:
		_tree_dirty = true   # changed while building (or the gap just grew): build again soon
		_tree_dirty_ms = Time.get_ticks_msec()
	_tree_for_next = false

## c's chain up the tree (c first, the root last), checked walkable; empty if c is off the tree.
func _chain(c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if c.y < _t_y0 or c.y > _t_y1 or _tp.is_empty():
		return out
	if _chains.has(c):
		return (_chains[c] as Array[Vector2i]).duplicate()
	var W := world.width
	var off := _t_y0 * W
	var k := c.y * W + c.x
	var guard := _tp.size()
	while guard > 0:
		guard -= 1
		var p := _tp[k - off]
		if p == -1 or p == -3:
			out.clear()
			return out
		var cc := Vector2i(k % W, k / W)
		if not world.is_walkable(cc):
			out.clear()
			return out
		out.append(cc)
		if p == -2:
			break
		k = p
	if out.size() > 64:
		_chains[c] = out.duplicate()
	return out

## Window-top cells on the tree, nearest column x first.
func _w_sorted(x: int) -> Array[Vector2i]:
	var ws := _w_cells.duplicate()
	ws.sort_custom(func(p: Vector2i, q: Vector2i) -> bool: return absi(p.x - x) < absi(q.x - x))
	return ws

## Bounded breadth-first walk from c over walkable cells until `done` (Callable(cell) -> bool); the
## path c .. that cell, or empty.
func _local(c: Vector2i, done: Callable) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var par := {c: c}
	var q: Array[Vector2i] = [c]
	var i := 0
	while i < q.size() and i < LOCAL_MAX:
		var p := q[i]
		i += 1
		if done.call(p):
			var k := p
			while k != c:
				out.append(k)
				k = par[k]
			out.append(c)
			out.reverse()
			return out
		for d: Vector2i in _D8:
			var n := p + d
			if not par.has(n) and is_walkable(n):
				par[n] = p
				q.append(n)
	return out
