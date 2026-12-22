# test_hotloader_physics_lod.py

Runs every scenario of [hotloader_physics_lod_harness.lua](hotloader_physics_lod_harness.lua.md) on the shipped
`mmdhl/physics_lod.lua` of the Model Hotloader, without a game.

```powershell
python -I -m unittest discover -s tools/tests -p test_hotloader_physics_lod.py    # from the repository root
```

It fails when a character near the player has its bones read for nothing, or when one gets less physics than its
distance, sight and speed allow. No side effects. Exit codes as `unittest`.
