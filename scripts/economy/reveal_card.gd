class_name EconRevealCard
extends Control
## Title card for newly opened ground (shown during EconRevealStage): what the upgrade opened, the name
## of the layer, and what can be hauled out of it - plus what is still locked down there (with the tier
## it needs), so the next goal is visible the moment the current one pays off.

const Y := 196.0
const H := 162.0
const LIFE := 3.6
const SKIP := ["dirt", "clay"] ## plain spoil isn't news
## tier -> name of the ground that tier opens (a scene can name its own layers; else the depth strata).
static var layer_names := {}

var y := Y   ## top of the card (a game with a slim top bar moves it up under the bar)
var _summary := {}
var _tier := 1
var _t0 := -100.0
var _time := 0.0
var _out_t := -1.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func present(summary: Dictionary, tier: int) -> void:
	_summary = summary
	_tier = tier
	_t0 = _time
	_out_t = -1.0

func dismiss() -> void:
	if showing() and _out_t < 0.0:
		_out_t = _time

func showing() -> bool:
	return _time - _t0 < LIFE + 0.4 and not _summary.is_empty()

static func layer_name(depth_row: float) -> String:
	var d := depth_row - float(Game.world.surface_y if Game.world != null else 0)
	return Strata.name_at(d)

func _process(delta: float) -> void:
	_time += delta
	if showing():
		queue_redraw()
	elif not _summary.is_empty():
		_summary = {}
		queue_redraw()

func _draw() -> void:
	if not showing():
		return
	var age := _time - _t0
	var a := clampf(age / 0.2, 0.0, 1.0) * clampf((LIFE + 0.4 - age) / 0.4, 0.0, 1.0)
	if _out_t >= 0.0:
		a *= clampf(1.0 - (_time - _out_t) / 0.25, 0.0, 1.0)
	if a <= 0.0:
		return
	# drop in from above with a small overshoot (no draw transform: icon helpers reset it)
	var kin := clampf(age / 0.3, 0.0, 1.0)
	var drop := -40.0 * pow(1.0 - kin, 3.0) + 8.0 * sin(kin * PI) * (1.0 - kin)
	var col := EconLockOverlay.tier_color(_tier)
	var items := _items()
	var rows := _chip_rows(items, size.x - 32.0 - 44.0)
	var lr := Rect2(16, y + drop, size.x - 32, H + (rows.size() - 1) * 48.0)
	EconDraw.panel(self, lr, Color(UiColors.EDGE, 0.93 * a), UiShape.SHEET, Color(col, a), 3, 10)
	# shine sweeping across once
	var sx := lerpf(lr.position.x - 80.0, lr.end.x + 80.0, clampf(age / 0.7, 0.0, 1.0))
	if age < 0.7:
		draw_colored_polygon(PackedVector2Array([Vector2(sx - 30, lr.position.y + 3), Vector2(sx + 10, lr.position.y + 3),
			Vector2(sx - 20, lr.end.y - 3), Vector2(sx - 60, lr.end.y - 3)]), Color(1, 1, 1, 0.08 * a))
	var ic := lr.position + Vector2(52, 58)
	draw_circle(ic, 34, Color(col.darkened(0.6), a))
	draw_arc(ic, 34, 0, TAU, 32, Color(col, a), 2.5)
	EconDraw.lock(self, ic + Vector2(0, 2), 38.0, Color(col, a), clampf(age / 0.35, 0.0, 1.0))
	var x0 := lr.position.x + 104
	var head := "NOW DIGGABLE" if _summary.get("unlocked", false) else "%s OPENED THE WAY" % EconUpgrades.tier_name(_tier).to_upper()
	EconDraw.text(self, Vector2(x0, lr.position.y + 30), head, UiType.BODY, Color(col.lightened(0.25), a), 4, Color(0, 0, 0, 0.8 * a))
	var nm: String = layer_names.get(_tier, "")
	if nm == "":
		nm = layer_name(float(_summary.get("depth", 0.0)))
	EconDraw.text(self, Vector2(x0, lr.position.y + 70), nm, UiType.TITLE,
		Color(UiColors.TEXT, a), 5, Color(0, 0, 0, 0.85 * a))
	# chips: what can be hauled out of here, then what is still locked
	var x := lr.position.x + 22
	var y := lr.end.y - 34 - (rows.size() - 1) * 48.0
	if not items.is_empty():   # the numbers are what lies in the ground, not what is in store
		EconDraw.text(self, Vector2(x, y), "In here:", UiType.BODY, Color(UiColors.CREAM, a), 3)
		x += EconDraw.text_width("In here:", UiType.BODY) + 14.0
	var i := 0
	for row: Array in rows:
		for it: Array in row:
			x += _chip(Vector2(x, y), it[0], it[1], it[2], a, age - 0.25 - i * 0.09) + 8
			i += 1
		x = lr.position.x + 22
		y += 48.0

## What the card lists: [res, label, tier it still needs (0 = can be hauled out)].
func _items() -> Array:
	var items: Array = []
	var res: Dictionary = _summary.get("res", {})
	var locked: Dictionary = _summary.get("locked", {}) ## res -> tier needed
	for k: String in EconIcons.ORDER:
		if res.has(k) and not SKIP.has(k):
			items.append([k, "%s %d" % [EconIcons.LABEL[k], int(res[k]) * _drop_amount(k)], 0])
	for k: String in EconIcons.ORDER:
		if locked.has(k):
			items.append([k, EconIcons.LABEL[k], int(locked[k])])
	return items

## The chips, broken into rows that fit (the first one starts after "In here:").
static func _chip_rows(items: Array, w: float) -> Array:
	var rows: Array = [[]]
	var x := EconDraw.text_width("In here:", UiType.BODY) + 14.0
	for it: Array in items:
		var cw := _chip_w(it[1], it[2] > 0)
		if x + cw > w and x > 0.0:
			rows.append([])
			x = 0.0
		rows[-1].append(it)
		x += cw + 8.0
	return rows

static func _chip_w(s: String, locked: bool) -> float:
	return 44.0 + EconDraw.text_width(s, UiType.BODY) + (58.0 if locked else 12.0)

static func _drop_amount(res: String) -> int:
	for t in Tiles.DROP:
		if Tiles.DROP[t][0] == res:
			return int(Tiles.DROP[t][1])
	return 1

## A found-resource chip; lock_tier > 0 marks a resource that is visible but needs that tier.
func _chip(at: Vector2, res: String, s: String, lock_tier: int, a: float, age: float) -> float:
	if age < 0.0:
		return 0.0
	var locked := lock_tier > 0
	var k := clampf(age / 0.18, 0.0, 1.0)
	var pop := 1.0 + 0.4 * (1.0 - k) * (1.0 - k)
	var tw := EconDraw.text_width(s, UiType.BODY) if s != "" else -8.0
	var w := _chip_w(s, locked) if s != "" else 44.0 + 50.0
	var lc := EconLockOverlay.tier_color(lock_tier)
	var bg := Color(UiColors.RAISED, 0.92 * a) if not locked else Color(UiColors.RAISED, 0.92 * a)
	EconDraw.panel(self, Rect2(at.x, at.y - 20 * pop, w, 40 * pop), bg, UiShape.CARD, Color(lc if locked else EconIcons.color(res), 0.7 * a * k), 2)
	var ic := Vector2(at.x + 21, at.y)
	draw_circle(ic, 16 * pop, Color(EconIcons.color(res).darkened(0.55), a))
	EconIcons.draw(self, res, ic, 26.0 * pop, 0.0, a * k)
	EconDraw.text(self, Vector2(at.x + 42, at.y), s, UiType.BODY, Color(UiColors.TEXT, a * k), 3)
	if locked:
		var lp := Vector2(at.x + 42 + tw + 16, at.y)
		EconDraw.lock(self, lp, 22.0, Color(lc, a * k))
		EconDraw.text(self, lp + Vector2(12, 0), EconDraw.roman(lock_tier), UiType.BODY, Color(lc.lightened(0.3), a * k), 3)
	return w
