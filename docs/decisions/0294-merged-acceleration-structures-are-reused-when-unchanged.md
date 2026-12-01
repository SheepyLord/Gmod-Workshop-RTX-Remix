# 0294. Merged acceleration structures are reused while their content is unchanged

Accepted 2026-12-01, the user's request of 2026-12-01 ("Address the remaining points in the performance optimization
list ... Update to workshop when you finish"): round 1's candidate 4. A Codex worker started it (task R6) and was
stopped, unbuilt, at the user's word; Claude finished, built, tested and measured it. Runtime patch 0133.
[Report](../handover/perf-round-3-report.md).

## Context

- The runtime merges small static meshes into shared bottom-level acceleration structures (buckets). A Vulkan profiler
  capture at 3840x2160 showed them built in full every frame while nothing moved: 67,316 triangles in Modern House's
  courtyard, 581,792 on gm_csgoagency, 10,427 for the held physics gun; 0.5-0.9 ms of GPU commands a frame, where at
  4K the GPU sets the frame (measured, round 1).
- ADR 0276's bucket cache skips a clean bucket's build only when its content hash matches, and the scene cache only
  when nothing in the scene changed. Codex's reading of the code: one changing member (a new or moving prop) sends its
  whole bucket through the pool; an attached opacity micromap keeps the content hash from skipping the build; the view
  model's clone marks itself updated every frame.

## Decision

- `rtx.reuseMergedBlas` (default True, read at each scene submission; False is the earlier path): world instances that
  change this frame (created this frame, not static, their mesh updated this frame, a material change, animated, or
  without position or index hashes) go into buckets of their own, so the stationary world's buckets stay clean. Each
  bucket records its inputs: the mesh's build record with a geometry revision that every geometry write advances, the
  world transform, the instance's identity, the buffers, billboard and index offsets and the opacity micromap bound to
  each geometry. A bucket whose key and inputs match last frame's keeps that BLAS: no build, update or size query, and
  its instance still reaches the TLAS. Exact hits are reserved before the pool's size-based selection; a BLAS touched in
  the last frame (two with the previous TLAS) is never given to another bucket. A cached bucket is restored only when
  every member is live and unchanged; removing an instance invalidates its own bucket.
- `rtx.logMergedBlasStats` (default False): builds, updates and reuses with their triangles per bucket kind every ten
  seconds.

## Consequences

- Measured in the PoC at 3840x2160 (one launch per map, the switch off and on twice): Modern House's courtyard 16.63
  against 17.26 ms a frame (60.2 against 57.7 FPS), gm_csgoagency 16.41 against 17.00 ms; fewer long frames. At
  1920x1080 on the 8 GB settings, where the processor sets the frame, no change. The same picture.
- The counter shows the saving's source: on gm_csgoagency 99.0 % of the merged triangles were built each frame without
  reuse, 0.7 % with it; changing props are refit.
- A bucket that holds a changing prop is still built or refit each frame; the stationary world no longer is.
- Off restores the earlier path in a running game, for a comparison or if a scene shows a stale structure.
- Correction (2026-12-01, after the merge): another session's package build overlapped the courtyard's second pair of
  windows. Its first pair alone gives 16.70 against 17.10 ms (0.40 ms); gm_csgoagency's undisturbed 0.59 ms stands.
  The saving at 4K is 0.4-0.6 ms a frame, with no clear change in long frames.
