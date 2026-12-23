class_name UiKit
## Small drawing helpers shared by the evolution UI (fonts, panels, text, chips).

static var _bold: Font
static var _boxes := {}

static func font(bold := false) -> Font:
	if not bold:
		return ThemeDB.fallback_font
	if _bold == null:
		var fv := FontVariation.new()
		fv.base_font = ThemeDB.fallback_font
		fv.variation_embolden = 0.9
		_bold = fv
	return _bold

## Rounded panel via a cached StyleBoxFlat.
static func panel(ci: CanvasItem, r: Rect2, fill: Color, radius := 18.0, border := Color(0, 0, 0, 0), bw := 0.0, shadow := 0.0) -> void:
	var key := "%s|%s|%d|%s|%d|%d" % [fill.to_html(), border.to_html(), int(radius), "", int(bw), int(shadow)]
	var sb: StyleBoxFlat = _boxes.get(key)
	if sb == null:
		sb = StyleBoxFlat.new()
		sb.bg_color = fill
		sb.set_corner_radius_all(int(radius))
		sb.border_color = border
		sb.set_border_width_all(int(bw))
		sb.shadow_size = int(shadow)
		sb.shadow_color = Color(0, 0, 0, 0.45)
		sb.shadow_offset = Vector2(0, shadow * 0.35)
		sb.anti_aliasing = true
		if _boxes.size() > 400:
			_boxes.clear()
		_boxes[key] = sb
	ci.draw_style_box(sb, r)

## Text with optional dark outline. pos is the baseline-left (or the left of the box for centred text).
static func text(ci: CanvasItem, pos: Vector2, s: String, size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, bold := false, outline := 0) -> void:
	var f := font(bold)
	if outline > 0:
		ci.draw_string_outline(f, pos, s, align, width, size, outline, Color(0.05, 0.03, 0.02, col.a * 0.9))
	ci.draw_string(f, pos, s, align, width, size, col)

static func text_width(s: String, size: int, bold := false) -> float:
	return font(bold).get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x

## Multi-line wrapped paragraph.
static func para(ci: CanvasItem, pos: Vector2, s: String, size: int, col: Color, width: float, max_lines := -1) -> void:
	ci.draw_multiline_string(font(false), pos, s, HORIZONTAL_ALIGNMENT_LEFT, width, size, max_lines, col)

## Resource icon for every UI sheet: the same art as the main HUD's resource bar (EconIcons), so a
## resource looks the same on the top bar, the goal, the shop and the Evolution tree. `size` is the box
## the old ResIcons art filled. (EconIcons resets the draw transform: UI callers draw untransformed.)
static func res_icon(ci: CanvasItem, res: String, c: Vector2, size: float, alpha := 1.0) -> void:
	EconIcons.draw(ci, res, c, size * 0.92, 0.0, alpha)

## Resource chip: icon + amount. Red tint when short. Returns width used.
static func cost_chip(ci: CanvasItem, pos: Vector2, res: String, amount: int, have: int, h := 44.0, alpha := 1.0) -> float:
	var ok := have >= amount
	var label := "%d/%d" % [mini(have, 999), amount]
	var w := 52.0 + text_width(label, 24, true)
	var fill := Color(0.16, 0.12, 0.09, 0.95 * alpha) if ok else Color(0.35, 0.09, 0.07, 0.95 * alpha)
	var bord := Color(EconIcons.color(res), 0.6 * alpha) if ok else Color(1.0, 0.4, 0.3, 0.9 * alpha)
	panel(ci, Rect2(pos, Vector2(w, h)), fill, h * 0.5, bord, 2)
	UiKit.res_icon(ci, res, pos + Vector2(h * 0.5, h * 0.5), h * 0.62, alpha)
	text(ci, pos + Vector2(h - 2, h * 0.5 + 9), label, 24, Color(UiColors.TEXT, alpha) if ok else Color(1, 0.7, 0.62, alpha), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	return w

static func lock_icon(ci: CanvasItem, c: Vector2, s: float, col: Color) -> void:
	ci.draw_arc(c + Vector2(0, -s * 0.15), s * 0.32, PI, TAU, 12, col, s * 0.12, true)
	panel(ci, Rect2(c + Vector2(-s * 0.45, -s * 0.15), Vector2(s * 0.9, s * 0.7)), col, s * 0.12)
	ci.draw_circle(c + Vector2(0, s * 0.17), s * 0.1, Color(0, 0, 0, 0.6))

static func ease_out_back(t: float) -> float:
	var c1 := 1.70158
	var c3 := c1 + 1.0
	return 1.0 + c3 * pow(t - 1.0, 3) + c1 * pow(t - 1.0, 2)
