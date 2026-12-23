class_name ShieldPostUI
extends Control
## Screen-space side of ShieldPosts: a "Tap to post" chip over each Shield Head soldier, the placing
## banner (what to do + Cancel / Stand down), a status chip on every plug ("holding 2 raiders"), the
## ghost door's "raiders come in here" label, and big impact words (BLOCKED!) at the door.
## Draws only; ShieldPosts owns the input and asks hit_button() what a tap landed on.

var posts: ShieldPosts
var banner_gap := 300.0             ## banner sits this far above the bottom (over the coach line, clear of the bar)
var banner_top := -1.0              ## >= 0: put the banner this far from the top instead
var _show := 0.0
var _t := 0.0
var _bad := ""
var _bad_t := -10.0
var _marks: Array[Dictionary] = []   ## tap rings {p, t, ok}
var _words: Array[Dictionary] = []   ## {s, p (world), t}

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func placing_changed() -> void:
	_bad = ""

func tap_ok(sp: Vector2) -> void:
	_marks.append({"p": sp, "t": 0.0, "ok": true})

func tap_bad(sp: Vector2, why: String) -> void:
	_marks.append({"p": sp, "t": 0.0, "ok": false})
	_bad = why
	_bad_t = _t

func word(s: String, world_p: Vector2) -> void:
	_words.append({"s": s, "p": world_p, "t": 0.0})
	if _words.size() > 4:
		_words.remove_at(0)

func banner_rect() -> Rect2:
	var y := banner_top if banner_top >= 0.0 else size.y - banner_gap - 176
	return Rect2(16, y, size.x - 32, 176)

func _buttons() -> Dictionary:
	var out := {}
	if posts == null or posts.placing == null or _show < 0.5:
		return out
	var r := banner_rect()
	var bw := 196.0
	var bh := 70.0
	var y := r.end.y - bh - 14
	out["cancel"] = Rect2(r.end.x - bw - 14, y, bw, bh)
	if posts.is_posted(posts.placing):
		out["stand_down"] = Rect2(r.end.x - bw * 2 - 28, y, bw, bh)
	return out

## "cancel" / "stand_down" / "" for a screen point.
func hit_button(sp: Vector2) -> String:
	var b := _buttons()
	for k in b:
		if (b[k] as Rect2).grow(6).has_point(sp):
			return k
	return ""

func _process(dt: float) -> void:
	_t += dt
	var want := 1.0 if posts != null and posts.placing != null else 0.0
	_show = move_toward(_show, want, dt * 6.0)
	for m in _marks:
		m.t += dt
	_marks = _marks.filter(func(m): return m.t < 0.6)
	for w in _words:
		w.t += dt
	_words = _words.filter(func(w): return w.t < 0.9)
	queue_redraw()

func _draw() -> void:
	if posts == null:
		return
	var acc: Color = Castes.info("soldier")["accent"]
	var free_screen := posts._input_ok()
	# "tap to post" chips over shield soldiers that are not posted yet
	if posts.placing == null and free_screen:
		for a in posts.soldiers():
			if posts.is_posted(a):
				continue
			var sp := posts.screen_of(a.position) + Vector2(0, -46)
			if not get_viewport_rect().grow(-20).has_point(sp):
				continue
			var label := "" if posts.ever_posted else "Tap: plug a tunnel"
			_chip(sp, label, acc, 1.0 + 0.06 * GameSettings.wave(_t * 5.0), true)
	# status chips on the plugs (on the inner side, so they never cover the beetles outside)
	for p in posts.posts:
		var mid: Vector2 = (p.a + p.b) * 0.5
		var sp := posts.screen_of(mid - (p.out as Vector2) * 26.0)
		var n := posts.held_count(p)
		var txt := "PLUG: on its way"
		if p.state == "set":
			txt = ("PLUG: holding %d raider%s" % [n, "" if n == 1 else "s"]) if n > 0 else "PLUG: on guard"
			if n == 0 and p.routs > 0:
				txt = "PLUG: %d routed" % p.routs
		var hot := n > 0
		_chip(sp + Vector2(0, 24 if (p.out as Vector2).y < 0.0 else -24), txt, UiColors.HONEY if hot else acc, 1.0 + (0.05 * GameSettings.wave(_t * 9.0) if hot else 0.0), false, hot)
	# placing: label the suggested door and show the banner
	if posts.placing != null:
		var sg := posts.suggested_cut()
		var taken := false
		for p in posts.posts:
			if sg.has("cells") and p.cells == sg.cells:
				taken = true
		if sg.has("cells") and not taken:
			var mid2: Vector2 = (sg.a + sg.b) * 0.5
			var sp2 := posts.screen_of(mid2 + (sg.out as Vector2) * 22.0)
			_chip(sp2 + Vector2(0, -18 if (sg.out as Vector2).y < 0.0 else 18), "Raiders come in here", UiColors.HONEY, 1.0 + 0.04 * GameSettings.wave(_t * 6.0), false)
	if _show > 0.01:
		_draw_banner(acc)
	for m in _marks:
		var k: float = m.t / 0.6
		var col := UiColors.GOOD if m.ok else UiColors.BAD
		draw_arc(m.p, 14.0 + k * 30.0, 0, TAU, 32, Color(col, 1.0 - k), 4.0 * (1.0 - k) + 1.0, true)
		if not m.ok:
			var s := 12.0
			draw_line(m.p + Vector2(-s, -s), m.p + Vector2(s, s), Color(col, 1.0 - k), 5.0, true)
			draw_line(m.p + Vector2(-s, s), m.p + Vector2(s, -s), Color(col, 1.0 - k), 5.0, true)
	for w in _words:
		var k2: float = w.t / 0.9
		var a := clampf((1.0 - k2) * 3.0, 0.0, 1.0)
		var sc := 1.0 + 0.5 * maxf(0.0, 1.0 - k2 * 6.0)
		var sp3 := posts.screen_of(w.p) + Vector2(0, -k2 * 46.0)
		var tw := UiKit.text_width(w.s, UiType.TITLE, true)
		sp3.x = clampf(sp3.x, tw * 0.5 * sc + 10.0, size.x - tw * 0.5 * sc - 10.0)
		draw_set_transform(sp3, -0.08, Vector2(sc, sc))
		UiKit.text(self, Vector2(-tw * 0.5, 0), w.s, UiType.TITLE, Color(UiColors.SHINE, a), HORIZONTAL_ALIGNMENT_LEFT, -1, true, 8)
		draw_set_transform(Vector2.ZERO)

func _chip(c: Vector2, label: String, col: Color, sc: float, tap_hint: bool, hot := false) -> void:
	var h := 46.0
	var tw := UiKit.text_width(label, UiType.BODY, true) if label != "" else 0.0
	var w := h + (tw + 18.0 if label != "" else 0.0)
	c.x = clampf(c.x, w * 0.5 + 8.0, size.x - w * 0.5 - 8.0)
	# never under the top bars or the bottom tool bar
	c.y = clampf(c.y, posts.top_px + 30.0, size.y - posts.bottom_px - 30.0)
	draw_set_transform(c, 0.0, Vector2(sc, sc))
	var r := Rect2(Vector2(-w * 0.5, -h * 0.5), Vector2(w, h))
	UiKit.panel(self, r, Color(UiColors.SHEET, 0.92), h * 0.5, col, 3 if not hot else 4, 4)
	var ic := Vector2(r.position.x + h * 0.5, 0)
	draw_circle(ic, h * 0.36, Color(col, 0.25))
	EvoGlyphs.draw(self, "shield", ic, h * 0.62, col.lightened(0.2))
	if label != "":
		UiKit.text(self, Vector2(r.position.x + h + 2, 8), label, UiType.BODY, UiColors.TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	if tap_hint:
		# a little pointer under the chip toward the soldier
		draw_colored_polygon(PackedVector2Array([Vector2(-8, h * 0.5 - 1), Vector2(8, h * 0.5 - 1), Vector2(0, h * 0.5 + 10)]), col)
	draw_set_transform(Vector2.ZERO)

func _draw_banner(acc: Color) -> void:
	var e := UiKit.ease_out_back(_show)
	var r := banner_rect()
	r.position.y -= (1.0 - e) * 40.0
	modulate.a = 1.0
	var a := clampf(_show * 1.5, 0.0, 1.0)
	UiKit.panel(self, r, Color(UiColors.SHEET, 0.95 * a), UiShape.SHEET, Color(acc, a), 3, 10)
	var ic := r.position + Vector2(58, 58)
	draw_circle(ic, 38, Color(acc, 0.22 * a))
	EvoGlyphs.draw(self, "shield", ic, 54, Color(acc.lightened(0.2), a))
	var moving := posts.placing != null and posts.is_posted(posts.placing)
	UiKit.text(self, r.position + Vector2(112, 48), "MOVE THE PLUG" if moving else "PLUG A TUNNEL", UiType.HEAD, Color(UiColors.TEXT, a), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	var bad := _bad != "" and _t - _bad_t < 2.4
	var sub := _bad if bad else "Tap a narrow tunnel to block it"
	UiKit.text(self, r.position + Vector2(112, 84), sub, UiType.BODY, Color(UiColors.BAD, a) if bad else Color(acc.lightened(0.35), a), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 126)
	if not bad and not moving:
		UiKit.text(self, r.position + Vector2(24, r.size.y - 36), "Raiders pile up outside it", UiType.BODY, Color(UiColors.TEXT, 0.75 * a), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 260)
	var b := _buttons()
	for k in b:
		var br: Rect2 = b[k]
		br.position.y -= (1.0 - e) * 40.0
		var col := UiColors.ASH if k == "cancel" else acc
		UiKit.panel(self, br, Color(UiColors.RAISED, a), UiShape.CARD, Color(col, a), 3)
		UiKit.text(self, Vector2(br.position.x, br.position.y + br.size.y * 0.5 + 9), "Cancel" if k == "cancel" else "Stand down", UiType.LEAD, Color(UiColors.TEXT, a), HORIZONTAL_ALIGNMENT_CENTER, br.size.x, true)
