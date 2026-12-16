class_name GameSettings
## Player settings that outlive a run, kept in user://settings.cfg:
##   tutorials  Old Pinch's tips on or off (returning players switch them off in Menu > Settings)
##   seen       tip ids already shown (a tip never repeats unless the player asks to replay them)
##   speed      game speed preset (index into SPEEDS)
## The game speed is applied through Engine.time_scale; the guide freezes the world through it too, so
## both go through apply_speed().

const PATH := "user://settings.cfg"
const SPEEDS: Array[float] = [0.55, 0.75, 1.0]
const SPEED_NAMES: Array[String] = ["Slow", "Relaxed", "Fast"]
const DEFAULT_SPEED := 1                 ## Relaxed: the old full speed was too quick to follow
const FREEZE := 0.04                     ## world speed while a tip card is up (near-still, never 0)

static var tutorials := true
static var speed_i := DEFAULT_SPEED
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
	cf.save(PATH)

static func speed() -> float:
	return override_speed if override_speed > 0.0 else SPEEDS[speed_i]

static func apply_speed() -> void:
	Engine.time_scale = FREEZE if frozen else speed()

static func set_speed(i: int) -> void:
	speed_i = clampi(i, 0, SPEEDS.size() - 1)
	apply_speed()
	save()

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
