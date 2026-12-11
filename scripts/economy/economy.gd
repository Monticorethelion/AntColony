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
##            Game.event "breakthrough" {tier, origin, count} when the post-upgrade wave fires (after
##            the shop sheet has closed) - diggers / cameras can react to it.

static var instance: Economy

@export var carve_chambers := true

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

var _setup_done := false
var _known_tier := 0
var _last_reject := Vector2i(-1, -1)
var _toast_times := {}
var _time := 0.0
var _known_res := {} ## resources the colony has ever banked (first deposit of a new one gets a callout)
var _pending_reveal := {} ## {tier, origin, count} waiting for the shop to close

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
	storage = EconStorage.new()
	add_child(storage)
	storage.setup(Game.world, Game.nest_cell, carve_chambers)
	lock_overlay = EconLockOverlay.new()
	add_child(lock_overlay)
	lock_overlay.setup(Game.world)
	lock_fx = EconLockFx.new()
	add_child(lock_fx)
	lock_fx.setup(Game.world, lock_overlay)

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
	toast = EconToast.new()
	ui.add_child(toast)
	shop = EconShop.new()
	ui.add_child(shop)

	shop_button.pressed.connect(func() -> void:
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

func _deposit_fx(ant: Node, res: String, amount: int, credit: bool) -> void:
	fx.on_deposit(ant, res, amount, credit)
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
		"dig_rejected":
			var c: Vector2i = data.get("cell", Vector2i(-1, -1))
			var tier := Tiles.tier(Game.world.get_tile(c))
			if tier <= Game.dig_tier or tier >= 99:
				return
			lock_fx.hit(c)
			_last_reject = c
			_toast_once("Rock band: needs " + EconUpgrades.tier_name(tier), "lock", EconLockOverlay.tier_color(tier), 8.0)

func _toast_once(text: String, kind: String, col: Color, gap: float) -> void:
	if _time - float(_toast_times.get(text, -100.0)) < gap:
		return
	_toast_times[text] = _time
	toast.show_toast(text, kind, col)

func _on_purchased(id: String) -> void:
	toast.dismiss_prefix("Need ")
	toast.dismiss_prefix("Rock band")
	if id == "mandibles":
		shop.close_after(0.4) # get out of the way: the breakthrough plays in the world
	elif id == "brood":
		toast.show_toast("+%d workers hatching" % EconUpgrades.BROOD_COUNT, "up", Color("8fe07a"))
	else:
		toast.show_toast("%s %s" % [EconUpgrades.title(id), EconDraw.roman(Game.level(id))], "up", Color("8fe07a"))

func _on_denied(_id: String, missing: Dictionary) -> void:
	toast.dismiss_prefix("Need ")
	for k: String in missing:
		toast.show_toast("Need %d more %s" % [missing[k], str(EconIcons.LABEL.get(k, k)).to_lower()], k, Color("ff8a70"), 1.4, true)
		break

## Any tier increase (shop or elsewhere) arms the breakthrough; it fires once the shop is closed.
func _on_upgrade_bought(_id: String) -> void:
	if Game.dig_tier <= _known_tier:
		return
	var old := _known_tier
	_known_tier = Game.dig_tier
	var origin := _reveal_origin()
	var n := lock_fx.reveal(old, Game.dig_tier, origin)
	_pending_reveal = {"tier": Game.dig_tier, "origin": origin, "count": n}
	if not shop.is_open():
		_fire_reveal()

func _on_shop_closed() -> void:
	if not _pending_reveal.is_empty():
		_fire_reveal()

func _fire_reveal() -> void:
	var pr := _pending_reveal
	_pending_reveal = {}
	lock_fx.start(pr.origin)
	var nm := EconUpgrades.tier_name(pr.tier)
	toast.show_toast("%s: %s" % [nm, EconUpgrades.desc("mandibles", pr.tier)], "check", EconLockOverlay.tier_color(pr.tier), 2.6, true)
	Game.emit_event("breakthrough", pr)

## Wave starts where the colony was last blocked (if on screen), else the view centre.
func _reveal_origin() -> Vector2:
	var xf := get_canvas_transform().affine_inverse()
	var vr := get_viewport_rect()
	var view := Rect2(xf * vr.position, (xf * vr.end) - (xf * vr.position))
	if _last_reject.x >= 0:
		var p := WorldData.cell_to_pos(_last_reject)
		if view.has_point(p):
			return p
	return view.get_center()
