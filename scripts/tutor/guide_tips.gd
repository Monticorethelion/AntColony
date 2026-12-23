class_name GuideTips
## What the Queen tells her colony, and when. She runs the colony and pushes it down; the player is her
## jaws, her "Right Mandible", and her daughters call her "Mother" (story: docs/DECISIONS.md; no name yet). Her voice: few words, certain, always forward; the colony adapts to whatever the deep throws at it.
## What she explains and when. Each tip fires the first time its mechanic matters, once per player
## (GameSettings.seen). Urgent tips (danger right now) jump the queue; calm ones wait their turn.
## Kept short: one idea, what to tap, why it matters.

static func install(g: SliceGuide, m: Node) -> void:
	var none := func() -> Vector2: return Vector2(-1, -1)
	# ---- urgent: something is about to hurt the colony
	g.add_tip("storm",
		"Rain comes. Water seeks the low places, and we are the low places. Seal the nest mouth, or build a Cistern and the rain becomes our sugar.",
		func() -> bool:
			if m._storm_far():
				return false
			var si: float = m.seal_status.storm_in.call()
			return si > 0.0 or m.weather.state != FluidWeather.State.CLEAR,
		true, none)
	g.add_tip("raider",
		"A beetle dares to steal from my stores. Tap + on Guard and my daughters will show it what we are.",
		func() -> bool: return m.raider != null and is_instance_valid(m.raider),
		true, func() -> Vector2: return m.bar.button_center("plus", JobsDef.GUARD))
	g.add_tip("flood",
		"Water is drowning my colony. Tap the flood sign at the bottom left: my diggers will cut a pit and the earth will drink it.",
		func() -> bool: return str(m._harm.get("tag", "")).begins_with("Dig flooded") and m.water_tools.icon_rect().has_area(),
		true, func() -> Vector2: return m.water_tools.status_rect.get_center())
	# ---- calm: the core loop, in the order a new player meets it
	g.add_tip("bite",
		"You are my jaws now, Right Mandible. Tap the earth to bite, or hold to drill. Tap again as the ring closes: a PERFECT bite hits twice as hard.",
		func() -> bool: return m.time > 1.5,
		false, none)
	g.add_tip("crew",
		"My daughters follow your tunnel. Diggers widen it, haulers carry the spoil home. Every crumb you break feeds the colony.",
		func() -> bool: return m.strike.broken >= 6,
		false, none)
	g.add_tip("jobs",
		"The cards below are my daughters' tasks. The spare ones lend a hand on their own; tap + on Dig or Haul to put more of them where you need them.",
		func() -> bool: return m.time > 35.0 and m.js.count(JobsDef.IDLE) >= 2,
		false, func() -> Vector2: return m.bar.button_center("plus", JobsDef.HAUL))
	g.add_tip("hard",
		"This rock refuses us, Right Mandible. For now. Bring home what the goal line asks for, and I will grow us stronger Mandibles.",
		func() -> bool: return m.time - m._bounced_at < 8.0 and not EconUpgrades.can_buy("mandibles"),
		false, none)
	g.add_tip("shop",
		"We have enough. Tap the goal line at the top, or Menu, then Shop: new Mandibles will bite the rock that stopped us. Only the strong go down.",
		func() -> bool: return EconUpgrades.can_buy("mandibles"),
		false, func() -> Vector2: return m.bar.button_center("extra", "menu"))
	g.add_tip("look",
		"One finger marks earth. Drag with two to survey our domain, pinch to zoom.",
		func() -> bool: return m.hud._jump_shown or (m.nest_btn.visible and m.time > 20.0) or m._long_stroke,
		false, none)
	g.add_tip("front",
		"You have wandered far. Dig front returns you to the tunnel, and Nest brings you home to Mother.",
		func() -> bool: return m.hud._jump_shown,
		false, func() -> Vector2: return m.hud.jump_rect.get_center())
	g.add_tip("ore",
		"Ore. Tap a glinting vein to claim all of it. Deeper rock needs harder jaws, and harder jaws need metal.",
		func() -> bool: return m._coach >= m.COACH_ORE,
		false, none)
	g.add_tip("evolve",
		"The colony is ready to change. Menu > Evolve shapes new kinds of daughters, and in Menu > Brood I lay them. We become what the deep demands.",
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
		"Every layer down here fights back in its own way. This sign names the danger, and Answers beside it shows what stops it. Adapt, then advance.",
		func() -> bool: return ThreatDirector.inst != null and not ThreatDirector.inst.known.is_empty() and not ThreatDirector.inst.is_busy() \
			and ThreatDirector.inst.chip_center().x > 0.0 and not m.cam.is_following(),
		false, func() -> Vector2: return ThreatDirector.inst.chip_center())
