# Meshes of 32,768 vertices or more under RTX (2026-12-16)

The coordinating session's brief, after the user's Frutiger Aero remaster found that any studio-model mesh of more than
32,767 vertices was invisible in RTX starts, stock and remastered: find and fix, in the RTX package, why such a mesh
never reaches RTX Remix; repro on the PoC with the user's map gm_frutiger_aero and the stock package.

Branch `claude/epic-sanderson-71c639` from `main` `fd7086fc` (worked in the session's worktree; the gate in
`out\worktrees\bm`). Package only: the RTX fixes' client module, both builds, through a twenty-fourth native patch.
[ADR 0400](../decisions/0400-rigid-model-groups-of-32768-vertices-or-more-drawn-on-the-hardware-path.md). Merged into
`main` by fast-forward and published on 2026-12-16, at the user's word ("Merge and publish").

## What was wrong

- The RTX package draws studio models with `mat_softwareskin 1`, and Source's software draw refuses a group (one
  material's geometry in one compiled strip group) of 32,768 vertices or more: `R_StudioDrawDynamicMesh` warns and
  returns nothing ([RESEARCH.md](../RESEARCH.md#oversized-airi-skinning-groups-item-24)). That is the limit, not a
  16-bit count in the runtime: Remix draws 62,049-vertex groups (ADR 0053's Airi) when it gets them.
- [ADR 0053](../decisions/0053-oversized-hardware-skinning.md) draws such a group, when it is flagged hardware-skinned
  and has no flexes, on the engine's hardware branch in a scope that borrows and puts back the renderer's state. It
  asks first for a certificate the module makes from the compiled VTX at mesh creation: every strip's own bone-state
  changes must cover the palette slots its vertices use.
- The certificate refused any vertex that names no bone, and studiomdl writes a `$staticprop`'s vertices that way (one
  bone, `static_prop`; strips with no bone and no bone-state change). So every oversized group of a one-bone model was
  certified incomplete and skipped, in every start, as a map's prop and as a client-side copy.

The map's oversized groups, read with the new [`tools/qa/oversized_groups.py`](../../tools/qa/oversized_groups.py.md):

| Model | Bones | Group | Vertices | Published module | Patched |
|---|---:|---|---:|---|---|
| `sphere.mdl` (the globe, `prop_dynamic_override` `earth`) | 1 | `gaia` | 38,095 | certificate `complete=0`, skipped | drawn |
| `incline0.mdl` (escalators, static props) | 1 | `kiln` | 34,257 | skipped | drawn |
| `incline1.mdl` | 1 | `kiln` | 34,297 | skipped | drawn |
| `atlas_arms1.mdl` (the sculpture's arms, static) | 1 | `kiln` | 55,903 | skipped | drawn |
| `swim_tidal.mdl` (fish, `prop_dynamic`) | 61 | `animal_blue` | 32,810 | `complete=1`, drawn | drawn |
| `swim_coral.mdl` | 97 | `animal_blue` | 37,764 | drawn | drawn |
| `swim_silk.mdl` | 61 | `animal_koi` | 48,355 | drawn | drawn |

**The fish schools were not missing in these runs.** Their groups have several bones and complete palettes; the module
certifies them when the model's hardware data is built again by its model reload after a map's start (`cl_rtx.lua`,
`InitPostEntity` and a second), and from then on draws them through the scope (`Scoped HW safety draw: vertices=37764
bones=97 ...`). In the stock runs the tidal, coral and koi schools show in their views and the koi copy shows in open
air. Before that reload no group has a certificate: the eight `Skipping oversized HW mesh without safe draw state`
lines every session prints come from then. The verified multiplayer start skips the reload, so there they stay
skipped (ADR 0053's limit, unchanged).

## The fix

The fixes' twenty-fourth native patch,
[rigid-groups](../../packages/fixes/licenses/oversized-skinning/rigid-groups/README.md) (source tree `a882f07b` to
`f7570aba`):

- A model of one bone has no palette: the scope's hardware draw sets that bone's matrix as world matrix 0 before every
  strip, with vertex blending off, and the inner hook already uploaded it for an automatic draw of a one-bone model.
  The draw now asks for a certificate only for a model of several bones (`NeedsPaletteCertificate`), so a one-bone
  model's oversized group is drawn, also when its hardware data was built before the module loaded.
- The certificate takes a vertex of no bone in a one-bone model (`VertexBonesUsable`); in a model of several bones every
  vertex must still name one to three.
- Everything else of the scope is ADR 0053's, unchanged.

Built with `tools\ci\build_modules.ps1 -Only fixes,fixes-classic` from the recorded tree and imported into the fixes
part: `gmcl_RTXFixesBinary_win64.dll` 1,945,088 bytes `67652539...`, `gmcl_RTXFixesBinaryMain_win64.dll` 1,937,408 bytes
`782aca23...`.

## Evidence

The PoC (x86-64 branch) and, for run 06, the dev branch's copy: 1920x1080 on the hidden desktop, `out\r10\poc.lock`
held, the map mounted as a folder add-on, the remaster's own package not deployed, `r_hwskin_debug 1`, and one probe
touring the same views (`setpos`, a pinned `CalcView`), then client-side copies in open air. The evidence is kept in
the main checkout's `out\big-meshes` (screenshots, console logs, the composites `before-after.jpg`,
`same-session-globe.jpg` and `dev-branch-globe.jpg`).

| Run | Package | What it shows |
|---|---|---|
| 01-stock | published `0.0.0-dev.20261214224300+e3f41b16` | The globe's armillary frame empty; the four rigid groups `complete=0`; the fish drawn |
| 02-fix | this branch's `0.0.0-dev.20261216bm1` | The globe, the escalators' bodies, the sculpture's arms and the copies of globe and escalator drawn; all seven certificates `complete=1`; `Scoped HW safety draw: vertices=38095 bones=1`, `55903`, `34297`, `34257` |
| 03-stock | published, the same views as 02 | Like-for-like before: none of the four rigid groups |
| 04-stock-glass | published | The garden walkway's glass (below) |
| 05-diag-ab | a diagnostic build, not shipped | One session: the globe drawn, gone and drawn again as a console switch of that build turned the new rule on, off and on |
| 06-dev-fix | this branch's, on the dev branch's copy (build 27072695 of 2026-12-02) | The classic module (`gmcl_RTXFixesBinaryMain`) loaded; the same certificates `complete=1` and scoped draws of the four rigid groups; the globe and the copies shown; no Lua error; the copy verified vanilla after the uninstall (2,870 files) |

The diagnostic build (run 05) had a console variable added in its build folder only, never in the patch, so one
session could show the rule's effect without the sessions' differences of weather and time.

## The garden walkway's glass

In run 02 the walkway's translucent `glass` panels (an `UnlitGeneric`, `$translucent 1`) were clear, as in the
original game, where every stock run and the remaster's stock reference shot show them black. Checked, not caused by
this change: in run 05 the glass was black at the first view with the new rule on and clear at the later views with
it off and on again; in run 04 (stock) a client-side fish copy drawn through the same hardware scope every frame left
it black. The panels' look under stock RTX changes within a session for a reason not found here (in the remaster's
final shots they are clear).

## Tests

- [test_rigid_groups.py](../../tools/tests/test_rigid_groups.py.md): the patch's place and tree, its complete files
  against both sides of the patch, both places using the policy, and the SDK-free regression
  `rigid_groups_test.cpp` (MSVC, `PASS rigid groups`).
- [test_oversized_groups.py](../../tools/tests/test_oversized_groups.py.md): the QA tool on synthetic models.
- `test_ci_tools.py`: the twenty-four patches replayed give the recorded tree, and niknaks-fallback's tree before the
  twenty-fourth (with `NL_FIXES_CLONE` set to the fork's clone).
- The gate: `tools\test.ps1 -Config Release` in `out\worktrees\bm`.

## Before the upload ([ADR 0399](../decisions/0399-releases-checked-on-the-dev-branch-and-scanned-whole.md))

- Windows Defender: the package built from the branch (`tools\build_package.py --require-nlctl`,
  `0.0.0-dev.20261216203307+82a23ae0`, 2,411 files, 3,509,217,070 bytes, checked with the gate's `nlctl`) and the 2,413
  files `tools\av_check.py --copy --wait 300` unpacked from it: clean, 2026-12-16.
- The dev branch: run 06 above (the copy's age under Not tested).

## Not tested

- The dev branch's current build: the copy is build 27072695 of 2026-12-02, and Steam's app info names 27327625
  (2026-12-11) for the dev branch, so run 06 shows the dev branch of early December. Only a Steam install switched to
  the dev branch can fetch the newer build, which is the user's to do.
- The default (public) branch's copy (build 27128702, the public branch's current build): the dev branch runs the same
  classic module line, checked in run 06.
- Other maps and characters with one-bone oversized groups; a multiplayer start.
- Frame times: none measured (the hardware path draws a rigid group from its static buffer, where the software path
  would have rewritten its vertices each frame).

## For the user

- **The Frutiger Aero remaster's add-on draws the globe and the escalator and sculpture meshes again itself**
  (`frartx_bigmeshes`, `cl_skybox.lua`'s `M.BuildBigMeshes`, `tools/gen_bigmesh.py`): with this module they would be
  drawn twice, so those copies should go when the remaster is next built.
- The map skill's lesson now says the package draws these groups and points at the QA tool.
