# nlaudio

C++20, x64, client only, MIT. No library but the C++ runtime and LZMA (packed maps). Built with the rest (`nl_audio_client`), checked by `nl_audio_tests`.

| Source | Purpose |
|---|---|
| `vec.h` | vectors in Source units, what a unit is to sound (0.01905 m), the three bands (below 500 Hz, to 4 kHz, above) |
| `kernels.h`, `kernels.cpp`, `kernels_avx2.cpp` | the inner loops, for any 64-bit processor and for AVX2, chosen once |
| `loudness.h`, `loudness.cpp` | the game's rule of distance, to carry a loudness from one way to a longer one |
| `materials.h`, `materials.cpp` | 25 materials: what they swallow, scatter and hold back; by surface property, else by texture name |
| `scene.h`, `scene.cpp` | rays against convex bodies (brushes, hulls), terrain triangles and moving things |
| `mapfile.h`, `mapfile.cpp` | the parts of a VBSP 19-21 that sound meets, by stretches of the file |
| `hulls.h`, `hulls.cpp` | convex hulls and the surface property out of a `.phy` file |
| `mapjob.h`, `mapjob.cpp` | from a map's file to a finished scene on a thread of its own |
| `heads.h`, `heads.cpp` | the head table: 1,442 directions, blended by three; a reckoned ball for tests |
| `answers.h`, `sides.cpp` | what the rays tell the renderer; the twenty directions of indirect sound |
| `resampler.h`, `resampler.cpp` | 11, 22 and 44.1 kHz at any pitch to 44.1 kHz, sixteen neighbours a sample |
| `tail.h`, `tail.cpp` | the reverb: sixteen delays with a decay for each band and a known power |
| `render.h`, `render.cpp` | sounds into ears or loudspeakers: head filters, near field, reflections, echoes, tail |
| `acoustics.h`, `acoustics.cpp` | the rounds of rays: sight, walls, the way round an edge, reflections, decay and side of the room |
| `device.h`, `device.cpp` | finds and checks the game's sound device in `engine.dll` |
| `tap.h`, `tap.cpp` | takes the game's sounds as it mixes them and puts ours into its mix; the worker thread |
| `module.cpp` | the Lua functions |
| `tests/rooms.h`, `tests/test_sound.cpp`, `tests/test_rays.cpp`, `tests/test_tap.cpp` | the tests, all on data made there |
| `tests/render_tool.cpp` | `nl_audio_render`: a scene file and a real map in, a WAV file out; `--engine <engine.dll>`: is this engine known |

## How it sits in the game

`CAudioDirectSound` in `engine.dll` has 33 virtual functions; nine pointers of its table are exchanged (compare-and-swap, put back at the end): the four
mixing functions, `MixBegin`, `ApplyDSPEffects`, `TransferSamples`, `UpdateListener`, `ClearBuffer`. No code byte is written. Before that `device::find` checks: the class by its RTTI name, the
constant functions, the shared second call of the mixing functions, and that the engine's own functions use the fields of the 320-byte channel record where
`device.h` has them. Anything else: a reason, and the game is left alone. Then the module watches: nothing is taken until four blocks in a row were called with the numbers that belong together (`proven`).
Every fault in the module's part of a call or on the thread of the rays is caught; from then on the game mixes alone. An output that is no number begins the renderer anew (`cleared`), a ninth one ends it for the map.
When the module goes, it gives back what still is its own in the table. Where another module has put a function over ours, both stay, and ours only hands on to the game.

A sound is taken when it has a distance and a place, is no voice chat, no speaker, not dry (music) and asks for no DSP of its own. The player's own sounds stay the
game's; the module adds the room's answer to them. The mix goes into the paint buffer before the game's last effects (ringing ears, water), turned down
where both together would not fit into 16 bits. While rooms are on, the game's own room reverb is passed over.

## Lua

`require("nlaudio")` sets the global `nlaudio`. Functions answer nil and a reason instead of raising an error.

| Function | |
|---|---|
| `Version()` | 1 |
| `Open(heads)`, `Close()` | takes its place beside the mixer with the bytes of the head table (`""`: the reckoned ball); gives it back |
| `Set{on, output, head, size, room, walls, quality, kinds}` | output 0 automatic, 1 headphones, 2 loudspeakers; size, room, walls as factors; quality 0-2; kinds: 1 weapons, 2 voices, 4 steps, 8 objects, 16 ambience |
| `MapOpen(size)`, `MapFeed(offset, bytes)`, `MapNext()` | flat lists `{offset, length, ...}` of what to read next, until an empty one |
| `MapState()` | `reading`, `parsing`, `asking`, `building`, `ready`, `failed` and why |
| `MapNames()`, `MapSurface(i, property)`, `MapHulls(i, phy)`, `MapBuild()`, `MapUse()` | textures and prop models to answer for; build; bodies, triangles and bytes of the scene now heard |
| `Shape(model, phy)`, `Things{{id, model, x, y, z, pitch, yaw, roll}, ...}` | hulls of what moves (`"*7"`: the map's own; nil until the map is built); all of it, each time |
| `Own({entity, ...}, first person)`, `Places{{entity, channel or -1, x, y, z}, ...}` | the player's own; how far from an entity's origin its sounds come |
| `Playing()`, `Stats()` | the sounds that play now; counts (every sound the game started is in exactly one of `taken`, `own`, `everywhere`, `music`, `chat`, `effect`, `kept`, `odd`), times (`block_ms`: all the module does on the game's thread for one block, `block_most_ms`: the longest since the last question), the room |
| `Test(on)` | the sound that circles the listener |
| `Record(seconds)`, `Recorded()` | for tests, only in a game started with `-nlaudio_record`: keeps the finished mix from now on; what is kept so far, as 16-bit samples of both ears |
