# 0731. The radiance cache's buffers live as long as the frames that use them

Proposed 30 December 2026 UTC. Renderer only: [runtime patch 0263](../../runtime/patches/0263-Keep-the-radiance-cache-s-buffers-while-frames-under.patch). No loader change, no new setting.

## Context

Another "Graphics preset" on the RTX tab or in the renderer's own menu could end the game: 11 of 12 changes made in a running game lost the
graphics device, on an NVIDIA card and with the renderer that players had
([measurements](../RESEARCH.md#a-live-change-of-the-caches-quality-preset-lost-the-graphics-device-repaired-by-runtime-patch-0263)).

The graphics preset sets the quality of NVIDIA's neural radiance cache, and with it the number of training rounds. The cache then trains at another
resolution, so its buffers get another size, and the renderer let go of the old ones at once (`NrcContext::tryReallocateBuffer`). As a rule it may:
a command list holds what it uses until the graphics card is through with it. The cache's library, however, writes the addresses of its buffers into
the command list by itself, and the list only knew of the buffers that the renderer's own shaders bind. The training radiance and its parameters are
used by the library alone. They were gone while the last frames still read and wrote them, which is an MMU fault.

## Decision

Every command list that gets commands of the library holds all of the library's buffers (`NrcContext::keepBuffersForFrame`, before `BeginFrame`,
`QueryAndTrain` and `Resolve`). A buffer that was replaced goes when the last frame with it is done.

## Considered

- **Wait for the graphics card before a buffer is replaced**, as the context does at its end. Right as well, but the game stands still for it, and every
  new place where a size changes would have to think of it.
- **A new context for another preset**, as for another resolution. It waits too, and starts more anew than is needed.
- **The tab switches the cache off around the change.** It would need no new renderer. It leaves out the renderer's own menu, and the first time the game
  stood still for 10 s while the shaders without the cache were prepared.

## Consequences

- In one start on gm_construct (RTX 5090) 95 live changes did no harm, and the graphics driver logged no error: 21 of the cache's preset one by one and 24 in quick
  succession, 26 of the training rounds, the path length and the smallest feature alone, and 24 through the setting of the RTX tab. The renderer before it lost the
  device at the first change through the tab, on the same day, on a quiet machine, with 105 errors of the driver.
- Light and frame time stay as they were: the shaded doorway is 1.25 steps of 255 off the picture without the cache after three changes, and two such pictures differ by
  1.04. A frame took 3.35 to 3.39 ms at 1080p, against 3.48 to 3.49 in the start with the renderer before, so it takes no longer.
- For a few frames after a change the old and the new buffers exist side by side. The renderer's own video memory is the same after the changes as before them.
  The library itself keeps an old network, some 37 MB, until the new one has lived longer (runtime patch 0153). After the 95 changes that was
  3 GB for a moment, and it was gone 45 seconds later.
- A test reads the patches and fails when a call of the library loses its line
  ([`test_runtime_radiance_cache.py`](../../tools/tests/test_runtime_radiance_cache.py.md)). The effect itself needs a graphics card: the run above is the check.
- NVIDIA's own source had the same gap on 30 December 2026.
