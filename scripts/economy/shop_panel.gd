class_name EconShop
extends Control
## Bottom-sheet upgrade shop. Opens with an overshoot slide, dims the world, blocks camera drag while
## open. Tapping the dim area or the X closes it.

signal purchased(id: String)
signal denied(id: String, missing: Dictionary)
signal closed

const SHEET_H := 832.0
const CARD_GAP := 172.0

var cards := {}  ## id -> EconShopCard
var _open := 0.0
var _target := 0.0
var _time := 0.0
var _close_at := -1.0
var _x_down := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	for id: String in EconUpgrades.IDS:
		var c := EconShopCard.new()
		c.id = id
		add_child(c)
		c.purchased.connect(func(i: String) -> void: purchased.emit(i))
		c.denied.connect(func(i: String, m: Dictionary) -> void: denied.emit(i, m))
		cards[id] = c

func open() -> void:
	if Economy.is_staging():
		return   # the breakthrough owns the screen: no shopping over the cinematic
	visible = true
	_target = 1.0
	for c: EconShopCard in cards.values():
		c.locked = false
	_close_at = -1.0
	_set_cam_drag(false)

func close() -> void:
	_target = 0.0
	for c: EconShopCard in cards.values():
		c.locked = true

func is_open() -> bool:
	return visible and _target > 0.5

func close_after(t: float) -> void:
	_close_at = _time + t

func _set_cam_drag(on: bool) -> void:
	var cam := get_viewport().get_camera_2d()
	if cam != null and "drag_enabled" in cam:
		cam.set("drag_enabled", on)

static func _ease_back(x: float) -> float:
	var c1 := 1.4
	var c3 := c1 + 1.0
	return 1.0 + c3 * pow(x - 1.0, 3.0) + c1 * pow(x - 1.0, 2.0)

func sheet_rect() -> Rect2:
	var e := _ease_back(_open) if _target > 0.5 else _open * _open
	return Rect2(12, size.y - SHEET_H * e, size.x - 24, SHEET_H + 60)

func _x_rect() -> Rect2:
	var sr := sheet_rect()
	return Rect2(sr.end.x - 96, sr.position.y + 14, 80, 80)

func _process(delta: float) -> void:
	_time += delta
	if _close_at > 0.0 and _time >= _close_at:
		_close_at = -1.0
		close()
	_open = move_toward(_open, _target, delta / (0.3 if _target > 0.5 else 0.2))
	if _open <= 0.0 and _target <= 0.0 and visible:
		visible = false
		_set_cam_drag(true)
		closed.emit()
	var sr := sheet_rect()
	var i := 0
	for id: String in EconUpgrades.IDS:
		var c: EconShopCard = cards[id]
		c.size = Vector2(sr.size.x - 32, EconShopCard.H)
		c.base_pos = sr.position + Vector2(16, 112 + i * CARD_GAP)
		i += 1
	queue_redraw()

func _gui_input(e: InputEvent) -> void:
	if _target < 0.5:
		accept_event()
		return
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			_x_down = _x_rect().grow(8).has_point(e.position)
			if not sheet_rect().has_point(e.position):
				close()
		elif _x_down:
			_x_down = false
			if _x_rect().grow(8).has_point(e.position):
				close()
		accept_event()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.01, 0.0, 0.55 * clampf(_open, 0.0, 1.0)))
	var sr := sheet_rect()
	EconDraw.panel(self, sr, Color("1d150f"), 28, Color("c08a4a"), 3, 16)
	draw_rect(Rect2(sr.position.x + sr.size.x * 0.5 - 40, sr.position.y + 10, 80, 6), Color(1, 1, 1, 0.15))
	EconDraw.text(self, Vector2(sr.position.x + 28, sr.position.y + 56), "COLONY UPGRADES", 32, Color("f2d9a8"), 5)
	EconDraw.text(self, Vector2(sr.position.x + 30, sr.position.y + 92), "Haul resources to the nest to pay", 22,
		Color(0.8, 0.72, 0.6), 3, Color(0, 0, 0, 0.6), EconDraw.font())
	var xr := _x_rect()
	var xc := xr.get_center()
	draw_circle(xc, 34, Color("3a2a1e") if not _x_down else Color("2a1c12"))
	draw_arc(xc, 34, 0, TAU, 24, Color("c08a4a"), 2.0)
	draw_line(xc + Vector2(-12, -12), xc + Vector2(12, 12), Color("f2d9a8"), 5.0)
	draw_line(xc + Vector2(12, -12), xc + Vector2(-12, 12), Color("f2d9a8"), 5.0)
