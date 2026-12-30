# 0690. 3D audio sits beside the game's mixer and takes only what has a place

- **Status** Proposed 2026-12-30: the user asked for accurate, ray-traced, directional 3D audio.
- **Scope** `audio/native`, `companion/.../nativeloader/audio.lua`, its page, `packages/audio`, `tools/audio`. Client only, no loader change.

## Context

- The game pans between two loudspeakers, knows no height, takes 10 dB for any wall and gives every place a number for its reverb.
- `EntityEmitSound` never sees on a client what a server plays, so a player of our own would miss most sounds of a multiplayer game, and would break stopping, loops, pitch
  changes, captions and lip sync of those it takes.
- `engine.dll` (public 27128702, dev, x86-64) mixes on the game's thread through one C++ device class with 33 virtual functions; slots, arguments and the 320-byte record of a sound are
  the same in all three ([facts](../RESEARCH.md#the-games-sound-mixer-2026-12-30)).
- Steam Audio 4.8.1 (Apache-2.0): its DLL holds Intel IPP, whose licence is not open; paths round corners need baked probes; live reflections take one to two cores for 16 to 32 sounds.

## Decision

1. **We exchange nine pointers in the device's table** and get every sound with its samples as the game mixes it. The game goes on deciding what plays, how long, how high and how loud. No code is patched.
2. **Taken is a sound with a distance and a place.** Music, menus, voice chat, sounds without a place, speakers and sounds with a DSP of their own go on to the game's function. The player's own sounds stay the
   game's too and get the room's reflections and reverb from us.
3. **An engine that does not fit the checks is left alone**, one that fits is watched for four blocks before anything is taken, and a fault in our part ends it for that map; the game's sound goes on in all three
   cases. An entity without a place (its position is no number) is silent and nothing else is.
4. **Loudness is the game's:** its distance rule, volumes, ducking and mix groups, without its own damping by walls. A wall takes 42 % of the decibels it would in reality, or a map would fall silent behind doors.
5. **A module of our own** (MIT, no dependency) with rays against brushes and hulls, Maekawa's formula for edges, mirrored sources, and a feedback delay network. The heads are SADIE II's (Apache-2.0), evened over all
   directions the classic way; no patented colour correction.
6. **On by default** (the user, 2026-12-30, after four recordings from the game were sent to them: "Yes, on by default"), each kind of sound, rooms and walls adjustable, one switch for all of it.

7. **The finished mix can be recorded only in a game started with `-nlaudio_record`**: it holds other people's voices, and any server's script can call the module.
8. **A server's scripts do not see it.** Settings, hooks and tables carry names that the package keeps from servers (`rtx`, `nativeloader`); the module's own
   table `nlaudio` is put away under such a name as soon as it is loaded.

## Consequences

- New engine builds that move the record or the table switch the feature off until `device.h` is looked at again; the page says so.
- A sound at 11 or 22 kHz keeps more of its highs than in the game.
- GMod's own `sound.PlayFile` and `sound.PlayURL` (BASS) do not pass the mixer and stay as they are.
- Not simulated: the shift of pitch when something moves, the time a far sound needs to arrive, and the reflection from terrain.

## Measured (2026-12-30)

Silent runs of a probe on gm_construct and gm_flatgrass, single player, without RTX: the public build 27128702, then the x86-64 branch with cheaper rays, then the public build again. The dev branch's engine was only checked as a file.
With the RTX package, on gm_construct: the x86-64 branch and the dev branch (build 27327625) each took and placed every shot of a test. On a server with two players,
without the package on the server and then with it, both players' modules ran; the second player's took 145 of 213 sounds, the rest were music, menus or without a place.
**Nobody has listened to it in the game yet.**

- **Nothing lost.** On x86-64 all 16 checks passed: sounds of the server and of scripts, on things and at places, loops whose pitch and volume change and that are stopped, map ambience, a character, an explosion,
  a falling barrel, the player's gun, a menu sound, a second map. In the public run two of them had wrong expectations in the probe, so the barrel and the menu sound are proven on x86-64 only. Every sound was
  counted once (295 and 332).
- **Direction.** A pistol shot 5 m to the left (a stereo file) reaches the far ear 0.76 ms later and 2, 6 and 18 dB quieter (below 500 Hz, to 4 kHz, above). The game plays it alike on both sides.
- **Walls.** The same shot from the next room, 22 m away, is 21, 15 and 17 dB quieter than from 5 m in sight; in the game the two differ by 1.5 dB at most.
- **Cost.** 0.02 to 0.53 ms for a block the game mixes. A round of rays takes 0.1 to 3.2 ms on a thread of its own, 20 times a second. With 22 to 30 sounds the median frame was 3.31 to 3.67 ms, without the
  feature 3.30 to 3.32 ms; 99 of 100 frames were under 5.7 to 8.1 ms and 4.3 to 5.9 ms. Memory 23 MB.
- **The long frame at a map start is the game's.** One frame of 0.1 to 0.23 seconds comes within three seconds of the first map: of 234 ms the module took 0.03 and its script 0.001.
- **With the RTX package** (public build, gm_mall, path tracing at 1080p, 18 of 24 looping sounds near enough to play, in turns): a frame took 7.49 and 6.33 ms with 3D audio, 7.44 and 6.02 ms without;
  a block of sound 0.21 to 0.27 ms, at most 1.7 ms when all of them began; a round of rays 3.4 ms.
- **After the crash review** (13 findings, all repaired, each that can be tried outside the game with a test that fails without its repair) a third run on the public build passed all 14 checks: 302 sounds, none lost
  or counted twice, no script error.
