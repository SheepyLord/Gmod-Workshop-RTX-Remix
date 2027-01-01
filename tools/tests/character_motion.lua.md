# character_motion.lua

The [motion test](test_character_motion.py.md) runs these scenes under LuaJIT. The arguments are
`fixture`, the add-on's `lua/mmdhl` directory and [the active fixture](hotloader_active_harness.lua.md).
It constructs its own actors, contacts, platform and input commands in the test process. No game files or
recordings are required.

The cases exercise support velocity and friction at three physics tick intervals, loss of one or both feet,
two refreshes of the terrain, blocked steps, a moving wall, weapon and tool ownership, chest, forearm and
calf pivots, live leg contact changes, partial support, rotation, release and buoyancy restoration.
They also check clearance from three poses in either drive mode, interruption by a new obstacle,
pre-existing freezes, the velocity on a staged handoff and replacement of a client interpolation record.
A lift that rises or sinks an inch between two checks stops a driven clip after two inches, and one that
keeps moving stops each attempt. She gets up once it has stopped. A wavering floor trace stops none, and
a placed clip goes along with its floor.
Removing the last contact during a crawl or a push away from a wall must leave every velocity unchanged.
The moving-platform fixture also covers coherent 15 ms inputs, 20 ms observations with uneven physics
substeps, a path that reports no velocity, point rotation, stopping, losing a foot, a missed tick,
replacement of the receiver's physics object and a teleport. A retired
physics object raises on comparison, including during a same-entity swap.
The moving-floor cases distinguish an actual pivot from an absent speed,
one tick at rest from the end of a trip, and a contact that outlived its
platform from a fresh trace of the world. A ride at 16 or 40 inches per
second goes on after one missed sample and after a later one, for a body
with all, half or none of the speed or a pace of its own on the deck.
Someone who steps onto a stopped lift that still reports 40 stands from
the second sample on. A floor that disappears right after the ground was
sampled is sampled again in the next whole server tick.

The seating cases compare the optional observation at 15 and 20 ms.
They distinguish a nearby floor from an actual sole contact and require
fresh calibration on a different receiver or after a grip, throw, swim,
leg policy change or lost observation. Movement cases include a silent
vertical shadow, a frozen prop moved by hand, rotation, a moving plate
during a step and a lower stair on the same world. They distinguish
the first ray's contact offset from changes in the measured floor.
The recovery-step fixture lifts a lingering contact point above a static
plate. It checks that calibration survives until both sole rays agree,
and that the same discrepancy still prevents first calibration or a
step across levels on the world. A lower ray on the same prop must
invalidate the earlier level.
A stock pickup and drop between two samples must also reset the stance.
An unavailable snapshot or a retired owner retains the earlier behavior. See [ADR 0783](../../docs/decisions/0783-require-sole-contact-before-adding-height.md).

The script prints `PASS character motion` and exits zero on success. An assertion stops the script and
returns a nonzero code. The fixture replaces the game and native module with test doubles. The hosted
Rust trials exercise the real solver separately.
