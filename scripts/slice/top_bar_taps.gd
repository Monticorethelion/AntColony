class_name TopBarTaps
extends Control
## Taps on the top bar: a resource says its name and where it comes from, the goal line takes you there.

signal goal_tapped

const WHERE := {
	"dirt": "loose soil, near the surface", "clay": "red clay patches, and grey-green silt deep down",
	"stone": "rock of every kind, once Mandibles I bites it", "sugar": "white sugar pockets, and gardens fed by cisterns",
	"fiber": "tough roots, once Mandibles I bites them", "iron": "rust-red veins, from Rustvein Caverns down",
	"amber": "golden seams, from Amberdeep Hollows down", "fungus": "mushrooms and fungus gardens",
}

var bar: EconHud
var split_y := 0.0      ## resources above this line, the goal below it
var more := Rect2()     ## the goal line answers a little below itself, too: it is only a slim row
var _down := Vector2(-1, -1)

## "Clay: red clay patches, ..."
static func where(res: String) -> String:
	return "%s: %s" % [EconIcons.LABEL.get(res, res), WHERE.get(res, "")]

## The same for several at once, in short: "Dirt: loose soil  ·  Clay: red clay patches"
static func where_all(list: Array) -> String:
	if list.size() == 1:
		return where(list[0])
	return EconDraw.SEP.join(list.map(func(r: String) -> String: return where(r).get_slice(",", 0).get_slice(" and ", 0)))

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP

func _has_point(p: Vector2) -> bool:
	return Rect2(Vector2.ZERO, size).has_point(p) or more.has_point(p)

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			_down = e.position
		elif _down.x >= 0.0 and _down.distance_to(e.position) < 40.0:
			_tap(e.position)
		accept_event()

func _tap(p: Vector2) -> void:
	if p.y > split_y:
		goal_tapped.emit()
		return
	var best := ""
	var bd := 90.0
	for res: String in bar.visible_res():
		var d := absf(p.x - bar.slot_center(res).x - 14.0)
		if d < bd:
			bd = d
			best = res
	if best != "":
		MsgLine.answer(where(best), 4.0, EconIcons.color(best).lightened(0.25), best)
