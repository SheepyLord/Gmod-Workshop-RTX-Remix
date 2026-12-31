# Dedicated broken-glass world (G1-B)

C++20 x64 client module/core, MIT. Built by `tools/build.ps1`; nothing is installed by this build.
Jolt 5.3.0 is statically linked from [the pinned source](../../third_party/jolt/README.md).

| Source | Purpose |
|---|---|
| `geometry.h` | Source-unit geometry, input limits and hull validation |
| `bsp.h`, `bsp.cpp` | Selective range reads, compact VBSP construction, LZMA collision lumps, world brushes, displacement triangles and static-prop metadata |
| `world.h`, `world.cpp` | Separate Jolt world, worker pool, pieces, fixed stepping, interpolated poses, sleep/wake and budgets |
| `fracture.h`, `fracture.cpp` | Convex XY outlines, seeded hit-centred convex clipping, centroids and extrusion for follow-up splits |
| `grains.h`, `grains.cpp` | Loose glass that gives way (ADR 0568): dice, splinters and powder as points with a size and a turn; falling, rolling, heaps, what pushes them, and the meshes they are drawn with. No engine, Lua or physics library |
| `sheet.h`, `sheet.cpp` | A pane of tempered glass that lets go (ADR 0568): the plates it comes down in, their seams, a corner that crumbles, and what a plate looks like |
| `world_sheet.inl` | Part of `world.cpp`: those plates as bodies that hang by their seams and in their frame, tear, tumble and are dice in the end |
| `bearers.cpp` | Part of `Grains`: what lies on things that stand there or move slowly (ADR 0579), kept in each thing's own frame; riding along, sliding off, falling when the thing is gone |
| `source_view.cpp` | Part of `Grains`: what Source is shown of them while it draws the world ([below](#source-display)); the plates' part is in `world_sheet.inl` |
| `grain_view.h`, `grain_view.cpp` | Hands both to the path tracer through its own interface ([`third_party/remix`](../../third_party/remix/README.md)), from the thread that steps them. It names itself version 0.1000.1, as every client of the package must (the renderer keeps one version for all of them, [ADR 0445](../../docs/decisions/0445-old-api-clients-material-extensions-read-at-their-own-size.md)), and hands surfaces over at that version's size |
| `optics.h`, `optics.cpp` | Tells the path tracer what the slots of the tool "Glass & Optics" are made of (`rtxoptics_*` of `d3d9.dll`, resolved at run time); no world of broken glass is needed |
| `rtx_optics_api.h` | The renderer's own header for that, byte for byte |
| `optic_tags.inl` | The hashes of the ninety-six slots' textures, written by [`tools/glass/tags.py`](../../tools/glass/tags.py.md) `--native` |
| `module.cpp` | Client-only `ILuaBase` binding, raw table access, numeric/type validation and exception-to-result boundary |
| `tests/fixture.h` | Generated synthetic room, displacement and static-prop BSP; no game files |
| `tests/test_glass.cpp` | Parser, sparse 300 MiB pakfile, static-prop offsets and LZMA, hull, boundary, lifecycle, interpolation and 4,000-piece benchmark tests |
| `tests/test_interaction.cpp` | One-way kinematics, contact/bullet/blast/fall damage, convex area/minimum-size/capacity tests and bounded-cost benchmarks |
| `tests/test_r9.cpp` | Irregular one-unit fracture, multi-child budgets, bounded sounds, BSP buoyancy, reverse-velocity reproductions and environment CPU costs |
| `tests/test_r19.cpp` | R19 review: expansion charged before inflating (collision and static-prop lumps), the static-prop total across aliased entries, the leaf walk's work budget, and import cancellation when a world is destroyed |
| `tests/test_grains.cpp` | Grains and sheets: rest and heaps, a lane behind a foot, a crate's bow wave, bullets and blasts, edges and ponds, limits, that what lies costs nothing, stairs, two floors close together, that a die at rest looks as it did, dice on crates, tables, lifts, planks that tilt and things that go, plates that fill their pane, a pane that comes down as dice; prints what a step costs |
| `tests/test_source_view.cpp` | What Source is told, by a client that keeps the meshes as the add-on does: once and nothing at rest wherever one goes, new glass alone, a foot through 3,000 dice, no die that is missing for a picture (also when squares go over in parts, when more fly than there is room for, and when nearer ones come), that nothing moves any more whichever plan says so, a lift that goes and stops, squares that are emptied, a pane near and far and with time for few meshes, a street of panes, the numbers' bytes, and that the path tracer's lists stay the same corner for corner; prints what a picture costs |
| `tests/test_optics.cpp` | Looks on their way to the renderer: every row checked, slots and hashes, an older renderer and one that is not ready |
| `tests/import_probe.cpp` | Read-only offline map counts/timings; run `nl_glass_import_probe <map.bsp>` explicitly, never via CTest |
| `tests/scene_replay.cpp` | Replays actual Lua capture rows from stdin into a generated sleeping nine-piece pile; checks movement/damage, prescribed mirror trajectories and the disabled control |
| `tests/fake_lua.h`, `tests/test_binding.cpp` | Strict stack-based `ILuaBase` double executing the actual exported callbacks, including realm refusal and reused pose tables |

All API vectors use Source coordinates (Z up), one unit = 0.0254 metres. Angles are Source
pitch/yaw/roll, spin is a world-space axis times degrees/s. Gravity defaults to 600 units/s².
The world uses `max(1, min(8, hardware_concurrency - 2))` Jolt workers. A background coordinator
owns the world during asynchronous imports/finishes/steps; Lua polls and renders the last published
poses without waiting. All Jolt jobs join before a result is published. Only cleanup/shutdown may
wait for an in-flight operation; ordinary busy mutations return nil/reason. No worker calls an
engine or Lua interface. `Stats` returns a pre-dispatch snapshot while busy.

Body budget is 1-8192. Stored and expanded collision data each cap at 256 MiB, each inflated lump at
128 MiB, LZMA dictionary at 64 MiB, static bodies at 32768, prop collision models at 2048,
convexes/model at 128, points/hull at 256. R19: an LZMA lump's declared size is checked against what
is left of the 256 MiB before its buffer exists, and an inflated `sprp` game lump is charged to the
same budget; the 32,768 static-prop records count across every `sprp` entry together (128 directory
entries may name one payload); the world-leaf walk visits at most 8,388,608 leaf-brush references
(four times the largest leaf-brush lump accepted; a compiled map visits each at most once). Destroying
a world (`Shutdown`, `Init`, module close) requests a stop that an import checks between nodes,
brushes, displacements, static-prop entries and cooked shapes, so it no longer waits for the rest
of a map; one LZMA lump still decodes in a single call. Init/map import reserve no simulation scratch. On the
first active step the reserve follows live demand (2 MiB + 8 KiB per live piece, rounded to 256
pieces), then grows to observed peak demand. Jolt's non-aborting heap fallback handles a new peak;
body/pair/contact limits bound work. Pair/contact capacities are `max(1024,budget*8)` and
`max(1024,budget*4)` respectively.
Cache saturation increments per-kind counters and continues Jolt's safe partial-contact update.
Substeps are 1/60 s, capped at four per dispatch and by a measured 4 ms catch-up budget (one update
always runs, even when it exceeds 4 ms). Excess whole steps are discarded/counted; fractional time
is retained for interpolation. Completely sleeping worlds skip physics updates. Source mirrors are not
left behind by discarded time: each covers that share of its sampled motion as a pose correction, so it
ends every dispatch on the latest snapshot ([RESEARCH.md](../../docs/RESEARCH.md#r8-ci-glass-mirrors-behind-dropped-catch-up-steps-2026-11-01-claude)).

Import accepts VBSP 19, 20 and 21 (including the L4D2 reordered directory). The client reads the
1,036-byte header, checks all 64 file ranges against the original size and collects the collision
lumps. For the game lump it reads the directory and the `sprp` payloads at their original absolute
file offsets. The compact image has its own offsets, a standard-order directory and a separate
1,036-byte header allowance. Pakfile, lighting and detail-prop payloads stay on disk. A compressed
game directory is inflated on the calling thread to find the prop ranges. The worker decodes the
geometry and compressed prop payloads, and validates and cooks the world. The offline import probe
uses the same collector and reports the BSP, read and compact-image byte counts.
[ADR 0277](../../docs/decisions/0277-read-only-bsp-collision-for-glass.md)

The reader traverses model 0's
node/leaf tree, imports only its referenced brushes, and clips their plane halfspaces to convex
hulls in double precision, deduplicated before float conversion. Individual unusable/refused brush
and prop convex shapes are skipped and counted; only an empty finished world falls back.
Contents use `MASK_SOLID_BRUSHONLY` (`0x400b`: solid/window/grate/moveable); player and
monster clips, water and entity brush models are excluded. Displacement powers 2-4 become two-sided
triangle meshes: columns run toward corner 3, rows toward corner 1. REMOVE-tagged triangles
(bit 5) are omitted; SURFACE bit 0 is not required (gm_construct sets it on no triangles).
A displacement whose mapper switched off both "Physics" and "Hull" collision is left out
([ADR 0743](../../docs/decisions/0743-what-the-game-lets-through-holds-no-broken-glass.md)).
`sprp` versions 4-11 return solid model
instances, including v11 uniform scale; Lua supplies each unique model's collision convexes.
Models with no client collision are skipped. The static import contains no moving props, players
or other gameplay bodies. Unknown/malformed collision data leaves an empty
unready world; the manager logs once and chooses fallback.

R7-C extends the world with read-only Source snapshots under [ADR 0084](../../docs/decisions/0084-glass-one-way-interaction.md).
Source bodies enter as at most 96 kinematic mirrors, on their own collision layer; they touch
pieces only. Their transform is controlled exclusively by snapshots, from a millimetre or half a degree on: a body at rest
trembles by less, and every follow-up would wake the glass it lies on. Source never receives any
response, and mirror IDs cannot alias piece IDs. Active mirror bodies are excluded from piece pose
queues/statistics. With interaction off the contact listener is detached. With it on, the listener
ignores piece-piece damage, rejects minimum-size pieces early and records only hard contacts in a
64-entry, per-piece-coalescing atomic queue; workers never allocate or call Lua in contact callbacks.

`require("nlglass")` exposes global `nlglass` (also returned from module open). Functions return
`nil, reason` for refused input/failure, without `ThrowError`, metamethods or engine calls from workers:

| Function | Arguments/result |
|---|---|
| `Init` | `(budget, gravity)` -> true; replaces any prior world |
| `LoadMap` | `(bspBytes)` -> array of `{model, position={x,y,z}, angles={pitch,yaw,roll}, solid, scale}` |
| `BeginLoadMap`, `PollLoadMap` | `(bspBytes)` -> true after owned byte copy / `()` -> false while pending, then prop array; parse and cooking run on a worker |
| `BeginLoadMapFile` | `(fileSize, readAt)` -> true when the worker owns the collision data. The client callback `readAt(offset, length)` returns exactly that many bytes, at most 1 MiB per call. Poll with `PollLoadMap`. Both older byte-string entry points retain their 256 MiB input limit. |
| `AddModel` | `(name, convexes)` -> boolean; true if any convex survived cooking |
| `AddProp` | `(name, position, angles, scale)` -> boolean; missing/refused model instance is skipped |
| `FinishWorld` | `()` -> true; optimize the static broadphase, enable spawning |
| `BeginFinishWorld`, `PollFinishWorld` | `()` -> true / false while pending, then true; background broadphase optimization |
| `Spawn` | `(hullPoints, position, angles, velocity, spin)` -> unique nonzero id |
| `Remove` | `(id)` -> boolean; stale ids return false, never alias a new body |
| `Impulse` | `(origin, radius, speed)` -> true; radial speed falloff, independent of mass |
| `SetCollide`, `SetGravity` | `(boolean)` / `(Source units/s²)` -> true; wake pieces when changed |
| `SetOptics` | `(rows)` -> true, or nil, the reason, and whether it may work later. All looks at once, 256 at most, in the place of those before; each row `{slot 0-95 or a texture hash as text, flags, index, dispersion, r, g, b, distance, roughness, wall}` as in `rtx_optics_api.h`. Before `Init`, too |
| `SetInteraction` | `(boolean)` -> true; enables contact damage/mirrors, or removes both and clears damage |
| `SyncBodies` | `(rows, sampleDt, optionalGone)` -> number moving/new; each row `{key, position, angles, halfExtents, mass, optionalConvexes, velocity, optionalKind, optionalThing, optionalLooks}`; 96 rows, 2 new shapes/snapshot, 16 convexes/512 points per shape, flat ones left out. `thing`: a number that stays with it, given where loose glass may come to rest on it; `gone`: at most 256 such numbers of things that are no longer there, from which it falls |
| `AddLooks` | `(number, corners)` -> boolean; what one sees of a model: nine numbers a triangle, in the model's own frame, at most 6,000 triangles and 256 models. A row of `SyncBodies` whose tenth field names it bears loose glass on these surfaces and not on its convexes, which then only push while it moves |
| `ReadRegions` | `(optionalFocus)` -> at most 32 `{minimum, maximum}` arrays around live glass, prioritizing cells closest to the viewer; no regions when empty |
| `Ray` | `(from, to, energy, kickSpeed)` -> nearest piece id or 0; endpoints must already be Source-clipped |
| `ReadDamage` | `()` -> false when empty, else up to 64 `{pieceId, energy, causeBits}`; drains safely between steps |
| `CanSplit`, `Split` | `(pieceId, minimumSize)` -> boolean / false or 2-6 `{id, poly, thickness, position, angles, velocity, spin}` fragments replacing the parent |
| `Step` | `(dtSeconds)` -> true; synchronous core/test compatibility; invalid inputs return nil/reason |
| `BeginStep`, `PollStep` | `(dtSeconds)` -> true / `()` -> false while pending, then true; manager uses these to keep physics off the client thread |
| `ReadPoses` | `(posesById, changedIds)` -> count; writes existing rows `{x,y,z,pitch,yaw,roll,sleeping}` and changed ids `[1..count]` |
| `IsSleeping` | `(id)` -> boolean; stale ids return nil/reason |
| `Stats` | `(existingTable)` -> true; fills live/awake/statics/models/workers/substeps/step_ms/dropped_seconds/ready |
| `GrainOpen` | `()` -> true, or false and why not: finds the path tracer's interface and makes the grains' material. The pictures are the glass part's, found from the module's own place |
| `GrainAdd` | `(flat, count)` -> true; eleven numbers a grain: place, velocity, size, 0 die or 1 splinter, look 1-4, how much longer than wide, seconds until it is gone (0: it falls to the floor). At most 2,048 |
| `GrainView` | `(eye, life, most, give)` -> true; from where they are looked at, how long and how many lie, how readily they give way (0-4) |
| `Shed` | `(pieceId, count, apart)` -> true; splinters from a piece's edges, with its motion |
| `Sheet` | `(outline, origin, angles, blow, more)` -> boolean; a pane of tempered glass comes down with the next steps. `outline`: x, y of each corner (convex, 3-64). `blow`, in the pane's axes: x, y, push (three), speed, 1 for a bullet, then x, y, radius of up to 16 parts that came through. `more`: thickness, drawn half thickness, tint (0 clear, green, bronze, grey, blue), dice, seed, and 1 to 2, how much larger a die is than usual (may be left out). Its plates are no pieces: no pose, no id |
| `SourceView` | `(boolean)` -> true; Source begins to draw the world, and is told all of the loose glass anew, or ends |
| `SourceChanges` | `()` -> a number that counts up with whatever one could see of it; while it stands still there is nothing to ask |
| `SourcePlan` | `(eye, ahead, seconds, moving)` -> after how many seconds there is something to tell (0 now, less than 0 not before `SourceChanges` has gone on). `ahead` is a unit vector, `seconds` any clock, `moving` how many quads of what moves are wanted, 0 for none |
| `SourceMesh` | `(quads)` -> nothing, or the next mesh or part of one, the most urgent first: `kind, key, whole, last, x, y, z, reach, unit, data` |
| `SourcePlaces` | `()` -> two strings, of plates and of things: where those are now that have moved |
| `ReadGrains` | `()` -> whether another step is wanted, and false or rows `{kind, place, count, mass, key}` (1 a foot kicked some, 2 something ploughs through them, 3 a bullet or a blast), how many lie, and how many of those on things |
| `Clear`, `Shutdown` | `()` -> true; remove pieces / release the whole world and worker pool (a running import is cancelled first) |

Vectors/angles accept typed GMod values or raw three-number arrays. Hulls require 4-256 finite
noncoplanar points; glass points must lie within 1024 units of their local origin. Coordinates
cap at +/-131072, angles/spin at +/-36000, velocity components at +/-100000, gravity at 0-10000.
`ReadPoses` does not construct tables or Vector/Angle userdata: the manager allocates one row on
spawn and mutates its own drawing objects. It writes active pieces and one final pose when a piece
sleeps; consume only the returned number of changed ids. Reused native buffers are reserved up front.

`Spawn` also accepts an optional sixth minimum-size argument (4–64, default 4). It only affects
follow-up fracture eligibility. `Split` preserves area/thickness, recentres child hulls and inherits
linear plus angular point velocity. Two private staging slots allow rollback of refused replacements;
completed operations never exceed capacity. A full native world refuses splitting until the manager
has evicted its oldest piece. Cause bits are bullet=1, blast=2, Source body=4, fall=8.
`scene_pose` is a read-only C++ test accessor, never exposed to the game Lua API; so is
`set_catch_up_budget` (0-1000 ms, default 4), which tests pin at 0 or 1000 instead of racing the clock.

New statistics: `interaction`, `scene_bodies`, `scene_moves`, `scene_cooks`, `damage_dropped`,
`ray_hits`, `splits`. Scene masses are clamped to .01–50,000 kg, half extents to .05–1024 units;
snapshots reject duplicate/zero keys, malformed convexes and nonfinite input before mutation.

The R7-C fast-body fix sweeps each mirror's **actual sampled translation**, before the worker is
dispatched. Jolt's CCD deliberately excludes kinematics (`PhysicsSystem.cpp`'s `body.IsDynamic()`
gate); discovery alone can still leave a thin floor piece pinned or tunneled through. Native shape
casts against the glass layers transfer only closing normal velocity to pieces and queue the same
body damage energy as contacts. No predicted pose is used and the mirror still reaches its exact
Source target. Rotation-only changes, motion below 160 units/s and >128-unit teleport corrections
are not swept. Off performs no sweep. Piece-piece collision off still permits mirror interaction.

Per snapshot: at most **16 casts, eight unique hits/cast, 64 body visits and 64 hit callbacks/cast,
and 64 distinct kicked pieces total**; fixed collector/budget buffers introduce no heap buffer. Closing speed
must reach 160 units/s; velocity transfer caps at 2000 units/s. Damage uses the existing minimum-size,
mass and energy gates. Saturation drops cosmetic contacts and increments `scene_sweep_limited`.
`scene_sweeps` and `scene_sweep_hits` count cumulative casts/transfers. These are count limits;
Jolt's bounded shape queries cannot be preempted. No falling solver, sleep, renderer or batching
setting changes. The only added work runs in Source snapshot sync when a mirror translates fast.

After `tools/build.ps1 -Config Release`, the Python glass interaction test feeds real Lua rows to
`out/build/win64-release/glass/native/nl_glass_scene_replay.exe [--off]` through stdin. Input is up
to 120 `frame dt count` records, each followed by `count` numeric rows:
`key x y z pitch yaw roll halfX halfY halfZ mass velX velY velZ` (boxes, <=96 rows).
Exit 0 requires a settled nine-piece fixture, unchanged mirror targets, and movement plus body
damage when enabled; `--off` requires zero movement/damage. No files, installed assets or game are
used. Native tests separately cover 650/3600-unit/s boxes at 60/30 Hz with every catch-up step run or
dropped, both glass layers, caps, minimum-size movement, teleports and disabling. Offline timings are
in the R7-C report.

Import statistics include `brushes` (considered solid world brushes), `skipped_brushes` (clipping),
`refused_brushes`, `refused_convexes`, `refused_meshes` (Jolt cooking) and `skipped_props`.
Runtime statistics add `busy`, `pose_visits`, `contact_overflows`, `manifold_overflows`,
`pair_overflows`, `constraint_overflows`, `temp_reserved_bytes`, `temp_peak_bytes`.
Active body IDs are copied only across an update; the old/new sets capture final sleeps and pile
wakes. Body reads/mutations use Jolt's NoLock interfaces only while the coordinator has exclusive
world access. A dense pose queue visits active/changed bodies instead of all 8192 slots.

The read-only import probe prints synchronous counts/times and asynchronous enqueue (including
byte copy), poll and total preparation times. It omits static-prop model collision (requires client
engine extraction); no installed assets are included in tests or written by the probe.

G1-B second-pass rendering stays in the owned `debris*.lua` helpers; the native ABI/Jolt settings
are unchanged. The manager groups individual material binds, caches matrices, culls current-view
spheres and consolidates settled material areas with bounded pooled uploads. `NLGlassDebris.Stats()`
adds `think_ms`/`draw_ms` (120-frame means), last/peak hook times, completed/current/average draw
calls, culled pieces and rebuild/upload timings/peaks. Draw timing sums passes per engine frame.
These are client CPU hook costs; `Spawn`/fracture outside Think and GPU time are excluded. See
[the manager fields](../addon/lua/nlglass/debris.lua.md) for sampling/reset details. Existing
sleep tuning remains 0.35 s with a 0.06 m/s point-velocity threshold; rendering optimization does
not force bodies asleep in flight. Game targets remain with Claude.

R8-G: SetCollisionFlags(mask) accepts 0?15 (objects=1, ragdolls=2, living players=4, living NPCs/NextBots=8), default 3. Changes clear mirrors at an idle boundary. SyncBodies row 8 tags one category; omitted tags remain objects for older Lua. Stats adds collision_flags. Native validates tags/masks before mutation and excludes disabled categories; Lua also filters before extraction. The manager always enables map/piece collision.

R8-G Melee(from,to,energy,kickSpeed,radius) casts a 1-16-unit sphere over at most 256 Source units. A fixed collector visits at most 64 bodies/64 hit callbacks and transfers velocity/damage to at most eight distinct pieces. Minimum-size pieces still move; large pieces queue cause bit 16. No Source query/response occurs here: Lua supplies Source-clipped endpoints. Stats adds cumulative melee_hits and melee_limited. Tests include a sleeping pile older than 120 seconds, both movement/fracture paths, bounds, disabling and the actual raw-table binding.

R8-G SpawnGroup(hulls,position,angles,velocity,spin) creates one dynamic rigid body from 2-8 exact original sub-hulls (512 points total, existing per-hull/local bounds). It never fills a geometric gap; the renderer combines the same original triangles. Groups count as one native body but Lua charges their original fragment count to the user's budget. They respond by moving; CanSplit returns false and Split refuses compound shapes before the convex-only path. Fine pieces retain their existing binary fracture. No Jolt sleep/solver/CCD setting changed. Tests cover gap rays, movement, safe split refusal, malformed/budget boundaries and a paired 2000-quad/250-group benchmark.

Final boundary coverage also checks the group total-point limit and SpawnGroup refusal while a worker owns the world.


R9-G ([ADR 0087](../../docs/decisions/0087-glass-shards-and-environment.md)) supersedes the older
four-unit floor/binary-split paragraphs above. Spawn/CanSplit/Split accept minimum size 1-64;
Split optionally accepts a third maximum-child argument (2-6, default 6). The manager uses one
unit regardless of initial pane spacing, six staging slots, inherited expiry and oldest-first
fragment budgets. Actual local contact/ray hit points drive seeded oblique cuts. Tiny fragments
under four square units retain map/mirror contacts but omit mutual glass constraints.

`SetSounds(bool)` controls native event production independently of SetInteraction. `ReadSounds()`
returns false when empty, otherwise drains at most 128 rows `{id, {x,y,z}, speed, mass, kind}` (impact=1, split=2, water=3) between workers.
Callbacks use fixed storage and atomic per-piece cooldowns. The listener stays installed when
interaction is off for local contact audio. `ReadMotion(ids)` is an explicit read-only QA query,
at most 256 ids, returning `{id, position, velocity, spin}` rows; ordinary rendering never uses it.
All new functions refuse while busy, and cleanup discards pending sound events.

Water/slime world brushes are imported separately as convex halfspaces (4096 volumes maximum),
indexed by a bounded BVH and excluded from solid collision. Active bodies use Jolt buoyancy at
0.4 density ratio, linear drag 1.4 and angular drag 0.08, including compounds. Sleeping bottom piles
stay asleep. New stats: sound_events/sound_dropped, water_volumes/water_tests/water_applied/
water_entries/water_ms and overlap_suppressed. Mirror spawn/pose-correction overlaps are suppressed
until separation; corrections also test next-step swept piece bounds. Swept overlap transfer uses
the sampled travel direction and avoids a second opposite penetration solve. There is no Source
response or global velocity clamp. `tests/test_r9.cpp` exercises these paths with generated fixtures.

The read-only import probe accepts `<map.bsp> --water` to print parsed water bounds/surface planes
without initializing physics, so QA can place a fixture in real water rather than guess a pool height.

Grains and sheets (2026-12-24). `SetCollisionFlags` accepts 0-31: 16 asks for feet, soles that Lua sends as bodies of that category; they push grains and
shards and crack a shard they come down on at 50 units/s or more, by weight. At most 3,072 grains move and 24,576 lie; 48 sheets of up to 300 plates, fewer
each when many come down at once. What lies is a still mesh for each square of 16 units (thinly strewn squares share one), four while something stirs there, and costs nothing but a step every three seconds, which is told how much time passed and by which it grows old; what
moves is one mesh a frame that knows where each corner was in the frame before. Everything but `GrainOpen` and the setters runs on the step's thread:
a foot through 11,000 dice took 0.17 ms to work out and 0.5 ms to draw, 1.2 MB of corners a frame; a sheet of 232 plates 3.5 ms in its first step, then well
below one (offline, 2026-12-24, busy machine). New statistics: `grains_awake`, `grains_lying`, `plates`, `grain_ms`, `grain_draw_ms`, `grain_squares`,
`grain_refused`.

## Source display

While Source draws the world ([ADR 0632](../../docs/decisions/0632-source-simulation-draws.md), [ADR 0645](../../docs/decisions/0645-source-is-told-of-loose-glass-mesh-by-mesh.md)) the client asks for loose glass and sheets here, between two steps, and makes meshes of
them. Nothing of it runs while the path tracer draws, and its own lists are the same with and without a view (`source_view.cpp`).

- **What lies is told once.** A square of floor with more than sixty grains is a mesh, thinly strewn squares share one between sixteen, and what lies on a thing is one in that
  thing's own frame. They are bound to the floor and not to the eye. New grains are one layer more, at most six; where one goes the square is told again, at most eight times
  a second. What is buried is left out. At rest there is nothing to ask.
- **What moves is told with each picture**, the nearest and those before the eye first, and of what is equally far those that the picture before had: when more fly than there is room for, new
  ones do not push out one that somebody sees fall. A die that has come to rest stays among them until all of the mesh of its square is there, also while that goes over in parts.
- **That nothing moves any more** is told until it is taken over: most plans above sixty pictures a second are for a picture that does not ask for what moves.
- **A die has three of its six sides**: the uppermost and one of each other pair. While more than 1,200 wait it has the one towards the eye, and the other two after a second of peace. So
  whoever comes from the path tracer sees 22,000 dice within 0.4 s, and all their sides after 1.5.
- **A sheet that hangs is a few meshes** in its own frame, bundles of up to twelve plates that let go at about the same time. Before the first of a bundle goes each of its
  plates gets a mesh of its own, out of sight; when all have one the bundle goes and they are placed, anew with each step. Broken edges are told of near ones (420 units). What moves has less
  room (at least a quarter of a thousand quads) when three panes or more want theirs at once, and has it back little by little.
- **The next plan is worked out at the end of a step**, on its thread, from where one looked last.
- What lies on a lift that goes up is placed as far ahead as the path tracer's mesh is, and where it is as soon as the lift has stood for 0.06 seconds: a thing that stands has no more steps.

`kind` is 1 for what moves, 2 a square of floor, 3 what lies on a thing, 4 a plate's web (or a bundle's), 5 a plate's edge. `whole`: it takes the place of all that its key
had; else it is a layer more. `last`: no more parts of it follow, and none of another square or thing comes between. Empty `data`: the key has nothing any more; a plate takes its edge
with it. What moves replaces all that moved. All numbers have their lowest byte first:

- 28 bytes a quad of grains and edges: x, y, z of four corners (words, `origin + unit * (n - 32768)`), the normal (bytes, `(n - 128) / 127`), and which part of the picture it shows:
  0-7 a side of a die, 8-11 a splinter, 12-23 an edge.
- 32 bytes a quad of a web: x, y in the plate's plane (words, as above, without an origin) and u, v (words, `(n - 32768) / 2048`) of four corners.
- 34 bytes a place: the key and x, y, z (four bytes each, `(n - 2147483648) / 64`), and three rows of its turn (words, `(n - 32768) / 32767`). A plate without a place is not to be drawn yet.

`tests/test_source_view.cpp` and `tools/tests/glass_debris_harness.lua` (mode `source`) read the same bytes; `tests/test_binding.cpp` holds the order of the values.
