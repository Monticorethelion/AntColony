class_name BroodChamber
extends Node2D
## Brood chamber: the queen lays an egg for the chosen caste, which visibly grows egg -> larva -> pupa
## (the pupa shows the caste's body shape and darkens as it hardens) -> adult. The adult is a core Ant
## with the caste applied and a CasteMarker, and it walks out to exit_cell.

signal queued(caste: String)
signal hatching(pos: Vector2)   ## a player-raised pupa is about to crack open (camera close-up cue)
signal emerged(ant: Ant)

const STAGES := [["Egg", 0.22], ["Larva", 0.55], ["Pupa", 1.0]]
const LAY_TIME := 0.55
const HATCH_AT := 0.86            ## pupa progress where the cocoon starts to split
const STEP_OUT := 1.1             ## seconds a new adult stands at its cocoon before walking off

var world: WorldData
var rect: Rect2i                ## open interior cells of the chamber
var exit_cell := Vector2i.ZERO
var ants_parent: Node           ## where new adults are added
var speed := 1.0                ## brood growth multiplier (demo acceleration)
var items: Array[Dictionary] = [] ## {caste, t, slot, lay, player}
var slots: Array[Vector2] = []
var queen_ground := Vector2.ZERO
var _fx: Array[Dictionary] = []   ## shell fragments / sparkles
var _rings: Array[Dictionary] = []
var _t := 0.0
var _lay_pulse := 0.0
var _holding: Array = []          ## [ant, seconds left] newly emerged adults finding their feet
var _halves: Array[Dictionary] = [] ## falling cocoon halves

func setup(wd: WorldData, interior: Rect2i, exit: Vector2i, parent_for_ants: Node, nslots := 6) -> void:
	world = wd
	rect = interior
	exit_cell = exit
	ants_parent = parent_for_ants
	var ts := float(Tiles.TILE_SIZE)
	var floor_y := rect.end.y * ts
	queen_ground = Vector2(rect.position.x * ts + 24.0, floor_y)
	var x0 := rect.position.x * ts + 54.0
	var x1 := rect.end.x * ts - 10.0
	slots.clear()
	for i in nslots:
		slots.append(Vector2(lerpf(x0, x1, float(i) / maxf(1.0, nslots - 1)), floor_y))

func free_slot() -> int:
	# prefer the middle of the chamber (away from the queen and the door) so new brood is easy to see
	var order: Array[int] = []
	for i in slots.size():
		order.append(i)
	var mid := (slots.size() - 1) * 0.5
	order.sort_custom(func(a, b): return absf(a - mid) < absf(b - mid))
	for i in order:
		var used := false
		for it in items:
			if it["slot"] == i:
				used = true
		if not used:
			return i
	return -1

## Player-facing: pay the brood cost and have the queen lay an egg of this caste.
func queue(caste: String, player := true, pay := true) -> bool:
	var s := free_slot()
	if s < 0 or not Castes.is_unlocked(caste):
		return false
	if pay and not Game.spend(Castes.brood_cost(caste)):
		return false
	items.append({"caste": caste, "t": 0.0, "slot": s, "lay": 0.0, "player": player})
	_lay_pulse = 1.0
	queued.emit(caste)
	Game.emit_event("brood_queued", {"caste": caste})
	return true

## Seed brood already growing (no cost, no laying animation).
func add_existing(caste: String, t: float) -> void:
	var s := free_slot()
	if s >= 0:
		items.append({"caste": caste, "t": t, "slot": s, "lay": 1.0, "player": false})

static func stage_of(t: float) -> int:
	for i in STAGES.size():
		if t < STAGES[i][1]:
			return i
	return STAGES.size() - 1

static func stage_u(t: float) -> float:
	var i := stage_of(t)
	var a: float = 0.0 if i == 0 else STAGES[i - 1][1]
	return clampf((t - a) / (STAGES[i][1] - a), 0.0, 1.0)

## The most recent player-queued item still growing (for HUD status), or {}.
func tracked() -> Dictionary:
	for i in range(items.size() - 1, -1, -1):
		if items[i]["player"]:
			return items[i]
	return {}

func _process(dt: float) -> void:
	_t += dt
	_lay_pulse = maxf(0.0, _lay_pulse - dt * 1.2)
	for i in range(items.size() - 1, -1, -1):
		var it := items[i]
		if it["lay"] < 1.0:
			it["lay"] = minf(1.0, it["lay"] + dt / LAY_TIME)
			if it["lay"] >= 1.0:
				_ring(slots[it["slot"]] + Vector2(0, -3), Color(1, 0.95, 0.8), 10.0)
			continue
		var before := stage_of(it["t"])
		var t_before: float = it["t"]
		if it["player"] and t_before >= HATCH_AT:
			it["t"] += dt * (1.0 - HATCH_AT) / 1.3   # the hatch itself always plays at a watchable pace
		else:
			it["t"] += dt * speed * float(it.get("boost", 1.0)) / float(Castes.info(it["caste"])["brood_time"])
		if it["player"] and t_before < HATCH_AT and it["t"] >= HATCH_AT:
			hatching.emit(slots[it["slot"]] + Vector2(0, -6))
		if stage_of(it["t"]) != before and it["t"] < 1.0:
			_ring(slots[it["slot"]] + Vector2(0, -4), Castes.info(it["caste"])["accent"], 12.0)
		if it["t"] >= 1.0:
			items.remove_at(i)
			_emerge(it)
	for i in range(_holding.size() - 1, -1, -1):
		var h: Array = _holding[i]
		h[1] -= dt
		var ant: Ant = h[0]
		if not is_instance_valid(ant):
			_holding.remove_at(i)
			continue
		# shake off the silk: little side-to-side wiggle, then walk out
		ant.heading = Vector2.from_angle(sin(h[1] * 18.0) * 0.25)
		if h[1] <= 0.0:
			_holding.remove_at(i)
			ant.heading = Vector2.RIGHT
			ant.z_as_relative = true
			ant.z_index = 0
			if Game.nav != null:
				ant.go_to(exit_cell, Game.nav)
			emerged.emit(ant)
	for i in range(_halves.size() - 1, -1, -1):
		var hv := _halves[i]
		hv["t"] += dt
		hv["v"] += Vector2(0, 90) * dt
		hv["p"] += hv["v"] * dt
		hv["rot"] += hv["spin"] * dt
		if hv["p"].y > hv["floor"]:
			hv["p"].y = hv["floor"]
			hv["v"] = Vector2(hv["v"].x * 0.5, 0)
			hv["spin"] *= 0.5
		if hv["t"] > 1.6:
			_halves.remove_at(i)
	for i in range(_fx.size() - 1, -1, -1):
		var f := _fx[i]
		f["v"] += Vector2(0, 160) * dt
		f["p"] += f["v"] * dt
		f["life"] -= dt
		if f["life"] <= 0.0:
			_fx.remove_at(i)
	for i in range(_rings.size() - 1, -1, -1):
		_rings[i]["t"] += dt
		if _rings[i]["t"] > 0.6:
			_rings.remove_at(i)
	queue_redraw()

func _ring(p: Vector2, col: Color, r: float) -> void:
	_rings.append({"p": p, "c": col, "r": r, "t": 0.0})

func _emerge(it: Dictionary) -> void:
	var g: Vector2 = slots[it["slot"]]
	var acc: Color = Castes.info(it["caste"])["accent"]
	# the cocoon splits in two halves that tumble aside; a few silk flakes drift down
	for side in [-1.0, 1.0]:
		_halves.append({"p": g + Vector2(side * 3.0, -5.0), "v": Vector2(side * randf_range(14, 22), -26), "rot": 0.0,
			"spin": side * randf_range(2.0, 3.5), "side": side, "t": 0.0, "floor": g.y - 2.0})
	for k in 8:
		var a := -PI * randf()
		_fx.append({"p": g + Vector2(0, -5), "v": Vector2.from_angle(a) * randf_range(12, 30), "life": randf_range(0.6, 1.1),
			"c": Color(0.97, 0.93, 0.82), "s": randf_range(0.5, 0.9)})
	_ring(g + Vector2(0, -5), acc, 16.0)
	var ant := Ant.new()
	Castes.apply(ant, it["caste"])
	ant.add_child(CasteMarker.new())
	ants_parent.add_child(ant)
	ant.place(WorldData.pos_to_cell(g + Vector2(0, -6)))
	ant.position = g + Vector2(0, -5)
	ant.z_as_relative = false
	ant.z_index = 6   # in front of the brood while it steps out of its cocoon
	ant.heading = Vector2.RIGHT
	_holding.append([ant, STEP_OUT if it["player"] else 0.2])
	Game.emit_event("ant_emerged", {"caste": it["caste"]})

# --- drawing ---------------------------------------------------------------------------

func _zoom() -> float:
	return maxf(0.5, get_viewport().get_canvas_transform().get_scale().x)

func _draw() -> void:
	var ts := float(Tiles.TILE_SIZE)
	var r := Rect2(Vector2(rect.position) * ts, Vector2(rect.size) * ts)
	# warm brood-light glow and a silk-lined floor
	var c := r.get_center() + Vector2(0, 8)
	for k in 6:
		draw_circle(c, r.size.x * (0.55 - k * 0.07), Color(1.0, 0.75, 0.45, 0.035))
	draw_line(Vector2(r.position.x + 4, r.end.y - 0.5), Vector2(r.end.x - 4, r.end.y - 0.5), Color(0.93, 0.86, 0.7, 0.55), 2.0)
	for k in 9:
		var x := r.position.x + 10 + k * (r.size.x - 20) / 8.0
		draw_arc(Vector2(x, r.end.y), 5.0, PI, TAU, 6, Color(0.93, 0.86, 0.7, 0.25), 1.0)
	_draw_queen()
	# clutch of spare eggs tucked behind the queen
	for k in 5:
		var e := queen_ground + Vector2(-14 + k * 2.6, -2.2 - (k % 2) * 2.0)
		_egg(e, 0.75, 0.0)
	for it in items:
		_draw_item(it)
	for hv in _halves:
		_draw_half(hv)
	for f in _fx:
		draw_circle(f["p"], f["s"], Color(f["c"], clampf(f["life"] * 2.0, 0.0, 1.0)))
	for rg in _rings:
		var u: float = rg["t"] / 0.6
		draw_arc(rg["p"], rg["r"] * (0.3 + u), 0, TAU, 24, Color(rg["c"], 1.0 - u), 1.6, true)
	var tr := tracked()
	if not tr.is_empty():
		_draw_label(tr)

func _draw_queen() -> void:
	var pulse := _lay_pulse
	var art := AntArt.QUEEN_ART.duplicate()
	art["gaster"] = art["gaster"] * (1.0 + 0.12 * sin(pulse * PI * 3.0) * pulse)
	AntArt.draw_profile(self, queen_ground, 10.0, art, Color("6a2e1c"), Color("e8b04a"), "queen", _t, 1.0, Color.BLACK, -1.0, true)

func _egg(p: Vector2, s: float, wob: float) -> void:
	var pts := AntArt.ellipse_pts(p, 2.3 * s, 3.2 * s, wob, 14)
	draw_colored_polygon(pts, Color(0.97, 0.95, 0.88))
	draw_circle(p + Vector2(-0.6, -1.0) * s, 0.7 * s, Color(1, 1, 1, 0.9))

func _draw_item(it: Dictionary) -> void:
	var g: Vector2 = slots[it["slot"]]
	var d := Castes.info(it["caste"])
	var acc: Color = d["accent"]
	if it["lay"] < 1.0:
		# egg arcing from the queen's abdomen to its slot
		var u: float = it["lay"]
		var from := queen_ground + Vector2(26, -8)
		var p := from.lerp(g + Vector2(0, -3), u) + Vector2(0, -sin(u * PI) * 14.0)
		_egg(p, 1.1, u * 6.0)
		return
	var st := stage_of(it["t"])
	var u := stage_u(it["t"])
	if it["player"] and it["t"] < HATCH_AT:
		# small marker on the floor under the brood you are raising (no glow over the body itself)
		var bob := sin(_t * 4.0) * 0.6
		draw_colored_polygon(PackedVector2Array([g + Vector2(-3, 3.5 + bob), g + Vector2(3, 3.5 + bob), g + Vector2(0, 1 + bob)]), acc)
	match st:
		0:
			_egg(g + Vector2(0, -3.5), 1.0 + u * 0.3, sin(_t * 2.0 + it["slot"]) * 0.08)
		1:
			_larva(g, u, it)
		2:
			_pupa(g, u, it)

func _larva(g: Vector2, u: float, it: Dictionary) -> void:
	var L := lerpf(4.5, 8.0, u)
	var acc: Color = Castes.info(it["caste"])["accent"]
	var body := Color(0.96, 0.91, 0.78).lerp(acc, 0.15)
	var wig := sin(_t * 4.0 + it["slot"] * 1.7) * 0.25
	var c := g + Vector2(0, -L * 0.75)
	var n := 7
	for i in n:
		var a := PI * 0.15 + (PI * 1.5) * i / (n - 1) + wig
		var p := c + Vector2(cos(a), sin(a)) * L * 0.6
		var rr := L * (0.34 - 0.025 * absf(i - 3))
		draw_circle(p, rr, body.darkened(0.06 * (i % 2)))
	var head := c + Vector2.from_angle(PI * 0.15 + wig) * L * 0.6
	draw_circle(head, L * 0.18, Color(0.72, 0.55, 0.35))
	draw_circle(c + Vector2(-L * 0.2, -L * 0.35), L * 0.12, Color(1, 1, 1, 0.5))

func _pupa(g: Vector2, u: float, it: Dictionary) -> void:
	var d := Castes.info(it["caste"])
	var hu := clampf((it["t"] - HATCH_AT) / (1.0 - HATCH_AT), 0.0, 1.0)
	var twitch := sin(_t * 30.0) * (0.6 * maxf(0.0, u - 0.8) * 5.0 + hu * 0.8)
	var pale := Color(0.94, 0.88, 0.74)
	# body hardens: pale cream darkens to the caste colour as it matures; while hatching the adult's
	# real colours come through and it strains against the silk
	var sil := pale.lerp(d["color"], u * 0.8)
	AntArt.draw_profile(self, g + Vector2(twitch - 1.0 + hu * 1.5, 0), 4.6 + hu * 0.6, d["art"], d["color"], d["accent"], it["caste"], _t * (0.2 + hu * 3.0), hu * 0.85, sil, -1.0, false)
	# silk cocoon thins as it ripens, revealing the shape; when hatching it splits into two halves
	# that are pushed apart by the adult inside
	var cc := g + Vector2(-0.5, -5.0)
	var silk_a := lerpf(0.4, 0.1, u) + hu * 0.3
	if hu <= 0.0:
		var coc := AntArt.ellipse_pts(cc, 9.6, 5.6, -0.08, 20)
		draw_colored_polygon(coc, Color(0.95, 0.9, 0.78, silk_a))
		var cl := coc.duplicate()
		cl.append(coc[0])
		draw_polyline(cl, Color(1, 0.97, 0.9, lerpf(0.5, 0.2, u)), 0.6, true)
		return
	var push := hu * hu * 3.5
	for side in [-1.0, 1.0]:
		var pts := PackedVector2Array()
		for i in 11:
			var ang := -PI * 0.5 + PI * i / 10.0
			pts.append(Vector2(cos(ang) * 9.6 * side, sin(ang) * 5.6))
		var xf := Transform2D(side * hu * 0.35, cc + Vector2(side * push, -hu * 0.8))
		var tp := xf * pts
		draw_colored_polygon(tp, Color(0.95, 0.9, 0.78, silk_a))
		draw_polyline(tp, Color(1, 0.97, 0.9, 0.75), 0.7, true)
	# torn silk fibres stretching across the split
	for k in 3:
		var y := cc.y - 3.0 + k * 3.0
		draw_line(Vector2(cc.x - push, y), Vector2(cc.x + push, y + sin(_t * 20.0 + k) * 0.5), Color(1, 0.97, 0.9, 0.6 * (1.0 - hu)), 0.4)

func _draw_half(hv: Dictionary) -> void:
	var side: float = hv["side"]
	var a := clampf((1.6 - hv["t"]) * 1.5, 0.0, 1.0)
	draw_set_transform(hv["p"], hv["rot"])
	var pts := PackedVector2Array()
	for i in 11:
		var ang := -PI * 0.5 + side * PI * i / 10.0
		pts.append(Vector2(absf(cos(ang)) * 4.8 * side, sin(ang) * 5.6))
	draw_colored_polygon(pts, Color(0.95, 0.9, 0.78, 0.85 * a))
	var ol := pts.duplicate()
	draw_polyline(ol, Color(1, 0.97, 0.9, a), 0.6, true)
	draw_set_transform(Vector2.ZERO)

func _draw_label(it: Dictionary) -> void:
	var g: Vector2 = slots[it["slot"]]
	var z := _zoom()
	var s := 1.0 / z
	var top := g + Vector2(0, -22.0 - 18.0 * s)
	draw_set_transform(top, 0.0, Vector2(s, s))
	var name: String = Castes.display_name(it["caste"])
	var stage: String = "Egg" if it["lay"] < 1.0 else STAGES[stage_of(it["t"])][0]
	var label := "%s %s" % [name, stage.to_lower()]
	if it["t"] >= HATCH_AT:
		label = "%s hatching!" % name
	var w := UiKit.text_width(label, 22, true) + 64.0
	UiKit.panel(self, Rect2(-w * 0.5, -26, w, 46), Color(0.1, 0.07, 0.05, 0.88), 23, Castes.info(it["caste"])["accent"], 2)
	AntArt.draw_badge(self, Vector2(-w * 0.5 + 24, -3), it["caste"], 14)
	UiKit.text(self, Vector2(-w * 0.5 + 44, 5), label, 22, Color(1, 0.95, 0.85), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	# progress bar under the pill
	var p: float = it["t"] if it["lay"] >= 1.0 else 0.0
	UiKit.panel(self, Rect2(-w * 0.5 + 10, 24, w - 20, 8), Color(0, 0, 0, 0.6), 4)
	UiKit.panel(self, Rect2(-w * 0.5 + 10, 24, (w - 20) * p, 8), Castes.info(it["caste"])["accent"], 4)
	draw_set_transform(Vector2.ZERO)
