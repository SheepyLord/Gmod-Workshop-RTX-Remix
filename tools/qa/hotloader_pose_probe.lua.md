# hotloader_pose_probe.lua

Run this file as client Lua through the existing QA bridge with imported characters
in view. It observes the next normal presentation batch and prints one JSON line
to the console. The result is also available as `mmdhl.poseProbeResult`.

Each row gives the entity index, capture path, copy flag, carrier bone count,
presentation frame, milliseconds in the entity's original `SetupBones` call, and
milliseconds for a second read of the complete palette with `GetBoneMatrix`.
The comparison checks all 16 fields of each matrix against that reference and
applies the normal copy repairs. After submission it reads the native instance's
presentation frame and timestamp. Expect zero differing bones and `current`
true on every row. An ordinary supported carrier should report `native` with
`mmdhl_native_bone_capture 1`. The index of the first mismatching bone starts at zero.

The probe restores both wrapped functions after one presentation, including on a
Lua error. It writes no files and changes no settings. Exclude its frame from
performance samples. Invoke it again to sample another animation frame or switch
position. With the renderer idle it waits for the next presentation.
