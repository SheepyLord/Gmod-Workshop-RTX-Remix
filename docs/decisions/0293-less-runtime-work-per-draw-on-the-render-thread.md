# 0293. Less runtime work per draw on Source's render thread

Accepted 2026-12-01, the user's request of 2026-12-01 ("Address the remaining points in the performance optimization
list ... Update to workshop when you finish"): round 1's candidate 3. A Codex worker started it (task R5) and was
stopped at the user's word; Claude reviewed, finished, tested and measured it. Runtime patch 0132.
[Report](../handover/perf-round-3-report.md).

## Context

- Where the processor sets the frame (gm_csgoagency at 1920x1080 on the 8 GB settings), Source's render thread spends
  about 17 ms a frame, 5.3 ms of it in the runtime's own code (measured, round 2's CPU profile). Among its largest
  items: scheduling the hash and bounds jobs (0.9 ms), copying draw records (`GeometryBuffer`, `LegacyMaterialData`,
  `DrawCallState`: 0.76 ms) and the texture category lookups (0.32 ms).
- `DrawCallState` declares a copy assignment and no move assignment, so `std::move` into and out of the draw queue
  copied every reference it holds (atomic increments and decrements).
- Each draw looks its color texture up in thirty-odd category sets, although most of a frame's draws use textures
  the previous frames used.
- The user's rules: the same picture, every gain measured, each change with a switch back.

## Decision

Three changes, each behind a live runtime option (default True; False is the earlier code path), plus a counter:

- `rtx.memoizeDrawTextureCategories`: a 1,024-entry memo of a texture's category flags, keyed by its hash (after
  eye-white aliases) and the camera-texture flag. A miss runs the original tests; any change of a resolved category set
  clears the memo. Draws that already carry category bits, and option dependency scopes, take the direct path.
- `rtx.moveDrawCallState`: the draw record moves into and out of the queue. Each packet carries the switch it was sent
  with. The fields a move empties are rebuilt by the next draw's preparation before they are read; scalar state,
  matrices and clip planes carry forward as before.
- `rtx.streamlineGeometryJobSubmission`: a geometry job is published into its worker's queue with one capacity check;
  the queue's release store of its tail publishes the captured task, as the earlier push did.
- `rtx.logDrawPreparation` (default False): draw counts per path and the summed preparation time every ten seconds.

## Consequences

- Measured in the PoC on gm_csgoagency at 1920x1080 on the 8 GB settings (one launch, each switch off and on twice):
  12.87 against 13.26 ms a frame with all three (76.7 against 74.6 FPS); the memo 0.23 ms, the moved record 0.11 ms,
  the jobs published once 0.09 ms, each above the spread of two windows of one state. The same picture: each state's
  picture against the other's differs no more than two pictures of one state.
- Where the GPU sets the frame (4K) nothing changes in the frame time (inferred).
- The memo holds 1,024 flags; a texture whose hash shares a slot with another is classified again when it comes back.
  Category options set at run time (the Remix API, `RemixConfig`, the menu, mods' layers) clear it through the sets'
  copies.
- Each switch can be turned off in a running game for a comparison; off is the earlier code path.
