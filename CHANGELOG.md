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
