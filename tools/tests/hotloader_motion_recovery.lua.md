# hotloader_motion_recovery.lua

The delivery case checks a displaced-air clip at 102% pitch. The mouth
uses the resulting playback duration while the take number stays intact.

These scenarios use the [Life harness](hotloader_life_harness.lua.md) with real movement, server,
settings and joint code. Run them with [the Python test](test_hotloader_motion_recovery.py.md).
Each scene starts with an empty game simulation. Inputs are the simulated events, saved modifiers,
control values, poses and the installed Lua sources. No game or on-disk settings are opened.

The scenes cover the passive threshold, mortality, living and lifeless spawns, restored saves,
headshots, reactions after settling, handling, direct contact and competition in a crowd. They
check quiet-sequence frequency, opt-outs, seeds, pressure, twitch strength, saturation at the
limits of a joint and which region moves first. The impulse check feeds the actual anatomy
solver a synthetic carrier at four masses. Its readings describe joint targets and impulses,
not measured motion in contact with the floor.

The harness reports PASS for the selected scenario, or a named assertion with a nonzero exit.

The dispatch cases check the signed high bit budget, all 256 ordinary hit seeds,
legacy voiced seeds, mouth duration, two contacts in one message, a same-turn
revival, a late first snapshot, manual locks and a local corpse after rest.

Twenty nearby observers receive repeated hits through the server's damage
callback. Check turns, cooldowns, line of sight, pose and awareness. A second
case fills one, four or six motors and changes the current aiming target.
Both scenarios use the existing stand-ins and write no extra files.

The `trim_focus` scenario changes the target between six active contacts
and a reduction of either budget to one. It checks all six positions and
verifies the aim query stops when there is no further contention.

`motion_return_glance` overlaps two legal gaze deadlines and checks both
the resulting networked target and the timing of acknowledgement. The same
fixture covers manual gaze and a removed companion. It retains the original
pair test and its bounds.
