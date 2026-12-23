class_name BroodChamber
extends Node2D
## The brood chamber: a domed, clay-plastered room with brood niches dug into its floor and the queen
## at the far end. The queen lays an egg for the chosen caste; it grows egg -> larva -> (spins a
## cocoon) -> pupa inside an opaque papery cocoon. When it is ready the cocoon trembles, cracks along
## its back, the lid peels open and the adult pushes out, pale (a "callow"). The real Ant is spawned
## where the drawn one stands, so the hand-off is seamless; its colour then floods in (CasteMarker
## callow) before it walks out of the door to work.
##
## The chamber shape comes from `rect` (open interior cells): a half-ellipse dome standing on the floor
## row rect.end.y. The demo carves exactly that dome; this node paints the plaster lining over the
## carved edge so the room reads as built, not as a hole.

signal queued(caste: String)
signal hatching(pos: Vector2)   ## a player-raised cocoon starts to crack (camera close-up cue)
signal callow(ant: Ant)         ## the pale adult is out and standing (camera hand-off cue)
signal emerged(ant: Ant)        ## the adult has coloured in and is free to work

const STAGES := [["Egg", 0.18], ["Larva", 0.5], ["Pupa", 1.0]]
const SPIN := 0.22               ## share of the pupa stage the larva spends spinning its cocoon
const HATCH_AT := 1.0            ## growth done; the hatch timeline (seconds) takes over
const LAY_TIME := 0.55
## hatch timeline, seconds after growth completes
const H_TREMBLE := 0.75
const H_CRACK := 1.1
const H_PEEL := 1.5
const H_OUT := 2.35
const CALLOW_TIME := 1.1         ## the adult darkens to its caste colour over this long

const PALE := Color(0.95, 0.89, 0.76)
const SILK := Color(0.86, 0.75, 0.55)
const SILK_DARK := Color(0.55, 0.42, 0.28)

var world: WorldData
var rect: Rect2i                ## open interior cells of the chamber
var exit_cell := Vector2i.ZERO
var ants_parent: Node           ## where new adults are added
var speed := 1.0                ## brood growth multiplier
var boost := 1.0                ## extra growth multiplier (the main game's Royal Nursery upgrade)
## Optional: func(caste: String, cell: Vector2i) -> Ant. When set, a hatching adult is made by the game
## (e.g. a real ColonyAnt on the jobs roster) instead of a core Ant with a CasteMarker.
var spawn_hook: Callable
var items: Array[Dictionary] = [] ## {caste, t, slot, lay, player, h}
var slots: Array[Vector2] = []    ## niche centres on the floor line, door side first
var queen_ground := Vector2.ZERO
var floor_y := 0.0
var dome_c := Vector2.ZERO
var dome_r := Vector2.ZERO
var door_h := 26.0                ## the lining leaves the door (lower left wall) open

var _fx: Array[Dictionary] = []
var _rings: Array[Dictionary] = []
var _shells: Array[Dictionary] = []   ## empty cocoons left in their niches
var _holding: Array = []              ## [ant, marker, seconds left, total]
var _t := 0.0
var _lay_pulse := 0.0
var _room: Node2D                     ## the room itself: never changes, so it is drawn once
var _queen: Node2D                    ## her majesty, between the room and the brood
var _pace := RedrawPace.new()
var _queen_pace := RedrawPace.new()
var _b: ShapeBatch                    ## the brood, while _draw runs

func setup(wd: WorldData, interior: Rect2i, exit: Vector2i, parent_for_ants: Node, nslots := 4) -> void:
	world = wd
	rect = interior
	exit_cell = exit
	ants_parent = parent_for_ants
	var ts := float(Tiles.TILE_SIZE)
	floor_y = rect.end.y * ts
	dome_c = Vector2((rect.position.x + rect.size.x * 0.5) * ts, floor_y)
	dome_r = Vector2(rect.size.x * 0.5 * ts, rect.size.y * ts)
	queen_ground = Vector2(rect.end.x * ts - 30.0, floor_y)
	var x0 := rect.position.x * ts + 30.0
	var x1 := queen_ground.x - 44.0
	slots.clear()
	for i in nslots:
		slots.append(Vector2(lerpf(x0, x1, float(i) / maxf(1.0, nslots - 1)), floor_y))
	if _room == null:
		_room = Node2D.new()
		_room.show_behind_parent = true
		_room.draw.connect(_draw_static)
		add_child(_room)
		_queen = Node2D.new()
		_queen.show_behind_parent = true
		_queen.draw.connect(_draw_queen)
		add_child(_queen)
	_room.queue_redraw()

## Carve the dome described by `interior` into a world (cells whose centre lies inside the half-ellipse).
static func carve(wd: WorldData, interior: Rect2i, floor_tile: int) -> void:
	var cx := interior.position.x + interior.size.x * 0.5
	var fy := float(interior.end.y)
	var rx := interior.size.x * 0.5
	var ry := float(interior.size.y)
	for y in range(interior.position.y - 1, interior.end.y):
		for x in range(interior.position.x - 1, interior.end.x + 1):
			var dx := (x + 0.5 - cx) / rx
			var dy := (y + 0.5 - fy) / ry
			if dx * dx + dy * dy <= 1.0:
				wd.tiles[wd.idx(Vector2i(x, y))] = Tiles.AIR
	for x in range(interior.position.x - 1, interior.end.x + 1):
		wd.tiles[wd.idx(Vector2i(x, interior.end.y))] = floor_tile

## Niche nearest the queen first: new eggs land right in front of her.
func free_slot() -> int:
	for i in range(slots.size() - 1, -1, -1):
		var used := false
		for it in items:
			if it["slot"] == i:
				used = true
		for sh in _shells:
			if sh["slot"] == i and sh["t"] < 3.0:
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
	_clear_shell(s)
	items.append({"caste": caste, "t": 0.0, "slot": s, "lay": 0.0, "player": player, "h": 0.0})
	_lay_pulse = 1.0
	queued.emit(caste)
	Game.emit_event("brood_queued", {"caste": caste})
	return true

## The player thought better of the egg just laid: it goes, and its food comes back.
func take_back(it: Dictionary) -> void:
	var i := items.find(it)
	if i < 0 or float(it["t"]) >= HATCH_AT:
		return
	items.remove_at(i)
	var cost := Castes.brood_cost(it["caste"])
	for res: String in cost:
		Game.add_res(res, int(cost[res]))

## Seed brood already growing (no cost, no laying animation). slot < 0 picks a free one.
func add_existing(caste: String, t: float, slot := -1) -> void:
	var s := slot if slot >= 0 else free_slot()
	if s >= 0:
		items.append({"caste": caste, "t": t, "slot": s, "lay": 1.0, "player": false, "h": 0.0})

static func stage_of(t: float) -> int:
	for i in STAGES.size():
		if t < STAGES[i][1]:
			return i
	return STAGES.size() - 1

static func stage_u(t: float) -> float:
	var i := stage_of(t)
	var a: float = 0.0 if i == 0 else STAGES[i - 1][1]
	return clampf((t - a) / (STAGES[i][1] - a), 0.0, 1.0)

## Stage name for UI.
static func stage_name(it: Dictionary) -> String:
	if it["lay"] < 1.0:
		return "Egg being laid"
	if it["t"] >= HATCH_AT:
		return "Hatching!" if float(it.get("h", 0.0)) >= H_TREMBLE * 0.85 else "Stirring..."
	var st := stage_of(it["t"])
	if st == 2 and stage_u(it["t"]) < SPIN:
		return "Spinning cocoon"
	return STAGES[st][0]

## The most recent player-queued item still growing (for HUD status), or {}.
func tracked() -> Dictionary:
	for i in range(items.size() - 1, -1, -1):
		if items[i]["player"]:
			return items[i]
	return {}

## Cocoon half-size for a caste (in px): roughly the adult's body with legs tucked in.
static func cocoon_r(caste: String) -> Vector2:
	var d := Castes.info(caste)
	var span := AntArt.span_x(d["art"])
	var len := (span.y - span.x) * CasteMarker.SCALE * float(d.get("size", 1.0)) * 0.5
	return Vector2(len * 0.92, len * 0.44)

func _cocoon_c(slot: int, caste: String) -> Vector2:
	return slots[slot] + Vector2(0, -cocoon_r(caste).y * 0.45)

# --- simulation ---------------------------------------------------------------------------------

func _process(dt: float) -> void:
	_t += dt
	_lay_pulse = maxf(0.0, _lay_pulse - dt * 1.2)
	for i in range(items.size() - 1, -1, -1):
		var it := items[i]
		if it["lay"] < 1.0:
			it["lay"] = minf(1.0, it["lay"] + dt / LAY_TIME)
			if it["lay"] >= 1.0:
				_ring(slots[it["slot"]] + Vector2(0, -3), Color(1, 0.95, 0.8), 9.0)
				_dust(slots[it["slot"]], 4, Color(0.8, 0.65, 0.45))
			continue
		if it["t"] < HATCH_AT:
			var before := stage_of(it["t"])
			var spun: bool = before == 2 and stage_u(it["t"]) >= SPIN
			it["t"] = minf(HATCH_AT, it["t"] + dt * speed * boost * float(it.get("boost", 1.0)) / float(Castes.info(it["caste"])["brood_time"]))
			if stage_of(it["t"]) != before:
				_ring(_cocoon_c(it["slot"], it["caste"]), Castes.info(it["caste"])["accent"], 10.0)
			if before == 2 and not spun and stage_u(it["t"]) >= SPIN:
				_ring(_cocoon_c(it["slot"], it["caste"]), SILK.lightened(0.3), 12.0)
			if it["t"] >= HATCH_AT and it["player"]:
				hatching.emit(_cocoon_c(it["slot"], it["caste"]))
			continue
		# hatch timeline (seed brood hatches a bit faster: nobody is watching it closely)
		var h0: float = it["h"]
		it["h"] += dt * (1.0 if it["player"] else 1.6)
		var h: float = it["h"]
		var cc := _cocoon_c(it["slot"], it["caste"])
		var rr := cocoon_r(it["caste"])
		if h0 < H_TREMBLE and h >= H_TREMBLE:
			_dust(cc + Vector2(0, rr.y), 5, SILK)
		if h0 < H_CRACK and h >= H_CRACK:
			_flakes(cc + Vector2(-rr.x * 0.3, -rr.y), 8)
		if h0 < H_PEEL and h >= H_PEEL:
			_flakes(cc + Vector2(-rr.x * 0.8, -rr.y * 0.3), 6)
		if h >= H_OUT:
			items.remove_at(i)
			_spawn_adult(it)
	for i in range(_holding.size() - 1, -1, -1):
		var hd: Array = _holding[i]
		var ant: Ant = hd[0]
		var mk: CasteMarker = hd[1]
		hd[2] -= dt
		if not is_instance_valid(ant):
			_holding.remove_at(i)
			continue
		var u: float = clampf(hd[2] / hd[3], 0.0, 1.0)
		if mk != null:
			mk.callow = u
			# shudders the silk off while colour floods in from the head back
			ant.heading = Vector2.from_angle(PI + sin(hd[2] * 22.0) * 0.12 * u)
		elif ant is ColonyAnt:
			(ant as ColonyAnt).tint = Color(1, 1, 1).lerp(Color(1.7, 1.55, 1.3), u)   # pale callow, darkening
		if randf() < dt * 10.0 * u:
			_fx.append({"p": ant.position + Vector2(randf_range(-8, 8), -randf_range(2, 9)), "v": Vector2(randf_range(-8, 8), randf_range(4, 14)),
				"life": randf_range(0.5, 0.9), "c": PALE, "s": randf_range(0.4, 0.8)})
		if hd[2] <= 0.0:
			_holding.remove_at(i)
			if mk != null:
				mk.callow = 0.0
			var acc: Color = Castes.info(ant.caste)["accent"]
			_ring(ant.position + Vector2(0, 1), acc, 15.0)
			_ring(ant.position + Vector2(0, 1), Color(1, 1, 1, 0.8), 9.0)
			ant.z_as_relative = true
			ant.z_index = 0
			if Game.nav != null and mk != null:
				ant.go_to(exit_cell, Game.nav)
			emerged.emit(ant)
	for sh in _shells:
		sh["t"] += dt
	_shells = _shells.filter(func(sh): return sh["t"] < 6.0)
	for i in range(_fx.size() - 1, -1, -1):
		var f := _fx[i]
		f["v"] += Vector2(0, 70) * dt
		f["v"] *= 1.0 - dt * 2.0
		f["p"] += f["v"] * dt
		f["life"] -= dt
		if f["life"] <= 0.0:
			_fx.remove_at(i)
	for i in range(_rings.size() - 1, -1, -1):
		_rings[i]["t"] += dt
		if _rings[i]["t"] > 0.6:
			_rings.remove_at(i)
	if not RedrawPace.on_screen(self, Rect2(dome_c - Vector2(dome_r.x + 30.0, dome_r.y + 60.0), Vector2(dome_r.x * 2.0 + 60.0, dome_r.y + 90.0))):
		return
	# breathing and growing are slow; laying, hatching and a fresh adult get every frame
	if _queen_pace.due(_lay_pulse > 0.0, 200):
		_queen.queue_redraw()
	var lively := not (_fx.is_empty() and _rings.is_empty() and _holding.is_empty())
	for it in items:
		lively = lively or it["lay"] < 1.0 or it["h"] > 0.0
	if _pace.due(false, 33 if lively else RedrawPace.CALM_MS):
		queue_redraw()

func _ring(p: Vector2, col: Color, r: float) -> void:
	_rings.append({"p": p, "c": col, "r": r, "t": 0.0})

func _dust(p: Vector2, n: int, col: Color) -> void:
	for k in n:
		_fx.append({"p": p + Vector2(randf_range(-6, 6), 0), "v": Vector2(randf_range(-14, 14), -randf_range(6, 16)),
			"life": randf_range(0.4, 0.8), "c": col, "s": randf_range(0.5, 1.0)})

func _flakes(p: Vector2, n: int) -> void:
	for k in n:
		_fx.append({"p": p + Vector2(randf_range(-4, 4), randf_range(-2, 2)), "v": Vector2.from_angle(-PI * randf()) * randf_range(10, 26),
			"life": randf_range(0.7, 1.2), "c": SILK.lightened(randf_range(0.0, 0.3)), "s": randf_range(0.5, 1.1)})

func _clear_shell(slot: int) -> void:
	_shells = _shells.filter(func(sh): return sh["slot"] != slot)

## Real seconds until this egg is grown (at the game speed the player chose).
func seconds_left(it: Dictionary) -> float:
	var full := float(Castes.info(it["caste"])["brood_time"]) / (speed * boost * float(it.get("boost", 1.0)))
	return ((1.0 - float(it["lay"])) * LAY_TIME + (1.0 - float(it["t"])) * full) / GameSettings.speed()

## Where the freshly hatched adult stands: on the floor just in front (door side) of its cocoon.
func _out_pos(it: Dictionary) -> Vector2:
	var rr := cocoon_r(it["caste"])
	return Vector2(slots[it["slot"]].x - rr.x * 1.25, floor_y - 5.5)

func _spawn_adult(it: Dictionary) -> void:
	var caste: String = it["caste"]
	_shells.append({"slot": it["slot"], "caste": caste, "t": 0.0})
	var p := _out_pos(it)
	var ant: Ant
	var mk: CasteMarker = null
	if spawn_hook.is_valid():
		var at := WorldData.pos_to_cell(p)
		if Game.nav != null and not Game.nav.is_walkable(at):
			at = exit_cell
		ant = spawn_hook.call(caste, at)
	else:
		ant = Ant.new()
		Castes.apply(ant, caste)
		mk = CasteMarker.new()
		mk.callow = 1.0
		ant.add_child(mk)
		ants_parent.add_child(ant)
		ant.place(WorldData.pos_to_cell(p))
		ant.position = p
		ant.heading = Vector2.LEFT
		ant.z_as_relative = false
		ant.z_index = 6
	var dur := CALLOW_TIME if it["player"] else 0.5
	_holding.append([ant, mk, dur, dur])
	Game.emit_event("ant_emerged", {"caste": caste})
	callow.emit(ant)

# --- drawing -------------------------------------------------------------------------------------

func _zoom() -> float:
	return maxf(0.5, get_viewport().get_canvas_transform().get_scale().x)

func _dome_pts(grow: float, n := 40) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n + 1:
		var a := PI + PI * i / n
		pts.append(dome_c + Vector2(cos(a) * (dome_r.x + grow), sin(a) * (dome_r.y + grow)))
	return pts

func _draw_static() -> void:
	var b := ShapeBatch.new(_room)
	_draw_room(b)
	for i in slots.size():
		_draw_niche(b, slots[i])
	b.flush()

func _draw() -> void:
	_b = ShapeBatch.new(self)
	# clutch of spare eggs between the queen's forelegs
	for k in 6:
		_egg(queen_ground + Vector2(-26 + k * 2.4 - (k / 3) * 1.2, -2.4 - (k % 3) * 1.8 - (k / 3) * 0.6), 0.72, 0.0)
	for sh in _shells:
		_draw_shell(sh)
	for it in items:
		_draw_item(it)
	for f in _fx:
		_b.draw_circle(f["p"], f["s"], Color(f["c"], clampf(f["life"] * 2.0, 0.0, 1.0)))
	for rg in _rings:
		var u: float = rg["t"] / 0.6
		_b.draw_arc(rg["p"], rg["r"] * (0.3 + u), 0, TAU, 28, Color(rg["c"], (1.0 - u) * rg["c"].a), 1.4, true)
	_b.flush()
	var tr := tracked()
	if not tr.is_empty():
		_draw_label(tr)

## Room: warm interior, plastered clay lining (open at the door), silk swags, packed floor.
func _draw_room(on: ShapeBatch) -> void:
	var inner := _dome_pts(0.0)
	var room := inner.duplicate()
	room.append(dome_c + Vector2(dome_r.x, 0))
	on.draw_colored_polygon(room, Color(0.16, 0.105, 0.075))
	# brood warmth: soft glow pooled over the niches and the queen
	for k in 7:
		var r := dome_r.x * (0.95 - k * 0.11)
		on.draw_colored_polygon(_glow_pts(dome_c + Vector2(10, -4), r, dome_r.y * (0.95 - k * 0.11)), Color(1.0, 0.68, 0.38, 0.045))
	# lining: thick plaster band outside the dome curve, skipping the door on the lower left
	var band_out := _dome_pts(9.0)
	var band_in := _dome_pts(-1.0)
	var col_out := Color(0.36, 0.23, 0.14)
	var col_in := Color(0.6, 0.42, 0.27)
	for i in band_in.size() - 1:
		var a := band_in[i]
		if a.x < dome_c.x and a.y > floor_y - door_h:
			continue
		var quad := PackedVector2Array([band_out[i], band_out[i + 1], band_in[i + 1], band_in[i]])
		on.draw_colored_polygon(quad, col_out.lerp(col_in, 0.25 + 0.2 * sin(i * 1.7)))
	var rim := PackedVector2Array()
	var edge := PackedVector2Array()
	for i in band_in.size():
		if band_in[i].x < dome_c.x and band_in[i].y > floor_y - door_h:
			continue
		rim.append(band_in[i])
		edge.append(band_out[i])
	on.draw_polyline(edge, Color(0.2, 0.12, 0.07, 0.9), 1.6, true)
	on.draw_polyline(rim, col_in.lightened(0.25), 1.4, true)
	# trowel marks pressed into the plaster
	for i in range(3, band_in.size() - 3, 3):
		var a := band_in[i]
		if a.x < dome_c.x and a.y > floor_y - door_h - 6:
			continue
		var nrm := (band_out[i] - band_in[i]).normalized()
		var tg := Vector2(-nrm.y, nrm.x)
		var m := band_in[i].lerp(band_out[i], 0.5)
		on.draw_line(m - tg * 2.5, m + tg * 2.5 + nrm, Color(0.25, 0.15, 0.09, 0.6), 0.8, true)
	# silk swags strung across the upper corners
	for s in [-1.0, 1.0]:
		var a := dome_c + Vector2(s * dome_r.x * 0.82, -dome_r.y * 0.5)
		var b := dome_c + Vector2(s * dome_r.x * 0.4, -dome_r.y * 0.93)
		for k in 3:
			var sag := 5.0 + k * 3.0
			var pts := PackedVector2Array()
			for j in 9:
				var u := j / 8.0
				pts.append(a.lerp(b, u) + Vector2(0, sin(u * PI) * sag))
			on.draw_polyline(pts, Color(1, 0.95, 0.85, 0.16), 0.6, true)
	# packed floor: a lighter trodden band with silk bedding
	var fl := Rect2(dome_c.x - dome_r.x - 2, floor_y - 0.5, dome_r.x * 2 + 4, 4.5)
	on.draw_rect(fl, Color(0.55, 0.38, 0.24))
	on.draw_line(Vector2(fl.position.x, floor_y - 0.3), Vector2(fl.end.x, floor_y - 0.3), Color(0.82, 0.66, 0.46), 1.0)
	on.draw_rect(Rect2(fl.position.x, fl.end.y, fl.size.x, 2.5), Color(0.3, 0.19, 0.11, 0.7))

func _glow_pts(c: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 21:
		var a := PI + PI * i / 20.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

## A brood niche: a cup scooped out of the floor, lined with silk.
func _draw_niche(on: ShapeBatch, g: Vector2) -> void:
	var w := 15.0
	var d := 7.5
	var pts := PackedVector2Array()
	for k in 17:
		var a := PI * k / 16.0
		pts.append(g + Vector2(cos(a) * w, sin(a) * d - 0.5))
	on.draw_colored_polygon(pts, Color(0.12, 0.075, 0.05))
	var inner := PackedVector2Array()
	for k in 17:
		var a := PI * k / 16.0
		inner.append(g + Vector2(cos(a) * (w - 1.5), sin(a) * (d - 1.6) - 0.5))
	on.draw_polyline(inner, Color(0.9, 0.82, 0.66, 0.35), 0.8, true)   # silk bedding
	on.draw_polyline(pts, Color(0.72, 0.52, 0.32), 1.0, true)          # lit lip of the cut
	# little spoil crumbs heaped either side of the cut
	for s in [-1.0, 1.0]:
		on.draw_circle(g + Vector2(s * (w + 1.5), -0.8), 1.4, Color(0.6, 0.42, 0.26))
		on.draw_circle(g + Vector2(s * (w + 3.5), -0.4), 0.9, Color(0.52, 0.36, 0.22))

func _draw_queen() -> void:
	var pulse := _lay_pulse
	var art := AntArt.QUEEN_ART.duplicate()
	art["gaster"] = art["gaster"] * (1.0 + 0.12 * sin(pulse * PI * 3.0) * pulse)
	# soft rim of light so her dark body separates from the chamber
	var b := ShapeBatch.new(_queen)
	AntArt.draw_profile(b, queen_ground + Vector2(0, 0.5), 10.8, art, Color(1, 0.8, 0.5, 0.35), Color(1, 0.8, 0.5, 0.35), "queen", _t, 1.0, Color.BLACK, -1.0, true)
	AntArt.draw_profile(b, queen_ground, 10.0, art, Color("7a321c"), Color("e8b04a"), "queen", _t, 1.0, Color.BLACK, -1.0, true)
	b.flush()

func _egg(p: Vector2, s: float, wob: float) -> void:
	var pts := AntArt.ellipse_pts(p, 3.2 * s, 2.3 * s, wob, 14)
	_b.draw_colored_polygon(pts, Color(0.97, 0.95, 0.88))
	_b.draw_circle(p + Vector2(-0.9, -0.7) * s, 0.7 * s, Color(1, 1, 1, 0.9))
	pts.append(pts[0])
	_b.draw_polyline(pts, Color(0.7, 0.6, 0.45, 0.6), 0.4, true)

func _draw_item(it: Dictionary) -> void:
	var g: Vector2 = slots[it["slot"]]
	if it["lay"] < 1.0:
		# egg flicked from the queen's abdomen tip in an arc over her back into the niche
		var u: float = it["lay"]
		var from := queen_ground + Vector2(22, -6)
		var e := u * u * (3.0 - 2.0 * u)
		var p := from.lerp(g + Vector2(0, -2.5), e) + Vector2(0, -sin(e * PI) * 26.0)
		_egg(p, 1.0, u * 8.0)
		_b.draw_circle(p, 4.0, Color(1, 0.95, 0.8, 0.15))
		return
	var t: float = it["t"]
	var st := stage_of(t)
	var u := stage_u(t)
	var caste: String = it["caste"]
	if t >= HATCH_AT:
		_draw_hatch(it)
		return
	match st:
		0:
			_egg(g + Vector2(0, -2.5), 1.0 + u * 0.25, sin(_t * 2.0 + it["slot"]) * 0.06)
		1:
			_larva(g, lerpf(0.55, 1.0, u), it["slot"], caste)
		2:
			if u < SPIN:
				# the larva straightens out and wraps itself in silk; strands thicken into a cocoon
				var k := u / SPIN
				_larva(g, 1.0, it["slot"], caste, k)
				_cocoon(_cocoon_c(it["slot"], caste), cocoon_r(caste), caste, 0.0, k)
			else:
				var ripe := (u - SPIN) / (1.0 - SPIN)
				_cocoon(_cocoon_c(it["slot"], caste), cocoon_r(caste), caste, 0.0, 1.0, ripe)

## Pale C-shaped grub; `straight` 0..1 uncurls it while it spins.
func _larva(g: Vector2, s: float, slot: int, caste: String, straight := 0.0) -> void:
	var rr := cocoon_r(caste) * s
	var c := g + Vector2(0, -rr.y * 0.55)
	var wig := sin(_t * 3.5 + slot * 1.7) * 0.2 * (1.0 - straight)
	var body := Color(0.96, 0.92, 0.8)
	var n := 8
	for i in n:
		var v := float(i) / (n - 1)
		var a := lerpf(PI * 0.2, PI * 1.75, v) + wig
		var curled := c + Vector2(cos(a) * rr.x * 0.55, sin(a) * rr.y * 0.9)
		var flat := c + Vector2(lerpf(-rr.x * 0.75, rr.x * 0.75, v), 0)
		var p := curled.lerp(flat, straight)
		var rad := rr.y * (0.62 - 0.05 * absf(i - 4.5))
		_b.draw_circle(p, rad, body.darkened(0.07 * (i % 2)))
	var head := c + Vector2(cos(PI * 0.2 + wig) * rr.x * 0.55, sin(PI * 0.2 + wig) * rr.y * 0.9).lerp(c + Vector2(-rr.x * 0.82, 0), straight)
	_b.draw_circle(head, rr.y * 0.38, Color(0.78, 0.6, 0.4))
	_b.draw_circle(c + Vector2(-rr.x * 0.1, -rr.y * 0.45), rr.y * 0.2, Color(1, 1, 1, 0.45))

func _cocoon_poly(cc: Vector2, rr: Vector2, a0: float, a1: float, n := 18) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n + 1:
		var a := lerpf(a0, a1, float(i) / n)
		# slightly egg-shaped: fuller at the head end (-x)
		var bulge := 1.0 + 0.08 * -cos(a)
		pts.append(cc + Vector2(cos(a) * rr.x, sin(a) * rr.y * bulge))
	return pts

## Opaque papery cocoon. spin < 1 = still being spun (see-through strands), ripe darkens it slightly.
func _cocoon(cc: Vector2, rr: Vector2, caste: String, rot: float, spin := 1.0, ripe := 0.0) -> void:
	var acc: Color = Castes.info(caste)["accent"]
	var base := SILK.lerp(acc, 0.12).darkened(ripe * 0.12)
	_b.draw_set_transform(cc, rot)
	var o := Vector2.ZERO
	if spin < 1.0:
		# loose silk strands wrapping around, gradually closing up
		for k in int(4 + spin * 14):
			var a := k * 2.39996
			var p0 := Vector2(cos(a) * rr.x, sin(a) * rr.y)
			var p1 := Vector2(cos(a + 2.2) * rr.x * 0.9, sin(a + 2.2) * rr.y)
			_b.draw_line(p0, p1, Color(SILK.lightened(0.2), 0.5), 0.5, true)
		var shell := _cocoon_poly(o, rr, 0.0, TAU, 28)
		_b.draw_colored_polygon(shell, Color(base, spin * spin))
		_b.draw_set_transform(Vector2.ZERO)
		return
	var shell := _cocoon_poly(o, rr, 0.0, TAU, 28)
	_b.draw_colored_polygon(shell, base.darkened(0.18))
	# lit upper body and shadowed belly give it volume
	_b.draw_colored_polygon(_cocoon_poly(o + Vector2(-rr.x * 0.04, -rr.y * 0.16), rr * Vector2(0.9, 0.74), 0.0, TAU, 24), base)
	_b.draw_colored_polygon(_cocoon_poly(o + Vector2(-rr.x * 0.18, -rr.y * 0.48), rr * Vector2(0.5, 0.22), 0.0, TAU, 16), base.lightened(0.28))
	# papery silk fibres running along the length
	for k in 3:
		var y := (k - 1) * rr.y * 0.42
		var pts := PackedVector2Array()
		var span := rr.x * sqrt(maxf(0.0, 1.0 - pow(y / rr.y, 2))) * 0.85
		for j in 7:
			var v := j / 6.0
			pts.append(Vector2(lerpf(-span, span, v), y + sin(v * PI) * rr.y * 0.1 * (k - 1)))
		_b.draw_polyline(pts, Color(base.darkened(0.3), 0.5), 0.45, true)
	# meconium: the dark spot at the tail end every real ant cocoon has
	_b.draw_colored_polygon(AntArt.ellipse_pts(Vector2(rr.x * 0.8, rr.y * 0.1), rr.x * 0.14, rr.y * 0.32, 0.0, 12), Color(0.3, 0.2, 0.13, 0.85))
	shell.append(shell[0])
	_b.draw_polyline(shell, SILK_DARK, 0.6, true)
	_b.draw_set_transform(Vector2.ZERO)

## Hatch: tremble -> crack runs along the back -> lid peels open -> pale adult pushes out.
func _draw_hatch(it: Dictionary) -> void:
	var caste: String = it["caste"]
	var d := Castes.info(caste)
	var h: float = it["h"]
	var cc := _cocoon_c(it["slot"], caste)
	var rr := cocoon_r(caste)
	var acc: Color = d["accent"]
	var base := SILK.lerp(acc, 0.12).darkened(0.12)
	var trem := clampf(h / H_TREMBLE, 0.0, 1.0)
	var shake := 1.0 - clampf((h - H_PEEL) / 0.4, 0.0, 1.0) if GameSettings.motion else 0.0
	var rot := (sin(_t * 41.0) * 0.07 + sin(_t * 23.0) * 0.04) * trem * shake
	var jx := sin(_t * 57.0) * 0.6 * trem * shake
	cc += Vector2(jx, -absf(sin(_t * 19.0)) * 0.8 * trem * shake)
	var crack := clampf((h - H_TREMBLE) / (H_CRACK - H_TREMBLE), 0.0, 1.0)
	var peel := clampf((h - H_CRACK) / (H_PEEL - H_CRACK), 0.0, 1.0)
	peel = 1.0 - pow(1.0 - peel, 2.0)
	var out := clampf((h - H_PEEL + 0.15) / (H_OUT - H_PEEL + 0.15), 0.0, 1.0)
	if peel <= 0.0:
		_cocoon(cc, rr, caste, rot, 1.0, 1.0)
		if crack > 0.0:
			_crack_line(cc, rr, rot, crack)
		return
	# opened: dark hollow, the adult, the lower shell in front of it, and the peeled-back lid
	_b.draw_set_transform(cc, rot)
	var o := Vector2.ZERO
	var cut := -rr.y * 0.12
	_b.draw_colored_polygon(_cocoon_poly(o, rr * 0.94, 0.0, TAU, 24), Color(0.22, 0.15, 0.09))
	_b.draw_set_transform(Vector2.ZERO)
	_draw_emerging(it, cc, rr, out)
	_b.draw_set_transform(cc, rot)
	var lower := _cocoon_poly(o, rr, asin(clampf(cut / rr.y, -1, 1)), PI - asin(clampf(cut / rr.y, -1, 1)), 18)
	_b.draw_colored_polygon(lower, base.darkened(0.1))
	_b.draw_colored_polygon(_cocoon_poly(o + Vector2(0, rr.y * 0.2), rr * Vector2(0.8, 0.45), 0.2, PI - 0.2, 12), base.darkened(0.25))
	_b.draw_polyline(lower, SILK_DARK, 0.6, true)
	# torn ragged edge along the cut
	var rag := PackedVector2Array()
	for j in 9:
		var x := lerpf(-rr.x * 0.95, rr.x * 0.95, j / 8.0)
		rag.append(Vector2(x, cut + (0.7 if j % 2 == 0 else -0.5)))
	_b.draw_polyline(rag, SILK.lightened(0.35), 0.7, true)
	_b.draw_colored_polygon(AntArt.ellipse_pts(Vector2(rr.x * 0.8, rr.y * 0.25), rr.x * 0.13, rr.y * 0.25, 0.0, 10), Color(0.3, 0.2, 0.13, 0.85))
	# the lid hinges at the tail end and swings up and back
	var hinge := Vector2(rr.x * 0.82, cut)
	var lid := _cocoon_poly(o, rr, PI + asin(clampf(-cut / rr.y, -1, 1)), TAU - asin(clampf(-cut / rr.y, -1, 1)), 16)
	var xf := Transform2D(peel * 2.05, hinge) * Transform2D(0.0, -hinge)
	var lp := xf * lid
	var inside := peel > 0.45
	_b.draw_colored_polygon(lp, base.lightened(0.15) if inside else base)
	if inside:
		_b.draw_colored_polygon(xf * _cocoon_poly(o + Vector2(0, -rr.y * 0.1), rr * Vector2(0.82, 0.55), PI + 0.3, TAU - 0.3, 10), Color(0.92, 0.86, 0.74))
	lp.append(lp[0])
	_b.draw_polyline(lp, SILK_DARK, 0.6, true)
	# silk threads stretched between lid and shell, snapping as it opens
	if peel < 0.9:
		for k in 3:
			var a := Vector2(-rr.x * (0.7 - k * 0.25), cut)
			var b := xf * (a + Vector2(0, -0.5))
			_b.draw_line(a, b, Color(1, 0.97, 0.9, 0.7 * (1.0 - peel)), 0.4, true)
	_b.draw_set_transform(Vector2.ZERO)

func _crack_line(cc: Vector2, rr: Vector2, rot: float, k: float) -> void:
	_b.draw_set_transform(cc, rot)
	var cut := -rr.y * 0.12
	var pts := PackedVector2Array()
	var n := 12
	for j in int(ceil(n * k)) + 1:
		var v := minf(float(j) / n, k)
		var x := lerpf(-rr.x * 0.98, rr.x * 0.8, v)
		pts.append(Vector2(x, cut + (1.0 if j % 2 == 0 else -1.0) * 0.9 - sin(v * PI) * 0.6))
	if pts.size() >= 2:
		_b.draw_polyline(pts, Color(1, 0.96, 0.85, 0.8), 1.6, true)
		_b.draw_polyline(pts, Color(0.18, 0.1, 0.06), 0.8, true)
	_b.draw_set_transform(Vector2.ZERO)

## The adult inside: curled in the cocoon, then pushing out head-first onto the floor, pale.
func _draw_emerging(it: Dictionary, cc: Vector2, rr: Vector2, out: float) -> void:
	var caste: String = it["caste"]
	var d := Castes.info(caste)
	var art := AntArt.art_for(caste)
	var span := AntArt.span_x(art)
	var full: float = CasteMarker.SCALE * float(d.get("size", 1.0))
	var e := out * out * (3.0 - 2.0 * out)
	var sc := full * lerpf(0.84, 1.0, e)
	var stand := _out_pos(it)
	# CasteMarker draws a left-facing ant with its ground point offset by cx from the ant position
	var cx := (span.x + span.y) * 0.5 * full
	var from := Vector2(cc.x + cx * 0.3, cc.y + rr.y * 0.55)
	var to := stand + Vector2(cx, 5.5)
	var p := from.lerp(to, e) + Vector2(0, -sin(e * PI) * 3.0)
	var wr := GameSettings.wave(_t * 26.0) * 0.6 * (1.0 - e)
	var gait := (_t * 9.0) if out > 0.05 and out < 0.98 else -1.0
	AntArt.draw_profile(_b, p + Vector2(0, 0.5), sc * 1.12, art, Color(1, 0.9, 0.7, 0.3), Color(1, 0.9, 0.7, 0.3), caste, _t, 1.0, Color.BLACK, gait, true)
	AntArt.draw_profile(_b, p + Vector2(wr, 0), sc, art, PALE, PALE.lerp(d["accent"], 0.25), caste, _t * 3.0, 1.0, Color.BLACK, gait, true)

func _draw_shell(sh: Dictionary) -> void:
	var caste: String = sh["caste"]
	var cc := _cocoon_c(sh["slot"], caste)
	var rr := cocoon_r(caste)
	var a := clampf((6.0 - sh["t"]) / 1.5, 0.0, 1.0)
	var base := SILK.darkened(0.15)
	var cut := -rr.y * 0.12
	_b.draw_set_transform(cc, 0.0)
	var lower := _cocoon_poly(Vector2.ZERO, rr, asin(clampf(cut / rr.y, -1, 1)), PI - asin(clampf(cut / rr.y, -1, 1)), 18)
	_b.draw_colored_polygon(lower, Color(base, a))
	_b.draw_polyline(lower, Color(SILK_DARK, a), 0.6, true)
	var hinge := Vector2(rr.x * 0.82, cut)
	var lid := _cocoon_poly(Vector2.ZERO, rr, PI + asin(clampf(-cut / rr.y, -1, 1)), TAU - asin(clampf(-cut / rr.y, -1, 1)), 16)
	var lp := (Transform2D(2.05, hinge) * Transform2D(0.0, -hinge)) * lid
	_b.draw_colored_polygon(lp, Color(base, a))
	lp.append(lp[0])
	_b.draw_polyline(lp, Color(SILK_DARK, a), 0.6, true)
	_b.draw_set_transform(Vector2.ZERO)

func _draw_label(it: Dictionary) -> void:
	var g: Vector2 = slots[it["slot"]]
	var z := _zoom()
	var s := 1.0 / z
	var name: String = Castes.display_name(it["caste"])
	var label := "%s %s" % [name, BroodChamber.stage_name(it).to_lower()]
	if it["t"] >= HATCH_AT:
		# the cocoon first stirs; "hatching!" only once the shell actually starts to split
		label = "%s hatching!" % name if float(it["h"]) >= H_TREMBLE * 0.85 else "%s stirring..." % name
	var w := UiKit.text_width(label, UiType.BODY, true) + 64.0
	# (left of the depth strip and its padlocks)
	var edge := (get_canvas_transform().affine_inverse() * Vector2(get_viewport_rect().size.x - 72.0 - w * 0.5, 0.0)).x - global_position.x
	var top := Vector2(maxf(minf(g.x + 10.0, edge), g.x - w * 0.5 * s), floor_y - 14.0 - 92.0 * s)
	draw_set_transform(top, 0.0, Vector2(s, s))
	UiKit.panel(self, Rect2(-w * 0.5, -26, w, 46), Color(0.1, 0.07, 0.05, 0.88), UiShape.PILL, Castes.info(it["caste"])["accent"], 2)
	AntArt.draw_badge(self, Vector2(-w * 0.5 + 24, -3), it["caste"], 14)
	UiKit.text(self, Vector2(-w * 0.5 + 44, 5), label, UiType.BODY, Color(1, 0.95, 0.85), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	var p: float = it["t"] if it["lay"] >= 1.0 else 0.0
	UiKit.panel(self, Rect2(-w * 0.5 + 10, 24, w - 20, 8), Color(0, 0, 0, 0.6), UiShape.PILL)
	UiKit.panel(self, Rect2(-w * 0.5 + 10, 24, (w - 20) * p, 8), Castes.info(it["caste"])["accent"], UiShape.PILL)
	draw_set_transform(Vector2.ZERO)
