# loader/proxy/tests

CTest tests reuse `loader/tests/nl_test.h` and compile its unchanged `test_main.cpp` runner.
`nl_proxy_tests` checks host and off-switch decisions, both proxies' system exports and forwarded
calls, and start-up at the executable entry point or at `LauncherMain`. A host marker records its
FILETIME and whether the loader log exists when the game's own code runs. The log identifies the
proxy and route. Unicode scratch paths exercise wide Win32 file handling. [ADR 0308](../../../docs/decisions/0308-the-loader-on-the-main-branches.md)

| File | Purpose |
|---|---|
| `test_loader_release.cpp` | R20-A release JSON/URL/SemVer bounds, active runtime and allowlist ownership, content impostors, journal ambiguity and changed/missing bytes |
| `test_loading.cpp` | R22 loading window (ADR 0128): the environment switch, when it shows (a large unpack or a slow start, never an ordinary start), percent and sizes in each catalog's units and decimal mark, the status line per deployer phase, Steam's game language in the language order, and the window's lifecycle on its own thread: it opens without taking activation, uses little CPU while open, closes when a window of the process appears or after its wait, and never opens for a quick start |
| `test_exit_report.cpp` | Quiet switch, language precedence/aliases, localized advice for all six reasons and known exception-code labels in all seven catalogs |
| `observer_integration.py` | Real System32 rundll32 observer in both layouts. Checks process waiting, chosen exit statuses, all evidence sources, quiet reports, clean silence, manual invocation rejection, off switches and Chromium helpers. The main-layout CTest also accepts a renamed root executable and checks the exact image-path refusal for a parent outside both game folders. A forwarded call in rundll32 reaches System32's winmm or wsock32 (proxy F-06). [Usage](observer_integration.py.md) |
| `telemetry_integration.py` | R6 real worker in a copied synthetic host: flushed ten-second samples, default/on/off/disabled policy, old CSV archived before new sampling and `nlctl status` text/JSON ([usage](telemetry_integration.py.md)) |
| `test_presentation.cpp` | Display GMA CRC/index/metadata checks, inert payload, package identity and source-path refusal, cache edits preserved, stock menu marker validation, private-path exclusion and generated main-menu diagnostics redirect |
| `test_presentation_hooks.cpp` | Real filesystem fixture IAT: exact A/W read redirects and attribute sizes, unrelated/write-capable/OPEN_ALWAYS calls unchanged, edited caches refused, uninstall pass-through and cache traversal boundary |
| `CMakeLists.txt` | Builds the hosts, launcher and proxy fixtures, registers the two layouts' integration tests and the repeatable `nl_proxy_fallbacks` CTest, checks both export sets and runs the PowerShell installer CTest |
| `test_activation.cpp` | Unit cases for the game root from either proxy path, the entry route's game names and the launcher route's accepted executable folders (the root and `bin\win64`). Covers the process claim on both routes, an older winmm beside wsock32, quoted/backslash arguments, Chromium helpers and the off switches |
| `test_backend.cpp` | Separate `nl_backend_tests` target: case/duplicate/assignment/quoted-path backend normalization, unchanged RTX-off and unrelated raw Unicode arguments, malformed operands, real W/A/PEB replacement and byte-exact nested rollback/refusal in the test process only |
| `test_proxy.cpp` | `nl_proxy_tests` checks system exports and forwarding, both hooks (including direct and indirect jumps), log rotation, off switches, helpers, renamed hosts, later launchers, version resources and the claim cases below. `nl_proxy_fallbacks` runs the notification, unload and refusal cases below. |
| `test_runtime.cpp` | Applies the real activation code to the fake runtime: blocked/read-only low fallback and failed off-mode marker reset preserve RTX; no GPU reader required |
| `../runtime.cpp`, `../modules.cpp` | Real activation and module hooks linked into `nl_proxy_tests` |
| `host.cpp` | `nl_proxy_host.exe` stands in for the x86-64 branch's `bin\win64\gmod.exe`. Its static winmm import loads the entry proxy before `wmain` calls `host_main` |
| `main_host.cpp` | `nl_main_host.exe` stands in for the root's `gmod_win64.exe`. It puts `bin\win64` on `PATH`, loads that folder's `launcher.dll` and calls `LauncherMain` with its WinMain arguments. Tests also place it beside the launcher, load wsock32 first, or clear the entry route's environment off switch before loading the launcher. |
| `fallback_host.cpp` | Frees a waiting proxy before loading another DLL, frees an importing launcher immediately, or loads the engine while waiting. Checks the mapped proxy by full path and joins any live refusal worker before a silent exit. |
| `fixture_late_launcher.cpp` | A launcher with no WSOCK32 import. Inside `LauncherMain` it saves the first 14 bytes, loads the local engine and then wsock32 by its bare name, verifies the loaded path and compares the bytes. |
| `fixture_no_notification.cpp` | Test build of the wsock32 bootstrap in which the notification function returns an error or its lookup returns null. The real refusal code runs in both cases. |
| `fixture_other_winmm.def` | Another mod's stand-in, with `timeGetTime` forwarded to `kernel32.GetTickCount` and no loader product name. |
| `fixture_launcher.cpp` | The shared work of the main host's `bin\win64\launcher.dll`. The plain fixture exports `FixtureLauncherMain` as `LauncherMain`. It calls Winsock through its wsock32 import, records the arguments for the activation probe and runs `host_main`. One variant exports the function only as `FixtureVanillaMain` |
| `fixture_launcher_exports.asm` | Alternative `LauncherMain` entries built for `nl_proxy_tests`. They represent a direct jump, an indirect jump, a chain of both, a function shorter than the hook, and a jump into a different DLL. The three `_main` integration CTests use the plain launcher |
| `host_logic.h` | Declares the shared `host_main` entry and the command line passed to `LauncherMain` for the activation probe |
| `host_logic.cpp` | Dispatches the M4/M5 probes and hold mode. The marker records time, process id, process claim, and where winmm loaded from. It can also record a forwarded socket call. With `NL_TEST_AWAIT_LOG=1` the host waits until the refusal writer has written the log, a minute at most. |
| `activation_probe.h`, `activation_probe.cpp` | M4 host probe for module/static/delay paths, environment, DLL directory, W/A/PEB command line and a test-only TLS descriptor fault. On the launcher route it also records `winmain_arguments` and whether they match the end of the current ANSI command line |
| `fixture_runtime.cpp`, `fixture_static.cpp`, `fixture_delay.cpp` | Packaged fake d3d9 with one static and one delay dependency; controlled DllMain failures for rollback tests |
| `activation_integration.py` | M4 synthetic acceptance and unchanged-startup timing; R19: the RTX session marker's life (held while the game runs, gone when it is killed, none after an off switch, a leftover removed without RTX) and content packages only from subscriptions (ADR 0111); [usage](activation_integration.py.md) |
| `install_tests.ps1` | Both game layouts and both DLL/PDB pairs, earlier receipts, hash checks, foreign-file restoration and Steam protection. [Usage](install_tests.ps1.md) |
| `fixture_engine.cpp`, `fixture_shader.cpp` | M5: a fake `engine.dll` whose marker a patch set rewrites (DllMain copies it, so the probe sees whether the patch came first) and a `stdshader_dx6.dll` to override |
| `fixture_filesystem.cpp` | M5 (ADR 0013): a fake `filesystem_stdio.dll` that lists a folder with `FindFirstFileA`/`FindNextFileA` and `FindFirstFileExW`/`FindNextFileW` through its own imports, as GMod's does when it mounts add-ons |
| `fixture_luashared.cpp`, `fixture_dep_module.cpp`, `fixture_dep_runtime.cpp` | Loader 0.3.0 (ADR 0024): a fake `lua_shared.dll` that loads a binary module with `LoadLibraryExA` through its own import, as GMod's does for `require`, and a `gmcl_nl_dep_win64.dll` whose static import `nl_dep_runtime_win64.dll` is deployed only beside it in `garrysmod\lua\bin` |
| `session_probe.h`, `session_probe.cpp` | M5 host probe (`--m5-probe`): loads `bin\win64\engine.dll` and `stdshader_dx6.dll` as the engine does, lists `garrysmod\addons` (relative and absolute) and `garrysmod\cfg` through the fake `filesystem_stdio.dll`, and records it all with the command line. R19: loads the shader again with `LOAD_LIBRARY_SEARCH_DEFAULT_DIRS` (proxy F-05), and with `NL_M5_DEP_RETRY` set requires the binary module once with its runtime moved aside and once with it back (proxy F-04) |
| `session_integration.py` | M5 synthetic acceptance: patch before DllMain, override, session cfg, restore; R19: the override with a caller's search flag, and a module dependency tried again after a failure; [usage](session_integration.py.md) |
| `busy_computer.py` | Sets the shared hang limit and keeps test processes at normal priority. The observer test inspects each process's thread priorities without changing them. [Checks and error handling](busy_computer.py.md) |
| `check_imports.py` | Standard-library PE import/delay-import check for both proxies. Each must import only KERNEL32. [Usage](check_imports.py.md) |

With wsock32 installed, `nl_proxy_tests` checks each completed start and its phase in the current and rotated logs.
Both executable names in the table are in `bin\win64`.

| Installed winmm | `gmod.exe` | `gmod_win64.exe` |
|---|---|---|
| Current loader | One entry start | One entry start |
| Before-claim fixture | One entry start | Entry start, then launcher start |
| Another mod's forwarder | One launcher start | One launcher start |
| No local winmm | One launcher start | One launcher start |

The before-claim fixture uses today's two entry names and leaves the claim unset. The compatibility rule
reserves only `gmod.exe` for the older loader. The suite also checks that a child replaces an inherited
parent PID, that an unclaimed current winmm leaves the launcher route open, and that the version resource
in `.rsrc` carries the product name on all three loader DLLs and the claim string on both shipped DLLs.

`nl_proxy_fallbacks` checks a pinned notification after `FreeLibrary` in the root and in `bin\win64\hlmv.exe`,
and the refusal writer after its importing launcher is freed. Short, missing and external launcher entries
must log the exact reason and release the claim. A late wsock32 load must leave the running `LauncherMain`
intact. Engine-before-launcher and failed notification registration must log the reason in the root and
leave a tool's folder tree untouched. Junctions at `native-loader` and at `native-loader\logs` must leave
their outside targets empty after the refusal writer finishes. Each junction case prints a skip if the
filesystem cannot create the link. To repeat the group, run
`ctest --preset win64-release -R "^nl_proxy_fallbacks$" --repeat until-fail:20 --output-on-failure`.

Run all tests through `tools/build.ps1`, or select `nl_backend_tests`, `nl_proxy_tests`, `nl_proxy_fallbacks`, `nl_proxy_generated_exports`,
`nl_proxy_installer` with CTest. `nl_proxy_tests` exercises both hosts. `nl_activation_integration`,
`nl_session_integration`, `nl_exit_observer_integration` and `nl_telemetry_integration` use `host.cpp`.
`nl_activation_integration_main`, `nl_session_integration_main` and `nl_exit_observer_integration_main`
use `main_host.cpp` with `fixture_launcher.cpp`. All of these host tests use `host_logic.h` and
`host_logic.cpp`. Tests never launch or modify a real game. C++ host scratch directories live under
the CMake binary directory (`loader/proxy/tests/scratch`); installer roots live only in `out/`.
Neither test writes generated executables to the system temporary directory.

The exit-observer CTests run in both layouts. Other process-host CTests
set `NATIVE_LOADER_EXIT_REPORT=off` because they deliberately terminate hosts while testing
unrelated deployment behavior; the dedicated observer test uses `quiet` to exercise real JSON
reporting. The three pure formatting/localization cases live in `nl_proxy_tests`.
Those cases also reject lossy question-mark replacements in the embedded messages. The Python
catalog check rejects both those replacements and U+FFFD before CMake embedding.
If antivirus blocks the newly built DLL, tests must fail with the OS error; no exclusions, security
settings or alternate loading paths are added by the tests.

M4's `nl_proxy_kernel32_imports` checks both built DLLs. Each activation CTest builds actual
packages with the runtime packager from three test DLLs, then exercises startup/activation in
synthetic game processes below `out/tmp`. The scenarios cover unchanged deployment,
System32 Vulkan (when installed), static and delay dependencies, off switches, user layers/arguments,
source failure/removal/Workshop disable, locks/pending recovery, another same-root process, invalid
configuration/journal, DLL initialization failures, swap fallback, path/cwd/size preconditions and
status cleanup. It records ten unchanged-startup timing samples and keeps text evidence under
`out/m4-synthetic`. No real game is launched by CTest.

Both M5 session CTests use a runtime package and a fixes development folder (patch set,
override, session variables) in a synthetic game whose `bin\win64` holds the engine fixtures. Five
scenarios: RTX with `-insecure` (patched before DllMain, override, session cfg, user values recorded),
without `-insecure` (no patches, override still), RTX off (vanilla engine and shader, restore cfg run
once), the next start (record forgotten), and a later RTX session (recorded again). R1 added an
invalid journal (no restore), a restore that keeps a value the user changed, a `filesystem_stdio.dll`
without an import name table, and junctions where `loader.log` and `session.json` live (never written
through). Evidence under `out/m5-synthetic`. Loader 0.3.0 added module dependencies to the same
package: the probe loads the fake module through the fake `lua_shared.dll` in RTX sessions, in starts
without RTX and after a failed activation (it loads, its runtime loaded first from `lua\bin`), and with
the loader off (`ERROR_MOD_NOT_FOUND`).

## R6 T1 synthetic checks

`activation_probe.cpp` also captures DXVK_AFTERMATH_DUMP_PATH at host entry.
The [issue 53 fixture](activation_integration.py.md#workshop-enhancement-ranges-issue-53) in
`fixture_runtime.cpp` maps the verified Workshop DDS range it receives from the bootstrap.
`activation_probe.cpp` reads both data exports from the exact loaded proxy after the
synthetic archive is replaced. Both layouts check successful and refused handoffs.
`activation_integration.py` covers first-match loader layer order, diagnostic layer/folder/env,
next_start once, preview/re-arm/config preservation, always/off, built-in low fallback, invalid
tier notes, CLI equality and generated medium/low payload copies. `test_presentation.cpp` checks
I2 in menu data and the localized row embedding. All fixtures stay below this worktree's out.

The signed recipe tests start both synthetic host layouts with proxy targets that trust the test-only signer. They exercise verification, fallback, opt-out, the live-runtime gate, exactly-one matching and manifest deduplication. [signed_recipes.py](signed_recipes.py.md)

`test_recipe_watcher.cpp` stalls the disk writer after snapshot capture, checks allocations on the notification thread, exercises both selections and verifies that reloads and earlier mappings are recorded. It also checks write-failure logging and recovery. The engine fixture's inert reviewed sites report their six bytes at attach. The early-runtime fixture links to that engine before activation commits.

`test_fault_location.cpp` supplies named Windows event values and binary minidumps with process,
image, time and module-range variations, receipt integrity, corroboration, conflicts and missing candidates. `test_loading.cpp` exercises disk-space decisions,
the native button, the deadline and the process WER flag interface.

`account_subscriptions.py` tests both bootstrap routes with generated archives and two fixture accounts, including the three `workshop.account` values, a blocked withdrawal and CLI rollback. Its [usage](account_subscriptions.py.md) also covers comparing the shared-record escape with a locally built 0.16.0 CLI.

`test_accelerator_grant.cpp` covers the opt-in policy. The synthetic filesystem probe also lists the real marker and its process-local view. Both startup routes run the grant cases. A second test starts concurrent renamed hosts and denies process queries on its own held child. [accelerator_grant.py](accelerator_grant.py.md) · [running_game_claims.py](running_game_claims.py.md)

`nl_accelerator_grant_lua_*` runs the shipping proxies, whose `capabilities::available()` registers
`accelerator-without-rtx` and `processor-set`, and joins a start's real `status.json` to the add-on's real autorun.

`auto_update_probe.cpp` (`--auto-update`, `--auto-withdraw`) runs the RTX client module's automatic consent in the synthetic host: `loader/client/update_consent.cpp` built as `nl_client_update_test` with the test seams, the hosts taking the test key (`nl_test_keys`) as the test proxies do ([ADR 0394](../../../docs/decisions/0394-loader-updates-install-by-default.md)). `loader_update.py`'s `pkg-auto` has it approve the update the RTX package delivers and follows the swap, the trial and the commit; `pkg-auto-withdraw` withdraws the approval from a later start and nothing is replaced.

`update_probe.cpp` requests the native review in the synthetic host, checks the signer and files, and presses the real dialog controls (install, withdraw, try again). `loader_update.py` exercises staging, exit, restart, rollback, repair, withdrawal, a start racing the helper's game lock, a swap refused by a mapped DLL, retirement of a finished journal under a hand-installed pair and a library reached through a junction on both routes with signed local fixtures, synchronised with the helper's exit. CTest registers `nl_loader_update_bin` and `nl_loader_update_main`.

For loader 1.1.1, `activation_probe.cpp` observes the host's effective ReShade and Vulkan variables.
`test_recipe_watcher.cpp` checks the selected DLL path, a different DLL of the same name, a mapping
that predates registration, unload and reload, rollback during a pending write, and no allocations
in the notification callback. See [ADR 0592](../../../docs/decisions/0592-reshade-startup-and-layer-observation.md).
