# life_burden.lua

The server samples the weight carried by a ragdoll. Both controllers use `mmdhl.life.Burden(ent)`.
It returns nil or a cached record belonging to this ragdoll. Read it before the next call.
Ordinary queries share one sample for 90 ms of simulation time. A recovery check passes
true as the second argument. The first such check in a tick takes a fresh sample, even
if ordinary maintenance ran earlier in that tick. The module registers no timer, runs
no motors and writes no files. It is available when the Life switch is off.

| Field | Meaning |
|---|---|
| `by`, `kind`, `body`, `at` | Representative counterpart, its kind (`player`, `npc`, `thing`, `vehicle`), the contacted bone and world position. Comparable weights favour the previous representative. |
| `since`, `live` | Start of the continuous load episode and presence of an actual support. A gap shorter than 0.4 seconds can keep the clock while suspending effort. |
| `mass`, `weight` | Estimated total carried kilograms and the actor mass used for scaling. |
| `regions`, `limbs` | Carried kilograms by physics bone 0 to 17, and by left arm, right arm, left leg, right leg numbered 1 to 4. |
| `pinned`, `fixed` | Limb restrictions, and individual physics bones touching a fixed load. |
| `compression`, `blocked` | Normalized torso pressure and an immobilizing obstruction. |
| `player`, `frozen` | A player stands on the body or a supported prop, or there is a fixed obstruction. |
| `count`, `full` | Counterparts retained, including short gaps, and whether the contact limit was reached. |

A player's ground entity is authoritative. Other loads use friction snapshots. The hidden NPC is excluded, and its visible physics carrier can press and receive support. Contacts on
several bones share a single estimate for that counterpart. Each physics body of it adds its own mass
once, at however many points it touches. Normal forces projected on gravity
include indirect weight on the bottom object. Where no positive force is available, one additional
level of upper contacts supplies a bounded estimate, shared across supports. A sleeping or newly frozen contact
survives while its two anchors still coincide. The sampler rechecks motion on the cached
contact bodies, so a freeze or thaw can change the restriction without waking the island. It looks
for a weld at most once every 0.4 seconds per source, asleep or not. A supporting surface underneath is excluded.
Opposed fixed surfaces can pin a limb sideways.

The sampler inspects at most 18 bodies, 16 snapshot entries per body and 12 load sources.
It checks up to 32 local candidates for grounded NPCs or the fallback for bones whose own
snapshot is not read (asleep, frozen or an older carrier), which reads the awake counterpart's.
The snapshot of a sleeping bone is read only while no load is known, for one that came to rest
before the first look.
When all 12 slots are occupied, the sampler first reclaims absent contacts.
A source observed later in the same scan keeps its smoothing history. A sleeping or frozen
support with matching anchors keeps its slot. A direct player can take the lightest movable
support's place in the total while standing there. All anchors and fixed restrictions stay intact
even if every support is frozen.
A genuine overflow blocks recovery. Changing the main contact leaves the original effort clock
intact. See [decision 0782](../../../../../docs/decisions/0782-current-contacts-at-the-load-limit.md).

The hook `MMDHLBurden(ent, load)` reports onset, a change of representative or new torso pressure.
The second argument is nil on release. The Life listener uses `fresh` to suppress duplicate
physical reactions during a continuous press. `Life.Blocked(ent)` and `Life.JointLoad(ent, index)`
read cached restrictions and normalized local pressure without sampling again.
`Life.ForgetBurden(ent)` releases the cache and any [contact claim](life_pairs.lua.md) on handoff.

[Decision 0754](../../../../../docs/decisions/0754-loads-and-brief-support.md)
and [generated fixtures](../../../../../tools/tests/character_loads.lua.md).

A retired object in a lateral contact sample cannot oppose a live support.

If a prop disappears in the same tick as a sample, the fresh scan keeps valid sleeping supports and discards contact data from the earlier scan.
