class_name EvoHud
extends Control
## In-world HUD for the evolution piece: resource strip, brood progress pill, toast, Evolve / Brood buttons.

var brood: BroodChamber
var evolve_button: TouchButton
var brood_button: TouchButton
var res_bar: ResBar
var _toast := ""
var _toast_t := 99.0
var _toast_col := Color.WHITE
var _t := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	res_bar = ResBar.new()
	res_bar.ids = ["amber", "sugar", "fungus", "fiber", "iron", "clay"]
	res_bar.size = Vector2(720, 88)
	add_child(res_bar)
	evolve_button = TouchButton.new()
	evolve_button.text = "Evolve"
	evolve_button.icon = "evolve"
	evolve_button.fill = Color("4a2a14")
	evolve_button.position = Vector2(20, 1164)
	evolve_button.size = Vector2(334, 100)
	add_child(evolve_button)
	brood_button = TouchButton.new()
	brood_button.text = "Brood"
	brood_button.icon = "brood"
	brood_button.fill = Color("3a2c1c")
	brood_button.accent = Color("f0dcb0")
	brood_button.position = Vector2(366, 1164)
	brood_button.size = Vector2(334, 100)
	add_child(brood_button)
	_toast_view = ToastView.new()
	_toast_view.hud = self
	_toast_view.z_index = 20
	_toast_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_toast_view)

var _toast_view: ToastView

func toast(msg: String, col := Color(1, 0.9, 0.6)) -> void:
	_toast = msg
	_toast_t = 0.0
	_toast_col = col

## Toasts draw on a high z layer so they stay readable above open sheets and panels.
class ToastView extends Control:
	var hud: EvoHud

	func _draw() -> void:
		hud._draw_toast(self)

func _process(dt: float) -> void:
	_t += dt
	_toast_t += dt
	var any := false
	for id in Castes.ORDER + Castes.TRAITS.keys():
		if Castes.ui_state(id) == "ready":
			any = true
	evolve_button.badge = "!" if any else ""
	queue_redraw()
	_toast_view.queue_redraw()

func _draw() -> void:
	# bottom bar backing
	UiKit.panel(self, Rect2(0, 1146, 720, 140), Color(0.07, 0.05, 0.04, 0.82), 0)
	draw_line(Vector2(0, 1146), Vector2(720, 1146), Color(0.85, 0.6, 0.3, 0.4), 2)
	if brood != null:
		var it := brood.tracked()
		if not it.is_empty():
			var d := Castes.info(it["caste"])
			var acc: Color = d["accent"]
			var r := Rect2(20, 1064, 680, 70)
			UiKit.panel(self, r, Color(0.1, 0.07, 0.05, 0.92), 35, acc, 3)
			AntArt.draw_badge(self, r.position + Vector2(36, 35), it["caste"], 20)
			var stage: String = "Egg being laid" if it["lay"] < 1.0 else BroodChamber.STAGES[BroodChamber.stage_of(it["t"])][0]
			if it["t"] >= BroodChamber.HATCH_AT:
				stage = "Hatching!"
			UiKit.text(self, r.position + Vector2(68, 32), "Raising %s" % d["name"], 24, Color(1, 0.95, 0.85), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
			UiKit.text(self, r.position + Vector2(68, 58), stage, 22, acc, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
			var bar := Rect2(r.position.x + 300, r.position.y + 25, 350, 20)
			UiKit.panel(self, bar, Color(0, 0, 0, 0.6), 10)
			var p: float = it["t"] if it["lay"] >= 1.0 else 0.0
			UiKit.panel(self, Rect2(bar.position, Vector2(maxf(20.0, bar.size.x * p), bar.size.y)), acc, 10)
			for k in [0.22, 0.55]:
				draw_line(Vector2(bar.position.x + bar.size.x * k, bar.position.y - 3), Vector2(bar.position.x + bar.size.x * k, bar.end.y + 3), Color(1, 1, 1, 0.6), 2)

func _draw_toast(ci: CanvasItem) -> void:
	if _toast_t < 3.0:
		var a := clampf(_toast_t * 5.0, 0.0, 1.0) * clampf((3.0 - _toast_t) * 2.0, 0.0, 1.0)
		var y := 236.0 - (1.0 - UiKit.ease_out_back(clampf(_toast_t * 3.0, 0.0, 1.0))) * 30.0
		var w := UiKit.text_width(_toast, 28, true) + 60
		UiKit.panel(ci, Rect2(360 - w * 0.5, y, w, 64), Color(0.08, 0.06, 0.04, 0.92 * a), 32, Color(_toast_col, a), 3, 8)
		UiKit.text(ci, Vector2(360 - w * 0.5, y + 42), _toast, 28, Color(_toast_col, a), HORIZONTAL_ALIGNMENT_CENTER, w, true)
