class_name BandThreat
extends Node2D
## One band's unique threat (lead-written contract; the THREAT builders fill it in).
## A BandThreat lives under ThreatDirector (scripts/threats/threat_director.gd), which creates one per
## band as the colony first nears that band, calls tick() every frame, and draws its warnings in the world.
##
## Every threat follows the same arc so the player can read it:
##   1. TELEGRAPH  - a visible sign a band ahead of time (sound/visual in the world + one MsgLine HIGH line).
##   2. EVENT      - the threat acts on the colony (it must cost something real but be recoverable).
##   3. ANSWERS    - at least THREE distinct ways to deal with it, from at least two of these kinds:
##        "upgrade" - a Shop upgrade (register in scripts/economy/upgrade_defs.gd, cost paid in local yields)
##        "build"   - something the player places with a tool (register via ThreatDirector.add_build())
##        "caste"   - an evolved caste/trait or a job (Guard, Haul, Dig...) that counters it
##        "tactic"  - a way of digging/playing (e.g. dig around it, flood it, slow down)
##   4. RESOLVED   - a clear "handled" state with feedback (and a small reward for handling it well).
##
## Subclasses set the fields below in _init() and override the hooks they need.

var id := ""                 ## e.g. "resin"
var band_tier := 0           ## which band (1 Rootweave .. 15 Heart) - matches the Mandibles tier that opens it
var title := ""              ## short name shown to the player, e.g. "Resin seeps"
var blurb := ""              ## one line: what it does
var answers: Array = []      ## [{kind: "upgrade"/"build"/"caste"/"tactic", name: "...", how: "one line"}]

var main: Node               ## the main scene (scripts/main.gd): world, sim, js (jobs), econ, cam, strike ...
var world: WorldData
var active := false          ## true while the colony is in/near this band
var handled := false         ## the player has an answer in place

## Called once when created. Find what you need on `main` (read-only where possible).
func setup(_main: Node) -> void:
	main = _main
	world = Game.world

## Every frame while the colony is within reach of the band (ThreatDirector decides).
func tick(_delta: float) -> void:
	pass

## Every frame while the threat sleeps (the colony has dug on far past the band). Start nothing new here:
## only see to the end what was already out when it fell asleep.
func rest(_delta: float) -> void:
	pass

## Rows [top, bottom) this threat cares about (defaults to the band's rows via ThreatDirector).
func rows() -> Vector2i:
	return Vector2i(0, 0)

## One-line status for the threat chip ("" = nothing to show).
func status() -> String:
	return ""

# ------------------------------------------------------------------ optional hooks (framework, THREATS A)
# The director (ThreatDirector.inst) gives every threat these shared helpers:
#   ThreatDirector.announce(self)            first-encounter THREAT CARD (once; call it at the telegraph)
#   ThreatDirector.say(text, pri, col)       one line on the message line, in the threat's colour
#   ThreatDirector.slow(ant, key, speed_k, dig_k)   shared slow / weaken (1.0, 1.0 = clear); restored for you
#   ThreatDirector.add_build(...)            a buildable answer in Menu > Build (see threat_director.gd)
#   ThreatDirector.placed("id")              placed builds of that id: [{id, cell, data}]
#   ThreatDirector.deepest()                 deepest row the colony has dug
#   ThreatDirector.band_rows(tier)           the band's rows [top, bottom]

## Accent colour (threat chip, card border).
func accent() -> Color:
	return Color("ff8a5a")

## A cell the camera glides to when the player taps the threat chip ((-1,-1) = none).
func focus_cell() -> Vector2i:
	return Vector2i(-1, -1)

## The threat's small icon, centred at c, about s px across (chip and card). Default: a warning glyph.
func draw_icon(ci: CanvasItem, c: Vector2, s: float) -> void:
	var col := accent()
	var pts := PackedVector2Array([c + Vector2(0, -s * 0.45), c + Vector2(s * 0.45, s * 0.38), c + Vector2(-s * 0.45, s * 0.38)])
	ci.draw_colored_polygon(pts, col)
	ci.draw_line(c + Vector2(0, -s * 0.15), c + Vector2(0, s * 0.12), Color(0.1, 0.05, 0.02), maxf(2.0, s * 0.09))
	ci.draw_circle(c + Vector2(0, s * 0.26), maxf(1.5, s * 0.05), Color(0.1, 0.05, 0.02))

## Short label on the big on-screen marker over focus_cell() (with its countdown). Default: status().
func marker_text() -> String:
	var s := status()
	if s.length() <= 26:
		return s
	# long: the part before the colon, plus the countdown if there is one ("Puffball swelling 12s")
	var head := s.get_slice(":", 0).strip_edges() if s.contains(":") else s
	var m := RegEx.create_from_string("(\\d+)s\\b").search(s)
	var cd := (" %ss" % m.get_string(1)) if m != null and not head.contains(m.get_string(0)) else ""
	if head.length() + cd.length() > 26:
		head = head.substr(0, 24 - cd.length()).strip_edges() + "..."
	return head + cd

## The ONE short world callout on the marker over focus_cell() (the chip carries the detail, so this
## never repeats status()): the threat's name, plus its countdown when status() has one ("GAS 8s").
## Override for a sharper word ("BEETLE RAID"). Keep it under ~16 characters.
func callout() -> String:
	var head := title.to_upper()
	if head.length() > 16:
		head = head.get_slice(" ", 0)
	var m := RegEx.create_from_string("(\\d+)s\\b").search(status())
	return head + ((" %ss" % m.get_string(1)) if m != null else "")

## Where a build of `build_id` helps: the valid-spot highlights and taps keep within
## ThreatDirector.BUILD_NEAR tiles of one of these cells (default: the threat's focus and the live dig
## front). Return [] when the build's own can_place already says exactly where it goes.
func build_focus(_build_id: String) -> Array:
	var out := []
	var f := focus_cell()
	if f.x >= 0:
		out.append(f)
	if main != null and "_front" in main and main._front.x >= 0:
		out.append(main._front)
	return out

## 0 calm .. 1 urgent: the chip pulses and sorts by this (the most urgent threat owns the chip).
func urgency() -> float:
	return 0.0
