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
const DIGGER_COLS := [25, 27, 29, 31, 33, 35]   ## each digger owns this column and the next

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
var _follow: Node2D
var _amber_t := -1
## Test harness (`-- --hand-sim`, no --autoplay): buys Mandibles I through the UPGRADES button like a
## player and keeps hammering UPGRADES / the world during the reveal, to check the input lock and the
## framing a hand player is left with.
var _hand_sim := "--hand-sim" in OS.get_cmdline_user_args()
var _hs_buy := -1
const FOLLOW_AT := 170   ## autoplay: frames on the new ground before the camera rides up with a load
const FOLLOW_ZOOM := 2.6

func _ready() -> void:
	Game.reset()
	# ore callouts at the dig face say what was FOUND ("Iron!"); the amount only counts once a hauler
	# banks it at the heaps (the "+N" there), so the face never shows a number the HUD doesn't get
	DigDeposits.rich_yield = false
	var wd := EconDemoWorld.build()
	Game.setup_world(wd)
	Game.nest_cell = EconDemoWorld.NEST
	# the colony has been hauling for a while: Bigger Loads I is affordable now, Mandibles I nearly -
	# buying Loads first is a real choice (it pushes the rock band back ~10 s)
	Game.add_res("dirt", 12)
	Game.add_res("clay", 3)
	EconRevealCard.layer_names = {1: "Ochre Clayrun", 2: "Amber Grotto", 3: "Slatebone Deeps"}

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
	dig_fx.breakthrough_callouts = false   # the staged reveal (crack + card) is the breakthrough moment
	move_child(cam, -1)
	_reveal_band()
	_place_spoil()
	_spawn_colony()
	Game.event.connect(_on_event)
	for arg in OS.get_cmdline_user_args():
		_order_on = _order_on or arg.begins_with("--econ-order=")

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
	# the steady income: three tunnelers starting their side galleries off the shaft
	colony.spawn(Vector2i(30, 22), "tunnel")
	colony.spawn(Vector2i(31, 25), "tunnel")
	for c in [Vector2i(29, 15), Vector2i(31, 15), Vector2i(27, 15), Vector2i(33, 15), Vector2i(26, 16), Vector2i(35, 16), Vector2i(31, 18), Vector2i(28, 16), Vector2i(32, 16), Vector2i(31, 27)]:
		colony.spawn(c, "haul")
	# and a gallery crew that keeps the tunnelers' spoil moving whatever the deep finds are
	for c in [Vector2i(30, 20), Vector2i(30, 24), Vector2i(31, 21), Vector2i(30, 26)]:
		colony.spawn(c, "haul_up")
	colony.spawn(Vector2i(26, EconDemoWorld.BAND_TOP - 2), "low")
	colony.spawn(Vector2i(36, EconDemoWorld.BAND_TOP - 1), "low")

func _on_event(kind: String, data: Dictionary) -> void:
	match kind:
		"spawn_ants":
			for i in int(data.get("count", 1)):
				colony.spawn(Vector2i(28 + i * 2, 15), "haul")
		"breakthrough":
			var sm: Dictionary = data.get("summary", {})
			colony.unleash(int(data.get("tier", 1)), sm.get("gate", Vector2i(-1, -1)))
			_bt_frame = _frame

# ---------------- autoplay scenario ----------------

## Screen position of a world cell (for scripted taps).
func _cell_screen(c: Vector2i) -> Vector2:
	return get_viewport().get_canvas_transform() * WorldData.cell_to_pos(c)

func _process(delta: float) -> void:
	# autoplay only: after the staging settled on the new ground (same framing a hand player gets) and the
	# diggers fanned out, follow a loaded hauler up the shaft to the heaps at a readable zoom
	if not Game.autoplay or _post < FOLLOW_AT or _step < 9:
		return
	if _follow == null or not is_instance_valid(_follow) or str(_follow.get("carrying")) == "":
		_follow = colony.loaded_hauler()
	var k := minf(delta * 2.2, 1.0)
	var goal := cam.position
	if _follow != null:
		goal = _follow.global_position + Vector2(0, -20)
	cam.position = cam.position.lerp(goal, k)
	cam.set_zoom_level(lerpf(cam.zoom.x, FOLLOW_ZOOM, k))

## Income probe (`-- --econ-order=loads,mandibles,jaws,...`, headless): buys upgrades in the given
## (possibly silly) order as soon as each is affordable and prints the bank + loose pickups every 5 s,
## to prove no purchase order strands the colony.
var _order: PackedStringArray = []
var _order_on := false

func _order_step() -> void:
	_frame += 1
	if _frame == 1:
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--econ-order="):
				_order = arg.substr(13).split(",")
	if not _order.is_empty() and _frame % 30 == 0 and not Economy.is_staging():
		var id := _order[0]
		if EconUpgrades.is_maxed(id):
			_order.remove_at(0)
		elif EconUpgrades.buy(id):
			econ._on_purchased(id)
			print("ORDER f%d bought %s %d" % [_frame, id, Game.level(id)])
			_order.remove_at(0)
	if _frame % 300 == 0:
		var r := []
		for k in ["dirt", "clay", "sugar", "stone", "iron", "fiber", "amber"]:
			r.append("%s=%d" % [k, Game.get_res(k)])
		print("ORDER f%d %s loose=%d up=%s" % [_frame, " ".join(r), Game.pickups.items.size(), str(Game.upgrades)])
		if "--econ-debug" in OS.get_cmdline_user_args():
			var by := {}
			for it in Game.pickups.items:
				var k := "%s@%d%s" % [it.res, int(it.cell.y / 5) * 5, "c" if it.claimed else ""]
				by[k] = int(by.get(k, 0)) + 1
			print("   ", by)
			var bad := []
			for it in Game.pickups.items:
				if it.claimed:
					continue
				var st := colony._walkable_near(it.cell)
				var ok := st.x >= 0 and not Game.nav.find_path(st, Vector2i(30, 16)).is_empty()
				if not ok:
					bad.append("%s%s%s" % [it.res, it.cell, "H" if Economy.is_hidden(it.cell) else ""])
			var states := {}
			for a in colony._st:
				var k: String = colony._st[a].role + ":" + colony._st[a].state + ("M" if a.moving else "")
				states[k] = int(states.get(k, 0)) + 1
			print("   states ", states)
			print("   unreachable: ", bad.size(), " ", " ".join(bad.slice(0, 12)))

func _physics_process(_d: float) -> void:
	if _order_on:
		_order_step()
		return
	if _hand_sim:
		_hand_sim_step()
		return
	if not Game.autoplay:
		return
	_frame += 1
	if _post >= 0:
		_post += 1
	if _frame % 150 == 0 and "--econ-debug" in OS.get_cmdline_user_args():
		var by := {}
		for it in Game.pickups.items:
			var k := "%s%s" % [it.res, "c" if it.claimed else ""]
			by[k] = int(by.get(k, 0)) + 1
		var st := {}
		for a in colony._st:
			var k: String = colony._st[a].role + ":" + colony._st[a].state + (":" + a.carrying if a.carrying != "" else "")
			st[k] = int(st.get(k, 0)) + 1
		print("DBG f%d res=%s loose=%s ants=%s" % [_frame, str(Game.resources), str(by), str(st)])
	if _frame == 60:
		Capture.shot("econ_band")
	match _step:
		0:
			# tap the band: tooltip says what it is and what it needs
			if _frame == 40:
				_tap(_cell_screen(Vector2i(34, 33)))
			if _frame == 72:
				Capture.shot("econ_tip")
			if _frame > 82:
				if not EconUpgrades.can_buy("mandibles"):
					var miss := EconUpgrades.missing(EconUpgrades.next_cost("mandibles"))
					for k: String in miss:
						Game.add_res(k, miss[k])
				_step = 1
				_mark = _frame
		1:
			if _frame - _mark == 8:
				Capture.shot("econ_ready")
			if _frame - _mark == 12:
				_tap(_cell_screen(Vector2i(34, 33))) # tooltip again: "ready to buy" + OPEN UPGRADES
			if _frame - _mark == 36:
				Capture.shot("econ_tip_ready")
				_tap(econ.lock_tip.button_center_global())
				_step = 2
				_mark = _frame
		2:
			if _frame - _mark == 26:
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
			if since == 95:
				Capture.shot("econ_new_ground_card")
			if since == 112:
				_tap(Vector2(360, 760))   # seen it: a tap skips to the settle
			if since > 40 and not Economy.is_staging():
				_post = 0
				_step = 5
				_mark = _frame
		5:
			# the crew smashes through, drops into the new ground; four of them go on down to the next
			# gate (the amber seam) and strain against it. Top up the Mandibles II bill and buy it.
			if _frame - _mark == 50:
				Capture.shot("econ_fan_out")
			if _frame - _mark == 110:
				Capture.shot("econ_siege")
				var miss := EconUpgrades.missing(EconUpgrades.next_cost("mandibles"))
				for k: String in miss:
					Game.add_res(k, miss[k])
			if _frame - _mark == 118:
				_tap(econ.shop_button.center_global())
			if _frame - _mark == 144:
				Capture.shot("econ_shop2")
				_tap(econ.shop.cards["mandibles"].buy_center_global())
				_bt_frame = -1
				_step = 6
		6:
			if _bt_frame >= 0:
				var since := _frame - _bt_frame
				if since == 6:
					Capture.shot("econ2_crack")
				if since == 40:
					Capture.shot("econ2_veil")
				if since == 95:
					Capture.shot("econ2_card")
				if since == 112:
					_tap(Vector2(360, 760))
				if since > 40 and not Economy.is_staging():
					_step = 7
					_mark = _frame
		7:
			if _frame - _mark == 40:
				Capture.shot("econ2_smash")
				_post = FOLLOW_AT
				_step = 9   # ride up the fissure and the shaft with the first amber load
		9:
			if _amber_t < 0 and Game.get_res("amber") > 0:
				_amber_t = _frame
			if _amber_t >= 0 and _frame - _amber_t == 14:
				Capture.shot("econ2_amber_banked")

func _hand_sim_step() -> void:
	_frame += 1
	if _frame == 30:
		Game.add_res("dirt", 3)
		Game.add_res("clay", 1)
	if _frame == 60:
		_tap(econ.shop_button.center_global())
	if _frame == 100:
		_tap(econ.shop.cards["jaws"].buy_center_global())   # can't afford: deny shows on the card
	if _frame == 125:
		Capture.shot("hs_denied")
	if _frame == 150:
		_tap(econ.shop.cards["mandibles"].buy_center_global())
		_hs_buy = _frame
	if _hs_buy > 0:
		var k := _frame - _hs_buy
		if k in [20, 35, 50, 65, 80, 110, 140]:
			_tap(econ.shop_button.center_global())
		if k == 95:
			_tap(Vector2(360, 700))
		if k in [52, 70, 120, 200]:
			Capture.shot("hs_%03d" % k)
		if k > 60 and not Economy.is_staging() and _mark == 0:
			_mark = _frame
		if _mark > 0 and _frame - _mark in [5, 60]:
			Capture.shot("hs_settled_%d" % (_frame - _mark))
		if _mark > 0 and _frame - _mark == 90:
			_tap(econ.shop_button.center_global())   # after hand-back the button works again
		if _mark > 0 and _frame - _mark == 120:
			Capture.shot("hs_shop_after")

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
