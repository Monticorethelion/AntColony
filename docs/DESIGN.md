# Design: how Ant Colony works now

The game as it is on `main` today. History is in [CHANGELOG.md](../CHANGELOG.md); why things are this way is in
[DECISIONS.md](DECISIONS.md); anything unbuilt or unapproved is in [BACKLOG.md](BACKLOG.md).

## The game in one paragraph

A 2D portrait Android game. You are the colony's jaws: you bite and drill the dig face yourself while the colony runs
itself behind you, widening, hauling and building. You dig from the surface through 15 bands to the Heart of the Earth
at row 6,000 (about 590 m, roughly 60 minutes of play). Each band is behind a Mandibles gate paid for with what the band
above yields, and each band below the surface has its own threat with several ways to answer it.

## Controls and screen

- **Bite:** tap the dig face to bite a tile; hold to drill (a bite every 0.7 s, held drilling turns downward). Tap again
  as the timing ring closes for a PERFECT bite, which hits twice as hard and carries force into 2 more soft tiles. Rock
  above your Mandibles tier clanks TOO HARD and points you to the resource you're missing.
- **Camera:** drag with two fingers to pan, pinch to zoom. One finger pans only while the Look tool is on; with Mark on
  it paints dig marks. The camera follows the dig front, stays pinned while a finger holds a bite,
  and glides back to the front after menus. Dig front and Nest buttons jump there; the corner minimap jumps on tap.
- **Job cards** (bottom panel): Dig, Haul, Wall, Guard, Spare with + / − counts (hold to repeat). Jobs show as body tint,
  not badges. Haul and Guard can be planted on a spot as flags; planting
  one says how many ants will work or hold there.
- **Undo:** after a mark, wall or clear stroke, a flag or a tapped vein, an Undo button stands above the panel for a few
  seconds (`SliceUndo`).
- **Top bar:** a tap on a resource says what it is and where to find it; a tap on the goal line opens the Shop (`TopBarTaps`).
  A resource shows its name for a moment when it first appears. A tap on a padlock on the depth strip names the layer and the Mandibles it needs (`StripTaps`).
- **Look:** a tap on an ant picks it and shows what it is doing; a tap on bare rock still bites.
- **Menu:** Shop, Evolve, Brood, Water tools, Build, Settings.
- **Back and pause:** Android Back closes the open sheet, then puts an armed job or tool away, then opens the pause card.
  Pause sits in the Menu header, and leaving the app pauses. The pause card opens Help and Settings and comes back
  after them. It says whether the colony is kept when you quit, and Quit asks twice. So does an either-or trait in Evolve, which can't be undone.
- **Screen shapes:** the page is 720x1280 and grows taller or wider to fill the screen, so UI is placed from the real
  edges (`main.gd` `_layout()`, run again on every resize or fold), below the camera cutout; the bottom panel stays clear
  of what the phone keeps at the lower edge. Sheets sit on the bottom edge and all close with the same X, top right.
- **Prices:** every sheet shows them as have/need pills (`EconIcons.price()`), and a refusal says where the missing resource comes from
  (`TopBarTaps.where()`). Brood shows growth and the seconds left to the hatch.
- **Touch and text sizes:** 84 units is 48 dp on a normal phone; buttons are at least that with their hit margin.
  Text is never drawn below 21 units (12 sp). Settings > Text size has Normal, Large and Largest (`GameSettings.fs()`);
  text that must fit a box shrinks no further than `EconDraw.least()`, then wraps or loses its last part;
  Largest also draws the whole interface a quarter bigger (`zoom()`), so a page is 576 units wide there. Sizes have names
  (`UiType`). Lines that must stay on one line shrink to their room (`EconDraw.fit()`), but not below that floor.
- **Colours and drawing:** interface colours come from `UiColors`, one name per meaning, and corner sizes from `UiShape`
  (thin bar, tag, card, sheet, round ends), which also holds the width where sheets and the bottom panel stop growing; panels, buttons and text are drawn
  by `EconDraw` (`UiKit` adds chips and baseline text). Many small plain shapes go out as one draw call with `ShapeBatch`;
  parts that show nothing, or change slowly, redraw through `RedrawPace`. While the Shop or Settings is up, one still picture
  stands in for the dimmed world (`_take_still()` in `main.gd`); the colony itself goes on.
- **One message at a time:** a message line (`MsgLine`) with priorities, and at most 3 world labels at once
  (`WorldLabels`: threat callout, then bite prompt, then hints). Any open sheet hides world labels. An instruction for the
  tool you just picked goes ahead of older messages; only a newer alarm beats it. Sheets say inside the sheet why
  something can't be bought. A ring in the world carries the threat's icon instead of repeating the chip's words.

## The colony

- **Runs itself** (`JobsPlanner`): ants mine ore next to tunnels, sink, widen (to 3) and branch the shaft at the front,
  forage, haul, and patrol. Spare idle ants are put on Haul or Dig every 4 s. A front crew follows your bore.
- **Hauling:** haulers fetch only what the store still needs; surplus spoil is packed into the floor. Deep down, a
  dig-front stash (leaf mat and lift line) banks loads near the front.
- **Castes** (Evolve, then lay them in Brood): Worker, Soldier, Digger, Carrier, Diver, with an upgrade tree
  (e.g. Shield Head, Shear Jaws, War Scent, Iron Mandibles, Tunnel Sense). Castes act in play: Shield Head plates block
  a tunnel against raiders, Divers don't drown, Dig/Guard + prefer the matching caste.
- **Losses:** the queen replaces lost ants up to the roster's peak, with a message.

## World and progression

- **Map:** 72 tiles wide, 12 px tiles, streamed in 128-row chunks to the core at row 6,000.
- **Bands:** 1 Rootweave Loam, 2 Rustvein Caverns, 3 Amberdeep Hollows, 4 Sporelight Grottoes, 5 Cinder Mantle,
  6 Glasswing Geodes, 7 Bonebed Strata, 8 Abyssal Aquifer, 9 Halite Cathedrals, 10 Olivine Mantle, 11 Furnace Seas,
  12 Starstone Deeps, 13 Ironfall Reaches, 14 Lodestone Shell, 15 Heart of the Earth. Each has its own rock, look,
  light and a specialty resource that pays double inside it.
- **Resources:** dirt, clay, stone, fiber, sugar, iron, amber, fungus.
- **Gates:** Mandibles I–XV, each staged as a reveal at the real gate (crack, veil burn, reveal card, smash-through;
  any tap skips). Each price is paid mostly in what the band above yields.
- **Shop:** Mandibles, Strong Jaws and Bigger Loads (to VI), Glow Lanterns I–IV, Bore Pumps I–III, Royal Nursery I–III,
  Chitin Armour I–III, More Workers, and the threat upgrades listed below. Only what's on sale is shown.
- **Ending:** reaching the Heart plays a caption and stats card. After it, the goal chain continues: light the biomes,
  open every vault. Sealed hollows (vaults) sit in the bands.

## Threats (bands 2–15)

Each threat goes telegraph → event → answers → resolved, with a first-encounter card, a threat chip (tap or SHOW ME
flies the camera there) and a marker with a countdown. Major events are spaced at least 30 s apart; threat clocks pause
while a card or the Build sheet is open. Builds are placed from Menu > Build: valid spots light green, then confirm.

| Band | Threat | Answers |
|---|---|---|
| 2 Rustvein | beetle nests raid the stash | beetle gate (build), guards + rally, bite the hive core, armour |
| 3 Amberdeep | resin seeps slow ants and set into plugs | drip tray (pays amber), dig the plug, Glow Lanterns II |
| 4 Sporelight | spore blooms sicken ants | pop the puffball, vent shaft / spore curtain, Spore Filters, Divers |
| 5 Cinder Mantle | lava breaches | ember door / quench tank, water quenches to obsidian, Ember Carapace |
| 6 Glasswing | cave-ins in wide halls | prop, Shoring, Digger braces, keep spans narrow |
| 7 Bonebed | bone mites steal food | sealed larder / pit trap, guards, Mite Repellent, crack the vault early |
| 8 Aquifer | pressure breaches flood the front | bulkhead, Bore Pumps, Diver plugs springs, cisterns |
| 9 Halite | brine thirst slows crews and jaws | humidifier, Carrier water, Salt-hard Cuticle, drink at pools |
| 10 Olivine | gas pockets choke and explode | gas vent, Gas Pump, Divers ferry gas, skirt the pocket |
| 11 Furnace | heat faints ants; magma tides | cooling vent, Heat Shield, Divers resist, avoid wide halls |
| 12 Starstone | rock bursts from fast digging | PERFECT-beat taps, rock brace, Relief Bores, Digger bleeds pressure |
| 13 Ironfall | molten iron rain | iron awning / ingot mold (pays iron), Ironhide, low ceilings |
| 14 Lodestone | magnetic storms scramble paths | pheromone beacon, Lodestone Compass, Carrier/Digger immune |
| 15 Heart | quakes that echo every earlier threat | quake prop, Quake Sense, dig between pulses, all earlier answers |

An Iron Smelter build turns spare iron into the stone or clay the next gate needs.

- **From the danger to its answer:** the chip on the left names the threat, and its Answers button opens the card. BUILD and
  SHOP rows on the card open the Build sheet or the Shop. The Build sheet says which threat each build answers, what is
  missing and where to find it.

## Water

- Mass-conserving cellular water with pressure levelling. Storms come on a timer and escalate (longer, heavier, roof seep
  spoils food from storm 2). The first storm teaches: a SEAL THE NEST MOUTH card with a one-tap seal.
- **Water tools:** Seal (closes a tunnel wall to wall; removal is hold-then-tap), Cistern (finite tank, not on open
  ground; `drain` in the code), Slope (diverts a stream). One preview-then-confirm tap rule for every tool.
- Deep water: the deep earth drinks (seepage grows with depth); a flooded bore drains in 20–50 s, or about 10 s after
  "Dig flooded: tap to drain" cuts a pit. Cisterns catch storm rain and feed fungus gardens (sugar and fungus).
  Lakes behind rock show damp walls and a breach card before a confirming tap breaks in.

## Pace and tutorials

- **Speed:** default Relaxed (75% of the old speed) through `Engine.time_scale`; Menu > Settings has Slow 55%,
  Relaxed 75%, Fast 100%. Saved in `user://settings.cfg`.
- **Other switches in Settings:** sound, vibration (a buzz on a PERFECT bite and on a breakthrough), and Motion: off, it
  stops shake, lightning flashes, pulsing marks, sliding sheets and camera glides (`GameSettings.wave()`, `slide()`).
  Text size has three steps. At the very first start Motion and the text size follow the phone's own "Remove animations"
  and font size.
- **Frame rate:** capped at 60; 20 while the pause card is up.
- **Help** (Settings or the pause card, `SliceHelp`): every tip can be read again, a Tools tab explains building, water
  tools, slopes, resources and moving ants, and every threat met so far has its card.
- **Guide:** 13 first-time tips, each shown once, the first time its mechanic matters; the world nearly freezes while a
  tip is up and one tap closes it. Calm tips are 12 s apart and wait for menus; urgent ones (storm, raider, flood) jump
  the queue. "Tips off" on the card or in Settings; Settings also replays all tips.
- The guide is **the Queen**, mother of the colony, with her own portrait. She calls the player "Right Mandible" ("you
  are my jaws"), her daughters call her "Mother", and she has no name yet. The opening bite tip also explains PERFECT.
- "BITE: +resource" prompts point at the face that pays for the next gate, resting 100 s between showings.

## Code layout

Godot 4.6.2, GDScript, portrait 720x1280, GL Compatibility renderer. The game starts in `scenes/boot.tscn`, a loading screen (`boot.gd`)
that loads the scripts one per frame and then opens the real game, `scenes/main.tscn`
(`scripts/main.gd`).

| Folder | What's in it |
|---|---|
| `scripts/core/` | `Game` autoload, `WorldData` grid and signals, tiles, nav (`ColonyNav`), pickups, `GameSettings`, `Capture` screenshot harness |
| `scripts/slice/` | The real game's world: `SliceWorld` (first 5 bands), `deep_*` (bands 6–15, streaming), menu, minimap, `MsgLine`, `WorldLabels`, late-game shop, pacing bot |
| `scripts/threats/` | `ThreatDirector`, `BandThreat` base, one file per band (`t02_beetles` … `t15_quakes`), Build kit, smelter |
| `scripts/tutor/` | The guide (`guide.gd`), its tips and triggers (`guide_tips.gd`), Settings sheet |
| `scripts/dig/` | Terrain rendering, cracks, fog, dig FX and sound, the player's bite (`dig_strike.gd`), depth HUD |
| `scripts/ants/` | Ant rendering and movement, trails, nest life, front crew |
| `scripts/jobs/` | Job system, `colony_planner.gd` (`JobsPlanner`), job bar, raider |
| `scripts/economy/` | Stores, shop, upgrade definitions, reveal staging, income checks (`tests/`) |
| `scripts/fluids/` | Water sim, weather and storms, water tools, deep floods, cisterns |
| `scripts/evolution/` | Castes and traits, brood chamber, biomes and yields, fungus gardens |
| `scenes/demos/` | The six original piece demos (dig, ants, jobs, economy, fluids, evolution); kept, no longer the focus |

Systems talk through `Game`, `WorldData` and their signals.

## Build, test and deliver

- **CI:** `.github/workflows/android.yml` exports `build/AntColony-debug.apk` as artifact `AntColony-debug-apk`.
  The Android export needs `textures/vram_compression/import_etc2_astc=true`, or it fails with an empty error list.
- **Smoke test:** `godot --headless --path . -- --quit=120`.
- **Screenshots:** `tools/shoot.sh <scene> <out dir> <frames> [--autoplay]` (xvfb + opengl3; the headless viewport is
  1280 wide, so input needs xvfb). Dev aids: `--cam-cell=x,y`, `--cam-zoom=z`, `--storm-at=s`, `--dev-bore`,
  `--safe-top=units`, `--safe-bottom=units` (pretend there are cutouts), `--dpi=420` (pretend it is a phone screen that
  dense, for split-screen sizes).
- **Pacing bot:** `godot --headless --fixed-fps 60 --path . -- --pacing-bot --quit=60000` (no cheats;
  `--pacing-lazy` for a lazy player). Autoplay and the bot run at full speed and skip tips.
- **Between test runs** clear `user://settings.cfg`, since seen tips persist.
- **APK delivery:** see the rule in DECISIONS (merge, green build on `main`, then the "Game APK sync" task on ZDesktop).
  The sync log is `%LOCALAPPDATA%\PatinaApkSync\sync.log`.
