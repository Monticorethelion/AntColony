class_name SliceMenu
extends Control
var _pace := RedrawPace.new()
## The one small menu behind the "Menu" button at the end of the tool row: Shop / Evolve / Brood / Settings /
## Water. A 2x2 sheet of big buttons rises above the bottom bar; each says what it holds right now
## ("Mandibles I ready!", "Soldier: need 2 amber") and wears a badge when something can be done there.
## Tapping outside closes it.

signal chosen(id: String)

const IDS: Array[String] = ["shop", "evolve", "brood", "water", "build", "settings"]   # build: ThreatDirector's Build sheet
const NAMES := {"shop": "Shop", "evolve": "Evolve", "brood": "Brood", "water": "Water tools", "build": "Build", "settings": "Settings"}
const COLS := {"shop": UiColors.GOLD, "evolve": UiColors.BAD, "brood": UiColors.CREAM, "water": UiColors.STREAM, "build": UiColors.LEAF, "settings": UiColors.LILAC}
const BTN_H := 112.0
const MAX_W := 960.0             ## on a very wide screen the sheet stops growing and sits in the middle
const GAP := 12.0
const HEAD := 78.0                ## the title row, with the X

var bottom := 290.0                ## height of the bar the sheet sits on
var info := {}                     ## id -> {sub: String, badge: bool}
var _open := 0.0
var _target := 0.0
var _t := 0.0
var _flash := {}
var _closed_frame := -100         ## frame the sheet last closed (the closing tap's raw touch is still in flight)
var _swallow := {}                 ## touch index -> true: this finger's gesture belongs to the menu

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

func open() -> void:
	visible = true
	_target = 1.0
	mouse_filter = Control.MOUSE_FILTER_STOP

func close() -> void:
	if _target > 0.0:
		_closed_frame = Engine.get_process_frames()
	_target = 0.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func is_open() -> bool:
	return visible and _target > 0.5

func toggle() -> void:
	if is_open():
		close()
	else:
		open()

func sheet_rect() -> Rect2:
	var rows := (IDS.size() + 1) / 2
	var h := BTN_H * rows + GAP * (rows + 1) + HEAD
	var w := minf(size.x - 28, MAX_W)
	return Rect2((size.x - w) * 0.5, size.y - bottom - h - 8, w, h)

func _x_rect() -> Rect2:
	var r := sheet_rect()
	return Rect2(r.end.x - 84, r.position.y + 10, 72, 72)

## Pause stands beside the X, and Help beside Pause: two taps from anywhere in the game.
func pause_rect() -> Rect2:
	var x := _x_rect()
	return Rect2(x.position.x - 162.0, x.position.y, 154.0, 72.0)

func help_rect() -> Rect2:
	var p := pause_rect()
	return Rect2(p.position.x - 144.0, p.position.y, 136.0, 72.0)

func button_rect(id: String) -> Rect2:
	var r := sheet_rect()
	var i := IDS.find(id)
	var col := i % 2
	var row := i / 2
	var bw := (r.size.x - GAP * 3.0) * 0.5   # the same margin on both sides and between the columns
	return Rect2(r.position.x + GAP + col * (bw + GAP), r.position.y + HEAD + GAP + row * (BTN_H + GAP), bw, BTN_H)

func button_center(id: String) -> Vector2:
	return global_position + button_rect(id).get_center()

## Menu taps are consumed: the raw touch behind a menu tap (and the rest of that finger's gesture)
## never reaches the world, so picking "Water tools" can't also fire a Seal where the button was.
func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed:
			if is_open() or Engine.get_process_frames() - _closed_frame <= 1:
				_swallow[e.index] = true
				_mark_handled(e)
		elif _swallow.has(e.index):
			_swallow.erase(e.index)
			_mark_handled(e)
	elif e is InputEventScreenDrag and _swallow.has(e.index):
		_mark_handled(e)

func _mark_handled(_e: InputEvent) -> void:
	# (the emulated mouse event for the same touch reaches _gui_input on its own, so buttons still work)
	get_viewport().set_input_as_handled()

func _gui_input(e: InputEvent) -> void:
	if not (e is InputEventMouseButton) or e.button_index != MOUSE_BUTTON_LEFT or not e.pressed:
		return
	accept_event()
	if pause_rect().grow(4).has_point(e.position):
		close()
		chosen.emit("pause")
		return
	if help_rect().grow(4).has_point(e.position):
		close()
		chosen.emit("help")
		return
	for id in IDS:
		if button_rect(id).grow(4).has_point(e.position):
			_flash[id] = _t
			close()
			chosen.emit(id)
			return
	close()

func _process(dt: float) -> void:
	_t += dt
	_open = move_toward(_open, _target, GameSettings.slide(dt * 6.0))
	if _open <= 0.0 and _target <= 0.0:
		visible = false
	if _pace.due(_open != _target):
		queue_redraw()

func _draw() -> void:
	var k := _open * _open * (3.0 - 2.0 * _open)
	draw_rect(Rect2(Vector2.ZERO, Vector2(size.x, size.y - bottom)), Color(0, 0, 0, 0.35 * k))
	var r := sheet_rect()
	var off := (1.0 - k) * 60.0
	draw_set_transform(Vector2(0, off))
	EconDraw.panel(self, r, Color(UiColors.SHEET, 0.96 * k), 22, Color(UiColors.HONEY, 0.6 * k), 3, 8)
	EconDraw.text(self, Vector2(r.position.x + 22, r.position.y + 46), "Menu", UiType.HEAD, Color(UiColors.TEXT, k), 4)
	EconDraw.close_x(self, _x_rect(), k)
	var pr := pause_rect()
	EconDraw.panel(self, pr, Color(UiColors.BUTTON, k), 20, Color(UiColors.TRIM, 0.9 * k), 3)
	for i in 2:
		draw_rect(Rect2(pr.position + Vector2(20.0 + i * 13.0, 23.0), Vector2(8, 26)), Color(UiColors.TEXT, k))
	EconDraw.text(self, pr.position + Vector2(52, 37), "Pause", UiType.LABEL, Color(UiColors.TEXT, k), 3)
	var hr := help_rect()
	EconDraw.panel(self, hr, Color(UiColors.BUTTON, k), 20, Color(UiColors.TRIM, 0.9 * k), 3)
	EconDraw.text_c(self, hr.position + Vector2(30, 36), "?", UiType.HEAD, Color(UiColors.TEXT, k), 0)
	EconDraw.text(self, hr.position + Vector2(50, 37), "Help", UiType.LABEL, Color(UiColors.TEXT, k), 3)
	for id in IDS:
		var b := button_rect(id)
		var col: Color = COLS[id]
		var d: Dictionary = info.get(id, {})
		var hot: bool = d.get("badge", false)
		var fl := clampf(1.0 - (_t - float(_flash.get(id, -9.0))) / 0.25, 0.0, 1.0)
		var fill := Color(col, 0.14 + (0.1 * (0.5 + 0.5 * GameSettings.wave(_t * 5.0)) if hot else 0.0)).lerp(Color(1, 1, 1, 0.3), fl)
		fill.a *= k
		EconDraw.panel(self, b, fill, 18, Color(col, (0.95 if hot else 0.5) * k), 3 if hot else 2)
		var ix := 86.0 if b.size.x > 300.0 else 62.0   # where the words start
		_icon(id, b.position + Vector2(44.0 if ix > 80.0 else 33.0, b.size.y * 0.5), col, k)
		var sub: String = d.get("sub", "")
		var lines := _fit_sub(sub, b.size.x - ix - 10.0)
		var ny := b.position.y + (46.0 if lines[0].size() <= 1 else 36.0)
		EconDraw.text(self, Vector2(b.position.x + ix, ny), NAMES[id], EconDraw.fit(NAMES[id], UiType.HEAD, b.size.x - ix - 10.0), Color(UiColors.TEXT, k), 4)
		var sy := ny + 36.0
		for l: String in lines[0]:
			EconDraw.text(self, Vector2(b.position.x + ix, sy), l, lines[1], Color(col.lightened(0.3), 0.95 * k), 3)
			sy += lines[1] + 3.0
		if hot:
			var bc := Vector2(b.end.x - 18, b.position.y + 18)
			draw_circle(bc, 14 + 2 * GameSettings.wave(_t * 5.0), Color(col, k))
			EconDraw.text_c(self, bc, "!", UiType.BODY, Color(UiColors.INK, k), 0)
	draw_set_transform(Vector2.ZERO)

func _icon(id: String, c: Vector2, col: Color, a: float) -> void:
	col.a = a
	match id:
		"shop":   # mandible pair
			draw_arc(c + Vector2(-8, 0), 16, -PI * 0.4, PI * 0.6, 12, col, 6.0)
			draw_arc(c + Vector2(8, 0), 16, PI * 0.4, PI * 1.4, 12, col, 6.0)
		"evolve":  # branching tree
			draw_line(c + Vector2(0, 20), c + Vector2(0, -2), col, 5.0)
			draw_line(c + Vector2(0, -2), c + Vector2(-14, -18), col, 5.0)
			draw_line(c + Vector2(0, -2), c + Vector2(14, -18), col, 5.0)
			draw_circle(c + Vector2(-14, -18), 6, col)
			draw_circle(c + Vector2(14, -18), 6, col)
		"brood":   # egg
			var pts := PackedVector2Array()
			for i in 24:
				var ang := TAU * i / 24.0
				pts.append(c + Vector2(cos(ang) * 15.0, sin(ang) * (20.0 if sin(ang) > 0 else 22.0) + 2.0))
			draw_colored_polygon(pts, col)
		"water":   # drop
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -22), c + Vector2(13, 2), c + Vector2(0, 18), c + Vector2(-13, 2)]), col)
			draw_circle(c + Vector2(0, 5), 13, col)
		"settings":   # a cog
			draw_circle(c, 15, col)
			for i in 8:
				var ang := TAU * i / 8.0
				draw_line(c + Vector2.from_angle(ang) * 12.0, c + Vector2.from_angle(ang) * 22.0, col, 8.0)
			draw_circle(c, 7, Color(UiColors.SHEET, a))
		"build":   # a hammer (bricks are the Wall job's)
			var d := Vector2(1, 1).normalized()
			var n := Vector2(d.y, -d.x)
			draw_line(c - d * 4.0, c + d * 23.0, col, 7.0)
			draw_colored_polygon(PackedVector2Array([c - d * 14.0 - n * 19.0, c - d * 14.0 + n * 15.0, c - d * 7.0 + n * 21.0, c - d * 1.0 + n * 15.0, c - d * 1.0 - n * 19.0]), col)

## [lines, font size] for a button's sub-line: shrink to fit, else wrap onto two lines (never clips).
func _fit_sub(sub: String, max_w: float) -> Array:
	if sub == "":
		return [[], 22]
	var fs := UiType.BODY
	fs = EconDraw.fit(sub, fs, max_w)
	if EconDraw.text_width(sub, fs) <= max_w:
		return [[sub], fs]
	var words := sub.split(" ")
	var first := ""
	var i := 0
	while i < words.size():
		var t := words[i] if first == "" else first + " " + words[i]
		if first != "" and EconDraw.text_width(t, fs) > max_w:
			break
		first = t
		i += 1
	var rest := " ".join(words.slice(i))
	fs = EconDraw.fit(rest, fs, max_w)
	return [[first, rest], fs]
