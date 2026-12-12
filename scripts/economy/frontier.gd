class_name EconFrontier
extends Node2D
## "What lies beyond": ground the colony cannot reach because a layer it can't dig yet seals it off is
## hidden under a thick, slowly churning veil (much darker than the dig fog). Only faint glints of what
## is down there show through (EconTreasureGlow). When a Mandibles upgrade opens that layer, play()
## sends a reveal front out from the break point: the veil burns away behind a glowing edge and the new
## ground shows up in its own deeper palette (a multiply wash per opened tier).
##
## Sealed = not reachable from the nest by flooding through open/diggable cells; locked tiles that touch
## reachable ground are visible (you can see the band) but nothing is seen through them.
## Pure per-tier computation, so it is recomputed only when Game.dig_tier changes.
##
## One texel per tile in `_img`: R = sealed before the reveal, G = sealed after, B = tier that opened the
## cell (x 85), drawn by two shader sprites. Reveal animation is a uniform (radius), no per-frame writes.

signal reveal_finished

const REVEAL_SPEED := 330.0 ## world px / s of the veil front
const WASH := {1: Color(1.0, 0.95, 0.86), 2: Color(1.0, 0.9, 0.55), 3: Color(0.82, 0.78, 1.0),
	4: Color(0.8, 1.0, 0.92), 5: Color(1.0, 0.8, 0.7)}
const MAX_TIER := 5   ## B channel stores the opening tier / MAX_TIER

const VEIL_SHADER := """
shader_type canvas_item;
uniform vec2 world_px;
uniform vec2 origin;
uniform float radius = -1.0;
uniform vec4 veil_col : source_color;
uniform vec4 edge_col : source_color;

float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	vec4 m = texture(TEXTURE, UV);
	vec2 wp = UV * world_px;
	float n = vn(wp * 0.045 + vec2(TIME * 0.12, -TIME * 0.05)) * 0.6 + vn(wp * 0.11 - vec2(TIME * 0.07, 0.0)) * 0.4;
	float d = distance(wp, origin) + (n - 0.5) * 46.0;
	float before = smoothstep(0.32, 0.68, m.r + (n - 0.5) * 0.22);
	float after = smoothstep(0.32, 0.68, m.g + (n - 0.5) * 0.22);
	float s = before;
	float rim = 0.0;
	float glow = 0.0;
	float soot = 0.0;
	if (radius >= 0.0) {
		float k = smoothstep(radius - 8.0, radius + 3.0, d); // 0 inside the front, 1 outside
		s = mix(after, before, k);
		float opened = clamp(before - after, 0.0, 1.0);
		float dd = d - radius;   // < 0: already burnt through
		// a crisp burning edge: thin hot core, flickering ember glow just outside it, and a short
		// band of soot left behind that fades as the front moves on
		rim = (1.0 - smoothstep(1.5, 5.0, abs(dd))) * opened;
		float fl = 0.55 + 0.45 * vn(wp * 0.22 + vec2(TIME * 4.0, -TIME * 3.0));
		glow = (1.0 - smoothstep(0.0, 16.0, abs(dd - 4.0))) * opened * fl;
		soot = (dd < 0.0 ? 1.0 - smoothstep(0.0, 34.0, -dd) : 0.0) * opened;
	}
	vec3 col = veil_col.rgb * (0.7 + 0.6 * n);
	// thin drifting wisps so the veil reads as murk, not a flat black cut-out
	float wisp = smoothstep(0.62, 0.9, vn(wp * 0.03 + vec2(-TIME * 0.09, TIME * 0.03)));
	col += vec3(0.10, 0.07, 0.05) * wisp;
	float a = s * veil_col.a;
	col = mix(col, vec3(0.08, 0.04, 0.02), soot * (1.0 - s));
	a = max(a, soot * 0.5);
	col = mix(col, vec3(0.95, 0.32, 0.06), glow);
	col = mix(col, edge_col.rgb, rim);
	a = max(a, max(glow * 0.85, rim * edge_col.a));
	COLOR = vec4(col, a);
}
"""

const WASH_SHADER := """
shader_type canvas_item;
render_mode blend_mul;
uniform vec2 world_px;
uniform vec2 origin;
uniform float radius = -1.0;
uniform float strength = 1.0;
uniform vec4 c1 : source_color;
uniform vec4 c2 : source_color;
uniform vec4 c3 : source_color;
uniform vec4 c4 : source_color;
uniform vec4 c5 : source_color;
void fragment() {
	vec4 m = texture(TEXTURE, UV);
	vec2 wp = UV * world_px;
	float tier = m.b * 5.0;
	vec3 tint = tier < 1.5 ? c1.rgb : (tier < 2.5 ? c2.rgb : (tier < 3.5 ? c3.rgb : (tier < 4.5 ? c4.rgb : c5.rgb)));
	float w = smoothstep(0.05, 0.15, m.b);
	if (radius >= 0.0) {
		w *= 1.0 - smoothstep(radius - 40.0, radius, distance(wp, origin));
	}
	COLOR = vec4(mix(vec3(1.0), tint, w * strength), 1.0);
}
"""

var world: WorldData
var _tier := -1
var _sealed := PackedByteArray()   ## 1 = sealed in the current (after) state
var _opened := PackedByteArray()   ## tier that opened the cell (0 = always reachable)
var _img: Image
var _tex: ImageTexture
var _veil: Sprite2D
var _wash: Sprite2D
var _veil_mat: ShaderMaterial
var _wash_mat: ShaderMaterial
var _radius := -1.0
var _origin := Vector2.ZERO
var _far := 0.0
var _playing := false
var _pending := false
var _pv := {}          ## tier -> preview summary
var _pv_dirty := false
var _air := PackedByteArray()          ## cached _colony_air(), kept up incrementally
var _air_full := true                  ## recompute it from scratch (ground closed, world grew, nest moved)
var _air_seeds := PackedInt32Array()   ## cells opened since: flood from them if they touch the colony
var _air_nest := Vector2i(-1, -1)

## Veil sprite goes above everything in the world (z 5); the wash sits just over the terrain (z 0, but
## added before the ants in tree order so they are not tinted).
func setup(wd: WorldData) -> void:
	world = wd
	wd.tile_changed.connect(func(_c: Vector2i) -> void: _pv_dirty = true)
	wd.tile_changed.connect(_air_changed)
	_img = Image.create(wd.width, wd.height, false, Image.FORMAT_RGBA8)
	_opened.resize(wd.width * wd.height)
	_sealed = _compute(Game.dig_tier)
	_tier = Game.dig_tier
	for i in _sealed.size():
		_write(i, _sealed[i], _sealed[i])
	_tex = ImageTexture.create_from_image(_img)
	var wpx := Vector2(wd.width, wd.height) * Tiles.TILE_SIZE

	_wash = Sprite2D.new()
	_wash.centered = false
	_wash.texture = _tex
	_wash.scale = Vector2.ONE * Tiles.TILE_SIZE
	_wash.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_wash_mat = ShaderMaterial.new()
	_wash_mat.shader = Shader.new()
	_wash_mat.shader.code = WASH_SHADER
	_wash_mat.set_shader_parameter("world_px", wpx)
	_wash_mat.set_shader_parameter("c1", WASH[1])
	_wash_mat.set_shader_parameter("c2", WASH[2])
	_wash_mat.set_shader_parameter("c3", WASH[3])
	_wash_mat.set_shader_parameter("c4", WASH[4])
	_wash_mat.set_shader_parameter("c5", WASH[5])
	_wash.material = _wash_mat
	add_child(_wash)

	_veil = Sprite2D.new()
	_veil.centered = false
	_veil.texture = _tex
	_veil.scale = Vector2.ONE * Tiles.TILE_SIZE
	_veil.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_veil.z_index = 5
	_veil.z_as_relative = false
	_veil_mat = ShaderMaterial.new()
	_veil_mat.shader = Shader.new()
	_veil_mat.shader.code = VEIL_SHADER
	_veil_mat.set_shader_parameter("world_px", wpx)
	_veil_mat.set_shader_parameter("veil_col", Color(0.045, 0.03, 0.025, 0.96))
	_veil_mat.set_shader_parameter("edge_col", Color(1.0, 0.93, 0.62, 1.0))
	_veil.material = _veil_mat
	add_child(_veil)

func _write(i: int, before: int, after: int) -> void:
	var x := i % world.width
	var y := i / world.width
	_img.set_pixel(x, y, Color(float(before), float(after), _opened[i] / float(MAX_TIER), 1.0))

## Flood from the nest through open + diggable cells. Locked tiles touching that area are seen (so a
## band is visible) and spread to connected locked tiles, but nothing is seen through them.
func _compute(tier: int) -> PackedByteArray:
	var w := world.width
	var n := w * world.height
	var reached := PackedByteArray()
	var q := PackedInt32Array()
	var top := _top_row(tier)
	if top > 0:
		# a tall world: everything above `top` counts as reached (open or diggable at this tier); the
		# flood starts from the row above it, so only the band around the dig front is walked
		reached.resize(top * w)
		reached.fill(1)
		reached.resize(n)
		for x in w:
			var si := (top - 1) * w + x
			if Tiles.hp(world.tiles[si]) < INF and not _locked(world.tiles[si], tier):
				q.append(si)
	else:
		reached.resize(n)
		var start := Game.nest_cell
		if not world.in_bounds(start):
			start = Vector2i(w / 2, world.surface_y)
		q.append(world.idx(start))
		reached[world.idx(start)] = 1
	var head := 0
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while head < q.size():
		var i := q[head]
		head += 1
		var c := Vector2i(i % w, i / w)
		var lc := _locked(world.tiles[i], tier)
		for d: Vector2i in dirs:
			var nc := c + d
			if not world.in_bounds(nc):
				continue
			var ni := world.idx(nc)
			if reached[ni] == 1:
				continue
			var t := world.tiles[ni]
			if Tiles.hp(t) == INF:
				continue
			if lc and not _locked(t, tier):
				continue
			reached[ni] = 1
			q.append(ni)
	var sealed := PackedByteArray()
	sealed.resize(n)
	for i in range(top * w, n):
		var t := world.tiles[i]
		if reached[i] == 0 and Tiles.hp(t) < INF:
			sealed[i] = 1
	# undiggable border cells take the state of their neighbours so the veil reaches the world edge
	for i in range(top * w, n):
		if Tiles.hp(world.tiles[i]) == INF:
			var c := Vector2i(i % w, i / w)
			for d: Vector2i in dirs:
				var nc := c + d
				if world.in_bounds(nc) and Tiles.hp(world.get_tile(nc)) < INF and sealed[world.idx(nc)] == 1:
					sealed[i] = 1
					break
	return sealed

## A tall (streamed) world: tier -> first row the sealed flood has to walk (everything above it is open
## or diggable at that tier). Unset = flood the whole world from the nest.
var flood_top := Callable()

func _top_row(tier: int) -> int:
	if not flood_top.is_valid():
		return 0
	return clampi(int(flood_top.call(tier)), 0, world.height - 1)

## The world grew downward (WorldData.grown): extend the per-cell data, recompute what is sealed and
## repaint the rows that can have changed (from the flood window down).
func on_world_grown(old_h: int) -> void:
	var n := world.width * world.height
	_air_full = true
	_opened.resize(n)
	_img.crop(world.width, world.height)
	_sealed = _compute(_tier)
	_pv.clear()
	var from := mini(_top_row(_tier), old_h - 2) * world.width
	for i in range(maxi(from, 0), n):
		_write(i, _sealed[i], _sealed[i])
	_tex.set_image(_img)
	var wpx := Vector2(world.width, world.height) * Tiles.TILE_SIZE
	_wash_mat.set_shader_parameter("world_px", wpx)
	_veil_mat.set_shader_parameter("world_px", wpx)

static func _locked(t: int, tier: int) -> bool:
	return t != Tiles.AIR and Tiles.tier(t) > tier

func is_sealed(c: Vector2i) -> bool:
	return world != null and world.in_bounds(c) and _sealed[world.idx(c)] == 1

## Sealed as currently drawn (before a pending reveal has played).
func is_hidden(c: Vector2i) -> bool:
	if world == null or not world.in_bounds(c):
		return false
	var i := world.idx(c)
	if _sealed[i] == 1:
		return true
	if not (_pending or _playing) or _opened[i] != _tier:
		return false
	if _pending:
		return true
	return WorldData.cell_to_pos(c).distance_to(_origin) > _radius

## World-space time offset (s) at which the veil front passes cell c during play(), -1 if not opening.
func reveal_delay(c: Vector2i) -> float:
	if world == null or not world.in_bounds(c) or _opened[world.idx(c)] != _tier or _tier <= 0:
		return -1.0
	return WorldData.cell_to_pos(c).distance_to(_origin) / REVEAL_SPEED

func reveal_radius() -> float:
	return _radius if _playing else (-1.0 if not _pending else 0.0)

func reveal_origin() -> Vector2:
	return _origin

func busy() -> bool:
	return _pending or _playing

## What `new_tier` would open, without changing anything (shop cards: "Opens ..."; the demo colony
## lines up at the next gate). Same shape as prepare()'s summary. Cached until the terrain changes.
func preview(new_tier: int, hint := Vector2(-1, -1)) -> Dictionary:
	if world == null or new_tier <= _tier:
		return {"cells": 0, "rect": Rect2i(), "res": {}, "locked": {}, "depth": 0.0, "gate": Vector2i(-1, -1), "earth": 0}
	if _pv_dirty or not _pv.has(new_tier):
		if _pv_dirty:
			_pv.clear()
			_pv_dirty = false
		var now := _compute(new_tier)
		var opened := PackedByteArray()
		opened.resize(now.size())
		for i in range(mini(_top_row(new_tier), _top_row(_tier)) * world.width, now.size()):
			if _sealed[i] == 1 and now[i] == 0:
				opened[i] = 1
		var out := _summarize(opened, new_tier)
		var g := _gate_search(opened, new_tier, hint)
		out.gate = g.gate
		out.earth = g.earth
		_pv[new_tier] = out
	return _pv[new_tier]

## Summary of the cells marked in `opened` (1 = opens at new_tier).
func _summarize(opened: PackedByteArray, new_tier: int) -> Dictionary:
	var out := {"cells": 0, "rect": Rect2i(), "res": {}, "locked": {}, "depth": 0.0}
	var rect := Rect2i()
	var have := false
	var rows := 0.0
	for i in opened.size():
		if opened[i] == 0:
			continue
		var c := Vector2i(i % world.width, i / world.width)
		var t := world.tiles[i]
		if Tiles.hp(t) == INF:
			continue
		out.cells += 1
		rows += c.y
		rect = rect.expand(c) if have else Rect2i(c, Vector2i.ONE)
		have = true
		if Tiles.DROP.has(t):
			var res: String = Tiles.DROP[t][0]
			if Tiles.tier(t) <= new_tier:
				out.res[res] = int(out.res.get(res, 0)) + 1
			elif EconTreasureGlow.is_ore(t):
				# treasure still out of reach: remember the tier it needs (barrier layers aren't news)
				out.locked[res] = maxi(int(out.locked.get(res, 0)), Tiles.tier(t))
	out.rect = rect
	out.depth = rows / maxf(out.cells, 1.0)
	return out

## Where the colony breaks into the ground `tier` opens: a breadth-first search from the open ground the
## colony already reaches, through anything diggable at `tier`, to the nearest opened cell (ties go to
## the one nearest `hint`). Returns {gate: first tile of that tier on the way (the layer to smash, -1 if
## none is left: already broken through), earth: tiles of plain ground to dig before reaching it,
## target: the opened cell}.
func _gate_search(opened: PackedByteArray, tier: int, hint := Vector2(-1, -1)) -> Dictionary:
	var w := world.width
	var n := w * world.height
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(-1)
	var par := PackedInt32Array()
	par.resize(n)
	var q := PackedInt32Array()
	var home := _colony_air()
	for i in n:
		if home[i] == 1 and opened[i] == 0:
			dist[i] = 0
			par[i] = -1
			q.append(i)
	var head := 0
	var best := -1
	var bd := INF
	var dmin := -1
	var steps := [1, -1, w, -w]
	while head < q.size():
		var i := q[head]
		head += 1
		if dmin >= 0 and dist[i] > dmin + 3:
			break
		if opened[i] == 1:
			if dmin < 0:
				dmin = dist[i]
			var p := WorldData.cell_to_pos(Vector2i(i % w, i / w))
			var d := 0.0 if hint.x < 0 else p.distance_squared_to(hint)
			if best < 0 or d < bd:
				best = i
				bd = d
			continue
		for s: int in steps:
			var j: int = i + s
			if j < 0 or j >= n or dist[j] >= 0 or (s == 1 and j % w == 0) or (s == -1 and i % w == 0):
				continue
			var t := world.tiles[j]
			if Tiles.hp(t) == INF or Tiles.tier(t) > tier:
				continue
			dist[j] = dist[i] + 1
			par[j] = i
			q.append(j)
	var out := {"gate": Vector2i(-1, -1), "earth": 0, "target": Vector2i(-1, -1)}
	if best < 0:
		return out
	out.target = Vector2i(best % w, best / w)
	# walk back toward the colony: the last tile of the new tier seen is the first one it meets
	var gate := -1
	var k := par[best]
	while k >= 0:
		if world.tiles[k] != Tiles.AIR and Tiles.tier(world.tiles[k]) == tier:
			gate = k
		k = par[k]
	if gate < 0:
		return out
	out.gate = Vector2i(gate % w, gate / w)
	k = par[gate]
	var earth := 0
	while k >= 0:
		if world.tiles[k] != Tiles.AIR:
			earth += 1
		k = par[k]
	out.earth = earth
	return out

## After prepare(): the gate into the ground the current tier opened, live (the goal banner follows the
## colony toward it). gate = (-1,-1) once the colony has broken through (or nothing opened).
func gate_info(hint := Vector2(-1, -1)) -> Dictionary:
	if world == null or _tier <= 0:
		return {"gate": Vector2i(-1, -1), "earth": 0, "target": Vector2i(-1, -1)}
	var opened := PackedByteArray()
	opened.resize(_opened.size())
	var any := false
	for i in _opened.size():
		if _opened[i] == _tier:
			opened[i] = 1
			any = true
	if not any:
		return {"gate": Vector2i(-1, -1), "earth": 0, "target": Vector2i(-1, -1)}
	return _gate_search(opened, _tier, hint)

## Open cells joined to the nest by open cells: the tunnels (and sky) the colony actually walks. Natural
## hollows nobody has dug into yet are not in it.
func _colony_air() -> PackedByteArray:
	var w := world.width
	var n := w * world.height
	if _air_full or _air.size() != n or _air_nest != Game.nest_cell:
		_air_full = false
		_air_seeds.clear()
		_air_nest = Game.nest_cell
		_air = PackedByteArray()
		_air.resize(n)
		var start := Game.nest_cell
		if world.in_bounds(start) and world.tiles[world.idx(start)] == Tiles.AIR:
			_air_flood(world.idx(start))
		return _air
	# a deep colony's tunnels run thousands of rows: only flood out from what was opened since
	for i in _air_seeds:
		if i >= n or _air[i] == 1 or world.tiles[i] != Tiles.AIR:
			continue
		var x := i % w
		if (x + 1 < w and _air[i + 1] == 1) or (x > 0 and _air[i - 1] == 1) \
				or (i + w < n and _air[i + w] == 1) or (i - w >= 0 and _air[i - w] == 1):
			_air_flood(i)
	_air_seeds.clear()
	return _air

func _air_flood(from: int) -> void:
	var w := world.width
	var n := _air.size()
	var q := PackedInt32Array([from])
	_air[from] = 1
	var head := 0
	while head < q.size():
		var i := q[head]
		head += 1
		for j: int in [i + 1, i - 1, i + w, i - w]:
			if j < 0 or j >= n or _air[j] == 1 or world.tiles[j] != Tiles.AIR:
				continue
			if (j == i + 1 and j % w == 0) or (j == i - 1 and i % w == 0):
				continue
			_air[j] = 1
			q.append(j)

func _air_changed(c: Vector2i) -> void:
	if _air_full or not world.in_bounds(c):
		return
	var i := world.idx(c)
	if world.tiles[i] == Tiles.AIR:
		_air_seeds.append(i)
		if _air_seeds.size() > 4096:
			_air_full = true
	elif i < _air.size() and _air[i] == 1:
		_air_full = true   # ground closed a colony tunnel: it may have cut a part off

## Plain ground between `gate` and the nearest open tunnel the colony reaches (0 = the colony stands at
## the gate). Small BFS out from the gate, so the goal banner can poll it cheaply. -1 if no tunnel is
## within `cap` steps.
func earth_to(gate: Vector2i, cap := 80) -> int:
	if world == null or not world.in_bounds(gate):
		return -1
	var w := world.width
	var home := _colony_air()
	var seen := {}
	var q: Array[Vector2i] = [gate]
	var d: Array[int] = [0]
	seen[gate] = true
	var head := 0
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while head < q.size():
		var c := q[head]
		var dc := d[head]
		head += 1
		if dc >= cap:
			break
		for dd: Vector2i in dirs:
			var nc := c + dd
			if seen.has(nc) or not world.in_bounds(nc):
				continue
			seen[nc] = true
			var i := nc.y * w + nc.x
			if _tier > 0 and _opened[i] == _tier:
				continue
			var t := world.tiles[i]
			if t == Tiles.AIR:
				if home[i] == 1:
					return dc
				q.append(nc)   # a natural hollow the colony hasn't dug into yet: costs no digging
				d.append(dc)
				continue
			if Tiles.hp(t) == INF or Tiles.tier(t) >= _tier:
				continue   # plain ground only: the band itself is the thing to reach
			q.append(nc)
			d.append(dc + 1)
	return -1

## The colony's tier went up: work out what opens (drawn as still sealed until play()).
## Returns a summary of the opened ground: {cells, rect (Rect2i), res {id: tiles}, locked {id: tiles},
## depth (mean row), gate (Vector2i: first tile of the new tier on the colony's way in), earth}.
## Empty summary (cells = 0) when nothing new opens.
func prepare(new_tier: int, hint := Vector2(-1, -1)) -> Dictionary:
	if world == null or new_tier == _tier:
		return {"cells": 0, "rect": Rect2i(), "res": {}, "locked": {}, "depth": 0.0, "gate": Vector2i(-1, -1), "earth": 0}
	var now := _compute(new_tier)
	var opened := PackedByteArray()
	opened.resize(now.size())
	var from := mini(_top_row(new_tier), _top_row(_tier)) * world.width
	for i in range(from, now.size()):
		if _sealed[i] == 1 and now[i] == 0:
			opened[i] = 1
	var out := _summarize(opened, new_tier)
	var g := _gate_search(opened, new_tier, hint)
	out.gate = g.gate
	out.earth = g.earth
	for i in range(from, now.size()):
		if opened[i] == 1:
			_opened[i] = new_tier
			_write(i, 1, 0)
			world.set_flag(Vector2i(i % world.width, i / world.width), WorldData.FLAG_DISCOVERED, true)
	_sealed = now
	_tier = new_tier
	_pv.clear()
	_pending = out.cells > 0
	if _pending:
		_tex.update(_img)
		_veil_mat.set_shader_parameter("radius", 0.0)
		_veil_mat.set_shader_parameter("origin", Vector2(-9999, -9999))
		_wash_mat.set_shader_parameter("radius", 0.0)
		_wash_mat.set_shader_parameter("origin", Vector2(-9999, -9999))
	return out

## Centre of the opened (pending) cell nearest to p - where the veil starts burning.
func nearest_opened(p: Vector2) -> Vector2:
	var best := p
	var bd := INF
	for i in _opened.size():
		if _opened[i] != _tier or _tier <= 0:
			continue
		var q := WorldData.cell_to_pos(Vector2i(i % world.width, i / world.width))
		var d := q.distance_squared_to(p)
		if d < bd:
			bd = d
			best = q
	return best

## Burn the veil away from `origin` (world px).
func play(origin: Vector2) -> void:
	if not _pending:
		return
	_pending = false
	_playing = true
	_origin = origin
	_radius = 0.0
	_far = 0.0
	for i in _sealed.size():
		if _opened[i] == _tier:
			_far = maxf(_far, WorldData.cell_to_pos(Vector2i(i % world.width, i / world.width)).distance_to(origin))
	for m in [_veil_mat, _wash_mat]:
		m.set_shader_parameter("origin", origin)
		m.set_shader_parameter("radius", 0.0)

func _process(delta: float) -> void:
	if not _playing:
		return
	# accelerate a little so far corners don't keep the reveal going for ages
	_radius += REVEAL_SPEED * delta * (1.0 + _radius / 500.0)
	_veil_mat.set_shader_parameter("radius", _radius)
	_wash_mat.set_shader_parameter("radius", _radius)
	if _radius > _far + 60.0:
		_playing = false
		for i in _sealed.size():
			if _opened[i] == _tier:
				_write(i, 0, 0)
		_tex.update(_img)
		_veil_mat.set_shader_parameter("radius", -1.0)
		_wash_mat.set_shader_parameter("radius", -1.0)
		reveal_finished.emit()
