# 0530. The ragdoll joints and the bullet holes are on by default

- **Status** Accepted 2026-12-24, in the round "alive": the user's "make bullethole default on, and ragdoll joint
  stuff on like this", with a picture of the page as they play with it.
- **Scope** The defaults of the Model Hotloader's `mmdhl/anatomy.lua` and `mmdhl/damage.lua`, the texts and tests that
  named them, a line in the README. Package only. Supersedes the defaults of
  [0298](0298-dynamic-ragdoll-collision-joints.md) (off, limpness 100, body weights off),
  [0299](0299-anatomical-joint-ranges.md) (ranges off, unannounced) and
  [0453](0453-bullet-holes-before-anyone-turns-them-on.md) (holes off, unannounced). What the settings do is
  unchanged.

## Context

- The Dynamic Ragdoll Collision Joint and the bullet holes shipped off, the holes and the anatomical ranges
  unannounced, until the user had tried them. They have, for weeks, with the joints at limpness 50, real body weights
  and anatomical ranges on.
- Whoever installs the package never saw either: both have to be found on a sub-tab first.
- The game writes every archived console variable to `cfg/server.vdf`, changed or not. A new default of the joints
  reaches nobody who ran an old one, and a saved 0 looks the same whether the game or a person wrote it. The holes'
  settings are not archived; only what somebody changed is kept (ADR 0453).
- ADR 0298 had left the body weights off because at limpness 100 a weighed ragdoll's thighs swung apart over an edge.
  The four settings had never been measured together.

## Decision

1. **The joints are on** (`mmdhl_realistic_ragdoll` 1), with **limpness 50** and **real body weights** and
   **anatomical joint ranges on**. Stiffness, damping and two-joint muscles stay at 100, the freeze and the relaxed
   fingers on, the finger curl at 100, as in the picture.
2. **The bullet holes are on** (`mmdhl_damage` 1). Who takes them and how they look stays as it was.
3. **Everybody is moved once** (`A.DEFAULTS_VERSION` 3): a joint setting still at the old default goes to the new one,
   the switch too, compared as numbers (a slider has the game save `100.000000`). What is set after that stays, and so
   does what was never a default. This is the rule of ADRs 0298, 0321 and 0436; sparing everybody whose joints were
   off would have spared everybody. Version 2's move (limpness 50 to 100) is gone, or it would move an old game away
   from the default.
4. **The holes need no move**: no file holds an "off", an old "on" is what the default is now, and an "off" from now
   on is kept.
5. **Announced**: a changelog entry and a line in the README. No text calls either experimental or off any more. The
   physical fingers and fingers that touch surfaces stay experimental, off and on their hidden tab; the Dynamic Active
   Ragdoll stays off and unannounced.
6. **Restore Defaults** on both pages gives the new values and leaves the switch as it is, as its text says.
7. **What somebody set in the ragdoll editor outlives the real body weights**, body by body and value by value: a
   weight share (or weights by volume), an inertia, a damping, a rotational damping. ADR 0298's weights replaced them,
   which its tooltip said to whoever turned the setting on; on for everybody, it would have undone them unasked. The
   other bodies share what is left of the total weight. Joint ranges set there win over the anatomical ones already
   ([0299](0299-anatomical-joint-ranges.md)).
8. **A calm release.** Four of the 40 models have an upper arm that overlaps the chest in the pose a ragdoll is made
   in. Let go of there, the engine pushes the two apart at 880 units a second with real weights (415 with the
   carrier's), step after step, and the arm flies out, the hand 20 units within 0.2 s (7 to 16). For 0.15 s after a
   ragdoll of its own is made or unfrozen, a body 250 units a second faster than the whole tells of such a push, and
   all are brought down to what a falling limb reaches by then. Corpses and actors' bodies are left alone, and so is
   everything slower or later. In the game, three of the four hands moved 6 to 7 units then, and the fourth arm was
   not thrown at all.

## Consequences

- **The four settings together, for the first time** (the game's own ragdolls, every tick of every body written down;
  the machine busy, which does not touch the physics' steps):
  - Dropped, laid over an edge, two stacked, one spawned lying: at rest 1.3 to 3.5 s after the release, 0.02 to
    0.32 units of creep until the end, thighs 4 to 9 degrees apart (39 for the one that landed crouching, its legs
    crossed). The same with the user's own settings file.
  - **55 on flat ground** (24 falls in eight poses from half a metre to two, 24 over an edge at knees, thighs, hips
    and the small of the back, face up and face down, three piles; two characters), beside the same with the old
    values (limpness 100, the carrier's weights and ranges): at rest 2.5 s after the release in the median and 5.0 at
    the latest (old 2.7 and 9.5), 0.43 units of creep at most (0.62). Legs open sideways: 39 degrees at most, two
    above 30 (old: 13, none).
  - **40 models** spread over a library of 535, dropped: at rest after 2.8 s in the median and 4.2 at the latest,
    0.8 units of creep at most. Two came down with their knees 74 and 109 degrees apart, which anatomical ranges allow
    and the carrier's did not (40 at most). One foot was thrown out at the impact for 7 ticks; with the old values one
    hand, for 3.
  - 39 more of which most fell 15 metres, and 23 beside a wall: at rest within 5.3 s too.
  - 8 corpses that only the player's screen has (NPCs shot dead, the game's default) with each set: at rest and
    without creep after 4.0 to 5.7 s.
  - In pictures the bodies are looser than with the old defaults: legs hang from an edge and cross, a body slides off
    a box where it used to lean at it stiffly. What ADR 0298 feared of real weights at limpness 100, thighs that swing
    apart over an edge, does not happen at limpness 50.
- **Three starts**: a new game has the joints, limpness 50, weights, ranges and the holes on; a version-2 game (switch
  0, limpness `100.000000`, weights 0, ranges 0) the same after its one move, with its own "no explosions" for the
  holes kept; the start after its host has turned both off leaves both off and limpness at the 100 they chose.
- Shots at an NPC, a ragdoll and the player's own character in a new game tear holes from the first one on; they stay
  through a fall and a death (the player's corpse had the player's five at once), and the next life is whole.

- With the holes on every new model has its index built on a worker thread half a second after it appears, shot at or
  not: 30 to 178 ms of one thread for five models, once; the game's memory with ten such models did not rise above its
  own noise.
- Each character's ragdoll is built once more, at its first spawn as a ragdoll with the ranges on (0.2 s, 0.33 MB on
  disk in the median, ADR 0299), then comes from the cache.
- Whoever had turned the joints off on purpose before this version finds them on once, and can turn them off for good.
- Whoever had turned the holes on and off again has them on: that "off" was never written down.
- A character with holes leaves the fast path of [0519](0519-a-characters-vertices-are-made-where-they-are-drawn.md)
  in the natives as published; the same round's natives keep it there, which the lead made the condition of this
  default.

## Alternatives

- **Moving only hosts whose joint settings are all untouched**: a host who changed one slider and turned the joints
  off again would have been spared, at the price of a rule nobody can explain on the page.
- **A question at the first start**: the user asked for a default.
- **Leaving a ragdoll with any such value out of the real weights altogether**: simpler, and one damped hand would
  cost the whole body its weights.
