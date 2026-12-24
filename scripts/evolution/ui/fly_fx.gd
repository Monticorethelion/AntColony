class_name FlyFx
extends Control
## Hauled chunks fly from where the crew handed them in to their counter on the resource bar; the
## resource is only added when the chunk lands, so the counter ticks up exactly on impact, and a "+N"
## pops under the chip. `landed` lets the scene react (e.g. a caste becoming affordable).

signal landed(res: String, amount: int)

const DUR := 0.75

var res_bar: ResBar
var _fly: Array[Dictionary] = []
var _pace := RedrawPace.new()
var _pops: Array[Dictionary] = []

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func fly(res: String, amount: int, from: Vector2, delay := 0.0) -> void:
	var to := res_bar.chip_center(res) if res_bar else Vector2(360, 40)
	# the arc bows out sideways first, then swoops up into the chip
	var mid := from.lerp(to, 0.35) + Vector2(140.0 * (1.0 if from.x < 360.0 else -1.0), 60.0)
	_fly.append({"res": res, "amount": amount, "a": from, "m": mid, "b": to, "t": -delay, "trail": []})

func _process(dt: float) -> void:
	for i in range(_fly.size() - 1, -1, -1):
		var f := _fly[i]
		f["t"] += dt
		var u := clampf(f["t"] / DUR, 0.0, 1.0)
		if f["t"] > 0.0:
			var trail: Array = f["trail"]
			trail.append(_at(f, _ease(u)))
			if trail.size() > 9:
				trail.pop_front()
		if u >= 1.0:
			Game.add_res(f["res"], f["amount"])
			_pops.append({"p": f["b"], "res": f["res"], "text": "+%d" % f["amount"], "t": 0.0})
			landed.emit(f["res"], f["amount"])
			_fly.remove_at(i)
	for p in _pops:
		p["t"] += dt
	_pops = _pops.filter(func(p): return p["t"] < 1.1)
	if _pace.live(not (_fly.is_empty() and _pops.is_empty())):
		queue_redraw()

static func _ease(u: float) -> float:
	return u * u * (3.0 - 2.0 * u)

func _at(f: Dictionary, u: float) -> Vector2:
	var a: Vector2 = f["a"]
	var m: Vector2 = f["m"]
	var b: Vector2 = f["b"]
	return a.lerp(m, u).lerp(m.lerp(b, u), u)

func _draw() -> void:
	for f in _fly:
		if f["t"] < 0.0:
			continue
		var u := clampf(f["t"] / DUR, 0.0, 1.0)
		var col := EconIcons.color(f["res"])
		var trail: Array = f["trail"]
		for k in trail.size():
			var a := float(k + 1) / trail.size()
			draw_circle(trail[k], 4.0 + 7.0 * a, Color(col, 0.22 * a))
		var p := _at(f, _ease(u))
		var s := 34.0 + 22.0 * sin(u * PI)
		draw_circle(p, s * 0.62, Color(UiColors.EDGE, 0.75))
		draw_arc(p, s * 0.62, 0, TAU, 28, Color(col, 0.9), 3, true)
		UiKit.res_icon(self, f["res"], p, s * 0.8)
	for pp in _pops:
		var k: float = pp["t"] / 1.1
		var a2 := clampf((1.0 - k) * 3.0, 0.0, 1.0)
		var pos: Vector2 = pp["p"] + Vector2(18, 58 + 22.0 * UiKit.ease_out_back(minf(1.0, k * 3.0)))
		var txt: String = pp["text"]
		UiKit.text(self, pos, txt, UiType.TITLE, Color(EconIcons.color(pp["res"]).lightened(0.35), a2), HORIZONTAL_ALIGNMENT_LEFT, -1, true, 6)
		if k < 0.3:
			draw_arc(pp["p"], 20.0 + k * 120.0, 0, TAU, 32, Color(UiColors.TEXT, 1.0 - k / 0.3), 4, true)
