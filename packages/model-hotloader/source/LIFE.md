# The life of a character: the calls

`mmdhl/native/life.hpp` gives an imported character breath, eyes that look and blink, a head that follows them, a face for
what she feels, lips, hands and a body that starts when it is struck. The add-on's Lua says what is true, when it changes; the
natives make motion of it. Nothing of it runs in Lua every frame but one call with the camera (`mmdhl/native_render.lua`).
Decision: ADR 0537.

1. The layer sits in the native instance (`mmdhl.GetInstance(ent)`), beside hair, holes and fingers, and goes with it from an
   NPC to the body that stands in for it, to its corpse and back.
2. It lies over what is there, the animation's pose, the server's expressions, a dance, and writes into none of it:
   `GetMorphWeights`, flexes, saves and copies never see it, and nothing has to be put back.
3. What somebody else shows on a face stays theirs: an expression of the lids, the brows or the mouth that a tool or a server
   sets keeps that region. The usual release delay is a second and a half. Explicit Resume skips the delay
   for the snapshot, then blends in the live contribution. An independent edit to a region retains priority.
4. An error in it ends the layer (`LifeInfo(instance).error`), never the character.
5. Client only; fields of `mmdhl.native`. A wrong argument answers `nil, "why"`. Test with `native.SetLife ~= nil`.

## One character

```lua
local has = native.SetLife(instance, true, seed)      -- on; a table (below) or nil, why
native.SetLife(instance, false)                       -- off: eases out over a quarter of a second, then the layer is gone
```

`seed` (0 to 2147483647, the same for everybody) decides her rhythm: breaths a minute, how often she blinks, which side she
looks to first, which brow goes up first, which face a blow makes. What is given between `SetLife` and the next frame is there
at once, without easing. `has` says what the model can do: `lids` (`"each"`, `"both"`, `false`), `wide low happy worry angry up
down a i u e o grit smile frown` (booleans), `look` (`"bones"`, `"morphs"`, `false`), `yaw raise lower` (how far she looks with
the eyes alone, degrees), `measured`, `fingers`, `chest`, and `tears sweat blush` (`"shape"`, `"look"`, `false`; a "look" is a
material expression, which costs a draw of its own once it was used).

### `LifeBody(instance, kind[, parts[, seconds]])`: what moves her body

| kind | for | the layer moves |
|---|---|---|
| `"living"` | an NPC or a player the game animates | head, eyes, hands, body and face with the host’s turn limits |
| `"limp"` | a ragdoll the game's physics moves | face, eyes, hands, the head up to 8 degrees; ribs, belly and shoulders breathe without waking the hair |
| `"driven"` | a body another engine moves | the same |
| `"out"` | unconscious | gravity, breath and involuntary motion without deliberate attention |
| `"dead"` | a corpse | nothing of her own after the last breath; what a push, a nerve or gravity moves |
| `"dance"` | a dancer | a small breath: face and body are the motion's |
| `"posed"` | what a tool holds or a hand has frozen | nothing |

`parts` replaces the kind's own choice: a sum of `native.LifeParts` (`mood lids eyes head chest breath hands mouth shiver all`).

### `LifeMood(instance, name, value[, name, value ...])`: how she feels, 0 to 1

| name | what one sees |
|---|---|
| `pain` | worried brows, lids narrowed from below too, corners down, eyes that sink, short breath |
| `fear` | brows up and together, eyes open, small pupils, quick high breath, few blinks, quick looks, trembling |
| `surprise` | brows and eyes up, a small round mouth |
| `strain` | teeth, narrowed eyes, breath held and let go, trembling |
| `effort` | angry brows, pressed lips |
| `sad` | worried brows, eyes down, corners down, from 0.7 a sobbing breath |
| `relief` | soft lids, corners up a little |
| `joy` | smiling lids, glad brows, corners up |
| `curious` | one brow first, eyes a little wider, the head aside |
| `tired` | heavy lids, slow long blinks, the head sinks |
| `anger`, `shy` | lowered brows; looks that leave soon, the head down a little |
| `calm` | slow breath, long rests of the eyes |
| `awake` | 1 awake (as she starts), 0 not: lids shut, a slack face, limp hands |
| `breath` | 0 at rest to 1 gasping; what happens to her raises it by itself, and it falls by itself |
| `shiver` | cold, shock |
| `tears`, `sweat`, `blush` | where the model has them; tears and sweat also come by themselves after a long hurt or strain, behind a blink |
| `fading` | how far she has gone: 0.3 quick and shallow breath, 0.6 uneven with pauses, 1 one small breath in six to nine seconds; from 0.7 on the look loses its goal and the lids sink |
| `held` | she holds her breath, and how much it wants out: 0.2 calm, 0.6 worried, swallowing, 1 the midriff jerks, the lips part and are pressed again |

The first twelve have a face each (`life.cpp`, `feelings`). Several at once are blended by their squares: the strongest shows,
opposites never add up. `sadness`, `curiosity` and `sleepiness` are taken for `sad`, `curious`, `tired`.
`LifeTemper(instance, "lively"|"timid"|"tempo", value, ...)`: her temper, 0.5 like everybody.

### `LifeGaze(instance, target, interest, seconds[, offset])`: whom she looks at

`target`: nil or false (nothing: she looks around by herself), a place, or an entity index, which is followed every frame. An
imported character is looked in the eyes, the local player where the camera is, anything else at its origin plus `offset`
(a place at chest height, a head: without one it is the floor under it). `interest`: 0.2 a glance, 0.5 eyes and some head, 1 a stare; negative: she avoids it. `seconds`: 0
until the next call. `LifeGazeSelf(instance, bone, interest, seconds)`: at a carrier bone of her own.

### `LifeEvent(instance, kind, strength[, direction[, bone[, seed]]])`: what happens to her

`hit startle miss land lift drop release cold air effort cough gasp sigh yawn sob laugh swallow nod shake tilt blink wink faint
wake death press nerve stiff gulp`. `press`: somebody stands on her, the chest goes down and comes back; `nerve` with a bone: a hand
(one or two fingers close), a forearm (all of them a little), the head (a lid, a corner of the mouth); `stiff`: after a shot in the
head both hands are drawn in for `strength` times five seconds; `gulp`: the last one under water, after which she is not awake.
`direction`: where the push goes; `bone`: the carrier bone that was struck; `seed` 0 to 255: the variation, so that
every viewer gets the same cue. The host maintains lasting feelings. Startle, effort and
release also seed short surprise, effort and relief transitions in the client. Per-model overrides
are local to each viewer.

A body at rest follows gravity. A hit, a landing or pressure produces a quick recoil followed by a held pose
that relaxes over several seconds. A volley shares one settling motion. Tool pickup and release leave a
passive face alone. The `nerve` and `stiff` events can move fingers. Once the body is still, `LifeInfo(instance).quiet`
returns true. `LifeInfo(instance).settling` reports the remaining movement after an impact.
`LifeMouth(instance)`: where her mouth is in the world and which way it opens, six numbers.

### `LifeSpeak(instance, track, rate[, seed[, kind[, age]]])`: lips to a sound

One byte a step, `rate` steps a second (5 to 120), at most 4,096; in the same moment as the sound, or `age` seconds after it.
`kind` `"cry"` (default), `"grit"`, `"breath"`, `"voice"`: the bytes are loudness, 255 the loudest. `"lips"`: shapes, bits 0 to 3
how far open, 4 to 6 which (0 rest, 1 a, 2 i, 3 u, 4 e, 5 o, 6 lips shut, 7 teeth). `LifeSpeak(instance)` ends it.
The envelope runs from its own start time. A skipped or slow physics frame advances to the
current sample. The reported mouth amplitude goes to zero when the track ends.

### Hands

`LifeHands(instance, left, right)`: `"auto"` (a soft curl at rest, tight in pain, spread in fright), `"grip"`, `"support"`,
`"fist"`, `"spread"`, `"rest"`, `"limp"`, or `false`: left alone.

`LifeReach(instance, hand, bone, seconds, strength[, way])`: a hand goes to the skin over that bone of hers, stays and comes back
(`hand`: `"left"`, `"right"`, nil the free one); true when one goes. `way`: which way the place faces, x forward, y left, z up of
her body, of her head for a place on the head; without it where the last blow on that bone came from, else its front. A
strength under 0.4 rests loosely, more presses flat. On its way to her other side an arm goes round the trunk in front of it;
the hand then stays where it was laid and moves with what it lies on. `LifeReach(instance)`: it comes back now. Only a living
body's, and never one that holds something.

By themselves, at ease: her weight goes from one leg to the other over planted feet, the shoulders the other way, and the
fingers of one hand close a little now and then.

A living body carries itself by what it feels: bent over a pain and to its side, drawn back from what it fears with the forearms
before it, the shoulders down when tired or sad, up when it strains or shivers. Nothing to call: it follows `LifeMood`.

Fingers: most of the game's animations say nothing of them and leave them some 30 degrees off the model's own rest, the same in
every one of them; the layer turns them from there. Fingers an animation keeps moving, or has put round a gun, are left to it. A living body's hand that a tool has posed must be said:
`LifeHands(i, false, ...)`; in a body that does not move itself, fingers off their rest are taken for posed and left alone.

### Local expression profiles in version 6

`LifeProfile(instance, style, percent, stage[, fitted[, modes]])` applies a model’s settings on
this screen. Use style -1 to follow the host, 0 for dynamic selection, 1 for a wince, 2 for
gritted teeth, 3 for a gasp and 4 for a shout. The local expression gain ranges from 0 to 150%.
The stage follows the existing replication, from 1 for a living character to 4 for a passive body.
Changing the gain leaves the physical response, ordinary breathing and speech controls independent.

The optional `modes` value contains two bits each for tears, sweat and blush, starting at bits
0, 2 and 4. A zero uses the measured defaults. One disables that automatic effect. Two also
permits a separate graphic if its final position fits this face. Three is invalid. Passing
`fitted = true` selects 2 for all three effects. A fitted graphic is drawn only at its endpoint.
Face Poser can always select the original shapes independently.

`LifeMouthMap(instance, slot, index, ...)` replaces the local mouth map as one batch. Indexes
are zero-based, as in `GetMorphWeight`. Use -1 to disable a channel. With only the instance,
the function restores the original map. Supported slots are `mouth_a`, `mouth_i`, `mouth_u`,
`mouth_e`, `mouth_o`, `mouth_clench`, `mouth_pain`, `mouth_pain_open` and `mouth_pain_cry`.
A valid alternative is a lip-panel vertex morph with at least 90% of its movement on the
model’s local vowel vertices. Travel is measured in iris heights. Invalid geometry or duplicate
assignment returns `false` and the failing channel number, retaining the previous map.
The shared model and its original morph list stay unchanged.

The native writer combines eye opening, tired or tightened lids, sorrow and blinking in the
same lid budget. A widened eye can use a measured opening shape, with a reverse blink as
fallback. A verified pain key can supply a single phase of the mouth. The opening, teeth,
vowels and voiced mouth shapes still share the one-mouth limit and update as one region.

Dynamic selection uses the event seed, the character's temperament, current strain and fear,
and the face this viewer actually fitted. A fresh hit avoids repeating the last style when
another one is available. A hit inside the host's repeat window can still reinforce the
current style. The selected side follows the struck limb or the direction across the head.
A changed style carries the current eyelid closure and articulation through the new attack.
The held expression ages through skipped frames, separately from the physics step.

A model with only an open vowel can use a smaller part of it to suggest a clench or wince.
Turning off that opening in the editor removes it from fallback choices too. A quiet
face-down ragdoll uses head orientation and time at rest to estimate space under the chin.
That estimate can miss a support or assume one under a suspended head. It reduces the
automatic jaw opening as a unit, including any fitted closing correction. Manual poses and
explicit speech tracks retain control. Detailed `LifeInfo` reports the resulting mouth
limit and the side of a live hit.

### Face Poser

`LifePose(instance)` in version 5 returns a sparse Lua table. Each key is the 1-based index of a mapped facial
morph. Each value is its displayed weight, including the flex scale and the live contribution, before a group
expands into its children. A missing layer returns nil. Reading leaves the current pose, controller and saves
unchanged. To capture the displayed face, the tool samples these weights once and stores the accepted selection.
While the player edits, the layer leaves the mouth, lids, gaze and facial expressions to the tool. **Resume live
expressions** restores the preceding facial controls and detaches the tool. Bone-driven gaze is outside those
sliders. The older `GetMorphWeights` continues to return the underlying pose.
The snapshot also includes the current model’s selected mouth map. A physical pose or dance
reserves all of the facial channels. No automatic expression is written back into a save or dupe.

### Reading

`LifeBreath(instance)` returns six numbers. The first four give breaths per minute, depth and seconds to
the next intake and release. The last two give the corresponding stroke durations, excluding pauses.
They can be estimates for a breath that has yet to begin. Zero means unknown. A held breath or a dead
character returns 30 for each wait and zero durations. Code for earlier builds can keep using four values.

`LifeInfo(instance)` includes `depth`, `hurt` and `wince` for following the breath and the visible response.
When a rig passes both mouth checks, `face.ache` and `face.acheOpen` give the displayed custom weights.
`LifeInfo(instance)` is a table for
tests and pages; in it `shoulder`, `chest`, `belly`: how far these stand higher or further forward by the breath now (units), and
`quiet`: she has come to rest and is not worked out any more. `LifeInfo()`: `{characters, resting, ms}`, ms the workers' time a frame for all of them.

For a diagnostic snapshot, `LifeInfo(instance, true)` also returns the following fields.

| Field | Contents |
|---|---|
| `policy` | Effective scale, stage, hit style, category strengths, refresh and hold, eye and effect choices |
| `acts` | Each live hit includes the selected style name, requested mode, age, length and merged count |
| `mapped`, `omitted` | Channel indexes, weight and measured travel, or the reason a channel is unavailable |
| `regions` | Manual or animated control of the brows, eyelids, mouth and eyes |
| `track`, `limits` | Envelope position and length, mouth limit, measured eye range and iris size |

The ordinary count query and per-frame simulation do not build these diagnostic tables.

## All characters: `LifeSettings(name, value, ...)`

`on` (1), `feeling` (100, percent: how strongly faces and bodies show things, to 150), `idle` (100, percent), `breath` (100,
percent, to 200: how large a breath is; 0: nothing moves with it), `gaze hands lips` (1), `resting` (8: how many of those who lie still do more than blink at a time, the nearest), `near` (1200 inches: hands move
at ease), `far` (3500 inches: beyond it the face alone, a few times a second). Out of sight nothing runs, and nothing of who is
switched off, posed, or dead for a while.

Version 6 also accepts the following settings. A call takes up to 32 name/value pairs.
The client sends only changes and keeps these fields out of calls to earlier modules.

| Native keys | Meaning |
|---|---|
| `face`, `face_strength` | Emotional expressions and tracking, then overall expression strength in percent |
| `face_pain`, `face_fear`, `face_strain`, `face_effort`, `face_dying` | Independent facial strengths in percent. Dying applies in the conscious decline |
| `face_hit_style`, `hit_hold`, `pain_time` | Style as above, extra hold in seconds, typical time for the softer expression after a nonfatal hit |
| `hit_refresh`, `hit_extend` | Milliseconds since the previous hit to merge it with the current expression, and maximum added time from the first hit |
| `eyes`, `eye_horizontal`, `eye_vertical`, `eye_speed`, `eye_moveback` | Tracking, travel, degrees per second and requested depth in Source units. The fitted depth corresponds to 0.06. The socket bounds the offset |
| `head_yaw`, `head_pitch`, `look_speed`, `body_follow`, `attentive` | Turn limits in degrees, speed in degrees per second, share for the torso in percent, idle attention |
| `grip` | Automatic finger reactions, independent of manual and weapon grips |
| `passive_face` | Face recoil after a physical impact, independent of jaw weight, displaced air and limb motion |
| `passive_eyes` | 0 off, 1 natural, 2 up, 3 keep the last direction, 4 neutral, 5 seeded variation, 6 closed |
| `passive_open`, `passive_up`, `passive_settle` | Minimum opening and upward travel in percent, settling time in milliseconds. Floor contact can still close the eye |
| `passive_roll`, `passive_hold` | Impact displacement in percent and its hold in milliseconds, subject to the lifetime of the physical response |
| `passive_mouth_min`, `passive_mouth_max` | Jaw displacement on weak and strong contact. The original response uses 50 and 95 respectively. The mouth budget still applies |

The host selects socially eligible targets using `eye_range`, `eye_hold` and `attention_arc`.
These do not change the sound range or the characters that can notice an injury.

Whatever moves is skinned, uploaded and traced anew. Who lies still therefore moves 22 times a second, not in every frame, unless
something is happening to her or one would see the steps, and a turn or an iris is given out only when it moves something by a
third of a pixel.

On the reference rig, an idle breath lifts the shoulder by about 0.12 game units, compared with 0.42 after a run.
Most movement is in the ribs and abdomen. Upper arms compensate for the collarbone turn. On a resting body the sleeve
moves with the shoulder at one end and stays put at the elbow. A real impact can still compress the chest.

`LifeView(eye, player, pixels)`, once a frame from `native_render.lua`: the camera, the local player's entity index, and how
many pixels a unit covers at a distance of one. A weight of an expression is written when what it moves has gone a third of a
pixel, so far off only what is held changes anything.

## Wetness: `SetWet(instance, amount[, height])`

With a renderer that can show it (`rtx_wet_api.h`) a character is wet where water was (`mmdhl/native/wet.hpp`): up to its surface
while she stands in it, by herself; then where it reached her. Her body is twelve places, a capsule along a bone each, with an
amount, the stretch of it that is wet and the side. What she is made of dries at its own pace, evenly: skin, boots and metal in 30
seconds, cloth in 60, hair in 90; cloth and hair draw the water up by a hand's breadth, wet hair drips on her shoulders. No drop
is drawn over her eyes, brows and mouth. A renderer of the first version of that interface knows only the water's line.

`WetTouch(instance, kind, x, y, z, reach, top, amount)`: water that reaches her, true when it wetted something. `"splash"` and
`"spray"` fall around (x, y, z), so far across and so high over it, and wet the side that faces it; `"drip"` is one spot from
above; for `"rain"` (x, y, z) is the way it comes from: call it twice a second while it lasts. `SetWet`: `amount` 0 to 1, all over
or up to a height in the world; 0 dries her. False when the renderer cannot show it or the player wants none; `SetWet()` asks that.

`WetSettings(on, strength, seconds)`, for all characters and at once: whether anybody gets wet (off: everybody is dry in the same
frame and nothing is worked out), how wet it looks (0 to 1; what the renderer is told is multiplied by its power of 1.5; 1 with a
renderer that has a setting of its own for it), and how long one takes to dry (5 to 600; 90 as made). `WetSettings()` tells the
three.

## Voiced hit styles and the opening direction

The [articulation decision](../../../docs/decisions/0617-voiced-mouth-shapes.md)
keeps a cry's original clock. A clench changes how far the jaw moves on a peak,
and a gasp shifts the vowel toward O. Explicit tracks still drive their own
phonemes. A closing corrective may need part of the model's opening vowel before
it can be applied to a resting face. The optional `jawSupport` field in the
detailed `LifeInfo` answer lists the measured ratios and reference channel.
The render loop uses cached scalar values only. Neither the input model nor its
Face Poser channels are modified by fitting.

A closing corrective cannot itself serve as a vowel. The need for support
follows the underlying morph across slot changes. If every compatible opening
is turned off, `LifeInfo(instance, true).omitted` reports the dependent
shape and the editor asks for an opening vowel. Its assignment is retained.
The opening reference uses enabled A, O, I, E or U in that order. The fit
adds part of the measured residual to keep the sides of the mouth apart.
A shape that already opens normally has no such correction.
