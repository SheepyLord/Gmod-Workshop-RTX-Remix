# test_remix_settings.py

The bounce_defaults scenario also verifies twelve on explicit activation, rejection of an
unsupported sixteen-bounce value, and acceptance of a deliberate eight-bounce override.

Runs nine persistence scenarios, the Rendering pages' check (`rendering_pages`: the eye-white settings on
their own page, Eye whites, and Model outlines without them) and the renderer switch's (`renderer`: its
status line in every state, and the choices for Source) in [remix_settings_harness.lua](remix_settings_harness.lua.md)
using LuaJIT. Each runs with the RTX fixes' real `rtx_pseudoplayer` default, read from
`packages/fixes/.../remixlua/cl/cl_rtx_misc.lua` (1: the body proxy on), so `fresh` fails if a map
start writes the player shadow over Remix's saved settings, and `player_shadow` checks that only
turning the body on (or the opt-in startup replay) writes it. A second test checks that the menu
does not create `rtx_pseudoplayer` itself (that default would be dead and misleading). Included in
tools/test.ps1's unittest discovery. Skips if LuaJIT is unavailable. No game, GPU, disk writes or
network access. Exit 0 on success; nonzero on test failure.

The start_order case checks the rendered Start here and New effects buttons after a menu rebuild,
including reversed and translated labels. A missing panel or an unrelated category stays untouched.

The post scenario verifies all post-processing switches and slider limits, no writes
on open, reuse of the master controls and reset without clearing unrelated preferences.

Three guest startup cases check registration, rebuild and opt-in settings
replay with a matching normal menu, with an older host's and without one. A
fourth checks that a host's menu in the server view does not count.
