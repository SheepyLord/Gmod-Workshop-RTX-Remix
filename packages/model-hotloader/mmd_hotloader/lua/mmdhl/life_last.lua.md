# life_last.lua

The [life layer](life.lua.md) uses this module to choose and time movement on a downed character. The
server runs it for the bodies it owns. A client runs it for a corpse visible only in that game. The module
uses the character's own random sequences and game time. It touches no files, settings or game entities.

## Timing

`K.Die` calls `L.Begin(mind, now, sudden, seconds, known)`. The plan uses the injury, whether the character
was running, posture, personality and the host's duration and twitch settings. `L.Stage(mind)` and
`Life.Stage(ent)` report four stages. An ordinary living character starts at 1.

| Stage | Plan | Movement |
|---|---|---|
| 2 | `falls` | A runner can take a few diminishing steps. A standing character starts to sink. The hand nearest the wound can hold it while the other breaks the fall. `L.Down` takes over the current pose when the active ragdoll finishes the fall. |
| 2 | `holds` | A character still aware of the player can look up, reach out, try to rise, turn or draw up a knee. The default is centered on 45 seconds. Blasts and other sharp impacts can shorten it. |
| 3 | `lets` | The gaze has lost its target. The head settles, breathing slows and short groups of pulses become smaller and less frequent. The default is centered on 35 seconds. Drowning has its [own timing and rescue](life_drown.lua.md). |
| 4 | `nerves` | At the default, 14 to 21 groups share about 58 to 82 seconds after the last breath. A head shot usually shortens this to 8 to 13 groups over 36 to 56 seconds. A long unconscious phase leaves less strength in the first group. |
| 4 | `still` | The autonomous sequence is complete. Cleanup can count the time at rest through `Life.Still(ent)`. Later impacts can still move the body. |

`L.Step(mind, now)` advances the first three parts of the plan. `L.Nerves(mind, now, held)` returns
the next time to check the last part, or nil once it finishes. The clock advances when a player
carries or freezes the body or turns off automatic twitches. Missed movements are discarded.
Zero twitch strength disables the pulse groups. A zero duration skips the corresponding
intermediate stage. When both durations are zero the death cue is due on the current
simulation step, so the ordinary dispatcher can deliver it exactly once.

## From an intentional movement to a reflex

`L.BAG` chooses larger movements and `L.EYES` chooses looks. A hand may return to the injury, reach for a
visitor or release. Lying face down gives different choices, such as trying to push up on the forearms.
`L.Upper` finds the uppermost side. `L.Pace` increases the time between movements. `L.Says` spaces
voice cues. At the default rate, spontaneous cues are separated by 3 to 5 seconds at first,
6 to 10 after 12 seconds and 10 to 16 after 35. A matching physical effort may anticipate a cue
by up to 1.4 seconds. A feeling can recur after another sound. Fear depends on current distress,
temper and remaining strength. Coughs require a trunk wound and become less likely after each
occurrence. At zero sustained reaction frequency, the cough motion remains. These cues stop
at loss of consciousness. Each large effort records `workAt` and `work` for the matching
expression and breath.

Over roughly the final four seconds of normal awareness the current reach stops at the resolved
pose. A blink interrupts the gaze. The shoulder, elbow, wrist, hip and knee lose effort at
different times. The hands relax in sequence.
The injury site biases the choice when both sides are free. The same limb can catch briefly
as the gaze fades. The remaining awareness eases to zero within 1.45 seconds of the transition.
A short stage shortens the movement. `L.Hurry`, `L.Fells` and `L.End` still shorten or interrupt the
plan on further damage. The transition cannot delay a deadline.

`L.Faint` and `L.FaintStep` handle temporary fainting within the original recovery time.
Waking, rescue or death clears pending acts. `L.Nerve` varies the order and spacing of ten short sequences.
A calf can lead a foot, a wrist can lead fingers and a lid can flutter alone. Later pulses get weaker.
After the final exhale a burst can briefly repeat on one joint, with the same direction and base angle.
The last movements usually involve only fingers, a foot or a lid. A limb that failed to move gets
a short rest so the other side can respond. A roll can uncover it for a later group.

A head shot with the option enabled skips the intentional stage. The arms may stiffen briefly as
the character settles. The shorter unconscious interval usually lasts 10 to 25 seconds. With its
duration set to zero the character goes directly to stage 4. A second fatal shot after the first
burst can end either stage early.

## Playback and limits

The mind sends acts through `K.Do`. `L.Pose(body, now, act, base, mind, lifts)` plays them through
[life_body.lua](life_body.lua.md). `base()` supplies current joint angles and `lifts` can select
a direction clear of the floor. A relative movement is limited to the room left in the pose.
The shoulder limit still applies after blending. The muscle moments stay inside the joint pair.

- `L.Rank`, `L.Takes` and `L.Place` share the host's movement limits among nearby characters.
  Defaults are six moving bodies, four of them passive. A brief fade softens routine changes in priority.
- `K.TOUCHES` accepts hits, landings and pressure. A physics gun pickup and a gentle release are silent.
  A direct hit takes priority over nearby automatic pulses. `L.JERKS` sets the response by body part.
  A volley uses one layer with a stable starting pose. The contraction holds briefly, then yields over
  about a second. An elbow or knee can catch once on the way down.
- `L.Reflex` keeps the full nerve response for 30 seconds. That component fades by 90 seconds.
  A later impact still acts on the joint. A current, a weight and a real landing retain their separate
  responses. The [native layer](../../../source/LIFE.md) drives the visible face.

When a conscious character has been lying face down for a moment, the chest and head can ease toward the nearer cheek once. The neck keeps its existing direction and the turn stops at 54 degrees. A hold, a fixed pose, water or the end of awareness cancels the attempt. No camera placement is involved.

## Motion options and crowd limits

`L.Begin` selects the quiet variant using `quietChance` and scales its effort, preferred actions,
pauses and pulse amplitudes with `quietStrength`. Both parameters are fractions. Their defaults are
0.20 and 0.75. A quiet character can still push up or crawl when physically able. At full strength
the two variants have identical weights. At zero, the quiet plan can still look, breathe and relax
while omitting deliberate movements and automatic pulses. Both variants respect the wound, grip and
small movement switches. A nonzero twitch setting retains at least one scaled group after a normal
death. Zero suppresses that train.

The optional upright motion checks for support before using a brief stance or a step with a yielding
knee. It uses the same joint motors as other gestures, so the feature cannot force a body to stand.
A new hit or hard landing can interrupt it. The active engine, a held body and a fall without support
all retain their own motion. Running on and the ordinary brief tension remain independent choices.

`L.Limits` sets the moving, passive and automatic limits. The latter two fit inside the previous one.
`L.Contact` marks a fresh impact on a moving character immediately. `L.Takes` can give an incoming
impact the lowest-priority slot without adding a body. A brief pulse can similarly displace a more
distant spontaneous movement. A longer gesture can wait for the outgoing motor to fade, at most
0.4 seconds. Expired requests never build up. `L.Pressure` records whether mind updates have been
exceeding the server's existing time budget. Sustained pressure defers automatic movements with a
known obstruction while keeping direct contact eligible.

A glancing hit biases both a conscious flinch and a passive recoil toward the direction
of the blow in the body's frame.
A deeply bent knee or elbow can open instead of pulling farther into its stop. During a volley,
the same limb keeps its base and a quick weaker hit preserves the earlier excursion.

Competing contacts use the shared 1,100-unit watcher range, visibility
and the supplied set of targeted bodies. `L.Takes` can replace an equivalent
direct contact with a fresher one. An unseen distant impact cannot take
the motor from a nearby direct contact. Automatic pulses still yield first.

When a reduction in the movement or passive limit displaces active
contacts, the controller ranks them using the current aim. A stable
limit causes no extra aim sampling.

## Choosing an available movement

`L.Traits(temper, seed, out)` extends each of the seven existing profiles with
anticipation, economy of movement, social attention and facial emphasis.
`L.Expression(mind, moods)` applies these to the presented face while the character
is aware. Measured discomfort can tighten the expression without an impact.
`L.Side` uses the free side first and remembers the previous family and side.
The gesture table also checks whether the planned action can use the arms and legs
it needs. A hand that was on a wound stays there on transfer when possible.
Without that contact the ordinary weighted choice, including rest, applies.
`L.Allowed` checks an act again at dispatch, keeping hand releases available even
when a delayed reach has expired. A late visit to the last pulse train skips
expired groups.

`L.CueSeed(mind, kind)` keeps an independent visual sequence for each kind of
event. `L.VoiceDice(mind)` supplies a separate sequence for sound selection and
timing. Neither consumes the random stream used for movement and stage deadlines.
The existing compact messages, controls and hooks keep their meanings.
