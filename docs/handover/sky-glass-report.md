# The Enhanced ground through window glass (2026-12-01)

The user's report of 2026-12-01, from their field game: "In
https://steamcommunity.com/sharedfiles/filedetails/?id=3849340171, field game, no horizon disabled, horizon below
part has render error when reviewed through window". Their screenshot: an interior room looking out of a double sash
window; above the horizon the sky, clouds and the Moon look right through the glass; below it, through the lower
panes, the ground is a dark grey and black blotchy surface under a hard line at the horizon.

Branch `sky-glass` (worktree `out/worktrees/skyglass`), runtime patch 0135 (`51d278fbd` on the fork's
`claude/sky-glass`), [ADR 0300](../decisions/0300-the-enhanced-ground-seen-through-glass.md). Committed on `main` as
`31aa6277` at the user's word "Merge and publish" (2026-12-01) and published as
`0.0.0-dev.20261202031300+684a6c72` (Workshop item 3829070317).

## The map

Item 3849340171 is **Atmospheric House RTX** (Steam's public details lookup names it), the project's own remaster of
Atmospheric House [Beta] (Workshop 2842137749, map `atmospherichouse`; its sources on the fixes fork's local branch
`claude/athouse-rtx`). Its
window panes are Remix's clear thin glass with a faint film (`tools/glass_layers.py` there); `ahrtx_window_glass 0`
leaves them out, an open window. The house stands in a void: the original closed every window with a black panel,
which the remaster leaves out so the RTX sky shows.

Nothing was downloaded. The PoC got the field's own RTX package (copied from the field's Workshop folder,
`0.0.0-dev.20261202015459+5d5b27a2`, runtime 0134, `d3d9.dll` `afd07ca7`), the remaster's `.gma` (the same bytes as
the field's item) and the map, copied from the remaster's extracted Workshop add-on into a folder add-on, through
`poc_session.py install --allow-local` twice.

## How it was tested

A copy of the Enhanced sky's capture harness (`out/sky2/capture/sky_capture.py` and its probe, in the worktree's
`out/sky-glass/capture`, its lock pointed at the shared `out/r10/poc.lock`): one PoC launch per scene file, the camera
held in the ground floor's corridor at (1160, 560, 132) looking at its window (yaw 36, pitch 3 and 14, field of view
55), 13:00, partly cloudy, 1920x1080, frame generation off. Each scene sets its console variables (the sky, No
horizon, the glass) and its Remix options again.

## Where the fault is

`out/sky-glass/diag1` (the field's package; the left lower pane, its mean colour and 5th-95th percentiles):

| Scene | Lower pane |
|---|---|
| d1, glass | (162, 158, 151), 102-201: the blotches |
| d2, glass, the reflection cloud dome off (`rtx.atmosphere.numos.cloudSecondaryLutEnable False`) | (194, 191, 184), 195-197, even; the sky in the glass loses its clouds too |
| d3, glass, the ground level fixed under the floor (`groundLevelAuto False`, `groundLevelWorldUnits 0`) | (195, 191, 183), 196-198, even |
| d4, open, the ground level under the floor | (202, 197, 189), 203-204, even |
| d5, open, the library's own ground level | (103, 113, 129), even: the ground at the eye under a cloud's shadow |
| d6, glass, No horizon | the opposite side's clouds below the horizon, as ADR 0272 draws them |
| d7 / d8, Standard, glass / open | (65, 71, 75) dark / (158, 175, 177) light cyan |

- **The blotches are the reflection cloud dome.** With it off they go, and nothing else changes below the horizon.
- **The dome holds clouds there because the ground level is the roof.** The library measures its ground level with
  probes straight down from 4 km above the camera; in a house in a void every hit is the roof, so indoors the camera is
  below it. The sky then puts its ground at the eye, and the cloud frame's planet surface lies above the camera: the
  dome's march for a downward direction does not stop at the planet and finds the deck on its far side. With the
  ground level under the floor the dome's lower half is clear and glass and open agree.
- **Only the glass path drew them.** A camera ray below the horizon gets its clouds in the composite, clipped at the
  ground's distance (`numosCloudDepthVisibility`). A ray through glass or from a mirror gets its ground in the G-buffer
  (`numosPsrSky`, patch 0120), which laid the dome over the ground whole.
- No horizon is not affected (it reads the dome upward, at the antipode). The Standard sky has its own lower half
  through glass (its dome's horizon row smeared downward, by design); not changed.

## The fix: runtime patch 0135

- `numos_ground_clouds.h` (fork, plain floats, shared by the shader and the test): the dome's share over the ground.
  A cloud layer counts where its base lies below the ray's origin and its top above the ground (heights in the cloud
  frame), faded across 50 m; nothing counts while the ground lies at the origin.
- `numos_psr_sky.slangh` samples the dome only where the share is above zero and lays that share of it over the
  ground. A camera below the decks, every ordinary view, sees the ground through glass as through an open window; a
  camera above a deck, or in a ground fog sheet of the Enhanced editor's second layer, still sees the clouds below it.
- Tests: the fork's `test_numos_ground_clouds.cpp` (registered in its meson suite), built and run by this
  repository's gate through `tools/tests/test_runtime_ground_clouds.py`, which also checks the patch and the shader
  the series leaves; the fork's `test_enhanced_sky` still passes.
- Build: `runtime\build_runtime.ps1` verified patches 0001-0135 and imported `d3d9.dll` 593,120,256 bytes, SHA-256
  `5a0b46470a8b15c5a2f33f61ddd12ad71e1d6d4d8d6070a5900531eb73d0a199`; the fork's `test_numos_ground_clouds` and
  `test_enhanced_sky` pass in `_CompRelease_x64`.
- Gate: `tools\test.ps1 -Config Release` in the worktree: conventions, 35 of 35 CTests and 2,401 Python tests
  (3 skipped) passed.

## Before and after

The same scenes and views in two launches (`out/sky-glass/before`: the field's package, runtime 0134;
`out/sky-glass/after`: the branch's package `0.0.0-dev.20261202024306+cdafa83d` built with `tools/build_package.py`,
runtime 0135, `d3d9.dll` `5a0b4647`); the left lower pane's mean colour and the spread of its brightness between the
5th and 95th percentiles:

| Scene | Before | After |
|---|---|---|
| Through the glass (the reported view) | (161, 157, 149), spread 99: the blotches | (196, 192, 184), spread 2 |
| Open window | (201, 196, 188), 1 | (201, 196, 188), 1 |
| Glass, ground level under the floor | (196, 192, 184), 2 | (197, 193, 185), 2 |
| Open, ground level under the floor | (201, 196, 188), 1 | (203, 198, 190), 1 |
| Glass, No horizon | (156, 174, 191), 27 | (155, 173, 189), 27 |
| Glass, Standard | (67, 73, 77), 66 | (56, 64, 70), 73 |

Through the glass the ground now matches the open window, darker by the glass's own film and reflection (2.5 %).
The other rows change no more than the clouds drift between launches (Standard's lower pane follows the clouds at
its horizon). Sheets in the worktree's `out/sky-glass`: `headline.jpg` (before and after through the glass, and the
open window), `before-after-win.jpg` (every row), `before-after-low.jpg` (looking further down; its pane numbers
measure a patch of the frame, the pictures are what counts). The PoC was put back as it was found: no loader, no
`config.json`, the map folder removed; the six remaster add-ons other sessions left in it were not touched.

The diagnosis set (`out/sky-glass/diag1`) and the first look round the corridor (`out/sky-glass/explore1`) were taken
with the field's package. Scripts: `out/sky-glass/setup_poc.py` (the PoC install, `--config <gma>`, `--undo`, under
the shared lock), `out/sky-glass/capture` (the harness copy), `pair.json`, `diag.json`, `compose_pair.py`.

## The ground's colour

After the glass fix the user asked to fix the flat ground seen through the windows. Measured first: the open window
with the library's ground level (the roof, the plain at the eye) and with a level under the floor differ by a mean
absolute 1.0 to 1.5 levels of 255 (`before` and `after` sets, two views each), so the level was not the cause: from
eye height the visible plain lies within a few hundred metres and takes the cloud shadow under the eye, one colour.
Asked what the windows should show instead, the user chose a natural ground colour; shown five candidates, they asked
for a colour near the sky's with a setting to adjust it, then "Merge and publish": committed on `main` as `e1ba7737`
and published as `0.0.0-dev.20261202060449+892f977a` (Workshop item 3829070317).

- **Runtime patch 0136** (`1ccf67d50` on the fork's `claude/sky-glass`): `rtx.atmosphere.numos.groundColor` (three
  channels, linear albedo, each held to 0 to 1) colours the plain in the composite and on PSR misses through
  `NumosNightArgs::groundAlbedo` (112 bytes) in place of the library's grey `groundAlbedo`, which still lights the air
  and cloud bases. Default 0.16, 0.21, 0.28: the grey plain's light over gm_flatgrass scaled to the colour of the sky
  just above the horizon in the same picture. `RtxOptions.md` and `docs/RemixNumosAPI.md` list it; the fork's
  `test_enhanced_sky` checks the layout, the default and the clamp, `test_documentation` the options table, and this
  repository's `tools/tests/test_runtime_ground_colour.py` the patch and the shaders the series leaves.
- **The setting:** **Ground colour** in the Enhanced sky editor's Light and mist section (RTX Remix tab, Sky and
  weather, Enhanced sky editor), the editor's colour picker and RGB box, saved as `nativeloader_sky_style_ground_color`
  and sent with the other Light and mist settings; its label and help in the six languages
  (`python tools\companion_i18n.py check` passes). `tools/tests/test_companion_sky.py` checks that the default reaches
  the runtime, that a player's colour replaces it and survives a weather change, and that an invalid one falls back.
- **The candidates** (PoC, the runtime option set live): `out/sky-glass/colour-edge-sheet.jpg` (gm_flatgrass from
  510 m above its edge, noon and a low sun) and `colour-house-sheet.jpg` (the corridor window): grey 0.3, grassland
  0.14, 0.16, 0.08 (built first as the default), meadow 0.08, 0.13, 0.045, dry field 0.24, 0.21, 0.13, earth 0.17,
  0.13, 0.09. Then `nearsky-edge-sheet.jpg`: 0.16, 0.21, 0.28 and a lighter and a darker variant; the plain meets the
  horizon in the sky's own colour and the horizon line softens.
- **PoC notes:** another session's driver (realistic ragdoll joints) took the PoC between these launches and
  uninstalled the loader when it finished; the capture harness copy now re-applies its own install inside the lock
  (`--setup <gma>`, `out/sky-glass/setup_poc.py`). The first launch after a new runtime build drew its first scene
  black (shaders compiling); that set was taken again (`colour-house2`).

- **The final check** (PoC, the branch's package `0.0.0-dev.20261202054455+6d5ac513`, runtime `691cdce6`): over
  gm_flatgrass the setting's default, a red set through `nativeloader_sky_style_ground_color` and the default again
  (the plain's lower third (116, 129, 139), (178, 96, 95), (113, 126, 136); `out/sky-glass/final-edge-sheet.jpg`);
  Atmospheric House's window through the glass (165, 178, 186) and open (170, 182, 190), beside the reported view's
  blotches (161, 157, 149) with a spread of 99 (`final-house-headline.jpg`). The PoC was put back as it was found.
- **Build:** `build_runtime.ps1` verified patches 0001-0136 and imported `d3d9.dll` 593,150,464 bytes, SHA-256
  `691cdce6b5c199169555f549f68b5435ac600ed5921c444e37ba92c2825a7be3`; the fork's `test_enhanced_sky`,
  `test_numos_ground_clouds` and `test_documentation` pass. The package build here ran without its `nlctl` check:
  from this worktree one Half-Life 2 texture's work path passes 260 characters, which this checkout's `nlctl` cannot
  read (it reports "a link or reparse point"); the publish builds from the main checkout's shorter path.

## Open

- **The ground level under a roof** (resolved below, "The ground's colour"). On maps like this one the camera
  indoors stays below the library's ground level, so the plain below the horizon lies at the eye. Measured
  afterwards, that changes nothing visible: with the level under the floor (d3, d4; a3, a4) the windows show the
  same flat colour (mean absolute difference 1.0 to 1.5 levels of 255). The flat colour is the plain itself.
- Indirect light from below the horizon still takes the dome over the library's own ground (`evalSkyRadiance` for
  diffuse rays): light, not a picture, left as it is.
- **One start-up crash** in the "before" series: 0xC0000005, a read of address 0 in `d3d9.dll` at `+0x459b74` (the
  field's runtime 0134), 7 s after launch, with the runtime build and a field game running; the next launches of the
  same package started. Its dump is in `out/sky-glass/before-crashed/poc/pair/crash-reports`.
