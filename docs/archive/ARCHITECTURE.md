# Ant Colony — architecture (read before building a piece)

Godot 4.6, GDScript, 2D, portrait 720x1280, GL Compatibility renderer (Android target).

## Shared core (change only additively; note any change in your report)
- `scripts/core/tiles.gd` — `Tiles` tile ids, hp, dig tier, drops, colours, `TILE_SIZE` (12 px).
- `scripts/core/world_data.gd` — `WorldData` grid: `tiles`, `damage`, `water`, `flags`, signals
  `tile_changed`, `tile_dug`, `tile_damaged`. `apply_dig(cell, amount, tier)`, `is_walkable`, cell<->pos helpers.
- `scripts/core/game.gd` — autoload `Game`: `world`, `resources`, `upgrades`, `dig_tier`, `dig_power`,
  `carry_capacity`, `nest_cell`, `autoplay`, signals `resources_changed`, `upgrade_bought`, `event(kind, data)`.
- `scripts/core/capture.gd` — autoload `Capture`: screenshot harness (see below).
- `scripts/world/world_gen.gd`, `world_view.gd`, `camera_rig.gd` — baseline world, renderer, touch camera.

## Pieces: each owns a folder and a demo scene
| piece | code | demo scene |
|---|---|---|
| dig | `scripts/dig/` | `scenes/demos/dig.tscn` |
| ants (look & feel) | `scripts/ants/` | `scenes/demos/ants.tscn` |
| jobs (control) | `scripts/jobs/` | `scenes/demos/jobs.tscn` |
| economy (haul, nest, upgrades) | `scripts/economy/` | `scenes/demos/economy.tscn` |
| fluids (water, rain, engineering) | `scripts/fluids/` | `scenes/demos/fluids.tscn` |
| evolution + biome | `scripts/evolution/` | `scenes/demos/evolution.tscn` |

Systems communicate only through `Game`, `WorldData` and their signals. A piece's main node should be a
self-contained `Node`/`Node2D` that can be dropped into `scenes/main.tscn` and finds the world via `Game.world`.

## Running and screenshots (cloud, headless)
```
tools/shoot.sh res://scenes/demos/dig.tscn /tmp/shots 30,120,300 --autoplay
tools/shoot.sh res://scenes/demos/dig.tscn /tmp/strip 1 --every=6 --quit=240 --autoplay   # motion strip
```
`--autoplay` sets `Game.autoplay`; demo scenes must then run a scripted scenario (fake taps etc. via
`Input.parse_input_event`) so a critic can see the real thing working with no human. Scenario scripts may call
`Capture.shot("name")` at key moments. Headless smoke test: `godot --headless --path . -- --quit=120`.

## Android
`.github/workflows/android.yml` exports `build/AntColony-debug.apk` and uploads artifact `AntColony-debug-apk`.
Keep everything touch-first: big tap targets (>= 64 px), no hover, no keyboard required.

## Ants, navigation, pickups (core baseline)
- `Game.setup_world()` builds `Game.world`, `Game.nav` (`ColonyNav`, AStarGrid2D over walkable cells, auto-updates
  on dig) and `Game.pickups` (every dug tile with a `Tiles.DROP` becomes a pickup).
- `scripts/core/ant.gd` — `Ant` (Node2D): `place(cell)`, `go_to(cell, nav)`, signals `arrived`, `path_failed`;
  fields `job`, `caste`, `carrying`, `carry_amount`, `stats {dig, speed, carry, swim, fight}`. Brains drive ants
  through this API. The ants piece may subclass or rewrite visuals/locomotion but must keep the API.
- Digging by an ant: stand on `nav.stand_cell_for(target, ant.cell)`, then repeatedly
  `world.apply_dig(target, Game.dig_power * ant.stats.dig * dt, Game.dig_tier)`.
- Designations: `WorldData.FLAG_DESIGNATED` marks tiles the player wants dug.
