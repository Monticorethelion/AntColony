extends SceneTree
## Main-game income check: no purchase order may strand the colony.
##   godot --headless --fixed-fps 60 --path . -s res://scripts/economy/tests/income_check.gd -- \
##       --order=loads,jaws,brood,mandibles --secs=360
## Runs scenes/main.tscn with a pacing-bot style player that buys in that order, prints dirt/clay
## and total banked per 30 s, and ends with "INCOME PASS" if every window after the first minute
## banked something (and dirt/clay kept coming while Mandibles I was still unbought), else "INCOME FAIL".


var main: Node
var bot: Node
var secs := 360.0

func _initialize() -> void:
	var order: Array[String] = ["loads", "jaws", "brood", "mandibles"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--order="):
			order.assign(a.substr(8).split(","))
		elif a.begins_with("--secs="):
			secs = float(a.substr(7))
	var set: GDScript = load("res://scripts/core/game_settings.gd")
	set._loaded = true            # nobody is here to tap a tip away, and a tip nearly stops the world
	set.tutorials = false
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	bot = load("res://scripts/economy/tests/income_bot.gd").new()
	bot.order = order
	main.add_child(bot)
	bot.start(main)
	print("INCOME order=%s" % ",".join(order))

func _process(_delta: float) -> bool:
	if main == null or float(main.time) < secs:
		return false
	var game: Node = root.get_node("Game")
	var ok := true
	for w: Dictionary in bot.windows:
		if w.t <= 60.0:
			continue
		if w.all <= 0:
			ok = false
		if int(game.level("mandibles")) == 0 and w.earth <= 0:
			ok = false
	print("INCOME %s after %ds, upgrades %s" % ["PASS" if ok else "FAIL", int(secs), str(game.upgrades)])
	return true
