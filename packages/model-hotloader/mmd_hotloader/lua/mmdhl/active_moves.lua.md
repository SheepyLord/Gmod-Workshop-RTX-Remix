# active_moves.lua

The arithmetic of a moved character's own muscles, for the Dynamic Active Ragdoll (on by default since ADR 0578). Free
of the game's API, so the harness runs it under plain LuaJIT; the server's alone, included by
[active.lua](active.lua.md) before [active_muscles.lua](active_muscles.lua.md), which uses it. Lengths are inches, angles
degrees, quaternions x, y, z, w; body i (0 to 17) is the ragdoll's PhysObj i.

| Function | What it gives |
|---|---|
| `V.PARENT`, `V.LIMBS` | the body each body hangs on; the four limbs (arms, then legs): their bones and the way their middle joint bends |
| `V.Joints(bind, rig)` | for each body, once a rig: its turn against its parent in the bind pose, its joint in the parent's frame, its range (the rig's own limits), the way its bone goes and how long it is; and the character's forward, left and up in the frames of its hips and its chest |
| `V.Turns(turn)` | a body's turn against its parent as the game's joint measures it: about x first, then y, then z. Not the order of Source's angles. Measured on seventeen joints in fifteen films: read so, they keep their ranges to within five degrees |
| `V.Within(parent turn, joint, turn)` | the turn kept within the joint's range, and how many degrees that took |
| `V.AtEase(joint, room)` | the same joint with room at both ends of its range, for a goal that is to be held; nil when the rig does not say its range |
| `V.Bent(...)` | an elbow or a knee bent by so many degrees |
| `V.Reach(...)` | where a hand or a foot is to be and which way its elbow or knee points, as the turn of the limb's first bone and the bend of its second |
| `V.ArmGoal(...)` | A shoulder target within 110 degrees of the arm hanging down. It measures elevation against the chest, then brings high targets back along a path within the carrier's joint limits. It keeps the bend of the elbow and leaves an ordinary target as it was. |
| `V.Swivel(...)` | how far to turn that wish about the line from the joint to the hand, so that the joint's range takes least: an elbow goes where it is easy, a knee has little of that. `low`: a height the elbow stays over (the floor's). `spine`: the hips' and the chest's places, whose line an elbow keeps `V.TRUNK` (6.5) inches clear of, since nothing in the game keeps an upper arm out of its own body |
| `V.Turn(...)` | what a muscle does in one step: the change of a bone's spin against its parent's toward a goal, no faster and no harder than it is given |
| `V.Smooth`, `V.Swell`, `V.Wander`, `V.Share` | curves: a soft start and end; a movement that comes fast and goes slowly; a slow wander that does not repeat; the share of the way gone at a rate |

`V.Joints` distinguishes a complete, finite, ordered range from its nominal fallback.
Only a known range can justify moving a shoulder to clear a generated standing pose.

A muscle's hardness is an acceleration (degrees a second, a second). An arm held out level needs about 3,000 against its
own weight, a forearm alone about 5,000: a tired limb, given less, sinks by itself.

Tests: `tools/tests/test_hotloader_active.py` (scenarios `muscles`, `own_pace_model`).
