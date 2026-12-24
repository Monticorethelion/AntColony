class_name ResBar
extends Control
## Top resource strip. Counts roll toward their real value and chips flash when they change.

var ids: Array[String] = ["amber", "sugar", "fungus", "iron", "fiber"]
var _shown := {}
var _flash := {}

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for id in ids:
		_shown[id] = float(Game.get_res(id))
	Game.resources_changed.connect(func(id: String, _a: int):
		if _flash.has(id) or ids.has(id):
			_flash[id] = 1.0)

var _pace := RedrawPace.new()

func _process(dt: float) -> void:
	if not is_visible_in_tree():
		return
	var lively := false
	for id in ids:
		var target := float(Game.get_res(id))
		_shown[id] = move_toward(_shown.get(id, target), target, maxf(1.0, absf(target - _shown.get(id, target)) * 6.0) * dt)
		_flash[id] = maxf(0.0, _flash.get(id, 0.0) - dt * 1.5)
		lively = lively or _flash[id] > 0.0 or _shown[id] != target
	if _pace.due(lively):
		queue_redraw()

func _draw() -> void:
	UiKit.panel(self, Rect2(Vector2.ZERO, size), Color(UiColors.SHEET, 0.86), 0)
	draw_line(Vector2(0, size.y), Vector2(size.x, size.y), Color(UiColors.TRIM, 0.5), 2)
	var w := (size.x - 16) / ids.size()
	for i in ids.size():
		var id := ids[i]
		var x := 8 + i * w
		var fl: float = _flash.get(id, 0.0)
		var r := Rect2(x + 4, 12, w - 8, size.y - 24)
		UiKit.panel(self, r, UiColors.RAISED.lerp(UiColors.BRASS, fl * 0.6), r.size.y * 0.5, Color(EconIcons.color(id), 0.35 + fl * 0.6), 2)
		UiKit.res_icon(self, id, Vector2(r.position.x + r.size.y * 0.5 + 2, r.get_center().y), r.size.y * (0.66 + fl * 0.2))
		UiKit.text(self, Vector2(r.position.x + r.size.y + 4, r.get_center().y + 10), str(roundi(_shown[id])), EconDraw.fit(str(roundi(_shown[id])), UiType.LABEL, r.size.x - r.size.y - 12.0), UiColors.TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, true)

## The resource drawn at a point of this bar ("" for none).
func at(p: Vector2) -> String:
	var w := (size.x - 16) / ids.size()
	return ids[clampi(int((p.x - 8.0) / w), 0, ids.size() - 1)] if Rect2(Vector2.ZERO, size).has_point(p) else ""

## Screen position of a resource's icon on this bar (where flying chunks land).
func chip_center(id: String) -> Vector2:
	var i := ids.find(id)
	if i < 0:
		return global_position + Vector2(size.x * 0.5, size.y * 0.5)
	var w := (size.x - 16) / ids.size()
	var r := Rect2(8 + i * w + 4, 12, w - 8, size.y - 24)
	return global_position + Vector2(r.position.x + r.size.y * 0.5 + 2, r.get_center().y)
