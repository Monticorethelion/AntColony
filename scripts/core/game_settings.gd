class_name GameSettings
## Player settings that outlive a run, kept in user://settings.cfg:
##   tutorials  the Queen's tips on or off (returning players switch them off in Menu > Settings)
##   seen       tip ids already shown (a tip never repeats unless the player asks to replay them)
##   speed      game speed preset (index into SPEEDS)
##   sound      sound effects on or off
##   vibration  short buzzes on a PERFECT bite and on breakthroughs
##   large      larger text in messages, tips, help and threat cards
##   motion     screen shake and lightning flashes (off for players they make uncomfortable)
## The game speed is applied through Engine.time_scale; the guide freezes the world through it too, so
## both go through apply_speed().

const PATH := "user://settings.cfg"
const SPEEDS: Array[float] = [0.55, 0.75, 1.0]
const SPEED_NAMES: Array[String] = ["Slow", "Relaxed", "Fast"]
const DEFAULT_SPEED := 1                 ## Relaxed: the old full speed was too quick to follow
const FREEZE := 0.04                     ## world speed while a tip card is up (near-still, never 0)

static var tutorials := true
static var speed_i := DEFAULT_SPEED
static var sound := true
static var vibration := true
static var motion := true
static var large := false
static var seen := {}                    ## tip id -> true
static var frozen := false               ## a tip card holds the world still
static var override_speed := -1.0        ## scripted runs (autoplay, pacing bot) keep their own speed
static var _loaded := false

static func load_settings() -> void:
	if _loaded:
		return
	_loaded = true
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	sound = bool(cf.get_value("feel", "sound", true))
	vibration = bool(cf.get_value("feel", "vibration", true))
	motion = bool(cf.get_value("feel", "motion", true))
	large = bool(cf.get_value("read", "large", false))
	tutorials = bool(cf.get_value("tutorials", "on", true))
	speed_i = clampi(int(cf.get_value("game", "speed", DEFAULT_SPEED)), 0, SPEEDS.size() - 1)
	var ids: Array = cf.get_value("tutorials", "seen", [])
	seen = {}
	for id in ids:
		seen[str(id)] = true

static func save() -> void:
	var cf := ConfigFile.new()
	cf.set_value("tutorials", "on", tutorials)
	cf.set_value("tutorials", "seen", seen.keys())
	cf.set_value("game", "speed", speed_i)
	cf.set_value("feel", "sound", sound)
	cf.set_value("feel", "vibration", vibration)
	cf.set_value("feel", "motion", motion)
	cf.set_value("read", "large", large)
	cf.save(PATH)

static func speed() -> float:
	return override_speed if override_speed > 0.0 else SPEEDS[speed_i]

static func apply_speed() -> void:
	Engine.time_scale = FREEZE if frozen else speed()

static func set_speed(i: int) -> void:
	speed_i = clampi(i, 0, SPEEDS.size() - 1)
	apply_speed()
	save()

## Mute or unmute everything the game plays.
static func apply_sound() -> void:
	AudioServer.set_bus_mute(0, not sound)

## Flip one of the switches ("sound", "vibration", "motion") and remember it.
static func toggle(id: String) -> void:
	match id:
		"sound":
			sound = not sound
			apply_sound()
		"vibration":
			vibration = not vibration
			buzz(40)
		"motion":
			motion = not motion
		"large":
			large = not large
	save()

## How much bigger the text meant for reading is drawn.
static func text_k() -> float:
	return 1.25 if large else 1.0

## Break a text into lines no wider than w.
static func wrap(text: String, fs: int, w: float) -> Array[String]:
	var out: Array[String] = []
	var line := ""
	for word in text.split(" "):
		var t := word if line == "" else line + " " + word
		if line != "" and EconDraw.text_width(t, fs) > w:
			out.append(line)
			line = word
		else:
			line = t
	if line != "":
		out.append(line)
	return out

## A short vibration, for things worth feeling. Does nothing when switched off or on a PC.
static func buzz(ms: int) -> void:
	if vibration and OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)

static func set_tutorials(on: bool) -> void:
	tutorials = on
	save()

static func mark_seen(id: String) -> void:
	seen[id] = true
	save()

static func replay_tips() -> void:
	seen = {}
	tutorials = true
	save()
