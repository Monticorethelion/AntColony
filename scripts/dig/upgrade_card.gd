class_name DigUpgradeCard
extends Control
## Big "next Mandibles" button for the dig screen. Shows the real cost (EconUpgrades) as equal-width
## resource chips with have/need and a fill bar each. Every banked load that counts toward it makes its
## chip flash and swell, so the haul visibly fills the card. Greyed + padlocked until affordable,
## then it glows gold with a BUY pill. Tapping buys through EconUpgrades.buy (spends Game.resources) and
## the card flips to "UNLOCKED" for a moment; tapping while short shakes it, flashes the missing chips
## red and says, right above the card, what is still missing.

## Any EconUpgrades id works ("mandibles", "jaws", "loads"); `compact` draws a short one-row card
## (icon, title, chips) for a secondary upgrade axis.

signal bought(level: int)

var id := "mandibles"
var compact := false
## Optional () -> String: why the upgrade can't be bought yet even if it's paid for ("" = it can).
## The dig screen only sells the next Mandibles once the colony is actually up against its wall.
var gate := Callable()
const CHIP_Y := 60.0
const CHIP_H := 50.0

var _down := false
var _time := 0.0
var _shake := -10.0
var _ready_t := -10.0
var _was_ready := false
var _bought_t := -10.0
var _bought_lvl := 0
var _need_msg := ""
var _gain := {}      ## res -> [time, amount] of the last banked load that counted
var _last := {}      ## res -> last seen count

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	for k: String in EconIcons.ORDER:
		_last[k] = Game.get_res(k)
	Game.resources_changed.connect(_on_res)

func center_global() -> Vector2:
	return get_global_rect().get_center()

func affordable() -> bool:
	return EconUpgrades.can_buy(id) and gate_reason() == ""

func gate_reason() -> String:
	return str(gate.call()) if gate.is_valid() else ""

func _on_res(res: String, amount: int) -> void:
	var before: int = _last.get(res, 0)
	_last[res] = amount
	if amount > before and EconUpgrades.next_cost(id).has(res) and not EconUpgrades.is_maxed(id):
		var g: Array = _gain.get(res, [-10.0, 0])
		var add := amount - before
		_gain[res] = [_time, (g[1] + add) if _time - float(g[0]) < 0.8 else add]

## True while the "what's missing" bubble is up (it sits right above the card).
func showing_need() -> bool:
	return _need_msg != "" and _time - _shake < 1.8

## Cut the "UNLOCKED" flourish short (a bigger moment is taking the screen).
func settle() -> void:
	_bought_t = minf(_bought_t, _time - 1.25)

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
	if EconUpgrades.is_maxed(id):
		_shake = _time
		_need_msg = "Fully upgraded"
		return
	var why := gate_reason()
	if why != "":
		_shake = _time
		_need_msg = why
		return
	if EconUpgrades.buy(id):
		_bought_t = _time
		_bought_lvl = Game.level(id)
		_need_msg = ""
		bought.emit(_bought_lvl)
		return
	_shake = _time
	var miss := EconUpgrades.missing(EconUpgrades.next_cost(id))
	var parts: Array[String] = []
	for k: String in miss:
		parts.append("%d %s" % [miss[k], EconIcons.LABEL.get(k, k)])
	_need_msg = "Haul " + " + ".join(parts) + " more"

func _process(delta: float) -> void:
	_time += delta
	var r := affordable()
	if r and not _was_ready:
		_ready_t = _time
	_was_ready = r
	queue_redraw()

func _draw() -> void:
	var lvl := Game.level(id)
	var maxed := EconUpgrades.is_maxed(id)
	var ready := not maxed and affordable()
	# pop / press / shake move the whole control (pivot at its centre) so child art needs no transform
	var st := _time - _shake
	var rt := _time - _ready_t
	var bt := _time - _bought_t
	var pop := 1.0 + 0.08 * exp(-rt * 5.0) * sin(rt * 20.0) if ready else 1.0
	pop += 0.1 * exp(-bt * 6.0) if bt < 1.0 else 0.0
	pivot_offset = size * 0.5
	scale = Vector2.ONE * pop * (0.96 if _down else 1.0)
	var off := sin(st * 60.0) * 12.0 * exp(-st * 7.0) if st < 0.6 else 0.0
	var r := Rect2(Vector2(off, 0), size)
	# "what's missing" bubble right above the card after a tap that couldn't buy
	if st < 1.8 and _need_msg != "":
		var a := clampf((1.8 - st) / 0.4, 0.0, 1.0) * minf(st * 10.0, 1.0)
		var tw := EconDraw.text_width(_need_msg, UiType.LEAD)
		var br := Rect2(clampf(size.x * 0.5 - tw * 0.5 - 18, 0.0, 700.0 - tw - 36), -64 - 6.0 * (1.0 - minf(st * 8.0, 1.0)), tw + 36, 48)
		EconDraw.panel(self, br, Color(UiColors.NO_BG, 0.95 * a), UiShape.CHIP, Color(UiColors.ALARM, a), 3, 6)
		EconDraw.text(self, Vector2(br.position.x + 18, br.get_center().y), _need_msg, UiType.LEAD, Color(UiColors.TEXT, a), 4, Color(0, 0, 0, a))
	var bg := Color(UiColors.SHEET, 0.94)
	var border := Color(UiColors.BRASS, 0.7)
	if ready:
		var g := 0.5 + 0.5 * GameSettings.wave(_time * 6.0)
		for k in 3:
			EconDraw.panel(self, r.grow(4 + k * 5 + g * 3), Color(UiColors.GOLD, 0.10 - k * 0.025), 26 + k * 5)
		bg = Color(UiColors.BUTTON, 0.97)
		border = UiColors.GOLD.lerp(Color.WHITE, g * 0.4)
	EconDraw.panel(self, r, bg, UiShape.SHEET, border, 3, 8)
	var x0 := r.position.x
	# just bought: the card flips to "UNLOCKED" and names what opened, then fades back to the next level
	if bt < 1.25:
		_unlocked(r, bt)
		return
	var top := EconUpgrades.max_level(id)
	var nxt := clampi(lvl + 1, 1, top)
	var title := EconUpgrades.title(id).to_upper()
	var icon_sz := 46.0 if compact else 76.0
	EconUpgradeIcons.draw(self, id, Vector2(x0 + (34 if compact else 50), size.y * 0.5), icon_sz, nxt, 1.0 if (ready or maxed) else 0.5)
	var tx := x0 + (66 if compact else 96)
	if maxed:
		EconDraw.text(self, Vector2(tx, 26 if compact else 44), "%s %s" % [title, EconDraw.roman(top)], UiType.BODY if compact else UiType.HEAD, UiColors.SHINE, 4)
		EconDraw.text(self, Vector2(tx, 56 if compact else 86), "Fully upgraded", UiType.BODY, UiColors.MUTED, 3)
		return
	var ty := 20 if compact else 30
	EconDraw.text(self, Vector2(tx, ty), "%s %s" % [title, EconDraw.roman(nxt)], UiType.BODY if compact else UiType.LABEL, UiColors.SHINE if ready else UiColors.MUTED, 4)
	# status pill, top right: BUY when affordable, else a padlock
	var pr := Rect2(r.end.x - (78 if compact else 104), 6 if compact else 10, 70 if compact else 92, 30 if compact else 40)
	if ready:
		var g2 := 0.5 + 0.5 * GameSettings.wave(_time * 6.0)
		EconDraw.panel(self, pr, UiColors.BUY.lerp(UiColors.GOOD, g2 * 0.5), UiShape.CHIP, Color(1, 1, 1, 0.6), 2, 4)
		EconDraw.text_c(self, pr.get_center(), "BUY", UiType.BODY if compact else UiType.LABEL, Color.WHITE, 5, Color(UiColors.BUY_EDGE, 0.9))
	else:
		EconDraw.lock(self, Vector2(pr.end.x - 22, pr.get_center().y), 22.0 if compact else 26.0, UiColors.ASH)
	# paid for, but the colony hasn't reached the wall it opens yet: say where to dig instead
	var why := gate_reason()
	if why != "" and EconUpgrades.can_buy(id) and not compact:
		EconDraw.text(self, Vector2(tx, CHIP_Y + 18), "Paid! " + why, UiType.BODY, UiColors.HONEY, 3)
		return
	# cost chips: equal widths across the card, icon + have/need + fill bar
	var cost := EconUpgrades.next_cost(id)
	var keys := cost.keys()
	var gap := 8.0
	var span := r.end.x - 12.0 - tx
	var cw := (span - gap * (keys.size() - 1)) / maxf(keys.size(), 1)
	var flash := st < 0.9
	for i in keys.size():
		var k: String = keys[i]
		var need: int = cost[k]
		var have := mini(Game.get_res(k), need)
		var ok := have >= need
		var cr := Rect2(tx + i * (cw + gap), 36.0 if compact else CHIP_Y, cw, size.y - 42.0 if compact else CHIP_H)
		var g: Array = _gain.get(k, [-10.0, 0])
		var gt := _time - float(g[0])
		var pulse := exp(-gt * 5.0) if gt < 1.5 else 0.0
		var bgc := Color(UiColors.YES_BG, 0.92) if ok else Color(UiColors.EDGE, 0.88)
		if flash and not ok:
			bgc = bgc.lerp(Color(UiColors.HOT, 0.95), 0.5 + 0.5 * GameSettings.wave(st * 25.0))
		bgc = bgc.lerp(Color(UiColors.BRASS, 0.95), pulse * 0.7)
		EconDraw.panel(self, cr.grow(pulse * 3.0), bgc, UiShape.CHIP, Color(UiColors.HONEY, pulse), 2)
		var isz := 24.0 * (1.0 + 0.3 * pulse)
		EconIcons.draw(self, k, Vector2(cr.position.x + 18, cr.position.y + cr.size.y * 0.42), isz, 0.0, 1.0)
		var s := "%d/%d" % [have, need]
		var fs := UiType.BODY if EconDraw.text_width(s, UiType.BODY) < cw - 42 else 19
		var tc := UiColors.GAIN if ok else UiColors.TEXT
		EconDraw.text(self, Vector2(cr.position.x + 34, cr.position.y + cr.size.y * 0.42), s, fs, tc.lerp(Color(1, 1, 0.7), pulse), 3)
		var bar := Rect2(cr.position.x + 6, cr.end.y - 10, cw - 12, 5)
		draw_rect(bar, Color(0, 0, 0, 0.6))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * float(have) / need, bar.size.y)), UiColors.GOOD if ok else UiColors.TRIM)

func _unlocked(r: Rect2, bt: float) -> void:
	var a := clampf((1.25 - bt) / 0.25, 0.0, 1.0)
	var x0 := r.position.x
	EconDraw.panel(self, r, Color(UiColors.BUTTON, 0.97), UiShape.SHEET, Color(UiColors.HONEY, a), 4)
	var isz := 48.0 if compact else 80.0
	EconUpgradeIcons.draw(self, id, Vector2(x0 + (34 if compact else 52), size.y * 0.5), isz * (1.0 + 0.2 * exp(-bt * 6.0)), _bought_lvl, a)
	var tx := x0 + (66 if compact else 100)
	var head := "%s %s %s" % [EconUpgrades.title(id).to_upper(), EconDraw.roman(_bought_lvl), "!" if compact else "UNLOCKED"]
	EconDraw.text(self, Vector2(tx, 24 if compact else 40), head, UiType.BODY if compact else UiType.LEAD, Color(UiColors.SHINE, a), 5, Color(0, 0, 0, a))
	EconDraw.text(self, Vector2(tx, 56 if compact else 88), EconUpgrades.desc(id, _bought_lvl), UiType.BODY, Color(UiColors.TEXT, a), 4, Color(0, 0, 0, a))
