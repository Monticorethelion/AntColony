class_name EvolutionTree
extends Control
## Full-screen evolution tree. The worker branches into four castes. Below them, the focused caste's
## trait path: one tier II trait, then a fork of two tier III traits that exclude each other (choose a
## path; the other closes for good). Every node shows one consistent state everywhere (node ring,
## detail tag, button): EVOLVED / READY / NEEDS RESOURCES / LOCKED / PATH CLOSED. Tapping a node opens its details
## (portrait, stat bars with the gain previewed, cost with shortfalls in red); the button spends the
## resources and plays the unlock (energy runs down the branch, the node bursts into colour).

signal closed
signal caste_unlocked(id: String)

const CASTE_R := 50.0
const TRAIT_R := 44.0
const ROW_Y := [266.0, 396.0, 540.0, 676.0]
const FORK_X := 132.0            ## tier III nodes sit this far left / right of the centre
const PANEL := Rect2(16, 772, 688, 496)
const DESIGN := Vector2(720, 1280)   ## the layout below is drawn for this size: _fit places it on the real screen
const SPREAD := [0.12, 0.4, 0.7, 0.9]   ## share of a tall screen's spare height above each row of nodes
const STATE_TAG := {"unlocked": "EVOLVED", "ready": "READY TO EVOLVE", "short": "NEEDS RESOURCES", "locked": "LOCKED", "excluded": "PATH CLOSED"}
const STATE_COL := {"unlocked": UiColors.GOOD, "ready": UiColors.GOLD, "short": UiColors.BAD, "locked": UiColors.ASH, "excluded": UiColors.DIM}

var selected := "soldier"
var last_unlocked := ""     ## most recent unlock since the tree was opened (for a toast on close)
var close_button: TouchButton
var evolve_button: TouchButton
var _back: Control
var _pace := RedrawPace.new()
var res_bar: ResBar
var top := 0.0            ## screen height kept clear at the top (the phone's camera cutout)
var _pos := {}            ## node id -> Vector2
var _rows: Array[float] = [0.0, 0.0, 0.0, 0.0]   ## screen y of each row of nodes
var _py := 0.0            ## how far the details panel sits below its place in DESIGN
var _open := 0.0
var _opening := false
var _t := 0.0
var _sel_t := 1.0
var _unlock_id := ""
var _unlock_t := 99.0
var _parts: Array[Dictionary] = []
var _down_pos := Vector2.ZERO
var _deny_t := 99.0
var _focus_caste := "soldier"    ## caste whose trait path is shown under the caste row
var _branch_t := 1.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_head = Control.new()
	_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_head.draw.connect(_draw_head)
	add_child(_head)
	res_bar = ResBar.new()
	res_bar.ids = ["clay", "fiber", "sugar", "iron", "amber", "fungus"]   # in the order of the top bar
	res_bar.size = Vector2(DESIGN.x, 76)
	add_child(res_bar)
	close_button = TouchButton.new()
	close_button.icon = "close"
	close_button.size = Vector2(84, 84)
	close_button.pressed.connect(close)
	add_child(close_button)
	_back = Control.new()
	_back.show_behind_parent = true
	_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_back.draw.connect(_draw_back)
	add_child(_back)
	evolve_button = TouchButton.new()
	evolve_button.size = Vector2(640, 92)
	evolve_button.fill = UiColors.BUY
	evolve_button.icon = "evolve"
	evolve_button.pressed.connect(_on_evolve)
	add_child(evolve_button)
	_fit()
	get_viewport().size_changed.connect(_fit)

const WIDE := Vector2(1440, 800)  ## on a wide screen the details stand beside the nodes, not under them
const HEAD_H := 216.0             ## title and resources: they stay put while the page scrolls
var _dx := 0.0            ## how far the details panel sits right of its place in DESIGN
var _head: Control        ## title strip and the ground under the Evolve button
var _scroll := 0.0        ## a short window shows part of the page; drag it, or pick a node to see its details
var _scroll_to := 0.0
var _scroll_max := 0.0
var _dragged := 0.0

## Place the layout on the real screen. Wide: nodes left, details right. Tall: the rows of nodes spread
## out and the details stand on the bottom edge, near the thumb. Short: full size, and the page scrolls.
func _fit() -> void:
	var vs := get_viewport_rect().size
	var wide := vs.x >= 1080.0 and vs.x > vs.y * 1.2
	if wide:
		scale = Vector2.ONE * minf(minf(vs.x / WIDE.x, vs.y / (WIDE.y + top)), 1.0)
	else:
		scale = Vector2.ONE * minf(clampf(vs.y / DESIGN.y, 0.94, 1.0), vs.x / DESIGN.x)
	var w := WIDE.x if wide else DESIGN.x
	position = Vector2((vs.x - w * scale.x) * 0.5, 0)
	vs /= scale
	size = Vector2(w, vs.y)
	_scroll_max = 0.0 if wide else maxf(DESIGN.y - vs.y, 0.0)
	_scroll_to = clampf(_scroll_to, 0.0, _scroll_max)
	_scroll = clampf(_scroll, 0.0, _scroll_max)
	res_bar.position = Vector2((w - DESIGN.x) * 0.5, 132 + top)
	close_button.position = Vector2(w - 104.0, 26 + top)
	_head.size = size
	_place()

func _place() -> void:
	_back.queue_redraw()
	_head.queue_redraw()
	var wide := size.x > DESIGN.x
	var spare := maxf(size.y - (WIDE.y if wide else DESIGN.y), 0.0)
	var room := minf(spare, 360.0) if wide else spare
	_dx = DESIGN.x if wide else 0.0
	_py = HEAD_H + 24.0 + top - PANEL.position.y + room * 0.4 if wide else spare - _scroll
	room -= top          # (negative: a cutout on a short screen squeezes the rows a little)
	for i in 4:
		_rows[i] = ROW_Y[i] + top + room * SPREAD[i] - _scroll
	_pos["worker"] = Vector2(360, _rows[0])
	var castes := Castes.children_of("worker")
	for i in castes.size():
		_pos[castes[i]] = Vector2(90.0 + i * 180.0, _rows[1])
		for t in Castes.traits_of(castes[i]):
			var tier: int = Castes.TRAITS[t]["tier"]
			_pos[t] = Vector2(360.0 + FORK_X * float(Castes.TRAITS[t].get("side", 0)), _rows[tier])
	evolve_button.position = Vector2(40 + _dx, 1160 + _py if _scroll_max <= 0.0 else size.y - 120.0)

## The title, and on a page that scrolls the ground the title and the Evolve button stand on.
func _draw_head() -> void:
	if _scroll_max > 0.0:
		_head.draw_rect(Rect2(0, 0, size.x, HEAD_H + top), UiColors.EDGE)
		_head.draw_line(Vector2(0, HEAD_H + top), Vector2(size.x, HEAD_H + top), Color(UiColors.TRIM, 0.4), 2)
		if _scroll < _scroll_max - 4.0:
			var y := size.y - 132.0
			_head.draw_rect(Rect2(0, y, size.x, 140.0), UiColors.EDGE)
			_head.draw_line(Vector2(0, y), Vector2(size.x, y), Color(UiColors.TRIM, 0.4), 2)
			_head.draw_colored_polygon(PackedVector2Array([Vector2(size.x - 74, y - 24), Vector2(size.x - 38, y - 24), Vector2(size.x - 56, y - 8)]), UiColors.HONEY)
	# the unlock banner takes over the title strip while it shows
	var ta := 1.0
	if _unlock_id != "" and _unlock_t < 2.2:
		ta = 1.0 - clampf((_unlock_t - 0.4) * 8.0, 0.0, 1.0) * clampf((2.2 - _unlock_t) * 4.0, 0.0, 1.0)
	UiKit.text(_head, Vector2(40, 74 + top), "Evolve", UiType.TITLE, Color(UiColors.TEXT, ta), HORIZONTAL_ALIGNMENT_LEFT, -1, true, 6)
	var sub := EconDraw.fit_list(_subtitle(), UiType.BODY, close_button.position.x - 54.0, EconDraw.font())
	UiKit.text(_head, Vector2(42, 112 + top), sub, EconDraw.fit(sub, UiType.BODY, close_button.position.x - 54.0, EconDraw.least(), EconDraw.font()), Color(UiColors.MUTED, ta))
	if _unlock_t < 2.2 and _unlock_id != "":
		var a := clampf((_unlock_t - 0.45) * 4.0, 0.0, 1.0) * clampf((2.2 - _unlock_t) * 2.0, 0.0, 1.0)
		var s := 1.0 + 0.12 * maxf(0.0, 1.0 - (_unlock_t - 0.45) * 3.0)
		var acc: Color = Castes.info(Castes.caste_of(_unlock_id))["accent"]
		var msg := ("%s GAINED!" if Castes.is_trait(_unlock_id) else "%s EVOLVED!") % Castes.display_name(_unlock_id).to_upper()
		# over the title strip (never over the tree rows or the detail panel), solid as soon as it shows
		a = 1.0 if a > 0.15 else a / 0.15
		_head.draw_set_transform(Vector2(size.x * 0.5 - 30.0, 80 + top), 0.0, Vector2(s, s))
		var mw := UiKit.text_width(msg, UiType.HEAD, true) + 56
		UiKit.panel(_head, Rect2(-mw * 0.5, -30, mw, 58), Color(UiColors.SHEET, a), UiShape.PILL, Color(acc, a), 3, 10)
		UiKit.text(_head, Vector2(-340, 10), msg, UiType.HEAD, Color(acc.lightened(0.3), a), HORIZONTAL_ALIGNMENT_CENTER, 680, true, 8)
		_head.draw_set_transform(Vector2.ZERO)

## The whole screen, in this control's own coordinates.
func _full() -> Rect2:
	return Rect2(-position / scale, get_viewport_rect().size / scale)

## The sheet owns every tap on the screen, also beside its column on a wide one.
func _has_point(_p: Vector2) -> bool:
	return true

func open(focus := "") -> void:
	_scroll = 0.0
	_scroll_to = 0.0
	_fit()
	visible = true
	_opening = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	close_button.mouse_filter = Control.MOUSE_FILTER_STOP
	evolve_button.mouse_filter = Control.MOUSE_FILTER_STOP
	if focus != "":
		selected = focus
		_set_branch(Castes.caste_of(focus))
	last_unlocked = ""
	_refresh_button()

func close() -> void:
	_opening = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # let taps through while fading out
	close_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	evolve_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	closed.emit()

## Close with no fade (another full sheet is about to cover the screen).
func hide_now() -> void:
	if _opening:
		close()
	_open = 0.0
	visible = false

## True while the tree is open or opening (false as soon as it starts closing).
func is_shown() -> bool:
	return _opening

func node_center(id: String) -> Vector2:
	return get_global_transform() * (_pos[id] as Vector2)

func _radius(id: String) -> float:
	return TRAIT_R if Castes.is_trait(id) else CASTE_R

## Nodes on screen now: worker, the four castes, and the focused caste's trait path.
func _visible_ids() -> Array[String]:
	var out: Array[String] = ["worker"]
	out.append_array(Castes.children_of("worker"))
	out.append_array(Castes.traits_of(_focus_caste))
	return out

## Generous hit test: the nearest visible node to the finger, within its radius plus a margin.
func _hit(p: Vector2) -> String:
	var best := ""
	var bd := INF
	if _scroll_max > 0.0 and p.y < HEAD_H + top:
		return ""
	for id in _visible_ids():
		var d := p.distance_to(_pos[id])
		if d < _radius(id) + 40.0 and d < bd:
			bd = d
			best = id
	return best

func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			_down_pos = e.position
			_dragged = 0.0
		else:
			var res := res_bar.at(e.position - res_bar.position)
			if res != "" and res == res_bar.at(_down_pos - res_bar.position):
				_res_said = res
				_res_t = 4.0
				_head.queue_redraw()
			var id := _hit(e.position)
			if id != "" and _dragged < 14.0 and _hit(_down_pos) == id:
				_select(id)
				_scroll_to = _scroll_max   # its details
		accept_event()
	elif e is InputEventMouseMotion and (e.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0 and _scroll_max > 0.0:
		_dragged += absf(e.relative.y)
		_scroll_to = clampf(_scroll - e.relative.y, 0.0, _scroll_max)
		_scroll = _scroll_to
		_place()
		queue_redraw()
		accept_event()

func _select(id: String) -> void:
	if id != selected:
		selected = id
		_sel_t = 0.0
	if id != "worker":
		_set_branch(Castes.caste_of(id))
	_refresh_button()

func _set_branch(caste: String) -> void:
	if caste == "worker" or caste == _focus_caste:
		return
	_focus_caste = caste
	_branch_t = 0.0

func _refresh_button() -> void:
	var st := Castes.ui_state(selected)
	var nm := Castes.display_name(selected)
	var is_tr := Castes.is_trait(selected)
	evolve_button.icon = "evolve"
	evolve_button.badge = ""
	match st:
		"unlocked":
			evolve_button.text = ("%s active" % nm) if is_tr else ("%s evolved" % nm if selected != "worker" else "Workers hatch from every egg")
			evolve_button.enabled = false
			evolve_button.icon = ""
		"locked":
			evolve_button.text = "Unlock %s first" % Castes.display_name(Castes.parent_of(selected))
			evolve_button.enabled = false
		"excluded":
			evolve_button.text = "Path closed: you chose %s" % Castes.display_name(Castes.rival_of(selected))
			evolve_button.enabled = false
			evolve_button.icon = ""
		"short":
			var miss := Castes.shortfall(Castes.cost(selected))
			var parts: Array[String] = []
			for k in miss:
				parts.append("%d %s" % [miss[k], ResIcons.label(k).to_lower()])
			evolve_button.text = "Need %s more" % ", ".join(parts)
			evolve_button.enabled = false
		_:
			evolve_button.text = ("Gain %s" % nm) if is_tr else ("Evolve %s" % nm)
			if _sure_id == selected and _sure_t > 0.0:
				evolve_button.text = "Give up %s? Tap again" % Castes.display_name(Castes.rival_of(selected))
			evolve_button.enabled = true

var _sure_id := ""       ## a trait that closes the other path was tapped once
var _sure_t := 0.0

func _on_evolve() -> void:
	# one of two traits, for good: the first tap says what it closes, the second takes it
	if Castes.rival_of(selected) != "" and Castes.ui_state(selected) == "ready" and not (_sure_id == selected and _sure_t > 0.0):
		_sure_id = selected
		_sure_t = 5.0
		_refresh_button()
		return
	_sure_id = ""
	if Castes.try_unlock(selected):
		_unlock_id = selected
		last_unlocked = selected
		_unlock_t = 0.0
		caste_unlocked.emit(selected)
	_refresh_button()

func _process(dt: float) -> void:
	_t += dt
	_pin_t -= dt
	if _res_t > 0.0:
		_res_t -= dt
		if _res_t <= 0.0:
			_head.queue_redraw()
	if _pin_t <= 0.0:
		_pin_t = 0.5
		_pin_next_costs()
	_deny_t += dt
	_sure_t = maxf(_sure_t - dt, 0.0)
	_sel_t = minf(1.0, _sel_t + dt * 4.0)
	if absf(_scroll - _scroll_to) > 0.5:
		_scroll = lerpf(_scroll, _scroll_to, GameSettings.slide(minf(dt * 10.0, 1.0)))
		_place()
	_branch_t = minf(1.0, _branch_t + dt * 3.5)
	_open = move_toward(_open, 1.0 if _opening else 0.0, GameSettings.slide(dt / 0.28))
	if _open <= 0.0 and not _opening:
		visible = false
	# reach full opacity fast so the world/HUD never ghosts through the tree as a double image
	# ...and vanish just as fast on close, so a sheet opened right after never shows the tree under it
	modulate.a = clampf(_open * 3.0, 0.0, 1.0) if _opening else clampf(_open * 4.0 - 3.0, 0.0, 1.0)
	var prev := _unlock_t
	_unlock_t += dt
	if prev < 0.45 and _unlock_t >= 0.45:
		_burst(_pos[_unlock_id], Castes.info(Castes.caste_of(_unlock_id))["accent"])
		if not Castes.is_trait(_unlock_id):
			_burst(_pos[_unlock_id], UiColors.TEXT)
	for i in range(_parts.size() - 1, -1, -1):
		var p := _parts[i]
		p["v"] *= 0.94
		p["v"] += Vector2(0, 120) * dt
		p["p"] += p["v"] * dt
		p["life"] -= dt
		if p["life"] <= 0.0:
			_parts.remove_at(i)
	if visible and int(_t * 10) % 3 == 0:
		_refresh_button()
	if visible and _pace.due(_open < 1.0 or _sel_t < 1.0 or _branch_t < 1.0 or _unlock_t < 2.4 or _deny_t < 1.0 or not _parts.is_empty()):
		queue_redraw()
		_head.queue_redraw()

func _burst(c: Vector2, col: Color) -> void:
	for k in 36:
		var a := TAU * k / 36.0 + randf() * 0.2
		_parts.append({"p": c, "v": Vector2.from_angle(a) * randf_range(140, 360), "life": randf_range(0.4, 0.9),
			"c": col if k % 3 else UiColors.SHINE, "s": randf_range(3, 6)})

# --- drawing -----------------------------------------------------------------------------

## The page's own background: drawn once per screen size.
func _draw_back() -> void:
	var full := _full()
	_back.draw_rect(full, UiColors.EDGE)
	for y in ceili(full.size.y / 96.0) + 1:
		for x in ceili(full.size.x / 120.0) + 1:
			var c := full.position + Vector2(x * 120 + (60 if y % 2 else 0), y * 96 + 40)
			_back.draw_arc(c, 44, 0, TAU, 6, Color(UiColors.BRASS, 0.05), 2)

## True while the page covers the whole screen: nothing under it can be seen.
func covers() -> bool:
	return visible and _opening and _open >= 1.0

func _draw() -> void:
	var o := UiKit.ease_out_back(_open)
	draw_set_transform(Vector2(0, (1.0 - o) * 40.0))
	var ids := _visible_ids()
	_path_backdrop()
	for id in ids:
		var par := Castes.parent_of(id)
		if par != "":
			_branch(par, id)
	_fork_caption()
	for id in ids:
		if Castes.is_trait(id):
			_trait_node(id)
		else:
			_caste_node(id)
	_unlock_wave()
	_detail()
	for p in _parts:
		draw_circle(p["p"], p["s"] * clampf(p["life"] * 2.0, 0.0, 1.0), Color(p["c"], clampf(p["life"] * 2.5, 0.0, 1.0)))
	draw_set_transform(Vector2.ZERO)

var _res_said := ""       ## the resource just tapped on the strip: the line under the title names it
var _res_t := 0.0

## What the picked caste still lacks.
func _short_of() -> Array:
	return Castes.shortfall(Castes.cost(selected)).keys() if Castes.ui_state(selected) == "short" else []

func _subtitle() -> String:
	if _res_t > 0.0:
		return TopBarTaps.where(_res_said)
	var miss := _short_of()
	return "Breed castes, then deepen them with traits" if miss.is_empty() else TopBarTaps.where_all(miss)

func _bez(a: Vector2, b: Vector2, u: float) -> Vector2:
	var k := (b.y - a.y) * 0.5
	var p1 := a + Vector2(0, k)
	var p2 := b - Vector2(0, k)
	var q := 1.0 - u
	return a * q * q * q + p1 * 3.0 * q * q * u + p2 * 3.0 * q * u * u + b * u * u * u

## Soft panel behind the focused caste's trait path, with a tab pointing up at its caste node.
func _path_backdrop() -> void:
	var acc: Color = Castes.info(_focus_caste)["accent"]
	var k := UiKit.ease_out_back(_branch_t)
	var r := Rect2(16, _rows[2] - 54, 688, _rows[3] - _rows[2] + 118)
	UiKit.panel(self, r, Color(acc.darkened(0.75), 0.45 * k), UiShape.SHEET, Color(acc, 0.25 * k), 2)
	var cx: float = _pos[_focus_caste].x
	draw_colored_polygon(PackedVector2Array([Vector2(cx - 16, r.position.y + 1), Vector2(cx, r.position.y - 14), Vector2(cx + 16, r.position.y + 1)]), Color(acc, 0.3 * k))
	UiKit.text(self, r.position + Vector2(20, 36), "%s PATH" % Castes.display_name(_focus_caste).to_upper(), UiType.BODY, Color(acc, 0.85 * k), HORIZONTAL_ALIGNMENT_LEFT, -1, true)

## "Choose one" between the two branches of the fork, and an OR badge between its nodes.
func _fork_caption() -> void:
	var k := clampf(_branch_t * 1.5 - 0.3, 0.0, 1.0)
	var tr := Castes.traits_of(_focus_caste)
	if tr.size() < 3 or k <= 0.0:
		return
	var taken := Castes.is_unlocked(tr[1]) or Castes.is_unlocked(tr[2])
	var y: float = _rows[3]
	draw_circle(Vector2(360, y), 26, Color(UiColors.SHEET, k))
	draw_arc(Vector2(360, y), 26, 0, TAU, 32, Color(UiColors.HONEY, 0.6 * k), 2, true)
	UiKit.text(self, Vector2(330, y + 8), "OR", UiType.BODY, Color(UiColors.SHINE, k), HORIZONTAL_ALIGNMENT_CENTER, 60, true)
	var cap := "PATH CHOSEN" if taken else "CHOOSE ONE, FOR GOOD"
	# (on its own ground: the line down from the node above runs behind it)
	var cw := UiKit.text_width(cap, UiType.BODY, true) + 24.0
	UiKit.panel(self, Rect2(360 - cw * 0.5, y - 84, cw, 38), Color(UiColors.SHEET, 0.9 * k), UiShape.CHIP)
	UiKit.text(self, Vector2(360 - cw * 0.5, y - 57), cap, UiType.BODY, Color(UiColors.HONEY, k), HORIZONTAL_ALIGNMENT_CENTER, cw, true)

## Big shockwave + flash when a caste evolves (traits get the smaller burst).
func _unlock_wave() -> void:
	if _unlock_id == "" or _unlock_t < 0.45 or _unlock_t > 1.6:
		return
	var u := (_unlock_t - 0.45) / 1.15
	var acc: Color = Castes.info(Castes.caste_of(_unlock_id))["accent"]
	var c: Vector2 = _pos[_unlock_id]
	var big := not Castes.is_trait(_unlock_id)
	var R := (420.0 if big else 200.0) * (1.0 - pow(1.0 - u, 3.0))
	if not GameSettings.motion:   # no wave and no flash: a ring that fades
		draw_arc(c, _radius(_unlock_id) + 14.0, 0, TAU, 48, Color(acc, 1.0 - u), 6.0, true)
		return
	draw_arc(c, R, 0, TAU, 64, Color(acc, (1.0 - u) * 0.9), 10.0 * (1.0 - u) + 2.0, true)
	draw_arc(c, R * 0.7, 0, TAU, 64, Color(UiColors.TEXT, (1.0 - u) * 0.6), 4, true)
	if big and u < 0.3:
		draw_rect(_full(), Color(acc, 0.22 * (1.0 - u / 0.3)))
		draw_circle(c, 70.0 + u * 120.0, Color(UiColors.TEXT, 0.5 * (1.0 - u / 0.3)))

func _branch(par: String, id: String) -> void:
	var a: Vector2 = _pos[par] + Vector2(0, _radius(par) + 3)
	var b: Vector2 = _pos[id] - Vector2(0, _radius(id) + 3)
	if Castes.is_trait(id):
		if not Castes.is_trait(par):
			a = _pos[par] + Vector2(0, _radius(par) + 30)   # leave room for the caste's name
		var k := clampf(_branch_t * 1.6, 0.0, 1.0)
		b = a.lerp(b, k)
	var st := Castes.ui_state(id)
	var acc: Color = Castes.info(Castes.caste_of(id))["accent"]
	var anim := id == _unlock_id and _unlock_t < 0.45
	if st == "unlocked" and not anim:
		var pts := PackedVector2Array()
		for i in 17:
			pts.append(_bez(a, b, i / 16.0))
		draw_polyline(pts, Color(acc, 0.18), 16, true)
		draw_polyline(pts, acc.darkened(0.15), 6, true)
		for k in 2:
			var u := fmod(_t * 0.5 + k / 2.0, 1.0)
			draw_circle(_bez(a, b, u), 4, Color(UiColors.TEXT, 0.9))
		return
	var col := Color(acc, 0.8) if st == "ready" else (Color(acc, 0.4) if st == "short" else Color(UiColors.STONE, 0.45))
	if st == "excluded":
		col = Color(UiColors.STONE, 0.4)
	var w := 4.0 if st != "locked" else 3.0
	for i in 10:
		var u0 := i / 10.0
		draw_line(_bez(a, b, u0), _bez(a, b, u0 + 0.06), col, w, true)
	if anim:
		var f := _unlock_t / 0.45
		var sub := PackedVector2Array()
		for i in 17:
			sub.append(_bez(a, b, f * i / 16.0))
		draw_polyline(sub, Color(acc, 0.3), 20, true)
		draw_polyline(sub, UiColors.TEXT, 6, true)
		draw_circle(_bez(a, b, f), 11, UiColors.TEXT)

## Pop-in, unlock swell and selection halo shared by both node kinds. Returns [scale, reveal].
func _node_anim(id: String, tier: int) -> Array:
	var st := Castes.ui_state(id)
	var s := UiKit.ease_out_back(clampf(_open * 2.2 - tier * 0.25, 0.0, 1.0))
	if tier >= 2:
		s *= UiKit.ease_out_back(clampf(_branch_t * 2.0 - (tier - 2) * 0.4, 0.0, 1.0))
	var reveal: float = {"unlocked": 1.0, "ready": 0.85, "short": 0.6, "locked": 0.32, "excluded": 0.15}[st]
	if id == _unlock_id and _unlock_t < 1.0:
		reveal = lerpf(0.85, 1.0, clampf((_unlock_t - 0.45) / 0.45, 0.0, 1.0))
		s *= 1.0 + 0.25 * sin(clampf((_unlock_t - 0.45) / 0.5, 0.0, 1.0) * PI)
	return [s, reveal]

func _halo(id: String, c: Vector2, r: float) -> void:
	if id == selected:
		draw_circle(c, r + 12 + 2 * GameSettings.wave(_t * 4.0), Color(UiColors.TEXT, 0.16))

func _ring(id: String, c: Vector2, r: float, acc: Color) -> void:
	var st := Castes.ui_state(id)
	if id == selected:
		draw_arc(c, r + 8, 0, TAU, 48, Color(UiColors.TEXT, 0.9), 3, true)
	match st:
		"unlocked":
			draw_arc(c, r, 0, TAU, 48, acc, 5, true)
		"ready":
			var pulse := 0.5 + 0.5 * GameSettings.wave(_t * 4.0)
			draw_arc(c, r, 0, TAU, 48, Color(UiColors.GOLD, 0.55 + 0.45 * pulse), 5, true)
			var bc := c + Vector2(r * 0.72, -r * 0.72)
			draw_circle(bc, 15, UiColors.GOLD)
			draw_line(bc - Vector2(7, 0), bc + Vector2(7, 0), UiColors.INK, 4)
			draw_line(bc - Vector2(0, 7), bc + Vector2(0, 7), UiColors.INK, 4)
		"short":
			# dashed ring: reachable, not affordable yet
			for k in 16:
				var a0 := TAU * k / 16.0 + _t * 0.3
				draw_arc(c, r, a0, a0 + TAU / 32.0, 4, Color(acc, 0.7), 3, true)
		"excluded":
			# path not taken: dim ring struck through
			draw_arc(c, r, 0, TAU, 48, UiColors.STONE, 3, true)
			draw_line(c + Vector2(-r * 0.6, -r * 0.6), c + Vector2(r * 0.6, r * 0.6), Color(UiColors.DIM, 0.8), 4, true)
		_:
			draw_arc(c, r, 0, TAU, 48, UiColors.STONE, 3, true)
			EconDraw.lock(self, c + Vector2(r * 0.68, -r * 0.62), 25.0, UiColors.ASH)

func _caste_node(id: String) -> void:
	var c: Vector2 = _pos[id]
	var d := Castes.info(id)
	var st := Castes.ui_state(id)
	var acc: Color = d["accent"]
	var col: Color = d["color"]
	var an := _node_anim(id, 0 if id == "worker" else 1)
	var s: float = an[0]
	var reveal: float = an[1]
	if s <= 0.01:
		return
	var r := CASTE_R * s
	_halo(id, c, r)
	draw_circle(c + Vector2(0, 6), r + 4, Color(0, 0, 0, 0.45))
	draw_circle(c, r, UiColors.SHEET.lerp(col.darkened(0.6), 0.35 + 0.65 * reveal))
	draw_circle(c + Vector2(0, -r * 0.3), r * 0.7, Color(1, 1, 1, 0.05))
	var art: Dictionary = d["art"]
	var span := AntArt.span_x(art)
	var ps := r * 0.48
	var ground := c + Vector2(-ps * (span.x + span.y) * 0.5, r * 0.42)
	# locked castes still show their own shape and colour, just dimmed
	var sil := col.darkened(0.6)
	AntArt.draw_caste(self, ground, ps, id, _t + c.x, reveal, sil)
	if reveal < 0.7:
		draw_circle(c, r - 2, Color(UiColors.EDGE, (0.7 - reveal) * 0.9))
	_ring(id, c, r, acc)
	var name_col := UiColors.TEXT if st != "locked" else UiColors.ASH
	if id == "worker":
		# the root's label sits beside it so the branches fanning out below never cross it
		UiKit.text(self, c + Vector2(r + 18, 10), d["name"], UiType.LABEL, name_col, HORIZONTAL_ALIGNMENT_LEFT, -1, true, 4)
	else:
		UiKit.text(self, c + Vector2(-90, r + 30), d["name"], UiType.LEAD, name_col, HORIZONTAL_ALIGNMENT_CENTER, 180, true, 4)
		# pips: traits gained on this caste's path (tier II, tier III)
		var tr := Castes.traits_of(id)
		var n := 0
		for t in tr:
			if Castes.is_unlocked(t):
				n += 1
		for k in 2:
			var pc := c + Vector2((k - 0.5) * 16.0, -r - 10)
			if k < n:
				draw_circle(pc, 5, acc)
			else:
				draw_arc(pc, 4.5, 0, TAU, 12, Color(acc, 0.35), 1.5, true)

func _trait_node(id: String) -> void:
	var c: Vector2 = _pos[id]
	var caste := Castes.caste_of(id)
	var d := Castes.info(caste)
	var st := Castes.ui_state(id)
	var acc: Color = d["accent"]
	var an := _node_anim(id, Castes.TRAITS[id]["tier"])
	var s: float = an[0]
	var reveal: float = an[1]
	if s <= 0.01:
		return
	var r := TRAIT_R * s
	_halo(id, c, r)
	draw_circle(c + Vector2(0, 5), r + 3, Color(0, 0, 0, 0.45))
	draw_circle(c, r, UiColors.SHEET.lerp((d["color"] as Color).darkened(0.45), reveal))
	var gcol := UiColors.DIM.lerp(acc.lightened(0.25), reveal)
	EvoGlyphs.draw(self, Castes.TRAITS[id]["glyph"], c, r * 1.15, gcol)
	_ring(id, c, r, acc)
	var name_col := UiColors.TEXT if st != "locked" and st != "excluded" else UiColors.ASH
	# labels sit beside the node (left of the left fork, right otherwise) so rows stay compact
	# a name too long for the space beside its node wraps onto two lines (never runs off screen)
	var side := int(Castes.TRAITS[id].get("side", 0))
	var nm := Castes.display_name(id)
	var x0 := 22.0 if side < 0 else c.x + TRAIT_R + 14.0
	var x1 := c.x - TRAIT_R - 12.0 if side < 0 else 698.0
	var lines: Array = [nm]
	if UiKit.text_width(nm, UiType.LEAD, true) > x1 - x0 and nm.contains(" "):
		var cut := nm.find(" ")
		lines = [nm.substr(0, cut), nm.substr(cut + 1)]
	var al := HORIZONTAL_ALIGNMENT_RIGHT if side < 0 else HORIZONTAL_ALIGNMENT_LEFT
	for i in lines.size():
		var yy := c.y + 8.0 + (i - (lines.size() - 1) * 0.5) * 28.0
		UiKit.text(self, Vector2(x0, yy), lines[i], UiType.LEAD, name_col, al, x1 - x0, true, 4)

func _detail() -> void:
	var id := selected
	var caste := Castes.caste_of(id)
	var d := Castes.info(caste)
	var st := Castes.ui_state(id)
	var acc: Color = d["accent"]
	var slide := (1.0 - UiKit.ease_out_back(_sel_t)) * 30.0
	UiKit.panel(self, Rect2(PANEL.position + Vector2(_dx, _py), PANEL.size), Color(UiColors.SHEET, 0.98), UiShape.SHEET, Color(acc, 0.7), 3, 12)
	# portrait box
	var pb := Rect2(34 + _dx, 794 + _py, 244, 176)
	UiKit.panel(self, pb, UiColors.EDGE, UiShape.CARD, Color(acc, 0.35), 2)
	for k in 5:
		draw_circle(pb.get_center() + Vector2(0, 20), 100.0 - k * 16.0, Color(acc, 0.04))
	draw_line(Vector2(pb.position.x + 14, pb.end.y - 30), Vector2(pb.end.x - 14, pb.end.y - 30), Color(acc, 0.3), 2)
	var reveal := 1.0 if Castes.is_unlocked(caste) else 0.55
	if id == _unlock_id and _unlock_t < 1.0 and not Castes.is_trait(id):
		reveal = clampf((_unlock_t - 0.45) / 0.45, 0.55, 1.0)
	var art: Dictionary = d["art"]
	var span := AntArt.span_x(art)
	var ps := 52.0
	var walk := _t * 7.0 if Castes.is_unlocked(caste) else -1.0
	AntArt.draw_caste(self, Vector2(pb.get_center().x - ps * (span.x + span.y) * 0.5 + slide, pb.end.y - 30), ps, caste, _t, reveal, (d["color"] as Color).darkened(0.6), walk)
	if Castes.is_trait(id):
		draw_circle(pb.position + Vector2(36, 36), 26, Color(UiColors.SHEET, 0.95))
		draw_arc(pb.position + Vector2(36, 36), 26, 0, TAU, 32, acc, 3, true)
		EvoGlyphs.draw(self, Castes.TRAITS[id]["glyph"], pb.position + Vector2(36, 36), 30, acc.lightened(0.25))
	if st == "locked":
		EconDraw.lock(self, pb.get_center() + Vector2(0, -10), 52.0, Color(UiColors.ASH, 0.9))
	# name, state tag, role
	var tier_txt := ("%s trait %s" % [d["name"], ["", "", "II", "III"][Castes.TRAITS[id]["tier"]]]) if Castes.is_trait(id) else ("Caste" if caste != "worker" else "Founding caste")
	if Castes.rival_of(id) != "" and st != "excluded" and st != "unlocked":
		tier_txt = "or %s" % Castes.display_name(Castes.rival_of(id))
	UiKit.text(self, Vector2(298 + slide + _dx, 826 + _py), Castes.display_name(id), UiType.TITLE, UiColors.TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, true, 5)
	var tag: String = "ACTIVE" if st == "unlocked" and Castes.is_trait(id) else STATE_TAG[st]
	var tag_col: Color = STATE_COL[st]
	var tw := UiKit.text_width(tag, UiType.BODY, true) + 28
	UiKit.panel(self, Rect2(298 + _dx, 842 + _py, tw, 36), Color(tag_col, 0.18), UiShape.PILL, tag_col, 2)
	UiKit.text(self, Vector2(312 + _dx, 868 + _py), tag, UiType.BODY, tag_col, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	UiKit.text(self, Vector2(312 + tw + _dx, 868 + _py), tier_txt, EconDraw.fit(tier_txt, UiType.BODY, 390 - tw, EconDraw.least(), UiKit.font(false)), UiColors.ASH, HORIZONTAL_ALIGNMENT_LEFT, 390 - tw, false)
	UiKit.para(self, Vector2(298 + _dx, 906 + _py), Castes.role(id), UiType.BODY, UiColors.CREAM, 396, 3)
	# stat bars: caste stats with this node's gain previewed in bright green
	var have := Castes.stats_of(caste)
	var nxt := Castes.stats_of(caste, id if Castes.is_trait(id) else "")
	var y0 := 1004.0 + _py
	for i in Castes.STAT_KEYS.size():
		var k := Castes.STAT_KEYS[i]
		var y := y0 + i * 27.0
		UiKit.text(self, Vector2(38 + _dx, y + 8), Castes.STAT_LABEL[k], UiType.BODY, UiColors.MUTED)
		var bar := Rect2(118 + _dx, y - 6, 200, 16)
		UiKit.panel(self, bar, Color(0, 0, 0, 0.55), UiShape.BAR)
		var grow := clampf(_sel_t * 1.4, 0.0, 1.0)
		var f0 := clampf(float(have[k]) / Castes.STAT_MAX[k], 0.0, 1.0) * grow
		var f1 := clampf(float(nxt[k]) / Castes.STAT_MAX[k], 0.0, 1.0) * grow
		if f1 > f0 + 0.001:
			UiKit.panel(self, Rect2(bar.position, Vector2(maxf(16.0, bar.size.x * f1), bar.size.y)), Color(UiColors.GAIN, 0.6 + 0.3 * GameSettings.wave(_t * 5.0)), UiShape.BAR)
		if f0 > 0.0:
			UiKit.panel(self, Rect2(bar.position, Vector2(maxf(16.0, bar.size.x * f0), bar.size.y)), acc if Castes.is_unlocked(caste) else acc.darkened(0.25), UiShape.BAR)
		var base := clampf(float(Castes.info("worker")["stats"][k]) / Castes.STAT_MAX[k], 0.0, 1.0)
		draw_line(Vector2(bar.position.x + bar.size.x * base, y - 9), Vector2(bar.position.x + bar.size.x * base, y + 13), Color(1, 1, 1, 0.7), 2)
		var v: float = float(nxt[k])
		var wv := float(Castes.info("worker")["stats"][k])
		var vcol := UiColors.GAIN if v > wv + 0.01 else (UiColors.BAD if v < wv - 0.01 else UiColors.MUTED)
		var txt := ("x%.1f" % v) if k != "carry" else str(int(v))
		if k == "swim" and v < 0.05:
			txt = "can't"
		if float(nxt[k]) > float(have[k]) + 0.001:
			txt += " +"
		UiKit.text(self, Vector2(326 + _dx, y + 8), txt, UiType.BODY, vcol, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	# cost
	var unlocked := Castes.is_unlocked(id)
	var heading := "COST" if not unlocked else ("BROOD COST" if not Castes.is_trait(id) else "ACTIVE")
	var cost: Dictionary = Castes.cost(id) if not unlocked else (Castes.brood_cost(id) if not Castes.is_trait(id) else {})
	UiKit.text(self, Vector2(430 + _dx, (1010 if GameSettings.large else 1004) + _py), heading, UiType.BODY, Color(acc, 0.95), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	var x := 430.0 + _dx
	var y := (1022.0 if GameSettings.large else 1018.0) + _py
	if cost.is_empty():
		UiKit.para(self, Vector2(430 + _dx, 1046 + _py), "Every %s has it" % d["name"].to_lower() if Castes.is_trait(id) else "Free", UiType.BODY, UiColors.MUTED, 250, 2)
	var pfs := UiType.LEAD   # two prices share a line, whatever the text size
	while GameSettings.fs(pfs) > EconDraw.least() and cost.size() > 1 and EconIcons.price_w(cost.keys()[0], cost.values()[0], pfs) + EconIcons.price_w(cost.keys()[1], cost.values()[1], pfs) + 8.0 > 262.0:
		pfs -= 1
	for res in cost:
		if x > 430.0 + _dx and x + EconIcons.price_w(res, cost[res], pfs) > 694.0 + _dx:
			x = 430.0 + _dx
			y += 48
		x += EconIcons.price(self, Vector2(x, y + 22), res, cost[res], pfs) + 8

var _pin_t := 0.0

## Keep what the next evolution costs on the main resource bar (even at 0), so fungus / iron / amber
## are visible before the tree is ever opened. Soldier first, then its Shield Head.
func _pin_next_costs() -> void:
	var want: Array[String] = []
	for id in ["soldier", "shield_head"]:
		if not Castes.is_unlocked(id):
			for k in Castes.cost(id):
				want.append(k)
			break
	if want != EconHud.pinned:
		EconHud.pinned = want
