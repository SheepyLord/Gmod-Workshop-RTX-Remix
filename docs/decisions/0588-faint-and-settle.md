# 0588. Fainting, passive reactions and nearby help share the character clock

Accepted for the local Alive 5 build on 2026-12-25. Package only.

## Why

The requests distinguish a prop placed for posing, a temporary faint and the four stages that follow fatal
damage. In the previous build lifting a passive body could play the same reaction as a real impact. The resting
finger solver could also hide the gesture that the life layer was trying to draw.

## Decision

Fresh library ragdolls begin lifeless. The host can still set Awake or Asleep as the default. A stored choice,
an explicit Bring to life action and the transfer from a player or NPC determine their own state.

A short release starts from the current pose. The last look eases away as one wrist, elbow or heel gives way,
then the fingers relax. Temporary fainting and the final unconscious stage have different clocks. An interrupted
faint discards the pending cues. The existing deadlines still apply to the whole transition, including a burst
that cuts it short. Short sequences vary by side, joint and rhythm with progressively longer rests. A real impact
can restart a brief recoil and a slower settling movement after the autonomous motion has ended.

Use at close range can help a temporarily fainted ragdoll wake and direct a short look at the helper. A downed
character who can still respond may look back and move a hand. Neither action changes the time of death.
Water rescue retains priority. A lifeless prop and a dead character remain passive.

The current owner of a hand animates its fingers. The Source solver blends a staggered curl into the joint
targets before resolving contact. Active ragdolls keep weapon grips. The native fallback runs when the hand
has no other controller. Tools retain their poses. A physics gun pickup, held floor contact and a gentle release
do not start a post-death reaction. A direct shot or an actual landing can still register.

## Consequences

The life settings still govern each effect. The timing varies with the character and the event. The closest
bodies get the full joint simulation. Once activity ends the body can rest. This extends
[ADR 0576](0576-four-stages-from-life-to-death.md) and
[ADR 0577](0577-what-strikes-the-dead-shows.md).
