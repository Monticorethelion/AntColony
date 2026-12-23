class_name DesignationLayer
extends Node2D
## Overlay for WorldData.FLAG_DESIGNATED tiles: marching diagonal hatch (shader, so no per-frame
## redraw), a crisp pulsing outline around each designated region, and a red hatch + padlock on tiles
## the colony's mandibles can't bite yet (tier above Game.dig_tier).
## Flags change without signals, so the visible area is polled a few times a second.

const GOLD := Color(1.0, 0.8, 0.28)
const RED := Color(1.0, 0.3, 0.22)
const BLUE := Color(0.55, 0.7, 0.95)   ## marked but unreachable: nobody can get next to it yet

const SHADER := """
shader_type canvas_item;
varying vec2 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy; }
void fragment() {
	// thin, faint stripes: the mark must never hide the earth (or its cracks) underneath
	float s = fract((wp.x + wp.y) / 6.0 - TIME * 0.8);
	float stripe = smoothstep(0.42, 0.5, s) - smoothstep(0.62, 0.7, s);
	COLOR.a *= mix(0.03, 0.26, stripe);
}
"""

var world: WorldData
var _outline: Node2D
var _cells: Array[Vector2i] = []
var _sig := 0
var _poll := 0.0
var _t := 0.0
var unreachable := {}   ## cell -> true, set by whoever runs the diggers (e.g. DigCrew.unreachable)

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
	_outline.modulate.a = 0.75 + 0.25 * GameSettings.wave(_t * 5.0)
	_poll -= delta
	if _poll > 0.0 or world == null:
		return
	_poll = 0.1
	var xf := get_canvas_transform().affine_inverse()
	var vr := get_viewport_rect()
	var a := WorldData.pos_to_cell(xf * vr.position) - Vector2i(2, 2)
	var b := WorldData.pos_to_cell(xf * vr.end) + Vector2i(2, 2)
	var cells: Array[Vector2i] = []
	var z := get_canvas_transform().get_scale().x
	var sig := Game.dig_tier * 7919 + unreachable.size() * 104729 + int(z * 20.0)
	for y in range(maxi(a.y, 0), mini(b.y + 1, world.height)):
		for x in range(maxi(a.x, 0), mini(b.x + 1, world.width)):
			var i := y * world.width + x
			if world.flags[i] & WorldData.FLAG_DESIGNATED and world.tiles[i] != Tiles.AIR:
				cells.append(Vector2i(x, y))
				sig = (sig * 31 + i * 2 + (1 if world.damage[i] > 0.0 else 0)) & 0x7fffffff
	sig = (sig * 31 + cells.size()) & 0x7fffffff
	if sig != _sig:
		_sig = sig
		_cells = cells
		queue_redraw()
		_outline.queue_redraw()

func _blocked(c: Vector2i) -> bool:
	return Tiles.tier(world.get_tile(c)) > Game.dig_tier

func _col(c: Vector2i) -> Color:
	if unreachable.has(c):
		return BLUE
	return RED if _blocked(c) else GOLD

func _draw() -> void:
	var ts := float(Tiles.TILE_SIZE)
	for c in _cells:
		# a tile already being bitten drops its hatch so its crack stages read cleanly
		if world.damage[world.idx(c)] > 0.0:
			continue
		draw_rect(Rect2(Vector2(c) * ts, Vector2(ts, ts)), _col(c))

func _is_des(c: Vector2i) -> bool:
	return world.has_flag(c, WorldData.FLAG_DESIGNATED) and world.is_solid(c)

func _draw_outline() -> void:
	var ts := float(Tiles.TILE_SIZE)
	var box := Rect2i()  ## bounds of the unreachable cells (label goes in the middle)
	for c in _cells:
		var col := _col(c)
		var p := Vector2(c) * ts
		if unreachable.has(c):
			box = Rect2i(c, Vector2i.ONE) if box.size == Vector2i.ZERO else box.expand(c).expand(c + Vector2i.ONE)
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
		_outline.draw_rect(Rect2(p + Vector2(ts * 0.5 - 0.75, ts * 0.5 - 0.75), Vector2(1.5, 1.5)), Color(col, 0.45))
		if _blocked(c) and _exposed(c) and not unreachable.has(c):
			_padlock(p + Vector2(ts * 0.5, ts * 0.55), col)
	if box.size != Vector2i.ZERO:
		_tag((Vector2(box.position) + Vector2(box.size) * 0.5) * ts + Vector2(0, 4), "NO WAY IN YET")

## World-space tag drawn at a constant ~24 px on screen, whatever the zoom (readable on a phone).
func _tag(p: Vector2, text: String) -> void:
	var f := ThemeDB.fallback_font
	var fs := 24
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var z := maxf(get_canvas_transform().get_scale().x, 0.1)
	_outline.draw_set_transform(p, 0.0, Vector2.ONE / z)
	_outline.draw_rect(Rect2(-w * 0.5 - 12, -34, w + 24, 40), Color(0.06, 0.08, 0.14, 0.85))
	_outline.draw_rect(Rect2(-w * 0.5 - 12, -34, w + 24, 40), BLUE, false, 3.0)
	_outline.draw_string(f, Vector2(-w * 0.5, -5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.85, 0.92, 1.0))
	_outline.draw_set_transform(Vector2.ZERO)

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
