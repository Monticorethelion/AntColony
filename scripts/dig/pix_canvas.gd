class_name PixCanvas
extends RefCounted
## Tiny CPU raster used to generate procedural textures once at startup.
## Coordinates wrap around (so generated atlases tile seamlessly) when `wrap` is true.

var w: int
var h: int
var data: PackedByteArray
var wrap := true

func _init(width: int, height: int, fill := Color(0, 0, 0, 0)) -> void:
	w = width
	h = height
	data.resize(w * h * 4)
	clear(fill)

func clear(c: Color) -> void:
	var r := int(c.r8)
	var g := int(c.g8)
	var b := int(c.b8)
	var a := int(c.a8)
	for i in w * h:
		data[i * 4] = r
		data[i * 4 + 1] = g
		data[i * 4 + 2] = b
		data[i * 4 + 3] = a

func _i(x: int, y: int) -> int:
	if wrap:
		x = posmod(x, w)
		y = posmod(y, h)
	elif x < 0 or y < 0 or x >= w or y >= h:
		return -1
	return (y * w + x) * 4

func get_px(x: int, y: int) -> Color:
	var i := _i(x, y)
	if i < 0:
		return Color(0, 0, 0, 0)
	return Color8(data[i], data[i + 1], data[i + 2], data[i + 3])

func set_px(x: int, y: int, c: Color) -> void:
	var i := _i(x, y)
	if i < 0:
		return
	data[i] = c.r8
	data[i + 1] = c.g8
	data[i + 2] = c.b8
	data[i + 3] = c.a8

## Alpha-blend colour c with opacity a over the pixel.
func blend_px(x: int, y: int, c: Color, a: float) -> void:
	var i := _i(x, y)
	if i < 0 or a <= 0.0:
		return
	a = minf(a, 1.0)
	var da := data[i + 3] / 255.0
	var oa := a + da * (1.0 - a)
	if oa <= 0.0:
		return
	data[i] = int(clampf((c.r * a + data[i] / 255.0 * da * (1.0 - a)) / oa, 0.0, 1.0) * 255.0)
	data[i + 1] = int(clampf((c.g * a + data[i + 1] / 255.0 * da * (1.0 - a)) / oa, 0.0, 1.0) * 255.0)
	data[i + 2] = int(clampf((c.b * a + data[i + 2] / 255.0 * da * (1.0 - a)) / oa, 0.0, 1.0) * 255.0)
	data[i + 3] = int(oa * 255.0)

## Multiply brightness of a pixel (keeps alpha).
func shade_px(x: int, y: int, f: float) -> void:
	var i := _i(x, y)
	if i < 0:
		return
	for k in 3:
		data[i + k] = int(clampf(data[i + k] * f, 0.0, 255.0))

func disc(cx: float, cy: float, r: float, c: Color, a := 1.0) -> void:
	for y in range(floori(cy - r - 1), ceili(cy + r + 1)):
		for x in range(floori(cx - r - 1), ceili(cx + r + 1)):
			var d := Vector2(x + 0.5 - cx, y + 0.5 - cy).length()
			var cov := clampf(r - d + 0.5, 0.0, 1.0)
			if cov > 0.0:
				blend_px(x, y, c, a * cov)

## Thick wobbly line (used for roots, cracks, threads).
func line(a: Vector2, b: Vector2, width: float, c: Color, alpha := 1.0) -> void:
	var n := int(maxf(a.distance_to(b) * 2.0, 1.0))
	for i in n + 1:
		var p := a.lerp(b, float(i) / n)
		if width <= 1.0:
			blend_px(floori(p.x), floori(p.y), c, alpha)
		else:
			disc(p.x, p.y, width * 0.5, c, alpha * 0.6)

func to_image() -> Image:
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, data)

## Fill a polygon (no wrap-around beyond the canvas rules).
func poly(pts: PackedVector2Array, c: Color, a := 1.0) -> void:
	var r := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	for y in range(floori(r.position.y), ceili(r.end.y)):
		for x in range(floori(r.position.x), ceili(r.end.x)):
			if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), pts):
				blend_px(x, y, c, a)
