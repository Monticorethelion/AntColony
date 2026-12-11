class_name DigUpgradeCard
extends Control
## Big "next Mandibles" button for the dig screen. Shows the real cost (EconUpgrades) as resource chips
## with have/need and a fill bar each, stays greyed + padlocked until the colony has banked enough,
## then lights up gold and pulses. Tapping it buys through EconUpgrades.buy (spends Game.resources);
## tapping while short shakes the card and names what's missing.

signal bought(level: int)

const ID := "mandibles"

var _down := false
var _time := 0.0
var _shake := -10.0
var _ready_t := -10.0
var _was_ready := false
var _bought_t := -10.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP

func center_global() -> Vector2:
	return get_global_rect().get_center()

func affordable() -> bool:
	return EconUpgrades.can_buy(ID)

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			_down = true
		elif _down:
			_down = false
			if Rect2(Vector2.ZERO, size).has_point(e.position):
				_activate()
		accept_event()

func _activate() -> void:
	if EconUpgrades.is_maxed(ID):
		return
	if EconUpgrades.buy(ID):
		_bought_t = _time
		bought.emit(Game.level(ID))
		return
	_shake = _time
	var miss := EconUpgrades.missing(EconUpgrades.next_cost(ID))
	if Economy.instance != null and Economy.instance.toast != null:
		for k: String in miss:
			Economy.instance.toast.show_toast("Haul %d more %s" % [miss[k], EconIcons.LABEL.get(k, k)], k, Color("ff8a70"), 1.6)
			break

func _process(delta: float) -> void:
	_time += delta
	var r := affordable()
	if r and not _was_ready:
		_ready_t = _time
	_was_ready = r
	queue_redraw()

func _draw() -> void:
	var lvl := Game.level(ID)
	var maxed := EconUpgrades.is_maxed(ID)
	var ready := not maxed and affordable()
	# pop / press / shake move the whole control (pivot at its centre) so child art needs no transform
	var st := _time - _shake
	var rt := _time - _ready_t
	var pop := 1.0 + 0.08 * exp(-rt * 5.0) * sin(rt * 20.0) if ready else 1.0
	pivot_offset = size * 0.5
	scale = Vector2.ONE * pop * (0.96 if _down else 1.0)
	var off := sin(st * 60.0) * 10.0 * exp(-st * 7.0) if st < 0.6 else 0.0
	var r := Rect2(Vector2(off, 0), size)
	var bg := Color(0.11, 0.08, 0.06, 0.94)
	var border := Color(0.5, 0.42, 0.34, 0.7)
	if ready:
		var g := 0.5 + 0.5 * sin(_time * 6.0)
		for k in 3:
			EconDraw.panel(self, r.grow(4 + k * 5 + g * 3), Color(1, 0.78, 0.25, 0.10 - k * 0.025), 26 + k * 5)
		bg = Color(0.26, 0.17, 0.05, 0.97)
		border = Color("f2c544").lerp(Color.WHITE, g * 0.4)
	EconDraw.panel(self, r, bg, 22, border, 3, 8)
	var x0 := r.position.x
	var nxt := clampi(lvl + 1, 1, 3)
	EconUpgradeIcons.mandibles(self, Vector2(x0 + 58, size.y * 0.5), 84.0, nxt, 1.0 if (ready or maxed) else 0.45)
	var tx := x0 + 110
	if maxed:
		EconDraw.text(self, Vector2(tx, 44), "MANDIBLES III", 30, Color(1, 0.92, 0.7), 4)
		EconDraw.text(self, Vector2(tx, 86), "Fully upgraded", 22, Color(0.8, 0.75, 0.66), 3)
		return
	EconDraw.text(self, Vector2(tx, 30), "MANDIBLES " + EconDraw.roman(nxt), 28, Color(1, 0.93, 0.72) if ready else Color(0.82, 0.76, 0.68), 4)
	# cost chips: icon, have/need, fill bar. Three costs use a tighter layout.
	var cost := EconUpgrades.next_cost(ID)
	var tight := cost.size() >= 3
	var cx := tx
	for k: String in cost:
		var need: int = cost[k]
		var have := mini(Game.get_res(k), need)
		var ok := have >= need
		var s := "%d/%d" % [have, need]
		var fs := 22
		var isz := 20.0 if tight else 24.0
		var w := isz + 12.0 + EconDraw.text_width(s, fs)
		EconDraw.panel(self, Rect2(cx - 4, 56, w + 8, 46), Color(0.18, 0.28, 0.1, 0.9) if ok else Color(0.05, 0.035, 0.025, 0.85), 10)
		EconIcons.draw(self, k, Vector2(cx + isz * 0.5 + 2, 74), isz, 0.0, 1.0)
		EconDraw.text(self, Vector2(cx + isz + 8, 74), s, fs, Color("a8f07f") if ok else Color(1, 0.88, 0.78), 3)
		var bar := Rect2(cx + 2, 93, w - 6, 5)
		draw_rect(bar, Color(0, 0, 0, 0.6))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * float(have) / need, bar.size.y)), Color("8fe07a") if ok else Color("e0a44a"))
		cx += w + (8 if tight else 14)
	# right: BUY pill or padlock
	var pr := Rect2(r.end.x - 92, 16, 78, size.y - 32)
	if ready:
		var g2 := 0.5 + 0.5 * sin(_time * 6.0)
		EconDraw.panel(self, pr, Color("5cc23e").lerp(Color("8fe86a"), g2 * 0.5), 16, Color(1, 1, 1, 0.5), 2, 4)
		EconDraw.text_c(self, pr.get_center(), "BUY", 26, Color.WHITE, 5, Color(0.1, 0.25, 0.05, 0.9))
	else:
		EconDraw.panel(self, pr, Color(0.2, 0.15, 0.12, 0.8), 16, Color(1, 1, 1, 0.12), 2)
		EconDraw.lock(self, pr.get_center() + Vector2(0, -12), 30.0, Color(0.62, 0.55, 0.48))
		EconDraw.text_c(self, pr.get_center() + Vector2(0, 26), "HAUL", 20, Color(0.75, 0.68, 0.6), 3)
