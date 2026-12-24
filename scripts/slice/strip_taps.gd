class_name StripTaps
extends Control
## The padlocks on the depth strip answer a tap: what rock it is, how deep, and what opens it.

var hud: DepthHud
var _down := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

## Only the padlocks take touches; the rest of the screen stays the world's.
func _has_point(p: Vector2) -> bool:
	return hud != null and hud.lock_hit(p)

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			_down = true
		elif _down:
			_down = false
			hud.tap_lock(e.position)
		accept_event()
