# 0518. Memory lies by how long it stays

- **Status** Accepted 2026-12-23, in the performance round "turbo".
- **Scope** Runtime patches ([runtime/README.md](../../runtime/README.md)). Package only, no loader change.
- **Belongs to** [0522](0522-idle-copies-of-game-textures-are-packed.md); makes what
  [0283](0283-idle-game-textures-are-released-below-the-budget-too.md) releases go back to the driver.

## Context

- The renderer takes memory from the driver in chunks and gives a chunk back only when it is empty. Chunks were 320 MB for
  video memory and 128 MB for system memory, shared by everything with the same access: targets, acceleration structures,
  game textures and replacement textures side by side.
- So after a few characters 0.4 to 1.7 GB of video memory were allocated and unused, and what ADR 0283 released mostly
  stayed in the pool. In a session of the user's own that had run for 50 minutes it was 1.9 GB.
- `vkFreeMemory` holds a lock of the driver: 5 ms for 320 MB of video memory, 35 ms and more for 256 MB of system memory
  (RTX 5090), on the thread that dropped the last reference, which records or submits a frame.

## Decision

1. **Video memory has chunks of 32 MB, separate for what stays** (targets, the renderer's own buffers), geometry, game
   textures and replacement textures. From 8 MB a resource has an allocation of its own, while less than half the driver's
   limit on their number is used; if the driver refuses, the chunks are tried.
2. **Cached system memory has chunks of 32 MB**, the texture copies 64 MB of their own. Uncached staging memory keeps 128
   MB, because it comes in bursts: with 32 MB a session asked the driver 84 times for it, up to 14 ms each.
3. **One thread gives memory back to the driver**, one object at a time, with a gap for submissions in between. An
   allocation that fails waits for what is on its way and tries once more.
4. **While the driver makes memory, no other thread waits for the lock of that memory type.** The others find room in the
   chunks there are; only one at a time asks for a new chunk.
5. **The blocks that hold the geometry of draws are used again** once nothing else holds a reference to them, instead of
   being asked from the driver, up to three full ones. The first small mapped pool starts with 16 MB.

`dxvk.memoryByLifetime = False` (or `DXVK_MEMORY_BY_LIFETIME=0`) brings the old layout back.

## Consequences

- In two sessions with ten characters one after the other at 3840x2160, video memory allocated and unused was 396 to 832
  MB before (`mem-ten0`) and 163 to 309 MB after (`mem-all1`). The two sessions loaded different amounts of textures.
- Memory goes back to Windows while the game runs: private memory fell from 22,947 to 16,096 MB in 50 seconds while 5.3 GB
  of texture copies were packed (`mem-pack1`).
- The driver is asked more often, for less at a time (31 to 40 calls a minute for video memory in the two sessions
  measured).
- Two pairs of targets that could share 34 MB were built and taken back: not proven for every debug view, for sparse
  rendering and for passes that are switched off in play.
- Only one computer was tested (RTX 5090).
