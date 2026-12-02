# test_hotloader_active.py

The tests of the Model Hotloader's Dynamic Active Ragdoll
([ADR 0303](../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md)) that need no game.
`tools\test.ps1` runs it with the other Python tests.

```powershell
python tools\tests\test_hotloader_active.py
```

- **`ActiveTests`** runs every scenario of [`hotloader_active_harness.lua`](hotloader_active_harness.lua.md) under
  LuaJIT (`luajit` on `PATH`, or `%LOCALAPPDATA%\Programs\LuaJIT\bin\luajit.exe`); skipped when LuaJIT is not
  installed.
- **`ActivePiecesTests`** checks what the Lua, the module and the package must agree on:
  - the state slots `active_model.lua` names are the ones the module's `State` writes (34), and every function
    `active.lua` calls is one the module has (44) and one the harness's recorder answers;
  - the bone map gives every one of the engine's 21 parts one bone, and the spine's first three bones give the fit
    no joint (the module seats those joints itself);
  - the package ships the module with its licence and notice: `tools/workshop.json`'s part, `pins.json`'s pin, the
    part's index, the notice (the licence, that it is a modified build, where the source is) and the licence text;
  - the module stored in `packages/delirium-physics` is the one `pins.json` records, built from the crate, the
    build script and the pin as they are now (`delirium.packaged`: the module's SHA-256 and the cache key of its
    sources); a source changed since fails here until the module is built and stored again
    ([packages/delirium-physics](../../packages/delirium-physics/README.md));
  - the package workflow builds the module from its pin, with the lock file as it is, and the engine's source is
    not kept in this repository;
  - the bundled add-ons that meet a driven body: the Advanced MMD Animation Player has a waiting NPC put back
    before a dance starts, the Hotloader takes no dancer, a body handed back stops asking for the drawn model,
    and the Dynamic Ragdoll Collision Joint leaves a driven body alone;
  - the add-on's autorun sends and includes the new files in order, the library has the sub-tab, and every setting
    the page shows is one `active.lua` makes, with the switch off by default.

Reads files of this repository only; writes nothing. Exit code 0 when every test passes, 1 otherwise.
