# cl_camera.lua

Client camera playback samples the imported track in the dancer's starting frame.
Auto camera height takes the path as many times as large as the dancer is, round the place
where the dancer stands (`Ground.CameraFit` in [sh_ground.lua](sh_ground.lua.md),
[ADR 0742](../../../../../docs/decisions/0742-an-imported-camera-is-taken-as-large-as-the-dancer.md)).
The dancer is measured once, so the view does not follow each nod. With Z override, the
view receives the grounding correction too. The player's own XYZ, pitch, yaw and FOV
adjustments act after it.
The add-on includes this file. No command or exit code.
