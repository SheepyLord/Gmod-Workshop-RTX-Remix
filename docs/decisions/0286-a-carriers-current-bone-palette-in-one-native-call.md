# 0286. A carrier's current bone palette in one native call

Accepted 2026-11-30, the user's "After the 4K run" (to merge once the 3840x2160 run was in). Performance round 2, candidate 6 of [round 1's baseline](../handover/perf-round-1-baseline.md), picked by the user on 2026-11-30;
coded by Codex (task H1), reviewed and measured by Claude: the pose probe found 0 of 58 bones different in four
characters ([report](../handover/perf-round-2-report.md)).

The four characters in the character-scene fixture have 58 Source bones each.
The client asked GLua for 232 matrix objects every updated frame, then its
native module read those objects back. Hair physics, water and other Lua readers
also need the pose that the renderer receives.

Keep the GLua cache invalidation and bone setup at the existing render boundary.
On an indexed carrier with the normal bone method, use the SDK's
`IClientRenderable::SetupBones` output buffer with a zero mask to copy those
already-computed rows. Compare the Lua rig, entity and native studio bone counts.
Preserve all three affine rows for Lua, including scale. Build the native
transforms with the original column normalization and consume them once, on the
same instance and frame, at the original batch boundary after physics LOD and water.

Client-only entities and third-party copy poses use their original adapters.
A failed capture falls back within the same frame. The original deform wait,
pose smoothing, scheduling and the copy's collapsed and distant bone repairs
continue to run at their original points.

`mmdhl_native_bone_capture` defaults to 1. Setting it to 0 selects the original
matrix and visibility paths immediately. Material visibility keeps its revision
checks and network polling interval. Cache the resulting flags and the last
successful send so an unchanged poll can skip encoding. Continue to sample flex
weights and scale on every eligible frame because the engine can change them
without advancing a Lua revision.

The [H1 handover](../handover/perf-r2-hotloader-report.md) records the offline
measurements and how to compare the two paths in the game.
