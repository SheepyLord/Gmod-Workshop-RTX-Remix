# nlglass_engine_harness.lua

R7-C expects the additional per-player interaction control and verifies its six translated labels
(English is the source text) and reset default alongside the existing server settings/permission tests.
`debris_interest` exercises the real server/fracture path and checks that only released pieces
register a bounded recent-break region.

`lit_cracks` checks the materials (the package's tags, and the game's own white without them), that cracks and hearts lie just
outside both faces, corners clockwise seen from outside, and that the glass is drawn 7 mm thick. `walk_run` checks 200/249/250/400-unit/s
normal contacts, pre-movement sweeps, menu display and admin reset to the shared default 250;
since G1 integration also a player's physics-shadow collision at each speed (it took the prop
energy rule before, so a walk broke glass). `settings_migration` pre-creates the values
Glass-Rewrite-Remix archived under shared names (contact speed 80, velocity transfer 2, player mass
80), then checks the first start resets only the first two, records the migration and keeps a later
choice; it fails on 8536d87.

`guests` (ADR 0579): whoever joins without the package gets plates of the game's own glass over whole panes near them, hidden from everybody who has it; gone with the pane, the distance or the guest.
`leftovers` (ADR 0567): what a whole break leaves in a frame answers to shots, blows, crates, ragdolls, climbers and passers-by, for panes of ours and windows of the engine's, the same to the last
corner on the server, a client and a late joiner; late falls; clean-up. And from the review of round two: with the touch switched off who runs still gets through, a window that is only
removed leaves nothing, none come down later at 0 %, a dozen windows broken in one tick are taken over a few a tick, nobody's body is held on to. `sheet` (ADR 0568): a pane of tempered
glass that comes down is handed to the native world once, and is worked out here without one. `client_settings`: an open settings page follows what is changed elsewhere and sends nothing.

Fix-pass scenarios: `body_contact`, `player_move`, `client_settings`, `map_outputs`, `last_impact`,
`blast_order`, `budget`. Each fails against the 3096b2e add-on. They cover departing/distant/rotated
bodies, a 500-unit/s pre-movement contact with stopped entity velocity, independent replicated
client convars, raw once-only native output mirroring without Shatter, weak native impact recording,
blast-after-spawn ordering and the 8,192 slider limit.

Runs the actual G1-A bootstrap, server, protocol, entity, tool, catalogs, menu and client modules in
isolated mocked server/client Lua environments. `NLGlassDebris` is a stub exposing only the plan's
public API; no G1-B code, native module or game process is used.

```powershell
luajit tools/tests/nlglass_engine_harness.lua glass/addon/lua network
```

R14: `bodies` also checks that a touch from a player in noclip or spectating leaves the pane whole, and that
the same touch from a walking player still breaks it (the control).

Inputs: Lua root and scenario. `damage`, `collision`, `bodies`, `scripted`, `native`, `map`,
`collision_mesh`, `network`, `blast_cleanup`, `save_dupe`, `tool_menu`, `geometry`, `late_entity`,
`collision_failure` exercise all damage causes,
real PhysObj mass and relative velocity, deferred physics mutation, player/NPC/vehicle contacts and
hole exclusion, forced breaks without an initial snapshot, native health ownership and recorded /
breaker / nominal fallback, once-only surface output bridging, remaining frozen convexes, actual
typed packets with float32 fields, two-client replay, late join, cached mesh drawing, deduplicated
explosion impulses, cleanup epochs, property-only restore/dupe, tool CPPI/limits, translations,
admin authorization, injection refusal and reset (including queued edits), rotated triangular brush
frames/material objects, surviving cleanup panes, delayed client entities, reused index safety and
collision-build failure. Engine callback order and object liveness can be
controlled in memory. It asserts no server Think/Tick hooks are installed.

`topology` round-trips near-cap live cells/coarsening groups through the typed wire mock, checks
message size and compares the next break's polygons. `client_build` counts one physics build and
one mesh pair per break, no weak-hit rebuild and no repeated-packet debris. `draw_cull` counts
zero stationary Matrix/LocalToWorld/class calls, verifies distance/eye-plane culling and a moving
pose update. `draw_state` draws five panes of different colour, alpha and material, one of them hit: every mesh must be drawn
with its own pane's matrix, colour, alpha and material, the state left white, opaque and without a matrix, with few state
calls; after a pane's removal the draw list must hold exactly the records, each at its slot. `initial_sync`/`target_sync` check one readiness push and independent per-pane repair.
The contact probe includes the QA SetVelocity base impulse and player yaw; blast ordering also
covers an engine-native removal deferred after damage.

Second-pass `client_build` asserts no meshes/collision build in the receiving frame and one
build on the next. `build_queue` checks same-pane burst coalescing, two-pane and soft elapsed-time
limits, repeated Think calls, latest revision, shared render/collision positions, cancellation
by snapshots/removal/whole-break/cleanup, and collision attachment for a late entity. `shared_geometry`
checks triangle counts, position sharing, thickness and outward winding on a rectangle and triangle.
Lit cracks also check triangle winding after the shared strip builder changed.

`client_timings` prepares 100 hits, restores a fresh near-cap server/client state before each of
40 samples, and measures actual server/client hit/break handlers with QueryPerformanceCounter.
Client reset and initial snapshot/build are outside timing. The Lua mesh/convex work is real;
engine APIs, transport, debris simulation and renderer submission are mocks. It reports mean/p99
milliseconds; these numbers do not predict GMod/Remix frame times. Second-pass output separates
the receiving handler from the next frame's queued build and reports their per-sample sum, so
deferring work cannot hide it. The same workload prepares 502 cells before and 164 after the
new density cap. A mock frame advance drains work between the hit and break measurements.

2026-12-24: `window_kinds` (what a map's window is made of by name, place, size and setting; wired glass stays; a shop front
bursts after a few pistol rounds), `blast_windows` (a street: near windows break one a tick, farther ones crack, those of a
map's logic stay), `late_falls` (the same shards come down later for server and client, at most three), `bottles`. Timers of
half a second or more run only when a scenario lets the time pass (`pass`).

Output: assertion diagnostics and `engine <scenario> OK`. Side effects exist only in mocked tables
(network outboxes, collision meshes, sounds, UI controls, debris calls). No filesystem writes,
game launch, install mutation or network connection. Exit 0 passes; Lua assertions exit nonzero.
The bridge test proves input routing, not the engine's actual Hammer output semantics.

R8-G settings panels have 16 controls, including four category bits and a synchronized mask. Reset stays local for non-admins.


R19 (glass F-02): the realm's `net` gains `BytesWritten` (this double's bit count, in bytes), and
`network`, `initial_sync` and `target_sync` flush the server's timers before reading a sync reply:
nothing is written inside the request handler any more. `initial_sync` also checks that a repeated
full request, a minute later, sends nothing. `sync_pacing` builds twelve near-cap panes (about 5.7 KB
each here) and steps single ticks: the joiner's snapshots arrive over several ticks, a tick sends
another pane only while under `S.SYNC_BYTES`, every pane arrives once, a targeted resync during the
full sync goes first, a second full request is ignored, two joiners progress in the same tick, a
pane removed while queued goes out as a removal, a player who left is dropped and cleanup clears
every queue. It and the new `initial_sync` checks fail on the server before R19.

R9-G tests receipt-frame hole/prediction builds while retaining weak-hit queue limits, exact empty
Lua blast observation, real grenade explosion positions, rate/epoch boundaries and local/admin
clear permissions. r9_blasts and r9_clear are executable scenarios. Timing samples create a fresh
live pane each iteration and force the break phase; assertions require every timed impact to be
accepted, avoiding measurements of a record removed by a previous full release.
