class_name Speech
extends CanvasLayer
## Settings > Read aloud, for players who cannot read the small print. Messages, the Queen's tips and the
## title of every sheet are spoken; and a control says its name on the first tap and works on the second
## (the finger can look round without setting anything off). Taps on the world are not touched.
## The phone's own voice speaks. Godot 4.6 has no TalkBack support on Android, so the game does this itself.

const AGAIN := 8.0        ## seconds a named control stays ready for its second tap
const MARGIN := 8.0       ## a tap just beside a control still means it (the controls take those taps too)

static var _log := OS.get_cmdline_user_args().has("--voice-log")   ## dev aid: print instead of speaking
static var _voice := ""

var m: Node               ## the main scene
var _ring: Control
var _key := ""            ## the control named last
var _rect := Rect2()
var _left := 0.0
var _name := ""
var _look := -1.0         ## seconds until the control that was just used says what changed
var _line := ""
var _page := ""
var _asked := false       ## the last press only asked for a name
var _asked_at := [-1, Vector2.ZERO]   ## frame and place of that press (a touch and its mouse twin arrive together)
var _eaten := {}          ## finger (-1 = mouse) -> true: its press only asked for a name, so its drag and lift are not used either

static func available() -> bool:
	if _log:
		return true
	if not ProjectSettings.get_setting("audio/general/text_to_speech", false) or not DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		return false
	if _voice == "":
		var v := DisplayServer.tts_get_voices_for_language("en")   # (the game's text is English)
		if not v.is_empty():
			_voice = v[0]
	return _voice != ""

## Say it now, over whatever is being said; `wait` lets that finish first.
static func say(text: String, wait := false) -> void:
	if not GameSettings.read_aloud or text == "" or not available():
		return
	text = text.replace("·", ".").replace("→", "to").replace("−", "minus")
	if _log:
		print("VOICE ", text)
		return
	DisplayServer.tts_speak(text, _voice, 80, 1.0, 1.1, 0, not wait)

static func hush() -> void:
	if not _log and available():
		DisplayServer.tts_stop()

func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ring = Control.new()
	_ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring.visible = false
	_ring.draw.connect(func() -> void:
		EconDraw.panel(_ring, _rect.grow(3.0), Color(0, 0, 0, 0), 16, Color(1, 0.96, 0.88), 5))
	add_child(_ring)

func _process(delta: float) -> void:
	if not GameSettings.read_aloud:
		_forget()
		_page = "Settings"   # (the switch is there: turning it on says what it does, not where it is)
		return
	var dt := delta / maxf(Engine.time_scale, 0.001)
	_left -= dt
	if _left <= 0.0:
		_forget()
	var page := _page_text()
	if page != _page:
		_page = page
		_forget()
		say(page)
	if _look > 0.0:
		_look -= dt
		if _look <= 0.0:
			var now := _at(_rect.get_center())
			if not now.is_empty() and now[0] != _name:   # "Dig, 4 ants" is "Dig, 5 ants" now
				_name = now[0]
				say(_name)
	var line := MsgLine.showing()
	if line != _line:
		_line = line
		say(line, true)

func _forget() -> void:
	_key = ""
	_left = 0.0
	_look = -1.0
	_ring.visible = false

func _input(e: InputEvent) -> void:
	if not GameSettings.read_aloud and _eaten.is_empty():
		return
	var touch := e is InputEventScreenTouch
	if not (touch or e is InputEventScreenDrag or e is InputEventMouse):
		return
	var finger: int = -1 if e is InputEventMouse else e.index
	var button: bool = touch or (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT)
	if button and e.pressed:
		var at := [Engine.get_process_frames(), e.position]
		if at != _asked_at:
			_asked_at = at
			_asked = available() and _asks(e.position)
		if _asked:
			_eaten[finger] = true
		else:
			_eaten.erase(finger)
	if _eaten.has(finger):
		get_viewport().set_input_as_handled()
		if button and not e.pressed:
			_eaten.erase(finger)

## True when this tap only names a control.
func _asks(p: Vector2) -> bool:
	var c := _at(p)
	if c.is_empty():
		_left = 0.0
		return false
	var key := str((c[1] as Rect2).position.round())
	if (key == _key or c[0] == _name) and _left > 0.0:   # (some move, some count: either still means the same one)
		_name = c[0]
		_rect = c[1]
		_ring.queue_redraw()
		_left = AGAIN
		_look = 0.35
		return false
	_key = key
	_name = c[0]
	_rect = c[1]
	_left = AGAIN
	_look = -1.0
	_ring.visible = true
	_ring.queue_redraw()
	say(_name)
	return true

# ------------------------------------------------------------------ what is on the screen

## What the sheet or card on top says when it opens ("" = the game itself).
func _page_text() -> String:
	var td := ThreatDirector.inst
	if Economy.is_staging():
		return ""
	if m.settings.is_open():
		return "Settings"
	if m.guide.showing():
		return "The Queen: " + str(m.guide._cur.text)
	if td != null and td._card != null:
		var out := "New threat: %s. %s Ways to answer it: " % [td._card.title, td._card.blurb]
		for a: Dictionary in td._card.answers:
			out += "%s. " % a.get("name", a.get("how", ""))
		return out
	if td != null and td._sheet:
		return "Build. Threat answers and colony works. Tap above the list to close it."
	if m.tree.is_shown():
		return "Evolution"
	if m.sheet.visible:
		return "Brood chamber. Choose a caste for the queen to raise."
	if m.econ.shop.is_open():
		return "Colony upgrades"
	if m.menu.is_open():
		return "Colony menu. Tap outside it to close it."
	if m.storm_prompt.showing():
		return "Rain will run down the open nest mouth into your tunnels. Seal it first!"
	if m.econ.lock_tip.is_shown():
		return "%s. %s" % [m.econ.lock_tip._title if m.econ.lock_tip._title != "" else "Uncharted ground, sealed off", m.econ.lock_tip._need_line()[0]]
	return ""

## [name, rect] of the control under p, or [] where there is none.
func _at(p: Vector2) -> Array:
	var all := _controls(p)
	for margin: float in [0.0, MARGIN]:
		for c: Array in all:
			var r: Rect2 = c[1]
			if r.has_area() and r.grow(margin).has_point(p):
				return c
	return []

## Every control on the screen: [name, rect]. A new control needs a line here.
func _controls(p: Vector2) -> Array:
	var out: Array = []
	var td := ThreatDirector.inst
	if Economy.is_staging() or (m.late._end_shown and not m.late._end_closing):   # any tap goes on
		return out
	if m.settings.is_open():
		var s: SliceSettings = m.settings
		var rs := s._rects()
		out.append(["The Queen's guidance, %s. Short tutorials, first time only" % _on(GameSettings.tutorials), rs.tips])
		out.append(["Read aloud, %s. One tap names it, two taps use it" % _on(GameSettings.read_aloud), rs.aloud])
		out.append(["Replay all tips", rs.replay])
		for i in GameSettings.SPEEDS.size():
			out.append(["Game speed: %s%s" % [GameSettings.SPEED_NAMES[i], ", chosen" if i == GameSettings.speed_i else ""], rs["speed%d" % i]])
		out.append(["Done", rs.close])
	elif m.guide.showing():
		out.append(["Got it", m.guide._got_rect()])
		out.append(["Tips off", m.guide._off_rect()])
	elif td != null and td._card != null:
		var r: Rect2 = td._card_rect(td._card)
		out.append(["Show me", td._card_show_rect(r)])
		out.append(["Got it", td._card_ok_rect(r)])
		var lay := td._card_layout(td._card, r.size.x)
		var y: float = r.position.y + 166.0 + lay.blurb.size() * 32.0   # (as ThreatDirector._draw_card() stacks them)
		for q: Dictionary in lay.rows:
			var h: float = 48.0 + q.lines.size() * 26.0
			out.append(["%s. %s" % [q.a.get("name", ""), " ".join(q.lines)], Rect2(r.position.x + 20.0, y, r.size.x - 40.0, h)])
			y += h
	elif td != null and td._sheet:
		var ids := td._sheet_ids()
		for i in ids.size():
			var b: Dictionary = ThreatDirector.BUILDS[ids[i]]
			out.append(["%s. %s, %s" % [b.label, b.desc, _price(b.cost)], td._row_rect(i).intersection(td._list_rect())])
	elif m.tree.is_shown():
		var t: EvolutionTree = m.tree
		out.append(["Close", t.close_button.get_global_rect()])
		out.append([t.evolve_button.text, t.evolve_button.get_global_rect()])
		var id := t._hit(p - t.global_position)   # the tree itself finds the node nearest to the finger
		if id != "":
			var rad := Vector2.ONE * (t._radius(id) + 40.0)
			out.append(["%s, %s" % [Castes.display_name(id), str(EvolutionTree.STATE_TAG[Castes.ui_state(id)]).to_lower()], Rect2(t.node_center(id) - rad, rad * 2.0)])
	elif m.sheet.visible:
		out.append(["Close", m.sheet.close_button.get_global_rect()])
		for i in Castes.ORDER.size():
			var id: String = Castes.ORDER[i]
			out.append(["%s, %s" % [Castes.display_name(id), _price(Castes.brood_cost(id)) if Castes.is_unlocked(id) else "locked: evolve it first"], m.sheet.card_rect(i)])
	elif m.econ.shop.is_open():
		var sh: EconShop = m.econ.shop
		out.append(["Close", sh._x_rect()])
		for id in sh._shown:
			var c: EconShopCard = sh.cards[id]
			var list := sh._clip.get_global_rect()   # (cards scrolled out of the list are not there)
			var what := EconUpgrades.title(id)
			if EconUpgrades.is_maxed(id):
				out.append([what + ", fully upgraded", c.get_global_rect().intersection(list)])
				continue
			what += " %s, " % EconDraw.roman(Game.level(id) + 1)
			if EconUpgrades.is_open(id):
				what += _price(EconUpgrades.next_cost(id))
			else:
				var why := EconUpgrades.held_why(id)
				what += why if why != "" else "sold once you own %s" % EconUpgrades.tier_name(EconUpgrades.needs_mandibles(id))
			out.append(["Buy " + what, Rect2(c.global_position + c.buy_rect().position, c.buy_rect().size).intersection(list)])
			out.append(["%s. %s" % [what, EconUpgrades.desc(id, Game.level(id) + 1)], c.get_global_rect().intersection(list)])
	elif m.menu.is_open():
		for id in SliceMenu.IDS:
			out.append(["%s. %s" % [SliceMenu.NAMES[id], m.menu.info.get(id, {}).get("sub", "")], m.menu.button_rect(id)])
	else:
		if m.storm_prompt._a > 0.9 and m.storm_prompt.is_visible_in_tree():
			out.append(["Seal the nest mouth", m.storm_prompt._btn()])
			out.append(["Later", m.storm_prompt._x()])
		if m.econ.lock_tip.is_shown():
			out.append(["Open upgrades", m.econ.lock_tip._btn_global()])
		if td != null and td._arm != "":
			out.append(["Stop placing %s" % ThreatDirector.BUILDS[td._arm].label, td._x_rect()])
		elif td != null and td._chip_threat() != null:
			var threat := td._chip_threat()
			out.append(["%s: show me" % threat.status(), td._chip_hit()])
			out.append(["%s: show me" % threat.title, td._arrow_r])
		var posts := m.js.get_parent().get_node_or_null("ShieldPosts") as ShieldPosts
		if posts != null and posts.ui != null:   # (posting a Shield Head soldier)
			var pb := posts.ui._buttons()
			for id: String in pb:
				out.append(["Cancel" if id == "cancel" else "Stand down", pb[id]])
		if m.nest_btn.visible:
			out.append(["Nest: back to the nest", m.nest_btn.get_global_rect()])
		if m.hud._jump_shown:
			out.append(["Dig front: back to the tunnel", m.hud.jump_rect])
		out.append(["%s: show me" % m.water_tools._harm.get("tag", "Flood"), m.water_tools.icon_rect()])
		out.append(["Map of the colony", m.minimap.get_global_rect()])
		if m.seal_status.strip_on():
			var sealed: bool = m.seal_status._is_sealed() and not m.seal_status._leaking()
			out.append(["Storm: the nest mouth is sealed" if sealed else "Storm: the nest is open, tap to seal", m.seal_status.strip_rect])
		var bank: EconHud = m.econ.hud
		var res_w := bank._slot_w(bank.visible_res().size())
		for res in bank.visible_res():
			out.append(["%s, %d" % [EconIcons.LABEL.get(res, res), Game.get_res(res)], Rect2(float(bank._x.get(res, 0.0)), 0.0, res_w, bank.bar_h)])
		out.append(["Goal: %s" % m.econ.goal.spoken(), m.econ.goal.row])
		out.append(["Dug %.1f metres deep" % Strata.meters(m.hud.dig_depth()), m.hud.panel_rect])
		for h: Dictionary in m.bar._hits:
			out.append([m.bar.spoken(h), Rect2(m.bar.global_position + h.rect.position, h.rect.size)])
	return out

func _on(on: bool) -> String:
	return "on" if on else "off"

func _price(cost: Dictionary) -> String:
	var need: Array[String] = []
	for k: String in cost:
		need.append("%d %s, have %d" % [cost[k], str(EconIcons.LABEL.get(k, k)).to_lower(), Game.get_res(k)])
	return "costs " + ", ".join(need)
