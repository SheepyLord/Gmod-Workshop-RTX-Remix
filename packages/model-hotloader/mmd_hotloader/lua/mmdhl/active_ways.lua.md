# active_ways.lua

The staged handoff keeps its last two pose samples. `Drop` derives each centre's velocity
and shortest-arc local spin from those samples, bounded by the normal clip tracking rates.
A stale bracket is discarded after 80 ms. No extrapolation is performed.

Server part of the Dynamic Active Ragdoll ([active.lua](active.lua.md)), included by it as `mmdhl.active.Ways`: the ways out of a
body. What one sees of a character never jumps (ADR 0562): the NPC is not put back standing, from one tick to the next, where
its body lay or leant.

| Function | What it does |
|---|---|
| `Ways.Begin(state, why)` | Takes a living character's body over to the place and the pose its NPC will have, in a picture that moves and without the engine: in 0.35 to 1.7 s, 42 inches a second for the part with the furthest way. True when it is on its way; false when there is nothing to go from or to (then `handBack` is the last resort) |
| `Ways.Drop(state)` | One that is hit or killed on the way is the game's ragdoll again, where it is |
| `Ways.Finish()` | Everybody who is still on the way is there now: the map is cleaned up or ends |
| `Ways.Seen(place)` | Whether the place is in some player's surroundings |

Who goes which way:

| Why | From its feet | Lying, falling or thrown |
|---|---|---|
| Steady again | its picture is blended back (`goBack`), never in under 0.15 s | gets up first |
| A get-up blocked or failed | | lies on and tries again, each time a little later, at most three times as late |
| A fault of the engine, a refused call, an error in the tick | `Ways.Begin` | the game's own ragdoll; gets up 1.5, 3 and 4.5 s later; the fourth time `Ways.Begin` |
| The switch goes off | `Ways.Begin`; the engine is closed at once | the same |
| Its body was removed | the character goes with it, or, where nobody sees the place, stands there again | the same |
| A dance or another add-on asks for the NPC itself | at once, as asked | the same |
| The map is cleaned up or ends | at once | the same |

A tick of its own (`MMDHL.ActiveWays`) runs while somebody is on the way, also after the switch went off, and is gone with the
last one. The test `ways_out` in [hotloader_active_harness.lua](../../../../../tools/tests/hotloader_active_harness.lua.md) walks
through every one of these and measures how far the drawn hips and head go between two ticks: 1.3 units at most, 4 allowed.

Begin accepts the prechecked animation pose of a successful get-up. This keeps
the landing in place while a limb far from its target blends from its actual pose.

For a standing handoff, the difference between the fitted skeleton and the measured
positions is interpolated at both ends. This also accounts for a constrained arm that
the get-up clip could not bring to the ideal joint.
