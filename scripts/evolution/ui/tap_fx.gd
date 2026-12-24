class_name TapFx
extends Control
## Visualises taps (used by the autoplay demo so a viewer sees where the scripted finger pressed).

var _taps: Array[Dictionary] = []
var _pace := RedrawPace.new()

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func tap(p: Vector2) -> void:
	_taps.append({"p": p, "t": 0.0})

func _process(dt: float) -> void:
	for i in range(_taps.size() - 1, -1, -1):
		_taps[i]["t"] += dt
		if _taps[i]["t"] > 0.7:
			_taps.remove_at(i)
	if _pace.live(not _taps.is_empty()):
		queue_redraw()

func _draw() -> void:
	for tp in _taps:
		var u: float = tp["t"] / 0.7
		draw_circle(tp["p"], 26.0 * (1.0 - u * 0.4), Color(1, 1, 1, 0.35 * (1.0 - u)))
		draw_arc(tp["p"], 20.0 + u * 50.0, 0, TAU, 32, Color(UiColors.TEXT, 1.0 - u), 4, true)
