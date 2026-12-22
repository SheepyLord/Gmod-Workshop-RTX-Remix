# 0443. A damage mask per draw in the runtime

- **Status** Accepted 2026-12-21, merged on 2026-12-22 and shipped off until the user has tried it, on the user's
  "Review and merge all items" of 2026-12-21 (proposed 2026-12-20). Phase 1 of the plan for GitHub issue 41
  ([issue41-hotloader-damage-plan.md](../handover/issue41-hotloader-damage-plan.md)), which the user approved with their
  decisions of 2026-12-20: holes painted into the texture with the PBR kept, "make it smooth and blend well"; Model
  Hotloader characters only; clothing and accessories tear by default; off until the user has tried it.
- **Scope** Runtime patch 0152 (0146 on its branch). The Model Hotloader's natives call it since phase 2
  ([ADR 0444](0444-bullet-holes-painted-by-the-hotloaders-natives.md)), for a feature that ships off. No loader change;
  this decision alone changes nothing a player sees.
- **Report** [issue41-phase1-report.md](../handover/issue41-phase1-report.md).

## Context

- Bullet damage on an imported character has to show as holes in the character's own clothing. The Model Hotloader
  draws each part natively, through Source's material system, with the part's own material; its PBR comes from Remix
  replacement materials found by the albedo texture's hash. Painting holes into
  the albedo would change that hash and lose the PBR, and copying the material for each damaged part would lose it the
  same way.
- The runtime already cuts surfaces per pixel for other reasons: alpha tests, the MMD alpha rule, and the dissolve of
  fading draws (NVIDIA's `AlphaBlendDissolve`). Every
  opacity a ray needs, on primary, any-hit, shadow and indirect paths, comes from one function,
  `opaqueSurfaceMaterialInteractionCreate`.
- A Hotloader part is drawn by a job on Source's render thread (`renderer.cpp`'s `executeItem`): the job binds the
  material on the hardware render context and calls `IMesh::Draw` on a static mesh, which issues the D3D9 draw inside
  that call on the same thread, in order (the material system's `CMeshDX8::Draw` -> `DrawMesh` -> `RenderPass` ->
  `DrawIndexedPrimitive`). With `mat_queue_mode 0` the same job runs on the main thread. A call into the runtime right
  before `IMesh::Draw` therefore reaches that draw. One of the Hotloader's paths draws a buffered dynamic mesh and
  flushes it after `Draw`; there the D3D9 draw happens in the flush.
- The Remix API's texture functions need its device, which Garry's Mod never registers, and its process-wide version is
  set by the RTX fixes' initialization; a second client of the API would change how the runtime reads the first's
  structs ([ADR 0440](0440-rtx-waters-camera-starts-in-the-water-under-the-surface.md)'s research).

## Decision

1. **Plain exports of `d3d9.dll`, outside the Remix API's interface table**, as the poster's `rtxposter_*` are
   ([ADR 0226](0226-the-poster-command-rendered-in-tiles-by-the-runtime.md)): `rtxmask_GetApiVersion`, `rtxmask_Create` (RGBA8, 512 or 1024
   texels square, from memory or empty), `rtxmask_UpdateRect`, `rtxmask_Destroy`, `rtxmask_SetForDraws` and
   `rtxmask_GetStats`, with their C types in `rtx_damage_mask_api.h`. At most 512 masks and 1 GiB with their mip
   levels.
2. **The mask is set for the draws the calling thread makes**, until it is changed or cleared. A draw committed to ray
   tracing carries the handle; the render thread writes the mask's pending rectangles, binds it to a slot of the
   texture table before the draw reaches the scene, and mixes the slot into the preserve path's identity hash, so
   setting, changing or clearing a mask takes the dynamic path once.
3. **Images are made on the calling thread and written on the render thread** (before the next draw that names the
   mask, or at the frame's end), so the exports need neither the D3D9 device's lock nor the game's D3D9 thread, and
   phase 2 can paint and upload from the thread that handles a hit. A destroyed mask keeps its slot until no surface
   uses it, anti-culled surfaces included, and its image four frames longer.
4. **The surface keeps the material and gets the mask's slot**, for opaque materials: the high half of the texcoord
   bounds buffer's word (buffer indices stay below 16 bits) and, for a surface that was opaque, `flags0` bit 8. In the
   material evaluation the mask is read beside the albedo with the material's sampler at the surface's own texture
   coordinates. Its alpha multiplies the opacity before the alpha test and the blend (a surface that was opaque is
   alpha-tested on the mask alone, reference 127/255); the surface is cut wherever the mask's alpha is below one half,
   whatever its blend, dissolve or a material that ignores its alpha channel; the mask's colour multiplies the albedo in
   linear space. Normal, roughness, metal and emission are untouched.
5. **Like a dissolving surface**, a masked instance keeps its opaque geometry flags and gets
   `VK_GEOMETRY_INSTANCE_FORCE_NO_OPAQUE_BIT_KHR`, so every hit reaches the material and setting or clearing a mask
   rebuilds no shared BLAS; it binds no opacity micromap; its alpha state stays when the instance is drawn again in the
   frame. Mesh replacements drop the mask: their texture space is not the game mesh's.
6. **No denoiser reset.** Setting a mask is not a material change for the denoisers: only the pixels of a hole change,
   and the denoisers' own disocclusion tests see them.

## Alternatives

- **The Remix API's texture functions and a material per damaged part.** Needs the API's device (never registered in
  Garry's Mod) and a material that is not the replacement the albedo's hash finds: the PBR would be lost, which is what
  the user ruled out.
- **Painting the albedo texture.** Changes the texture's hash, so the PBR replacement is no longer found; and the
  texture is shared by every character with that material.
- **The mask set per draw call (consumed by the next draw)** instead of per thread until cleared. Source may issue
  several D3D9 draws for one `IMesh::Draw` (passes), and a buffered dynamic mesh draws at its flush; a thread's mask
  until it is cleared covers both.
- **The mask in the D3D9 texture stages** (a spare sampler). Remix reads only the first texture stage as the albedo; a
  stage of its own would need the game's shaders to bind it and the runtime to tell it from the material's.

## Consequences

- Draws without a mask look the same: they carry the invalid slot and skip the mask's read. They are not free of it. The
  thread-local read costs one load per draw, and every opaque material evaluation of every ray now reads the surface's
  slot and branches on it (a reviewer counted .4-1.3 % more instructions in the hit and miss shaders). This phase compared
  the mask on and off in the same build, never against the runtime without the patch, and nobody has since. The frame-end
  hook returns at once while no mask has work.
- A masked surface costs one more texture read per material evaluation and any-hit invocations on its triangles;
  phase 2 draws only the damaged triangles with a mask, so the cost stays with the holes.
- Phase 2 must set the mask right before `IMesh::Draw` on the thread that draws, after `Bind` (which flushes earlier
  buffered draws), and clear it after the draw or, for a buffered dynamic mesh, after its flush.
- The mask is read with the material's sampler, so a material that samples with point filtering gets stepped edges.
- Every later merge of the runtime carries patch 0152 (20 files, about 1,100 lines with its test and notes).
