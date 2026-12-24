class_name BroodSheet
extends Control
## Bottom sheet for choosing which caste the queen raises next. Locked castes show as silhouettes.

signal caste_chosen(id: String)
signal denied(msg: String, col: Color)   ## tapped a caste that can't be raised yet (feedback toast)
signal closed
signal evolve_asked(id: String)     ## tapped the refusal of a caste that has to be evolved first

const H := 524.0                  ## the sheet stands on the bottom edge of the screen
const CARD_H := 298.0
const CARD_W := Vector2(92, 190)  ## narrowest .. widest card (they share the screen's width)
const NOTE_T := 4.0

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
var _note_at := ""                ## ... and where to find what is missing
var _note := ""                   ## why the last tap did nothing, said in the sheet itself (the message line waits behind it)
var _note_col := Color.WHITE
var _note_t := 99.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	close_button = TouchButton.new()
	close_button.icon = "close"
	close_button.size = Vector2(84, 84)
	close_button.pressed.connect(close)
	add_child(close_button)

func _top() -> float:
	return size.y - H

## The sheet's left edge: it stops growing on a very wide screen.
func _x0() -> float:
	return UiShape.margin(size.x)

var _note_leads := ""             ## the caste whose refusal is a button to Evolve

## The refusal at the top, as the button it is when it names a caste to evolve.
func _note_rect() -> Rect2:
	return Rect2(_x0() + 20.0, _top() + 16.0, close_button.position.x - _x0() - 32.0, 84.0)

func _deny(msg: String, col: Color, at := "") -> void:
	_note_leads = ""
	_note = msg
	_note_at = at
	_note_col = col
	_note_t = 0.0
	denied.emit(msg, col)

func open() -> void:
	_note_t = 99.0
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
	var n := Castes.ORDER.size()
	var cw := clampf((size.x - _x0() * 2.0 - (40.0 if size.x > 640.0 else 20.0) - 10.0 * (n - 1)) / n, CARD_W.x, CARD_W.y)
	var x0 := (size.x - cw * n - 10.0 * (n - 1)) * 0.5
	return Rect2(x0 + i * (cw + 10.0), _top() + 118, cw, CARD_H)

func card_center(id: String) -> Vector2:
	return global_position + card_rect(Castes.ORDER.find(id)).get_center() + Vector2(0, _offset())

func _offset() -> float:
	return (1.0 - UiKit.ease_out_back(_open)) * 520.0

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed and not e.canceled:   # (a touch Android took away is no tap)
		if e.position.y < _top() or e.position.x < _x0() or e.position.x > size.x - _x0():
			close()
		elif _note_leads != "" and _note_t < NOTE_T and _note_rect().has_point(e.position - Vector2(0, _offset())):
			_note_t = 99.0
			close()
			evolve_asked.emit(_note_leads)
		for i in Castes.ORDER.size():
			var r := card_rect(i)
			r.position.y += _offset()
			if r.has_point(e.position):
				var id := Castes.ORDER[i]
				_flash[id] = 1.0
				if Castes.is_unlocked(id) and brood != null and brood.free_slot() < 0:
					_shake[id] = 1.0
					_deny("All brood niches are full: wait for a hatch", UiColors.PEACH)
				elif Castes.is_unlocked(id) and Game.can_afford(Castes.brood_cost(id)):
					_since_choice = 0.0
					_note_t = 99.0
					_pops.append({"p": r.get_center() - Vector2(0, _offset()) + Vector2(0, 10), "t": 0.0, "c": Castes.info(id)["accent"]})
					caste_chosen.emit(id)
					_since_choice = 99.0
				elif not Castes.is_unlocked(id):
					_shake[id] = 1.0
					_deny("Evolve the %s first" % Castes.display_name(id), UiColors.TEXT)
					_note_leads = id
				else:
					_shake[id] = 1.0
					var miss := Castes.shortfall(Castes.brood_cost(id))
					var parts: Array[String] = []
					for k in miss:
						parts.append("%d more %s" % [miss[k], ResIcons.label(k).to_lower()])
					_deny("%s needs %s" % [Castes.display_name(id), ", ".join(parts)], UiColors.BAD, TopBarTaps.where_all(miss.keys()))
		accept_event()

var _pace := RedrawPace.new()

func _process(dt: float) -> void:
	if not visible:
		return
	_t += dt
	_note_t += dt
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
	_open = move_toward(_open, 1.0 if _opening else 0.0, GameSettings.slide(dt / 0.3))
	if _open <= 0.0 and not _opening:
		visible = false
	for k in _flash:
		_flash[k] = maxf(0.0, _flash[k] - dt * 3.0)
	for k in _shake:
		_shake[k] = maxf(0.0, _shake[k] - dt * 2.5)
	close_button.position = Vector2(size.x - _x0() - 102, _top() + 16 + _offset())
	var lively := _open < 1.0 or not _pops.is_empty() or _note_t < 0.6
	for k in _flash:
		lively = lively or _flash[k] > 0.0
	for k in _shake:
		lively = lively or _shake[k] > 0.0
	if _pace.due(lively):
		queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(size.x, _top() if _x0() <= 0.0 else size.y)), Color(0, 0, 0, 0.35 * _open))
	var oy := _offset()
	var TOP := _top()
	draw_set_transform(Vector2(0, oy))
	UiKit.panel(self, Rect2(_x0(), TOP, size.x - _x0() * 2.0, H + 40), Color(UiColors.SHEET, 0.98), UiShape.SHEET, Color(UiColors.TRIM, 0.7), 3, 14)
	if _note_t < NOTE_T and _note_leads != "":
		var la := clampf((NOTE_T - _note_t) / 0.3, 0.0, 1.0)
		var nr := _note_rect()
		UiKit.panel(self, nr, Color(UiColors.BUTTON, la), UiShape.CARD, Color(UiColors.TRIM, la), 3)
		EconDraw.text(self, Vector2(nr.position.x + 22.0, nr.get_center().y), _note, EconDraw.fit(_note, UiType.LEAD, nr.size.x - 72.0), Color(_note_col, la), 4)
		var ac := Vector2(nr.end.x - 30.0, nr.get_center().y)
		draw_polyline(PackedVector2Array([ac + Vector2(-6, -11), ac + Vector2(5, 0), ac + Vector2(-6, 11)]), Color(UiColors.TRIM, la), 5, true)
	elif _note_t < NOTE_T:
		var na := clampf((NOTE_T - _note_t) / 0.3, 0.0, 1.0)
		UiKit.text(self, Vector2(_x0() + 32, TOP + 62), _note, EconDraw.fit(_note, UiType.LEAD, close_button.position.x - _x0() - 44.0), Color(_note_col, na), HORIZONTAL_ALIGNMENT_LEFT, -1, true, 4)
		var at_text := EconDraw.fit_list(_note_at, UiType.BODY, close_button.position.x - _x0() - 44.0)
		UiKit.text(self, Vector2(_x0() + 32, TOP + 98), at_text, EconDraw.fit(at_text, UiType.BODY, close_button.position.x - _x0() - 44.0), Color(UiColors.TEXT, na))
	else:
		UiKit.text(self, Vector2(_x0() + 32, TOP + 62), "Brood", UiType.HEAD, UiColors.TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, true, 5)
		UiKit.text(self, Vector2(_x0() + 32, TOP + 98), _status(), EconDraw.fit(_status(), UiType.BODY, close_button.position.x - _x0() - 44.0), UiColors.MUTED)
	for i in Castes.ORDER.size():
		_card(Castes.ORDER[i], card_rect(i))
	# life-cycle strip: egg, larva, pupa, adult with drawn chevrons between
	var y := TOP + 468.0
	var labels := ["Egg", "Larva", "Pupa", "Adult"]
	for i in 4:
		var step := minf((size.x - 40.0) / 4.0, 170.0)
		var x := (size.x - step * 4.0) * 0.5 + 4.0 + i * step
		_stage_icon(i, Vector2(x + 18, y - 8))
		UiKit.text(self, Vector2(x + 42, y), labels[i], EconDraw.fit(labels[i], UiType.BODY, step - 70.0), UiColors.MUTED, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
		if i < 3:
			var cx := x + step - 18.0
			draw_polyline(PackedVector2Array([Vector2(cx - 6, y - 18), Vector2(cx + 4, y - 8), Vector2(cx - 6, y + 2)]), UiColors.TRIM, 4, true)
	for p in _pops:
		var k: float = p["t"] / 0.8
		UiKit.text(self, p["p"] + Vector2(-54, -64.0 - 16.0 * k), "+1 egg", UiType.BODY, Color(p["c"], 1.0 - k * k), HORIZONTAL_ALIGNMENT_LEFT, -1, true, 5)
	draw_set_transform(Vector2.ZERO)

## The line under the title: what is growing and how long it still takes.
func _status() -> String:
	if brood != null:
		var left := INF
		var who := ""
		for it in brood.items:
			if it["player"] and float(it["t"]) < 1.0:
				var s := brood.seconds_left(it)
				if s < left:
					left = s
					who = it["caste"]
		if who != "":
			return "%s hatches in %d s. Raise another?" % [Castes.display_name(who), ceili(left)]
	return "Choose which daughter the Queen raises next"

func _stage_icon(i: int, c: Vector2) -> void:
	var cream := UiColors.TEXT
	match i:
		0:
			draw_colored_polygon(AntArt.ellipse_pts(c, 8, 11, 0.2, 16), cream)
		1:
			for k in 5:
				var a := PI * 0.2 + k * 0.32 * PI
				draw_circle(c + Vector2(cos(a), sin(a)) * 7.0, 5.0 - absf(k - 2) * 0.6, cream.darkened(0.06 * (k % 2)))
		2:
			draw_colored_polygon(AntArt.ellipse_pts(c, 14, 8, -0.1, 18), UiColors.CREAM)
			draw_arc(c, 6, -PI * 0.8, -PI * 0.2, 6, Color(0.5, 0.35, 0.2), 2)
		_:
			AntArt.draw_caste(self, c + Vector2(-8, 8), 9.0, "worker", _t, 1.0)

func _card(id: String, r: Rect2) -> void:
	var sh: float = _shake.get(id, 0.0)
	r.position.x += sin(sh * 40.0) * 10.0 * sh * float(GameSettings.motion)
	var d := Castes.info(id)
	var acc: Color = d["accent"]
	var unlocked := Castes.is_unlocked(id)
	var afford := Game.can_afford(Castes.brood_cost(id))
	var fl: float = _flash.get(id, 0.0)
	var fill := UiColors.RAISED if unlocked else UiColors.SHEET
	UiKit.panel(self, r, fill.lerp(Color(acc, 1), fl * 0.4), UiShape.CARD, Color(acc, 0.85) if unlocked else UiColors.STONE, 3 if unlocked else 2)
	var art: Dictionary = d["art"]
	var span := AntArt.span_x(art)
	var ps := 24.0
	var ground := Vector2(r.get_center().x - ps * (span.x + span.y) * 0.5, r.position.y + 100)
	AntArt.draw_caste(self, ground, ps, id, _t + r.position.x, 1.0 if unlocked else 0.4, (d["color"] as Color).darkened(0.65))
	UiKit.text(self, Vector2(r.position.x, r.position.y + 140), d["name"], EconDraw.fit(d["name"], UiType.LEAD, r.size.x - 8.0), UiColors.TEXT if unlocked else UiColors.DIM, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, true)
	if not unlocked:
		EconDraw.lock(self, Vector2(r.get_center().x, r.position.y + 190), 42.0, UiColors.DIM)
		UiKit.text(self, Vector2(r.position.x, r.position.y + 244), "Locked", UiType.BODY, UiColors.DIM, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
		return
	var y := r.position.y + 158
	var cost := Castes.brood_cost(id)
	for res in cost:
		var brief := EconIcons.price_w(res, cost[res]) > r.size.x - 6.0
		EconIcons.price(self, Vector2(r.get_center().x - EconIcons.price_w(res, cost[res], UiType.BODY, brief) * 0.5, y + 18), res, cost[res], UiType.BODY, 1.0, 0.0, brief)
		y += 44
	var n := 0
	if brood != null:
		for it in brood.items:
			if it["caste"] == id and it["player"]:
				n += 1
	if n > 0:   # the next one's growth, along the card's foot
		var best := 0.0
		for it in brood.items:
			if it["caste"] == id and it["player"]:
				best = maxf(best, float(it["t"]))
		var gb := Rect2(r.position.x + 12, r.end.y - 56, r.size.x - 24, 8)
		UiKit.panel(self, gb, Color(0, 0, 0, 0.6), UiShape.BAR)
		UiKit.panel(self, Rect2(gb.position, Vector2(maxf(gb.size.x * clampf(best, 0.0, 1.0), 8.0), 8)), acc, UiShape.BAR)
		UiKit.panel(self, Rect2(r.end.x - 52, r.position.y + 8, 44, 32), Color(acc, 0.9), UiShape.PILL)
		UiKit.text(self, Vector2(r.end.x - 52, r.position.y + 32), "x%d" % n, UiType.BODY, UiColors.INK, HORIZONTAL_ALIGNMENT_CENTER, 44, true)
	# what a tap does: the same green as the Shop's Buy
	var act := Rect2(r.position.x + 7, r.end.y - 45, r.size.x - 14, 38)
	UiKit.panel(self, act, UiColors.BUY if afford else UiColors.BUTTON, UiShape.CHIP, UiColors.MINT if afford else UiColors.STONE, 2)
	var say := "Lay egg" if afford else "Need more"
	EconDraw.text_c(self, act.get_center(), say, EconDraw.fit(say, UiType.BODY, act.size.x - 6.0), Color.WHITE if afford else UiColors.PEACH, 3)
