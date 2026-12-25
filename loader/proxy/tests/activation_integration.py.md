# activation_integration.py

CTest M4 synthetic acceptance. Requires `--repo`, `--host`, `--proxy`, `--runtime`, `--nlctl`,
`--scratch` and `--config`. Scratch must resolve below this repo's `out/tmp`; creates a unique PID
child. Packages test-built DLLs with `tools/package_runtime.py`. Never launches the real game,
reads a real runtime or changes Steam settings. Windows/Python standard library only.

CTest `nl_activation_integration` uses the default `--layout bin_win64`. It copies `--host`
(`nl_proxy_host.exe`) to `bin\win64\gmod.exe` beside `--proxy` (`winmm.dll`).
`nl_activation_integration_main` runs the same cases with `--layout game_root`, `--host nl_main_host.exe`
as the root's `gmod_win64.exe`, `--proxy wsock32.dll` and the required `--launcher` fixture as
`bin\win64\launcher.dll`. The script checks the current start's log for `phase=exe_entry_point`
and `proxy=winmm.dll` or `phase=launcher_main` and `proxy=wsock32.dll`. On the launcher route it
also checks that `LauncherMain` receives the current command line arguments, including each one the loader adds.

## ReShade at startup (issue 57)

Both layouts test the first automatic launch with settings and a preset beside the running executable,
the CLI preview, a later edit to the RTX copy, explicit off and protection of an installation with
an explicit base folder. The root layout also tests an installation in `bin\win64`. The host reports the
Vulkan and ReShade environment it actually inherited. The tests exercise both an existing layer path
override (including an empty one) and an additive path alone, including restoration after the
runtime refuses to load. The report must omit inherited search paths and its session token must
match the DLL observer's token.

The synthetic manifest names the fake runtime's delay dependency as its layer library. A module
override enables the ordinary session writer. With `NL_M4_AWAIT_LAYER=1` the test host gives that
writer up to ten seconds to record the library it just loaded. The test compares the startup request
in `status.json` with the same process's DLL observation in `session.json` and saves both as evidence.
This needs no installed Vulkan layer, GPU or real ReShade. Rendering and keyboard input are tested
separately in the game.

## Workshop enhancement ranges (issue 53)

Both game layouts build a tiny content-only GMAD beside a synthetic subscription record. Only the
test runtime's item is on the allowlist. The test first uses an older carrier with no capability in
its manifest, then updates to a carrier that declares `RTX_NL_GMA_MOUNTS=1`. A process variable
alone cannot enable the reader. A one-pixel DDS and a six-byte DAT move out of the loose install.
The USD stage and Lua file stay loose.

The test `d3d9.dll` checks the `NativeLoaderMountEnhancementsV1` record size, game root, path, handle,
range and optional timestamp and maps the archive read-only to check the DDS bytes. The host
resolves `NativeLoaderReadPackedV1` and `NativeLoaderReadDdsV1` in the already loaded bootstrap by its
full path and verifies both exports belong to that image. With `NL_M4_MOUNTS=2`, the host writes
`mount-ready` after startup, then waits up to 60 seconds for `mount-replaced`. The Python harness
renames only the generated archive under scratch, writes a replacement, signals the host and
restores the original after the process exits. The host must still read the original ranges.
With `NL_M4_MOUNTS=1` the same probe runs without the swap.

The probe records the registration count, range results, DDS size and digest, and rejection of
invalid reads. A repeat start needs no deployment changes. A forced registration refusal
(`NL_M4_REFUSE_MOUNTS=1`), RTX off, rollback to the older carrier and a download without a
subscriber all leave the readers empty. No Steam installation or real renderer participates.

## Other startup checks

Exercises startup deploy/no-op, static and delay dependencies, the borderless window at the display's
size and a window mode the user chose (ADR 0018), all off switches, RTX off, preserved
user config lists and arguments, source removal versus outage, Workshop disable, a Workshop update in
progress (kept) versus an unsubscribe (removed, payload folder deleted; ADR 0025), lock/pending/
recovery, second-instance gating, invalid journal, failed dependency/DllMain/SEH rollback,
command-line refusal and explicit fallback arguments, cwd/layer checks and status uninstall.

R6: uninstall removes generated status, preserving any latest-only memory snapshot as local
diagnostics (including its atomic-write temporary after a short-lived host); the data folder is
removed only when empty. Compares all retained memory diagnostic bytes before/after.
The fixture host has a test-only TLS switch to invalidate a command-line descriptor before the hook.
For [ADR 0056](../../../docs/decisions/0056-guard-and-startup-fallbacks.md), a catalog-verifiable
`gmod-rtx-remix` development package (the runtime plus a synthetic client helper and V2 guard)
with an initializer no stock hash matches must still activate, note why the early guard view is
unavailable, report no error and write no view.

R19 adds two scenarios:

- **The RTX session marker** (proxy F-02). After the off-switch checks, an RTX host started in its
  hold mode (`--m4-hold`) must report the marker in `session.notes` and hold
  `garrysmod/data/native-loader/rtx-session.txt`, listed and not deletable by this process. Once the host
  is killed (as a crash ends it) the file must go with its last thread. A following `-nonativeloader` start
  must leave the old "active" report and no marker. A leftover marker (what a power loss leaves) must be
  gone after a start with RTX off.
- **Content only from subscriptions** ([ADR 0111](../../../docs/decisions/0111-content-packages-only-from-subscribed-items.md)).
  A content package built with the vendored gmapack sits in Workshop item 456 of the library beside the
  allowlisted runtime item. With Steam's record naming no subscriber (what `steamworks.DownloadUGC`
  leaves) nothing deploys and nothing is listed; subscribed, it deploys; with the subscriber gone it is
  removed with the reason; subscribed again it comes back; with the record deleted it stays
  (`unchanged`). The item's file is never touched.

Writes JSON probes, loader logs, status snapshots and a ten-sample unchanged-startup timing summary
under `out/m4-synthetic/<config>-<PID>-<timestamp>/`, with `-main` after the configuration for
`game_root`. Successful scratch is removed, retrying momentary
Windows image-file locks. Failed scratch is retained and printed. Exit 0 when all checks pass;
nonzero with traceback/evidence on a mismatch or timeout (a hang, never a measure: [busy_computer.py](busy_computer.py.md)). Only
test-created processes are stopped.

## R6 T1 layer precedence

The short-copy check expects the non-NVIDIA Remix layer before the package's DXVK copies: Remix's
`rtx.*` options use the first listed layer containing a key. The root `dxvk.conf` stays last.

### R6 T1 performance tiers and GPU diagnostics

Generates medium/low fixture payloads, updates their synthetic manifest hashes and repacks them
with the vendored gmapack CLI. It checks copied tier bytes and first position on NVIDIA machines
(non-NVIDIA keeps its existing Auto path), pre-R6 low fallback, high omission and invalid-value
notes in status/log. GPU diagnostics checks all three layer options, the absolute created local
folder and environment, next_start once, read-only CLI previews, explicit marker re-arm,
always/off and config bytes unchanged. Adds only generated files below out/tmp and evidence in
out/m4-synthetic; no real game, runtime package input or player config is used.

Also verifies that RTX-off does not consume next_start, a blocked dump-folder path preserves
RTX and the pending request, and activation rollback restores a pre-existing dump destination.

T1 review regressions also assert `next_start -> off -> next_start` re-arms the marker, invalid
diagnostic values keep RTX active with diagnostics off, and a high run after low/medium omits
the leftover tier.conf from both the effective layer list and DXVK_CONFIG_FILE.

Both layouts exercise a first installation whose indexed payload plus the reserve equals the volume capacity.
The generated archive occupies only a few hundred bytes. The test acknowledges the window of
that exact host, retries with a valid package, then checks the same refusal during an update.
It also checks the WER note for RTX-on and RTX-off starts.
The first-install acknowledgement checks the early WER line before the status report exists. A missing-window
assertion and a communications timeout both kill and reap the child, close its pipes and surface the initiating
error. The harness checks both paths on harmless child processes.

The shared Workshop fixture sets `workshop.account` to `off`. The account paths have their own two-route host test in [account_subscriptions.py](account_subscriptions.py.md).

The two layouts also check the filter and search override flags without exposing their
inherited values. Each Workshop case compares `activation.enhancements_active` against the
actual packet and texture readers, including a refused handoff and an RTX-off start.
