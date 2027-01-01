# active_muscles.lua

A moved character's own muscles, for the Dynamic Active Ragdoll (on by default since ADR 0578). The server's alone:
[active.lua](active.lua.md) includes it and calls it, nothing here runs by itself.

The engine is good at standing, stepping and falling. In three states it had nothing to say and a character looked like a
thing: carried by the physics gun it hung like a statue, lying it never moved, and at death all of it let go in one tick.
In those states the game's own physics has the body, the engine leaves it out of its steps (the module's `Pause`), and
this file moves the limbs. A step is most of what a body costs: over the stage's scenes the engine solved a body in 43 %
of the ticks it did before, a lying one in 13 %, a hanging one in 12 %.

- **How a limb moves.** A director says where its hand or foot is to be, which way its elbow or knee points and how
  strongly (`U.Aim`, `U.LimbTo`, `U.Loose`); the place glides, so no decision is a jolt. `U.Work` turns the two long bones
  there ([active_moves.lua](active_moves.lua.md)). All that hangs beyond a joint swings with it, and the trunk gets the
  opposite of all of it, momentum and turn: in the air the whole body goes nowhere and does not begin to spin. Pushed off
  from nothing it would be weightless.
- **Upper arms.** When choosing how the elbow bends, `aimed` first prefers a low elbow that can still reach
  the hand target. `V.ArmGoal` then limits any remaining high reach relative to the chest. The motor controls
  the speed and force of each movement. The same checks cover a held body, one on the ground and an arm
  making a gesture over the balance animation.
- **A leg that lies is half as strong again (`U.KNEE`)**: a knee is drawn up slowly against the whole leg's weight; at the
  strength of a leg that hangs it only twitched.
- **Calm limbs do part of it (`U.EASE`)**: while something holds her a limb that neither kicks, pulls nor holds on does 25 %
  of what its muscle wants in a step. With all of it a joint that was put right in every step by both the muscle and the game's own solver trembled.
- **`U.Begin(st, kind, now)`, `U.End(st, plain)`**: the body is this file's (`st.muscle`), or the engine's again: with a
  fresh agent in its pose, since the old one knows only the place where it was left, and fresh ground if it is elsewhere
  now. `plain`: something else says where
  the body is (a get-up, an agent that stands it), or nobody asks again (a corpse).
- **Carried (`U.Held`)**: `caught` for half a second (knees up, hands up, a look at the floor), then `bout`s of struggling
  (hands at what holds it; a knee comes up with the shin hanging from it, the foot treads down, then the other), `test`s of
  the hold (a pull with the free limbs and trunk) and `hang`s between them (one hand holds on,
  the other sinks, breath; never twice on end while it is fresh). How long and how strong is drawn each time. It wears
  itself out (`U.WEAR`), whether or not the player lets held bodies tire; exhausted, nothing is left but the neck. Limbs
  are steered by its own body, not by the world: a goal hung in the world tipped the light hips and both legs swung like
  a pendulum. An elbow and a knee are `U.FAR` times as strong for what they move as the whole limb. Near the ground a foot
  feels for it (`U.FEEL`). A hand goes to what holds it no further than its shoulder has it easy (`U.EASY`). Where it looks
  (`U.GazeAt`, which the neck and the life layer's eyes follow): at who has it, most of the time; at the hold when it
  pulls; up, in the middle of a hard struggle; now and then aside or at the floor. One who stands behind it gets a glance over
  the shoulder at the start of what it does (`U.GLANCE`); then it looks before itself. Upside
  down the arms reach for the ground; lowered, the legs do. The held limb is the gun's. `U.TWIST`: the grip resists its
  turning about it (hung by a hand and kicking it span at up to 740 degrees a second).
  Setting `mmdhl_active_ragdoll_struggle` (60 %; 0: it only hangs and looks).
- **Over the engine's balance (`U.Arms`)**: the motors for the arms' gestures and the head's look, and the turn the chest gets
  about its joint with the belly so that the body as a whole is not turned (exact, a 3 by 3 solve; at most `U.BRACE`
  degrees a second a step). During a brush of the brow and its lowering, that hand alone also eases toward
  its bind rotation on the forearm, projected into the carrier's own wrist limits. This uses the regular
  hand motor's strength, speed and acceleration limits. Its contribution enters the same chest reaction.
  The test adds it up again from the motors alone. See [ADR 0771](../../../../../docs/decisions/0771-brief-active-joint-motion.md).
- **Lying (`U.Lie`)**: first nothing, the breath is out of it; then, from a plan drawn once, a hand to where it hurts, the
  head lifted to see who did it, one knee drawn up slowly that stays up, the other arm drawn in; later one slow shift every
  four to nine seconds, each time of something else, and rest; before it gets up it gathers itself. **The trunk is never moved** (the user's word of 2026-12-03 on a body that "keeps rolling"): what a limb pushes,
  the floor holds. Its own movement does not start the plan anew, a shove onto another side does, and a hit
  (`U.LieHit`). Setting `mmdhl_active_ragdoll_ground_writhe` (55 %; 0: it only lies).
- **Dying (`U.Die`)**: the muscles hold the pose death found it in and give way one after another. The legs still bear a
  share of the weight that fades in under a second, one before the other, so it sinks through its knees: before, the hips
  fell as freely as without legs (32 units in 0.33 s, now 0.5 to 0.6). A shot in the head ends all of it at once.

Tests: `tools/tests/test_hotloader_active.py` (scenarios `muscles`, `carried_struggle`, `dying_muscles`,
`small_floor_writhe`).

A disabled wound response also releases the arm of a prone Life character. Other poses still use contact and support.

## Ownership during a release

A character with a Life seed uses an independent movement sequence for its pauses,
which side moves and the timing of the final release. Anticipation and economy of
movement affect the timing of a grounded plan. A prone body no longer draws up a flat
leg as part of its ordinary rest. An available hand may accept the contact module's
brace when no higher-priority action uses it.

`U.Held` discards goals on a limb claimed by the beam. A pull no longer adds upward
velocity to the rest of the body. Each foot can find support as the body is lowered.
In water, remaining reserve scales effort. Exhaustion clears the current targets.
`U.Die` reads relative spin and starts from the current joint rotations. It rechecks
support below the feet and stops using a limb that becomes occupied. This only changes
the existing muscle step and adds no background work.
