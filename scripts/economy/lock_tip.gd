class_name EconLockTip
extends Control
## Tooltip for tapping something the colony can't dig yet (a locked band / its padlock badge, a locked
## nodule, or the veiled ground beyond). Says what it is, which upgrade opens it and how close the colony
## is, with a big OPEN UPGRADES button that jumps straight into the shop. Anchored to the tapped spot in
## the world; any other tap or 5 s closes it.

signal open_shop

const W := 440.0
const H := 178.0
const BTN_H := 68.0
const LIFE := 5.0

var _world_pos := Vector2.ZERO
var _title := ""
var _tier := 1
var _t0 := -100.0
var _time := 0.0
var _down := false
var hidden_at := -100.0 ## time the tip last closed (its tap must not fall through to the world)
var _view := Transform2D() ## camera when it opened: panning / zooming away closes it

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	size = Vector2(W, H)

func is_shown() -> bool:
	return visible

func just_closed() -> bool:
	return _time - hidden_at < 0.3

static func tile_name(t: int) -> String:
	if Strata.EXTRA_NAMES.has(t):
		return str(Strata.EXTRA_NAMES[t])
	match t:
		Tiles.ROCK: return "Rock band"
		Tiles.GRANITE: return "Granite shelf"
		Tiles.ORE_AMBER: return "Amber seam"
		Tiles.ROOT: return "Root snarl"
		Tiles.ORE_IRON: return "Iron seam"
		Tiles.BASALT: return "Basalt sill"
		Tiles.OBSIDIAN: return "Obsidian crust"
	return "Hard layer"

## Show for world position `at`. title "" = uncharted ground (veiled).
func show_at(at: Vector2, title: String, tier: int) -> void:
	_view = get_viewport().get_canvas_transform()
	_world_pos = at
	_title = title
	_tier = tier
	_t0 = _time
	visible = true
	_place()

func hide_tip() -> void:
	if visible:
		hidden_at = _time
	visible = false
	_down = false

func _place() -> void:
	var sp := get_viewport().get_canvas_transform() * _world_pos
	var vs := get_viewport_rect().size
	# hang below the tapped spot (keeps the ants working at the face visible); above if no room
	var p := Vector2(sp.x - W * 0.5, sp.y + 34.0)
	if p.y + H > vs.y - 12.0:
		p.y = sp.y - H - 34.0
	p.x = clampf(p.x, 12.0, vs.x - W - 12.0)
	p.y = clampf(p.y, 200.0, vs.y - H - 12.0)
	# never cover the UPGRADES button: flip above the tap, else slide left of the button
	var sb: Control = Economy.instance.shop_button if Economy.instance != null else null
	if sb != null and sb.is_visible_in_tree():
		var br := sb.get_global_rect().grow(10.0)
		if Rect2(p, Vector2(W, H)).intersects(br):
			var up := Vector2(p.x, clampf(sp.y - H - 34.0, 200.0, vs.y - H - 12.0))
			if not Rect2(up, Vector2(W, H)).intersects(br):
				p = up
			else:
				p.x = maxf(12.0, br.position.x - W - 8.0)
	position = p

func _btn_rect() -> Rect2:
	return Rect2(18, H - BTN_H - 16, W - 36, BTN_H)

## Global centre of the button (for scripted taps).
func button_center_global() -> Vector2:
	return get_global_transform() * _btn_rect().get_center()

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		var inside := _btn_rect().grow(6).has_point(e.position)
		if e.pressed:
			_down = inside
		elif _down:
			_down = false
			if inside:
				hide_tip()
				open_shop.emit()
		accept_event()

## A second finger (pinch) or a drag anywhere closes the tip at once and lets the gesture through to
## the camera; it never sits over the world while the player looks around.
func _input(e: InputEvent) -> void:
	if not visible:
		return
	if (e is InputEventScreenTouch and e.pressed and e.index > 0) \
			or (e is InputEventScreenDrag and (e.index > 0 or e.relative.length() > 6.0 or not _btn_global().has_point(e.position))):
		hide_tip()

func _btn_global() -> Rect2:
	return Rect2(get_global_transform() * _btn_rect().position, _btn_rect().size)

func _process(delta: float) -> void:
	_time += delta
	if not visible:
		return
	var vt := get_viewport().get_canvas_transform()
	if _time - _t0 > LIFE or vt.origin.distance_to(_view.origin) > 20.0 or absf(vt.get_scale().x / _view.get_scale().x - 1.0) > 0.04:
		hide_tip()
		return
	_place()
	queue_redraw()

func _need_line() -> Array:
	var nm := EconUpgrades.tier_name(_tier)
	if Game.dig_tier >= _tier:
		return ["Opened by %s" % nm, Color("9be07a")]
	if Game.level("mandibles") + 1 < _tier:
		return ["Needs %s (after %s)" % [nm, EconUpgrades.tier_name(Game.level("mandibles") + 1)], Color(1, 0.85, 0.7)]
	var miss := EconUpgrades.missing(EconUpgrades.cost("mandibles", _tier))
	if miss.is_empty():
		return ["%s is ready to buy!" % nm, Color("b8f09a")]
	var parts: Array[String] = []
	for k: String in miss:
		parts.append("%d %s" % [miss[k], str(EconIcons.LABEL.get(k, k)).to_lower()])
	return ["Needs %s - %s to go" % [nm, " & ".join(parts)], Color(1, 0.85, 0.7)]

func _draw() -> void:
	var age := _time - _t0
	var a := clampf(age / 0.12, 0.0, 1.0)
	var col := EconLockOverlay.tier_color(_tier)
	var r := Rect2(Vector2.ZERO, size)
	EconDraw.panel(self, r, Color(0.08, 0.055, 0.04, 0.96 * a), 20, Color(col, a), 3, 10)
	# pointer toward the tapped spot
	var sp := get_viewport().get_canvas_transform() * _world_pos - position
	var tipx := clampf(sp.x, 30.0, W - 30.0)
	if sp.y > H:
		draw_colored_polygon(PackedVector2Array([Vector2(tipx - 14, H - 2), Vector2(tipx + 14, H - 2), Vector2(tipx, H + 18)]), Color(col, a))
	else:
		draw_colored_polygon(PackedVector2Array([Vector2(tipx - 14, 2), Vector2(tipx + 14, 2), Vector2(tipx, -18)]), Color(col, a))
	var ic := Vector2(40, 40)
	draw_circle(ic, 24, Color(col.darkened(0.6), a))
	EconDraw.lock(self, ic, 28.0, Color(col, a))
	var title := _title if _title != "" else "Uncharted ground"
	EconDraw.text(self, Vector2(76, 30), title, 28, Color(1, 0.96, 0.88, a), 4)
	var nl := _need_line()
	var sub: String = nl[0]
	if _title == "":
		# "Sealed off - needs Mandibles II ..." (only lower-case a leading verb, never a name)
		var lead := sub.get_slice(" ", 0)
		if lead in ["Needs", "Opened"]:
			sub = sub.substr(0, 1).to_lower() + sub.substr(1)
		sub = "Sealed off - " + sub
	EconDraw.text(self, Vector2(76, 64), sub, 21, Color(nl[1], a), 3, Color(0, 0, 0, 0.7), EconDraw.font())
	var br := _btn_rect()
	var off := Vector2(0, 3) if _down else Vector2.ZERO
	EconDraw.panel(self, Rect2(br.position + Vector2(0, 5), br.size), Color(0.35, 0.22, 0.05, a), 16)
	EconDraw.panel(self, Rect2(br.position + off, br.size), Color(col.darkened(0.15), a), 16, Color(col.lightened(0.4), a), 2)
	EconDraw.text_c(self, br.get_center() + off, "OPEN UPGRADES", 28, Color(0.12, 0.07, 0.03, a), 0)
