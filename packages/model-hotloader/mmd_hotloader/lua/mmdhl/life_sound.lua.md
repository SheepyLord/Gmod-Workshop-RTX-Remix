# life_sound.lua

The falls, slides, splashes and steps of Model Hotloader characters (ADRs 0539, 0759), and the table of voices
`life_voice.lua` asks. The Model Hotloader autorun includes the file in both realms. The recordings are the
package's (`NLSounds`, the part `sounds`); without them nothing here starts and the game's own sounds go on.

## Who does what

**The server** knows the contacts. Each of these ragdolls, corpses and bodies that stand in for an NPC (18 physics bodies) has one
`PhysicsCollide` callback:

| Contact | What happens |
|---|---|
| under 22 units a second | quiet stationary contacts need no engine calls. A moving support can still strike the actor |
| from 22, a foot of an upright, balancing character that the active controller allows to step | a step, one a foot in 0.28 s |
| 45 to 70, a hand, an arm or a foot of somebody who has not fallen for half a second, with an ear within 260 units | a very quiet touch, one in 0.8 s: a hand that drops, a heel that comes down |
| from 70 | keep a stock thud where the replacement does not qualify |
| from 80 | report closing speed and the collision sample to `mmdhl.life.Impact` independently of audio admission |
| from 90 | put the contact into the tick's list and remember its position for a possible stock replacement |

At the end of the tick up to three strokes of different limbs go out together, with body part, ground, speed and place.
An impact group is ordered. A light tap can be lost. The same part is heard again after 0.1 s, the same body after 0.045 s unless it is struck half as hard
again. Sliding is looked at eight times a second for bodies that move within 1,500 units of a player: the four heaviest parts that slide. Within 260 units half of that is enough: a heel that pushes over the floor is heard.
How loud a slide is depends most on how much of her slides (`B.SlideLoud`: from two fifths of her weight on it is a body that is dragged; both arms are some 9 dB under it, a heel 20), less on how fast. A body that
falls into water is told when the game says that the water rose on it.

Each listener also checks the 260-unit range for a light touch. Within that range a hand settling on the floor
sounds slightly higher than a heel. Both use the soft recording for that surface at a lower level, without the
low thud of a fall. A touch still requires real contact and never starts a landing reaction by itself.

**Voice fallback.** The [Life server](life_server.lua.md) owns speech decisions.
The body hook only handles thuds and scrapes. Clients report their body bank through
`MMDHL.BodyHere` and verify voice archives separately through `MMDHL.BodyVoice`.
The acknowledgement identifies version 2. A guest missing a voice bank or using an
older index keeps the original for everyone. The probes and sound paths share the
`sound/nlsounds/v2/` prefix, separate from earlier numbered recordings. The same applies when a
listener cannot replay a numbered sentence. The release used the body check for both.

On a recognized substitution, a reliable message to nearby listeners carries numeric IDs,
the cue, take selection, actor indices, original mix and position. It carries no arbitrary
paths. A client verifies that it can start the replacement. When a stock pain sound follows
the corresponding injury, reuse requires a patch that is still playing. Otherwise it replays the
original file or [sentence](https://wiki.facepunch.com/gmod/Global.EmitSentence) locally.
This fallback is needed because a server sound need not call
[EntityEmitSound](https://wiki.facepunch.com/gmod/GM:EntityEmitSound) on the listener.

**Earlier choices.** `Before` reads EEER assignments, overrides and skin choices once.
An exact carrier path wins, including a manual silent bank.
`mmdhl.lifeVoices.Override(model)` returns only an exact, recognized manual choice. A new size may inherit the
latest automatic choice for that filename. A manual override stays with its path. An
ambiguous skin choice does not transfer. These lookups leave the original files intact.

**Each player's game** chooses the take (skin or cloth, part, ground, how hard, never the same twice running), its level and pitch. Under a
landing of the heavy parts lies one low push (`body.weight_hard`, `_soft`, `_hollow` by the floor). `B.Loud(speed)` is the law of loudness; it
was set beside the game's own thuds in the engine's recorded mix. The steps of an NPC in heels or with bare feet replace the game's.

**A corpse that is one game's own affair** (a killed NPC by the game's default, its index below zero; a dead player's body, which each game moves for itself) is weighed in that game by the same
code and heard at once; the thud, which the game makes there too, is silenced there.

**Nothing runs** while no such body or NPC is there: no callback, no hook, no timer. On a client the only hook besides the three that say who is
here is `EntityEmitSound`, while somebody in heels or with bare feet walks or such a corpse lies about; the corpse has the callback and the timer
for sliding as well.

**What is heard first is handed over ahead.** When a character comes that can fall, two takes of a foot on the ground under her, light, middle and hard, and the push under
a landing there are handed over to the engine (`B.Ahead`, once a ground): 21 of 37 recorded falls open with both feet at once. `mmdhl.lifeVoices.Ready(voice)` does the same for the seven clips a
voice begins with. Everything else pays 0.5 to 1.4 ms at its first play, two in a frame at most.

**Breath** (client). `life_voice.lua` says whose turn it is and when the chest begins a stroke; `mmdhl.lifeVoices.Breathe` plays it from her mouth (a sound on an entity lies at its feet) by how near the ear is.
At the ear, with the slider where it is delivered (45 %) and one's own running step at -41 LUFS:

| | at the mouth | arm's length (75 cm) | 1 m | 2 m | nothing past |
|---|---|---|---|---|---|
| at ease | -55 (up to 35 cm) | - | - | - | 60 cm |
| getting her breath back, the first strokes (`wind` 1) | -39 | -46 | -49 | under -60 | 2.5 m |
| hurt, with no extra effort | -45 | -52 | -55 | - | 1.6 m |
| unconscious (`hurt` 2), other strokes: shallow, through a slack mouth | -47 | -54 | -57 | - | 1.5 m |

With her mouth under water nothing sounds. `wind` is let go within ten seconds. 100 % is seven decibels more. One person is heard at a time; one's own character is not heard from its own eyes. The take is as long as the stroke, never the same twice running.
The first version played a breath after an effort at -35 LUFS within a metre, louder than one's own steps, for half a minute, and one's own character's at rest without end: the user found it way too loud.

The table gives reference levels. The 45 percent master and the two default multipliers
retain the release mix. `mmdhl_life_breath_idle` and `mmdhl_life_breath_effort` independently
scale the resting and wind components from zero to double. During injury the [voice controller](life_voice.lua.md) blends the effort
with the hurt breath and fades the level as the chest settles. The character's native instance keeps its turn
when an NPC falls into a ragdoll. Another character must wait for the extra 1.5 seconds of silence.
The picker compares each recording at its actual pitch to the time the chest moves. A short intake can use
one of the quicker takes. If speeding the closest fit up by at most 10 % still leaves it over 45 ms too long,
the stroke stays quiet. No samples are mixed into the pause that follows a long exhale.

**Air that is pushed out of her.** Somebody unconscious or dead has no voice; what strikes her chest, stands on her or lets her fall pushes out the air she holds. `mmdhl.lifeVoices.Puff` says which sound that is and how loud, for `life_server.lua`,
which keeps the filling of the lungs (a blow takes a part of it, the ribs draw some in again within seconds) and sends the moment. At the ear, three metres away, full lungs, the voices' slider as delivered (80 %):

| | pistol .45 | rifle .55 | buckshot .85 | 1 | a step .3 | a crate that stays 1 | let fall .3 | thrown 1 |
|---|---|---|---|---|---|---|---|---|
| LUFS | -32 | -31 | -27 | -26 | -38 | -32 | -36 | -28 |

Half the air is 4 dB less, a quarter 7; under a twelfth nothing sounds. It has to begin **a quarter of a second after the last shot** (0.3 s after buckshot): begun with it, a shot covers it. How far it stands over what is left of the shot, in dB,
and for how long it stands 3 dB and more over it (the best of three bands from 200 Hz to 2 kHz, in twentieths of a second, the bullet's own sound in flesh with it; computed from the clips and the game's files):

| begun after | 0.16 s | 0.2 s | 0.25 s | 0.3 s |
|---|---|---|---|---|
| pistol | +7, 0.19 s | +10, 0.26 s | +12, 0.34 s | +14, 0.39 s |
| smg | +18, 0.36 s | +21, 0.41 s | +24, 0.41 s | +26, 0.41 s |
| .357 | +4, 0.04 s | +6, 0.11 s | +9, 0.19 s | +12, 0.23 s |
| crowbar | +16, 0.41 s | +18, 0.41 s | +22, 0.41 s | +25, 0.41 s |
| shotgun | +3, 0.07 s | +6, 0.17 s | +8, 0.31 s | +10, 0.49 s |

With `mmdhl_life_body_sounds` off, the life layer still hears landings. Voices and their
availability checks are independent. Switching the entire layer off releases the callbacks,
hooks and timers.

## For others

| Call | Realm | What |
|---|---|---|
| `mmdhl.bodySound.SkinOf(ent)` | client | `'clothed'` or `'bare'`: the player's choice, else what they chose in the author's earlier add-on, else clothed |
| `mmdhl.bodySound.Skin(asset)`, `.SetSkin(asset, 'bare'\|'clothed'\|nil)` | client | the choice for a character, kept in `data/mmd_hotloader/life_skins.json` |
| `mmdhl.bodySound.Shoes(ent)` | client | `'heel'` (by the shape of the foot), `'bare'` or `'shoe'` |
| `mmdhl.bodySound.Speaks(ent)` | server | whether this character has a voice of its own |
| `mmdhl.bodySound.Before(model)` | both | the voice and the skin the player gave this character in the author's earlier add-ons (read only) |
| `mmdhl.bodySound.Splash(speed, place[, ent])` | client | A body falls into water. An actual water hit wins within 100 ms. An older water build retains priority while enabled. |
| `mmdhl.bodySound.count` | both | contacts, sent, muted, slides, steps, heard, restored and splashes |
| `mmdhl.lifeVoices.Breathe(ent, voice, way, wind, hurt, depth, seconds[, at, gain])` | client | Plays one `'in'` or `'out'` stroke. Wind, hurt, depth and optional gain range from 0 to 1. Hurt 2 selects shallow breaths. The duration excludes pauses. The optional position is the mouth. Returns true when audible. |
| `mmdhl.lifeVoices.Puff(how, s, left[, response])` | both | air that is pushed out of somebody unconscious or dead: `how` `'hit'`, `'foot'` or `'drop'`, `s` the blow 0 to 1 (a pistol's bullet .45), `left` what her lungs hold, 0 to 1. Optional response scales the level before the minimum audible threshold. Gives a moment of the voices and its loudness for the message (0 to 1), nil when there is nothing to hear |
| `mmdhl.lifeVoices.List()`, `.Clip(voice, moment, n)`, `.Dice(voice, moment[, actor])`, `.Before(model)`, `.Ready(voice)` | both | the voices; empty without the sounds |

Settings: `mmdhl_life_body_sounds` (server, 1) and `mmdhl_life_body_volume` (0 to 150, 100). Tests:
`tools/tests/test_hotloader_body_sound.py`.

Choosing the current contact material again costs no write. A refused write or deletion retains the prior skin selection and reports the error locally.

A body group release now retires that binding's collision sound, slide and
recorded origin. Reacquisition installs a single active callback. Individual
groups follow the same ownership as expressions. The one-bit sound setting
remains supported. A group change carries two additional booleans for NPC steps
and local corpses, which cannot rely on a replicated convar callback.

Only the game's stock thuds and scrape names are considered. A scrape needs an
active replacement slide. The local decision also checks whether a loop started.
A footstep rejected by the local player leaves the original available. A new
unreported guest invalidates the cached body-bank answer. Without a shared body
bank, preserve the game's own thuds and slides, avoid doubling them on equipped
listeners and keep delivering actual landings to movement.

An NPC hidden behind a body cannot trigger heel or barefoot replacements.
Carrying, falling and floor motion keep their separate impacts and sliding sounds.

## Receipt and lifetime

The optional `mmdhl.Landing.Speed` supplies the normal and tangential components.
The local fallback uses relative translation. Only an isolated brush can use a
quiet tap for tangential motion. Slides use point velocities, gravity and the
normal force. Once started, the speed threshold drops to 64 percent. A competing
surface must win more than 1 / 0.77 times the current surface's weighted share.
Brief stops ramp down for 100 ms. The shared bank retires a forgotten loop after
half a second. A new binding releases the old loop and clears its selection history.

Version 1 of the two-bit `BodyHere` client acknowledgement enables numeric
`BodyOriginal` offers. The server remembers positions for 180 ms. A group has at
most one offer, tied by its 16-bit ID to the preceding `BodyHit`. Each listener
keeps up to 256 receipts. Rejection, a zero custom level or a missing take
restores the stock effect. The slide message can carry one of three stock
scrape IDs and its mix. Both contact and voice packets append the 24-bit
creation ID and 31-bit generation for each target. Receivers accept the
former layout when no tail is present. The optional Life trace reports group,
part, material, speed and listener admission.

The listener's own `mmdhl_life_body_volume` at 0 is silence for a slide: no
stock scrape stands in, and one that the engine began first is stopped. The
slide is heard again with the next message after the slider goes up. Of a voice
packet the visible body must be the one named. An NPC that is out of sight, gone
or replaced only loses its place as the source of a replayed game line.

While a body is present, the two client water hooks described in
[0759](../../../../../docs/decisions/0759-character-sound-follows-contact-and-airway.md)
arbitrate the entry on that actor. The `StopBreath(record)` adapter ends a
world-space stroke at its original mouth. With no argument it clears the
single local breathing source. No recording or user file is changed.
Fallback take selection draws from the same private stream as contact detail.
The breath adapter also rejects a stroke while the native chest is held still.

The contact callback ignores an invalid physics handle. Its body lookup
skips retired slots before comparing a live limb with the reported one.

A rotating limb still reports a gameplay contact while body sounds are disabled.
