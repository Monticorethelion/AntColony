class_name FungusGarden
extends Node2D
## Fungus gardens: every FUNGUS tile with open air above is a bed. A bed's crop only grows while an ant
## has tended it recently (tend()), and when ripe it is harvested into Game.resources["fungus"] and
## regrows from a stub. Draws mushroom crops, mycelium and harvest pop-ups.

signal harvested(cell: Vector2i, amount: int)

const GROW_PER_SEC := 0.22    ## growth per second while tended (about 4.5 s to ripen)
const TEND_MEMORY := 2.5      ## seconds a bed keeps growing after an ant stops tending it
const YIELD := 1

var world: WorldData
var speed := 1.0              ## demo acceleration
var beds := {}                ## Vector2i -> {"g": growth 0..1, "tend": seconds left}
var _pops: Array[Dictionary] = []
var _t := 0.0

func setup(wd: WorldData) -> void:
	world = wd
	beds.clear()
	for y in wd.height:
		for x in wd.width:
			_check(Vector2i(x, y))
	wd.tile_changed.connect(func(c: Vector2i):
		_check(c)
		_check(c + Vector2i(0, 1)))
	queue_redraw()

func _check(c: Vector2i) -> void:
	var is_bed := world.get_tile(c) == Tiles.FUNGUS and world.is_open(c + Vector2i(0, -1))
	if is_bed and not beds.has(c):
		beds[c] = {"g": 0.15 + BiomeView.hash01(c.x, c.y, 5) * 0.5, "tend": 0.0}
	elif not is_bed and beds.has(c):
		beds.erase(c)

## Cell an ant stands in to tend a bed.
static func stand_cell(bed: Vector2i) -> Vector2i:
	return bed + Vector2i(0, -1)

## Tending hook: call every frame an ant works a bed.
func tend(bed: Vector2i, dt: float) -> void:
	if not beds.has(bed):
		return
	beds[bed]["tend"] = TEND_MEMORY
	beds[bed]["g"] = minf(1.0, beds[bed]["g"] + 0.15 * dt * speed)  # direct care also helps a little

## Least-grown bed that nobody is tending right now, nearest first on ties.
func bed_needing_care(from: Vector2i, exclude: Array = []) -> Vector2i:
	var best := Vector2i(-1, -1)
	var score := INF
	for c in beds:
		if exclude.has(c):
			continue
		var b: Dictionary = beds[c]
		var s: float = b["g"] * 10.0 + (5.0 if b["tend"] > 0.5 else 0.0) + Vector2(c - from).length() * 0.05
		if s < score:
			score = s
			best = c
	return best

func _process(dt: float) -> void:
	_t += dt
	for c in beds:
		var b: Dictionary = beds[c]
		if b["tend"] > 0.0:
			b["tend"] -= dt
			b["g"] += GROW_PER_SEC * dt * speed
			if b["g"] >= 1.0:
				b["g"] = 0.12
				Game.add_res("fungus", YIELD)
				Game.emit_event("fungus_harvest", {"cell": c})
				harvested.emit(c, YIELD)
				_pops.append({"p": WorldData.cell_to_pos(c) + Vector2(0, -14), "t": 0.0})
	for i in range(_pops.size() - 1, -1, -1):
		_pops[i]["t"] += dt
		if _pops[i]["t"] > 1.4:
			_pops.remove_at(i)
	queue_redraw()

func _draw() -> void:
	var ts := float(Tiles.TILE_SIZE)
	for c in beds:
		var b: Dictionary = beds[c]
		var g: float = b["g"]
		var top := Vector2(c.x * ts, c.y * ts)
		var tended: bool = b["tend"] > 0.0
		# mycelium glow on tended beds
		if tended:
			draw_rect(Rect2(top + Vector2(0, -1), Vector2(ts, 2)), Color(0.95, 1.0, 0.7, 0.35 + 0.15 * sin(_t * 6.0 + c.x)))
		# three mushrooms per bed, staggered sizes
		for k in 3:
			var hk := BiomeView.hash01(c.x, c.y, k + 9)
			var gk := clampf(g * (0.75 + hk * 0.5) - k * 0.08, 0.0, 1.0)
			if gk <= 0.02:
				continue
			var x := top.x + 2.0 + k * 4.0 + hk * 1.5
			var h := 2.0 + gk * 8.5
			var cap_r := 1.2 + gk * 3.3
			var sway := sin(_t * 1.5 + c.x * 0.7 + k) * 0.4 * gk
			var stem_top := Vector2(x + sway, top.y - h)
			draw_line(Vector2(x, top.y), stem_top, Color(0.92, 0.88, 0.74), maxf(1.0, cap_r * 0.45))
			var cap_col := Color("a7b452").lerp(Color("e3e27a"), gk)
			if g > 0.85:
				cap_col = cap_col.lerp(Color(1, 1, 0.75), 0.35 + 0.2 * sin(_t * 5.0 + k))
			draw_colored_polygon(_cap(stem_top, cap_r), cap_col)
			draw_circle(stem_top + Vector2(-cap_r * 0.3, -cap_r * 0.35), cap_r * 0.25, Color(1, 1, 0.9, 0.7))
		if g > 0.85:
			draw_circle(top + Vector2(ts * 0.5, -6), 8.0, Color(1, 1, 0.6, 0.08))
	for p in _pops:
		var t: float = p["t"]
		var a := clampf(1.6 - t * 1.3, 0.0, 1.0)
		var pos: Vector2 = p["p"] + Vector2(0, -t * 18.0)
		var s := 1.0 / maxf(0.5, get_viewport().get_canvas_transform().get_scale().x)
		draw_set_transform(pos, 0.0, Vector2(s, s))
		draw_circle(Vector2.ZERO, 20 * (0.6 + 0.4 * minf(1.0, t * 5.0)), Color(0.1, 0.12, 0.03, 0.55 * a))
		ResIcons.draw(self, "fungus", Vector2(-8, 0), 22, a)
		UiKit.text(self, Vector2(4, 9), "+%d" % YIELD, UiType.LEAD, Color(0.95, 1, 0.7, a), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
		draw_set_transform(Vector2.ZERO)

func _cap(c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 9:
		var a := PI + PI * i / 8.0
		pts.append(c + Vector2(cos(a) * r, sin(a) * r * 0.8))
	pts.append(c + Vector2(r * 0.6, r * 0.25))
	pts.append(c + Vector2(-r * 0.6, r * 0.25))
	return pts
