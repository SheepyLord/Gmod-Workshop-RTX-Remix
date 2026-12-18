# The Model Hotloader in starts without RTX (bookmarked, 2026-12-17)

The user's report of 2026-12-17, relayed by the GMod MCP session and the coordinating session: "In a start without the
loader, the Model Hotloader showed "its binary module is not installed". I had noticed that and it might be a bug. User
should be able to use hotloader models without loader. Some user had reported issue where they subscribed the hotloader
but when RTX off, the hotloader module is gone."

Reproduced in the PoC and brought to the user as three options with a recommendation. The user: "Bookmark this for now,
no build." Nothing is built and nothing is decided. The decision record comes with a build; its number is chosen when it
is written, from 0420 up, after checking `main` and the unmerged `claude/*` branches (on 2026-12-17 two unmerged
branches held 0418 and the second of them to merge takes 0419).

## What a player gets today

Five starts of the PoC (the x86-64 build) on gm_construct, with loader 1.1.0 and the RTX package
`0.0.0-dev.20261217040340+6828d275`, each through [`tools/poc_session.py`](../../tools/poc_session.py.md) on the hidden
desktop. A probe add-on (client and server, scratch) reported a few seconds into the map which copy of the Hotloader's
Lua ran (the source file of its functions), its installation status, the Hotloader's modules in the process, the spawn
menu's creation tabs and the Hotloader's entity and weapon classes. The Workshop starts mounted the account's
subscriptions (825 of 871), among them the RTX item 3829070317 and the user's own stand-alone Model Hotloader item
3810025467 (2.3.0).

| Start | Stand-alone item | Lua that ran | Hotloader natives in the process | What the player has |
|---|---|---|---|---|
| r0: loader, RTX on | mounted | the package's copy, `addons/mmd_hotloader` | the runtime and both modules, from `garrysmod/lua/bin` | the whole Hotloader (External Models, its classes), no notice |
| r1: loader, RTX off | not mounted | none: the loader hides the add-on folders of every package that needs RTX (19 in the PoC), the companion's `nativeloader` and `mmd_hotloader` among them | none (the package's only module in the process is `gmsv_nlrtxclient_win64.dll`) | no Hotloader and no message: "the hotloader module is gone" |
| r2: loader, RTX off | mounted | the stand-alone 2.3.0, from its GMA | the package's 2.3.1 runtime and modules, the runtime loaded first by the loader | the whole Hotloader, with the notice "Model Hotloader needs attention": six warnings, everything runs. Its records do not know the package's 2.3.1 files, and it looks for its runtime in `bin/win64` |
| r3: `-nonativeloader` | not mounted | the package's copy, which returns at its first line ([ADR 0395](../decisions/0395-without-rtx-the-whole-package-stands-down.md)) | none | no Hotloader, no message |
| r4: `-nonativeloader` | mounted | the package's copy again, which returns: the deployed folder's `lua/autorun/mmdhl.lua` is loaded instead of the GMA's | none | no Hotloader; the stand-alone never runs |

All five quit normally. The notice the user quoted, "its binary module is not installed, broken or modified"
(`mmdhl.install.notice_binary`), is the Hotloader's text for a module that did not load (`installation_ui.lua`'s
`messages()`: a `missing`, `unreadable` or `mixed_builds` error, or a module Windows refused). None of the five starts
showed it with today's package. Read from the code, not measured with an older package: it is what a start without the
loader showed before ADR 0395 (2026-12-13), when the package's copy ran there and its `require` failed, and what the
stand-alone item shows wherever it runs without its natives where it expects them.

## Why

- **The loader hides the Hotloader in its starts without RTX**
  ([ADR 0013](../decisions/0013-rtx-only-addons-hidden-without-rtx.md)): `session::hidden_addons`
  (`loader/core/src/session.cpp:183`) lists the `garrysmod/addons/<folder>` of every package with `requires_remix`, and
  `hide_rtx_addons` (`loader/proxy/startup.cpp:244`) keeps them out of `filesystem_stdio.dll`'s searches. The RTX package
  is one package and the flag is the whole package's (`tools/workshop.json`, `--requires-remix` on the Model Hotloader
  part among others). Only the load accelerator's folder is let through, by its opt-in grant (`startup.cpp:281`,
  [ADR 0318](../decisions/0318-the-load-accelerator-without-rtx-as-an-opt-in.md)). The loader's module dependencies
  still apply in those starts ([ADR 0024](../decisions/0024-bundled-addons-and-module-dependencies.md); r2's
  `session.json`: `gmsv_mmdhl_win64.dll` loaded with the runtime from `garrysmod/lua/bin` first), which is why the
  stand-alone ran on the package's natives.
- **Starts without the loader stand the Hotloader down** (ADR 0395): its autorun
  (`mmd_hotloader/lua/autorun/mmdhl.lua:2`) and its entity, weapon and tool files return when the companion's
  `NativeLoaderRTXStart()` ([ADR 0206](../decisions/0206-rtx-a-removed-loader-left-removes-itself.md),
  `!!!!nativeloader_engine_guard.lua:42`) answers false. In the loader's starts without RTX the companion is hidden as
  well, so `NativeLoaderRTXStart` is nil and the gate would let the Hotloader run: there its hidden folder stops it.
- **Without the loader nothing loads the runtime first.** `gmcl_mmdhl_win64.dll` and `gmsv_mmdhl_win64.dll` import
  `mmdhl_runtime_win64.dll`, and Windows looks for it beside `gmod.exe`, not in `garrysmod/lua/bin` where the package
  puts it; a package may not write `bin/` ([PACKAGE_FORMAT.md](../PACKAGE_FORMAT.md)). Off switches load none of the
  package's native code by design (ADR 0206, AGENTS.md rule 4).
- **A deployed add-on folder wins over a Workshop GMA** for the same Lua path (r4), so the package's stood-down copy
  also keeps the stand-alone item from running in starts without the loader.

## The options put to the user

- **A, a loader change** (needs the user's approval and a loader release; [ADR 0394](../decisions/0394-loader-updates-install-by-default.md)
  installs a release by itself): in its starts without RTX the loader leaves visible an add-on folder its package marks
  with a marker file in that folder. Released loaders deploy that file as an ordinary file and ignore it; a manifest
  key instead would make them refuse the package, since the manifest's keys are checked
  (`loader/core/src/manifest.cpp:291`). The Hotloader's natives load there as in r2. Covers r1 and r2, where the
  package's own copy then runs without warnings. The off switches stay as they are.
- **B, package only** (against ADR 0206's "an off switch loads none of the package's native code" and rule 4, so a new
  decision record the user agrees to): the two modules delay-load their runtime and find it beside themselves, so
  `require` works without the loader; the Hotloader's gate stands down only where it cannot run (a client without the
  package's files, a removed loader whose files ADR 0206's clean-up takes away). Covers r3 and r4.
- **C**: in starts without RTX the package steps aside for a player's stand-alone item (other names for its natives
  and Lua paths). Not recommended: two copies of the Hotloader to keep apart, and players without the stand-alone gain
  nothing.
- Recommended: **A and B**, B in the package, A with the next loader release.

## What a build needs

### B

- Natives (`packages/model-hotloader/source/mmdhl/CMakeLists.txt:197`, the `mmdhl_client` and `mmdhl_server`
  targets): `/DELAYLOAD:mmdhl_runtime_win64.dll` and `delayimp.lib`; a `__pfnDliNotifyHook2` that answers
  `dliNotePreLoadLibrary` for that name with the runtime already in the process (`GetModuleHandleW`, so the copy the
  loader loaded first stays the one) or else the file beside the module (its folder from `GetModuleHandleExW` with
  `GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS`, then `LoadLibraryExW` by full path); `gmod13_open` resolves the imports at
  once (`__HrLoadAllImportsForDll`) and fails `require` with a Lua error naming the file, instead of a delay-load
  exception later. It is possible: the modules import only functions from the runtime (152 the client module, 108 the
  server's; no data and no vtables; the runtime exports with `WINDOWS_EXPORT_ALL_SYMBOLS`, :100), and the runtime's own
  imports are Windows' and the Visual C++ runtime's (`bcrypt`, `ole32`, `icu`, `Cabinet`, `MSVCP140` and the CRT), so
  nothing else is missing without the loader. Neither module imports `lib_coacd.dll`.
- Built with [`tools/ci/build_hotloader.ps1`](../../tools/ci/build_hotloader.ps1.md) and imported with
  `tools/inputs.py import`.
- Lua: the gate in `mmdhl.lua` and the Hotloader's entity, weapon and tool files;
  [`tools/tests/test_leftovers_lua.py`](../../tools/tests/test_leftovers_lua.py.md) (`COMPANION_GATE` :18,
  `CLASS_GATE` :38) learns the Hotloader's own gate; `overrides/installation.lua`'s runtime check (`missingAt`
  :159-213, `reportMissingRuntime` :422) counts a runtime the module loaded from beside itself as found.
- Checks: r3 and r4 again (the whole Hotloader, no notice), r0 unchanged, a client without the package joining a game
  hosted with RTX ([join-without-rtx-report.md](join-without-rtx-report.md)), the copy of the dev build.

### A

- `session::hidden_addons` leaves out a folder that holds the marker; the package puts the marker in `mmd_hotloader/`.
  Tests in `loader/tests` for a folder with and without it; r1 and r2 again (the package's copy runs, no notice). The
  package's copy has more RTX-side calls than the stand-alone that ran in r2: check that each holds without the
  companion.
- Prepared on a local branch and offered with the next loader release; nothing changes for released loaders before it.

## Left as it was

After the five starts the PoC was put back: `native-loader/config.json`, `cfg/client.vdf` and `cfg/server.vdf` byte
for byte, and the Hotloader's `data/mmd_hotloader/approved.json` and `workshop/state.json`, which the stand-alone 2.3.0
rewrote in r2. The probe add-on was removed and `out\r10\poc.lock` released. The probe and its driver were scratch,
kept with the coordinating session's notes, not in the repository.
