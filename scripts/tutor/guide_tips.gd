class_name GuideTips
## What the Queen tells her colony, and when. She runs the colony and pushes it down; the player is her
## jaws. Her voice: few words, certain, always forward; the colony adapts to whatever the deep throws at it.
## What she explains and when. Each tip fires the first time its mechanic matters, once per player
## (GameSettings.seen). Urgent tips (danger right now) jump the queue; calm ones wait their turn.
## Kept short: one idea, what to tap, why it matters.

static func install(g: SliceGuide, m: Node) -> void:
	var none := func() -> Vector2: return Vector2(-1, -1)
	# ---- urgent: something is about to hurt the colony
	g.add_tip("storm",
		"Rain comes. Water seeks the low places, and we are the low places. Seal the nest mouth, or build a Drain cistern and the rain becomes our sugar.",
		func() -> bool:
			if m._storm_far():
				return false
			var si: float = m.seal_status.storm_in.call()
			return si > 0.0 or m.weather.state != FluidWeather.State.CLEAR,
		true, none)
	g.add_tip("raider",
		"A beetle dares to steal from my stores. Tap + on Guard and my children will show it what we are.",
		func() -> bool: return m.raider != null and is_instance_valid(m.raider),
		true, func() -> Vector2: return m.bar.button_center("plus", JobsDef.GUARD))
	g.add_tip("flood",
		"Water is drowning my colony. Tap the flood sign at the bottom left: my diggers will cut a sump and the earth will drink it.",
		func() -> bool: return not m._harm.is_empty(),
		true, func() -> Vector2: return m.water_tools.status_rect.get_center())
	# the first PERFECT! pop: say what it was while it is fresh (waits until the finger lifts)
	var perfect := {"seen": false}
	m.strike.struck.connect(func(_c: Vector2i, _b: bool, p: bool) -> void:
		if p:
			perfect.seen = true)
	g.add_tip("perfect",
		"PERFECT! You struck on the beat. Wait for the ring to close, then tap: a bite on the beat hits twice as hard. Find my rhythm and we sink faster.",
		func() -> bool: return perfect.seen,
		true, none)
	# ---- calm: the core loop, in the order a new player meets it
	g.add_tip("bite",
		"I am your Queen, and you are my jaws. Tap the earth to bite it. Hold your finger down to keep drilling. Down is where we grow.",
		func() -> bool: return m.time > 1.5,
		false, none)
	g.add_tip("crew",
		"My workers follow your tunnel. Diggers widen it, haulers carry the spoil home. Every crumb you break feeds the colony.",
		func() -> bool: return m.strike.broken >= 6,
		false, none)
	g.add_tip("jobs",
		"Idle children are wasted children. The cards below are their tasks: tap + on Dig or Haul and put them to work.",
		func() -> bool: return m.time > 35.0 and m.js.count(JobsDef.IDLE) >= 2,
		false, func() -> Vector2: return m.bar.button_center("plus", JobsDef.HAUL))
	g.add_tip("hard",
		"This rock refuses us. For now. Gather dirt and clay from the walls, and I will grow us stronger Mandibles.",
		func() -> bool: return m._bounced,
		false, none)
	g.add_tip("shop",
		"We have enough. Tap Menu, then Shop: new Mandibles will bite the rock that stopped us. Only the strong go down.",
		func() -> bool: return EconUpgrades.can_buy("mandibles"),
		false, func() -> Vector2: return m.bar.button_center("extra", "menu"))
	g.add_tip("look",
		"Drag to survey my domain, pinch to zoom. DIG FRONT returns you to the tunnel, and NEST brings you home to me.",
		func() -> bool: return m.hud._jump_shown or (m.nest_btn.visible and m.time > 20.0),
		false, none)
	g.add_tip("ore",
		"Ore. Tap a glinting vein to claim all of it. Deeper rock needs harder jaws, and harder jaws need metal.",
		func() -> bool: return m._coach >= m.COACH_ORE,
		false, none)
	g.add_tip("evolve",
		"The colony is ready to change. Menu > Evolve shapes new kinds of children, and in Menu > Brood I lay them. We become what the deep demands.",
		func() -> bool:
			for c in Castes.ORDER:
				if Castes.ui_state(c) == "ready":
					return true
			return false,
		false, func() -> Vector2: return m.bar.button_center("extra", "menu"))
	g.add_tip("depth",
		"The strip on the right marks how deep we are, and the corner map shows all we hold. The heart of the world is far below. We will reach it.",
		func() -> bool: return m.hud.dig_depth() > 28.0,
		false, none)
	g.add_tip("threat",
		"Every layer down here fights back in its own way. The chip above names the danger, and Menu > Build holds our answers. Adapt, then advance.",
		func() -> bool: return ThreatDirector.inst != null and not ThreatDirector.inst.known.is_empty() and not ThreatDirector.inst.is_busy(),
		false, none)
