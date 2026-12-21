# test_runtime_lens_flare.py

Checks runtime patch 0145 and the RTX Remix tab's row for it ([ADR 0442](../../docs/decisions/0442-a-lens-flare-from-the-sun.md)):
the lens flare of the brightest distant light, the sun, drawn by one compute pass after motion blur and before
tonemapping while the light is in view.

- `test_shapes` builds and runs the fork's `tests/rtx/unit/test_lens_flare.cpp` with `fork_lens_flare_shapes.h`, both
  rebuilt from the runtime patches: every pixel the pass reads to see the light lies inside the zone it never writes,
  the six-bladed aperture's outline, a ghost's rim from red outside to blue inside, the ring ghost, six spikes at right
  angles to the blades, the strength rule (none for a hidden light or one at the threshold, full far above it, half for
  half the disc) and a bound on the whole flare. [Compiler and patch inputs](runtime_patch_unit.py.md)
- `test_after_motion_blur_before_tonemapping` reads patch 0145's hunk of `rtx_context.cpp`: the hook comes after
  `dispatchPostFxMotionBlur` and before `dispatchToneMapping`.
- `test_one_dispatch_reads_what_it_never_writes` rebuilds the pass: the light's disc is gathered before anything is
  written, the keep-out check comes before the one write, and the keep-out is 1.5 pixels with 16 x 16 groups.
- `test_gates` rebuilds the hook: post effects and the flare's own option, a poster's tiles, VR, a light behind the
  camera, the brightest distant light, the tonemapper's exposure read by option name, and the sun taken opposite the
  light's direction of travel.
- `test_options_and_their_texts` checks the switch's default, the five rows of the fork's `RtxOptions.md` and the four
  menu labels translated in each of the six languages.
- `test_the_tab_turns_it_off` reads `companion/.../nativeloader_menu.lua`: the **Lens flare** row sets
  `rtx.postfx.enableLensFlare`, right after Post effects.

From `tools`, run `python -m unittest tests.test_runtime_lens_flare`. The compile test uses a temporary directory
under `out/tmp` and skips without MSVC; the other checks run on every platform. Exit 0 means all applicable checks
passed.
