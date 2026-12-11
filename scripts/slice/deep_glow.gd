class_name SliceDeepGlow
extends Node2D
## The deep biomes' own light, drawn additively over the terrain (and its fog) and under the ants, so the
## screen at depth glows instead of sinking into darkness, while dark ant bodies stay readable as
## silhouettes against it:
##   Amberdeep Hollows   exposed amber faces glow warm honey, resin crystals sparkle on cave walls
##   Sporelight Grottoes bioluminescent fungus caps (teal, mint, violet) on walls and fungus beds
##   Cinder Mantle       lava light: magma cracks in the cave walls and glowing lava pools
## Glow lanterns (SliceLateGame) add their own pools of light along the colony's tunnels.
## Chunk-cached per 16 rows: a chunk re-records only when a tile near it changes. Undiscovered ground
## glows dimly (a promise of what lies ahead). Drifting motes (spores / embers / amber dust) are drawn
## per frame on screen only.

const ROWS := 16
const N4: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
## [first row, last row, look] - the main world's deep biomes (SliceWorld gates + 2 .. next gate - 1).
static var ZONES: Array = []

var world: WorldData
var late: SliceLateGame
var _chunks: Array[GlowChunk] = []
var _soft: Texture2D
var _motes: Node2D
var _lamps: Node2D
var _t := 0.0
var _vis_t := 0.0
var lit_boost := {}   ## look -> extra glow (lanterns lit there): 0..1

func setup(wd: WorldData, late_game: SliceLateGame) -> void:
	world = wd
	late = late_game
	ZONES = [[SliceWorld.GATES[2][0] + 2, SliceWorld.GATES[3][0] - 1, "amber"],
		[SliceWorld.GATES[3][0] + 2, SliceWorld.GATES[4][0] - 1, "spore"],
		[SliceWorld.GATES[4][0] + 2, wd.height - 1, "lava"]]
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = m
	_soft = _radial(64)
	for y0 in range(0, wd.height, ROWS):
		var ch := GlowChunk.new()
		ch.glow = self
		ch.y0 = y0
		ch.y1 = mini(y0 + ROWS, wd.height)
		ch.use_parent_material = true
		ch.visible = false
		_chunks.append(ch)
		add_child(ch)
	_lamps = Node2D.new()
	_lamps.use_parent_material = true
	_lamps.draw.connect(_draw_lamps)
	add_child(_lamps)
	_motes = Node2D.new()
	_motes.use_parent_material = true
	_motes.draw.connect(_draw_motes)
	add_child(_motes)
	wd.tile_changed.connect(_on_tile_changed)

static func _radial(n: int) -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.35, Color(1, 1, 1, 0.45))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = n
	gt.height = n
	return gt

## The deep look at a row ("amber" / "spore" / "lava" / "").
static func look_of(row: int) -> String:
	for z: Array in ZONES:
		if row >= int(z[0]) and row <= int(z[1]):
			return str(z[2])
	return ""

func _on_tile_changed(c: Vector2i) -> void:
	# discovery spreads a few cells around a dig: refresh the chunks it can touch
	var seen := {}
	for dy in [-6, 0, 6]:
		var i: int = (c.y + int(dy)) / ROWS
		if i >= 0 and i < _chunks.size() and not seen.has(i):
			seen[i] = true
			_chunks[i].queue_redraw()

## Redraw everything (e.g. lanterns lit a whole layer).
func refresh() -> void:
	for ch in _chunks:
		ch.queue_redraw()

func _view() -> Rect2:
	var xf := get_canvas_transform().affine_inverse()
	var vr := get_viewport_rect()
	return Rect2(xf * vr.position, Vector2.ZERO).expand(xf * vr.end)

func _process(delta: float) -> void:
	_t += delta
	_vis_t -= delta
	var v := _view()
	if _vis_t <= 0.0:
		_vis_t = 0.2
		var ts := float(Tiles.TILE_SIZE)
		for ch in _chunks:
			var on := ch.y1 * ts >= v.position.y - 80.0 and ch.y0 * ts <= v.end.y + 80.0
			if on and not ch.visible:
				ch.queue_redraw()
			ch.visible = on
	# a slow breathing of the light, per look
	for ch in _chunks:
		if ch.visible:
			var lk := look_of(ch.y0 + ROWS / 2)
			var sp := 1.6 if lk == "lava" else (0.7 if lk == "amber" else 1.1)
			ch.modulate = Color(1, 1, 1, 0.86 + 0.14 * sin(_t * sp + ch.y0 * 0.37))
	_lamps.queue_redraw()
	_motes.queue_redraw()

# ------------------------------------------------------------------ lanterns + motes (per frame)

func _draw_lamps() -> void:
	if late == null or late.lamps.is_empty():
		return
	var v := _view().grow(60.0)
	for l: Dictionary in late.lamps:
		var p: Vector2 = l.p
		if not v.has_point(p):
			continue
		var age: float = late.clock - float(l.t)
		if age < 0.0:
			continue
		var on := clampf(age / 0.5, 0.0, 1.0)
		var flash := exp(-age * 3.0) * 1.2
		var fl := 0.9 + 0.1 * sin(_t * 7.0 + p.x * 0.7) * sin(_t * 3.1 + p.y)
		var col: Color = l.col
		var r := 58.0 * fl * (1.0 + flash * 0.6)
		_lamps.draw_texture_rect(_soft, Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), false, Color(col, 0.55 * on + 0.4 * flash))
		_lamps.draw_texture_rect(_soft, Rect2(p - Vector2(22, 22), Vector2(44, 44)), false, Color(col, 0.35 * on))
		_lamps.draw_texture_rect(_soft, Rect2(p - Vector2(9, 9), Vector2(18, 18)), false, Color(1, 1, 0.9, 0.7 * on))

func _draw_motes() -> void:
	var v := _view()
	var row := int(v.get_center().y / Tiles.TILE_SIZE)
	var lk := look_of(row)
	if lk == "":
		return
	var n := 46
	for i in n:
		var h1 := fposmod(sin(i * 12.9898) * 43758.5453, 1.0)
		var h2 := fposmod(sin(i * 78.233) * 12345.678, 1.0)
		var h3 := fposmod(sin(i * 37.719) * 9631.17, 1.0)
		var x := v.position.x + h1 * v.size.x
		var y := 0.0
		var col := Color.WHITE
		var r := 1.6
		match lk:
			"spore":   # spores drift down and sway
				y = v.position.y + fposmod(h2 * v.size.y + _t * (8.0 + 10.0 * h3), v.size.y)
				x += sin(_t * (0.6 + h3) + i) * 10.0
				col = Color(0.4, 1.0, 0.85, 0.55) if h3 < 0.7 else Color(0.75, 0.55, 1.0, 0.55)
				r = 1.4 + h3 * 1.4
			"lava":    # embers rise and flicker out
				var k := fposmod(h2 + _t * (0.05 + 0.06 * h3), 1.0)
				y = v.end.y - k * v.size.y
				x += sin(_t * 2.0 + i) * 6.0
				col = Color(1.0, 0.5 + 0.3 * h3, 0.15, 0.7 * (1.0 - k))
				r = 1.2 + h3 * 1.3
			_:         # amber dust hangs and glitters
				y = v.position.y + fposmod(h2 * v.size.y + _t * 3.0 * (h3 - 0.5), v.size.y)
				x += sin(_t * 0.4 + i) * 6.0
				col = Color(1.0, 0.72, 0.3, 0.35 + 0.35 * sin(_t * 3.0 + i * 1.7))
				r = 1.1 + h3
		var cell := WorldData.pos_to_cell(Vector2(x, y))
		if not world.is_open(cell):
			continue   # motes only hang in open air (tunnels and caves)
		_motes.draw_circle(Vector2(x, y), r * 2.4, Color(col, col.a * 0.25))
		_motes.draw_circle(Vector2(x, y), r, col)

# ------------------------------------------------------------------ cached chunk glow

class GlowChunk extends Node2D:
	var glow: SliceDeepGlow
	var y0 := 0
	var y1 := 0

	func _h(x: int, y: int, k: int) -> float:
		var v := (x * 73856093) ^ (y * 19349663) ^ (k * 83492791)
		v = (v ^ (v >> 13)) * 1274126177
		return float(absi(v ^ (v >> 16)) % 10007) / 10007.0

	func _exposed(w: WorldData, c: Vector2i) -> Vector2i:
		for d: Vector2i in SliceDeepGlow.N4:
			if w.is_open(c + d) and (c + d).y >= w.surface_y:
				return d
		return Vector2i.ZERO

	func _draw() -> void:
		var w := glow.world
		if w == null:
			return
		var ts := float(Tiles.TILE_SIZE)
		var tex := glow._soft
		for y in range(y0, y1):
			var lk := SliceDeepGlow.look_of(y)
			if lk == "":
				continue
			var boost := 1.0 + float(glow.lit_boost.get(lk, 0.0))
			for x in range(1, w.width - 1):
				var c := Vector2i(x, y)
				var t := w.get_tile(c)
				if t == Tiles.AIR:
					continue
				var d := _exposed(w, c)
				if d == Vector2i.ZERO:
					continue
				var seen := 1.0 if w.has_flag(c, WorldData.FLAG_DISCOVERED) else 0.35
				var face := WorldData.cell_to_pos(c) + Vector2(d) * ts * 0.5   # the wall surface facing the air
				var h := _h(x, y, 3)
				match lk:
					"amber":
						if t == Tiles.ORE_AMBER:
							_spot(tex, face, 30.0, Color(1.0, 0.58, 0.14, 0.42 * seen * boost))
							_spot(tex, face, 9.0, Color(1.0, 0.85, 0.45, 0.6 * seen))
						elif h < 0.16:
							# a resin bead weeping from the wall
							_spot(tex, face, 14.0 + h * 40.0, Color(1.0, 0.62, 0.2, 0.22 * seen * boost))
							draw_circle(face + Vector2(d) * -1.5, 1.6, Color(1.0, 0.78, 0.35, 0.8 * seen))
					"spore":
						if t == Tiles.FUNGUS:
							_spot(tex, face, 24.0, Color(0.45, 1.0, 0.5, 0.34 * seen * boost))
						elif h < 0.26:
							var hue := _h(x, y, 7)
							var col := Color(0.3, 1.0, 0.82) if hue < 0.6 else (Color(0.5, 0.9, 1.0) if hue < 0.85 else Color(0.72, 0.5, 1.0))
							_spot(tex, face, 18.0 + h * 30.0, Color(col, 0.3 * seen * boost))
							_cap(face, d, col, seen, h)
					"lava":
						if h < 0.12 or t == Tiles.ORE_AMBER:
							_spot(tex, face, 26.0 + h * 90.0, Color(1.0, 0.32, 0.06, 0.4 * seen * boost))
							_spot(tex, face, 8.0, Color(1.0, 0.7, 0.3, 0.55 * seen))
						elif t == Tiles.ORE_IRON and h < 0.4:
							_spot(tex, face, 14.0, Color(1.0, 0.4, 0.15, 0.22 * seen))

	func _spot(tex: Texture2D, p: Vector2, r: float, col: Color) -> void:
		draw_texture_rect(tex, Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), false, col)

	## A small glowing fungus cap growing out of the wall face, its stalk from the rock.
	func _cap(face: Vector2, d: Vector2i, col: Color, seen: float, h: float) -> void:
		var out := Vector2(d)
		var up := Vector2(0, -1) if d.y == 0 else out
		var base := face - out * 1.0
		var top := base + out * 2.5 + up * (3.0 + h * 6.0) * (0.0 if d.y != 0 else 1.0)
		draw_line(base, top, Color(col * 0.5, 0.7 * seen), 1.2)
		var r := 2.2 + h * 4.0
		draw_set_transform(top, 0.0, Vector2(1.0, 0.55))
		draw_circle(Vector2.ZERO, r, Color(col, 0.85 * seen))
		draw_circle(Vector2(0, -r * 0.3), r * 0.5, Color(1, 1, 1, 0.5 * seen))
		draw_set_transform(Vector2.ZERO)
