class_name TerrainView
extends Node2D
## Rich, chunk-cached terrain renderer: call setup(wd).
## Each 16x16-tile chunk is composited once on the CPU into an Image (native blits only) and shown as
## one textured sprite. A dig only recomposes the 3x3 cells around it and re-uploads that chunk.
## A shader adds strata colour shifts + depth darkness. Child layers: cracks, glints, fog.

const CHUNK := 16
const TEX := TerrainTex.TEX
const NB := [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0), Vector2i(0, 0),
	Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]
const FILLET_SRC := [7, 3, 5, 1, 6, 8, 0, 2] ## neighbour order to borrow a material from

static var _shared_tex: TerrainTex

var world: WorldData
var tex: TerrainTex
var material_terrain: ShaderMaterial
var cracks: CrackLayer
var glints: GlintLayer
var fog: FogLayer
var _chunk_root: Node2D
var _chunks := {}          ## Vector2i chunk -> {img, itex, sprite}
var _dirty := {}           ## Vector2i cell -> true, awaiting recomposition
var _tmp: Image
var _tmp2: Image
var _tmp_ore: Image
## Chunks more than this many chunk rows above/below the view are freed (a tall world would otherwise
## keep every chunk it ever showed: ~0.6 MB of image + texture each). 0 = keep everything.
var evict_rows := 0
## Wall-clock budget (ms) for building newly visible chunks in one frame (0 = build them all at once).
var build_ms := 0.0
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
// Voronoi edge distance (F2 - F1) in cell units: angular crack networks instead of noise contours.
float vedge(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 o = vec2(float(x), float(y));
			vec2 r = o + vec2(hash(i + o), hash(i + o + 31.0)) * 0.8 + 0.1 - f;
			float d = dot(r, r);
			if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
		}
	}
	return sqrt(d2) - sqrt(d1);
}
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	// texel kind from the chunk's alpha code (TerrainTex): 1.0 rock / earth, ORE_A ore, BACK_A tunnel back wall
	float is_ore = step(0.975, c.a) * (1.0 - step(0.993, c.a));
	float back = step(0.5, c.a) * (1.0 - step(0.97, c.a));
	float rock = step(0.993, c.a);
	vec4 st = texture(strata, vec2(0.5, clamp(wp.y / world_h, 0.0, 1.0)));
	vec3 t = st.rgb * 2.0;
	float band = st.a * 3.0;
	float lum = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	float keep = smoothstep(0.6, 0.95, lum) * 0.75; // bright crystals resist the strata tint
	vec3 col = mix(c.rgb * t, c.rgb * mix(t, vec3(1.0), 0.6), keep);
	col = mix(col, c.rgb * mix(t, vec3(1.0), 0.8), is_ore);   // ore keeps its own colour in every band
	float w1 = clamp(1.0 - abs(band - 1.0), 0.0, 1.0) * rock;
	float sed = sin(wp.y * 0.42 + vnoise(wp * vec2(0.02, 0.08)) * 5.0);
	col *= 1.0 + w1 * 0.12 * sed;
	float w2 = clamp(1.0 - abs(band - 2.0), 0.0, 1.0) * rock;
	float seam = smoothstep(0.9, 0.985, sin(wp.y * 0.3 + vnoise(wp * 0.03) * 4.0) * 0.5 + 0.5);
	col = mix(col, col * 0.7 + vec3(0.16, 0.19, 0.24), w2 * seam * 0.8);
	float w3 = clamp(band - 2.0, 0.0, 1.0) * rock;
	float v = abs(vnoise(wp * 0.035) - 0.5) + abs(vnoise(wp * 0.12 + 7.0) - 0.5) * 0.3;
	float vein = smoothstep(0.075, 0.0, v);
	float halo = smoothstep(0.16, 0.0, v) * 0.35;
	float pulse = 0.6 + 0.4 * sin(TIME * 1.6 + wp.x * 0.03 + wp.y * 0.02);
	col += w3 * (vein * 1.5 + halo) * pulse * vec3(1.0, 0.4, 0.1);
	float l2 = dot(col, vec3(0.299, 0.587, 0.114));
	col *= mix(1.0, min(1.0, 0.36 / max(l2, 0.001)), calm * smoothstep(0.3, 0.6, l2) * (1.0 - is_ore * 0.6));
	// biome looks (Strata.look_image): r amber resin, g sporelight mycelium, b lava light, a rust. Added
	// after the calm cap so their light survives it; kept to the rock and dim enough for ants to read.
	vec4 lk = texture(looks, vec2(0.5, clamp(wp.y / world_h, 0.0, 1.0)));
	float tw = 0.5 + 0.5 * sin(TIME * 0.9 + wp.x * 0.05 + wp.y * 0.03);
	if (lk.a > 0.01) {
		// Rustvein: banded ironstone. Thick warped beds of maroon, rust, grey iron and ochre (one bed is
		// several tiles tall), broad cracks, rust stains streaking down, a dim orange warmth. The earth
		// atlas here is nearly flat grey, so its brightness only says which material (pale clay lenses,
		// dark boulders); the beds give the colour.
		float yy = wp.y + (vnoise(wp * vec2(0.005, 0.018)) - 0.5) * 90.0 + wp.x * 0.06;
		float bs = vnoise(vec2(1.7, yy * 0.022));
		vec3 bed = mix(vec3(0.5, 0.12, 0.08), vec3(0.74, 0.25, 0.1), smoothstep(0.38, 0.44, bs));
		bed = mix(bed, vec3(0.36, 0.27, 0.31), smoothstep(0.56, 0.62, bs));
		bed = mix(bed, vec3(0.76, 0.42, 0.15), smoothstep(0.7, 0.76, bs));
		bed *= 0.94 + 0.06 * sin(yy * 0.35);                       // thin laminae inside a bed
		float pale = smoothstep(0.55, 0.66, lum);                    // clay lens
		vec3 rc = bed * (c.rgb / 0.42);
		rc = mix(rc, c.rgb * vec3(1.0, 0.78, 0.66), pale);
		// broad cracks (a few tiles long), dark with a lit lower lip
		vec2 cp = wp / 46.0 + vec2(vnoise(wp * 0.03), vnoise(wp * 0.03 + 5.0)) * 0.35;
		float ce = vedge(cp);
		float zone = smoothstep(0.56, 0.68, vnoise(wp * 0.007 + 8.0));   // cracks only in some patches
		float crack = smoothstep(0.06, 0.02, ce) * zone;
		rc *= 1.0 - 0.6 * crack;
		// thin grey hematite layers threading through the beds
		float thin = smoothstep(0.9, 0.97, sin(yy * 0.13 + bs * 9.0));
		rc = mix(rc, rc * 0.55 + vec3(0.1, 0.09, 0.1), thin * 0.6 * (1.0 - pale));
		// rust stains dripping down the rock: narrow vertical streaks that fade out
		float sx = vnoise(vec2(wp.x * 0.22, 5.0));
		float sl = vnoise(vec2(wp.x * 0.22, wp.y * 0.012 + 9.0));
		float stain = smoothstep(0.7, 0.8, sx) * smoothstep(0.55, 0.75, sl);
		rc = mix(rc, vec3(0.7, 0.3, 0.09) * (0.6 + 0.5 * lum), stain * 0.45 * (1.0 - pale));
		// dim orange light pooled in the rock
		rc += smoothstep(0.55, 0.9, vnoise(wp * 0.004 + 2.0)) * vec3(0.09, 0.03, 0.0) * (0.8 + 0.2 * tw);
		col = mix(col, rc, lk.a * rock);
	}
	if (lk.r > 0.01) {
		float flow = vnoise(wp * vec2(0.012, 0.04) + vec2(0.0, vnoise(wp * 0.01) * 3.0));
		float resin = smoothstep(0.52, 0.78, flow);
		// pale, honey-warm rock: lift the darks (softens the granite's cracks) and warm the mids
		float lv = dot(col, vec3(0.299, 0.587, 0.114));
		vec3 honey = vec3(0.40, 0.29, 0.16) + lv * vec3(0.95, 0.72, 0.42);
		col = mix(col, honey, lk.r * 0.72 * rock);
		col += lk.r * resin * vec3(0.32, 0.17, 0.03) * (0.75 + 0.25 * tw) * rock;
		// deep amber lodes glowing through the rock, very broad and soft
		float lode = smoothstep(0.62, 0.85, vnoise(wp * 0.007 + 11.0));
		col += lk.r * lode * vec3(0.16, 0.07, 0.0) * (0.8 + 0.2 * tw) * rock;
		vec2 g = floor(wp / 5.0);
		float fl = step(0.985, hash(g)) * smoothstep(1.7, 0.7, length(fract(wp / 5.0) * 5.0 - 2.5));   // round, not a 5 px square
		col += lk.r * fl * vec3(1.0, 0.62, 0.2) * (0.35 + 0.5 * tw) * rock;
	}
	if (lk.g > 0.01) {
		float th = abs(vnoise(wp * 0.045 + 3.0) - 0.5) + abs(vnoise(wp * 0.11 + 9.0) - 0.5) * 0.25;
		float thread = smoothstep(0.035, 0.0, th);
		col = mix(col, col * vec3(0.85, 1.15, 1.1) + vec3(0.01, 0.045, 0.05), lk.g * 0.65 * rock);
		col += lk.g * thread * vec3(0.14, 0.62, 0.52) * (0.6 + 0.4 * tw) * rock;
		// broad bioluminescent haze breathing through the rock
		float haze = smoothstep(0.55, 0.85, vnoise(wp * 0.008 + 23.0));
		col += lk.g * haze * vec3(0.02, 0.10, 0.09) * (0.7 + 0.3 * sin(TIME * 0.7 + wp.y * 0.01));
		vec2 g2 = floor(wp / 4.0);
		float h2 = hash(g2 + 17.0);
		float spot = step(0.972, h2) * smoothstep(1.5, 0.5, length(fract(wp / 4.0) * 4.0 - 2.0));
		vec3 sc = mix(vec3(0.3, 1.0, 0.85), vec3(0.65, 0.5, 1.0), step(0.992, h2));
		col += lk.g * spot * sc * (0.3 + 0.55 * (0.5 + 0.5 * sin(TIME * 2.0 + h2 * 40.0))) * rock;
	}
	if (lk.b > 0.01) {
		float v2 = abs(vnoise(wp * 0.03 + 5.0) - 0.5) + abs(vnoise(wp * 0.1 + 2.0) - 0.5) * 0.12;
		float crack = smoothstep(0.05, 0.0, v2);
		float glowl = smoothstep(0.2, 0.0, v2);
		float p2 = 0.65 + 0.35 * sin(TIME * 1.3 + wp.x * 0.02 - wp.y * 0.015);
		col += lk.b * (crack * vec3(1.0, 0.45, 0.08) * 0.9 + glowl * vec3(0.30, 0.07, 0.0)) * p2 * rock;
		col += lk.b * vec3(0.08, 0.02, 0.0);
		// broad heat pools: magma close under the rock lights it from within
		float heat = smoothstep(0.58, 0.9, vnoise(wp * 0.006 + 31.0));
		col += lk.b * heat * vec3(0.24, 0.07, 0.0) * p2 * (1.0 - back * 0.7);
	}
	// tunnels read as hollow: the back wall sinks toward a deep shade of the band (darker the deeper),
	// so rock, tunnel and the ants in it separate at a glance
	float row = wp.y / 12.0;
	float deep = clamp((row - 30.0) / 50.0, 0.0, 1.0);
	// dark rock (basalt, obsidian, the deep bands) is lifted to a floor so it never sinks to tunnel black
	float lr = dot(col, vec3(0.299, 0.587, 0.114));
	// (raised for phones: deep bands sank to navy-on-black; the floor now holds rock at a readable mid-dark)
	col *= mix(1.0, clamp((0.12 + 0.6 * lr) * deep / max(lr, 0.01), 1.0, 3.0), rock * 0.9);
	vec3 bc = col * mix(0.85, 0.45, deep);
	float lb = dot(bc, vec3(0.299, 0.587, 0.114));
	bc *= mix(1.0, min(1.0, 0.05 / max(lb, 0.001)), deep);
	col = mix(col, bc, back);
	// (COLOR already holds the texel times the modulate: multiplying by it squares the texel, which sank
	// the dark deep rocks to near-black on a phone. Below the main world the texel is divided back out.)
	vec3 vm = mix(COLOR.rgb, COLOR.rgb / pow(max(c.rgb, vec3(0.04)), vec3(0.8)), clamp((row - 470.0) / 40.0, 0.0, 1.0));
	COLOR = vec4(col * min(vm, vec3(1.0)), max(c.a, back) * COLOR.a);
}
"""

func setup(wd: WorldData) -> void:
	world = wd
	if _shared_tex == null:
		_shared_tex = TerrainTex.new()
	tex = _shared_tex
	_tmp = Image.create(TEX, TEX, false, Image.FORMAT_RGBA8)
	_tmp2 = Image.create(TEX, TEX, false, Image.FORMAT_RGBA8)
	_tmp_ore = Image.create(TEX, TEX, false, Image.FORMAT_RGBA8)
	# rows whose bulk earth uses the Rustvein ironstone atlases (Strata look "rust")
	var rv := PackedByteArray()
	rv.resize(wd.height)
	for y in wd.height:
		var d := float(y - wd.surface_y)
		rv[y] = 1 if d >= 0.0 and Strata.look(Strata.band_at(d)) == "rust" else 0
	tex.row_var = rv
	var sh := Shader.new()
	sh.code = SHADER
	material_terrain = ShaderMaterial.new()
	material_terrain.shader = sh
	material_terrain.set_shader_parameter("strata", ImageTexture.create_from_image(Strata.tint_image(wd)))
	material_terrain.set_shader_parameter("world_h", float(wd.height * Tiles.TILE_SIZE))
	material_terrain.set_shader_parameter("looks", ImageTexture.create_from_image(Strata.look_image(wd)))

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
	if build_ms <= 0.0:
		for cy in range(c0.y, c1.y + 1):
			for cx in range(c0.x, c1.x + 1):
				var k := Vector2i(cx, cy)
				if not _chunks.has(k):
					_build_chunk(k)
		return
	# (deep pacing) a camera jump can uncover a screenful of chunks at once: build the ones nearest the
	# view's centre first, and only for `build_ms` ms a frame (the rest follow over the next frames)
	var want: Array[Vector2i] = []
	for cy in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			if not _chunks.has(Vector2i(cx, cy)):
				want.append(Vector2i(cx, cy))
	if want.is_empty():
		return
	var mid := r.get_center() / float(span) - Vector2(0.5, 0.5)
	want.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return Vector2(a).distance_squared_to(mid) < Vector2(b).distance_squared_to(mid))
	var t0 := Time.get_ticks_usec()
	for k in want:
		_build_chunk(k)
		if (Time.get_ticks_usec() - t0) / 1000.0 >= build_ms:
			break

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

## Bit i set = the tile at c + NB[i] is `t` (`t` < 0: any solid tile; above the world counts as open).
func _key(c: Vector2i, t: int) -> int:
	var key := 0
	var w := world.width
	if c.x > 0 and c.y > 0 and c.x < w - 1 and c.y < world.height - 1:
		var tiles := world.tiles
		var bit := 1
		for row in range((c.y - 1) * w + c.x - 1, (c.y + 2) * w, w):
			for i in range(row, row + 3):
				if (tiles[i] == t) if t >= 0 else (tiles[i] != Tiles.AIR):
					key |= bit
				bit <<= 1
		return key
	for i in 9:
		if (world.get_tile(c + NB[i]) == t) if t >= 0 else _solid(c + NB[i]):
			key |= 1 << i
	return key

func _solid(c: Vector2i) -> bool:
	if c.y < 0:
		return false
	return world.is_solid(c)

## Full material for a solid cell: bulk texture (with organic borders), plus the ore/root overlay
## on top of the surrounding bulk for per-tile materials.
func _material_into(dst: Image, t: int, c: Vector2i, at: Vector2i) -> void:
	if TerrainTex.ORE_TYPES.has(t):
		var host := _host_for(c, t)
		dst.blit_rect(tex.image_for(host), tex.src_rect(host, c), at)
		_bleed(dst, c, host, at)
		_ore_into(dst, t, c, at)
	elif TerrainTex.PER_TILE.has(t):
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

## An ore tile as part of a vein: the ore's world-aligned fill cut by the metaball mask of its same-ore
## neighbours, then outline / rim light. Deep down, ore still buried in the rock is shaded a little so the
## veins a tunnel has opened (what the ants can mine) stand out from the ones behind the walls.
func _ore_into(dst: Image, t: int, c: Vector2i, at: Vector2i) -> void:
	var piece := tex.ore_piece(_key(c, t) | 16)
	var full := Rect2i(0, 0, TEX, TEX)
	_tmp_ore.blit_rect(tex.ore_fill[t], Rect2i((c.x & 3) * TEX, (c.y & 3) * TEX, TEX, TEX), Vector2i.ZERO)
	dst.blit_rect_mask(_tmp_ore, piece[0], full, at)
	dst.blend_rect(piece[1], full, at)
	if c.y - world.surface_y > 55:
		for d in BLEED_DIRS:
			if world.is_open(c + d):
				return
		dst.blend_rect(piece[2], full, at)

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
	var key := _key(c, -1)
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
