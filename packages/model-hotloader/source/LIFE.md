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
   sets keeps that region, and for a second and a half after it is gone. The same for eyes and fingers a tool has posed.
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
| `"living"` | an NPC or a player the game animates | everything: the head up to 36 degrees from the animation, the chest 9 |
| `"limp"` | a ragdoll the game's physics moves | face, eyes, hands, the head up to 8 degrees; ribs, belly and shoulders breathe without waking the hair |
| `"driven"` | a body another engine moves | the same |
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
everybody sees the same. Moods do not change by an event: the lasting part is `LifeMood`'s.

A body at rest follows gravity. A hit, a landing or pressure produces a quick recoil followed by a held pose
that relaxes over several seconds. A volley shares one settling motion. Tool pickup and release leave a
passive face alone. The `nerve` and `stiff` events can move fingers. Once the body is still, `LifeInfo(instance).quiet`
returns true. `LifeInfo(instance).settling` reports the remaining movement after an impact.
`LifeMouth(instance)`: where her mouth is in the world and which way it opens, six numbers.

### `LifeSpeak(instance, track, rate[, seed[, kind[, age]]])`: lips to a sound

One byte a step, `rate` steps a second (5 to 120), at most 4,096; in the same moment as the sound, or `age` seconds after it.
`kind` `"cry"` (default), `"grit"`, `"breath"`, `"voice"`: the bytes are loudness, 255 the loudest. `"lips"`: shapes, bits 0 to 3
how far open, 4 to 6 which (0 rest, 1 a, 2 i, 3 u, 4 e, 5 o, 6 lips shut, 7 teeth). `LifeSpeak(instance)` ends it.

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

### Face Poser

`LifePose(instance)` in version 5 returns a sparse Lua table. Each key is the 1-based index of a mapped facial
morph. Each value is its displayed weight, including the flex scale and the live contribution, before a group
expands into its children. A missing layer returns nil. Reading leaves the current pose, controller and saves
unchanged. To capture the displayed face, the tool samples these weights once and stores the accepted selection.
While the player edits, the layer leaves the mouth, lids, gaze and facial expressions to the tool. **Resume live
expressions** restores the preceding facial controls and detaches the tool. Bone-driven gaze is outside those
sliders. The older `GetMorphWeights` continues to return the underlying pose.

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

## All characters: `LifeSettings(name, value, ...)`

`on` (1), `feeling` (100, percent: how strongly faces and bodies show things, to 150), `idle` (100, percent), `breath` (100,
percent, to 200: how large a breath is; 0: nothing moves with it), `gaze hands lips` (1), `resting` (8: how many of those who lie still do more than blink at a time, the nearest), `near` (1200 inches: hands move
at ease), `far` (3500 inches: beyond it the face alone, a few times a second). Out of sight nothing runs, and nothing of who is
switched off, posed, or dead for a while.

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
