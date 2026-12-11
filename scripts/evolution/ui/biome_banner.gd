class_name BiomeBanner
extends Control
## Shows a biome's identity when the camera enters it: a big banner (name, tagline, what is plentiful)
## that then folds itself into a compact legend in the corner that stays while you are in that biome.

const IN_TIME := 0.35
const HOLD := 2.6
const MORPH := 0.5

var biome: Biome
var _t := 99.0
var banner_rect := Rect2(36, 150, 648, 300)
var legend_rect := Rect2(12, 98, 360, 112)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

## Announce a biome. quiet = true skips the big banner (e.g. re-entering a biome just seen).
func show_biome(b: Biome, quiet := false) -> void:
	biome = b
	_t = IN_TIME + HOLD + MORPH if quiet else 0.0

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
	r.position.y -= (1.0 - UiKit.ease_out_back(appear)) * 60.0
	var a := appear
	UiKit.panel(self, r, Color(0.07, 0.05, 0.04, 0.9 * a), 20, Color(biome.accent, 0.85 * a), 3, 10)
	if m < 1.0:
		_banner(r, a * (1.0 - m * 1.6))
	if m > 0.0:
		_legend(r, clampf(m * 1.6 - 0.6, 0.0, 1.0))

func _swatch(p: Vector2, s: float, a: float) -> void:
	# little terrain sample in the biome palette
	var tiles := [Tiles.SOIL, Tiles.CLAY, Tiles.ROOT, Tiles.ORE_SUGAR] if biome.id == "rootweave" else [Tiles.CLAY, Tiles.ORE_IRON, Tiles.ROCK, Tiles.ORE_AMBER]
	for i in 4:
		var c := biome.tile_color(tiles[i])
		draw_rect(Rect2(p + Vector2((i % 2) * s, (i / 2) * s), Vector2(s, s)), Color(c, a))
	draw_rect(Rect2(p, Vector2(s * 2, s * 2)), Color(biome.accent, a), false, 2)

func _banner(r: Rect2, a: float) -> void:
	if a <= 0.01:
		return
	var p := r.position
	var acc := Color(biome.accent, a)
	_swatch(p + Vector2(24, 28), 30, a)
	UiKit.text(self, p + Vector2(104, 48), "ENTERING BIOME", 22, acc, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	UiKit.text(self, p + Vector2(104, 92), biome.name, 42, Color(1, 0.96, 0.88, a), HORIZONTAL_ALIGNMENT_LEFT, -1, true, 6)
	UiKit.para(self, p + Vector2(24, 136), biome.tagline, 22, Color(0.92, 0.86, 0.76, a), r.size.x - 48, 2)
	UiKit.text(self, p + Vector2(24, 210), "PLENTIFUL HERE", 22, acc, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	var x := p.x + 24
	for id in biome.specialties():
		var w := 64.0 + UiKit.text_width(ResIcons.label(id), 24, true) + 50.0
		var cr := Rect2(x, p.y + 226, w, 54)
		UiKit.panel(self, cr, Color(0.18, 0.13, 0.1, a), 27, Color(ResIcons.color(id), 0.6 * a), 2)
		ResIcons.draw(self, id, cr.position + Vector2(28, 27), 36, a)
		UiKit.text(self, cr.position + Vector2(52, 36), ResIcons.label(id), 24, Color(1, 0.95, 0.85, a), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
		_pips(cr.position + Vector2(w - 48, 19), biome.weights[id], a, false)
		x += w + 10
	# a shine sweeping across on entry
	var sweep := clampf(_t / 0.9, 0.0, 1.0)
	if sweep < 1.0:
		var sx := r.position.x + r.size.x * sweep
		draw_colored_polygon(PackedVector2Array([Vector2(sx, r.position.y + 4), Vector2(sx + 40, r.position.y + 4), Vector2(sx + 10, r.end.y - 4), Vector2(sx - 30, r.end.y - 4)]), Color(1, 1, 1, 0.08 * a))

func _legend(r: Rect2, a: float) -> void:
	if a <= 0.01:
		return
	var p := r.position
	_swatch(p + Vector2(14, 14), 15, a)
	UiKit.text(self, p + Vector2(56, 38), biome.name, 24, Color(1, 0.95, 0.85, a), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	var x := p.x + 14
	for id in biome.specialties():
		ResIcons.draw(self, id, Vector2(x + 20, p.y + 80), 36, a)
		_pips(Vector2(x + 44, p.y + 72), biome.weights[id], a, false)
		x += 112

func _pips(p: Vector2, n: int, a: float, vertical: bool) -> void:
	for i in 3:
		var c := p + (Vector2(0, i * 9 - 0) if vertical else Vector2(i * 14, 8))
		if vertical:
			c = p + Vector2(0, 18 - i * 9)
		if i < n:
			draw_circle(c, 5, Color(1, 0.85, 0.4, a))
		else:
			draw_arc(c, 4, 0, TAU, 12, Color(1, 0.85, 0.4, 0.4 * a), 1.5, true)
