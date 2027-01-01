# Server Lua view

On another player's server, in an RTX start on one of the two checked builds, the RTX client module runs the server's
own client Lua (its datatable files and inbound `LuaCmd`) in this environment ([ADR 0356](../../docs/decisions/0356-filtered-server-lua-view-with-gamemode-exception.md),
reworked by [ADR 0364](../../docs/decisions/0364-the-server-view-is-a-live-window-on-the-game.md)). The module runs
this file under the chunk name `@nativeloader/server-view-bootstrap`; it returns the runner, the refresh and the
environment.

**A live window, not a copy.** The environment is a proxy on GMod's real `_G`: a read is the real value now, a write
lands in the real table. A name of the package's words (`rtx`, `remix`, `nativeloader`, `mmdhl`, `advmat`,
`nlglass`, the carrier ids, the modules `nlengineguard`, `nlfsaccel` and `nlaudio`) reads as not there; a server's
own global of such a name, or a server's own replacement of
a function the view answers, stays in the view for the server's Lua. `pairs`, `next`, `rawget` and `rawset` on `_G` see
the real table without the package; a metatable the server sets on its `_G` answers its undefined globals and stays in
the view. Lua's own functions are locals taken when the view is built, before any server script runs in it.

**One hook library.** The server's Lua uses the game's hook library; a ULib, DLib or Srlion library replaces or
redefines it as it would without RTX (`module()` follows Lua 5.1 on the real tables), and the engine dispatches it
once. `hook.GetTable`, `GetULibTable` and `GetPriority` answer without the package's entries; after a top-level server
file that changed the library, the package's entries are added to the new one (it imported the filtered answer).

**Facades.** `file`, `util`, `engine`, `steamworks`, `concommand`, `cvars`, `debug`, `string`, `jit` and `package`
read the real library at each access and write into it; they change only what would show the package: its files
(`file.*`, with `file.Read`'s legacy boolean realm as the game path), Workshop item (`engine.GetAddons`,
`steamworks.*`), binary modules (`util.IsBinaryModuleInstalled`, `require`), convars (`GetConVar`, `ConVarExists`,
`cvars.*`), commands (`concommand.GetTable`) and loaded modules (`package.loaded`, the registry's `_LOADED`).
`render`, `surface`, `cam`, `mesh` and `timer` are the real ones, so server add-ons draw through the render guard, and
`render`'s shader checks answer what RTX can draw
([ADR 0367](../../docs/decisions/0367-server-lua-sees-the-shader-support-rtx-has.md)). `FindMetaTable` answers the real metatable.

**Keys the server uses** ([ADR 0368](../../docs/decisions/0368-keys-a-servers-lua-uses-go-to-the-server.md)). Each
source the view compiles goes to the module's `__NATIVELOADER_VIEW_NOTE_KEYS`, which notes the `KEY_`/`MOUSE_` enum
names in it (packed code the module notes itself). The view adds one hidden `PlayerBindPress` hook,
`NativeLoaderServerKeys`: on a key one of whose enum names the server's Lua named (`__NATIVELOADER_VIEW_KEY_NAMED`),
it answers true, and GMod does not run the player's bind, unless each command of the bind (semicolons outside quotes)
is one of GMod's controls (movement, attack, use, voice, chat, the scoreboard, slots, the F1 to F4, spawn and context
menus, undo, noclip, the Sandbox spawn and tool commands; a `-` command as its `+`), a convar, a Lua command that is
not the package's, or an alias of those (`input.TranslateAlias`, four levels deep). Binds on other keys, and a press
without a key code, are left alone.

**Introspection.** A function is the package's when its source names `nativeloader` or the verified catalog compiled
it (its environment carries `NATIVELOADER_VERIFIED_MULTIPLAYER`). To the server's Lua it reads as a C function
(`debug.getinfo`, `jit.util`), cannot be dumped, has no upvalues, locals or environment to read, and refuses
`upvaluejoin`, `setupvalue` and `setfenv`; `debug.traceback` leaves the package's frames out. The debug functions keep
Lua's argument counts: `debug.traceback()` is the traceback and `debug.traceback(nil)` nil, and the coroutine forms of
`traceback`, `getlocal` and `setlocal` keep their arguments (the first rework passed an explicit nil, so
`debug.traceback()` answered nil; a gamemode's `hook.Add` that read it failed on every call, and the user was kicked
from their server for too many Lua errors). `getinfo` returns `func` only when asked. `debug.getregistry` answers as
GMod's own does (its `includes/util.lua`): one table that finds a metatable by name through the view's
`FindMetaTable` and registers one written into it, `_LOADED` the view's `package.loaded` (a copy of GMod's table,
which is empty, had no `Player`: CW 2.0's weapon bases failed on the user's server). Every other function's
upvalues are the live values, as without the view: DLib keeps the panel table it finds in `vgui.GetControlTable`'s
upvalue and creates every panel from it, and the copy the view first gave left it without every panel registered after
it loaded (the game's own derma controls among them, in the live check of 2026-12-06).

**Compiling.** Server chunks run in the view. `CompileString` and `CompileFile` raise their errors through GMod's own
functions in a tail call, so no frame of the view's is in the traceback; `RunString` and `RunStringEx` run in the view
(with `handleError` false the error is returned); `include` is the module's native (owned paths the server did not send
are not found).

**Runner.** `prepare(source, identifier)` compiles one top-level server chunk into the view and returns it with the
hook library's state, or nothing for a syntax error; the module runs the chunk with GMod's own protected call, so a
script's error is printed, counted and sent to the server as a vanilla client's, and leaves a syntax error to GMod's
own `RunStringEx` ([ADR 0366](../../docs/decisions/0366-server-script-errors-go-through-gmods-own-protected-call.md));
`finish(state)` then gives a hook library the file installed the package's hooks.
`refresh(privateTools)` rebuilds the server's tool menu once the package's RTX Remix tab is there
([ADR 0357](../../docs/decisions/0357-remote-spawn-menu-survives-late-addon-resets.md)).

**What is not claimed.** `gmod.GetGamemode()` and the real `GAMEMODE` stay as they are (the user's choice: three
render-guard skybox callbacks are discoverable there), the RTX Remix tab is visible UI, and code that bypasses the view
(a function compiled outside it) sees the real tables. A library function compiled outside the view that iterates
`_G` with its own `pairs` sees an empty table. GMod's internal tables reached through `debug.getupvalue` are the live
ones, the package's entries in them included: its hook carriers, its panel classes, its convars' caches, and the
Model Hotloader's methods on `SpawnIcon` and `DModelPanel` (which read as C functions). Tests: [`test_server_view.py`](../../tools/tests/test_server_view.py.md).

The notes below record how the PoC got here; ADR 0364 replaced the copies they describe.

## Earlier PoC notes

The current PoC also checks journal-owned virtual `LUA` paths before `CompileFile`
or `include` can read them. Unrelated compiled chunks are bound to the server view.
An owned-file `include` returns nil, matching the controlled missing-file answer.
Virtual-path collisions still require game comparison before this can be a release
boundary.
The collision PoC now asks the native checked load observer for the path's sequence
before and after a private `CompileFile`. It treats the path as server-provided only
when that call freshly loaded server datatable bytes. `include`, `CompileFile`,
`file.Exists` and `file.Find` may then see the server file. `file.Read/Open/Size/Time`
remain hidden because GMod may route them to the local package file on the same path.
The stock `util.IsBinaryModuleInstalled` Lua function is cloned into the server view
with its original source and bytecode, but its global `file.Exists` resolves to the
filtered file table. `NL_BINARY_CLONE` reports whether the clone succeeded. Other
`util` helpers still need an API-by-API origin audit.
The server view now filters exact journal-owned Workshop IDs from `engine.GetAddons`
and answers `steamworks.IsSubscribed` false for those IDs. Other add-ons and public
Workshop search results pass through. `ShouldMountAddon` and asynchronous `FileInfo`
client-state fields are now mediated: owned IDs use the observed missing-item mount
answer and `FileInfo` callbacks retain public fields while reporting `installed` and
`disabled` false. A local package PoC does not populate the real subscribed RTX entry
for a live comparison, and other Steam callback paths remain in the audit.

The PoC bootstrap prints `NL_VIEW_INIT_SOURCES` once when its first proven server file
arrives. This names selected API function sources before the verified package bootstrap
and is diagnostic only; it does not alter those functions.

`NL_SERVER_STOCK_API_PROBE=1` makes the filtered environment retain shallow copies of
`render`, `surface`, `cam` and `mesh` as they existed at that first file. It tests whether
the later guard functions can be omitted from server-visible API tables. These snapshots
are not synchronized with later API replacements and are not suitable for release.

`NL_PUBLIC_CARRIER_PROBE=1` tests one real engine carrier hook per verified private event,
while the server view uses clones of stock hook functions with a separate live table.
The stock Add/Remove clones write through a proxy into both tables. Direct raw writes and
later third-party hook library replacements are not mediated, so this is a PoC only.

The PoC ConVar view asks the native client module whether a name was created by verified
package Lua. It clones GMod's stock `GetConVar` with a separate cache and its stock
number/string helpers with the server environment. `GetConVar_Internal` and
`ConVarExists` return absent for exact owned names and pass unrelated names through.
`NL_CONVAR_VIEW` logs whether the stock clones were available.
The stock `cvars` functions use a proxy for their callback table: unrelated names use
the real table, while owned names have a separate server-view table. The server view's
`AddChangeCallback`, `RemoveChangeCallback`, `OnConVarChanged`, `String`, `Number` and
`Bool` are stock bytecode clones bound to that view.

The server view's `require` checks the journal-owned `gmcl_` and `gmsv_` module paths
before calling the game's original loader. It reports an absent module for exact owned
paths and leaves unrelated module names to GMod. This has not yet been compared with
the game's full missing-module error shape.
The owned-module error text now matches the deliberately absent module's text in the
controlled Nova fixture. In carrier mode, the server-facing hook, file, debug, string
and JIT tables begin with the stock API entries captured before the verified guard, then
receive the filtered overrides. They have no hidden metatable. The server environment
returns nil for its own metatable through a C-shaped `getmetatable` view.
Stock module tables such as `hook` and `cvars` contain an `_M` self-reference; every
snapshot now points those references at its own view table, not the real API table.
`package.seeall` now puts the server environment in a module table's `__index` instead
of allowing the stock C function to put the real `_G` there. The wrapper is presented
with the stock C function's dump and metadata behavior.
`NL_SERVER_GLOBAL_SNAPSHOT_PROBE=1` copies non-owned raw global keys from the real
client before the verified package bootstrap. Selected engine-facing tables stay shared;
other values are sanitized. A new server global is written to the view and mirrored to
the real table unless its name is package-owned. Existing raw global assignment and
rawset still need semantic review, so this remains a test-only experiment.
The server view's `module(name, ...)` creates a module table in its own raw global
namespace and `package.loaded`, fills `_M`, `_NAME` and `_PACKAGE`, sets the caller's
environment, then applies each option. It keeps server modules in the server view;
cross-realm module sharing and unusual module names remain unverified.
The embedded bootstrap returns a runner and a private refresh callback to the native
module. The verified client bootstrap calls that callback once after its Lua loads; the
current probe adds only the now-ready real `GAMEMODE` table to the server view's raw
globals. Other late globals are deliberately not copied until their ownership is known.
Server-delivered included files can request Lua return values. The native interceptor
now leaves those values on the Lua stack when `RunStringEx` requests them; the embedded
runner packs nils and trailing values across its protected call. This path is PoC-only
until include, error and callback lineage are verified in the game.
The next PoC lets server code set a visible `_G` metatable while keeping the hidden
filtering metatable in place. This targets ULib's global write guard. Newly added
`string` methods are also mirrored into the real string library so DLib's colon-call
extensions work on actual string values. Existing-key writes and unusual metatable
replacement remain unverified.
`vgui` stays shared in the global snapshot so DLib's client panel registrations reach
the game's real panel factory. This is a test-only compatibility choice; panel names
and methods still need an ownership audit before it can be considered invisible.
For the controlled DLib path, `debug.getupvalue(vgui.GetControlTable)` now returns a
persistent panel-factory view with stock entries and live lookup for later classes.
The earlier recursive snapshot stayed frozen before `DPanel` was available to DLib.
Owned panel names are refused on lookup; raw iteration and existing-class mutation
remain unverified.
The post-bootstrap refresh now also fills raw entries for live stock panel classes in
the persistent view. This lets `pairs` and `rawget` see classes registered after DLib
captured the factory while retaining later live lookups; ownership and mutation still
need a broader gate.
The next PoC refresh copies late non-owned raw globals after the verified package Lua
loads, including stock derma and VGUI names missing from the initial snapshot. It uses
the same sanitization and shared-table policy as the early snapshot, then logs how many
new keys it added. The owner test is still incomplete, so this is diagnostic only.
An exact name list now covers package native globals whose names lack the obvious RTX
prefix, including `MaterialPipeline`, `ShaderFixes`, `HashCollisionFixer`, force-static-
lighting functions, `nlengineguard` and `nlfsaccel`. Generic Sandbox names are left
visible until their owner can be proved; this list is a PoC audit, not a complete manifest.
In carrier mode, the view now detects when a server-delivered hook library replaces its
stock `hook.Call`. At the end of each top-level server script it registers hidden real
engine carriers for that library's visible events. A real `Think` carrier checks for
later events. Each carrier invokes the current server-view hook library with no gamemode
argument, leaving the engine to call the gamemode method once. This bridge is a PoC;
old mirrored registrations, priority order and direct table writes still need testing.

Embedded in the RTX client module for PoC provenance tests. It gives classified server files a shared environment and carries it into their `CompileString` and `RunString` descendants. A second PoC-only flag experiments with filtered globals, hook lists, selected files, registry reads and renderer answers. The filters are heuristic and incomplete: a Lua metatable or callback may still expose the real tables. Neither flag is a release feature or a security boundary.

The current experiment also filters metatable and function-inspection paths used by the controlled escape probe. These wrappers are still Lua functions in the same CLIENT state, so the experiment must not be treated as a complete membrane or shipped without the broader adversarial and compatibility gate.

A temporary native clone probe uses LuaJIT's exported dump/load/upvalue APIs to test whether the game's own Lua functions can be cloned with the same bytecode and source metadata but a different backing table. It reports only comparison booleans; the clones are not exposed to server code.

The next PoC experiment binds cloned stock `hook.GetTable` and `debug.getregistry` functions to filtered backing tables. This preserves those functions' Lua source and dump behavior in the test view. The backing tables are snapshots; updates and all other APIs still need a separate compatibility and escape audit.

An experimental cloned stock `hook.Add` writes through a watched filtered table for **new** hook IDs and mirrors the registration into the real engine table. A separate Remove wrapper clears both. Replacement IDs and ordinary `pairs`/metatable reflection have not passed a completeness audit; the code remains PoC-only.

With `NL_PRIVATE_HOOK_PROBE` as well, the PoC view instead returns the **real public hook table**, which has had verified RTX registrations removed. It keeps stock `GetTable`, Add and Remove behavior and gives server Lua stock Call/Run clones that omit the private router. This route still needs DLib/ULib, callback behavior, registry and renderer audits before release.

File queries in the PoC view now use a native index built from the committed deployment generation and accepted package IDs, with separate GMod search-path projections. The earlier name-word fallback is retained only if the test API is unavailable; a release build must fail closed rather than use that fallback.

The registry experiment now gives the filtered registry a clone of GMod's own metatable functions. Existing metatables are copied once per source table; metatables created by server Lua are registered normally and returned with stable identity. This is tested against `Player` and a new test metatable, not a complete audit of all registry entries.

The filtered `package.loaded` and registry `_LOADED` are now the same table, matching the live alias used by GMod. This does not yet propagate changes a native `require` makes to the real registry.

On the copied field build, a persistent snapshot of `GM`/`GAMEMODE` became stale and
broke Sandbox callbacks. These names now resolve from the live game table rather than
from the initial snapshot. A filtered `FindMetaTable` clone mirrors newly assigned
server methods into the real metatable so userdata can call them, while its reads omit
the selected package functions. The diagnostic renderer view answers all three tested
shader capability calls as the loader-off control did. The view remains behind test
flags and is not a release security boundary. The visible `NL_ORIGIN_TAG` has
been removed; diagnostic console lines now require the native trace setting.

The deeper server-side walk reached the render guard through `timer.Create`
and `timer.Simple`. The view now captures their stock table before the verified
guard runs and presents those stock functions to server Lua. `timer.GetTable`
copies and sanitizes its returned entries. The actual guard remains in the
real client table; this split needs compatibility and timing checks before it
can ship.

DLib's `PanelDefinitions` aliases GMod's live `PanelFactory`. The earlier
server-view copy kept raw class-definition tables, so later Model Hotloader
mutations to `SpawnIcon` and `DModelPanel` reached the server walk. The PoC now
sanitizes each definition when the view captures or refreshes it and on a
late lookup. Server-created class writes still go to the real factory; this
needs a live registration and VGUI behavior test.

The remote verified bootstrap now passes its private menu table to this view
after its callbacks run. The view copies missing tab/category entries into the
server-owned `spawnmenu` table and recreates only that
server-owned `ToolMenu` panel. This keeps the RTX Remix tab usable when the
stock menu was created before the verified bootstrap. It also leaves menu data
reachable through ordinary server Lua UI inspection; the menu is a known
visibility trade-off. The copied-field screenshot and server-view probe found the tab and panel
on both sides of a dedicated-server map change.

## Review of 2026-12-07 (ADR 0370)

- `RunString` and `RunStringEx` with error handling on (the default) run the chunk protected, report its error
  through GMod's `ErrorNoHalt` with the chunk's stack and none of the view's frames, and return nothing, as GMod's
  do; a syntax error is reported the same way. With `handleError` false the error text is returned.
- `hook.GetTable()` and `hook.GetULibTable()` still answer copies down to each event's entries. Handing over an
  event's own table where the package has no hook was built and taken out: a script that kept it from before the
  package's late start would see the package's hook in it later. An edit of the answer does not reach the game.
- `package.loaded` (and the registry's `_LOADED`) names the view's own tables: `_G` is the view, a facaded
  library's entry is its facade.
- `file.Find` judges each listed name by its whole path; the module judges a search path it does not project
  (`WORKSHOP`, `DOWNLOAD`, a mounted game's folder, an add-on's title) as the game's own, and hides `native/` there
  ([ADR 0370](../../docs/decisions/0370-the-server-view-answers-files-and-runstring-as-the-game-does.md)).
