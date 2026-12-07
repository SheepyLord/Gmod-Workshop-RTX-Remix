# hotloader_bone_pose_harness.lua

LuaJIT harness for [test_hotloader_bone_pose.py](test_hotloader_bone_pose.py.md): loads the Model Hotloader's
`mmdhl/bone_pose.lua` ([ADR 0376](../../docs/decisions/0376-bone-scale-and-a-characters-own-bones-for-posing-tools.md))
with the game's API stubbed and runs one scenario.

```powershell
luajit tools\tests\hotloader_bone_pose_harness.lua <scenario> <packages\model-hotloader\mmd_hotloader\lua\mmdhl>
```

| Scenario | What it runs |
|---|---|
| `math` | The turns and rotations, the pose checks, rest (server realm) |
| `server` | `mmdhl.SetManualBonePose`, `mmdhl.GetManualBonePose`, `mmdhl.ResetManualBonePoses` and the change hook on a stand-in entity with networked strings |
| `action` | `mmdhl.bonePose.ServerAction`: the permission asked, the pace (the clock is the harness's), reset messages |
| `client` | `mmdhl.bonePose.Apply` against a stand-in natives' `SetBonePose` (client realm, no window: `vgui` is nil) |
| `bones` | `mmdhl.GetPoseBones` and the labels on a five-bone stand-in model and two rigs |

The stand-ins: `util.TableToJSON` returns a new string naming a copy of the table, `util.JSONToTable` hands a copy
back; `mmdhl.native.AssetInfo` counts its calls; entities keep their networked values in a table.

**Output:** `PASS <scenario>` and exit 0, or an error naming the failed check. **Writes:** nothing.
