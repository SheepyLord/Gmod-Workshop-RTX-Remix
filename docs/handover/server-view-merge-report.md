# Merging `codex/rtx-server-si`: the review, the fixes and the live checks (2026-12-06)

Claude, 2026-12-06. The user's request: "Review, validate and commit / merge codex/rtx-server-si to main, push to
Github. But for this, don't upload to workshop, deploy into my field game for me to test first." Then: "if you find
issues or bugs, or something significant to improve on CodeX's code during the Code review, please address them. The
changes should not affect singleplayer." After the review's first findings they chose **Fix the view first**: rework
the filtered server view before the merge instead of merging it as it was.

What the branch is (Codex's work of 2026-12-05 and 2026-12-06): the RTX package made as invisible as it can be to a
server's own client Lua. Its plan is [server-invisible-plan.md](server-invisible-plan.md), its report
[server-invisible-report.md](server-invisible-report.md).

## What landed

| Commit | What |
|---|---|
| `a8c4f92c` Merge codex/rtx-server-si | Codex's branch onto `main`, which had moved on (ADR 0340 and 0341 in the meantime). The branch's ADR 0341 and 0342 became [0360](../decisions/0360-rtx-debug-probes-are-single-player-only.md) and [0361](../decisions/0361-reload-map-remasters-from-the-menu-bar.md), every reference with them; the decisions index gained the branch's missing rows (0346-0349, 0358, 0359) |
| `b77161d9` A hold keeps the Workshop item as it is | [ADR 0362](../decisions/0362-a-hold-keeps-the-workshop-item-as-it-is.md): `publish_workshop.py --hold "<reason>"` stops every upload, from any checkout, until `--unhold`. The user asked for this merge to reach `main` without reaching the Workshop item; the publish hooks would have uploaded it at the push |
| the review's fixes (this commit) | [ADR 0363](../decisions/0363-the-server-view-stands-aside-instead-of-disconnecting.md), [ADR 0364](../decisions/0364-the-server-view-is-a-live-window-on-the-game.md), the module's classification fixes, the tests below, the RTX client module rebuilt and imported |

## The review's findings

The review read the branch against what a vanilla client does on the same server. The findings in order of what they
cost a player:

1. **Disconnects** ([ADR 0363](../decisions/0363-the-server-view-stands-aside-instead-of-disconnecting.md)). The view
   ran `disconnect` wherever it could not follow: any error in a server's client file (a syntax or run-time error;
   many servers carry an add-on with an error at load), any server whose start was not the pinned stock bytes or the
   one reviewed GluaPack start (a server on another game version, another packer, a core library of its own), a
   server file over 2 MiB, an include with an odd name. Now a script's own error is printed as GMod prints it and the
   game goes on; where the view cannot follow it stands aside for that realm and the server's Lua runs as before ADR
   0356; source over the old limits runs in the view (64 MiB, names of 4,096 bytes). Still a disconnect: a failure of
   the view after server Lua entered it, which would split one server's Lua across two environments.
2. **The view broke common servers** ([ADR 0364](../decisions/0364-the-server-view-is-a-live-window-on-the-game.md)).
   It was made of copies taken at the first server file: the global table, the libraries, the metatables, the hook
   table. ULX and DLib imported the copy of the hook table while the game's table kept running the same hooks, so
   each hook registered before them ran twice a frame (`RealFrameTime()` near zero: HUD and Derma animations
   stalled); hooks added later never ran in the view; server add-ons drew around the render guard (copies from
   before it installs); a server's `Player:IsAdmin` (ULib) or `Player:Nick` (DarkRP) never reached the game;
   `color_white` lost its metatable. The view is now a live window on the game: reads are the real globals, writes
   land in the real table, one hook library (the real one, whoever installs it), the game's metatables, facades that
   read the real libraries at each access and change only the answers that would show the package.
3. **The package's own Lua on a remote server**: its `hook.Remove` missed its private hooks (the cause of the physgun
   console flood Codex fixed by other means), its client commands were registered privately and so dead in menu
   buttons and binds, its private global table held copies of the game's globals from the bootstrap's start. Fixed
   in the bootstrap (ADR 0364 item 6).
4. **Single-player paid for it.** The module hashed and classified every Lua file the game loaded, in single-player
   and on a listen host too, where nothing is filtered. It no longer does in a game this process hosts (ADR 0363
   item 6), the only change of this work single-player sees.
5. **Classification** (`loader/client/prelude.cpp`). `ILuaInterface::RunString`'s own call site carries client.dll's
   `Startup` chunk and any other caller's string, not only the server's `LuaCmd`: only `LuaCmd` is the server's now.
   A server file that runs while package code is on the stack (a server object's metamethod reached from verified
   code) took the package's label; the file record of the server's datatable (its name and bytes) now wins. The
   view's refresh, run from package code, runs server code outside the package's verified depth. A realm's view
   state is reset only when the runner says it is the realm's real start.
6. **A packed chunk before the view** (`packed_compile.lua`) told the module once and then returned nothing, so the
   server's packed Lua did not run; it compiles and runs now.
7. Smaller: the origin trace's lines are built only while tracing; `RunConsoleCommand` is the game's, captured at the
   realm's start; the obsolete `__NATIVELOADER_VIEW_*` flags and the clone probe are gone; the prelude checks it runs
   on a genuine start.

The view's first rework gave `debug.getupvalue` copies of GMod's internal tables without the package's entries. The
live DLib check found that this broke the game's interface on DLib servers (below); the view now gives the live
values, as without it. Nova Defender reads no upvalue (it asks `vgui.GetControlTable`, `hook.GetTable` and
`concommand.GetTable`), so its view of the package is unchanged by this.

## Tests

| Test | What it covers |
|---|---|
| [`test_server_view.py`](../../tools/tests/test_server_view.py.md) (new) | the view in LuaJIT with GMod stand-ins, seven scenarios: live globals and the package's names, a ULib-shaped takeover of the hook library (each hook once, the package's kept), metatables and colours, introspection, compiling, facades, and a kept upvalue table (DLib's way with vgui). The view had no tests |
| [`test_packed_compile.py`](../../tools/tests/test_packed_compile.py.md) (new) | a packed chunk before the view compiles and runs and the module is told once |
| [`test_mp_bootstrap.py`](../../tools/tests/test_mp_bootstrap.py.md) | the `private_hooks` scenario: the package's private hooks can be removed, its `GetTable` lists them, six return values, globals read live; commands public |
| `nl_client_prelude_tests` | the transport route: only `LuaCmd` at `RunString`'s call site is the server's |

## Live checks

`out/merge-si/live_check.py` (not tracked) joins a client copy of the x86-64 beta build (`lua_shared.dll`
`56fa0a52...`, the PoC's) to Codex's disposable dedicated server with stock Nova Defender 1.12.0 and `sv_allowcslua 0`,
through `poc_session.py` on the hidden desktop. A fixture add-on makes the server's own client Lua fail three ways (an
autorun file, an include, a `SendLua`) and reports what the client sees after 25 s: still connected, how often a hook
registered before the server's hook library runs a frame, `RealFrameTime()`, where `Player:IsAdmin` comes from, the
package's globals and commands. Scenarios: `stock`; `ulib` and `dlib` add those libraries; `custom-core` adds an
add-on that replaces GMod's hook library (a core no pinned digest knows); `-off` runs the same with the loader off.
Evidence: `out/merge-si/live/<label>/`.

| Run | Package | Result |
|---|---|---|
| msi1-stock | the merge as Codex left it, disconnects removed | connected, the three errors printed and the game went on, Nova verified, 0 detections, none of the package's globals or commands seen |
| msi2-stock, msi2-ulib | the first live view | as msi1; with ULib each hook once a frame, `RealFrameTime()` 0.0067 s, `IsAdmin` from ULib's `sh_ucl.lua` |
| msi2-custom-core | the first live view | the view stood aside (by design: an unknown core), connected, Nova 0 detections; the server's Lua saw the package as before ADR 0356 |
| msi2-dlib, msi2-dlib-off | the first live view, the loader off | `RealFrameTime()` 0 with the view (DLib's hook library got the view's facade, not the game's table: a hook ran twice a frame), 0.0063 s with the loader off |
| msi3-dlib | hooks as the game's own table | no result: every panel DLib created after it loaded failed ("Panel DMenuBar does not exist", the voice panel list nil), so the fixture's own hook never ran |
| preview-dlib | Codex's build of 2026-12-05, before the view | `RealFrameTime()` 0.0067 s, the package visible to the server (no view then) |
| msi4-dlib, msi4-ulib, msi4-stock, msi4-custom-core | this commit | all connected, the three deliberate errors printed and the game went on, each hook once a frame (the fixture's early hook and GMod's `RealFrameTime` hook both counted), `RealFrameTime()` 0.0065-0.0068 s, Nova verified with 0 detections; `IsAdmin` from ULib's `sh_ucl.lua` on the ULib server; none of the package's globals or commands seen, except with the custom core, where the view stood aside by design (154 commands, `RemixConfig` seen, as before ADR 0356) |

msi3-dlib's cause: DLib's luabridge takes vgui's panel table from `vgui.GetControlTable`'s upvalue when it loads and
creates every panel from it. The view handed it a copy, taken before the game had registered its derma controls, so
every panel created later went to the engine, which knows none of them. Codex's PoC had met the same thing
(`server_view.lua.md`, earlier PoC notes) and answered with a persistent half-live copy; this commit gives the live
table.

## Not tested

- The public branch's build (`lua_shared.dll` `4c7f9eb4...`) with these fixes: the user's field game is that build, and
  its test is the deployment below.
- A live DarkRP server (the harness covers its `Player:Nick` override), the `scp_plus+` servers' reviewed GluaPack start
  and the RXBreach server's Srlion priorities (Codex's ADR 0358 and 0359 cases; their priority tables now keep their
  identity because globals are live, not by a list).
- An anti-cheat other than Nova Defender 1.12.0.

One difference from a vanilla client is known and left for a change of its own (ADR 0363's consequences): a server script's error is printed by the module as one `[ERROR]` line, without GMod's add-on prefix and stack, and is not sent to the server. The loader-off control's server log shows `<player> Lua Error: [ERROR] LuaCmd:1: nl_msi deliberate SendLua error` with its stack; the RTX runs' show nothing. A server that makes clients fail on purpose could tell an RTX client by it. Running the server's chunk through GMod's own protected call (`ILuaInterface::CallFunctionProtected`, a syntax error through the original `RunStringEx`, where nothing runs) would close it; it needs its own live check of what the server receives, `include`'s return values included.

## The field deployment and the hold

The Workshop hold is set (`out/workshop/hold.json` of the main checkout) before the push, so the publish hooks build
nothing for the item (the push's publish log: `held`); it stays until the user releases it
(`python tools\publish_workshop.py --unhold`).

The tested package, `0.0.0-dev.20261206+msi4` (the inputs of `058ff6ca`), is deployed into the user's field game as a
local package in place of Codex's `si6`, after a [`field_snapshot.py`](../../tools/field_snapshot.py.md) snapshot
(`out/merge-si/field-snapshot` of this worktree; its `rollback` puts the install back). `nlctl apply` made
generation 154: 35 packages and 31,875 files, the same files as generation 153; only the RTX package and the
Vacation Pool item (its own update of 2026-12-06) changed version, and the loader pruned its previous rollback
backup (5,943 files). `nlctl status --verify` found no drift, and all 2,901 Steam depot files match
(`garrysmod/cfg/autoexec.cfg`, a user config, differs as before). The field game was not started.

## After the user's test on their server

The user played the deployed package on their own server (`scp_plus+`, `rx_site19_cn_gamma_final`, with Nova
Defender, ULX and gProfiler) and was disconnected with "Too many Lua Errors! Sorry!". Their log: once the gamemode's
client code arrived (a net message, `RequestGamemodeScripts`, run with `RunString` as the chunk `GamemodeScripts`),
every `hook.Add` failed in `string.EndsWith` (`bad argument #1 to 'string_sub' (string expected, got nil)`) at
`GamemodeScripts:9`, the gamemode's own `hook.Add`, whoever called it: ULib's queue, Sandbox's spawn menu, the
gamemode's flashlight, Nova's own wrapper. They asked for three things: errors that reach the server as a vanilla
client's do, no Model Hotloader content on servers that block client Lua, and the disconnect fixed.

**The disconnect.** The view's `debug.traceback` override always passed GMod's `traceback` two arguments, a message and
a level. Called with none, it passed `(nil, 2)`, and LuaJIT returns a message that is not a string as it is: nil instead
of the traceback. A `hook.Add` that reads `debug.traceback()` then fails on every call, as the gamemode's did; Nova's
`RunString` wrapper, which exempts code a net message runs by looking for `net.lua` in the traceback, read `""`. The
coroutine forms of `traceback`, `getlocal` and `setlocal` lost arguments the same way. The override now keeps Lua's
argument counts; `getinfo` returns `func` only when asked, and a package function's fields only those asked for.
The harness's `debug` scenario fails on the merged view with the user's exact error and passes now. The live fixture
gained a server-sent `hook.Add` replacement that reads `debug.traceback()`, as the gamemode's does: with the merged
package (msi4) the client logged 26 Lua errors, 63 of those `string_sub` lines, Nova could not verify it and the
fixture's own check never ran; with the fix (msi5) the usual 4 error lines (the fixture's three deliberate errors and GMod's line for the failed `SendLua`), `debug.traceback()` a string, Nova verified with 0 detections, each hook once a frame.

**Errors as a vanilla client reports them** ([ADR 0366](../decisions/0366-server-script-errors-go-through-gmods-own-protected-call.md)).
The view only compiles a server chunk (`prepare`); the module runs it with `ILuaInterface::CallFunctionProtected`,
GMod's own protected call, and calls the view's `finish` after it. A syntax error gives no chunk, and the module hands
the call to GMod's own `RunStringEx`, which compiles the same source, reports the same error and runs nothing.

**No Model Hotloader on servers that block client Lua** ([ADR 0365](../decisions/0365-no-model-hotloader-on-servers-that-block-client-lua.md)).
The module leaves `mmd_hotloader` and `mmd_vmd_npc` out of the payload it runs there and reads none of their files;
the companion's Motion importer tab is not added there.

Live checks of msi6 (all three), on the fixture with the traceback-reading `hook.Add`:

| Run | Result |
|---|---|
| msi6-stock-off (the loader off) | 2 Lua error lines, 3 `Lua Error:` reports received by the server (the broken include, the broken autorun file, the `SendLua`), `include` returned `okvalue,2` |
| msi6-stock | the same 2 lines and the same 3 reports, word for word, except one more `unknown - [C]:-1` frame under an included file's error (the view's `include` calls GMod's); `include` returned `okvalue,2`; Nova verified, 0 detections; each hook once a frame |
| msi6-dlib, msi6-ulib | connected, each hook once a frame, Nova verified with 0 detections; with DLib the server also received the errors this DLib copy raises in any client (its `DLib.Enum` error, in the loader-off run of msi2 too) |
| msi6-custom-core | the view stood aside by design; 134 package commands seen there instead of 154, the Hotloader's and the importer's no longer registered (ADR 0365) |


The package of these fixes, `0.0.0-dev.20261206+msi7` (the inputs of `cbfaada3`; msi6 with the Motion importer
tab's check made exact), passed the same stock check as msi6 and the Release gate (64/64 native, 2,716 Python with
15 skipped). The user's game was running, so it is staged rather than applied: copied into the field game's
`native-loader/local` and allowlisted in place of msi4 (the earlier config is kept in `out/merge-si/` of this
worktree); `nlctl plan` shows the loader installs it at the game's next start. The Workshop hold stays.

**The second test on the user's server (msi7).** The user was disconnected again, now by the server's KK INS2 weapons:
`cw_kk_ins2_base_main` never registered ("Trying to derive weapon cw_kk_ins2_base from non existant SWEP
cw_kk_ins2_base_main!"), so every muzzle flash failed on `getMuzzleModel`. A copy of the user's field client joined
the same server with msi7 and its full console showed why: 14 files of CW 2.0's `cw_base` and of the KK INS2 bases
failed on `attempt to index field 'Player'` (`'Entity'`, `'Weapon'`), each reported by GMod itself now (ADR 0366).
They read metatables as `local reg = debug.getregistry(); reg.Player`. GMod's own `debug.getregistry` (its
`includes/util.lua`) is not Lua's registry but one table that finds a metatable by name through `FindMetaTable`; the
view answered with a filtered copy of that table, which is empty. The view now answers the same way through its own
`FindMetaTable` (a metatable the package registered under its own name stays hidden, `_LOADED` is the view's
`package.loaded`). The harness's `registry` scenario models GMod's table and fails on msi7's view. The other lines of
that log (`Unknown command: faceanim_hotkey_play`, `hr_*`, `redo`) are the user's own key binds for add-ons that server
does not have. With the fix (msi8) the same client on the same server ran all 2,721 server files without an error,
the weapon bases among them, logged no "derive" line, no muzzle-flash error and 0 Lua errors in seven minutes in game,
and quit normally.

The package of this fix, `0.0.0-dev.20261206+msi8` (the inputs of `f5fc1698`), passed the Release gate (64/64
native, 2,717 Python with 15 skipped). The user's game was closed, so it was applied: the field game runs it as
generation 156 (35 packages, 31,875 files, no drift; all 2,901 Steam depot files unchanged, `autoexec.cfg` a user
config as before). The Workshop hold stays.

**The third test: white menus (msi8).** No kick and no Lua errors now, but the interface broke: the console drew its
text as blocks, and once a menu opened (the SCP selection, the inventory) its item slots and the voice panel drew as
white rectangles and much of the text as blocks, at the join and after Start playing, not every time. A test build
that gave idle textures a longer life in the runtime (msi9, never committed) did not change it. The user then played
the same server with the published package, which has no view: "Looks fine". The view gave server add-ons the game's
own `render`, `surface`, `cam` and `mesh` with one exception, Codex's DirectX 9 shader answers (ADR 0356):
`render.SupportsPixelShaders_2_0()`, `_1_4()` and `render.SupportsVertexShaders_2_0()` answered true, while the
runtime takes no game shaders and the published package answers false (ADR 0246). Interface code picks its shader
paths by them: DLib's blur draws a copy of the screen through a blur shader only when the first is true, as do GMod's
bloom, sun beams and toy town, which the server sends too; under RTX those draws come out white. The view now gives
the game's own `render`, its answers included
([ADR 0367](../decisions/0367-server-lua-sees-the-shader-support-rtx-has.md)); `render.GetDXLevel()` stays 90, and
Nova Defender's fingerprint reads only that. The server's own packed code never reaches the disk, so which of its
add-ons (GMod's post-processing, sLib, Lounge Chatbox, a voice chat meter, GmodAdminSuite) drew the white panels is
not known; the user's retest decides.

The package of this fix, `0.0.0-dev.20261206+msi10`, passed the stock check: the server's Lua sees
`render.SupportsPixelShaders_2_0()` and `render.SupportsVertexShaders_2_0()` false and the DirectX level 90, Nova
verified it with 0 detections, the fixture's three deliberate errors were reported as with msi6, each hook ran once a
frame and the game quit normally. The user's game was running, so it is staged:
copied into the field game's `native-loader/local` and allowlisted; the loader installs it at the game's next start.
The Workshop hold stays.

**The server's own keys (msi11).** The user, after the same test: "the server's key bind should be applied to override
player's keybind due to some mode need custom keys", and, asked what they meant, "server's game mode or UI might
register some keys for special functions like "p" for voice chat". GMod never lets a server set binds; a mode reads
its keys itself, and the player's own bind on such a key runs as well. In their log a key of theirs bound to
`faceanim_hotkey_play`, a single-player add-on's command, sent it to the server at each press (`Unknown command:
faceanim_hotkey_play`, ten times in a row). Now ([ADR
0368](../decisions/0368-keys-a-servers-lua-uses-go-to-the-server.md)) the module notes the `KEY_`/`MOUSE_` enum names
the server's client Lua names, in what the view compiles and in packed code (`server_keys.cpp`), and the view adds one
hidden `PlayerBindPress` hook: on such a key the player's bind runs only if each of its commands is one of GMod's
controls, a setting, a Lua command that is not the package's, or an alias of those; any other bind gives way. Binds on
other keys, single-player, a server the player hosts and the saved binds are unchanged. Their `DrawPlayerEffects`
error (`cl_hud_new.lua:2052`, arithmetic on nil) came from the published build they were playing, which has no view;
the gamemode's packed code never reaches the disk, so its cause is open until they share those lines or check whether
players without RTX get it.

The package `0.0.0-dev.20261206+msi11` (msi10 with the keys) passed the stock check: on `KEY_P`, which the fixture's
Lua names, a missing command gave way and `+jump` ran; on F9, asked for by name, the missing command ran as before;
the server's `hook.GetTable()` did not list the hook; shader answers false, the DirectX level 90, Nova verified with 0
detections, the fixture's three deliberate errors, each hook once a frame, a normal quit. It is staged in the field
game in place of msi10.

## Next

The user's field test: single-player as before, and their own servers (with ULX, DLib or DarkRP if they use them),
with the menus that drew white under msi8 opened (the console, the SCP selection, the inventory) and the mode's own
keys. If it holds, release the hold and the next commit on `main` uploads the item with this section of the changelog.
