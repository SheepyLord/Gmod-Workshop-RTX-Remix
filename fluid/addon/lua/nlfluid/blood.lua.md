# blood.lua

Liquid blood on the client. A hit that [Blood Overhaul RTX](../../../../packages/blood-overhaul-rtx/README.md) is about to draw as sprites goes to the
simulation in the client module instead ([`fluid/native`](../../../native/BLOOD.md)): threads that stretch and tear into drops, splashes, beads that run down
a wall, drips. This file is the simulation's eyes and hands in the game: it answers what it wants to know of the map, and leaves the marks.

Included by the add-on's autorun file after the companion's blood files; does nothing without them. Needs the global `RTXFluidNative` of the client module and a
renderer with `rtxwater_CreateMovingMesh`. Sets `BloodOverhaul.Liquid` (also the global `RTXFluidBlood`).

**Settings.** `rtx_fluid_blood` (1): 0 draws the sprites of before. Amount, colours, schemes, pattern mixture, stain size, the off switches and the budgets are
Blood Overhaul's own and mean the same as before.

**When it is not used**, the sprites come as before, for the same hit: the module or the renderer is not there (asked again after ten seconds), Vanilla
(Source) draws or is chosen, the setting is off, the hit is more than 1,500 units away or under water, or there is no room left.

**What it calls** ([`blood_impacts.lua`](../../../../companion/nativeloader/lua/nativeloader/blood_impacts.lua.md) does):

| Function | |
|---|---|
| `Ready(origin, distance)` | whether a hit there is drawn as a liquid |
| `Hit(origin, direction, gain, count, code, body)` | a hit; `count`: for how many of the sprites' drops it stands, seven of its own for each (most are small, or knots of threads). `body`: a ragdoll that was hit, which its blood's ways go through. False when nothing was made |
| `Stream(id, origin, direction, strength, seconds, code, beat)` | a hit that goes on, as an artery or a thing that bleeds for a while; told again under its id it goes on from its new place. Nothing in the package calls it yet: the amount of blood is as before |
| `End(id)`, `Clear()`, `Status()` | the end of a stream; all of it goes at once; one line for `nativeloader_blood_status` |

**A picture** (hook `Think`, only while something flies, runs or drips): the module works beside the game. First what the picture before left is taken back and
answered: what came down, up to 16 at a time, and what stands in the way of what flies, at most 40 traces together, the questions for at most 0.3 ms. Then the
next one begins with the time that passed; the module hands its surface to the renderer by itself. They go
past people and end at water, where a drop is gone; RTX Water makes a ring for the larger ones (`RTXWater.Touch`). When nothing moves the hook goes, and a timer wakes it when the first of what lies begins to dry (after 38 to 70 seconds).

**Marks** go through `BloodOverhaul.Stamp` with its budgets (48 a second, 384 until the decals are cleared). A drop of the part's 26 patterns made as small as
one drop's mark is a few faint dots, so of the mixture only those with a core are used, four round ones and two long ones. A drop that came in flat leaves a mark
that is longer by one over the sine of its angle and lies along its flight. On the map's models a decal cannot be turned
([facts](../../../../docs/RESEARCH.md)). A run leaves long marks along its way, one for nine units.

**Things that move.** On a prop or door that stands still blood lies as on the map. Ten times a second, while there is any, each such thing is looked at: when it
has moved, turned or gone, its blood falls off with its speed. On people and ragdolls it leaves the mark only.

Reads client settings and world traces; writes decals. No network, no file, no exit code. Tested by
[`test_fluid_blood.py`](../../../../tools/tests/test_fluid_blood.py.md).
