# GitHub issue 41, phase 1: a damage mask per draw in the runtime (2026-12-20)

Phase 1 of [issue41-hotloader-damage-plan.md](issue41-hotloader-damage-plan.md), which the user approved with their
decisions of 2026-12-20 and asked to start in a session of its own. Built by Claude on the branch `issue41-plan`; the
runtime change is the fork's local branch `claude/damage-mask` (`0a083a1fb`, after 0145's `88998c236`), not pushed.
[ADR 0443](../decisions/0443-a-damage-mask-per-draw-in-the-runtime.md) (Accepted). Nothing calls the new exports yet:
phase 1 changes nothing a player sees, and the feature stays off and unannounced until the user has tried it, so there
is no changelog line. Merged on 2026-12-22 with the other phases ([the merge](issue41-phase4-report.md#the-merge)). The patch
was 0146 on its branch and is 0152 since: it goes on 0151 now, with two of its reviewers' findings in it. What this report
says was built and measured is the patch as 0146.

## The risk first: does a call before a part's draw reach that draw?

Yes, read in the code and shown in a game.

- **The Hotloader's draw** (`packages/model-hotloader/source/mmdhl/native/renderer.cpp`): `submit` (604-613) runs a
  part's draw job at once when Source's render context is the hardware one (`mat_queue_mode 0`) and otherwise appends it
  as one call to the queued context's call list, which Source's render thread runs in order, on the hardware context
  ("drawn directly as in mat_queue_mode 0", as the code's comment says). `executeItem` binds the part's material
  (`context->Bind`, 821) and calls `IMesh::Draw` on static meshes (902, 908). The material system issues the D3D9 draw
  inside that call on the same thread (`CMeshDX8::Draw` -> `DrawMesh` -> each pass's `RenderPass` ->
  `DrawIndexedPrimitive`). One path draws a buffered dynamic mesh and flushes it right after (1186): its D3D9 draw
  happens in the flush.
- **The runtime** reads the mask where the D3D9 draw is turned into draw state, on the thread that makes the draw
  (`D3D9Rtx::internalPrepareDraw`), so the mask is the calling thread's: set before `Draw` (after `Bind`, which flushes
  earlier buffered draws) and cleared after it, or after the flush for the dynamic path.
- **In a game** (the counters below): with `mat_queue_mode 0`, every draw made while the probe's Lua had the mask set
  carried it to the render thread and was bound (19,014 of 19,014); with `mat_queue_mode 2` the same Lua, on the main
  thread, reached none of the draws, which the render thread makes (2,838 sets without a draw, no hole). That is the
  design: a mask belongs to the thread that draws. The Hotloader's jobs set it on the render thread, beside `Draw`.

## The runtime patch (0152, 0146 when this was written)

- **Exports** of `d3d9.dll` outside the Remix API, as `rtxposter_*`: `rtxmask_GetApiVersion`, `rtxmask_Create` (RGBA8,
  512 or 1024 square, from memory or empty), `rtxmask_UpdateRect`, `rtxmask_Destroy`, `rtxmask_SetForDraws` and
  `rtxmask_GetStats`; C types in the fork's `rtx_damage_mask_api.h` (phase 2 keeps a byte-identical copy). No client
  calls `remixapi_InitializeLibrary`. At most 512 masks and 1 GiB.
- **Threads.** A mask's image is made on the calling thread; its rectangles are written on the render thread before the
  next draw that names it, or at the frame's end. So the exports need neither the D3D9 device's lock nor the game's D3D9
  thread, and phase 2 may paint and upload from the thread that handles a hit; only `rtxmask_SetForDraws` belongs to
  the drawing thread.
- **Draw state.** `D3D9Rtx::internalPrepareDraw` attaches the thread's mask where a draw is committed to ray tracing;
  `RtxContext::commitGeometryToRT` writes the mask's pending rectangles and binds it to a slot of the texture table
  before `submitDrawState`; the slot goes into the preserve path's identity hash (a mask set, changed or cleared takes
  the dynamic path once) and, for opaque materials, into the surface. Mesh replacements drop it.
- **Surface and alpha.** The slot sits in the high half of the surface's texcoord bounds buffer word, the replace-alpha
  flag in `flags0` bit 8. A surface that was opaque becomes alpha-tested on the mask alone (reference 127/255); an
  alpha-tested or blended one keeps its rule, the MMD alpha rule included, with its opacity multiplied by the mask. Like
  a dissolving surface, a masked instance keeps its opaque geometry flags and gets `FORCE_NO_OPAQUE`, binds no opacity
  micromap and keeps its alpha state when drawn again in the frame.
- **Shaders** (`opaque_surface_material_interaction.slangh`, the one function every primary, any-hit, shadow and
  indirect path uses): the mask is read beside the albedo with the material's sampler at the surface's own texture
  coordinates; its alpha multiplies the opacity before the alpha test and the blend; wherever it is below one half the
  surface is cut, whatever its blend, dissolve or a material that ignores its alpha channel; its colour multiplies the
  albedo in linear space. Normal, roughness, metal and emission are untouched, and so is the material: the PBR the
  albedo's hash finds is still drawn.
- **Lifetime.** A destroyed mask keeps its texture slot until no surface uses it (the instance table is checked, so an
  anti-culled surface keeps it) and its image four frames longer; the device's teardown drops every mask first.

Files: 20 in the fork, 1,081 lines added (the touchpoint list of the fork's `docs/fork-touchpoints.md` names them).

## Tests

- **The fork's unit test** `test_damage_mask` (runs in the runtime's `meson test`): 290 checks: the exports' argument
  checks without a device (sizes, pitches, rectangles past a mask, overflowing widths, unknown handles, the stats
  struct), the alpha rule for opaque, alpha-tested (with the MMD rule) and blended surfaces, and the surface's GPU record
  (the slot beside the bounds buffer's index, the flag, nothing else changed). `test_mmd_alpha` and
  `test_alpha_blend_dissolve` still pass.
- **The shader-binding check**: 718 declarations, no mismatch. **The gate test**
  [`test_runtime_damage_mask.py`](../../tools/tests/test_runtime_damage_mask.py.md): 7 checks on the patch's text.
- **Built** by `build_runtime.ps1` (0001-0146): `d3d9.dll` 637,501,440 bytes, SHA-256
  `04caf653276d41762d436c6cdc1d1c6ef967b36bbbe87c6d86595778ed7511ce`, imported into `packages/runtime`.

### In a game

The PoC (the public build), the branch's package, gm_construct, 1280 x 720, `mat_queue_mode 0` unless said. A client
module built for the test (not shipped; `out/i41-test` in this worktree) calls the exports from Lua; clientside models
draw through `RenderOverride` with the mask set around `DrawModel`. The masks: a grid of round holes (radius 0.035 to
0.07 of the texture) with soft edges and a darkened fringe.

**Run 1, two Half-Life 2 PBR RTX health chargers** (the left one masked, the right one never). Differences per region
against the noise floor (the share of pixels that differ by more than 8 of 255):

| Pair | Masked charger | Unmasked charger | Rest |
|---|---|---|---|
| Two captures without a mask (noise floor) | 1.41% | 1.60% | 0.47% |
| The mask set on the main thread under `mat_queue_mode 2` | 1.38% | 1.60% | 0.70% |
| Mask on | **29.57%** | 1.71% | 0.85% |
| Two captures with the mask on (noise floor) | 1.57% | 1.53% | 0.70% |
| Cleared, against never masked | 1.42% | 1.63% | 0.53% |
| Destroyed, against never masked | 1.40% | 1.61% | 0.54% |

- The holes are round with smooth edges and cut: through them the charger's inside or the sky shows; around them the
  weathering, scratches and lettering of the PBR are as before. The roughness debug view shows the replacement's
  roughness map on both chargers, cut on the masked one; the albedo view shows the darkened fringes and the emissive
  ring untouched.
- On the unmasked charger's body alone, 2.07% against a floor of 1.93%: the light and reflections that come through
  its neighbour's holes. The rest of the picture rises from 0.47% to 0.85%, the floor under the masked charger.
- A rectangle written later (the left half of the texture cut) showed at once; every mask rectangle was written
  (`rectsWritten` 2 of 2).
- Counters: `drawsMasked` = `drawsBound` = 19,014; `setsWithoutDraw` 3,154, all while queued; `staleDraws` 0; the
  destroyed mask's slot freed (`slotsReleased` 1, 0 bytes held after).

**Run 2, the frame time**, a plate and a fence masked overhead, 600 frames each: within 0.1 ms of the runs without the
mask (means 5.41 and 5.48 ms without, 5.46 ms with; medians 5.26 and 5.31 ms without, 5.38 ms with).

**Run 3, an alpha-tested material and light through the holes.** Two chain-link fences (`props_c17/fence01a`, an
alpha-tested texture) masked: the chain-link keeps its own alpha test, its mesh pattern stays a mesh where the mask is
whole and gains the mask's gaps elsewhere; the posts and frame, whose texture strips fall in the holes, are cut. A
380-unit plate held flat 150 units above the camera, the mask's holes taking about half its area: the floor under it
2.4% brighter with the mask on (107.7 to 110.3 of 255; two captures without the mask differ by 0.07), the light the plate
kept off the floor reaching it through the holes.

**Run 4, a plate standing in the sun's path**, seen from above and obliquely: with the mask on, the ground in the
plate's soft shadow, at its foot, brightens where light passes the holes; 14.6% of the pixels change by more than 4 of
255 against 0.02% between two captures without the mask (some of it the plate's own holes in view). The PoC's sky at
noon gives soft shadows here, so no sharp sun disc pattern appears on the ground.

The counters of runs 2-4 match run 1's: every masked draw bound, no stale draws, the destroyed masks' slots freed.
Evidence (git-ignored): `out/i41-test/ev/run01` to `run04` in this worktree, with `analysis.json`, the difference images
and `sheet-run01.png`; the probes `dmask_probe*.lua`, the module `dmask_module.cpp`, the runner `dmrun.py` and
`analyse.py` beside them.

## For phase 2

- Set the mask right before `IMesh::Draw` on the drawing thread, after `Bind`; clear it after the draw, or after
  `Flush` for the buffered dynamic mesh. Draw only the damaged triangles with the mask.
- Check the counters on the Hotloader's own path under `mat_queue_mode 2` first: `drawsMasked` should equal `drawsBound`
  and `setsWithoutDraw` stay 0.
- The exports can be called from any thread for create, update and destroy; rectangles are packed RGBA8.
- The mask is read with the material's sampler: a material sampled with point filtering would give stepped edges.
- A draw of the same part by other code (such as a copy of the player for shadows) carries no mask unless that code
  sets it too.

## Not tested

- A Model Hotloader character: nothing calls the exports until phase 2. The Hotloader's render-thread path is
  established by reading its code and by the runtime's thread-local design, which run 1's queued-rendering step
  confirms from the other side; phase 2's first launch should check the counters on that path.
- The dev branch's and the x86-64 branch's builds; frame generation and VR with a mask; a mask on a translucent (glass)
  material, which the runtime leaves unmasked by design; masks on many parts at once; a sharp sun shadow through holes
  (the PoC's sky gave soft shadows).

## The Release gate

`tools\test.ps1 -Config Release` on the branch: the repository's conventions and every Python test passed (3,064 in
`tools`, 105 in `tools/gmod_mcp`, 40 in `tools/steam`, 29 in `tools/gmapack`); of the 64 C++ tests, `nl_deploy_faults`
failed once ("recovery left the staging folder", a loader deployment fault test; the branch changes no loader code) and
passed alone three times and in a full rerun of the 64, all passing.
