# test_hotloader_active.py

The tests of the Model Hotloader's Dynamic Active Ragdoll
([ADR 0303](../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md),
[ADR 0305](../../docs/decisions/0305-active-ragdolls-body-shapes-and-get-up.md)) that need no game.
`tools\test.ps1` runs it with the other Python tests.

```powershell
python tools\tests\test_hotloader_active.py
```

- **`ActiveTests`** runs every scenario of [`hotloader_active_harness.lua`](hotloader_active_harness.lua.md) under
  LuaJIT (`luajit` on `PATH`, or `%LOCALAPPDATA%\Programs\LuaJIT\bin\luajit.exe`); skipped when LuaJIT is not
  installed. One test checks that every scenario the harness has is run here.
- **`ActivePiecesTests`** checks what the Lua, the module and the package must agree on:
  - the state slots `active_model.lua` names are the ones the module's `State` writes (35), every function
    `active.lua` calls is one the module has (53) and one the harness's recorder answers, and the four functions
    `active.lua` asks for before it switches on are the second round's;
  - the bone map gives every one of the engine's 21 parts one bone, and the spine's first three bones give the fit
    no joint (the module seats those joints itself);
  - the package ships the module with its licence and notice: `tools/workshop.json`'s part, `pins.json`'s pin, the
    part's index, the notice (the licence, that it is a modified build, what was taken of the engine's playroom,
    where the source is) and the licence text;
  - the module stored in `packages/delirium-physics` is the one `pins.json` records, built from the crate, the
    build script and the pin as they are now (`delirium.packaged`: the module's SHA-256 and the cache key of its
    sources); a source changed since fails here until the module is built and stored again
    ([packages/delirium-physics](../../packages/delirium-physics/README.md));
  - the package workflow builds the module from its pin, with the lock file as it is, and the engine's source is
    not kept in this repository;
  - the engine's get-up motions are cut out of the pinned playroom file at build time (`pins.json`'s
    `delirium.getup`, the build script, the crate's `include!`), none of them kept here, and the crate's own tests
    get a body up;
  - the bundled add-ons that meet a driven body: the Advanced MMD Animation Player has a waiting NPC put back
    before a dance starts (without the Hotloader's shapes), the Hotloader takes no dancer, a body handed back
    stops asking for the drawn model, the Dynamic Ragdoll Collision Joint leaves a driven body alone and may have
    one that lies as the game's ragdoll, and the shapes are out of every trace and of the scene capture;
  - the add-on's autorun sends and includes the files in order (the body shapes' file is the server's alone and
    its class is made when the switch goes on), the library has the sub-tab, every setting the page shows is one
    `active.lua` makes and every one it makes but the trial one is shown, the switch is off by default, and the
    companion's render guard lists the four Lua files.

Reads files of this repository only; writes nothing. Exit code 0 when every test passes, 1 otherwise.
