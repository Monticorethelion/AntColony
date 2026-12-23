class_name TouchButton
extends Control
## Big custom-drawn touch button with press feedback. Emits pressed on release inside.

signal pressed

@export var text := ""
@export var icon := ""          ## "evolve", "brood", "close" or ""
@export var fill := UiColors.BUTTON
@export var accent := UiColors.TRIM
var enabled := true
var badge := ""                 ## small corner text (e.g. "!" when something is available)
var _down := false
var _press := 0.0
var _t := 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	pivot_offset = size * 0.5

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			_down = true
		elif _down:
			_down = false
			if enabled and Rect2(Vector2.ZERO, size).has_point(e.position):
				_press = 1.0
				pressed.emit()
		accept_event()

func _process(dt: float) -> void:
	_t += dt
	_press = maxf(0.0, _press - dt * 4.0)
	var target := 0.93 if _down else 1.0
	scale = scale.lerp(Vector2(target, target), minf(1.0, dt * 18.0))
	pivot_offset = size * 0.5
	queue_redraw()

func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	if icon == "close":   # the same X as on every other sheet
		EconDraw.close_x(self, r.grow(-4.0), 1.0, _down)
		return
	var f := fill if enabled else UiColors.BUTTON   # (a grey button: not now, on every sheet)
	UiKit.panel(self, Rect2(0, 6, size.x, size.y), f.darkened(0.55), UiShape.SHEET)
	UiKit.panel(self, r, f.lightened(0.12 * _press), UiShape.SHEET, Color(accent, 0.9 if enabled else 0.3), 3)
	UiKit.panel(self, Rect2(6, 6, size.x - 12, size.y * 0.42), Color(1, 1, 1, 0.07), UiShape.CARD)
	var icon_w := 0.0
	if icon != "":
		icon_w = size.y * 0.62
	var fs := UiType.HEAD
	while fs > 20 and UiKit.text_width(text, fs, true) > size.x - icon_w - 48.0:
		fs -= 1
	var tw := UiKit.text_width(text, fs, true)
	var total := icon_w + (12.0 if icon != "" and text != "" else 0.0) + tw
	var x := (size.x - total) * 0.5
	if icon != "":
		_icon(Vector2(x + icon_w * 0.5, size.y * 0.5), icon_w)
	if text != "":
		UiKit.text(self, Vector2(x + icon_w + (12.0 if icon != "" else 0.0), size.y * 0.5 + 11), text, fs, UiColors.TEXT if enabled else UiColors.MUTED, HORIZONTAL_ALIGNMENT_LEFT, -1, true, 4)
	if badge != "" and enabled:
		var bc := Vector2(size.x - 16, 14)
		draw_circle(bc, 15 + 2 * GameSettings.wave(_t * 5.0), accent)
		UiKit.text(self, bc + Vector2(-20, 9), badge, UiType.LEAD, UiColors.INK, HORIZONTAL_ALIGNMENT_CENTER, 40, true)

func _icon(c: Vector2, s: float) -> void:
	var col := UiColors.TEXT
	match icon:
		"evolve":
			# branching tree of nodes
			var root := c + Vector2(0, s * 0.38)
			var mid := c + Vector2(0, 0)
			draw_line(root, mid, accent, 4, true)
			for p in [c + Vector2(-s * 0.36, -s * 0.36), c + Vector2(0, -s * 0.42), c + Vector2(s * 0.36, -s * 0.36)]:
				draw_line(mid, p, accent, 4, true)
				draw_circle(p, s * 0.12, col)
			draw_circle(root, s * 0.14, col)
		"brood":
			var pts := AntArt.ellipse_pts(c + Vector2(-s * 0.12, s * 0.05), s * 0.25, s * 0.34, -0.2, 18)
			draw_colored_polygon(pts, col)
			var pts2 := AntArt.ellipse_pts(c + Vector2(s * 0.24, s * 0.16), s * 0.18, s * 0.24, 0.3, 16)
			draw_colored_polygon(pts2, col.darkened(0.12))
			draw_circle(c + Vector2(-s * 0.2, -s * 0.1), s * 0.07, Color(1, 1, 1))
		"crew":
			# an ore nugget with a haul arrow: send workers to bring a biome's riches home
			var n := c + Vector2(-s * 0.12, s * 0.14)
			draw_colored_polygon(PackedVector2Array([n + Vector2(-s * 0.3, s * 0.05), n + Vector2(-s * 0.12, -s * 0.24), n + Vector2(s * 0.22, -s * 0.2), n + Vector2(s * 0.32, s * 0.1), n + Vector2(s * 0.06, s * 0.3)]), accent)
			draw_circle(n + Vector2(-s * 0.06, -s * 0.06), s * 0.08, col)
			var a0 := c + Vector2(s * 0.3, s * 0.05)
			draw_line(a0, a0 + Vector2(0, -s * 0.42), col, 5, true)
			draw_colored_polygon(PackedVector2Array([a0 + Vector2(-s * 0.14, -s * 0.32), a0 + Vector2(s * 0.14, -s * 0.32), a0 + Vector2(0, -s * 0.5)]), col)
