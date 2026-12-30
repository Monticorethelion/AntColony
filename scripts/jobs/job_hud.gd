class_name JobsHud
extends Control
## Non-interactive HUD: the inspect card for the ant / raider tapped in Look mode, and the words for
## what a tap / drag will do right now (mode_hint, shown on the game's message line).

var js: JobsSystem
var bar: JobsBar
var font: Font
var _offscreen_t := 0.0
var top_reserved := 0.0   ## screen px at the top owned by other HUD pieces (labels stay below it)

const INSPECT_H := 96.0
const COL_RAID := Color("ff8a8a")

func setup(sys: JobsSystem, b: JobsBar) -> void:
	js = sys
	bar = b
	font = ThemeDB.fallback_font
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

## Space the inspect card takes above the bottom panel. (Asking also runs the card's off-screen timer.)
func inspect_height() -> float:
	return INSPECT_H + 8.0 if _inspect_target() != null else 0.0

func _inspect_target() -> Object:
	var s := js.selected
	if s == null or not is_instance_valid(s):
		return null
	if js.time - js.selected_t > JobsSystem.INSPECT_TIMEOUT:
		js.select(null)
		return null
	if s is JobsRaider and not (s as JobsRaider).visible_in_world():
		return null
	# the card is about something the player can see: once it leaves the view (camera panned away,
	# or it walked off) the card closes instead of describing an ant nobody is looking at
	var sp := get_viewport().get_canvas_transform() * (s as Node2D).position
	var view := Rect2(0, top_reserved, size.x, size.y - JobsBar.PANEL_H - top_reserved)
	if not view.grow(-6.0).has_point(sp):
		_offscreen_t += get_process_delta_time()
		if _offscreen_t > 0.4:
			_offscreen_t = 0.0
			js.select(null)
			return null
	else:
		_offscreen_t = 0.0
	return s

func _process(_delta: float) -> void:
	queue_redraw()

func _draw() -> void:
	var tgt := _inspect_target()
	if tgt != null:
		_draw_inspect(Rect2(10, size.y - JobsBar.PANEL_H - INSPECT_H - 8, size.x - 20, INSPECT_H), tgt)

func _raider_icon(c: Vector2, col: Color) -> void:
	draw_set_transform(c, 0, Vector2(1.0, 0.7))
	draw_circle(Vector2.ZERO, 9, col)
	draw_set_transform(Vector2.ZERO)
	draw_circle(c + Vector2(10, -1), 4, col)
	for i in 3:
		draw_line(c + Vector2(-5 + i * 5, 4), c + Vector2(-8 + i * 5, 10), col, 2.0)

func _draw_inspect(r: Rect2, o: Object) -> void:
	var col := COL_RAID
	var title := "Raider beetle"
	var line := ""
	var sub := ""
	var job := ""
	if o is JobsRaider:
		var rd := o as JobsRaider
		line = rd.status_line()
		sub = "HP %d / %d" % [ceili(rd.hp), int(JobsRaider.MAX_HP)]
	else:
		var a := o as Ant
		var b: JobsBrain = js.brains.get(a)
		if b == null:
			return
		job = a.job
		col = JobsDef.COLOR[job]
		title = "%s #%d" % [{JobsDef.DIG: "Digger", JobsDef.HAUL: "Hauler", JobsDef.BUILD: "Builder",
			JobsDef.GUARD: "Guard", JobsDef.IDLE: "Idle ant"}[job], js.ant_number(a)]
		line = b.describe()
		sub = _job_queue(job)
	JobsDef.draw_round_frame(self, r, 16, Color(0.09, 0.07, 0.06, 0.95), Color(col, 0.9), 3)
	var ic := r.position + Vector2(44, r.size.y * 0.5)
	draw_circle(ic, 30, Color(col, 0.18))
	if job != "":
		JobsDef.draw_icon(self, job, ic, 34, col)
	else:
		_raider_icon(ic - Vector2(2, 0), col)
	draw_string(font, r.position + Vector2(86, 32), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, col.lightened(0.25))
	draw_string(font, r.position + Vector2(86, 60), line, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 100, 22, Color(1, 1, 1, 0.95))
	draw_string(font, r.position + Vector2(86, 86), sub, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 100, 22, Color(1, 1, 1, 0.55))

## What's queued for a job, in words.
func _job_queue(job: String) -> String:
	match job:
		JobsDef.DIG:
			var s := js.dig_summary()
			var parts: Array[String] = []
			if s.face > 0:
				parts.append("%d at the face" % s.face)
			if s.behind > 0:
				parts.append("%d behind it" % s.behind)
			if s.no_path > 0:
				parts.append("%d unreachable" % s.no_path)
			if s.hard > 0:
				parts.append("%d too hard" % s.hard)
			return "Queue: " + (", ".join(parts) if not parts.is_empty() else "empty")
		JobsDef.HAUL:
			return "%d loose item%s waiting" % [js.unclaimed_pickups(), "" if js.unclaimed_pickups() == 1 else "s"]
		JobsDef.BUILD:
			return "%d wall tile%s queued · %d dirt in store" % [js.build_marks.size(), "" if js.build_marks.size() == 1 else "s", js.material_stock()]
		JobsDef.GUARD:
			return "Rally flag set" if js.guard_flag != JobsSystem.NO_CELL else "Tip: tap Guard, then tap a tunnel"
	return "Tip: tap a job card, then tap this ant"

## What a tap / drag does right now ("Tap ants to make them diggers"), for the message line.
func mode_hint() -> String:
	if bar.armed_job == JobsDef.HAUL:
		return "Tap ants: haulers  ·  tap ground: carry/clear there"
	if bar.armed_job == JobsDef.GUARD:
		return "Tap ants: guards  ·  tap ground: guards hold there"
	if bar.armed_job != "":
		return "Tap ants to make them %s  ·  tap card to stop" % {
			JobsDef.DIG: "diggers", JobsDef.HAUL: "haulers", JobsDef.BUILD: "builders",
			JobsDef.GUARD: "guards", JobsDef.IDLE: "rest"}[bar.armed_job]
	match bar.tool:
		"w_seal":
			return "Tap a tunnel to preview a seal, tap again to build"
		"w_drain":
			return "Tap a low floor to place a drain"
		"w_slope":
			return "Tap a tunnel to lay a slope (tap Slope to flip)"
		JobsDef.TOOL_DIG:
			return "Drag over earth to mark it for digging"
		JobsDef.TOOL_BUILD:
			return "Drag over open space to wall it (1 dirt each)"
		JobsDef.TOOL_FLAG:
			return "Tap where guards should rally"
		JobsDef.TOOL_CANCEL:
			return "Drag to erase marks and flags"
	var idle := js.count(JobsDef.IDLE)
	if idle > 0:
		return "%d idle  ·  tap an ant to inspect  ·  drag to look" % idle
	return "Tap an ant to inspect  ·  drag to look"
