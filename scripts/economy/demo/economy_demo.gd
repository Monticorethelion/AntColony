extends Node2D
## Economy showcase. The colony hauls dirt and clay up to its nest heaps; six diggers in a work chamber
## strain against a continuous rock band they cannot bite yet; whatever lies beyond it is hidden under a
## dark veil with only a few glints showing through. Tapping the band explains it and offers a shortcut
## into the shop. Buying Mandibles I triggers the staged breakthrough (Economy/EconRevealStage, the same
## by hand): camera push-in, the band cracks, the veil burns away revealing a new ochre layer with iron
## seams, stone, roots, sugar and amber that needs Mandibles II; the diggers smash through and fan out
## to the seams while haulers carry the finds up to new heaps.
## With --autoplay the taps are scripted through Input.parse_input_event; otherwise play by hand
## (drag to pan, pinch to zoom, tap UPGRADES or tap the band).

const FULL_ZOOM := 2.4
const DIGGER_COLS := [26, 28, 29, 31, 33, 35]

@onready var cam: CameraRig = $Camera

var terrain: TerrainView
var econ: Economy
var colony: EconDemoColony
var dig_fx: DigFx
var taps: EconTapMarker
var _frame := 0
var _step := 0
var _mark := 0
var _bt_frame := -1
var _post := -1 ## frames since the staging handed the camera back (autoplay)

func _ready() -> void:
	Game.reset()
	var wd := EconDemoWorld.build()
	Game.setup_world(wd)
	Game.nest_cell = EconDemoWorld.NEST
	# the colony has been hauling for a while: most of the Mandibles I cost is already banked
	Game.add_res("dirt", 17)
	Game.add_res("clay", 5)

	terrain = TerrainView.new()
	add_child(terrain)
	terrain.setup(wd)
	econ = Economy.new()
	add_child(econ)            # carves the hall + stockpile galleries
	var pv := EconPickupView.new()
	add_child(pv)
	colony = EconDemoColony.new()
	add_child(colony)          # after Economy so ants walk in front of the heaps
	dig_fx = DigFx.new()
	add_child(dig_fx)
	dig_fx.setup(wd)
	dig_fx.shake_scale = 0.6
	move_child(cam, -1)
	_reveal_band()
	_place_spoil()
	_spawn_colony()
	Game.event.connect(_on_event)

	var ts := float(Tiles.TILE_SIZE)
	cam.bounds = Rect2(0, -300, wd.width * ts, wd.height * ts + 300)
	cam.set_zoom_level(FULL_ZOOM)
	cam.position = _full_view()
	cam.clamp_to_bounds()
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	taps = EconTapMarker.new()
	layer.add_child(taps)

## Framing that shows the nest heaps and the rock band under the chamber at once.
func _full_view() -> Vector2:
	return Vector2(30.5 * Tiles.TILE_SIZE, 23.0 * Tiles.TILE_SIZE)

## The colony has explored along the band (dig fog lifted there); what lies beyond is under the veil.
func _reveal_band() -> void:
	if terrain.fog == null:
		return
	for x in range(1, Game.world.width - 1):
		terrain.fog._reveal(Vector2i(x, EconDemoWorld.BAND_TOP - 2))
	terrain.fog._dirty = true

## Spoil from the last stretch of digging, still lying around the hall and the top of the shaft.
func _place_spoil() -> void:
	for c in [Vector2i(28, 15), Vector2i(32, 15), Vector2i(33, 15)]:
		Game.pickups.add(c, "dirt", 1)
	for c in [Vector2i(27, 15)]:
		Game.pickups.add(c, "clay", 1)

func _spawn_colony() -> void:
	for x in DIGGER_COLS:
		colony.spawn(Vector2i(x, EconDemoWorld.BAND_TOP - 1), "dig", x)
	for c in [Vector2i(29, 15), Vector2i(31, 15), Vector2i(27, 15), Vector2i(33, 15)]:
		colony.spawn(c, "haul")
	colony.spawn(Vector2i(25, EconDemoWorld.BAND_TOP - 1), "low")
	colony.spawn(Vector2i(36, EconDemoWorld.BAND_TOP - 1), "low")

func _on_event(kind: String, data: Dictionary) -> void:
	match kind:
		"spawn_ants":
			for i in int(data.get("count", 1)):
				colony.spawn(Vector2i(28 + i * 2, 15), "haul")
		"breakthrough":
			colony.unleash()
			_bt_frame = _frame

# ---------------- autoplay scenario ----------------

## Screen position of a world cell (for scripted taps).
func _cell_screen(c: Vector2i) -> Vector2:
	return get_viewport().get_canvas_transform() * WorldData.cell_to_pos(c)

func _process(delta: float) -> void:
	# autoplay only: once the staged breakthrough has handed the camera back, pull out to show the whole
	# loop - diggers fanning out below, haulers climbing the shaft, heaps at the top
	if not Game.autoplay or _post < 0:
		return
	var k := minf(delta * 2.0, 1.0)
	cam.position = cam.position.lerp(Vector2(30.5 * Tiles.TILE_SIZE, 33.5 * Tiles.TILE_SIZE), k)
	cam.set_zoom_level(lerpf(cam.zoom.x, 1.75, k))

func _physics_process(_d: float) -> void:
	if not Game.autoplay:
		return
	_frame += 1
	if _post >= 0:
		_post += 1
	if _frame == 90:
		Capture.shot("econ_band")
	match _step:
		0:
			# tap the band: tooltip says what it is and what it needs
			if _frame == 110:
				_tap(_cell_screen(Vector2i(34, 33)))
			if _frame == 150:
				Capture.shot("econ_tip")
			if _frame > 170 and (EconUpgrades.can_buy("mandibles") or _frame > 260):
				if not EconUpgrades.can_buy("mandibles"):
					var miss := EconUpgrades.missing(EconUpgrades.next_cost("mandibles"))
					for k: String in miss:
						Game.add_res(k, miss[k])
				_step = 1
				_mark = _frame
		1:
			if _frame - _mark == 12:
				Capture.shot("econ_ready")
			if _frame - _mark == 16:
				_tap(_cell_screen(Vector2i(34, 33))) # tooltip again: "ready to buy" + OPEN UPGRADES
			if _frame - _mark == 46:
				Capture.shot("econ_tip_ready")
				_tap(econ.lock_tip.button_center_global())
				_step = 2
				_mark = _frame
		2:
			if _frame - _mark == 28:
				Capture.shot("econ_shop")
				_tap(econ.shop.cards["mandibles"].buy_center_global())
				_step = 3
				_mark = _frame
		3:
			if _frame - _mark == 10:
				Capture.shot("econ_bought")
			if _bt_frame >= 0:
				_step = 4
		4:
			var since := _frame - _bt_frame
			if since == 6:
				Capture.shot("econ_crack")
			if since == 30:
				Capture.shot("econ_veil_lifting")
			if since == 75:
				Capture.shot("econ_new_ground")
			if since == 150:
				Capture.shot("econ_new_ground_card")
			if since > 40 and not Economy.is_staging():
				_post = 0
				_step = 5
				_mark = _frame
		5:
			if _frame - _mark == 120:
				Capture.shot("econ_fan_out")
			if _frame - _mark == 220:
				Capture.shot("econ_hauling_finds")

func _tap(at: Vector2) -> void:
	var down := InputEventScreenTouch.new()
	down.index = 0
	down.position = at
	down.pressed = true
	Input.parse_input_event(down)
	taps.show_finger(at, true)
	await get_tree().create_timer(0.08).timeout
	var up := InputEventScreenTouch.new()
	up.index = 0
	up.position = at
	up.pressed = false
	Input.parse_input_event(up)
	taps.show_finger(at, false)
