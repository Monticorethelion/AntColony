class_name EvoHud
extends Control
## In-world HUD for the evolution piece: resource strip, brood progress pill / goal pill, toast,
## Evolve / Brood / Crews buttons.

var brood: BroodChamber
var evolve_button: TouchButton
var brood_button: TouchButton
var crews_button: TouchButton       ## only shown when `with_crews` is set before _ready
var with_crews := false
var res_bar: ResBar
## Goal pill: the caste / trait the colony is saving up for, with its cost chips (have / need). It
## lights up and pulses READY the moment the hauled resources cover it.
var goal := ""
var goal_hidden := false          ## the scene hides the pill during close-ups
var _goal_ready_t := -1.0
var _toast_dur := 3.0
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
	evolve_button.fill = UiColors.BUTTON
	evolve_button.position = Vector2(20, 1164)
	evolve_button.size = Vector2(334, 100)
	if with_crews:
		evolve_button.size = Vector2(222, 100)
	add_child(evolve_button)
	brood_button = TouchButton.new()
	brood_button.text = "Brood"
	brood_button.icon = "brood"
	brood_button.fill = UiColors.BUTTON
	brood_button.accent = UiColors.CREAM
	brood_button.position = Vector2(366, 1164)
	brood_button.size = Vector2(334, 100)
	add_child(brood_button)
	if with_crews:
		brood_button.position = Vector2(249, 1164)
		brood_button.size = Vector2(222, 100)
		crews_button = TouchButton.new()
		crews_button.text = "Crews"
		crews_button.icon = "crew"
		crews_button.fill = UiColors.BUTTON
		crews_button.accent = UiColors.CREWS
		crews_button.position = Vector2(478, 1164)
		crews_button.size = Vector2(222, 100)
		add_child(crews_button)
	_toast_view = ToastView.new()
	_toast_view.hud = self
	_toast_view.z_index = 20
	_toast_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_toast_view)

var _toast_view: ToastView

func toast(msg: String, col := UiColors.SHINE, dur := 3.0) -> void:
	_toast = msg
	_toast_t = 0.0
	_toast_col = col
	_toast_dur = dur

## Screen rect of the goal pill (for flashes / taps).
func goal_rect() -> Rect2:
	var raising := brood != null and not brood.tracked().is_empty()
	return Rect2(20, 992 if raising else 1072, 680, 66)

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
	if goal != "" and Castes.ui_state(goal) == "ready":
		if _goal_ready_t < 0.0:
			_goal_ready_t = 0.0
		_goal_ready_t += dt
	else:
		_goal_ready_t = -1.0
	queue_redraw()
	_toast_view.queue_redraw()

func _draw() -> void:
	# bottom bar backing
	UiKit.panel(self, Rect2(0, 1146, 720, 140), Color(UiColors.SHEET, 0.82), 0)
	draw_line(Vector2(0, 1146), Vector2(720, 1146), Color(UiColors.TRIM, 0.4), 2)
	if goal != "" and not goal_hidden and not Castes.is_unlocked(goal):
		_draw_goal()
	if brood != null:
		var it := brood.tracked()
		if not it.is_empty():
			var d := Castes.info(it["caste"])
			var acc: Color = d["accent"]
			var r := Rect2(20, 1064, 680, 70)
			UiKit.panel(self, r, Color(UiColors.SHEET, 0.92), UiShape.PILL, acc, 3)
			AntArt.draw_badge(self, r.position + Vector2(36, 35), it["caste"], 20)
			var stage: String = "Egg being laid" if it["lay"] < 1.0 else BroodChamber.STAGES[BroodChamber.stage_of(it["t"])][0]
			if it["t"] >= BroodChamber.HATCH_AT:
				stage = BroodChamber.stage_name(it)
			UiKit.text(self, r.position + Vector2(68, 32), "Raising %s" % d["name"], UiType.LEAD, UiColors.TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
			UiKit.text(self, r.position + Vector2(68, 58), stage, UiType.BODY, acc, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
			var bar := Rect2(r.position.x + 300, r.position.y + 25, 350, 20)
			UiKit.panel(self, bar, Color(0, 0, 0, 0.6), UiShape.CHIP)
			var p: float = it["t"] if it["lay"] >= 1.0 else 0.0
			UiKit.panel(self, Rect2(bar.position, Vector2(maxf(20.0, bar.size.x * p), bar.size.y)), acc, UiShape.CHIP)
			for k in [0.22, 0.55]:
				draw_line(Vector2(bar.position.x + bar.size.x * k, bar.position.y - 3), Vector2(bar.position.x + bar.size.x * k, bar.end.y + 3), Color(1, 1, 1, 0.6), 2)

func _draw_toast(ci: CanvasItem) -> void:
	if _toast_t < _toast_dur:
		var a := clampf(_toast_t * 5.0, 0.0, 1.0) * clampf((_toast_dur - _toast_t) * 3.0, 0.0, 1.0)
		var y := 236.0 - (1.0 - UiKit.ease_out_back(clampf(_toast_t * 3.0, 0.0, 1.0))) * 30.0
		# shrink the type until the line fits the screen (never clipped at the edges)
		var fs := UiType.LABEL
		while fs > 20 and UiKit.text_width(_toast, fs, true) + 60 > 696.0:
			fs -= 1
		var w := minf(UiKit.text_width(_toast, fs, true) + 60, 700.0)
		UiKit.panel(ci, Rect2(360 - w * 0.5, y, w, 64), Color(UiColors.SHEET, 0.92 * a), UiShape.PILL, Color(_toast_col, a), 3, 8)
		UiKit.text(ci, Vector2(360 - w * 0.5, y + 32 + fs * 0.36), _toast, fs, Color(_toast_col, a), HORIZONTAL_ALIGNMENT_CENTER, w, true)

## "Saving for: Shield Head  [iron 4/8] [clay 6/4]" - turns gold and pulses READY when affordable.
func _draw_goal() -> void:
	var r := goal_rect()
	var acc: Color = Castes.info(Castes.caste_of(goal))["accent"]
	var ready := _goal_ready_t >= 0.0
	var pulse := 0.5 + 0.5 * GameSettings.wave(_t * 6.0) if ready else 0.0
	var pop := 1.0 - clampf(_goal_ready_t / 0.35, 0.0, 1.0) if ready else 0.0
	var rr := r.grow(6.0 * pop)
	UiKit.panel(self, rr, Color(UiColors.SHEET, 0.92).lerp(Color(acc, 1).darkened(0.55), 0.5 * pulse), UiShape.PILL, Color(acc, 0.55 + 0.45 * pulse) if ready else Color(acc, 0.45), 3 if ready else 2)
	if Castes.is_trait(goal):
		EvoGlyphs.draw(self, str(Castes.TRAITS[goal]["glyph"]), rr.position + Vector2(34, rr.size.y * 0.5), 34, acc)
	else:
		AntArt.draw_badge(self, rr.position + Vector2(34, rr.size.y * 0.5), goal, 20)
	UiKit.text(self, rr.position + Vector2(62, 28), "SAVING FOR" if not ready else "READY!", UiType.SMALL, acc if not ready else UiColors.HONEY, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	UiKit.text(self, rr.position + Vector2(62, 54), Castes.display_name(goal), UiType.LEAD, UiColors.TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	var x := rr.position.x + 250
	var cost := Castes.cost(goal)
	for res in cost:
		x += _goal_chip(Vector2(x, rr.position.y + 12), res, int(cost[res])) + 10
	if ready:
		UiKit.text(self, Vector2(rr.end.x - 150, rr.position.y + 44), "Evolve!", UiType.LABEL, Color(UiColors.HONEY, 0.7 + 0.3 * pulse), HORIZONTAL_ALIGNMENT_CENTER, 140, true, 5)
	else:
		# where to get what is missing: the biome that pays double for it (Crews sends workers there)
		for res in Castes.shortfall(cost):
			var b := BiomeYield.best_biome_for(res)
			if b != null:
				UiKit.text(self, Vector2(x + 4, rr.position.y + 28), "x2 in", UiType.SMALL, UiColors.MUTED, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
				var bn := b.name.get_slice(" ", 0)
				var room := rr.end.x - x - 12.0
				var bfs := UiType.BODY
				while GameSettings.fs(bfs) > EconDraw.least() and UiKit.text_width(bn, bfs, true) > room:
					bfs -= 1
				UiKit.text(self, Vector2(x + 4, rr.position.y + 52), bn, bfs, b.accent.lightened(0.2), HORIZONTAL_ALIGNMENT_LEFT, -1, true)
				break

func _goal_chip(p: Vector2, res: String, need: int) -> float:
	var have := mini(Game.get_res(res), need)
	var ok := have >= need
	var label := "%d/%d" % [have, need]
	var w := 50.0 + UiKit.text_width(label, UiType.BODY, true)
	UiKit.panel(self, Rect2(p, Vector2(w, 42)), Color(UiColors.RAISED, 0.95) if ok else Color(UiColors.NO_BG, 0.95), UiShape.SHEET, Color(UiColors.GAIN, 0.8) if ok else Color(UiColors.ALARM, 0.8), 2)
	UiKit.res_icon(self, res, p + Vector2(21, 21), 28)
	UiKit.text(self, p + Vector2(40, 29), label, UiType.BODY, UiColors.MINT if ok else UiColors.PEACH, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	return w
