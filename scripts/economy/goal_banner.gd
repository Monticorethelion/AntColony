class_name EconGoal
extends Control
## "What next" banner under the resource bar. Picks one goal from colony state:
##   upgrade affordable -> "Mandibles II is ready - open Upgrades!"
##   tier just unlocked a band you haven't reached -> "Reach the rock band at 25 m"
##   otherwise the next Mandibles cost -> "Need 12 iron for Mandibles II" (+ have/need chips)
## A finished goal flashes green with a tick before the next one slides in.

const Y := 74.0
const H := 92.0
## tier -> [depth in m (tiles below surface), text]
const BANDS := {
	1: [25, "Reach the rock band at %d m", "Rock band reached!"],
	2: [110, "Dig down to the amber seams at %d m", "Amber depth reached!"],
	3: [140, "Break into the granite at %d m", "Granite reached!"],
}

var max_depth := 0
var _goal := {}
var _prev := {}
var _swap_t := -10.0
var _done_t := -10.0
var _time := 0.0
var _poll := 0.0
var _hooked: WorldData

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _hook() -> void:
	if Game.world == null or _hooked == Game.world:
		return
	_hooked = Game.world
	max_depth = 0
	var wd := Game.world
	# initial depth: deepest open cell below the surface (cheap one-off scan)
	for y in range(wd.height - 1, wd.surface_y - 1, -1):
		var found := false
		for x in wd.width:
			if wd.tiles[wd.idx(Vector2i(x, y))] == Tiles.AIR:
				found = true
				break
		if found:
			max_depth = y - wd.surface_y
			break
	wd.tile_dug.connect(func(c: Vector2i, _o: int) -> void:
		max_depth = maxi(max_depth, c.y - wd.surface_y))

func compute() -> Dictionary:
	var m := Game.level("mandibles")
	if m < 3:
		var nm := EconUpgrades.tier_name(m + 1)
		var cost := EconUpgrades.cost("mandibles", m + 1)
		if Game.can_afford(cost):
			return {"key": "ready%d" % m, "text": "%s is ready - open Upgrades!" % nm, "prog": 1.0, "kind": "ready", "cost": cost,
				"done": "%s unlocked!" % nm, "m": m}
	if BANDS.has(Game.dig_tier):
		var b: Array = BANDS[Game.dig_tier]
		if max_depth < b[0]:
			return {"key": "depth%d" % Game.dig_tier, "text": b[1] % b[0], "prog": float(max_depth) / b[0],
				"kind": "depth", "detail": "%d / %d m" % [max_depth, b[0]], "done": b[2]}
	if m < 3:
		var nm := EconUpgrades.tier_name(m + 1)
		var cost := EconUpgrades.cost("mandibles", m + 1)
		var worst := ""
		var worst_f := 2.0
		var have := 0.0
		var need := 0.0
		for k: String in cost:
			var f: float = float(Game.get_res(k)) / cost[k]
			have += mini(Game.get_res(k), cost[k])
			need += cost[k]
			if f < worst_f - 0.001: # ties keep the first (most important) cost entry
				worst_f = f
				worst = k
		return {"key": "need%d" % m, "text": "Need %d %s for %s" % [cost[worst], worst, nm], "prog": have / need,
			"kind": "need", "cost": cost, "done": "Enough for %s!" % nm}
	var deep := Game.world.height - Game.world.surface_y if Game.world else 200
	return {"key": "core", "text": "Dig toward the core: %d m" % max_depth, "prog": float(max_depth) / deep, "kind": "depth", "done": "Deeper!"}

## Was the old goal completed (vs. merely replaced, e.g. resources spent elsewhere)?
func _achieved(old: Dictionary, now: Dictionary) -> bool:
	match old.get("kind", ""):
		"ready":
			return Game.level("mandibles") > int(old.get("m", 99))
		"need":
			return now.get("kind", "") == "ready"
	return true

func _process(delta: float) -> void:
	_time += delta
	_hook()
	_poll -= delta
	if _poll <= 0.0:
		_poll = 0.2
		var g := compute()
		if _goal.is_empty() or g.key != _goal.key:
			if not _goal.is_empty() and _achieved(_goal, g):
				_prev = _goal
				_prev.prog = 1.0
				_done_t = _time
				_swap_t = _time + 0.9
			else:
				_swap_t = _time
			_goal = g
		else:
			_goal = g
	queue_redraw()

func _draw() -> void:
	if _goal.is_empty():
		return
	var r := Rect2(14, Y, size.x - 28, H)
	var showing_done := _time < _swap_t and not _prev.is_empty()
	var g: Dictionary = _prev if showing_done else _goal
	var in_t := _time - _swap_t
	var slide := 0.0 if showing_done else (1.0 - clampf(in_t / 0.25, 0.0, 1.0)) * -24.0
	var ready: bool = g.get("kind", "") == "ready"
	var border := Color(0.85, 0.65, 0.35, 0.45)
	if ready:
		border = Color("f2c544").lerp(Color.WHITE, 0.5 + 0.5 * sin(_time * 6.0))
	if showing_done:
		border = Color("8fe07a")
	var bg := Color(0.07, 0.05, 0.035, 0.86)
	if showing_done:
		bg = bg.lerp(Color("2f5a22"), 0.6 * exp(-(_time - _done_t) * 2.0) + 0.25)
	EconDraw.panel(self, r, bg, 18, border, 2, 6)
	var ic := Vector2(r.position.x + 38, r.position.y + 34 + slide)
	if showing_done:
		draw_circle(ic, 18, Color("8fe07a"))
		draw_polyline(PackedVector2Array([ic + Vector2(-9, 0), ic + Vector2(-2, 8), ic + Vector2(10, -8)]), Color(0.08, 0.12, 0.05), 5.0)
	else:
		_draw_flag(ic, ready)
	var tc := Color(1, 0.96, 0.88)
	var text: String = g.get("done", "Done!") if showing_done else g.text
	EconDraw.text(self, Vector2(r.position.x + 70, r.position.y + 30 + slide), text, 24, tc, 4)
	# bottom row: progress bar + cost chips / detail
	var by := r.position.y + 66 + slide
	var bx := r.position.x + 70
	var x := bx
	if g.has("cost") and not showing_done:
		for k: String in g.cost:
			var need: int = g.cost[k]
			var have := mini(Game.get_res(k), need)
			EconIcons.draw(self, k, Vector2(x + 12, by), 24.0)
			var ok := have >= need
			var s := "%d/%d" % [have, need]
			EconDraw.text(self, Vector2(x + 28, by), s, 22, Color("9be07a") if ok else Color(1, 0.9, 0.8), 3)
			x += 40 + EconDraw.text_width(s, 22) + 18
	elif g.has("detail") and not showing_done:
		EconDraw.text(self, Vector2(x, by), g.detail, 22, Color(1, 0.9, 0.75), 3)
		x += EconDraw.text_width(g.detail, 22) + 18
	var bar := Rect2(x, by - 5, r.end.x - 20 - x, 10)
	if bar.size.x > 40:
		EconDraw.panel(self, bar, Color(0, 0, 0, 0.5), 5)
		var p: float = clampf(g.prog, 0.0, 1.0)
		if p > 0.0:
			var fc := Color("8fe07a") if (showing_done or ready) else Color("e0a44a")
			EconDraw.panel(self, Rect2(bar.position, Vector2(maxf(bar.size.x * p, 10), bar.size.y)), fc, 5)

func _draw_flag(c: Vector2, ready: bool) -> void:
	var col := Color("f2c544") if ready else Color("e0a44a")
	draw_line(c + Vector2(-9, 16), c + Vector2(-9, -16), Color(0.9, 0.85, 0.75), 3.0)
	var wave := sin(_time * 4.0) * 2.0
	draw_colored_polygon(PackedVector2Array([c + Vector2(-8, -16), c + Vector2(12, -12 + wave), c + Vector2(-8, -3)]), col)
