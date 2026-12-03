# 0326. A game a player hosts makes no saved character ready ahead

- **Status** Accepted 2026-12-03: the user's choice "When first used (Recommended)" among three ways, after their
  report of the same day.
- **Scope** The Model Hotloader's Lua in the RTX package (`packages/model-hotloader`: `mmdhl/actors.lua`,
  `mmdhl/sharing.lua`) and the companion's guide and Start here texts in seven languages. No native module, loader or
  runtime change.
- **Supersedes in part** [0238](0238-the-hotloaders-map-start-work-once-and-after-the-map-runs.md), its decision 4
  (the characters kept ready made ready once the map runs), and for a game a player hosts the readiness at a map's
  start of [0099](0099-saved-characters-load-on-first-use.md). A dedicated server keeps both as they were.

## Context

The user, 2026-12-03: "When user load into a map, as tested in field game like csgo office, the game has a lot of
severe stuttering in the first minute and especially when walking around."

Measured in their game (gm_csgoagency with its RTX map pack, 821 Workshop add-ons, the memory profile high: ten
characters kept ready, 15 entries, 3.4 GiB of material archives), with a probe walking the player and a sampler
reading the game's threads every 10 ms
([first-minute-stutter-report.md](../handover/first-minute-stutter-report.md)):

- From 5 s after the map ran, one long frame every 3 s for about 30 s: 130-500 ms each with the load accelerator on,
  170-810 ms with it off. The Model Hotloader made one kept character ready every 3 s (ADR 0238), and its line
  "Saved characters ready while the map runs: 15 entries (10 characters)" came as the long frames stopped. After it,
  walking the same map held 55-65 frames a second with no frame over 82 ms, in both runs, for another two minutes.
- In each long frame the game's main thread read the character's files and converted its textures
  (`materialsystem.dll`), while the material system's render thread waited in the Remix runtime for it. Making a
  character ready mounts its archives and precaches its model on the server, and in a game this computer hosts that
  loads every material and texture of the model at once.
- The Model Hotloader's archives hold uncompressed textures: 22 MB for a 2048 x 2048 texture with its mips, 89 MB for
  4096, and single textures of 179, 358 and 522 MB in one character's 1.3 GB archive. No piece of that work fits a
  frame, so spreading it over frames would not have removed the freezes.

ADR 0238 had moved this work out of the map's load to save its seconds there (ten characters, about 5 s), and named
the cost: "The characters made ready while the map runs are hitches".

## Decision

In a game a player hosts (single-player, a listen server: `mmdhl.readiness.Hosted()`, any game that is not a
dedicated server), no saved character is made ready ahead. Every saved entry is published from metadata at the map's
start, as the 305 others of the user's library already were, and a character is made ready at its first use: a spawn
from the NPC tab, a player model, a paste, a save, a preview. The memory profile's count of characters to keep ready
(`warm_characters`, `warm_mib`, the `mmdhl_warm_characters` and `mmdhl_warm_mib` overrides) applies only to a dedicated
server, which makes them ready at the map's start as before; in a hosted game the overrides make nothing ready either.

The queue of ADR 0238 (`R.HostReady`, `R.WarmNext`, its timers and the host's catalog request that started it) is
removed. The console says at a map's start: "Saved characters: none made ready ahead in a game this computer hosts
(memory profile high), 320 load when first used." `mmdhl.readiness.Describe()` reports `hosted`.

The guide (Model Hotloader > Spawning; Performance and memory > The memory profile) and Start here's memory line say
that a dedicated server keeps characters ready and that a game you host loads each at its first use.

## Consequences

- Measured in the user's game, the same map and walk: the first half-minute of play without those freezes
  (the report has the numbers). The map's load is not longer.
- The first use of one of the ten characters on a map takes the time its making ready took (0.15-0.8 s in the user's
  game, longer for a large archive), as every other character's first use already did; the second use is immediate.
- The memory those characters' textures took from the map's start is not taken until they are used.
- A dedicated server's behaviour, the library, the NPC tab and the player-model selector are unchanged.

## Alternatives considered

- **During the map load** (as before ADR 0238): no freezes once the player can play, characters instantly ready,
  but every load longer by about 3-5 s with ten characters. Offered; the user chose first use.
- **While the player stands still and no menu is open**: walking smooth and loads fast, but the freezes move to the
  moment the player stops, up to ten times. Offered; not chosen.
- **The textures one by one over several frames before the model's precache**: the uncompressed textures of 22 MB to
  522 MB each do not fit a frame either.
