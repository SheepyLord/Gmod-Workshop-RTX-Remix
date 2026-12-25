# 0585. Which way a finger bends is said once, and never by an end bone's axes

- **Status** Accepted 2026-12-24: the user's "The finger thumb could go reverse in direction", with a picture.
- **Scope** The Model Hotloader's `mmdhl/anatomy_model.lua`, `active_model.lua`, `active_hands.lua`; its natives
  `hands/hands.hpp`, `hands/hand_model.cpp`, `life_anatomy.cpp` and the thumb's numbers in `life.cpp`. Package only.
  Extends [0295](0295-realistic-ragdoll-joints.md) and
  [0437](0437-relaxed-fingers-survive-server-side-bone-changes.md) (the relaxed fingers).

## Context

- A carrier has three bones a finger. The importer turns the first two so that they run to the next joint; the last
  has no next joint and keeps the reference skeleton's axes, the same in every character. The relaxed fingers took
  that axis for the last phalanx. All 1,466 hands of 733 stored skeletons were wrong by it: a thumb's tip stood
  24 degrees back in the median and 50 in the worst, the other end joints 20 to 37 degrees too straight.
- The thumb's outer joints bent half toward the palm in every layer. A thumb's pad faces across the hand.
- Its base was measured against the line from the wrist's joint, which is no bone: thumbs were turned out of
  opposition by up to 87 degrees.

## Decision

1. **The last phalanx runs on from the one before it.** No layer reads an end bone's axes as a direction.
2. **Which way a segment goes as its joint flexes is said once in Lua** (`A.FINGER_TOWARDS`, `A.THUMB_TOWARDS`, used
   by `A.SetupHand`) **and once in the natives** (`flexesTowards`), with the same numbers. A thumb's outer joints go
   across the hand, as the meshes of 881 thumbs have it.
3. **The thumb's base counts from the pose it is modelled in.** One modelled more bent than a relaxed thumb is not
   straightened.
4. **A relaxed thumb** rests at 16, 20 and 16 degrees and ends at -10, -5 and -5; it depends on wrist and forearm less
   than half as much as before, so no position of the wrist turns the tip back.
5. **A lying hand is a cascade**, the index straightest and the little finger most curled; the means stay those of
   0295's source.
6. **Driven hands** keep the angles of their four fingers and get new ones for the thumb.

## Consequences

- Hands whose thumb's end lies more than 5 degrees back: 1,431 of 1,466 before, none now; with the wrist bent and
  turned in as far as it goes 25 (offline, all stored skeletons). In the game five looks over 44 s at one that had
  been shot: 12 to 18 degrees, never back.
- Some thumbs are modelled with their end up to 19 degrees back. They show it at a finger curl of 0 %, and up to
  14 degrees of it in a hand spread to break a fall.
- A new layer that moves fingers takes `A.SetupHand` or `flexesTowards`.

## Alternatives considered

- **Mending the thumb alone**: the other end joints came from the same line. **Writing the tip into `rig.json`**:
  every stored skeleton would have to be built again.
