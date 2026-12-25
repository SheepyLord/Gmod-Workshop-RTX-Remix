# 0538. The package's sounds are a part of their own, with one way to ask for one

- **Status** Accepted 2026-12-24, in the round "alive", for which the user asked for better water and glass and for
  characters that are alive, "with the enhancement to EEER we made like the sounds". Open until the user says so:
  whether the recordings may lie in the public repository.
- **Scope** The new part [`sounds`](../../packages/sounds/README.md) (add-on `nlsounds`), `tools/sound`,
  `tools/package_sounds.py`. Package only, no loader change. Extends
  [0033](0033-one-repository-package-inputs-in-git-lfs.md): this part's archives are not in the repository.

## Context

- The author's add-ons EEER Injury Voice and EEER Body Impact Sounds hold 1,327 cries and 1,258 falls as single WAV
  files, 176 MB. The package had no recordings of its own: RTX Water and the glass played the game's clips at other
  pitches.
- Characters that are alive need sounds nobody had: a gasp, a hum, a laugh, breath. So do water by size and speed, and
  glass that pours.
- The recordings come from a generator whose terms allow them as part of a work, not as separate files or a sound
  library.
- The engine plays 16-bit WAV, MS ADPCM and MP3. MP3 adds silence before a sound (a mouth or a blow would come late)
  and cannot loop. MS ADPCM is a quarter of the size, starts exactly and loops.

## Decision

1. **All recordings lie in one part**, as MS ADPCM in five archives by what changes together (women's cries, women,
   men, bodies, things). `game.MountGMA` mounts them while a map loads; the game keeps them to its end. Never as loose
   files. They have a notice of their own and are not under the MIT licence.
2. **Everybody asks one way**: `NLSounds.Play(name, place, strength)` and `NLSounds.Loop(name, entity)`. A name is a
   moment (`water.body`, `glass.crack`), strength a number from 0 to 1. The table says how far it carries, which takes
   belong to which strength, how much pitch and loudness vary. No take is played twice running. Without the archives
   the answer is `none` and the caller plays the game's own.
3. **The engine's 64 channels stay free.** The 65th sound that comes and goes cuts one off. So nothing starts that
   would arrive 32 dB below its own loudness, and no more than 10 start in a frame and 40 in a second. Distance, side
   and walls stay the engine's work; under water a sound is dulled (`dsp` 30) while the ear is above.
4. **`tools/sound/build_sounds.py` makes archives and tables** from 16-bit masters and two lists. Each clip is decoded
   again by the engine's rule before it is kept (28 to 30 dB signal to noise for the middle of them, refused under 12;
   a loop's seam no louder than its body). `clips.json` describes every clip and the archives' SHA-256; the packager
   refuses others.
5. **The few clips that will be heard first are handed over to the engine ahead**: eight of a voice; both feet on the
   ground under a body (light, middle, hard) and the push under a landing there; six of the water; six of the glass.
   On the game's thread (`SoundDuration`), one at a time, for a hundredth of the time at most, while nothing of ours
   sounds, never while a map loads, each once a map. The rest pays 0.5 to 1.4 ms at its first play, two strokes of a
   fall in a frame at most.
6. **Nothing uses `file.AsyncRead`.** The game gives an answer that is still under way when a map ends to the next
   map's Lua, where its reference can belong to somebody else. An error nobody can trace is worse than a hitch. The
   test `test_lua_engine_calls.py` holds this for all shipped Lua.
7. **The recordings stay out of the public repository** until the user has decided. A test holds that too.

## Consequences

- After the second round of the day: 5,897 clips, 103.8 MB.

- At the end of the day: 6,067 clips, 106.6 MB.
- 101 MB more in the item. A change of one group sends one archive again, not all.
- The package workflow on GitHub ([0106](0106-the-rtx-package-built-on-github.md)) cannot build this part while the
  archives are not in the repository; builds on this computer can.
- What a sound is like was measured, not heard, by whoever made it. A listening page is how a person decides, and what
  they mark there is taken out of the archives by a script.
- A sound that nobody hears does not use up the clip that was handed over, and the first take is the same on every
  computer.

## Alternatives considered

- **Reading clips in the background**: it halved the first plays and was taken out (decision 6).
- **Words**: 176 phrases were cut and are in no archive; characters make sounds, they do not speak.
- **A sound started ahead of the blow**, to hide the engine's 30 to 60 ms: a wrong guess would be heard as a ghost.
