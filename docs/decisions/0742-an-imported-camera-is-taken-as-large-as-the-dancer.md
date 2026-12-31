# 0742. An imported camera is taken as large as the dancer

- **Status** Proposed 2026-12-30, for the user's [issue 89](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/89): "Auto Camera
  Height is Broken, Character Scale is not considered".
- **Scope** The Animation Player (`sh_ground.lua`, `sh_core.lua`, `cl_camera.lua`), package only.
- **Replaces** the lift of "Auto camera height" of 2026-12-28, which had no record of its own.

## Context

An MMD camera path is made round one body. "Auto camera height" raised or lowered the whole path by the dancer's head height minus 64 units.

- **64 was the wrong height.** It is a Half-Life 2 citizen's head bone. The path's own body is MMD's standard model, whose head bone the
  importer puts at 56.15 units. So every ordinary MMD character was filmed from about 8 units too low.
- **A lift is the wrong change.** It moves the camera at the feet as far as the camera at the face, and leaves the distance as it was. A
  character of twice the size was twice as large in the picture as its author meant it.

## Decision

1. **The path is taken as many times as large as the dancer is**: head bone over the soles, divided by 56.15. Height and distance both
   follow, so every part of the body stands in the picture where it did.
2. **Round where the dancer is, not round the start.** What the motion moves a body by does not grow with the body: root motion carries
   every dancer the same way, and the pelvis bone only follows the entity's own scale. The travel comes from the built dance, averaged over
   a second within each scene, so that the camera does not sway with the hips. A stage's height counts in the same way, a jump does not.
3. **The server sends that way**, with the frames where a scene is cut, for a dance with a camera and a dancer more than 3 % larger or smaller,
   whether or not the feet are kept on the ground. The player's computer cannot know it by itself: it has a dance's frames only in the session
   that built them, and never those of an imported character at another "Model size". It is a message of its own (`mmdvmd_ground_way`, at most
   60,000 bytes), as the height corrections may fill theirs. Until the way is there, in the countdown, the camera goes by the dancer's skeleton.
4. **The player's own camera scales, turn and offsets act after it**, as before. With "Auto camera height" off the path stays as made.
   The vertical correction of Z override is kept in both cases.

**Rejected:** a slider for the size. The dancer is measured at each start anyway. **Rejected:** following the head. The picture would swing
with every bow and nod.

## Consequences

- Seen in a game with four dancers ([numbers](../RESEARCH.md#the-size-of-mmds-camera-paths-30-december-2026)): the head is within 0.07 of half
  a picture height of the author's place, half of the time, where it was 0.19 to 0.59 off. Its size is within 3 %, where it was up to 2.4 times.
- Whoever had made up for the old error with a camera offset has to set that back to 0.
- An older client does not listen for the way. With an older server, and in a dance whose way does not fit one message (some ten minutes and
  more), the camera goes by the skeleton throughout: right on level ground, too high on a stage.
- With the feet left as the motion has them, the server still goes through the frames once, a few milliseconds at a time, for such a camera.
