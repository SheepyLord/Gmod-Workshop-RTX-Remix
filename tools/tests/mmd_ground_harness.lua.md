# mmd_ground_harness.lua

Runs the Advanced MMD Animation Player's `sh_ground.lua`
(`packages/character-motion-importer/mmd_vmd_npc/lua/mmd_vmd_npc/`) under LuaJIT on a made-up body and checks where the
soles end up ([ADR 0463](../../docs/decisions/0463-dances-keep-the-feet-on-the-ground.md)).

```powershell
luajit tools\tests\mmd_ground_harness.lua <scenario> packages\character-motion-importer\mmd_vmd_npc\lua\mmd_vmd_npc
```

The body has the seventeen bones the module reads, each with its own turned axes, a size, a leg length, a heel and a
height of its soles over the entity's origin. The motion is made as MMD makes it, for another body, the importer's own
model (from `cl_import_data.lua`): the pelvis is where that body's feet touch the floor (or a stage, or are in the air).
Frames hold bone manipulations as the builder writes them. The soles are measured by the harness's own forward kinematics
with whole matrices, not by the module's heights. Where it makes sense a scenario also checks that the old constant (-2.5)
was not good enough.

| Scenario | What it checks |
|---|---|
| `standing` | Soles 2.4 units over the origin, at it or under it: on the floor within 0.02 |
| `crouch` | Knee bends over 4 s (within 0.05) and over 0.5 s (within 0.3) on legs a fifth longer than the motion's |
| `tiptoe` | The tips of the shoes on the floor, the heels up |
| `jump` | Jumps of 0.5 s and 0.8 s keep their height within 0.1 units; before and after them the soles are on the floor |
| `small_rise` | A rise of 0.9 units over half a second goes |
| `sitting` | On the floor with the legs in the air, on three bodies: the hips on the floor, also when the motion has them 5 units in it |
| `kneeling` | On the knees with the toes in the floor, on two bodies: the knees on the floor |
| `lying` | On the back: no large correction; floating 5 units: down to the floor |
| `cut` | A scene cut to a spot 6 units lower: the correction changes at the cut's frame, not around it |
| `stage` | A step of 8 units goes; stages at 30, -40 and -900 units stay; before and after them the soles are on the floor |
| `sizes` | Five bodies between half and twice the size |
| `heels` | High heels with the shoe's shape known, and without it |
| `motion_body` | The legs the module gives the motion's own body are the importer's, whatever way a character's model faces |
| `other_motion_body` | Motions made on legs 6 % shorter and longer than the importer's: soles within 0.6 units, a jump within 1 |
| `shapes` | Where the soles are: from a Model Hotloader rig (its floor, a barefoot version, a rig that is not there), from the vertices in a compiled model's `.mdl` and `.vvd` that follow the foot and toe bones (read once, the files closed), at the origin when the files are cut short, of another kind or missing |
| `slices` | Slices of next to nothing give the same numbers as one run, and so does a run beside a built file whose frames are still being read; the same body has one key, another body another |
| `message` | `Encode` and `Decode` within half a hundredth of a unit, with jumps; a cut message is refused |
| `no_body` | A skeleton without feet, upside down or without its pelvis in the dance gives nothing: the constant stays; missing toes, hands and head do not matter |
| `capture` | The skeleton from an entity somewhere, turned and scaled; the floor under an entity whose box stands on an edge |
| `choices` | The offset with the setting on and off, with a height, before the heights are there and while they ease in |
| `writers` | `sv_commands.lua` and `cl_menu.lua` themselves, in two environments with the message between them: the reference pose, the blend, the dance with a jump, then the settings changed while it plays; both put the pelvis at the same height in every tick, and the soles are on the floor |
| `camera` | An imported camera path round dancers of 0.5 to 4 times the size, with and without a scale of the entity's own, with root motion and without, walking, on a stage, with the dance's way as the server sends it and before it is known, with Z override, and between two frames of a fast slide, which is no cut: the picture is the author's; MMD's own size, the setting turned off and a debug view leave the path alone |

**Output:** `PASS <scenario>`, exit 0; a failed check raises `FAIL <scenario>: <why>` (exit 1).
**Writes:** nothing on disk. Run by [test_mmd_ground.py](test_mmd_ground.py.md).

The stage test pins raised and submerged platforms through the network encoding.
The two-writer test switches mode during playback and checks the camera's size and lift,
cuts, scaling, different sample rates and the ordinary offset cache. The camera's way comes
with the feet setting off as well, no message is larger than the game takes, and a dance too
long for one has its heights without a way.

Both realms also run the head tracking math against a rotated attachment frame,
a paused pose, an expired camera, disabled eyes and a competing writer.

A previous camera turn left in the attachment must not halve the requested angle.

The choices scenario checks that only ordinary correction eases in.
