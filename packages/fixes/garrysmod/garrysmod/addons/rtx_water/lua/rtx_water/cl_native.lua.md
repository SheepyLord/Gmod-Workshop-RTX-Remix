# cl_native.lua

The client adapter initializes the native Water core through the helper the fixes client publishes after opening.
The helper selects the installed engine's binary. A successful Init enables persistent Remix meshes, wave simulation
and custom material settings. N.Frame flushes queued work and N.Stop releases the water state.

A missing fixes client or Water binary leaves the Lua surface and ripple meshes active. N.Load returns the
initializer's refusal through N.error. An unrelated require error reaches the caller, and N.Wanted reports it once
before using the Lua meshes. A missing installation can be checked again. The adapter has no standalone command.

The adapter accepts the preceding successful X handoff. Map geometry counts are checked before native submission. A refused surface or flush selects Lua meshes. Cleanup owns a separate draw hook until the material and delayed mesh retirements drain. An unsaved client convar carries pending retirement across a map change, even with native drawing off.
