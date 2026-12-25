# native_render.lua

Client native-model rendering, material readiness and registration, preview materials, source
shadows, visual proxies and presentation/LOD updates. Native renderer initialization precedes the
cached shader-backend query. Fixed-function Remix reuses public color names in unused depth slots
and skips Source shadow/SSAO depth-view draws; it never creates the unavailable DepthWrite shader.
Programmable Source retains the original depth material, alpha cutout, cull and texture rules.
Cache version 11 refreshes existing material mappings. Model assets, carrier identities and saved
data are unchanged. Existing archived render convars remain. MIT, same license as Model Hotloader.

`mmdhl.NativeIdle()` (ADR 0273, this repository's change) tells the render boundary in `client.lua`
whether the frame has nothing for the natives: no model in `mmdhl.Entities()`, no client instance
(`mmdhl.HasClientInstances`), no editor or library preview, no legacy `mmdhl_ragdoll`
(`mmdhl.HasLegacyRagdolls`) and no reader of the frame profile, for two seconds. The presentation,
the natives' frame step and their render-cache sweep are then left out; the update-rate LOD's
frame-time average keeps running, so a character spawned later starts from the same value.

A character out of the player's sight whose world is kept (`MMDHLAwaySince`, [instances.lua](instances.lua.md)) takes no
pose until it is back.

`mmdhl_native_bone_capture` defaults to 1. After the same invalidation and
GLua `SetupBones`, ordinary indexed carriers read the complete current Source
cache into the client module. The module fills the dense, one-based Lua matrix
table that physics LOD, buoyancy and diagnostics read. These matrices are
reused on subsequent captures. The instance holds its transforms until the
normal batch submits them for that frame. Client-only entities, copies, custom
bone adapters, count mismatches and a failed or unavailable capture take the
original per-bone path in that frame. Setting the variable to 0 also restores
the original visibility serialization.

The once-a-second presentation check calls the optional client function
`HasSourceError(instance)`. A healthy instance avoids a physics report and its JSON.
On an error, a failed check or an older native module the existing diagnostic path
still records the report and stops a failed presentation. Explicit reports stay available.

The override poll asks [materials.lua](materials.lua.md) for the owner's slot table and reader
once per pass. A custom `GetSubMaterial` method continues to handle every slot itself.

A translucent pass with no overrides, no soft surfaces to draw and no poll due leaves the lighting,
colour, clip planes and flashlight state alone. Source still draws its blended surfaces there.
Remix keeps them in the opaque pass. A local edit between passes is checked before deciding.

With `r_shadows 0` on the fixed-function Remix renderer, the character keeps its visual,
bounds and ray-traced shadows. The client defers creating its Source `ShadowBuild` materials
and registering the Source shadow until the switch is on. Existing shadow registrations
continue to follow the character. Missing switches and programmable Source take the original path.

`mmdhl_streamed_skinning` (1) and `mmdhl_merged_parts` (1) choose how a character is drawn under RTX
Remix; neither is saved. With the first, the thread that draws skins the vertices of each draw straight
into its buffer; 0 deforms every vertex for a snapshot first, as before, and draws each part alone. With
the second, parts with the same texture, material state and colour are one draw, until an expression or a
tool first shows, hides or tints one of them: from then on that part has a draw of its own. 0 draws each
part alone. The same bytes reach the renderer either way: the variables are there to compare the two in one
session. A character with a colour one sees through is drawn as with 0 and 0, whatever they say, and
`nativeloader_imported_model_normals` draws each part alone while it is on.
Older native modules lack `SetStreamedSkinning` and `SetMergedParts`, and the variables are then absent.

Once a frame, while a character is posed, `native.LifeView(eye, player, pixels)` tells the natives' life layer
(`source/LIFE.md`) where the camera is, which entity the local player is and how many pixels a unit covers at a
distance of one: whoever looks at the player looks into the camera, and expressions change only as finely as one can
see from there. Older native modules lack it; it is then not called.
