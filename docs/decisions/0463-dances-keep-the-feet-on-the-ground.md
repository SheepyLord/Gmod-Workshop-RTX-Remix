# 0463. Dances keep the feet on the ground

- **Status** Accepted 2026-12-22, on the branch `feet-on-ground`.
- **Decided by** The user's request of 2026-12-22 ("The pelvis z playback offset does not work well in MMD animation player.
  Ideally it should be automatical to put character's feet on ground."), worked out by Claude.
- **Scope** The Advanced MMD Animation Player in the package (`packages/character-motion-importer`). No loader or runtime
  change. Motions built before keep working and need no new build.

## Context

The tool had a slider, "Pelvis Z playback offset". It did nothing: `cl_menu.lua` sent -2.5 whatever it said, with the note
"bugged". Two sides pose a dancer, the server for everyone and the client of the player who started the dance for itself.
They had once read the setting at different times, and the body jumped between two heights.

-2.5 is about right for one case only: an imported character of the Model Hotloader, whose NPC and player models stand 2.4
units over their origin, in poses close to the reference pose. Other models stand on their origin and sank 2.5 units into
the floor.

And one number cannot be right for a whole dance. A motion holds the height of the pelvis for the body it was made on, and
turns the bones of every other by the same angles. Legs of another length, another ankle or a heel then put the soles over
or under the floor, by another amount in each pose. Resized characters are the extreme: the bones of one twice as tall bend
by the same angles, and its pelvis goes down only half as far as it should.

## Decision

1. **"Keep the feet on the ground"**, on by default (`mmd_vmd_npc_ground_feet`). When a dance starts, the server reads the
   dancer's skeleton in the reference pose, runs through the built frames once and works out by how much the pelvis has to
   be moved in each. A dance of three and a half minutes takes about 12 ms, in slices of 4 ms a tick while the countdown
   holds the reference pose.
2. **Two bodies are posed in every frame.** The dancer's says how far this character is over or under the floor. The other
   is the body dances are made on, the importer's own model, with the same bones turned the same way: it says what the
   motion means, on the ground, in a jump or on a stage. The dancer is then put as high over the floor as the motion has its
   own body. From the dancer's height alone a jump and an error of the legs look the same: rises of 3 units over 0.7 s are
   both.
3. **The motion's own floor is tidied up first.** The floor under a frame is the highest of the lowest heights within half a
   second of it (a morphological opening, the rule the importer has for "Unify ground height"), never across a scene cut.
   What lasts is an error and is taken out. Rises shorter than about a second pass over it: they are jumps and keep their
   height. One that stays under 1.2 units is too small to be a jump and goes as well.
4. **Far from the floor nothing is touched.** A floor is taken for the ground up to 10 units from it, and not at all from 20
   on. A stage's platform, a flight or a performer hidden under the stage stay where the motion and its camera have them.
   "Unify ground height" at the import remains the choice for motions with a high stage.
5. **Whatever carries the body counts.** In a standing pose that is the feet, exactly. The knees, hips, pelvis and back only
   have to be able to touch the floor, since a pose made for another body never puts them there to the millimetre, and hands
   may dip into it. The foot of a shin that lies (kneeling, sitting on the heels) counts for nothing: its toes are in the
   floor in MMD as well.
6. **Where the soles are** comes from the character: from its rig for the Model Hotloader's (its floor, and the shape of its
   feet, which also finds a barefoot version that stands higher), from the vertices of the `.vvd` that follow the foot and
   toe bones for any other model. The origin is the last resort. A character whose box stands on the edge of a slope gets
   the floor under it, up to 6 units down, and one whose origin is in the floor comes up to it, up to 4.
7. **One source for both writers.** The server sends the player who started the dance what it worked out, a few kilobytes,
   before the dance begins. Both sides ask the same function with the same numbers.
8. **"Height offset"** (`mmd_vmd_npc_height_offset`, 0) moves the dancer on top of that. It works, and so does the setting,
   in the dance that is playing. With the setting off a dance is lowered by 2.5 units as before, plus the offset. The names
   are new because the old one's saved -2.5 would lower every dance a second time.

## What it gives

107 motions built in the user's own game (69 dances, 43 characters), measured offline with the shape of the characters' feet,
in the frames in which they stand on them:

| Height of the lower sole over the floor, in units | before | now |
|---|---|---|
| Off by, on average | 0.43 | 0.08 |
| 95 % of the frames within | 1.10 | 0.29 |
| Within half a unit | 70 % | 98 % |
| The worst dance, on average | 1.76 | 0.21 |
| Deepest hundredth under the floor | 1.23 | 0.41 |

Jumps differ from the motion's height by 0.19 units instead of 0.68 (25 dances whose original is at hand). The pelvis moves
as smoothly as before: the 99th percentile of its height's second difference is 0.78 units a frame squared, 0.76 as authored.

Garry's Mod's own characters gain more. In the bundled dance, standing, 90 % of the frames had Kleiner's lower sole 4.7 to
2.1 units under the floor and Alyx's 6.0 to 3.0; now they are within 0.12 units of it.

In the game (PoC, public build, path traced; an imported character, Alyx and Kleiner's player model side by side in the
bundled dance, soles measured with the engine's own bones and the whole shape of the shoes):

| Lower sole over the floor in 90 % of 8 s of the dance | setting off | setting on |
|---|---|---|
| Imported character | -1.3 to 0.3 | -0.2 to 0.0 |
| Kleiner | -4.9 to -1.9 | -0.2 to 0.2 |
| Alyx | -6.8 to -2.9 | -0.2 to 0.2 |

Pictures of the same frame with both settings show the same, and Alyx's toes are on the screen within 4 pixels of where the
calculation puts them. The pelvis on the player's own client was on average within 0.02 units of the server's. A dance
started over while its dancer danced read the wrong bones in that tick, for all three, and had them right a sixth of a
second later.

## Consequences

- The countdown stands on the floor too: the reference pose, which used to hang 2.4 units over it, and every pose of the
  blend into the dance, whose bent legs used to go up to 3 units into it.
- Steps of a stage up to about 10 units high are gone: the dancer stays on the floor. The camera motion is not moved with
  them and frames such a moment that much higher than before.
- Motions that were made on another model than the importer's, as many of the Workshop's, fit a little less well: up to half
  a unit when its legs are 6 % longer or shorter.
- **The ground is taken as level.** A dance that travels down a slope or off a step does not follow it, as before. Following
  it needs a rule for ledges, or a dancer near the edge of a stage bobs up and down with every sway; left out for now.
- The debug window's still frames are shown as built, without the correction.
- The standalone Workshop item of the player holds copies of these files and does not have the change yet.

## Tests

[`test_mmd_ground.py`](../../tools/tests/test_mmd_ground.py.md): 21 scenarios of its harness, among them the server's and the
client's own code through a whole dance, tick by tick. Thirteen parts taken out of the module on trial, one at a time, each
made a scenario fail.
