# life_voice.lua

The server supplies a [moment](life.lua.md) and a take number. Each listener's options select
a recording, set the level and pass the matching envelope to `LifeSpeak`. Pitch shifts both the
sound duration and the lip deadline. A muted character can still move its lips. A failed request
cannot interrupt the current sound or take another character's channel.

- `Voice.Play(r, moment, strength, dice[, stock, reuse])` returns a duration or nil and a reason.
  The default budget is five simultaneous voices. Lowering the limit immediately stops
  the lowest-priority channels. Increasing it leaves old sounds stopped. `Voice.Budget()`
  reports active reservations and the current limit on demand. At capacity, the listener's character, the actor
  under the crosshair, event urgency and distance determine who gets priority. A direct injury can
  interrupt a longer, less urgent reaction. The [stock adapter](life_sound.lua.md) requires confirmation
  through [CSoundPatch:IsPlaying](https://wiki.facepunch.com/gmod/CSoundPatch:IsPlaying).
  A networked actor's injury can precede a stock line about the same hit. In replacement
  mode that first injury also requests a checked patch when available. Reuse requires a
  live patch. A stopped channel or an unconfirmed emission prompts a verified retry
  with the original sound as fallback. Ordinary cues can use the legacy emitter when a patch is unavailable.
  Diagnostics distinguish requests, confirmed starts, reuse and failed checks.
- **Breaths** (`MMDHL.LifeBreaths`, 0.05 s, only while a character's world is here): the natives say when the next one begins, so what
  one hears goes with the chest. Here is decided whose and when, in `mmdhl.lifeVoices.Breathe` (life_sound.lua) how it sounds.
  One person at a time. A speaking character or an inaudible volume setting yields
  to the next eligible actor. Only that actor's breath clock is sampled. At rest only with the ear within 60 cm of her mouth. An effort is
  heard at a third of what it will be; when it ends she gets her breath back (`Voice.Wind`): a few breaths, at once the loudest,
  fainter each time (a third after 3.5 s), over after ten seconds. One's own character is heard only while one sees it, and after an
  effort only (with the ear in her own head she was the nearest for ever: until 24 December 2026 whoever wore a character heard
  it breathe without a pause); the dead never.
- **Injury and recovery.** The first breaths of a downed character can reach a standing player. Their range
  shrinks with the effort in the chest. Pain, strain and the ability to respond set the level. Fear makes
  the intake stand out and sadness leaves more of the exhale. A temporary faint moves to shallow breaths.
  During the final decline the same takes fade into longer gaps. A body's last release of air and the air
  pushed out by a real impact remain separate from the breathing cycle. A late cry cannot play after death.
  On each state change, `Voice.State` stops an unfinished cry on its original emitter and ends its lip track even at zero volume.
  The check preserves the release of air and water recovery cues. It runs only while the layer is active.
- **Timing.** The last two values of `LifeBreath` give the active durations in seconds, excluding holds
  and pauses. Older native builds use the interval to the opposite stroke. If a slow frame crosses the
  start of a stroke, the next check can use its previous duration. Nothing queues up over a long pause.
  A breath through the teeth accents the next matching stroke within 1.6 seconds. No extra inhale or
  competing lip track plays on top. Changing bodies keeps the same speaker for the breath already in progress.
- **Lines of the game's** (`Voice.Words`): the engine plays them; the lips move for as long as the server says the line lasts, in
  syllables made from one number, so every screen shows the same (`LifeSpeak` with a track of mouth shapes).
- **Voice chat** (`Voice.Talks`, `MMDHL.LifeTalk`, 0.1 s, only while somebody talks): the lips of the talking player's character open with
  the loudness. Assignment, showing a character again or enabling lips checks whether
  the player is already speaking. The chat timer runs only during an active call on a
  represented player. Disabling lips ends that track without changing game audio.
- `Voice.Dice(voice, moment[, actor])` draws without replacement. A recording may be
  useful for more than one kind of response. If another role just played that recording
  on this actor, use a distinct take when possible. If it was the last remaining file,
  count it as heard and begin the next rotation. A singleton remains usable.
- `Voice.Sample(ent, voice[, moment])` previews a nonverbal cue with the same volume
  controls as playback. A quiet breath preview uses the breath volume independently of
  the voice master. `Voice.Hush(r)` ends the current cue and mouth animation.

## Listener controls

`mmdhl_life_voice` stays at 80 percent. The pain, fear, social, exertion and passive
volume sliders multiply the relevant cues. `mmdhl_life_voice_mix` selects the earlier emotional
levels by default. Zero selects release levels. The 45 percent breath volume remains independent.
Voiced exertion is optional and only eligible while awake during effort. A tired character at rest
keeps the quiet air recordings. The final exhale keeps its release level.

All packaged reaction recordings are nonverbal. Selecting a different character voice or
choosing No voice stops an active managed recording and its lip track. Original game lines
and player chat keep their own lip motion. If the native module rejects an envelope, the
recording can finish and diagnostics report a failed lip request. There is no false mouth
deadline and no duplicate game sound. Diagnostics distinguish the requested gain from the
effective volume, which the engine limits to one.

The client refreshes the remaining voice cooldowns on local corpses in its normal settings check.

## End of a cue

The last step of the networked fade leaves room for the final exhale. A local body also knows its exact
deadline and skips a breath that would run across it. A revival stops leftover puffs without silencing a new cue.

The local quiet player selector applies before starting a cue and releases an excluded channel on
a live edit. Voice chat, louder reactions, breathing and NPCs are independent. A player may still
choose to audition an example.

At capacity, the listener's character and a projected audible target under
the crosshair have priority over bystanders. The existing bank estimate
accounts for level, gain and distance. It affects ranking only. A free
channel can still play a faint take. A crowd trace reports the comparison.
A muted lip track has a duration even when there was no playback.

## Airway, placement and interruption

The client registers each selected package path once as a secondary voice
sound script. This places a checked patch at a speaking NPC's head and keeps
the game's own speech channel separate. `Voice.Check(record)` runs from the
existing Life watch only for an active clip or mouth deadline. A stolen patch
releases its envelope. Muting a category retains the independent envelope.
The `MMDHL.LifeFade` timer holds interrupted patches for a 70 ms fade, ends
their handles and removes itself. Stopping Life also clears these tails.

The caller invokes `Voice.State` on airway and manual choice changes as well
as ordinary phase changes. Covered actors can use the underwater gulp.
Mechanical air released by a contact is independent of active breathing.
An explicitly sleeping actor uses quiet strokes, and compression reduces the
gain without changing timing. A terminal command stops all active breath.
These are listener decisions. No health, reaction timing or lung reserve is
written. See [0759](../../../../../docs/decisions/0759-character-sound-follows-contact-and-airway.md).

Voice chat vowels and fallback take numbers use the bank's private random
stream or a local fallback when the bank is absent.

If an `air` cue reaches a dry mouth before the replicated state catches
up, the existing snapshot callback has 200 ms to confirm a clear airway
and an awake actor. Hold only one cue on the current record. Re-entry,
replacement, removal or an expired deadline drops it. The check adds no
timer. A chest held motionless cannot start another breathing stroke.

For an asleep character with a moving chest, the restriction multiplier
uses the fourth power of the restriction. This leaves more of the existing
quiet level at partial load. It keeps the volume at rest, the final fade
and the listener's sliders. The estimate used to choose the nearest speaker
stays linear, so an inaudible low slider setting cannot displace another
speaker through the new curve. See [ADR 0788](../../../../../docs/decisions/0788-keep-quiet-breaths-under-a-partial-load.md).
Where nobody passes that estimate, the nearest sleeper whose stroke would be
heard with the curve it is played with has the turn.

A clip stays with the record that emitted it, also when that NPC's life goes on
in a body while it speaks. The body's record then has the same clip and lips.
Ending the clip, because the NPC is gone, the budget shrinks or a more urgent
cry needs the channel, ends them for the body too.
