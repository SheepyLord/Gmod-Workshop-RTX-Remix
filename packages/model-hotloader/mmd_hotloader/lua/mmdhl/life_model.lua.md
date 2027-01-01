# life_model.lua

The voice selector has its own seeded sequence. Selecting a different take or
muting a listener cannot consume the next head injury decision.

`K.Step` integrates an ache from injury and sustained pressure. Posture can
increase current discomfort without adding to cumulative damage. The result
feeds the face, breathing effort, wound protection and recovery. A manually
sleeping character ignores ordinary attempts to rouse it. Faint recovery
waits while held, pinned, unsupported or immersed. A sleeper returns to sleep.
An explicit negative support report takes precedence over a quiet physics
object. A missing report preserves the existing support checks.
`K.HeadRoll(m,percent)` uses an independent seeded stream for each actor.
Only full revival retires the old swim reserve, including references kept
by an earlier controller. Ordinary Wake preserves that same reserve.

The mind of a character (`mmdhl.life.model`): arithmetic without one call into the game, so
[hotloader_life_harness.lua](../../../../../tools/tests/hotloader_life_harness.lua.md) runs it under LuaJIT. Both realms load it: the
server keeps the minds, a client only those of corpses no server knows. [life.lua](life.lua.md) says how the parts fit together.

- **Who she is:** `K.TEMPERS` (balanced, cheerful, gentle, shy, brave, cool, sleepy) give five numbers (timid, lively, tempo, warm,
  tough), each moved a little by the character's own seed. `K.OwnTemper(K.Hash(asset))` is the temper of a model nobody chose one for.
  [The movement layer](life_last.lua.md) extends these profiles with seeded anticipation,
  movement economy, social attention and expression strength. `K.Moods` presents a
  sore joint through the existing face channels. A separate sequence times voice cues.
- **What she feels:** `K.Step(m, now, facts)`, a few times a second; the result does not depend on how often. Pain is two pains, a first
  that is gone in seconds and a second that comes a second later and lasts; then a soreness for a minute. Fear rises at once and
  leaves slowly, and leaves her wary; a threat that does nothing wears off. Strain tires. Breath takes half a minute to calm. When the
  worst is over she takes one deep breath (`K.Relief`). Alone, or lying in peace, she grows drowsy; eyes on her or anything that
  happens wake her. `scale` in the facts stretches how long it all lasts.
- [Joint discomfort](life_strain.lua.md) can reach the strain expression without increasing the pull signal or starting a new movement. Overstrain contributes to pain independently of an injury.
- **What happens to her:** `K.Happen(m, now, kind, strength, how)` with `kind` one of `K.HAPPEN` (hit, miss, startle, bang, lift,
  release, drop, land, cold, air, touch, bump, dazzle, greet, dance, notice, photo, friend, loss, heal, effort, rise, sigh, faint,
  wake). It returns what is
  to show at once; the rest of the reaction (the cry a tenth of a second after the jolt, the look at the wound, then at whoever did it,
  the second pain and the hand to the place) lies in her queue: `K.Due`, `K.NextAct`. Starts wear off with repetition.
- **Whom she looks at:** `K.ChooseLook(m, now, list)` weighs what there is to see by kind, distance, side and how new it still is. A look
  into somebody's eyes lasts about three seconds, shorter for a shy one, and ends in a pause.
- **Trust** (`K.Trust`, `K.AddTrust`): who hurt her is watched in short, wary glances, or past them by a timid one; a greeting or help
  brings trust back, and time does (half of the way in two minutes). Eyes that meet hers are answered with a smile by a warm one.
- **Sleep:** one who dozed off by herself wakes at a noise, a touch or a long look from close by; one who was put to sleep (`bed`) goes
  back to sleep when it is quiet. After too many hits a ragdoll faints and comes round.
- **Temporary fainting** uses [life_last.lua](life_last.lua.md) to let the current pose and gaze go gradually.
  The `twitch` fact controls the amount of involuntary movement from 0 to 1.5. A wake, a death or the start of
  drowning cancels pending cues from a temporary faint. Waking returns the fingers to automatic control.
  Picks and releases are silent while unconscious or dead. A shot and a landing remain separate impacts.
- **When nothing happens:** `K.Idle` plays one small act of `K.IDLE` every five to fifteen seconds, never the same twice in a row: a
  look into the distance, a smile, a hand she looks at, a hand to her hair, her cheek, her neck or her other arm (`K.HANDSOME`;
  somebody who watches her for half a minute has seen one). Breaths, blinks, sighs and the weight that goes from leg to leg are the
  natives' own.
- **A smile** belongs to a look (`K.LookAt`): it comes when the looks meet, not each time, and with the look away her face is plain
  again.
- **A blow and its pain** are two things: `blow` (how hard the body is struck) and the strength of the hit (how much it hurts).
- **An injury stays visible through a change of body.** A hit or hard landing records its time and peak on the mind.
  `K.Moods` holds the expression for roughly two to three seconds at the default setting, then eases it into the
  underlying ache. The lasting setting scales the timing. Healing reduces the hold. `f.ragdoll` includes active
  bodies, `f.resting` identifies one the controller has let lie, and `f.lying` covers a resting physics body.
  These facts change how an injury looks. Handling a prop or laying a healthy character down cannot create one.
- **After a fatal hit**, `K.Moods` reads the existing plan from [life_last.lua](life_last.lua.md). Pain and fast,
  deep breaths lead, then worry and fatigue come forward. The mix varies with temper, the injury and the clock.
  A reach (`workAt`, `work`) or looking at the injury tightens the face. Looking up at a visitor softens it.
  Neither changes the remaining time. The final hand release eases these signals away with awareness, as does
  a temporary faint on its own clock. The passive body sends no voluntary expression or breath. A blow still
  drives the physical response in the natives, including after the last spontaneous movement.
- **Delayed pulses** marked `autoPulse` expire in `K.Due` after half a second. A fresh hit takes priority for
  1.05 seconds. Both rules apply only to automatic pulses. An explicit hit, wake or hand release keeps its place.
- **Voice timing.** A stronger cue can interrupt a weaker cue after 0.12 seconds. Each moment has its own
  minimum gap. At the default rate an unprompted sound reserves the next 40 to 90 seconds. A player can
  set idle and sustained reaction rates independently. At zero, the ongoing voice stops and a physical
  reaction still gets its turn. The repeated strain, fear, chill or weak injury multiplier is 1, 1, 0.6
  and then 0.4 until a new category or a gap over 25 seconds. The per-event strength is quantized to
  fifteenths and then shaped by the [client mix](life_voice.lua.md). `K.MaySpeak` also returns the reason
  and any deadline when a sound has to wait. Changing the frequency rescales pending vocal pauses without advancing physical events. `K.Pitch` aligns the server's channel reservation with playback.
- **The end:** `K.Die(m, now, sudden, seconds)`: her last seconds, less after a sudden death.
- **The face of somebody who swims** (`f.swims`, `m.toils`): working and worried, beside her own strain and fear, so that it tires her no
  more, says nothing and is gone two seconds after she lies on land.
- **A wound is not forgotten at once:** in the half minute after a hit she looks at the place two or three times (`mild` acts: they wait for
  their moment some seconds and give way to whatever else holds her eyes).
- **Nobody there** (`K.Absent`: unconscious, going, dead): `K.TOUCHES` alone reach her; the act's strength goes by the blow, her limb gives.
- **The lungs.** `K.Lungs` and `K.Pressed` delegate to [life_drown.lua](life_drown.lua.md).
  A dry chest rebounds after a real contact. Pressure and water restrict what it can hold.
  A submerged expansion adds no gas. The separate breathable reserve only recovers with air.
- **On the wire:** `K.Pack`/`K.Unpack` (all feelings in two whole numbers of at most 31 bits, with a dead band so that nothing flickers
  over the net), `K.PackLook`, `K.PackWho` and their opposites. The existing breath field carries the effort of
  breathing while fading. Sampling the face consumes no random numbers and schedules no new events.

Every pause and choice is drawn from the character's own dice (`K.Rand`), so nothing loops and a test can repeat an evening. Every list
is bounded: 28 acts, 32 remembered people, 4 recent small acts.

A temporary faint records who helped. A normal wake after that interaction can direct a short look toward the helper.
An explicit revival releases the old speech reservation so the last exhale cannot suppress the first new breath.

Enemy composure blends the earlier combat expression with the ordinary reaction. Account for the fear change applied in the target before blending the final display. This lets the full setting reproduce the 0.3 × 0.4 response while a midpoint preserves half the original difference in a steady scene. The test retains the former hostile contrast at 100 percent.

The air reserve for a passive contact still recovers over three seconds. Its late capacity eases
from 80 to 40 percent over seconds 160 to 200, removing the jump at three minutes. Keeping the
fraction spent makes a resting body's reserve independent of the number of observations.

`K.PLAYER_REACTIONS` enumerates seven social or quiet reactions whose player scope belongs to
each listener. A low scheduling rank alone no longer decides that scope.

`K.CanCare` applies the same awareness and pain conditions during witness
selection and when the resulting action reaches the mind.
