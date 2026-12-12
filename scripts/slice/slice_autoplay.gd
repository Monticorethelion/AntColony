class_name SliceAutoplay
extends Node
## --autoplay scenario for main.tscn: a scripted player using REAL input events
## (Input.parse_input_event) shows the whole loop in ~1500 frames:
##   mark a shaft -> staff Dig / Haul -> haulers bank spoil on the heaps -> Menu > Shop > Mandibles I ->
##   staged reveal of the ground under the slate shelf -> a storm rolls in -> Menu > Water > Seal the
##   nest mouth -> Menu > Evolve the Soldier -> Menu > Brood: raise one -> the diggers break through the
##   shelf into the sealed crystal cave -> the soldier hatches and is put on Guard as a raider arrives.
## To fit ~25 seconds the colony starts stocked (most of the Mandibles I cost plus enough amber, sugar and
## fungus for a soldier), digs and walks a little faster, the storm comes early and the soldier's egg is
## fast-tracked. This is a critic harness only: hand play has none of these boosts.

const STOCK := {"dirt": 20, "clay": 6, "sugar": 30, "amber": 3, "fungus": 8}

var m: Node   ## main.gd
var frame := 0
var _finger := Vector2(-100, -100)
var _down := false
var _fade := 0.0
var _layer: CanvasLayer
var _ctl: Control

func start(main: Node) -> void:
	m = main
	for k: String in STOCK:
		Game.add_res(k, STOCK[k])
	Game.dig_power = 3.0
	for a in m.js.ants:
		a.speed = 80.0
	_layer = CanvasLayer.new()
	_layer.layer = 30
	add_child(_layer)
	_ctl = Control.new()
	_ctl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ctl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ctl.draw.connect(_draw_finger)
	_layer.add_child(_ctl)
	_run()

func _physics_process(_d: float) -> void:
	frame += 1

func _process(delta: float) -> void:
	if not _down:
		_fade = maxf(_fade - delta * 3.0, 0.0)
	_ctl.queue_redraw()

func _draw_finger() -> void:
	if _fade <= 0.0:
		return
	_ctl.draw_circle(_finger, 28, Color(1, 1, 1, 0.22 * _fade))
	_ctl.draw_arc(_finger, 28, 0, TAU, 32, Color(1, 1, 1, 0.85 * _fade), 3.0)
	if _down:
		_ctl.draw_circle(_finger, 11, Color(1, 1, 1, 0.85))

# ------------------------------------------------------------------ input helpers

func _wait(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _until(cond: Callable, limit: int) -> void:
	var end := frame + limit
	while frame < end and not cond.call():
		await get_tree().physics_frame

func _screen(c: Vector2i) -> Vector2:
	return m.get_viewport().get_canvas_transform() * WorldData.cell_to_pos(c)

func _touch(p: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = p
	e.pressed = pressed
	Input.parse_input_event(e)
	_finger = p
	_down = pressed
	_fade = 1.0

func _drag_ev(p: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = 0
	e.position = p
	e.relative = rel
	Input.parse_input_event(e)
	_finger = p

func _tap(p: Vector2) -> void:
	_touch(p, true)
	await _wait(3)
	_touch(p, false)
	await _wait(4)

func _drag(a: Vector2i, b: Vector2i, frames: int) -> void:
	var pa := _screen(a)
	var pb := _screen(b)
	_touch(pa, true)
	await _wait(2)
	var last := pa
	for i in frames:
		var p := pa.lerp(pb, float(i + 1) / frames)
		_drag_ev(p, p - last)
		last = p
		await _wait(1)
	await _wait(2)
	_touch(pb, false)
	await _wait(3)

func _menu(id: String) -> void:
	await _tap(m.bar.button_center("extra", "menu"))
	await _wait(14)
	await _tap(m.menu.button_center(id))
	await _wait(8)

# ------------------------------------------------------------------ the scenario

func _run() -> void:
	await _wait(20)
	Capture.shot("ap_start")
	# 1. mark the shaft: from the starter shaft's foot down into the slate shelf (Mark tool is armed)
	var x: int = SliceWorld.SHAFT_X
	for dx in 3:
		await _drag(Vector2i(x - 1 + dx, SliceWorld.SHAFT_END + 1), Vector2i(x - 1 + dx, SliceWorld.BAND + 1), 10)
	# 2. staff the jobs: two more diggers, two more haulers
	for i in 2:
		await _tap(m.bar.button_center("plus", JobsDef.DIG))
	for i in 2:
		await _tap(m.bar.button_center("plus", JobsDef.HAUL))
	await _tap(m.bar.button_center("tool", JobsDef.TOOL_LOOK))
	Capture.shot("ap_orders")
	# 3. storm clouds roll in early: seal the nest mouth with the Water tools
	m.weather.start_storm(8.0, 2.5)
	await _wait(40)
	await _menu("water")
	var neck := Vector2i(SliceWorld.NEST.x, SliceWorld.SURFACE)
	await _tap(_screen(neck))
	await _wait(12)
	Capture.shot("ap_seal_preview")
	await _tap(_screen(neck))
	await _wait(20)
	Capture.shot("ap_sealed")
	await _tap(m.bar.button_center("tool", "w_back"))
	await _wait(60)
	Capture.shot("ap_rain")
	# 4. buy Mandibles I (the colony has banked enough; haulers keep filling the heaps meanwhile)
	await _until(func() -> bool: return EconUpgrades.can_buy("mandibles"), 400)
	if not EconUpgrades.can_buy("mandibles"):
		var miss := EconUpgrades.missing(EconUpgrades.next_cost("mandibles"))
		for k: String in miss:
			Game.add_res(k, miss[k])   # safety net so the critic run never stalls
	Capture.shot("ap_ready")
	await _menu("shop")
	await _wait(20)
	Capture.shot("ap_shop")
	await _tap(m.econ.shop.cards["mandibles"].buy_center_global())
	# 5. the staged reveal plays (camera push-in, crack, veil burns off, new ground framed)
	await _wait(80)
	Capture.shot("ap_reveal")
	await _until(func() -> bool: return not Economy.is_staging(), 400)
	await _wait(10)
	Capture.shot("ap_after_reveal")
	# 6. evolve the Soldier caste, then raise one in the brood chamber (the diggers chew the shelf)
	await _menu("evolve")
	await _wait(24)
	await _tap(m.tree.evolve_button.get_global_rect().get_center())
	await _wait(36)
	Capture.shot("ap_evolve")
	await _tap(m.tree.close_button.get_global_rect().get_center())
	await _wait(16)
	await _menu("brood")
	await _wait(20)
	Capture.shot("ap_brood")
	await _tap(m.sheet.card_center("soldier"))
	await _wait(4)
	var it: Dictionary = m.brood.tracked()
	if not it.is_empty():
		it["boost"] = float(Castes.info("soldier")["brood_time"]) / 2.2 / m.brood.speed
	await _wait(50)
	Capture.shot("ap_egg")
	# 7. the diggers bite through the shelf into the hidden cave
	await _until(func() -> bool: return m.cave.is_open, 400)
	await _wait(50)
	Capture.shot("ap_breakthrough")
	await _wait(50)
	# 8. the storm is long over: back at the nest, open the mouth again (Seal tool on the seal removes
	#    it) - and a raider beetle walks in for the sugar; the new soldier and two workers go on Guard
	m._cam_goal = WorldData.cell_to_pos(Vector2i(SliceWorld.NEST.x, 20))
	m._cam_goal_zoom = m.PLAY_ZOOM
	m._cam_goal_t = 0.8
	await _wait(50)
	await _menu("water")
	await _tap(_screen(neck))
	await _wait(6)
	await _tap(m.bar.button_center("tool", "w_back"))
	m.spawn_raider(Vector2i(SliceWorld.NEST.x - 11, SliceWorld.SURFACE - 1))
	await _wait(10)
	await _tap(m.bar.button_center("card", JobsDef.GUARD))
	for a in m.js.ants:
		if a.caste == "soldier":
			await _tap(_screen(a.cell))
	await _tap(m.bar.button_center("card", JobsDef.GUARD))
	for i in 2:
		await _tap(m.bar.button_center("plus", JobsDef.GUARD))
	await _wait(80)
	Capture.shot("ap_guard")
