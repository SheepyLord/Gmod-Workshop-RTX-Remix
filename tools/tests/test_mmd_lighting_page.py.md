# test_mmd_lighting_page.py

The Advanced MMD Animation Player's RTX Lighting settings also in the spawn menu's RTX Remix tab. Runs
[mmd_lighting_page_harness.lua](mmd_lighting_page_harness.lua.md) with LuaJIT (skipped without it) on the shipped
`cl_flashlight.lua`, and checks the tool file and the language tables as text.

- In an RTX start (`NativeLoaderRTXStart()` true) the `PopulateToolMenu` hook registers one page, `RTX Remix` /
  `Lights` / `mmd_vmd_npc_lighting`, even when the file is loaded twice; its controls are those
  `MMDVMDNPC.BuildLightingControls` builds, the same as the tool's sub-tab builds, and every bound convar exists.
- With RTX off, or without `NativeLoaderRTXStart`, nothing is registered.
- The tool's sub-tab calls the shared builder and holds no flashlight convar of its own.
- Every language table has the page's label.

Run: `python -I -B -m unittest discover -s tests -p test_mmd_lighting_page.py` from `tools`. No side effects.
