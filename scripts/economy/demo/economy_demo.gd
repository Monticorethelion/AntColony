extends Node2D
## Economy demo scene. A small colony hauls spoil to the nest heaps while two diggers push a shaft down
## to the rock band (25 m), get blocked, the player buys Mandibles I and the band lights up.
## With --autoplay the taps are scripted through Input.parse_input_event; otherwise play by hand.

@onready var view: WorldView = $WorldView
@onready var cam: CameraRig = $Camera
@onready var econ: Economy = $Economy

var colony: EconDemoColony
var taps: EconTapMarker
var _frame := 0
var _step := 0
var _wait_from := 0

func _ready() -> void:
	Game.reset()
	Game.setup_world()
	view.setup(Game.world)
	# a modest starting stock (as if the colony has been hauling for a while) so the heaps exist
	var start := {"dirt": 15, "clay": 5}
	for k: String in start:
		Game.add_res(k, start[k])
	econ.setup() # carves the hall + stockpile galleries
	_prepare_world()
	colony = EconDemoColony.new()
	add_child(colony) # after Economy so ants walk in front of the heaps
	_spawn_colony()
	Game.event.connect(_on_event)
	var ts := Tiles.TILE_SIZE
	cam.bounds = Rect2(0, -300, Game.world.width * ts, Game.world.height * ts + 300)
	cam.set_zoom_level(2.0)
	cam.position = Vector2(30 * ts, 31 * ts)
	cam.clamp_to_bounds()
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	taps = EconTapMarker.new()
	layer.add_child(taps)

## The colony has already dug a shaft from the left stockpile down toward the rock band; its spoil is
## lying around as pickups (dug tiles become pickups automatically via Game.setup_world).
func _prepare_world() -> void:
	var wd := Game.world
	for y in range(18, 36):
		wd.apply_dig(Vector2i(26, y), 999.0, 0)
	# spoil left from carving the nest
	for c in [Vector2i(28, 14), Vector2i(30, 14), Vector2i(32, 14), Vector2i(25, 17), Vector2i(23, 17),
			Vector2i(21, 17), Vector2i(36, 17), Vector2i(38, 17), Vector2i(26, 19), Vector2i(26, 20)]:
		Game.pickups.add(c, "dirt", 1)
	Game.pickups.add(Vector2i(24, 17), "clay", 1)
	Game.pickups.add(Vector2i(29, 14), "clay", 1)
	Game.pickups.add(Vector2i(31, 14), "sugar", 3)
	colony_dig_queue = [Vector2i(26, 36), Vector2i(27, 36), Vector2i(28, 36), Vector2i(27, 37), Vector2i(28, 37),
		Vector2i(27, 38), Vector2i(28, 38)]

var colony_dig_queue: Array[Vector2i] = []

func _spawn_colony() -> void:
	colony.dig_queue = colony_dig_queue
	colony.spawn(Vector2i(26, 33), "dig")
	colony.spawn(Vector2i(26, 34), "dig")
	for c in [Vector2i(27, 14), Vector2i(31, 14), Vector2i(33, 14), Vector2i(22, 17), Vector2i(26, 22), Vector2i(40, 17)]:
		colony.spawn(c, "haul")

func _on_event(kind: String, data: Dictionary) -> void:
	if kind == "spawn_ants":
		for i in int(data.get("count", 1)):
			colony.spawn(Vector2i(28 + i * 2, 14), "haul")

# ---------------- autoplay scenario ----------------

func _physics_process(_d: float) -> void:
	if not Game.autoplay:
		return
	_frame += 1
	match _step:
		0:
			if _frame == 150:
				Capture.shot("econ_hauling")
			# open the shop once Mandibles I is affordable (frame 170 at the earliest)
			if _frame >= 170 and (EconUpgrades.can_buy("mandibles") or _frame > 380):
				Capture.shot("econ_ready")
				_tap(econ.shop_button.center_global())
				_step = 1
				_wait_from = _frame
		1:
			if _frame - _wait_from == 32:
				Capture.shot("econ_shop")
				_tap(econ.shop.cards["mandibles"].buy_center_global())
				_step = 2
				_wait_from = _frame
		2:
			if _frame - _wait_from == 10:
				Capture.shot("econ_bought")
			if _frame - _wait_from == 75:
				Capture.shot("econ_reveal")
				_step = 3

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
