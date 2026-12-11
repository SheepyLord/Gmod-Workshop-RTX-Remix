# ARC9 camos and an aimed red dot under RTX (2026-12-10)

A task of the coordinating session, from the QoL round of 2026-12-10: its checks of the user's ARC9 loadout in a copy of
the public build found an older fault. With Gunsmith Reloaded's MP5 (`arc9_go_mp5`), the Barska red dot
(`csgo_optic_barska`) and ARC9's flat Desert Tan camo (`camo_arc9_base_flat_deserttan`), the Barska's body was pitch
black when aimed under RTX; with the camo off it was shaded. [ADR 0387](../decisions/0387-arc9-camos-detail-kept-off-under-rtx.md).

Branch `claude/agitated-meninsky-3b744e` (base `c0ce28c0`), merged into `main` and published on 2026-12-11 at the
user's word ("please merge everything that does not require a loader update").

## What was wrong

- ARC9 applies a camo with two material proxies of its own (`CustomCamo`, `Arc9CustomCamoAdvanced`) that set the
  material's `$detail` to the camo's texture at every bind of a part that carries the camo; 85 of Gunsmith Reloaded's
  VMTs (its guns and optics) name `CustomCamo`.
- RTX sessions draw these materials with Source's fixed-function `VertexLitGeneric_DX7`, where `$detail` is one more
  pass that multiplies what is already drawn.
- Only aimed holosights were affected: ARC9 draws a holosight's body a second time with zero alpha to mark where its
  reticle goes (`DoHolosight`), and the ARC9 patch (ADR 0136) has that draw come after the path-traced image. With the
  camo's `$detail` at that draw, the body came out flat black (Barska, EOTech) or flat white (Kobra). With
  `DoHolosight` doing nothing the aimed Barska was shaded; the AK47's iron sights with the camo were fine.
- Whether the material had been computed with `$detail` or without it made no difference; the camo never showed in the
  path-traced image either (the hip view is the same with `$detail` kept off).

## What changed

A second RTX fixes patch, `packages/fixes/.../remixbinary/lua/patcher/addons/cl_arc9_camos.lua` (patch id
`arc9_camos`): after ARC9's camo proxies bind, the variable they set is undefined again, and the first time a bind
left a camo there the material is recomputed once. `rtx_patcher_arc9_camos` (default 1) and `rtx_patcher_arc9` switch it;
`rtx_patcher_arc9_camos_status` reports it. It is a file of its own rather than a section of `cl_arc9.lua` because the
session working on ARC9's gun screens (ADR 0386) was changing `cl_arc9.lua` and its tests at the same time.

Also: `packages/fixes/files.json` (the new file indexed), the render guard's bundled Lua list
(`companion/nativeloader/lua/autorun/_nativeloader_guard.lua` and its `.md`), `tools/tests/test_arc9_camos.py` with
`arc9_camos_harness.lua`, CHANGELOG, ADR 0387, RESEARCH, ROADMAP, AGENTS.md.

## How it was checked

Game runs in a copy of the public build 27128702 (made from the field install, the loader installed; the same copy the
QoL round used), gm_construct, 1920 x 1080, with the QoL round's package q10f (the patch included from a scratch
add-on, `nl_camo_qa`, for `camoB`) and ARC9 and Gunsmith Reloaded from the user's Workshop folder linked in; each run
held `out\r10\poc.lock`. Scripts and evidence in this worktree's git-ignored `out\camo` (`camo_poc.py`,
`poc\camo_diag.lua`, `poc\camo_guard.lua`, `evidence\camoA`, `evidence\camoB`, the crops `camoA-grid1.png`,
`camoB-grid1.png` to `camoB-grid3.png`). Then the package built from the branch's gated commit,
`0.0.0-dev.20261210camo` (2,434 files, digest `7014d01d47ebd5aa`, checked with the gate's `nlctl.exe`), in the same copy
with nothing included by hand (`camoC`, `poc\camo_package.lua`, `camoC-grid.png`): the patcher applied `arc9_camos`
from the deployed fixes.

Mean colour (0-255) of the aimed sight's body (region 860-1060 x 640-860):

| Run, shot | State | Barska | EOTech | Kobra |
|---|---|---|---|---|
| camoA 01-05 | as the player has it | 2.6 | 0.0 | 255.0 |
| camoA 06 | `DoHolosight` doing nothing | 18.8 | | |
| camoB 01 | guard off | 2.6 | | |
| camoB 02 | off, detail remover again (computed without `$detail`) | 2.9 | | |
| camoB 03 | off, recomputed while `$detail` was set | 2.7 | | |
| camoB 05-07, 09 | guard on | 18.9 | 22.7 | 26.8, 35.4 |
| camoB 08, 11 | off again | 2.5 | | 254.8 |
| camoB 12 | on again | 17.8 | | |
| camoC 01-03 | the built package as shipped | 18.4 | 22.5 | 28.1 |
| camoC 04 | the built package, `rtx_patcher_arc9_camos 0` | 3.0 | | |
| camoC 05 | the built package, on again | 19.5 | | |

The AK47 with the camo through its iron sights: 53.8 (camoA), 51.4 (camoB, guard on). At the hip the Barska's mean was
59, 64, 69 with the guard off and 59, 65, 70 on.

`camoA`'s steps 07-14 do not count: the probe's restore of `DoHolosight` left the weapon without one, ARC9's
`PostDrawViewModel` then errored every frame and no holosight was drawn (RESEARCH, "Test pitfalls"); `camoB` repeated
them with the function put back.

`tools\test.ps1 -Config Release` passed on the commit (64 C++ tests; 2,763 Python tests, 14 skipped), run in a
short-path detached worktree (`out\worktrees\camo`) because of long paths in this one.

The harness models GMod's `matproxy` module, ARC9's two camo proxies as they behave, the detail remover and a
fixed-function material; ten scenarios. Mutations of the guard (no undefine, no recompute, no recompute after a switch,
wrapping twice) each fail at least one scenario.

## Not tested

- Multiplayer, other ARC9 packs than Gunsmith Reloaded, ARC9's advanced camo slots in game (the harness covers the
  proxy), other camos than Desert Tan (the flat ones are the same 8 x 8 textures), the x86-64 branch (the patch is Lua).
- Why the detail pass comes out flat black or white in the rasterized zero-alpha draw (not followed into the runtime's
  fixed-function raster path; it does not change the fix).

## Left as it was

- The RTX fixes' detail remover recomputes almost every material once (it treats the error texture `GetTexture`
  answers for an undefined `$detail` as a detail texture): 261 of 269 materials at a gm_construct start. A cost at the
  first use of each material, not a fault; a possible follow-up.
- The copy's ARC9 MP5 has the user's loadout again (Barska, Desert Tan, clock charm): the QoL round's run had left it
  without camo and charm. The AK47 presets ARC9 made in the copy during `camoA` were removed afterwards.
