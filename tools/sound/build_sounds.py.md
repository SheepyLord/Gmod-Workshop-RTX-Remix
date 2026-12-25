# build_sounds.py

Builds the sounds of the RTX package (part [`sounds`](../../packages/sounds/README.md)): from 16-bit masters and two lists come the
archives the game mounts and the Lua tables of the add-on `nlsounds`.

```powershell
python tools/sound/build_sounds.py --masters <folder> [--out out/inputs-alive/sounds] [--cache out/sound-cache] [--loose <folder>] [--jobs 4]
python tools/sound/build_sounds.py --check [--out out/inputs-alive/sounds]
```

**Masters** (16-bit mono waves at 44100, levelled; they are not in this repository):

| Folder | Becomes |
|---|---|
| `v/<voice>/<moment>_<anything>.wav` | the voice's clips of a moment, numbered in natural order of their names, also for the breaths of a timbre (`airf`, `airm`): `men.gma`; `cries.gma` for women's masters named `_a<nn>` or `_b<nn>` (the earlier library, which does not change any more); `women.gma` for the rest |
| `alias.json` | `{voice: {moment: [master names]}}`: clips of hers that serve for a second moment, stored once |
| `b/<c or b>/<ground>/<part>_<tier>_<nn>.wav`, `b/<cs or bs>/<ground>_<nn>.wav` | `bodies.gma`: impacts of clothed (`c`) and bare (`b`) parts, sliding loops |
| `t/<group>/<tier>_<nn>.wav` | `things.gma`: the takes of a group of `bank.json`, light to heavy |

**Lists**, edited by hand:

- `voices.json`: the voices in their fixed order (new ones only at the end: the order goes over the net) with name, gender, style, temper,
  pitch, the timbre their breaths come from and their nearest relative (`kin`, `turn`), and for each moment how the mouth moves
  (`kind`), how far it is heard (`level`, dB) and how loud (`gain`).
- `bank.json`: the groups others play by name. A group is its own takes, `files` of the bodies' archive, `like` another group, or `stock`:
  files of the game by name with their length in milliseconds. `level` in dB, `quiet` the loudness at strength 0, `gain`, `turn` the change of
  pitch it makes by itself (percent), `loop`, `crowd`: names with the same word share a few places at a time (`S.CROWDS` in play.lua: a walk through broken glass three, landing pieces eight, blows into a heap three).

It writes the archives (always the same bytes for the same clips), `packages/sounds/nlsounds/lua/nlsounds/bank.lua`, `voices.lua` and
`voices_<n>.lua` (the mouth's loudness thirty times a second, in files small enough for the game to send), `clips.json` (every clip's length, size
and hash, and each archive's hash; `package_sounds.py` takes only archives that match it) and, with `--loose`, the single files for a film's
sound track. Clips are encoded by [adpcm.lua](adpcm.lua.md) once and kept in the cache. `--check` compares archives with `clips.json`.

After a build import the changed Lua into the part's index (`python tools/inputs.py import sounds --file ...`,
[packages/README.md](../../packages/README.md)). Exit code 0, or 1 with the reason. Needs LuaJIT.

[`prompts.json`](prompts.json) holds what the recordings were ordered with: descriptions, seeds, lines and prompts. Nothing reads it.
