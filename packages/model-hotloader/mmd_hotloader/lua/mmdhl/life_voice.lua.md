# life_voice.lua

A character's voice on this screen ([life.lua](life.lua.md)). The server says which moment it is (`Life.MOMENTS`) and draws one number;
each game finds the same clip with it in the voice's table (`mmdhl.lifeVoices`), plays it on the character's voice channel and gives its
loudness to the lips (`LifeSpeak`) in the same moment. A game without the voices plays nothing.

- `Voice.Play(r, moment, strength, dice)`: one sound at a time a character; at most five characters speak at once, the nearest. The
  pitch moves by up to 2 % with the same number everywhere, and a clip borrowed from another voice is brought to hers (`clip.pitch`).
- **Breaths** (`MMDHL.LifeBreaths`, 0.05 s, only while a character's world is here): the natives say when the next one begins, so what
  one hears goes with the chest. Here is decided whose and when, in `mmdhl.lifeVoices.Breathe` (life_sound.lua) how it sounds.
  One person's at a time, the nearest one's, never two in chorus. At rest only with the ear within 60 cm of her mouth. An effort is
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
  the loudness.
- `Voice.Dice(voice, moment)`: which take, so that every one has its turn before one comes again.
- `Voice.Sample(ent, voice)`: a taste of a voice for whoever chooses it. `Voice.Hush(r)` ends what is being said.
- Each player's own volumes: `mmdhl_life_voice`, `mmdhl_life_breath_sound` (all that is breath and no voice: also `tired`, `last`, `press`, `rattle`); `mmdhl_life_lips`.
The last step of the networked fade leaves room for the final exhale. A local body also knows its exact
deadline and skips a breath that would run across it. A revival stops leftover puffs without silencing a new cue.
