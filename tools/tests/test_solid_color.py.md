# test_solid_color.py

Runs [solid_color_harness.lua](solid_color_harness.lua.md) on the packaged `cl_fix_solid_color_materials.lua` of the RTX
fixes under LuaJIT, without a game.

```powershell
python -I -m unittest discover -s tools/tests -p test_solid_color.py    # from the repository root
```

It fails when a texture above 512 pixels costs a read of its file, when a smaller one is no longer checked, or when a
texture is read twice. No side effects. Exit codes as `unittest`.
