# server_view_harness.lua

LuaJIT harness for the server view, `loader/client/server_view.lua`
([ADR 0364](../../docs/decisions/0364-the-server-view-is-a-live-window-on-the-game.md)). It defines stand-ins for the
GMod functions the view reads when it is built (`CompileString`, `CompileFile`, a stock-shaped hook library with its
`Hooks` upvalue, `file`, `util`, `engine`, `concommand`, `cvars`, `render`, `vgui` with its `PanelFactory` upvalue,
`string.EndsWith`, `FindMetaTable`/`RegisterMetaTable` on the registry, the convar functions, `Color` and `Player`
metatables, a few key enums and `input.TranslateAlias`), the 3D audio's module as `require` leaves it (`nlaudio`,
`_MODULES`), two package functions (one from a chunk whose
source names `nativeloader`, one compiled in an environment that carries `NATIVELOADER_VERIFIED_MULTIPLAYER`), and the
module's natives (`__NATIVELOADER_VIEW_OWNED`, `_WORKSHOP`, `_CONVAR`, `_SERVER_LUA`, `_INCLUDE`, and `_NOTE_KEYS`
and `_KEY_NAMED` with the key scan of `server_keys.cpp` in Lua). It loads the view
under the module's chunk name, `@nativeloader/server-view-bootstrap`, and runs server code as the module does
([ADR 0366](../../docs/decisions/0366-server-script-errors-go-through-gmods-own-protected-call.md)): the view's
`prepare`, a protected call (GMod's own in the game), then the view's `finish`.

```powershell
luajit tools\tests\server_view_harness.lua loader\client\server_view.lua <scenario>
```

Scenarios: `globals`, `hooks`, `metatables`, `introspection`, `compile`, `facades`, `debug`, `registry`, `panels`,
`keys`; what each checks is in
[`test_server_view.py.md`](test_server_view.py.md).

Since the review of 2026-12-07 (ADR 0370) it also stands in for `ErrorNoHalt` (what `RunString` reports is kept in
`REPORTED`), lists a folder called `native`, and its owned-path stand-in hides `native` at the game's root as
`owned_paths.cpp` does.

**Output:** `PASS <scenario>` on stdout and exit 0; `FAIL <scenario>: <why>` on stderr and exit 1.
**Side effects:** none. Run by [`test_server_view.py`](test_server_view.py.md).
