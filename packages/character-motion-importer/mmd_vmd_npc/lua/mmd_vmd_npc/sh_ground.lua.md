# sh_ground.lua

This shared module measures a dancer's rest pose and samples foot, knee, hip and hand
support in time-sliced jobs. The server sends the initiating player the same offsets
it uses for the pose. Z offset override removes even intentional jumps and stage
heights. A separate cache entry prevents one mode or an unfinished job replacing the
other. The camera gets a single standing head height relative to the soles, the model
scale, body frame rate and floor gap. A missing measurement counts as the size of MMD's
standard model. This file is included by the add-on and has no command or exit code.

`Ground.CameraFit(ent, track, frame, auto, placeX, placeY)` tells the client's camera how
many times as large to take an imported path, what to add to it, and what to lift the view
by at the end ([ADR 0742](../../../../../docs/decisions/0742-an-imported-camera-is-taken-as-large-as-the-dancer.md)).
The size is the standing head height divided by `Ground.CameraHead` (56.15 units). The
server sends the dancer's way in a message of its own (`mmdvmd_ground_way`, at most 60,000
bytes): per frame its travel over the floor and that floor's height, and the frames that
start after a cut. It does so only for a dance with a camera and a dancer that is more
than 3 % larger or smaller, also when the feet are not kept on the ground. Until then, and
with an older server, `placeX` and `placeY`, the dancer's place now, stand in.

Ground lock uses the full correction on the first measured frame so a raised
stage cannot lift the dancer and camera during the ordinary easing period.
