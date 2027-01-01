# test_hotloader_active.py

The tests of the Model Hotloader's Dynamic Active Ragdoll
([ADR 0303](../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md),
[ADR 0305](../../docs/decisions/0305-active-ragdolls-body-shapes-and-get-up.md),
[ADR 0307](../../docs/decisions/0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md)) that need no game.
`tools\test.ps1` runs it with the other Python tests.

```powershell
python tools\tests\test_hotloader_active.py
```

The load regression verifies that a standing player keeps control and the body stays solid throughout a bounded attempt.

- **`ActiveTests`** runs every scenario of [`hotloader_active_harness.lua`](hotloader_active_harness.lua.md) under
  LuaJIT (`luajit` on `PATH`, or `%LOCALAPPDATA%\Programs\LuaJIT\bin\luajit.exe`); skipped when LuaJIT is not
  installed. On Windows, [the worker lifetime fixture](hotloader_worker_lifetime.lua.md) also runs the packaged module in isolated child processes. One test checks that every scenario the harness has is run here.
- **`ActivePiecesTests`** checks what the Lua, the module and the package must agree on:
  - the state slots `active_model.lua` names are the ones the module's `State` writes (35), every function the
    server's Lua calls (`active.lua`, `active_world.lua`, `active_weapon.lua`) is one the module has (70) and one
    the harness's recorder answers, the nine functions `active.lua` asks for before it switches on are the second
    and the third round's, and the client's finger file never touches the module;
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
  - the add-on's autorun sends and includes the files in order (the body shapes', the world's and the weapons'
    files are the server's alone, read past `active.lua`'s client part; the fingers' file is sent and read in the
    client part, and its frame hook is the switch's; the shapes' class is made when the switch goes on), the
    library has the sub-tab, every setting the page shows is one `active.lua` makes and every one it makes but the
    trial one is shown (64 with the switch), the switch is off by default, and the companion's render guard lists
    the thirteen Lua files (`active_moves.lua`, `active_muscles.lua` and `active_acts.lua` from the round of 2026-12-24).
    The module has 72 functions, and the Lua asks for the fourth round's (`Host`, `Sync`,
    `Lead`) before it switches on.
- `copies` ([ADR 0378](../../docs/decisions/0378-copies-of-what-the-active-ragdoll-has-are-the-games-own.md)): the
  duplicator copies the game's own characters (the harness's page says what it covers).
- The fourth round's scenarios: `driven`, `lasting`, `proposals` (the harness's page says what each covers); and
  `defaults` (ADR 0321): a setting the game kept at an old default is moved to the new one once per server.
- The fifth round's scenario, `round5` (ADR 0325): hits by the part they meet and the model's hitboxes, a waiting
  NPC's face on its body, stirs and stillness on the ground, and EEER's support waiting while the engine has a body.
- The sixth round's scenario, `round6` (ADR 0330): where a hit makes a character look, told to the engine, and the
  body's own face and eyes over its NPC's.
- The scenarios of the round of 2026-12-24 (a character that feels what happens to it): `muscles`, `carried_struggle`,
  `small_floor_writhe`, `dying_muscles`, `acts`, `own_pace_model`, `life_layer`, `arms_inside`, `ground_shares`,
  `spawn_shoulders`, `smooth_rise`, `stagger`, `arms_balance`, `struck_from_above`, `arm_poses`, `joint_order`, `neck_bears`, `lying_strength`, `rise_soft`, `ways_out`, `hostile_will`, `stood_on`, `on_the_ground`, `on_by_default`, `shapes_rest`, `default_review`, `page_status`, `past_reason`, `everyday`, `last_steps`, `reviewed`, `glide`, `under_water`, `grip_chain`, `calm_again`, `dies_in_the_beam`, `aim_mended`, `strangers`, `loosed`, `refused`, `npc_fit`; and that `anatomy.lua` loads before `active.lua`, on which the last one rests.

Reads files of this repository only; writes nothing. Exit code 0 when every test passes, 1 otherwise.

Also verifies that the server controller loads after the client returns and stays out of the client download list.

The rise_return scenario distinguishes a folded limb from a blocked trunk, refuses an
unsafe landing and verifies that another hit interrupts the physical return blend.
