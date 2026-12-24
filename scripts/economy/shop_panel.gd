class_name EconShop
extends Control
## Bottom-sheet upgrade shop. Opens with an overshoot slide, dims the world, blocks camera drag while
## open. Tapping the dim area or the X closes it.

signal purchased(id: String)
signal denied(id: String, missing: Dictionary)
signal closed

const SHEET_H := 832.0
const MAX_SHEET_H := 1170.0   ## the sheet grows with the cards on sale, up to this; then the list scrolls
const LIST_TOP := 104.0
const CARD_GAP := 172.0

var top := 0.0   ## the top bar's lower edge: the sheet never covers it
var cards := {}  ## id -> EconShopCard
var _clip: Control            ## the card list (clipped under the sheet's header)
var _scroll := 0.0
var _scroll_max := 0.0
var _shown: Array[String] = []
var _hints: Control
var _open := 0.0
var _target := 0.0
var _time := 0.0
var _close_at := -1.0
var _x_down := false
var _pace := RedrawPace.new()

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_clip = Control.new()
	_clip.clip_contents = true
	_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_clip)
	for id: String in EconUpgrades.IDS:
		var c := EconShopCard.new()
		c.id = id
		_clip.add_child(c)
		c.purchased.connect(func(i: String) -> void: purchased.emit(i))
		c.denied.connect(func(i: String, m: Dictionary) -> void: denied.emit(i, m))
		cards[id] = c
	_hints = Control.new()
	_hints.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hints.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_hints)
	_hints.draw.connect(func() -> void: _draw_hints(_hints))

func open() -> void:
	if Economy.is_staging():
		return   # the breakthrough owns the screen: no shopping over the cinematic
	visible = true
	_target = 1.0
	_scroll = 0.0
	for c: EconShopCard in cards.values():
		c.locked = false
	_close_at = -1.0
	_set_cam_drag(false)

func close() -> void:
	_target = 0.0
	for c: EconShopCard in cards.values():
		c.locked = true

## Up and still: what is behind it only shows dimmed, round its edges.
func settled() -> bool:
	return is_open() and _open >= 1.0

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

## Cards on sale (or owned), in catalogue order, the fully upgraded ones last.
func listed() -> Array[String]:
	var out: Array[String] = []
	var done: Array[String] = []
	for id: String in EconUpgrades.IDS:
		if not EconUpgrades.is_listed(id):
			continue
		if EconUpgrades.is_maxed(id):
			done.append(id)
		else:
			out.append(id)
	out.append_array(done)
	return out

func sheet_h() -> float:
	return minf(clampf(LIST_TOP + 8.0 + _shown.size() * CARD_GAP + 12.0, SHEET_H, MAX_SHEET_H), size.y - top - 8.0)

func sheet_rect() -> Rect2:
	var e := _ease_back(_open) if _target > 0.5 else _open * _open
	var h := sheet_h()
	var w := minf(size.x - 24.0, UiShape.MAX_W)
	return Rect2((size.x - w) * 0.5, size.y - h * e, w, h + 60)

## A finger dragging over the cards scrolls the list (EconShopCard forwards its drags here).
func scroll_by(dy: float) -> void:
	_scroll = clampf(_scroll + dy, 0.0, _scroll_max)

## Bring a card into view (e.g. a scripted tap, or a lock tip opening the shop on it).
func reveal(id: String) -> void:
	var i := _shown.find(id)
	if i >= 0:
		var list_h := sheet_h() - LIST_TOP - 12.0
		var top := 8.0 + i * CARD_GAP
		if top - _scroll < 0.0 or top + EconShopCard.H - _scroll > list_h:
			_scroll = clampf(top - 8.0, 0.0, _scroll_max)

func _x_rect() -> Rect2:
	var sr := sheet_rect()
	return Rect2(sr.end.x - 96, sr.position.y + 14, 80, 80)

func _process(delta: float) -> void:
	_time += delta
	if _close_at > 0.0 and _time >= _close_at:
		_close_at = -1.0
		close()
	_open = move_toward(_open, _target, GameSettings.slide(delta / (0.3 if _target > 0.5 else 0.2)))
	if _open <= 0.0 and _target <= 0.0 and visible:
		visible = false
		_set_cam_drag(true)
		closed.emit()
	_shown = listed()
	var sr := sheet_rect()
	var list_h := sheet_h() - LIST_TOP - 12.0
	_scroll_max = maxf(0.0, 8.0 + _shown.size() * CARD_GAP - 12.0 - list_h)
	_scroll = clampf(_scroll, 0.0, _scroll_max)
	_clip.position = sr.position + Vector2(0, LIST_TOP)
	_clip.size = Vector2(sr.size.x, list_h)
	for id: String in EconUpgrades.IDS:
		cards[id].visible = _shown.has(id)
	var i := 0
	for id: String in _shown:
		var c: EconShopCard = cards[id]
		c.size = Vector2(sr.size.x - 32, EconShopCard.H)
		c.base_pos = Vector2(16, 8 + i * CARD_GAP - _scroll)
		i += 1
	var moving := _open != _target or _x_down
	for c: EconShopCard in cards.values():
		moving = moving or (c.visible and c.denied_text() != "")
	if _pace.due(moving):
		queue_redraw()
		_hints.queue_redraw()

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
	draw_rect(Rect2(Vector2.ZERO, size), Color(UiColors.SHEET, 0.55 * clampf(_open, 0.0, 1.0)))
	var sr := sheet_rect()
	EconDraw.panel(self, sr, UiColors.SHEET, UiShape.SHEET, UiColors.TRIM, 3, 16)
	var no := ""
	var no_at := ""
	var no_t := INF
	for c: EconShopCard in cards.values():
		if c.visible and c.denied_text() != "" and c.denied_age() < no_t:
			no = c.denied_text()
			no_at = c.denied_where()
			no_t = c.denied_age()
	if no == "" or no_at == "":
		EconDraw.text(self, Vector2(sr.position.x + 28, sr.position.y + 56), "Shop", UiType.HEAD, UiColors.TEXT, 5)
	if no != "":   # the refusal takes the title's place, so the card it is about stays readable
		var da := clampf((EconShopCard.DENY_T - no_t) / 0.3, 0.0, 1.0)
		var nw := _x_rect().position.x - sr.position.x - 82.0
		if EconDraw.text_width(no, EconDraw.fit(no, UiType.BODY, nw)) > nw:
			no = no.replace("needs", "Needs").substr(maxi(no.find("needs"), 0))   # (the card it is about shakes and glows)
		var fs := EconDraw.fit(no, UiType.BODY, nw)
		var ny := sr.position.y + (44.0 if no_at != "" else 92.0)
		if no_at != "":   # and where to find it
			var wr := _x_rect().position.x - sr.position.x - 40.0
			no_at = EconDraw.fit_list(no_at, UiType.BODY, wr)
			var ws := EconDraw.fit(no_at, UiType.BODY, wr)
			EconDraw.text(self, Vector2(sr.position.x + 28, sr.position.y + 86), no_at, ws, Color(UiColors.TEXT, da), 3)
		EconDraw.panel(self, Rect2(sr.position.x + 20, ny - 19, EconDraw.text_width(no, fs) + 54.0, 38), Color(UiColors.NO_BG, 0.96 * da), UiShape.CHIP, Color(UiColors.BAD, da), 2)
		EconDraw.lock(self, Vector2(sr.position.x + 42, ny), 20.0, Color(UiColors.PEACH, da))
		EconDraw.text(self, Vector2(sr.position.x + 62, ny), no, fs, Color(UiColors.TEXT, da), 4, Color(0, 0, 0, 0.7 * da))
	else:
		EconDraw.text(self, Vector2(sr.position.x + 30, sr.position.y + 92), "Haul resources to the nest to pay" if _scroll_max <= 0.0 else "Drag the list for more upgrades", UiType.BODY,
		UiColors.MUTED, 3, Color(0, 0, 0, 0.6), EconDraw.font())
	var xr := _x_rect()
	EconDraw.close_x(self, xr, 1.0, _x_down)

## Scroll hints over the clipped list: a fade + chevron where more cards hide (drawn by the clip's
## sibling overlay so it sits over the cards).
func _draw_hints(ci: CanvasItem) -> void:
	if _scroll_max <= 0.0:
		return
	var r := Rect2(_clip.position, _clip.size)
	var a := 0.5 + 0.5 * GameSettings.wave(_time * 4.0)
	if _scroll < _scroll_max - 2.0:
		var y := r.end.y
		for k in 6:
			ci.draw_rect(Rect2(r.position.x + 6, y - 8.0 * (k + 1), r.size.x - 12, 8), Color(UiColors.SHEET, 0.16 * (6 - k)))
		var c := Vector2(r.get_center().x, y - 20)
		ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-18, -8), c + Vector2(18, -8), c + Vector2(0, 8)]), Color(UiColors.HONEY, 0.6 + 0.4 * a))
	if _scroll > 2.0:
		var c2 := Vector2(r.get_center().x, r.position.y + 14)
		ci.draw_colored_polygon(PackedVector2Array([c2 + Vector2(-18, 8), c2 + Vector2(18, 8), c2 + Vector2(0, -8)]), Color(UiColors.HONEY, 0.6 + 0.4 * a))
