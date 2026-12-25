# loader/proxy

**Two files, two routes** ([ADR 0308](../../docs/decisions/0308-the-loader-on-the-main-branches.md), released as
loader 1.0.4), **one loader** ([ADR 0324](../../docs/decisions/0324-wsock32-forwards-and-winmm-starts-the-loader.md),
loader 1.0.5). Both files go into `bin\win64`, each a proxy of the system DLL it is named after. The loader is
`winmm.dll` alone; `wsock32.dll` is a small forwarder (`forwarder.cpp`) that holds none of it:

| File | How it gets into the game | Where start-up runs |
|---|---|---|
| `winmm.dll` | The x86-64 branch's `bin\win64\gmod.exe` imports `WINMM.dll`, so it loads with the executable | The entry route: the executable's entry point (`phase=exe_entry_point`), as since M1 |
| `wsock32.dll` | The main, prerelease and dev branches' `gmod_win64.exe`, in the game folder, takes `winmm.dll` from System32. It loads `bin\win64\launcher.dll`, which imports `WSOCK32.dll` by name. The forwarder then loads the `winmm.dll` beside it by its full path and calls its export `NativeLoaderLauncherRoute` | The launcher route, taken by `winmm.dll` for the forwarder: `launcher.dll`'s export `LauncherMain` (`phase=launcher_main`), the first thing the executable calls in it and where the engine reads its command line |

- **The forwarder** (`forwarder.cpp`, loader 1.0.5): fills its 75 exports from System32's `wsock32.dll` as the loader
  fills its own, then asks the `winmm.dll` in its folder for the launcher route (`handover.h`: the struct it hands
  over only grows at its end). It reads that file's export table from a mapping of it as an image resource before it
  loads it, so a `winmm.dll` of another program or of a loader up to 1.0.4 is never run by it, and nothing starts. It
  frees a `winmm.dll` it loaded when the route is not for this process. Loader 1.0.4 built this file from the whole
  loader, and Windows Defender's cloud took that build for a trojan.
- **Update resistance** (the user's requirement of 2026-12-02): the game root is where the bootstrap's own file is
  (`<root>\bin\win64`), never the executable's name. On the launcher route what marks the game is the call of
  `LauncherMain` in that folder's `launcher.dll`, so an executable that a game update renames or moves within the
  game folder still starts the loader. The entry route needs a name, since the tools of `bin\win64` import
  `WINMM.dll` too and nothing of the game has run when the choice is made: `gmod.exe` or `gmod_win64.exe`.
- **One start for each process.** On the x86-64 branch both files load, and both routes run in `winmm.dll`. A route
  marks the process before it puts its hook in, with a variable of the process's own environment
  (`NATIVE_LOADER_CLAIM=<process id>`: nothing outside the process can set it, and a child that inherits it has
  another id), and takes the mark off again when the hook cannot go in; a route that is not for the process leaves
  the state of the one that is alone. A loader up to 0.16.0 makes no mark, and neither it nor 1.0.4 has the export
  the forwarder asks for, so beside them the forwarder starts nothing. The `NATIVE_LOADER_CLAIM` word in the version
  resource's comments still tells a marking `winmm.dll` from an older one.
- **Never unmapped.** `winmm.dll` pins itself before it takes or waits for a route: the loader notification, the jump
  in a patched function and the thread that writes a refusal may all be reached after whatever imported the files
  has been freed. The forwarder pins nothing: nothing calls into it later but its own forwarded exports.
- **The launcher hook** restores `LauncherMain`'s first 14 bytes, runs the same start-up as the entry hook, then
  calls `LauncherMain` with the command line as it is now (the executable read its own pointer before start-up
  could add arguments). `launcher.dll`'s export is read by hand under the loader lock (`GetProcAddress`
  could run pending `DllMain`s); the function table must show 14 bytes of one function there; a jump at the
  export (an incremental link's thunk, a jump through a pointer) is followed while it stays inside `launcher.dll`. If a later game build loads `WSOCK32.dll` before
  `launcher.dll`, a DLL notification hooks `LauncherMain` when `launcher.dll` is mapped.
- **A route that cannot be taken** (no export `LauncherMain`, a jump that leaves `launcher.dll`, fewer than 14
  bytes of one function, memory that cannot be written; the same for the executable's entry point; a `wsock32.dll`
  that came into the process when the launcher and the engine were already there; an engine loaded without a
  launcher in a program of the game's root) leaves the game as Steam ships it. The reason goes to a debugger at once and, as `refusal=`, `refusal.proxy=`, `refusal.pid=`
  and `refusal.utc=` lines, to the end of `native-loader\logs\loader.log`: written by a thread, which Windows
  starts only once the loader lock is free (`refusal_log` in `startup.cpp`), and never past a megabyte.
- **Chromium's helpers**: `gmod_win64.exe --type=...` never loads `launcher.dll`, so `wsock32.dll` is not in them
  at all; the `--type` check stays for a host that would.
- `loader.log` names the file whose route started the session and the route (`proxy=`, `phase=`). The system DLL's
  lines are `winmm.dll`'s on both routes (`system_winmm=`); on the launcher route the forwarder's own lines follow
  (`forwarder.system_wsock32.load_error=`, `forwarder.exports.resolved=`, `forwarder.exports.total=`).
Loader 0.16.0 (R22): `loading.h`, `loading_text.cpp` and `loading_window.cpp` show the loading window
while start-up unpacks a package (the first start after installing or updating it took a minute with
nothing on screen). `startup.cpp` starts it before deployment with the deployer's `deploy::Progress`
and finishes it after start-up work; the window stays until the game's own window appears. It shows
only for an unpack of at least 64 MiB or a start-up longer than 3 s, never takes activation, and binds
user32/gdi32 at run time. `observer::game_language()` gives it the game's language, now with Steam's
language for the game (`exit_report::app_language`) before Windows'. See
[ADR 0128](../../docs/decisions/0128-a-loading-window-while-start-up-unpacks.md).

R7-B: `observer.h` / `observer.cpp` start a System32 rundll32 host from this same DLL, pin the
game with an inherited restricted handle, validate its identity and wait outside the game.
`bootstrap.cpp` explicitly bypasses all loader work in that host. `exit_report.h` /
`exit_report.cpp` select the game/Windows language and format reason, advice, exception code
and evidence folder from the existing seven catalogs. Both observer and read-only preview
exports end in `W`; rundll32 calls them with Unicode arguments. User32 loads only after exit.
The embedding concatenates label-file lines as adjacent raw literals to stay below MSVC's
single-literal size limit with the full UTF-8 text intact.
See [ADR 0083](../../docs/decisions/0083-external-exit-observer-from-the-proxy.md) and
[the preview/QA steps](../../docs/TESTING.md#r7-b-exit-observer-and-read-only-previews).

R8: `observer::disable_window_ghosting()` turns Windows' window ghosting off in the game process
at start-up, so long loads no longer replace the game window with a "Not Responding" copy. Like
`activate.cpp`, it loads user32 at run time, so the import table stays KERNEL32-only.
`exit_report::keep_window_ghosting()` reads the opt-out, `NATIVE_LOADER_WINDOW_GHOSTING=1`.

R8 CI: the observer names each identity check it refuses. It exits with `0x4E4C0000` plus the reason
(arguments, process id, parent process, creation time, session start before process creation,
inherited handle, image path, ready event, exception). `observer::start()` waits on the ready event
*or* the observer's exit, so a refusal costs no wait and the note says `exit observer refused: pid=...,
<reason>`. `exit_report::session_after_creation()` lets the coarse session start precede the precise
creation time by two 15.625 ms clock ticks.

R7-B keeps the full `gmod-rtx-remix` identity row and counts the other deployed content packages
in one localized line, including in copied diagnostics. The seven catalogs describe the new
18 GiB free-commit / 24 GiB total memory thresholds.

R6: `startup.cpp` starts the local evidence collector outside loader lock, overlaps copying with
planning and activation, waits for the old Remix log before loading its DLL, and joins the remaining
dump work before writing `previous_session` to status. Failures are diagnostic notes, never an
activation veto. See [ADR 0063](../../docs/decisions/0063-local-session-evidence-and-memory-telemetry.md).

Loader 0.8.1 adds `diagnostics.h` / `diagnostics.cpp`: local CPU/thread/RAM/Windows/DXGI information,
the installed bootstrap SHA-256 and deployed package versions/manifest hashes. `ui/mainmenu.js`,
`ui/labels.json` and `ui/presentation_data.h.in` provide the seven-language main-menu home panel
and its CMake embedding. An exact read redirect supplies a generated copy of control.Menu.js;
the Steam file is unchanged. No account names, paths or network identifiers are displayed.

R6's `ui/read_notices.lua` is an embedded, bounded, read-only menu bridge for this start's status
and latest system commit. The panel localizes failure summaries/evidence folders and its RAM warning
in seven languages. Status, menu data and memory snapshots share a PID/creation-time token to reject
stale starts, including PID reuse. The warning is acknowledged in menu Lua, once before a map;
no page-file or game setting is changed. The only displayed path is the relative evidence folder.

X64 bootstrap, outputs `winmm.dll` and `wsock32.dll`: M1 forwarding/entry hook plus M4 startup deployment and
activation; the launcher hook since ADR 0308. All of System32's export ordinals (181 of `winmm.dll`, 75 of
`wsock32.dll`) are forwarded by leaf
MASM jumps through a table populated from the full System32 path. Named exports resolve by name;
ordinal-only exports by ordinal. Missing functions use a zero-return stub and appear in the active
startup log. The system module is retained for the process lifetime.

`DllMain` uses fixed buffers and allocation-free activation logic. Only the game (the section at the top says
which process that is for each file), with none of the three off switches, receives a 14-byte absolute jump: at
its PE entry point from `winmm.dll`, at `LauncherMain` from `wsock32.dll`. Chromium helper roles (`--type=...` or `--type ...`) using the same executable
stay pure pass-through, so they cannot overwrite the game log or bypass a parent launch switch.
The hook restores those bytes first, then runs the log, startup deployment policy, activation and
atomic status report behind separate C++/SEH guards before calling the original entry point.
Missing/disabled/invalid configuration leaves the process vanilla. A valid current generation can
activate through reversible environment/arguments/Vulkan/DLL-search changes, with absolute runtime
preload last. Rollback state lives outside the SEH frame. Static CRT notifications remain enabled.
See [ADR 0008](../../docs/decisions/0008-activation-at-startup.md) and
[ADR 0009](../../docs/decisions/0009-startup-deployment-last-good.md).

| File | Purpose |
|---|---|
| `loading.h`, `loading_text.cpp`, `loading_window.cpp` | R22 (loader 0.16.0, ADR 0128): the loading window. `loading_text.cpp` (in `nl_proxy_presentation`) decides when it shows and what it says in the seven `ui/labels.json` catalogs; `loading_window.cpp` (its own static library, `nl_proxy_window`, so the tests can run it) draws it on a thread of its own with user32/gdi32 bound at run time, per-monitor DPI aware, never active, redrawn by a timer, until the game's window appears |
| `loader_release.h`, `loader_release.cpp` | R20-A: bounded release-record JSON/URL validation and exact active runtime-owner, allowlist, journal size/hash verification; unavailable records produce no update reminder |
| `telemetry.h`, `telemetry.cpp` | R6 process-lifetime background worker, outside loader lock after evidence collection; flushes memory history every ten seconds and supplies the latest system-commit snapshot. Holds a bootstrap reference while running; no shutdown join under loader lock. History off queries only system commit; disabled loader starts no worker |
| `presentation.h`, `presentation.cpp` | Loader 0.7.0: validate current Workshop package identities, build inert display GMAs and a targeted addon-menu overlay under `native-loader/presentation`; exact read redirects give GMod blue native-package cards and normal Workshop descriptions without changing depot or Workshop files ([ADR 0039](../../docs/decisions/0039-native-package-addon-presentation.md)). Loader 0.10.1: when the stock main menu controller changed, the main menu view still carries the multiplayer bootstrap trigger alone ([ADR 0056](../../docs/decisions/0056-guard-and-startup-fallbacks.md)) |
| `CMakeLists.txt` | MASM/RC, `nl_proxy_logic`, `nl_proxy_common` (everything the bootstrap does once its hook runs, compiled once), the loader's `winmm.dll` through `nl_add_proxy` (`nl_winmm`; `nl_winmm_before_claim` is a test stand-in for a loader up to 0.16.0, never shipped) and the forwarding `wsock32.dll` through `nl_add_forwarder` (`nl_wsock32`, ADR 0324; its test copies beside the test builds of `winmm.dll`), the export consistency check and tests |
| `activation.h`, `activation.cpp` | Pure decisions, allocation-free: the game root from the bootstrap file's own place (`module_root`), which proxy takes which route in which process (`should_activate`: the entry route, the launcher route, the claim and the older loader beside it), quoted arguments and the off switches |
| `backend.h`, `backend.cpp` | RTX-only stock D3D9 process selection: rewrite every explicit `-shaderapi` choice, including duplicate/case/quoted-path forms, while preserving unrelated raw arguments. RTX-off launches stay unchanged. `runtime.cpp` uses the reversible W/A/PEB swap and reports the compatibility choice only after successful activation; Steam launch options and graphics DLL files are never edited |
| `bootstrap.h` | Fixed process state shared by the hook and logger, the same for both proxies: the export table and the system DLL's name are reached through pointers `bootstrap.cpp` sets |
| `export_spec.h` | One export of a system DLL (name, ordinal): what each proxy's generated `exports.h` lists |
| `forwarder.cpp` | Loader 1.0.5 (ADR 0324): the whole of the shipped `wsock32.dll`. `DllMain` fills the forwarding table of the generated `wsock32` exports from System32's file, reads the export table of the `winmm.dll` beside it from an image-resource mapping, loads it by its full path when it offers `NativeLoaderLauncherRoute`, calls that export with a `handover.h` struct, and frees what it loaded when the route is not for the process. Imports KERNEL32 alone; no loader code is linked into it |
| `handover.h` | The struct the forwarder hands `winmm.dll` with the launcher route (its own path, its exports resolved and total, the load error of System32's file): `size` first, fields only ever added at the end; and the export's name and type |
| `bootstrap.cpp` | Compiled into `winmm.dll` (and the test builds of the loader), with its `exports.h`: the system forwarding table, `DllMain`, the patch and its restore, the entry hook and (ADR 0308) the launcher hook, which since loader 1.0.5 runs for the forwarding `wsock32.dll` through the export `NativeLoaderLauncherRoute` (`launcher_route`, then `take` with the forwarder's path: the same decisions as the route had in its own file) with its reads of `launcher.dll`, the DLL notification for a launcher that loads later, the claim and the check for an older loader's `winmm.dll`. R19: the table is filled in every host, the observer's rundll32 too, where any module that imports `winmm.dll` by name binds to this proxy (proxy F-06). Loading System32's `winmm.dll` under the loader lock stays, with the reason no lock cycle can form beside the call (its static imports are ntdll and API sets; the rest is delay-loaded; proxy F-08) |
| `startup.cpp` | Entry log/proof/rotation, config→discovery→deployment→activation orchestration, atomic status and final logging, C++/SEH containment. Loader 0.10.1: an early render guard view that cannot be prepared is a note, never a refusal; the rendering-recipe opt-out without `-insecure` stays vanilla with its reason (ADR 0056). R19: an RTX start holds the session marker `garrysmod/data/native-loader/rtx-session.txt` until the process ends (a session note says so, or why not), and any other start removes one a power loss left (proxy F-02) |
| `modules.h`, `modules.cpp` | M5 module hooks: the `LdrRegisterDllNotification` watcher that applies patch sets as engine DLLs are mapped, and the `LoadLibrary*` import hooks that load an overridden module's replacement ([ADR 0010](../../docs/decisions/0010-rtx-session-extras.md)); in sessions without a runtime, the `FindFirstFile*`/`FindNextFile*` import hooks on `filesystem_stdio.dll` that leave `requires_remix` packages' add-on folders out of searches of `garrysmod\addons` ([ADR 0013](../../docs/decisions/0013-rtx-only-addons-hidden-without-rtx.md)); in every session (loader 0.3.0), the same `LoadLibrary*` hooks load the files a package's binary module needs (its runtime DLL in `garrysmod\lua\bin`) by absolute path just before the game loads it ([ADR 0024](../../docs/decisions/0024-bundled-addons-and-module-dependencies.md)); results in `session.json` (never written through a link). Since R1: the hooks' state is published once and never freed, and `uninstall()` turns every hook into a pass-through, so a hook running on another thread stays safe; slots are recorded before they change; import descriptors without a name table are matched by bound address; every RVA is checked against the image. R19: a file loaded first counts as done only once it loaded, so a failed one is tried again at the module's next load (its first failure and its success reported once each; proxy F-04); a caller's `LOAD_LIBRARY_SEARCH_*` flags stay as they are and never meet `LOAD_WITH_ALTERED_SEARCH_PATH`, which Windows refuses with them (proxy F-05) |
| `runtime.h`, `runtime.cpp` | M4 activation preconditions, reversible environment/command-line/Vulkan/DLL-search steps (the runtime folder on `PATH` and, from loader 0.5.0, an `AddDllDirectory` folder), the copies of the package's Remix layers the runtime reads (ADR 0036), the non-NVIDIA Remix layer (ADR 0030), ReShade's layer, isolated profiles and reversible Vulkan search path (ADRs 0028 and 0592), absolute runtime preload, then the runtime's late bare-name DLLs by absolute path (ADR 0030); state remains outside the SEH frame until reporting succeeds |
| `version.rc.in` | CMake version and installer identity resource |
| `generate_exports.py` | Standard-library PE export parser and generator for both proxies (`--name winmm`, `wsock32` or `all`); [usage](generate_exports.py.md) |
| `generated/exports.json` | `winmm.dll`: checked-in ordinal/name inventory |
| `generated/exports.h` | `winmm.dll`: generated ordinal/name lookup metadata, count and the system DLL's name |
| `generated/winmm.def` | `winmm.dll`: generated public names/ordinals, including `NONAME` |
| `generated/thunks.asm` | `winmm.dll`: one register-preserving indirect jump per exported ordinal |
| `generated/wsock32/exports.json`, `generated/wsock32/exports.h`, `generated/wsock32/wsock32.def`, `generated/wsock32/thunks.asm` | The same four files for `wsock32.dll`: System32's 75 exports, all named (ordinals 1-24, 51-57, 101-116, 151, 500 and 1000-1142); 71 of them are forwarders there (45 to `ws2_32.dll`, 26 to `mswsock.dll`), which `GetProcAddress` follows when the proxy fills its table |
| [`tests/`](tests/README.md) | Pure logic, forwarding, hook integration, installer, import-table and packaged fake-runtime integration tests |

Regenerate on a Windows export-set change with `python loader/proxy/generate_exports.py --name all`; the
build checks that each committed set covers the current machine and the generated files agree.
An older system may lack a committed export: that slot stays a logged zero-return fallback.

Failure limits: logging errors leave the game running and emit a debugger diagnostic. Hook
installation failure leaves pass-through behavior. If Windows refuses both protection changes and
the debugger write fallback when restoring an already installed hook, the process is terminated
instead of recursively entering its patched entry point. This is outside the guarded logging step;
normal activation and failure-to-log paths are covered by the synthetic host tests.

## R6 T1 activation policy

`startup.cpp` probes loader-owned next_start state; `runtime.cpp` writes the selected tier fallback
or checked payload copy and the separate diagnostics layer, creates the local dump folder and
claims one-start requests before runtime initialization. Failure to prepare diagnostics costs only
that request. Environment rollback retains its existing semantics. `diagnostics.h`/`.cpp` preview
the same tier plan using the menu hardware query; `ui/mainmenu.js`/`labels.json` show its tier/source
in seven languages. The new non-English strings are agent-written and await review (ADR 0062).

T1 review: failed built-in tier writes omit the layer and preserve RTX. An RTX start in diagnostic
off mode removes the one-start marker best effort. `presentation::prepare_main_menu` prepares a
menu from the effective plan after layer writes, or an inactive plan for vanilla fallback;
`diagnostics::set_performance_tier` also checks the listed layer and ADR 0056 recipe gate for
read-only previews. The JavaScript row requires a description and layer. High/classic settings
have no tier row. The runtime's consent-controlled Sentry upload is unchanged.

Signed render recipes pass through the existing module watcher once the selected runtime is active. Startup verifies the allowlisted owner's two journaled payload files and publishes a complete selection. Each subsequent mapping uses one selection. Results in `session.json` identify their source and signed engine label. Test proxies live under `test-hooks/` and carry a test-only version-resource mark. [ADR 0311](../../docs/decisions/0311-render-recipes-from-a-signed-file.md)

Manifest and signed groups are compiled before use. The DLL notification matches counted path views, writes only preallocated result slots and signals the report worker. Signed groups target the exact game `bin/win64` image. Startup prepares the receipt, predicates, notes and initial mapping observations. Activation commit publishes without throwing. A serialized writer snapshots both policies outside the loader lock and records write failures. [ADR 0311](../../docs/decisions/0311-render-recipes-from-a-signed-file.md)

The first-install space window shares the loading window's UI thread code. `wer_snapshots.h` and
`wer_snapshots.cpp` bind the process WER flags at the first enabled callback. `fault_location.h`
and `fault_location.cpp` match Application Error events and receipted or live Windows dumps to the terminal exception. The observer
keeps a share-delete-compatible handle to the stopped process's log. [ADR 0314](../../docs/decisions/0314-small-fixes-of-the-next-loader.md)

`accelerator_grant.cpp` and `accelerator_grant.h` verify the active owner's accelerator against the journal and hold the verified files and process marker. The existing add-on search hooks expose the one verified folder and its process-local marker query. Each start also removes grant markers no live process holds. The status report names the two capabilities of ADR 0316 and ADR 0318 ([tests/README.md](tests/README.md)). [ADR 0318](../../docs/decisions/0318-the-load-accelerator-without-rtx-as-an-opt-in.md)

`update.cpp` also builds, with `NL_UPDATE_CONSENT_ONLY`, as the RTX client module's copy of the review, consent and withdrawal (`loader/client/update_consent.cpp`, [ADR 0394](../../docs/decisions/0394-loader-updates-install-by-default.md)); the guards leave the loader's own build unchanged.

`update.h` and `update.cpp` connect native review, consent and its withdrawal, the copied exit helper (the saved copy of the loader that approved the update does every later step, a rollback included), repair, retirement of finished journals and the startup trial; a start with no journal costs one existence check, and only a swap provably under way or a twice-failed trial keeps a start from loader work. `update_image.cpp` checks each hash-pinned PE image and its version resource. `update_window.cpp` runs the DPI-aware native dialog. `ui/update_labels.h.in` embeds its seven catalogs from `ui/update-labels.json`. `update_source.cpp` supplies the production GitHub transport and, only in test builds, a local source and trial checkpoint. [ADR 0317](../../docs/decisions/0317-the-loader-updates-itself.md)

`update_package.h` and `update_package.cpp` give the updater the loader update the RTX package delivers: the record, its signature and the two DLLs under the package's `native/payload/loader/`, read through the same transport interface as GitHub's release and only if they are still the deployed bytes; `package_offer()` (in `update.cpp`) judges it once per start, before activation, for `status.json`'s `loader_update` and the menu's reminder: in the steady state (a plain record not newer than the running loader, no journal) it reads only the record's version and returns silently; otherwise it verifies in full and logs only real refusals. `update.log` rotates to `update.log.1` at 1 MiB. `update_source.cpp`'s test builds add three seams: `hold-final` (the helper pauses before its last look at its source), a trace of full checks, and `NATIVE_LOADER_TEST_WITHHELD`. `NativeLoaderReviewUpdate` reviews the package's offer; `NativeLoaderCheckForUpdate`, the player's explicit check, also asks GitHub's release. `runtime.cpp` passes over the runtime payload's `loader/` folder in its per-start file check, so a damaged update file costs only the update. [ADR 0323](../../docs/decisions/0323-the-loader-update-delivered-with-the-rtx-package.md)

## Workshop readers

`runtime.cpp` passes the checked texture ranges to the selected runtime before committing the
session. It checks that the function belongs to that runtime. Only commit publishes the packet
and DDS readers to the engine guard and material editor. A refused handoff rolls back activation.
`startup.cpp` includes the result in `activation.enhancements_active`. `loading_text.cpp` and
`loading_window.cpp` show the bytes checked during a first conversion, including existing loose
files. See [ADR 0595](../../docs/decisions/0595-read-workshop-enhancements-in-place.md).
