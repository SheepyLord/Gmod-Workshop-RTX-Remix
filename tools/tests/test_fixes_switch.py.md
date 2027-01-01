# test_fixes_switch.py

What the RTX fixes do when the player changes between path tracing and Source in a running game, without a game.

- `FixesSwitchTests` runs the scenarios of [fixes_switch_harness.lua](fixes_switch_harness.lua.md) in LuaJIT against the
  package's scripts. The mirror test compares host and guest views, ordinary clients, late joins and dedicated servers.
  It also runs `cl_rtx_misc.lua` with simulated icon generation and its timer. The old console
  command has to reach the renderer controller. Temporary changes to tracing must leave the
  renderer choice alone. Skipped without LuaJIT.
- `MaterialFileTests` reads material files as the engine does at DirectX level 80 (tracing) and 95 (Source). A
  `$fallbackmaterial` counts at the first alone: the engine asks for one only if the shader has a fallback, and Source's
  have none from level 90 up. The chrome material `debug/env_cubemap_model` is a plain texture while tracing and reflects
  in Source; the painted sky of gm_construct and gm_flatgrass runs its script (`SkyPaint`) for Source alone, whose shader
  needs it; the fallback that the game names but does not have for the underside of the coast water equals the package's
  own water underside.
- `SessionSettingTests` reads `cfg/autoexec.cfg` and the settings that the companion's controller changes for Source.
  `r_dynamiclighting` and `r_fastzreject`, work that no traced frame shows, are off, and Source gets the first one back
  (the second on NVIDIA cards, which [test_renderer_switch.py](test_renderer_switch.py.md) covers). `r_worldlights` is 2:
  more would bring lights into the traced picture that it did not have before the switch. No
  setting whose change makes the game load all its materials again (`mat_specular`, `mat_bumpmap`,
  `r_flashlightdepthtexture` and others) differs between the two renderers.

`python -m unittest discover -s tests -p test_fixes_switch.py` from `tools/`; exit code 0 when all pass. Reads only files of
the repository and writes nothing. What the switch looks like can only be seen in the game.
