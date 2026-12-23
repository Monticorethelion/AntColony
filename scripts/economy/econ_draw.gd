class_name EconDraw
## Small drawing helpers shared by the economy UI: fonts, outlined text, rounded panels.

static var _bold: Font
static var _box: StyleBoxFlat

static func font() -> Font:
	return ThemeDB.fallback_font

## Fallback font with faux-bold, for titles and counters.
static func bold() -> Font:
	if _bold == null:
		var fv := FontVariation.new()
		fv.base_font = ThemeDB.fallback_font
		fv.variation_embolden = 0.9
		_bold = fv
	return _bold

static func text_width(s: String, size: int, f: Font = null) -> float:
	if f == null:
		f = bold()
	return f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, GameSettings.fs(size)).x

## The largest size, from `size` down to where it is drawn at `lo`, at which the text is no wider than w.
static func fit(s: String, size: int, w: float, lo := least(), f: Font = null) -> int:
	while GameSettings.fs(size - 1) >= lo and text_width(s, size, f) > w:
		size -= 1
	return size

## The smallest print there may be: 12 sp on a phone. With the largest text size the whole interface is
## drawn bigger, so fewer units are the same print.
static func least() -> int:
	return ceili(UiType.SMALL / GameSettings.zoom())

const SEP := "  ·  "

## A line of several things ("a  ·  b, and c") that has to end before `w`: drops the last ones when even
## the smallest print is too long.
static func fit_list(s: String, size: int, w: float, f: Font = null) -> String:
	while text_width(s, fit(s, size, w, least(), f), f) > w:
		var cut := maxi(s.rfind(SEP), s.rfind(", "))
		if cut < 0:
			break
		s = s.left(cut)
	return s

## Draw text whose left edge is at pos.x and whose visual middle is at pos.y.
static func text(ci: CanvasItem, pos: Vector2, s: String, size: int, col: Color, outline := 0,
		ocol := Color(0, 0, 0, 0.85), f: Font = null) -> void:
	if f == null:
		f = bold()
	size = GameSettings.fs(size)
	var base := Vector2(pos.x, pos.y + (f.get_ascent(size) - f.get_descent(size)) * 0.5)
	if outline > 0:
		ci.draw_string_outline(f, base, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, outline, ocol)
	ci.draw_string(f, base, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

## Draw text from its baseline, cut off at `width` if one is given.
static func line(ci: CanvasItem, pos: Vector2, s: String, size: int, col: Color, width := -1.0, f: Font = null,
		align := HORIZONTAL_ALIGNMENT_LEFT, outline := 0, ocol := UiColors.EDGE) -> void:
	if f == null:
		f = bold()
	size = GameSettings.fs(size)
	if outline > 0:
		ci.draw_string_outline(f, pos, s, align, width, size, outline, ocol)
	ci.draw_string(f, pos, s, align, width, size, col)

## Text centred on a point.
static func text_c(ci: CanvasItem, center: Vector2, s: String, size: int, col: Color, outline := 0,
		ocol := Color(0, 0, 0, 0.85), f: Font = null) -> void:
	var w := text_width(s, size, f if f != null else bold())
	text(ci, Vector2(center.x - w * 0.5, center.y), s, size, col, outline, ocol, f)

## Rounded rectangle with optional border and soft drop shadow.
static func panel(ci: CanvasItem, r: Rect2, col: Color, radius := 12.0, border := Color(0, 0, 0, 0),
		bw := 0, shadow := 0) -> void:
	if _box == null:
		_box = StyleBoxFlat.new()
		_box.anti_aliasing = true
	_box.bg_color = col
	_box.set_corner_radius_all(int(radius))
	_box.border_color = border
	_box.set_border_width_all(bw)
	_box.shadow_size = shadow
	_box.shadow_color = Color(0, 0, 0, 0.45)
	_box.shadow_offset = Vector2(0, shadow * 0.4)
	_box.draw(ci.get_canvas_item(), r)

## The close button in a sheet's top right corner, the same on every sheet.
static func close_x(ci: CanvasItem, r: Rect2, k := 1.0, down := false) -> void:
	panel(ci, r, Color(UiColors.RAISED if down else UiColors.BUTTON, k), 20, Color(UiColors.TRIM, 0.9 * k), 3)
	var c := r.get_center()
	var a := r.size.x * 0.27
	ci.draw_line(c + Vector2(-a, -a), c + Vector2(a, a), Color(UiColors.TEXT, k), 6.0, true)
	ci.draw_line(c + Vector2(a, -a), c + Vector2(-a, a), Color(UiColors.TEXT, k), 6.0, true)

## Small padlock glyph centred at c; `h` is the total height. open_t (0..1) lifts the shackle.
static func lock(ci, c: Vector2, h: float, body: Color, open_t := 0.0, outline := true) -> void:
	var b: ShapeBatch = ci if ci is ShapeBatch else ShapeBatch.new(ci)
	var bw := h * 0.72
	var bh := h * 0.55
	var body_r := Rect2(c.x - bw * 0.5, c.y + h * 0.5 - bh, bw, bh)
	var sh_c := Vector2(c.x, body_r.position.y - open_t * h * 0.35)
	var sr := bw * 0.32
	var sw := maxf(h * 0.13, 1.0)
	if outline:
		b.draw_arc(sh_c, sr, PI, TAU, 10, Color(0, 0, 0, body.a * 0.8), sw + 2.0)
		b.draw_rect(body_r.grow(1.0), Color(0, 0, 0, body.a * 0.8))
	b.draw_arc(sh_c, sr, PI, TAU, 10, body.lightened(0.25), sw)
	b.draw_line(sh_c + Vector2(-sr, 0), sh_c + Vector2(-sr, h * 0.12 + open_t * h * 0.35), body.lightened(0.25), sw)
	if open_t < 0.05:
		b.draw_line(sh_c + Vector2(sr, 0), sh_c + Vector2(sr, h * 0.12), body.lightened(0.25), sw)
	b.draw_rect(body_r, body)
	b.draw_rect(Rect2(body_r.position, Vector2(bw, bh * 0.3)), body.lightened(0.2))
	b.draw_circle(body_r.get_center() + Vector2(0, bh * 0.08), maxf(bh * 0.14, 0.6), Color(0, 0, 0, body.a * 0.7))
	if b != ci:
		b.flush()

static func roman(n: int) -> String:
	if n <= 0:
		return ""
	var out := ""
	for p: Array in [[10, "X"], [9, "IX"], [5, "V"], [4, "IV"], [1, "I"]]:
		while n >= int(p[0]):
			out += str(p[1])
			n -= int(p[0])
	return out
