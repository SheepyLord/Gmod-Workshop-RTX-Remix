# test_runtime_matter.py

Checks the runtime patches of the "alive" round's matter part, from 0163 on: light on see-through sprites
([ADR 0544](../../docs/decisions/0544-see-through-particles-are-lit-from-a-grid-of-their-own.md)), closed bodies of glass (ADR 0545), light
through them (ADR 0546), lamps in the mirror of glass and water (ADR 0547), wet things (ADR 0548, and their look of ADR 0573), and the one switch they all stand behind
with the guard against pixels without a number (ADR 0559).

- `test_light_of_sprites`, `test_closed_bodies_of_glass`, `test_light_through_glass`, `test_glints_on_glass` and `test_wet_look` build and run
  the fork's own tests of the numbers, with their headers, rebuilt from the patches. [Compiler and patch inputs](runtime_patch_unit.py.md)
- `test_scenes_without_them_do_not_pay` counts where the shaders ask `GlassLightArgs::enableMatter`, and that no part but the lamps in mirrors
  is asked for without it.
- `test_glass_in_water`: before each vertex of a path the shaders say what the path is in, so that glass in water, or behind a window of a
  single sheet, is no mirror.
- `test_glare_is_no_black_dot`: the tone mapper makes no black dot of what is brighter than the end of Ray Reconstruction's scale.
- `test_no_pixel_without_a_number`: light, the finished picture and the sprites' grid are tested on their bits.
- `test_sky_beside_the_primary_rays`: a glint's look at the clouds' shadow does not keep the sky's tables from running beside the first pass.
- `test_sprites_keep_their_color`: the color of a sprite's vertices is not taken for baked light, and the dust of bullets alone is put right
  (`dust_color.h`, whose numbers `test_particle_light.cpp` checks).
- `test_wet_things`: the wet look asks whether its path is in water, where there is no film and no drop; both places that give a surface its motion
  take a running drop's slide; and the four options have their defaults, `rtx.gmod.wetDarkness` 0.
- `test_flashlight_and_eye` runs the fork's test of the player's lamp and the exposure
  ([ADR 0581](../../docs/decisions/0581-the-flashlight-does-not-outshine-the-eye.md)) and checks that it is one lamp only, that C++ and shaders mean the
  same 16 bits, that the sample and its weight both know the limit, that the option is off by default and that the flashlight's Lua asks for it.
- `test_view_model_is_not_kept`: anti-culling keeps no view model that the game has stopped drawing. The rule needs a device, so only its place in
  the code is checked.
- `test_bullet_holes_of_2048_texels` finds the size in the renderer's interface and compares every `rtx_damage_mask_api.h` under `packages/` with the
  patch's to the byte.
- `test_copies_of_the_wet_interface` compares every `rtx_wet_api.h` under `packages/` with the patch's to the byte, and finds the five exports.
- `test_options` checks five rows of the fork's `RtxOptions.md`.

From `tools`, run `python -m unittest tests.test_runtime_matter`. The compile tests use a temporary directory under `out/tmp` and skip without
MSVC; the other checks run on every platform. Exit 0 means all applicable checks passed.
