# test_hotloader_entity_adapters.py

Runs [hotloader_entity_adapters_harness.lua](hotloader_entity_adapters_harness.lua.md) on the shipped `autorun/mmdhl.lua` of
the Model Hotloader under LuaJIT, without a game.

```powershell
python -I -m unittest discover -s tools/tests -p test_hotloader_entity_adapters.py    # from the repository root
```

It fails when a bone call asks its entity more than once a frame, or when an adapter answers for the wrong entity. No side
effects. Exit codes as `unittest`.
