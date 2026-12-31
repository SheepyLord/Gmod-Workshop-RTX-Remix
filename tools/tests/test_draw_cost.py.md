# test_draw_cost.py

Checks what the RTX fixes' texture tracker costs a repeated draw
([ADR 0513](../../docs/decisions/0513-what-the-texture-tracker-costs-a-repeated-draw.md)): the fixes' native patch
[draw-cost](../../packages/fixes/licenses/oversized-skinning/draw-cost/README.md).

```powershell
cd tools; python -m unittest discover -s tests -p test_draw_cost.py -v
```

- **The patch** (`PatchFiles`): its complete files are its after side by blob id, and with the patch taken off its before
  side. It follows `skybox-room` in `tools/ci/pins.json`; while it is the last patch, the recorded tree is
  the one its README names. Nothing of the counters used for measuring is left in it. `FindVar`, whose symbol
  search must not run beside the main thread's, is called in one place, behind the check for the main thread.
- **The regressions** (`Regressions`; Windows with the VS 2022 Build Tools) lay out the sources twice, as the patches up to this
  one leave them and as they are without it (a later patch that changes the tracker has a comparison of its own,
  [test_renderer_change.py](test_renderer_change.py.md)):
  - `bind_decision_cache_test`, `render_thread_vars_test`, `bind_pins_test` and `cache_walks_test`, compiled with
    `cl /EHsc /std:c++17 /W4 /WX`: each memory and what ends it.
  - The released tracker beside the new one. Both are compiled from their own `d3d9_texture_tracker.cpp` against
    `tests/tracker_world`, a made-up engine whose materials, parameters and textures come and go at recycled addresses. Over
    eight histories of 20,000 draws, on the main thread and beside it, both have to print the same sums of everything they
    did and of what they hold at the end.
  - The new tracker's self-check over such histories, also over ones where `$basetexture2` changes during a bind: there it has
    to name that difference, the only one allowed, and has to have found some.
  - Single draws said outright: a part of a material page whose page was unloaded, a second base texture given during the bind,
    a material set up by its bind. The released tracker has to miss the last two (the last one only off the main thread) and
    nothing else: that is the difference in time the decision record names.

Reads only this repository; the C++ checks write and remove scratch folders under `out\tmp`. Exit codes: unittest's.
