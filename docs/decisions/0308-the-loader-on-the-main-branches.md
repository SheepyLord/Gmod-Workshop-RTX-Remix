# 0308: The loader on Garry's Mod's main branches: two files, two routes

- Status: Accepted 2026-12-02. The user's request of that day: "A loader update is approved, please make the loader
  adapt to the main branch 64 bit version. You can run github actions to build the new loader but don't make the
  release yet, I am planning to ship a few more features in the new loader." Their answers the same day: test copies of
  the public and dev branches may be downloaded; the work lands on `main` with no release and nothing announced to
  players; the package's native modules are ported in the same round; and "our loader should be update resistance,
  meaning that it should still works after game update".
- Loader, tools, tests, the runtime (patch 0137) and the package's leftover checks. No release and no tag: the loader's
  version stays 0.16.0 and the release record ([ADR 0115](0115-released-loader-record-and-reminders.md))
  is unchanged until the user releases.
- Plan: [main-branch-plan.md](../handover/main-branch-plan.md). Report:
  [main-branch-report.md](../handover/main-branch-report.md). Supersedes the parts of
  [ADR 0001](0001-bootstrap-winmm-proxy.md) that say the bootstrap is one file started from the executable's entry
  point; the proxy technique itself is unchanged.

## Context

On 2026-12-02 Garry's Mod's x86-64 branch began to say it is obsolete and will be removed: players are sent to the
default branch, whose 64-bit game is another layout.

| | x86-64 branch | default, prerelease and dev branches |
|---|---|---|
| The game's executable | `<root>\bin\win64\gmod.exe` | `<root>\gmod_win64.exe` (a 32-bit `<root>\gmod.exe` beside it) |
| Engine DLLs | `<root>\bin\win64` | `<root>\bin\win64` |
| `client.dll`, `server.dll`, `menusystem.dll`, `lua_shared.dll` | `<root>\bin\win64` | `<root>\garrysmod\bin\win64` |
| What loads `bin\win64\winmm.dll` | the executable beside it, at process start | nothing: the executable is in the root and takes System32's |

`gmod_win64.exe` puts `<root>\bin\win64` on `PATH`, returns early in a Chromium helper (`--type=`), loads
`<root>\bin\win64\launcher.dll` with `LOAD_WITH_ALTERED_SEARCH_PATH` and calls its export `LauncherMain`.
`launcher.dll` imports `WSOCK32.dll` by name (`WSAStartup`, `WSACleanup`), `WSOCK32` is not a KnownDLL and nothing
loads it earlier, so a `bin\win64\wsock32.dll` loads with the launcher: before the engine, `shaderapidx9.dll` and
`d3d9.dll`. The dev branch (build 27072695) and the public and prerelease branch (build 25375506) are the same there.

A `winmm.dll` beside `gmod_win64.exe` is not a way: the 32-bit `gmod.exe` in the same folder imports `WINMM.dll` too,
and Windows does not load a 64-bit DLL into a 32-bit process.

## Decision

1. **Two files from one source set.** `bin\win64\winmm.dll` and `bin\win64\wsock32.dll` are two builds of the same
   proxy (`loader/proxy`), each with the exports of its System32 namesake (`wsock32.dll`: 75 names with their
   ordinals, resolved at load as `winmm.dll`'s are). Two builds, not one file under two names, so that an import by
   ordinal finds the right function. The bundle carries both and the installer puts both in.
2. **Two routes to the same start-up.**
   - *The entry route* (`winmm.dll`): the process's executable is beside the file and is named `gmod.exe` or
     `gmod_win64.exe`. The entry point is patched as before; the hook restores it, runs the start-up and jumps on.
   - *The launcher route* (`wsock32.dll`): the process's executable is in the game's root or beside the file, whatever
     its name. The file hooks the export `LauncherMain` of the `launcher.dll` in its own folder; the hook restores the
     bytes, runs the same start-up and calls `LauncherMain`. If the launcher is not loaded yet, a loader notification
     (`LdrRegisterDllNotification`) waits for it.
3. **The game's root comes from where the proxy file is** (`<root>\bin\win64\<file>`), never from the executable's
   name or place. The exit observer knows the game by the same two folders. `loader/core`'s `nl::game` holds the two
   layouts' names for code that runs outside a game or in the package's modules (the leftover checks); the
   deployer's running-game check counts both names and, inside a game, any process of the game's own executable.
4. **One start per process.** A file marks the process before it puts its hook in (a variable of the process's own
   environment, `NATIVE_LOADER_CLAIM`, holding the process id: nothing outside the process can set it, and a child
   that inherits it has another id), and takes the mark off again if the hook cannot go in; each file asks before
   it takes a route, so the other stays a plain proxy. A loader from before this decision makes no mark, so
   `wsock32.dll` also recognises such a `winmm.dll` beside it (the loader's product name in its version resource,
   without the word a marking build adds there) when the process is `bin\win64\gmod.exe`, and stays a plain proxy
   there. A file that takes or waits for a route pins itself: Windows may call into it long after whatever imported
   it is gone.
5. **The launcher's arguments.** `LauncherMain` receives the command line the executable read before the start-up
   changed it. The hook passes the arguments of the process's current command line instead. Garry's Mod's launcher
   reads the command line through `GetCommandLineA()` and ignores that parameter; passing the current one keeps both
   readings equal should that change.
6. **Nothing else about activation changes.** The three off switches, the Chromium helper veto (`--type=`), the
   allowlist and the path rules (rule 4) are the same on both routes, and each is tested on both.
7. **The runtime knows the game by a name pattern** (runtime patch 0137): `gmod.exe`, `gmod_<anything>.exe` and
   `gmod<digits>.exe`, where it compared with `gmod.exe` (the wait for Chromium, the managed texture defaults).
8. **The package's leftover checks accept either file** as "the loader is installed" (the native check and the two Lua
   files). What players read is unchanged, and nothing in the package names the second file, until a release exists.

## Why it should survive a game update

The user's requirement. Each choice above removes a thing a game update could change:

- The executable may be renamed or moved between the root and `bin\win64`: the launcher route does not look at its
  name, and the root comes from the proxy's own path. Tested with a renamed executable in the root and in `bin\win64`.
- `LauncherMain` is found by its name in `launcher.dll`'s export table, never by an address or a byte pattern. The
  table is read by hand: under the loader lock, where this runs, `GetProcAddress` could run other modules'
  initialisers first. Before patching, the proxy checks in the function table that the bytes it will overwrite
  belong to one function, and it follows a leading jump (an incremental link's thunk, a jump through a pointer) to
  the real code as long as that stays inside `launcher.dll`.
- The launcher may be loaded before or after `wsock32.dll`: both orders are handled and tested.
- A build in which both files could start (the x86-64 layout today, or a future layout whose executable imports
  `WINMM.dll` again) starts once: the mark decides, and a file whose hook cannot go in leaves the start to the other.
- Whatever cannot be checked leaves the game as Steam ships it, and the reason is appended to
  `native-loader\logs\loader.log` (`refusal=...`, written by a thread once the loader lock is free), so a report of
  "RTX no longer starts" after an update carries its cause: no export `LauncherMain`, a function too short for the
  patch, a `wsock32.dll` that only came into the process when the game was already running, an engine that loaded
  without the launcher. No route guesses.

What a game update can still break: a `launcher.dll` that no longer imports `WSOCK32.dll`, with an executable that
does not import `WINMM.dll`, leaves no file of ours loaded before the engine starts (the menu's DLLs would still bring
`wsock32.dll` in, too late, and it says so in the log); a start that no longer goes through `LauncherMain` at all needs
a new route. `tools/qa/loader_route_audit.py` checks an install for both without starting it. The package's patterns for engine code are
another matter and another decision record (the natives' port).

## Alternatives not taken

- **`wsock32.dll` active only for `<root>\gmod_win64.exe`** (the plan's first form). Simpler, and it breaks with the
  first rename of that executable. The rule by place and by the launcher's export replaces it.
- **One route for both layouts** (the launcher route on x86-64 too). The entry route has started every RTX session
  since M1 and starts earlier; keeping it means the x86-64 branch's behaviour is unchanged for as long as that branch
  lives.
- **Another proxied DLL.** The executable's own imports resolve from its folder, the game's root, where a 64-bit file
  breaks the 32-bit game; of the launcher's imports only `WSOCK32.dll` is neither a KnownDLL nor loaded earlier.
- **Patching `gmod_win64.exe` or `launcher.dll` on disk.** Rule 2: Steam's files stay byte-identical.

## Consequences

- An install is two files. A player with only the older `winmm.dll` on the default branch gets a vanilla game, as
  today; telling them is a step of the release, keyed on the release record so that nothing announces a loader that
  does not exist.
- On the x86-64 branch the new `winmm.dll` behaves as 0.16.0's does; `wsock32.dll` loads later with the launcher and
  finds the process claimed. With 0.16.0's `winmm.dll` and the new `wsock32.dll` side by side, 0.16.0 starts and the new
  file stays a proxy.
- `wsock32.dll` is also loaded by every other program in `bin\win64` or the root that imports it. There it forwards,
  waits for a `launcher.dll` that never comes (a loader notification, and the file stays mapped), and starts nothing:
  it starts the loader in no process that does not call `LauncherMain` of the `launcher.dll` beside it.
- The loader's log says which file and which route started the session (`proxy=`, `phase=`).
- The 32-bit game is untouched: it loads from `<root>\bin`, where the loader has no file.
