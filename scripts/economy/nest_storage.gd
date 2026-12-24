class_name EconStorage
extends Node2D
## Stockpile galleries carved either side of the nest hall. Each resource the colony owns gets a heap
## in its gallery (left: dug spoil + food, right: hard materials). Galleries only hold heaps for
## resources the colony actually has, so early on each heap gets lots of room; when a new resource
## arrives its heap slides into place beside the others.
## Heaps grow one chunk per unit for the first 30 units (every single deposit visibly adds a chunk),
## then slower. Chunk positions come from a deterministic "sand drop" so a heap never reshuffles.

const MAX_CHUNKS := 64
const LINEAR := 30
const ROWS := 4 ## gallery height in tiles
const WIDTH := 9 ## gallery width in tiles
const DROP_T := 0.24
const NCOL := 9
const COLW := 5.5
const GALLERY := {"dirt": 0, "clay": 0, "sugar": 0, "fungus": 0, "stone": 1, "iron": 1, "fiber": 1, "amber": 1}

var world: WorldData
var galleries: Array[Rect2] = []
var _active := {}   ## res -> true once it owns a heap
var _x := {}        ## res -> current (animated) heap centre x
var _floor := {}    ## res -> floor y
var _layout := {}   ## res -> Array of [Vector2 offset, float rot, float size, int col, float h]
var _shown := {}    ## res -> chunk count drawn now
var _born := {}     ## res -> PackedFloat32Array birth time per chunk index
var _bump := {}     ## res -> time of last landing
var _top := {}      ## res -> local y of heap top
var _pending := {}  ## res -> already-credited amount whose chunk is still flying (external deposits)
var _mound := {}    ## res -> PackedVector2Array silhouette of the heap body
var _puffs: Array = [] ## [Vector2 pos, float t0, Color]
var _time := 0.0
var _b: ShapeBatch     ## while _draw runs
var _anim_until := 0.0

## Carves the hall + two galleries around `nest` (if carve).
func setup(wd: WorldData, nest: Vector2i, carve := true) -> void:
	world = wd
	var ts := Tiles.TILE_SIZE
	var top := nest.y + 2
	var rects: Array[Rect2i] = [Rect2i(nest.x - 3 - WIDTH, top, WIDTH, ROWS), Rect2i(nest.x + 4, top, WIDTH, ROWS)]
	if carve:
		_carve(Rect2i(nest.x - 3, nest.y, 7, 3))
		for r in rects:
			_carve(r)
	galleries.clear()
	for r in rects:
		galleries.append(Rect2(Vector2(r.position * ts), Vector2(r.size * ts)))
	for res: String in EconIcons.ORDER:
		_layout[res] = _make_layout(res)
		_shown[res] = 0
		var b := PackedFloat32Array()
		b.resize(MAX_CHUNKS)
		_born[res] = b
		_bump[res] = -10.0
		_top[res] = 0.0
		_pending[res] = 0
		_floor[res] = galleries[GALLERY.get(res, 0)].end.y
		if Game.get_res(res) > 0:
			_activate(res)
	_relayout(true)
	queue_redraw()

func _carve(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var c := Vector2i(x, y)
			if world.in_bounds(c) and world.get_tile(c) != Tiles.BEDROCK:
				world.set_tile(c, Tiles.AIR)

func _activate(res: String) -> void:
	if _active.has(res) or not GALLERY.has(res):
		return
	_active[res] = true
	_relayout(false)

## Heap centres: the active heaps of each gallery share its width evenly. New heaps start in place,
## existing ones slide (animated in _process).
func _target_x(res: String) -> float:
	var g := galleries[GALLERY[res]]
	var members: Array[String] = []
	for r: String in EconIcons.ORDER:
		if _active.has(r) and GALLERY[r] == GALLERY[res]:
			members.append(r)
	var i := members.find(res)
	var n := maxi(members.size(), 1)
	return g.position.x + g.size.x * (i + 0.5) / n

func _relayout(snap: bool) -> void:
	for res: String in _active:
		if snap or not _x.has(res):
			_x[res] = _target_x(res)
	_anim_until = maxf(_anim_until, _time + 0.8)

## Where a hauler should stand to drop `res` (floor cell in front of its heap). Calling this
## reserves a heap for a resource the nest has never stored.
func drop_cell(res: String) -> Vector2i:
	if not GALLERY.has(res):
		return Game.nest_cell
	_activate(res)
	return WorldData.pos_to_cell(Vector2(_target_x(res), _floor[res] - 4.0))

## World position just above the heap of `res`.
func pile_top(res: String) -> Vector2:
	if not GALLERY.has(res):
		return WorldData.cell_to_pos(Game.nest_cell)
	_activate(res)
	return Vector2(_x[res], _floor[res] + _top[res] - 4.0)

## World y of the ceiling of the gallery holding `res`.
func gallery_top(res: String) -> float:
	return galleries[GALLERY.get(res, 0)].position.y

func has_slot(res: String) -> bool:
	return GALLERY.has(res)

## An already-credited deposit is still flying: keep the heap at its old size until it lands.
func add_pending(res: String, amount: int) -> void:
	_pending[res] = _pending.get(res, 0) + amount

## A load touched down on the heap: release pending, bounce.
func land(res: String, amount: int, was_pending: bool) -> void:
	if was_pending:
		_pending[res] = maxi(0, _pending.get(res, 0) - amount)
	_bump[res] = _time
	_anim_until = maxf(_anim_until, _time + 0.7)

static func chunk_count(amount: int) -> int:
	if amount <= 0:
		return 0
	if amount <= LINEAR:
		return amount
	return mini(MAX_CHUNKS, LINEAR + ceili(sqrt(float(amount - LINEAR)) * 3.0))

func _make_layout(res: String) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(res) + 99
	var h := PackedFloat32Array()
	h.resize(NCOL)
	var out := []
	for i in MAX_CHUNKS:
		var cs := 12.0 * rng.randf_range(0.88, 1.12)
		var col := clampi(roundi((NCOL - 1) * 0.5 + rng.randfn(0.0, 1.1)), 0, NCOL - 1)
		for _s in 8: # roll downhill so the heap keeps a natural angle of repose
			var best := col
			if col > 0 and h[col - 1] < h[best] - cs * 0.55:
				best = col - 1
			if col < NCOL - 1 and h[col + 1] < h[best] - cs * 0.55:
				best = col + 1
			if best == col:
				break
			col = best
		var x := (col - (NCOL - 1) * 0.5) * COLW + rng.randf_range(-0.8, 0.8)
		var y := -(h[col] + cs * 0.38)
		h[col] += cs * 0.5
		out.append([Vector2(x, y), rng.randf_range(-0.5, 0.5), cs, col, h[col]])
	return out

## Smoothed silhouette under the first `n` chunks: gives the heap a solid body.
func _make_mound(res: String, n: int) -> PackedVector2Array:
	var lay: Array = _layout[res]
	if n <= 0:
		return PackedVector2Array()
	var h := PackedFloat32Array()
	h.resize(NCOL)
	for i in n:
		h[lay[i][3]] = maxf(h[lay[i][3]], lay[i][4])
	var pts := PackedVector2Array()
	var half := (NCOL - 1) * 0.5 * COLW
	pts.append(Vector2(-half - COLW * 1.1, 0))
	for c in NCOL:
		var hs := h[c] * 0.5 + (h[maxi(c - 1, 0)] + h[mini(c + 1, NCOL - 1)]) * 0.25
		pts.append(Vector2((c - (NCOL - 1) * 0.5) * COLW, -hs * 0.9))
	pts.append(Vector2(half + COLW * 1.1, 0))
	return pts

func _process(delta: float) -> void:
	if world == null:
		return
	_time += delta
	var changed := false
	for res: String in EconIcons.ORDER:
		if Game.get_res(res) > 0:
			_activate(res)
		if not _active.has(res):
			continue
		var tx := _target_x(res)
		if absf(_x[res] - tx) > 0.05:
			_x[res] = lerpf(_x[res], tx, minf(delta * 6.0, 1.0))
			changed = true
		_pending[res] = clampi(_pending[res], 0, maxi(Game.get_res(res), 0))
		var target := chunk_count(Game.get_res(res) - int(_pending[res]))
		var shown: int = _shown[res]
		if target > shown:
			var b: PackedFloat32Array = _born[res]
			for i in range(shown, target):
				b[i] = _time + (i - shown) * 0.04
			_born[res] = b
			_anim_until = maxf(_anim_until, _time + DROP_T + (target - shown) * 0.04)
		elif target < shown:
			var lay: Array = _layout[res]
			for i in range(target, shown):
				_puffs.append([Vector2(_x[res], _floor[res]) + lay[i][0], _time, EconIcons.color(res)])
			_anim_until = maxf(_anim_until, _time + 0.45)
		if target != shown:
			_shown[res] = target
			var top := 0.0
			var lay2: Array = _layout[res]
			for i in target:
				top = minf(top, lay2[i][0].y - lay2[i][2] * 0.45)
			_top[res] = top
			_mound[res] = _make_mound(res, target)
			changed = true
	if changed or _time < _anim_until:
		queue_redraw()
	if not _puffs.is_empty():
		_puffs = _puffs.filter(func(p: Array) -> bool: return _time - p[1] < 0.45)

func _draw() -> void:
	if world == null:
		return
	_b = ShapeBatch.new(self)
	for g in galleries:
		_draw_gallery(g)
	for res: String in EconIcons.ORDER:
		if _active.has(res):
			_draw_slot(res)
	for p: Array in _puffs:
		var t: float = (_time - p[1]) / 0.45
		var col: Color = p[2]
		col.a = 0.6 * (1.0 - t)
		for k in 3:
			_b.draw_circle(p[0] + Vector2(cos(k * 2.1), sin(k * 2.1) - 0.6) * (2.0 + t * 6.0), 1.6 * (1.0 - t) + 0.5, col)
	_b.flush()

func _draw_gallery(g: Rect2) -> void:
	# packed-earth back wall, warmer than plain tunnel so the store reads as a built room
	_b.draw_rect(g, UiColors.RAISED)
	_b.draw_rect(Rect2(g.position, Vector2(g.size.x, 4)), Color(0, 0, 0, 0.25))
	for k in int(g.size.x / 9.0):
		var x := g.position.x + 4.5 + k * 9.0
		_b.draw_line(Vector2(x, g.position.y + 4), Vector2(x + 1.5, g.end.y - 2), Color(1, 0.85, 0.6, 0.035), 3.0)
	# warm glow on the floor so heaps pop against the wall
	_b.draw_rect(Rect2(g.position.x, g.end.y - 16, g.size.x, 16), Color(UiColors.AMBER, 0.05))
	_b.draw_rect(Rect2(g.position.x, g.end.y, g.size.x, 3), Color("5a3d24"))
	_b.draw_rect(Rect2(g.position.x, g.end.y, g.size.x, 1), Color("7a5634"))

func _draw_slot(res: String) -> void:
	var base := Vector2(_x[res], _floor[res])
	var g := galleries[GALLERY[res]]
	# hanging label disc on the ceiling: tells the player what goes where, even when the heap is empty
	var tag := Vector2(base.x, g.position.y + 8.0)
	_b.draw_line(Vector2(tag.x, g.position.y), tag, Color("6a4a2c"), 1.0)
	_b.draw_circle(tag, 6.5, Color("4a3220"))
	_b.draw_arc(tag, 6.5, 0, TAU, 16, EconIcons.color(res).darkened(0.2), 1.2)
	EconIcons.draw(_b, res, tag, 9.0, 0.0, 1.0, false)
	var shown: int = _shown[res]
	if shown == 0:
		_b.draw_rect(Rect2(base.x - 14, base.y - 1.5, 28, 1.5), Color(1, 1, 1, 0.08))
		return
	var lay: Array = _layout[res]
	var born: PackedFloat32Array = _born[res]
	var bt: float = _time - _bump[res]
	var squash := 0.0
	if bt < 0.6:
		squash = 0.3 * sin(bt * 22.0) * exp(-bt * 6.0)
	var sw := 14.0 + 14.0 * minf(shown / 30.0, 1.0)
	_b.draw_rect(Rect2(base.x - sw, base.y - 1.0, sw * 2.0, 1.0), Color(0, 0, 0, 0.35))
	var m: PackedVector2Array = _mound.get(res, PackedVector2Array())
	if m.size() >= 3:
		var mm := PackedVector2Array()
		for q in m:
			mm.append(base + Vector2(q.x * (1.0 + squash), q.y * (1.0 - squash)))
		_b.draw_colored_polygon(mm, EconIcons.color(res).darkened(0.45))
		var rim := EconIcons.color(res).darkened(0.1)
		rim.a = 0.8
		_b.draw_polyline(mm.slice(1, mm.size() - 1), rim, 1.2)
	for i in shown:
		var c: Array = lay[i]
		var off: Vector2 = c[0]
		var age: float = _time - born[i]
		if age < 0.0:
			continue
		if age < DROP_T:
			var t := age / DROP_T
			off.y -= 16.0 * (1.0 - t) * (1.0 - t)
		off = Vector2(off.x * (1.0 + squash), off.y * (1.0 - squash))
		EconIcons.draw(_b, res, base + off, c[2], c[1], 1.0, i >= shown - 3)
	# landing glow
	if bt < 0.4:
		var gc := EconIcons.color(res).lightened(0.4)
		gc.a = 0.7 * (1.0 - bt / 0.4)
		_b.draw_arc(base + Vector2(0, _top[res] * 0.5), 8.0 + bt * 40.0, PI, TAU, 20, gc, 1.5)
