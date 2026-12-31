# test_hotloader_body_sound.py

Runs [hotloader_body_sound_harness.lua](hotloader_body_sound_harness.lua.md) on the shipped `mmdhl/life_sound.lua` of the Model Hotloader, without a
game, and checks that the file is sent to clients, loaded after the life layer, and sends no file names.

```powershell
python -E -s tools/tests/test_hotloader_body_sound.py
```

No side effects. Exit codes as `unittest`. Needs LuaJIT.

The scenario list includes host and listener handoffs on the same actors,
stock effect identity, real replacement availability and mixed guests.
It also covers moving supports, shared closing speed, slide thresholds,
two simultaneous listeners, one water entry and a cancelled breath.
