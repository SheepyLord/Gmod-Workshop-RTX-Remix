# debris_scene.lua

MIT client helper included by `debris.lua`. `Capture(api, dt)` reads nearby Source entities and sends
one snapshot to `SyncBodies`; returns the count of new/moving mirrors or nil/reason. `Reset` releases
cached Source references. Nothing writes to Source, sends network messages or touches files.

At 10 Hz, read at most 32 native live-piece regions closest to the current eye. Query each with a
192-unit extra margin using `ents.FindInBox`, then filter by the union of current bounds and bounds
translated by velocity times 0.25 seconds, clamped to 192 units of displacement. This is discovery
only: snapshots always contain actual Source poses, without forward extrapolation or early kicks.
Inspect at most 512 returned entries total (including duplicates and up to 128 players); retain at
most 128 deduplicated candidates. Bodies moving at least 160 units/s take priority, then players,
then other bodies. The wider query lets an approaching prop enter before crossing a small pile;
ranking before truncation prevents slow bodies from taking every slot. No whole-map scan.

Each Source vector is read once (every component read is an engine call, 35 ns in game against
0.5 ns for a Lua number) and the region tests run on plain numbers: 512 bodies against 32 regions
took 3.13 ms with vectors and 0.30 ms with numbers (PoC probe, 2026-11-01). Duplicates from
overlapping region queries are dropped before any engine call.

R14 (the user's item 41): a player in noclip or spectating (`MOVETYPE_NOCLIP`, `MOVETYPE_OBSERVER`)
counts as neither living nor solid, so broken glass neither meets nor moves for a player flying through it.
The user's report of 2026-11-14 (noclipping players still moved the pieces): what such a player carries
goes through with it. Its weapons had counted as props of their own once their owner stopped counting as
living, and pushed the pieces under it (the default mask keeps objects). A player's weapon is never an
object now, whatever the player's state, and an entity parented to a flying or spectating player is not a
body; one parented to a walking player still follows the objects bit, as before.
**What stands still is not asked again** (2026-12-24). Dice lie for minutes, and whoever walks among them needs a snapshot in every frame: beside a furnished room that cost 1.9 ms a frame, nearly
all of it for things that did not move. What never changes of an entity is kept (`described`); a thing with one body that rests is given again with the box it had, for which it is
only asked where it is and how it stands, and looked at properly twice a second; of a dead body that lies still one bone answers for all; one in motion is seen in the same frame. `S.quiet` and
`S.again`: nothing moved, nothing was new; while only dice lie there the manager then asks nobody until the next look round. Dice more than `S.FAR` units away need nobody to push them. Lights, sprites and other things nobody can run into are left
out. `S.shards` false: only dice lie there, which boxes push, and no shape is asked of the engine but those they may lie on; else each model's shape is asked for once.

**What the game lets through is not there** ([ADR 0743](../../../../docs/decisions/0743-what-the-game-lets-through-holds-no-broken-glass.md), issue 90). A thing without a physics object here is left out
when the game says it is not solid, and when it is called solid by its model's shape (`SOLID_VPHYSICS`) while the model has no `.phy`, such as a map's grass; that is asked once a model. Scripts' own
entities and models whose files are not seen are not judged. What was told before and becomes air goes into the third argument of `SyncBodies`, and from that picture on it is no candidate until the next
look round, so that no glass comes to rest on it again.

**What loose glass may lie on** (ADR 0579). `S.Bears(e)` gives a thing a number of its own for as long as it is there (row 9 of `SyncBodies`), once it is known where its top is: a physics object
that fills nine tenths of its box bears as that box, any other by its own shape; what the server moves has no physics object here, so its model's shape is asked of a copy that is gone at once
(`world.lua`'s `W.Collision`, the sixteen largest parts, kept by model); a brush of the map, or a model without a shape, is looked at from above: twenty-five traces against itself, once, and where at
least thirteen of them agree on a height the box ends there, without its rails. One shape a snapshot is asked for, and never for more than a twentieth of the time. Ragdolls, weapons and whoever lives
only push. **What one sees of it** is another matter than its shape: a crate's lid is recessed, a car's hull stands over the curve of its roof and closes its windows, and dice on it would hang in the
air. So the triangles of its model (`util.GetModelMeshes`, a snapshot after its shape, once a model, as plain numbers) go to the module (`AddLooks`), and the thing is told with their number (row 10).
Models whose vertex file is larger than `S.LOOKS` bytes (some three thousand corners) and scaled things keep to their shape. `S.things` holds those that were told: one that is no longer valid, or nothing to run into any more, goes into the third argument of `SyncBodies`, and what lay on it falls.
A thing is told where it is drawn, and one that moves without a speed (a script's) is seen to move by its place.

Every idle worker boundary refreshes at most 96 nearby bodies. Living players/NPCs/
NextBots use collision hulls, dead players are excluded, ragdolls use up to 24 physics bones (or bone
hitboxes without client physics), props use physics convexes or an oriented box. Invalid/oversized
convexes retain a coarse physics AABB, placed with the physics object's pose: `PhysObj:GetAABB` is in
the object's own frame (a client prop at 831,400,-100 reported -14,-14,0 .. 14,14,45). Server props have
no client physics object and use their oriented box until dice may lie on them. New shapes cap at two/snapshot, sixteen convexes and 512 points;
after the first, extraction stops once capture has spent 0.5 ms. Engine calls cannot be preempted.
Cold physics bodies at least 160 units/s use their AABB immediately, bypassing mesh extraction for
as long as they are fast. On slowing they can upgrade under the ordinary two-shape budget, keeping
their identity. Previously cooked fast bodies retain their convex. Per-bone proximity also uses the
bounded sweep. All original body/geometry caps and the 10 Hz cadence remain in force.

Physics-object validity is checked before equality; replacement gets a fresh identity and shape.
Missing/out-of-region bodies disappear from the next snapshot. Empty scenes keep a cheap fast path.
Statistics: `bodies`, `candidates`, `queries`, latest `cooks` and `capture_ms` (includes native sync).
`capture_peak_ms` retains the maximum until Reset. Living hulls extend eight units below the feet
in the mirror only: Source stays on the floor, and thin pieces get a lateral push instead of being
pinned by a flat hull bottom. Living mass follows `rtx_glass_player_mass` (default 85 kg).
No exit code; this is a runtime module. Engine errors propagate to the game console.

Fast-body statistics: `examined` (latest discovery prefix, <=512), `fast_candidates` (retained latest
discovery), `fast_bodies` (latest snapshot), `fast_boxes` (cumulative cold fast physics bodies) and
`peak_bodies` (maximum snapshot size). Reset clears them. Engine spatial-query/result construction
and individual extraction/native calls are indivisible; count caps are not a wall-clock guarantee.
Finite lookahead, missing client entities/velocities, saturated prefixes and >128-unit native pose
corrections can still miss cosmetic interactions. See the R7-C report and native sweep limits.

R8-G Capture(api, dt, flags) defaults to mask 3: objects=1, ragdolls=2, living players=4, living NPCs/NextBots=8. It filters before bounds/shape extraction and on every snapshot, includes kind in row 8, and refreshes discovery immediately when the mask changes. Zero removes mirrors without querying regions. Client ragdolls are classified separately from living actors.

Flag changes also invalidate the Lua shape cache: the native side removes mirrors, so retained categories must resend cold shapes under the existing two-shape limit instead of falsely assuming a convex still exists.

Living actors' equipped weapons and phys_bone_follower attachments are excluded as duplicate contacts, even when they expose physics. The selected owner hull supplies living contact. Dropped weapon pickups and unrelated physics objects still follow the objects bit; an attachment cannot bypass living-off defaults. A weapon owned by or parented to any player, living, dead, flying or spectating, is excluded the same way (2026-11-14; the harness's `scene_ghost_carries`).

While loose glass gives way (`rtx_glass_give`), whoever walks near it is sent as two soles too (category 16, keys of their own), living players and NPCs whose hulls are
switched off included. `Owner(key)` names the entity behind a key of the last snapshot.
