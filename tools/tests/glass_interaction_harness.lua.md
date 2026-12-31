# glass_interaction_harness.lua

MIT LuaJIT harness for the actual `debris_scene.lua` and `debris_bullets.lua`. Run through
`test_glass_interaction.py`, or `luajit tools/tests/glass_interaction_harness.lua glass/addon/lua CASE`.
R14: `scene_kinds` adds a player in noclip and a spectating player, which get no hull in the scene.
`scene_ghost_carries` (the user's report of 2026-11-14): with the default mask (3) and all bodies (15), a flying
player's weapons (with a physics object, or only an owner), a spectator's (only a parent) and a prop parented to
the flying player are no bodies; a dropped weapon and a prop on a walking player are objects; only the walking
player has a hull. Landed, the player's hull returns and the prop on it is an object again. It fails on the
code before the fix (the weapons were props).

Cases: `scene_kinds`, `scene_ghost_carries`, `scene_still`, `scene_bears`, `scene_caps`, `scene_fallback`, `bullets_filter`, `bullets_rate`, `bullets_client`,
`bullets_go_on`.

`scene_bears` (ADR 0579): what loose glass may lie on is told with a number of its own: a crate as its box, a table by its physics object's shape, a desk of the server's by its model's sixteen largest
parts, a lift by what one sees of it from above, without its rails; one shape a snapshot, and then nobody is asked again; what is gone, or nothing to run into any more, is told once.
`scene_still`: forty things stand round a heap of dice: in between two proper looks a second they are only asked where they are, one that moves is seen in the same frame as the same thing, one that is
gone is gone, no shape is asked for while only dice lie there and each once when shards come, a light is no body. It fails on the code before 2026-12-24.

`bullets_go_on`: a bullet flies on behind a pane as a second bullet, a tick later, weaker and no farther than its reach. The
two hooks get exactly the fields the engine gives them (`Callback`, `Distance` and `HullSize` only to the first); weapons with a
callback, tempered glass that stands, the engine's own glass and other things stay as they are; at most three panes deep and a
bounded number a tick.

`scene_sweep_bounds` verifies approaching/away/distant bodies, the 192-unit lookahead cap,
immediate fast boxes, later convex upgrade, stable identities and resettable fast counters.
`scene_fast_replay` (3600 units/s) and `scene_fast_crowded_replay` (650 units/s behind 120 slow
candidates) implement spatial box queries and emit the actual captured rows between
`REPLAY_BEGIN`/`REPLAY_END` for the native replay regression. An optional third argument sets
the snapshot interval (1/60 or 1/30 seconds). Fast physics mesh extraction must not be called.
The Python test passes those rows to Jolt; this Lua harness does not pretend to simulate contacts.

`SysTime` is the harness's Source clock (`CurTime`), which only the cases advance, so the capture's
wall-clock budgets (the second shape cook within 0.5 ms) never depend on the machine: on a loaded
2-vCPU CI runner, `os.clock` (wall time on Windows) once deferred a cook and failed `scene_flags`.

`sceneperf` prints 1200-sample QueryPerformanceCounter timings after 80 warm frames: empty,
96 warm bodies and a 512-entry priority prefix. Timings include real capture code with engine
doubles and a native-sync double; no real engine query, native sync, Remix or GPU costs.

The physics-object double returns `GetAABB` in its own frame and places it with `LocalToWorld`, as the
game does; `scene_fallback` checks that a coarse box takes its body's world position and yaw, and
`scene_sweep_bounds` that a fast box sits at the body (both fail on capture code that used the AABB as
world bounds).

Source doubles forbid all position, velocity, force and damage writes and whole-map scans. Checks
living/shadow classification, per-bone ragdolls, stale physics identity, fallback shapes, spatial/body/
shape caps, removals, final trace/PVS forwarding, unchanged weapon callbacks, ammo metadata, token
buckets, expired/cleaned interest and receive-only clients. No game, native module, installed assets,
network or files are changed. Exit 0 prints an assertion count; assertion/Lua errors exit nonzero.
The replay emits only text to stdout and takes no installed assets.

R8-G scene_flags checks all 16 masks, default living exclusion, live/dead classification, NextBots and client ragdolls; capture rows carry their native category.

R8-G adds long-lived per-client interest/lease validation, actual client refresh/empty-update cadence, stock swing cooldown/animation coalescing, and read-only Source-clipped SWEP trace regressions. Existing bullet tests use the new bounded payload and verify numeric region tests.

The SWEP scenario also exercises stock fists' delayed line-then-hull pattern: one message keeps
the larger hull and the mean of the configured HitDamage range. Trace results remain unchanged.

Additional boundary regressions cover animation-before-command initialization and resending cooked shapes after a collision-mask change.

The all-mask regression also includes an equipped weapon, a dropped pickup and a living actor's bone follower: equipment/shadow contacts cannot bypass living-off flags.

The melee scenario additionally proves that conservative Source re-clipping shortens the forwarded endpoint while preserving the SWEP result, rejects solid starts, and bounds extra clipping queries even when no recipient region overlaps.

The SWEP regression mutates the returned vectors before the deferred send and verifies that the owned observation and the weapon's mutated result remain independent.

R19 (glass F-01): entity doubles gain `EyePos` (64 units above the position), `TestPVS(point)` (true
unless the case sets `sees(point)`) and `GetViewEntity` (`view` or the entity). `bullets_visibility`
claims a region around a remote fight for a player 20,000 units away and checks that nothing is sent
until the hit, the start or the point where the path passes the region is in that player's PVS, the
path comes within 1,024 units of its eyes, or a camera view entity sees it; the recent-break PVS bridge
is unchanged. It fails on the add-on before R19 (a far client with a claimed region received the shot).

`scene_air` (issue 90): grass that is called solid and has no shape is no body of the scene, asked once a model; a sofa beside it, a thing that is
solid by its box, a script's entity, a model whose files are not seen and a thing with a physics object of its own are; a switched-off wall is not.
One that is switched off between two looks round is told to be gone once and is not in any later snapshot; switched on again it bears as before.
