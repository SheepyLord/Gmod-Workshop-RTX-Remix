# Frame time and memory with imported characters

Local branch `codex/perf23` starts at `13f8186c4`, the tree containing the package released on 23 December.
The integration checkout owns the test game, package records, shared documents and field installation.
Each independent change uses a sibling checkout and local branch beginning with `p23-` or `codex/p23-`.

| Area | Assigned paths |
|---|---|
| Native rendering | Model Hotloader source for vertex processing, mesh drawing and native tests |
| Native simulation | Model Hotloader source for simulation, scene queries and native tests |
| Character Lua | Model Hotloader Lua for tracking, poses, instance updates and drawing |
| Character loading | Model Hotloader Lua for archives, library and model loading |
| Other Lua | Companion, glass and fixes Lua |
| GPU passes | Renderer shader and pass sources based on runtime 0153 |
| Renderer CPU | Renderer geometry, buffers and command submission |
| Streaming and memory | Renderer texture and allocation code |

Each area may add focused tests with their notes. The renderer sources are worked on as separate
local branches of the fork. Integration records the accepted patches in this repository. Keep source
data, animation, physics, quality settings and the set of visible objects fixed. Compare the same
views in a public-build copy with the same package except for the changes under test. Check the
cost of a first appearance apart from steady play and keep the raw frame and memory samples.
Reject changes without a repeatable benefit or with a visual or functional regression. Keep a
recoverable backup for the local field install. No push, merge to main or Workshop upload.
