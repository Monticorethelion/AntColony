class_name EvolutionTree
extends Control
## Full-screen evolution tree. Caste nodes branch from the worker; each shows a procedural portrait in
## its state (locked = dark silhouette, available = pulsing outline, unlocked = full colour). Tapping a
## node opens its details (portrait, stat bars vs worker, cost); Evolve spends resources and plays the
## unlock animation (energy runs down the branch, the node bursts and the silhouette fills with colour).

signal closed
signal caste_unlocked(id: String)

const NODE_R := 64.0
const POS := {
	"worker": Vector2(360, 296), "soldier": Vector2(128, 488), "digger": Vector2(360, 488),
	"carrier": Vector2(592, 488), "diver": Vector2(592, 652),
}
const PANEL := Rect2(20, 770, 680, 494)

var selected := "soldier"
var close_button: TouchButton
var evolve_button: TouchButton
var res_bar: ResBar
var _open := 0.0
var _opening := false
var _t := 0.0
var _sel_t := 1.0
var _unlock_id := ""
var _unlock_t := 99.0
var _parts: Array[Dictionary] = []
var _down_pos := Vector2.ZERO

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	res_bar = ResBar.new()
	res_bar.ids = ["amber", "sugar", "fungus", "iron", "fiber", "clay"]
	res_bar.position = Vector2(0, 132)
	res_bar.size = Vector2(720, 76)
	add_child(res_bar)
	close_button = TouchButton.new()
	close_button.icon = "close"
	close_button.position = Vector2(616, 26)
	close_button.size = Vector2(84, 84)
	close_button.pressed.connect(close)
	add_child(close_button)
	evolve_button = TouchButton.new()
	evolve_button.position = Vector2(44, 1150)
	evolve_button.size = Vector2(632, 96)
	evolve_button.fill = Color("6a3a16")
	evolve_button.icon = "evolve"
	evolve_button.pressed.connect(_on_evolve)
	add_child(evolve_button)

func open(focus := "") -> void:
	visible = true
	_opening = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	close_button.mouse_filter = Control.MOUSE_FILTER_STOP
	evolve_button.mouse_filter = Control.MOUSE_FILTER_STOP
	if focus != "":
		selected = focus
	_refresh_button()

func close() -> void:
	_opening = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # let taps through while fading out
	close_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	evolve_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	closed.emit()

func node_center(id: String) -> Vector2:
	return global_position + POS[id]

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			_down_pos = e.position
		else:
			for id in Castes.ORDER:
				if e.position.distance_to(POS[id]) < NODE_R + 14 and _down_pos.distance_to(POS[id]) < NODE_R + 30:
					_select(id)
		accept_event()

func _select(id: String) -> void:
	if id != selected:
		selected = id
		_sel_t = 0.0
	_refresh_button()

func _refresh_button() -> void:
	var st := Castes.state(selected)
	var nm := Castes.display_name(selected)
	evolve_button.icon = "evolve"
	evolve_button.badge = ""
	if st == "unlocked":
		evolve_button.text = "%s unlocked" % nm if selected != "worker" else "Workers: always available"
		evolve_button.enabled = false
		evolve_button.icon = ""
	elif st == "locked":
		evolve_button.text = "Evolve %s first" % Castes.display_name(Castes.parent_of(selected))
		evolve_button.enabled = false
	elif not Game.can_afford(Castes.cost(selected)):
		evolve_button.text = "Need more resources"
		evolve_button.enabled = false
	else:
		evolve_button.text = "Evolve %s" % nm
		evolve_button.enabled = true

func _on_evolve() -> void:
	if Castes.try_unlock(selected):
		_unlock_id = selected
		_unlock_t = 0.0
		caste_unlocked.emit(selected)
	_refresh_button()

func _process(dt: float) -> void:
	_t += dt
	_sel_t = minf(1.0, _sel_t + dt * 4.0)
	_open = move_toward(_open, 1.0 if _opening else 0.0, dt / 0.28)
	if _open <= 0.0 and not _opening:
		visible = false
	modulate.a = _open
	var prev := _unlock_t
	_unlock_t += dt
	if prev < 0.45 and _unlock_t >= 0.45:
		_burst(POS[_unlock_id], Castes.info(_unlock_id)["accent"])
	for i in range(_parts.size() - 1, -1, -1):
		var p := _parts[i]
		p["v"] *= 0.94
		p["v"] += Vector2(0, 120) * dt
		p["p"] += p["v"] * dt
		p["life"] -= dt
		if p["life"] <= 0.0:
			_parts.remove_at(i)
	if visible and int(_t * 10) % 3 == 0:
		_refresh_button()
	queue_redraw()

func _burst(c: Vector2, col: Color) -> void:
	for k in 42:
		var a := TAU * k / 42.0 + randf() * 0.2
		_parts.append({"p": c, "v": Vector2.from_angle(a) * randf_range(160, 420), "life": randf_range(0.5, 1.1),
			"c": col if k % 3 else Color(1, 0.95, 0.7), "s": randf_range(3, 7)})

# --- drawing -----------------------------------------------------------------------------

func _draw() -> void:
	var o := UiKit.ease_out_back(_open)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.035, 0.03))
	# faint honeycomb of chambers in the background
	for y in 14:
		for x in 7:
			var c := Vector2(x * 120 + (60 if y % 2 else 0), y * 96 + 40)
			draw_arc(c, 44, 0, TAU, 6, Color(0.6, 0.4, 0.2, 0.05), 2)
	draw_set_transform(Vector2(0, (1.0 - o) * 40.0))
	UiKit.text(self, Vector2(40, 74), "EVOLUTION", 44, Color(1, 0.86, 0.55), HORIZONTAL_ALIGNMENT_LEFT, -1, true, 6)
	UiKit.text(self, Vector2(42, 112), "Breed new castes from your workers", 22, Color(0.85, 0.78, 0.68))
	for id in Castes.ORDER:
		var par := Castes.parent_of(id)
		if par != "":
			_branch(par, id)
	for id in Castes.ORDER:
		_node(id)
	_detail()
	if _unlock_t < 2.4 and _unlock_id != "":
		var a := clampf((_unlock_t - 0.45) * 4.0, 0.0, 1.0) * clampf((2.4 - _unlock_t) * 2.0, 0.0, 1.0)
		var s := 1.0 + 0.3 * maxf(0.0, 1.0 - (_unlock_t - 0.45) * 3.0)
		var msg := "%s EVOLVED!" % Castes.display_name(_unlock_id).to_upper()
		draw_set_transform(Vector2(360, 392), 0.0, Vector2(s, s))
		var mw := UiKit.text_width(msg, 40, true) + 60
		UiKit.panel(self, Rect2(-mw * 0.5, -34, mw, 64), Color(0.08, 0.05, 0.04, 0.92 * a), 32, Color(Castes.info(_unlock_id)["accent"], a), 3)
		UiKit.text(self, Vector2(-340, 14), msg, 40, Color(Castes.info(_unlock_id)["accent"].lightened(0.3), a), HORIZONTAL_ALIGNMENT_CENTER, 680, true, 8)
		draw_set_transform(Vector2.ZERO)
	for p in _parts:
		draw_circle(p["p"], p["s"] * clampf(p["life"] * 2.0, 0.0, 1.0), Color(p["c"], clampf(p["life"] * 2.5, 0.0, 1.0)))
	draw_set_transform(Vector2.ZERO)

func _bez(a: Vector2, b: Vector2, u: float) -> Vector2:
	var p1 := a + Vector2(0, 70)
	var p2 := b - Vector2(0, 70)
	var q := 1.0 - u
	return a * q * q * q + p1 * 3.0 * q * q * u + p2 * 3.0 * q * u * u + b * u * u * u

func _branch(par: String, id: String) -> void:
	var a: Vector2 = POS[par] + Vector2(0, NODE_R + 4)
	var b: Vector2 = POS[id] - Vector2(0, NODE_R + 4)
	var st := Castes.state(id)
	var acc: Color = Castes.info(id)["accent"]
	var anim := id == _unlock_id and _unlock_t < 0.45
	var pts := PackedVector2Array()
	for i in 25:
		pts.append(_bez(a, b, i / 24.0))
	if st == "unlocked" and not anim:
		draw_polyline(pts, Color(acc, 0.18), 18, true)
		draw_polyline(pts, acc.darkened(0.2), 7, true)
		for k in 3:
			var u := fmod(_t * 0.45 + k / 3.0, 1.0)
			draw_circle(_bez(a, b, u), 5, Color(1, 0.95, 0.75, 0.9))
	else:
		var col := Color(acc, 0.55) if st != "locked" else Color(0.4, 0.36, 0.32, 0.5)
		var w := 5.0 if st != "locked" else 3.0
		for i in 12:
			var u0 := i / 12.0
			draw_line(_bez(a, b, u0), _bez(a, b, u0 + 0.05), col, w, true)
		if anim:
			# energy runs from parent to child
			var f := _unlock_t / 0.45
			var sub := PackedVector2Array()
			for i in 25:
				var u := f * i / 24.0
				sub.append(_bez(a, b, u))
			draw_polyline(sub, Color(acc, 0.3), 22, true)
			draw_polyline(sub, Color(1, 0.95, 0.75), 7, true)
			draw_circle(_bez(a, b, f), 12, Color(1, 1, 0.85))

func _node(id: String) -> void:
	var c: Vector2 = POS[id]
	var d := Castes.info(id)
	var st := Castes.state(id)
	var acc: Color = d["accent"]
	var col: Color = d["color"]
	var tier := 0 if id == "worker" else (2 if id == "diver" else 1)
	var pop := UiKit.ease_out_back(clampf(_open * 2.2 - tier * 0.35, 0.0, 1.0))
	var reveal := 0.0
	var s := pop
	if st == "unlocked":
		reveal = 1.0
	elif st == "available":
		reveal = 0.0
	if id == _unlock_id and _unlock_t < 1.0:
		reveal = clampf((_unlock_t - 0.45) / 0.45, 0.0, 1.0) if _unlock_t > 0.45 else 0.0
		s *= 1.0 + 0.28 * sin(clampf((_unlock_t - 0.45) / 0.5, 0.0, 1.0) * PI)
	if s <= 0.01:
		return
	var r := NODE_R * s
	draw_circle(c + Vector2(0, 6), r + 4, Color(0, 0, 0, 0.45))
	if id == selected:
		draw_circle(c, r + 12 + 2 * sin(_t * 4.0), Color(1, 0.95, 0.8, 0.18))
		draw_arc(c, r + 9, 0, TAU, 48, Color(1, 0.95, 0.8, 0.85), 3, true)
	var bg := Color(0.11, 0.085, 0.07).lerp(col.darkened(0.55), reveal)
	draw_circle(c, r, bg)
	draw_circle(c + Vector2(0, -r * 0.3), r * 0.7, Color(1, 1, 1, 0.04 + 0.04 * reveal))
	# portrait
	var art: Dictionary = d["art"]
	var span := AntArt.span_x(art)
	var ps := r * 0.5
	var ground := c + Vector2(-ps * (span.x + span.y) * 0.5, r * 0.42)
	var sil := Color(0.04, 0.03, 0.03) if st == "locked" else Color(0.36, 0.28, 0.22).lerp(Color(0.5, 0.4, 0.3), 0.5 + 0.5 * sin(_t * 4.0))
	AntArt.draw_caste(self, ground, ps, id, _t + c.x, reveal, sil)
	# ring by state
	if st == "unlocked" or reveal >= 1.0:
		draw_arc(c, r, 0, TAU, 48, acc, 6, true)
	elif st == "available":
		var pulse := 0.5 + 0.5 * sin(_t * 4.0)
		draw_arc(c, r, 0, TAU, 48, Color(acc, 0.45 + 0.45 * pulse), 4, true)
		if Game.can_afford(Castes.cost(id)):
			draw_circle(c + Vector2(r * 0.72, -r * 0.72), 16, Color(1, 0.8, 0.3))
			UiKit.text(self, c + Vector2(r * 0.72 - 20, -r * 0.72 + 9), "+", 28, Color(0.2, 0.1, 0.02), HORIZONTAL_ALIGNMENT_CENTER, 40, true)
	else:
		draw_arc(c, r, 0, TAU, 48, Color(0.35, 0.32, 0.3), 3, true)
		UiKit.lock_icon(self, c + Vector2(r * 0.68, -r * 0.62), 30, Color(0.6, 0.56, 0.5))
	var name_col := Color(1, 0.95, 0.85) if st != "locked" else Color(0.55, 0.5, 0.45)
	UiKit.text(self, c + Vector2(-90, r + 34), d["name"], 26, name_col, HORIZONTAL_ALIGNMENT_CENTER, 180, true, 4)

func _detail() -> void:
	var id := selected
	var d := Castes.info(id)
	var st := Castes.state(id)
	var acc: Color = d["accent"]
	var slide := (1.0 - UiKit.ease_out_back(_sel_t)) * 30.0
	UiKit.panel(self, PANEL, Color(0.1, 0.075, 0.06, 0.98), 26, Color(acc, 0.7), 3, 12)
	# portrait box
	var pb := Rect2(40, 792, 270, 200)
	UiKit.panel(self, pb, Color(0.05, 0.035, 0.03), 18, Color(acc, 0.35), 2)
	for k in 5:
		draw_circle(pb.get_center() + Vector2(0, 20), 110.0 - k * 18.0, Color(acc, 0.04))
	draw_line(Vector2(pb.position.x + 14, pb.end.y - 34), Vector2(pb.end.x - 14, pb.end.y - 34), Color(acc, 0.3), 2)
	var reveal := 1.0 if st == "unlocked" else 0.15
	if id == _unlock_id and _unlock_t < 1.0:
		reveal = clampf((_unlock_t - 0.45) / 0.45, 0.15, 1.0)
	var art: Dictionary = d["art"]
	var span := AntArt.span_x(art)
	var ps := 60.0
	var walk := _t * 7.0 if st == "unlocked" else -1.0
	AntArt.draw_caste(self, Vector2(pb.get_center().x - ps * (span.x + span.y) * 0.5 + slide, pb.end.y - 34), ps, id, _t, reveal, Color(0.2, 0.15, 0.12), walk)
	if st == "locked":
		UiKit.lock_icon(self, pb.get_center() + Vector2(0, -10), 56, Color(0.7, 0.65, 0.58, 0.9))
	# name, state tag, role
	UiKit.text(self, Vector2(332 + slide, 834), d["name"], 40, Color(1, 0.95, 0.85), HORIZONTAL_ALIGNMENT_LEFT, -1, true, 5)
	var tag: String = {"unlocked": "UNLOCKED", "available": "READY TO EVOLVE", "locked": "LOCKED"}[st]
	var tag_col: Color = {"unlocked": Color(0.55, 0.85, 0.45), "available": Color(1, 0.8, 0.35), "locked": Color(0.6, 0.55, 0.5)}[st]
	var tw := UiKit.text_width(tag, 22, true) + 28
	UiKit.panel(self, Rect2(332, 850, tw, 38), Color(tag_col, 0.18), 19, tag_col, 2)
	UiKit.text(self, Vector2(346, 877), tag, 22, tag_col, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	UiKit.para(self, Vector2(332, 918), d["role"], 22, Color(0.88, 0.82, 0.74), 350, 3)
	# stat bars, with the worker baseline marked
	var y0 := 1012.0
	for i in Castes.STAT_KEYS.size():
		var k := Castes.STAT_KEYS[i]
		var y := y0 + i * 26.0
		UiKit.text(self, Vector2(44, y + 8), Castes.STAT_LABEL[k], 22, Color(0.85, 0.78, 0.68))
		var bar := Rect2(130, y - 6, 220, 16)
		UiKit.panel(self, bar, Color(0, 0, 0, 0.55), 8)
		var f := Castes.stat_frac(id, k) * (clampf(_sel_t * 1.4, 0.0, 1.0))
		if f > 0.0:
			UiKit.panel(self, Rect2(bar.position, Vector2(maxf(16.0, bar.size.x * f), bar.size.y)), acc if st == "unlocked" else acc.darkened(0.25), 8)
		var base := Castes.stat_frac("worker", k)
		draw_line(Vector2(bar.position.x + bar.size.x * base, y - 9), Vector2(bar.position.x + bar.size.x * base, y + 13), Color(1, 1, 1, 0.7), 2)
		var v: float = float(d["stats"][k])
		var wv := float(Castes.info("worker")["stats"][k])
		var vcol := Color(0.6, 0.95, 0.5) if v > wv + 0.01 else (Color(1, 0.55, 0.45) if v < wv - 0.01 else Color(0.85, 0.8, 0.72))
		UiKit.text(self, Vector2(358, y + 8), ("x%.1f" % v) if k != "carry" else str(int(v)), 22, vcol, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	# cost
	var heading := "EVOLVE COST" if st != "unlocked" else "BROOD COST"
	var cost: Dictionary = Castes.cost(id) if st != "unlocked" else Castes.brood_cost(id)
	UiKit.text(self, Vector2(440, 1010), heading, 22, Color(acc, 0.95), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	var x := 440.0
	var y := 1024.0
	if cost.is_empty():
		UiKit.text(self, Vector2(440, 1060), "Free", 24, Color(0.85, 0.8, 0.72), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	for res in cost:
		var w := 52.0 + UiKit.text_width(str(cost[res]), 24, true)
		if x + w > 690:
			x = 440
			y += 52
		x += UiKit.cost_chip(self, Vector2(x, y), res, cost[res], Game.get_res(res)) + 8
