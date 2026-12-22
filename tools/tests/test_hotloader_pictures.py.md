# test_hotloader_pictures.py

Runs the scenarios of [hotloader_pictures_harness.lua](hotloader_pictures_harness.lua.md) on the shipped
`mmdhl/pictures.lua` of the Model Hotloader, without a game. That a spawn waits for them is tested by `spawn_waits` in
[test_hotloader_server.py](test_hotloader_server.py.md).

```powershell
python -I -m unittest discover -s tools/tests -p test_hotloader_pictures.py    # from the repository root
```

No side effects. Exit codes as `unittest`.
