extends SceneTree
## A vault broken open shows on the small map as the open ground it is, all of it; a shut one reads as earth.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/slice/tests/vault_map_check.gd -- --dev-tier=2
## Runs scenes/main.tscn and digs down and across into the first vault. Ends with "VAULT PASS" or "VAULT FAIL".

const ROW := 66            ## through the first vault

var main: Node
var ok := true

func _initialize() -> void:
	var set: GDScript = load("res://scripts/core/game_settings.gd")
	set._loaded = true            # nobody is here to tap a tip away, and a tip nearly stops the world
	set.tutorials = false
	main = load("res://scenes/main.tscn").instantiate()
	main.visible = false          # nothing to look at: much faster
	root.add_child(main)
	current_scene = main
	_run()

func _run() -> void:
	await _frames(60)
	main.storm_clock = 1.0e9
	var vault: Node2D = main.pockets.breaches[0]
	var earth := {}               # what the map shows while the vault is shut
	for c: Vector2i in vault.cells:
		earth[c] = main.minimap._img.get_pixelv(c)
	for y in range(26, ROW + 1):
		_dig(Vector2i(36, y))
	var x := 37
	while not vault.is_open and x < 70:
		_dig(Vector2i(x, ROW))
		x += 1
	_check("the vault is open", vault.is_open)
	await _frames(60)
	var solid: int = vault.cells.keys().filter(func(c: Vector2i) -> bool:
		return main.minimap._img.get_pixelv(c).get_luminance() <= earth[c].get_luminance() + 0.05).size()
	_check("the map shows it open: %d of its %d tiles still look solid" % [solid, vault.cells.size()], solid == 0)
	print("VAULT ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _dig(c: Vector2i) -> void:
	if main.world.is_solid(c):
		main.world.apply_dig(c, 1.0e6, 99)

func _check(what: String, good: bool) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good

func _frames(n: int) -> void:
	for i in n:
		await process_frame
