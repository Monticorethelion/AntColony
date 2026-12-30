class_name CThreat
extends BandThreat
## What the deep threats of bands 11-15 share: the band's rows, the approach (telegraph 60 rows ahead,
## then the event once the dig front is in the band), stunned ants, the build spot rule and the reward.

var phase := 0                 ## 0 far, 1 telegraph shown, 2 event (in the band)
var resolved := false
var _key := ""                 ## this threat's name in ThreatDirector.slow
var _gate := 0                 ## the band's first row (its gate) and last row
var _last := 0
var _t := 0.0
var _calm_t := 0.0
var _stunned := {}             ## Ant -> seconds left

func setup(m: Node) -> void:
	super.setup(m)
	var r := CThreatKit.band_rows(band_tier)
	_gate = r.x
	_last = r.y
	CThreatIcons.register()

func _exit_tree() -> void:
	CThreatKit.clear_key(main, _key)

func focus_cell() -> Vector2i:
	return CThreatKit.front(main)

func _in_band(c: Vector2i) -> bool:
	return c.y >= _gate + 2 and c.y <= _last

func _can_build(c: Vector2i) -> String:
	return CThreatKit.build_spot(world, c, Vector2i(_gate - 10, SliceDeepBands.CORE_BOTTOM))

## Moves the phase on as the dig front `f` comes near (says `text`) and enters; true as it enters.
func _approach(f: Vector2i, text: String, col: Color, end := _last) -> bool:
	if phase == 0 and f.y >= _gate - 60 and f.y < end:
		phase = 1
		ThreatDirector.announce(self)
		MsgLine.say(text, MsgLine.HIGH, 3.6, col, "info")
	if phase <= 1 and _in_band(f):
		phase = 2
		return true
	return false

func _tick_stunned(delta: float) -> void:
	for a in _stunned.keys():
		if not is_instance_valid(a):
			_stunned.erase(a)
			continue
		_stunned[a] = float(_stunned[a]) - delta
		if float(_stunned[a]) <= 0.0:
			_stunned.erase(a)
			CThreatKit.slow(a, _key)

func _resolve(reward: Dictionary, text: String) -> void:
	resolved = true
	for id2: String in reward:
		Game.add_res(id2, reward[id2])
	MsgLine.say(text, MsgLine.HIGH, 3.6, Color("9be07e"), "check")
	CThreatKit.sfx(main, "chime", 1.0, 0.0)
