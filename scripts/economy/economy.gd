class_name Economy
extends Node2D
## Economy piece root: nest stockpiles, deposit juice, resource HUD, goal banner, upgrade shop and
## lock/reveal feedback. Drop it into a scene after the world view (so ants drawn later appear in
## front of the heaps). It finds the world via Game.world and sets itself up as soon as it exists.
##
## Integration API:
##   Economy.deposit(ant, res, amount)  - hauler hands in a load (adds resources + juice)
##   Economy.drop_cell_for(res)         - floor cell next to that resource's heap, for haulers
##   listens: Game.event "deposit" {ant,res,amount}, "dig_rejected" {cell}; Game.upgrade_bought
##   emits:   Game.event "spawn_ants" {count} (Brood Chamber)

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
var _last_reject_time := -100.0
var _toast_times := {}
var _time := 0.0
var _known_res := {} ## resources the colony has ever banked (first deposit of a new one gets a callout)

## A hauler hands in `amount` of `res`: adds it to the colony and fires the deposit event (juice).
static func deposit(ant: Node, res: String, amount: int) -> void:
	if amount <= 0:
		return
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
	hud = EconHud.new()
	ui.add_child(hud)
	goal = EconGoal.new()
	ui.add_child(goal)
	shop_button = EconShopButton.new()
	ui.add_child(shop_button)
	toast = EconToast.new()
	ui.add_child(toast)
	fx = EconDepositFx.new()
	ui.add_child(fx)
	fx.setup(storage, hud)
	shop = EconShop.new()
	ui.add_child(shop)

	shop_button.pressed.connect(shop.open)
	shop.purchased.connect(_on_purchased)
	shop.denied.connect(_on_denied)
	Game.event.connect(_on_event)
	Game.upgrade_bought.connect(_on_upgrade_bought)

func _process(delta: float) -> void:
	_time += delta
	if not _setup_done and Game.world != null:
		setup()

func _on_event(kind: String, data: Dictionary) -> void:
	match kind:
		"deposit":
			var res := str(data.get("res", ""))
			fx.on_deposit(data.get("ant"), res, int(data.get("amount", 0)))
			if not _known_res.has(res):
				_known_res[res] = true
				toast.show_toast("New resource: %s!" % EconIcons.LABEL.get(res, res), res, EconIcons.color(res), 2.2, true)
		"dig_rejected":
			var c: Vector2i = data.get("cell", Vector2i(-1, -1))
			var tier := Tiles.tier(Game.world.get_tile(c))
			if tier <= Game.dig_tier or tier >= 99:
				return
			lock_fx.hit(c)
			_last_reject = c
			_last_reject_time = _time
			_toast_once("Needs " + EconUpgrades.tier_name(tier), "lock", EconLockOverlay.tier_color(tier), 6.0)

func _toast_once(text: String, kind: String, col: Color, gap: float) -> void:
	if _time - float(_toast_times.get(text, -100.0)) < gap:
		return
	_toast_times[text] = _time
	toast.show_toast(text, kind, col)

func _on_purchased(id: String) -> void:
	if id == "mandibles":
		shop.close_after(0.7) # get out of the way so the reveal is seen
	elif id == "brood":
		toast.show_toast("+%d workers hatching" % EconUpgrades.BROOD_COUNT, "up", Color("8fe07a"))
	else:
		toast.show_toast("%s %s" % [EconUpgrades.title(id), EconDraw.roman(Game.level(id))], "up", Color("8fe07a"))

func _on_denied(_id: String, missing: Dictionary) -> void:
	for k: String in missing:
		toast.show_toast("Need %d more %s" % [missing[k], k], k, Color("ff8a70"), 1.6)
		break

## Any source of a tier increase (shop or elsewhere) triggers the reveal of what just opened.
func _on_upgrade_bought(_id: String) -> void:
	if Game.dig_tier <= _known_tier:
		return
	var old := _known_tier
	_known_tier = Game.dig_tier
	var origin := _reveal_origin()
	var delay := 0.85 if shop.is_open() else 0.15
	var n := lock_fx.reveal(old, Game.dig_tier, origin, delay)
	toast.dismiss_prefix("Needs ")
	var nm := EconUpgrades.tier_name(Game.dig_tier)
	var col := EconLockOverlay.tier_color(Game.dig_tier)
	get_tree().create_timer(delay).timeout.connect(func() -> void:
		var msg := "%s: %d tiles opened up!" % [nm, n] if n > 0 else "%s: %s" % [nm, EconUpgrades.desc("mandibles", Game.dig_tier)]
		toast.show_toast(msg, "check", col, 2.4))

## Wave starts where the colony was last blocked (if recent and on screen), else the view centre.
func _reveal_origin() -> Vector2:
	var xf := get_canvas_transform().affine_inverse()
	var vr := get_viewport_rect()
	var view := Rect2(xf * vr.position, (xf * vr.end) - (xf * vr.position))
	if _last_reject.x >= 0:
		var p := WorldData.cell_to_pos(_last_reject)
		if view.has_point(p):
			return p
	return view.get_center()
