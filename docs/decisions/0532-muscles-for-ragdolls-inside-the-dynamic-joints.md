# 0532. Muscles for ragdolls, inside the dynamic joints

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** The Model Hotloader's `mmdhl/life_body.lua` (new), `anatomy.lua` and `anatomy_model.lua`. Package only.
  Extends [0306](0306-ragdoll-joints-inside-the-physics-step.md); amends [0299](0299-anatomical-joint-ranges.md) (the
  shoulders) and [0416](0416-ragdolls-that-touch-are-put-to-sleep-together.md) (what counts as at rest).

## Context

EEER moves a ragdoll's limbs with forces from outside; bodies crept and rolled. The dynamic joints already work inside
the physics step on pairs of bodies, so what they add can bend a limb but never push the body.

## Decision

1. **A muscle is a spring toward an anatomical angle with a most it can give** (`life_body.lua`: 22 angles, strengths
   of a 70 kg adult, scaled by the joints to the ragdoll and the game's gravity). It is added to the passive moments
   of each joint in `A.Step`. Poses come, hold and go; the stronger wish counts more.
2. **Rest.** A ragdoll whose muscles want nothing is not touched and rests as before. While a wish changes, the
   ragdoll does not count as at rest. A wish that has stood for 1.2 s does not keep it awake: it sleeps with it (a
   sleeping body keeps the pose the moments gave it) and is woken when the wish changes. At most three ragdolls at a
   time move with nothing but their own idea behind it (`Life.NECKS`); one whose wish stands keeps its place until it
   sleeps, five seconds at most, or somebody afloat would hold it for good. In the moments of a calm release
   ([0530](0530-the-ragdoll-joints-and-the-bullet-holes-are-on-by-default.md)) the muscles wait, and come from nothing
   after it.
3. **The anatomical ranges include the shoulders and clavicles**, with the numbers measured for the bodies the active
   ragdolls move (`M.SHOULDERS`). SCMI's ranges about the A pose (x -15..20, y -40..32, z -80..25) left out arms that
   hang and a hand on the belly, so neither gravity nor a muscle could bring them there. The same numbers for both
   mean one build of a character.
4. **An elbow gets the ligaments it lacked.** The game's ragdoll joint turns the child about x first, then y, then z,
   so a forearm that may turn 85 to 90 degrees about its length also folds to the side. A term of the joints (`side`,
   free within 10 degrees) holds the hinge.
5. **A limb that bears the body has the carrier's own mass** (`A.Bear`): the bodies from a frozen limb, from the one
   in the physics gun's beam or, when the ragdoll is tied to something, from every limb up to the trunk, for as long
   as it lasts. Real weights make a hand 0.39 kg between the pin and 70 kg, and the engine's own repair of a stretched
   ragdoll moves the child to its parent's joint, frozen or not.

## Consequences

- It needs the dynamic joints, which are on by default since 0530.
- Strengths are about two thirds of a person's, and a pose uses about half of that: a head weighs 5 N m on its neck,
  an arm held out 7 to 10, a thigh with the knee bent 30, and the game's gravity is half as strong again as Earth's.
  Enough to reach, draw in and sit, never to stand.
- Held in two places by hand, only a blow moves the ragdoll; one frozen all over or made a statue is a picture.
- Whoever sits, both thighs bent, the chest upright and something under them, holds their back; whoever is merely
  upright, on a rope or welded to their feet, does not sit down. Hung on a rope a ragdoll is limp and its head hangs:
  only a frozen limb or the physics gun counts as being held.
- Each character's ragdoll is built once more: the ranges are part of the build.

## Alternatives considered

- **Forces from outside, as EEER's**: bodies crept and rolled.
- **Heavier hands for good**: the weights were tuned with them. **Weights off while held**: a ragdoll dragged by the
  chest would feel different.
- **A taught "unfolding" after a fall**: of 35 drops from 120 units with the new joint defaults every one came to rest
  low by itself, the pelvis 3.4 to 7.2 units over the floor.
