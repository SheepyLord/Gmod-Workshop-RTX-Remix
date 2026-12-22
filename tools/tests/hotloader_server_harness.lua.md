# hotloader_server_harness.lua

The LuaJIT side of [test_hotloader_server.py](test_hotloader_server.py.md): stubs the parts of Garry's Mod
that Model Hotloader's server and client Lua use (hooks, net messages read from a queue and counted when
sent, entities whose unknown methods do nothing, `CanProperty` recording the property asked), loads the
production slices the test wrote, then runs one scenario.

```powershell
luajit tools\tests\hotloader_server_harness.lua <scenario> packages\model-hotloader\mmd_hotloader\lua\mmdhl <slices file>
```

The slices file holds `-- slice <name>` ... `-- end <name>` blocks: `sharing` (`mmdhl.CanEdit`,
`mmdhl.OwnsEntity`), `rigs` (`sharing.lua`'s arms previews, saved-rig pruning and map-start restore) and `carrier`
(the `mmdhl_collision_mesh` receiver).

Scenarios: `remove` (loads `server.lua`, and `bone_pose.lua` in the server realm for the `bone` action since ADR 0376), `attach` (`props/server.lua`), `mesh` (the carrier slice), `scene`
(`scene_sharing.lua` as the client); from the review of 2026-11-16 `replace_burst`, `reset` (also
`physics_reset.lua`), `dupe_factory`, `spawn_quantize` (`server.lua`), `separator_place` (`separator/server.lua`) and
`rigs` (the rigs slice). `userinfo` loads the real shared settings file and checks that a remote server uses defaults,
a listen host reads its own local values, and an older client's explicit userinfo still wins. `separator_place` also
checks that a new client's optional collision/gravity/surface fields reach placement while the old message works.
`spawn_preference` executes the client library's real request function and checks that saved NPC health is sent in
the spawn action without replacing an explicit per-spawn choice.
`spawn_waits` (`server.lua`) checks that a character is read and fitted while the player's game still loads its textures, that
it comes when they are there, once, and that nobody comes for a player who left or on a map that was cleaned (ADR 0460).
`prop_tool_settings` loads the actual Static Prop tool on a listen-server stand-in and checks that a click uses the
host's local collision, gravity and surface settings even though those ConVars are not userinfo.

Since the review of 2026-12-07 ([ADR 0371](../../docs/decisions/0371-a-hotloader-server-is-told-the-choices-it-reads-without-a-request.md)):
`userinfo` also sends the server `mmdhl_player_settings` and checks that only the four synced names are kept, per
player, bounded and at the client's pace, and that old userinfo still wins; `settings_sync` loads the real
`settings.lua` as the client and checks that nothing is sent to a server without the channel or in single-player,
and the four choices after the join and after a change; `prop_tool_settings` also clicks as another player whose
client told the server its choices, and as one that told nothing.

**Output:** `PASS <scenario>`, exit 0; a failed check raises `FAIL <scenario>: <why>` (exit 1).
**Writes:** nothing on disk.
