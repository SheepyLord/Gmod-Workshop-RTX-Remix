# 0433. A dance's music keeps to the dance's clock

- **Status** Accepted 2026-12-20, from the user's report of 2026-12-20 to the coordinating session: "A lag (like a
  screenshot) will cause a desync of the character's animation to the music, and it is not recoverable without
  restarting the animation."
- **Scope** The Character Motion Importer's Lua only (`packages/character-motion-importer`, the Advanced MMD
  Animation Player): the dances' music moves from `cl_menu.lua` to a new client file, `cl_music.lua`; two server
  messages carry the dance's epoch (`sv_commands.lua`); tests. No loader, runtime or native module changes.
- **Number** 0433-0435 were given to this branch by the coordinating session; 0431 and 0432 are other work's.

## Context

- **The dance follows the game's clock.** The server poses a dancer at `frame_start + (CurTime() - started) * fps`
  (`update_playback_state`), the initiator's client poses its own copy from the same epoch anchored by elapsed time
  (`MMDVMDNPCLocalInterpolatedPlayback`), and the camera motion is `frame_start + (CurTime() - startAt) * fps`
  (`cl_camera.lua` `track_frame_now`).
- **The music followed real time.** Each client started a BASS channel at the epoch (plus a positive offset), seeked
  it once to `elapsed - offset`, and let it play; a pause paused it and a resume played it on. Nothing compared it with
  the dance again.
- **A long frame costs the game's clock.** Measured in the PoC (public build, single player): a frame held 1.5 s
  advanced `CurTime()` about 0.5 s, a server tick held 1.0 s cost 0.5 s, a 0.5 s hold cost nothing. The dance, its
  local copy and its camera lose that time together; the song does not, and stayed ahead by it for the rest of the
  dance (1.49 s after two hitches in run `before2`). In multiplayer each client's `CurTime()` follows the server's
  ticks (Source's clock correction), so a stalled server should hold its clients' dances back the same way (not
  measured: only single player was run).
- **Single player's pause menu** stops the game's clock and the clients' `Think` hooks while the songs play on
  (`PostRender`, `PreRender`, `RenderScene`, `PostDrawHUD` and `DrawOverlay` still run every frame; measured).
- **A seek lands off its aim**: `GetTime()` read 0.01-0.05 s short of the dance after a seek 10-30 s into the bundled
  MP3, and 100 s in -0.1 s after every seek whatever it aimed at (a start at frame 3000), so a rule without memory
  seeked twice a second for good there (18 seeks in 11 s, measured).

## Decision

1. **Every client keeps its own song where the dance is.** Each frame, for each playing dance channel, the song's place
   is `CurTime() - started - offset` (the server's epoch, the same one the camera motion follows, and the dance's
   offset: positive starts the song later). A channel more than 80 ms from it for 0.2 s is put back there
   (`SetTime`), or at once when it is 0.35 s or more away (a hitch); after a seek the readings wait 0.3 s.
2. **A frame that came after a hitch is not read**: one more than four times the usual frame and at least 0.25 s long
   by `SysTime()` (which runs on inside a frame); the game's clock may catch up only in the next frame (a hook that held
   the frame ran before the music's, a stalled server tick arrives), and reading it put the song back and then forward
   again.
3. **Each seek's landing is learnt**: the first reading after a seek gives how far it fell short, and the next seeks
   aim that much ahead (at most 0.12 s). A drift two seeks in a row did not take away becomes that channel's tolerance
   (below 0.35 s), so seeks never follow each other for a drift they cannot remove; a hitch is still corrected. Where
   the file's seek table is coarse (the bundled MP3 100 s in), seeks land 0.1 s or more off whatever they aim at; there
   the song keeps that residual after two seeks.
4. **The song waits with the game.** When `CurTime()` stands still for 0.15 s of real time (single player's pause
   menu, a paused server) the channel pauses, and when the clock moves again it goes on from the dance's place. The
   check runs once a frame from `Think` and from `PostRender`, so the pause menu, which stops `Think`, is seen. A song
   whose start is still ahead (a positive offset, a resume) is held until then.
5. **The server tells the epoch.** The music start carries the epoch as a double after its old fields (with the
   motion, ADR 0434), and the pause message carries the epoch too, so a resume puts the song at the place the server's
   moved-on epoch gives instead of where the channel was paused.
6. **The song plays at the game's time scale** (`host_timescale` times `game.GetTimeScale()` where the client has it),
   so a slowed game does not turn the correction into repeated seeks.
7. The music code moves to `cl_music.lua` (the synced channels, the previews, a player's own music): `cl_menu.lua` was
   59,763 bytes of the 61,440 a client file may take compressed (ADR 0418).

## Consequences

- After a hitch the music jumps back to where the dance is, once: what played during the freeze is heard again, and
  dance, camera and music are together from then on. Measured in the PoC: see the
  [report](../handover/mmd-player-sync-report.md).
- In multiplayer each client corrects its own channel; the server sends nothing new while a dance plays.
- Pause, resume, loops (each loop restarts its song with a new epoch), positive and negative offsets, several dancers,
  the omnidirectional and 3D modes and the camera motion all go through the same rule.
- A slow drift between the sound card's clock and the game's (parts per million) is corrected at most once in many
  minutes.

## Alternatives considered

- **The dance follows the song** (the server moves the epoch forward by the time a hitch cost, as video players drop
  frames to keep to the sound): the server cannot tell a hitch from single player's pause menu (both stop its ticks
  while real time goes on), would need each client's song, and the camera motion and the local copies would have to be
  told; a pause would make the dance jump.
- **Change the song's speed a little until it catches up**: changes its pitch audibly for drifts of a second, and a
  hitch's drift is a second or more.
- **A periodic sync message from the server**: not needed while every client's clock follows the server's tick, which
  Source's clock correction does; the start and pause messages carry the epoch.
