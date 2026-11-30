# 0280. A buffer lock waits for its own frame, not for everything queued

Accepted 2026-11-30, the user's "When finished, please proceed to the publish step". Performance round 1, candidate 1 of
[the baseline's list](../handover/perf-round-1-baseline.md), picked by the user on 2026-11-29. Coded by Codex (tasks R1 and R1b), reviewed and measured by Claude.
Measured in the [report](../handover/perf-round-1-report.md).

## Context

With four imported characters a frame went from 4.56 to 11.7 ms at 1600x900 and from 9.97 to 11.9 ms at 3840x2160,
while the GPU's recorded commands stayed at 7.6-7.8 ms. A profile showed Source's render thread inside
`D3D9DeviceEx::LockBuffer` -> `WaitForResource` -> `SynchronizeCsThread` for 41 % of its time.

The Model Hotloader rewrites its character meshes in place every frame (`BeginModify` on static meshes, kept in a
ring of three so that the one being written is not the one being drawn). The runtime's lock of a buffer whose range
was uploaded before found that range still marked as read by the GPU, and asked the command thread to finish
**everything** queued before it looked whether the buffer was in use. The buffer was idle then, so nothing ever
switched it to staging uploads, and the next lock waited again: about 420 locks a frame, each a round trip between
two threads, and the render thread could never run ahead of the command thread.

Upstream DXVK waits only for the buffer's own last command (checked against a local copy of its source). The fork
has the sequence numbers for that but did not use them in the lock. Remix adds readers upstream does not have: the
ray tracing capture borrows the mapped memory of bound vertex streams, and the frame's end (`injectRTX`: acceleration
structure builds, the delayed sky) reads it after the draw's own command has run. The full drain covered those by
waiting for everything.

## Decision

Runtime patch `0127-Scope-D3D9-buffer-lock-waits-to-their-frame-and-repo.patch`:

- Each buffer records the command sequence of the last queued use of its mapping memory: the upload copy, a draw
  that reads a directly mapped stream, a ray tracing capture that borrows it, `ProcessVertices`.
- The device records the sequence of every frame's end. A lock of a buffer last used in an **earlier frame** waits
  for that frame's end; a lock of a buffer last used in the **current frame** waits for its own last command, and for
  an injection already queued that reads it. That is what the full drain guaranteed for this buffer's readers, and
  nothing of another buffer or a later frame is waited for.
- When that point has already run and the GPU does not use the buffer, the lock takes no synchronisation path at
  all.
- A reader that can come later than the wait target (a later draw of the same frame that matches a cached
  acceleration structure, a sky delayed past its frame, a portal's replay, a capture export) is found at the lock:
  the lock then waits for it, or gives the game a fresh copy of the buffer and queues the swap behind that reader.
- `rtx.usePerBufferLockWait` (True) is read at the lock; False is the earlier decision and the full drain, and
  switching it in a running game works. `rtx.logBufferLockStats` (False) writes, at most every ten seconds, how many
  locks returned without a wait, waited for the command thread or the GPU, switched a buffer to staging uploads or
  took the fresh-copy path. Texture locks keep the full drain.

A first version copied the borrowed vertices of every skinned draw, small quad and delayed sky and copied orphaned
buffer slices instead of cloning them. The review took that out: it would have added work to every scene with
NPCs to protect readers the frame-end wait already covers.

## Measured (PoC, 1600x900, four imported characters idle, switched back and forth inside one launch)

| | New | Old path |
|---|---|---|
| Frame, median of three rounds | 9.05 ms (110 FPS) | 13.00 ms (77 FPS) |
| The command thread's CPU a frame | 6.65 ms | 8.59 ms |
| Locks that waited (ten-second lines of three maps) | 0 of about 400,000 | every one |

- No buffer switched to staging uploads and the fresh-copy path was never taken in gm_construct with four
  characters, Modern House RTX or gm_csgoagency.
- The picture is the same: the two states differ by 0.17-0.19 on the 0-255 scale, two captures of one state by
  0.18-0.25. On the two large maps the switch changes neither the frame time nor the picture.
- The round's benchmark (2026-11-30, [report](../handover/perf-round-1-report.md)), four rounds in one launch: at
  1920x1080 on the low tier the old path made the frame 3.7-5.9 ms longer (10.4 against 15.3 ms); at 3840x2160,
  where the GPU then sets the frame, 0.3-2.2 ms longer, and the runtime's command thread did 1.5 ms more work a
  frame. Those launches, too, ran without the window in front.

## Consequences

- Characters stop costing the wait. What limits a scene full of them now is the main thread (the Hotloader's
  per-frame Lua is the next candidate) or the GPU.
- Any add-on that rewrites a static mesh in place gains the same way.
- The change is in the Direct3D front end every draw passes through, and its safety rests on finding every reader
  of mapped memory. The switch is the way back if a scene shows stale or torn geometry.
