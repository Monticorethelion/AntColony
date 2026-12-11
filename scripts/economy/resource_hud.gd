class_name EconHud
extends Control
## Top resource bar: eight procedurally drawn icons with counts. Counters lag behind Game.resources by
## whatever is still flying in (pending), so a number ticks up exactly when its icon lands.

const BAR_H := 66.0

var _shown := {}    ## res -> int displayed
var _pending := {}  ## res -> int in flight
var _bounce := {}   ## res -> time of last land
var _drop := {}     ## res -> time of last decrease (spend)
var _seen := {}     ## res -> ever owned (unseen resources stay dim: a hint of what's still to find)
var _time := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for res: String in EconIcons.ORDER:
		_shown[res] = Game.get_res(res)
		_pending[res] = 0
		_bounce[res] = -10.0
		_drop[res] = -10.0
		_seen[res] = Game.get_res(res) > 0

func slot_w() -> float:
	return size.x / EconIcons.ORDER.size()

## Screen position of a resource's icon (flight target).
func slot_center(res: String) -> Vector2:
	var i := EconIcons.ORDER.find(res)
	return Vector2(slot_w() * i + 24.0, BAR_H * 0.5)

func add_pending(res: String, amount: int) -> void:
	_pending[res] = _pending.get(res, 0) + amount

func land(res: String, amount: int) -> void:
	_pending[res] = maxi(0, _pending.get(res, 0) - amount)
	_bounce[res] = _time

func _process(delta: float) -> void:
	_time += delta
	for res: String in EconIcons.ORDER:
		# spending can eat resources that are still in flight: never show more pending than we own
		_pending[res] = clampi(_pending[res], 0, maxi(Game.get_res(res), 0))
		var target: int = Game.get_res(res) - int(_pending[res])
		var cur: int = _shown[res]
		if target > cur:
			_shown[res] = cur + maxi(1, ceili((target - cur) * minf(delta * 12.0, 1.0)))
			if _time - _bounce[res] > 0.3:
				_bounce[res] = _time
		elif target < cur:
			_shown[res] = target
			_drop[res] = _time
		if Game.get_res(res) > 0:
			_seen[res] = true
	queue_redraw()

static func fmt(n: int) -> String:
	if n >= 10000:
		return "%dk" % (n / 1000)
	if n >= 1000:
		return "%.1fk" % (n / 1000.0)
	return str(n)

func _draw() -> void:
	var w := size.x
	EconDraw.panel(self, Rect2(-20, -24, w + 40, BAR_H + 24), Color(0.07, 0.05, 0.035, 0.9), 22,
		Color(0.85, 0.65, 0.35, 0.35), 2, 8)
	var sw := slot_w()
	for i in EconIcons.ORDER.size():
		var res: String = EconIcons.ORDER[i]
		var x := sw * i
		if i > 0:
			draw_line(Vector2(x, 14), Vector2(x, BAR_H - 14), Color(1, 0.9, 0.7, 0.08), 2.0)
		var seen: bool = _seen[res]
		var ba: float = _time - _bounce[res]
		var da: float = _time - _drop[res]
		var pop := 0.5 * exp(-ba * 9.0)
		var sc := 1.0 + pop
		var ic := slot_center(res)
		if pop > 0.05:
			var g := EconIcons.color(res)
			g.a = pop * 0.6
			draw_circle(ic, 22.0 * sc, g)
		EconIcons.draw(self, res, ic + Vector2(0, -pop * 6.0), 30.0 * sc, 0.0, 1.0 if seen else 0.3)
		var col := Color(1, 0.96, 0.88) if seen else Color(1, 1, 1, 0.28)
		if pop > 0.02:
			col = col.lerp(EconIcons.color(res).lightened(0.4), minf(pop * 2.5, 1.0))
		if da < 0.5:
			col = col.lerp(Color("ff6a50"), 1.0 - da / 0.5)
		var ts := int(23 + pop * 10.0)
		var dy := (da < 0.4) as int * 4.0 * (1.0 - da / 0.4)
		EconDraw.text(self, Vector2(x + 43, BAR_H * 0.5 + dy - pop * 3.0), fmt(_shown[res]), ts, col, 4)
