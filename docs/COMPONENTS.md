# Components

Surface Material (PBR) v2 (2027-01-02, [ADR 0796](decisions/0796-surface-pbr-v2-source-fidelity-and-full-channels.md),
[ADR 0797](decisions/0797-uv-island-segmentation-and-sub-region-rules.md),
[ADR 0798](decisions/0798-cross-gpu-directml-dinov2-surface-pbr-engine.md)) adds the fixes' patch #35
[`packages/fixes/licenses/oversized-skinning/surface-pbr-v2`](../packages/fixes/licenses/oversized-skinning/surface-pbr-v2/README.md)
(`surface_uv.h`, `surface_regions.h`, `surface_gpu.h`, `tests/surface_pbr_v2_test.cpp`), the MIT cross-GPU DirectML
inference bridge [`gpu_pbr/`](../gpu_pbr/README.md) (`rtx_surface_gpu.dll`, headers vendored in
`third_party/onnxruntime/`), the DINOv2-ViT-B/14-reg multi-head training and FP16 ONNX export pipeline in
[`tools/surface_net_v2`](../tools/surface_net_v2/README.md), and its C++ regression gate
[`test_surface_pbr_v2.py`](../tools/tests/test_surface_pbr_v2.py.md).

The [renderer controller](../companion/nativeloader/lua/autorun/client/nativeloader_renderer.lua.md)
connects the two spawn-menu panels to the [engine guard](../engine_guard/README.md). The runtime
owns the frame boundary, depth and motion inputs, and the session preference. The
[studio lighting patch](../packages/fixes/licenses/oversized-skinning/raster-lighting/README.md)
lets Source light its props during those frames. [ADR 0597](decisions/0597-in-game-renderer-switch.md).
Every part of the switch is in [the table below](#the-live-renderer-switch-2026-12-28).

The compatibility round of 2026-12-29 (GitHub issues 65, 67, 68 and 71) adds
[`engine_guard/world_batches.*`](../engine_guard/README.md) (a map's surfaces in as many parts as the engine's index buffer
needs, [ADR 0662](decisions/0662-every-surface-of-a-map-is-drawn.md)), `engine_guard/source_material.*` with
`rtxmaterial_api.h` (what a material says about its tint and a pupil,
[ADR 0658](decisions/0658-the-material-says-what-a-tint-is-for.md)), the
[runtime patches 0252 and 0253](../runtime/README.md) (the asking side of it, the size of irises, and when a frame's first
camera is the 3D sky's, [ADR 0659](decisions/0659-a-second-camera-is-no-sign-of-a-3d-sky.md)) and a rule of the
[render guard](../companion/nativeloader/lua/autorun/_nativeloader_guard.lua.md) for the Sobel shader. Its gate test is
[`test_source_material_api.py`](../tools/tests/test_source_material_api.py.md).

The night-sky [calibration tool](../tools/sky/calibrate_enhanced_night.py.md) measures the packaged
galaxy band and NUMOS's Gaia background in the same linear-light units. The Enhanced runtime shares
Standard's cached image textures and uses that calibration for the editor. [Task NR report](handover/sky-enhanced-NR-report.md)

The runtime's Alt+X developer and graphics menus edit the live Enhanced sky options used by the companion.
The developer Weather presets window selects a built-in weather in memory. [Runtime menu](handover/sky-enhanced-M-report.md)

The [Enhanced sky editor](../companion/nativeloader/lua/nativeloader/enhanced_editor.lua.md) owns the look schema,
archived controls and named JSON files. Its [Derma page](../companion/nativeloader/lua/nativeloader/enhanced_editor_panel.lua.md)
uses the [four extra library looks](../companion/nativeloader/lua/nativeloader/enhanced_builtin_looks.lua.md).
The same file holds the five E2 looks after those four. The editor's lamp-glow switch overrides the mode table's
enable flag while the table supplies each level's limits.

For the Enhanced RTX sky the companion's [controller](../companion/nativeloader/lua/nativeloader/enhanced_sky.lua.md)
maps the Sky page to NUMOS. Its [weather tables](../companion/nativeloader/lua/nativeloader/enhanced_weather.lua.md)
hold the twelve GMod looks and their library starting values.

The [runtime part](../packages/runtime/README.md) owns the Enhanced sky shaders, night data and notices.
The release collector takes them from the same tagged install as the DLL. [Collector](../tools/ci/collect_runtime.py.md)

Q3b private fixtures add [acknowledged controller typing](../companion/tests/vr_fixture_typing.lua.md) and actual RenderScene temporal observers. They neither set tested values nor mutate camera ownership. Their offline cases cover omitted key acknowledgement, opaque CalcView dispatch, frame de-duplication and observer restoration; none ships in the package.

Q3b adds the private [combined functional clock](../companion/tests/vr_combined_clock.lua.md): Source-time pose/action replay for the complete functional sequence, raw native timestamps retained, deliberate menu pauses handled separately, and exact API restoration. Full-rate temporal probes never use it. Its injected-stall regression is in `tools/tests/vr_combined_clock_cases.lua`. No helper code ships.

Q3's private `companion/tests/vr_cachecpu_session.py` / `vr_cachecpu_probe.lua` reuse the production
session driver for stationary balanced cached/uncached blocks. Whole game-thread CPU/cycle intervals
exclude block edges; resolver counts and beginning/end server health are retained. No code ships.

Q3's [capture queue](../tools/vr_capture_queue.lua.md) is embedded in private generated probes by
`tools/vr_session.py`; it waits for new visible sources to paint and prevents same-frame request
overwrite. Its injected-clock Lua regression lives under `tools/tests/`. No queue code ships in the
package; the production manager's repaint-on-bind correction does.

Q's independent VR review adds private combined-review client/server probes and a fail-closed reducer
under `companion/tests/vr_combined_review*`; the production driver still owns preparation, locks,
captures and rollback. Logical overlay roles retain canvases while native handles retire after hiding;
21 roles use at most 32 native handles and 16 pending source requests per render drain. These probes
and the read-only clock helper never enter the package.
The queued-draws fix (2026-11-12, [ADR 0192](decisions/0192-the-fixes-never-read-a-queued-draws-renderable.md))
adds the fixes' tenth native patch under `packages/fixes/licenses/oversized-skinning/queued-draws` (its corresponding
source and the SDK-free `studio_draw_policy_test.cpp`), the gate's [`test_queued_draws.py`](../tools/tests/test_queued_draws.py.md),
and under `tools/qa` the [PoC session driver](../tools/qa/queued_draws_session.py.md) with its
[client probe](../tools/qa/queued_draws_probe.lua.md) and [server script](../tools/qa/queued_draws_server.lua.md).
The queue check (2026-11-19, [ADR 0247](decisions/0247-queued-render-calls-checked-before-the-game-leaves-threaded-rendering.md))
adds `engine_guard/queue_check.*` (see [engine_guard](../engine_guard/README.md)) and under `tools/qa` its
[PoC session driver](../tools/qa/queue_check_session.py.md): a test session launched with `-nl_queue_check_test` and a
plain one, each changing level and disconnecting. The run check (2026-11-21,
[ADR 0254](decisions/0254-queued-render-calls-checked-again-while-the-game-runs-them.md)) adds `engine_guard/run_check.*`
and `tests/test_run_check.cpp`, and under `tools/qa` the driver's busy kind with its
[server script](../tools/qa/queue_busy_server.lua.md).
The queue flush and the target check (2026-11-23,
[ADR 0261](decisions/0261-queued-render-calls-run-before-the-map-exit-cleanup.md)) add `engine_guard/target_check.*`
(which queued calls act on a material variable, and whether that variable is still one of its material) and
`tests/test_target_check.cpp`; `queue_check.*` gains the queued context's own flush (`find_flush`, `flush`,
`nlengineguard.RunQueuedRenderCalls()`), which the RTX fixes' `ShutDown` hook calls before their map-exit cleanup, and
the run check's log written as events happen. Under `tools/qa` the driver gains the `stale` and `stale-net` kinds with
their [client Lua](../tools/qa/queue_stale_client.lua.md); under `tools/tests` `test_texture_cleanup_flush.py` ran the
fixes' hook in its LuaJIT harness, replaced by [`test_cleanup_drain.py`](../tools/tests/test_cleanup_drain.py.md) when
the drain moved into the fixes' module (ADR 0262).
The cleanup's own drain (2026-11-23,
[ADR 0262](decisions/0262-the-texture-cleanup-runs-the-queued-render-calls-itself.md)) adds the fixes' sixteenth native
patch [cleanup-drain](../packages/fixes/licenses/oversized-skinning/cleanup-drain/README.md) (the texture cleanup asks
the engine guard's exported flush before it uncaches, whoever calls it) and under `tools/qa` the driver's `midgame` and
`midgame-console` kinds with their [client Lua](../tools/qa/queue_midgame_client.lua.md).
The matrix stack guard (2026-12-01,
[ADR 0292](decisions/0292-a-render-matrix-pop-that-would-empty-its-stack-is-refused.md)) adds `engine_guard/matrix_guard.*`
(a render matrix pop that would empty its stack refused, the field crash at the player model selector) and
`tests/test_matrix_guard.cpp`.
A re-import looks at the model's folder again (2026-11-24,
[ADR 0263](decisions/0263-a-re-import-looks-at-the-models-folder-again.md)): the fixes' seventeenth native patch
[game-rescan](../packages/fixes/licenses/oversized-skinning/game-rescan/README.md) (`ToPBR.RescanGameSource`, called by
the fixes' Lua on the Model Hotloader's `MMDHL.Imported`), under `tools/tests`
[`test_game_rescan.py`](../tools/tests/test_game_rescan.py.md), and under `tools/qa`
[`game_rescan_session.py`](../tools/qa/game_rescan_session.py.md) with its [client probe](../tools/qa/game_rescan_probe.lua.md)
(a game-rip character imported without its maps, then again with them, in the PoC). The MMD animation player's debug
windows ([ADR 0264](decisions/0264-hide-the-debug-windows-and-stay-in-debug-mode.md)) add the `debug_windows` check to
[`mmd_player_session.py`](../tools/qa/mmd_player_session.py.md) (`--debug-windows`).

R20-A adds `loader/proxy/loader_release.h` / `.cpp` (bounded published-release record and native
runtime ownership checks), `loader/proxy/ui/menu_choices.lua` (bounded local menu preferences),
and `loader/proxy/tests/test_loader_release.cpp`. The ordinary companion resource
`companion/nativeloader/resource/loader-release.json` is shared with older-loader in-game reminders.
`tools/tests/loader_update_harness.lua` and `menu_choices_harness.lua`, plus the existing menu JS
harness, cover trust, version ordering, choices, lifecycle and server routes.
R20-B adds the client [startup hint consumer](../companion/nativeloader/lua/autorun/client/nativeloader_upscaling_hint.lua.md),
its [Lua lifecycle/decision harness](../tools/tests/companion_qol_harness.lua.md) and
[Python test runner](../tools/tests/test_companion_qol.py.md) in `tools/tests`. The consumer reads
`RemixConfig.GetUpscalingState()` (the fixes' sixth native patch over runtime patch 0040,
[ADR 0123](decisions/0123-live-upscaling-readback.md)) and stays silent with an older runtime. The existing defaults
autorun owns the sky's one-time old-default migration, before the sky creates its callbacks.
R20-C's `tools/prepare_blood_particles.py` authors opacity DDSs/materials for the original procedural
droplet and mist. Its PNG codec, safe output paths and final indexed coverage are checked by
`tools/tests/test_r20_blood.py`; normal package builds use the stored assets and need no encoder.

R20-C adds `toolgun-screen` and `blood-overhaul-rtx` package inputs (see their part READMEs), and
`tools/prepare_blood.py` for provenance filtering and original procedural particle textures. The
companion's `!nativeloader_blood.lua` bootstrap guards duplicate standalone initialization;
`blood_core.lua`, `blood_budget.lua` and `blood_impacts.lua` own the bounded client effects;
`nativeloader_blood_menu.lua` supplies the translated RTX panel. `tools/tests/r20_blood_harness.lua`
executes these controllers. The screen's original thirteen-language modules remain unchanged.

R14-H splits the companion's guide into its window ([`nativeloader_guide.lua`](../companion/nativeloader/lua/autorun/client/nativeloader_guide.lua.md))
and its pages ([`guide_pages.lua`](../companion/nativeloader/lua/nativeloader/guide_pages.lua.md)). The
guide's pictures are made by [`tools/guide_annotate.py`](../tools/guide_annotate.py.md) from the spec
`tools/guide_pictures.json` and captures of [`tools/qa/guide_shots.lua`](../tools/qa/guide_shots.lua.md);
[`tools/tests/test_companion_guide.py`](../tools/tests/test_companion_guide.py.md) with its
[harness](../tools/tests/companion_guide_harness.lua.md) checks pages, sections and pictures.

R12-A adds the [isolated reimport session](../tools/qa/mmd_reimport_session.py.md) and
[two-realm probe](../tools/qa/mmd_reimport_probe.lua.md) under `tools/qa`, with the
[Lua lifecycle regression](../tools/tests/mmd_reimport_harness.lua.md) under `tools/tests`.

R12-B extends the GPL fixes' ToPBR with `game_matching.inl`, `game_overrides.h` and the
player panel embedded in `cl_rtx_topbr_conversion.lua`. Its corresponding source, SDK-free native regressions and
production corpus probe are under `packages/fixes/licenses/oversized-skinning/autopbr`.
The [panel harness](../tools/tests/game_pbr_panel_harness.lua.md) joins the existing ToPBR checks.

R12-C adds [the evidence reader](../tools/vram_census.py.md) and
[the hotloader VTF inventory](../tools/vtf_census.py.md) under `tools/`, plus
[a local-only Source texture probe](../tools/qa/build_vram_probe.ps1.md) and
[its client snapshot script](../tools/qa/vram_probe.lua.md) under `tools/qa`.
The companion's MMD alpha classifier waits for existing draw hashes before loading a material.
Runtime patch 0021 adds opt-in allocation census rows with D3D9 metadata; no diagnostic module
is shipped and native trust rules are unchanged.

R10-E adds the companion's
[`nativeloader_eye_whites.lua`](../companion/nativeloader/lua/autorun/client/nativeloader_eye_whites.lua.md),
pure [name matcher](../companion/nativeloader/lua/nativeloader/eye_white_names.lua.md) and
[VTF identity encoder](../companion/nativeloader/lua/nativeloader/eye_white_vtf.lua.md). Model outlines
contained its checkbox/brightness controls (since 2026-12-14 they, with the chooser's button, are a page of
their own, Rendering > Eye whites). Runtime patch 0019 checks original PBR replacements before
automatic albedo emission. The [catalogue audit](../tools/qa/eye_white_catalogue.py.md), extended
[probe](../tools/qa/eye_white_probe.lua.md) and [comparison](../tools/qa/eye_white_patches.py.md) supply
offline/game evidence; the [Lua harness](../tools/tests/eye_whites_harness.lua.md) covers lifecycle,
isolation and option writes.

R15 adds the companion's
[`nativeloader_imported_parts.lua`](../companion/nativeloader/lua/autorun/client/nativeloader_imported_parts.lua.md)
with its pure [painted-shadow rules](../companion/nativeloader/lua/nativeloader/painted_shadows.lua.md) and
[solid-hair rules](../companion/nativeloader/lua/nativeloader/solid_hair.lua.md)
([ADR 0104](decisions/0104-painted-shadows-and-solid-hair.md)): imported characters' painted shadows
are left out of the draw and mostly opaque hair is drawn solid, in RTX sessions. The Model Hotloader's
`materials.lua` gains the `mmdhl.RenderHiddenParts` hook in `mmdhl.SyncMaterialState`. Model outlines
holds both checkboxes; the [Lua harness](../tools/tests/imported_parts_harness.lua.md) covers the rules,
the controller and the hook.

R10-H adds [the PMX morph corpus auditor](../tools/mmd_morph_corpus.py.md), aggregate
statistics and [Lua regression harness](../tools/tests/mmd_morph_harness.lua.md)
under `tools/tests`, plus [NPC/expression PoC probes](../tools/qa/mmd_hotloader_session.py.md)
under `tools/qa`. The hotloader's existing `carrier.lua` gains bounded lazy
PMX side summaries; the importer's existing `sh_core.lua` gains the matcher and
overflow adapter, with reviewed `morph_semantics.json` and generated `cp932.json`.
Native modules/controller
names are unchanged. Both parts are imported from staging through `inputs.py`.

R8-C review adds [an offline material-cost comparison](../tools/tests/bench_render_guard.py.md)
under `tools/tests` (since ADR 0511 also of a frame full of 2D drawing calls). The self-contained companion guard now carries exact bundled virtual paths,
checked against package indexes and companion/glass sources, and applies custom-shader policy at
untrusted material bindings. Native loads add no guard VMT reads; no new runtime module is needed.

R8-C keeps the verified guard in the existing companion autorun and early loader embedding path.
It adds [eighteen authored call replays](../tools/tests/render_guard_addon_replays.lua.md) and
[their Python driver](../tools/tests/test_render_guard_addons.py.md) under `tools/tests`, with no new
runtime module or native trust surface. Policy and scope are in
[ADR 0086](decisions/0086-inert-shader-effects-and-safe-guard-fallbacks.md).

R7-C's fast-body fix adds [`glass/native/tests/scene_replay.cpp`](../glass/native/tests/scene_replay.cpp):
an offline generated-pile executable fed by the real Lua capture harness in `tools/tests`. Scene
capture prioritizes approaching bodies and native snapshot sync adds bounded one-way shape sweeps.

R7-B extends [`loader/proxy`](../loader/proxy/README.md) with `observer.h` / `observer.cpp`
(a guarded external rundll32 observer) and `exit_report.h` / `exit_report.cpp` (localized messages).
[`loader/core`](../loader/core/README.md) shares exit classification/archival with next-start
diagnostics. [`loader/proxy/tests`](../loader/proxy/tests/README.md) adds real observer integration
using synthetic hosts; `tools/poc_session.py` suppresses only the observer window for automation.

G1-A adds the original MIT [`glass/addon`](../glass/README.md): scripted panes, a pure deterministic
fracture module, shared damage/strength, bounded network state, map adapters, frozen remaining-cell
collision, cached client cracks/panes, tool/presets and translated settings. G1-B supplies debris via
the plan's public API. [`tools/glass_i18n.py`](../tools/glass_i18n.py.md) builds separate MIT catalogs
with the companion's parser/escaping. [`test_nlglass.py`](../tools/tests/test_nlglass.py.md) runs the
real modules under LuaJIT with mocked engine APIs; no game or native debris module is required.

G1-B: [`glass/native`](../glass/native/README.md) builds the dedicated Jolt client module and native
tests; [`third_party/jolt`](../third_party/jolt/README.md) holds the pinned MIT library.
[`debris.lua`](../glass/addon/lua/nlglass/debris.lua.md), `debris_mesh.lua`, `debris_fallback.lua`
and `world.lua` implement the agreed client debris API, static import, rendering and fallback.
The LuaJIT manager harness lives in `tools/tests`; the performance probe lives in `tools/qa`.

ADR 0207 adds [`tools/sky/moon_daylight.py`](../tools/sky/moon_daylight.py.md), which rebuilds the runtime's sky
(transmittance and multiple-scattering LUTs, the sky-view march) and textured Moon in numpy and prints how the Moon shows
against the day sky; [`tools/tests/test_moon_daylight.py`](../tools/tests/test_moon_daylight.py.md) checks it and
compiles runtime patch 0090's phase-law unit test. ADR 0216 adds
[`tools/tests/test_runtime_crash_fixes.py`](../tools/tests/test_runtime_crash_fixes.py.md), a static check that runtime
patches 0091 and 0092 hold the 0xC0000005 fixes.

R6 T6 adds [`tools/sky/drop_top_mip.py`](../tools/sky/drop_top_mip.py.md), a standard-library DDS
mip-removal tool, with generated-fixture coverage in
[`tools/tests/test_drop_top_mip.py`](../tools/tests/test_drop_top_mip.py.md). The runtime packager's
`--tier-conf TIER FILE` stores optional `rtx.*` payloads under `config/dxvk-tiers/` without listing
them as unconditional layers; R6 T1 selects the tier. Sources and smaller skies are indexed in
`packages/runtime/files.json` ([ADR 0064](decisions/0064-performance-tier-defaults.md)).
[`tools/tests/test_runtime_tiers.py`](../tools/tests/test_runtime_tiers.py.md) checks every layer:
source-pinned types/ranges/enums for tier options and unchanged hashes for classic/compiler inputs.

R6 T2 adds [`nl::evidence`](../loader/core/include/nl/evidence.h),
[`nl::memory`](../loader/core/include/nl/memory.h) and the bootstrap's
[`telemetry.cpp`](../loader/proxy/telemetry.cpp): bounded local crash evidence, memory history and
the latest system commit snapshot. [`read_notices.lua`](../loader/proxy/ui/read_notices.lua.md)
supplies the main-menu panel's seven-language failure summary and once-per-start RAM warning;
all reads and samples stay local ([ADR 0063](decisions/0063-local-session-evidence-and-memory-telemetry.md)).

`loader/guard/` prepares the verified client rendering guard's early stock-initializer read redirect;
`loader/guard/tests/` exercises generated-file ownership, stock hashes, cache integrity and off switches.

C13 uses loader 0.10.0's [`loader/guard`](../loader/guard/README.md) to prepare an exact, client-only
read redirect for a hash-supported `includes/init.lua`. Its generated cache includes only the
catalog-SHA-verified RTX owner's V2 guard, after library setup and before third-party autoruns;
the Steam initializer stays unchanged. The owned cache is
`native-loader/presentation/render-guard-<sha>.lua`. The Lua guard requires verified native early proof or the existing verified multiplayer
bootstrap's raw private marker. An ordinary autorun/global marker cannot activate it; the later
multiplayer path uses _G.hook and reports its timing rather than claiming early protection. Activation fallback removes the executable
initializer redirect while ordinary presentation redirects may remain. Once a V2 owner guard is
catalog-verified for the selected `gmod-rtx-remix` runtime, stock-hash/cache preparation failure is
required-protection failure: RTX activation is refused with a clear reason and vanilla fallback.
Foreign runtimes do not read the stock initializer/cache through this path; legacy V1 marker
failure remains a nonfatal note. Inactive/server/menu contexts stay unchanged. The native early
suite has 20 passing cases, including foreign/legacy classifications; the latest native run passes
all 22 CTest entries. Controlled live runs record the stock initializer read hit.

R4 (loader 0.10.1, [ADR 0056](decisions/0056-guard-and-startup-fallbacks.md)) amends this: a guard
that cannot be prepared early no longer refuses RTX. Start-up notes why, and the companion's guard
installs from its autorun (installation "autorun") when this machine's status.json reports an active
start. The cache is named from its inputs and the generated block installs the guard only where that
file exists locally (`BASE_PATH`), so a listen host's served view does nothing on remote clients; a
changed cache file moves to `native-loader/backup/render-guard/`. With
`patch_sets.allow_rtx_render_patches: false` and no `-insecure`, start-up stays vanilla with a reason
(`client::render_recipes_refusal`), and `nlctl activation` says so. The multiplayer route protects
only owned callbacks and leaves `hook.Call` alone; `loader/client/poll.h` bounds the module's polling.

[`loader/proxy/backend.cpp`](../loader/proxy/backend.cpp) and the core command-line span/rewrite API
normalize explicit alternate shader backends to stock D3D9 only during active RTX startup. All
duplicates agree; unrelated raw arguments and RTX-off starts are preserved, and rollback restores
W/A/PEB descriptors. Six backend and eleven core command-line cases pass. The companion's broader
Lua guard passes seventeen unittest cases/eighteen LuaJIT scenarios and
actual-package mixed-add-on, map, callback-fault, UI and secure dedicated probes. Raw R32F27 is a
valid positive control. CI builds pinned official LuaJIT for these policies. See
[ADR 0054](decisions/0054-rtx-rendering-startup-boundaries.md) for timing/state/coverage limits.
No Remix or native fixes rebuild was needed; the accepted native fixes remain `5e626e34`.

Item 24's oversized-skinning correction belongs in the GPL RTX fixes native module
(`gmcl_RTXFixesBinary_win64.dll`), shipped by [`packages/fixes`](../packages/README.md). It extends
the existing wrapper across dynamic and direct hardware entries, with scoped bone uploads/palette
remaps and state restoration. Nine-argument re-entry and a thread-local same-group marker prevent
double wrapping. Automatic protection targets eligible oversized hardware groups. The same scope
also handles smaller non-flex, multi-bone groups already selected by the user's hardware mode,
inside RenderFinal and under the existing r_hwskin_setbones selection predicate. Ordinary default
draws, rigid props, flex and eye behavior retain their paths. Oversized-only creation certificates
prove every strip supplies all its used bone slots; fingerprints reject unknown/changed groups,
and unsafe config38 bit 0x08 fails closed. Smaller user-forced groups retain their remap behavior.
A DrawIndexedPrimitive-scoped declaration conversion preserves UBYTE4 blend-index ordering,
with a bounded 16-entry COM cache and original declaration restoration. The loader's permissions,
global cvars and Remix option files
are outside this change. [Corresponding source](../packages/fixes/licenses/oversized-skinning/Source.md),
COPYING, pins, generated projects and patches ship under the short add-on path `remixbinary/src/hw`
to stay within Windows staging path limits. Source/build provenance and final-DLL default NPC/arms
checks are complete. The actual final GMA also passes force1 PM/two-skin and visible-arms checks;
secure dedicated multiplayer, CI and publication also passed for that accepted shipment. Findings are in
[RESEARCH.md](RESEARCH.md#oversized-airi-skinning-groups-item-24) and
[ADR 0053](decisions/0053-oversized-hardware-skinning.md).

[`packages/fixes/licenses/oversized-skinning/tests`](../packages/fixes/licenses/oversized-skinning/tests/README.md)
adds the standalone GPL CTest `rtx_oversized_skinning_policy`. It compiles the shipped policy with
assertions enabled in Release and checks eligibility, complete strip palettes and borrowed-state
restoration using CPU fixtures. It needs no Source SDK or GPU and links no MIT loader code; the
root CMake build registers it as a separate executable for CI. The targeted Release build and
CTest pass with /UNDEBUG confirmed in the actual compile command.
The final policy also covers user-mode filtering and unsafe static fallback. The final Release
suite passes 20 CTests and 277 Python tests (7 skips).

Loader 0.9.0 adds [`loader/client`](../loader/client/README.md): an immutable, SHA-256-verified
catalog of Lua belonging to the allowlisted `gmod-rtx-remix` owner, a menu-realm native helper
(`gmsv_nlrtxclient_win64.dll`) and its private client initializer. It leaves `sv_allowcslua` and
global engine include/require/file/net functions unchanged. A shared scoped net adapter drops
owned messages for absent server channels and records them locally; registered channels keep the
engine API. The environment-only `NATIVELOADER_VERIFIED_MULTIPLAYER` marker lets packaged GPL
cl_rtx.lua avoid initial/final model-cache flushes after the world is active. The catalog classifies the exact
seven rendering recipes eligible for the secure-launch exception; other patches keep the general
gate. [`loader/client/tests`](../loader/client/tests/README.md) tests ownership, bytes, source
allowlists and recipe mutations. [test_mp_bootstrap.py](../tools/tests/test_mp_bootstrap.py.md)
executes the actual initializer and extracted actual cl_rtx.lua reload section in LuaJIT
(6 tests/14 scenarios). The public Lua SDK headers and BSD-3-Clause licence are
recorded in [`third_party/gmod`](../third_party/gmod/README.md). See
[ADR 0052](decisions/0052-scoped-rtx-multiplayer-bootstrap.md) for scope and completed dedicated-server checks.
[ADR 0246](decisions/0246-the-directx-level-servers-see.md) adds the client prelude (`loader/client/prelude.h`): the
module hooks the Lua interface's `FindAndRunScript` once at menu start, only where sure, and runs the companion's
verified `lua/nativeloader/prelude/*.lua` in each client realm right before the engine runs its `includes/init.lua`,
local or remote, so before any server's Lua; the one script sets the DirectX level servers see.

Loader 0.8.1's `loader/proxy/diagnostics.cpp` supplies local system/package identity data to the
read-only main-menu presentation layer. `loader/proxy/ui/` holds the JavaScript, labels and CMake
embedding template. `companion/presentation/` holds editable, localized startup text copied as
create-only root files by package_fixes.py. [test_presentation_ui.py](../tools/tests/test_presentation_ui.py.md)
checks assets and the actual UI script alongside the proxy C++ tests and runtime text-policy test.

The companion's `nativeloader_imported_normals.lua` collects active imported-model hashes for an
optional additive NoSave smooth-normal category. It and AME's original-name/current-selection
behavior are checked offline by [test_addon_workflow.py](../tools/tests/test_addon_workflow.py.md)
and its Lua harness. `nativeloader_motion_tab.lua` is the Motion importer creation tab: the bundled
motion importer's in-game importer and Motion Manager, built into the tab by the add-on's own
builders (`MMDVMDNPC.BuildMotionImporter`, `MMDVMDNPC.BuildMotionManager`, which its windows use
too) in External Models' look ([ADR 0060](decisions/0060-motion-tab-hosts-the-importer.md));
[test_motion_tab.py](../tools/tests/test_motion_tab.py.md) checks the tab, the builders and the
windows under LuaJIT.

Every component of the project: where it lives, what it does, and its status. Keep this file in
sync when you add, rename or finish something ([`tools/check_repo.py`](../tools/check_repo.py.md)
fails if a folder under `loader/` or `tools/` is missing here).

Status: **done** (usable), **skeleton** (builds, little function), **planned** (milestone in
[ROADMAP.md](ROADMAP.md)).

## Reading a Workshop enhancement

[The core](../loader/core/README.md) selects and verifies members. The
[bootstrap](../loader/proxy/README.md) registers the texture ranges with
[Remix](../runtime/README.md) and publishes the other readers when activation commits.
The [engine guard](../engine_guard/README.md) exposes bounded reads to the Hotloader
and material editor. The [editor bridge](../packages/advanced-material-editor/source/rtx_bridge/README.md)
can copy a particular checked DDS into an authored mod. The main package still deploys normally.

## Runs inside the game

The player-body fix adds a private local-shadow proxy and RTX-tab shadow/height controls, with
independent first-person view models in runtime patch 0007. Details and tests are in
[ADR 0043](decisions/0043-player-body-viewmodel-and-shadows.md).

Loader 0.8.0 adds prior-install migration in nl_core: static PE recognition, a bounded upstream
path catalog, hash-verified stock recovery, and a permanent legacy archive committed with normal
package deployment ([ADR 0042](decisions/0042-legacy-remix-migration.md)). No GPU or execution of the
old runtime is needed for planning or its generated regression tests.

| Component | Path | Status | What it does |
|---|---|---|---|
| Bootstrap | [`loader/proxy`](../loader/proxy/README.md) → `winmm.dll` and `wsock32.dll` in `bin\win64` | M1 done (inert) | Both DLLs forward their system exports. On the x86-64 branch `winmm.dll` runs start-up at the entry point of `bin\win64\gmod.exe`. On the default, prerelease and dev branches the root's `gmod_win64.exe` loads `bin\win64\launcher.dll`, whose wsock32 import starts the loader at `LauncherMain`. Each proxy derives the game root from its own path. A process claim and a check for an older winmm loader keep start-up to one run. With no off switch set, the loader discovers packages, deploys, activates the runtime and writes status. M1 built forwarding, host checks, off switches, the entry hook and the log. Deployment comes with M3 and activation with M4. [ADR 0308](decisions/0308-the-loader-on-the-main-branches.md) |
| Core library | [`loader/core`](../loader/core/README.md) (`nl_core`) | M3 done | Logic shared by the bootstrap, the CLI and the tests. M2: GMA reader (GMAD v1-v3, plain and LZMA-wrapped with GMod's footer, verify, single-file reads, one-pass extraction), strict JSON, path rules, manifest schema 1, packages from archives or dev folders, `config.json`, KeyValues, discovery without the Steam API, planner. M3: SHA-256 (CNG), the file-system layer, the journal and the transactional deployer (apply, rollback, uninstall, recovery; [ADR 0007](decisions/0007-transactional-deployment.md)). M4: activation planning (`activate::plan`) and the in-memory command-line patch (`nl::cmdline`; [ADR 0008](decisions/0008-activation-at-startup.md)). |
| Signed project files and render recipes | [`loader/core`](../loader/core/README.md) (`signatures`, `signing`, `trusted_keys`, `project_keys.inc`, `render_recipes`, `pinned_file`), [`loader/proxy`](../loader/proxy/README.md) (`modules.cpp`, `runtime.cpp`), [`loader/cli`](../loader/cli/README.md) (`key_io`) | released in loader 1.0.4 | ECDSA P-256 signatures over purpose-bound files through Windows CNG; render recipe sets from the signed `render-recipes.json`, chosen per engine build and applied as engine DLLs are mapped ([ADR 0320](decisions/0320-signed-project-files.md), [ADR 0311](decisions/0311-render-recipes-from-a-signed-file.md)) |
| Faster starts and updates | [`loader/core`](../loader/core/README.md) (`deploy`, `fs`, `journal`), [`loader/cli`](../loader/cli/README.md) (`journal_scope`) | released in loader 1.0.4 | Folder listings for an unchanged start, shared private payload files for an update, moves on verified handles, durability barriers ([ADR 0312](decisions/0312-faster-unchanged-starts-and-package-updates.md)) |
| Account subscriptions | [`loader/core`](../loader/core/README.md) (`account_subscriptions`, `discovery`, `startup`) | released in loader 1.0.4 | Reads the signed-in Steam account's Workshop list once per start; `workshop.account` ([ADR 0313](decisions/0313-workshop-packages-follow-the-signed-in-account.md)) |
| Small fixes | [`loader/proxy`](../loader/proxy/README.md) (`wer_snapshots`, `fault_location`, `loading_text`), [`loader/core`](../loader/core/README.md) (`package`, `performance`) | released in loader 1.0.4 | The first-install disk window, the early WER switch, the stop location, long and relocated package paths, the low tier's VRAM setting ([ADR 0314](decisions/0314-small-fixes-of-the-next-loader.md)) |
| Running-game claims, processor set | [`loader/core`](../loader/core/README.md) (`game_claim`, `processor_set`) | released in loader 1.0.4 | A claim each start publishes so another install's game does not block deployment; an optional CPU set ([ADR 0315](decisions/0315-a-running-game-that-is-known-does-not-block-deployment.md), [ADR 0316](decisions/0316-an-optional-processor-set-for-the-game.md)) |
| Accelerator grant | [`loader/proxy`](../loader/proxy/README.md) (`accelerator_grant`) | released in loader 1.0.4 | Verifies and holds the load accelerator's files for an RTX-off start that opted in ([ADR 0318](decisions/0318-the-load-accelerator-without-rtx-as-an-opt-in.md)) |
| Loader self-update | [`loader/core`](../loader/core/README.md) (`loader_update`, `update_disk`, `update_files`, `update_http`, `update_journal`), [`loader/proxy`](../loader/proxy/README.md) (`update`, `update_window`, `update_source`) | released in loader 1.0.4 | Review update of the release the RTX package delivers, Check for a loader update (the one action that asks GitHub), consent, the saved helper's swap after exit, the trial and the repair command ([ADR 0317](decisions/0317-the-loader-updates-itself.md), [ADR 0323](decisions/0323-the-loader-update-delivered-with-the-rtx-package.md)) |
| Lua companion | [`companion/`](../companion/README.md) | done (M5, M6) | Normal GMod Lua addon, shipped in the RTX fixes package. Reads `garrysmod/data/native-loader/status.json` and `session.json`, shows runtime state and errors, and tells the user to restart when Steam has a newer version of a deployed Workshop package. Details in the M5 section below. |
| Loader update notice | [`companion/nativeloader/lua/nativeloader/menu/loader_update.lua`](../companion/nativeloader/lua/nativeloader/menu/loader_update.lua.md), [`loader/client`](../loader/client/README.md) (`update_consent`) | package, from 2026-12-12 | A delivered newer loader installs by itself by default: the RTX client module records the consent the loader's own window records on Install, and a box in the main menu says so with what is new, Don't install and a choice of automatic installs ([ADR 0394](decisions/0394-loader-updates-install-by-default.md)) |
| Notice on the x86-64 beta | [`companion/nativeloader/lua/nativeloader/menu/branch_notice.lua`](../companion/nativeloader/lua/nativeloader/menu/branch_notice.lua.md) | released with loader 1.0.4 (package) | In the x86-64 beta's game, a box below the game's warning about the beta with the three steps to move and a button to the latest release, once the package's loader record names 1.0.4 or newer; `nativeloader_branch_notice_preview` shows it before that ([ADR 0322](decisions/0322-a-notice-for-players-on-the-x86-64-branch.md)) |
| Remix runtime package | built by [`tools/package_runtime.py`](../tools/package_runtime.py.md) | done (M4) | The package that carries the user's Remix fork build: its runtime files, a manifest with SHA-256 per file, `rtx.conf`/`dxvk.conf` layers, environment and launch arguments. Its files, config layers and sky textures are in `packages/runtime`; the packager reads them unpacked from `out\inputs\runtime` ([ADR 0033](decisions/0033-one-repository-package-inputs-in-git-lfs.md)). |

## Runs outside the game

| Component | Path | Status | What it does |
|---|---|---|---|
| CLI | [`loader/cli`](../loader/cli/README.md) → `nlctl.exe` | M3 done | Same core as the bootstrap, so packages and installs can be examined and deployed without starting GMod: `inspect`, `verify`, `scan`, `manifest`, `plan`, `status`, `activation` (read-only), and `apply`, `rollback`, `uninstall` (with `--dry-run`). Four CTests on `gmapack.py`-built archives: cross-check, end-to-end plan, end-to-end deploy, and `uninstall-loader.ps1` in synthetic game folders. |
| Unit tests (C++) | [`loader/tests`](../loader/tests/README.md) | done (harness), grows with each milestone | `nl_tests`, run by CTest: over CRC-32, GMA, LZMA, JSON, paths, manifests, packages, KeyValues, config, discovery, planner, SHA-256, `nl::fs`, journal, deployer, activation, command line, start-up policy, status and the M5 session extras (the count is in the CTest output), 3 of them exhaustive fault injection (their own CTests). `nl_fault_host` and [`deploy_faults.py`](../loader/tests/deploy_faults.py.md): the deployer killed before every change. |
| Build | [`tools/build.ps1`](../tools/build.ps1.md) | done | Configure, build and test with MSVC x64, CMake presets and Ninja. |
| MSVC environment | [`tools/lib`](../tools/lib/VsDevEnv.psm1.md) (`VsDevEnv.psm1`) | done | Finds VS / Build Tools (even when `vswhere` cannot) and imports `vcvars64`. |
| Tests on a hidden desktop | [`tools/lib`](../tools/lib/hidden_desktop.py.md) (`hidden_desktop.py`) | done | Runs a command on a desktop that is never shown; the gate and every registered CTest run through it, so no test window or console reaches the screen or takes the focus. |
| Is the machine quiet | [`tools/lib`](../tools/lib/machine_load.py.md) (`machine_load.py`) | done | What other programs do with the graphics card, the processor and the memory while a test game runs; `poc_session.py` writes it, and what a crash is worth, into each run's record. |
| Recipe inputs | [`tools/recipe_inputs.py`](../tools/recipe_inputs.py.md) | built 2026-12-02 | Checks a render-recipe file and its signature with the build's `nlctl check-recipes` before `inputs.py import`, the fixes builder or the combiner store them ([ADR 0311](decisions/0311-render-recipes-from-a-signed-file.md)) |
| Loader-update records | [`tools/loader_update_release.py`](../tools/loader_update_release.py.md) | released in loader 1.0.4 | Makes, renews, withdraws and revokes the signed `loader-update.json` of a release, and imports a published release's four files into `packages/fixes/loader/` for the package to deliver ([ADR 0317](decisions/0317-the-loader-updates-itself.md), [ADR 0323](decisions/0323-the-loader-update-delivered-with-the-rtx-package.md)) |
| Release notes | [`tools/release_notes_check.py`](../tools/release_notes_check.py.md), notes in [`docs/releases`](releases/README.md) | 2026-12-03 | Checks that a release tag has the release form and its notes `docs/releases/<tag>.md`, before `build.yml` builds anything, and writes the GitHub release's body |
| Test runner | [`tools/test.ps1`](../tools/test.ps1.md) | done | Runs the convention check, all Python tests and the C++ build + tests. |
| Checks of a change | [`tools/check.py`](../tools/check.py.md) (`check.ps1`), with [`suite_worker.py`](../tools/lib/suite_worker.py.md), [`remembered.py`](../tools/lib/remembered.py.md), [`native_checks.py`](../tools/lib/native_checks.py.md) in `tools/lib` | done (2026-12-30) | Runs what a branch can break, side by side, and remembers each pass by the content of what it read, for all worktrees ([ADR 0720](decisions/0720-one-command-runs-what-a-branch-can-break.md)). `test.ps1` runs everything the same way. |
| Room for a person | [`tools/lib`](../tools/lib/courtesy.py.md) (`courtesy.py`) | done (2026-12-30) | How many jobs a check or a build may take beside somebody at the computer, and idle priority. |
| Changed files in a test copy | [`tools/steam/overlay.py`](../tools/steam/overlay.py.md) | done (2026-12-30) | Puts a branch's changed files over the deployed package of a test copy; `--undo` or another package puts everything back ([ADR 0722](decisions/0722-changed-files-are-tried-over-the-deployed-package.md)). |
| Convention check | [`tools/check_repo.py`](../tools/check_repo.py.md), tests in [`tools/tests`](../tools/tests/test_check_repo.py.md) | done | Enforces script docs, module READMEs, links, changelog, this component map; that the stored runtime and this repository's own modules are what their recorded sources build ([ADR 0034](decisions/0034-the-runtimes-build-inputs-recorded.md), [ADR 0126](decisions/0126-a-record-of-what-this-repositorys-modules-were-built-from.md)). |
| Steam depot tools | [`tools/steam`](../tools/steam/steam_manifest.py.md) | done | Parse depot manifests; [`verify_install.py`](../tools/steam/verify_install.py.md) proves an install is vanilla and lists extras; [`make_vanilla_copy.py`](../tools/steam/make_vanilla_copy.py.md) builds the PoC install from verified local files; [`vdf.py`](../tools/steam/vdf.py.md) reads `.acf`/`.vdf`; [`update_branch_copy.py`](../tools/steam/update_branch_copy.py.md) keeps a branch's test copy current with steamcmd, daily for the dev branch's (ADR 0417). |
| PE diagnostics | [`tools/diag`](../tools/diag/pe_imports.py.md) (`pe_imports.py`) | done | Lists imports and exports of EXEs and DLLs (hook points, runtime dependencies). |
| Surface network training | [`tools/surface_net`](../tools/surface_net/README.md) | ADRs 0673, 0674 | Trains, exports and fits the small network that says what a game texture is made of; runs on a rented machine or Google Colab, the pictures stay outside the repository. |
| GMA packer | [`tools/gmapack`](../tools/gmapack/gmapack.py.md) | vendored | Python `.gma` reader and writer; reference for the C++ reader and the packer for test and runtime packages. |
| Runtime packager | [`tools/package_runtime.py`](../tools/package_runtime.py.md) | done (M4) | Turns the fork's runtime build folder into a runtime package folder and/or `.gma`, with a manifest and SHA-256 per file; tests in [`tools/tests`](../tools/tests/test_package_runtime.py.md). |
| Install / uninstall | [`tools/install-loader.ps1`](../tools/install-loader.ps1.md), [`tools/uninstall-loader.ps1`](../tools/uninstall-loader.ps1.md) | done (M1, M3) | Copy both bootstrap DLLs and PDBs into `bin\win64` of either layout (PoC by default). Remove everything the journal lists (`nlctl uninstall`), then the bootstrap, keeping `config.json` unless `-RemoveConfig`. |
| PoC deployment check | [`tools/poc_deploy_check.ps1`](../tools/poc_deploy_check.ps1.md) | done (M3) | The deployer's whole life cycle on the PoC without starting the game; proves the install is identical afterwards. |
| In-game smoke test | [`tools/smoke_test.ps1`](../tools/smoke_test.ps1.md) | done (M1) | Launches the PoC's 64-bit executable and checks the enabled log for the layout's `exe_entry_point` or `launcher_main` phase. |
| GMod MCP server | [`tools/gmod_mcp`](../tools/gmod_mcp/README.md), registered in [`.mcp.json`](../.mcp.json) | milestone 1 (2026-12-16, ADR 0402) | A Model Context Protocol server (stdio, standard library) that lets an agent start a test copy on a hidden desktop through a per-game host reusing `poc_session.py`, see it, play as the player, direct NPCs with in-game reaction rules, change convars and Remix options, run Lua in three realms through the player's own routes, and write Lua and binary add-ons while the game runs; no network listener; test copies only; the PoC lock |

### M1 implementation additions

The bootstrap, install and smoke rows above in detail, as M1 built them (merged into `main` on 2026-10-27):
Debug/Release tests, all five real PoC runs, tool comparisons and depot integrity checks pass.
See the [M1 report](handover/M1-report.md) for evidence and the user-selected build/worktree location.

| Component | Path | Implementation |
|---|---|---|
| Inert bootstrap | [`loader/proxy`](../loader/proxy/README.md) | `winmm.dll`; full System32 export forwarding, host/off-switch gate, entry-point hook and guarded log only. Package activation remains M2–M4. |
| Bootstrap tests | [`loader/proxy/tests`](../loader/proxy/tests/README.md) | `nl_proxy_tests`, static-import host, export-generation and installer CTests. |
| Bootstrap install/uninstall | [`tools/install-loader.ps1`](../tools/install-loader.ps1.md) | Copies DLL/PDB, records SHA-256, refuses foreign/edited files and Steam-managed roots by default; `-Uninstall` retains state. Journal-based package removal came with M3 (`uninstall-loader.ps1`). |
| PoC smoke comparison | [`tools/smoke_test.ps1`](../tools/smoke_test.ps1.md) | Five map loads, two tool comparisons, evidence and loader-state restoration. |

## M4 activation additions (implemented, in review)

The M1/M3 component descriptions above are the foundation. M4 now connects deployment and
activation inside the bootstrap; real-game visual acceptance remains open as recorded in the
[M4 report](handover/M4-report.md).

| Component | Path | M4 behavior |
|---|---|---|
| Startup policy and reporting | `loader/core` (`startup`, `status`) | Keep-last-good, current-PID exclusion, contention/pending handling, atomic status and cleanup |
| Process activation | `loader/proxy/runtime.cpp`, `loader/proxy/startup.cpp` | Validated file/cwd/path preconditions; reversible environment, full command-line descriptors, System32 Vulkan, DLL search and absolute d3d9 preload |
| Activation preview | `loader/cli/nlctl.cpp` | Same config-layer/user-value plan; missing config and pending state inactive; uninstall removes generated status |
| M4 tests | `loader/tests`, `loader/proxy/tests` | 120 core cases total, real command-line round trip, KERNEL32-only import check and 17 synthetic activation scenario groups |
| PoC acceptance | [`tools/poc_activation_check.ps1`](../tools/poc_activation_check.ps1.md) | A/B packaging, individually approved launches, module/log evidence, dxlevel/off checks, user visual confirmation and cleanup |

## M5 RTX fixes additions

| Component | Path | Status | What it does |
|---|---|---|---|
| Fixes packager | [`tools/package_fixes.py`](../tools/package_fixes.py.md) | done (M5) | Turns the fixes repo (read only) into the RTX fixes package folder and/or `.gma`: every add-on folder (kind `lua-addon`), the Remix mods, the built `gmcl_` modules, `stdshader_dx6.dll` as a module override, the seven `patches64` patch sets, the RTX section of `autoexec.cfg` as session console variables, and the Lua companion; leaves out the Steam files the fixes overwrite. Tests in [`tools/tests`](../tools/tests/test_package_fixes.py.md). |
| Frame comparison | [`tools/compare_frames.py`](../tools/compare_frames.py.md) | done (M5) | The user's block-difference measure for two screenshots (mean absolute difference of 32x32 block means, 0-255) with masks and a threshold exit code, plus mean RGB and luminance percentiles per image; needs Pillow. Tests in [`tools/tests`](../tools/tests/test_compare_frames.py.md). |
| Lua companion | [`companion/`](../companion/README.md) (`companion/nativeloader`) | done (M5, M6) | The Lua companion planned above, at `companion/nativeloader` instead of `addon/`: prints `status.json` and `session.json` to the console at client start and on `nativeloader_status`, marking reports older than the session as stale; M6: says when a Workshop package has a newer version that the next start deploys. Shipped in the fixes package as `garrysmod/addons/nativeloader`. Tested under LuaJIT ([`tools/tests`](../tools/tests/test_companion.py.md)). |
| RTX-session hooks | [`loader/proxy/modules.cpp`](../loader/proxy/README.md), [`nl::patch`, `nl::session`](../loader/core/README.md) | done (M5) | The DLL-load watcher that applies patch sets and redirects overridden module loads, and the session console variables with their restore ([ADR 0010](decisions/0010-rtx-session-extras.md)); without RTX, the search hooks on `filesystem_stdio.dll` that keep `requires_remix` packages' add-ons out of the session ([ADR 0013](decisions/0013-rtx-only-addons-hidden-without-rtx.md)) |
| PoC session driver | [`tools/poc_session.py`](../tools/poc_session.py.md) | done (M4 review, M5) | Installs, launches, screenshots, quits and uninstalls without anyone at the keyboard; console text through `WM_COPYDATA`; `--reference` for an install that is only read |
| Parity content | [`tools/poc_parity.py`](../tools/poc_parity.py.md) | done (M5) | Copies the reference install's user content (user.conf, saved Lua settings, mounts, Remix mods, a save and its map) into the PoC and restores it exactly |
| Package combiner | [`tools/package_workshop.py`](../tools/package_workshop.py.md) | done (2026-10-28) | Merges native packages (folders or `.gma`) into one: kinds and session extras united, one runtime, no file from two parts, every file checked; a content digest says whether two builds differ ([ADR 0016](decisions/0016-one-workshop-item-kept-current.md)). Tests in [`tools/tests`](../tools/tests/test_package_workshop.py.md) |
| Packed textures | [`tools/pack_textures.py`](../tools/pack_textures.py.md), [`tools/texpack`](../tools/texpack/README.md), [`third_party/zstd`](../third_party/zstd/README.md) | done (2026-12-30) | While the package is put together, the textures of its Remix mods and of the night sky go into `.usdz` archives, a Zstandard frame for each larger level, which the renderer reads from patch 0265 on ([ADR 0750](decisions/0750-the-package-carries-its-shaders-and-textures-packed.md)). `texpack` compares every texture with what comes back. Tests in [`tools/tests`](../tools/tests/test_pack_textures.py.md) |
| Loader bundle | [`tools/package_loader.py`](../tools/package_loader.py.md), files in [`dist/`](../dist/native-loader/config.json) | done (2026-10-28) | The end-user zip contains `bin\win64\winmm.dll`, `bin\win64\wsock32.dll`, the default `native-loader\config.json` (allows item 3829070317) and a README. It extracts into the Garry's Mod folder. Available PDBs go into a separate symbols zip ([ADR 0017](decisions/0017-release-bundle-and-ci.md)). Tests in [`tools/tests`](../tools/tests/test_package_loader.py.md) |
| Classic RTX defaults | [`tools/remix_defaults.py`](../tools/remix_defaults.py.md), [`tools/classic_defaults.py`](../tools/classic_defaults.py.md) | done (2026-10-29) | The classic RTX install's settings as the package's defaults: Remix's merged into one low `DXVK_CONFIG_FILE` layer of the runtime package ([ADR 0021](decisions/0021-remix-defaults-in-one-low-layer.md)), the RTX add-ons' as the companion's first-run table ([ADR 0020](decisions/0020-classic-rtx-settings-as-defaults.md)) |
| Companion: guard, menu, guide | [`companion/nativeloader`](../companion/README.md) | done (2026-10-29) | In RTX sessions: keeps add-ons from undoing the session or drawing post-processing over the image; one "RTX Remix" spawn-menu tab with common Remix settings; the in-game guide ([ADR 0022](decisions/0022-companion-rtx-session-guard.md)) |
| Companion translations | [`companion/i18n`](../companion/i18n/README.md), [`tools/companion_i18n.py`](../tools/companion_i18n.py.md), [`companion/nativeloader/lua/nativeloader/i18n.lua`](../companion/nativeloader/lua/nativeloader/i18n.lua.md) | done (2026-10-29) | The RTX Remix tab, the guide and the update notice in Simplified and Traditional Chinese, Japanese, Korean, French and Russian: gettext `.po` files people review and edit, built into the add-on when the RTX package is made; the language follows `gmod_language`, or `nativeloader_language` ([ADR 0029](decisions/0029-companion-translations.md)). Tests in [`tools/tests`](../tools/tests/test_companion_i18n.py.md) |
| Companion: sky and weather | [`nativeloader_sky.lua`](../companion/nativeloader/lua/autorun/nativeloader_sky.lua.md), [`sky_model.lua`](../companion/nativeloader/lua/nativeloader/sky_model.lua.md), [`map_sky.lua`](../companion/nativeloader/lua/nativeloader/map_sky.lua.md), presets from [`tools/weather_presets.py`](../tools/weather_presets.py.md) | done (2026-10-29) | In RTX sessions the runtime's physical sky: the sun, moon and stars for a time of day (by default the map's own sun), a clock that can run, and the runtime's twelve weather presets blended into each other, scaled for GMod's maps; the "Sky and weather" panel ([ADR 0031](decisions/0031-physical-sky-time-and-weather.md)). Then the real Moon's face and phases, a night sky image (stars, galaxy, nebulae) or the procedural sky, lunar and solar eclipses by stage (the runtime draws them, runtime-b6), and Remix's fog presets under Remix settings ([ADR 0032](decisions/0032-real-moon-stars-eclipses-and-fog-presets.md)). Which sky a map shows: the RTX sky by default, the map's own sky and 3D skybox per map, a map's RTX version's sky (its add-on's or a sky file's) above the RTX sky, a chat line at each map's start ([ADR 0249](decisions/0249-which-sky-a-map-shows.md), [docs/MAP_SKY.md](MAP_SKY.md)). Tests in [`tools/tests`](../tools/tests/test_companion_sky.py.md) |
| Content packager | [`tools/package_content.py`](../tools/package_content.py.md) | done (2026-10-29) | Turns Lua add-on folders (filtered as gmad publishes them), Remix mod folders and binary modules (`--lua-bin`, with `--load-first` runtimes) into a package: Modern House RTX (Workshop test item 3829275998), and the Emissives, Remove_halo and five add-on parts of the RTX package ([ADR 0023](decisions/0023-content-packages-and-modern-house-item.md), [0024](decisions/0024-bundled-addons-and-module-dependencies.md)). Tests in [`tools/tests`](../tools/tests/test_package_content.py.md) |
| ReShade in RTX sessions | [Settings](../loader/core/README.md), [bootstrap and observer](../loader/proxy/README.md), [packager](../tools/package_reshade.py.md), [licence](../third_party/reshade/README.md) | 0.5.0, updated for 1.1.1 | The package carries unmodified ReShade 6.8.0. The loader imports game settings once, preserves Vulkan search paths and reports the loaded DLL separately from the startup request. See [ADR 0592](decisions/0592-reshade-startup-and-layer-observation.md) and the [tests](../loader/tests/README.md). |
| Module dependencies | [`loader/proxy/modules.cpp`](../loader/proxy/README.md), `nl::session::module_dependencies` | done (2026-10-29, loader 0.3.0) | A manifest's `module_dependencies`: the bootstrap loads a binary module's runtime DLL from `garrysmod\lua\bin` by absolute path just before the game loads the module, in every session ([ADR 0024](decisions/0024-bundled-addons-and-module-dependencies.md)). Tested in [`test_dependencies.cpp`](../loader/tests/README.md) and the synthetic [session test](../loader/proxy/tests/session_integration.py.md) |
| Local build workflow | [`tools/workflow.ps1`](../tools/workflow.ps1.md) | done (2026-10-28) | CI's build job on this machine: `tools\test.ps1 -Config Release` (or a build without tests), the bundle in `out\dist`, and with `-Install` the build in a game through `install-loader.ps1` (`-ReplaceUntracked` over a bundle extracted by hand) |
| CI build | [`.github/workflows/build.yml`](../.github/workflows/build.yml) | done (2026-10-28) | GitHub Actions on `windows-2022`, for a `v*` tag or when a person starts it ([ADR 0114](decisions/0114-the-loader-workflow-runs-only-for-a-release-or-by-hand.md)): `tools\test.ps1 -Config Release` (conventions, build, CTest, Python tests), then the loader bundle as a run artifact (kept two days, [ADR 0113](decisions/0113-every-actions-artifact-expires-after-two-days.md)); a `v*` tag makes a GitHub release with it ([ADR 0017](decisions/0017-release-bundle-and-ci.md)) |
| Workshop publisher | [`tools/publish_workshop.py`](../tools/publish_workshop.py.md), config [`tools/workshop.json`](../tools/workshop.json) | done (2026-10-28) | Builds the combined RTX package for item 3829070317 and uploads it with `gmpublish` when its content changed; its git hooks run it after commits and merges on `main` and before pushes of `main` ([ADR 0016](decisions/0016-one-workshop-item-kept-current.md)). Tests in [`tools/tests`](../tools/tests/test_publish_workshop.py.md) R16 ([ADR 0106](decisions/0106-the-rtx-package-built-on-github.md)): `--from-ci` uploads a release's package from its GitHub run, checked against its hash report; since R17 ([ADR 0108](decisions/0108-releases-built-on-github-by-hand-development-built-here.md)) the hooks publish local builds during development again. |
| Field snapshot and rollback | [`tools/field_snapshot.py`](../tools/field_snapshot.py.md) | done (M7) | Snapshot before the loader goes into a real install; one-command rollback (uninstall, remove what is new, restore files and registry, compare, verify depot files) |
| Package inputs | [`packages/`](../packages/README.md), [`tools/inputs.py`](../tools/inputs.py.md), tests in [`tools/tests`](../tools/tests/test_inputs.py.md) | done (2026-10-30) | Every input of the RTX package's seventeen parts, so this repository alone builds it ([ADR 0033](decisions/0033-one-repository-package-inputs-in-git-lfs.md)): text as it is, binaries xz-compressed in Git LFS, each part indexed (`files.json`: sizes, SHA-256s, times, LFS oids, origins); `inputs.py` imports from a packager's inventory, unpacks into `out\inputs` for the packagers and verifies (LFS pointers by oid) |
| Package build | [`tools/build_package.py`](../tools/build_package.py.md), [`tools/workflow.ps1`](../tools/workflow.ps1.md) `-Package` | done (2026-10-30) | The combined RTX package from `packages/` into `out\dist`, checked with the built `nlctl.exe`, compared with an upload's digest on request; the publisher's build without the upload |
| CI package build | [`.github/workflows/package.yml`](../.github/workflows/package.yml) | done (2026-10-30) | GitHub Actions on `windows-2022`, on changes to the package's inputs and by hand: cached Git LFS objects, `inputs.py verify`, a Release build of the loader, `build_package.py --require-nlctl`; keeps the summary (the `.gma` when asked for) R16 ([ADR 0106](decisions/0106-the-rtx-package-built-on-github.md)); R17: only a person starts it, for a release ([ADR 0108](decisions/0108-releases-built-on-github-by-hand-development-built-here.md)). It also builds or fetches the package's native binaries ([`tools/ci`](../tools/ci/README.md)), except `fixes/loader/` (a published loader release's signed files, [ADR 0323](decisions/0323-the-loader-update-delivered-with-the-rtx-package.md)) and `runtime/files/rtxio.dll` (RTX IO 7, [ADR 0423](decisions/0423-the-runtime-ships-rtx-io-7-so-windows-10-can-load-it.md)), which come from `packages/` and are listed so in the report; reports the SHA-256 of the `.gma` and every file in the run's summary ([`package_report.py`](../tools/package_report.py.md)), and keeps one `.gma` artifact (`rtx-package`) with its report. |
| Runtime patches | [`runtime/`](../runtime/README.md), [`runtime/build_runtime.ps1`](../runtime/build_runtime.ps1.md) | done (2026-10-30) | This project's changes to the Remix runtime fork as a `format-patch` series against the fork commit in `base.json`; the script applies them in a fork worktree, builds twice (the shader stamp) and imports `d3d9.dll` into `packages/runtime` `runtime/seed_shaders.py` takes over the compiled shaders of another tree that would come out the same ([ADR 0721](decisions/0721-a-new-renderer-tree-takes-over-shaders-that-would-come-out-the-same.md)). |
| Sky texture tools | [`tools/sky`](../tools/sky/make_moon_textures.py.md) | done (2026-10-30) | Make the runtime's sky textures: the Moon's from NASA's CGI Moon Kit ([`make_moon_textures.py`](../tools/sky/make_moon_textures.py.md)), the night sky's from Night Sky HD LE ([`bake_nightsky.py`](../tools/sky/bake_nightsky.py.md), [`nif_read.py`](../tools/sky/nif_read.py.md)), and check the shader's mappings against the mod's mesh ([`nightsky_mapping.py`](../tools/sky/nightsky_mapping.py.md)) |
| Glass materials | [`tools/glass`](../tools/glass/materials.py.md) | done (2026-12-24) | Everything the glass add-on looks like, made here: its tag textures ([`tags.py`](../tools/glass/tags.py.md)), the pictures ([`textures.py`](../tools/glass/textures.py.md)) and the Remix mod `nlglass_rtx` with a material for each tag ([`materials.py`](../tools/glass/materials.py.md)); the mod ships in `packages/glass` |
| 3D audio | [`audio`](../audio/README.md), [`tools/audio`](../tools/audio/build_heads.py.md) | proposed (2026-12-30, [ADR 0690](decisions/0690-3d-audio-beside-the-games-mixer.md)) | The module `gmcl_nlaudio_win64.dll` ([sources](../audio/native/README.md)) beside the game's mixer, its [Lua side](../companion/nativeloader/lua/nativeloader/audio.lua.md) and [page](../companion/nativeloader/lua/autorun/client/nativeloader_audio.lua.md) in the companion, the head table and its tool; ships as [`packages/audio`](../packages/audio/README.md). Tests: CTest `nl_audio_tests`, [`test_audio_lua.py`](../tools/tests/test_audio_lua.py.md) |
| Package workflow helpers | [`tools/ci`](../tools/ci/README.md) | done (2026-11-04, R16) | What GitHub's package workflow builds the RTX package's native binaries from and how ([ADR 0106](decisions/0106-the-rtx-package-built-on-github.md)): [`pins.json`](../tools/ci/pins.json) (sources, commits, tools, fetched files and their SHA-256), [`build_modules.ps1`](../tools/ci/build_modules.ps1.md) (the fixes' modules, the debug module, the material editor's bridge), [`build_hotloader.ps1`](../tools/ci/build_hotloader.ps1.md) (the Model Hotloader's natives and hash records, [ADR 0107](decisions/0107-the-model-hotloaders-natives-built-from-a-source-copy.md)), [`collect_runtime.py`](../tools/ci/collect_runtime.py.md) (the runtime build as the runtime part), [`collect_repo_build.py`](../tools/ci/collect_repo_build.py.md) (this repository's modules), [`fetch_prebuilt.py`](../tools/ci/fetch_prebuilt.py.md) (ReShade, `stdshader_dx6.dll`, CoACD, checked against pins), [`cache_key.py`](../tools/ci/cache_key.py.md) (cache keys by source); each writes a provenance record keyed by the binary's SHA-256 for [`package_report.py`](../tools/package_report.py.md). After R20, [`repo_builds.py`](../tools/ci/repo_builds.py.md) keeps the record of what this repository's own modules in `packages/` were built from (`pins.json` `repository_builds` `packaged`, checked by `check_repo.py`) and refreshes them: build, check what the build read, import only another image ([ADR 0126](decisions/0126-a-record-of-what-this-repositorys-modules-were-built-from.md)) |
| Field QA probes | [`tools/qa`](../tools/qa/rtx_session_probe.lua.md) | done (2026-10-31, R4) | Client Lua probes for `poc_session.py --lua`: the RTX session's state and the toolgun screen, map glass on modern_house, spawned procedural glass, the spawn menu's External Models and Motion importer tabs; [`release_qa.py`](../tools/qa/release_qa.py.md) runs them all on the field or the PoC and applies the pass rules of the release QA protocol in [TESTING.md](TESTING.md#release-qa-protocol-field-install-r4); [`eye_white_probe.lua`](../tools/qa/eye_white_probe.lua.md) and [`eye_white_patches.py`](../tools/qa/eye_white_patches.py.md) measure a character's eye whites against the cheek across times of day (C-16) |

## Outside this repo (used, not owned here)

None of these is needed to build the loader or the RTX package ([ADR 0033](decisions/0033-one-repository-package-inputs-in-git-lfs.md)):
what ships from them is in `packages/`. The parts were imported from them once and have been changed here, file by file,
since 2026-10-30 ([packages/README.md](../packages/README.md#updating-a-part)).

| Thing | Where | Role |
|---|---|---|
| Remix runtime fork | `sambow23/dxvk-remix-gmod` (`gmod-numos3` at `c6b48ed1`, [runtime/base.json](../runtime/base.json)), local clone `<modding>\dxvk-remix-gmod` | The runtime the package carries (Remix API 0.1000.4); this project's changes are [runtime/patches](../runtime/README.md) |
| RTX fixes | `SheepyLord/garrys-mod-rtx-remixed` (GPL-2.0) | `gmcl_RTXFixesBinary`, Lua add-ons, `rtx-remix/mods`: the origin of `packages/fixes`, which has been changed here since 2026-10-30, its Lua and, with the native patches `tools/ci/pins.json` lists, its modules, GPL-2.0 with the part; its code is not copied into this repo's MIT code |
| The user's add-ons | `SheepyLord/Gmod-Model-Hotloader-with-Vulkan`, `-advanced_material_editor`, `-gmod_bullet_break_simulator`, `Gmod-Mmd-Motion-Importer`; `ipg\Remove_halo`, `ipg\!advanced_bodygroup_tool` | The sources of six parts in `packages/` |
| RTXLauncher | `SheepyLord/RTXLauncher` | The old separate-copy workflow this project replaces |

The translation checks are [`tools/companion_i18n.py`](../tools/companion_i18n.py.md) for the companion and new bundled interfaces, and [`tools/check_addon_i18n.py`](../tools/check_addon_i18n.py.md) for the add-ons’ existing catalogs and real language selectors.

The bootstrap also provides native package presentation (loader 0.7.0,
[ADR 0039](decisions/0039-native-package-addon-presentation.md)): derived inert GMAs and an addon-menu
script overlay under `native-loader/presentation`, served through exact read-only filesystem import
redirects. The payload journal and the actual Workshop archives keep their existing roles. The
proxy's `presentation.cpp` and fixture tests are listed in its component READMEs.

Fire, smoke, steam, explosions and blood under RTX are the package's own system, `nlfluid` ([`fluid/addon`, `fluid/native`](../fluid/README.md);
[ADR 0700](decisions/0700-fire-and-smoke-are-simulated-in-the-renderer.md) to [0703](decisions/0703-blood-is-a-liquid-beside-the-games-thread.md)).
The renderer simulates fire and smoke (`rtxfluid_*`, runtime patches 0261 and 0262); the client module `gmcl_nlfluid_win64.dll` tells it what burns
and simulates [blood](../fluid/native/BLOOD.md). [`tools/fluid_sprites.py`](../tools/fluid_sprites.py.md) lists the game's pictures that make room,
[`tools/fluid_i18n.py`](../tools/fluid_i18n.py.md) writes the page's seven languages, [`tools/qa/fluid_probe.lua`](../tools/qa/fluid_probe.lua.md)
sets up the scene for a check in the game. Shipped as part `fluid`.

Map windows and spawned glass are the package's own system, `nlglass` ([`glass/addon`, `glass/native`](../glass/README.md);
G1, [ADR 0070](decisions/0070-glass-overhaul.md)). `packages/fixes` still stores Glass-Rewrite-Remix, the GPL add-on it
replaced ([ADR 0040](decisions/0040-native-map-glass-debris.md),
[ADR 0061](decisions/0061-loose-glass-breaks-again-and-expires.md)), but `tools/package_fixes.py` leaves it out
(`RETIRED_ADDONS`); `tools/tests/test_glass_map.py` covers that retired add-on only.

Its tool "Glass & Optics" ([ADR 0681](decisions/0681-optical-things-are-made-with-one-tool.md)) makes prisms, lenses and other closed bodies
(`optics_shapes.lua`), gives them and the game's props a look of glass or metal (`optics.lua`, `optics_server.lua`, `optics_client.lua`,
`optics_panel.lua`), and tells the renderer through `glass/native/optics.cpp` what its slots stand for. The light that such things throw is the
renderer's ([ADR 0680](decisions/0680-light-through-glass-is-followed-from-the-lamps.md)); `caustics.lua` has its settings.
`tools/tests/test_nlglass_optics.py` covers the add-on, `test_caustics_optics` in the runtime fork the light's arithmetic.

The bundled Model Hotloader renderer now routes depth behavior by native shader-family detection.
Coverage is in tools/tests/test_hotloader_depth.py and hotloader_depth_harness.lua; see
[ADR 0041](decisions/0041-hotloader-remix-depth-materials.md).

Remix persistence regressions use [`tools/tests/test_remix_settings.py`](../tools/tests/test_remix_settings.py.md)
and its Lua widget/lifecycle harness. Common Remix numeric controls are unbound and selected
explicitly; startup replay is opt-in. Runtime patch 0008 adds atomic checked Save and non-destructive
failed Reload ([ADR 0044](decisions/0044-remix-settings-persistence.md)).

The companion's `nativeloader_toolgun.lua` redraws the live toolgun screen after upscaling with a
private viewmodel depth mask. Its LuaJIT regression harness is
[tools/tests/test_toolgun_screen.py](../tools/tests/test_toolgun_screen.py.md).
Runtime diagnostic policy and welcome behavior are recorded in
[ADR 0045](decisions/0045-diagnostic-consent-and-welcome.md).

`nativeloader_model_layers.lua` controls only owned transient outline suppression, with collision
protection and late-hash/proxy tracking. Native cutout traversal and acceleration-cache fixes are
recorded in [ADR 0048](decisions/0048-layered-alpha-cutouts.md); outline behavior is in
[ADR 0047](decisions/0047-ignore-incompatible-model-outlines.md). Client lifecycle coverage is
[tools/tests/test_model_layers.py](../tools/tests/test_model_layers.py.md).

## R6 T1 loader GPU policy

`loader/core/include/nl/performance.h` / `src/performance.cpp` hold pure GPU tier classification
and I2 serialization. `gpu_diagnostics.h` / `src/gpu_diagnostics.cpp` probe/prepare local GPU dump
state and atomically consume one-start requests. `activate` composes the two layer-priority slots;
`loader/proxy/runtime.cpp` applies them, `status` and `loader/cli/nlctl.cpp` report them, and
`loader/proxy/diagnostics.cpp` / `ui/mainmenu.js` show a localized menu tier preview (ADR 0062).

## R6 T3 companion telemetry

The client sampler [`nativeloader_vram.lua`](../companion/nativeloader/lua/autorun/client/nativeloader_vram.lua.md)
adds bounded local VRAM CSVs when the fixes expose the statistics API. Its archived
`nativeloader_vram_telemetry` switch defaults on. Offline coverage is in
[`test_companion_vram.py`](../tools/tests/test_companion_vram.py.md).

The same task adds an optional I2 performance-tier line and a direct **Memory and stability** guide
link in the RTX Remix tab. The player checklist is [STABILITY.md](STABILITY.md); the localized
menu/guide contract is covered by
[`test_companion_stability.py`](../tools/tests/test_companion_stability.py.md). The companion gettext
namespace has 21 new agent-written messages in six non-English catalogs, with English as source.

T1 review separates `presentation::prepare_main_menu` so activation supplies its effective layer
plan after writes, and vanilla fallback supplies an inactive plan. Core GPU diagnostics can reset
the one-start marker on off-mode RTX starts. Proxy `test_runtime.cpp` applies the real activation
code to fake DLLs to verify failed tier writes/reset attempts preserve RTX without a GPU reader.

R7-C extends `glass/native/` with `fracture.h/.cpp` (convex bisection) and
`tests/test_interaction.cpp`, and `glass/addon/lua/nlglass/` with `debris_scene.lua` (read-only bounded
Source snapshots), `debris_bullets.lua` (bounded final server pellet traces) and `debris_expiry.lua`
(descendant lifetime). The existing manager stages render replacement and exposes the per-player
switch. `tools/tests/glass_interaction_harness.lua` / `test_glass_interaction.py` cover the integration;
`tools/qa/nlglass_qa` adds the `interact` sequence and `tools/qa/nlglass_interaction_start.lua` starts it.
See [the report](handover/R7-C-report.md) and [native API](../glass/native/README.md).

R7-A adds the companion's
[`nativeloader_mmd_alpha.lua`](../companion/nativeloader/lua/autorun/client/nativeloader_mmd_alpha.lua.md):
bounded discovery of loaded Model Hotloader character materials and transient Remix texture tags,
joined with the saved MMD-alpha category by runtime patch 0017. Its LuaJIT lifecycle/budget tests
live in [`companion/tests`](../companion/tests/test_mmd_alpha.py.md). The existing
[`tools/qa/alpha_probe.lua`](../tools/qa/alpha_probe.lua.md) can temporarily tag its own ramp/plate
textures for Claude's game comparison, restoring the previous transient list afterwards.

R8-G glass support: `debris_detail.lua` plans exact small rigid groups; `debris_settings.lua` migrates
client collision flags; `debris_melee.lua` observes server swings/traces. `tools/qa/measure_nlglass.py`
compares saved/current offline workloads, while `nlglass_qa r8` covers delayed real weapons and
collision defaults. See [the QA sidecar](../tools/qa/nlglass_qa/lua/autorun/nlglass_qa.lua.md).

R9-G embeds preview planning in glass debris_detail.lua, native sound consumption in debris_draw.lua,
and bounded server explosion observation in server.lua, preserving the loader's exact trusted paths.
`tools/qa/measure_nlglass_r9.py` records paired fracture/handler/split and environment CPU costs;
`tools/qa/nlglass_qa` includes numeric R9 latency/velocity/explosion/water/sound/performance modes.

R11-A adds the packaged ToPBR driver regression in
[`tools/tests/test_topbr.py`](../tools/tests/test_topbr.py.md), backed by
[`topbr_harness.lua`](../tools/tests/topbr_harness.lua.md). Native ToPBR/game-map tests and their
fixture generator are GPL corresponding source under
[`packages/fixes/licenses/oversized-skinning/autopbr`](../packages/fixes/licenses/oversized-skinning/autopbr/Source.md).


R20-D adds `companion/nativeloader/lua/autorun/_nativeloader_effect_categories.lua`: automatic
Source particle/decal and blended-mesh categories for the session. Its LuaJIT contracts are
`companion/tests/effect_categories_harness.lua` and `test_effect_categories.py`. The guard also
tracks all ordinary camera closers ([ADR 0120](decisions/0120-camera-closers-share-the-guards-stack.md)).

R20-D's guard also installs the raster model-preview fallback at early/late startup, retains
callback preview intent, caches stable material identities and restores temporary studio
overrides. Runtime patches 0034/0035 add the private legacy filter mode and shared opacity helper
without expanding GPU records; see the [R20-D report](handover/R20-D-report.md).

R23: [`engine_guard`](../engine_guard/README.md) builds `gmcl_nlengineguard_win64.dll` and
`gmsv_nlengineguard_win64.dll` from one source ([ADR 0130](decisions/0130-an-engine-guard-for-lua-start-up.md)):
the material fallback guard (a detour of `materialsystem.dll`'s `$fallbackmaterial` read) and the start-up
watchdog, with SDK-free tests (`nl_engine_guard_tests`). They ship in the fixes part
([`package_fixes.py --lua-bin`](../tools/package_fixes.py.md)) and are recorded as repository builds
([`tools/ci/pins.json`](../tools/ci/pins.json)). The companion's
[`!!!!nativeloader_engine_guard.lua`](../companion/nativeloader/lua/autorun/!!!!nativeloader_engine_guard.lua.md) loads
them, with the message's words from [`nativeloader/engine_guard_words.lua`](../companion/nativeloader/lua/nativeloader/engine_guard_words.lua.md);
[`nativeloader/notice.lua`](../companion/nativeloader/lua/nativeloader/notice.lua.md) is the shared
top-right notice, which [`nativeloader_pbr_progress.lua`](../companion/nativeloader/lua/autorun/client/nativeloader_pbr_progress.lua.md)
uses while imported game PBR converts.

R25: the companion's [`nativeloader_dragdrop.lua`](../companion/nativeloader/lua/autorun/client/nativeloader_dragdrop.lua.md)
ends a spawn-menu drag that GMod can no longer end (its icon was painted on the screen for the rest of the session),
and the RTX fixes' ARC9 patch (`patcher/addons/cl_arc9.lua` in the fixes part) path-traces ARC9's magnified
scopes through a raytraced render target and keeps ARC9's 2D draws and screen copies away from its view model pass,
reading the screen right after it instead, so the gun is path traced
([ADR 0136](decisions/0136-arc9-scopes-path-traced.md)).

R26: [`fs_accel`](../fs_accel/README.md) builds `gmcl_nlfsaccel_win64.dll` and `gmsv_nlfsaccel_win64.dll` from one
source, the package's `load-accelerator` part with its add-on `nlloadaccel`
([ADR 0140](decisions/0140-the-load-accelerator.md)): import hooks on `filesystem_stdio.dll` answer failed lookups in
the loose add-on folders from directory listings, and `file.Find(pattern, <add-on title>)` is answered from an index
of GMod's add-on table. The companion's
[`menu/load_accel.lua`](../companion/nativeloader/lua/nativeloader/menu/load_accel.lua.md) installs it at menu start
in RTX starts, and [`menu/loading_status.lua`](../companion/nativeloader/lua/nativeloader/menu/loading_status.lua.md)
counts its answers in the load overlay. Recorded as repository builds ([`tools/ci/pins.json`](../tools/ci/pins.json)).

The second load speed-up round (2026-11-16): the accelerator also caches junctions, directory symbolic links (a missing
target answered "path not found", as Windows does) and the Model Hotloader's `mmdhl_*` character packs
([ADR 0239](decisions/0239-the-load-accelerator-caches-links-junctions-and-character-packs.md)); the Model Hotloader
builds its library once for a catalog burst, decodes manifests and rigs once and makes its warm characters ready once
the map runs in a game a player hosts ([ADR 0238](decisions/0238-the-hotloaders-map-start-work-once-and-after-the-map-runs.md);
[report](handover/load-speedup-2-report.md)). Since [ADR 0326](decisions/0326-a-game-a-player-hosts-makes-no-saved-character-ready-ahead.md)
a game a player hosts makes none ready ahead, and each character loads at its first use.

The third load speed-up round (2026-11-17): the accelerator's module records which blocks of which files a map load
reads and reads them ahead for the next load ([ADR 0242](decisions/0242-what-a-load-reads-read-ahead-for-the-next.md));
its add-on decodes ARC9's attachment icons when first drawn
([ADR 0240](decisions/0240-arc9s-attachment-icons-decoded-when-first-drawn.md)) and names a load's slowest hooks,
timers and net receivers, which the load overlay's end line repeats
([ADR 0241](decisions/0241-the-load-overlay-names-the-slowest-lua-callbacks.md); [report](handover/load-speedup-3-report.md)).

R28: the engine guard gains [`crash_report.cpp`](../engine_guard/README.md) (Windows Error Reporting's snapshot of the
game switched off in every realm, [ADR 0142](decisions/0142-no-crash-snapshot-of-the-game.md)). The companion's render
guard ([`_nativeloader_guard.lua`](../companion/nativeloader/lua/autorun/_nativeloader_guard.lua.md)) stops periodic
screen read-backs, makes a repeated font definition once and times the render callbacks it protects
([ADR 0143](decisions/0143-read-backs-font-definitions-and-slow-render-hooks.md)); the new
[`nativeloader_lag_report.lua`](../companion/nativeloader/lua/autorun/nativeloader_lag_report.lua.md) is the console
command that lists the most expensive hooks with their add-ons, with its harness
[`companion/tests/test_lag_report.py`](../companion/tests/test_lag_report.py.md). The fixes' light updater keeps a draw
list ([ADR 0144](decisions/0144-the-light-updater-draws-what-the-runtime-needs.md), [packages/fixes](../packages/fixes/README.md)).

Material colours above 1 (2026-11-11): the engine guard gains [`colour_cap.cpp`](../engine_guard/README.md), which wraps
`shaderapidx9.dll`'s four float colour functions in Remix starts so a tint above 1 reaches the runtime's texture factor
as 1 instead of a wrapped byte ([ADR 0190](decisions/0190-material-colours-above-1-capped-for-remix.md)), with the
end-to-end `nl_engine_guard_colour_tests` and its stand-in `shaderapidx9.dll` and Remix `d3d9.dll`.

The load's wait and estimate (2026-11-14, branch `qol-load`): the engine guard gains
[`load_activity.cpp`](../engine_guard/README.md) (what the sampled main thread is doing: RTX Remix, add-on scripts, the
spawn menu, game files) and [`load_eta.cpp`](../engine_guard/README.md) (the countdown, the bar and the history file).
The overlay stays after "Ready to play!" until the game runs steadily
([ADR 0214](decisions/0214-after-ready-to-play-the-overlay-stays-until-the-game-runs.md)), and
[`menu/loading_status.lua`](../companion/nativeloader/lua/nativeloader/menu/loading_status.lua.md) learns the wait from
the loads before, kept in `garrysmod/data/nativeloader/load_times.txt`
([ADR 0215](decisions/0215-the-loads-estimate-learned-from-the-loads-before.md)).

## VR in the RTX package

VR V1 was approved by the user and merged on 2026-11-10 ([report](handover/VR-V1-report.md)). The loader deploys the
fifteenth package part through its existing native rules; it does not start VR. The companion page starts the
module, the module owns OpenVR, the add-on owns the game camera, and the runtime owns eye output
([ADR 0145](decisions/0145-vr-in-the-rtx-package.md)).

| Path | What it owns |
|---|---|
| [`vr/native`](../vr/native/README.md) | The C++20 client module, `gmcl_nlvr_win64.dll`: worker lifecycle, module-relative SDK discovery, input, predicted tracking, haptics, owned overlays, native quit acknowledgement and the Lua boundary. `lua_policy.h:9` refuses Lua DLL/manifest keys and limits capture/timeline names to the fixed data root. `include/rtxvr_api.h` is the version 4 wire interface, checked against the runtime's copy; it adds focus-loss and wait-error counts. IPD events are applied during pose acquisition. |
| [`vr/native/tests`](../vr/native/README.md) | Stand-in OpenVR and runtime DLLs, lifecycle/failure/security tests, pose and timeline maths, overlay placement/visibility, C ABI layout and a native real-session host. No real SDK is initialized by the offline tests. |
| [`vr/native/probe`](../vr/native/probe/README.md) | `vrprobe.exe`, a development executable for SDK discovery, extension inventories, a reference Vulkan submission and long unworn-headset runs; parsers and CLI tests. It never ships. |
| [`vr/native/spike_s4`](../vr/native/spike_s4/README.md) | The guarded material-queue experiment and its PoC driver. Its observations support the camera-ring decision; its private-ABI probe is absent from production. |
| [`vr/addon`](../vr/addon/README.md) | A late-loaded client file, with no autorun: one pose/camera per engine frame, last-camera reuse, recenter, reversible view-model/body suppression and the exact-sized wrist canvas. |
| [`vr/input`](../vr/input/README.md) | The action manifest and Index, Touch and Vive bindings. These four JSON files are deployed as real files for SteamVR. |
| [`nativeloader_vr.lua`](../companion/nativeloader/lua/autorun/client/nativeloader_vr.lua.md) | The companion's VR page and console commands, local-host/conflict checks, state and error text, scale/warnings, Start/Exit/Recentre and a paused-capable PreRender poll. The six companion catalogs contain its translations. |
| [`tools/vr_session.py`](../tools/vr_session.py.md) and [`vr_session.lua`](../tools/vr_session.lua.md) | The production PoC session driver and its client probe: both shared locks, snapshot and verified rollback, deterministic timelines, counters, CPU/GPU timings, native captures, frame-progress checks and complete console records. The driver alone selects `NLVR_TEST_ROOT` under `out`. |
| `tools/tests` ([wire check](../tools/tests/test_vr_integration.py.md)) and `companion/tests` ([Lua tests](../companion/tests/test_vr.py.md)) | The wire-header identity/package/driver checks and LuaJIT page/add-on harnesses. The add-on tests exercise camera authority, duplicate queries, failed native calls and cleanup without a headset. |
| [`third_party/openvr`](../third_party/openvr/README.md) | Valve's unchanged v2.15.6 header and BSD-3-Clause licence. The pinned SDK DLL is fetched and indexed separately, not linked into the module. |
| [`packages/vr`](../packages/vr/README.md) | The indexed, xz-compressed module and SDK DLL inputs, with their build/provenance records. The packager reads the Lua and input files from their source folders. |
| [`runtime`](../runtime/README.md) | Patches 0042 to 0071 add the C API and CPU maths, device-owned VR output, centre projection, nearest-visible-surface warp, overlay copies, captures, fine profiling and render-side pacing. In the recorded fork, `rtx_vr.cpp`/`.h` own output, resources and SDK-call exclusion; `rtx_vr_math.h` owns coverage and the camera ring; `rtx_vr_api.h` is the wire copy; `rtx/pass/vr/vr_warp.comp.slang` and `vr_warp.h` implement the depth warp. Camera, injection, target and device hooks connect these to the existing pipeline, and `tests/rtx/unit/test_vr_math.cpp` tests the maths and runtime policies. |

The runtime source paths above are under `src/dxvk/rtx_render` for C++ and `src/dxvk/shaders` for shaders in
the fork. The second-review source is `d29445c5`, patches through 0071. Its `rtx_vr_exports.h` declares the exported entry points, `rtx_vr_png.h` writes
capture PNGs, and `rtx_vr_timing.h` names the fine stages and accounts for covered GPU command intervals.
`rtx_vr_policy.h` holds the tested camera, context-ownership, allocation, focus and bounded-record policies.
This repository stores their patches, not a second source checkout. The active Start
flag moves WaitGetPoses after submission on the render side. The module predicts poses without waiting for a
frame completion ([ADR 0147](decisions/0147-frame-poses-and-render-side-pacing.md)).

## VR V2/V3 integration (2026-11-11, in `main` since 2026-11-12)

The fixed client/server composition roots load only at Start. `vr/addon/lua/nlvr/core/`
owns frames/play space, claimed mirrored input, overlay lifecycle, validated tick networking
and reverse cleanup. The dormant companion server stub owns the sole off-state receiver and
activates only for the single-player player/listen host.

| Component | Responsibility |
|---|---|
| `modules/cl_hands.lua`, `cl_hands_pose.lua` | c_arms world models, five curls/four splay values, brush/finger envelope and lazy ghost overlays; unsafe solid starts suppress the model. |
| `modules/cl_move*.lua`, `sv_move.lua` | Authoritative hull room walking, same-frame room view prediction, buffered motor interpolation, turns, server teleport/mantle checks, crouch/flight/calibration and overlay comfort. |
| `modules/cl_ui*.lua` | Borrowed sandbox panels, laser capture, hand-ray properties, window source and focus-scoped text; the companion owns options and the single native event reader. |
| `modules/cl_interact.lua`, `sv_interact*.lua` | Server proxies, protected nearest surface/bone holding, two-hand springs, history throws, gloves, use/kit triggers, climbing, contact damage and haptics. |
| `vr/native/sim_device.*` | Launcher-only recorded Index backend and timed input without loading OpenVR; native keyboard/splay/overlay ownership remain in Session. |
| [Combined runner](../companion/tests/vr_combined_session.py.md) | One all-module feature sequence plus unchanged full-rate rendered-view latency/smoothness probes, with separate fatal subsystem receipts. |
| [Measurements](../tools/vr_measure.py.md), [clock build](../tools/vr_measure_build.ps1.md) | Covered GPU brackets, true game-thread CPU/cycles, engine network-send accounting; development helper never ships. |
| [Flat parity](../tools/vr_flat_parity.py.md), [no-Pillow look](../tools/vr_look_check.py.md) | Alternating complete-package controls and an actual fresh-venv manual-path run. |

Every capture carries a semantic handle/role manifest; the session driver does not infer the
wrist/panel/window/keyboard/marker from its dimensions or order. All production modules remain
absent off. The native path never grants arbitrary Lua DLL, HWND, manifest or capture roots.

Q's bounded native overlay allowance is 32 for all hands/movement/UI roles together. The
window-source function uses `vr/native/include/rtxvr_api.h`; native window input is scoped to
the owned game window. The development clock helper is staged in both realms only for tests;
client FrameNumber and server-tick denominators, callbacks, cycles and CPU time stay distinct.


## V2--V4 integration components (Q4 review draft, 2026-11-12)

In `main` since 2026-11-12 (approved by the user, `7a149d76`). What the final runs covered and what stayed open is in
the [report](handover/VR-V4-report.md).

| Folder/component | Responsibility |
|---|---|
| `vr/addon/lua/nlvr/core/` | Session/module ownership, input claims, network, space, overlays and camera ownership. `cl_frames.lua` composes raw/aim/hand/wrist controller frames; `cl_hand_model.lua` builds anatomical hand geometry; `cl_view_hooks.lua` owns CalcView under stock/ULib libraries; `cl_core.lua` preserves 3D noclip direction under weapon aim. |
| `vr/addon/lua/nlvr/modules/` hands/move/UI/interact | V2/V3 physical hands, locomotion/comfort, panels and physical interaction. `sv_interact.lua`, `sv_interact_actions.lua`, `sv_interact_physics.lua` expose server hand ownership, honor passive Use claims and register transient released projectiles. |
| `vr/addon/lua/nlvr/modules/` weapons | `cl_weapons.lua`, `cl_weapons_model.lua`, `sv_weapons.lua`, `sh_weapons.lua`: world-model grip/aim, shots/projectiles/melee, foregrip and camera override lifecycle. Model-owned grip regions and the physgun emitter remain independent of K/T's local points. |
| `vr/addon/lua/nlvr/modules/` reload | `cl_reload.lua`, `sv_reload.lua`, `sh_reload.lua`: physical magazine/shell/bolt/rocket handling, engine reload guards, button reload and ammunition overlay. |
| `vr/addon/lua/nlvr/modules/` tools | `cl_tools.lua`, `cl_tools_controls.lua`, `cl_tools_presentation.lua`, `cl_tools_wheel.lua`, `cl_tools_beam.lua`, `sv_tools.lua`, `sv_tools_rotation.lua`, `sh_tools_math.lua`: wheel, tool information, native physgun controls/rotation and beam ownership. |
| `vr/native/` | OpenVR session/input/overlay ownership, recorded simulation and controller frames (`controller_frames.cpp/.h`); native bound 32 overlays, runtime bound 16 pending source requests between drains. |
| `vr/input/` | Action manifest and per-controller bindings, logical dominant/off-hand mapping. |
| `companion/tests/fixtures/` | Recorded Index references and independently selected posed-mesh grip landmarks (`vr_weapon_grips.json`, `vr_v4_weapon_grips.json`). |
| `companion/tests/vr_hook_fixture.lua` | One original stock/ULib-compatible hook library shared by all module harnesses and the private in-game test add-on. |
| `companion/tests/vr_fixture_frames.*` | Natural-palm/raw-pose test conversion and tip-origin laser aiming; preserves raw live-component status and labels recorded fallbacks. |
| `companion/tests/vr_v4_geometry.py`, `vr_v4_meshes.lua` | All-class both-hand capture matrix and independent posed-mesh export; no production binary or game asset is committed. |
| `companion/tests/vr_q4_flight.*`, `vr_q4_integration.*` | Actual armed noclip witnesses and one all-module, two-cycle ULib session with mandatory semantic reducers and private fixture staging. |
| `companion/tests/vr_combined_session.py` and helpers | Full V2/V3 functional, temporal, review and overlay scenarios; their last results are in the [report](handover/VR-V4-report.md). |
| `tools/vr_measure.py`, `vr_flat_parity.py` | CPU/GPU accounting and alternating complete-package flat controls. They were last run on packages before the final one ([report](handover/VR-V4-report.md)); simulated frame counts do not stand in for them. |


`tools/vr_crash.py` supplies the shared driver's bounded read-only minidump/exception-stack
classifier and verified WER evidence copy. `tools/tests/test_vr_crash.py` generates portable
AMD64 dump fixtures and tests the one-retry boundary without launching a target. See the
[reviewed rule](handover/VR-V4-crash-review.md); no production crash workaround is applied.


`companion/tests/vr_v4_fixture.py` and `tools/tests/test_vr_v4_fixture.py` are Q4 WIP
adapter groundwork for physical-control/dominant-hand layout and calibration. Three pure
layout tests pass; W/K/T entry points are not yet wired, and no runtime acceptance is
claimed for this draft. Work stopped at the second reviewed fixes-module crash.


`vr/addon/lua/nlvr/core/sh_move_basis.lua` is the shared active-VR client/server
SetupMove adapter for Source's pitch-sensitive ladder/swim movement; weapon commands
retain their aim. Review mutations independently exercise collision invalidation,
per-control/hand ownership and deferred projectile feedback.


`cl_weapons_mesh.lua` measures stock shaft/barrel geometry at authored pose for actual
hand-specific melee reach. `companion/tests/vr_mesh_witness.lua`, `vr_mesh_measure.py`
and `fixtures/vr_mesh_witnesses.json` provide independent raw-mesh/hand-bone metrology;
no product grip coordinates are used as witness. `vr_hook_addon.lua` keeps real competing
callbacks through restart. `vr_review_safe.*` is the permitted retained-target limited
check; `vr_full_sequence.py` is the gated future fixed-package sequence, not executed now.


Q second-review measurement tools: companion/tests/vr_mesh_fixture.py regenerates independent authored-bone/mesh fixtures from declared raw exports only; vr_medium_poc.py/.lua and vr_medium_server.lua run the limited permanent-world ladder/water simulation with both locks. tools/tests/test_vr_mesh_fixture.py, test_vr_medium_poc.py and test_vr_review_docs.py enforce regeneration/observer/docs contracts.

Q second-review stock verification: `tools/tests/test_vr_manifest_pins.py` covers the
explicit-manifest snapshot/rollback contract when field and PoC depot revisions differ.
The driver forwards matching cached official manifests without writing Steam files.

`companion/tests/vr_finger_witness.lua` is private combined-session metrology: actual engine bone-parent rotation snapshots, independent of motor command Euler components. It is not packaged.

The [renderer frame probe](../tools/qa/renderer_frame_probe.lua.md) runs the camera, sky and post-effect regression cases in the PoC.

The [Modern House geometry probe](../tools/qa/repeated_mesh_probe.lua.md) measures real rendered frames in the courtyard and moving hallway with PBR enabled. The [prop lifecycle probe](../tools/qa/repeated_mesh_lifecycle.lua.md) holds a fixed camera on transitions between merged and shared geometry.

The CPU sampler attributes thread CPU time to modules, functions and callers during a marked scene. The GPU trace report accounts for command time by pass between real rendered frames and compares captures. Both run outside the game. [CPU sampler](../tools/qa/cpu_sampler.py.md) · [GPU trace report](../tools/qa/gpu_trace_report.py.md)

The hook signature audit reads the RTX fixes' byte signatures from their sources and says, against a game build's DLLs, whether each detour starts at a function's entry (ADR 0291). It runs outside the game and reads only. [Hook signature audit](../tools/qa/hook_signature_audit.py.md)

The loader route audit reads a game install's executables and `launcher.dll` and says which of the loader's two start-up routes is available there and which one the loader would take (ADR 0308): the check for the day after a game update, before any game is started. [Loader route audit](../tools/qa/loader_route_audit.py.md)

**The performance round "turbo" (2026-12-23, [report](handover/turbo-report.md)).** What it added, by part:

| Where | What |
|---|---|
| Model Hotloader natives ([source](../packages/model-hotloader/source/Source.md)) | `skin_stream.*` and `skin_packet.hpp` make a character's vertices where they are drawn (ADR 0519); `scene_shape_cache.hpp` holds the scene's shapes in rows; `lua_json.hpp`, a decoder of the natives' own, is not used, because its last bits differ from the game's; `pictures.*` and `picture_textures.*` give pictures to the game in strips and are switched off (ADR 0517). Native tests `skin_stream_tests`, `loading_tests`, `lua_json_tests`, `shared_cache_tests` |
| RTX fixes | The twenty-eighth native patch [draw-cost](../packages/fixes/licenses/oversized-skinning/draw-cost/README.md): the texture tracker's short path (ADR 0513), with a made-up engine that runs the released and the new tracker side by side ([`test_draw_cost.py`](../tools/tests/test_draw_cost.py.md)) |
| Runtime | Patches 0154-0162, their files and options in [runtime/README.md](../runtime/README.md); gate test [`test_runtime_turbo.py`](../tools/tests/test_runtime_turbo.py.md) |
| Rules for all our Lua, read from LuaJIT's bytecode ([`lua_bytecode.py`](../tools/tests/lua_bytecode.py.md)) | [`test_lua_load_stores.py`](../tools/tests/test_lua_load_stores.py.md) and [`test_lua_open_locals.py`](../tools/tests/test_lua_open_locals.py.md): no store that the collector does not hear of (ADR 0521); [`test_lua_hook_returns.py`](../tools/tests/test_lua_hook_returns.py.md): no hook that returns a value by accident |
| Harnesses in `tools/tests` | [`test_hotloader_library_briefs.py`](../tools/tests/test_hotloader_library_briefs.py.md) (ADR 0514), [`test_hotloader_first_character.py`](../tools/tests/test_hotloader_first_character.py.md) and [`test_material_pipeline.py`](../tools/tests/test_material_pipeline.py.md) (ADR 0517), [`test_entity_draw.py`](../tools/tests/test_entity_draw.py.md) (ADR 0520) |
| `tools/qa` | [`character_frames.lua`](../tools/qa/character_frames.lua.md): a client probe that times the frames of a test copy with one and two imported characters |

**The round "alive" (2026-12-24, [report](handover/alive-report.md)).** What it added, by part:

| Where | What |
|---|---|
| Model Hotloader, who is here (ADR 0529) | [`carrier.lua`](../packages/model-hotloader/mmd_hotloader/lua/mmdhl/carrier.lua.md) and [`instances.lua`](../packages/model-hotloader/mmd_hotloader/lua/mmdhl/instances.lua.md): `mmdhl.CharacterKind`, `mmdhl.Characters` and the hooks `MMDHLCharacterAppeared`, `Changed` and `Gone`, which everything that gives characters something listens to |
| Model Hotloader natives ([source](../packages/model-hotloader/source/Source.md), ADRs 0536, 0537) | `life.*`, `life_face.cpp`, `life_anatomy.cpp`: breath, looks, blinks, faces, lips, hands ([LIFE.md](../packages/model-hotloader/source/LIFE.md)); `wet.*`: wet characters, with the renderer's interface `rtx_wet_api.h`; `skin_stream.*`: an expression uploads what it moves, torn parts stay on the fast path. Native tests `life_tests`, `wet_tests`; `life_film` draws the layer without the game |
| Model Hotloader, bodies and voices (ADR 0539) | [`life_sound.lua`](../packages/model-hotloader/mmd_hotloader/lua/mmdhl/life_sound.lua.md): falls, dragging, steps, the voices' table |
| Model Hotloader, life and feelings (ADRs 0531, 0532) | [`life.lua`](../packages/model-hotloader/mmd_hotloader/lua/mmdhl/life.lua.md) and the files its page lists: a mind for each character on the server, what is told to the natives, voices, the page **Life and Feelings**, the peace with the Workshop's EEER; [`life_body.lua`](../packages/model-hotloader/mmd_hotloader/lua/mmdhl/life_body.lua.md): what a ragdoll's muscles want. Harness [`test_hotloader_life.py`](../tools/tests/test_hotloader_life.py.md) |
| The Dynamic Active Ragdoll (on by default since [ADR 0578](decisions/0578-the-dynamic-active-ragdoll-is-on-by-default.md); ADRs 0533 to 0535, 0562, 0563) | [`active_muscles.lua`](../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active_muscles.lua.md), [`active_acts.lua`](../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active_acts.lua.md) and [`active_moves.lua`](../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active_moves.lua.md): a character's own muscles, looks and reactions; module `nldelirium` 0.7.0 ([`delirium/native`](../delirium/native/README.md)) with `Pause` and `GetUpPace` |
| The part [`sounds`](../packages/sounds/README.md) (ADR 0538) | The add-on `nlsounds` and its five archives, which are not in git; [`build_sounds.py`](../tools/sound/build_sounds.py.md) in `tools/sound` makes them and the Lua tables from masters and two lists (`voices.json`, `bank.json`), with `clips.json`, what lies in them; [`adpcm.lua`](../tools/sound/adpcm.lua.md) is its encoder, [`package_sounds.py`](../tools/package_sounds.py.md) the packager |
| RTX Water ([page](../packages/fixes/garrysmod/garrysmod/addons/rtx_water/lua/rtx_water/cl_contacts.lua.md), ADRs 0540 to 0543) | Lua: contacts part by part, white water, what runs off, mist, wet marks, drops on the view, sounds, riding and standing; native core Version 6: the patch `rtxwater-alive.patch` with [its copies](../packages/fixes/licenses/oversized-skinning/rtxwater/alive/source/rtx_water/README.md); its pictures: [`water_textures.py`](../tools/water_textures.py.md) |
| [Glass](../glass/README.md) (ADRs 0550 to 0553) | `shape.lua` and `look.lua` (the look), `sounds.lua`, `debris_crumbs.lua` (what is no body); the Remix mod `nlglass_rtx` and the tag textures from [`tools/glass`](../tools/glass/materials.py.md) |
| Runtime | runtime patches 0163 to 0204 (ADRs 0544 to 0549, 0554 to 0559, 0570, 0573, 0580, 0581), their files, exports and options in [runtime/README.md](../runtime/README.md) |
| Companion | The first-run table without RTX Water and the glass ([`classic_defaults.py`](../tools/classic_defaults.py.md), ADRs 0540, 0551) |
| Companion, the guide | The page **Things to try**, and water, glass and characters as they are today ([`guide_pages.lua`](../companion/nativeloader/lua/nativeloader/guide_pages.lua.md)); [`test_companion_guide_labels.py`](../tools/tests/test_companion_guide_labels.py.md) finds a name in the guide that its page does not have |
| Model Hotloader, the last moments and drowning (ADRs 0564, 0565) | [`life_last.lua`](../packages/model-hotloader/mmd_hotloader/lua/mmdhl/life_last.lua.md), [`life_drown.lua`](../packages/model-hotloader/mmd_hotloader/lua/mmdhl/life_drown.lua.md), [`life_burden.lua`](../packages/model-hotloader/mmd_hotloader/lua/mmdhl/life_burden.lua.md) |
| Model Hotloader, who is seen (ADRs 0562, 0575) | [`seen.lua`](../packages/model-hotloader/mmd_hotloader/lua/mmdhl/seen.lua.md): the watch, the wait at a spawn, the list of an add-on that hides |
| Glass, loose (ADRs 0567, 0568) | `grains.*`, `grain_view.*`, `sheet.*` in [`glass/native`](../glass/README.md) |
| Companion, switches (ADR 0572) | the page **New effects** ([`nativeloader_effects.lua`](../companion/nativeloader/lua/autorun/client/nativeloader_effects.lua.md)), the renderer's options ([`renderer_options.lua`](../companion/nativeloader/lua/nativeloader/renderer_options.lua.md)), rows for a narrow column ([`panel_rows.lua`](../companion/nativeloader/lua/nativeloader/panel_rows.lua.md)) |
| Rules for all our Lua | [`test_lua_engine_calls.py`](../tools/tests/test_lua_engine_calls.py.md): no `file.AsyncRead`, whose answer outlives its map |
| Harnesses in `tools/tests` | [`test_sounds.py`](../tools/tests/test_sounds.py.md), [`test_hotloader_body_sound.py`](../tools/tests/test_hotloader_body_sound.py.md), [`test_rtx_water_contacts.py`](../tools/tests/test_rtx_water_contacts.py.md), [`test_rtx_water_alive.py`](../tools/tests/test_rtx_water_alive.py.md), [`test_water_textures.py`](../tools/tests/test_water_textures.py.md), [`test_glass_look.py`](../tools/tests/test_glass_look.py.md) |

### The live renderer switch (2026-12-28)

RTX and Source's own shaders on one device ([ADR 0599](decisions/0599-source-materials-on-the-live-device.md)), with
what the [review of pull request 64](handover/pr64-review-report.md) changed:

| Where | What |
|---|---|
| [`engine_guard`](../engine_guard/README.md) | `material_mode.*`: the fixed shaders and the old device's answers for RTX, then the live switch (ADR 0640). `shader_names.*`, `slot_hooks.h`, `image_memory.h`, `source_marker.*` (the note for the next start), `texture_keep.*` and `shadow_depth.*` (ADR 0634), `window_messages.*` (ADR 0647), `model_files.*` (ADR 0648), `decal_cache.*` (ADR 0649), `mesh_fields.*` (ADR 0650), `read_ahead.*` (ADR 0740), `prop_light.*` (ADR 0741), `world_lists.*`, `raster_mode.h` (the runtime's switch). `nl_engine_guard_material_tests` runs all of it end to end with stand-ins of the game's modules in `source_fakes/` |
| Runtime | Patches 0209, 0211 to 0219 (the switch) and 0220 to 0250 (the review), their files and options in [runtime/README.md](../runtime/README.md). Gate tests [`test_source_presentation.py`](../tools/tests/test_source_presentation.py.md), [`test_source_device.py`](../tools/tests/test_source_device.py.md), [`test_dlfg_hudless.py`](../tools/tests/test_dlfg_hudless.py.md) |
| Companion, client | [`nativeloader_renderer.lua`](../companion/nativeloader/lua/autorun/client/nativeloader_renderer.lua.md): the controller, the order of a switch and its events, map remasters (ADR 0643). [`_nativeloader_material_writes.lua`](../companion/nativeloader/lua/autorun/_nativeloader_material_writes.lua.md), beside the render guard: what Lua wrote on materials, written again (ADR 0633) |
| Companion, menu | [`menu/renderer.lua`](../companion/nativeloader/lua/nativeloader/menu/renderer.lua.md): the Map renderer panel, MSAA, lights on models, the restart notice |
| RTX fixes, native | [raster-lighting](../packages/fixes/licenses/oversized-skinning/raster-lighting/README.md), [fsr-quality](../packages/fixes/licenses/oversized-skinning/fsr-quality/README.md) and [renderer-change](../packages/fixes/licenses/oversized-skinning/renderer-change/README.md) (the hold for the reload, textures let go, Source's skinning; ADR 0641), with [`test_renderer_change.py`](../tools/tests/test_renderer_change.py.md) |
| RTX fixes, Lua | The session's settings, lamps, painted skies, mirrors, weapon patches and custom renderers in Source (ADR 0646), with [`test_fixes_switch.py`](../tools/tests/test_fixes_switch.py.md); RTX Water in Source (ADRs 0630, 0644); the Poolrooms remaster, with [`test_poolrooms_renderer.py`](../tools/tests/test_poolrooms_renderer.py.md); Seamless Portals, with [`test_render_mesh_entities.py`](../tools/tests/test_render_mesh_entities.py.md) |
| [Glass](../glass/native/README.md#source-display) | `source_view.cpp`: loose glass for Source, mesh by mesh; [`look.lua`](../glass/addon/lua/nlglass/look.lua.md): its light (ADR 0645). `test_source_view.cpp` |
| Model Hotloader ([source](../packages/model-hotloader/source/Source.md)) | The natives follow the shaders in use: damage masks (ADR 0631), hardware skinning in Source, and the last patch, `renderer-change-20261228`; props keep their pictures and get tangents for Source ([README](../packages/model-hotloader/README.md)) |
| `tools/qa` | [The switch probe](../tools/qa/renderer_switch_probe.lua.md), [quick reversals](../tools/qa/renderer_reversal_probe.lua.md), [the water](../tools/qa/renderer_water_probe.lua.md) and the pixel checks of [the menus](../tools/qa/renderer_menu_pixels.py.md) and [the water](../tools/qa/renderer_water_pixels.py.md) |
| `tools/tests` | [`test_renderer_switch.py`](../tools/tests/test_renderer_switch.py.md): the real controller, menu script and probes in a stand-in of the game's frames; [`test_material_writes.py`](../tools/tests/test_material_writes.py.md) |

**Both engine lines ([ADR 0309](decisions/0309-the-packages-native-modules-on-both-engine-lines.md)).** Garry's Mod's default, prerelease and dev branches run another engine build than the x86-64 branch, so each native module of the package is right on both or stays off on the one it does not know:

| Component | What it does for the second line |
|---|---|
| [`engine_guard`](../engine_guard/README.md) | `game_root.cpp` takes the game's folder from the module's own place; `render_recipes.cpp` and `render_recipe_write.cpp` apply the classic line's forms of four of the loader's render recipes, on that line's engine only, each write with the other threads stopped; `guard.cpp` knows the fallback call site's second shape |
| [`fs_accel`](../fs_accel/README.md) | `addon_index.cpp` asks the file system's factory (`VFileSystem022`) where `lua_shared.dll` exports no file system |
| The RTX fixes' client module (`packages/fixes`) | Built twice from one source: `gmcl_RTXFixesBinary_win64.dll` for the x86-64 branch, `gmcl_RTXFixesBinaryMain_win64.dll` for the others. The twenty-first native patch, [`engine-lines`](../packages/fixes/licenses/oversized-skinning/engine-lines/README.md), holds the per-line tables, the check at open and the game's folder from the module's place; the add-on's Lua asks for the module of the layout it finds and, at a mismatch, for the other |
| [`tools/ci`](../tools/ci/README.md) | `build_modules.ps1` builds both fixes binaries from `pins.json`'s two sets of pins; `patches/` holds what the pinned headers need to build for 64-bit Windows and to match the game's binaries; `classic-exports/` and [`classic_exports.py`](../tools/ci/classic_exports.py.md) hold the export lists the classic import libraries are generated from |
| [`tools/qa/hook_signature_audit.py`](../tools/qa/hook_signature_audit.py.md) | `--line X` or `--line classic`: each line's signatures against that line's DLLs |

RTX Water's native module and the debug module are built for both lines as well ([ADR 0319](decisions/0319-rtx-water-and-the-debug-module-on-both-engine-lines.md)): `gmcl_rtxwater_win64.dll` and `gmcl_rtxdebug_win64.dll` for the x86-64 branch, `gmcl_rtxwaterMain_win64.dll` and `gmcl_rtxdebugMain_win64.dll` for the others; `RTXFixesLoadNative` asks for the one of the layout it finds.

The Dynamic Active Ragdoll ([ADR 0303](decisions/0303-active-ragdolls-with-delirium-physics.md), on by default since [ADR 0578](decisions/0578-the-dynamic-active-ragdoll-is-on-by-default.md)) adds [`delirium/native`](../delirium/native/README.md), the Rust crate of the server module `gmsv_nldelirium_win64.dll` (Delirium Physics at a pinned commit, GPL-3.0-only as built), the package part [`packages/delirium-physics`](../packages/delirium-physics/README.md), under `tools/ci` the build script [`build_delirium.ps1`](../tools/ci/build_delirium.ps1.md) with its pin and cache key, and under `tools/tests` [`test_hotloader_active.py`](../tools/tests/test_hotloader_active.py.md) with its LuaJIT harness. The Lua is the Model Hotloader's (`mmdhl/active_model.lua`, `active.lua`, `active_ui.lua`). [Report](handover/active-ragdoll-report.md) Its second round ([ADR 0305](decisions/0305-active-ragdolls-body-shapes-and-get-up.md)) adds the server's `mmdhl/active_body.lua` (a character's 18 colliders in the game's physics), `src/getup.rs` in the crate (the engine's playroom's get-up motions, which the build script cuts out of the pinned commit: `pins.json`, `delirium.getup`), and six scenarios in the harness. [Report](handover/active-ragdoll-round2-report.md) Its third round ([ADR 0307](decisions/0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md)) adds the server's `mmdhl/active_world.lua` (the ground, the walls as the engine's boxes, what breaks, deep water) and `mmdhl/active_weapon.lua` (a held weapon, who hit the body, what each hand does), each client's `mmdhl/active_hands.lua` (the fingers), six functions in the module (59: a shot that passes, a dive, an attacker and the moment for a shot, the staged fall, the takeover's ease) with a standing body's planted feet, and twelve scenarios in the harness (30). [Report](handover/active-ragdoll-round3-report.md) Its fourth round ([ADR 0310](decisions/0310-active-ragdolls-a-driven-ragdoll-and-lasting-states.md)) adds the server's `mmdhl/active_drive.lua` (the loop between a ragdoll the game's physics moves and the engine: the module's `Host`, `Sync`, `Lead`), the crate's `tests/hosted.rs` (that loop against a made-up game with joints), a second change to the engine's source at build time (`pins.json`, `delirium.relay`), and three scenarios in the harness. [Report](handover/active-ragdoll-round4-report.md)
