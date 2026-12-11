class_name JobsHud
extends Control
## Non-interactive HUD: colony store at the top, a toast line under it, and a mode hint pill just
## above the bottom panel that always says what a tap/drag will do right now.

var js: JobsSystem
var bar: JobsBar
var font: Font
var _toast := ""
var _toast_kind := 0
var _toast_t := 99.0
var _bump := {}        ## res -> time it last changed (chip bounce)
var _t := 0.0

const SHOWN_RES: Array[String] = ["dirt", "clay", "sugar", "stone", "fiber", "iron", "amber", "fungus"]

func setup(sys: JobsSystem, b: JobsBar) -> void:
	js = sys
	bar = b
	font = ThemeDB.fallback_font
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	js.toast.connect(show_toast)
	Game.resources_changed.connect(func(id: String, _v: int): _bump[id] = _t)
	Game.event.connect(_on_event)

func show_toast(text: String, kind: int) -> void:
	_toast = text
	_toast_kind = kind
	_toast_t = 0.0

func _on_event(kind: String, data: Dictionary) -> void:
	if kind == "dig_rejected":
		var t: int = data.get("tile", Tiles.ROCK)
		var names := {Tiles.ROOT: "Root", Tiles.ROCK: "Rock", Tiles.ORE_IRON: "Iron ore",
			Tiles.ORE_AMBER: "Amber", Tiles.GRANITE: "Granite"}
		show_toast("%s is too tough: needs dig tier %d. Ants will skip it." % [names.get(t, "That"), Tiles.tier(t)], 1)

func _process(delta: float) -> void:
	_t += delta
	_toast_t += delta
	queue_redraw()

func _draw() -> void:
	if js == null:
		return
	var w := size.x
	# --- top store bar
	JobsDef.draw_round_rect(self, Rect2(8, 8, w - 16, 58), 16, Color(0.09, 0.07, 0.06, 0.88))
	var x := 22.0
	for r in SHOWN_RES:
		var v := Game.get_res(r)
		if v == 0 and r != "dirt" and r != "clay":
			continue
		var k := clampf(1.0 - (_t - float(_bump.get(r, -9.0))) / 0.35, 0.0, 1.0)
		var rad := 9.0 + 4.0 * k
		draw_circle(Vector2(x + 10, 37), rad, JobsDef.res_color(r))
		draw_arc(Vector2(x + 10, 37), rad, 0, TAU, 20, Color(0, 0, 0, 0.5), 1.5)
		var s := "%s %d" % [r, v]
		draw_string(font, Vector2(x + 26, 45), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(1, 1, 1, 0.92).lerp(Color("fff0b0"), k))
		x += 40 + font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
	var ants := "%d ants" % js.ants.size()
	var aw := font.get_string_size(ants, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
	draw_string(font, Vector2(w - 24 - aw, 45), ants, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(1, 1, 1, 0.6))
	# --- toast
	if _toast != "" and _toast_t < 3.2:
		var a := clampf(minf(_toast_t / 0.15, (3.2 - _toast_t) / 0.4), 0.0, 1.0)
		var col: Color = [Color("e8e2c8"), Color("ff8a6b"), Color("9be07e")][_toast_kind]
		var tw := font.get_string_size(_toast, HORIZONTAL_ALIGNMENT_LEFT, w - 80, 22).x
		var r := Rect2((w - tw) * 0.5 - 18, 76 - 6 * (1.0 - a), tw + 36, 44)
		JobsDef.draw_round_frame(self, r, 12, Color(0.1, 0.07, 0.06, 0.92 * a), Color(col, a), 2)
		draw_string(font, r.position + Vector2(18, 30), _toast, HORIZONTAL_ALIGNMENT_LEFT, w - 80, 22, Color(col, a))
	# --- mode hint pill above the panel
	var hint := _hint()
	var hc := _hint_color()
	var hw := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
	var hy := size.y - JobsBar.PANEL_H - 54
	var hr := Rect2((w - hw) * 0.5 - 18, hy, hw + 36, 42)
	JobsDef.draw_round_frame(self, hr, 21, Color(0.09, 0.07, 0.06, 0.9), Color(hc, 0.8), 2)
	draw_string(font, hr.position + Vector2(18, 29), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, hc.lightened(0.2))

func _hint() -> String:
	if bar.armed_job != "":
		return "Tap ants to make them %s  ·  tap card to stop" % {
			JobsDef.DIG: "diggers", JobsDef.HAUL: "haulers", JobsDef.BUILD: "builders",
			JobsDef.GUARD: "guards", JobsDef.IDLE: "rest"}[bar.armed_job]
	match bar.tool:
		JobsDef.TOOL_DIG:
			return "Drag over earth to mark it for digging"
		JobsDef.TOOL_BUILD:
			return "Drag over open space to wall it (1 dirt/clay each)"
		JobsDef.TOOL_FLAG:
			return "Tap where guards should rally"
		JobsDef.TOOL_CANCEL:
			return "Drag to erase marks and flags"
	var idle := js.count(JobsDef.IDLE)
	if idle > 0:
		return "%d idle  ·  drag to look  ·  pick a tool or job" % idle
	return "Drag to look  ·  two fingers pan in any tool"

func _hint_color() -> Color:
	if bar.armed_job != "":
		return JobsDef.COLOR[bar.armed_job]
	return JobsDef.TOOL_COLOR.get(bar.tool, Color("d9d2c5"))
