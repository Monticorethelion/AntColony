class_name SliceStormPrompt
extends Control
## The teaching storm: while the FIRST storm is coming (or already raining) and the nest mouth is
## open, a big card over the lower view says what will happen and offers one button that seals the
## mouth (the Water tools' Seal, done for the player) and shows it. Later storms keep the slim strip.
## The owner (main) feeds the callbacks; the storm clock waits a little while this card is up.

var storm_in := Callable()      ## () -> float: s to the storm (0 while raining), < 0: none
var wanted := Callable()        ## () -> bool: the card may show (first storm, mouth open, screen free)
var on_seal := Callable()       ## () -> void: seal the mouth now
var bottom := 0.0               ## px kept clear at the bottom (job panel + NEST button)

var _t := 0.0
var _pace := RedrawPace.new()
var _a := 0.0
var _dismissed := false
var _down := -1

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func showing() -> bool:
	return _a > 0.5

func _on() -> bool:
	return not _dismissed and wanted.is_valid() and bool(wanted.call())

func _process(dt: float) -> void:
	_t += dt
	_a = move_toward(_a, 1.0 if _on() else 0.0, GameSettings.slide(dt * 5.0))
	if storm_in.is_valid() and float(storm_in.call()) < 0.0:
		_dismissed = false   # (no storm announced: the next first-storm warning may show it again)
	if _pace.live(_a > 0.01):
		queue_redraw()

func _card() -> Rect2:
	return Rect2(28, size.y - bottom - 330, size.x - 56, 250)

func _btn() -> Rect2:
	var r := _card()
	return Rect2(r.position.x + 24, r.end.y - 108, r.size.x - 48 - 96, 88)

func _x() -> Rect2:
	var r := _card()
	return Rect2(r.end.x - 100, r.end.y - 108, 80, 88)

func _input(e: InputEvent) -> void:
	if _a < 0.9 or not is_visible_in_tree():
		return
	if (e is InputEventMouseButton or e is InputEventMouseMotion) and _down >= 0:
		get_viewport().set_input_as_handled()
		return
	if not (e is InputEventScreenTouch):
		return
	var p: Vector2 = e.position
	if e.pressed:
		if _card().has_point(p):
			_down = e.index
			get_viewport().set_input_as_handled()
		return
	if e.index != _down:
		return
	_down = -1
	get_viewport().set_input_as_handled()
	if _btn().grow(8).has_point(p):
		if on_seal.is_valid():
			on_seal.call()
	elif _x().grow(8).has_point(p):
		_dismissed = true

func _draw() -> void:
	if _a <= 0.01:
		return
	var k := _a * _a * (3.0 - 2.0 * _a)
	var r := _card()
	r.position.y += (1.0 - k) * 40.0
	var pulse := 0.5 + 0.5 * GameSettings.wave(_t * 5.0)
	var blue := UiColors.STREAM
	EconDraw.panel(self, r, Color(UiColors.WATER_BG, 0.95 * k), UiShape.SHEET, Color(blue, (0.7 + 0.3 * pulse) * k), 4, 10)
	var s := float(storm_in.call()) if storm_in.is_valid() else -1.0
	var head := "RAIN IS FALLING!" if s == 0.0 else "STORM IN %ds" % ceili(maxf(s, 0.0))
	# a little cloud with rain
	var cc := r.position + Vector2(58, 56)
	for o: Vector2 in [Vector2(-14, 4), Vector2(0, -6), Vector2(14, 2)]:
		draw_circle(cc + o, 15, Color(UiColors.ICE, k))
	for i in 3:
		var x := cc.x - 12 + i * 12
		var y := cc.y + 22 + 18.0 * GameSettings.beat((_t * 40.0 + i * 9.0) / 18.0)
		draw_line(Vector2(x, y), Vector2(x - 3, y + 8), Color(blue, k), 3.0)
	EconDraw.text(self, r.position + Vector2(108, 44), head, UiType.HEAD, Color(UiColors.TEXT, k), 5)
	EconDraw.text(self, r.position + Vector2(108, 84), "Rain will run down the open nest mouth", UiType.BODY, Color(UiColors.ICE, k), 3)
	EconDraw.text(self, r.position + Vector2(108, 112), "into your tunnels. Seal it first!", UiType.BODY, Color(UiColors.ICE, k), 3)
	var b := _btn()
	b.position.y += (1.0 - k) * 40.0
	EconDraw.panel(self, b, Color(UiColors.SEA, (0.85 + 0.15 * pulse) * k), UiShape.CARD, Color(UiColors.ICE, k), 3, 6)
	EconDraw.text_c(self, b.get_center() + Vector2(0, 1), "Seal the nest mouth", UiType.HEAD, Color(1, 1, 1, k), 5)
	var x2 := _x()
	x2.position.y += (1.0 - k) * 40.0
	EconDraw.panel(self, x2, Color(UiColors.RAISED, 0.8 * k), UiShape.CARD, Color(1, 1, 1, 0.4 * k), 2)
	EconDraw.text_c(self, x2.get_center() + Vector2(0, 1), "Later", UiType.SMALL, Color(1, 1, 1, 0.8 * k), 3)
