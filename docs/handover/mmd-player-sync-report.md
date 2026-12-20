# The Advanced MMD Animation Player: music in step after a lag, your own music, play from a frame, the actors' tags

Claude, 2026-12-20, on the branch `mmd-player-sync` (worktree `out\worktrees\mmdp`, from `origin/main` at
`cb55c178`). Package only: the character motion importer part (`packages/character-motion-importer`, the Advanced
MMD Animation Player); no loader (`winmm.dll`), runtime or native change. Decisions:
[ADR 0433](../decisions/0433-a-dances-music-keeps-to-the-dances-clock.md),
[ADR 0434](../decisions/0434-a-players-own-music-for-a-dance.md),
[ADR 0435](../decisions/0435-the-debug-window-plays-a-dance-from-a-frame.md). Facts with file references and the
measured numbers: [RESEARCH](../RESEARCH.md), "The MMD player's music after a hitch". Committed on the branch; nothing
pushed, merged or published.

## The requests

The user's report of 2026-12-20 to the coordinating session, the parts of it for this player:

> 3. A lag (like a screenshot) will cause a desync of the character's animation to the music, and it not recoverable
>    without restarting the animation.
>
> 1. Allow user to import custom music to override the pre-set music for a dance.
> 2. In dance debug menu, allow user to start a dance replay at a certain frame. (So they don't have to do full replay
>    every time)

And the lead's finding of the same day: the tags over the assigned actors were drawn in the world with
`draw.RoundedBox`, whose corner texture (`gui/corner8`) is on the RTX runtime's UI list, so under RTX that draw ended
path tracing for the rest of the frame, and in a map's 3D skybox pass (the hook also ran there) for all of it.

## How it was tested in the game

The PoC (public build 27128702) with the published RTX package of 2026-12-20 (`0.0.0-dev.20261220031212+904542b9`, a
copy in this worktree's `out\mmdp\pkg`), single player, gm_construct, on the hidden desktop through
`tools\poc_session.py`, under the shared PoC lock. A test add-on planted for each run (`zz_mmdp_dev`, scratch in
`out\mmdp\probe`): a probe on each side and, for the runs of this branch, the branch's changed files as an overlay its
autorun includes after the deployed add-on's (`make_overlay.py`). The probes start the bundled motion (炉心融解, 210 s,
with music and a camera track) on the player (Kleiner's player model) or on Alyx, make busy loops in a client and a
server `Think` hook, take a `jpeg` screenshot, pause and resume, open the pause menu, start at a frame, and sample the
song's place (`IGModAudioChannel:GetTime()`) against the dance's every 50 ms. The driver (`run_probe.py`) backs up and
puts back `cfg/client.vdf`, `cfg/server.vdf`, `native-loader/config.json` and `data/mmd_vmd_npc` (the builds the runs
made), and removes what it planted. Evidence: `out\mmdp\runs\<run>\` (console logs, probe data, screenshots).

## 1. The music after a lag

### What was wrong

Every part of a dance runs on the game's clock (`CurTime()`): the server's pose, the initiator's own copy and the
camera motion. The music did not: each client started its song at the dance's epoch, seeked it once, and let it play
in real time. A long frame costs the game's clock time the song does not lose: in the PoC a frame held 1.5 s advanced
the game about 0.5 s, so the song was a second ahead, and nothing ever compared the two again. Single player's pause
menu did the same: the game stood still, the song played on.

### What changed

`cl_music.lua` (the dances' music, moved out of `cl_menu.lua`, which was near the 64 KB a client file may take, ADR
0418) works out each frame where the song should be, `CurTime() - started - offset` (the epoch the camera motion
follows), and puts a channel more than 80 ms away for 0.2 s back there (at once from 0.35 s, a hitch). A frame that
came after a hitch is not read (the game's clock may catch up only in the next frame); each seek's landing is learnt
(a seek on a playing channel reads 0.05-0.1 s short); the song waits while the game's clock stands still, the check
running from `PostRender` as well as `Think` (the pause menu stops `Think`), and plays at the game's time scale. The
server's music start carries the epoch as a double and the motion; its pause message carries the epoch, so a resume
puts the song where the dance is.

### Measured

Drift is the song's place less the dance's (the median over each window, in seconds; negative: the song behind). The
same plan in each run, the published player before and this branch after (`after1c` with the learnt seek lead's
first cap, 0.25 s, which the landings there, 0.01-0.05 s, never reach):

| | Game time lost | Before (run `before2`) | After (run `after1c`) |
|---|---|---|---|
| Start (1-5 s) | | -0.027 | -0.027 |
| 1.5 s hitch in a client `Think` hook, at 10 s | 1.0 | +0.983, for good | -0.011 (one seek) |
| 0.5 s hitch, at 20 s | 0.03 | +0.988 | -0.006 (no seek) |
| 1.0 s hitch in a server `Think` hook, at 30 s | 0.5 | +1.493, for good | -0.004 (one seek) |
| `jpeg` screenshot (1280x720, about 40 ms), at 40 s | 0 | +1.493 | -0.004 |
| End (last 4 s) | | +1.493 | -0.005 |

A frame is given at most about half a second of game time here: the 1.5 s hitch cost 1.0 s, the 1.0 s server hitch
0.5 s, the 0.5 s one nothing. The song's place after a hitch, frame by frame (run `after1b`, the 1.0 s server hitch):
-0.043, then +0.957 in the first frame after it (the client's clock had moved 0.025 s for 1.02 s of real time; not
read), then -0.008 after the one seek, -0.022, +0.014, -0.006.

The rest of the rule, with Alyx dancing (run `after2e`, the music code as committed):

| | Drift after | Seeks |
|---|---|---|
| The server's pause and resume (4 s) | -0.014 (-0.026 before) | none counted (the resume puts the song in place) |
| Single player's pause menu (3 s) | +0.045 | the song paused about 0.2 s after the menu opened, at 11.24 s, and went on in place |
| A start at frame 3000 with a -1.5 s offset (100 s into the song) | -0.105 | two, then none |
| A 1.5 s hitch there | +0.075 | one |

Found on the way and fixed (each a run, each a scenario of the harness):

- Run `after1`, the first version: the song was read in the hitch's own frame (the probe's hook held the frame before
  the music's ran), put back by the whole hitch and forward again by the half second the next frame gave the game: two
  seeks a hitch, and two for the 0.5 s hitch that cost nothing (`after1b`: one seek a hitch, none for the 0.5 s).
- Run `after2c`: after a start at frame 3000 every seek read -0.097 s once it settled, just past the 80 ms threshold,
  so the song was put back twice a second for good (18 seeks in 11 s). Seeks in the bundled MP3 land 0.01-0.05 s short
  10-30 s in, but 100 s in about 0.1 s off whatever they aim at (the file's seek table). Each seek's landing is now
  learnt and the next aims that much ahead (at most 0.12 s: with 0.25, run `after2d`, the hitch's seek overshot to
  +0.22 s and took a second seek), and a drift two seeks did not take away becomes the channel's tolerance: two
  seeks, then none (`after2e`).
- Runs `after2`, `after2c`: in single player's pause menu `Think` stops (no call in 3 s) while `PostRender` and the
  other drawing hooks run every frame and the song plays on (11.0 to 14.0 s); the song was put back when the game went
  on (one seek). It now waits with the game (`after2d`, `after2e`).

## 2. Your own music for a dance

The Motion Manager (`mmdvmd_menu`, and the spawn menu's Motion importer tab, which hosts it), under the offset row:
a line that says what plays for you, **Choose Your Music…** and **Use the Dance's Music**. A chosen MP3, OGG or WAV
file is copied to `data/mmd_vmd_npc/own_music/<motion id>.<ext>` and listed with its own offset in
`data/mmd_vmd_npc/settings/own_music.json`; it plays instead of the dance's music, or gives a dance without music one,
for you only: other players hear the dance's own music, and the line says so. While you have your music for the
selected dance, the offset field and Save Offset are its offset (kept on your computer, up to 60 s either way), and
Preview Music Only plays it; the list's Music column says `yours`.

- **Where the file comes from**: the importer's route, Model Hotloader's native file access (`mmdhl.FileAccess`: a
  Windows dialog in its worker, then chunked reads), which answers only in single player and to the host of a game. Two
  helpers in `cl_importer.lua`, `Importer.PickAudio` and `Importer.CopyAudio`, use it as the importer's music does (the
  type from the first bytes, the size checked). A new choice is copied beside the earlier one and renamed over it once
  it is whole, so a read that fails half way keeps the earlier one.
- **Without file access** (no Model Hotloader, file access turned off, a game you do not host) the line adds why
  ("Choosing a file is not available here: <the Hotloader's reason>") and Choose opens the importer's Resolve window;
  music chosen before still plays, and Use the Dance's Music still works.
- **The server** now sends every dance's music start (also with no music of its own) with the motion's id after the
  old fields; a client with its own music for that motion plays it.
- In the game (run `after3`, a 60 s test tone planted as the player's music, since Windows' file dialog cannot be
  clicked from a test): the Motion Manager showed "Plays your music: test-tone.wav (only on this computer; other players
  hear the dance's own music).", `yours` in the list and the own offset's help (`shot-02-manager_own_music.png`); a
  dance from frame 600 played `data/mmd_vmd_npc/own_music/...wav` at 27.479 s against the dance's 27.514 s.

## 3. Play from a frame in the debug window

**Play From Frame** and **Stop Dance** sit beside Play and Pause in the debug window's buttons. Play From Frame plays
the dance itself on the window's actor from the frame in the frame box, which the timeline, Previous, Next and Jump
set (a typed frame wins), with the player's playback settings, its music, camera motion and expressions, after the
start delay (at least 2 s, whose blend now leads into that frame's pose). The frame rides at the end of the play
request; the server moves the dance's epoch back by the frames skipped, so everything that follows the epoch starts
there. While it plays the timeline follows the dance (from the epoch of the server's "playing" status) and holds while
it is paused; a preview step (the timeline, Previous, Next, Jump, Play, an option) stops it first; when it stops the
window shows the frame it stopped at. The server no longer lets a preview frame pose an actor that dances.

In the game (runs `after3`, `after3b`): frame 600 gave an epoch 20.025 s before the countdown's end, the timeline read
825 after 7.5 s (27.5 s) and the music 27.479 s; frame 1500 with the windows hidden (`after3c\shot-02-replay_from_1500_windows_hidden.png`: Alyx dancing in the camera
motion's shot, path traced); Stop Dance 30 s later left the window on frame 2537, worked out from the epoch though the
hidden window's timeline had stopped at 1547 (`after3c\shot-03-after_stop_window_shows_stop_frame.png`, the bones and
expressions of that frame). The window's two buttons: `after3\shot-03-debug_window_frame600.png`.

## 4. The actors' tags

`PostDrawTranslucentRenderables` "MMDVMDNPCAssignedActorLabels" is gone (removed by name, for a Lua refresh too); the
tags are drawn from `HUDPaint` at the point above each actor (`ToScreen`), with the same box, title, status and
colours, the box sized to its text (190-360 px). Not drawn behind the camera or off the screen, behind a wall or a prop
(one `util.TraceLine` per actor a tenth of a second, `MASK_VISIBLE`, the player, the view entity and the actor left
out), past 1,800 units (fading from 1,200), while the actor's motion plays, or with the debug windows hidden
(ADR 0375). The Model Hotloader's missing-asset labels (`MMDHL.MissingAssetLabels`) are drawn the same way.

In the game: with the published player, an actor assigned and the view on the sky (the tag drawn, off the screen), the
physics gun was brown with flat cyan glow (runs `before3`, `before3b`), and with the tags in `HUDPaint` metallic and lit
by the sky (runs `after3`, `after3c`): the tag's draw had taken the path tracing from what was drawn after it. Seen
from 140 units (a camera held on the actor, runs `before3c` and `after3d`), the old tag was a light grey box about 65
pixels wide with unreadable text (`before3c\tag_zoom.png`), the new one 230 pixels, "#1 motion_8f38d4be83_98de5fe977"
over "missing" in the status colour. A map's 3D skybox pass was not looked at on its own.

The rest of the part draws nothing in a 3D render hook: no other `cam.Start3D2D`, `render.*` draw or `surface` call
in one. Its other render hooks are `PreDrawViewModel` (cl_camera.lua and cl_menu.lua: they hide the view model, draw
nothing) and `PreDrawHalos` (the assigned actors' outlines through `halo.Add`, which GMod's halo library draws in its
own `PostDrawEffects` with stencils and screen render targets; not changed, and worth a look under RTX).

## Files

- `packages/character-motion-importer/mmd_vmd_npc/lua/mmd_vmd_npc/cl_music.lua` (new: the music, its resync, the
  player's own music and the Motion Manager's line for it), `cl_menu.lua` (the music moved out; the Motion Manager's
  own music line, offset and previews; the debug window's Play From Frame, Stop Dance and replay; the play status's
  epoch; the tags in `HUDPaint`), `cl_importer.lua` (`Importer.PickAudio`, `Importer.CopyAudio`), `sv_commands.lua`
  (the music start and pause messages, the start frame, the preview frame guard), `lua/autorun/mmd_vmd_npc.lua`
  (sends and includes `cl_music.lua`), the nine catalogs in `i18n/` (17 phrases each), the part's `files.json`.
- `companion/nativeloader/lua/autorun/_nativeloader_guard.lua`: `lua/mmd_vmd_npc/cl_music.lua` in the render guard's
  list of the package's own Lua (one line; the gate requires every part file there).
- Tests: [motion_tab_harness.lua](../../tools/tests/motion_tab_harness.lua.md) and
  [test_motion_tab.py](../../tools/tests/test_motion_tab.py.md) (scenarios `music_resync`, `own_music`,
  `debug_replay`, `actor_tags`; `debug_tags` and `windows` updated), [motion_server_harness.lua](../../tools/tests/motion_server_harness.lua.md)
  and [test_motion_server.py](../../tools/tests/test_motion_server.py.md) (`play_from_frame`, `audio_messages`,
  `debug_apply_dancing`; a recipient filter stub, since every dance now sends a music start).
- Docs: ADRs 0433-0435 and their rows, CHANGELOG, RESEARCH, ROADMAP, this report.

Compressed as GMod sends them (ADR 0418, at most 61,440 bytes): `cl_menu.lua` 59,763 before, 59,301 after;
`cl_music.lua` 8,023; `cl_importer.lua` 11,896 before, 12,342 after.

## Tests

- The harness scenarios fail on the code before (they need its functions) and each new rule was checked to fail
  without it: `music_resync` fails with the hitch-frame rule off ("the song was read in the hitch's own frame") and
  with the resync off ("the song stayed ahead after a hitch").
- `tools\test.ps1 -SkipNative`, first run (this worktree without its native build): one failure of this change, the
  render guard's list of the package's Lua (`test_render_guard_addons`: a new file of a part needs its `lua/...` path in
  `companion/nativeloader/lua/autorun/_nativeloader_guard.lua`), fixed there; the 21 other failures and the error were
  the tests that need this worktree's own `nlctl` ("build the target nlctl before importing or packaging render
  recipes"). After `tools\build.ps1 -Config Release` (the C++ build and its 64 CTests passed) `test_package_fixes` (26)
  and `test_loader_update_release` (12) pass.
- `tools\test.ps1 -SkipNative` on the branch as handed over: all checks passed (3,001 Python tests, 15 skipped;
  the harness scenarios of `test_motion_tab` (20 tests) and `test_motion_server` (23), `test_client_lua_size` with
  `cl_music.lua`, `test_render_guard_addons`); `tools\inputs.py verify --part character-motion-importer`: 0
  problems.

## Not tested

- **Multiplayer in the game.** Each client keeps its own song by the same rule; the rule's reference is the client's
  `CurTime()`, which Source's clock correction keeps with the server's ticks. Only the harness and single player were
  run; a listen server with a second client was not.
- **Choosing a file through the Windows dialog in the game**: the worker's dialog cannot be clicked from a test. The
  pick, the chunked copy, a refused file and a half-read file are covered by the harness with the file access mocked;
  the playback of an own music file was checked in the game with a planted file.
- The 3D music mode, a looping dance, a positive offset and several dancers at once in the game (the harness covers
  the offsets; the 3D mode and loops go through the same code as before, with the same channel).
- `host_timescale` in the game (the harness covers the rate).
- A 4K screen and GUI Scaler for the new Motion Manager line and the debug window's two buttons.

## For the user to decide

- **The song jumps back after a hitch** (you hear the moment of the freeze again) rather than the dance jumping
  forward: the dance, its camera motion and its copies all run on the game's clock, and in single player a hitch and
  the pause menu look alike to the server (ADR 0433's alternatives).
- **The thresholds**: 80 ms before the song is put back (0.2 s held), 0.35 s at once. A screenshot at 1280x720 cost
  about 40 ms here and was left alone; at 4K with RTX it may be longer.
- **Own music is per player and per computer**, chosen only where the importer's file access answers (single player,
  your own game); others hear the dance's own music. Offsets of own music go up to 60 s either way (the dance's stay
  at 5 s).
- **Play From Frame keeps the start delay** (at least 2 s), so the music file and the camera keys arrive and the actor
  blends into the frame's pose.
- The translations of the 17 new phrases (eight languages) are Claude's and await a person's review.

## Seen elsewhere

- `[MENU ERROR] File:Read() - Invalid requested size 0` 57 times at each PoC start, from the companion's menu scripts
  (`nativeloader/menu/loading_status.lua:59` `chosenLanguage`, `requirements.lua:101` `languageCode`): a language
  file read with size 0.
- The PoC lock was held almost continuously by three other tasks taking turns (Character Director, hotloader-fingers-47,
  issue43 MW Base sights); a driver polling every 0.3 s did not get it in 25 minutes, one polling every 10 ms got it
  within 4.
- The PoC's `native-loader/config.json` pointed at a package that no longer exists (`out\up1217\pkg\...`), and its
  deployment at another one gone from `K:`; each run here pointed it at a copy of the published package and put the
  file back as it was.
