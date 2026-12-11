class_name DesignationLayer
extends Node2D
## Overlay for WorldData.FLAG_DESIGNATED tiles: marching diagonal hatch (shader, so no per-frame
## redraw), a crisp pulsing outline around each designated region, and a red hatch + padlock on tiles
## the colony's mandibles can't bite yet (tier above Game.dig_tier).
## Flags change without signals, so the visible area is polled a few times a second.

const GOLD := Color(1.0, 0.8, 0.28)
const RED := Color(1.0, 0.3, 0.22)

const SHADER := """
shader_type canvas_item;
varying vec2 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy; }
void fragment() {
	float s = fract((wp.x + wp.y) / 6.0 - TIME * 0.8);
	float stripe = smoothstep(0.35, 0.45, s) - smoothstep(0.75, 0.85, s);
	COLOR.a *= mix(0.16, 0.5, stripe);
}
"""

var world: WorldData
var _outline: Node2D
var _cells: Array[Vector2i] = []
var _sig := 0
var _poll := 0.0
var _t := 0.0

func setup(wd: WorldData) -> void:
	world = wd
	var sh := Shader.new()
	sh.code = SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	material = m
	_outline = Node2D.new()
	_outline.draw.connect(_draw_outline)
	add_child(_outline)

func _process(delta: float) -> void:
	_t += delta
	_outline.modulate.a = 0.75 + 0.25 * sin(_t * 5.0)
	_poll -= delta
	if _poll > 0.0 or world == null:
		return
	_poll = 0.1
	var xf := get_canvas_transform().affine_inverse()
	var vr := get_viewport_rect()
	var a := WorldData.pos_to_cell(xf * vr.position) - Vector2i(2, 2)
	var b := WorldData.pos_to_cell(xf * vr.end) + Vector2i(2, 2)
	var cells: Array[Vector2i] = []
	var sig := Game.dig_tier * 7919
	for y in range(maxi(a.y, 0), mini(b.y + 1, world.height)):
		for x in range(maxi(a.x, 0), mini(b.x + 1, world.width)):
			var i := y * world.width + x
			if world.flags[i] & WorldData.FLAG_DESIGNATED and world.tiles[i] != Tiles.AIR:
				cells.append(Vector2i(x, y))
				sig = (sig * 31 + i) & 0x7fffffff
	sig = (sig * 31 + cells.size()) & 0x7fffffff
	if sig != _sig:
		_sig = sig
		_cells = cells
		queue_redraw()
		_outline.queue_redraw()

func _blocked(c: Vector2i) -> bool:
	return Tiles.tier(world.get_tile(c)) > Game.dig_tier

func _draw() -> void:
	var ts := float(Tiles.TILE_SIZE)
	for c in _cells:
		draw_rect(Rect2(Vector2(c) * ts, Vector2(ts, ts)), RED if _blocked(c) else GOLD)

func _is_des(c: Vector2i) -> bool:
	return world.has_flag(c, WorldData.FLAG_DESIGNATED) and world.is_solid(c)

func _draw_outline() -> void:
	var ts := float(Tiles.TILE_SIZE)
	for c in _cells:
		var col := RED if _blocked(c) else GOLD
		var p := Vector2(c) * ts
		var dark := Color(0, 0, 0, 0.55)
		if not _is_des(c + Vector2i(0, -1)):
			_outline.draw_line(p + Vector2(0, 0.5), p + Vector2(ts, 0.5), col, 1.0)
		if not _is_des(c + Vector2i(0, 1)):
			_outline.draw_line(p + Vector2(0, ts - 0.5), p + Vector2(ts, ts - 0.5), col, 1.0)
			_outline.draw_line(p + Vector2(0, ts + 0.5), p + Vector2(ts, ts + 0.5), dark, 1.0)
		if not _is_des(c + Vector2i(-1, 0)):
			_outline.draw_line(p + Vector2(0.5, 0), p + Vector2(0.5, ts), col, 1.0)
		if not _is_des(c + Vector2i(1, 0)):
			_outline.draw_line(p + Vector2(ts - 0.5, 0), p + Vector2(ts - 0.5, ts), col, 1.0)
		# small corner pip so even single tiles read as "marked"
		_outline.draw_rect(Rect2(p + Vector2(ts * 0.5 - 1, ts * 0.5 - 1), Vector2(2, 2)), Color(col, 0.8))
		if _blocked(c) and _exposed(c):
			_padlock(p + Vector2(ts * 0.5, ts * 0.55), col)

func _exposed(c: Vector2i) -> bool:
	for d in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
		if world.is_open(c + d):
			return true
	return false

func _padlock(p: Vector2, col: Color) -> void:
	_outline.draw_rect(Rect2(p + Vector2(-3.5, -1), Vector2(7, 5.5)), Color(0.08, 0.03, 0.02, 0.9))
	_outline.draw_rect(Rect2(p + Vector2(-3, -0.5), Vector2(6, 4.5)), col)
	_outline.draw_arc(p + Vector2(0, -1.5), 2.2, PI, TAU, 8, col, 1.2)
	_outline.draw_rect(Rect2(p + Vector2(-0.5, 0.8), Vector2(1, 1.6)), Color(0.1, 0.03, 0.02))
