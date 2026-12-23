class_name EconShopCard
extends Control
## One upgrade card: icon, tier pips, description, cost chips (have/need), big BUY button.
## Buying: white flash, scale punch, spark burst from the button and a rubber stamp.
## Tapping BUY while short shakes the card and pulses the missing chips; EconShop writes, in its subtitle
## line, what is missing for which upgrade ("Mandibles I needs 11 more dirt & 6 more clay").

signal purchased(id: String)
signal denied(id: String, missing: Dictionary)

const H := 160.0

var id := ""
var base_pos := Vector2.ZERO
var _time := 0.0
var _buy_t0 := -10.0
var _deny_t0 := -10.0
var _pace := RedrawPace.new()
var _deny_msg := ""
const DENY_T := 2.2
var _down := false
var _press_at := Vector2.ZERO
var _dragged := 0.0
var _body_tap := false
const DRAG_SLOP := 18.0
var _sparks: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _nudge_t := -10.0
var locked := false ## shop is closing: ignore taps (no double-buy / deny toasts during the reveal)
var _pv := {}       ## cached "what this opens" for Mandibles
var _pv_t := -10.0
var _pv_lvl := -1
const JUST_T := 0.9 ## how long the card shows what was just bought before the next tier slides in

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_rng.seed = hash(id) + 5

## Draw the eye to this card for a moment (opened from a lock tooltip).
func nudge() -> void:
	_nudge_t = _time

func buy_rect() -> Rect2:
	return Rect2(size.x - 166, 66, 150, 80)

## Global centre of the BUY button (for scripted taps).
func buy_center_global() -> Vector2:
	return get_global_transform() * buy_rect().get_center()

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if locked or _time - _buy_t0 < 1.0: # just bought: swallow double-taps
			_down = false
			accept_event()
			return
		var inside := buy_rect().grow(10).has_point(e.position)
		if e.pressed:
			_down = inside
			_press_at = e.position
			_dragged = 0.0
			_body_tap = not inside and Rect2(Vector2.ZERO, size).has_point(e.position) and not EconUpgrades.is_maxed(id)
		else:
			# a drag over the cards scrolls the list (EconShop) and is not a tap
			if _dragged < DRAG_SLOP:
				if _down and inside:
					_try_buy()
				elif _body_tap:
					# a tap anywhere else on the card: say what is missing, or point at BUY
					if EconUpgrades.can_buy(id):
						nudge()
					else:
						_try_buy()
			_down = false
			_body_tap = false
		accept_event()
	elif e is InputEventMouseMotion and (e.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		_dragged += absf(e.relative.y) + absf(e.relative.x) * 0.5
		if _dragged >= DRAG_SLOP:
			_down = false
			_body_tap = false
		var shop := get_parent().get_parent()
		if shop != null and shop.has_method("scroll_by"):
			shop.scroll_by(-e.relative.y)
		accept_event()

func _try_buy() -> void:
	if EconUpgrades.is_maxed(id):
		return
	var cost := EconUpgrades.next_cost(id)
	_deny_at = ""
	if EconUpgrades.buy(id):
		_buy_t0 = _time
		for i in 22:
			var ang := _rng.randf_range(0, TAU)
			_sparks.append({"p": buy_rect().get_center(), "v": Vector2(cos(ang), sin(ang)) * _rng.randf_range(160, 480),
				"t0": _time, "life": _rng.randf_range(0.35, 0.7),
				"col": [UiColors.GOLD, Color.WHITE, UiColors.AMBER][i % 3]})
		purchased.emit(id)
	elif not EconUpgrades.is_open(id):
		_deny_t0 = _time
		var why := EconUpgrades.held_why(id)
		_deny_msg = why if why != "" else "Sold once you own %s" % EconUpgrades.tier_name(EconUpgrades.needs_mandibles(id))
	else:
		_deny_t0 = _time
		var miss := EconUpgrades.missing(cost)
		_deny_msg = deny_text(id, miss)
		if EconDraw.text_width(_deny_msg, 21) > size.x - 160.0:
			_deny_msg = deny_text(id, miss, true)
		_deny_at = TopBarTaps.where(miss.keys()[0]) if not miss.is_empty() else ""
		denied.emit(id, miss)

## "Mandibles I needs 11 more dirt & 6 more clay" (compact: "... needs 11 dirt & 6 clay")
static func deny_text(uid: String, missing: Dictionary, compact := false) -> String:
	var parts: Array[String] = []
	for k: String in missing:
		parts.append(("%d %s" if compact else "%d more %s") % [missing[k], str(EconIcons.LABEL.get(k, k)).to_lower()])
	if parts.is_empty():
		return ""
	var txt := parts[0] if parts.size() == 1 else ", ".join(parts.slice(0, parts.size() - 1)) + " & " + parts[-1]
	var nm := EconUpgrades.title(uid)
	if uid != "brood":
		nm += " " + EconDraw.roman(Game.level(uid) + 1)
	return "%s needs %s" % [nm, txt]

## What the last refused tap was missing, while it is news ("" = nothing), and how long ago that was.
func denied_text() -> String:
	return _deny_msg if _time - _deny_t0 < DENY_T else ""

## ... and where the first of it is found.
func denied_where() -> String:
	return _deny_at if denied_text() != "" else ""

var _deny_at := ""

func denied_age() -> float:
	return _time - _deny_t0

func _process(delta: float) -> void:
	_time += delta
	var dt := _time - _deny_t0
	var shake := sin(dt * 55.0) * 10.0 * exp(-dt * 7.0) if dt < 0.6 else 0.0
	position = base_pos + Vector2(shake, 0)
	pivot_offset = size * 0.5
	var bt := _time - _buy_t0
	var punch := 0.07 * exp(-bt * 7.0) * cos(bt * 24.0) if bt < 1.0 else 0.0
	scale = Vector2.ONE * (1.0 + punch)
	for s in _sparks:
		s.v *= 0.93
		s.v.y += 500.0 * delta
		s.p += s.v * delta
	_sparks = _sparks.filter(func(s: Dictionary) -> bool: return _time - s.t0 < s.life)
	if _pace.due(dt < 1.0 or bt < 2.0 or not _sparks.is_empty() or _down):
		queue_redraw()

func _draw() -> void:
	var lvl := Game.level(id)
	var bt := _time - _buy_t0
	# for a moment after buying, the card keeps showing what was just bought (not the next tier)
	var just := bt < JUST_T
	var maxed := EconUpgrades.is_maxed(id) and not just
	var nxt := lvl if (maxed or just) else lvl + 1
	var can := EconUpgrades.can_buy(id) and not just
	var w := size.x
	var r := Rect2(Vector2.ZERO, size)
	var border := Color("4a3626")
	if can:
		border = UiColors.GOLD.lerp(UiColors.SHINE, 0.5 + 0.5 * GameSettings.wave(_time * 5.0))
	EconDraw.panel(self, r, Color("3a2b1e") if can else UiColors.RAISED, 18, border, 3 if can else 2, 8)
	var nt := _time - _nudge_t
	if nt < 1.6:
		var na := (0.5 + 0.5 * GameSettings.wave(nt * 14.0)) * (1.0 - nt / 1.6)
		EconDraw.panel(self, r.grow(4.0), Color(0, 0, 0, 0), 20, Color(UiColors.HONEY, na), 4)
	EconDraw.panel(self, Rect2(14, 14, 132, 132), UiColors.SHEET, 14, Color(1, 1, 1, 0.05), 1)
	var ia := 0.55 if maxed else 1.0
	EconUpgradeIcons.draw(self, id, Vector2(80, 82), 104.0, maxi(nxt, 1), ia)
	# title + tier
	var title := EconUpgrades.title(id)
	if id != "brood":
		title += " " + EconDraw.roman(nxt)
	# after a purchase the next tier's title slides in from the right
	var slide := 0.0
	if bt >= JUST_T and bt < JUST_T + 0.35:
		var kk := (bt - JUST_T) / 0.35
		slide = 60.0 * (1.0 - kk) * (1.0 - kk)
	EconDraw.text(self, Vector2(162 + slide, 30), title, 28, UiColors.TEXT, 4)
	if id == "brood":
		if lvl > 0:
			EconDraw.text(self, Vector2(w - 24 - EconDraw.text_width("x%d" % lvl, 22), 30), "x%d" % lvl, 22, UiColors.MUTED, 3)
	elif EconUpgrades.max_level(id) > 6:   # a long ladder (the deep world's Mandibles): in words
		var of := "%d of %d" % [lvl, EconUpgrades.max_level(id)]
		EconDraw.text(self, Vector2(w - 24 - EconDraw.text_width(of, 22), 30), of, 22, UiColors.MUTED, 3)
	else:
		var shown := EconUpgrades.max_level(id)
		var first := 0
		for i in range(first, first + shown):
			# (no numerals in the pips: the title beside them names the tier in readable text)
			var pc := Vector2(w - 32 - (first + shown - 1 - i) * 28, 30)
			draw_circle(pc, 11, Color(0, 0, 0, 0.6))
			if i < lvl:
				draw_circle(pc, 9, EconLockOverlay.tier_color(i + 1))
			else:
				draw_arc(pc, 8, 0, TAU, 20, Color(1, 1, 1, 0.5), 2.0, true)
	var desc := EconUpgrades.desc(id, nxt)
	var room := (buy_rect().position.x if buy_rect().position.y < 76.0 else w) - 174.0
	EconDraw.text(self, Vector2(162 + slide, 62), desc, EconDraw.fit(desc, 22, room, 17, EconDraw.font()), UiColors.MUTED, 3, Color(0, 0, 0, 0.6), EconDraw.font())
	if not maxed and not just:
		_draw_preview(Vector2(162 + slide, 94), buy_rect().position.x - 12)
	var br := buy_rect()
	if just:
		EconDraw.text(self, Vector2(162, 126), "Owned", 24, UiColors.GOOD, 3)
		EconDraw.panel(self, br, Color(0.2, 0.36, 0.15, 0.85), 16, UiColors.GOOD, 2)
		var cc := br.get_center()
		draw_polyline(PackedVector2Array([cc + Vector2(-18, 0), cc + Vector2(-5, 13), cc + Vector2(20, -13)]), Color("d8ffc0"), 7.0)
	elif maxed:
		EconDraw.text(self, Vector2(162, 126), "Fully upgraded", 22, UiColors.GOOD, 3)
		EconDraw.panel(self, br, Color(0.2, 0.3, 0.15, 0.6), 16, UiColors.GOOD, 2)
		EconDraw.text_c(self, br.get_center(), "Max", 28, UiColors.MINT, 4)
	elif not EconUpgrades.is_open(id):
		# sold once the colony is deep enough: say which Mandibles opens it
		var nm := EconUpgrades.tier_name(EconUpgrades.needs_mandibles(id))
		if EconUpgrades.held_why(id) != "":
			nm = "Dig deeper"
		_draw_costs(EconUpgrades.next_cost(id), Vector2(162, 128), br.position.x - 10)
		EconDraw.panel(self, br, UiColors.RAISED, 16, Color("5a4636"), 2)
		EconDraw.lock(self, br.get_center() + Vector2(0, -16), 22.0, EconLockOverlay.tier_color(EconUpgrades.needs_mandibles(id)))
		EconDraw.text_c(self, br.get_center() + Vector2(0, 16), nm.replace("Mandibles", "Mand."), 20, Color("c8b8a4"), 3)
	else:
		_draw_costs(EconUpgrades.next_cost(id), Vector2(162, 128), br.position.x - 10)
		_draw_buy(br, can)
	# purchase flash + stamp
	if bt < 0.5:
		EconDraw.panel(self, r, Color(UiColors.TEXT, 0.85 * (1.0 - bt / 0.5)), 18)
	if bt < 1.3:
		var st := {"mandibles": "BOUGHT!", "jaws": "STRONGER!", "loads": "BIGGER LOADS!", "brood": "HATCHING!",
			"lanterns": "LIT!", "pumps": "PUMPING!", "nursery": "FASTER!", "armour": "ARMOURED!"}.get(id, "BOUGHT!") as String
		# stamped over the icon box, so the title and description stay readable
		var k := clampf(bt / 0.16, 0.0, 1.0)
		var sc := lerpf(2.2, 1.0, k * k)
		var a := clampf((1.3 - bt) / 0.35, 0.0, 1.0) * k
		var fs := 26 if st.length() <= 9 else 19
		var tw := EconDraw.text_width(st, fs)
		var sw := minf(tw + 20, 150.0)
		draw_set_transform(Vector2(80, 82), -0.2, Vector2(sc, sc))
		EconDraw.panel(self, Rect2(-sw * 0.5, -22, sw, 44), Color(0.12, 0.3, 0.1, 0.92 * a), 10, Color(UiColors.GAIN, a), 3)
		EconDraw.text_c(self, Vector2.ZERO, st, fs, Color(0.85, 1, 0.75, a), 4, Color(0, 0, 0, 0.8 * a))
		draw_set_transform(Vector2.ZERO)
	for s in _sparks:
		var kk: float = 1.0 - (_time - s.t0) / s.life
		var c: Color = s.col
		c.a = kk
		draw_circle(s.p, 2.5 + 4.0 * kk, c)

## One line under the description: what buying this does to the colony. Mandibles name the ground the
## tier opens and what lies there (EconFrontier.preview); the others show the stat change.
func _draw_preview(at: Vector2, max_x: float) -> void:
	var lvl := Game.level(id) + 1
	var gold := UiColors.GOLD
	match id:
		"mandibles":
			var fr: EconFrontier = Economy.instance.frontier if Economy.instance != null else null
			if fr == null:
				return
			if _pv_lvl != lvl or _time - _pv_t > 2.0:
				_pv = fr.preview(lvl)
				_pv_t = _time
				_pv_lvl = lvl
			var col := EconLockOverlay.tier_color(lvl)
			var nm: String = EconRevealCard.layer_names.get(lvl, "")
			if nm == "" and int(_pv.get("cells", 0)) > 0:
				nm = EconRevealCard.layer_name(float(_pv.depth))
			var label := ("Opens " + nm) if nm != "" else "Opens new ground"
			var fs := 21
			var res: Dictionary = _pv.get("res", {})
			var icons: Array[String] = []
			for k: String in EconIcons.ORDER:
				if res.has(k) and not EconRevealCard.SKIP.has(k):
					icons.append(k)
			var room := max_x - at.x - 34.0 - icons.size() * 26.0
			if EconDraw.text_width(label, fs) > room:
				fs = 20
				if EconDraw.text_width(label, fs) > room and nm != "":
					label = nm   # (the open padlock in front says "opens")
			EconDraw.lock(self, at + Vector2(9, 0), 18.0, col, 1.0)
			EconDraw.text(self, at + Vector2(24, 0), label, fs, col.lightened(0.2), 3)
			var x := at.x + 24 + EconDraw.text_width(label, fs) + 10
			for k in icons:
				if x + 22 > max_x:
					break
				draw_circle(Vector2(x + 11, at.y), 12, EconIcons.color(k).darkened(0.55))
				EconIcons.draw(self, k, Vector2(x + 11, at.y), 20.0)
				x += 26
		"jaws":
			# relative to the colony's own base speed (a game may start Game.dig_power elsewhere)
			_stat(at, "Dig speed x%s -> x%s" % [_num(EconUpgrades.jaws_power(lvl - 1)), _num(EconUpgrades.jaws_power(lvl))], gold, max_x)
		"loads":
			_stat(at, "Carry %d -> %d per trip" % [Game.carry_capacity, 1 + lvl], gold, max_x)
		"brood":
			_stat(at, "+%d workers for the colony" % EconUpgrades.BROOD_COUNT, gold, max_x)
		"lanterns":
			_stat(at, "Lamps, vault beacons, dig +25%", EconUpgradeIcons.lantern_col(lvl), max_x)
		"pumps":
			_stat(at, "Drains %s water / s at the front" % _num(EconUpgrades.pump_rate(lvl)), UiColors.WATER, max_x)
		"nursery":
			_stat(at, "Hatch speed x%s -> x%s" % [_num(EconUpgrades.nursery_boost(lvl - 1)), _num(EconUpgrades.nursery_boost(lvl))], gold, max_x)
		"armour":
			_stat(at, "Raiders routed faster" if lvl < 3 else "No more raids on the nest", gold, max_x)

static func _num(v: float) -> String:
	return str(int(v)) if is_equal_approx(v, roundf(v)) else "%.1f" % v

func _stat(at: Vector2, s: String, col: Color, max_x: float) -> void:
	EconDraw.text(self, at, s, EconDraw.fit(s, 21, max_x - at.x), col, 3)

func _draw_costs(cost: Dictionary, at: Vector2, max_x: float) -> void:
	var x := at.x
	var dt := _time - _deny_t0
	# every price is written the same way: have/need, a little smaller when many share the row
	# (size, icon, room after the number, gap between chips)
	var way: Array = []
	for t: Array in [[22, 36.0, 12.0, 8.0], [21, 36.0, 6.0, 6.0], [20, 34.0, 6.0, 5.0], [19, 28.0, 5.0, 4.0], [18, 25.0, 4.0, 3.0], [17, 24.0, 3.0, 3.0], [16, 23.0, 3.0, 2.0]]:
		way = t
		var need_w := -float(t[3])
		for k: String in cost:
			need_w += float(t[1]) + EconDraw.text_width("%d/%d" % [mini(Game.get_res(k), 9999), int(cost[k])], int(t[0])) + float(t[2]) + float(t[3])
		if at.x + need_w <= max_x + 4.0:
			break
	var fs: int = way[0]
	var ir: float = (float(way[1]) - 4.0) * 0.5
	for k: String in cost:
		var need: int = cost[k]
		var have := Game.get_res(k)
		var ok := have >= need
		var s := "%d/%d" % [mini(have, 9999), need]
		var cw: float = float(way[1]) + EconDraw.text_width(s, fs) + float(way[2])
		var chip := Rect2(x, at.y - 21, cw, 42)
		var bg := Color(0.2, 0.32, 0.14, 0.75) if ok else Color(0.35, 0.12, 0.08, 0.6)
		if not ok and dt < 0.8:
			bg = bg.lerp(Color(0.9, 0.2, 0.15, 0.9), (0.5 + 0.5 * GameSettings.wave(dt * 30.0)) * (1.0 - dt / 0.8))
		EconDraw.panel(self, chip, bg, 12, Color(EconIcons.color(k), 0.5), 1)
		var ic := Vector2(x + ir + 2.0, at.y)
		draw_circle(ic, ir, EconIcons.color(k).darkened(0.55))
		EconIcons.draw(self, k, ic, ir * 1.9)
		EconDraw.text(self, Vector2(x + float(way[1]), at.y), s, fs, UiColors.MINT if ok else UiColors.PEACH, 3)
		x += cw + float(way[3])

func _draw_buy(br: Rect2, can: bool) -> void:
	var off := Vector2(0, 4) if _down else Vector2.ZERO
	var r := Rect2(br.position + off, br.size)
	if can:
		EconDraw.panel(self, Rect2(br.position + Vector2(0, 6), br.size), Color("2b5a1c"), 16)
		EconDraw.panel(self, r, Color("5cb83a") if not _down else Color("4a9a2e"), 16, UiColors.MINT, 2)
		EconDraw.panel(self, Rect2(r.position + Vector2(6, 5), Vector2(r.size.x - 12, r.size.y * 0.38)), Color(1, 1, 1, 0.16), 10)
		EconDraw.text_c(self, r.get_center(), "Buy", 32, Color.WHITE, 5, Color(0.1, 0.25, 0.05, 0.9))
	else:
		EconDraw.panel(self, r, Color("3a2e26"), 16, Color("5a4636"), 2)
		EconDraw.text_c(self, r.get_center(), "Need more", EconDraw.fit("Need more", 24, r.size.x - 20.0), UiColors.MUTED, 3)
