class_name BiomeBanner
extends Control
## Shows a biome's identity when the camera enters it: a slim banner under the resource strip (name +
## what is plentiful here) that folds itself into a compact legend in the corner after a moment, and
## stays while you are in that biome. Kept short and thin so the world stays visible behind it.

const IN_TIME := 0.3
const HOLD := 1.5
const MORPH := 0.4

var biome: Biome
var _t := 99.0
var banner_rect := Rect2(16, 98, 688, 128)
var legend_rect := Rect2(12, 98, 330, 96)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

## Announce a biome. quiet = true skips the big banner (e.g. re-entering a biome just seen).
func show_biome(b: Biome, quiet := false) -> void:
	biome = b
	_t = IN_TIME + HOLD + MORPH if quiet else 0.0

## The full banner (not the folded legend) is up: a big moment that other messages wait for.
func is_big() -> bool:
	return biome != null and is_visible_in_tree() and _t < IN_TIME + HOLD + MORPH * 0.5

func _process(dt: float) -> void:
	_t += dt
	queue_redraw()

func _draw() -> void:
	if biome == null:
		return
	var m := clampf((_t - IN_TIME - HOLD) / MORPH, 0.0, 1.0)
	m = m * m * (3.0 - 2.0 * m)
	var appear := clampf(_t / IN_TIME, 0.0, 1.0)
	var r := Rect2(banner_rect.position.lerp(legend_rect.position, m), banner_rect.size.lerp(legend_rect.size, m))
	r.position.y -= (1.0 - UiKit.ease_out_back(appear)) * 40.0
	var a := appear
	UiKit.panel(self, r, Color(UiColors.SHEET, 0.88 * a), UiShape.CARD, Color(biome.accent, 0.85 * a), 3, 8)
	if m < 1.0:
		_banner(r, a * (1.0 - m * 1.8))
	if m > 0.0:
		_legend(r, clampf(m * 1.8 - 0.8, 0.0, 1.0))

func _swatch(p: Vector2, s: float, a: float) -> void:
	# little terrain sample in the biome palette
	for i in 4:
		var c := biome.tile_color(biome.swatch[i])
		draw_rect(Rect2(p + Vector2((i % 2) * s, (i / 2) * s), Vector2(s, s)), Color(c, a))
	draw_rect(Rect2(p, Vector2(s * 2, s * 2)), Color(biome.accent, a), false, 2)

func _banner(r: Rect2, a: float) -> void:
	if a <= 0.01:
		return
	var p := r.position
	var acc := Color(biome.accent, a)
	_swatch(p + Vector2(18, 18), 22, a)
	UiKit.text(self, p + Vector2(76, 34), "ENTERING BIOME", UiType.BODY, acc, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	UiKit.text(self, p + Vector2(76, 66), biome.name, UiType.HEAD, Color(UiColors.TEXT, a), HORIZONTAL_ALIGNMENT_LEFT, -1, true, 5)
	# chips: shrink until they fit the banner width
	var ids := biome.specialties()
	var fs := UiType.LEAD
	var total := INF
	while fs > 22 and total > r.size.x - 36:
		total = 0.0
		for id in ids:
			total += _chip_w(id, fs) + 10
		if total > r.size.x - 36:
			fs -= 1
	var x := p.x + 18
	for id in ids:
		var w := _chip_w(id, fs)
		if x + w > r.end.x - 12:
			break
		var cr := Rect2(x, p.y + 80, w, 40)
		UiKit.panel(self, cr, Color(UiColors.RAISED, a), UiShape.CARD, Color(EconIcons.color(id), 0.6 * a), 2)
		UiKit.res_icon(self, id, cr.position + Vector2(22, 20), 28, a)
		UiKit.text(self, cr.position + Vector2(42, 28), ResIcons.label(id), fs, Color(UiColors.TEXT, a), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
		if biome.index > 0 and int(biome.weights[id]) >= 3:
			# deep-biome specialty: every tile of it dug here yields double (BiomeYield)
			UiKit.text(self, cr.position + Vector2(w - 54, 29), "x2", fs, Color(UiColors.HONEY, a), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
		else:
			_pips(cr.position + Vector2(w - 50, 12), biome.weights[id], a)
		x += w + 10
	var sweep := clampf(_t / 0.8, 0.0, 1.0)
	if sweep < 1.0:
		var sx := r.position.x + r.size.x * sweep
		draw_colored_polygon(PackedVector2Array([Vector2(sx, r.position.y + 4), Vector2(sx + 40, r.position.y + 4), Vector2(sx + 10, r.end.y - 4), Vector2(sx - 30, r.end.y - 4)]), Color(1, 1, 1, 0.08 * a))

func _chip_w(id: String, fs: int) -> float:
	return 42.0 + UiKit.text_width(ResIcons.label(id), fs, true) + 62.0

func _legend(r: Rect2, a: float) -> void:
	if a <= 0.01:
		return
	var p := r.position
	_swatch(p + Vector2(12, 12), 13, a)
	UiKit.text(self, p + Vector2(48, 34), biome.name, UiType.LEAD, Color(UiColors.TEXT, a), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 56, true)
	var x := p.x + 14
	for id in biome.specialties():
		UiKit.res_icon(self, id, Vector2(x + 16, p.y + 68), 32, a)
		_pips(Vector2(x + 38, p.y + 60), biome.weights[id], a)
		x += 104

func _pips(p: Vector2, n: int, a: float) -> void:
	for i in 3:
		var c := p + Vector2(i * 14, 8)
		if i < n:
			draw_circle(c, 5, Color(UiColors.HONEY, a))
		else:
			draw_arc(c, 4, 0, TAU, 12, Color(UiColors.HONEY, 0.4 * a), 1.5, true)
