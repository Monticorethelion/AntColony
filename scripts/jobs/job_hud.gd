class_name JobsHud
extends Control
## Non-interactive HUD (the result card is the one exception: tap to dismiss).
##  - top bar: colony store + ants / brood counts
##  - threat banner: what is coming and what still needs doing ("Storm in 4s: wall the shaft")
##  - toast line
##  - inspect card for the ant / raider tapped in Look mode
##  - mode hint pill just above the bottom panel, saying what a tap/drag will do right now
##  - Lemmings-style result card when the scenario ends

signal result_dismissed

var js: JobsSystem
var bar: JobsBar
var scen: JobsScenario
var font: Font
var _toast := ""
var _toast_kind := 0
var _toast_t := 99.0
var _bump := {}        ## res -> time it last changed (chip bounce)
var _t := 0.0
var _result_t := -1.0
var _offscreen_t := 0.0
var top_used := 74.0   ## screen y below the top bar, banners and toast (labels stay under it)
var show_top := true   ## draw the colony store bar (off when another piece owns the top HUD)
var show_toasts := true ## draw js.toast news in the hint slot (off when the game has one toast system)
var retry_tip := "tap to keep playing"   ## the result card's footer (a demo may restart instead)
var hint_override := "" ## when set, the hint pill shows this (e.g. a game's opening coach) instead
var show_hint := true   ## draw the hint pill (off when the game has one message line; see mode_hint())
var top_reserved := 0.0
var show_ff := false    ## demo levels: a fast-forward button at the right end of the top bar
var fast := false ## screen px at the top owned by other HUD pieces (labels stay below it)

const SHOWN_RES: Array[String] = ["dirt", "clay", "sugar", "stone", "fiber", "iron", "amber", "fungus"]
const INSPECT_H := 96.0
const COL_STORM := UiColors.WATER
const COL_RAID := Color("ff8a8a")
const COL_OK := UiColors.GOOD
const COL_ALARM := UiColors.ALARM

func setup(sys: JobsSystem, b: JobsBar, s: JobsScenario = null) -> void:
	js = sys
	bar = b
	scen = s
	font = ThemeDB.fallback_font
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	js.toast.connect(show_toast)
	Game.resources_changed.connect(func(id: String, _v: int): _bump[id] = _t)
	Game.event.connect(_on_event)
	if scen:
		scen.finished.connect(func(_r: Dictionary):
			if fast:
				toggle_ff()
			_result_t = 0.0
			_toast_t = 99.0
			js.select(null))

func show_toast(text: String, kind: int) -> void:
	_toast = text
	_toast_kind = kind
	_toast_t = 0.0

func inspect_height() -> float:
	return _inspect_h() + 8.0 if _inspect_target() != null else 0.0

func _inspect_h() -> float:
	return INSPECT_H * (1.2 if GameSettings.large else 1.0)

func briefing_showing() -> bool:
	return scen != null and not scen.started

func start_night() -> void:
	if scen != null:
		scen.started = true

func result_showing() -> bool:
	return _result_t >= 0.0

func dismiss_result() -> void:
	_result_t = -1.0
	result_dismissed.emit()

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

## Any dig / wall mark whose screen position falls in the strip [y0, y1].
func _marks_under(y0: float, y1: float) -> bool:
	var xf := get_viewport().get_canvas_transform()
	for d in [js.dig_marks, js.build_marks]:
		for c in d:
			var p: Vector2 = xf * WorldData.cell_to_pos(c)
			if p.y > y0 - 8.0 and p.y < y1 + 8.0:
				return true
	return false

func _on_event(kind: String, data: Dictionary) -> void:
	if kind == "dig_rejected":
		var t: int = data.get("tile", Tiles.ROCK)
		var names := {Tiles.ROOT: "Root", Tiles.ROCK: "Rock", Tiles.ORE_IRON: "Iron ore",
			Tiles.ORE_AMBER: "Amber", Tiles.GRANITE: "Granite"}
		show_toast("%s is too tough: needs dig tier %d. Ants will skip it." % [names.get(t, "That"), Tiles.tier(t)], 1)

func _process(delta: float) -> void:
	_t += delta
	_toast_t += delta
	if _result_t >= 0.0:
		_result_t += delta
	queue_redraw()

func _draw() -> void:
	if js == null:
		return
	var w := size.x
	var y := 74.0
	if show_top:
		_draw_top(w)
	y = maxf(y, top_reserved)
	if briefing_showing():
		top_used = y
		_draw_briefing(w)
		return
	if _result_t >= 0.0 and scen and not scen.result.is_empty():
		# the result card owns the screen: no banners, toasts, inspector or hint around it
		top_used = y
		_draw_result(w)
		return
	if scen:
		y = _draw_banner(w, y)
	var hy := size.y - JobsBar.PANEL_H - (54 if show_hint else 0)
	var tgt := _inspect_target()
	if tgt != null:
		_draw_inspect(Rect2(10, hy - _inspect_h() - 8, w - 20, _inspect_h()), tgt)
	if not show_hint:
		top_used = y
		return
	# the hint / news pill never sits on top of marks the player just painted: if any mark is under
	# its strip, it moves up under the banners instead
	if _marks_under(hy - 6.0, hy + 48.0):
		if top_reserved > 0.0:
			# another piece owns the top of the screen: the hint hides rather than land on its panels
			top_used = y
			return
		hy = y + 4.0
		y += 50.0
	top_used = y
	# news ("Shaft sealed!") takes the hint pill's place for a moment instead of stacking under
	# the threat banners
	if show_toasts and _toast != "" and _toast_t < 3.0:
		_draw_toast(w, hy)
	else:
		_draw_hint(w, hy)

# ---------------------------------------------------------------- top bar

func _draw_top(w: float) -> void:
	JobsDef.draw_round_rect(self, Rect2(8, 8, w - 16, 58), 16, Color(UiColors.SHEET, 0.9))
	var x := 20.0
	for r in SHOWN_RES:
		var v := Game.get_res(r)
		if v == 0 and r != "dirt" and r != "sugar":
			continue
		var k := clampf(1.0 - (_t - float(_bump.get(r, -9.0))) / 0.35, 0.0, 1.0)
		var rad := 9.0 + 4.0 * k
		draw_circle(Vector2(x + 10, 37), rad, JobsDef.res_color(r))
		draw_arc(Vector2(x + 10, 37), rad, 0, TAU, 20, Color(0, 0, 0, 0.5), 1.5)
		var s := "%s %d" % [r, v]
		draw_string(font, Vector2(x + 26, 45), s, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(24), Color(1, 1, 1, 0.92).lerp(UiColors.SHINE, k))
		x += 38 + font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(24)).x
	var right_x := w - 22.0
	if ff_available():
		_draw_ff()
		right_x = ff_rect().position.x - 12.0
	if scen:
		# crew on jobs against par (the 3rd star), then brood
		var crew := scen.crew()
		var par := JobsScenario.PAR_CREW
		var b := "brood %d" % scen.brood_alive()
		var bc := UiColors.BAD if scen.brood_alive() < scen.brood.size() else Color(1, 1, 1, 0.7)
		var bw := font.get_string_size(b, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(22)).x
		draw_string(font, Vector2(right_x - bw, 45), b, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(22), bc)
		var c := "crew %d/%d · " % [crew, par]
		var cw := font.get_string_size(c, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(22)).x
		var cc := UiColors.HONEY if crew <= par else UiColors.AMBER
		if scen.peak_crew > par:
			cc = UiColors.BAD
		draw_string(font, Vector2(right_x - bw - cw, 45), c, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(22), cc)
		return
	var right := "%d ants" % js.ants.size()
	var aw := font.get_string_size(right, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(22)).x
	var col := Color(1, 1, 1, 0.7)
	if js.lost > 0:
		col = UiColors.BAD
	draw_string(font, Vector2(right_x - aw, 45), right, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(22), col)

# ---------------------------------------------------------------- fast forward (demo levels)

func ff_available() -> bool:
	return show_ff and show_top and scen != null and scen.started and scen.result.is_empty()

## Tap zone for the fast-forward button: the right end of the top bar (taller than the bar itself).
func ff_rect() -> Rect2:
	return Rect2(size.x - 96, 4, 88, 66)

func ff_hit(p: Vector2) -> bool:
	return ff_available() and ff_rect().grow(4).has_point(p)

func toggle_ff() -> void:
	fast = not fast
	Engine.time_scale = 2.5 if fast else 1.0

func _draw_ff() -> void:
	var r := ff_rect().grow(-4)
	var on := fast
	var col := UiColors.HONEY if on else Color(1, 1, 1, 0.8)
	JobsDef.draw_round_frame(self, r, 12, Color(0.25, 0.2, 0.08, 0.95) if on else Color(UiColors.RAISED, 0.95), Color(col, 0.9), 2)
	var c := r.get_center() + Vector2(-2, 0)
	for k in 2:
		var x := c.x - 14 + k * 15
		draw_colored_polygon(PackedVector2Array([Vector2(x, c.y - 11), Vector2(x + 14, c.y), Vector2(x, c.y + 11)]), col)

# ---------------------------------------------------------------- threat banner

## One line per live threat. Returns the y below the banner.
func _draw_banner(w: float, y: float) -> float:
	var lines: Array = []   # [icon, text, col, progress(-1 none)]
	var s := scen
	if not s.result.is_empty():
		return y
	# storm: says what is coming and what the water is doing, never what to do about it
	# brood in the water outranks everything: a loud, flashing alarm with how long they have left
	var soaked := s.brood_wet()
	if soaked > 0:
		var worst := 1.0
		for b in s.brood:
			if not b.lost and js.water_at(b.cell) > 0.25:
				worst = minf(worst, b.health)
		# only call it drowning when the water is deep enough to hurt (the same line the scoring uses)
		var drowning := s.brood_drowning()
		var txt := "BROOD DROWNING · %d under water" % drowning if drowning > 0 else "Water at the brood · %d getting wet" % soaked
		lines.append(["brood", txt, COL_ALARM if drowning > 0 else COL_STORM, worst if drowning > 0 else -1.0])
	if s.storm_in() > 0.0:
		# what the water will do, alternating between the two ways in (never what to do about it)
		var txt := "Storm in %ds" % ceili(s.storm_in())
		var shaft: bool = s.sealed_inlets.has("shaft")
		var crack: bool = s.sealed_inlets.has("crack")
		if s.sealed:
			txt += " · the nest is shut tight"
		elif shaft:
			txt += " · shaft walled, but the old crack drips"
		elif crack:
			txt += " · the crater drains into the nest"
		else:
			txt += " · the crater drains into the nest" if fmod(_t, 7.0) < 3.5 else " · an old root crack drips"
		lines.append(["storm", txt, COL_OK if s.sealed else COL_STORM, 1.0 - s.storm_in() / s.storm_at])
	elif s.storm_active():
		var txt2 := "Storm! "
		var wet := s.nest_water() > 2.0
		var pouring := s.crack_flowing()
		if s.sealed:
			txt2 += "The nest is shut tight"
		elif pouring and not wet:
			txt2 += "Water pours down the old crack"
		elif not wet:
			txt2 += "The hall is still dry"
		else:
			txt2 += "Water is getting in"
			if s.moat:
				txt2 += " · running off east"
			elif s.drained:
				txt2 += " · running off west"
		lines.append(["storm", txt2, COL_OK if s.sealed or not (wet or pouring) else COL_STORM, -1.0])
	# raider: one line from the beetle itself (the inspector and the toasts use the same words)
	if s.raider_in() > 0.0 and s.storm_in() <= 0.0:
		lines.append(["raider", "Something digs in the east burrow...", COL_RAID, 1.0 - s.raider_in() / s.raider_at])
	elif s.raider_active() and not (js.selected == s.raider and _inspect_target() != null):
		var r := s.raider
		var good := r.state == JobsRaider.S.ROUTED or r.flooded_out or r.wading
		lines.append(["raider", "Raider: " + r.status_line(), COL_OK if good else COL_RAID, -1.0])
	for l in lines:
		var r2 := Rect2(8, y, w - 16, 44)
		var col: Color = l[2]
		var urgent: bool = col != COL_OK
		var a := 0.85 + (0.15 * sin(_t * 6.0) if urgent else 0.0)
		var alarm: bool = l[0] == "brood" and col == COL_ALARM
		if alarm:
			var f := 0.5 + 0.5 * GameSettings.wave(_t * 10.0)
			JobsDef.draw_round_frame(self, r2.grow(2), 12, Color(0.35, 0.04, 0.03, 0.75 + 0.2 * f), Color(UiColors.PEACH, 0.6 + 0.4 * f), 3)
		else:
			JobsDef.draw_round_frame(self, r2, 12, Color(UiColors.SHEET, 0.9), Color(col, 0.6 * a), 2)
		if float(l[3]) >= 0.0:
			draw_rect(Rect2(r2.position.x + 12, r2.end.y - 6, (r2.size.x - 24) * clampf(l[3], 0.0, 1.0), 3), Color(col, 0.8))
		_threat_icon(l[0], r2.position + Vector2(28, 22), col if not alarm else UiColors.TEXT)
		var tc := col.lightened(0.15) if not alarm else UiColors.TEXT
		draw_string(font, r2.position + Vector2(54, 30), l[1], HORIZONTAL_ALIGNMENT_LEFT, w - 90, GameSettings.fs(22), tc)
		y += 50.0
	return y

func _threat_icon(kind: String, c: Vector2, col: Color) -> void:
	if kind == "brood":   # a larva under a wave line
		draw_set_transform(c + Vector2(0, -3), 0.2, Vector2(1.5, 0.9))
		draw_circle(Vector2.ZERO, 6.0, col)
		draw_set_transform(Vector2.ZERO)
		var wpts := PackedVector2Array()
		for i in 9:
			wpts.append(c + Vector2(-13 + i * 3.25, 9 + sin(i * 1.6 + _t * 8.0) * 2.0))
		draw_polyline(wpts, UiColors.WATER, 2.5)
		return
	if kind == "storm":
		draw_circle(c + Vector2(-5, -3), 7, col)
		draw_circle(c + Vector2(4, -5), 8, col)
		draw_circle(c + Vector2(10, -1), 5, col)
		draw_rect(Rect2(c.x - 11, c.y - 2, 26, 6), col)
		for i in 3:
			draw_line(c + Vector2(-6 + i * 7, 7), c + Vector2(-9 + i * 7, 13), col, 2.0)
	else:
		draw_set_transform(c, 0, Vector2(1.0, 0.7))
		draw_circle(Vector2.ZERO, 9, col)
		draw_set_transform(Vector2.ZERO)
		draw_circle(c + Vector2(10, -1), 4, col)
		for i in 3:
			draw_line(c + Vector2(-5 + i * 5, 4), c + Vector2(-8 + i * 5, 10), col, 2.0)

# ---------------------------------------------------------------- inspect card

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
	JobsDef.draw_round_frame(self, r, 16, Color(UiColors.SHEET, 0.95), Color(col, 0.9), 3)
	var ic := r.position + Vector2(44, r.size.y * 0.5)
	draw_circle(ic, 30, Color(col, 0.18))
	if job != "":
		JobsDef.draw_icon(self, job, ic, 34, col)
	else:
		_threat_icon("raider", ic - Vector2(2, 0), col)
	var k := r.size.y / INSPECT_H
	draw_string(font, r.position + Vector2(86, 32 * k), title, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(24), col.lightened(0.25))
	draw_string(font, r.position + Vector2(86, 60 * k), line, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 100, GameSettings.fs(22), Color(1, 1, 1, 0.95))
	draw_string(font, r.position + Vector2(86, 86 * k), sub, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 100, GameSettings.fs(22), UiColors.MUTED)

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
			return "Queue: " + (", ".join(parts) if not parts.is_empty() else "nothing marked, so they dig on their own")
		JobsDef.HAUL:
			if js.brood_pending() > 0:
				return "%d brood still to carry to the flag" % js.brood_pending()
			return "%d loose item%s waiting" % [js.unclaimed_pickups(), "" if js.unclaimed_pickups() == 1 else "s"]
		JobsDef.BUILD:
			return "%d wall tile%s queued · %d dirt in store" % [js.build_marks.size(), "" if js.build_marks.size() == 1 else "s", js.material_stock()]
		JobsDef.GUARD:
			return "Rally flag set" if js.guard_flag != JobsSystem.NO_CELL else "Tip: tap Guard, then tap a tunnel"
	return "Tip: tap a job card, then tap this ant"

# ---------------------------------------------------------------- hint + result

func _draw_hint(w: float, hy: float) -> void:
	var hint := _hint()
	var hc := _hint_color()
	if hint_override != "":
		hint = hint_override
		hc = UiColors.HONEY.lerp(Color.WHITE, 0.25 + 0.25 * GameSettings.wave(_t * 4.0))
	var hw := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(22)).x
	var hr := Rect2((w - hw) * 0.5 - 18, hy, hw + 36, 42)
	JobsDef.draw_round_frame(self, hr, 21, Color(UiColors.SHEET, 0.9), Color(hc, 0.8), 2)
	draw_string(font, hr.position + Vector2(18, 29), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(22), hc.lightened(0.2))

func _draw_toast(w: float, hy: float) -> void:
	var a := clampf(minf(_toast_t / 0.15, (3.0 - _toast_t) / 0.4), 0.0, 1.0)
	var col: Color = [UiColors.CREAM, UiColors.BAD, COL_OK][_toast_kind]
	var fs := 22
	var tw := font.get_string_size(_toast, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(fs)).x
	if tw > w - 60:
		fs = 20
		tw = font.get_string_size(_toast, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(fs)).x
	var r := Rect2((w - tw) * 0.5 - 18, hy - 4 * (1.0 - a), tw + 36, 42)
	JobsDef.draw_round_frame(self, r, 21, Color(UiColors.SHEET, 0.95 * a), Color(col, a), 3)
	draw_string(font, r.position + Vector2(18, 29), _toast, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(fs), Color(col.lightened(0.15), a))

## Greedy word wrap of one sentence into lines no wider than max_w at font size fs.
func _wrap(text: String, max_w: float, fs: int) -> Array[String]:
	var out: Array[String] = []
	var cur := ""
	for word in text.split(" "):
		var t := word if cur == "" else cur + " " + word
		if cur != "" and font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(fs)).x > max_w:
			out.append(cur)
			cur = word
		else:
			cur = t
	if cur != "":
		out.append(cur)
	return out

func _draw_result(w: float) -> void:
	var res := scen.result
	var a := clampf(_result_t / 0.4, 0.0, 1.0)
	var good: bool = res.good
	var lost: bool = res.title == "COLONY LOST"
	var col := COL_OK if good else (UiColors.ALARM if lost else UiColors.AMBER)
	var rows: Array = res.rows
	var card_w := w - 72
	var text_w := card_w - 72
	var lines: Array[String] = []
	var starts: Array[bool] = []      # first line of a sentence (gets a little extra gap)
	for st in res.story:
		var first := true
		for ln in _wrap(st, text_w, 22):
			lines.append(ln)
			starts.append(first)
			first = false
	var h: float = 150.0 + rows.size() * 40.0 + lines.size() * 28.0 + 6.0 * res.story.size() + 60.0
	var r := Rect2(36, clampf(640 - h * 0.5, top_reserved + 90.0, 400.0) - 30 * (1.0 - a), card_w, h)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.45 * a))
	JobsDef.draw_round_frame(self, r, 22, Color(UiColors.SHEET, 0.97 * a), Color(col, a), 4)
	var tw := font.get_string_size(res.title, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(44)).x
	draw_string(font, Vector2(r.get_center().x - tw * 0.5, r.position.y + 62), res.title, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(44), Color(col, a))
	# three stars: brood safe / nobody lost / a lean crew (par)
	for i in 3:
		var c := Vector2(r.get_center().x + (i - 1) * 50, r.position.y + 100)
		var on: bool = i < int(res.stars)
		var pop := clampf((_result_t - 0.3 - i * 0.15) / 0.15, 0.0, 1.0) if on else 1.0
		_star(c, 18.0 * (1.0 + 0.4 * (1.0 - pop) * (1.0 if on else 0.0)), Color("ffd45a", a * pop) if on else Color(1, 1, 1, 0.15 * a))
	var y0 := r.position.y + 156
	for i in rows.size():
		var y: float = y0 + i * 40
		var ok: bool = rows[i][2]
		draw_string(font, Vector2(r.position.x + 36, y), rows[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(26), Color(1, 1, 1, 0.6 * a))
		var v: String = rows[i][1]
		var vw := font.get_string_size(v, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(26)).x
		var vc := Color(1, 1, 1, 0.95 * a) if ok else Color(UiColors.BAD, a)
		if (rows[i][0] == "Crew" or rows[i][0] == "Fights") and ok:
			vc = Color(UiColors.HONEY, a)
		draw_string(font, Vector2(r.end.x - 36 - vw, y), v, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(26), vc)
	var sy: float = y0 + rows.size() * 40 + 4
	draw_line(Vector2(r.position.x + 30, sy - 22), Vector2(r.end.x - 30, sy - 22), Color(1, 1, 1, 0.12 * a), 2.0)
	var ly := sy + 8.0
	for i in lines.size():
		if starts[i] and i > 0:
			ly += 6.0
		var lc := Color(col.lightened(0.35), 0.9 * a)
		if i >= lines.size() - _last_sentence_lines(res) and res.has("lean"):
			lc = Color(UiColors.HONEY if res.lean and good else UiColors.HONEY, 0.95 * a)
		draw_string(font, Vector2(r.position.x + 36, ly), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(22), lc)
		ly += 28.0
	var tip := retry_tip
	var pw := font.get_string_size(tip, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(22)).x
	draw_string(font, Vector2(r.get_center().x - pw * 0.5, r.end.y - 18), tip, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(22), Color(1, 1, 1, 0.45 * a))

## How many wrapped lines the last story sentence takes (the par verdict, drawn in gold).
func _last_sentence_lines(res: Dictionary) -> int:
	var st: Array = res.story
	if st.is_empty() or not (str(st[st.size() - 1]).contains("cleverer plan") or str(st[st.size() - 1]).contains("master plan")):
		return 0
	return _wrap(st[st.size() - 1], size.x - 144, 22).size()

## Lemmings-style level card: the goal and the threats, never the answer.
func _draw_briefing(w: float) -> void:
	var r := Rect2(36, 230, w - 72, 490)
	JobsDef.draw_round_frame(self, r, 22, Color(UiColors.SHEET, 0.94), Color(COL_STORM, 0.9), 4)
	var title := "STORM NIGHT"
	var tw := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(42)).x
	draw_string(font, Vector2(r.get_center().x - tw * 0.5, r.position.y + 60), title, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(42), COL_STORM)
	var lines := ["A storm breaks in %ds, and something" % ceili(scen.storm_at), "is digging toward the sugar store.",
		"", "Save every brood: 1 star.", "Lose no ant, no sugar: 2 stars.", "3 stars: %d or fewer ants on jobs, no fights." % JobsScenario.PAR_CREW,
		"The store holds no dirt.", "Haul / Guard: tap the card, then a spot."]
	for i in lines.size():
		draw_string(font, Vector2(r.position.x + 34, r.position.y + 112 + i * 34), lines[i], HORIZONTAL_ALIGNMENT_LEFT,
			r.size.x - 60, 24, Color(1, 1, 1, 0.9) if i < 5 else (UiColors.HONEY if i < 7 else UiColors.WATER))
	for i in 3:
		_star(Vector2(r.get_center().x + (i - 1) * 46, r.end.y - 78), 15.0, Color("ffd45a", 0.85))
	var tip := "tap to begin"
	var pw := font.get_string_size(tip, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(24)).x
	draw_string(font, Vector2(r.get_center().x - pw * 0.5, r.end.y - 26), tip, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(24),
		Color(1, 1, 1, 0.5 + 0.3 * GameSettings.wave(_t * 4.0)))

func _star(c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 10:
		var rr := r if i % 2 == 0 else r * 0.45
		pts.append(c + Vector2.from_angle(-PI * 0.5 + i * PI / 5.0) * rr)
	draw_colored_polygon(pts, col)

## What a tap / drag does right now ("Tap ants to make them diggers"), for a game's own message line.
func mode_hint() -> String:
	return _hint()

func _hint() -> String:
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
			return "Tap a low floor to place a cistern"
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

func _hint_color() -> Color:
	if bar.armed_job != "":
		return JobsDef.COLOR[bar.armed_job]
	if bar.tool.begins_with("w_"):
		return JobsBar.WATER_COLOR
	return JobsDef.TOOL_COLOR.get(bar.tool, UiColors.CREAM)
