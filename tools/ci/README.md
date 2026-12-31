# tools/ci

R20-A release announcement: after a GitHub loader release exists, its maintainer edits
`companion/nativeloader/resource/loader-release.json` to that released version and the exact
`https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/tag/v<version>` page, runs the
Release gate and opens a pull request. Once a person has merged it
([ADR 0661](../../docs/decisions/0661-only-a-person-merges-to-main.md)), the Workshop package carries the reminder. Keep this
hand-edited record at 0.14.0 during 0.15.0 development; CMake is not its source. Publishing a new
bootstrap and updating this record are separate release steps. The record adds no manifest key
or minimum loader requirement ([ADR 0115](../../docs/decisions/0115-released-loader-record-and-reminders.md)).

What GitHub's package workflow ([`.github/workflows/package.yml`](../../.github/workflows/package.yml))
builds the RTX package's native binaries from, and the scripts it runs (R16,
[ADR 0106](../../docs/decisions/0106-the-rtx-package-built-on-github.md)). The package's native binaries come
from the run, with three exceptions: each is compiled from a pinned source, or downloaded from its publisher and
checked against a pinned SHA-256. The Model Hotloader's natives are built from the source copy in
`packages/model-hotloader/source` ([ADR 0107](../../docs/decisions/0107-the-model-hotloaders-natives-built-from-a-source-copy.md)).
The exceptions come from `packages/` as they are, and the run's report lists them so: `fixes/loader/`'s `winmm.dll` and
`wsock32.dll`, the files of a published loader release with their signed update record
([ADR 0323](../../docs/decisions/0323-the-loader-update-delivered-with-the-rtx-package.md)), and
`runtime/files/rtxio.dll`, RTX IO 7 ([ADR 0423](../../docs/decisions/0423-the-runtime-ships-rtx-io-7-so-windows-10-can-load-it.md)).

| File | What |
|---|---|
| [`pins.json`](pins.json) | The sources and tools: garrysmod_common and its submodules, premake 5.0.0-beta2 (archive SHA-256), the RTX fixes' public base commit with the GPL patches from `packages/fixes/licenses` and the object ids of the patched native tree they give (`patched_tree`; R19), RTX Water's commit (native Version 4) with its patches and recorded tree (`rtxwater_patches`, `rtxwater_tree`), the debug module's recorded checkout and its two patches (engine lines, lua-safety), and the bridge's source copy in `packages/`, this repository's own modules (`repository_builds`: their sources and the record of what the copies in `packages/` were built from, `packaged`), and the files that are fetched (`fetched`: URL, size, SHA-256, a member of an archive, files a packager takes out of them) |
| [`repo_builds.py`](repo_builds.py.md) | The record of what this repository's own modules in `packages/` were built from, which [`check_repo.py`](../check_repo.py.md) checks; `refresh` builds a module, checks what the build read, and imports it only when it is another image ([ADR 0126](../../docs/decisions/0126-a-record-of-what-this-repositorys-modules-were-built-from.md)) |
| [`build_hotloader.ps1`](build_hotloader.ps1.md) | Builds the Model Hotloader's four natives from its source copy in `packages/` with the add-on's own recipe, and regenerates its hash records (`native_policy.lua`, `mmdhl-native-release.json`), with `provenance-hotloader.json` |
| [`build_delirium.ps1`](build_delirium.ps1.md) | Builds `gmsv_nldelirium_win64.dll`, the engine of the Model Hotloader's Dynamic Active Ragdoll ([ADR 0303](../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md)): Delirium Physics at the commit `pins.json` names (`delirium`: repository, commit, the paths built, the Rust release), its C entry points made to unwind, with this repository's crate [`delirium/native`](../../delirium/native/README.md) linked in front; with `provenance-delirium.json`. GPL-3.0-only |
| [`build_modules.ps1`](build_modules.ps1.md) | Builds `gmcl_RTXFixesBinary`, `gmcl_RTXFixesBinaryMain`, `gmcl_rtxwater`, `gmcl_rtxwaterMain`, `gmcl_rtxdebug`, `gmcl_rtxdebugMain` and the material editor's bridge from those pins into `out\ci\built\<part>\<path>`, with `provenance-modules.json` |
| [`collect_runtime.py`](collect_runtime.py.md) | Lays out the runtime build's install folder (`runtime\build_runtime.ps1 -Install`) as the runtime part's files, with `provenance-runtime.json` |
| [`collect_repo_build.py`](collect_repo_build.py.md) | Takes this repository's own modules from its Release build, with `provenance-repository.json` |
| [`fetch_prebuilt.py`](fetch_prebuilt.py.md) | Downloads ReShade's setup, the fixes' `stdshader_dx6.dll` and CoACD's `lib_coacd.dll` and checks their pins, with `provenance-fetched.json` |
| [`cache_key.py`](cache_key.py.md) | The cache keys of the runtime, module, Hotloader and Delirium builds: a SHA-256 of exactly the sources each reads |
| `loader-releases/<tag>/` | Older loader releases' own signed update records (`loader-update.json` and `.sig`, byte for byte as released) that `build.yml`'s signing step passes to `loader_update_release.py make --known`, so a release the record's history dropped stays known ([ADR 0398](../../docs/decisions/0398-the-loader-update-record-keeps-every-release-known.md)); today 1.0.4's |

VR-Q ships Valve's OpenVR SDK v2.15.6 in `fetched`: the default checked downloads include it for
the `vr` part. Local VR tasks can obtain just the DLL with
`python tools/ci/fetch_prebuilt.py --only openvr --out out/vr/verified`, which verifies size and
SHA-256 and writes `vr/bin/openvr_api.dll` plus provenance. The headers and licence are in
[`third_party/openvr`](../../third_party/openvr/README.md); the checked SDK input is xz-compressed in packages/vr.
The repository collector also takes `nl_vr_client` from the normal Release build. Its declared
sources include the module, pose/timeline math, shared probe discovery/JSON and pinned headers;
the probe executable, hardware experiments and tests are not module sources. The part lays out
the add-on, real on-disk input JSON and both DLLs without a loader or workflow change.

## How the workflow uses them

1. Job `runtime` checks the NUMOS repository and commit in `pins.json` against the clone in
   `runtime/base.json` before looking up its cache. On a miss it clones the fork and runs
   `runtime\build_runtime.ps1 -NoImport -Install -Jobs 2`. The wrapper fetches NUMOS into
   `submodules/numos` at that commit. `collect_runtime.py` takes the DLL and the full tagged
   `numos/` tree, including the 41 shaders, night data, credits and licences.
2. Job `modules` (cached by `cache_key.py modules`): `build_modules.ps1`. Job `hotloader` (cached by
   `cache_key.py hotloader`): `build_hotloader.ps1` in a short folder on the runner. Job `delirium` (cached by
   `cache_key.py delirium`): `build_delirium.ps1 -Test`, which fetches the engine's pinned commit and the crates
   its lock file names, and runs the crate's tests (ADR 0303). From ADR 0305 it also cuts the engine's playroom's
   stand-in get-up motions out of the pinned commit into a file the crate includes (`pins.json`, `delirium.getup`).
3. Job `package`: Git LFS content except the native binaries and NUMOS supplied by the run, the four jobs' caches,
   `tools\build.ps1 -Config Release`, `collect_repo_build.py`, `fetch_prebuilt.py`, then
   [`tools/build_package.py`](../build_package.py.md) `--built out/ci/built` and
   [`tools/package_report.py`](../package_report.py.md) into the run's summary. `rtx-package-report`
   keeps the report. The older `rtx-package` artifacts are deleted, then the new `.gma` is uploaded as
   `rtx-package`. The order is deliberate (review R19, F-07): Actions storage (2 GB) may not hold two
   packages beside the other artifacts, so a failed upload leaves none; the last good package stays on
   the Workshop item and in `out\workshop\ci` on the developer's machine, and a new run builds it again.
   Both artifacts expire two days after the run, like every artifact
   ([ADR 0113](../../docs/decisions/0113-every-actions-artifact-expires-after-two-days.md)).
4. On the developer's machine, [`tools/publish_workshop.py`](../publish_workshop.py.md) `--from-ci
   --commit <sha>` uploads that `.gma` after checking it against the report, within those two days.
   Without a successful run of that commit, or once its artifacts are gone, it uploads nothing and exits 1.

**Permissions** (review R19, F-04): the workflow's token can only read the repository. Only the
`package` job, which deletes the older artifacts, may also write to Actions; the `runtime`, `modules`,
`hotloader` and `delirium` jobs, which run other people's build scripts and downloads, cannot. Values a run gets
from GitHub (the run's URL) reach the scripts as environment variables, never pasted into them.

Only a person starts the workflow, for a release
([ADR 0108](../../docs/decisions/0108-releases-built-on-github-by-hand-development-built-here.md)); during
development the git hooks publish packages built on the developer's machine from `packages/`.

The provenance records are keyed by each binary's SHA-256, so the report finds a binary wherever a
packager puts it in the `.gma`. A record says where the binary came from (`repository`, `commit`), how
(`how`, starting with `compiled:` or `fetched:`) and which run made it (`run`).

## This repository's modules in `packages/`

The workflow compiles this repository's modules from source; development builds of the
package (the git hooks, [ADR 0108](../../docs/decisions/0108-releases-built-on-github-by-hand-development-built-here.md))
take the copies stored in `packages/fixes/modules` and in the `bin` folders of the other parts. Each `repository_builds`
entry therefore declares the module's `sources` (`not_sources`: the tests inside them) and records in
`packaged` the SHA-256 of the stored copy and of each source when it was built
([ADR 0126](../../docs/decisions/0126-a-record-of-what-this-repositorys-modules-were-built-from.md)).
`tools\check_repo.py` fails while a source differs from the record, naming it (R20-Q found that the
client module stored since R4 rejected R6's `remix.performance_tier`). `loader/core` (with
`third_party/lzma`, which it links) is a source of the RTX client module, the VR module and, since the engine
guard reads the loader's report with the core's reader ([ADR 0311](../../docs/decisions/0311-render-recipes-from-a-signed-file.md)),
both engine guard modules. After changing `loader/core`, `loader/client`, `glass/native`, `fluid/native`, `engine_guard`, the
root CMake files or the third-party code they link:

```powershell
python tools\ci\repo_builds.py status     # what differs
python tools\ci\repo_builds.py refresh    # tools\build.ps1 -Config Release, check, compare, import if needed, record
```

`refresh` refuses a build that read a file of the repository outside the module's sources (Ninja's
inputs and header log), and imports with `tools\inputs.py` only a build that is another image than the
stored copy, apart from what every MSVC link changes (time stamps, the PDB's identity, anonymous-namespace
names). Never import these modules with `inputs.py` directly: the check then fails until `refresh`
records them. Details: [repo_builds.py.md](repo_builds.py.md).

## Locally

R20-E adds the sixth `fixes.patches` entry, `upscaling-state/upscaling-state.patch`, and updates
`fixes.patched_tree.source`; the pins' shape and build procedure are unchanged. It supplies
`RemixConfig.GetUpscalingState()` and returns `nil` with older runtimes.

ADR 0262 adds the sixteenth `fixes.patches` entry, `cleanup-drain/cleanup-drain.patch` (the texture cleanup
asks the engine guard's `nl_engine_guard_queue_flush_v1` to run the queued render calls first), and updates
`fixes.patched_tree.source`; the pins' shape and build procedure are unchanged.

ADR 0263 adds the seventeenth `fixes.patches` entry, `game-rescan/game-rescan.patch` (`ToPBR.RescanGameSource`:
a Model Hotloader character imported again has its game maps looked for again), and updates
`fixes.patched_tree.source` (`41dc27fc...`); the pins' shape and build procedure are unchanged.

F1 added the eighteenth entry, [bind-cache](../../packages/fixes/licenses/oversized-skinning/bind-cache/README.md).
It reuses material filtering and previously verified texture associations on repeat binds. The first eighteen patches
gave `fixes.patched_tree.source` `20a72304...` with F1c's GMod-managed console switches.

ADR 0291 adds `fixes.client_build`: the configuration (`Release`) and the property sheet
([release-symbols.props](../../packages/fixes/licenses/oversized-skinning/optimised-build/release-symbols.props))
that `build_modules.ps1` builds the client module with, so that it is compiled with optimisation and still has a PDB.
The sheet is part of the modules' cache key. [Build record](../../packages/fixes/licenses/oversized-skinning/optimised-build/README.md)

F3 adds `hook-entry` immediately after `bind-cache`. The nineteen patches give `fixes.patched_tree.source`
`aacbae120bdb5207050bad7e4214f91b38ae8394`. Signature detours check x64 function entries, and the studio
lighting signature includes the engine's first register save. [Patch and tests](../../packages/fixes/licenses/oversized-skinning/hook-entry/README.md)

The code validation of 2026-12-01 adds `bind-pins` after `hook-entry`. The twenty patches give
`fixes.patched_tree.source` `69a0c30e59c7a63c74e427d931b6d8ccff17e6bc`. The bind cache pins scene materials only,
never the menu's, the HUD's or web panels' generated materials. [Patch and tests](../../packages/fixes/licenses/oversized-skinning/bind-pins/README.md)

The twenty-first native patch is shared by both fixes clients, and so are the twenty-second, `render-thread-vars` ([ADR 0331](../../docs/decisions/0331-the-rtx-fixes-find-material-variables-off-the-main-thread-without-the-symbol-search.md)), the twenty-third, `niknaks-fallback` ([ADR 0388](../../docs/decisions/0388-the-rtx-fixes-read-the-map-without-niknaks.md)), the twenty-fourth, `rigid-groups` ([ADR 0400](../../docs/decisions/0400-rigid-model-groups-of-32768-vertices-or-more-drawn-on-the-hardware-path.md)), the twenty-fifth, `rigid-hardware` ([ADR 0401](../../docs/decisions/0401-props-cost-less-cpu-under-rtx.md)), the twenty-sixth, `lua-safety` ([ADR 0454](../../docs/decisions/0454-nothing-of-a-modules-state-held-while-lua-runs.md)), which the debug module has as its second patch, the twenty-seventh, `skybox-room` ([ADR 0457](../../docs/decisions/0457-the-3d-skyboxs-room-stays-out-of-the-whole-map-drawing.md)), and the twenty-eighth, `draw-cost` ([ADR 0513](../../docs/decisions/0513-what-the-texture-tracker-costs-a-repeated-draw.md)). After it come `raster-lighting`, `fsr-quality` and [`renderer-change`](../../packages/fixes/licenses/oversized-skinning/renderer-change/README.md), which belong to the live change of the renderer, then [`surface-pbr`](../../packages/fixes/licenses/oversized-skinning/surface-pbr/README.md), [`water-kinds`](../../packages/fixes/licenses/oversized-skinning/water-kinds/README.md) and the thirty-fourth, [`leftover-edges`](../../packages/fixes/licenses/oversized-skinning/leftover-edges/README.md) ([ADR 0512](../../docs/decisions/0512-an-edge-no-face-uses-does-not-cost-the-map.md)). The X and classic helpers have separate pins, tree checks and work folders. The classic SDK overrides the helper gitlink and links against AMD64 import libraries generated from the [public export names](classic-exports/README.md). The unchanged workflow invokes the builder's default selection and caches the entire modules directory. [Build script](build_modules.ps1.md) · [Export generator](classic_exports.py.md)

Every script runs locally with the required tools and pinned source copies.

```powershell
tools\ci\build_modules.ps1 -FixesClone <fixes clone> -GmodCommon <X helper> -GmodCommonClassic <classic helper> -Premake <premake5.exe 5.0.0-beta2>
python tools\ci\collect_runtime.py <fork>\_output
python tools\ci\collect_repo_build.py
python tools\ci\fetch_prebuilt.py --from out\inputs
tools\ci\build_hotloader.ps1 -Vendor <the add-on's bootstrapped vendor folder>
python tools\build_package.py --built out\ci\built --out out\r16\ci-package
```

Tested by [test_ci_tools.py](../tests/test_ci_tools.py.md) and, for `repo_builds.py`,
[test_repo_builds.py](../tests/test_repo_builds.py.md).

The linked optional-module tests use the GPL host and providers in the first port’s tests/open_fixture directory. [Fixture build](../tests/build_fixes_open_fixture.ps1.md)
