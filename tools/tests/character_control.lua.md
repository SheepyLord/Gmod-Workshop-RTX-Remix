# character_control.lua

The NPC fixture records the owner at entry to Spawn. It verifies the player
remains the creator, all carrier bodies can collide and the NPC's existing
physics collision setting survives handback. A wrong physics body count
and a rejected native agent exercise cleanup. A fatal hit leaves an
independent corpse. The fixture checks the call order responsible for
[the live solver result](../../docs/decisions/0777-set-the-npc-owner-before-spawning-its-body.md).
Additional hooks clear the engine owner, mirror the prop protection owner
or remove the carrier. The fixture checks the distinct creator and CPPI
records, the NPC link on success and cleanup after removal, provider
exceptions, refusal, generation changes and shutdown during setup.
A spawn callback can also start a dance, parent the original, kill it or
disable NPC control. Each case checks that the server asks the public
permission hook once, discards the carrier and leaves the original mobile.
If the permission callback itself withdraws the actor, changes its generation,
starts a dance, stops Active or returns a veto, no carrier can be spawned.

The deferred-removal cases keep both entities valid until the simulated
deletion queue drains. They request removal of the NPC or carrier during
creation, ownership assignment, Spawn, Activate, creator transfer, protection,
appearance transfer, drive setup and publication. The fixture checks the
remaining callbacks are skipped, the original NPC is never hidden or frozen,
the carrier is removed exactly once and no native slot leaks. It also exercises
the initial permission callback and a sleeping takeover without an agent.

Requests through the NPC and its existing carrier exercise holds and recovery
on a live pair, during publication and after either endpoint has been queued
for deletion. The fixture also queues removal during the takeover notification,
a weapon drop and the physical load check. It verifies that a rejected request
on an already queued pair leaves the current phase and native agent alone
until the removal hook runs.

Removal can also strike after the pair is linked: as the weapon changes hands,
while the shapes are created, with the taken marker and as the weapon drops in a
resting takeover. Each runs at once and as a queued deletion, for both halves. No
error, no `MMDHLActiveTaken`, no agent or shape is left, and a surviving NPC has its
own solidity, movement, weapon and copy handler. Prints `PASS removal during takeover`.

The simulated fatal damage callback tries to invoke `Wake` both as a
server caller and for a player. Neither can settle the same hit twice or
take a controller slot. An ordinary takeover after revival still succeeds.

The foot cases check the first physics step after takeover with a regular
coordinate, an out-of-range value, infinity and a non-number. Every trace
must start and end at a point the engine can represent.

[The Python test](test_character_control.py.md) passes `fixture`, the add-on's Lua module directory
and [the active harness](hotloader_active_harness.lua.md) as arguments. The harness supplies
a simulated server. Generated box hulls exercise both arms, one custom pair, a locked shoulder,
a missing limit, an unreachable placement and disabled drive or collisions.

Cases cover incomplete geometry, malformed ranges, a reachable narrow shoulder interval,
drive and leg ownership changes, a sleeper returning to a different fit, an active grip
across setting changes and release of all completed fits.

Additional cases exercise Wake through first observation, rejected NPC takeover, conversion
to the bridge's numeric format and collision against thighs in both leg solvers. The NPC
fixture checks that a tight shoulder stops short of an impossible clearance goal.

Prisms with four, six and eight corners check the number of face planes and
perimeter edges, outward normals, a collinear first triple, clearance and
invalid indices past the third corner.

The text after the line `do return end` belongs to the [Life harness](hotloader_life_harness.lua.md).
The Python test puts it there behind the [landing](character_impact.lua.md) and
[state](character_state_life.lua.md) fixtures. `verdict_hooks` asks for a copy, Wake and
lifeless from `MMDHLLifeStage` and `MMDHLLifeBlow` during fatal and harmless hits. A lighter hit
that such a listener adds and has worked out at once does not hide the fatal one.
`verdict_grip` drops a body in the middle of a settlement, with a change of controller and
with a newer grip. `verdict_pickup` picks up and drops in the tick of a fatal or head shot.
`verdict_reports` refuses a landing up to three times before a weaker limb, and raises a
silently settled one during recoil, also with another limb and a report after it. `verdict_chance` compares a head-faint chance of 0 and
100 percent and a player.

The checks also verify the fitted skeleton, rotations through a change of world yaw and the
unchanged bind pose. No files, game settings or actual physics objects are changed.
Success prints `PASS generated stance` and exits 0. A failed assertion stops LuaJIT with an error.
