# 0578. The Dynamic Active Ragdoll is on by default

- **Status** Accepted 2026-12-24: the user's "Ship with the new function like active ragdoll on by default", after
  playing the round's third build.
- **Scope** The Model Hotloader's `mmdhl_active_ragdoll` and its page, the part
  [`delirium-physics`](../../packages/delirium-physics/README.md), the changelog and the README. Package only. Ends
  the experiment of [0303](0303-active-ragdolls-with-delirium-physics.md).

## Context

The feature was built in six rounds since 2026-12-02 and withheld until the user decided: off by default, and named
neither in the changelog nor in the README. This round took its largest faults away
([0533](0533-active-ragdolls-a-characters-own-muscles.md) to
[0535](0535-active-ragdolls-tell-the-life-layer-what-happens.md),
[0562](0562-what-one-sees-of-a-character-never-jumps.md),
[0563](0563-hostile-means-hostile-and-whoever-is-stood-on-gets-free.md)).

## Decision

1. **`mmdhl_active_ragdoll` is 1.** A 0 that a game had only kept is moved once (version 5 of the feature's defaults),
   because it was nobody's word; whose game it is reads once in the chat that it is on now and where the switch is. A
   0 set after that stays.
2. **It costs nothing until somebody is there.** Two hooks wait. The first character's spawn loads the engine's module
   in the frames after it and puts the other hooks in place; half a minute after the last one has gone it sleeps
   again, the clients' hooks with it. What the first hit would wait for is done while the character stands there.
3. **A character near which nothing moves carries no shapes.** Eighteen of them, moved with its bones in every tick,
   were most of what the feature cost while nobody was hit. Beside something that moves they are told where to be
   thirty times a second. One that stands about costs a tenth of what it did.
4. **It takes what time the server has, and gives it back.** A tick has to be done before the next one is due; where
   it is not, the game makes up those it owes in one picture and stands still. So one body more is taken only while
   the feature's own tick, that body counted in, stays under a quarter of a tick, six at the most, and none for two
   seconds after the server was behind. While it is behind, or the feature takes more than its share for half a
   second, one of them after another goes, the one farthest from every player first: to its animation when it stands,
   else to the ground as the game's own ragdoll. Never one that somebody holds or looks at from near, nor the last.
5. **Nobody spins past all reason.** The game removes an entity one of whose parts goes or spins past its limits, and
   a soldier shot down with a full magazine went like that. So no part of a body keeps more than 2,500 degrees or 900
   inches a second against the rest of it, after a hit and as long as anything is made fast to one who is dying; and
   the place of a hit is put onto the body when the damage names one beside it.
6. **Without the module**, or with one that refuses, everybody falls and dies as the game has it. An engine that fails
   for good is said once, and all of it goes off.
7. **Others are asked.** Whom prop protection keeps from a player is not thrown over by them, and a hit that another
   add-on takes away is not answered. Characters in a map's own scene and persistent ones are left alone. The physics
   gun asks prop protection before it takes a character, its body is whose the character is, and the hook
   `MMDHLActiveCanTake(npc, why)` hears for what: gun, hit or push. Whoever was told to stand on the water stays the
   game's own in the beam.
8. **Beside a wall** a character pushes itself off and gets up where it is, instead of crawling a body's length first;
   one whose limb is caught does not lie there for ever. The gun of one shot dead leaves the hand as it lay in it.
9. **It is announced**: changelog, README, the guide. Its engine module is GPL-3.0-only and named as such in the
   README, beside the licence and the notice that lie with it.
10. **The switch and its sliders** are on the page **Dynamic Active Ragdoll** in the character library, under Physics
    & Performance, and the switch once more on **New effects**
    ([0583](0583-how-fine-bullet-holes-are-goes-by-the-graphics.md)).
11. **The physical fingers** ([0419](0419-physical-fingers-for-hotloader-ragdolls.md)) stay off and unannounced.

## Consequences

- **For somebody who never asked for it:** the physics gun takes a living character by the part aimed at and pulls it
  as a body (`mmdhl_active_ragdoll_physgun 0` gives the game's own way back). Fights between NPCs last longer, for
  whoever is hit fires less meanwhile (`mmdhl_active_ragdoll_min_damage`, or `mmdhl_active_ragdoll_npcs 1` for the
  deadly hit alone). A rope or a weld that a tool puts on somebody who is a body just then goes with that body. The
  dead are the server's, stay 30 s after they have died and are 24 at most.
- With nobody there the module is not loaded and two hooks wait on the server, none on a client. The first hit of a
  session takes the server 0.7 ms of work, 9.8 before.
- One in the engine's hands costs the server 1.7 ms a tick, four 3.7, six 5.8 (a busy computer); ten who stand 0.05 to
  0.08.
- Twenty in a fight at 120 ticks a second, a picture (the same scene on the same busy computer): 741 ms before
  decision 4, with 81 of 120 ticks a second done; 97 and 96 ms with it at a share of 0.35, all 120 done and three
  bodies in the engine's hands. At a quarter, on a quieter bench: 68, 48 and 43 ms in its first three stretches of
  five seconds, 30 with the active ragdoll off, 22 while the twenty stand about. A part of the gain is the scene for
  hair and clothing, collected once a picture that makes up many ticks.
- Four of four who were shot down with a full magazine stay, beside 134 of the user's add-ons.
- In the game four of four who lay on their fronts 25 to 32 units from a wall were on their feet 6 to 7 s later at the
  first try; it had taken 16 to 35. From the back (offline) 17 of 24 within 10 s, 5 before.
