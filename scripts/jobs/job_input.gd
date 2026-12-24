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
var _stroke_cells: Array[Vector2i] = []   ## cells this Mark stroke newly marked
var _stroke_moved := false                ## the stroke crossed into another cell (a drag, not a tap)

## Mark strokes paint a 2-wide tunnel (a down stroke adds the column to its right, a sideways stroke
## the row above): room for two diggers abreast at every face, and a tunnel ants pass each other in.
## Taps still mark single tiles / whole veins. Puzzle demos turn it off for tile-exact orders.
var wide_brush := true
var _stroke_first := true

## Rally tool (optional, off by default): put it away after a flag is planted (rally_once) and after
## rally_timeout seconds armed without a touch, back to rally_back; the bar then shows the change.
var rally_once := false
var rally_timeout := 0.0
var rally_back := JobsDef.TOOL_DIG
var _flag_t := 0.0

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
	if bar != null and bar.tool == JobsDef.TOOL_FLAG and bar.armed_job == "":
		_flag_t = 0.0 if not _touches.is_empty() else _flag_t + delta
		if rally_timeout > 0.0 and _flag_t > rally_timeout:
			_put_rally_away("Rally put away")
	else:
		_flag_t = 0.0

var put_back := false   ## the last tool change was the Rally tool putting itself away

func _put_rally_away(why: String) -> void:
	_flag_t = 0.0
	if bar.tool == JobsDef.TOOL_FLAG:
		put_back = true
		bar.set_tool(rally_back)
		if why != "":
			js.toast.emit(why, 0)

func _world(p: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * p

func _over_ui(p: Vector2) -> bool:
	return p.y > get_viewport().get_visible_rect().size.y - JobsBar.PANEL_H

var blocked := false            ## true while a cinematic owns the screen (world taps do nothing)

func _unhandled_input(e: InputEvent) -> void:
	if blocked or Economy.is_staging():
		_touches.clear()
		_end_stroke()
		return
	if e is InputEventScreenTouch:
		if e.pressed:
			if _touches.is_empty() and _over_ui(e.position):
				return
			if _touches.is_empty() and hud != null and hud.ff_hit(e.position):
				hud.toggle_ff()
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
	_stroke_cells.clear()
	_stroke_moved = false
	_stroke_first = true
	_wiped = {"dig": [], "wall": [], "guard": js.guard_flag, "haul": js.haul_flag} if bar.tool == JobsDef.TOOL_CANCEL else {}
	_last_cell = WorldData.pos_to_cell(_world(p))
	_apply(_last_cell)

## A finger just drew these dig marks (new ones only).
signal stroke_marked(cells: Array[Vector2i])
## A finger just changed the map's marks or flags: what it did ("26 marks") and how to take it back.
signal can_undo(what: String, back: Callable)
var _wiped := {}               ## what this Clear stroke rubbed out: {dig, wall: cells; guard, haul: flags}

static func _n(count: int, thing: String) -> String:
	return "%d %s%s" % [count, thing, "" if count == 1 else "s"]

func _offer_marks(cells: Array[Vector2i], thing := "mark") -> void:
	var mine := cells.duplicate()
	can_undo.emit(_n(mine.size(), thing), func() -> void:
		for c: Vector2i in mine:
			if (js.dig_marks if thing == "mark" else js.build_marks).has(c):   # (a tile done or cleared meanwhile stays as it is)
				js.unmark(c))

func _offer_wiped() -> void:
	var was := _wiped
	_wiped = {}
	var n: int = was.dig.size() + was.wall.size() + int(was.guard != js.guard_flag) + int(was.haul != js.haul_flag)
	if n == 0:
		return
	can_undo.emit("clear", func() -> void:
		for c: Vector2i in was.dig:
			js.designate_dig(c)
		for c: Vector2i in was.wall:
			js.designate_build(c)
		if js.guard_flag == JobsSystem.NO_CELL and was.guard != JobsSystem.NO_CELL:
			js.set_guard_flag(was.guard)
		if js.haul_flag == JobsSystem.NO_CELL and was.haul != JobsSystem.NO_CELL:
			js.set_haul_flag(was.haul))

func _end_stroke() -> void:
	if _painting and bar.tool == JobsDef.TOOL_CANCEL and not _wiped.is_empty():
		_offer_wiped()
	elif _painting and not _stroke_cells.is_empty() and (_stroke_moved or bar.tool == JobsDef.TOOL_BUILD):
		_offer_marks(_stroke_cells, "wall" if bar.tool == JobsDef.TOOL_BUILD else "mark")
	if _painting and bar.tool == JobsDef.TOOL_DIG and not _stroke_cells.is_empty():
		js.reach(true)
		var cut := js.stranded()
		var n := 0
		for c in _stroke_cells:
			if cut.has(c):
				n += 1
		if n > 0:
			# (the answer to this very stroke: said before anything about the rock it crossed)
			MsgLine.answer("%d mark%s can't be reached: start next to a tunnel" % [n, "" if n == 1 else "s"], 3.5, UiColors.PEACH)
		if _stroke_moved and n == 0:
			var cells: Array[Vector2i] = []
			cells.assign(_stroke_cells)
			stroke_marked.emit(cells)
	_painting = false

func _paint_to(p: Vector2) -> void:
	var c := WorldData.pos_to_cell(_world(p))
	# Walk a 4-connected line from the last cell (x first, then y) so diagonal drags make stairs.
	var guard := 0
	while _last_cell != c and guard < 200:
		guard += 1
		var d := c - _last_cell
		var step := Vector2i(signi(d.x), 0) if absi(d.x) >= absi(d.y) else Vector2i(0, signi(d.y))
		var prev := _last_cell
		_last_cell += step
		_stroke_moved = true
		_apply(_last_cell)
		if wide_brush and bar.tool == JobsDef.TOOL_DIG:
			var side := Vector2i(1, 0) if step.y != 0 else Vector2i(0, -1)
			if _stroke_first:
				_stroke_first = false
				_apply(prev + side)
			_apply(_last_cell + side)
			cursor_cell = _last_cell

func _apply(c: Vector2i) -> void:
	cursor_cell = c
	cursor_alpha = 1.0
	match bar.tool:
		JobsDef.TOOL_DIG:
			var r := js.designate_dig(c)
			if r != "":
				_stroke_cells.append(c)
			if r == "rejected":
				_stroke_rejects += 1
		JobsDef.TOOL_BUILD:
			if js.designate_build(c):
				_stroke_cells.append(c)
		JobsDef.TOOL_CANCEL:
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var q := c + Vector2i(dx, dy)
					if js.dig_marks.has(q):
						_wiped.dig.append(q)
					if js.build_marks.has(q):
						_wiped.wall.append(q)
					js.clear_marks(q)

func _tap(p: Vector2) -> void:
	if hud != null and hud.briefing_showing():
		hud.start_night()
		return
	if hud != null and hud.result_showing():
		hud.dismiss_result()
		return
	if bar.tool != JobsDef.TOOL_LOOK:
		js.select(null)   # any tap that isn't inspecting closes the inspector card
	if bar.armed_job == "" and bar.tool == JobsDef.TOOL_DIG:
		# a single-tile tap on ore / roots / pebbles marks the whole clump (a drag never does)
		if not _stroke_moved:
			mark_vein(WorldData.pos_to_cell(_world(p)))
		return
	if bar.armed_job != "":
		var job := bar.armed_job
		# Haul and Guard take a place as well as ants: tap an ant to give it the job, tap the ground
		# to send that whole job there (haulers carry brood there / clear spoil there; guards form a
		# line there). Ants win only when the finger is really on one.
		var has_place := job == JobsDef.HAUL or job == JobsDef.GUARD
		var pick := ANT_PICK_PX * (0.5 if has_place else 1.0) / cam.zoom.x
		var a := js.ant_near(_world(p), pick, job)
		if a != null:
			js.assign(a, job)
		elif has_place:
			_place_job_flag(job, WorldData.pos_to_cell(_world(p)))
		else:
			js.toast.emit("Tap closer to an ant.", 0)
		return
	if bar.tool == JobsDef.TOOL_FLAG:
		# the flag goes on a floor the guards can reach: snap to the nearest one, never the sky
		var fc := WorldData.pos_to_cell(_world(p))
		var spot := js.nearest_walkable(fc, 3) if fc.y >= js.world.surface_y - 1 else JobsSystem.NO_CELL
		if spot == JobsSystem.NO_CELL:
			js.toast.emit("Rally flags go in a tunnel.", 0)
		else:
			if rally_once:
				_put_rally_away.call_deferred("")
			_plant(true, spot)   # (its Undo is offered after the tool is put away)
	elif bar.tool == JobsDef.TOOL_LOOK:
		# inspect: the raider wins if it's under the finger, else the nearest ant, else deselect
		var wp := _world(p)
		var r := js.raider_near_pos(wp, ANT_PICK_PX * 1.4 / cam.zoom.x)
		if r != null:
			js.select(r)
			return
		js.select(js.ant_near(wp, ANT_PICK_PX / cam.zoom.x))

## Plant the Rally (guard) or the Haul flag; for a while the old place, or no flag, is one tap away.
func _plant(guard: bool, spot: Vector2i) -> void:
	var was := js.guard_flag if guard else js.haul_flag
	if guard:
		js.set_guard_flag(spot)
	else:
		js.set_haul_flag(spot)
	can_undo.emit.call_deferred("flag", func() -> void:   # (deferred: putting the Rally tool away clears the button)
		if was == JobsSystem.NO_CELL:
			js.drop_flag(guard)
		elif guard:
			js.set_guard_flag(was)
		else:
			js.set_haul_flag(was))
	# say what the flag did
	var n := js.count(JobsDef.GUARD if guard else JobsDef.HAUL)
	if n == 0:
		js.toast.emit("Rally flag set: + on Guard to post guards" if guard else "Haul flag set: + on Haul to send haulers", 0)
	else:
		js.toast.emit("%d %s will hold here" % [n, "guard" if n == 1 else "guards"] if guard else "%d %s will work here" % [n, "hauler" if n == 1 else "haulers"], 0)

## Armed Haul / Guard + a tap on the ground: plant that job's flag (snapped to a reachable floor).
func _place_job_flag(job: String, fc: Vector2i) -> void:
	var spot := js.nearest_walkable(fc, 3) if fc.y >= js.world.surface_y - 1 else JobsSystem.NO_CELL
	if spot == JobsSystem.NO_CELL:
		js.toast.emit("Tap a tunnel floor.", 0)
		return
	if job == JobsDef.HAUL:
		_plant(false, spot)
	else:
		_plant(true, spot)
	cursor_cell = spot
	cursor_alpha = 1.0

const VEIN_TILES := [Tiles.ORE_IRON, Tiles.ORE_SUGAR, Tiles.ORE_AMBER, Tiles.ROOT, Tiles.ROCK, Tiles.FUNGUS]
const VEIN_MAX := 30

## A plain tap with the Mark tool on ore, root, a pebble bed or fungus marks the whole clump of that
## tile (4-connected). Clumps bigger than VEIN_MAX (a full-width rock band) only get the tapped tile.
## Returns how many tiles were newly marked.
func mark_vein(c: Vector2i) -> int:
	var w := js.world
	if not w.in_bounds(c):
		return 0
	var t := w.get_tile(c)
	if not VEIN_TILES.has(t):
		return 0
	var seen := {c: true}
	var q: Array[Vector2i] = [c]
	var i := 0
	while i < q.size() and q.size() <= VEIN_MAX:
		var p := q[i]
		i += 1
		for d in JobsSystem.N4:
			var n := p + d
			if not seen.has(n) and w.in_bounds(n) and w.get_tile(n) == t and not Economy.is_hidden(n):
				seen[n] = true
				q.append(n)
	if q.size() > VEIN_MAX:
		q = [c]
	var n := 0
	var fresh: Array[Vector2i] = q.filter(func(p: Vector2i) -> bool: return _stroke_cells.has(p))   # (the finger marked its own tile as it came down)
	for p in q:
		if js.designate_dig(p) != "":
			n += 1
			fresh.append(p)
	if n > 0:
		_offer_marks(fresh)
	if n > 0 and q.size() > 1:
		js.toast.emit("Marked the whole vein (%d tiles)" % q.size(), 0)
	return n
