# Decisions

What Monti decided, newest first, with the reason where Monti gave one. Quotes are Monti's own words.
Dates are Monti's local time (US Eastern). Anything not clearly approved lives in [BACKLOG.md](BACKLOG.md), not here.

| Date | Decision | Why / source |
|---|---|---|
| 2026-12-19 | **The Queen's voice uses both versions.** Keep "you are my jaws" in the tutorial tips, and add The Undersong's names on top: she calls the player "Right Mandible", her daughters call her "Mother". | The two don't clash, and this unblocks the Queen tutorials (PR 7). Monti said "Ok" to this recommendation in the project chat. |
| 2026-12-19 | **Keep the Queen's portrait** on the tip card. | It is already built in PR 7, so The Undersong's reason to cut it (art cost) no longer applies. Same "Ok". |
| 2026-12-19 | **Drop The Undersong's "mark the dig" tutorial lines.** Tips teach "tap to bite, hold to drill". | The game no longer works the way those lines describe: the player is the drill. Same "Ok". |
| 2026-12-19 | Project docs live in the repo: START HERE, DESIGN, DECISIONS, BACKLOG; old docs go to `docs/archive/`, nothing is deleted. Add a short README. | Monti's documentation cleanup request and "Ok". |
| 2026-12-16 | **Hold PR 7 (the Queen tutorials)** until the story voice is approved, then merge once. | Picked "Wait for story voice" on the merge card. Now unblocked by the 2026-12-19 voice decision. |
| 2026-12-16 | **Explain PERFECT inside the bite tip, no separate tip.** "Need to be intentional with tutorials before they become annoying. Don't want every click to result in a tutorial pop up." | Tutorials thread. |
| 2026-12-16 | **"Bite here" markers half as often.** "The 'bite here' markers also feel spammy and overwhelming. can we slow those down by half?" | Tutorials thread. |
| 2026-12-16 | **The tutorial guide is the Queen, not a veteran.** "She controls what's going on in the colony and should be driving the colony forward." Wanted feel: Zerg-like, the colony adapts to its surroundings (original IP only). | Story thread. |
| 2026-12-16 | **The game needs a story.** "There's no story or plot. It's just dig for no reason." Writers pitch separately, then brainstorm "yes, and", without feature creep. | Story thread. The result, The Undersong, is still a proposal (see BACKLOG). |
| 2026-12-15 | **Slow the game down, add short tutorials, and a toggle for returning players.** "The speed is too fast to really understand what's going on." Tutorials "short but informative and only show up when necessary." | Tutorials thread; merged as PR 6 on 2026-12-16. |
| 2026-12-12 | **Each band's threat is unique, with a few ways to solve it.** "Make each threat unique and have a few ways to solve it for each one. Upgrades, build features, etc." | Project chat; merged as PR 5. |
| 2026-12-11 | **Make the world "really really deep".** "That's one of the points of the game afterall." Also: "Take a pass at the other recommendations too." | Build thread; merged as PR 4. |
| 2026-12-11 | **Rework the real game, not the demos** ("Start on this plan"): the player is the drill, the colony runs itself, one message at a time and a slim HUD, then a bigger and deeper map. | Build thread; merged as PR 3. |
| 2026-12-11 | **Up to 3 more passes per piece** after the first 3 ("to try to push the scores higher"). Raises the gauntlet cap from 3 to 6 for that round. | Build thread; merged as PR 2. |
| 2026-12-11 | **Create `main`, merge the vertical slice, sync the APK.** From then on, Monti approves each merge to `main` on a card. | Build thread; PR 1. |
| 2026-12-10 | **Engine: Godot**, exporting to Android. | Suggested by Claude so critics can play it in the cloud; Monti replied "Start the build." |
| 2026-12-10 | **APK delivery rule.** After a change is merged and its Android build passes on GitHub, run on ZDesktop through Remote Control: `schtasks /run /tn "Game APK sync"`. Never copy APKs by hand. The script and game list are in `Game Files\apk-sync` (`Sync-Apks.ps1`, `games.json`); a new game is one line in `games.json` (name, repo, branch, artifact). The task also runs at login. | Build thread, first message. |
| 2026-12-10 | **The gauntlet prompt** (Monti's edited version): build Ant Colony, "an original 2D android app game where an ant colony digs toward the center of the earth, to surpass the best-in-class feel of each mechanic it borrows. Take mechanics and feel only, never another game's art, names, or levels." Parallel builders, a separate harsh critic per piece comparing blindly to its bar, "After 3 passes without a wow, stop that piece and report what's blocking it", integrate into a vertical slice, CHANGELOG.md with every pass. | Project chat. Full quality bars below. |
| 2026-12-10 | **Inspirations:** part Lemmings, part Motherload, part Oxygen Not Included, with antcolony.gg-style ants and feel. | Project chat. |
| 2026-11-28 | **The concept** ("Just ideas"): ants dig to the center of the earth; collect resources; evolve ants; explore biomes, each good for specific things; engineer tunnels, with technology that stops flooding in rainstorms and builds through tough obstacles. | Project chat. |

## Quality bars (from the gauntlet prompt, Monti's wording)

- **Digging and progression:** as satisfying as Motherload. Every dig has weight, hauling resources up feels rewarding, and each upgrade opens places you couldn't reach before.
- **Ant control:** as readable and clever as Lemmings. You assign jobs (dig, haul, build, guard) and don't steer ants directly. Good setups create emergent wins.
- **Fluid simulation:** as believable as Oxygen Not Included. Rain floods tunnels realistically, and drains, seals, and slopes visibly fix it.
- **Ant look and feel:** as alive as antcolony.gg. Real ant movement, readable swarms, trails, and a colony that feels busy.
- **Our own hooks:** ant evolution into castes, biomes that are each good for specific resources, and tech that breaks through tough obstacles. Each must feel as polished as the pieces above.

Note: the Dec 11 rework changed "you don't steer ants directly" in practice: the player now bites the dig face personally while the colony runs itself. That came from Monti's "Start on this plan".
