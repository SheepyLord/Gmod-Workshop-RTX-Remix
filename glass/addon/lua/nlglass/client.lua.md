# client.lua

R7-C passes each pane's original `piece_size` as optional debris `minimum_size` metadata. Changing
the global setting after a pane was made does not change that pane's follow-up fracture floor.

Crack strips use the lit VertexLitGeneric shader and a white base texture, without selfillum.
The distinct nlglass_frost_lit name prevents Lua refresh from reusing the former unlit shader.
Geometry remains thin and has outward normals on both pane faces; dark/night Remix QA remains.

Fix pass: prefer an already matching revision instead of building a break's pre-snapshot. A
recovery pre-state is stored without a build; apply the hit then queue final meshes/collision once.
Pending weak hits keep geometry; unchanged cells reuse the pane mesh. Native glass retains engine
collision. Stale hit/snapshot revisions are ignored. Initial state uses one InitPostEntity request
(zero-delay only on Lua refresh); nlglass_sync carries a single pane ID, or 0 for initial state.

Each record caches its validated entity, material/color, bounds radius and Matrix. Poses update
only after an entity position/angle change; ordinary frames have no class lookup, Matrix creation
or LocalToWorld. Drawing culls beyond 8,192 units plus radius and wholly behind the eye plane.
NetworkEntityCreated/EntityRemoved maintain attachment caches, including reused-index guards.

Second pass: hit messages replay/spawn pieces, sound and effects immediately, then enqueue
remaining-glass builds. A client Think queue starts no earlier than the next FrameNumber,
coalesces revisions and collision dirtiness per pane, and processes at most two panes/frame,
stopping after a pane when 1 ms has elapsed. One non-preemptible mesh/physics build may exceed
that soft time budget. Bursts can wait additional frames. Initial snapshots attach immediately;
whole breaks clear old meshes/collision immediately. Snapshot replacement, removal, cleanup
and Lua refresh cancel pending work. Late entities preserve a pending collision rebuild.

When rendering and collision both change, Geometry.PaneGeometry shares one extrusion's positions
between the mesh and convexes. Face fans and crack strips share read-only vertex records;
crack winding agrees with each face's outward normal. No G1-B/private/native API was changed.

Cached pane/crack rendering, collision prediction and debris event replay.

Client-only bootstrap include. Consumes authoritative records/impacts; creates meshes and matching frozen pane collision and updates them on state changes or late network entity creation. Calls only NLGlassDebris Spawn/Impulse/Clear, plays glass sounds and impact effects. Clears meshes/debris on cleanup/shutdown. The debris manager itself belongs to G1-B. No direct disk writes.

This is a runtime Lua module, not a process: it has no exit code. Engine/load errors propagate to the caller. See the glass README for the full setting and frame contract.


Performance round 1 (2026-11-29): the draw hook walks a dense array of the records (`V.list`, `V.count`, each
record's `slot`; a removed record's place goes to the last one) with a numeric loop, tests the pane against the
view with plain arithmetic on the origin's cached numbers (`ox`, `oy`, `oz`, refreshed by `V.Pose` and `V.Store`),
and calls `render.SetColorModulation`, `render.SetBlend` and `render.SetMaterial` only when a pane needs another
value than the loop last set (one material object per name, so "the same material" is a raw comparison). A pane that
stands still costs its pose test and, when drawn, a matrix push, a draw and a pop. Each mesh is drawn with the same
matrix, colour, alpha and material as before, the cracks with white, opaque and the frost material, and the state
after the loop is white and opaque as before. A record with neither a mesh nor cracks draws nothing and no longer
pushes a matrix. The earlier loop stays in the file as `drawLegacy`, run instead while `NLGlass.DrawLegacy` is true
(set from Lua; no console variable): it is there to compare frame times inside one session.

R9-G: breaking hits build the visible hole and prediction collision in the receipt callback and
cancel stale queued crack work. Weak crack refreshes still coalesce. Debris Spawn receives an
optional world impact point and trace id for nearest-first construction and QA. Optional Observe
callbacks report receipt/hole-build/draw phases. nlglass_clear_debris clears only fallen pieces,
retaining live panes and their state. No engine-owned window is broken before its native event.
