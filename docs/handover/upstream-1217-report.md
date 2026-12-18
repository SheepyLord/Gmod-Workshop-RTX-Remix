# The runtime and upstream dxvk-remix main of 2026-12-17: report (2026-12-17)

The coordinating session's brief of 2026-12-17: catch the runtime up with NVIDIA's `dxvk-remix` `main`, as patches
0093 and 0106 did ([ADR 0218](../decisions/0218-the-runtime-follows-upstream-dxvk-remix-main.md)). Runtime patch 0140
merges NVIDIA's `main` of 2026-12-17 (`58ac72412..17d630c1e`) onto patches 0001-0139, runtime patch 0141 translates the
Remix menu's new texts into the six languages; [ADR 0420](../decisions/0420-the-runtime-merges-upstream-main-of-2026-12-17.md)
records the decisions. Branch `upstream-1217` of this repository; the runtime fork's branch `claude/upstream-main-1217`
on `SheepyLord/dxvk-remix-gmod`. The user approved the merge on 2026-12-17; the coordinating session merges this branch
with three others. This session merged and published nothing in this repository.

## What NVIDIA's update brings

`main` moved from `58ac72412` (2026-11-23, patch 0106) to `17d630c1e` (2026-12-17): 92 commits (167 with merges), 411
files. What reaches a GMod player:

- **Less video memory for ray tracing structures.** Replacement meshes are instanced from one BLAS each
  (REMIX-6647); BLASes are built per geometry flag; large static meshes get their own compacted BLAS (REMIX-6557);
  geometry that changes is kept out of merged BLASes, which each change rebuilt whole (REMIX-6612); the first BLAS
  builds of replacement meshes are spread over frames with a cap on what compaction may hold (REMIX-6671,
  `rtx.blasBuildBudget.*`, on); single-bone skinning is baked into static instances (REMIX-6558); skinned mesh
  templates stay in host memory until a mesh is skinned from them (REMIX-6536); the TLAS is built without the update
  flag; instance, surface and TLAS buffers are freed when the scene is cleared (REMIX-6604) and unused allocations are
  returned (REMIX-6585).
- **A new texture streaming policy** (REMIX-6559): textures are ranked by the pixels they cover, and under heavy memory
  pressure streaming settles instead of swapping in and out. With it, `rtx.texturemanager.limitBudgetByGpuMemory` (on)
  caps the texture budget by the GPU's memory: 512 MiB up to 6 GiB, 1 GiB up to 8 GiB, 2 GiB up to 10, 3 GiB up to 12,
  4 GiB up to 16, 6 GiB up to 24, a quarter above; `rtx.texturemanager.maxResolution` can drop the top mips.
- **Crash and stability fixes:** two VRAM use-after-free bugs; player-model instances freed by a garbage collection in
  the middle of a frame; map-load crashes from replacement graphs that attached before their slots existed
  (REMIX-6630); a resolution or DLSS quality change that made its new render targets before freeing the old ones and
  could leave a grey screen when Ray Reconstruction failed to start on low VRAM (REMIX-6528); G-buffer pipeline
  hitches missed by shader prewarming (REMIX-6511); a clean exit that destroys the device (REMIX-6676); asset packages
  with raw files (REMIX-6607); crash reports held when the handler is missing (REMIX-6645).
- **Picture fixes:** motion vectors reprojected in translated world space, so maps far from the origin smear less
  (REMIX-6587, REMIX-5633 for render-target cameras); parallax occlusion mapping's motion and silhouettes (REMIX-6460,
  REMIX-6700); PSR on misses, behind the view-distance sky blend and on rough transmissive surfaces (REMIX-6708,
  REMIX-6352, REMIX-6355); SHaRC shimmering on thin opaque geometry (REMIX-6118); the sky dimmed behind particles except
  additive ones (REMIX-6474); volumetric environment light over the whole upper hemisphere (REMIX-4683); frame
  generation artifacts (REMIX-6507); eye textures' own motion in the motion vectors (REMIX-6578) and an eye
  reflectivity option (REMIX-6407); the ray cone through raytraced screens (REMIX-6606); RTXDI history kept for an API
  light recreated under the same handle (REMIX-6677); subsurface rays commit alpha-tested hits; blue noise evenly spaced.
- **The automatic graphics preset uses the GPU Vulkan renders on**, not the first GPU (this machine has an AMD
  integrated GPU beside the RTX 5090).
- **Remix API 0.6.14 to 0.7.4** (upstream's line): texture handles, generated mesh handles, texture coordinate bounds,
  API sky layers drawn by a sky compositor, retained lights, config layers, textures from memory and files, resolved
  option reads. On the fork's line this is 0.1000.4 (below).
- **Off by default or not used by GMod:** importance-driven sparse rendering (`rtx.sparseRendering.enableSparseRendering`,
  off), `rtx.skyReprojectDepthBufferedQuads` (off), point instancers on the GPU (USD point instancers; GMod mods have
  none), the USDG converter's rigid mesh splitting, the CI and GPU tests.
- Upstream changed two defaults: `rtx.spatiallyHashedRadianceCache.downscaleFactor` 5 to 4 and
  `maxNumFramesToAccumulate` 10 to 100. No option was removed or renamed; 117 are new. New packman dependencies: the
  USD library `25.11+6b50244d` and RTX IO `0.6.39557084`.

## What changes for our players

- NVIDIA's fixes above: fewer crashes from video memory use-after-free and map loads, a resolution or DLSS change that
  no longer risks a grey screen on a card short of memory, less smearing far from a map's origin, parallax, PSR,
  SHaRC and frame generation fixes, the sky no longer darkened behind sparks and fire. Their VRAM work concerns
  replacement meshes and large static meshes; on gm_construct the PoC measured no difference (see Tests).
- The renderer is destroyed when the game quits. Before, the device leaked at exit ("[n] common device objects were not
  disposed of"); every PoC game session quit normally with the new runtime.
- **Replacement textures follow the card's size** (`rtx.texturemanager.limitBudgetByGpuMemory`, NVIDIA's default, on):
  an 8 GB card's texture budget is 1 GiB instead of about half of its free memory. A big texture pack (Modern House
  RTX ships 3 GB of textures) streams at lower detail there. This is one of the decisions below.
- An API dome light (an add-on's `RemixLight.CreateDome`) goes through NVIDIA's sky compositor: by the code, a dome
  with a texture covers the sky in the Standard and the Enhanced sky and follows the sky brightness, and the Enhanced
  sky's clouds still draw over it; a dome without a texture still draws nothing into the sky, as the PoC showed with
  both runtimes.
- The Remix menu's new texts read in the six languages.
- For add-on authors: the Remix API 0.1000.4 has upstream's texture, retained light, config layer and resolved option
  functions; a 0.1000.3 client keeps its interface, and its `SetConfigVariable` now follows upstream's write path (a
  write before `Startup` is kept).

## The merge

In the fork clone, branch `claude/upstream-main-1217` from 0139's `0da3ed0fc`: a temporary
`git replace --graft 51dde2c63 0165da89b 58ac72412` (0106's squashed commit given upstream's commit as a second parent),
`git merge -X renormalize upstream/main` (merge base `58ac72412`; upstream stores text with LF through `.gitattributes`
since 2026-12-04, and `renormalize` keeps that from conflicting every line), 62 conflicted files with 170 hunks resolved
with zdiff3, the merge squashed onto `0da3ed0fc` and the graft deleted. 96 more files were changed by both sides and
merged by git; the ones whose logic both sides changed were read by hand. Four Opus subagents each resolved one area
(textures; acceleration structures and the scene; GPU layouts and shaders; engine glue) and wrote their decisions;
the API, the options and the sky compositor were resolved here. What each side kept is in
[ADR 0420](../decisions/0420-the-runtime-merges-upstream-main-of-2026-12-17.md) and the patch's message; the parts that
needed a decision:

- **Remix API 0.1000.4.** Upstream 0.7 broke its clients: material and dome textures became `remixapi_TextureHandle`,
  `CreateMesh` ignores the caller's hash, a 0.6 client is refused. The package's modules (the RTX fixes, RTX Water,
  ToPBR) pass paths and hashes and were built against 0.1000.1-0.1000.3, so the fork keeps paths and hashes and takes
  upstream's functions beside them: slots 47-56 after `UpdateMaterial` (456 bytes), upstream's `DestroyTexture` merged
  into the fork's slot 16, struct types 35-37, `"0x<hex>"` naming an upstream texture handle where a path is read, and
  the C++ wrapper's texture setters taking a handle too, so upstream's samples build. `util_remix_api_version.h`
  writes a 0.1000.3 client 376 bytes, a 0.1000.2 client 344 and older ones 328.
- **Options.** `SetConfigVariable` takes upstream's write path (`RtxOptionManager::setValueFromString`): a write made
  before `Startup` is kept, an option that is never saved is written to the derived layer, and an API write is
  serialized with option resolution and the menus by upstream's API write mutex. The fork's rules stay: an empty value
  changes nothing and succeeds (0104), a config file the game cannot read blocks saving (0014). Both sides had added
  the same lock to `graphicsPresetOnChange`: one is kept (a second would have thrown EDEADLK, as 0106's did).
- **API dome lights and the sky.** Upstream removed the dome light's shader arguments and draws API domes into the sky
  through its new compositor; the fork's shaders, NUMOS and the composite read upstream's `skyHostOverride` in their
  place. The fork's persistent and batched domes are fed to the compositor every frame. The composite scales the API
  sky by `rtx.skyBrightness` like the rest of the sky; by the GPU-layout subagent's reading of the fork's shaders, a
  textured dome in the Standard sky's modes 0 and 1 was drawn twice before (the fork's dome path and the sky probe) and
  is drawn once now (not measured: the PoC had no add-on with a textured dome). An older client's dome keeps replacing
  the sky (opacity 1).
- **BLAS, textures, GPU layouts, the engine:** see the ADR.

**Found by the build** and fixed in the same commit:

1. Upstream's new unit tests linked `remix_c.h`'s import declarations against the fork's VR exports (C4273): the fork's
   VR header exports only inside the runtime.
2. A stale `_built_shaders.txt` stamp kept upstream's new shader headers from being generated.
3. The Enhanced sky's cloud motion used `cameraWorldPosToPrevNDC`, which upstream replaced with the translated-world
   form: the opposite side's cloud motion now goes through `cameraTranslatedWorldPosToPrevNDC`.
4. NUMOS's shader keys: upstream's `generateShaderKey` now hashes the uncompressed SPIR-V it is given.
5. Remix's `Camera` grew by upstream's 16 bytes (`previousCameraPositionDelta`): the opposite side's NUMOS camera copies
   the part NUMOS shares.
6. The dome's blend type is the global `BlendType`.
7. `dxvk_imgui.cpp` (the fork's menus and upstream's) exceeded the object format's section limit: `/bigobj`.

**Found by the unit suite:** `RtxOptions.md` differed from the code's text in one option's description (regenerated
from the build), and upstream's config layer test assumed two portal slots where the fork has four (the test now
follows the fork's slots; see Tests).

**A dome light without a texture, checked in the PoC and left as before.** Round 1's sky session made a blue dome with
no texture (`RemixLight.CreateDome` with a colour only) and the sky stayed as it was. Reading upstream's compositor,
which skips a dome without a texture, against the fork's dome shader, which returns 1 for a missing texture, I took it
for a regression, made both places that queue an API dome take it and had the compositor draw it with the shared 1x1
white texture (round 2: the dome then filled the sky in both skies). The same session on the published package
(`poc2a`) showed the dome drawing nothing there either: the fork's dome light arguments became active only when the
dome had a texture (`getDomeLightArgs`, `textureIndex != BINDING_INDEX_INVALID`). The change would have altered the
published behaviour, so it was taken out again; only the corrected comment stays (a dome with opacity 0 or without a
texture draws nothing into the sky). Both changes were folded into the merge commit with git's plumbing, and 0141
rebuilt on it: the fork's branch is `2c90b32f4` (0140) and `ffdd02f37` (0141).

## The menu's new texts (patch 0141)

`i18n/tools/update_strings.py` in the merged tree found 344 texts per language the catalogs lacked (4,322 messages;
`remix.pot` had last been regenerated on 2026-11-30, so the fork's own texts since then were among them): about 300
from the merge (sparse rendering's options and debug views most of all, then the BLAS build budget, the texture budget,
SHaRC's and NRC's primary queries, eye reflectivity) and the reworded descriptions of options both sides had changed.
One Opus agent per language translated them from a JSON list of the texts with their source and option, keeping to
`i18n/glossary/<language>.md` and to the catalog's existing terms, and wrote its result as ASCII JSON from Python (the
lesson of an earlier round, where translations written through the console lost their characters). Each checked its
catalog with the build's own `embed.py` (fonts, printf conversions, duplicates). The helper that applies the JSON
compared printf conversions on every entry, so it refused five plain sentences with a percent sign ("50% of"); the
zh-TW agent found it, and the helper now checks only c-format entries, as `embed.py` does.

In the tree the regenerated `remix.pot` was byte-identical to the one the agents worked from; the applied catalogs are
byte-identical to each agent's checked copy; `update_strings.py --check` passes and `embed.py` reports 4,322 of 4,322
in all six languages. 27 entries per language keep the English text: twenty render target use names that only reach
the log (`bindRT`, `readbackDst`, ...) and seven GPU image names the memory profiler lists among roughly a hundred
untranslated names (French also keeps "Importance", the same word). Every translated text is in the built DLL
(searched for). A cross-check of the six results found option names, line breaks and ImGui IDs carried over; the number
differences it showed are spelled-out numbers written as digits ("six pixels", "twice"). The glossaries gained the
batch's terms (the importance mode, temporal variance and residual, the lean pass, the reveal estimate, the settle fade,
BLAS compaction and admission, UV bounds). The translations are agent-written; the agents named their least settled
terms in their reports (for example zh-TW 修邊紋理 for "trim sheet", ja 簡易 for "lean", ru «трим-шит»).

The zh-TW agent also reported, outside this task, about 190 older zh-TW entries, mostly of the Enhanced sky's menu
(`rtx_numos_ui_fields.inl`, `rtx_numos_ui.cpp`), that use Simplified forms (云 in 135, 后 in 13) and mainland terms
(幀, 屏幕): see Open.

## Tests

- **The runtime's unit suite** (`meson test --suite dxvk`, 117 tests, on the hidden desktop): in the first run 108
  pass, 2 fail as expected (`test_ngx_memory_rr`, `test_ngx_memory_nr`) and 7 fail. 6 of the 7 came from copies of
  27 November's `d3d9.dll` and 5 November's runtime DLLs (the previous USD library among them) that an earlier
  session had left beside the tests in `_CompRelease_x64\tests\rtx\unit`: a test that loads `d3d9.dll` by name, or
  whose runtime takes its dependencies from the test's folder, ran the old runtime. With only the new `d3d9.dll` and
  `libxess.dll` there (the clear-pixel tests' PATH has no XeSS folder; the stale copies are kept in
  `out\up1217\stale-test-dlls` of the main checkout):
  - `test_remix_api_version` passes (a 0.1000.3 client gets 376 bytes, 0.1000.4 456, upstream 0.6/0.7 refused);
  - `test_documentation` passes once `RtxOptions.md` is regenerated from the build (the merged file's description of
    `rtx.forceStaticSceneMotionVectors` lacked a space the code's text has);
  - `test_config_layer_api` (upstream's) passes once its portal check follows the fork's four portal slots: two
    startup writes fill slots 0-3 on the fork, so a third write is the one past the end (`maxRayPortalCount` is 4
    here, 2 upstream);
  - `test_remix_api_scene_lights`, `test_remix_api_texture_gpu` (upstream's) and `test_d3d9_clear_pixels_eager` and
    `_deferred` (the fork's) pass every check and print their result, then end with an access violation in NVIDIA's
    Vulkan driver (`nvoglv64.dll`, reading address -1) while the process exits, after the test destroyed its D3D9
    device. The published runtime runs the same clear-pixel test to exit code 0: it never destroyed the device ("[47]
    common device objects were not disposed of"); the merged runtime destroys it (upstream's clean exit, REMIX-6676).
    In these short tests NGX's asynchronous start-up does not finish while the device lives and runs during the
    teardown (its lines come 1.3-7 s after the teardown begins, even after a 6 s wait). No game session hit it (below).
- **PoC round 1** (package `0.0.0-dev.20261217221826+375c6f5c`, one hold of `out\r10\poc.lock`; evidence
  `out\up1217\poc1` of the main checkout): release QA's `session`, `spawnmenu`, `map-glass` (modern_house: one 357
  round opens the window into pieces in the Jolt debris world) and `spawned-glass` PASS. Every session quit normally,
  and the Remix logs hold the published package's warning kinds only, without "common device objects were not disposed
  of". The sky session saw no change from a dome without a texture (see the dome above).
- **PoC round 2** (`poc2`): gm_construct's water draws (RTX Water's native core, "Lake, calm"); the dome episode above.
- **A against B** (`ab`, `ab2`; A the published package `0.0.0-dev.20261217220901+379a638b`, B this one; gm_construct
  at 4K at the queued-draws lab's view, frames timed 60 s after 60 s, warm-up A, then A B, then B A; the GPU's memory
  sampled every second). Frame medians A 16.18, 16.62, 16.50 ms, B 16.78, 13.61 ms: no clear difference (three of five
  sessions sat at about 60 frames a second). The game process used A 186, 168, 192 % of one core and B 221, 224 %: the
  D3D9 command stream 23-25 % against 28-29 %, each geometry worker 16-21 % against 21-24 %. The machine was 18-61 %
  busy with other work. The GPU's memory in the measured part: A 9.1-9.5 GB, B 9.4-10.0 GB, no difference beyond the
  spread on this map, which has few replacement meshes.
- **The authored mod** (`authored_mod_session.py`, `authored`): the Toolkit-format mod loads 3 materials with 9
  textures, the control mod 1 with 2, and ToPBR takes none of the four authored hashes, as at the 0106 merge.
  **Characters** (`game_rescan_session.py`, `rescan`): both imports give the same asset id, "Game maps looked at
  again" is logged and the counts go from 9 `none`, 19 `waiting` to 3 `none`, 19 `waiting`, 6 `automatic`, as for
  ADR 0263. Both sessions ended with exit code 1 after their checks: their rollback compares the PoC with the field
  install's depot manifests, and the field install is on the public branch now (build 27128702) while the PoC is the
  x86-64 build, so 86 files read as missing. The checks were evaluated again from the evidence with the sessions' own
  functions; the PoC's files were put back without errors. The tools' rollback check wants the PoC's own manifests (a
  tool fix of its own).
- **The dev branch's copy** (build 27327625, refreshed today by ADR 0417's task; `dev`, `dev2`): the map loads, the
  game quits normally, no Lua error is counted, the Remix log holds only the shader-model lines, and the uninstall
  verifies the copy against its manifests (2,861 files, nothing missing or changed). One of the two runs logged the
  portals add-on's `sh_detours.lua:34: attempt to index local 'tr' (a nil value)`, raised in its `util.TraceLine`
  detour when the RTX fixes' map lights traced at map start and the dev build answered nil; the published package's
  run (`dev-published`) and the second run did not. The two packages' Lua is byte-identical (only `native/manifest.json`
  differs, with the runtime's hashes), so this is the dev build's nil traces that `main`'s map-lights fix of today
  handles in the map lights but not in the portals add-on's detour: reported to the user, not this change's.
- **The final package** `0.0.0-dev.20261217231907+49cb920f` (runtime `23a1f20e`, patches 0001-0141; `final`): the PoC's
  release QA `session` PASS; the sky session's dome without a texture leaves both skies as they are, as the published
  runtime does; the dev copy loads gm_construct, quits normally with no error and verifies clean after the uninstall.
  The runs between round 1 and this one used a runtime that differed only in the dome lines, which none of their
  scenes used.
- **Windows Defender**: the round 2 package and the final one, each `.gma` with its 2,426 unpacked files, clean
  ([`av_check.py`](../../tools/av_check.py.md) `--copy --wait 300 --remove-copies`, run from a copy of the tool on the
  overflow drive so its copies stayed off the full system drive; the final `.gma`'s SHA-256 `80b6a541...`).
- **The gate** (`tools\test.ps1 -Config Release`): the first run passed the conventions and CTest (64 of 64) and failed
  one of 2,929 Python tests, for a real reason: `test_lua_guards` wants a verdict for every text option a runtime
  patch declares, and upstream added `rtx.crashReporting.sentryTags`. It is refused to Lua now in the option policy's
  table (the RTX fixes' `lua-guards` patch and its complete test file); the compiled regression shows the policy
  already refused it, so the shipped modules do not change. With it the gate passes: the conventions, CTest 64 of 64,
  2,929 Python tests (15 skipped), "All checks passed."
- **Steam Cloud's `config.cfg`**, which the PoC and the field game share: after the rounds it had lost one line,
  `cl_clanid` (the multiplayer clan tag), when a PoC session wrote its settings back. It was put back from the copy
  taken before round 1. The field game, which someone started at 16:25 (local time) while the last round ran, read the
  file before that and may write it again without the line when it quits.

## Decisions

The user's answers of 2026-12-17, relayed by the coordinating session:

- **The merge:** approved. The coordinating session combines `upstream-1217` with three other branches on an
  integration branch, runs the checks there and pushes; this session merges nothing into `main`.
- **The texture budget:** "Keep the cap, but double them", then, before anything was built: "Nevermind about my
  adjustment of the cap, keep them at NVIDIA's default instead". `rtx.texturemanager.limitBudgetByGpuMemory` stays on
  with NVIDIA's tiers, as built.
- **The runtime fork's branch** `claude/upstream-main-1217` was to be pushed with the merge. The fork clone's `origin`
  is `sambow23/dxvk-remix-gmod`, where the signed-in GitHub account has no write access, and the account had no fork
  of it. At the user's word ("Fork and push"), `sambow23/dxvk-remix-gmod` was forked to `SheepyLord/dxvk-remix-gmod`
  (public, its default branch `gmod-numos3` only), added to the clone as the remote `fork`, and the branch pushed
  there: `2c90b32f4` (0140) and `ffdd02f37` (0141) on `gmod-numos3`'s `c6b48ed1` and the patches 0001-0139 before
  them. The push's 137 new commits carry the user's GitHub noreply address or generic agent identities, and no file
  over 20 MB.

What was put to the user:

- **The texture budget by GPU memory** (`rtx.texturemanager.limitBudgetByGpuMemory`). NVIDIA turned it on with its new
  streaming policy: the budget is still 50 % of the free video memory, now at most 1 GiB on an 8 GB card, 2 GiB on 10,
  3 GiB on 12, 4 GiB on 16, 6 GiB on 24, a quarter above (8 GiB on this RTX 5090). Kept on, small cards hold fewer
  texture mips of big texture packs and run further from their memory limit; turned off in the package's defaults
  (one line in the runtime part's layer), they keep today's budget and rely on the fork's give-way rules (0025, 0026,
  0030), which act only once the driver reports pressure. Recommendation: keep NVIDIA's default, which its policy's
  settling under pressure was made with; nothing changes on cards of 24 GB and more in practice.

## Open

- **The runtime's unit tests that destroy a device crash at process exit** (`test_remix_api_scene_lights`,
  `test_remix_api_texture_gpu`, `test_d3d9_clear_pixels_eager` and `_deferred`): every check passes, then NVIDIA's
  Vulkan driver faults while the process exits, after NGX's start-up ran during the device's teardown. The published
  runtime never destroyed the device, so the same test exited cleanly. Not seen in any game session (every one quit
  normally); upstream's own test runs were not available to compare. A follow-up could have the device wait for NGX's
  start-up before its teardown, or report it upstream with the dumps (`out\up1217\probe\*.dmp` of the main checkout).
- **CPU time:** the game process used 15-30 % more CPU with the new runtime in the A/B (see Tests), mostly the D3D9
  command stream and the geometry workers. Not profiled further.
- **zh-TW's older entries** use Simplified characters and mainland terms in about 190 places, most of them in the
  Enhanced sky's menu (found by the zh-TW agent; outside this task): a translation fix of its own.
- **Seen by the merge's subagents, older than the merge:** the texture purge reschedules the restoring and first-draw
  lists with no mips; a failed texture read stays failed for the session, a transient `CreateFile` failure too; a race
  in the light manager's menu. None was changed here.
- The 32-bit bridge is not built by this project and was not adapted to 0.1000.4; the fork's `fork-touchpoints.md` was
  not updated, as at the earlier merges.
- `AGENTS.md`'s state line and the handover index name this round once it is merged (left to the merging session).
