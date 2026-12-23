class_name JobsOverlay
extends Node2D
## World-space overlay for the jobs piece: dig designations (hatched), blocked tiles, claimed tiles
## with progress, build ghosts, loose spoil, the nest depot, the rally flag, job halos under ants and
## tethers from each worker to the tile it is working. Lines are batched per style.

var js: JobsSystem
var input: JobsInput            ## for the paint cursor (optional)
var scen: JobsScenario          ## optional: brood + raider burrow
var _born := {}                 ## cell -> time it was marked (pop-in animation)
var _t := 0.0
var _built := {}                ## cells walled by builders -> time built (brick pattern + flash)

const TS := Tiles.TILE_SIZE
const COL_DIG := Color("f2a33a")
const COL_BLOCK := Color("ff4d4d")
const COL_BUILD := Color("86d46b")

func setup(sys: JobsSystem) -> void:
	js = sys
	js.marks_changed.connect(_on_marks_changed)
	Game.event.connect(func(kind: String, data: Dictionary):
		if kind == "built":
			_built[data.cell] = _t)
	js.world.tile_changed.connect(func(c: Vector2i):
		if _built.has(c) and js.world.get_tile(c) != Tiles.BUILT_WALL:
			_built.erase(c))

func _on_marks_changed() -> void:
	for c in js.dig_marks:
		if not _born.has(c):
			_born[c] = _t
	for c in js.build_marks:
		if not _born.has(c):
			_born[c] = _t
	for c in _born.keys():
		if not js.dig_marks.has(c) and not js.build_marks.has(c):
			_born.erase(c)

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

func _visible_rect() -> Rect2:
	var xf := get_canvas_transform().affine_inverse()
	var vr := get_viewport_rect()
	return Rect2(xf * vr.position, Vector2.ZERO).expand(xf * vr.end).grow(TS * 2)

func _draw() -> void:
	if js == null:
		return
	var vis := _visible_rect()
	if scen:
		_draw_burrow()
		_draw_brood()
	_draw_depot()
	_draw_built(vis)
	_draw_dig_marks(vis)
	_draw_build_marks(vis)
	_draw_pickups(vis)
	_draw_flag()
	_draw_ants(vis)
	_draw_cursor()

func _cell_rect(c: Vector2i) -> Rect2:
	return Rect2(Vector2(c) * TS, Vector2(TS, TS))

func _pop(c: Vector2i) -> float:
	var age: float = _t - _born.get(c, -10.0)
	return clampf(1.0 - age / 0.3, 0.0, 1.0)

func _draw_dig_marks(vis: Rect2) -> void:
	var b := ShapeBatch.new(self)
	var hatch_live := PackedVector2Array()
	var hatch_wait := PackedVector2Array()
	var xs := PackedVector2Array()
	var pulse := 0.75 + 0.25 * GameSettings.wave(_t * 5.0)
	var cut := js.stranded()
	var cut_x := PackedVector2Array()
	for c in js.dig_marks:
		var r := _cell_rect(c)
		if not vis.has_point(r.position):
			continue
		var p := _pop(c)
		if p > 0.0:
			b.draw_rect(r.grow(p * 3.0), Color(1, 0.9, 0.6, 0.6 * p))
		if js.rejected.has(c):
			b.draw_rect(r, Color(COL_BLOCK, 0.28))
			b.draw_rect(r.grow(-0.5), Color(COL_BLOCK, 0.95), false, 1.2)
			xs.append_array([r.position + Vector2(3, 3), r.end - Vector2(3, 3),
				Vector2(r.end.x - 3, r.position.y + 3), Vector2(r.position.x + 3, r.end.y - 3)])
			continue
		if cut.has(c):
			# unreachable: no tunnel leads here - a cold grey-violet wash, dashed outline, small slashes
			b.draw_rect(r, Color(0.45, 0.4, 0.62, 0.42))
			_dashed_rect(r.grow(-0.5), Color(1.0, 0.45, 0.55, 0.75 + 0.25 * pulse), 1.2)
			cut_x.append_array([r.position + Vector2(3, r.size.y * 0.5), r.position + Vector2(r.size.x - 3, r.size.y * 0.5)])
			continue
		var claimed: bool = js.dig_claims.has(c)
		var frontier := claimed or js.is_frontier(c)
		var segs := hatch_live if frontier else hatch_wait
		# two diagonal hatch strokes per tile
		segs.append_array([Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.position.y),
			Vector2(r.position.x, r.position.y + TS * 0.5), Vector2(r.position.x + TS * 0.5, r.position.y),
			Vector2(r.position.x + TS * 0.5, r.end.y), Vector2(r.end.x, r.position.y + TS * 0.5)])
		if claimed:
			var hp := Tiles.hp(js.world.get_tile(c))
			var frac := clampf(js.world.damage[js.world.idx(c)] / hp, 0.0, 1.0) if hp > 0.0 else 0.0
			b.draw_rect(r, Color(COL_DIG, 0.25))
			b.draw_rect(Rect2(r.position.x + 1, r.end.y - 3, (TS - 2) * frac, 2), Color("fff1c4"))
			b.draw_rect(r.grow(-0.5), Color(UiColors.TEXT, 1.0), false, 1.4)
		elif frontier:
			b.draw_rect(r.grow(-0.5), Color(COL_DIG, 0.9 * pulse), false, 1.0)
		else:
			b.draw_rect(r.grow(-0.5), Color(COL_DIG, 0.35), false, 1.0)
	b.flush()
	if hatch_wait.size() > 0:
		draw_multiline(hatch_wait, Color(COL_DIG, 0.28), 1.0)
	if hatch_live.size() > 0:
		draw_multiline(hatch_live, Color(COL_DIG, 0.7), 1.0)
	if xs.size() > 0:
		draw_multiline(xs, Color("ffd0d0"), 1.6)
	if cut_x.size() > 0:
		draw_multiline(cut_x, Color(1.0, 0.75, 0.8, 0.8), 1.2)

func _draw_build_marks(vis: Rect2) -> void:
	for c in js.build_marks:
		var r := _cell_rect(c)
		if not vis.has_point(r.position):
			continue
		var p := _pop(c)
		var ok := js.build_supported(c)
		var prog: float = js.build_marks[c]
		var a := 0.95 if ok else 0.45
		draw_rect(r, Color(COL_BUILD, 0.14 if ok else 0.07))
		if prog > 0.0:
			var h := TS * prog
			draw_rect(Rect2(r.position.x, r.end.y - h, TS, h), Color(Tiles.BASE_COLOR[Tiles.BUILT_WALL], 0.9))
		var q := r.grow(-1.0 + p * 2.5)
		_dashed_rect(q, Color(COL_BUILD, a), 1.2)
		if p > 0.0:
			draw_rect(r.grow(p * 3.0), Color(0.8, 1, 0.7, 0.5 * p))

func _draw_built(vis: Rect2) -> void:
	var mortar := PackedVector2Array()
	for c in _built:
		var r := _cell_rect(c)
		if not vis.has_point(r.position):
			continue
		draw_rect(r, Color("b08458"))
		var h := TS * 0.5
		mortar.append_array([Vector2(r.position.x, r.position.y + h), Vector2(r.end.x, r.position.y + h),
			Vector2(r.position.x + TS * 0.5, r.position.y), Vector2(r.position.x + TS * 0.5, r.position.y + h),
			Vector2(r.position.x + 2, r.position.y + h), Vector2(r.position.x + 2, r.end.y),
			Vector2(r.end.x - 2, r.position.y + h), Vector2(r.end.x - 2, r.end.y)])
		draw_rect(r.grow(-0.5), Color("6e4a2c"), false, 1.0)
		var f := clampf(1.0 - (_t - float(_built[c])) / 0.4, 0.0, 1.0)
		if f > 0.0:
			draw_rect(r.grow(f * 4.0), Color(0.85, 1.0, 0.7, 0.7 * f))
	if mortar.size() > 0:
		draw_multiline(mortar, Color("7a5434"), 1.0)

func _dashed_rect(r: Rect2, col: Color, w: float) -> void:
	draw_dashed_line(r.position, Vector2(r.end.x, r.position.y), col, w, 2.5)
	draw_dashed_line(Vector2(r.end.x, r.position.y), r.end, col, w, 2.5)
	draw_dashed_line(r.end, Vector2(r.position.x, r.end.y), col, w, 2.5)
	draw_dashed_line(Vector2(r.position.x, r.end.y), r.position, col, w, 2.5)

func _draw_pickups(vis: Rect2) -> void:
	var per_cell := {}
	for it in Game.pickups.items:
		var c: Vector2i = it.cell
		var k: int = per_cell.get(c, 0)
		per_cell[c] = k + 1
		var base := WorldData.cell_to_pos(c) + Vector2(0, TS * 0.32)
		if not vis.has_point(base):
			continue
		if it.get("forage", false):
			_draw_crumb(base, it)
			continue
		var off := Vector2((k % 3 - 1) * 3.2, -int(k / 3) * 2.6)
		var col: Color = JobsDef.res_color(it.res)
		draw_circle(base + off, 2.6, Color(0, 0, 0, 0.55))
		draw_circle(base + off + Vector2(0, -0.3), 2.0, col)
		if it.claimed:
			draw_arc(base + off, 3.6, 0, TAU, 12, Color(JobsDef.COLOR[JobsDef.HAUL], 0.9), 0.8)

## Food the foragers found on the surface: a pale sugar crumb with a slow glint, so a forager's
## errand has a visible goal.
func _draw_crumb(base: Vector2, it: Dictionary) -> void:
	var p := base + Vector2(0, 0.6)
	var ph := fmod(_t * 0.7 + float(it.cell.x) * 0.37, 1.0)
	draw_circle(p + Vector2(0, 1.2), 3.6, Color(0, 0, 0, 0.35))
	draw_colored_polygon(PackedVector2Array([p + Vector2(-3.2, 0.8), p + Vector2(-1.6, -2.6), p + Vector2(2.2, -2.9),
		p + Vector2(3.4, 0.4), p + Vector2(0.4, 1.8)]), UiColors.TEXT)
	draw_colored_polygon(PackedVector2Array([p + Vector2(-1.6, -2.6), p + Vector2(2.2, -2.9), p + Vector2(0.6, -0.6)]), Color(1, 1, 1, 0.9))
	if ph < 0.25:
		var k := sin(ph / 0.25 * PI)
		var g := p + Vector2(1.2, -2.6)
		draw_line(g + Vector2(-3.5 * k, 0), g + Vector2(3.5 * k, 0), Color(UiColors.TEXT, 0.9 * k), 0.8)
		draw_line(g + Vector2(0, -3.5 * k), g + Vector2(0, 3.5 * k), Color(UiColors.TEXT, 0.9 * k), 0.8)
	if it.claimed:
		draw_arc(p, 5.0, 0, TAU, 14, Color(JobsDef.COLOR[JobsDef.HAUL], 0.6), 0.8)

func _draw_depot() -> void:
	var p := WorldData.cell_to_pos(js.depot) + Vector2(0, TS * 0.5)
	# a low mound with a warm glow: the nest store
	draw_circle(p, TS * 1.6, Color(1.0, 0.8, 0.4, 0.07))
	draw_colored_polygon(PackedVector2Array([p + Vector2(-11, 0), p + Vector2(-6, -4), p + Vector2(0, -5.5),
		p + Vector2(6, -4), p + Vector2(11, 0)]), Color("8a6440"))
	var stock := 0
	for r in Game.resources:
		stock += maxi(0, Game.resources[r])
	var n := mini(stock, 14)
	for i in n:
		var x := -8.0 + (i % 7) * 2.7
		var y := -2.5 - int(i / 7) * 2.4
		draw_circle(p + Vector2(x, y), 1.5, Color("d8b27a"))

func _draw_flag() -> void:
	_draw_haul_flag()
	if js.guard_flag == JobsSystem.NO_CELL:
		return
	var c := WorldData.cell_to_pos(js.guard_flag)
	# the shield wall the guards will form: one small post mark per guard slot, filled once a guard
	# stands on it (so the player sees the line being taken up)
	var gcol: Color = JobsDef.COLOR[JobsDef.GUARD]
	for a in js.ants:
		if a.job != JobsDef.GUARD:
			continue
		var p := js.guard_post(a)
		var pc := WorldData.cell_to_pos(p) + AntSurface.grip(p) * (TS * 0.5 - 1.0)
		var held: bool = js.brains[a].on_post()
		draw_circle(pc, 3.2, Color(gcol, 0.9 if held else 0.35))
		if not held:
			draw_arc(pc, 4.2, 0, TAU, 16, Color(gcol, 0.8), 1.0)
	_pennant(c, JobsDef.COLOR[JobsDef.GUARD], 0.0)

## The haul flag: a blue pennant with a sack, and a soft ring showing the "clear here first" zone.
func _draw_haul_flag() -> void:
	if js.haul_flag == JobsSystem.NO_CELL:
		return
	var col: Color = JobsDef.COLOR[JobsDef.HAUL]
	var c := WorldData.cell_to_pos(js.haul_flag)
	if js.brood.is_empty():
		draw_arc(c, JobsSystem.HAUL_FLAG_R * TS, 0, TAU, 56, Color(col, 0.22), 1.0)
	_pennant(c, col, 1.0)
	# a little bed where the brood will be laid
	if not js.brood.is_empty():
		draw_set_transform(c + Vector2(0, TS * 0.5), 0.0, Vector2(1.0, 0.25))
		draw_circle(Vector2.ZERO, TS * 2.2, Color(col, 0.18))
		draw_set_transform(Vector2.ZERO)

## A flag on a pole planted at cell centre c, sized to the ants (big ants, big flags), with a dark
## outline so it reads on any soil.
func _pennant(c: Vector2, col: Color, ph: float) -> void:
	var k := maxf(1.0, js.visual_scale)
	var base := c + Vector2(-2, TS * 0.5)
	var top := base + Vector2(0, -24) * k
	var w := sin(_t * 6.0 + ph) * 1.5 * k
	var cloth := PackedVector2Array([top, top + Vector2(13 * k, (3.5 * k) + w), top + Vector2(0, 9 * k)])
	draw_line(base, top, Color(0, 0, 0, 0.6), 3.2)
	draw_line(base, top, Color("efe4d0"), 1.6)
	var ol := cloth.duplicate()
	ol.append(cloth[0])
	draw_colored_polygon(cloth, col)
	draw_polyline(ol, Color(0, 0, 0, 0.55), 1.2)
	draw_circle(base, 2.2, Color("efe4d0"))

func _draw_ants(vis: Rect2) -> void:
	var tethers := PackedVector2Array()
	for a in js.ants:
		if not vis.has_point(a.position):
			continue
		var col: Color = JobsDef.COLOR[a.job]
		var b: JobsBrain = js.brains[a]
		# a job-coloured backlight hugging the body: drawn under the ant, it shows as a bright rim
		# around the dark body, so every ant stands off the dark soil in its job's colour
		var ca := a as ColonyAnt
		var s := ca.size if ca != null else 1.2
		var rot := ca.draw_rot() if ca != null else a.heading.angle()
		var rim := col if a.job != JobsDef.IDLE else Color("d8d0c4")
		# a crisp rim, not a glow: the body stays solid (no "ghost" bubble), the outline lifts it off
		# the dark soil. Workers get the job colour; idle ants a thin pale line.
		# Working ants carry their job in the body tint + one crew badge: no extra ring (rings, badges
		# and tints together smeared into stripes in a crowd). Only idle ants, untinted, get a faint
		# pale outline so they don't vanish into dark soil.
		if a.job == JobsDef.IDLE and b.helping == "":
			draw_set_transform(a.position, rot, Vector2(1.0, 0.5))
			draw_arc(Vector2(-0.6 * s, 0), 6.2 * s, 0, TAU, 24, Color(rim, 0.35), 1.2)
			draw_set_transform(Vector2.ZERO)
		if b.target != JobsSystem.NO_CELL and (not js.self_running or js.dig_marks.has(b.target) or js.build_marks.has(b.target)):
			tethers.append(a.position)
			tethers.append(WorldData.cell_to_pos(b.target))
	if tethers.size() > 0:
		for i in range(0, tethers.size(), 2):
			draw_dashed_line(tethers[i], tethers[i + 1], Color(UiColors.TEXT, 0.45), 0.8, 2.0)

func _draw_cursor() -> void:
	if input == null or input.cursor_alpha <= 0.0:
		return
	var col: Color = JobsDef.TOOL_COLOR.get(input.tool, Color.WHITE)
	var c := input.cursor_cell
	var r := _cell_rect(c).grow(2.0 if input.tool != JobsDef.TOOL_CANCEL else TS + 2.0)
	draw_rect(r, Color(col, 0.9 * input.cursor_alpha), false, 1.5)

func _draw_burrow() -> void:
	var p := WorldData.cell_to_pos(JobsStormLevel.BURROW) + Vector2(TS * 0.35, TS * 0.1)
	draw_set_transform(p, 0.0, Vector2(0.55, 1.0))
	draw_circle(Vector2.ZERO, TS * 0.9, Color("3a2716"))
	draw_circle(Vector2(1, 0), TS * 0.7, Color("0b0705"))
	draw_set_transform(Vector2.ZERO)
	for i in 5:
		draw_circle(p + Vector2(-TS * 0.6 - i * 1.6, TS * 0.42 - absf(i - 2.0) * 0.6), 1.3, Color("6b4a2b"))

const BROOD_S := 1.75   ## brood are drawn big: they are what the night is about

func _draw_brood() -> void:
	# a pale nursery bed under the brood pile, so the brood corner reads at a glance
	var cells: Array[Vector2i] = JobsStormLevel.BROOD_CELLS
	var bed0 := WorldData.cell_to_pos(cells[0]) + Vector2(-TS * 0.6, TS * 0.5)
	var bed1 := WorldData.cell_to_pos(cells[cells.size() - 1]) + Vector2(TS * 0.6, TS * 0.5)
	draw_set_transform((bed0 + bed1) * 0.5, 0.0, Vector2(1.0, 0.22))
	draw_circle(Vector2.ZERO, (bed1.x - bed0.x) * 0.55, Color(1.0, 0.92, 0.7, 0.16))
	draw_set_transform(Vector2.ZERO)
	draw_line(bed0 + Vector2(2, -0.5), bed1 + Vector2(-2, -0.5), Color("c9a86a"), 1.4)
	for b in scen.brood:
		if b.carrier != null:
			continue    # drawn in the hauler's jaws by JobsProps
		var p: Vector2 = b.pos
		var wet := clampf(js.water_at(b.cell) * 2.0, 0.0, 1.0)
		var S := BROOD_S
		if b.lost:
			draw_set_transform(p + Vector2(0, 1.2), 0.0, Vector2(1.6, 0.5) * S)
			draw_circle(Vector2.ZERO, 1.8, Color("4d4a44"))
			draw_set_transform(Vector2.ZERO)
			continue
		var tint := Color(1, 1, 1).lerp(Color(0.55, 0.65, 0.8), wet)
		var outline := Color(0.12, 0.08, 0.05, 0.95)
		match int(b.kind):
			0:   # egg
				draw_set_transform(p, 0.3, Vector2(0.8, 1.15) * S)
				draw_circle(Vector2.ZERO, 2.5, outline)
				draw_circle(Vector2.ZERO, 1.9, Color("e9e0c8") * tint)
				draw_circle(Vector2(-0.2, -0.2), 1.5, UiColors.TEXT * tint)
				draw_circle(Vector2(-0.6, -0.7), 0.5, Color(1, 1, 1))
				draw_set_transform(Vector2.ZERO)
			1:   # larva, curling
				var wv := sin(_t * 2.3 + b.ph) * 0.35
				var pts := PackedVector2Array()
				for k in 7:
					var a := -0.4 + k * 0.62 + wv
					pts.append(p + Vector2(cos(a), sin(a) * 0.9) * 2.4 * S)
				draw_polyline(pts, outline, 3.0 * S + 1.4, true)
				draw_polyline(pts, Color("d8c79c") * tint, 3.0 * S, true)
				draw_polyline(pts, Color("f3e9cc") * tint, 1.9 * S, true)
			_:   # pupa
				draw_set_transform(p, b.ph * 0.2, Vector2(1.5, 0.85) * S)
				draw_circle(Vector2.ZERO, 2.7, outline)
				draw_circle(Vector2.ZERO, 2.2, Color("c9a574") * tint)
				draw_circle(Vector2(-0.3, -0.4), 1.6, Color("e2c79a") * tint)
				draw_set_transform(Vector2.ZERO)
		if wet > 0.3:
			# air bubbles rising off drowning brood
			var k2 := fmod(_t * 1.5 + b.ph, 1.0)
			draw_arc(p + Vector2(sin(b.ph * 3.0) * 2.5, -4.0 - k2 * 9.0), 1.3, 0, TAU, 8, Color(0.85, 0.95, 1.0, 0.9 * (1.0 - k2)), 0.8)
