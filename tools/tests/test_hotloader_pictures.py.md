# test_hotloader_pictures.py

Runs the scenarios of [hotloader_pictures_harness.lua](hotloader_pictures_harness.lua.md) on the shipped
`mmdhl/pictures.lua` and the library preview code of the Model Hotloader, without a game.
It tests switching and closing previews while loads are pending, with and without native collection.
It also checks when the game starts reading existing and new archives for spawns and previews.
The server's wait for pictures is covered by `spawn_waits` in
[test_hotloader_server.py](test_hotloader_server.py.md).

```powershell
python -I -m unittest discover -s tools/tests -p test_hotloader_pictures.py    # from the repository root
```

A source check verifies that the client only polls live requests and both ways of discarding
a model queue their cleanup in the shared runtime, which owns the worker threads and can
outlive the client module.

No side effects. Exit codes follow `unittest`.
