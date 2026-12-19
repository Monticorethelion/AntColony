# Gauntlet spec (from Monti)

Build **Ant Colony**, an original 2D Android app game where an ant colony digs toward the center of the earth,
to surpass the best-in-class feel of each mechanic it borrows. Take mechanics and feel only, never another
game's art, names, or levels. All art is procedural / original.

## Quality bars, by piece
- **dig — Digging and progression:** as satisfying as Motherload. Every dig has weight, hauling resources up
  feels rewarding, and each upgrade opens places you couldn't reach before.
- **jobs — Ant control:** as readable and clever as Lemmings. You assign jobs (dig, haul, build, guard) and
  don't steer ants directly. Good setups create emergent wins.
- **fluids — Fluid simulation:** as believable as Oxygen Not Included. Rain floods tunnels realistically, and
  drains, seals, and slopes visibly fix it.
- **ants — Ant look and feel:** as alive as antcolony.gg. Real ant movement, readable swarms, trails, and a
  colony that feels busy.
- **economy / evolution — Our own hooks:** ant evolution into castes, biomes that are each good for specific
  resources, and tech that breaks through tough obstacles. Each must feel as polished as the pieces above.

## Process
Each piece: builder pass -> separate harsh critic runs the demo scene, screenshots and plays it, compares
blindly to the bar. Not wowed -> critic names the single biggest flaw -> another pass. Max 3 passes, then report
the blocker. Then integrate into one vertical slice (one biome, surface to first deep layer) and run the
critic gauntlet on the whole game. Log every pass in CHANGELOG.md.
