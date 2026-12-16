class_name GuideTips
## What Old Pinch explains and when. Each tip fires the first time its mechanic matters, once per player
## (GameSettings.seen). Urgent tips (danger right now) jump the queue; calm ones wait their turn.
## Kept short: one idea, what to tap, why it matters.

static func install(g: SliceGuide, m: Node) -> void:
	var none := func() -> Vector2: return Vector2(-1, -1)
	# ---- urgent: something is about to hurt the colony
	g.add_tip("storm",
		"Smell that? Rain is coming, and water runs downhill into your nest. Seal the nest mouth to keep it out, or build a Drain cistern to turn rain into sugar.",
		func() -> bool:
			if m._storm_far():
				return false
			var si: float = m.seal_status.storm_in.call()
			return si > 0.0 or m.weather.state != FluidWeather.State.CLEAR,
		true, none)
	g.add_tip("raider",
		"A beetle raider! It steals from your food stores. Tap + on the Guard card to send ants to fight it off.",
		func() -> bool: return m.raider != null and is_instance_valid(m.raider),
		true, func() -> Vector2: return m.bar.button_center("plus", JobsDef.GUARD))
	g.add_tip("flood",
		"Water is hurting the colony. Tap the flood sign at the bottom left and your diggers cut a sump to drain it away.",
		func() -> bool: return not m._harm.is_empty(),
		true, func() -> Vector2: return m.water_tools.status_rect.get_center())
	# ---- calm: the core loop, in the order a new player meets it
	g.add_tip("bite",
		"I'm Old Pinch, and I've dug deeper than any ant alive. Tap the earth to bite it with your jaws. Hold your finger down to keep drilling.",
		func() -> bool: return m.time > 1.5,
		false, none)
	g.add_tip("crew",
		"See them coming? Your workers follow your tunnel. Diggers widen it, haulers carry the spoil home, and spoil is what you spend.",
		func() -> bool: return m.strike.broken >= 6,
		false, none)
	g.add_tip("jobs",
		"Idle ants are wasted ants. The cards below are jobs: tap + on Dig or Haul to put more ants to work.",
		func() -> bool: return m.time > 35.0 and m.js.count(JobsDef.IDLE) >= 2,
		false, func() -> Vector2: return m.bar.button_center("plus", JobsDef.HAUL))
	g.add_tip("hard",
		"Clang! That rock is too hard for your jaws. Bite sideways through dirt and clay to gather what you need, then buy stronger Mandibles.",
		func() -> bool: return m._bounced,
		false, none)
	g.add_tip("shop",
		"New Mandibles are ready! Tap Menu, then Shop. Stronger jaws bite harder rock, and that is the only way down.",
		func() -> bool: return EconUpgrades.can_buy("mandibles"),
		false, func() -> Vector2: return m.bar.button_center("extra", "menu"))
	g.add_tip("look",
		"Drag to look around, pinch to zoom. Lost? DIG FRONT flies you back to your tunnel and NEST takes you home.",
		func() -> bool: return m.hud._jump_shown or (m.nest_btn.visible and m.time > 20.0),
		false, none)
	g.add_tip("ore",
		"Ore! Tap a glinting vein to mark the whole thing for your diggers. The deeper Mandibles need ore, not just dirt.",
		func() -> bool: return m._coach >= m.COACH_ORE,
		false, none)
	g.add_tip("evolve",
		"Your colony is ready to evolve. Menu > Evolve unlocks new castes like soldiers, then Menu > Brood raises them.",
		func() -> bool:
			for c in Castes.ORDER:
				if Castes.ui_state(c) == "ready":
					return true
			return false,
		false, func() -> Vector2: return m.bar.button_center("extra", "menu"))
	g.add_tip("depth",
		"The strip on the right edge is your depth gauge, and the corner map shows the whole colony. The core is a long way down. Keep going.",
		func() -> bool: return m.hud.dig_depth() > 28.0,
		false, none)
	g.add_tip("threat",
		"Every band down here has its own danger. The chip up top tracks it, and Menu > Build holds the answers. Prepare before you dig in.",
		func() -> bool: return ThreatDirector.inst != null and not ThreatDirector.inst.known.is_empty() and not ThreatDirector.inst.is_busy(),
		false, none)
