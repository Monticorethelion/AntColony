class_name JobsInput
extends Node
## World touch handling for the jobs piece, designed so tools never fight the camera:
##  - Look tool: one finger pans.
##  - Mark / Wall / Clear: one finger paints (4-connected strokes, so a diagonal drag becomes a
##    walkable staircase); two fingers pan (and the camera rig pinch-zooms).
##  - Rally / armed job: a tap acts (place flag / assign the tapped ant); a drag pans instead.
## Only ScreenTouch/ScreenDrag are handled; desktop mice arrive as emulated touch.

var js: JobsSystem
var bar: JobsBar
var cam: CameraRig
var hud: JobsHud                ## optional: result card dismissal

var tool := ""                 ## mirror of bar.tool for the overlay cursor
var cursor_cell := Vector2i.ZERO
var cursor_alpha := 0.0

var _touches := {}             ## index -> screen pos
var _painting := false
var _last_cell := Vector2i.ZERO
var _start := Vector2.ZERO
var _moved := false
var _multi := false            ## this gesture used two fingers at some point
var _stroke_rejects := 0

const TAP_SLOP := 16.0
const ANT_PICK_PX := 44.0

func setup(sys: JobsSystem, b: JobsBar, c: CameraRig) -> void:
	js = sys
	bar = b
	cam = c
	cam.drag_enabled = false   # we decide when one finger pans
	bar.mode_changed.connect(func(): tool = bar.tool)
	tool = bar.tool

func _process(delta: float) -> void:
	if not _painting:
		cursor_alpha = maxf(0.0, cursor_alpha - delta * 3.0)

func _world(p: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * p

func _over_ui(p: Vector2) -> bool:
	return p.y > get_viewport().get_visible_rect().size.y - JobsBar.PANEL_H

var blocked := false            ## true while a cinematic owns the screen (world taps do nothing)

func _unhandled_input(e: InputEvent) -> void:
	if blocked or Economy.is_staging():
		_touches.clear()
		_painting = false
		return
	if e is InputEventScreenTouch:
		if e.pressed:
			if _touches.is_empty() and _over_ui(e.position):
				return
			_touches[e.index] = e.position
			if _touches.size() == 1:
				_start = e.position
				_moved = false
				_multi = false
				if _paints():
					_begin_stroke(e.position)
			else:
				_multi = true
				_end_stroke()
		else:
			if not _touches.has(e.index):
				return
			_touches.erase(e.index)
			if _touches.is_empty():
				if not _moved and not _multi:
					_tap(e.position)
				_end_stroke()
	elif e is InputEventScreenDrag:
		if not _touches.has(e.index):
			return
		_touches[e.index] = e.position
		if _touches.size() >= 2:
			# two-finger pan: move by the average finger motion
			_pan(e.relative / float(_touches.size()))
			return
		if _painting:
			_paint_to(e.position)
			return
		if e.position.distance_to(_start) > TAP_SLOP:
			_moved = true
		if _moved:
			_pan(e.relative)

func _pan(rel: Vector2) -> void:
	cam.position -= rel / cam.zoom
	cam.clamp_to_bounds()

func _paints() -> bool:
	return bar.armed_job == "" and (bar.tool == JobsDef.TOOL_DIG or bar.tool == JobsDef.TOOL_BUILD or bar.tool == JobsDef.TOOL_CANCEL)

func _begin_stroke(p: Vector2) -> void:
	_painting = true
	_stroke_rejects = 0
	_last_cell = WorldData.pos_to_cell(_world(p))
	_apply(_last_cell)

func _end_stroke() -> void:
	_painting = false

func _paint_to(p: Vector2) -> void:
	var c := WorldData.pos_to_cell(_world(p))
	# Walk a 4-connected line from the last cell (x first, then y) so diagonal drags make stairs.
	var guard := 0
	while _last_cell != c and guard < 200:
		guard += 1
		var d := c - _last_cell
		var step := Vector2i(signi(d.x), 0) if absi(d.x) >= absi(d.y) else Vector2i(0, signi(d.y))
		_last_cell += step
		_apply(_last_cell)

func _apply(c: Vector2i) -> void:
	cursor_cell = c
	cursor_alpha = 1.0
	match bar.tool:
		JobsDef.TOOL_DIG:
			if js.designate_dig(c) == "rejected":
				_stroke_rejects += 1
		JobsDef.TOOL_BUILD:
			js.designate_build(c)
		JobsDef.TOOL_CANCEL:
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					js.clear_marks(c + Vector2i(dx, dy))

func _tap(p: Vector2) -> void:
	if hud != null and hud.result_showing():
		hud.dismiss_result()
		return
	if bar.armed_job != "":
		var a := js.ant_near(_world(p), ANT_PICK_PX / cam.zoom.x, bar.armed_job)
		if a != null:
			js.assign(a, bar.armed_job)
		else:
			js.toast.emit("Tap closer to an ant.", 0)
		return
	if bar.tool == JobsDef.TOOL_FLAG:
		js.set_guard_flag(WorldData.pos_to_cell(_world(p)))
	elif bar.tool == JobsDef.TOOL_LOOK:
		# inspect: the raider wins if it's under the finger, else the nearest ant, else deselect
		var wp := _world(p)
		var r := js.raider_near_pos(wp, ANT_PICK_PX * 1.4 / cam.zoom.x)
		if r != null:
			js.select(r)
			return
		js.select(js.ant_near(wp, ANT_PICK_PX / cam.zoom.x))
