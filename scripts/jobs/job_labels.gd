class_name JobsLabels
extends Node2D
## Screen-space annotations drawn crisply at screen resolution (lives in a CanvasLayer):
## job pips over ants, grouped problem bubbles ("need dirt ×3"), floaters that ride the ant they are
## about, the raider's health bar and the inspect selection ring.
## Every text label goes through one layout pass per frame: labels are placed by priority and pushed
## up (or down) until they overlap nothing already placed and sit inside the safe area between the
## top HUD and the bottom panel. A label pushed off its anchor gets a thin leader line back to it.

var js: JobsSystem
var hud: JobsHud
var _floats: Array = []   ## {text, pos(world), col, t, anchor, off, n}
var _bursts: Array = []   ## {ant, col, t}
var font: Font
var _t := 0.0
var show_bubbles := true   ## per-ant problem bubbles ("mark earth to dig ×4"); a game with one message line turns them off

const BUBBLE_FS := UiType.BODY
const FLOAT_FS := UiType.LEAD
const FLOAT_LIFE := 1.4
const TOP_SAFE := 80.0

func setup(sys: JobsSystem, h: JobsHud) -> void:
	js = sys
	hud = h
	font = ThemeDB.fallback_font
	js.floater.connect(_add_float)
	js.ant_assigned.connect(func(a: Ant, job: String):
		_bursts.append({"ant": a, "col": JobsDef.COLOR[job], "t": 0.0}))

## Same text spawning near a young copy merges into one label with a count instead of stacking.
func _add_float(text: String, pos: Vector2, col: Color, anchor: Node2D) -> void:
	for f in _floats:
		if f.text == text and f.t < 0.7 and f.anchor == anchor and (f.pos as Vector2).distance_to(pos) < 24.0:
			f.n += 1
			f.t = minf(f.t, 0.15)
			return
	var off := Vector2.ZERO
	if anchor != null and is_instance_valid(anchor):
		off = pos - anchor.position
	_floats.append({"text": text, "pos": pos, "col": col, "t": 0.0, "anchor": anchor, "off": off, "n": 1})

func _process(delta: float) -> void:
	_t += delta
	for f in _floats:
		f.t += delta
	_floats = _floats.filter(func(f): return f.t < FLOAT_LIFE)
	for b in _bursts:
		b.t += delta
	_bursts = _bursts.filter(func(b): return b.t < 0.5 and is_instance_valid(b.ant))
	queue_redraw()

func _to_screen(p: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * p

func _zoom() -> float:
	return get_viewport().get_canvas_transform().get_scale().x

func _draw() -> void:
	if js == null:
		return
	if hud != null and hud.result_showing():
		return     # nothing in the world layer may sit on top of (or peek around) the result card
	var vr := get_viewport_rect()
	var bottom_safe := vr.size.y - JobsBar.PANEL_H - 64.0 - (hud.inspect_height() if hud else 0.0)
	var zoom := _zoom()
	var items: Array = []   # {prio, text, anchor(screen), col, fs, kind, alpha}
	# --- selection ring (under everything else)
	var sel := js.selected
	if sel != null and is_instance_valid(sel):
		var sp := _to_screen((sel as Node2D).position)
		var r := 13.0 * zoom * (1.6 if sel is JobsRaider else 1.0)
		var pulse := 0.5 + 0.5 * GameSettings.wave(_t * 5.0)
		draw_arc(sp, r + 2.0 * pulse, 0, TAU, 40, Color(1, 1, 1, 0.9), 2.5)
		draw_arc(sp, r + 6.0 + 2.0 * pulse, 0, TAU, 40, Color(1, 1, 1, 0.25), 2.0)
	# --- job badges + air meters + grouped status bubbles
	# Idle ants wear no badge (their pale, unlit body says it). Working ants close together on the
	# same job share ONE badge with a count, so a crew reads as "3 diggers here", not a heap of icons.
	var groups: Array = []
	var crews: Array = []    # {icon, job, pos, n, b}
	var order := js.ants.duplicate()
	order.sort_custom(func(x, y): return x.position.x < y.position.x)
	for a in order:
		var sp := _to_screen(a.position)
		if not vr.grow(40).has_point(sp):
			continue
		var b: JobsBrain = js.brains[a]
		var icon: String = a.job if b.helping == "" or not JobsDef.COLOR.has(b.helping) else b.helping
		var top := sp + Vector2(0, -8.0 * zoom - 8)
		# the self-running colony wears its jobs as body tints: no badges over the ants (only the one
		# the player is inspecting keeps its badge)
		if (a.job != JobsDef.IDLE or a == sel or b.helping != "") and (not js.self_running or a == sel):
			var joined := false
			if b.submerged <= 0.05 and a != sel:
				for c in crews:
					if c.icon != icon or c.job != a.job or c.b.submerged > 0.05:
						continue
					# join when near ANY member, so a line of workers makes one crew, not a chain
					var near := false
					for q in c.members:
						if (q as Vector2).distance_to(top) < CREW_R:
							near = true
							break
					if near:
						c.n += 1
						c.members.append(top)
						# the crew badge floats over the crew's top edge, centred
						c.pos = Vector2(lerpf(c.pos.x, top.x, 1.0 / c.n), minf(c.pos.y, top.y))
						joined = true
						break
			if not joined:
				crews.append({"icon": icon, "job": a.job, "pos": top, "n": 1, "b": b, "members": [top]})
		if show_bubbles and not js.self_running and b.warn and b.status != "":
			var merged := false
			for g in groups:
				if g.text == b.status and g.anchor.distance_to(top) < 110.0:
					g.n += 1
					g.anchor = g.anchor.lerp(top, 1.0 / g.n)
					merged = true
					break
			if not merged:
				groups.append({"text": b.status, "anchor": top, "n": 1})
	var badges: Array[Vector2] = []
	for c in crews:
		var pp := _badge_spot(c.pos, badges)
		badges.append(pp)
		_draw_badge(pp, c.icon, c.job, c.b)
		if c.n > 1:
			var t := "%d" % c.n
			var q: Vector2 = pp + Vector2(BADGE_R * 0.95, BADGE_R * 0.55)
			draw_circle(q, 9.0, Color(UiColors.EDGE, 0.95))
			EconDraw.line(self, q + Vector2(-5.5, 6.5), t, UiType.SMALL, Color(1, 1, 1, 0.95), -1, font)
	for g in groups:
		var txt: String = g.text + ("  ×%d" % g.n if g.n > 1 else "")
		var col := UiColors.AMBER
		if g.text.begins_with("flood") or g.text.begins_with("raider"):
			col = UiColors.WATER if g.text.begins_with("flood") else UiColors.BAD
		elif g.text.begins_with("too hard") or g.text.begins_with("can't") or g.text.begins_with("no path"):
			col = UiColors.ALARM
		elif g.text.begins_with("mark earth"):
			col = UiColors.HONEY   # a prompt, not a fault: "give us something to dig"
		items.append({"prio": 1, "text": txt, "anchor": g.anchor + Vector2(0, -8), "col": col, "fs": BUBBLE_FS, "kind": "bubble", "alpha": 1.0})
	# --- raider: name + hp bar
	# Raiders close together share ONE tag ("RAIDER ×3", the weakest one's health); each still gets
	# a slim health bar of its own (no text).
	var packs: Array = []   # {sp, n, rd}
	for r in js.raiders:
		var rd := r as JobsRaider
		if rd == null or not rd.visible_in_world():
			continue
		var sp := _to_screen(rd.position)
		var bw := 14.0 * zoom
		var bp := sp + Vector2(-bw * 0.5, -10.0 * zoom)
		draw_rect(Rect2(bp, Vector2(bw, 4)), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(bp, Vector2(bw * rd.hp_frac(), 4)), UiColors.BAD.lerp(UiColors.HONEY, 1.0 - rd.hp_frac()))
		var joined := false
		for pk in packs:
			if (pk.sp as Vector2).distance_to(sp) < 160.0:
				pk.n += 1
				if rd.hp_frac() < (pk.rd as JobsRaider).hp_frac():
					pk.rd = rd
				joined = true
				break
		if not joined:
			packs.append({"sp": sp, "n": 1, "rd": rd})
	var arrow := ThreatDirector.inst != null and ThreatDirector.inst.points_off_screen()
	for pk in packs:
		if arrow and not get_viewport_rect().has_point(pk.sp):
			continue   # out of view, and the threat's own arrow points the way already
		var txt := "RAIDER" if pk.n == 1 else "RAIDER ×%d" % pk.n
		items.append({"prio": 0, "text": txt, "anchor": (pk.sp as Vector2) + Vector2(0, -16.0 * zoom), "col": UiColors.BAD, "fs": UiType.BODY, "kind": "raider", "alpha": 1.0, "raider": pk.rd})
	# --- floaters (ride their ant)
	for f in _floats:
		var k: float = f.t / FLOAT_LIFE
		var wp: Vector2 = f.pos
		if f.anchor != null and is_instance_valid(f.anchor):
			wp = (f.anchor as Node2D).position + f.off
		var p := _to_screen(wp) + Vector2(0, -12.0 - 30.0 * ease(k, 0.5))
		var txt: String = f.text + ("  ×%d" % f.n if f.n > 1 else "")
		items.append({"prio": 2, "text": txt, "anchor": p, "col": f.col, "fs": FLOAT_FS, "kind": "float",
			"alpha": 1.0 - clampf((k - 0.65) / 0.35, 0.0, 1.0)})
	# --- bursts on assignment
	for bu in _bursts:
		var a: Ant = bu.ant
		var k2: float = bu.t / 0.5
		draw_arc(_to_screen(a.position), 8.0 + k2 * 34.0, 0, TAU, 32, Color(bu.col, 1.0 - k2), 3.0 * (1.0 - k2) + 1.0)
	_layout_and_draw(items, maxf(TOP_SAFE, hud.top_used + 8.0) if hud else TOP_SAFE, bottom_safe)

const BADGE_R := 11.0
const CREW_R := 48.0     ## screen px: same-job ants this close share one badge

## Nudge a badge sideways (then up) until it clears the badges already placed.
func _badge_spot(p: Vector2, placed: Array[Vector2]) -> Vector2:
	for k in [0.0, 1.0, -1.0, 2.0, -2.0]:
		for up in [0.0, -1.0]:
			var q: Vector2 = p + Vector2(k * (BADGE_R + 1.5), up * (BADGE_R * 2.0 + 2.0))
			var ok := true
			for o in placed:
				if o.distance_to(q) < BADGE_R * 2.0 - 1.0:
					ok = false
					break
			if ok:
				return q
	return p

## Job badge: a disc in the job colour with the job's icon, readable at a glance. A helper doing
## another job's work wears that job's icon on a ring of its own colour. An ant under water gets an
## air meter ring around its badge that empties as it runs out of breath (it drowns when empty).
func _draw_badge(p: Vector2, icon: String, job: String, b: JobsBrain) -> void:
	var col: Color = JobsDef.COLOR[icon]
	var ring: Color = JobsDef.COLOR[job]
	draw_circle(p, BADGE_R + 2.0, Color(UiColors.EDGE, 0.9))
	draw_circle(p, BADGE_R, ring)
	if icon != job:
		draw_circle(p, BADGE_R - 2.5, col)
	JobsDef.draw_icon(self, icon, p, BADGE_R * 1.35, Color(UiColors.SHEET, 0.95))
	var air := 1.0 - b.submerged / JobsSystem.DROWN_TIME
	if b.submerged > 0.05:
		var ac := UiColors.WATER if air > 0.4 else UiColors.ALARM
		var pulse := 1.0 if air > 0.4 else 0.6 + 0.4 * GameSettings.wave(_t * 14.0)
		draw_arc(p, BADGE_R + 5.0, 0, TAU, 32, Color(0, 0, 0, 0.7), 5.0)
		draw_arc(p, BADGE_R + 5.0, -PI * 0.5, -PI * 0.5 + TAU * clampf(air, 0.0, 1.0), 32, Color(ac, pulse), 3.5)
		# bubbles rising off it
		var k := fmod(_t * 1.6 + float(js.ant_number(b.ant)) * 0.3, 1.0)
		draw_arc(p + Vector2(BADGE_R + 8.0, -6.0 - k * 14.0), 2.5, 0, TAU, 10, Color(UiColors.ICE, 1.0 - k), 1.5)

## Greedy declutter: highest priority first; each label slides up past anything it overlaps, and if
## that pushes it above the safe area it tries sliding down instead.
func _layout_and_draw(items: Array, top: float, bottom: float) -> void:
	items.sort_custom(func(x, y): return x.prio < y.prio)
	var placed: Array[Rect2] = []
	var w := get_viewport_rect().size.x
	for it in items:
		var sz := font.get_string_size(it.text, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(it.fs))
		var pad := Vector2(10, 6) if it.kind != "float" else Vector2(4, 2)
		var size := Vector2(sz.x + pad.x * 2.0, sz.y + pad.y * 2.0)
		if it.kind == "raider":
			size.y += 10.0
		var anchor: Vector2 = it.anchor
		var r := Rect2(anchor - Vector2(size.x * 0.5, size.y), size)
		r.position.x = clampf(r.position.x, 6.0, w - 6.0 - size.x)
		r = _clamp_y(r, top, bottom)
		var up := _resolve(r, placed, -1)
		if up.position.y < top:
			up = _resolve(r, placed, 1)
		r = _clamp_y(up, top, bottom)
		if it.kind == "float" and absf(r.end.y - anchor.y) > 36.0:
			continue   # no room near its ant: a floater shoved far away would only mislead
		# the game's one alert lane (WorldLabels): budget, priority, modal sheets, the world area
		var wl_key := ("raider:%d" % (it.raider as Object).get_instance_id()) if it.kind == "raider" else (str(it.kind) + ":" + str(it.text))
		# (raider tags share the beetle threat's callout group: "BEETLE RAID" already names them)
		if not WorldLabels.ask(wl_key, WorldLabels.HINT if it.kind == "raider" else WorldLabels.LOW, r, "threat:2" if it.kind == "raider" else ""):
			continue
		placed.append(r.grow(2.0))
		var a: float = it.alpha
		if (r.get_center() + Vector2(0, size.y * 0.5)).distance_to(anchor) > 10.0 and it.kind != "float":
			draw_line(Vector2(r.get_center().x, r.end.y), anchor, Color(1, 1, 1, 0.35 * a), 1.5)
		match it.kind:
			"bubble":
				JobsDef.draw_round_frame(self, r, UiShape.CHIP, Color(UiColors.SHEET, 0.92 * a), Color(it.col, a), 2)
				EconDraw.line(self, Vector2(r.position.x + pad.x, r.end.y - pad.y - 5), it.text, it.fs, Color(it.col.lightened(0.3), a), -1, font)
			"raider":
				var rd: JobsRaider = it.raider
				JobsDef.draw_round_frame(self, r, UiShape.CHIP, Color(UiColors.NO_BG, 0.9), UiColors.ALARM, 2)
				EconDraw.line(self, Vector2(r.position.x + pad.x, r.position.y + pad.y + sz.y - 6), it.text, it.fs, UiColors.PEACH, -1, font)
				var bar := Rect2(r.position.x + pad.x, r.end.y - pad.y - 7, size.x - pad.x * 2.0, 6)
				draw_rect(bar, Color(0, 0, 0, 0.6))
				draw_rect(Rect2(bar.position, Vector2(bar.size.x * rd.hp_frac(), bar.size.y)), UiColors.BAD.lerp(UiColors.HONEY, 1.0 - rd.hp_frac()))
			_:
				var col: Color = it.col
				col.a = a
				var tp := Vector2(r.position.x + pad.x, r.end.y - pad.y - 5)
				draw_string_outline(font, tp, it.text, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(it.fs), 6, Color(0, 0, 0, a * 0.85))
				EconDraw.line(self, tp, it.text, it.fs, col, -1, font)

func _clamp_y(r: Rect2, top: float, bottom: float) -> Rect2:
	r.position.y = clampf(r.position.y, top, maxf(top, bottom - r.size.y))
	return r

func _resolve(r: Rect2, placed: Array[Rect2], dir: int) -> Rect2:
	for i in 12:
		var hit := false
		for p in placed:
			if p.intersects(r):
				r.position.y = (p.position.y - r.size.y - 1.0) if dir < 0 else (p.end.y + 1.0)
				hit = true
				break
		if not hit:
			break
	return r
