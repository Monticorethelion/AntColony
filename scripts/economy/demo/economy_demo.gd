extends Node2D
## Economy showcase. The colony hauls dirt and clay up to its nest heaps; six diggers sit in a work
## chamber gnawing at a continuous rock band they cannot bite yet. When the haul covers the cost the
## player opens UPGRADES and buys Mandibles I: the sheet closes, a breakthrough wave cracks the band,
## the diggers smash down through it (rubble, shake, camera push-in) and the first stone and iron head
## up the shaft to new heaps - the start of the next goal.
## With --autoplay the taps are scripted through Input.parse_input_event; otherwise play by hand
## (drag to pan, pinch to zoom, tap UPGRADES).

const FULL_ZOOM := 2.4
const DIGGER_COLS := [27, 28, 29, 30, 31, 32]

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
var _cam_pos := Vector2.ZERO
var _cam_zoom := FULL_ZOOM
var _follow: EconDemoAnt
var _stone_shot := false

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
	_cam_pos = _full_view()
	_cam_zoom = FULL_ZOOM
	cam.set_zoom_level(FULL_ZOOM)
	cam.position = _cam_pos
	cam.clamp_to_bounds()
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	taps = EconTapMarker.new()
	layer.add_child(taps)

## Framing that shows the nest heaps and the rock band under the chamber at once.
func _full_view() -> Vector2:
	return Vector2(30.5 * Tiles.TILE_SIZE, 23.0 * Tiles.TILE_SIZE)

## The colony has explored along the band (fog lifted there); the cavity below stays mostly hidden.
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

# ---------------- camera choreography (autoplay) ----------------

func _process(delta: float) -> void:
	if not Game.autoplay:
		return
	var ts := float(Tiles.TILE_SIZE)
	if _bt_frame >= 0:
		var since := _frame - _bt_frame
		if _follow == null or not is_instance_valid(_follow) or _follow.carrying == "":
			_follow = null
			if since > 70:
				_follow = colony.carrier_of("stone")
				if _follow == null:
					_follow = colony.carrier_of("iron")
		if _follow != null:
			# ride along with the first load up the shaft
			_cam_pos = Vector2(30.5 * ts, minf(_follow.position.y + 40.0, 28.0 * ts))
			_cam_zoom = 2.8
		elif since < 200 and Game.get_res("stone") == 0:
			# push in on the band while the diggers smash it
			_cam_pos = Vector2(30.5 * ts, 33.0 * ts)
			_cam_zoom = 3.3
		else:
			_cam_pos = _full_view()
			_cam_zoom = FULL_ZOOM
	var k := minf(delta * 3.0, 1.0)
	cam.position = cam.position.lerp(_cam_pos, k)
	cam.set_zoom_level(lerpf(cam.zoom.x, _cam_zoom, k))
	cam.clamp_to_bounds()

# ---------------- autoplay scenario ----------------

func _physics_process(_d: float) -> void:
	if not Game.autoplay:
		return
	_frame += 1
	if _frame == 90:
		Capture.shot("econ_band")
	match _step:
		0:
			if EconUpgrades.can_buy("mandibles") or _frame > 330:
				if not EconUpgrades.can_buy("mandibles"):
					for k: String in EconUpgrades.missing(EconUpgrades.next_cost("mandibles")):
						Game.add_res(k, EconUpgrades.missing(EconUpgrades.next_cost("mandibles"))[k])
				_step = 1
				_mark = _frame
		1:
			if _frame - _mark == 25:
				Capture.shot("econ_ready")
			if _frame - _mark == 36:
				_tap(econ.shop_button.center_global())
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
			if since == 12:
				Capture.shot("econ_breakthrough")
			if since == 60:
				Capture.shot("econ_smash")
			if _follow != null and not _stone_shot and _follow.position.y < 24.0 * Tiles.TILE_SIZE:
				_stone_shot = true
				Capture.shot("econ_haul_up")
			if Game.get_res("stone") > 0 and _step == 4:
				_step = 5
				_mark = _frame
		5:
			if _frame - _mark == 20:
				Capture.shot("econ_stone_banked")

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
