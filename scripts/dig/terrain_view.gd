class_name TerrainView
extends Node2D
## Rich, chunk-cached terrain renderer (drop-in replacement for WorldView: call setup(wd)).
## Each 16x16-tile chunk is composited once on the CPU into an Image (native blits only) and shown as
## one textured sprite. A dig only recomposes the 3x3 cells around it and re-uploads that chunk.
## A shader adds strata colour shifts + depth darkness. Child layers: sky, cracks, glints, fog,
## designation overlay.

const CHUNK := 16
const TEX := TerrainTex.TEX
const NB := [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0), Vector2i(0, 0),
	Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]
const FILLET_SRC := [7, 3, 5, 1, 6, 8, 0, 2] ## neighbour order to borrow a material from

static var _shared_tex: TerrainTex

var world: WorldData
var tex: TerrainTex
var material_terrain: ShaderMaterial
var sky: SkyView
var cracks: CrackLayer
var glints: GlintLayer
var fog: FogLayer
var designation: DesignationLayer
var _chunk_root: Node2D
var _chunks := {}          ## Vector2i chunk -> {img, itex, sprite}
var _dirty := {}           ## Vector2i cell -> true, awaiting recomposition
var _tmp: Image
var _tmp2: Image
## Chunks more than this many chunk rows above/below the view are freed (a tall world would otherwise
## keep every chunk it ever showed: ~0.6 MB of image + texture each). 0 = keep everything.
var evict_rows := 0
var _evict_t := 0

## Strata look: the row-tint texture colours the earth band by band (alpha = band index / 3), and each
## band adds its own procedural character so depth reads at a glance: Ochre Clayrun gets warm sediment
## banding, Slatebone Deeps pale bedding seams, Ember Gneiss slowly breathing molten veins.
const SHADER := """
shader_type canvas_item;
uniform sampler2D strata : filter_linear, repeat_disable;
uniform sampler2D looks : filter_linear, repeat_disable;
uniform float world_h = 2640.0;
uniform float calm = 0.0; // 0..1: caps bright flecks (pebbles, shards) so busy deep rock reads quieter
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
	vec4 st = texture(strata, vec2(0.5, clamp(wp.y / world_h, 0.0, 1.0)));
	vec3 t = st.rgb * 2.0;
	float band = st.a * 3.0;
	float lum = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	float keep = smoothstep(0.6, 0.95, lum) * 0.75; // bright crystals resist the strata tint
	vec3 col = mix(c.rgb * t, c.rgb * mix(t, vec3(1.0), 0.6), keep);
	float w1 = clamp(1.0 - abs(band - 1.0), 0.0, 1.0);
	float sed = sin(wp.y * 0.42 + vnoise(wp * vec2(0.02, 0.08)) * 5.0);
	col *= 1.0 + w1 * 0.12 * sed;
	float w2 = clamp(1.0 - abs(band - 2.0), 0.0, 1.0);
	float seam = smoothstep(0.9, 0.985, sin(wp.y * 0.3 + vnoise(wp * 0.03) * 4.0) * 0.5 + 0.5);
	col = mix(col, col * 0.7 + vec3(0.16, 0.19, 0.24), w2 * seam * 0.8);
	float w3 = clamp(band - 2.0, 0.0, 1.0);
	float v = abs(vnoise(wp * 0.035) - 0.5) + abs(vnoise(wp * 0.12 + 7.0) - 0.5) * 0.3;
	float vein = smoothstep(0.075, 0.0, v);
	float halo = smoothstep(0.16, 0.0, v) * 0.35;
	float pulse = 0.6 + 0.4 * sin(TIME * 1.6 + wp.x * 0.03 + wp.y * 0.02);
	col += w3 * (vein * 1.5 + halo) * pulse * vec3(1.0, 0.4, 0.1) * c.a;
	float l2 = dot(col, vec3(0.299, 0.587, 0.114));
	col *= mix(1.0, min(1.0, 0.36 / max(l2, 0.001)), calm * smoothstep(0.3, 0.6, l2));
	// biome looks (Strata.look_image): r amber resin, g sporelight mycelium, b lava light. Added after
	// the calm cap so their light survives it; kept to the rock (c.a) and dim enough for ants to read.
	vec4 lk = texture(looks, vec2(0.5, clamp(wp.y / world_h, 0.0, 1.0)));
	float tw = 0.5 + 0.5 * sin(TIME * 0.9 + wp.x * 0.05 + wp.y * 0.03);
	if (lk.r > 0.01) {
		float flow = vnoise(wp * vec2(0.012, 0.04) + vec2(0.0, vnoise(wp * 0.01) * 3.0));
		float resin = smoothstep(0.52, 0.78, flow);
		// pale, honey-warm rock: lift the darks (softens the granite's cracks) and warm the mids
		float lv = dot(col, vec3(0.299, 0.587, 0.114));
		vec3 honey = vec3(0.40, 0.29, 0.16) + lv * vec3(0.95, 0.72, 0.42);
		col = mix(col, honey, lk.r * 0.72);
		col += lk.r * resin * vec3(0.32, 0.17, 0.03) * (0.75 + 0.25 * tw);
		// deep amber lodes glowing through the rock, very broad and soft
		float lode = smoothstep(0.62, 0.85, vnoise(wp * 0.007 + 11.0));
		col += lk.r * lode * vec3(0.16, 0.07, 0.0) * (0.8 + 0.2 * tw);
		vec2 g = floor(wp / 5.0);
		float fl = step(0.985, hash(g));
		col += lk.r * fl * vec3(1.0, 0.62, 0.2) * (0.35 + 0.5 * tw);
	}
	if (lk.g > 0.01) {
		float th = abs(vnoise(wp * 0.045 + 3.0) - 0.5) + abs(vnoise(wp * 0.11 + 9.0) - 0.5) * 0.25;
		float thread = smoothstep(0.035, 0.0, th);
		col = mix(col, col * vec3(0.85, 1.15, 1.1) + vec3(0.01, 0.045, 0.05), lk.g * 0.65);
		col += lk.g * thread * vec3(0.14, 0.62, 0.52) * (0.6 + 0.4 * tw);
		// broad bioluminescent haze breathing through the rock
		float haze = smoothstep(0.55, 0.85, vnoise(wp * 0.008 + 23.0));
		col += lk.g * haze * vec3(0.02, 0.10, 0.09) * (0.7 + 0.3 * sin(TIME * 0.7 + wp.y * 0.01));
		vec2 g2 = floor(wp / 4.0);
		float h2 = hash(g2 + 17.0);
		float spot = step(0.972, h2);
		vec3 sc = mix(vec3(0.3, 1.0, 0.85), vec3(0.65, 0.5, 1.0), step(0.992, h2));
		col += lk.g * spot * sc * (0.3 + 0.55 * (0.5 + 0.5 * sin(TIME * 2.0 + h2 * 40.0)));
	}
	if (lk.b > 0.01) {
		float v2 = abs(vnoise(wp * 0.03 + 5.0) - 0.5) + abs(vnoise(wp * 0.1 + 2.0) - 0.5) * 0.3;
		float crack = smoothstep(0.05, 0.0, v2);
		float glowl = smoothstep(0.2, 0.0, v2);
		float p2 = 0.65 + 0.35 * sin(TIME * 1.3 + wp.x * 0.02 - wp.y * 0.015);
		col += lk.b * (crack * vec3(1.0, 0.45, 0.08) * 0.9 + glowl * vec3(0.30, 0.07, 0.0)) * p2 * c.a;
		col += lk.b * vec3(0.08, 0.02, 0.0);
		// broad heat pools: magma close under the rock lights it from within
		float heat = smoothstep(0.58, 0.9, vnoise(wp * 0.006 + 31.0));
		col += lk.b * heat * vec3(0.24, 0.07, 0.0) * p2;
	}
	COLOR = vec4(col, c.a) * COLOR;
}
"""

func setup(wd: WorldData) -> void:
	world = wd
	if _shared_tex == null:
		_shared_tex = TerrainTex.new()
	tex = _shared_tex
	_tmp = Image.create(TEX, TEX, false, Image.FORMAT_RGBA8)
	_tmp2 = Image.create(TEX, TEX, false, Image.FORMAT_RGBA8)
	var sh := Shader.new()
	sh.code = SHADER
	material_terrain = ShaderMaterial.new()
	material_terrain.shader = sh
	material_terrain.set_shader_parameter("strata", ImageTexture.create_from_image(Strata.tint_image(wd)))
	material_terrain.set_shader_parameter("world_h", float(wd.height * Tiles.TILE_SIZE))
	material_terrain.set_shader_parameter("looks", ImageTexture.create_from_image(Strata.look_image(wd)))

	sky = SkyView.new()
	add_child(sky)
	sky.setup(wd)
	_chunk_root = Node2D.new()
	_chunk_root.name = "Chunks"
	add_child(_chunk_root)
	cracks = CrackLayer.new()
	add_child(cracks)
	cracks.setup(wd, tex)
	glints = GlintLayer.new()
	add_child(glints)
	glints.setup(wd)
	fog = FogLayer.new()
	add_child(fog)
	fog.setup(wd)
	designation = DesignationLayer.new()
	add_child(designation)
	designation.setup(wd)
	wd.tile_changed.connect(_on_tile_changed)

func _on_tile_changed(c: Vector2i) -> void:
	for d in NB:
		_dirty[c + d] = true

func _process(_d: float) -> void:
	if world == null:
		return
	_flush_dirty()
	_ensure_visible_chunks()
	if evict_rows > 0:
		_evict_t += 1
		if _evict_t >= 30:
			_evict_t = 0
			_evict_far()

func _evict_far() -> void:
	var r := visible_rect()
	var span := float(CHUNK * Tiles.TILE_SIZE)
	var r0 := floori(r.position.y / span) - evict_rows
	var r1 := floori(r.end.y / span) + evict_rows
	for k: Vector2i in _chunks.keys():
		if k.y < r0 or k.y > r1:
			var ch: Dictionary = _chunks[k]
			(ch.sprite as Sprite2D).queue_free()
			_chunks.erase(k)

## World-space rect currently on screen.
func visible_rect() -> Rect2:
	var xf := get_canvas_transform().affine_inverse()
	var vr := get_viewport_rect()
	return Rect2(xf * vr.position, Vector2.ZERO).expand(xf * vr.end)

func _ensure_visible_chunks() -> void:
	var r := visible_rect().grow(Tiles.TILE_SIZE * 4)
	var span := CHUNK * Tiles.TILE_SIZE
	var c0 := Vector2i(maxi(floori(r.position.x / span), 0), maxi(floori(r.position.y / span), 0))
	var c1 := Vector2i(mini(floori(r.end.x / span), (world.width - 1) / CHUNK), mini(floori(r.end.y / span), (world.height - 1) / CHUNK))
	for cy in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			var k := Vector2i(cx, cy)
			if not _chunks.has(k):
				_build_chunk(k)

func _build_chunk(k: Vector2i) -> void:
	var img := Image.create(CHUNK * TEX, CHUNK * TEX, false, Image.FORMAT_RGBA8)
	for y in CHUNK:
		for x in CHUNK:
			var c := k * CHUNK + Vector2i(x, y)
			if world.in_bounds(c):
				_compose(img, c, Vector2i(x, y) * TEX)
	var itex := ImageTexture.create_from_image(img)
	var spr := Sprite2D.new()
	spr.centered = false
	spr.texture = itex
	spr.scale = Vector2.ONE * (float(Tiles.TILE_SIZE) / TEX)
	spr.position = Vector2(k * CHUNK * Tiles.TILE_SIZE)
	spr.material = material_terrain
	_chunk_root.add_child(spr)
	_chunks[k] = {"img": img, "itex": itex, "sprite": spr}

func _flush_dirty() -> void:
	if _dirty.is_empty():
		return
	var touched := {}
	for c: Vector2i in _dirty:
		if not world.in_bounds(c):
			continue
		var k := Vector2i(c.x / CHUNK, c.y / CHUNK)
		if not _chunks.has(k):
			continue # built fresh when it comes into view
		_compose(_chunks[k].img, c, (c - k * CHUNK) * TEX)
		touched[k] = true
	_dirty.clear()
	for k in touched:
		(_chunks[k].itex as ImageTexture).update(_chunks[k].img)

func _solid(c: Vector2i) -> bool:
	if c.y < 0:
		return false
	return world.is_solid(c)

## Full material for a solid cell: bulk texture (with organic borders), plus the ore/root overlay
## on top of the surrounding bulk for per-tile materials.
func _material_into(dst: Image, t: int, c: Vector2i, at: Vector2i) -> void:
	if TerrainTex.PER_TILE.has(t):
		var host := _host_for(c, t)
		dst.blit_rect(tex.image_for(host), tex.src_rect(host, c), at)
		_bleed(dst, c, host, at)
		dst.blend_rect(tex.image_for(t), tex.src_rect(t, c), at)
	else:
		dst.blit_rect(tex.image_for(t), tex.src_rect(t, c), at)
		_bleed(dst, c, t, at)

func _host_for(c: Vector2i, t: int) -> int:
	for d in BLEED_DIRS:
		var nt := world.get_tile(c + d)
		if nt != Tiles.AIR and nt != Tiles.BEDROCK and not TerrainTex.PER_TILE.has(nt) and nt != Tiles.BUILT_WALL:
			return nt
	return TerrainTex.default_host(t)

const BLEED_DIRS := [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]

## Softer bulk neighbours bleed a ragged few texels into this tile (organic material boundaries).
func _bleed(img: Image, c: Vector2i, t: int, at: Vector2i) -> void:
	if TerrainTex.PER_TILE.has(t):
		return
	var hp := Tiles.hp(t)
	for d in 4:
		var n: Vector2i = c + BLEED_DIRS[d]
		var nt := world.get_tile(n)
		if nt == t or nt == Tiles.AIR or TerrainTex.PER_TILE.has(nt) or Tiles.hp(nt) >= hp:
			continue
		_tmp2.blit_rect(tex.image_for(nt), tex.src_rect(nt, c), Vector2i.ZERO)
		var mask: Image = tex.border_masks[d][(TerrainTex._hash(c) >> (d * 2)) & 3]
		img.blit_rect_mask(_tmp2, mask, Rect2i(0, 0, TEX, TEX), at)

## Composite one cell into a chunk image at texel offset `at`.
func _compose(img: Image, c: Vector2i, at: Vector2i) -> void:
	var key := 0
	for i in 9:
		if _solid(c + NB[i]):
			key |= 1 << i
	var is_sky := c.y < world.surface_y
	var t := world.get_tile(c)
	var full := Rect2i(0, 0, TEX, TEX)
	if key == 511:
		_material_into(img, t, c, at)
	else:
		# background: transparent sky or tunnel back-wall
		if is_sky:
			img.blit_rect(tex.clear_tile, full, at)
		else:
			img.blit_rect(tex.air_img, Rect2i((c.x & 3) * TEX, (c.y & 3) * TEX, TEX, TEX), at)
		if key != 0:
			if is_sky:
				key |= 512
			var piece := tex.edge_piece(key)
			var mt := t
			if mt == Tiles.AIR:
				for i in FILLET_SRC:
					var nt := world.get_tile(c + NB[i])
					if _solid(c + NB[i]) and nt != Tiles.AIR:
						mt = nt
						break
			if mt != Tiles.AIR:
				_material_into(_tmp, mt, c, Vector2i.ZERO)
				img.blit_rect_mask(_tmp, piece[0], full, at)
			img.blend_rect(piece[1], full, at)
	# grass: fringe on top of sky-exposed ground, blades poking into the sky cell above it
	var hv := TerrainTex._hash(c) & 3
	if t != Tiles.AIR and c.y == world.surface_y and not _solid(c + Vector2i(0, -1)):
		img.blend_rect(tex.grass_fringe[hv], full, at)
	elif t == Tiles.AIR and is_sky and _solid(c + Vector2i(0, 1)) and c.y + 1 == world.surface_y:
		img.blend_rect(tex.grass_blades[hv], full, at)
