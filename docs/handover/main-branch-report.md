# The loader on Garry's Mod's main branches: report

2026-12-02, Claude (a side session), with Codex workers for research, coding, tests, review and documentation.
Decisions: [ADR 0308](../decisions/0308-the-loader-on-the-main-branches.md) (the loader) and
[ADR 0309](../decisions/0309-the-packages-native-modules-on-both-engine-lines.md) (the package's native modules).
Plan: [main-branch-plan.md](main-branch-plan.md). On `main` in two commits, `5a8c272b` (the loader) and `a0a9cff3` (the
package), unreleased. The Workshop item holds the package as `0.0.0-dev.20261203001206+88cdb30c`, the content the
sessions below ran (digest `934b5f2e99fba407fc510f2a035f4cc96d61ef5c635176d94536bfe8d78d141f`, 2,364 files); its
change note is one line with the commit's subject.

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

## The test copies and what was downloaded

The user's game and its Steam branch were not touched: every start was in a separate copy.

| What | Where from | Size | Where it is |
|---|---|---|---|
| The public build's two depots (25375506: depot 4001 manifest 2904029089870460835, depot 4002 manifest 8456439456790142762) | Steam's console, `download_depot 4000 <depot> <manifest>`, by this session with the user's leave | 2,902 files, 7.33 GB | Steam's download folder, and copied from there to `<SteamLibrary>\steamapps\common\GarrysMod_Main` |
| The dev build's depot 4001 (27072695: manifest 2778894733808170608) | the same command, typed by the user; Steam refused this session the dev manifests while the user's game was on another branch | 2,713 files, 6.84 GB | Steam's download folder, in the place of the public build's depot 4001 |
| The dev build as a game (depot 4002 manifest 9000239144122972045, which the console did not deliver: "No connection") | no download of this work: the user had Steam switch their own game to the dev branch for a while, and the copy was made from that install's files, read only, against the two dev manifests | 2,870 files, 7.34 GB | the copy `<overflow>\nl\gmod\GarrysMod_Dev` |
| The released loader 0.16.0's bundle | this project's GitHub release | 766,603 bytes | unzipped under the side session's `out`, for the runs with the released loader |

Steam's download folder is `<Steam>\steamapps\content\app_4000`. It still holds 2,909 files, 7.34 GB: `depot_4001`
as the dev build has it and `depot_4002` as the public build has it, so it is no game of either build. Nothing was
removed from it. Both copies verify against their manifests and are vanilla again after the sessions.

**`steam_appid.txt`.** A copy that Steam does not start needs that file (`4000`) in its root before its first start:
the game writes it at every start, but initialises Steam first. The dev copy was made without one, and its first
starts ended at the engine's window "Failed to initialize Steamworks API. No appID found" on the user's screen. The
cause was in the copy tool, which wrote the file only when it had found the manifests itself. Now:

- `tools\steam\make_vanilla_copy.py` writes the file into every copy, also with `--manifest`, with the six bytes the
  game writes (`4000`, a newline, a NUL); `--appid` names the id where nothing else says it, and a copy that gets
  no file says so.
- `tools\poc_session.py` (`run`) and `tools\smoke_test.ps1` write the file before every launch when it is missing,
  and never remove it. A reference run and an install Steam manages get nothing added: there a missing file fails
  the step before any launch.
- Both end a game that stops at one of the engine's fatal message boxes (`Error!`, `Engine Error`) instead of
  leaving the window on the screen.

## How it was tested

- **The gate** (`tools\test.ps1 -Config Release`) passes: 40 CTest tests and 2,468 Python tests at the loader's
  commit, 2,488 with the package's port. `nl_proxy_tests` grew from 52 to 73 cases (the two hooks, the off switches on both routes, a renamed and a moved executable, a launcher that loads after `wsock32.dll`, one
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
- **The x86-64 PoC with the package built from the loader's commit**, three sessions to gm_construct, run again
  after the review's fixes, each path traced, with all seven render recipes applied, no Lua error and a normal quit: the new bundle (the log says `proxy=winmm.dll`,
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

Decision: [ADR 0309](../decisions/0309-the-packages-native-modules-on-both-engine-lines.md). The default and dev
branches run another engine build than the x86-64 branch ("the classic line" below): the base of its engine
interfaces has five functions where the x86-64 branch has nine, so the material system, the file system, the model
cache, the studio renderer and the console-variable interface are laid out differently, console variables store their
numbers differently, and the same engine functions are compiled to other machine code. A module built for the x86-64
branch's engine that talks to those interfaces misreads the classic one. The facts are in
[RESEARCH.md](../RESEARCH.md), section "Two engine lines".

What each module needed, and has now:

| Module | On the classic line |
|---|---|
| Model Hotloader's four natives | Already chose the classic positions for what they call. One optional physics diagnostic reads past two tables (it only prints): a follow-up |
| RTX client module, VR, glass, Delirium, the material editor's bridge | Use nothing that differs: unchanged |
| Engine guard | Its recognisers find their targets, the fallback call site through a second shape. Its logs go to the game's folder, found from the module's own place (they would have gone two folders above it). Where the engine registers the classic console-variable interface, and only there, it applies that line's forms of the four render recipes the loader cannot apply there: released loaders accept only the exact recipes the package carries today, and a manifest cannot hold more. Each write happens with every other thread stopped and none inside the bytes |
| Load accelerator | Finds the file system through its factory where `lua_shared.dll` exports none |
| RTX fixes' client module | Built twice from one source: `gmcl_RTXFixesBinary_win64.dll` as before for the x86-64 branch, `gmcl_RTXFixesBinaryMain_win64.dll` against corrected classic headers. What it knows about the engine privately (23 sites on the x86-64 build, 28 on the public and dev builds) is kept per line. Each binary checks at open that it is in its own engine and otherwise raises "engine line mismatch"; the add-on's Lua asks for the module of the layout it finds and, at that error, for the other. The game's folder comes from the module's place |
| RTX Water, the debug module | Their native modules are not ported and are not asked for on the classic line: Water draws its Lua meshes there |

Coded by Codex workers from research on the three builds (each claim with an instruction or a table from every
build), reviewed and tested by Claude. What the sessions found that no offline check had:

- **Both fixes binaries refused the right engine.** Their check counted the material system's table entries only while
  they pointed into `materialsystem.dll`, and the engine guard replaces one of them before the fixes open. An entry
  now counts when it points to executable memory anywhere in the process. The x86-64 branch would have lost the
  fixes the same way.
- **GMod's `BRANCH` says "x86-64" in the default branch's 64-bit game too**, so the Lua's first guess went to the wrong
  binary at every start. It goes by the layout now (`garrysmod/bin/win64/lua_shared.dll`).
- **RTX Water's start failed at a second start** on the public copy: reading back the materials an earlier start had
  changed, it met a material whose flags the game gave as nil, which the x86-64 branch's game never did. Its Lua
  reads that as no flags now.
- **The engine guard's recipes could have met the wrong engine.** Nothing in them asked which line they were on; a
  short pattern of one line's code can occur once in the other's by chance. They occur nowhere in the x86-64 PoC's
  files today, and the guard now asks the engine first.
- **On the dev copy every RTX start logs one Lua error** from the game's own skin script, the same file as in the
  public build: the skin material's texture is nil when the first hint is painted. Not on the public copy, not in the
  dev copy's start without the loader. With the nil flags above it is the second sign that on the classic line a
  material read at a map's start can come back incomplete under RTX. Open: the dev build is the next public one.

### The sessions with the package built from this commit

Each run starts the game to gm_construct with the package's add-ons, then a probe prints what loaded, spawns three
props and a citizen, flips every `rtx_patch_*` culling switch and puts it back, and asks for the other line's fixes
binary. Run B is a second start that changes the map to gm_flatgrass first and sends `disconnect` before `quit`.
Multicore rendering was on in all of them (`gmod_mcore_test 1`, `mat_queue_mode 2`: the copies start with the user's
cloud configuration).

| Where | Loader files | Runs | Result |
|---|---|---|---|
| Public copy (25375506) | the new two | A, B | `phase=launcher_main`, `proxy=wsock32.dll`; 2,099 changes deployed in 25.9 s; the loader applied 3 of its 7 recipes and the engine guard the other 4 in their classic form; the classic fixes binary opened ("Remix API: ready"), resolved every culling patch (two box functions, five brush branches) and hooked the file system at 69 and 81; ToPBR's folder inside the game, nothing above it; RTX Water on its Lua meshes, and its second start read back what the first had saved; the x86-64 binary, asked for, refused with "engine line mismatch (VEngineCvar007, VMaterialSystem080)" and changed nothing; path traced; no Lua error; normal quits |
| x86-64 PoC | the new two | A, B | `phase=exe_entry_point`, `proxy=winmm.dll`; the loader applied 7 of 7, the guard reported its four `absent`; the x86-64 fixes binary opened; RTX Water on its native core; the classic binary, asked for, refused with "(VEngineCvar004, VMaterialSystem080)"; path traced; no Lua error; normal quits |
| x86-64 PoC | the released 0.16.0 `winmm.dll` alone | A | the same as with the new files |
| Dev copy (27072695) | the new two | A, B | as on the public copy (2,099 changes in 18.4 s, 3 of 7 and 4 of 4, the classic binary, Water on its Lua meshes, the x86-64 binary refused, path traced, normal quits), with one Lua error in each start from the game's own skin script (`lua/derma/derma_gwen.lua:14`, the skin's texture nil when the first hint is painted). The copy first would not start at all, with or without the loader: it had been made without a `steam_appid.txt`, and a copy outside Steam needs one before its first start |

The signature audit (`tools\qa\hook_signature_audit.py`, the final fixes source): 23 live sites on the x86-64 PoC's
build, 28 on the public and 28 on the dev build, ten detours at function entries and eight complete patch groups on
each, no problem.

## Not tested

- The field install, on purpose: the user's game stays as it is. (Steam's log says they switched it to the dev
  branch at 13:20 that day and back to the x86-64 branch at 14:42.)
- The x86-64 branch's newest build in a running game. The PoC is that branch's build of 2026-11-12; the build of
  2026-12-02 (27098851, the user's game) has rebuilt engine DLLs. It was read, not run: the fixes' x86-64
  signatures resolve in it (23 sites, ten detours at entries, eight complete groups, no problem), its material
  system's table has the 151 entries the fixes' new check asks for and it registers `VEngineCvar007`, the loader's
  seven recipes occur once each and the guard's classic forms not at all, `lua_shared.dll` exports the same names,
  and the entry route is available.
- The released loaders 0.14.0 and 0.15.0: only 0.16.0 was run against the new package (the three parse the same
  manifest, and the package's manifest is unchanged but for one more payload file).
- A real game update: the renamed and moved executables are fixtures; `tools\qa\loader_route_audit.py` and
  `tools\qa\hook_signature_audit.py` are the checks for the day one comes.
- The x86-64 PoC against its depot manifests: Steam's cache keeps only the manifests of the build the user's game is
  on, and that is no longer the PoC's, so `verify_install.py` has nothing to compare the PoC with. The loader's
  tests and the installer's checks are what says it writes no file of Steam's there.
- Another Windows than this computer's (11, build 26300) in a game: `wsock32.dll`'s exports are generated from it; the
  build check accepts an older system with fewer exports, and the GitHub build (Windows Server 2022) passes its
  tests.
- On the classic line: VR, multiplayer, the 32-bit game, ToPBR writing maps, imported characters (the Model
  Hotloader's natives were read, not run there), water seen up close, a long play session. The sessions are short
  and scripted: a start, props and a citizen, the culling switches, a change of map, a disconnect.
- GitHub's package workflow with the fixes' second build: only a person starts it. The script it runs built both
  binaries here.
- With an x86-64 binary asked first on the classic line, or the other way round, in a real game the retry itself:
  the tests cover it with the shipped Lua in LuaJIT, the sessions cover the refusal.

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
5. `CHANGELOG.md`: the entries for the loader release and for the package's second engine line.
6. GitHub's package workflow for the release, started by a person
   ([ADR 0108](../decisions/0108-releases-built-on-github-by-hand-development-built-here.md)). It builds the fixes'
   two binaries with the script that built them here (`tools/ci/build_modules.ps1`, both sets of pins); that workflow
   itself has not run since this work.
7. On the release day, both audits against the builds of that day, each branch's:
   `tools\qa\loader_route_audit.py` and `tools\qa\hook_signature_audit.py --line X` and `--line classic`. The dev
   build is the next public one.
8. The user's decisions on the [five designs](loader-next-designs.md) for more loader features. (Decided and built
   on 2026-12-02, unreleased: [loader-next-report.md](loader-next-report.md).)

## Follow-ups this work found and left

- RTX Water's native core and the debug module for the classic line. (Ported on 2026-12-02:
  [ADR 0319](../decisions/0319-rtx-water-and-the-debug-module-on-both-engine-lines.md),
  [loader-next-report.md](loader-next-report.md).)
- The Model Hotloader's optional physics diagnostic reads past two engine tables on the classic line (it only
  prints, and only when asked).
- The skills' tools (`rpai`'s game bridge and hash helper, the content-pack scripts) look for `bin\win64\gmod.exe`.
- `tools\poc_session.py` reports a run whose game exited before the map as `early_exit` with exit code 0. The dev
  copy's first runs looked passed that way. (A game that stops at an engine error window now fails the run; other
  early exits still do not.)
- The PoC is the x86-64 branch's build of 2026-11-12; the branch's builds of 2026-12-02 rebuilt the engine DLLs.
  It wants refreshing, and with it `docs/ENVIRONMENT.md`'s build and manifests.
- "[HWSkin] Invalid VTX mesh header" lines in every RTX session, on both lines, also with the released loader and
  the published package: the fixes read a model's strip table with a stride the game does not use for newer models.
- The Lua error at each RTX start on the dev build (the sessions' table above), and what makes a material read at a
  map's start incomplete on the classic line.
- The fixes' older discrepancies that the port's research listed and kept as they were (an entity transform read at
  another offset than the game's, a mesh type four bytes larger than the game's, calls into the studio renderer's
  configuration at positions that are other functions on the x86-64 branch): they predate this work on the x86-64
  branch and behave there as before.

## Evidence

- Local, git-ignored, in the main checkout's `out\loader-main-branch-2026-12-02`: the depot manifests of the public and dev builds; `runs\main-01` (the first session on the public copy, with its crash dump), `runs\x-01` and `runs\x-02` (the three x86-64 sessions before and after the review's fixes: logs, module lists, screenshots); `runs\main-smoke` and `runs\main-smoke-2` (the smoke test, likewise); `runs\main-02` and `runs\port-main` (the port's first sessions on the public copy: the refused engine, the water error), `runs\port-main-2`, `runs\port-x` and `runs\port-dev-2` (the sessions in the table above), `runs\port-dev`, `runs\dev-smoke` and `runs\dev-appid` (the dev copy that would not start, and why); `audit-fixes-final-*.txt` (the signature audits); `port\` (the research: `culling`, `studiorender`, `modelload-patches`, `abi-fixes`, `abi-own`, each with a `report.md`, scripts that recompute it and their outputs); `verify-main-after-sessions.json`.
- The spike that chose a second build for the RTX fixes and the workers' notes: `out\spike-classic\REPORT.md` and `out\port-fixes\` in the side session's worktree (git-ignored).
- The GitHub builds of the bundle (`build.yml`, started by hand on `main`, no tag; each artifact expires two days after its run):
  - [run 47001311488](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/actions/runs/47001311488) on `a0a9cff3`, the head with both parts: passed, 40 CTest tests and 2,488 Python tests (62 skipped on the runner). Its bundle `gmod-native-loader-0.16.0+a0a9cff3.zip`: SHA-256 `e4a2491a25c0e98bd27081d81dcaf8df259e94aa606b56b160ace6bcce3f4ab4`; `winmm.dll` 2,037,760 bytes, `b070c54b615341fedeb0cebe00864e745dec71244bbfa5e9408aa59073f45d06`; `wsock32.dll` 2,034,688 bytes, `c897ac5bb486c15450047a5eeea166a2ea036eb3cd5e0ee15721733cb6605800`.
  - [run 46996583875](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/actions/runs/46996583875) on `51baeb25`, the loader's part: passed, 40 CTest tests and 2,468 Python tests (57 skipped). Its bundle `gmod-native-loader-0.16.0+51baeb25.zip`: SHA-256 `43fbdfbf16157d0939084ff8ab7f202169598228c25e52db64bc9431037f59da`; `winmm.dll` 2,037,760 bytes, `357d2747014e7494330266553e51d44455afa5c03a36dfff376508a8d9dab6b3`; `wsock32.dll` 2,034,688 bytes, `f88adca6b9503b7752d489f412cff1aec1716f5e6384dd304d85e61098b82a93`. The two bundles' DLLs differ in bytes though their source is the same: the build is not reproducible to the byte.
  - Two earlier runs that day failed in three tests added since the workflow last ran on 2026-11-07, none of this work: a rounding tie in a VR fixture, `numpy` missing on the runner, and the runner's DbgHelp faulting on a file that is no PDB; each is fixed.
