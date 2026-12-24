class_name PheromoneField
extends Node2D
## GPU pheromone map. Walking ants stamp soft dots into an offscreen SubViewport that is never
## cleared; every few frames a subtractive rect fades the whole map by one 8-bit step. The result is
## shown as continuous glowing trail lines (pheromone_glow.gdshader): busy highways build up into
## bright amber lines, abandoned routes fade away.
## Channels: R = "home"/exploration trail, G = food trail (laden ants).

const RES := 1.0                 ## map texels per world pixel (thin lines need full resolution)
const DOT_R := 1.5               ## stamp radius, world px: a thin scent line along the floor under the feet

var fade_every := 24             ## frames between one-step fades (one pass lasts ~10 s, a highway ~1 min)
var strength := 40.0 / 255.0     ## stamp intensity per deposit (one mark every ~2 px walked)
var gain := 1.0                  ## display brightness

var _vp: SubViewport
var _dots: MultiMeshInstance2D
var _fade: ColorRect
var _display: Sprite2D
var _buf := PackedFloat32Array()
var _cap := 0
var _n := 0
var _frame := 0
var _pending: Array = []
var _hooked := false         ## [pos, food, amount] stamps queued outside the per-frame pass

func is_ready() -> bool:
	return _vp != null

func setup(world_px: Vector2) -> void:
	if _vp != null:
		return
	_vp = SubViewport.new()
	_vp.size = Vector2i(ceili(world_px.x * RES), ceili(world_px.y * RES))
	_vp.transparent_bg = true
	_vp.disable_3d = true
	_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	_vp.canvas_transform = Transform2D(0.0, Vector2(RES, RES), 0.0, Vector2.ZERO)
	_fade = ColorRect.new()
	_fade.size = world_px
	_fade.color = Color(1.0 / 255.0, 1.0 / 255.0, 1.0 / 255.0, 1.0)
	var fm := CanvasItemMaterial.new()
	fm.blend_mode = CanvasItemMaterial.BLEND_MODE_SUB
	_fade.material = fm
	_fade.visible = false
	_vp.add_child(_fade)
	_dots = MultiMeshInstance2D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_colors = true
	mm.visible_instance_count = 0   # nothing until the first commit: unset stamps are random memory, and the map keeps them
	mm.mesh = _quad(DOT_R)
	mm.custom_aabb = AABB(Vector3(-100000, -100000, -1), Vector3(200000, 200000, 2))
	_dots.multimesh = mm
	var dm := ShaderMaterial.new()
	dm.shader = preload("res://scripts/ants/pheromone_dot.gdshader")
	_dots.material = dm
	_vp.add_child(_dots)
	_display = Sprite2D.new()
	_display.texture = _vp.get_texture()
	_display.centered = false
	_display.scale = Vector2.ONE / RES
	_display.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://scripts/ants/pheromone_glow.gdshader")
	_display.material = sm
	add_child(_display)
	_ensure(128)

func _quad(r: float) -> ArrayMesh:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector2Array([Vector2(-r, -r), Vector2(r, -r), Vector2(r, r), Vector2(-r, r)])
	arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

func _ensure(n: int) -> void:
	if n <= _cap:
		return
	_cap = maxi(n, _cap * 2)
	_dots.multimesh.instance_count = _cap
	_buf.resize(_cap * 12)

## Call begin(), then deposit() per walking ant, then commit() — once per frame.
func begin(max_count: int) -> void:
	# queued stamps wait a few frames: the map's first frame clears the target
	var extra := mini(_pending.size(), 600) if _frame >= 4 else 0
	# stamps accumulate until a frame has actually DRAWN them (physics ticks and rendered frames are
	# not 1:1; resetting per tick lost every stamp of a tick that was never rendered -> dotted trails)
	_ensure(_n + max_count + extra)
	for i in extra:
		var e: Array = _pending[i]
		deposit(e[0], e[1], e[2])
	_pending = _pending.slice(extra)

## Queue a stamp for the next frame (e.g. to lay an established trail along a route at startup).
func queue_stamp(pos: Vector2, food: bool, amount := 1.0) -> void:
	_pending.append([pos, food, amount])

func deposit(pos: Vector2, food: bool, amount: float = 1.0) -> void:
	var o := _n * 12
	_buf[o] = 1.0
	_buf[o + 1] = 0.0
	_buf[o + 2] = 0.0
	_buf[o + 3] = pos.x
	_buf[o + 4] = 0.0
	_buf[o + 5] = 1.0
	_buf[o + 6] = 0.0
	_buf[o + 7] = pos.y
	_buf[o + 8] = 0.0 if food else 1.0
	_buf[o + 9] = 1.0 if food else 0.0
	_buf[o + 10] = 0.0
	_buf[o + 11] = strength * amount
	_n += 1

func commit() -> void:
	_frame += 1
	if _frame % fade_every == 0:
		_fade.visible = true
	var mm := _dots.multimesh
	mm.visible_instance_count = _n
	if _n > 0:
		mm.buffer = _buf
	if not _hooked:
		_hooked = true
		RenderingServer.frame_post_draw.connect(_on_drawn)
	(_display.material as ShaderMaterial).set_shader_parameter("gain", gain)

## A frame has been drawn: its stamps (and a pending fade) are now baked into the map.
func _on_drawn() -> void:
	_n = 0
	if _dots != null:
		_dots.multimesh.visible_instance_count = 0
	if _fade != null:
		_fade.visible = false

func _exit_tree() -> void:
	if _hooked and RenderingServer.frame_post_draw.is_connected(_on_drawn):
		RenderingServer.frame_post_draw.disconnect(_on_drawn)
