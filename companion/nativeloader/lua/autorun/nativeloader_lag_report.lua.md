# nativeloader_lag_report.lua

The client report includes the current map’s bounded render omissions from `NativeLoaderRenderGuard.omissions`. Each line names the add-on or virtual source, reason and originating file. Players can attach the existing `data/nativeloader/lag_report_client.txt` to a rendering report.

The console command **`nativeloader_lag_report [seconds]`** (R28,
[ADR 0143](../../../../docs/decisions/0143-read-backs-font-definitions-and-slow-render-hooks.md)): which add-ons'
Lua costs the most of every frame. A shared autorun file of the companion, so it exists in RTX starts (without RTX
the loader hides the package's add-ons); it is not sent to other players' clients (no `AddCSLuaFile`).

## Usage

```
nativeloader_lag_report        // 10 seconds
nativeloader_lag_report 30     // 2 to 120 seconds
```

Play as usual while it measures (stand where the game lags). In a local game the client's command also starts the
server's half, `nativeloader_lag_report_server`, which only the server's console or the hosting player may run; its
report follows in the same console.

## What it does

1. Puts a timer in the place of every function in `hook.GetTable()`, of every function of the gamemode
   (`GAMEMODE`, listed as the hook `"the gamemode"`) and of every receiver in `net.Receivers` of its realm
   (`SysTime()` before and after, inclusive time, the call count and the slowest call; arguments, return values and
   errors pass through), and counts frames (the client's `Think`) or ticks (the server's `Tick`). A hook's function
   is swapped in the hook table itself, not with `hook.Add`, whose checks and other add-ons' wrappers of it would
   run again: GMod's `hook.GetTable()` is the live table. With ULib's hook library (`hook.GetULibTable`) the timer
   goes into the hook's record, at its own priority, which is what ULib runs, and into the plain table ULib keeps
   beside it. The record may hold the render guard's wrapper of the add-on's function, since the guard works inside
   ULib's records ([ADR 0257](../../../../docs/decisions/0257-the-guard-inside-ulibs-hook-library.md)): what the record
   holds is what is timed (`swapIn`), so the guard keeps protecting the function meanwhile, the hook is named by the
   add-on's function from the plain table, and the record gets back what it held (`swapOut`, only while ULib still
   holds that record and it still holds the timer). With any other hook library the hooks are left alone and the
   report says how many. A hook of a panel or entity that is gone is skipped. On the client each timer is entered in
   the render guard's `NativeLoaderRenderGuard.timed`, so the guard keeps naming, and treating, the function it times.
2. After the given time puts back every hook, gamemode function and net receiver that is still the timer it
   installed (one its add-on replaced or removed meanwhile is left alone). This happens even when the report itself
   fails (it says so), and the next report can start.
3. Prints, each line starting `[nativeloader]`: the map, the time, the frames and the average and worst frame; what
   all hooks and all net receivers take of a frame; the fifteen most expensive hooks and five net receivers, each
   with milliseconds per frame (or tick), its worst call, its call count, the event and the hook's name, the file
   and line it is defined at, and the add-on that file belongs to: the folder under `addons/`; else the mounted
   Workshop item whose archive has the file, found with `file.Exists(path, title)` over `engine.GetAddons()` (also
   for a file under a folder the game has itself, such as an item's gamemode or post-process effect); else "Garry's
   Mod" for a file under the game's own folders (`lua/includes`, `lua/derma`, `lua/vgui`, `lua/menu`,
   `lua/postprocess`, `lua/matproxy`, the base, sandbox and terrortown gamemodes). On the client, what the render
   guard did this session (repeated screen read-backs answered from the last picture, repeated font definitions left
   out, the render callbacks it found slow).
4. Writes the same text to `garrysmod/data/nativeloader/lag_report_client.txt` or `lag_report_server.txt`.

Not counted: timers, entity and weapon `Think`, panels' `Paint`; a hook added while it measures. A time includes
what the function calls, so a hook that runs other hooks is counted with them. English only: the text is meant to be
pasted into an issue report.

**Inputs:** the seconds. **Outputs:** the console lines and the data file. **Side effects:** none that stay; a
second run while one is measuring is refused. No exit code (a console command).

Checked in a game (the R28 report) and by [lag_report_harness.lua](../../../tests/lag_report_harness.lua.md).

Only in this machine's RTX starts ([ADR 0206](../../../../docs/decisions/0206-rtx-a-removed-loader-left-removes-itself.md)): its first line of code returns when `NativeLoaderRTXStart()`, set by `!!!!nativeloader_engine_guard.lua`, says the loader did not activate RTX (a start through an off switch, a removed loader, files a loader left behind).

**Names behind the render guard (the code validation of 2026-12-01).** A line names the function a hook stands for,
followed through the render guard's `originals` (its own wrappers: every sky hook, the gamemode's sky methods) and
`timed` (timing wrappers, the load accelerator's among them), four steps at most; before, every sky hook was named as
the guard's (C1). The guard wraps a gamemode sky method again when it meets one it did not wrap, the report's timer:
at the end that method is put back as the report found it, where each report had left two more layers (C2).
