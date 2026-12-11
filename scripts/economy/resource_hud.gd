class_name EconHud
extends Control
## Top resource bar. Shows only what matters right now: resources the colony owns, plus the ones the
## current goal asks for (dimmed at 0 until found). Counts read Game.resources directly - the single
## source of truth - so the bar, goal chips, heaps and shop always agree. Slots slide when one appears.

const BAR_H := 70.0
const SLOT_W := 150.0

var goal: EconGoal
var _x := {}        ## res -> animated slot x
var _bounce := {}   ## res -> time of last landing
var _drop := {}     ## res -> time of last decrease (spend)
var _last := {}     ## res -> last seen count
var _appear := {}   ## res -> time the slot appeared
var _time := 0.0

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
		if Game.get_res(res) > 0 or rel.has(res):
			out.append(res)
	return out

func _slot_w(n: int) -> float:
	return minf(SLOT_W, (size.x - 24.0) / maxf(n, 1))

func _target_x(res: String, list: Array[String]) -> float:
	return 14.0 + list.find(res) * _slot_w(list.size())

## Screen position of a resource's icon.
func slot_center(res: String) -> Vector2:
	return Vector2(float(_x.get(res, 14.0)) + 30.0, BAR_H * 0.5)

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
		var v := Game.get_res(res)
		if v < _last[res]:
			_drop[res] = _time
		elif v > _last[res] and _time - _bounce[res] > 0.3:
			_bounce[res] = _time
		_last[res] = v
	queue_redraw()

static func fmt(n: int) -> String:
	if n >= 10000:
		return "%dk" % (n / 1000)
	if n >= 1000:
		return "%.1fk" % (n / 1000.0)
	return str(n)

func _draw() -> void:
	var w := size.x
	EconDraw.panel(self, Rect2(-20, -24, w + 40, BAR_H + 24), Color(0.07, 0.05, 0.035, 0.92), 22,
		Color(0.85, 0.65, 0.35, 0.35), 2, 8)
	var list := visible_res()
	var sw := _slot_w(list.size())
	for res: String in list:
		if not _x.has(res):
			continue
		var x: float = _x[res]
		var have := Game.get_res(res)
		var ap := clampf((_time - float(_appear.get(res, -10.0))) / 0.3, 0.0, 1.0)
		var ba: float = _time - _bounce[res]
		var da: float = _time - _drop[res]
		var pop := 0.5 * exp(-ba * 8.0)
		var sc := (1.0 + pop) * (0.4 + 0.6 * ap)
		var ic := Vector2(x + 30.0, BAR_H * 0.5 - pop * 5.0)
		# coloured backdrop disc makes similar browns (dirt / clay / iron) easy to tell apart
		var bd := EconIcons.color(res).darkened(0.55)
		bd.a = 0.9 if have > 0 else 0.4
		draw_circle(ic, 25.0 * sc, bd)
		draw_arc(ic, 25.0 * sc, 0, TAU, 28, Color(EconIcons.color(res), 0.7 if have > 0 else 0.3), 2.0)
		if pop > 0.05:
			draw_circle(ic, 30.0 * sc, Color(EconIcons.color(res), pop * 0.5))
		EconIcons.draw(self, res, ic, 36.0 * sc, 0.0, 1.0 if have > 0 else 0.45)
		var col := Color(1, 0.96, 0.88) if have > 0 else Color(1, 1, 1, 0.4)
		if pop > 0.02:
			col = col.lerp(EconIcons.color(res).lightened(0.5), minf(pop * 2.5, 1.0))
		if da < 0.5:
			col = col.lerp(Color("ff6a50"), 1.0 - da / 0.5)
		var ts := int(28 + pop * 10.0)
		EconDraw.text(self, Vector2(x + 62, BAR_H * 0.5 - pop * 3.0), fmt(have), ts, col, 4)
		if list.find(res) > 0:
			draw_line(Vector2(x - 6, 16), Vector2(x - 6, BAR_H - 16), Color(1, 0.9, 0.7, 0.08), 2.0)
	if sw <= 0.0:
		return
