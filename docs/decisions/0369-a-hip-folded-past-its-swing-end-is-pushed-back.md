# 0369. A hip folded past its swing end is pushed back

- Status: Accepted 2026-12-06, the user's request in their game: "The ragdoll's thigh can raise very high up and rest
  in a pose that is not possible for a real human in a ragdoll state when face up, and only possible when being pushed
  to with some resistance force on joint or when facedown and being held by body weight."
- Adds to [ADR 0295](0295-realistic-ragdoll-joints.md) and [ADR 0304](0304-passive-ragdoll-joints.md) (the passive
  joints); [ADR 0299](0299-anatomical-joint-ranges.md)'s hard ranges are unchanged.

## Context

Two Model Hotloader ragdolls lay on their backs in the user's game with the Dynamic Ragdoll Collision Joint, its
anatomical ranges, body weights and the sleep on, limpness 50. Three of their four thighs were folded up past
vertical, knees by the chest, and stayed there (probes of the running game, read-only; `docs/RESEARCH.md`, "A thigh
folded on its back"):

- **On the hard stop.** Each folded thigh's turn from the bind pose, in the thigh's own axes, read 128-130 degrees of
  flexion: ADR 0299's hard limit (z -130). One of them also sat on its rotation stop (x -52.5 against -50).
- **Nothing passive held them back.** The joints read them as flexion 99-120 with abduction 44-82. Riener & Edrich's
  terms, the hip's only flexion moment, came to 0.3 to 2.8 N m, and towards more flexion: their resisting term is the
  hamstrings', which a bent knee (136 degrees) slackens. The thigh's own weight, leaning past vertical, pushed it into the stop with 5-33 N m.
- **The abduction's end could not free it.** On the thigh on both stops the abduction's end pushed with 879 N m
  (before the character's scale of 1.49). The
  joints' driver delivered that step every physics tick, and the thigh did not move: each way out of the corner was
  against a stop or the thigh's weight.

A real hip with the knee bent ends at 120 (AAOS) to 130-134 (CDC) degrees of flexion, measured with an examiner's push.
Lying relaxed on the back, a thigh does not stay folded past vertical: the soft tissue in front of the hip and the
gluteal tissue behind it push it back long before.

## Decision

Each hip gets a fourth degree of freedom, `fold` (kind `cone`): the size of the thigh's swing from hanging, whichever
way, flexion and abduction together. It has an end only: from 85 degrees it pushes the thigh back with 12 N m, rising 7 %
a degree (34 N m at 100, 69 at 110, 139 at 120, 280 at 130). It acts like every other end (along its angle's gradient,
with the limpness and the per-part stiffness; ADR 0304), so the joints stay passive: the harness's closed loops of the
leg still take under 0.02 J. The hard ranges stay as they were. A push, or a body's weight face down, can still fold
the hip against the end, to about 115 degrees under a body's weight (an estimate) and to the hard stop with a push.

A cone and not a flexion end, because a thigh on the flexion stop with its abduction high reads flexion 99: a flexion
end starting near 90 hardly touches it. The cone reads 128 there.

## Tried in the user's game

The end was added to those two ragdolls' running joints (the shipped step and moments; the angle readers replaced by
copies that also read the cone), each time from their own saved pose, woken, and watched for 8 s:

- **85 degrees, 12 N m, 0.07 (this decision), twice.** The heavier character's legs came down flat, its thighs 90 and
  102 degrees from straight up. The smaller character's left thigh came off the stop, once to a swing of 77 and fallen
  out to the side, once to 88 and 13 degrees past vertical, a bent leg with the foot on the ground.
- **85 degrees, 14 N m, 0.07, twice:** the heavier character's legs down as above; the smaller one's left thigh 10-11
  degrees past vertical.
- **90 degrees, 10 N m, 0.07, and 90, 14, 0.08:** off the stop, but the thighs stayed 15-47 degrees past vertical,
  held by their weight and a foot on the ground, the pelvis rolled back by 25-28 degrees of lumbar flexion.
- **95 degrees, 8 N m, 0.08:** off the stop to 110-120.

## Consequences

- A thigh on the back no longer stays folded towards the chest; a bent leg can still stand with its knee up near
  vertical, held by a foot on the ground.
- A seated ragdoll (hip at 90) gets about 17 N m of extension at its hips (Riener & Edrich give 0.3 there): one in a
  chair leans back a little more against the backrest.
- Not tried: fresh drops, other characters, a ragdoll face down. The end's values are estimates fitted to these two
  ragdolls; the stiffness settings scale them like the rest.

## Alternatives

- **A lower hard flexion limit:** a push or a body face down could no longer fold the hip, and a thigh resting on a
  hard stop stays there as before.
- **An end on flexion alone:** misses a thigh folded with its abduction high (above).
- **Starting at 90 or 95 degrees:** tried; the thighs stayed past vertical.
