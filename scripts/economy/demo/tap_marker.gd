class_name EconTapMarker
extends Control
## DEMO ONLY: shows where scripted taps land (a fingertip + ripple), so a viewer can follow them.

var _taps: Array[Dictionary] = []
var _time := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func show_finger(at: Vector2, down: bool) -> void:
	_taps.append({"p": at, "t0": _time, "down": down})

func _process(delta: float) -> void:
	_time += delta
	_taps = _taps.filter(func(t: Dictionary) -> bool: return _time - t.t0 < 0.7)
	queue_redraw()

func _draw() -> void:
	for t in _taps:
		var age: float = _time - t.t0
		var k := 1.0 - age / 0.7
		if t.down:
			draw_circle(t.p, 30.0, Color(1, 1, 1, 0.35 * k))
			draw_arc(t.p, 30.0, 0, TAU, 32, Color(1, 1, 1, 0.9 * k), 4.0)
		else:
			draw_arc(t.p, 30.0 + age * 120.0, 0, TAU, 40, Color(1, 1, 1, 0.8 * k), 3.0)
