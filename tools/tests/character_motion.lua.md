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
Removing the last contact during a crawl or a push away from a wall must leave every velocity unchanged.

The script prints `PASS character motion` and exits zero on success. An assertion stops the script and
returns a nonzero code. The fixture replaces the game and native module with test doubles. The hosted
Rust trials exercise the real solver separately.
