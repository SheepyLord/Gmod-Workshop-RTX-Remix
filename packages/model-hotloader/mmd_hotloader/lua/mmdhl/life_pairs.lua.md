# life_pairs.lua

Server helper loaded through [Life](life.lua.md). Calls come from the existing load sampler,
collision observations and the normal Life or active-controller turn. It has no independent
hooks, timers, network messages, saved state or file writes.

`Life.Pairs.Touch(a,b,point,physA,physB,now)` records up to three different contacting bone
pairs for these actors. A single measurement of the free arms ranks each incoming point by
support and reach. A later forearm contact can replace a less useful point without adding a slot.
`Life.Pairs.Tick(now)` checks their current registrations, binding
generations, posture, awareness, tool ownership, reach and obstruction outside the callback.
A single episode occupies both entries of `Life.Pairs.of`. The more capable reachable actor
may offer one free hand. The other remains under its own controller and gravity. Neither
body can be enrolled in a second encounter at the same time. Nearby social glances remain
in [life_server.lua](life_server.lua.md) and never allocate a hand.

`Life.Pairs.Target(ent,now)` returns the initiator's live request. A driven hand follows the
surface using [active_burden.lua](active_burden.lua.md). `Life.Pairs.Plain(p,now,ability)`
turns a plain arm slightly from the measured pose using its anatomical gradients. The same
routine handles free-arm adjustments under a prop. Only the existing joint solver applies
the resulting moments. A skipped opportunity cannot store work for later.

A failed first reach gets one more look at fresh contact after at least 90 ms, with a 420 ms
deadline from the first contact. No hand is reserved during that wait. An obstruction ends
the attempt. An accepted arm request lasts at most 0.85 seconds. Separation, obstruction, pickup, freezing,
a change of ownership or `Life.Pairs.Release(ent)` can end it earlier. Only its own hand and
look are released. Further contact extends a 2.5 second quiet interval. Contact while either
body is held or posed neither starts nor extends it. An actor without
physical support can still be noticed, but cannot initiate a brace.

[Decision 0754](../../../../../docs/decisions/0754-loads-and-brief-support.md)
and [joint and contact cases](../../../../../tools/tests/character_loads.lua.md).

The candidate list drops retired physics handles before comparing refreshed contact points.

Reading a current target also checks both contact handles, including between controller turns.
