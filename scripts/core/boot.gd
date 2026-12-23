extends Control
## The first scene: the splash picture with a bar under it while the game loads, so the screen says it is
## working instead of standing still. It loads the scripts in small steps (a frame is drawn between them),
## paints the terrain textures, then hands over to scenes/main.tscn.
## It must not name any of the game's classes: one of them would pull in all the others before the first frame.

const MAIN := "res://scenes/main.tscn"
## Loaded in this order; each brings along what it needs that is not there yet.
const STEPS: Array[String] = [
	"res://scripts/core/ui_colors.gd", "res://scripts/economy/econ_draw.gd", "res://scripts/economy/economy.gd",
	"res://scripts/dig/terrain_tex.gd", "res://scripts/dig/terrain_view.gd", "res://scripts/dig/dig_strike.gd",
	"res://scripts/ants/ant_colony.gd", "res://scripts/jobs/job_system.gd", "res://scripts/jobs/job_input.gd",
	"res://scripts/fluids/fluid_sim.gd", "res://scripts/fluids/water_view.gd", "res://scripts/fluids/fluid_tools.gd",
	"res://scripts/evolution/ui/evolution_tree.gd", "res://scripts/evolution/ui/brood_sheet.gd",
	"res://scripts/slice/late_game.gd", "res://scripts/slice/deep_world.gd", "res://scripts/threats/threat_director.gd",
	"res://scripts/tutor/guide_tips.gd", "res://scripts/tutor/settings_sheet.gd", MAIN,
]
const GROUND := Color(0.06, 0.05, 0.05)
const GOLD := Color("f2c544")

var _done := 0.0
var _keep: Array = []     ## (a script nobody holds would be dropped again)
var _splash: Texture2D = preload("res://splash.png")

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _breath()
	var scene: PackedScene
	for i in STEPS.size():
		var r := load(STEPS[i])
		_keep.append(r)
		if r is PackedScene:
			scene = r
		_done = float(i + 1) / float(STEPS.size() + 1)
		await _breath()
	(load("res://scripts/dig/terrain_view.gd") as GDScript).call("warm")
	_done = 1.0
	await _breath()
	get_tree().change_scene_to_packed(scene)

func _breath() -> void:
	queue_redraw()
	await get_tree().process_frame

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), GROUND)
	# the picture stands where the engine's own splash had it: its real pixels, in the middle
	var k := get_viewport().get_screen_transform().get_scale().x
	var s := _splash.get_size() / maxf(k, 0.01)
	draw_texture_rect(_splash, Rect2((size - s) * 0.5, s), false)
	var w := minf(size.x * 0.5, 420.0)
	var bar := Rect2((size.x - w) * 0.5, minf((size.y + s.y) * 0.5 + 40.0, size.y - 120.0), w, 12.0)
	draw_rect(bar.grow(3.0), Color(1, 1, 1, 0.1))
	draw_rect(Rect2(bar.position, Vector2(w * _done, bar.size.y)), GOLD)
	var f := ThemeDB.fallback_font
	draw_string(f, Vector2(0, bar.end.y + 46.0), "Waking the colony", HORIZONTAL_ALIGNMENT_CENTER, size.x, 26, Color(1, 0.95, 0.86))
