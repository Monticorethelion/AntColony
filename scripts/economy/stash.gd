class_name EconStash
extends Node2D
## The dig-front stash: once the colony digs far below the nest, haulers drop their loads on a heap a
## few rows above the front instead of walking all the way home (JobsSystem.deep_depot places it and
## writes `cell`). A load that lands here is credited at once (Economy.deposit_stash) and visibly rides
## a thin lift line up out of sight, so the bank, the goal chips and the shop move as soon as the ants
## drop it. Drawn in world space by Economy, under the ants.

static var cell := Vector2i(-1, -1)   ## where the stash is (-1, -1: none yet)

const TS := float(Tiles.TILE_SIZE)

var _shown := Vector2i(-1, -1)
var _appear := 0.0
var _time := 0.0
var _rides: Array[Dictionary] = []   ## {res, t0, x}: pellets riding the lift line up
var _heap: Array[Dictionary] = []    ## {res, off}: pellets lying on the stash for a moment

func _process(delta: float) -> void:
	_time += delta
	if cell != _shown:
		_shown = cell
		_appear = 0.0
		_heap.clear()
	if _shown.x >= 0:
		_appear = minf(_appear + delta * 2.5, 1.0)
	_rides = _rides.filter(func(r: Dictionary) -> bool: return _time - float(r.t0) < 1.4)
	if _heap.size() > 0 and fmod(_time, 0.35) < delta:
		var h: Dictionary = _heap.pop_front()
		_rides.append({"res": h.res, "t0": _time, "x": float(h.off.x)})
	queue_redraw()

## A load landed on the stash: a pellet joins the heap, then rides the lift line up.
func landed(res: String, amount: int) -> void:
	for k in clampi(amount, 1, 3):
		if _heap.size() < 10:
			_heap.append({"res": res, "off": Vector2(randf_range(-6.0, 6.0), randf_range(-1.5, 0.0))})

## World position of the heap's top (where flying loads aim).
func top() -> Vector2:
	return WorldData.cell_to_pos(_shown) + Vector2(0, TS * 0.5 - 7.0)

func _draw() -> void:
	if _shown.x < 0 or _appear <= 0.0:
		return
	var a := _appear
	var base := WorldData.cell_to_pos(_shown) + Vector2(0, TS * 0.5)
	# the lift line: a taut thread up the shaft, a little pulley at the top of what is drawn
	var top_y := base.y - TS * 7.0
	# a warm lantern glow so the stash reads at a glance through the spoil around it
	var pulse := 0.85 + 0.15 * GameSettings.wave(_time * 3.0)
	draw_circle(base + Vector2(0, -8), 17.0, Color(UiColors.AMBER, 0.10 * a * pulse))
	draw_circle(base + Vector2(0, -8), 10.0, Color(UiColors.GOLD, 0.12 * a * pulse))
	draw_line(Vector2(base.x + 8.0, base.y - 2.0), Vector2(base.x + 8.0, top_y), Color(UiColors.HONEY, 0.55 * a), 1.6)
	draw_circle(Vector2(base.x + 8.0, top_y), 2.2, Color(0.85, 0.75, 0.55, 0.5 * a))
	# a woven leaf mat with a small mound of pellets on it
	var mat := PackedVector2Array([base + Vector2(-11, 0), base + Vector2(11, 0), base + Vector2(9, -2.5), base + Vector2(-9, -2.5)])
	draw_colored_polygon(mat, Color(0.45, 0.55, 0.25, 0.9 * a))
	for i in 5:
		draw_line(base + Vector2(-9 + i * 4.5, -0.3), base + Vector2(-8 + i * 4.5, -2.2), Color(0.3, 0.38, 0.16, a), 1.0)
	for h in _heap:
		var p: Vector2 = base + Vector2(0, -5) + (h.off as Vector2)
		EconIcons.draw(self, str(h.res), p, 7.0, 0.0, a)
	# a marker post with a pennant so the player can spot the stash on screen
	var post := base + Vector2(-12, 0)
	draw_line(post, post + Vector2(0, -22), Color(UiColors.SHEET, a), 3.2)
	draw_line(post, post + Vector2(0, -22), Color(0.85, 0.7, 0.45, a), 1.8)
	var wave := GameSettings.wave(_time * 4.0) * 1.5
	var flag := PackedVector2Array([post + Vector2(0, -22), post + Vector2(12, -18.5 + wave), post + Vector2(0, -15)])
	draw_colored_polygon(flag, Color(UiColors.GOLD, a))
	draw_polyline(PackedVector2Array([flag[0], flag[1], flag[2]]), Color(0.25, 0.12, 0.02, a), 1.0)
	draw_circle(post + Vector2(0, -23), 2.6, Color(UiColors.SHINE, a * pulse))
	for r in _rides:
		var k := clampf((_time - float(r.t0)) / 1.4, 0.0, 1.0)
		var p2 := Vector2(base.x + 8.0, lerpf(base.y - 6.0, top_y, k * k))
		EconIcons.draw(self, str(r.res), p2, 6.5, 0.0, a * (1.0 - k * k))
