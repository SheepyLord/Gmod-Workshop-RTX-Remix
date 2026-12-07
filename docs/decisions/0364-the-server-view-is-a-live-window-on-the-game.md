# 0364. The server view is a live window on the game

- Status: Accepted 2026-12-06, the user's choice "Fix the view first" after the review of `codex/rtx-server-si` found
  that the filtered server view broke common servers, and their instruction that the fixes not affect single-player.
- Supersedes how [ADR 0356](0356-filtered-server-lua-view-with-gamemode-exception.md),
  [ADR 0358](0358-reviewed-packed-lua-startup.md) and [ADR 0359](0359-keep-reviewed-hook-priorities-and-bound-model-textures.md)
  build the view (copies of the global table, the libraries, the metatables and the hook table; carriers to a server's
  hook library), and the private client commands of [ADR 0346](0346-verified-client-lua-keeps-its-own-global-table.md).
  What the view hides, the user's exceptions (the real `gmod.GetGamemode()` path, the visible RTX menu) and the
  reviewed packed start are unchanged.

## Context

On another player's server the RTX client module runs the server's client Lua in a view that hides the package. The
view was built from copies taken when the first server file arrived: the global table, `render`, `surface`, `cam`,
`mesh`, `timer`, `file`, `debug`, `string`, the metatables `FindMetaTable` answers, the hook table, the registry. An
independent review of the branch, and a ULib check against its code, found what the copies did to ordinary servers:

- **ULX and DLib servers ran hooks twice.** ULib and DLib import `hook.GetTable()` into their own lists. They got the
  view's copy while the game's own table kept running the same hooks, and the view forwarded every event to the
  library too: each hook registered before the library ran twice a frame (`RealFrameTime()` near zero, so HUD and
  Derma animations stalled; `CallOnRemove` callbacks twice; key toggles cancelled out).
- **Hooks added later never ran inside the view**, removed ones lingered (Sandbox's Utilities menu could go missing).
- **Server add-ons drew around the render guard.** The view's `render`, `surface`, `cam` and `mesh` were copies from
  before the guard installs, so the R25, R27 and R28 fixes and GitHub issues 5 and 18 did not apply to them.
- **Metatables and values were copies.** A server's `Player:IsAdmin` (ULib) or `Player:Nick` (DarkRP) override did not
  reach the game; `color_white` lost its metatable (`IsColor` false, `net.WriteColor(color_white)` asserted); an
  override of an existing global stayed in the view.
- **The package's own hooks could not be removed** on a remote server (its `hook.Remove` missed the private hooks: the
  physgun console flood's cause), **its commands were dead** in menu buttons and binds (`DButton:SetConsoleCommand`
  reached the engine, where they were not registered), and **its private global table held copies** of the game's
  globals from the bootstrap's start (`g_SpawnMenu` after a spawn menu reload).

## Decision

1. **The view is a proxy, not a copy.** A read of a global is the real one now, a write lands in the real table. Only
   a name of the package's words reads as not there, and a server's own global of such a name, or a server's own
   replacement of a function the view answers itself, stays in the view for the server's own Lua. `pairs`, `next`,
   `rawget` and `rawset` on `_G` see the real table without the package. A metatable the server sets on its `_G`
   answers its undefined globals, as on the real table, and stays in the view.
2. **One hook library, the real one.** The server's Lua adds to, removes from and runs the game's hook library; a
   ULib, DLib or Srlion library replaces or redefines it as it would without RTX (Lua 5.1's `module()` on the real
   tables), and the engine dispatches it, once. Only the tables the library answers (`GetTable`, `GetULibTable`,
   `GetPriority`) leave out the package's entries. A library that takes over imported those answers, so after each
   top-level server file that changed the library the view adds the package's entries to the new one.
3. **The game's libraries, live.** `render`, `file`, `util`, `engine`, `steamworks`, `concommand`, `cvars`, `debug`,
   `string`, `jit` and `package` are facades that read the real library at each access, write into it, and change only
   the answers that would show the package: its files, Workshop item, binary modules, convars, commands, loaded
   modules; the DirectX 9 shader answers. `surface`, `cam`, `mesh` and `timer` are the real ones. Server add-ons draw
   through the render guard.
4. **Metatables are the game's.** `FindMetaTable` answers the real metatable (a server's method overrides are
   everyone's); only a metatable the package registered under its own name is not found.
5. **The package's functions read like C functions.** A function is the package's when its source names
   `nativeloader` (the module's chunks, the companion's prelude) or the verified catalog compiled it (its environment
   carries `NATIVELOADER_VERIFIED_MULTIPLAYER`); not by its file's name. To the server's Lua it reads as C in
   `debug.getinfo` and `jit.util.funcinfo`, it cannot be dumped, its upvalues, locals and environment are not there,
   `upvaluejoin`, `setupvalue` and `setfenv` refuse it, and `debug.traceback` leaves its frames out. `RunStringEx` is
   the view's `RunString`; `CompileString`'s and `CompileFile`'s errors are raised by GMod's own functions in a tail
   call, so no frame of the view's is in their traceback; `getfenv(level)` counts levels as Lua does. Every other
   function's upvalues are the live values: a library may keep a table it finds there and use it from then on.
6. **The package's own Lua on a remote server:** its private hooks can be removed and its `GetTable` lists them;
   a private hook answers with six values and an object's hook goes with its object, as GMod's `hook.Call` does; its
   client commands are the engine's again (menu buttons, binds), and the view keeps their names out of what a server's
   Lua lists; its private global table reads the game's globals live, and `rawget(_G, name)` in its scripts reads its
   own globals, then the game's.

## Consequences

- Server add-ons behave as they do without RTX: ULX, DLib, DarkRP, a server's hook library or metatable overrides.
- The view costs one table lookup more per global read in server code; no copy is made at the first server file, at
  each refresh or each frame (the old view also synced its hook bridge every frame).
- What a server's Lua can see of the package is what ADR 0356 hid, with one more hiding (the frames in tracebacks)
  and no less, except that the package's commands are listed again to code that bypasses the view
  (`concommand.GetTable` from a function compiled outside it).
- `pairs(_G)` from a library function compiled outside the view (GMod's `table.Count(_G)`) sees an empty table.
- A server's Lua that reads GMod's own internal tables through `debug.getupvalue` (the hook table, the panel classes,
  the convar caches) sees the package's entries in them. The first version of this view gave copies without them, as
  ADR 0356 did; on the DLib server of the live check that broke the game's interface: DLib takes vgui's panel table
  from `vgui.GetControlTable`'s upvalue when it loads and creates every panel from it, and its copy had none of the
  panels registered after it loaded, the game's own derma controls among them (Sandbox's menu bar, the voice panel
  list). Nova Defender, the anti-cheat of the live checks, asks `vgui.GetControlTable`, `hook.GetTable` and
  `concommand.GetTable` and reads no upvalue.

## Verification

[`test_server_view.py`](../../tools/tests/test_server_view.py.md) (new: the view had no tests),
[`test_mp_bootstrap.py`](../../tools/tests/test_mp_bootstrap.py.md) (the `private_hooks` scenario), the Release gate, and
the live checks on the dedicated-server fixture with stock Nova Defender, ULib and DLib in the
[merge report](../handover/server-view-merge-report.md).
