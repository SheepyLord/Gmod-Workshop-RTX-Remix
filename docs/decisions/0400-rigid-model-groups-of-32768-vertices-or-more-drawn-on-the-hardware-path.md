# 0400. Rigid model groups of 32,768 vertices or more drawn on the hardware path

- **Status** Proposed 2026-12-16, on the branch `claude/epic-sanderson-71c639`, from the coordinating session's brief
  after the user's Frutiger Aero remaster found meshes over 32,767 vertices missing under RTX; lands when the user
  says to merge (a commit on `main` publishes the package).
- **Scope** The RTX fixes' client module, both builds (`gmcl_RTXFixesBinary_win64.dll` for the x86-64 beta,
  `gmcl_RTXFixesBinaryMain_win64.dll` for the public, prerelease and dev branches): the fixes' twenty-fourth native
  patch, [rigid-groups](../../packages/fixes/licenses/oversized-skinning/rigid-groups/README.md). It narrows a rule of
  [ADR 0053](0053-oversized-hardware-skinning.md), which stands otherwise. No Lua, loader or runtime change.

## Context

The RTX package draws studio models with `mat_softwareskin 1` (its `autoexec.cfg`), so every group (one material's
geometry in one compiled strip group) goes through Source's software draw, which refuses a group of 32,768 vertices or
more: `R_StudioDrawDynamicMesh` warns and returns nothing ([RESEARCH.md](../RESEARCH.md#oversized-airi-skinning-groups-item-24)).
ADR 0053 draws such a group, when it is flagged hardware-skinned and has no flexes, through the engine's hardware
branch in a scope that borrows the renderer's state and puts it back. Before the draw it asks for a certificate that
the `R_StudioCreateSingleMesh` hook makes from the compiled VTX: every strip's own bone-state changes must cover the
palette slots its vertices use, so a palette left by another model cannot be drawn with.

The certificate refused any vertex that names no bone. studiomdl writes a `$staticprop`'s vertices that way: the model
has one bone (`static_prop`), its strips no bone and no bone-state change. Every oversized group of a one-bone model
was therefore certified incomplete and skipped, in every start, as a map's prop or a client-side copy. On the user's
map gm_frutiger_aero (2026-12-16, a PoC run with the published package and `r_hwskin_debug 1`): the globe
(`models/aeromemory/sphere.mdl`, one group of 38,095 vertices, a `prop_dynamic_override` turned by a `func_rotating`),
both escalators' `kiln` groups (`incline0.mdl` 34,257, `incline1.mdl` 34,297, static props) and the sculpture's arms
(`atlas_arms1.mdl`, 55,903): `Oversized strip palette certificate: ... complete=0`, then `Skipping oversized HW mesh
without safe draw state`. The map's fish schools (`swim_tidal`, `swim_coral`, `swim_silk`: 61 and 97 bones, groups
of 32,810, 37,764 and 48,355 vertices) were certified complete after the module's model reload and drawn through the
scope; their screenshots show them.

A model of one bone has no palette. The scope's hardware draw sets that bone's matrix as world matrix 0 before every
strip (the draw hook's slot-zero restore; `D3DTS_WORLD` is `D3DTS_WORLDMATRIX(0)`) with vertex blending off, and
uploads it for an automatic draw of a one-bone model already (`SetD3D9BoneTransforms` with one bone). No stale slot can
reach such a draw.

## Decision

- The draw asks for a certificate only for a model of several bones (`NeedsPaletteCertificate`). A one-bone model's
  oversized group enters the scope without one, also when its hardware data was built before the module loaded (the
  verified multiplayer start skips the module's model reload).
- The certificate takes a vertex that names no bone in a one-bone model (`VertexBonesUsable`); in a model of several
  bones every vertex must still name one to three, and every other rule of the certificate stays.
- Everything else of the scope is unchanged: the renderer's software-skinning and lighting flags and the material's
  software-skinning flag cleared for the draw and put back, a snapshot of the palette slots the draw may write, the
  unsafe static fallback skipped, at most 65,536 vertices.
- An SDK-free regression of both rules with the map's counts, and an offline test of the patch.

## Consequences

- The globe, the escalators and the sculpture's arms render under RTX (the patched run's screenshots,
  [the report](../handover/big-meshes-report.md)); the fish schools draw as before.
- A rigid oversized group is drawn from its static vertex buffer with a world matrix, where the software path would
  have rewritten its vertices each frame; it was not drawn at all before.
- The Frutiger Aero remaster's add-on draws the globe and the escalator and sculpture meshes again itself as Lua meshes
  (`frartx_bigmeshes`, `cl_skybox.lua`'s `M.BuildBigMeshes`): with this module they would be drawn twice, so those
  copies should go.
- Still not drawn (ADR 0053's limits): flexed groups and groups compiled without hardware skinning data, of 32,768
  vertices or more; and oversized groups of models of several bones whose hardware data was built before the module
  loaded, until it is built again (in a game a player hosts the module's model reload does that; the verified
  multiplayer start keeps them skipped).

## Alternatives

- **Certify every group from its model's VTX file at its first draw**, also for models of several bones loaded before
  the module: a file read on the render thread, for a case the model reload already covers in a game a player hosts.
- **Raise or split the engine's software limit**: ADR 0053's reasons stand (the dynamic vertex buffer's size).
- **Redraw big rigid meshes from a map's add-on as Lua meshes**, as the remaster did: one map at a time, never animated
  models, and the copies double once the package draws them.
