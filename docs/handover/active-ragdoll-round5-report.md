# The Dynamic Active Ragdoll, round five: report (2026-12-03)

[ADR 0325](../decisions/0325-active-ragdolls-arms-at-rest-hands-that-close-hits-where-they-land-and-eeer.md), after
[ADR 0321](../decisions/0321-active-ragdolls-every-hit-the-engines-and-a-gun-that-holds-a-character-on-its-feet.md)
and the last section of the [fourth round's report](active-ragdoll-round4-report.md#the-users-report-on-the-round-and-the-fix).
The user's report of 2026-12-03 on that fix: "Very good, your work is very well. We just need a few more fine tuning
to resolve minor bugs and inconsistencies", five points (the arms "always trying to keep straight without doing any
animation"; "the palm is always open, no gripping or so"; "too weak and quite easy to lose balance"; the damage taken
"in physical stats is incorrect (too less)"; the ragdoll "can struggle to hard on the ground and keeps rolling"), and
that their Workshop item 3667904171, Enhanced Entity Animation and Expression Response (EEER), "should be applied to
the character and character in Delirium driven state", with leave to edit its code.

**Where it stands:** built, tested outside the game and in the PoC install, off by default, inert while off.
Nothing is said of it on the Workshop page, in the changelog or in the README, by the user's instruction of
2026-12-02. EEER's code is not changed. On `main` as `5043e983`, published to the project's item as `0.0.0-dev.20261203133535+7b9bbc63` (the change
note is the version line with the commit's neutral subject). The gate on the rebased tree: 62 of 63 C++ tests (the
loader's "full disk during staging" test failed once in the gate, its real second deploy refused, and passed alone;
nothing of this round's is in it), 2,599 Python tests and the conventions.

## What each point was made of, and what was built

| The user's point | What it was | What was built |
|---|---|---|
| Arms always straight | The engine brings every joint its behaviours do nothing else with back to its zero pose, which it takes from the pose its agent is made in: a carrier's bind pose, an A-pose. A citizen on the engine's balance held its upper arms 41 degrees out with the elbows straight. The engine's own arm reactions were on for a character only by chance (a half, a third) | Every agent made upright gets arms at rest as its zero pose, built from its own rig (11 degrees out, 9 ahead, the elbow bent 32; standing they hang 8 to 10 out with the elbows at 15 to 18), through two functions the build puts into the engine's C interface; its arm reactions for three characters in four |
| Palms always open | A relaxed hand was at 0.7 of a hand's resting curl, every hit spread both hands for half a second, a limp hand was at 0.8 | A relaxed hand at its resting curl, a limp one a little more, and a new state, tense, a loose fist: hit in the last 2.5 seconds, staggering, carried by the physics gun, lying hurt. Open only where a hand meets the ground |
| Too weak, easily off its feet | Offline the engine kept a citizen up through every push to 110 N s and every shot, at any strength. In the game a hit weakened the limb nearest where it landed (a thigh for the belly), by up to half a limb a hit, and two such hits kept a character down for good | A hit weakens the limb of the body part its line met, by 1.5 times the share of health it took and at most 0.35 a hit: a citizen keeps a leg after one pistol shot there, loses it after two. Strength left as it was |
| Too little damage | A shot on a stand-in body was scaled by the hit group of the body part nearest the hit, and a collarbone counted as an arm: the base gamemode gives an arm a quarter. Walls and falls hurt only from 580 units a second, things that hit by a softened energy | The hit group of the part the shot's line meets, as the model's own hitboxes have it (a collarbone the chest); walls and falls hurt from 460 and kill at 860; a point of health for every 25 joules past 40 |
| Struggles and rolls on the ground | A hurt character ran the engine's injured-on-the-ground for its whole time there: a roll over and back every 3.5 s and kicking legs, the roll's strength halving over 8 s at most, and again at every stir | Stirs of 0.95 s (curled round the wound, a hand on it, looking at who did it, ended before the first roll), and between them the body lies still in the pose it has, relaxed, for 3 to 6 s |
| EEER on the character and the driven body | EEER's faces for a hit went to the hidden NPC, never to the body that is seen. A corpse the engine moved as it died was told to add-ons, and EEER's death stiffness, continuation, twitches, masses and damping, velocity clamp and collision filter acted on it in every physics step | A waiting NPC's face goes to its body (any add-on's, any scene's). Beside EEER, its support for a body waits while the engine has it (its functions wrapped, from our side) and starts by EEER's own check once the engine lets go; its death motion and stiffness are not started for a body the engine moves as it dies |

## EEER, left as it is

The user allowed changing EEER's code. It was not needed: EEER calls no hook another add-on could answer, but every
function that starts its support for a ragdoll is a global its own code calls by name, and it honours marks on a
ragdoll that say its death motion is done. Wrapping those works with the copy of EEER every player has, and a change
to EEER would have had to be published to its own item. A subagent read all of EEER (about 30,000 lines) for this
round; its notes (EEER's features, the gates that skip an entity, what would fight a body moved every tick, its
globals and settings, and the bugs it found) are kept with the round's scratch, not in the repository, and the facts
this round rests on are in [RESEARCH.md](../RESEARCH.md). Two of its findings are EEER's own and left for its
author: changing any `sv_rpe_ragdoll_phys_*` setting gives every `prop_ragdoll` EEER's masses and damping without
its own eligibility check until its next half-second pass puts them back (now kept from a body the engine moves),
and its death stiffness and headshot sequence hold a fresh corpse's pelvis where it is for up to 7 and 8.5 seconds.

## Offline

- **The module against the engine** (`delirium/native/tests/body.rs`, new: `the_arms_rest_bent_by_the_sides`):
  standing, each arm 9 degrees out and 3 to 5 ahead, the elbow bent 17; pushed from behind, the elbows bend to 25 and
  more; a fresh agent's arms rest too. Two older checks moved with it, each with its reason beside it: a get-up's
  first two steps may move a hand 4 cm (3.2 measured: a body that fell with its elbows bent lies so; 3 cm until now),
  and the body that is to fall on its back is pushed from the front with 180 N s (130 left it upright when it went
  limp 0.4 s later, and it folded forward onto its face).
- **The module's trials** (scratch, not kept): the arms with the bind pose's zero and with rests of four sizes; a
  standing citizen pushed with 30 to 170 N s and shot at engine healths of 105 to 180, at strengths of 1 to 2,
  without and with the arms' reactions (the table is in RESEARCH.md).
- **The Lua** (`tools/tests/hotloader_active_harness.lua`, new scenario `round5`, and the numbers of the older
  scenarios moved where they changed): hit groups by body part and by the model's hitboxes, the limb a hit weakens,
  a waiting NPC's face on its body, the ground's stirs and stillness, and EEER with stand-ins for its functions that
  count what they are asked (wrapped while the switch is on, waiting for a body the engine has, going ahead once it is
  let go, the death marks before add-ons are told, its own functions back when the switch goes off, nothing wrapped
  without EEER).

## What the PoC runs showed

Four runs on gm_construct with the development build (the branch's Lua as a temporary add-on, the module 0.5.0 under
a name of its own), EEER copied in as a local add-on for the run (the PoC mounts no Workshop item), and a QA add-on
that fires a bullet from the player's eye at a named bone and reports a body's arms, hips, face and EEER's marks.
The character was a Model Hotloader citizen carrier with an imported character (47 kg).

**Damage, the NPC on its animation against its stand-in body** (pistol bullets of 10, health set to 100 before
each):

| Aimed at | The NPC's own hit group | Lost by the NPC | Lost through its body |
|---|---|---|---|
| Chest (Spine2) | generic | 10 | 10 |
| Head | head | 20 | 20 |
| Left upper arm | generic | 10 | 10 |
| Left collarbone | generic | 10 | 10 |
| Right thigh | generic | 10 | 10 |
| Pelvis | generic | 10 | 10 |

This carrier's hitboxes mark only the head; the base gamemode's quarter for limbs never applies to the NPC itself, and
until this round a hit on its body that the nearest part put in an arm or a leg (the collarbone among them) did 2.5.

**Balance, at the game's own bullet force** (the first run's probe fired with a force equal to the damage, twelve
times the game's for a pistol, and threw bodies 4 m; its balance numbers are not counted):

| Case | What happened |
|---|---|
| One pistol shot (12) in a citizen's chest, two | It staggered and kept its feet (its trunk at 0.96 and 0.70 of upright) |
| A third (4 of 40 health left, under the knock-down share) | It went down and stayed down (the wounded share), as set |
| A Combine soldier, three pistol shots | On its feet after two; down at the third (14 of 50) |
| Five SMG rounds (4 each) in the chest | It staggered (0.58 of upright half a second on) and stood (0.89 two seconds on) |
| A pistol shot in the thigh | It kept its feet; the second there made the leg give way under it for good, as set |

**The arms.** Read back from the engine in the game, the arms' zero pose was the rest from the takeover on (each elbow
0.41 rad, where the bind pose's was 0.03; the shoulders 0.20, 0.48, 0.54). With a light hit and the character
lingering, both hands went to the wound and stayed there (the elbows at 105 to 121 degrees for 3 s and more), as
offline; the game's body followed the engine's within a few degrees throughout. Standing after a reaction the arms
hung by the sides (2 to 26 degrees out, where the bind pose held them 41 out). **What is still open:** in several
reactions the elbows read nearly straight (0 to 5 degrees): the arm that held a weapon (it is pointed at whoever hit
the character), an arm the hit had weakened, and some harder reactions, where offline the engine's shot reaction bent
both. The engine's own handling decides those; the game did not stop it (the engine's pose was as straight). A
character standing quietly in the engine's hands for long after its reaction was not measured in the game.

**The fingers.** Hit: the hand without a weapon went tense (the server's code 78: tense, and a grip on the weapon),
both tense while staggering and lying hurt (118), spread to break a fall (91), relaxed once steady (72, 64); the
client turned their joints (the index finger's three joints by 103, 98 and 7 degrees of turn in all, tense).

**The ground.** A citizen with 9 health shot in the legs went down hurt and stayed down: on the floor its hips moved
0.9 to 3.5 units a second and turned 1 to 26 degrees a second while it stirred and lay still, then it rested as the
game's ragdoll and lay still. A Combine soldier and a citizen down after three shots: 0.5 and 3.4 units in two
seconds.

**EEER.** Its six functions and hooks were wrapped while the switch was on. A hit's face reached the body: the body's
strongest flex followed the hidden NPC's (0.50 `brows_angry`, 0.98 and 1.00 `eye_blink_right`, 0.26 `eyes_surprised`,
the NPC's and the body's the same each time). A corpse the engine moved as it died had EEER's origin confirmed and
its death motion and stiffness marked done at once, no support while the engine moved it, and EEER's support six
seconds on, after the engine let it go.

**Not tested:** the package as built (the runs used the development build), the user's own game and characters,
EEER with its other settings (its `sv_rpe_npc_only` 0, which would give our living body all of its ragdoll features),
a listen server with other players, the physics gun this round (unchanged), a character thrown against a wall or
dropped from a height in the game (the new impact and fall numbers are tested offline only).

## Known limits, and choices for a next round

- The elbows in some reactions (above). A next round could look at the engine's shot reaction for an arm that has
  nothing to do (a weapon arm let go, a weakened arm) and give it the rest's bend.
- The first hit of a character is traced through its body as it stands in for the NPC, in the NPC's pose: a shot that
  passed between the NPC's hitboxes may meet a body part there.
- EEER's own findings (its ungated masses pass, its pelvis brake) are its author's to decide.
- EEER's eye tracking still writes the hidden NPC's eyes; the body's eyes are the Hotloader's own.
