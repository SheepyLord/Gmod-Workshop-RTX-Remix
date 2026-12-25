# packages/sounds

The recordings the RTX package plays and the add-on that chooses them (`nlsounds`, [ADR 0538](../../docs/decisions/0538-the-packages-sounds-are-a-part-of-their-own.md)): the voices, breaths, falls and
steps of the Model Hotloader's characters, RTX Water's splashes, the glass. 5,897 clips, 103.8 MB as MS ADPCM.

| Here | What |
|---|---|
| `nlsounds/lua/autorun/nlsounds.lua` | the global `NLSounds` |
| `nlsounds/lua/nlsounds/pick.lua` | which take of which name, by a strength and a dice; the voices' table (both realms) |
| `nlsounds/lua/nlsounds/play.lua` | playing and loops, with the limits that keep the engine's channels free (client) |
| `nlsounds/lua/nlsounds/bank.lua`, `voices.lua`, `voices_<n>.lua` | **made** by [`tools/sound/build_sounds.py`](../../tools/sound/build_sounds.py.md) from its `bank.json` and `voices.json` |
| `licenses/SOUNDS-LICENSE.txt` | the recordings' own terms and how they were made; ships in the add-on |

**The archives are not in this repository.** `cries.gma`, `women.gma`, `men.gma`, `bodies.gma` and `things.gma` lie in the git-ignored folder
`out/inputs-alive/sounds`; [`tools/package_sounds.py`](../../tools/package_sounds.py.md) puts them into the package if they are the ones
[`tools/sound/clips.json`](../../tools/sound/build_sounds.py.md) describes. Once the user has said that they may lie in the public repository, import them
(`python tools/inputs.py import sounds --file out/inputs-alive/sounds/women.gma=nlsounds/data_static/nlsounds/women.gma`, each); the packager then finds them there.

## How a sound is asked for

```lua
local S = NLSounds
if S and S.Has('water.body') then S.Play('water.body', pos, .7) end     -- client; name, place or entity, strength 0 to 1[, pitch %, volume, dice]
local loop = S.Loop('water.pour', ent)  loop:Set(.5)  loop:Stop()
local clip = S.Voices.Clip('sakura', 'laugh', dice)                      -- {path, seconds, env, rate, kind, level, gain, pitch}
```
The first play of a clip takes it from the disk while the game stands still (1.4 ms on a quick disk, at times 11; later ones 0.06). Whoever sees that
something may sound soon says so: `S.Ready('water.')` or `S.Ready('glass.')` (the six clips that come first there), `S.Ready('glass.crack')` (one take for
each strength), `S.Ready({paths})` (a short list), `S.Voices.Ready('sakura')` (the seven a voice begins with). They are handed over to the engine on the
game's thread, one at a time, for a hundredth of the time at most, while nothing of ours sounds and never while a map loads, each once a map. The answer is true when
nothing is left. Everything else pays at its first play. **Nothing here may use `file.AsyncRead`**: the game gives an answer that is still under way when
a map ends to the next map's Lua.

**A walk through broken glass** (`glass.kick`, `glass.step`, the loop `glass.plough`) is one crowd (`"crowd"` in `bank.json`, `S.CROWDS`): three of its sounds at a time, whoever walks there and however many dice fly; a fourth answers `nil, 'busy'`.
Pieces that land (`glass.tick`, `ring`, `burst`) are another, of eight; blows into a heap (`glass.spray`: the pellets of a shotgun, clumps that come down) a third, of three.
Give each event once (a foot that goes in, a crate that is dragged), never one call a grain.

**Beside a sound muffler** ("Sound Muffler Extended", Workshop 3529402381). It answers every sound in the hook `EntityEmitSound` and so ends it for whoever is asked after it: the game's own thuds and cries come back beside ours, an NPC in heels
walks in shoes again, RTX Water's and the glass's own hooks go unheard, and which of them is chance. `S.MufflerLast` (at `InitPostEntity`, both realms) moves it to where the game asks last, the gamemode's own function; it does there what it did.
Once a map, only hooks whose name ends in `SMEMuffler`, never the add-on's files or settings; without that add-on nothing happens. **To leave its hook where it hangs itself:** `nlsounds_muffler_last 0` in the console (the server's, kept), then load a map: it is read once, when
the map begins (ADR 0574).
Sounds of ours in plain sight go past it: it would leave them as they are, after twelve looks for walls (some 0.4 ms for each sound and each step of a loop's loudness; one look of ours takes 0.02).

**Breath is quiet.** `S.Voices.Takes(voice, moment)` gives all takes of a moment (whoever plays a breath wants one as long as the stroke of the chest), `S.Voices.Throat(voice)` how much brighter the air
of a small person is. The calm breaths, the last breath, the air pressed from a chest and the wet first breath after drowning (`rattle`) are the colour of recorded breaths laid on fresh noise: the very quiet recordings had the room's
own noise a dozen decibels under them. How loud a breath is, and from where, is decided by `mmdhl.lifeVoices.Breathe` in the Model Hotloader's `life_sound.lua`.

**Air that is pushed out of somebody** who does nothing any more is no voice either. `puff1` to `3` (struck: a soft h, a bullet, a hard blow), `sink1` to `3` (a foot or a weight: a slow sigh) and `slump1` to `3` (she comes down) take how mouth and
throat were shaped in a recorded grunt or sigh, smoothed until neither its pitch nor its harmonics are left, on fresh noise; the loudness over time is a chest's: there at once, then running out. No take has a tone in it, and
none draws air in again: that would be a breath of hers. `mmdhl.lifeVoices.Puff` chooses among them. `in4`, `out4` are the shallow strokes of somebody unconscious; `in3`, `out3` are fourteen takes each, so that a minute does not say the same twice.

Of what somebody says again and again while she holds on (`strain`, `sigh`, `shiver`, `cough`, `fear`) most voices have two or three takes: up to four, her nearest relative's are added at her height (`S.Voices.FEW`).

Without the archives `Has` is false, `Play` answers `nil, 'none'` and there are no voices: whoever asks then plays what they played before. Nothing runs while nothing sounds.

## Licence and provenance

The code is MIT. **The recordings are not**: they may be used as part of this package only, see
[SOUNDS-LICENSE.txt](licenses/SOUNDS-LICENSE.txt). They were made for this project with ElevenLabs (Voice Design, speech and Sound Effects) from written
descriptions ([prompts.json](../../tools/sound/prompts.json)), on the project owner's paid plan; no person was recorded and no voice was cloned. Sounds of the game are used by name only.

| Set | Clips | From |
|---|---|---|
| women's hurt sounds (`cries`) | 1,546 | the author's add-on EEER, its 30 designed voices; 12 clips and 8 gasps that a transcriber read as something else than pain are left out until somebody has heard them |
| women's living sounds (`women`) | 1,805 | December 2026: gasp, hum, yes, laugh, sigh, yawn, effort, strain, landing, cough, shiver and more in each of the 30 voices' own description; breaths without a tone for all |
| men (`men`) | 1,171 | December 2026: ten designed voices with hurt and living sounds; breaths |
| bodies | 1,258 | the author's add-on EEER Body Impact Sounds, 8 dB louder with a limiter |
| water, glass, steps (`things`) | 287 | December 2026: effects, cut and levelled; `body.weight_*` and `glass.body` are arithmetic; `glass.pour`, `settle`, `kick`, `spray`, `curtain` and `plough` are built from single landings |
