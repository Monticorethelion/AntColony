class_name BroodSheet
extends Control
## Bottom sheet for choosing which caste the queen raises next. Locked castes show as silhouettes.

signal caste_chosen(id: String)
signal denied(msg: String, col: Color)   ## tapped a caste that can't be raised yet (feedback toast)
signal closed

const TOP := 792.0
const CARD := Vector2(128, 262)

var _open := 0.0
var _opening := false
var _t := 0.0
var _flash := {}
var _shake := {}
var close_button: TouchButton
var brood: BroodChamber           ## optional: lets the sheet say "niches full" and count brood per caste
var _since_choice := 99.0
var _close_in := -1.0             ## a close requested right after a choice waits, so quick extra taps count
var _pops: Array[Dictionary] = []

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	close_button = TouchButton.new()
	close_button.icon = "close"
	close_button.size = Vector2(76, 76)
	close_button.position = Vector2(628, TOP + 18)
	close_button.pressed.connect(close)
	add_child(close_button)

func open() -> void:
	_close_in = -1.0
	visible = true
	_opening = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	close_button.mouse_filter = Control.MOUSE_FILTER_STOP

func close() -> void:
	if _opening and _since_choice < 0.05:
		# closed by the scene in reaction to a choice: stay up a moment longer so a quick second or
		# third tap (soldier, soldier, worker) queues too instead of falling through to the world
		_close_in = 0.45
		return
	_close_in = -1.0
	_opening = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # let taps through while fading out
	close_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	closed.emit()

func card_rect(i: int) -> Rect2:
	return Rect2(20 + i * (CARD.x + 10), TOP + 118, CARD.x, CARD.y)

func card_center(id: String) -> Vector2:
	return global_position + card_rect(Castes.ORDER.find(id)).get_center() + Vector2(0, _offset())

func _offset() -> float:
	return (1.0 - UiKit.ease_out_back(_open)) * 520.0

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed:
		if e.position.y < TOP:
			close()
		for i in Castes.ORDER.size():
			var r := card_rect(i)
			r.position.y += _offset()
			if r.has_point(e.position):
				var id := Castes.ORDER[i]
				_flash[id] = 1.0
				if Castes.is_unlocked(id) and brood != null and brood.free_slot() < 0:
					_shake[id] = 1.0
					denied.emit("All brood niches are full: wait for a hatch", Color(1, 0.75, 0.45))
				elif Castes.is_unlocked(id) and Game.can_afford(Castes.brood_cost(id)):
					_since_choice = 0.0
					_pops.append({"p": r.get_center() - Vector2(0, _offset()) + Vector2(0, -r.size.y * 0.5), "t": 0.0, "c": Castes.info(id)["accent"]})
					caste_chosen.emit(id)
					_since_choice = 99.0
				elif not Castes.is_unlocked(id):
					_shake[id] = 1.0
					denied.emit("Evolve the %s first (Evolve tab)" % Castes.display_name(id), Color(1, 0.6, 0.45))
				else:
					_shake[id] = 1.0
					var miss := Castes.shortfall(Castes.brood_cost(id))
					var parts: Array[String] = []
					for k in miss:
						parts.append("%d %s" % [miss[k], ResIcons.label(k).to_lower()])
					denied.emit("Need %s more" % ", ".join(parts), Color(1, 0.6, 0.45))
		accept_event()

func _process(dt: float) -> void:
	_t += dt
	if _close_in > 0.0:
		_close_in -= dt
		if _close_in <= 0.0:
			_close_in = -1.0
			_opening = false
			mouse_filter = Control.MOUSE_FILTER_IGNORE
			close_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
			closed.emit()
	for p in _pops:
		p["t"] += dt
	_pops = _pops.filter(func(p): return p["t"] < 0.8)
	_open = move_toward(_open, 1.0 if _opening else 0.0, dt / 0.3)
	if _open <= 0.0 and not _opening:
		visible = false
	for k in _flash:
		_flash[k] = maxf(0.0, _flash[k] - dt * 3.0)
	for k in _shake:
		_shake[k] = maxf(0.0, _shake[k] - dt * 2.5)
	close_button.position.y = TOP + 18 + _offset()
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(size.x, TOP)), Color(0, 0, 0, 0.35 * _open))
	var oy := _offset()
	draw_set_transform(Vector2(0, oy))
	UiKit.panel(self, Rect2(0, TOP, size.x, 1280 - TOP + 40), Color(0.1, 0.075, 0.06, 0.98), 30, Color(0.9, 0.65, 0.35, 0.7), 3, 14)
	UiKit.panel(self, Rect2(size.x * 0.5 - 40, TOP + 10, 80, 8), Color(1, 1, 1, 0.2), 4)
	UiKit.text(self, Vector2(32, TOP + 62), "BROOD CHAMBER", 34, Color(1, 0.86, 0.55), HORIZONTAL_ALIGNMENT_LEFT, -1, true, 5)
	UiKit.text(self, Vector2(32, TOP + 98), "Choose a caste for the queen to raise", 22, Color(0.85, 0.78, 0.68))
	for i in Castes.ORDER.size():
		_card(Castes.ORDER[i], card_rect(i))
	# life-cycle strip: egg, larva, pupa, adult with drawn chevrons between
	var y := TOP + 432.0
	var labels := ["Egg", "Larva", "Pupa", "Adult"]
	for i in 4:
		var x := 44.0 + i * 170.0
		_stage_icon(i, Vector2(x + 18, y - 8))
		UiKit.text(self, Vector2(x + 42, y), labels[i], 22, Color(0.85, 0.78, 0.68), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
		if i < 3:
			var cx := x + 140.0
			draw_polyline(PackedVector2Array([Vector2(cx - 6, y - 18), Vector2(cx + 4, y - 8), Vector2(cx - 6, y + 2)]), Color(0.9, 0.65, 0.35), 4, true)
	for p in _pops:
		var k: float = p["t"] / 0.8
		UiKit.text(self, p["p"] + Vector2(-60, -30.0 * k), "+1 egg", 28, Color(p["c"], 1.0 - k * k), HORIZONTAL_ALIGNMENT_CENTER, 120, true, 5)
	draw_set_transform(Vector2.ZERO)

func _stage_icon(i: int, c: Vector2) -> void:
	var cream := Color(0.97, 0.93, 0.82)
	match i:
		0:
			draw_colored_polygon(AntArt.ellipse_pts(c, 8, 11, 0.2, 16), cream)
		1:
			for k in 5:
				var a := PI * 0.2 + k * 0.32 * PI
				draw_circle(c + Vector2(cos(a), sin(a)) * 7.0, 5.0 - absf(k - 2) * 0.6, cream.darkened(0.06 * (k % 2)))
		2:
			draw_colored_polygon(AntArt.ellipse_pts(c, 14, 8, -0.1, 18), Color(0.92, 0.84, 0.66))
			draw_arc(c, 6, -PI * 0.8, -PI * 0.2, 6, Color(0.5, 0.35, 0.2), 2)
		_:
			AntArt.draw_caste(self, c + Vector2(-8, 8), 9.0, "worker", _t, 1.0)

func _card(id: String, r: Rect2) -> void:
	var sh: float = _shake.get(id, 0.0)
	r.position.x += sin(sh * 40.0) * 10.0 * sh
	var d := Castes.info(id)
	var acc: Color = d["accent"]
	var unlocked := Castes.is_unlocked(id)
	var afford := Game.can_afford(Castes.brood_cost(id))
	var fl: float = _flash.get(id, 0.0)
	var fill := Color(0.16, 0.12, 0.09) if unlocked else Color(0.08, 0.06, 0.05)
	UiKit.panel(self, r, fill.lerp(Color(acc, 1), fl * 0.4), 18, Color(acc, 0.85) if unlocked else Color(0.35, 0.32, 0.3), 3 if unlocked else 2)
	var art: Dictionary = d["art"]
	var span := AntArt.span_x(art)
	var ps := 24.0
	var ground := Vector2(r.get_center().x - ps * (span.x + span.y) * 0.5, r.position.y + 100)
	AntArt.draw_caste(self, ground, ps, id, _t + r.position.x, 1.0 if unlocked else 0.4, (d["color"] as Color).darkened(0.65))
	UiKit.text(self, Vector2(r.position.x, r.position.y + 140), d["name"], 24, Color(1, 0.95, 0.85) if unlocked else Color(0.55, 0.5, 0.45), HORIZONTAL_ALIGNMENT_CENTER, r.size.x, true)
	if not unlocked:
		UiKit.lock_icon(self, Vector2(r.get_center().x, r.position.y + 190), 40, Color(0.55, 0.5, 0.45))
		UiKit.text(self, Vector2(r.position.x, r.position.y + 244), "Locked", 22, Color(0.55, 0.5, 0.45), HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		return
	var y := r.position.y + 158
	var cost := Castes.brood_cost(id)
	for res in cost:
		var have := Game.get_res(res)
		ResIcons.draw(self, res, Vector2(r.position.x + 34, y + 18), 30)
		UiKit.text(self, Vector2(r.position.x + 56, y + 28), str(cost[res]), 24, Color(1, 0.95, 0.85) if have >= cost[res] else Color(1, 0.5, 0.4), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
		y += 36
	var n := 0
	if brood != null:
		for it in brood.items:
			if it["caste"] == id and it["player"]:
				n += 1
	if n > 0:
		UiKit.panel(self, Rect2(r.end.x - 52, r.position.y + 8, 44, 32), Color(acc, 0.9), 16)
		UiKit.text(self, Vector2(r.end.x - 52, r.position.y + 32), "x%d" % n, 22, Color(0.12, 0.06, 0.02), HORIZONTAL_ALIGNMENT_CENTER, 44, true)
	if not afford:
		UiKit.text(self, Vector2(r.position.x, r.end.y - 12), "Need more", 22, Color(1, 0.5, 0.4), HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
