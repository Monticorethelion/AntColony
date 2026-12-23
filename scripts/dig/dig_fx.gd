class_name DigFx
extends Node2D
## Dig juice. Listens to WorldData + Game events and spawns lightweight custom particles (one draw
## pass, no nodes per particle): dust puffs and crumbs on every bite, a chunk burst sized by hardness
## on break (crumbs bounce off real terrain), gem sparkles out of ore, camera shake on hard breaks,
## and a clink + spark + padlock when a tile is beyond Game.dig_tier.
##
## Other systems: call DigFx.reject(cell) when an ant bites a too-hard tile. It emits
## Game.event("dig_rejected", {cell, tier}) (throttled per cell) and the live DigFx renders it.

const ORE_RES := {"sugar": Color("fff4d0"), "iron": Color("e0875a"), "amber": Color("ffb43a")}
const RES_NAME := {"sugar": "Sugar", "iron": "Iron", "amber": "Amber"}
const HIT_GAP := 0.16
const REJECT_GAP := 0.4

enum { DUST, CRUMB, SPARK, GEM, RING, SHARD, FLASH, CHUNK }

static var instance: DigFx
static var _reject_last := {}

var world: WorldData
var sfx: DigSfx
var shake_scale := 1.0
var breakthrough_callouts := true   ## world "BREAKTHROUGH!" shout when a once-rejected tile breaks
var quiet := 0.0            ## > 0: ore callouts are held back (a bigger moment owns the screen)
var hitstop := 0.0          ## > 0: the scene should freeze its ants (a felt "thunk" on hard breaks)
var _kick := Vector2.ZERO   ## directional camera punch (world px), decays fast
var _stage := {}            ## cell -> last crack stage seen (stage changes knock chips loose)
var _last_breakthrough := -10.0
var _parts: Array[Dictionary] = []
var _labels: Array[Dictionary] = []
var _locks: Array[Dictionary] = []
var _add: Node2D
var _trauma := 0.0
var _time := 0.0
var _last_hit := {}
var _rng := RandomNumberGenerator.new()
var _font: Font
var _was_busy := false
var _chunk_tex := {}        ## tile type -> ImageTexture of its terrain atlas (textured break chunks)

## Report that an ant bit a tile it can't dig yet. Safe to call every frame; throttled per cell.
static func reject(cell: Vector2i) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_reject_last.get(cell, -10.0)) < REJECT_GAP:
		return
	_reject_last[cell] = now
	var t := Game.world.get_tile(cell) if Game.world != null else Tiles.ROCK
	Game.emit_event("dig_rejected", {"cell": cell, "tier": Tiles.tier(t), "tile": t})

func setup(wd: WorldData) -> void:
	world = wd
	instance = self
	_rng.seed = 99
	_font = ThemeDB.fallback_font
	sfx = DigSfx.new()
	add_child(sfx)
	_add = Node2D.new()
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_add.material = m
	_add.draw.connect(_draw_add)
	add_child(_add)
	wd.tile_damaged.connect(_on_damaged)
	wd.tile_dug.connect(_on_dug)
	Game.event.connect(_on_event)
	# a purchase lifts the padlocks off everything it opened at once (no stale red lock under the cheer)
	Game.upgrade_bought.connect(func(_id: String) -> void:
		for i in range(_locks.size() - 1, -1, -1):
			if int(_locks[i].tier) <= Game.dig_tier:
				_locks.remove_at(i)
		queue_redraw())
	DigDeposits.install(wd)   # deeper strata pay more per ore tile

func _exit_tree() -> void:
	if instance == self:
		instance = null

# ------------------------------------------------------------------ events

func _on_event(kind: String, data: Dictionary) -> void:
	if kind == "dig_rejected" and data.has("cell"):
		_do_reject(data.cell)

func _on_damaged(c: Vector2i, frac: float) -> void:
	if _time - float(_last_hit.get(c, -1.0)) < HIT_GAP:
		return
	_last_hit[c] = _time
	var t := world.get_tile(c)
	var face := _face_dir(c)
	var p := WorldData.cell_to_pos(c) + face * 6.0
	# a bite is a small, crisp event: one puff and a few crumbs (the crack stage is the main read)
	_spawn(DUST, p, (face * 18.0 + _rand_dir() * 12.0), _dust_col(t), 1.0, _rng.randf_range(0.3, 0.5))
	for i in 1 + int(Tiles.hp(t) * 0.25):
		_spawn(CRUMB, p, face * _rng.randf_range(30, 70) + _rand_dir() * 30.0 + Vector2(0, -25), _crumb_col(t, c), _rng.randf_range(0.8, 1.6), _rng.randf_range(0.6, 1.0))
	sfx.play("thunk", lerpf(1.3, 0.8, clampf(Tiles.hp(t) / 6.0, 0.0, 1.0)) * lerpf(1.0, 1.2, 1.0 - frac), -6.0)
	_trauma = maxf(_trauma, minf(Tiles.hp(t) / 40.0, 0.12))
	# each bite punches the camera toward the tile; harder tiles punch harder
	_kick += -face * (0.9 + Tiles.hp(t) * 0.12)
	# a new crack stage knocks a couple of real chips off the face
	var stage := clampi(int((1.0 - frac) * 4.0), 0, 3)
	if stage != int(_stage.get(c, 0)):
		_stage[c] = stage
		for i in 2 + stage:
			_spawn_shard(p, face * _rng.randf_range(40, 90) + _rand_dir() * 30.0 + Vector2(0, -40), _crumb_col(t, c), _rng.randf_range(1.6, 2.4))
		# ...and a real piece of the tile (its own texture) pops off the bitten face
		spawn_chunk(t, c, p, face * _rng.randf_range(50, 90) + Vector2(_rng.randf_range(-25, 25), -60), 3.6)

func _on_dug(c: Vector2i, old: int) -> void:
	_last_hit.erase(c)
	# a tile the colony once bounced off finally gives way: that's a breakthrough, make it land
	if _reject_last.has(c):
		_reject_last.erase(c)
		if breakthrough_callouts and _time - _last_breakthrough > 3.0:
			_last_breakthrough = _time
			callout(WorldData.cell_to_pos(c) + Vector2(0, -14), "BREAKTHROUGH!", Color(1, 0.86, 0.4))
			_trauma = minf(_trauma + 0.55, 0.8)
			hitstop = maxf(hitstop, 0.12)
			sfx.play("fanfare", 1.25, -4.0)
	_stage.erase(c)
	var hp := Tiles.hp(old)
	var center := WorldData.cell_to_pos(c)
	# the tile itself splits into four textured quarters that tumble out of the hole (readable at play
	# zoom: each is half a tile of the real material), plus smaller shards and a flash where it stood
	burst_tile(old, c, 1.0)
	for i in 3 + int(hp * 0.6):
		var v := _rand_dir() * _rng.randf_range(30, 60 + hp * 10.0) + Vector2(0, -70 - hp * 6.0)
		_spawn_shard(center + _rand_dir() * 3.5, v, _crumb_col(old, c), _rng.randf_range(2.2, 3.2 + hp * 0.12))
	_spawn(FLASH, center, Vector2.ZERO, Color(1, 0.95, 0.85), Tiles.TILE_SIZE, 0.12)
	_kick += Vector2(0, 1.6 + hp * 0.25)
	if hp >= 4.0:
		hitstop = maxf(hitstop, 0.05 + minf(hp, 12.0) * 0.004)
	var n := clampi(4 + int(hp * 1.5), 4, 20)
	for i in n:
		var v := _rand_dir() * _rng.randf_range(40, 70 + hp * 14.0) + Vector2(0, -40)
		var sz := _rng.randf_range(1.0, 1.8 + hp * 0.18)
		_spawn(CRUMB, center + _rand_dir() * 3.0, v, _crumb_col(old, c), sz, _rng.randf_range(0.9, 1.7))
	for i in 2 + int(hp * 0.3):
		_spawn(DUST, center + _rand_dir() * 4.0, _rand_dir() * _rng.randf_range(10, 30), _dust_col(old), _rng.randf_range(2.0, 3.5), _rng.randf_range(0.5, 0.9))
	_spawn(RING, center, Vector2.ZERO, Color(1, 0.9, 0.7, 0.5), 3.0 + hp * 0.6, 0.25)
	sfx.play("crunch", lerpf(1.25, 0.7, clampf(hp / 12.0, 0.0, 1.0)), -3.0)
	if hp >= 4.0:
		_trauma = minf(_trauma + 0.3 + hp * 0.03, 0.75)
	if Tiles.DROP.has(old):
		var res: String = Tiles.DROP[old][0]
		var amt: int = DigDeposits.yield_of(world, old, c)
		var rich := DigDeposits.bonus(world, old, c.y) > 0
		if ORE_RES.has(res):
			var col: Color = ORE_RES[res]
			for i in 3 + amt * 2:
				_spawn(GEM, center, Vector2(_rng.randf_range(-55, 55), _rng.randf_range(-150, -90)), col, _rng.randf_range(1.6, 2.6), _rng.randf_range(1.0, 1.5))
			for i in 8:
				_spawn(SPARK, center, _rand_dir() * _rng.randf_range(40, 110), col.lightened(0.4), 1.0, _rng.randf_range(0.25, 0.45))
			if quiet <= 0.0:
				_add_label(center + Vector2(0, -8), res, amt, col, rich)
			sfx.play("chime", 1.0 if res == "sugar" else (0.8 if res == "iron" else 1.15), -4.0)

## "Found it" callouts when ore breaks ("Sugar!"); nearby repeats re-pop one label instead of stacking.
## The amount is only counted once a hauler banks it at the nest (Economy deposit juice).
## Deep (rich) ore says how much it is worth: "+3 Iron".
func _add_label(pos: Vector2, res: String, amt: int, col: Color, rich := false) -> void:
	for l in _labels:
		if l.res == res and l.t < 0.9 and (l.pos as Vector2).distance_to(pos) < 60.0:
			l.amt += amt
			l.text = ("+%d %s" % [l.amt, RES_NAME[res]]) if rich else "%s!" % RES_NAME[res]
			l.t = 0.0
			l.pop = 1.0
			l.pos = (l.pos as Vector2).lerp(pos, 0.3)
			return
	var text := ("+%d %s" % [amt, RES_NAME[res]]) if rich else "%s!" % RES_NAME[res]
	_labels.append({"pos": pos, "res": res, "amt": amt, "text": text, "col": col, "t": 0.0, "life": 1.4, "pop": 1.0})

## Big world-space shout (e.g. "BREAKTHROUGH!"), same pop-and-rise as the ore callouts but larger.
func callout(pos: Vector2, text: String, col: Color) -> void:
	_labels.append({"pos": pos, "res": "", "amt": 40, "text": text, "col": col, "t": 0.0, "life": 1.8, "pop": 1.0})

func _do_reject(c: Vector2i) -> void:
	var t := world.get_tile(c)
	var face := _face_dir(c)
	var p := WorldData.cell_to_pos(c) + face * 6.0
	for i in 12:
		var v := (face * _rng.randf_range(50, 130)).rotated(_rng.randf_range(-1.1, 1.1))
		_spawn(SPARK, p, v, Color(1.0, 0.85, 0.45), 1.0, _rng.randf_range(0.18, 0.35))
	_spawn(RING, p, Vector2.ZERO, Color(1, 0.95, 0.8, 0.9), 7.0, 0.22)
	var fresh := true
	for lk in _locks:
		if (lk.pos as Vector2).distance_to(p) < 30.0:
			lk.t = minf(lk.t, 0.15) # keep the existing padlock alive instead of stacking another
			lk.cell = c
			fresh = false
			break
	if fresh:
		# padlock pops off the tile's far corner so it never hides the ant that bit it
		var side := Vector2(6.5, 0) if face.y != 0 else Vector2(0, -6.5)
		_locks.append({"cell": c, "pos": WorldData.cell_to_pos(c) + side - face * 2.0, "tier": Tiles.tier(t), "t": 0.0, "life": 1.1})
	sfx.play("clink", 1.0, -4.0)
	_trauma = maxf(_trauma, 0.16)

## A player strike's impact (DigStrike): much heavier than an ant's bite. Soft earth sprays dust and
## clods; hard rock throws sparks and few, heavy chips. `perfect` adds a gold spark ring.
func strike_fx(c: Vector2i, t: int, face: Vector2, perfect: bool) -> void:
	var hp := Tiles.hp(t)
	var p := WorldData.cell_to_pos(c) + face * 6.0
	var hard := clampf((hp - 1.0) / 8.0, 0.0, 1.0)
	for i in 4 + int(hp * 0.5):
		var v := (face * _rng.randf_range(70, 150)).rotated(_rng.randf_range(-0.9, 0.9)) + Vector2(0, -50)
		_spawn_shard(p, v, _crumb_col(t, c), _rng.randf_range(2.6, 4.2))
	for i in 3:
		spawn_chunk(t, c, p, (face * _rng.randf_range(70, 130)).rotated(_rng.randf_range(-0.8, 0.8)) + Vector2(0, -70), 5.0)
	for i in int(lerpf(3.0, 1.0, hard)):
		_spawn(DUST, p, face * 30.0 + _rand_dir() * 25.0, _dust_col(t), _rng.randf_range(3.0, 4.5), _rng.randf_range(0.5, 0.8))
	for i in int(lerpf(0.0, 14.0, hard)):
		_spawn(SPARK, p, (face * _rng.randf_range(80, 170)).rotated(_rng.randf_range(-1.2, 1.2)), Color(1, 0.85, 0.5), 1.0, _rng.randf_range(0.2, 0.4))
	_spawn(RING, p, Vector2.ZERO, Color(1, 0.92, 0.75, 0.8), 9.0 + hp * 0.5, 0.25)
	if perfect:
		for i in 16:
			_spawn(SPARK, p, Vector2.from_angle(TAU * i / 16.0) * 140.0, Color(1, 0.82, 0.3), 1.0, 0.32)
		_spawn(RING, p, Vector2.ZERO, Color(1, 0.8, 0.3, 1.0), 16.0, 0.35)

## Break pop: the tile's four quarters fly apart (textured with its own material), harder tiles harder.
## `power` > 1 for player strikes (bigger, faster pieces).
func burst_tile(t: int, c: Vector2i, power := 1.0) -> void:
	var hp := Tiles.hp(t)
	var center := WorldData.cell_to_pos(c)
	var face := _face_dir(c)
	for q in 4:
		var off := Vector2(float(q % 2) - 0.5, float(q / 2) - 0.5)
		var v := off.normalized() * _rng.randf_range(35, 60 + hp * 6.0) * power + face * 40.0 * power + Vector2(0, -70 - hp * 4.0) * power
		spawn_chunk(t, c, center + off * 6.0, v, 6.0 * (1.0 + 0.4 * (power - 1.0)), off)
	if power > 1.0:   # a struck tile blows apart harder: extra loose pieces
		for i in 3:
			spawn_chunk(t, c, center, _rand_dir() * 90.0 * power + face * 50.0 + Vector2(0, -80), 4.5)

## One textured fragment of tile `t` (cell c gives the atlas spot + strata tint). `quarter` picks which
## quarter of the tile's texture it shows (Vector2(+-0.5, +-0.5)), ZERO = a random patch.
func spawn_chunk(t: int, c: Vector2i, pos: Vector2, vel: Vector2, size: float, quarter := Vector2.ZERO) -> void:
	if _parts.size() > 700 or t == Tiles.AIR:
		return
	var tx: TerrainTex = TerrainView._shared_tex
	if tx == null:
		return
	var src := Rect2(tx.src_rect(t, c))
	var half := src.size * 0.5
	if quarter == Vector2.ZERO:
		src = Rect2(src.position + Vector2(_rng.randf() * half.x, _rng.randf() * half.y), half)
	else:
		src = Rect2(src.position + (quarter + Vector2(0.5, 0.5)) * half, half)
	var k := _tint(c)
	_spawn(CHUNK, pos, vel, Color(k.r, k.g, k.b), size, _rng.randf_range(1.5, 2.2))
	var p: Dictionary = _parts[_parts.size() - 1]
	p.r = _rng.randf_range(-0.3, 0.3)
	p.w = _rng.randf_range(-11.0, 11.0)
	p.tile = t
	p.src = src

func _tex_for(t: int) -> Texture2D:
	if not _chunk_tex.has(t):
		var tx: TerrainTex = TerrainView._shared_tex
		_chunk_tex[t] = ImageTexture.create_from_image(tx.image_for(t))
	return _chunk_tex[t]

# ------------------------------------------------------------------ helpers

## Direction from a cell's centre toward its most open side (where the digger stands).
func _face_dir(c: Vector2i) -> Vector2:
	for d in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
		if world.is_open(c + d):
			return Vector2(d)
	return Vector2.UP

func _rand_dir() -> Vector2:
	return Vector2.from_angle(_rng.randf() * TAU) * sqrt(_rng.randf())

func _tint(c: Vector2i) -> Color:
	var t := Strata.row_tint(float(c.y - world.surface_y))
	return Color(t.r * 2.0, t.g * 2.0, t.b * 2.0)

func _crumb_col(t: int, c: Vector2i) -> Color:
	var tx: TerrainTex = TerrainView._shared_tex
	var col: Color = Tiles.BASE_COLOR.get(t, Color("6b4a2b"))
	if tx != null and tx.atlas.has(t):
		var img: Image = tx.atlas[t]
		var px := img.get_pixel(_rng.randi() % img.get_width(), _rng.randi() % img.get_height())
		if px.a > 0.5:
			col = px
	var k := _tint(c)
	return Color(col.r * k.r, col.g * k.g, col.b * k.b)

func _dust_col(t: int) -> Color:
	var col: Color = Tiles.BASE_COLOR.get(t, Color("6b4a2b"))
	return col.lightened(0.25)

func _spawn(kind: int, pos: Vector2, vel: Vector2, col: Color, size: float, life: float) -> void:
	if _parts.size() > 700:
		return
	_parts.append({"k": kind, "p": pos, "v": vel, "c": col, "s": size, "t": 0.0, "life": life, "rest": false, "r": 0.0, "w": 0.0})

## A chunky rotating tile fragment (rattles down the tunnel like the crumbs, but reads at a glance).
func _spawn_shard(pos: Vector2, vel: Vector2, col: Color, size: float) -> void:
	_spawn(SHARD, pos, vel, col, size, _rng.randf_range(1.2, 2.0))
	var q: Dictionary = _parts[_parts.size() - 1]
	q.r = _rng.randf() * TAU
	q.w = _rng.randf_range(-14.0, 14.0)

# ------------------------------------------------------------------ simulation

## Drop every floating callout (a bigger moment is about to own the screen).
func clear_labels() -> void:
	_labels.clear()

## A big directional jolt for scripted moments (e.g. a breakthrough): trauma 0..1 + a camera kick.
func punch(trauma: float, kick: Vector2) -> void:
	_trauma = minf(maxf(_trauma, trauma), 1.0)
	_kick += kick

func _process(delta: float) -> void:
	_time += delta
	quiet = maxf(quiet - delta, 0.0)
	if hitstop > 0.0:
		hitstop -= delta
		_apply_shake(delta)
		return
	var ts := float(Tiles.TILE_SIZE)
	for i in range(_parts.size() - 1, -1, -1):
		var q: Dictionary = _parts[i]
		q.t += delta
		if q.t >= q.life:
			_parts.remove_at(i)
			continue
		match q.k:
			DUST:
				q.v *= 1.0 - 3.0 * delta
				q.v.y -= 6.0 * delta
				q.p += q.v * delta
			CRUMB, GEM, SHARD, CHUNK:
				if q.rest:
					continue
				q.r += q.w * delta
				q.v.y += 420.0 * delta
				var np: Vector2 = q.p + q.v * delta
				# bounce off solid terrain so chunks rattle down the tunnel
				if world.is_solid(WorldData.pos_to_cell(np)):
					var cx := WorldData.pos_to_cell(Vector2(np.x, q.p.y))
					if world.is_solid(cx):
						q.v.x *= -0.4
					else:
						q.v.y *= -0.35
						q.v.x *= 0.6
						q.w *= 0.5
						if absf(q.v.y) < 25.0:
							q.v = Vector2.ZERO
							q.rest = true
					np = q.p
				q.p = np
			SPARK:
				q.v.y += 260.0 * delta
				q.v *= 1.0 - 2.0 * delta
				q.p += q.v * delta
	for i in range(_labels.size() - 1, -1, -1):
		_labels[i].t += delta
		if _labels[i].t >= _labels[i].life:
			_labels.remove_at(i)
	for i in range(_locks.size() - 1, -1, -1):
		_locks[i].t += delta
		if _locks[i].t >= _locks[i].life:
			_locks.remove_at(i)
	_apply_shake(delta)
	var busy := not (_parts.is_empty() and _labels.is_empty() and _locks.is_empty())
	if busy or _was_busy:
		queue_redraw()
		_add.queue_redraw()
	_was_busy = busy

func _apply_shake(delta: float) -> void:
	var cam := get_viewport().get_camera_2d()
	_trauma = maxf(_trauma - delta * 1.5, 0.0)
	if cam == null:
		return
	var k := _trauma * _trauma * 7.0 * shake_scale
	_kick = _kick.lerp(Vector2.ZERO, minf(delta * 16.0, 1.0)).limit_length(9.0)
	cam.offset = Vector2(sin(_time * 71.0), cos(_time * 63.0)) * k + _kick * shake_scale

# ------------------------------------------------------------------ drawing

func _draw() -> void:
	var b := ShapeBatch.new(self)   # (all plain shapes in one draw call; the textured chunks lie on top)
	var chunks: Array[Dictionary] = []
	for q in _parts:
		var f: float = q.t / q.life
		var col: Color = q.c
		match q.k:
			DUST:
				col.a = 0.22 * (1.0 - f) * minf(f * 6.0, 1.0)
				b.draw_circle(q.p, q.s * (0.8 + f * 1.4), col)
			CRUMB:
				col.a = 1.0 - maxf(f - 0.7, 0.0) / 0.3
				var s: float = q.s
				b.draw_rect(Rect2(q.p + Vector2(-s * 0.5, -s * 0.5 + 0.5), Vector2(s, s)), Color(0, 0, 0, col.a * 0.5))
				b.draw_rect(Rect2(q.p - Vector2(s, s) * 0.5, Vector2(s, s)), col)
			SHARD:
				col.a = 1.0 - maxf(f - 0.75, 0.0) / 0.25
				var hs: float = q.s * 0.5
				var rot := Transform2D(q.r, q.p)
				var pts := PackedVector2Array([rot * Vector2(-hs, -hs * 0.7), rot * Vector2(hs * 0.8, -hs), rot * Vector2(hs, hs * 0.6), rot * Vector2(-hs * 0.6, hs)])
				var sh := PackedVector2Array()
				for pt in pts:
					sh.append(pt + Vector2(0.4, 0.6))
				b.draw_colored_polygon(sh, Color(0, 0, 0, col.a * 0.55))
				b.draw_colored_polygon(pts, col)
				b.draw_line(pts[0], pts[1], Color(col.lightened(0.35), col.a), 0.6)
			CHUNK:
				chunks.append(q)
			FLASH:
				var hs2: float = q.s * 0.5 * (1.0 + f * 0.5)
				b.draw_rect(Rect2(q.p - Vector2(hs2, hs2), Vector2(hs2, hs2) * 2.0), Color(col, 0.75 * (1.0 - f)))
			GEM:
				col.a = 1.0 - maxf(f - 0.75, 0.0) / 0.25
				var s2: float = q.s * (1.0 - maxf(f - 0.75, 0.0) * 2.0)
				var p: Vector2 = q.p
				if s2 < 0.3:
					continue
				b.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -s2), p + Vector2(s2 * 0.8, 0), p + Vector2(0, s2), p + Vector2(-s2 * 0.8, 0)]), col)
				b.draw_line(p + Vector2(-s2 * 0.3, -s2 * 0.3), p + Vector2(0, -s2 * 0.7), Color(1, 1, 1, col.a), 0.7)
	for pass_i in 3 if not chunks.is_empty() else 0:   # shadows, faces, edges
		for q in chunks:
			var fade := 1.0 - maxf(q.t / q.life - 0.72, 0.0) / 0.28
			var hs3: float = q.s * 0.5 * (0.55 + 0.45 * fade)   # crumbles away as it fades
			var rr := Rect2(-hs3, -hs3, hs3 * 2.0, hs3 * 2.0)
			match pass_i:
				0:
					b.draw_set_transform(q.p, q.r)
					b.draw_rect(Rect2(rr.position + Vector2(0.7, 1.0), rr.size), Color(0, 0, 0, 0.5 * fade))
				1:
					draw_set_transform(q.p, q.r, Vector2.ONE)
					var tl: int = q.tile
					if TerrainTex.PER_TILE.has(tl):
						draw_texture_rect_region(_tex_for(TerrainTex.default_host(tl)), rr, q.src, Color(q.c, fade))
					draw_texture_rect_region(_tex_for(tl), rr, q.src, Color(q.c, fade))
				2:
					b.draw_set_transform(q.p, q.r)
					b.draw_line(rr.position, rr.position + Vector2(rr.size.x, 0), Color(1, 0.95, 0.85, 0.45 * fade), 0.8)
					b.draw_rect(rr, Color(0.05, 0.03, 0.02, 0.55 * fade), false, 0.6)
		if pass_i == 0:
			b.flush()
		elif pass_i == 1:
			draw_set_transform(Vector2.ZERO)
	b.flush()
	for l in _labels:
		var f: float = l.t / l.life
		var a := 1.0 - maxf(f - 0.6, 0.0) / 0.4
		var pos: Vector2 = l.pos + Vector2(0, -22.0 * (1.0 - pow(1.0 - minf(f * 1.6, 1.0), 3.0)))
		var sc := 1.0 + 0.45 * maxf(0.0, 1.0 - l.t * 6.0) + minf(l.amt / 30.0, 0.5)
		_text(pos, l.text, 9.0 * sc, Color(l.col, a))
	for lk in _locks:
		var f: float = lk.t / lk.life
		var a := 1.0 - maxf(f - 0.6, 0.0) / 0.4
		var pos: Vector2 = lk.pos + Vector2(0, -8.0 * minf(f * 4.0, 1.0))
		var pop := 1.0 + 0.5 * maxf(0.0, 1.0 - f * 8.0)
		_padlock(pos, pop * 0.8, a)
		var r := Rect2(Vector2(lk.cell) * Tiles.TILE_SIZE, Vector2.ONE * Tiles.TILE_SIZE)
		draw_rect(r, Color(1, 0.25, 0.15, 0.8 * (1.0 - f)), false, 1.0)

func _draw_add() -> void:
	var b := ShapeBatch.new(_add)
	for q in _parts:
		var f: float = q.t / q.life
		match q.k:
			SPARK:
				var col: Color = q.c
				col.a = 1.0 - f
				b.draw_line(q.p, q.p - (q.v as Vector2) * 0.03, col, 1.0)
			RING:
				var col2: Color = q.c
				col2.a *= 1.0 - f
				b.draw_arc(q.p, q.s * (0.4 + f * 1.4), 0, TAU, 16, col2, 1.0)
			GEM:
				if sin(q.t * 30.0 + q.s * 10.0) > 0.6:
					var c3: Color = q.c
					c3.a = 0.8 * (1.0 - f)
					var p: Vector2 = q.p
					b.draw_line(p + Vector2(-3, 0), p + Vector2(3, 0), c3, 0.6)
					b.draw_line(p + Vector2(0, -3), p + Vector2(0, 3), c3, 0.6)
	b.flush()

func _padlock(p: Vector2, s: float, a: float) -> void:
	var col := Color(1.0, 0.35, 0.25, a)
	draw_rect(Rect2(p + Vector2(-4.5, -1.5) * s, Vector2(9, 7) * s), Color(0.1, 0.02, 0.02, a * 0.9))
	draw_rect(Rect2(p + Vector2(-4, -1) * s, Vector2(8, 6) * s), col)
	draw_arc(p + Vector2(0, -1.5) * s, 2.8 * s, PI, TAU, 10, col, 1.4 * s)
	draw_rect(Rect2(p + Vector2(-0.6, 0.8) * s, Vector2(1.2, 2.2) * s), Color(0.15, 0.02, 0.02, a))

func _text(pos: Vector2, text: String, size: float, col: Color) -> void:
	# draw at 4x font size and scale down so small world-space text stays crisp when zoomed in
	var fs := int(size * 4.0)
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	# keep the whole label on screen (a callout at the world's edge must not lose its first letters)
	var vis := get_canvas_transform().affine_inverse() * get_viewport_rect()
	var hw := w * 0.125 + 4.0
	if vis.size.x > hw * 2.0:
		pos.x = clampf(pos.x, vis.position.x + hw, vis.end.x - hw - 40.0 / maxf(get_canvas_transform().get_scale().x, 0.01))
	draw_set_transform(pos, 0.0, Vector2(0.25, 0.25))   # (fixes) the label was drawn at the world origin: a clipped "GH!" at the map's left edge
	var o := Vector2(-w * 0.5, 0)
	draw_string_outline(_font, o, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 10, Color(0.08, 0.04, 0.02, col.a))
	draw_string(_font, o, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	draw_set_transform(Vector2.ZERO)
