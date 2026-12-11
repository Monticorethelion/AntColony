class_name DigCaveBreach
extends Node2D
## A sealed hollow behind a hard layer, and the moment it is broken into.
##   Before: the hollow is real AIR in WorldData (so the terrain renders a true cavity with lit rims),
##   hidden under a "seal": a sprite composed from the earth that would be there, shaded by the same
##   strata tint as the terrain, so it reads as solid ground with a few teasing glints.
##   open(at): the seal burns away outward from the breach (hot crumbling rim), the roof over the
##   hollow caves in (real digs -> real rubble pickups), light floods in as rays from the hole, and the
##   chamber stays softly lit with sparkling deposits and drifting dust.
## Add it right after the TerrainView (the seal must sit over the terrain but under ants and fx), and
## add `light` (additive) wherever it should draw - usually above the ants.

signal opened(origin: Vector2)

const SEAL_SHADER := """
shader_type canvas_item;
uniform sampler2D strata : filter_linear, repeat_disable;
uniform float world_h = 2640.0;
uniform vec2 origin = vec2(-9999.0);
uniform float radius = -1.0;
varying vec2 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy; }
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	vec3 t = texture(strata, vec2(0.5, clamp(wp.y / world_h, 0.0, 1.0))).rgb * 2.0;
	float lum = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	float keep = smoothstep(0.6, 0.95, lum) * 0.75;
	vec3 col = mix(c.rgb * t, c.rgb * mix(t, vec3(1.0), 0.6), keep);
	// burn-away: ragged front expanding from the breach, white-hot just behind the edge
	float d = distance(wp, origin) + (vnoise(wp * 0.22) - 0.5) * 16.0 + (vnoise(wp * 0.9) - 0.5) * 5.0;
	float e = d - radius;
	if (radius > 0.0 && e < 0.0) discard;
	float rim = radius > 0.0 ? smoothstep(9.0, 0.0, e) : 0.0;
	col = mix(col, vec3(1.0, 0.82, 0.45), rim * 0.85);
	col += vec3(1.0, 0.95, 0.8) * smoothstep(2.5, 0.0, e) * step(0.0, radius);
	COLOR = vec4(col, c.a) * COLOR;
}
"""

var world: WorldData
var cells := {}              ## Vector2i -> original tile type (the hollow, AIR in the world)
var roof: Array[Vector2i] = []  ## tiles that cave in when the hollow is breached
var bounds := Rect2i()       ## hollow cells' bounding box
var is_open := false
var light: Node2D            ## additive light layer (rays, glow, motes, sparkles)
var t_open := -1.0           ## seconds since opened (-1 = sealed)
var origin := Vector2.ZERO

var _seal: Sprite2D
var _seal_mat: ShaderMaterial
var _radius := -1.0
var _radius_max := 0.0
var _collapse: Array = []    ## [delay, cell]
var _time := 0.0
var _glow_tex: Texture2D
var _motes: Array[Dictionary] = []
var _stars: Array[Dictionary] = []
var _ore: Array[Vector2i] = []
var _star_t := 0.0
var _rng := RandomNumberGenerator.new()

## hollow: cell -> the tile type that "was" there (used to paint the seal). disguise: solid cells inside
## or around the hollow (pillars, boulders, a rock floor) -> what to paint them as while sealed, so the
## seal doesn't trace the cave's outline. Call after TerrainView.setup.
func setup(wd: WorldData, terrain: TerrainView, hollow: Dictionary, roof_cells: Array[Vector2i], disguise := {}) -> void:
	world = wd
	cells = hollow
	roof = roof_cells
	_rng.seed = 77
	var first := true
	for c: Vector2i in cells:
		bounds = Rect2i(c, Vector2i.ONE) if first else bounds.expand(c).expand(c + Vector2i.ONE)
		first = false
	_build_seal(terrain, disguise)
	light = Node2D.new()
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	light.material = m
	light.draw.connect(_draw_light)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 128
	gt.height = 128
	_glow_tex = gt

func contains(c: Vector2i) -> bool:
	return cells.has(c)

func center() -> Vector2:
	return (Vector2(bounds.position) + Vector2(bounds.size) * 0.5) * Tiles.TILE_SIZE

## Lowest open row of the hollow (its floor), for depth tracking.
func floor_row() -> int:
	return bounds.end.y - 1

## Solid cells lining the hollow (where its deposits are).
func wall_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var seen := {}
	for c: Vector2i in cells:
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var n := c + Vector2i(dx, dy)
				if not seen.has(n) and not cells.has(n) and world.is_solid(n):
					seen[n] = true
					out.append(n)
	return out

## Paint the earth that hides the hollow: hollow cells get their original bulk material, and the solid
## ring around them (whose rims would betray the cavity) is repainted as plain interior material.
func _build_seal(terrain: TerrainView, disguise: Dictionary) -> void:
	var tex := terrain.tex
	var T := TerrainTex.TEX
	var r := bounds.grow(1)
	var img := Image.create(r.size.x * T, r.size.y * T, false, Image.FORMAT_RGBA8)
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var c := Vector2i(x, y)
			var at := (c - r.position) * T
			if cells.has(c) or disguise.has(c):
				var t: int = cells[c] if cells.has(c) else disguise[c]
				img.blit_rect(tex.image_for(t), tex.src_rect(t, c), at)
			elif world.is_solid(c) and _ring_ok(c):
				terrain._material_into(img, world.get_tile(c), c, at)
	_seal = Sprite2D.new()
	_seal.centered = false
	_seal.texture = ImageTexture.create_from_image(img)
	_seal.scale = Vector2.ONE * (float(Tiles.TILE_SIZE) / T)
	_seal.position = Vector2(r.position * Tiles.TILE_SIZE)
	var sh := Shader.new()
	sh.code = SEAL_SHADER
	_seal_mat = ShaderMaterial.new()
	_seal_mat.shader = sh
	_seal_mat.set_shader_parameter("strata", terrain.material_terrain.get_shader_parameter("strata"))
	_seal_mat.set_shader_parameter("world_h", float(world.height * Tiles.TILE_SIZE))
	_seal.material = _seal_mat
	add_child(_seal)

## A ring cell may be repainted only if every open cell it touches belongs to the hollow (cells that
## also face the dig shaft keep their real look, so marks and rims there stay visible).
func _ring_ok(c: Vector2i) -> bool:
	var touches := false
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var n := c + Vector2i(dx, dy)
			if world.is_open(n):
				if not cells.has(n):
					return false
				touches = true
	return touches

## Breach the hollow at a world position: burn the seal away, cave the roof in, flood it with light.
func open(at: Vector2) -> void:
	if is_open:
		return
	is_open = true
	t_open = 0.0
	origin = at
	_radius = 0.1
	var far := 0.0
	for c: Vector2i in cells:
		far = maxf(far, WorldData.cell_to_pos(c).distance_to(at))
	_radius_max = far + 40.0
	_seal_mat.set_shader_parameter("origin", at)
	_seal_mat.set_shader_parameter("radius", _radius)
	# roof tiles give way from the breach outward, one after another
	for c in roof:
		var d := absf(WorldData.cell_to_pos(c).x - at.x) / Tiles.TILE_SIZE
		_collapse.append([0.12 + d * 0.05, c])
	_collapse.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for c in wall_cells():
		if world.get_tile(c) in [Tiles.ORE_SUGAR, Tiles.ORE_IRON, Tiles.ORE_AMBER]:
			_ore.append(c)
	for i in 34:
		_motes.append({"p": center() + Vector2(_rng.randf_range(-1, 1) * bounds.size.x * 5.5, _rng.randf_range(-1, 1) * bounds.size.y * 5.0),
			"v": Vector2(_rng.randf_range(-3, 3), _rng.randf_range(-2, 4)), "ph": _rng.randf() * TAU, "s": _rng.randf_range(0.5, 1.2)})
	opened.emit(at)

func _process(delta: float) -> void:
	_time += delta
	if is_open:
		var frozen := DigFx.instance != null and DigFx.instance.hitstop > 0.0
		if not frozen:
			t_open += delta
			# the burn front races out, then eases as it reaches the far walls
			if _radius >= 0.0:
				_radius += delta * lerpf(420.0, 140.0, clampf(_radius / _radius_max, 0.0, 1.0))
				_seal_mat.set_shader_parameter("radius", _radius)
				if _radius > _radius_max:
					_radius = -1.0
					_seal.visible = false
			while not _collapse.is_empty() and t_open >= _collapse[0][0]:
				var c: Vector2i = _collapse.pop_front()[1]
				if world.is_solid(c):
					world.apply_dig(c, 999.0, 99 if Tiles.hp(world.get_tile(c)) < INF else 0)
		_tick_light(delta)
	else:
		_tick_teaser(delta)
	light.queue_redraw()

## Sealed: now and then a faint glint escapes through the shaft-side crack, hinting at the hollow.
func _tick_teaser(delta: float) -> void:
	_tick_stars(delta)
	_star_t -= delta
	if _star_t <= 0.0:
		_star_t = _rng.randf_range(0.5, 1.1)
		var keys := cells.keys()
		var c: Vector2i = keys[_rng.randi() % keys.size()]
		if c.y <= bounds.position.y + 2:
			_stars.append({"p": WorldData.cell_to_pos(c) + Vector2(_rng.randf_range(-5, 5), _rng.randf_range(-5, 5)),
				"t": 0.0, "life": 0.7, "s": 3.0, "col": Color(1, 0.95, 0.75, 0.35)})

func _tick_light(delta: float) -> void:
	for m in _motes:
		m.p += (m.v as Vector2) * delta + Vector2(sin(_time * 0.7 + m.ph) * 4.0 * delta, 0)
		var lc := (m.p as Vector2) - center()
		if absf(lc.x) > bounds.size.x * 6.0 or absf(lc.y) > bounds.size.y * 6.0:
			m.p = center() + Vector2(_rng.randf_range(-1, 1) * bounds.size.x * 5.0, -bounds.size.y * 5.0)
	_tick_stars(delta)
	_star_t -= delta
	if _star_t <= 0.0 and not _ore.is_empty():
		_star_t = 0.05 if t_open < 2.0 else 0.11
		var c: Vector2i = _ore[_rng.randi() % _ore.size()]
		var t := world.get_tile(c)
		if t in [Tiles.ORE_SUGAR, Tiles.ORE_IRON, Tiles.ORE_AMBER]:
			var col: Color = GlintLayer.GLINT_COL[t]
			_stars.append({"p": Vector2(c) * Tiles.TILE_SIZE + Vector2(_rng.randf_range(2, 10), _rng.randf_range(2, 10)),
				"t": 0.0, "life": _rng.randf_range(0.45, 0.8), "s": _rng.randf_range(4.0, 7.0), "col": col})

func _tick_stars(delta: float) -> void:
	for i in range(_stars.size() - 1, -1, -1):
		_stars[i].t += delta
		if _stars[i].t >= _stars[i].life:
			_stars.remove_at(i)

func _draw_light() -> void:
	for s in _stars:
		var k: float = sin(s.t / s.life * PI)
		var col: Color = s.col
		col.a *= k
		var p: Vector2 = s.p
		var r: float = s.s * k
		light.draw_line(p + Vector2(0, -r), p + Vector2(0, r), col, 1.0)
		light.draw_line(p + Vector2(-r, 0), p + Vector2(r, 0), col, 1.0)
		light.draw_texture_rect(_glow_tex, Rect2(p - Vector2(r, r) * 0.9, Vector2(r, r) * 1.8), false, Color(col, col.a * 0.5))
	if not is_open:
		return
	var t := t_open
	var c := center()
	var half := Vector2(bounds.size) * Tiles.TILE_SIZE * 0.5
	# 1. the flash of air and light rushing in
	var flash := exp(-t * 3.0)
	light.draw_texture_rect(_glow_tex, Rect2(origin - half * 1.6, half * 3.2), false, Color(1, 0.85, 0.55, 0.85 * flash))
	# 2. the chamber stays softly lit (warm ambient + bright pool under the hole)
	var amb := minf(t * 2.0, 1.0)
	light.draw_texture_rect(_glow_tex, Rect2(c - half * 1.25, half * 2.5), false, Color(1, 0.72, 0.38, 0.22 * amb))
	var floor_y := float(bounds.end.y) * Tiles.TILE_SIZE
	light.draw_texture_rect(_glow_tex, Rect2(Vector2(origin.x, floor_y) - Vector2(70, 26), Vector2(140, 52)), false, Color(1, 0.85, 0.55, 0.35 * amb))
	# 3. light shafts fanning down from the breach, flickering slowly
	var rays := minf(t * 3.0, 1.0) * (0.55 + 0.45 * exp(-t * 0.8))
	for i in 7:
		var u := (i - 3.0) / 3.0
		var w0 := 3.0 + absf(u) * 2.0
		var spread := u * half.x * 0.95 + sin(_time * 0.6 + i * 1.7) * 6.0
		var a := (0.16 - absf(u) * 0.06) * rays * (0.8 + 0.2 * sin(_time * 1.3 + i * 2.1))
		var top := origin + Vector2(u * 10.0, -4)
		var bot := Vector2(origin.x + spread, floor_y)
		var dir := (bot - top).normalized().orthogonal()
		var wb := w0 * 5.0
		var pts := PackedVector2Array([top - dir * w0, top + dir * w0, bot + dir * wb, bot - dir * wb])
		var cols := PackedColorArray([Color(1, 0.9, 0.65, a), Color(1, 0.9, 0.65, a), Color(1, 0.8, 0.5, 0.0), Color(1, 0.8, 0.5, 0.0)])
		light.draw_polygon(pts, cols)
	# 4. dust motes drifting through the beams
	for m in _motes:
		var p: Vector2 = m.p
		var dx := absf(p.x - origin.x) / maxf(half.x, 1.0)
		var lit := clampf(1.0 - dx, 0.15, 1.0) * amb
		var tw := 0.5 + 0.5 * sin(_time * 2.0 + m.ph)
		light.draw_circle(p, m.s, Color(1, 0.9, 0.7, 0.35 * lit * tw))
