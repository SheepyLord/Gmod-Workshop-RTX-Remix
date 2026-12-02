# The loader on Garry's Mod's main branches: report

2026-12-02, Claude (a side session), with Codex workers for research, tests, review and documentation. Decision:
[ADR 0308](../decisions/0308-the-loader-on-the-main-branches.md). Plan: [main-branch-plan.md](main-branch-plan.md).

## What was asked

The user, 2026-12-02, with Garry's Mod's new notice that the x86-64 branch "is obsolete for Windows users" and "will
eventually be removed": "A loader update is approved, please make the loader adapt to the main branch 64 bit version.
You can run github actions to build the new loader but don't make the release yet, I am planning to ship a few more
features in the new loader." Asked the same day, they chose: test copies of the public and dev branches; the work on
`main`, unreleased and unannounced; the package's native modules ported in the same round; and "our loader should be
update resistance, meaning that it should still works after game update".

## What is built

- **The bootstrap is two files**, `bin\win64\winmm.dll` and `bin\win64\wsock32.dll`, two builds of `loader/proxy`.
  `winmm.dll` starts the loader from the executable's entry point when the executable is beside it (the x86-64
  branch). `wsock32.dll` starts it from `LauncherMain` of the `launcher.dll` beside it, whatever the executable is
  called and whether it is in the game's root or in `bin\win64` (the default, prerelease and dev branches, whose game
  is `<root>\gmod_win64.exe`). The start-up itself is the same code.
- **The game's root comes from the proxy file's own place.** `nl::game` (`loader/core`) holds the two layouts for the
  code that needs the executable: the running-game check, the exit observer, the leftover checks.
- **One start per process**: the route that starts claims the process; `wsock32.dll` also recognises a `winmm.dll`
  from before this work beside it, which cannot claim.
- **The tools**: the installer and the bundle carry both files (the receipt records each pair); the session tool and the
  smoke test know both layouts; `tools/qa/loader_route_audit.py` says, without starting the game, whether an install
  still has what each route relies on.
- **The runtime** knows the game by a name pattern (runtime patch 0137), where it compared with `gmod.exe`.
- **The package**: its leftover checks accept either file as "the loader is installed"; the RTX client module and
  the VR module are rebuilt on the changed `loader/core`. The native modules' own port is the section below.

Nothing a player reads was changed: the release record stays at 0.16.0, the loader's version is still 0.16.0, the
front README, the bundle's README, the reminder and the leftover texts still speak of one file, and the changelog has
no line about any of it.

## How it was tested

- **The gate** (`tools\test.ps1 -Config Release`) passes: 40 CTest tests and 2,468 Python tests. `nl_proxy_tests` grew
  from 52 to 73 cases (the two hooks, the off switches on both routes, a renamed and a moved executable, a launcher that loads after `wsock32.dll`, one
  start with both files in either layout, an older loader's `winmm.dll` beside the new `wsock32.dll`, a
  `LauncherMain` behind an `E9` or `FF 25` jump, and three refusals that must leave the game vanilla with their
  reason in the log); the deployment, session and exit-observer scenarios through the launcher route
  (`nl_activation_integration_main`, `nl_session_integration_main`, `nl_exit_observer_integration_main`); 142
  installer checks (both layouts, an upgrade from a one-file receipt, foreign files, locked files, roll-back); 13
  tests of the route audit.
- **The route audit on the three builds** (`tools\qa\loader_route_audit.py`): the x86-64 copy would start by the entry
  route; the public and the dev copy by the launcher route. Their `launcher.dll` exports `LauncherMain` at the start of
  a function-table entry of 72 bytes (167 on x86-64) and imports `WSOCK32.dll` by ordinals 115 and 116
  (`WSAStartup`, `WSACleanup`); neither proxied name is a KnownDLL on this Windows.
- **The smoke test on the copy of the public branch's build** (25375506): five starts to a map (no loader, loader
  enabled, each of the three off switches). The enabled start's log says `phase=launcher_main` and
  `proxy=wsock32.dll`; the console logs of all five agree, but for one line of the engine's heap compaction whose byte
  count moves with the loader's own allocations and is now compared without its number.
- **A first RTX session on that copy**, with the package as published that day: the loader deployed it (2,057 changes
  in 22.8 s), activated the runtime, redirected the shader DLL, applied three of the seven render recipes (the other
  four do not occur in that engine build) and the game reached the map in 31.3 s. Then the RTX fixes' client module
  crashed: the next section.
- **The x86-64 PoC with the package built from this commit**, three sessions to gm_construct, run again after the
  review's fixes, each path traced, with all seven render recipes applied, no Lua error and a normal quit: the new bundle (the log says `proxy=winmm.dll`,
  `phase=exe_entry_point`; `bin\win64\WSOCK32.dll` is loaded and stays a proxy); the released 0.16.0 `winmm.dll`
  alone (from the GitHub release's bundle); the released `winmm.dll` with the new `wsock32.dll` beside it (0.16.0
  starts, the new file stays a proxy).
- **Steam's files**: after all sessions the public copy verifies against its two depot manifests, 2,902 files, none
  missing or changed, and nothing of the loader left in `bin\win64`.
- **Review.** A Codex reviewer was stopped by its provider's content filter after three findings: a `LauncherMain`
  shorter than the patch could borrow bytes of the next function (fixed, with a test), the two files asked about the
  claim differently (fixed: each asks before it takes a route), and two gaps in the installer's uninstall (fixed,
  with the tests above). A Claude reviewer then read the loader's changes and ran its own experiments: no defect on
  the two real layouts, six in the fallback paths that exist for a changed game, all fixed. A `wsock32.dll` that
  waited for a launcher could be freed while Windows still called into it (it pins itself now). The one-start mark
  was a named event, which another program could make first and whose failure went unnoticed (it is a variable of
  the process's own environment now, set before the hook goes in and taken off when the hook cannot). The exit
  observer knew the game by two fixed paths (by its two folders now). Some routes ended without a reason, and a
  `wsock32.dll` that only arrived when the game was already running would have patched a `LauncherMain` nobody
  calls again (it refuses and says so). The refusal's log could make its folder behind a link (it stops at one).
  The leftover checks did not count the main branches' 32-bit game as a running game (they do, unless it is the
  x86-64 branch's launcher that started this game). Each fix has its test: nine cases of `nl_proxy_fallbacks` (a
  waiting file freed and notified again, the refusal thread outliving its launcher, a late `wsock32.dll`, an engine
  without a launcher, no notification, junctions under `native-loader`, the three refusals), twenty runs in a row
  without a failure; every combination of the entry route's two names with this loader's, an older loader's, another
  mod's and no `winmm.dll`; a child that inherits its parent's mark; the version resource's two marks; the observer
  with a renamed executable and with one outside the game; `nl::game` and the two running-game checks with stand-in
  processes.

## The package's native modules on the default branch

The default and dev branches run another engine build than the x86-64 branch ("the classic line" below): the base
of its engine interfaces has five functions where the x86-64 branch has nine, so the material system, the file
system, the model cache, the studio renderer and the console-variable interface are laid out differently, console
variables store their numbers differently, and the same engine functions are compiled to other machine code. A module
built for the x86-64 branch's engine that talks to those interfaces misreads the classic one.

What the research found, module by module (static analysis of the three builds, each claim with an instruction or a
table from every build; the evidence is local, see below):

| Module | On the classic line |
|---|---|
| Model Hotloader's four natives | Already choose the classic slots for what they call, and know the layout. One optional physics diagnostic reads past two tables (it only prints) |
| RTX client module, VR, glass, Delirium, the material editor's bridge | Use nothing that differs |
| Engine guard | Its recognisers find their targets (the fallback call site through a second shape, built here). Three log paths were derived from the executable's place and would have been written two folders above the game: derived from the module's own place now. The loader's four render recipes that do not occur there get the classic line's variants from the guard, since released loaders accept only the exact recipes the package carries today and a manifest cannot hold more |
| Load accelerator | Its add-on index looked the file system up through an export that only the x86-64 branch has, and fell back to the game's slower search: it asks the file system's factory now |
| RTX fixes' client module | Needs a build of its own: it is compiled against the x86-64 branch's headers, registers console variables the engine calls back into, and finds engine functions by signatures of the other build. In the first session it also derived the game's root from the executable's place and made its ToPBR folder two folders above the game. A second binary built against corrected classic headers links from the same source; its private signatures, offsets and patches are being ported with the research's tables |
| RTX Water, the debug module | Not ported yet; they must stay off on the classic line until they are |

State at this commit: the loader's part is in. The engine guard's and the load accelerator's changes and the RTX
fixes' second build are in work on the same branch and land with their own decision record, tests and sessions on
the public and dev copies. Until then a default-branch game with the new loader starts RTX and then meets the
unported fixes module: nobody has such a loader, since none is released.

## Not tested

- The field install, on purpose: the user's game stays as it is (the user switched it to the dev branch themselves).
- A session on the dev copy: it was audited and its files compared, not started.
- The x86-64 PoC against its depot manifests: Steam's cache dropped that build's manifests when the user's game moved
  to the dev branch that day, so `verify_install.py` has nothing to compare it with. The loader's tests and the
  installer's checks are what says it writes no file of Steam's there.
- The released loaders 0.14.0 and 0.15.0: only 0.16.0 was run against the new package (the three parse the same
  manifest, and the package's manifest is unchanged).
- A real game update: the renamed and moved executables are fixtures; the audit tool is the check for the day one
  comes.
- Another Windows than this computer's (11, build 26300): `wsock32.dll`'s exports are generated from it; the build
  check accepts an older system with fewer exports, and the GitHub build is the second system.
- VR, multiplayer and the 32-bit game on the default branch.

## What is left for the release


The user decides when; these are the steps that were deliberately not done:

1. The loader's version (CMake still says 0.16.0) and a `v*` tag, which makes the release.
2. `companion/nativeloader/resource/loader-release.json`: the release record, after the GitHub release exists
   ([ADR 0115](../decisions/0115-released-loader-record-and-reminders.md)).
3. Texts that still say one file and the x86-64 branch: the front README (requirements, install, update, uninstall),
   `dist/README-native-loader.txt`, the release notes in `.github/workflows/build.yml`, the reminder
   (`nativeloader.lua`: "replace bin\win64\winmm.dll"), the leftover windows and the guide pages, with their
   translations.
4. A notice for a player on the default branch who has only the older `winmm.dll`: the game starts vanilla there and
   nothing says why. It can be shown by the package once the release record names a loader that starts on that
   branch; before that it would announce a loader that does not exist.
5. `CHANGELOG.md`: the entries for the loader release.
6. GitHub's package workflow for the release, started by a person
   ([ADR 0108](../decisions/0108-releases-built-on-github-by-hand-development-built-here.md)).

## Evidence

- Local, git-ignored, in the main checkout's `out\loader-main-branch-2026-12-02`: the depot manifests of the public and dev builds; `runs\main-01` (the first session on the public copy, with its crash dump), `runs\x-01` and `runs\x-02` (the three x86-64 sessions before and after the review's fixes: logs, module lists, screenshots); `runs\main-smoke` and `runs\main-smoke-2` (the smoke test, likewise); `port\` (the research: `culling`, `studiorender`, `modelload-patches`, `abi-fixes`, `abi-own`, each with a `report.md`, scripts that recompute it and their outputs); `verify-main-after-sessions.json`.
- The spike that chose a second build for the RTX fixes: `out\spike-classic\REPORT.md` in this branch's worktree.
- The GitHub build of the bundle (`build.yml`, started by hand on `main` once this commit is pushed): its run and the
  bundle's hashes follow in a commit of their own.
