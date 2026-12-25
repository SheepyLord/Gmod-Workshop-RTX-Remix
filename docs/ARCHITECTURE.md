# Architecture

How the loader gets RTX Remix (and other native payloads) into a vanilla 64-bit Garry's Mod.
Facts behind each step, with sources, are in [RESEARCH.md](RESEARCH.md); the reasons for each choice
are in [decisions/](decisions/README.md).

## Goals and limits

- One bootstrap installed by the user, as two files: `GarrysMod\bin\win64\winmm.dll` and
  `GarrysMod\bin\win64\wsock32.dll`. Which of them the game loads first depends on the branch
  ([ADR 0308](decisions/0308-the-loader-on-the-main-branches.md)). The loader is `winmm.dll`; from loader 1.0.5
  `wsock32.dll` is a small forwarder that hands the start to it
  ([ADR 0324](decisions/0324-wsock32-forwards-and-winmm-starts-the-loader.md)). Everything else arrives in packages.
- Steam's files stay byte-identical on disk, so updates and "verify integrity" never fight us.
- With RTX off, or anything going wrong, the game runs exactly as vanilla.
- Native code only from allowlisted packages until signed packages exist
  ([ADR 0003](decisions/0003-native-trust-allowlist.md)). Content packages (Remix mods, Lua add-ons)
  from any subscribed Workshop item need no allowlisting
  ([ADR 0027](decisions/0027-content-packages-from-any-subscription.md)).
- Not goals (for now): 32-bit GMod, dedicated servers. Linux with Proton is planned
  ([ADR 0379](decisions/0379-garrys-mod-under-proton.md)).

## Boot sequence

```
x86-64 branch (the entry route):
Steam ─► GarrysMod\gmod.exe (launcher) ─► bin\win64\gmod.exe   (working dir = game root)
                                              │ static import WINMM.dll, searched in bin\win64 first
                                              ▼
1. winmm.dll (ours) DllMain ── loader lock held: do almost nothing
     • resolve the real %SystemRoot%\System32\winmm.dll for the forwarded exports
     • the executable must be beside the file and be gmod.exe or gmod_win64.exe; off switches:
       -nonativeloader, NATIVE_LOADER_DISABLE=1, native-loader\disable  → stay a pure pass-through
     • claim the process, patch the EXE entry point to jump to our start-up step

default, prerelease and dev branches (the launcher route, ADR 0308):
Steam ─► GarrysMod\gmod_win64.exe ─► LoadLibraryEx(bin\win64\launcher.dll) ─► LauncherMain
                                              │ launcher.dll's static import WSOCK32.dll, searched in bin\win64 first
                                              ▼
1. wsock32.dll (ours, a forwarder: ADR 0324) DllMain ── loader lock held: do almost nothing
     • resolve the real %SystemRoot%\System32\wsock32.dll for the forwarded exports
     • read the export table of bin\win64\winmm.dll without running it; if it offers the launcher
       route, load it by its full path and call NativeLoaderLauncherRoute (winmm.dll from here on)
     • the executable must be in the game root or beside the file, whatever its name; the same off
       switches; never in a Chromium helper (--type=), never when the entry route claimed the process
     • claim the process, patch the export LauncherMain of the launcher.dll beside the file

Both routes: the game root is the folder two levels above the proxy file.
2. Start-up step (EXE entry point or LauncherMain, loader lock free, before any engine DLL)
     update    one existence check for a loader update in flight (native-loader\updates\journal.json),
               and, before activation, one for the update record the RTX package delivers (ADR 0323);
               only a swap or restore under way, or a trial that failed twice, starts the game plainly
               (ADR 0317)
     claim     publish this game's claim (its root and the root folder's identity) for other
               installs' deployers (ADR 0315)
     preflight valid enabled config and valid journal; missing/disabled/invalid means stay vanilla;
               then, for an enabled config, Windows Error Reporting's crash and hang snapshots off for
               this process (ADR 0314)
     discover  allowlisted Workshop items + local .gma + dev folders; distinguish explicit addon disable;
               then the subscribed items whose .gma holds a package, as content-only candidates; the
               signed-in Steam account's list, read once, per workshop.account (ADR 0313)
     plan      choose package versions, resolve conflicts (one active runtime); keep the last good
               generation if an unavailable/invalid still-allowlisted source would remove/replace it
     deploy    stage → verify CRC32 + SHA-256 → atomic rename; journal every write; back up
               anything replaced; never touch user-edited files or user.conf; a first install that
               does not fit shows the disk window with Continue without RTX (ADR 0314); its own
               files moved aside, replaced or taken back from the rollback copy by size and time
               under a handle that shuts out writers, read only to delete them (ADR 0392)
     processor the optional processor set, when performance.processor_set asks for it (ADR 0316)
     activate  the render recipes chosen (the signed file's sets when its signature and conditions
               hold, else the manifest's) and published with the activation commit (ADR 0311);
               verify cwd, MAX_PATH, and the journaled size and time of every runtime, layer and
               override file (ADR 0014); apply environment and layers,
               reversible kernelbase W/A + PEB command-line descriptor swap,
               optional preload of System32\vulkan-1.dll,
               the runtime folder first on PATH (ADR 0010) and an AddDllDirectory folder,
               without an NVIDIA GPU a layer with Remix's own preset (ADR 0030),
               ReShade's Vulkan layer when remix.reshade allows it: native-loader\reshade
               made once from the bin or root ReShade.ini, VK_LAYER_PATH if present or
               VK_ADD_LAYER_PATH otherwise, VK_INSTANCE_LAYERS, RESHADE_BASE_PATH_OVERRIDE
               (ADRs 0028 and 0592), then
               LoadLibraryExW(<absolute package runtime d3d9.dll>, LOAD_WITH_ALTERED_SEARCH_PATH),
               then the runtime's late bare-name DLLs (FSR, NRC's CUDA) by absolute path: by the
               time the runtime asks for them, PATH has been rewritten (ADR 0030)
     report    native-loader\logs\loader.log, atomic garrysmod\data\native-loader\status.json
   then jump to the original entry point, or call LauncherMain with the arguments of the
   process's current command line
3. Engine start-up. When shaderapidx9.dll loads, its import of "d3d9.dll" binds to the
   module already loaded under that name: the Remix runtime. No preload → normal search
   → whatever d3d9.dll the install has (vanilla system DLL, the user's DXVK, or a ReShade
   set up for Direct3D 9, which an RTX session therefore never loads).
4. In game. gmcl_RTXFixesBinary finds the runtime with LoadLibraryW("d3d9.dll") as before.
   The Lua companion shows status. Workshop downloads land during the session and are
   deployed at the next launch ("restart to apply").
```

Failure rule: any error in step 2 is logged, nothing half-deployed is activated, and the game
continues vanilla. A broken deployment is rolled back from the journal on the next start.

## Why each mechanism

| Mechanism | Reason |
|---|---|
| `winmm.dll` proxy | `bin\win64\gmod.exe` imports `WINMM.dll` and `dbghelp.dll`, neither a KnownDLL, so a copy in `bin\win64` loads first and earlier than any engine DLL ([ADR 0001](decisions/0001-bootstrap-winmm-proxy.md)) |
| `wsock32.dll` proxy | On the default, prerelease and dev branches the executable is `<root>\gmod_win64.exe` and takes System32's `winmm.dll`; it loads `bin\win64\launcher.dll` with an altered search path, and the launcher imports `WSOCK32.dll`, not a KnownDLL and loaded by nothing earlier, so a copy in `bin\win64` loads with the launcher and earlier than any engine DLL ([ADR 0308](decisions/0308-the-loader-on-the-main-branches.md)). From loader 1.0.5 it only forwards and hands the launcher route to `winmm.dll`: Windows Defender's cloud took 1.0.4's, built from the whole loader, for a trojan ([ADR 0324](decisions/0324-wsock32-forwards-and-winmm-starts-the-loader.md)) |
| Entry-point hook | Real work (file I/O, `LoadLibrary`) is unsafe under the loader lock in `DllMain`; at the EXE entry point all static imports are loaded and the lock is free |
| `LauncherMain` hook | When `wsock32.dll` loads, the entry point has already run. The launcher's export `LauncherMain` is the next call the executable makes: found by name in the export table, checked against the exception table, patched and restored like the entry point |
| Preloading `d3d9.dll` | Windows binds an import to an already-loaded module of the same name, wherever it came from, so the runtime lives in a versioned folder and `bin\win64` stays clean ([ADR 0004](decisions/0004-runtime-in-versioned-folder.md)) |
| Config layers through env vars | The runtime accepts comma-separated lists in `DXVK_CONFIG_FILE` and `DXVK_RTX_CONFIG_FILE`; package defaults go below the user's own `rtx.conf` instead of overwriting it |
| ReShade as a Vulkan layer | The loader prepares isolated settings and requests the package layer before Vulkan starts. The module watcher can later report a mapping of the deployed DLL. See [ADR 0592](decisions/0592-reshade-startup-and-layer-observation.md). |
| Patch sets applied at module load | RTXFixesBinary applies its culling patches from Lua, after the device exists; its shaderapidx9/materialsystem sets "don't apply properly" that late. Patching when the DLL is mapped, before its code runs, should fix that (verified in M5) |
| Two-phase updates | GMod downloads Workshop updates after start-up, when `d3d9.dll` is already loaded; replacing a loaded runtime is impossible, so the next launch deploys it |
| Status file instead of a binary module | The Lua companion only needs to read state; `file.Read` on `data/` needs no native code |

## Package sources and planning (M2)

Packages are found without the Steam API (it is not initialised yet at step 2), and only these sources are looked at
(`nl::discovery`): what `native-loader\config.json` allowlists and, unless `allow.subscribed_content` is false, the
index of every subscribed Workshop `.gma`, for content-only packages
([ADR 0027](decisions/0027-content-packages-from-any-subscription.md)). What is allowlisted can be:

- Workshop: `<library>\steamapps\workshop\content\4000\<id>\`, holding exactly one `<name>.gma`
  (plain) or `<hash>_legacy.bin` (LZMA-wrapped, older uploads). The library is the one the game root
  sits in, else the one Steam's `libraryfolders.vdf` lists for app 4000. `appworkshop_4000.acf`
  gives each item's installed version; GMod's `garrysmod\cfg\addonnomount.txt` disables items. An
  item the acf lists nowhere, with its folder gone, was unsubscribed: its package is removed with no
  rollback copy ([ADR 0025](decisions/0025-unsubscribe-removes-the-package.md)). From loader 1.0.4 the
  signed-in Steam account's own list (`userdata\<account>\ugc\4000_subscriptions.vdf`) also decides, per
  `workshop.account`: an item switched off or not listed for that account is withdrawn with a rollback copy; when the
  account cannot be read, `"auto"` uses the shared record as 0.16.0 does
  ([ADR 0313](decisions/0313-workshop-packages-follow-the-signed-in-account.md)).
- Local `.gma` / `.bin` archives and unpacked development folders.
- Later, if chosen: a manifest-declared URL with a pinned SHA-256 ([ADR 0002](decisions/0002-source-agnostic-payloads.md)).

A package is in one of two layouts ([ADR 0391](decisions/0391-two-package-layouts.md),
[PACKAGE_FORMAT.md](PACKAGE_FORMAT.md#layout-2-the-package-where-vanilla-garrys-mod-mounts-it)): layout 1 under
`native/`, which every released loader reads and vanilla Garry's Mod refuses to mount, and layout 2 under
`data_static/native-loader-package/<id>/`, which loaders from 1.1.0 on read and vanilla Garry's Mod mounts. Discovery
takes an archive or a development folder that holds either layout's manifest (the subscribed-content scan reads only the
index). The package reader decides the layout from the stored names and presents layout 2 under layout 1's names, so the
manifest checks, the plan, deployment, the journal and activation see one layout; the manifest's bytes, and so the
package version's identity, are the same in both.

Each candidate's package is loaded (`nl::package::load`: manifest read, parsed against schema 1 and
checked against the files) and `nl::planner::make_plan` decides what is active, with a reason for
everything that is not: precedence dev folder > local > Workshop, one runtime, no overlapping root
files ([ADR 0006](decisions/0006-package-precedence-and-planning.md)). `nlctl plan <game root>` shows
the result without changing anything. Deployment of the plan is M3 (below); activation of the
runtime M4.

## Deployment (M3)

`nl::deploy` turns the plan into files on disk as one transaction per run
([ADR 0007](decisions/0007-transactional-deployment.md)). `nlctl apply` runs it outside the game;
from M4 the start-up step does. Each run goes through these steps:

```
lock      defer while a game of this install runs, or one the loader cannot identify (a game of another install,
          known by its claim, does not defer; ADR 0315); then exclusive native-loader\lock
recover   undo a transaction an earlier run left unfinished (journal "pending"), finish clean-up
plan      M2's plan; then for every root file: keep, replace, add, remove, adopt, or block its package
stage     extract into native-loader\staging\<transaction>\ in one pass per archive, checking size,
          GMA CRC-32 and the manifest's SHA-256 (CNG); a failure re-plans that package as broken
intent    write the steps to the journal (pending)
move      renames on one volume, on the verified handles: old root files aside into backup\<gen>\, new
          payload folders and files into place; an update keeps an exact private payload folder or
          hard-links an unchanged private file instead of extracting it; renames are made durable at
          barriers before dependent steps and before the commit (ADR 0312)
commit    write the new journal: the new generation, the previous one kept for rollback
clean up  delete staging, retired generations' files (only if unchanged) and empty folders
```

It replaces or removes only files it placed itself. Its own unchanged files are moved aside by their recorded size
and time, under a handle that shuts out writers, and are read in full only before they are deleted
([ADR 0392](decisions/0392-an-account-switch-costs-what-changed.md)). A `replace-owned` file the user changed is put
back and the changed copy kept in `native-loader\backup\edits`; someone else's file at such a path is adopted when it
has the right content, else kept in `backup\originals` and put back when the package goes
([ADR 0035](decisions/0035-restore-automatically.md)). A `create-only` file the user changed stays theirs.
`rollback` is a transaction back to the previous generation, and `uninstall` retires everything. A run with nothing to do
writes nothing; [RESEARCH.md](RESEARCH.md) section 9 has the timings.

### Workshop enhancements

With a matching runtime, the [direct readers](decisions/0595-read-workshop-enhancements-in-place.md)
keep approved data members in the subscribed GMAD. Ordinary root ownership, subscription
and manifest checks still run first. A conversion retires identical owned copies only
after commit. Active ranges come from the checked open archive on this launch.
Rollback checks that the selected generation can be served or restored before moving files.

## Startup activation (M4)

The bootstrap calls `nl::startup::prepare` after the initial M1 log. Missing/disabled/invalid config
or an invalid journal causes no deployment or activation. Only the current process is excluded from
the running-game check. A second game of the same install (by its claim or image path,
[ADR 0315](decisions/0315-a-running-game-that-is-known-does-not-block-deployment.md)) or a busy deployer defers
deployment; a current
generation may activate only when its journal has no pending transaction. Startup retains the last
good generation when a still-allowlisted source fails, including during staging. Explicit allowlist
removal and addon disable remain intentional removals; M3 rollback holds are preserved
([ADR 0009](decisions/0009-startup-deployment-last-good.md)).

Activation follows [ADR 0008](decisions/0008-activation-at-startup.md): package config layers precede
the user's existing list (or the default root conf), ordinary user environment values are retained,
missing launch arguments are appended (then a borderless window the size of the primary display,
unless the user chose a window mode: [ADR 0018](decisions/0018-rtx-sessions-in-a-borderless-window.md)),
System32 Vulkan is optionally loaded, the runtime folder is
put first on `PATH` for bare-name delay loads ([ADR 0010](decisions/0010-rtx-session-extras.md)),
and the absolute d3d9 path is preloaded last. A failed step undoes earlier process changes. Rollback
state is owned outside the SEH frame, so native faults cannot skip it. Once the runtime is loaded,
activation is committed before anything is reported: a status file or log line that cannot be
written is only logged and never unloads the runtime. So a missing or stale `status.json` does not
mean the game stayed vanilla; compare its process id and time with the running game, and check the
loaded modules (or `session.json`) to tell.

Launch arguments are now resolved: kernelbase's validated cached-string descriptors and the PEB
are swapped together, including byte lengths and terminator capacity, before the game CRT/engine
reads them. A refused swap prevents activation and reports exact fallback launch options; the user
decides whether to supply them. No Steam settings are written. Chromium helper roles remain inert.

The status file describes startup activation, not later renderer health. Runtime initialization and
actual path tracing are verified separately using Remix logs and the user's on-screen confirmation.
Uninstall removes the generated status file and its data folder when empty.

## RTX-session extras (M5)

The runtime alone does not render like the classic RTX install: that install also patches four
engine DLLs on disk, replaces `stdshader_dx6.dll` with fixed-function ports, runs the RTX console
variables from its `autoexec.cfg`, and carries the fixes' Lua add-ons and binary modules. The loader
does each without touching Steam's files and only in sessions where a runtime activates
([ADR 0010](decisions/0010-rtx-session-extras.md), [ADR 0011](decisions/0011-lua-addon-folders.md)):

```
start-up (RTX on)   record the user's archived values of the session variables (config.cfg)
                    write cfg/nativeloader_session.cfg; add +exec nativeloader_session.cfg
                    register the DLL-load watcher (LdrRegisterDllNotification), hook the game's
                    LoadLibrary* imports
engine DLL mapped   apply its patch sets (pattern exactly once; the RTX package's reviewed recipes in every
                    RTX session, others only in -insecure sessions); hook its imports
stdshader_dx6 load  filesystem_stdio's LoadLibraryExA(<root>\bin\win64\stdshader_dx6.dll) loads the
                    package's copy instead
start-up (RTX off)  if values were recorded: write cfg/nativeloader_restore.cfg, +exec it, once;
                    if a package is marked requires_remix: register the watcher for its add-ons
filesystem_stdio    (RTX off) its FindFirstFile*/FindNextFile* imports are hooked; searches of
  mapped            <root>\garrysmod\addons skip that package's add-on folders, so GMod does not
                    mount them (ADR 0013)
```

The fixes' Lua add-ons, binary modules, Remix mods and seed data are ordinary root files of the
fixes package (`garrysmod/addons/<addon>`, `garrysmod/lua/bin`, `rtx-remix/mods`,
`garrysmod/data/<folder>`); [`package_fixes.py`](../tools/package_fixes.py.md) builds it from the
fixes repo and marks it `requires_remix`, so its add-ons stay out of RTX-off sessions without any
file being moved ([ADR 0013](decisions/0013-rtx-only-addons-hidden-without-rtx.md)). Results land in
`garrysmod/data/native-loader/session.json`, which the Lua companion prints.

**Two engine lines.** The default, prerelease and dev branches run another engine build than the x86-64 branch:
its interfaces are laid out differently and the same functions are other machine code
([ADR 0309](decisions/0309-the-packages-native-modules-on-both-engine-lines.md)). The loader itself does not care,
since it talks to no engine interface. From loader 1.0.4 the package's signed `render-recipes.json` carries seven render
recipes for each line, and the loader applies the set whose conditions hold as each DLL is mapped
([ADR 0311](decisions/0311-render-recipes-from-a-signed-file.md)). When that file cannot be used, two things stand in:
the manifest's seven recipes, which are bytes of the x86-64 branch's code (three occur on the other line as they are),
and the engine guard, a module of the package, which applies that line's forms of the other four once the menu's Lua
opens it. The package's modules that talk to the engine ask which engine they are in first; the RTX fixes' client
module exists once for each line, and the add-on's Lua asks for the one of the layout it finds.

## Open questions (tracked in the roadmap)

- VAC: RTX sessions start without `-insecure`, and the RTX package's seven reviewed render recipes are written into
  four engine DLLs in memory there too, secure servers included (`patch_sets.allow_rtx_render_patches`, on by default;
  with it off RTX does not start without `-insecure`). The RTX fixes' module and the engine guard hook the engine in
  those sessions as well. Other packages' patch sets stay off without `-insecure`
  ([ADR 0052](decisions/0052-scoped-rtx-multiplayer-bootstrap.md)).

Answered: `stdshader_dx6.dll` is loaded by full path (`filesystem_stdio`'s `LoadLibraryExA`), so M5
redirects it through import hooks; and in the field install, next to a `vulkan-1.dll` in
`bin\win64`, the runtime binds System32's (M7, [report](handover/M7-report.md)).

## Updating the bootstrap

A player can request a native review from the verified main-menu module. The menu passes no parameters. Review update reads the signed record and the two DLLs the RTX package delivers as payload, the files the loader deployed and nothing on the network; Check for a loader update also fetches bounded GitHub release data through WinHTTP, bound only on that click ([ADR 0323](decisions/0323-the-loader-update-delivered-with-the-rtx-package.md)). Either way the bootstrap authenticates the record's exact bytes for the `loader-update` purpose. By default no click is needed for an update the RTX package delivers: the RTX client module stages the two versioned DLLs and records the same consent at the main menu, for the loaders it knows, unless the player declined the version or turned automatic installs off ([ADR 0394](decisions/0394-loader-updates-install-by-default.md)). With automatic installs off, the notice's or the native window's Install button does it. A hash-checked copy of the loader that approved the update waits outside the game, verifies the consent, checks the signed policy again at the source the files came from (the package's files, or GitHub) and backs up the old files without holding the game lock, then takes it only for the write-through replacements. The newly installed loader counts and acknowledges its own trial before returning to the engine; the old loader's saved copy restores it after two failed starts. A finished update is retired at once, so later starts, including a loader installed by hand, cost one existence check. Only a swap provably under way and a twice-failed trial keep a start from loader work. [ADR 0317](decisions/0317-the-loader-updates-itself.md) · [Update state](ON_DISK_LAYOUT.md#bootstrap-updates)
