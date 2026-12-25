# test_hotloader_absence.py

Runs [hotloader_absence_harness.lua](hotloader_absence_harness.lua.md) on the shipped `mmdhl/carrier.lua` and
`mmdhl/instances.lua` of the Model Hotloader, without a game.

```powershell
python -I -m unittest discover -s tools/tests -p test_hotloader_absence.py    # from the repository root
```

It fails when a character is made again at every corner the player walks round, and when one that is gone, hidden by the
server, cleaned away or long forgotten keeps its world, and when the client's character hooks do not tell of it (ADR 0529). No side effects. Exit codes as `unittest`.
