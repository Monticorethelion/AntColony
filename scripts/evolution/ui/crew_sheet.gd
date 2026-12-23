class_name CrewSheet
extends Control
## Bottom sheet "DIG SITES": one card per biome, each naming what that biome is rich in, how much a
## tile of it hauls home (deep biomes pay double for their specialty), and which castes / traits that
## resource buys. Tapping a card's Send button sends a crew of workers to haul it.

signal send(site_id: String)
signal denied(msg: String, col: Color)

const TOP := 640.0
const ROW_H := 160.0

var crews: BiomeCrews
var close_button: TouchButton
var _open := 0.0
var _opening := false
var _t := 0.0
var _flash := {}

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	close_button = TouchButton.new()
	close_button.icon = "close"
	close_button.size = Vector2(76, 76)
	close_button.position = Vector2(628, TOP + 18)
	close_button.pressed.connect(close)
	add_child(close_button)

func open() -> void:
	visible = true
	_opening = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	close_button.mouse_filter = Control.MOUSE_FILTER_STOP

func close() -> void:
	_opening = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	close_button.mouse_filter = Control.MOUSE_FILTER_IGNORE

func is_shown() -> bool:
	return _opening

func _ids() -> Array[String]:
	var out: Array[String] = []
	for b in Biomes.all():
		if crews != null and crews.sites.has(b.id):
			out.append(b.id)
	return out

func row_rect(i: int) -> Rect2:
	return Rect2(20, TOP + 112 + i * (ROW_H + 10), 680, ROW_H)

func button_rect(i: int) -> Rect2:
	var r := row_rect(i)
	return Rect2(r.end.x - 196, r.position.y + 34, 180, 92)

func button_center(id: String) -> Vector2:
	return global_position + button_rect(_ids().find(id)).get_center() + Vector2(0, _offset())

func _offset() -> float:
	return (1.0 - UiKit.ease_out_back(_open)) * 700.0

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed:
		if e.position.y < TOP:
			close()
		var ids := _ids()
		for i in ids.size():
			var r := row_rect(i)
			r.position.y += _offset()
			if r.has_point(e.position):
				var id := ids[i]
				_flash[id] = 1.0
				if crews.ore_left(id) == 0:
					denied.emit("%s is mined out" % Biomes.by_id(id).name, UiColors.BAD)
				elif crews.crew_count(id) > 0:
					denied.emit("A crew is already hauling there", UiColors.HONEY)
				else:
					send.emit(id)
		accept_event()

func _process(dt: float) -> void:
	_t += dt
	_open = move_toward(_open, 1.0 if _opening else 0.0, GameSettings.slide(dt / 0.28))
	if _open <= 0.0 and not _opening:
		visible = false
	for k in _flash:
		_flash[k] = maxf(0.0, _flash[k] - dt * 3.0)
	close_button.position.y = TOP + 18 + _offset()
	queue_redraw()

## Castes and traits (not yet gained) whose price includes this resource, cheapest path first.
static func buys(res: String) -> Array[String]:
	var out: Array[String] = []
	for id in Castes.ORDER + Castes.TRAITS.keys():
		if id != "worker" and Castes.cost(id).has(res) and not Castes.is_unlocked(id) and not Castes.is_excluded(id):
			out.append(id)
	out.sort_custom(func(a, b): return int(Castes.is_available(a)) > int(Castes.is_available(b)))
	return out

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(size.x, TOP)), Color(0, 0, 0, 0.35 * _open))
	draw_set_transform(Vector2(0, _offset()))
	UiKit.panel(self, Rect2(0, TOP, size.x, 1280 - TOP + 40), Color(UiColors.SHEET, 0.98), UiShape.SHEET, Color(UiColors.TRIM, 0.7), 3, 14)
	UiKit.panel(self, Rect2(size.x * 0.5 - 40, TOP + 10, 80, 8), Color(1, 1, 1, 0.2), UiShape.PILL)
	UiKit.text(self, Vector2(32, TOP + 62), "DIG SITES", UiType.HEAD, UiColors.HONEY, HORIZONTAL_ALIGNMENT_LEFT, -1, true, 5)
	UiKit.text(self, Vector2(32, TOP + 98), "Every biome is rich in its own resource.", UiType.BODY, UiColors.MUTED)
	var ids := _ids()
	for i in ids.size():
		_row(ids[i], row_rect(i), button_rect(i))
	draw_set_transform(Vector2.ZERO)

func _row(id: String, r: Rect2, br: Rect2) -> void:
	var b := Biomes.by_id(id)
	var s: Dictionary = crews.sites[id]
	var res: String = s["res"]
	var left := crews.ore_left(id)
	var working := crews.crew_count(id) > 0
	var fl: float = _flash.get(id, 0.0)
	UiKit.panel(self, r, UiColors.RAISED.lerp(Color(b.accent, 1), fl * 0.3), UiShape.CARD, Color(b.accent, 0.8), 3)
	# swatch of the biome's materials
	var sw := Rect2(r.position + Vector2(16, 22), Vector2(116, 116))
	UiKit.panel(self, sw.grow(3), Color(0, 0, 0, 0.6), UiShape.CHIP)
	for k in 4:
		var q := Rect2(sw.position + Vector2((k % 2) * 58, (k / 2) * 58), Vector2(58, 58))
		draw_rect(q, b.tile_color(b.swatch[k] if k < b.swatch.size() else Tiles.SOIL))
	draw_circle(sw.get_center(), 34, Color(UiColors.EDGE, 0.85))
	draw_arc(sw.get_center(), 34, 0, TAU, 32, Color(EconIcons.color(res), 0.9), 3, true)
	UiKit.res_icon(self, res, sw.get_center(), 46)
	var x := r.position.x + 150
	UiKit.text(self, Vector2(x, r.position.y + 40), b.name, UiType.LABEL, UiColors.TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	var per := crews.yield_per_tile(id)
	var bonus := BiomeYield.bonus((s["ore"] as Array)[0], s["tile"]) > 0
	var line := "%s: %d per tile%s" % [ResIcons.label(res), per, "  (x2 here)" if bonus else ""]
	UiKit.text(self, Vector2(x, r.position.y + 76), line, UiType.LEAD, Color(EconIcons.color(res)).lightened(0.3), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	var bl := buys(res)
	var names: Array[String] = []
	for k in mini(2, bl.size()):
		names.append(Castes.display_name(bl[k]))
	var btxt := "Buys: " + (", ".join(names) if not names.is_empty() else "trade goods")
	UiKit.text(self, Vector2(x, r.position.y + 110), btxt, UiType.BODY, UiColors.MUTED)
	# deposit gauge: what is left in the walls
	var g := Rect2(x, r.position.y + 128, 300, 12)
	UiKit.panel(self, g, Color(0, 0, 0, 0.55), UiShape.BAR)
	UiKit.panel(self, Rect2(g.position, Vector2(maxf(12.0, g.size.x * float(left) / maxf(1.0, crews.ore_total(id))), g.size.y)), Color(EconIcons.color(res), 0.9 if left > 0 else 0.0), UiShape.BAR)
	# button
	var en := left > 0 and not working
	var fill := UiColors.EMBER if en else UiColors.RAISED
	var pulse := 0.5 + 0.5 * GameSettings.wave(_t * 4.0)
	UiKit.panel(self, Rect2(br.position + Vector2(0, 6), br.size), fill.darkened(0.5), UiShape.CARD)
	UiKit.panel(self, br, fill, UiShape.CARD, Color(b.accent, 0.6 + 0.4 * pulse) if en else UiColors.STONE, 3)
	var label := "Send crew" if en else ("Hauling..." if working else "Mined out")
	UiKit.text(self, Vector2(br.position.x, br.get_center().y + 9), label, UiType.LABEL, UiColors.TEXT if en else UiColors.ASH, HORIZONTAL_ALIGNMENT_CENTER, br.size.x, true)
	if working:
		for k in 3:
			var a := fmod(_t * 3.0 + k * 0.33, 1.0)
			draw_circle(Vector2(br.get_center().x - 18 + k * 18, br.end.y - 16), 4, Color(b.accent, 0.4 + 0.6 * (1.0 - a)))
