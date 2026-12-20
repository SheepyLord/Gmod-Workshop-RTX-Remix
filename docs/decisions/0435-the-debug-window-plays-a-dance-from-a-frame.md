# 0435. The debug window plays a dance from a frame

- **Status** Accepted 2026-12-20, from the user's request of 2026-12-20 to the coordinating session: "In dance debug
  menu, allow user to start a dance replay at a certain frame (so they don't have to do full replay every time)."
- **Scope** The Character Motion Importer's Lua only (`packages/character-motion-importer`): the debug window in
  `cl_menu.lua`, the play request and the start of a dance in `sv_commands.lua`, the nine catalogs; tests. No loader,
  runtime or native module changes.
- **Number** 0435, given to this branch with 0433 and 0434.

## Context

- The debug window (`mmdvmd_debug <motion>`, the Motion Manager's Debug, the tool) poses its actor at one frame at a
  time through the server (`mmdvmd_debug_request`, at most ten a second), with a timeline across it (ADR 0224's round)
  and a Play that steps through frames that way: no music, no camera motion, not at the dance's speed.
- A dance starts with a countdown of at least two seconds, whose last part blends the actor from its reference pose
  into the pose the dance opens with (`apply_start_transition`); its music, camera motion and local copies all take
  the dance's epoch (`started`) from the server.
- To see the end of a four-minute dance as it plays, the player had to play all of it.

## Decision

1. **Play From Frame** in the debug window's buttons plays the dance itself on the window's actor, from the frame in
   the window's frame box (which the timeline, Previous, Next and Jump set; a typed frame wins), with the player's
   playback settings, music, camera motion and expressions. **Stop Dance** stops it.
2. **The frame rides on the play request** (`mmdvmd_play_request`, after the travel settings; other requests end
   before it). The server moves the dance's epoch back by the frames skipped, `(frame - frame_start) / fps`, and keeps
   the countdown: the start transition blends into that frame's pose, and every part of the dance goes on from the
   same epoch, the music at its place (ADR 0433). A frame past the last is the last; a group dance ignores it.
3. **While it plays the window follows it**: the timeline shows the dance's frame from the epoch of the server's
   "playing" status (and holds while it is paused) without asking for frames. Any preview step (the timeline,
   Previous, Next, Jump, Play, a changed option) stops it first. When it stops, the window shows the frame it stopped
   at, so a player can stop at a moment and read that frame's bones and expressions.
4. **A preview frame does not pose a dancer**: the server leaves `mmdvmd_debug_apply` alone for an actor that dances
   (one still on its way when the dance started would have reset its pose).

## Consequences

- A section late in a dance plays after the start delay instead of after the whole dance.
- A motion not built for the actor answers as the tool's Play does (build, then play: the frame is kept with the
  request's settings).
- The window's Play still steps through frames through the server, as before.
- With a dance started elsewhere (the tool, the wheel) the window's previews no longer flicker against it: the server
  leaves the dancer alone until it stops.

## Alternatives considered

- **A separate message for a start at a frame**: the play request already carries everything else, and the frame
  after its optional travel settings keeps older requests valid.
- **No countdown for a replay**: the music file and the camera keys need the moment to arrive, and the actor would
  jump from the window's preview into the dance; the start delay is the player's setting (at least two seconds).
- **Seek a running dance when the timeline moves**: a seek would need the countdown's blend again; stopping and playing
  from the new frame is the same with one click.
