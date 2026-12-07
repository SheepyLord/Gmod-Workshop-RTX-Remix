# test_hotloader_bone_pose.py

Runs [hotloader_bone_pose_harness.lua](hotloader_bone_pose_harness.lua.md) under LuaJIT, once per scenario, without
starting Garry's Mod: the Model Hotloader's poses for a character's own PMX bones, `mmdhl/bone_pose.lua`
([ADR 0376](../../docs/decisions/0376-bone-scale-and-a-characters-own-bones-for-posing-tools.md), GitHub issue 29).
It loads the shipped file whole. Two more tests read the add-on's files directly: that the add-on loads it and hands
it the window's messages and the client's poses, and that every phrase it asks for is in the seven catalogs.

```powershell
python -I -m unittest discover -s tools/tests -p test_hotloader_bone_pose.py    # from the repository root
```

| Test | Checks |
|---|---|
| `test_poses_are_checked_and_turns_come_back` | The window's turns become a rotation and come back; a pose's translation, rotation and scale are checked (finite, in range, a scale of 0 allowed), a rotation normalised, the turns kept; a pose at rest is seen as rest |
| `test_the_server_keeps_networks_and_clears_poses` | `mmdhl.SetManualBonePose` keeps a pose for saves and dupes, networks it with its scale, runs `MMDHL.ManualBonePose`; a pose at rest clears the bone; bones outside the model and invalid poses are refused and leave the kept pose; the asset's info is decoded once; `mmdhl.ResetManualBonePoses` clears the listed bones or all, one revision each |
| `test_the_window_needs_edit_bones_permission_and_keeps_a_pace` | The window's messages ask the `bonemanipulate` property (Edit Bones'); 30 a second for each player, one player's pace not holding up another; reset messages for one bone and for all |
| `test_the_client_applies_only_changed_poses_and_clears_the_rest` | Only a bone whose networked pose changed goes to the natives; a pose cleared on the server sends the rest pose; a new instance gets every pose again |
| `test_the_bone_list_names_the_bones_the_carrier_drives` | `mmdhl.GetPoseBones` counts from 0, marks the PMX bones the carrier drives (its bones and their aliases), passes each bone's body kind and parent on, labels a bone with its English name beside the original, is kept until the rig changes; `ControlBones` names the undriven bones with driven bones below them (the window leaves them out) |
| `test_the_add_on_loads_and_uses_it` | `autorun/mmdhl.lua` sends and includes the file, `server.lua` hands it the `bone` and `bone_reset` messages, `instances.lua` applies the poses through it, `carrier.lua` no longer has its own `SetManualBonePose`, and the render guard's list of bundled Lua names it |
| `test_every_phrase_is_in_the_catalogs` | Every `bone_pose.*` phrase the file asks for is in the English, French, Japanese, Korean, Russian and both Chinese catalogs |

**Needs:** LuaJIT (the five harness tests are skipped without it). **Writes:** nothing. **Exit:** unittest's.
