class_name EconShopButton
extends Control
## Round "UPGRADES" button (bottom right). Glows and shows a badge when something is affordable.

signal pressed

const D := 138.0

var _down := false
var _time := 0.0
var _last_count := 0
var _ping := -10.0

func _ready() -> void:
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	offset_left = -D - 22
	offset_right = -22
	offset_top = -D - 150
	offset_bottom = -150
	mouse_filter = Control.MOUSE_FILTER_STOP

func center_global() -> Vector2:
	return get_global_rect().get_center()

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			_down = true
		elif _down:
			_down = false
			if Rect2(Vector2.ZERO, size).has_point(e.position):
				pressed.emit()
		accept_event()

func _process(delta: float) -> void:
	_time += delta
	var n := EconUpgrades.affordable_count()
	if n > _last_count:
		_ping = _time
	_last_count = n
	queue_redraw()

func _draw() -> void:
	var c := size * 0.5
	var n := _last_count
	var hot := n > 0
	var press := 0.92 if _down else 1.0
	var pt := _time - _ping
	var wob := 1.0 + 0.18 * exp(-pt * 6.0) * sin(pt * 22.0)
	var r := D * 0.5 * press * wob
	if hot:
		var g := 0.5 + 0.5 * GameSettings.wave(_time * 5.0)
		for k in 3:
			draw_circle(c, r + 6 + k * 6 + g * 4, Color(UiColors.GOLD, 0.12 - k * 0.03))
	draw_circle(c + Vector2(0, 6), r, Color(0, 0, 0, 0.45))
	draw_circle(c, r, UiColors.GOLD if hot else UiColors.EMBER)
	draw_circle(c, r - 5, UiColors.BUTTON if not _down else UiColors.RAISED)
	draw_circle(c + Vector2(0, -r * 0.1), r * 0.78, Color(1, 1, 1, 0.04))
	EconUpgradeIcons.mandibles(self, c + Vector2(0, -r * 0.16), r * 1.0, clampi(Game.level("mandibles") + 1, 1, 3))
	EconDraw.text_c(self, c + Vector2(0, r * 0.56), "UPGRADES", UiType.BODY, UiColors.TEXT, 4)
	if hot:
		var bc := c + Vector2(r * 0.72, -r * 0.72)
		draw_circle(bc, 22, UiColors.SHEET)
		draw_circle(bc, 19, Color("e0452f"))
		EconDraw.text_c(self, bc, str(n), UiType.LEAD, Color.WHITE)
