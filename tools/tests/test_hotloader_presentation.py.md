# test_hotloader_presentation.py

Runs [hotloader_presentation_harness.lua](hotloader_presentation_harness.lua.md) on the shipped `mmdhl/instances.lua` of the
Model Hotloader, without a game.

```powershell
python -I -m unittest discover -s tools/tests -p test_hotloader_presentation.py    # from the repository root
```

It fails when a further character of the same model writes the rig or decodes the description again, or when the natives
are not told the whole rig and every setting. No side effects. Exit codes as `unittest`.
