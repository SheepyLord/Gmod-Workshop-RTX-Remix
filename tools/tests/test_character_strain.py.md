# test_character_strain.py

Run this unittest with Python and LuaJIT on the hidden desktop.

```powershell
tools\check.ps1 --jobs 1 --only test_character_strain
```

It runs [the wrist fixture](character_strain_active.lua.md) using
[the Active harness](hotloader_active_harness.lua.md) and the add-on Lua files.
It reports to unittest and writes no fixture data. A missing LuaJIT skips the case.
The exit status is zero on success and nonzero on failure.
