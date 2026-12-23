# Changelog

Gauntlet log: every builder pass, with the critic's verdict, biggest flaw, and what changed.

## Foundation
- Godot 4.6 project, portrait 720x1280, GL Compatibility renderer.
- Core: tile catalogue, world grid with signals, `Game` autoload, screenshot harness, baseline world gen/view/camera.
- GitHub Actions workflow exporting a debug APK (`AntColony-debug-apk`).

## Pass 1 — builders (all six pieces in parallel)
- **dig:** chunk-cached `TerrainView` (procedural textures, rounded tunnel edges, strata shader, fog), crack stages, `DigFx` (dust, chunk bursts, shake, ore sparkle, too-hard rejection), generated SFX, depth HUD with strata names and next-hard-layer marker, designation overlay.
- **ants:** `ColonyAnt` + `AntColony` with MultiMesh shader ants (tripod gait, antennae, mandibles, surface orientation), Catmull-Rom motion, greetings/grooming, GPU pheromone trails, six caste looks.
- **jobs:** Lemmings-style select-job-then-tap-ant control, Dig/Wall/Rally/Clear tools, per-ant state machines with claims, readable overlays, status bubbles.
- **economy:** nest stockpile rooms with growing piles, deposit juice and haul chains, resource HUD, upgrade shop (Mandibles I–III, Strong Jaws, Bigger Loads, Brood), padlocks on locked tiles and a reveal ring after buying, goal banner.
- **fluids:** mass-conserving cellular water sim with momentum and compression, storm weather, smooth water rendering with falls and splashes, Seal / Drain / Gutter tools, flood events and ant-danger queries.
- **evolution:** five castes with evolution tree UI and portraits, brood chamber (egg → larva → pupa → adult), two biomes (Rootweave Loam: sugar + fungus; Rustvein Caverns: iron), tended fungus gardens.
- **core fix (lead):** walkability now counts diagonal solid neighbours and nav allows diagonal steps, so ants can wrap around tunnel lips (two builders hit this).

### Pass 1 — critic verdicts
| piece | verdict | score | biggest flaw |
|---|---|---|---|
| dig | NOT YET | 4/10 | No progression loop: ore is never hauled or banked, upgrade button is free, so the breakthrough isn't earned. |
| ants | NOT YET | 4/10 | Ants float mid-air and sprites snap between pre-drawn angles instead of turning smoothly; gait unreadable. |
| jobs | NOT YET | 4/10 | Nothing pushes back (promised rain never falls, guards have nothing to guard), so setups can't create emergent wins. |
| economy | NOT YET | 5/10 | The post-purchase breakthrough barely happens; the rock band isn't legible as a layer before buying. |
| fluids | NOT YET | 5/10 | Surface water humps and tilts instead of levelling quickly; ledge spills draw as floating slabs. |
| evolution | NOT YET | 5/10 | Deeper biome looks like plain grey stone despite its label; biomes lack signature formations. |
- **lead fix:** camera can no longer zoom out past the world width (two critics found a black void on pinch-out); pinch baseline resets when a finger lifts.

## Pass 2 — builders (fixing each critic's biggest flaw)
- **dig:** real haul → bank → paid upgrade → breakthrough loop (dig crew + haulers via `Economy.deposit`, cost card greyed until affordable); unreachable marks shown in blue with a toast; distinct strata looks with lighter fog; heavier bites, chunk bursts, hit-stop; uses `ColonyAnt`; explicit MARK/ERASE/PAN toggle.
- **ants:** one continuously rotating top-down ant (no sprite swaps), tripod gait tied to distance, ants hug floors/walls/ceilings, crowd separation, subtle smoothed forager trails, faster busier colony, demo uses `TerrainView`.
- **jobs:** "Storm Night" scenario: real rain via FluidSim floods the nest, an original scrap-beetle raider attacks; wall + spillway + guards save the colony with a visible result card; label declutter pass, inspect card, idle reasons on job cards, parallel digging, real `ColonyAnt`s.
- **economy:** continuous locked rock band with hatching and badges; breakthrough plays in the world after the sheet closes (shock ring, cracks, camera push, diggers smash in, first stone hauled up); single source of truth for counts; merged popups; bigger growing heaps; cleaner shop cards and HUD.
- **fluids:** pressure levelling pass so surfaces go flat; continuous spill ribbons with foam and splashes; full-cross-section seals with preview; readable Slope troughs with flow chevrons; visible drain vortex; ponds soak away; reasons on invalid taps.
- **evolution:** biomes own the whole depth (Rootweave Loam / Rustvein Caverns / Amberdeep Hollows) with GPU terrain shader, wavy transitions, signature formations and ambient life; 13-node tree with consistent states; strong caste colours; close-up hatch; brood UI fixes; slimmer banner, Clay slot.

### Pass 2 — critic verdicts
| piece | verdict | score | biggest flaw |
|---|---|---|---|
| dig | NOT YET | 5/10 | Breakthrough is a non-event (no cavity revealed, four messages compete) and the loop stalls after it. |
| ants | NOT YET | 5/10 | Ants pass through each other; mixed caste colours make the colony read as overlapping multicoloured sprites. |
| jobs | NOT YET | 6/10 | At one-screen zoom you can't read what each ant is doing; jobs shown only as 5 px dots. |
| economy | NOT YET | 6/10 | The breakthrough opens an empty, already-visible dark room; nothing new is revealed. |
| fluids | NOT YET | 5/10 | Settled water doesn't wake when neighbours drain; pockets stand as walls of water beside an empty shaft. |
| evolution | NOT YET | 5/10 | Brood chamber payoff is weak: see-through cocoons, no crack/emerge moment, new soldier walks through pupae. |

## Pass 3 — builders (final pass)
- **dig:** breakthrough is one dominant moment: the slate breaks into a hidden, lit crystal cave (roof collapse, light rays, single caption); cave ore feeds Mandibles II, which then cracks amber; multi-load haulers clear the backlog; headline "DUG DEPTH"; distinct strata palettes; feedback on every failed tap; card relaid out.
- **ants:** one species palette, castes by size and head shape; opaque bodies; no-overlap rule with queueing, antenna greetings, sidesteps and climbing over; stop-go gait rhythm; scent-dot trails that strengthen into amber highways; queen chamber as the colony's heart.
- **jobs:** jobs readable at one-screen zoom (bigger ants, job-colour rims, always-on job badges, per-job props and poses, ants spread out); no-orders soft-lock fixed with COLONY LOST; outcomes from simulated consequences with stars; brood rescue as an alternative plan; air meter for drowning; staged beetle fight where guard count matters.
- **economy:** ground past a locked layer hidden under a veil; buying burns it away to reveal a new layer with ore seams and a "New ground opened" card; staging lives in game code; full bank stays in the HUD; smaller deposit popups, bigger heaps; locked-band tooltip with a shortcut into the shop.
- **fluids:** water beside draining space now pours in (dam-break and pocket-drain selftests); heavy flow drawn as a full column; fake spikes removed; drains draw as a funnel; slope catches the full stream; live HUD counts.
- **evolution:** real brood chamber (niches, visible queen, opaque cocoons that crack, peel and release a pale adult that darkens), camera follows the soldier to its post where it throws back a raider; organic biome formations; tree with exclusive tier-III forks and better hit-testing.

### Pass 3 — critic verdicts (final; no piece reached WOW, stopped per the 3-pass rule)
| piece | verdict | score | what's blocking it |
|---|---|---|---|
| dig | NOT YET | 5/10 | Progression stops after the first cave: deeper strata are barren, next gate is ~9 m away, only one upgrade axis. |
| ants | NOT YET | 5/10 | Busy spots still pile into overlapping, floating heaps; trails read as scattered dots, not routes. |
| jobs | NOT YET | 5/10 | Obvious plan (do what the banner says) gets 3 stars; the clever plan scores worse; ants unreadable at default zoom. |
| economy | NOT YET | 6/10 | Breakthrough only lands in autoplay: shop can open over the cinematic and the hand-play camera hides the new ground. |
| fluids | NOT YET | 6/10 | Water in a full shaft renders as a different navy material and flickers to waterfall; slopes can be placed uselessly; surface lake never goes away. |
| evolution | NOT YET | 5/10 | The new soldier's payoff is weak (no strike, Shield Head never shown); Rustvein doesn't show iron/clay; terrain blurs when zoomed. |

## Integration — vertical slice (scenes/main.tscn)
- One world: Rootweave Loam from the surface to the first deep layer (Rustvein hall), built by `SliceWorld` on top of `Biomes.generate`: starter nest + brood chamber, rock band with a hidden crystal cave, iron seams and pebble beds, amber band, ore glints in every layer.
- One renderer (dig `TerrainView` + `DigFx`, cracks, fog, DUG DEPTH), one ant system (`ColonyAnt` driven by `JobsBrain`, castes via `Castes.apply`), one HUD (resources, goal banner, depth, toasts, job/tool bar, Menu → Shop / Evolve / Brood / Water tools).
- Economy deposits, shop and frontier reveal (input blocked during the reveal, camera ends on the new ground); storms on a timer with a mild first shower and soak-away; raider beetles after the first upgrade; queen replaces workers below 10 ants.
- Performance: biome decor batched (draw calls ~2,700 → ~1,500 at the nest view).
- `--autoplay` scenario for critics covering mark → haul → Mandibles I → breakthrough → storm → evolve/raise.

### Final gauntlet — whole game (main.tscn, played by hand ~40k frames + autoplay)
- **Verdict:** NOT YET, 5/10. Digging & progression 5, ant control 5, fluids 4, ant look & feel 4, own hooks 4.
- **Biggest flaw:** by hand the loop stalls after Mandibles I: a hauling jam (150+ loose pickups) and a single crowded dig face keep stone short of Mandibles II for 13+ minutes, so amber, castes and the deep layer are never reached.
- **Strong:** clear first screen and coach line, Mandibles I at ~85 s, satisfying breakthrough into the crystal cave, polished Shop/Evolve/Brood screens, no script errors across ~40k frames.
- **Other bugs found:** Menu → Water tools taps through to the world; unreachable marks silently ignored; "+ Guard" with no idle ants does nothing silently; goal banner stuck after the breakthrough; inspector card never closes; storms draw the surface as a floating lake.

## Integration fix pass — hand-play stall and gauntlet bugs
- **Hauling jam fixed:** haulers fetch what the next Mandibles still needs first. Surplus dirt and clay left lying for 40 s gets packed into the floor. Diggers waiting at a full face help clear nearby spoil when hauling is the bottleneck. Bigger Loads I/II now cost dirt and clay (cheap, early), and haulers scoop up same-type spoil within 3.5 tiles. Mandibles II costs 14 iron, 30 stone, 6 fiber.
- **Bottleneck hints** in the hint pill: "N loose: add haulers or buy Bigger Loads", "Face full: mark a wider face…", "Marks out of reach…". The rain warning now comes before every other hint.
- **Unreachable marks:** marks that no tunnel reaches, either directly or through other marks, get a grey-violet dashed tint. The Dig card shows "N unreachable", and a toast fires when a stroke lays some. Diggers skip them.
- **Tap a vein:** with the Mark tool, a single tap on ore, root, pebbles or fungus marks the whole clump (up to 30 tiles). A drag never does.
- **Menu taps are consumed:** the raw touch behind a menu tap never reaches the world, and a water tool only fires on a tap that began with the tool already active.
- **"+" with nobody idle** moves an ant from the largest other job and says so. The queen replaces every lost ant, up to the roster's peak.
- **Goal banner** completes "Smash into the rock band" at the breakthrough and "…amber seams" once through the seam. The inspector card closes on any non-Look tap and after 12 s.
- **Storms:** open ground soaks up most of the rain while it falls (`FluidSim.rain_soak`), so rain on the surface is a thin film that runs to the openings instead of filling the sky as a sea.
- **Cave ore pops:** `SliceOreHighlight` gives exposed ore a bright rim, a glow and twinkling nuggets.
- **Pacing bot:** `-- --pacing-bot [--pacing-lazy]`, off by default, no cheats. Run 5: Mandibles I 1:27, breakthrough 1:46, Mandibles II 4:25, deep layer 4:39, first caste 5:31. The lazy run, keeping the opening job split and never digging over to a vein: Mandibles II 4:13, deep layer 4:34.
- Dev aids for screenshots: `--cam-cell=x,y`, `--cam-zoom=z`, `--storm-at=s`.

## Pass 4 — builders (extra round 1 of up to 3, requested by Monti)
- **dig:** shared `DigDeposits` gives every stratum its own ore pockets, richer and worth more with depth (also used by the main game's world); ore halos visible through fog; in-world "NEEDS MANDIBLES N" gate tags; demo is now a ladder with a gate at every boundary; Strong Jaws as a second upgrade axis; subtler mark hatch and clearer cracks; camera follows the dig front, DIG FRONT button.
- **ants:** ants held to surfaces (floating 38 → 0 per sample), two-way lanes, queues and walk-overs instead of heaps, reserved resting/feeding spots, continuous glowing trails, zoomed-out contrast rim, food rush; crowd metric tool (`--crowd-metric`).
- **jobs:** Storm Night redesigned as a puzzle: no starting dirt, a second inlet so the obvious wall floods the brood, several distinct 3-star plans; banner hints at threats not answers; briefing and retry; badge grouping, fewer labels, one raider status line; builder logistics fixes used by the main game.
- **economy:** input locked during the reveal (shop and Menu included); camera ends framing the new ground and next barrier; one count everywhere; deny feedback on the card; thinned lock badges.
- **fluids:** water drawn per connected body with depth-from-surface colour, so a flooded shaft matches its tunnels, with hysteresis against flicker; drains have finite soak tanks and can't go on open ground; slopes snap to floors with a flow preview; ponds soak away faster.
- **evolution:** Shield Head payoff staged at close zoom (plug, thud, snap, flip); caste traits now act in the main game (Shield Head bounces raiders, divers can't drown); Rustvein shows banded iron veins and pale clay lenses; sharper terrain at high zoom; tree layout fixes.

### Pass 4 — critic verdicts
| piece | verdict | score | biggest flaw |
|---|---|---|---|
| dig | NOT YET | 5/10 | Progression is a tiny diorama: each upgrade opens one thin band a few rows down; never a real descent. |
| ants | NOT YET | 5/10 | Crowds still read as stacked cutouts (workers drawn across the queen, piles at brood and shaft). |
| jobs | NOT YET | 5/10 | The trap that punishes the obvious plan is a nearly invisible 1 px trickle; clever plans earn nothing extra over brute force. |
| economy | NOT YET | 4/10 | No steady income: buying Bigger Loads first soft-locks the demo; dirt/clay income stops after Mandibles I. |
| fluids | NOT YET | 6/10 | The slope never visibly diverts water, and confirming its placement is confusing; two water looks in the main game. |
| evolution | NOT YET | 6/10 | Biomes are painted backdrops: their resources are never mined or hauled, so biome → resource → caste is only text. |

## Pass 5 — builders (extra round 2)
- **dig:** demo is a real descent (29 m world; loam → slate shelf → crystal cave → 9 m of Ochre Clayrun → amber crust → Slatebone Deeps → gneiss); soft earth slumps in cascades so the front plunges; gauge rolls "+9.0 m OPEN" on each upgrade; gold sweep no longer washes out the breakthrough; stale padlocks and clipped callouts fixed.
- **ants:** ants redrawn side-on (ant-farm glass view) with feet on surfaces and tapered legs; back/front draw layers so ants pass behind the queen and brood; queen's court attendants; trophallaxis; no more climbing over; trail bug fixed (stamps were dropped on unrendered ticks), so trails are continuous lines.
- **jobs:** Storm Night's trap is visible before the storm (glistening crack, damp stain, drips); "BROOD DROWNING" alarm; third star needs a lean crew (≤4) and no fighting, so the clever moat plan is the only perfect night; job-coloured abdomens; fast-forward button; result card wraps.
- **economy:** always-on income in the demo (tunnelers, smarter haulers using carry capacity); no purchase order can strand you; band smashed in one go; crisp veil burn and tile-shaped seam highlights; income check script for the main game.
- **fluids:** slope works live during the storm and visibly turns the waterfall into a side tunnel; same-spot second tap confirms; bigger plank and clearer preview; steady single-sheet waterfalls; dam-break surge foam; more even water colour in the main game.
- **evolution:** biomes pay out (`BiomeYield`: specialty ore ×2 inside its biome, also in the main game); demo dig sites with crews that chip, haul and fly resources to the HUD; "saving for" goal pill; Soldier reachable early (sugar + fungus); brood taps queue with feedback.

### Pass 5 — critic verdicts
| piece | verdict | score | biggest flaw |
|---|---|---|---|
| dig | NOT YET | 4/10 | Digging has no felt weight and isn't in the player's hands; pace collapses after the first plunge; main game hauls only 8/20 dirt in 60 s. |
| ants | NOT YET | 4/10 | At play zoom the colony is sparse brown specks; up close ants still fuse/pass through each other; trails look like UI outlines. |
| jobs | NOT YET | 5/10 | Haul and Guard act as standby modes: assigned ants visibly do nothing until a trigger, so the plan isn't seen being carried out. |
| economy | NOT YET | 5/10 | Loop ends after the first upgrade: Mandibles II opens nothing, amber never dug, Mandibles III soft-locked. |
| fluids | NOT YET | 5/10 | In the main game a flood clears itself in ~10 s by uniform "evaporation", so the player's fixes don't matter. |
| evolution | NOT YET | 5/10 | The trait payoff is a canned cutscene the player has no part in; shield barely visible; camera lock hides the biome crews. |

## Pass 6 — builders (extra round 3, last; focused on the real game)
- **dig:** player strike: tap the dig face and your own jaws bite the tile (energy pips, timing ring for PERFECT double hits, thud + shake scaled to hardness, TOO HARD clank on gated rock); every tile break splits into textured quarters; DIG FRONT jump button in main; "HAULED IN" cash-in tally; demo Mandibles card only sold at the wall.
- **ants:** dark ants with a light rim readable at play zoom; per-caste colours; 16 background nest-life ants in main (surface foragers, brood nurses, gallery workers); mint scent-bead trails; faster recruit rush to dropped food; 3-pass separation; queen court and egg heap reworked.
- **jobs:** Haul and Guard are real orders (tap card, then an ant or a spot to plant a flag; haulers carry at once, guards form a posted line); cards say what ants are doing; idle ants help haul; "mark earth to dig" nudges; mark drags paint 2-wide tunnels; Mandibles I reachable in ~1–1.5 min by hand; raider no longer self-solves on a flood.
- **economy:** every Mandibles tier stages its own reveal at the real gate (crack, veil burn, reveal card, smash-through, new heap); "Dig down to the amber seam – N tiles to go" goal with pointer; cards show what they open; unaffordable cards shake and list the shortfall; next tier slides in after purchase; costs re-tuned (Mandibles I 14 dirt / 4 clay).
- **fluids:** main-game evaporation hack removed; water flows to natural sumps at low points and soaks away slowly (~2 min for the mild first storm); flooded food heaps spoil; first-storm 45 s warning with a seal coach; drain rate/tank labels and a flood status chip; water drawn inside the brood dome; one preview-confirm tap rule for every tool, removal needs a confirm; fixed a ripple NaN that hid pooled water.
- **evolution:** Shield Head is playable in main: tap the soldier, tap a tunnel, a large chitin plate locks across it and a real raider party piles up and is routed; no camera lock ("Watch hatch" opt-in); costs read "Need 10 more sugar"; HUD pins the next evolution's currencies; sugar/iron art redone.
- **lead:** shortened the Menu > Evolve subtitle so it no longer clips.

### Pass 6 — critic verdicts (critics weighted the real game, main.tscn, at least as heavily as the demos)
| piece | verdict | score | biggest flaw |
|---|---|---|---|
| dig | NOT YET | 5/10 | Descent in main is slow (3.7 m after ~140 s); the player's tap-to-bite is far faster than the colony but the UI steers you to mark-and-wait; bites hidden under ants and badges. |
| ants | NOT YET | 4/10 | In main the colony reads as ~10–15 job badges, not ants; thin dark bodies on dark soil; HUD leaves a narrow band of world. Demo much stronger. |
| jobs | NOT YET | 5/10 | Main game is a +/- counter grind with no setups: 1-wide faces queue diggers, coach points at the wrong lever. Storm Night demo near the bar (~7). |
| economy | NOT YET | 6/10 | The cash-in and crash-through moments in main are buried under overlapping toasts, panels and chips; banking happens off-screen. |
| fluids | NOT YET | 5/10 | In main the brood dome's water sits ~3 tiles below the connected shaft's level (clipped overlay); storm barely visible at play framing. Demo strong. |
| evolution | NOT YET | 5/10 | Evolved castes change nothing in main: Dig/Guard "+" pick the nearest worker regardless of caste, and hatched specialists idle. Demo ~7. |

**After 3 extra passes (6 total), no piece reached WOW.** Common blocker across every critic: the real game's screen is overloaded (stacked "mark earth to dig" labels, toasts over the depth panel, job badges over every ant), so the strong demo moments don't come through in main.tscn.

## Final whole-game gauntlet (after pass 6)
**NOT YET, 4/10.** Biggest flaw: the colony only moves while the player keeps painting tiles, so a normal player sees long stalls (by hand: nothing changed from 3:20 to 6:00 after the cave breakthrough, 7 of 14 ants resting; the lazy pacing bot runs out of things to do after 7:34). Great = idle ants explore and forage on their own, ore next to tunnels pulls diggers automatically, and the next goal is always one obvious drag away. Other notes: storm warning asks you to tap the nest mouth while the camera is parked deep after a reveal; top-of-screen clutter (tags, toasts, biome card); job control is counts, not tactics. Strongest parts: fluids in the open cave, the shop, the evolution tree, and the crystal-cave breakthrough.

## Rework round 1 — the real game (Monti's plan after pass 6)
Focus moved from the six demos to scenes/main.tscn. Four builders in parallel:
- **player drill:** tap or hold the dig face to bite down (hold bites every 0.7 s; PERFECT taps carry force into 2 more soft tiles); ants widen and haul behind your bore; camera follows the dig front; NEST button; coach teaches the drill first; Mandibles I 10 dirt + 4 clay.
- **self-running colony:** new JobsPlanner gives ants their own work: mine ore next to tunnels, widen 1-wide shafts, dig short side galleries, forage surface crumbs. Idle ants rotate through haul/forage/dig-help/patrol. No more per-ant tags or job badges; jobs show as body tint. Dig/Guard/Haul "+" prefer the matching caste and hatched specialists take their job.
- **clean screen:** one message line (MsgLine) with priorities and holds during big moments; all toasts routed through it; slim top bar with the goal and depth inside it; compact bottom panel; world gets ~940 of 1280 px; same resource icons everywhere; Menu sub-lines no longer clip.
- **bigger map:** 72x480 tiles (was 60x96) with five biome bands (Rootweave, Rustvein, Amberdeep, Sporelight Grottoes, Cinder Mantle) behind Mandibles I–V gates; 9 sealed hollows plus the Heart of the Earth at the bottom; flooded caves deeper down; corner minimap (tap to jump); chunk eviction and scan limits keep frame time ~5–9 ms headless.
Checks: main and all demos free of script errors; pacing bot Mandibles I 1:17, II 4:10, Rustvein 4:38 (bot also clears all five gates in a 25-minute run).

### Rework round 1 — critic: NOT YET, 5/10 (up from 4)
Biggest flaw: the loop stopped dead at the Amberdeep gate (Mandibles III cost 40 stone; Rustvein yields almost none), 3–7 min stalls by hand. Also: hauling backlog past 300 loose; ants invisible deep; flood panel always on. Opening 0–5 min judged genuinely good; hands-off colony stayed alive.

## Rework round 2 — fixes
- **economy + hauling:** each Mandibles price is paid mostly in what the layer above its gate yields (II iron/stone/fiber, III iron/clay/amber, IV amber/stone/iron, V fungus/fiber/amber); goal bar now covers IV and V, with a "where to find it" hint; haulers only fetch spoil the store still wants, surplus is packed into the floor; a dig-front stash (leaf mat + lift line) banks loads near the front once you're deep; stranded marks clear themselves; cut-off ants recover. Hand driver biting straight down passes every gate with waits of 63 s or less.
- **presentation:** a dig-front crew of ants follows the player's bore so the work site is never empty; deep ore speckle buried in rock is calmed so ants and open veins read; camera drifts to working ants after 7 s hands-off; floods are quiet (a small icon only while water hurts brood/food/ants; tap it to go there); the Seal tool glides to the nest mouth and back; goal-row layout fixes.

### Rework round 2 — critic: NOT YET, 5/10
Biggest flaw: mid/late game shrinks to holding a finger on one flooded 1-tile bore in a dark screen ("Dig flooded" from 5:30 to 15:00; straight blue column never drains); hands-off the dig stalled (Idle 12 of 21) and the camera sat on an empty shaft. Also: shop maxed by ~13 min with 400 iron / 200 amber unspendable; deep bands mostly darkness; Seal tool tap removed an existing seal before a storm; HUD stacking (layer card over the dig face). Pacing and economy gates now flow.

## Rework round 3 — fixes (last)
- **deep water:** a sealed colony stays dry; the deep earth drinks (seepage grows with depth); a flooded bore drains in ~20–50 s, or ~10 s after tapping "Dig flooded: tap to drain" (a sump pocket is cut beside the bore, also automatic after 12 s); darker natural deep-water palette; seal removal is now hold-then-tap, never part of the Seal flow; SEALED/OPEN tag on the nest mouth and a storm strip in the top bar ("nest mouth OPEN: tap to seal").
- **colony:** the colony sinks, widens (to 3) and cuts side tunnels and small chambers at the front by itself; spare idle ants are staffed to Haul/Dig every 4 s; lost ants are replaced with a message and the card flashes "N drowned"; diggers flee water sooner; ants deep down glow faintly and are drawn larger; idle camera glides to the busiest crowd. Hands-off at row 182: colony dug to 197 in 3 min with Idle steady at ~2.
- **late game:** Strong Jaws/Bigger Loads to VI; new Glow Lanterns I–IV (light a biome, faster digging, vault beacons), Bore Pumps I–III, Royal Nursery I–III, Chitin Armour I–III; scrolling shop showing only what's on sale; goal chain after Mandibles V (light the biomes, reach the Heart, open every vault) and a Heart of the Earth ending card; Amberdeep, Sporelight and Cinder Mantle each get their own light (amber lodes, glowing fungi, lava cracks); slim arrival cards; message line waits while menus are open.
Checks: main and all demos free of script errors; pacing bot Mandibles I 0:54, II 2:44, III 4:37.

### Rework round 3 — critic: NOT YET, 6/10 (best score yet)
Biggest flaw: mid-game depth can stall with nothing on screen to restart it (6.0 m from 2:10 to 6:28 and 12.2 m from 11:00 to 15:10 in a hand run): after Shop/Brood/seal visits the camera stays at the nest or surface, held bites near the nest go sideways, and 13 of 14 diggers wait at a full face ("Face full: mark a wider face"). Great = camera returns to the bore after menus, idle diggers auto-extend the last stroke or a one-tap "extend shaft" ghost pulses, depth keeps ticking. Also: first ~6 min strong (heaps, staged reveals, clear storm warning, sealing works); hands-off passed (colony kept digging 6.4 → 11.8 m, ants large and lit); Rustvein art busy and samey; a seal tap on the "neck" hit open ground; Rally tool stays armed with no sign; sugar starves late from brood upkeep.

## Deep world round (Monti: "make it really really deep")
- **deep world:** the world now goes to the core at row 6000 (~590 m), streamed in 128-row chunks ahead of the deepest dig. The first five bands are unchanged; ten new bands follow (Glasswing Geodes, Bonebed Strata, Abyssal Aquifer, Halite Cathedrals, Olivine Mantle, Furnace Seas, Starstone Deeps, Ironfall Reaches, Lodestone Shell, Heart of the Earth), each with its own rock, look, glow, specialty resources, vaults and gate. Mandibles VI–XV are generated, each sold only after reaching the band above. Square-root depth gauge to the core with 50 m ticks, a "deepest ever" record (saved), and milestone callouts. Nav, fluids, frontier and reach update incrementally; ~7 ms/frame at start, 11–14 ms at row 5000 (headless).
- **flow:** after any menu, reveal or seal trip the camera glides back to the dig front; a pulsing "TAP: EXTEND SHAFT" ghost appears after 18 s without new depth; idle diggers sink and widen the bore themselves (first priority); a "BITE: +resource" ring points at the face that pays for the next gate; held drilling turns downward; Rally tool shows it's armed and puts itself away; seal taps snap to the nearest tunnel mouth; forage helps when sugar is low. Hand run: longest stall 81 s (was 213–258 s), 26.4 m at 10:32.
- **deep pacing:** surface to the Heart in ~60 min of bot play (deep bands ~4.5–5 min each, no deep wait over 30 s); deep dig power scales with Jaws and Mandibles tiers (floor so skipping Jaws never walls you); deep costs paid in what the band above yields along the shaft; skipped Jaws/Loads tiers repriced in the current band; windowed nav (fixed 8.5 MB instead of 26 MB, no reallocation hitches); frontier flood starts at the next gate (chunk growth 80–143 ms → 11–30 ms); terrain chunk builds budgeted per frame. Known: memory grows over a 60-min run (not yet traced).
- **water play:** cisterns catch storm rain and feed fungus gardens (sugar and fungus income), so an open mouth over a cistern pays until the tank is full; lakes and aquifers behind rock show damp dripping walls and a breach card (how much will pour in, how much your cisterns can take) before a confirming tap breaks in; colony diggers and drill carry-through never open a lake.
- **terrain art:** readability pass on Rustvein and the other bands (calmer large-scale rock, clearer tunnels and ore).

### Deep world round — critic: NOT YET, 6/10
Biggest flaw: going deeper gets less interesting. Past Rustvein every band plays the same: a 1–2-wide shaft through a dark field with 3–4 ants in view and the same "Smash the X: 0/12" goal; no new hazard, creature, fluid or job. Great = each band brings one new rule or threat answered with jobs, water tools or castes (lava/gas pockets to wall off, a flooded band needing Divers, cavern set-pieces), and 10+ ants visibly working the face. Also: mid-game clay stall hands-off (storm strip hides the goal row); camera moves under a held finger and the reveal tour eats taps; storms have no teeth and the cistern confirm tap became a dig mark; label overlaps (EXTEND SHAFT on TAP TO BITE, NEST over the band label, cramped resource bar). Strong: first ~6 minutes, early surface/nest art, Rustvein glow, Heart look, Evolve/Brood sheets.

## Threats round (Monti: "make each threat unique and have a few ways to solve it")
Every band below the surface now has its own threat (telegraph → event → 3+ answers → resolved), with a first-encounter threat card, a threat chip, and a new Menu > Build sheet (preview, then confirm).
| band | threat | answers |
|---|---|---|
| 2 Rustvein | beetle nests raid the stash | beetle gate (build), guards + rally (job), bite the hive core (tactic), armour (shop) |
| 3 Amberdeep | resin seeps slow ants and set into plugs | drip tray pays amber (build), dig the plug (job), Glow Lanterns II keep it runny (shop) |
| 4 Sporelight | spore blooms sicken ants | pop the puffball (tactic), vent shaft / spore curtain (build), Spore Filters (shop), Nurse/Diver |
| 5 Cinder Mantle | lava breaches | ember door / quench tank (build), water quenches to obsidian (tactic), Ember Carapace (shop) |
| 6 Glasswing | cave-ins in wide halls | prop (build), Shoring (shop), Digger braces (caste), keep spans narrow (tactic) |
| 7 Bonebed | bone mites steal food | sealed larder / pit trap (build), guards (job), Repellent (shop), crack the vault early (tactic) |
| 8 Aquifer | pressure breaches flood the front | bulkhead (build), Bore Pumps (shop), Diver plugs springs (caste), cisterns |
| 9 Halite | brine thirst slows crews and jaws | humidifier (build), Carrier water (caste), Cuticle (shop), drink at pools (tactic) |
| 10 Olivine | gas pockets choke and explode | gas vent (build), Gas Pump (shop), Divers ferry gas (caste), skirt the pocket (tactic) |
| 11 Furnace | heat faints ants; magma tides | cooling vent (build), Heat Shield (shop), Divers resist (caste), avoid wide halls (tactic) |
| 12 Starstone | rock bursts from fast digging | perfect-beat taps (tactic), rock brace (build), Relief Bores (shop), Digger bleeds pressure |
| 13 Ironfall | molten iron rain | iron awning / ingot mold pays iron (build), Ironhide (shop), low ceilings (tactic) |
| 14 Lodestone | magnetic storms scramble paths | pheromone beacon (build), Compass (shop), Carrier/Digger immune (caste) |
| 15 Heart | quakes that echo every earlier threat | quake prop (build), Quake Sense (shop), dig between pulses, all earlier answers |
- **fixes:** camera is pinned while a finger holds the bite (follows after lift); upgrade reveal is ~3 s, any tap skips it and nothing leaks into dig marks; storms escalate (longer, heavier, roof seep spoils food from storm 2, ants caught outside), with a "STAYED DRY!" payoff for prepared colonies; major events are spaced 30 s apart; slim storm strip keeps the goal row visible; label overlaps fixed and compact resource numbers (1.2k).

### Threats round — critic: NOT YET, 6/10
Biggest flaw: a deep threat's telegraph and its answer don't stay in step, and the camera doesn't take you there (Aquifer: chip tap didn't fly to the weeping wall, spring marker tiny in a near-black band, Bulkhead had no valid target once the spring dried, 24 s of nothing to tap). Also: the first storm floods a 1-wide bore and drowns 6 ants before the warning teaches; the Rustvein gate gives "TOO HARD" with no pointer sideways to iron; deep bands too dark on a phone. Strong: early Motherload loop, crisp shop cards, seal flow, beetle nests (best threat).

## Threats round — readability fix pass
- Tapping the threat chip (anywhere on it) or the card's new SHOW ME flies the camera to the live threat; a fixed-size pulsing marker with a countdown (and an edge arrow when off screen) marks the most urgent threat; threat clocks pause while the card or Build sheet is open.
- Placing a build lights every valid spot green, glides to the nearest one if none is in view, and snaps near-miss taps; Bulkheads can be pre-placed on any Aquifer bore wall and brace nearby walls; the Aquifer gush is 6 water/s and visibly fills the bore; longer warnings for cave-ins, tides, magnetic storms and quakes.
- First storm teaches: a big "SEAL THE NEST MOUTH" card with one-tap seal, gentler rain, and the bore bottom acts as a sump during the first two storms.
- When the jaws bounce off a gate, the game rings the nearest vein of the missing resource or points an arrow to it.
- Deep bands brighter (a double texture multiply was crushing dark rock), tunnels stay hollow, water bright blue in dark bands; --dev-bore starts at the bore.

### Threats round — critic after the readability pass: NOT YET, 5/10
Biggest flaw: the screen is too cluttered once threats start (6–9 stacked labels in Rustvein/Amberdeep; "+ this way" hint stuck over toasts; chip and world label repeat the same text; RAIDER tags stack; threat labels and chips draw over the Shop panel; the EXTEND SHAFT ghost draws over NEST and the job cards). Also: deep telegraphs mostly text (gas a faint tint; no card seen); beetle-gate highlights light every tunnel; the surface storm card pops up at 270–457 m; iron piles up unspent (700+) while stone/clay gate buys; 100+ loose pickups in the bot run. Good: beetles (card, SHOW ME, guards charge), early loop, shop cards, strong band art, iron-rain telegraph.

## Threats round — declutter pass
- One alert lane: a WorldLabels arbiter caps world text at 3 labels (threat callout > bite prompt > hints), clamps them between the top bar and the bottom panel, keeps them off the chip, buttons and minimap, and shows one callout per threat (short, not repeating the chip). Raider tags merge ("RAIDER ×N"). Any open sheet or card hides all world labels, chips and markers.
- Hints expire once followed or after 12 s; the EXTEND SHAFT ghost is clipped to the world and skips the buttons; the surface storm card no longer appears when you're deep (the slim strip carries it).
- Build highlights focus on the threat: beetle gates only on the beetles' route; other builds within 12 tiles of the threat or dig front; the camera really glides to found spots.
- Gas clouds are thick and animated with coughing ants; resin telegraphs 2–3× bigger; threat cards can't be wiped by a finger already drilling.
- Iron Smelter build turns spare iron into the stone/clay the next gate needs; left-behind loads far up the old route are credited so the backlog stays at 24–53 (was 50–92).

## Slower pace + Old Pinch's tips (Monti, 2026-12-16)
- **Game speed:** the whole game now runs at 75% of the old speed by default ("Relaxed"), through `Engine.time_scale`. Menu > Settings offers Slow (55%), Relaxed (75%) and Fast (the old 100%). Autoplay and the pacing bot keep full speed so their timings hold. (`scripts/core/game_settings.gd`)
- **Old Pinch, veteran digger:** an in-game guide character with short first-time tips (`scripts/tutor/guide.gd`, list in `guide_tips.gd`). Each tip shows once, the first time its mechanic matters: biting, the crew following, idle ants and job cards, hard rock, buying Mandibles, looking around / DIG FRONT / NEST, ore veins, evolving, the depth gauge and minimap, band threats, and the urgent ones (storm coming, raider beetle, flood). The world nearly freezes while a tip is up; one tap puts it away. Calm tips are at least 12 s apart and wait while any menu, card or gesture is on screen. The first storm's tip comes before the one-tap seal card.
- **Settings:** new Menu > Settings sheet: tips on/off, replay all tips, game speed. Saved in `user://settings.cfg`, so returning players keep tips off. The tip card also has a "Tips off" button.

## The guide becomes the Queen (Monti, 2026-12-16)
- Old Pinch is replaced by **the Queen, mother of the colony**: she runs the colony and drives it down, and the player is her jaws. Every tip is rewritten in her voice (few words, certain, "we adapt, then advance"). New portrait: a glossy crested head, amber eyes, shed-wing stubs. Settings now reads "The Queen's guidance". Tip ids are unchanged, so tips already seen stay seen.
- "BITE: +resource" prompts (and the "this way" arrow) rest 100 s between showings instead of 50 s: half as often.
- The Queen's first tip (biting) now also explains PERFECT: tap again as the ring closes and the bite hits twice as hard. No separate tip, so tutorials stay few.
- Her voice now matches the approved story picks (Monti, 2026-12-19): she calls the player "Right Mandible", her daughters call her "Mother", "you are my jaws" stays, and she has no name yet.

## UI review fixes (2026-12-22)
- **Real screen edges:** HUD, buttons, sheets and the bite area are placed from the actual screen (cutout, tall phones, foldables open and closed) and move when it folds. Bites used to be refused in parts of tall and wide screens.
- **Sheets:** Menu, Brood, Evolve and Settings anchor and centre properly; Brood, Build and Shop say inside the sheet why something can't be bought.
- **Touch and text:** tools, job + and -, NEST, DIG FRONT and the threat chip reach 48 dp with their margins; the job bar's text is 20 units or more.
- **Fewer collisions:** a tool's instruction shows at once; layer names, padlocks, threat rings and the EXTEND SHAFT tag step around each other; threat cards fit their text; Build says which threat each build answers.
- **Back and pause:** Android Back closes sheets, then puts tools away, then pauses, instead of quitting. New pause card, also shown when you leave the app.
- **Settings:** sound, vibration, and screen shake with lightning flashes. With Look on, a tap on an ant picks the ant.
- **Second thoughts:** Undo after a mark, wall or clear stroke; Quit and either-or traits ask twice; hold + or - to move several ants.
- **Explanations:** Help page with every tip and every threat met; "Larger text" switch; resources and the goal line answer a tap; every tool says how it works when picked.
- **Names:** the Build job is now Wall (Build is the menu for threat answers), the shop's Brood Chamber is More Workers, the Drain tool is Cistern like everything it makes.
- **Less drawing:** HUD, sheets, brood room and sky redraw when they change (`RedrawPace`); the world is not drawn under the full-screen Evolve page.
- **Threats:** an Answers button by the chip; BUILD and SHOP rows on the card open that sheet.
- **What is missing:** have/need prices everywhere, with the place to find it; Brood shows time to the hatch; padlocks on the depth strip explain themselves; one X on every sheet.
- **Help** also opens from the pause card and has a Tools tab. Tip cards no longer cover what they point at.
- **Larger text** reaches every screen; **Motion** replaces the screen shake switch and also stops pulses, sliding sheets and camera glides.
- **Lighter:** plants, brood room, ant marks and padlocks go out in one draw call each (`ShapeBatch`; about 1,100 draw calls a frame to 460 in normal play), empty parts don't redraw, standing ants don't search their ground again, 60 fps cap, 20 while paused.
- **One set of colours** (`UiColors`) and one panel and text helper (`EconDraw`) for the interface.
- **Boot splash** with the game's own icon and dark ground; the bottom panel keeps clear of the phone's lower edge.
- **Undo** also for walls, clear strokes, flags and tapped veins.
- **Answers lead somewhere:** each row on a threat card goes to the place it is done (job, tool, sheet) and rings it.
- **Loading screen** with a progress bar: the first picture comes up after 2 to 3 seconds instead of 8 (PC, cold).
- **Faster frames:** ants off screen are not drawn or spaced out, and strips, water and threat marks redraw only when needed.
- **First start** takes over the phone's font size and "Remove animations".
- **Split screen:** the interface is drawn at a size a finger can hit; tall sheets shrink to fit.
- **Text sizes** have names (`UiType`), and the small labels in the world are larger.
- **Text size** in Settings has three steps (Normal, Large, Largest) in place of the Larger text switch; nothing is drawn under 12 sp.
- **Threat cards** always fit on the screen, at every text size; long lines wrap or shorten instead of running off a card.
- **Prices** look the same on every sheet, and shop cards say each thing once.
- **Pause** moved from Settings to the Menu header; Settings scrolls when the window is short.
- **Clearer names:** Idle is now Spare; flags say how many ants will work or hold there; padlocks show the Mandibles they need; a new resource names itself; a threat has one marker.
- **Evolution** scrolls in short windows and shows tree and details side by side in wide ones.
- **Brood:** the green button on a card lays the egg, Undo takes it back, and a locked caste leads to Evolve.
- **One name each:** sheets are titled like the buttons that open them, and every hard layer is called the same in the goal line, tips and locks.
- **Attention:** a bright frame on a job card means "selected"; what needs you is marked on the card's status line.
- **Danger first:** small talk waits while beetles are after the stores, and Guard speaks of beetle nests when the threat sign does.
- **Narrow phones** (360 dp) draw the interface larger, so buttons and text keep their size.
- **Help** is in the Menu header; the goal line is easier to hit; a resource on Evolve says where it lies.
- **Fewer draw calls** for ore, dig marks and digging debris.
- **App icon** in layers (`icons/`), so Android can cut it to the shape of the home screen and tint it.
