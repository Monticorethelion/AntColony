class_name EconHud
extends Control
## Top resource bar: the whole bank - every resource the colony has ever banked (kept even at 0, since
## the shop still prices things in it), plus the ones the current goal asks for (dimmed until found).
## Slots shrink to fit when the bank grows. A deposit's count changes when the load lands on its heap;
## the icon EconDepositFx flies up from the heap makes it bounce on arrival. Counts read Game.resources directly - the single
## source of truth - so the bar, goal chips, heaps and shop always agree. Slots slide when one appears.

const BAR_H := 70.0
## A game may slim the bar (bar_h) and let the one top panel run on under it (under_h) so the goal
## line and depth readout sit inside the same bar instead of stacking separate cards.
var bar_h := BAR_H
var under_h := 0.0
var top := 0.0      ## screen height kept clear above the row (the phone's camera cutout); the panel fills it
const SLOT_W := 150.0

var goal: EconGoal
var fx: EconDepositFx ## set by Economy; counts still flying up here are held back
var _known := {}    ## res -> true once ever banked
var _x := {}        ## res -> animated slot x
var _bounce := {}   ## res -> time of last landing
var _drop := {}     ## res -> time of last decrease (spend)
var _last := {}     ## res -> last seen count
const NAME_T := 4.0   ## seconds a new resource wears its name
var _appear := {}   ## res -> time the slot appeared
var _time := 0.0
var _pace := RedrawPace.new()
## Extra resources other systems want on the bar even at 0 (e.g. what the next evolution costs).
static var pinned: Array[String] = []

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for res: String in EconIcons.ORDER:
		_bounce[res] = -10.0
		_drop[res] = -10.0
		_last[res] = Game.get_res(res)

func visible_res() -> Array[String]:
	var rel := goal.relevant() if goal != null else {}
	var out: Array[String] = []
	for res: String in EconIcons.ORDER:
		if Game.get_res(res) > 0:
			_known[res] = true
		if _known.has(res) or rel.has(res) or pinned.has(res):
			out.append(res)
	return out

func _slot_w(n: int) -> float:
	return minf(SLOT_W, (size.x - 24.0) / maxf(n, 1))

func _target_x(res: String, list: Array[String]) -> float:
	return 14.0 + list.find(res) * _slot_w(list.size())

func _compact() -> bool:
	return _slot_w(visible_res().size()) < 128.0

## Shown count: exactly the bank (Game.resources), the same number the goal chips and the shop show.
## The icon flying up from the heap only makes the counter bounce when it arrives.
func shown(res: String) -> int:
	return Game.get_res(res)

## Screen position of a resource's icon.
func slot_center(res: String) -> Vector2:
	var sw := _slot_w(visible_res().size())
	return Vector2(float(_x.get(res, 14.0)) + (19.0 if sw < 100.0 else (24.0 if sw < 128.0 else 30.0)), top + bar_h * 0.5)

func land(res: String) -> void:
	_bounce[res] = _time

func _process(delta: float) -> void:
	_time += delta
	var list := visible_res()
	for res: String in list:
		var tx := _target_x(res, list)
		if not _x.has(res):
			_x[res] = tx
			_appear[res] = _time
		else:
			_x[res] = lerpf(_x[res], tx, minf(delta * 10.0, 1.0))
	for res: String in _x.keys():
		if not list.has(res):
			_x.erase(res)
	for res: String in EconIcons.ORDER:
		var v := shown(res)
		if v < _last[res]:
			_drop[res] = _time
		elif v > _last[res] and (fx == null or not fx.flying(res)) and _time - _bounce[res] > 0.3:
			_bounce[res] = _time   # credited without a flying icon (e.g. a cheat / scripted grant)
		_last[res] = v
	var lively := false
	for res: String in list:
		if absf(float(_x[res]) - _target_x(res, list)) > 0.5 or _time - maxf(float(_appear.get(res, -10.0)), maxf(float(_bounce[res]), float(_drop[res]))) < 1.2 or _time - float(_appear.get(res, -10.0)) < NAME_T + 0.2:
			lively = true
	if _pace.due(lively):
		queue_redraw()

static func fmt(n: int, tight := false) -> String:
	if tight and n >= 1000:
		return "%dk" % (n / 1000)
	if n >= 10000:
		return "%dk" % (n / 1000)
	if n >= 1000:
		return "%.1fk" % (n / 100 / 10.0)   # rounded down like the rest: 9999 is "9.9k", as "10.0k" has no room
	return str(n)

func _draw() -> void:
	var w := size.x
	EconDraw.panel(self, Rect2(-20, -24, w + 40, top + bar_h + under_h + 24), Color(UiColors.SHEET, 0.92), UiShape.SHEET,
		Color(UiColors.TRIM, 0.35), 2, 8)
	if under_h > 0.0:
		draw_line(Vector2(14, top + bar_h), Vector2(w - 14, top + bar_h), Color(UiColors.HONEY, 0.12), 2.0)
	var list := visible_res()
	var sw := _slot_w(list.size())
	var cp := sw < 128.0
	var mini := sw < 100.0   # the whole bank (7-8 slots): smaller icons and digits so counts never touch
	var rad := 16.0 if mini else (20.0 if cp else 25.0)
	var icx := 19.0 if mini else (24.0 if cp else 30.0)
	var tx := 38.0 if mini else (48.0 if cp else 62.0)
	var fs := UiType.BODY if mini else (UiType.LEAD if cp else UiType.LABEL)
	var tight := sw < 82.0   # a full bank with the largest text: every slot down to the least that reads
	if tight:
		rad = 13.0
		icx = 14.0
		tx = 30.0
		while GameSettings.fs(fs) > EconDraw.least():
			fs -= 1
	for res: String in list:
		if not _x.has(res):
			continue
		var x: float = _x[res]
		var have := shown(res)
		var ap := clampf((_time - float(_appear.get(res, -10.0))) / 0.3, 0.0, 1.0)
		var ba: float = _time - _bounce[res]
		var da: float = _time - _drop[res]
		var pop := 0.5 * exp(-ba * 8.0)
		var sc := (1.0 + pop) * (0.4 + 0.6 * ap)
		var ic := Vector2(x + icx, top + bar_h * 0.5 - pop * 5.0)
		# coloured backdrop disc makes similar browns (dirt / clay / iron) easy to tell apart
		var bd := EconIcons.color(res).darkened(0.55)
		bd.a = 0.9 if have > 0 else 0.4
		draw_circle(ic, rad * sc, bd)
		draw_arc(ic, rad * sc, 0, TAU, 28, Color(EconIcons.color(res), 0.7 if have > 0 else 0.3), 2.0)
		if pop > 0.05:
			draw_circle(ic, (rad + 5.0) * sc, Color(EconIcons.color(res), pop * 0.5))
		EconIcons.draw(self, res, ic, rad * 1.44 * sc, 0.0, 1.0 if have > 0 else 0.45)
		var col := UiColors.TEXT if have > 0 else Color(1, 1, 1, 0.62)
		if pop > 0.02:
			col = col.lerp(EconIcons.color(res).lightened(0.5), minf(pop * 2.5, 1.0))
		if da < 0.5:
			col = col.lerp(UiColors.ALARM, 1.0 - da / 0.5)
		var ts := int(fs + pop * (6.0 if mini else 10.0))
		# a resource new to the bar shows its name for a moment before its count
		var nm := str(EconIcons.LABEL[res])
		var nfs := EconDraw.fit(nm, UiType.LEAD, sw - tx - 6.0)
		if _time - float(_appear.get(res, -10.0)) < NAME_T and EconDraw.text_width(nm, nfs) <= sw - tx - 6.0:
			EconDraw.text(self, Vector2(x + tx, top + bar_h * 0.5), nm, nfs, EconIcons.color(res).lightened(0.4), 4)
		else:
			EconDraw.text(self, Vector2(x + tx, top + bar_h * 0.5 - pop * 3.0), fmt(have, tight), ts, col, 4)
		if list.find(res) > 0:
			draw_line(Vector2(x - 6, top + 16), Vector2(x - 6, top + bar_h - 16), Color(UiColors.SHINE, 0.08), 2.0)
	if sw <= 0.0:
		return
