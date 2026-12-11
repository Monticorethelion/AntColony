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

const SHADER := """
shader_type canvas_item;
uniform sampler2D strata : filter_linear, repeat_disable;
uniform float world_h = 2640.0;
varying float wy;
void vertex() { wy = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).y; }
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	vec3 t = texture(strata, vec2(0.5, clamp(wy / world_h, 0.0, 1.0))).rgb * 2.0;
	float lum = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	float keep = smoothstep(0.6, 0.95, lum) * 0.75; // bright crystals resist the strata tint
	c.rgb = mix(c.rgb * t, c.rgb * mix(t, vec3(1.0), 0.6), keep);
	COLOR = c * COLOR;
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
	_chunks[k] = {"img": img, "itex": itex}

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
