class_name Economy
extends Node2D
## Economy piece root: nest stockpiles, deposit juice, resource HUD, goal banner, upgrade shop and
## lock/breakthrough feedback. Drop it into a scene after the terrain view (so ants drawn later appear
## in front of the heaps). It finds the world via Game.world and sets itself up as soon as it exists.
##
## Integration API:
##   Economy.deposit(ant, res, amount)  - hauler hands in a load. The load hops onto its heap and is
##                                        credited to Game.resources when it lands (one source of truth).
##   Economy.drop_cell_for(res)         - floor cell next to that resource's heap, for haulers
##   listens: Game.event "deposit" {ant,res,amount} (already credited, e.g. jobs piece) -> juice only,
##            "dig_rejected" {cell}; Game.upgrade_bought
##   emits:   Game.event "spawn_ants" {count} (Brood Chamber)
##            Game.event "breakthrough" {tier, origin, count, summary} at the CRACK of the staged
##            breakthrough (EconRevealStage: push-in, crack, veil lifts, new ground framed + named) -
##            diggers can react to it. Economy.is_staging() is true from the purchase of a tier until
##            the camera is handed back (all input is locked for that span).
##   Economy.is_hidden(cell)            - true while a cell is still under the frontier veil

static var instance: Economy

@export var carve_chambers := true
## Game scenes: start the breakthrough wave at the last tile the colony bounced off even when it is off
## screen (the staging camera flies there), and fall back to `reveal_fallback` (world px) if none.
var reveal_at_reject := false
var reveal_fallback := Vector2(-1, -1)

var storage: EconStorage
var lock_overlay: EconLockOverlay
var lock_fx: EconLockFx
var ui: CanvasLayer
var hud: EconHud
var goal: EconGoal
var toast: EconToast
var shop_button: EconShopButton
var fx: EconDepositFx
var shop: EconShop
var frontier: EconFrontier
var treasure: EconTreasureGlow
var stage: EconRevealStage
var reveal_card: EconRevealCard
var lock_tip: EconLockTip
var stash_view: EconStash   ## the dig-front stash (JobsSystem.deep_depot), drawn under the ants
var _tap_down := Vector2.ZERO
var _tap_t := -10.0
var _tap_ok := false

var _setup_done := false
var _known_tier := 0
var _last_reject := Vector2i(-1, -1)
var _toast_times := {}
var _time := 0.0
var _known_res := {} ## resources the colony has ever banked (first deposit of a new one gets a callout)
var _pending_reveal := {} ## {tier, origin, count, summary} waiting for the shop to close
var _staged := {}

## A hauler hands in `amount` of `res`. Credited when the load lands on its heap (~0.3 s).
static func deposit(ant: Node, res: String, amount: int) -> void:
	if amount <= 0:
		return
	if instance != null and instance.fx != null:
		instance._deposit_fx(ant, res, amount, true)
		Game.emit_event("deposit", {"ant": ant, "res": res, "amount": amount, "deferred": true})
	else:
		Game.add_res(res, amount)
		Game.emit_event("deposit", {"ant": ant, "res": res, "amount": amount})

## A hauler drops a load on the dig-front stash: credited when it lands there (no walk home).
static func deposit_stash(ant: Node, res: String, amount: int, _cell: Vector2i) -> void:
	if amount <= 0:
		return
	if instance != null and instance.fx != null and instance.stash_view != null:
		instance.fx.on_stash(ant, res, amount, instance.stash_view)
		instance._first_banked(res)
		Game.emit_event("deposit", {"ant": ant, "res": res, "amount": amount, "deferred": true, "stash": true})
	else:
		Game.add_res(res, amount)
		Game.emit_event("deposit", {"ant": ant, "res": res, "amount": amount, "stash": true})

static func is_staging() -> bool:
	return instance != null and instance.stage != null and instance.stage.is_busy()

static func is_hidden(c: Vector2i) -> bool:
	return instance != null and instance.frontier != null and instance.frontier.is_hidden(c)

static func drop_cell_for(res: String) -> Vector2i:
	if instance != null and instance.storage != null:
		return instance.storage.drop_cell(res)
	return Game.nest_cell

func _ready() -> void:
	instance = self
	if Game.world != null:
		setup()

func _exit_tree() -> void:
	if instance == self:
		instance = null

func setup() -> void:
	if _setup_done:
		return
	_setup_done = true
	_known_tier = Game.dig_tier
	for k: String in Game.resources:
		if Game.get_res(k) > 0:
			_known_res[k] = true
	frontier = EconFrontier.new()
	add_child(frontier)
	frontier.setup(Game.world)
	storage = EconStorage.new()
	add_child(storage)
	storage.setup(Game.world, Game.nest_cell, carve_chambers)
	lock_overlay = EconLockOverlay.new()
	add_child(lock_overlay)
	lock_overlay.setup(Game.world)
	lock_fx = EconLockFx.new()
	add_child(lock_fx)
	lock_fx.setup(Game.world, lock_overlay)
	treasure = EconTreasureGlow.new()
	add_child(treasure)
	treasure.setup(Game.world, frontier)
	EconStash.cell = Vector2i(-1, -1)
	stash_view = EconStash.new()
	stash_view.z_index = 1   # over the loose spoil lying round it (the ants still walk over it)
	add_child(stash_view)

	ui = CanvasLayer.new()
	ui.layer = 10
	add_child(ui)
	goal = EconGoal.new()
	hud = EconHud.new()
	hud.goal = goal
	ui.add_child(hud)
	ui.add_child(goal)
	shop_button = EconShopButton.new()
	ui.add_child(shop_button)
	fx = EconDepositFx.new()
	ui.add_child(fx)
	fx.setup(storage, hud, goal)
	hud.fx = fx
	toast = EconToast.new()
	ui.add_child(toast)
	reveal_card = EconRevealCard.new()
	ui.add_child(reveal_card)
	toast.hold_while = reveal_card.showing
	lock_tip = EconLockTip.new()
	ui.add_child(lock_tip)
	lock_tip.open_shop.connect(func() -> void:
		toast.dismiss_prefix("")
		shop.open()
		shop.cards["mandibles"].nudge())
	shop = EconShop.new()
	ui.add_child(shop)
	stage = EconRevealStage.new()
	stage.frontier = frontier
	stage.card = reveal_card
	add_child(stage)
	stage.cracked.connect(_on_cracked)

	shop_button.pressed.connect(func() -> void:
		lock_tip.hide_tip()
		toast.dismiss_prefix("Need ")
		shop.open())
	shop.purchased.connect(_on_purchased)
	shop.denied.connect(_on_denied)
	shop.closed.connect(_on_shop_closed)
	Game.event.connect(_on_event)
	Game.upgrade_bought.connect(_on_upgrade_bought)

func _process(delta: float) -> void:
	_time += delta
	if not _setup_done and Game.world != null:
		setup()

# ---------------- tapping locked ground: tooltip + shortcut into the shop ----------------

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch and e.index == 0:
		if e.pressed:
			_tap_down = e.position
			_tap_t = _time
			_tap_ok = true
		elif _tap_ok and e.position.distance_to(_tap_down) < 28.0 and _time - _tap_t < 0.5:
			_tap_ok = false
			_world_tap(e.position)
	elif e is InputEventScreenDrag and e.index == 0 and e.position.distance_to(_tap_down) >= 28.0:
		_tap_ok = false

func _world_tap(p: Vector2) -> void:
	if lock_tip == null or shop.is_open() or is_staging():
		return
	if lock_tip.get_global_rect().has_point(p) and (lock_tip.is_shown() or lock_tip.just_closed()):
		return
	if p.y < 190.0 or shop_button.get_global_rect().has_point(p):
		return
	var wp := get_canvas_transform().affine_inverse() * p
	var c := WorldData.pos_to_cell(wp)
	# a fingertip covers a couple of tiles: take the nearest locked tile around the tap
	var best := Vector2i(-1, -1)
	var bd := INF
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var n := c + Vector2i(dx, dy)
			if EconLockOverlay.is_locked(Game.world, n, Game.dig_tier) and not frontier.is_hidden(n):
				var d := WorldData.cell_to_pos(n).distance_squared_to(wp)
				if d < bd:
					bd = d
					best = n
	if best.x >= 0:
		var t := Game.world.get_tile(best)
		lock_tip.show_at(WorldData.cell_to_pos(best), EconLockTip.tile_name(t), Tiles.tier(t))
	elif frontier.is_hidden(c):
		lock_tip.show_at(wp, "", Game.dig_tier + 1)
	else:
		lock_tip.hide_tip()

func _deposit_fx(ant: Node, res: String, amount: int, credit: bool) -> void:
	fx.on_deposit(ant, res, amount, credit)
	_first_banked(res)

## The first load of a new resource gets a callout (together with the load landing).
func _first_banked(res: String) -> void:
	if not _known_res.has(res):
		_known_res[res] = true
		# callout lands together with the first load
		get_tree().create_timer(EconDepositFx.HOP_T).timeout.connect(func() -> void:
			toast.show_toast("First %s banked!" % str(EconIcons.LABEL.get(res, res)).to_lower(), res, EconIcons.color(res), 2.0, true))

func _on_event(kind: String, data: Dictionary) -> void:
	match kind:
		"deposit":
			if data.get("deferred", false):
				return # our own deposit, juice already running
			_deposit_fx(data.get("ant"), str(data.get("res", "")), int(data.get("amount", 0)), false)
		"stash_moved":
			if data.get("first", false):
				toast.show_toast("Shorter trips: haulers now drop loads near the dig, and they count at once", "check", UiColors.GOLD, 3.5, true)
		"dig_rejected":
			var c: Vector2i = data.get("cell", Vector2i(-1, -1))
			var tier := Tiles.tier(Game.world.get_tile(c))
			if tier <= Game.dig_tier or tier >= 99:
				return
			lock_fx.hit(c)
			_last_reject = c
			var layer := str(EconGoal.LAYER.get(tier, "hard rock"))
			_toast_once("%s%s: needs %s" % [layer.left(1).to_upper(), layer.substr(1), EconUpgrades.tier_name(tier)], "lock", EconLockOverlay.tier_color(tier), 8.0)

func _toast_once(text: String, kind: String, col: Color, gap: float) -> void:
	if _time - float(_toast_times.get(text, -100.0)) < gap:
		return
	_toast_times[text] = _time
	toast.show_toast(text, kind, col)

func _on_purchased(id: String) -> void:
	toast.dismiss_prefix("Need ")
	for l: String in EconGoal.LAYER.values():
		toast.dismiss_prefix(l.left(1).to_upper() + l.substr(1))
	if id == "mandibles":
		shop.close_after(0.4) # get out of the way: the breakthrough plays in the world
	elif id == "brood":
		toast.show_toast("+%d workers hatching" % EconUpgrades.BROOD_COUNT, "up", UiColors.GOOD)
	elif id in ["lanterns", "pumps", "nursery", "armour"] and EconGoal.late_goal.is_valid():
		pass   # the game's deep-game layer (SliceLateGame) says what the purchase did
	else:
		toast.show_toast("%s %s" % [EconUpgrades.title(id), EconDraw.roman(Game.level(id))], "up", UiColors.GOOD)

## The card itself shakes and spells out what is missing (EconShopCard.deny_text); a toast would sit
## under the sheet and pop up stale after it closes.
func _on_denied(_id: String, _missing: Dictionary) -> void:
	toast.dismiss_prefix("Need ")

## Any tier increase (shop or elsewhere) arms the breakthrough; it is staged once the shop is closed.
func _on_upgrade_bought(_id: String) -> void:
	if Game.dig_tier <= _known_tier:
		return
	var old := _known_tier
	_known_tier = Game.dig_tier
	# every tier is staged the same way: find the gate (the first tile of the new layer on the colony's
	# way into the ground it opens), crack it, burn the veil off what lies beyond and name it
	var hint := _reveal_origin()
	var pv := frontier.preview(Game.dig_tier, hint)
	var origin := hint
	if pv.get("gate", Vector2i(-1, -1)).x >= 0:
		origin = WorldData.cell_to_pos(pv.gate)
	elif _last_reject.x >= 0 and Tiles.tier(Game.world.get_tile(_last_reject)) == Game.dig_tier:
		origin = WorldData.cell_to_pos(_last_reject)
	var n := lock_fx.reveal(old, Game.dig_tier, origin, frontier.is_sealed)
	var summary := frontier.prepare(Game.dig_tier, hint)
	if int(summary.cells) == 0:
		summary = _unlocked_summary(Game.dig_tier, origin)
	goal.set_gate(Game.dig_tier, summary.get("gate", Vector2i(-1, -1)), int(summary.get("earth", 0)))
	_pending_reveal = {"tier": Game.dig_tier, "origin": origin, "count": n, "summary": summary}
	if not shop.is_open() and not shop.visible:
		_fire_reveal()
	else:
		stage.hold(true)   # lock input while the shop slides away; the reveal starts when it's gone
		shop.close_after(0.4)

func _on_shop_closed() -> void:
	if not _pending_reveal.is_empty():
		_fire_reveal()

func _fire_reveal() -> void:
	_staged = _pending_reveal
	_pending_reveal = {}
	toast.dismiss_prefix("")
	stage.play(_staged.origin, _staged.summary, _staged.tier)

## The staged camera arrived at the break: shatter the layer and tell everyone.
func _on_cracked(origin: Vector2) -> void:
	var pr := _staged
	lock_fx.start(origin)
	_quiet_dig_shouts(8.0)
	if not EconRevealStage._framed(pr.summary):
		var nm := EconUpgrades.tier_name(pr.tier)
		toast.show_toast("%s: %s" % [nm, EconUpgrades.desc("mandibles", pr.tier)], "check", EconLockOverlay.tier_color(pr.tier), 2.6, true)
	Game.emit_event("breakthrough", pr)

## The staged crack + reveal card already are the breakthrough: keep the dig piece's world-space
## "BREAKTHROUGH!" shout (fired when a once-rejected tile finally breaks) from piling onto the card.
func _quiet_dig_shouts(secs: float) -> void:
	var d: Variant = DigFx.instance
	if d == null or not is_instance_valid(d) or not ("breakthrough_callouts" in d):
		return
	var was: bool = d.breakthrough_callouts
	if not was:
		return
	d.breakthrough_callouts = false
	get_tree().create_timer(secs).timeout.connect(func() -> void:
		if is_instance_valid(d):
			d.breakthrough_callouts = true)

## Nothing sealed opens at this tier: the card lists what the colony can now bite in the ground it
## already sees (e.g. amber nodules), framed around those tiles.
func _unlocked_summary(tier: int, origin: Vector2) -> Dictionary:
	var out := {"cells": 0, "rect": Rect2i(), "res": {}, "locked": {}, "depth": 0.0, "unlocked": true,
		"gate": Vector2i(-1, -1), "earth": 0}
	var w := Game.world
	var rect := Rect2i()
	var have := false
	var rows := 0.0
	var n := 0
	for i in w.tiles.size():
		var t := w.tiles[i]
		if Tiles.tier(t) != tier or Tiles.hp(t) == INF or not Tiles.DROP.has(t):
			continue
		var c := Vector2i(i % w.width, i / w.width)
		if frontier.is_sealed(c):
			continue
		var res: String = Tiles.DROP[t][0]
		out.res[res] = int(out.res.get(res, 0)) + 1
		if WorldData.cell_to_pos(c).distance_to(origin) < 600.0:
			rect = rect.expand(c) if have else Rect2i(c, Vector2i.ONE)
			have = true
			rows += c.y
			n += 1
	out.rect = rect
	out.depth = rows / maxf(n, 1.0)
	return out

## Wave starts where the colony was last blocked (if on screen), else the view centre.
func _reveal_origin() -> Vector2:
	var xf := get_canvas_transform().affine_inverse()
	var vr := get_viewport_rect()
	var view := Rect2(xf * vr.position, (xf * vr.end) - (xf * vr.position))
	if _last_reject.x >= 0:
		var p := WorldData.cell_to_pos(_last_reject)
		if view.has_point(p) or reveal_at_reject:
			return p
	if reveal_at_reject and reveal_fallback.x >= 0:
		return reveal_fallback
	return view.get_center()
