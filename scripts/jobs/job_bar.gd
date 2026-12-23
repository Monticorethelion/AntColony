class_name JobsBar
extends Control
## Bottom control panel (portrait). Row 1: designation tools (Look / Mark / Wall / Rally / Clear).
## Row 2: one card per job with a live count, what that job is waiting on, and −/+ buttons.
## Tapping a card's body arms that job like a Lemmings skill: every ant you then tap becomes that job.
## "+" grabs the idle ant nearest to the job's work; "−" sends that job's least-busy ant back to idle.

signal mode_changed
signal extra_pressed(id: String)   ## a game-added button in the tool row (e.g. "menu")

## Height of the panel (static so the other pieces can lay out around it before it exists).
static var PANEL_H := 290.0
static var inset := 0.0           ## screen under the buttons that belongs to the phone (a rounded edge, a system bar)
const MARGIN := 10.0
const TOOL_H := 82.0
const CARD_H := 178.0
## Compact layout for a phone game that wants the world to have the screen: a slimmer tool row and
## short job cards (icon + name + count + status on one band, then big −/+ buttons). Same hit kinds.
static var compact := false
const C_MARGIN := 8.0
## Touch sizes: 84 units are Android's 48 dp on a normal phone (720 units across a 411 dp screen).
const C_TOOL_H := 84.0
const C_BAND_H := 62.0            ## a card's upper part: icon, name, count, what the ants are doing
const C_PM_H := 84.0              ## the - / + under it
const C_CARD_H := C_BAND_H + C_PM_H
const C_IDLE_K := 0.6             ## the Idle card has no buttons: this share of a job card's width
const C_PM_GAP := 16.0            ## bare card between the faces of - and + (a tap there still counts for its side)
const C_FS := UiType.SMALL                  ## smallest text on the panel

## Switch every JobsBar to the compact layout (call before building the HUD).
static func use_compact(on := true) -> void:
	compact = on
	PANEL_H = (C_MARGIN * 3.0 + C_TOOL_H + C_CARD_H + 2.0) if on else 290.0
	PANEL_H += inset

var js: JobsSystem
var tool := JobsDef.TOOL_LOOK   ## active designation tool ("" while a job is armed)
var armed_job := ""             ## job assigned by tapping ants, "" if none
var font: Font
var _hits: Array = []           ## {rect, kind, id}
var _flash := {}                ## hit key -> time pressed
var _t := 0.0
const HOLD_AFTER := 0.4          ## seconds a finger rests on + or - before it repeats
const HOLD_EVERY := 0.13
var _hold := {}                 ## the + or - under a resting finger
var _hold_t := 0.0
var busy := Callable()          ## () -> bool: a card or sheet owns the screen (it swallows the finger's release)
var _press_t := -9.0            ## the last press on the panel (its flash fades every frame)
var _pace := RedrawPace.new()
## Game-added buttons at the end of the tool row: {id, name, color, badge (String), pulse (bool)}.
var extras: Array = []
## Water sub-row: the tool row swaps to Back / Seal / Drain / Slope (FluidTools engineering). The
## active water tool shows as `tool` = "w_seal" / "w_drain" / "w_slope".
var water_mode := false
var slope_dir := 1
const WATER_TOOLS: Array[String] = ["w_back", "w_seal", "w_drain", "w_slope"]
const WATER_NAME := {"w_back": "Back", "w_seal": "Seal", "w_drain": "Cistern", "w_slope": "Slope"}
const WATER_COLOR := UiColors.STREAM

var _point: Array = []           ## hit keys ("plusguard", "toolflag") with a ring round them, until ...
var _point_until := -1.0

## Ring these controls for a while ("this is where you do it"); touching one ends its ring.
func point(keys: Array, secs: float) -> void:
	_point = keys.duplicate()
	_point_until = _t + secs
	queue_redraw()

func setup(sys: JobsSystem) -> void:
	js = sys
	font = ThemeDB.fallback_font
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	offset_top = -PANEL_H
	offset_bottom = 0
	mouse_filter = Control.MOUSE_FILTER_STOP
	js.jobs_changed.connect(queue_redraw)

func set_water_mode(on: bool) -> void:
	water_mode = on
	set_tool(JobsDef.TOOL_LOOK if not on else "w_seal")

func is_water_tool() -> bool:
	return tool.begins_with("w_")

func set_tool(t: String) -> void:
	if t == "w_back":
		water_mode = false
		t = JobsDef.TOOL_LOOK
	elif t == "w_slope" and tool == "w_slope":
		slope_dir = -slope_dir
	tool = t
	armed_job = ""
	mode_changed.emit()
	queue_redraw()

func arm_job(job: String) -> void:
	if armed_job == job:
		set_tool(JobsDef.TOOL_LOOK)
		return
	armed_job = job
	tool = ""
	mode_changed.emit()
	queue_redraw()

func _process(delta: float) -> void:
	_t += delta
	if not _hold.is_empty() and busy.is_valid() and busy.call():
		_hold = {}
	if not _hold.is_empty():   # a held + or - goes on moving ants
		_hold_t -= delta
		if _hold_t <= 0.0:
			_hold_t = HOLD_EVERY
			if not is_visible_in_tree() or (js.count(JobsDef.IDLE) if _hold.kind == "plus" else js.count(_hold.id)) <= 0:
				_hold = {}
			else:
				_activate(_hold)
	if _pace.due(_t - _press_t < 0.4 or not _point.is_empty()):
		queue_redraw()

# ---------------------------------------------------------------- input

func _gui_input(e: InputEvent) -> void:
	# Touch is emulated as mouse for the GUI (project setting), so handling mouse covers both.
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed:
		_hold = {}
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.pressed:
		for h in _hits:
			if (h.rect as Rect2).has_point(e.position):
				_activate(h)
				if h.kind == "plus" or h.kind == "minus":
					_hold = h
					_hold_t = HOLD_AFTER
				break
		accept_event()

func _activate(h: Dictionary) -> void:
	_flash[h.kind + h.id] = _t
	_press_t = _t
	_point.erase(h.kind + h.id)
	match h.kind:
		"tool":
			set_tool(h.id)
		"extra":
			extra_pressed.emit(h.id)
		"card":
			arm_job(h.id)
		"plus":
			if js.count(JobsDef.IDLE) > 0:
				js.assign_nearest(h.id)
			else:
				_borrow_for(h.id)
		"minus":
			if js.unassign_one(h.id) == null:
				js.toast.emit("No %s ants to free." % JobsDef.NAME[h.id].to_lower(), 1)

## "+" with nobody idle: move one ant over from the biggest other job (never below one), and say so.
func _borrow_for(job: String) -> void:
	var from := ""
	var most := 1
	for j in [JobsDef.DIG, JobsDef.HAUL, JobsDef.BUILD, JobsDef.GUARD]:
		if j != job and js.count(j) > most:
			most = js.count(j)
			from = j
	if from == "":
		js.toast.emit("No spare ants: tap a job's − first", 1)
		return
	if js.unassign_one(from) != null and js.assign_nearest(job) != null:
		js.toast.emit("Moved an ant from %s to %s" % [JobsDef.NAME[from], JobsDef.NAME[job]], 0)

## Screen-space centre of a button (used by the autoplay script to tap it for real).
func button_center(kind: String, id: String) -> Vector2:
	for h in _hits:
		if h.kind == kind and h.id == id:
			return global_position + (h.rect as Rect2).get_center()
	return Vector2.ZERO

# ---------------------------------------------------------------- drawing

func _draw() -> void:
	if js == null:
		return
	_hits.clear()
	var x0 := UiShape.margin(size.x)   # on a very wide screen the buttons keep together in the middle
	var w := size.x - x0 * 2.0
	# panel
	JobsDef.draw_round_rect(self, Rect2(0, 0, size.x, PANEL_H + 30), UiShape.SHEET, Color(UiColors.SHEET, 0.96))
	draw_line(Vector2(22, 1), Vector2(size.x - 22, 1), Color(UiColors.HONEY, 0.18), 2.0)
	var n := JobsDef.TOOLS.size()
	var mg := C_MARGIN if compact else MARGIN
	var bw := (w - mg * (n + 1)) / n
	var y := mg
	var th := C_TOOL_H if compact else TOOL_H
	var row: Array = []
	row.append_array(WATER_TOOLS if water_mode else JobsDef.TOOLS)
	for e in extras:
		row.append(e)
	var tn := row.size()
	var tw := (w - mg * (tn + 1)) / tn
	for i in tn:
		var r := Rect2(x0 + mg + i * (tw + mg), y, tw, th)
		if row[i] is Dictionary:
			_hits.append({"rect": r, "kind": "extra", "id": row[i].id})
			_draw_extra(r, row[i])
			continue
		var id: String = row[i]
		_hits.append({"rect": r, "kind": "tool", "id": id})
		if id.begins_with("w_"):
			_draw_water_tool(r, id)
		else:
			_draw_tool(r, id)
	y += th + mg
	var cx := x0 + mg
	var idle_k := C_IDLE_K if w > 640.0 else 0.7
	var unit := (w - mg * (n + 1)) / (n - 1 + idle_k)
	for i in n:
		var job: String = JobsDef.ORDER[i]
		if compact:
			var cw := unit * (idle_k if job == JobsDef.IDLE else 1.0)
			_draw_card_compact(Rect2(cx, y, cw, C_CARD_H), job)
			cx += cw + mg
		else:
			_draw_card(Rect2(x0 + mg + i * (bw + mg), y, bw, CARD_H), job)
	if _t > _point_until:
		_point.clear()
	for h: Dictionary in _hits:
		if _point.has(h.kind + h.id):
			JobsDef.draw_round_frame(self, (h.rect as Rect2).grow(-1.0), UiShape.CARD, Color(UiColors.HONEY, 0.12), Color(UiColors.HONEY, 0.75 + 0.25 * GameSettings.wave(_t * 6.0)), 5)

func _flash_k(key: String) -> float:
	return clampf(1.0 - (_t - float(_flash.get(key, -9.0))) / 0.25, 0.0, 1.0)

func _draw_tool(r: Rect2, id: String) -> void:
	var col: Color = JobsDef.TOOL_COLOR[id]
	var on := tool == id
	var fl := _flash_k("tool" + id)
	var fill := Color(col, 0.30) if on else Color(1, 1, 1, 0.05)
	fill = fill.lerp(Color(1, 1, 1, 0.35), fl)
	JobsDef.draw_round_frame(self, r, UiShape.CHIP, fill, Color(col, 1.0 if on else 0.25), 3 if on else 2)
	var icon_col := col if on else Color(col, 0.75)
	# the paint tools draw what they leave on the map (a hatched / dashed tile), not the job's icon,
	# so "Mark" and the Dig card never read as the same thing twice
	var icon: String = {JobsDef.TOOL_DIG: "mark", JobsDef.TOOL_BUILD: "wall_mark"}.get(id, id)
	JobsDef.draw_icon(self, icon, r.position + Vector2(r.size.x * 0.5, 31 if compact else 30), 28 if compact else 32, icon_col)
	_text_c(JobsDef.TOOL_NAME[id], Vector2(r.get_center().x, r.end.y - (14 if compact else 10)), UiType.BODY, Color(1, 1, 1, 0.95 if on else 0.75))

func _draw_extra(r: Rect2, e: Dictionary) -> void:
	var col: Color = e.get("color", UiColors.GOLD)
	var fl := _flash_k("extra" + str(e.id))
	var hot: bool = e.get("pulse", false)
	var fill := Color(col, 0.16 + (0.14 * (0.5 + 0.5 * GameSettings.wave(_t * 5.0)) if hot else 0.0)).lerp(Color(1, 1, 1, 0.35), fl)
	JobsDef.draw_round_frame(self, r, UiShape.CHIP, fill, Color(col, 0.9 if hot else 0.55), 3 if hot else 2)
	var c := r.position + Vector2(r.size.x * 0.5, 31 if compact else 30)
	for k in 3:   # "menu" glyph: three bars
		draw_line(c + Vector2(-15, -10 + k * 10), c + Vector2(15, -10 + k * 10), col, 4.0)
	_text_c(str(e.get("name", e.id)), Vector2(r.get_center().x, r.end.y - (14 if compact else 10)), UiType.BODY, Color(1, 1, 1, 0.95))
	var badge: String = e.get("badge", "")
	if badge != "":
		var bc := Vector2(r.end.x - 14, r.position.y + 14)
		draw_circle(bc, 14 + 2 * GameSettings.wave(_t * 5.0), UiColors.GOLD)
		_text_c(badge, bc + Vector2(0, 8), UiType.BODY, UiColors.INK)

func _draw_water_tool(r: Rect2, id: String) -> void:
	var on := tool == id
	var col := WATER_COLOR if id != "w_back" else UiColors.CREAM
	var fl := _flash_k("tool" + id)
	var fill := (Color(col, 0.30) if on else Color(UiColors.STREAM, 0.08)).lerp(Color(1, 1, 1, 0.35), fl)
	JobsDef.draw_round_frame(self, r, UiShape.CHIP, fill, Color(col, 1.0 if on else 0.35), 3 if on else 2)
	var c := r.position + Vector2(r.size.x * 0.5, 31 if compact else 30)
	var ic := col if on else Color(col, 0.8)
	match id:
		"w_back":
			draw_line(c + Vector2(14, 0), c + Vector2(-14, 0), ic, 4.0)
			draw_line(c + Vector2(-14, 0), c + Vector2(-4, -10), ic, 4.0)
			draw_line(c + Vector2(-14, 0), c + Vector2(-4, 10), ic, 4.0)
		"w_seal":
			for k in 3:
				draw_rect(Rect2(c + Vector2(-16, -14 + k * 10), Vector2(32, 7)), ic)
			draw_line(c + Vector2(-20, -18), c + Vector2(-20, 18), ic, 3.0)
			draw_line(c + Vector2(20, -18), c + Vector2(20, 18), ic, 3.0)
		"w_drain":
			draw_colored_polygon(PackedVector2Array([c + Vector2(-16, -12), c + Vector2(16, -12), c + Vector2(4, 4), c + Vector2(4, 14), c + Vector2(-4, 14), c + Vector2(-4, 4)]), ic)
			draw_line(c + Vector2(-10, -16), c + Vector2(10, -16), ic, 3.0)
		"w_slope":
			var d := float(slope_dir)
			draw_line(c + Vector2(-16 * d, -8), c + Vector2(16 * d, 8), ic, 5.0)
			draw_colored_polygon(PackedVector2Array([c + Vector2(16 * d, 8), c + Vector2(6 * d, 9), c + Vector2(12 * d, -1)]), ic)
	var name: String = WATER_NAME[id]
	if id == "w_slope":
		name += " " + ("→" if slope_dir > 0 else "←")
	_text_c(name, Vector2(r.get_center().x, r.end.y - (14 if compact else 10)), UiType.BODY, Color(1, 1, 1, 0.95 if on else 0.75))

func _draw_card(r: Rect2, job: String) -> void:
	var col: Color = JobsDef.COLOR[job]
	var on := armed_job == job
	var cnt := js.count(job)
	var fl := _flash_k("card" + job)
	var fill := Color(col, 0.28) if on else Color(1, 1, 1, 0.05)
	fill = fill.lerp(Color(1, 1, 1, 0.3), fl)
	var border := Color(col, 1.0 if on else 0.4)
	var info := _card_info(job, cnt)
	var top := Rect2(r.position, Vector2(r.size.x, 118))
	_hits.append({"rect": top, "kind": "card", "id": job})
	JobsDef.draw_round_frame(self, r, UiShape.CARD, fill, border, 4 if on else 2)
	JobsDef.draw_icon(self, job, r.position + Vector2(30, 30), 34, col)
	var num := str(cnt)
	var nw := font.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(UiType.TITLE)).x
	EconDraw.line(self, Vector2(r.end.x - 14 - nw, r.position.y + 47), num, UiType.TITLE, Color.WHITE, -1, font)
	_text_c(JobsDef.NAME[job], Vector2(r.get_center().x, r.position.y + 80), UiType.LEAD, col.lightened(0.25))
	var ifs := UiType.BODY
	while GameSettings.fs(ifs - 1) >= C_FS and font.get_string_size(info[0], HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(ifs)).x > r.size.x - 10:
		ifs -= 1
	if info[1]:
		_attention(info[0], Vector2(r.get_center().x, r.position.y + 108), ifs, info[2], r)
	_text_c(info[0], Vector2(r.get_center().x, r.position.y + 108), ifs, info[2] if info[1] else (col.lightened(0.45) if info[2] == LIVE else Color(1, 1, 1, 0.55)))
	# − / + buttons
	var bh := 52.0
	var by := r.end.y - bh - 6
	var half := (r.size.x - 18) * 0.5
	var mr := Rect2(r.position.x + 6, by, half, bh)
	var pr := Rect2(r.position.x + 12 + half, by, half, bh)
	if job != JobsDef.IDLE:
		_hits.append({"rect": mr, "kind": "minus", "id": job})
		_hits.append({"rect": pr, "kind": "plus", "id": job})
		_pm_button(mr, "−", Color(1, 1, 1, 0.08).lerp(Color(1, 1, 1, 0.4), _flash_k("minus" + job)), Color(1, 1, 1, 0.8))
		_pm_button(pr, "+", Color(col, 0.35).lerp(Color(1, 1, 1, 0.5), _flash_k("plus" + job)), Color.WHITE)
	else:
		_text_c("tap ant", Vector2(r.get_center().x, by + 35), UiType.BODY, Color(1, 1, 1, 0.35))

## Compact card: [icon name  count] / status line / big − + buttons. Tapping the top band arms the job.
func _draw_card_compact(r: Rect2, job: String) -> void:
	var col: Color = JobsDef.COLOR[job]
	var on := armed_job == job
	var cnt := js.count(job)
	var fl := _flash_k("card" + job)
	var fill := (Color(col, 0.28) if on else Color(1, 1, 1, 0.05)).lerp(Color(1, 1, 1, 0.3), fl)
	var border := Color(col, 1.0 if on else 0.4)
	var info := _card_info(job, cnt)
	JobsDef.draw_round_frame(self, r, UiShape.CHIP, fill, border, 4 if on else 2)
	var num := str(cnt)
	var nw := font.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(UiType.HEAD)).x
	# the name keeps clear of the count: on a narrow card (the largest text) the picture makes way
	var nx := 37.0
	if job != JobsDef.IDLE and nx + EconDraw.text_width(JobsDef.NAME[job], UiType.BODY, font) + nw + 14.0 > r.size.x:
		nx = 9.0
	else:
		JobsDef.draw_icon(self, job, r.position + Vector2(20, 22), 24, col)
	EconDraw.line(self, Vector2(r.end.x - 10 - nw, r.position.y + 32), num, UiType.HEAD, Color.WHITE, -1, font)
	var ic: Color = info[2] if info[1] else (col.lightened(0.45) if info[2] == LIVE else Color(1, 1, 1, 0.75))
	if job == JobsDef.IDLE:
		# no buttons: the whole narrow card arms the job; its name and status stand under the count
		_hits.append({"rect": r, "kind": "card", "id": job})
		_text_c(JobsDef.NAME[job], Vector2(r.get_center().x, r.position.y + 66), _fit_fs(JobsDef.NAME[job], r.size.x - 12.0, UiType.BODY), col.lightened(0.25))
		var y := r.position.y + 98.0
		for word: String in str(info[0]).split(" "):
			if info[1]:
				_attention(word, Vector2(r.get_center().x, y), _fit_fs(word, r.size.x - 14.0), info[2], r)
			_text_c(word, Vector2(r.get_center().x, y), _fit_fs(word, r.size.x - 14.0), ic)
			y += 29.0
		return
	EconDraw.line(self, Vector2(r.position.x + nx, r.position.y + 30), JobsDef.NAME[job], _fit_fs(JobsDef.NAME[job], r.size.x - nx - nw - 14.0, UiType.BODY), col.lightened(0.25), -1, font)
	_hits.append({"rect": Rect2(r.position - Vector2(C_MARGIN * 0.5, C_MARGIN), Vector2(r.size.x + C_MARGIN, C_BAND_H + C_MARGIN)), "kind": "card", "id": job})
	if info[1]:
		_attention(info[0], Vector2(r.get_center().x, r.position.y + C_BAND_H - 7), _fit_fs(info[0], r.size.x - 8.0), info[2], r)
	_text_c(info[0], Vector2(r.get_center().x, r.position.y + C_BAND_H - 7), _fit_fs(info[0], r.size.x - 8.0), ic)
	# each half of the lower part is one button, out to the middle of the gap beside the card; the drawn
	# faces keep apart so a thumb aiming at one does not land on the other
	var by := r.position.y + C_BAND_H
	var half := r.size.x * 0.5
	var mr := Rect2(r.position.x - C_MARGIN * 0.5, by, half + C_MARGIN * 0.5, C_PM_H + C_MARGIN)
	var pr := Rect2(r.position.x + half, by, half + C_MARGIN * 0.5, C_PM_H + C_MARGIN)
	_hits.append({"rect": mr, "kind": "minus", "id": job})
	_hits.append({"rect": pr, "kind": "plus", "id": job})
	var face := Vector2(half - 6.0 - C_PM_GAP * 0.5, C_PM_H - 10.0)
	_pm_button(Rect2(Vector2(r.position.x + 6.0, by + 4.0), face), "−", Color(1, 1, 1, 0.08).lerp(Color(1, 1, 1, 0.4), _flash_k("minus" + job)), Color(1, 1, 1, 0.85 if cnt > 0 else 0.3))
	_pm_button(Rect2(Vector2(r.end.x - 6.0 - face.x, by + 4.0), face), "+", Color(col, 0.35).lerp(Color(1, 1, 1, 0.5), _flash_k("plus" + job)), Color.WHITE)

## Behind a status that needs the player: a pulsing patch in its colour. (A bright frame means "selected".)
func _attention(s: String, p: Vector2, fs: int, col: Color, card: Rect2) -> void:
	var w := minf(font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(fs)).x + 14.0, card.size.x - 8.0)
	JobsDef.draw_round_rect(self, Rect2(p.x - w * 0.5, p.y - 21.0, w, 27.0), UiShape.CHIP, Color(col, 0.2 + 0.1 * GameSettings.wave(_t * 5.0)))

## Status text size: C_FS, a little smaller only when a rare long word would leave its card.
func _fit_fs(s: String, w: float, fs := C_FS) -> int:
	while GameSettings.fs(fs - 1) >= C_FS and font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(fs)).x > w:
		fs -= 1
	return fs

func _pm_button(r: Rect2, s: String, fill: Color, tc: Color) -> void:
	JobsDef.draw_round_rect(self, r, UiShape.CHIP, fill)
	_text_c(s, Vector2(r.get_center().x, r.get_center().y + 12), UiType.HEAD, tc)

## What the ants on a job are doing right now: {state name -> count} (see _activity).
func _activity(job: String) -> Dictionary:
	var out := {}
	for a in js.ants:
		if a.job != job:
			continue
		var k: String = _activity_of(a)
		out[k] = int(out.get(k, 0)) + 1
	return out

func _activity_of(a: Ant) -> String:
	var b: JobsBrain = js.brains[a]
	if b.state == JobsBrain.S.FLEE:
		return "flee"
	if b.brood_held != null or (b.state == JobsBrain.S.WALK and b.arrive_state == JobsBrain.S.BROOD_GET):
		return "brood"
	if b.state == JobsBrain.S.FIGHT:
		return "fight" if b.foe != null and is_instance_valid(b.foe) and a.position.distance_to(b.foe.position) <= JobsRaider.REACH + 4.0 else "charge"
	if b.helping == JobsDef.HAUL:
		return "help"
	if b.state == JobsBrain.S.DIG:
		return "dig"
	if b.state == JobsBrain.S.BUILD:
		return "build"
	if a.carrying != "" and a.moving:
		return "carry"
	if b.state == JobsBrain.S.WALK and b.arrive_state == JobsBrain.S.PICKUP:
		return "fetch"
	if b.state == JobsBrain.S.WALK and (b.arrive_state == JobsBrain.S.DIG or b.arrive_state == JobsBrain.S.BUILD or b.arrive_state == JobsBrain.S.FETCH):
		return "go"
	if a.job == JobsDef.GUARD:
		return "post" if b.on_post() else "go"
	return "wait"

## The threat sign speaks of beetle nests: the Guard card says so too.
func _nests_open() -> bool:
	var t: BandThreat = ThreatDirector.inst.threats.get(2) if ThreatDirector.inst != null else null
	return t != null and t.active and t.urgency() >= 0.5

const LIVE := Color(1, 1, 1, 1)   ## card-text colour marker: "the ants are doing this" (drawn in the job colour)

## [text, needs_attention, colour]: always what the ants on the card are DOING, never "all clear"
## while they stand about.
func _card_info(job: String, cnt: int) -> Array:
	var warn := UiColors.AMBER
	var calm := Color(1, 1, 1, 0.75)
	var act := _activity(job)
	var n := func(k: String) -> int: return int(act.get(k, 0))
	# an ant lost on this job lately: say so (and that an idle ant filled in), so counts never drop silently
	var lost := js.loss_note(job) if js.self_running else ""
	if lost != "" and fmod(_t, 4.0) < 2.2:
		return [lost, true, UiColors.WATER]
	match job:
		JobsDef.DIG:
			var s := js.dig_summary()
			if s.live == 0 and s.hard > 0:
				# the marks left are rock: what the diggers need is more earth marked
				if cnt > 0 and js.dig_nudge and fmod(_t, 4.0) < 2.5:
					return ["mark earth!", true, warn]
				return ["%d too hard" % s.hard, true, UiColors.ALARM]
			if s.stranded > 0 and (s.face == 0 or fmod(_t, 4.0) < 2.0):
				return ["%d no way in" % s.stranded, true, UiColors.ALARM]
			if s.live > 0 and s.face == 0 and s.no_path > 0:
				return ["%d no path" % s.no_path, true, UiColors.ALARM]
			if s.live == 0:
				if cnt > 0 and js.dig_nudge and not js.alerts_off:
					return ["mark earth!", true, warn]
				if js.self_running and cnt > 0:   # no marks: the diggers dig what the colony found itself
					return ["%d digging" % n.call("dig") if n.call("dig") > 0 else "exploring", false, LIVE]
				return ["all dug" if cnt > 0 else "no marks", false, calm]
			if cnt == 0:
				return ["%d to dig" % (s.live - s.stranded), true, warn]
			if n.call("dig") > 0:
				return ["%d digging" % n.call("dig"), false, LIVE]
			if n.call("help") > 0:
				return ["helping haul", false, LIVE]
			return ["%d to dig" % (s.live - s.stranded), false, warn]
		JobsDef.HAUL:
			var soaked := 0
			if not js.alerts_off:
				for b in js.brood:
					if not b.lost and b.carrier == null and js.water_at(b.cell) > 0.25:
						soaked += 1
			if soaked > 0 and n.call("brood") == 0:
				return ["brood wet!", true, UiColors.ALARM]
			if n.call("brood") > 0:
				return ["brood → flag" if js.haul_flag != JobsSystem.NO_CELL and js.water_at(js.haul_flag) < 0.05 else "saving brood", false, LIVE]
			var p := js.unclaimed_pickups()
			var moving: int = n.call("carry") + n.call("fetch")
			if p > 0 and (cnt == 0 or p > cnt * 3):
				return ["%d loose" % p, true, warn]
			if n.call("carry") > 0:
				return ["carrying %d" % n.call("carry"), false, LIVE]
			if moving > 0:
				return ["fetching %d" % moving, false, LIVE]
			if cnt == 0:
				return ["%d loose" % p if p > 0 else "none", false, warn]
			if js.haul_flag != JobsSystem.NO_CELL and not js.brood.is_empty():
				return ["brood at flag", false, LIVE]
			return ["waiting", false, calm]
		JobsDef.BUILD:
			var s := js.build_marks.size()
			var short := js.wall_dirt_short()
			if s > 0 and short > 0:
				return ["need %d dirt" % short, true, warn]
			if s > 0 and cnt == 0:
				return ["%d to wall" % s, true, warn]
			if n.call("build") > 0:
				return ["%d walling" % n.call("build"), false, LIVE]
			return ["%d to wall" % s if s > 0 else "no walls", false, warn]
		JobsDef.GUARD:
			var threat := not js.alerts_off and js.raider_near(js.depot, 99.0) != null
			if threat and cnt == 0:
				return ["raider!", true, UiColors.ALARM]
			if n.call("fight") > 0:
				return ["%d fighting" % n.call("fight"), true, UiColors.ALARM]
			if n.call("charge") > 0:
				return ["%d charging" % n.call("charge"), true, warn]
			if cnt == 0 and not js.alerts_off and _nests_open():
				return ["beetles!", true, warn]
			if cnt == 0:
				return ["flag set" if js.guard_flag != JobsSystem.NO_CELL else "no flag", false, calm]
			if n.call("flee") > 0 or js.is_dangerous(js.rally_cell()):
				return ["flood at flag", true, UiColors.WATER]
			if n.call("go") > 0:
				return ["to %s" % ("flag" if js.guard_flag != JobsSystem.NO_CELL else "store"), false, LIVE]
			return ["%d on post" % n.call("post") if n.call("post") > 0 else "on post", threat, warn if threat else LIVE]
		JobsDef.IDLE:
			if js.self_running and cnt - n.call("wait") > 0:   # idle ants forage, carry and dig on their own
				return [("%d help" if GameSettings.text_size == 2 else "%d helping") % (cnt - n.call("wait")), false, LIVE]
			if n.call("help") > 0:
				return [("%d help" if GameSettings.text_size == 2 else "%d helping") % n.call("help"), false, LIVE]
			var work := js.unclaimed_pickups() > 0 or not js.build_marks.is_empty() or js.dig_marks.size() > js.rejected.size()
			return ["resting" if cnt > 0 else "none", cnt > 0 and work, UiColors.CREAM]
	return ["", false, warn]

func _text_c(s: String, p: Vector2, fs: int, col: Color) -> void:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(fs)).x
	EconDraw.line(self, Vector2(p.x - w * 0.5, p.y), s, fs, col, -1, font)
