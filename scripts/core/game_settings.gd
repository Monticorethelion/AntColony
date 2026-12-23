class_name GameSettings
## Player settings that outlive a run, kept in user://settings.cfg:
##   tutorials  the Queen's tips on or off (returning players switch them off in Menu > Settings)
##   seen       tip ids already shown (a tip never repeats unless the player asks to replay them)
##   speed      game speed preset (index into SPEEDS)
##   sound      sound effects on or off
##   vibration  short buzzes on a PERFECT bite and on breakthroughs
##   text_size  0 normal, 1 large (everywhere; small sizes grow most, headings hardly, see fs()), 2 largest
##              (the same, and the whole interface a quarter bigger: small print is half as big again)
##   motion     shake, flashes, pulsing marks, sliding sheets and camera glides (off for players they
##              make uncomfortable: marks hold still, sheets and the camera are there at once)
## At the very first start text_size and motion follow the phone's own font size and "Remove animations".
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
static var text_size := 0
static var own := {}                     ## "text" / "motion" -> true: the player chose it here, so the phone no longer decides
static var large: bool:                  ## larger text, either step
	get: return text_size > 0
	set(on): text_size = 1 if on else 0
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
		_ask_phone()
		return
	sound = bool(cf.get_value("feel", "sound", true))
	vibration = bool(cf.get_value("feel", "vibration", true))
	motion = bool(cf.get_value("feel", "motion", true))
	text_size = clampi(int(cf.get_value("read", "text", 0)), 0, 2)
	for id: String in cf.get_value("read", "own", []):
		own[id] = true
	_ask_phone()
	tutorials = bool(cf.get_value("tutorials", "on", true))
	speed_i = clampi(int(cf.get_value("game", "speed", DEFAULT_SPEED)), 0, SPEEDS.size() - 1)
	var ids: Array = cf.get_value("tutorials", "seen", [])
	seen = {}
	for id in ids:
		seen[str(id)] = true

## Text size and motion follow the phone (Android's font size and "Remove animations") until the player
## picks their own. Anything unexpected leaves things as they are.
static func _ask_phone() -> void:
	if not OS.has_feature("android") or not Engine.has_singleton("AndroidRuntime"):
		return
	var app: Object = Engine.get_singleton("AndroidRuntime").getApplicationContext()
	if app == null:
		return
	var resolver: Object = app.getContentResolver()
	var system: Object = JavaClassWrapper.wrap("android.provider.Settings$System")
	var global: Object = JavaClassWrapper.wrap("android.provider.Settings$Global")
	if resolver == null or system == null or global == null:
		return
	var font: Variant = system.getFloat(resolver, "font_scale", 1.0)
	var anim: Variant = global.getFloat(resolver, "animator_duration_scale", 1.0)
	if font is float and not own.has("text"):
		text_size = 2 if font > 1.35 else (1 if font > 1.1 else 0)
	if anim is float and not own.has("motion"):
		motion = anim > 0.0

## Ask the phone again (back in the game after a trip to Android's settings). True: the text size changed.
static func follow_phone() -> bool:
	var was := text_size
	_ask_phone()
	return text_size != was

static func save() -> void:
	var cf := ConfigFile.new()
	cf.set_value("tutorials", "on", tutorials)
	cf.set_value("tutorials", "seen", seen.keys())
	cf.set_value("game", "speed", speed_i)
	cf.set_value("feel", "sound", sound)
	cf.set_value("feel", "vibration", vibration)
	cf.set_value("feel", "motion", motion)
	cf.set_value("read", "text", text_size)
	cf.set_value("read", "own", own.keys())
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
			own["motion"] = true
	save()

static func set_text(i: int) -> void:
	text_size = clampi(i, 0, 2)
	own["text"] = true
	save()

const TEXT_NAMES: Array[String] = ["Normal", "Large", "Largest"]

## How much bigger the whole interface is drawn (main sets the window's scale by it).
static func zoom() -> float:
	return 1.25 if text_size == 2 else 1.0

## What text meant for reading (messages, tips, cards) gains on top of fs().
static func text_k() -> float:
	return 1.1 if large else 1.0

## The size a text is really drawn (and measured) at: with larger text on, sizes up to 20 grow by a
## fifth, and the gain fades out toward 34, which is big enough as it is.
static func fs(size: int) -> int:
	if not large or size >= 34:
		return size
	return roundi(size * 1.2) if size <= 20 else roundi(24.0 + (size - 20) * 10.0 / 14.0)

## sin(x) for pulsing marks, or 0 (the middle of the pulse) with motion off.
static func wave(x: float) -> float:
	return sin(x) if motion else 0.0

## A loop's place in its cycle (0..1), or its middle with motion off: a ring that grows holds still.
static func beat(x: float) -> float:
	return fmod(x, 1.0) if motion else 0.5

## How far a sheet moves this frame on its way in or out: all the way at once with motion off.
static func slide(step: float) -> float:
	return step if motion else 1.0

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
