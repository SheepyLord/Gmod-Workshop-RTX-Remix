# cl_native.lua

The client adapter initializes the native Water core through the helper the fixes client publishes after opening.
The helper selects the installed engine's binary. A successful Init enables persistent Remix meshes, wave simulation
and custom material settings. N.Frame flushes queued work and N.Stop releases the water state.

A missing fixes client or Water binary leaves the Lua surface and ripple meshes active. N.Load returns the
initializer's refusal through N.error. An unrelated require error reaches the caller, and N.Wanted reports it once
before using the Lua meshes. A missing installation can be checked again. The adapter has no standalone command.

The adapter accepts the preceding successful X handoff. Map geometry counts are checked before native submission: a core that publishes `RTXWaterNative.MaxTiles` (the large-water patch, the RTX package's ADR 0396) takes up to 192 planes, 6,144 faces, 75,000 vertices and its own tile count, counted from the discovery's area estimate; an older core no more than before (128, 4,096, 50,000 and 8,192 tiles). A refused surface or flush selects Lua meshes. Cleanup owns a separate draw hook until the material and delayed mesh retirements drain. An unsaved client convar carries pending retirement across a map change, even with native drawing off.

Under water (GitHub issue 46, the RTX package's ADR 0440): once per drawn frame, before its flush, N.Frame tells a core
with `SetCameraInWater` (native core 5, the fifth RTX Water patch) whether the view origin is in water or slime
(`util.PointContents(EyePos())`), and the core gives Remix the water material as the camera's medium: seen from below,
the surface shows Snell's window and the sky through it, and mirrors the water past the critical angle.
`rtx_water_underwater_camera` (client, saved, default 1) set to 0 leaves the camera in air, the view before (the sky
seen from below black), for comparison. A core without `SetCameraInWater` is left as it was.

At rest (the RTX package's ADR 0541): `cl_ripples.lua` rests three seconds after the last body, drop and wave. N.Frame then calls
nothing any more once the core has handed everything over (`Flush` answers that it is drained). `SetCameraInWater` is called every
frame while the view is in the water, because Remix forgets the camera's medium when it clears its scene, and once when it comes out.
