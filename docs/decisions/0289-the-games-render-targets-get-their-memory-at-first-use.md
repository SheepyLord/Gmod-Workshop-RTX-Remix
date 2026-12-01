# 0289. The game's render targets get their memory at their first use

Accepted 2026-11-30, the user's "After the 4K run" (to merge once the 3840x2160 run was in). Performance round 2, candidate B of [round 1's baseline](../handover/perf-round-1-baseline.md), picked by the user on
2026-11-30. Coded by Codex (task R3), reviewed and measured by Claude. Measured in the [report](../handover/perf-round-2-report.md).

## Context

The runtime's allocation census in round 1's baseline: the game's own full-screen render targets take 685 MB at
3840x2160 (12 colour targets of 33 MB, 6 depth buffers of 42 MB and one R32F target) and 172 MB at 1920x1080. Under
path tracing most of the engine's post-processing they serve is not shown, but which of them a frame still uses was
not known. D3D9 creates a render target's image and memory when the game creates the target.

## Decision

Three runtime patches:

- **0128, a count.** `rtx.logGameRenderTargetUse` (default False): for every texture or surface the game creates as a
  render target or depth stencil, the runtime records its size, format and usage and, for each kind of use (bound as a
  colour or depth target, sampled, copied, filled, cleared, locked, resolved, captured by the runtime), how often and
  from which frame; every 10 s it logs one `[GameRT]` row per target.
- **0129, memory at the first use.** `rtx.deferGameRenderTargetMemory` (default True, read when a target is created):
  an ordinary game-created render target or depth stencil (default pool, 2D, cube or multisampled) exists as a D3D9
  object from its creation; its Vulkan image and memory are created when something first binds, views, copies, fills,
  clears, locks, resolves, captures or exports it, with the zero clear a new image always gets, and kept for the
  object's lifetime. Its colour-target hash is reserved at creation, so the runtime's hashes do not change. Swapchain
  back buffers, the implicit depth stencil, the runtime's own resources, shared handles and the rarer kinds (volumes,
  conversion formats, extra usage flags) are created as before. False is the earlier behaviour exactly.

- **0131, binds and clears need no memory** (Codex, task R3b, after the count showed the first version saving nothing:
  the engine binds and clears every render target in the frame it creates it, and about 30 of the 35 are never used
  again): a binding no longer allocates, and a clear of a target without an image is recorded and replayed, after the
  usual zero clear, at the first real use (a draw while bound, a sample, a copy, a lock, a resolve, a capture, an
  export). The sky's clear colour still reaches the runtime in command order. It follows
  `rtx.deferGameRenderTargetMemory`.

## Measured (PoC)

- 1920x1080, low tier, gm_construct settled: 35 game render targets alive, 152 MB in their logical size; with 0131 only
  9 MB of them have an image (144 MB do not); the runtime's game textures 134 MB against 300 MB in the round's earlier
  launch without 0131.
- 3840x2160, high tier, four characters: 38 game render targets alive, 560 MB in their logical size; with 0131 only
  34 MB of them have an image (526 MB do not).

## Consequences

- A target the game never uses under path tracing holds no memory; one it uses costs the same as before, from its
  first use on.
- A first use costs about 0.2 ms of CPU on the calling thread per target (measured offline by the task: nine 4K
  targets first bound in one frame, 0.11-0.39 ms each), once.
- The measured memory saved per setting is in the [round 2 report](../handover/perf-round-2-report.md).
