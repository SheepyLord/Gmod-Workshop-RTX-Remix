# motion_server_harness.lua

The LuaJIT side of [test_motion_server.py](test_motion_server.py.md): loads the Character Motion Importer's
`sv_commands.lua` with the parts of Garry's Mod it uses stubbed (hooks, net messages, timers, cvars and
`RunConsoleCommand` applied at the end of a frame, an in-memory `data/`, entities whose unknown methods do
nothing, a small JSON encoder and decoder), then runs one scenario.

```powershell
luajit tools\tests\motion_server_harness.lua <scenario> packages\character-motion-importer\mmd_vmd_npc\lua\mmd_vmd_npc
```

Scenarios: `select`, `play`, `reset`, `stop_all`, `disconnect`, `debug_rate`, `cvar_shutdown`, `cvar_crash`,
`cvar_lua`, `cvar_admin`, `cvar_owned`, `built_budget`, `build_limits`, `keep_flexes`, `ragdoll_collision`, `built_flags`,
`details_walk`, `build_model`, `play_from_frame`, `audio_messages`, `debug_apply_dancing`, `playback_motion`, `build_in_slices`, `built_in_slices` (what each checks: the table in [test_motion_server.py.md](test_motion_server.py.md)). The cvar
scenarios load the file a second time, with the same `data/` and cvars, for the next map's Lua state. The budget
scenarios lower the limits through `MMDVMDNPC.Guard`.

The stubs also cover a player's tool settings (`GetInfoNum` from `ply.info`), flex weights by controller id, the
pose-cut counter (NW2 integers), a model's ragdoll as `prop_ragdoll` entities report it (18 bodies on main bones;
a model whose name has `caped` 22, three of them on main bones), the collider class registered through
`scripted_ents.Register` with its shadow physics object, and the built folder listed from the in-memory `data/`
(the add-on's `BuiltMotionIDs`).

Scenario `dancer_gone_music` (2026-11-16): a dance with its music playing, its dancer invalidated, one Think: the
state goes and `mmdvmd_audio_stop` is sent.

Scenario `build_model` (ADR 0259, 2026-11-22): `BuildModelKey`, `SameBuildModel`, `BuildModelMembers` and
`NoteBuildModel` stubbed for three carriers of one skeleton (the real ones are in `sv_skeletons.lua`, tested by
[motion_skeleton_harness.lua](motion_skeleton_harness.lua.md)); a build is driven to its end through
`mmdvmd_build_frame_result`, then danced, invalidated through `mmdvmd_flex_override_clear` and cleared through
`ClearBuiltForPlayer`, with `file.Find` and `BuiltHeader` answering for the built folder.

Scenario `play_from_frame` (ADR 0435, 2026-12-20) sends the debug window's play request value by value, with
`net.BytesLeft` answering four bytes a queued value so the optional travel settings and the frame are read.
`audio_messages` (ADRs 0433, 0434) records what each sent message writes (`net.Start` and the `Write*` calls), so the
music start's motion and epoch and the pause's epoch can be read back. `RecipientFilter` is a stub (every dance sends a
music start since ADR 0434).

**Output:** `PASS <scenario>`, exit 0; a failed check raises `FAIL <scenario>: <why>` (exit 1).
**Writes:** nothing on disk.
