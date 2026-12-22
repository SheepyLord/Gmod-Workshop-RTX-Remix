# RTX packages' Lua and debugging on servers (ADR 0336)

The user's report of 2026-12-03, in a session forked from the weather and night-sun round
([sky-qol-report.md](sky-qol-report.md)):

> In a server in the active field game, the sunlight does not reach the ground. Please find the cause in the active
> field game.

Then, after the server's `"sv_allowcslua" = "0" ( server enforced, real value: "0" )`:

> If the enhancement's lua is not loaded, please make edit to the package to allow running of cslua from the
> enhancement. We should also leave a debug path to run our lua in multiplayer server

and their decision, with what they chose when asked:

> Was the enhancement's lua [...]\garrysmod\addons\gm_construct_rtx running? The answer was no. I think this is causing
> the issue other users reports to me. I decide to widens ADR 0052's boundary and allow to build a general Lua runner for
> servers to facilitate debug (Our existing debug module might help). Also, the remaster's Lua should also run on
> servers, the RTX client module would need to accept other verified packages as well as the RTX item. Weighting the
> risk, a user was already warned and accepted this when trying to join multiplayer.

- "the general Lua runner should still be gated, not possible for user to run any lua they want"; "we don't want user
  to run everything in [...]\garrysmod\addons"; "Another user's AI agent should still be able to debug on their
  client."
- Which Lua: "Any subscribed item that is a rtx package". Which debug path: "Reports + unsigned probes (when game
  running only), but not ones in addons/".

Done by Claude on the branch `mp-lua` (worktree `out\worktrees\mpl`), package only: the RTX client module
(`loader/client`, shipped in the fixes part as `gmsv_nlrtxclient_win64.dll`) and the companion. No loader change.
[ADR 0336](../decisions/0336-rtx-packages-lua-and-debugging-in-multiplayer.md) records the decision.

## 1. What the field game showed

The user's game was on a community server on gm_construct with the gm_construct RTX remaster installed from its
Workshop item. The server enforced `sv_allowcslua 0` and `sv_cheats 0`. Under the Enhanced sky the park had no direct
sunlight and no clouds; the Standard sky lit it. Nothing from that server (screenshots, its name, other players) is
kept here.

- **The RTX package's Lua ran** (ADR 0052, the RTX client module's verified payload): the companion's console
  commands answered (`nativeloader_sky_status`, `rtx_api_map_lights_debug_env`, the sky's convars).
- **The remaster's Lua did not**: GMod runs no local add-on's client Lua on a server that refuses client Lua, and the
  remaster's add-on (`garrysmod/addons/gm_construct_rtx`) is one. Its lights, its Remix settings, its haze, its sky
  handling and its visibility (`cfrtx_vis pas`) never started. The user confirmed it ("The answer was no").
- **What an agent could see of that game**: `lua_run_cl` is refused under `sv_allowcslua 0`, `con_logfile` wrote no
  file, `lua_run_menu` is not a command in that build. Console output was read from `jpeg` captures taken after
  `showconsole` (only the probe's own lines), and allowlisted Remix options were set for a moment through a temporary
  `data/remix_map_configs/gm_construct.txt` and `rtx_conf_load_map_config`, put back and the file deleted afterwards.
- **Tried in the field without a change**: Light2RTX's map lights cleared and processed again, the Enhanced sky's cloud
  shadows off, its cloud base at 8 km, its ground level set by hand (`groundLevelAuto False`, `-10000` units).
- **Visibility**: the server's `sv_cheats 0` sets the RTX session's `r_novis 1` back to 0; the RTX fixes'
  `rtx_patch_forcenovis` still draws the whole map, where the remaster, when it runs, draws what the camera's PAS
  holds. Its own comment says why: with the whole map, gm_construct's sealed 3D skybox room is drawn too, "at its real
  place in the map".

## 2. The change

### Other RTX packages' Lua on servers

- The catalog the RTX client module builds at the menu takes, after the RTX package's files, the add-on Lua
  (`garrysmod/addons/<add-on>/lua/**.lua`) of every other package of the committed generation that is an RTX package
  (`requires_remix`) deployed from a subscribed Workshop item (`.../workshop/content/4000/<digits>/`). Local and
  development packages never qualify, nor does a plain add-on in `garrysmod/addons`.
- Each file is checked against the journal's size and SHA-256; another package's file may be up to 8 MiB, the whole
  snapshot 128 MiB. A package with a failed file, a file in one of the RTX package's add-on folders or a colliding
  name is left out whole, with the reason; the RTX package keeps its payload in every case. `rtx_agent` and the Model
  Hotloader's debug file stay out for every package.
- The menu realm stays the RTX package's: the menu scripts, the menu's file reader and the client prelude take its
  files alone.
- The bootstrap runs all owned scripts in GMod's own order (shared autoruns, then client autoruns, by path). The
  module's menu line counts the packages ("other packages 1", "other packages 0 (1 left out)"),
  `NativeLoaderRTXClient.Status()` lists them (`packages`, `skipped`), and the client realm's
  `NATIVELOADER_CLIENT_PAYLOAD.packages` names those that joined.

### Debugging any client: reports and unsigned probes

- `nativeloader_debug_report [all|session|sky|lights|remix]` writes read-only reports to
  `garrysmod/data/nativeloader_debug/reports/`: the session (map, the server's `sv_allowcslua` and `sv_cheats`, the
  rendering convars, the payload's record with the other packages, a player count without names), the sky's status
  and every option it last gave Remix (`NATIVELOADER_SKY.status()` and `sentOptions()`, new), the map lights, the
  `rtx.conf` values.
- `nativeloader_debug_run <name>` runs `garrysmod/data/nativeloader_debug/probes/<name>.txt` once in the client realm,
  unsigned, as the user chose: only a file written after this game started, only from that folder (a name of letters,
  digits, `_` and `-`), only when the command is given, at most 1 MiB, one at a time, announced on the console. What
  it prints and `debugout(...)` go to `.../out/<name>.txt`.
- [`nativeloader_debug.lua.md`](../../companion/nativeloader/lua/autorun/client/nativeloader_debug.lua.md) has the
  steps for an agent.

## 3. Evidence

- **C++** (`nl_client_catalog_tests`): four new cases in `test_catalog.cpp` (a subscribed RTX package joins with a file
  over 2 MiB; local, development, non-RTX, outside `workshop/content/4000`, a relative location and an item id with
  letters stay out, six reasons; a changed file, a file in an RTX package's add-on folder, an unsafe path and a file
  over 8 MiB each leave their package out whole while a good one joins; a package without Lua is not reported) and one
  in `test_module.cpp` (the menu realm and the prelude stay the RTX package's; the client API lists the packages).
- **LuaJIT**: `test_mp_bootstrap.py`'s `other_package` (the remaster's shape: an autorun that includes its own file,
  which reads its data on the `LUA` path) and every other scenario asserting no package joined;
  `test_debug_commands.py`, seven tests (a probe written now, a stale one, names, errors, reports, no RTX, the render
  guard's list).
- **A test copy on a local server.** Seven runs on 2026-12-03 in a copy of the x86-64 build outside the Steam library,
  the loader installed with the package built from this branch (`0.0.0-dev.20261204012638`) and the user's
  gm_construct RTX item. The client joined a listen server of the same copy that served none of the package's Lua and
  refused client Lua and cheats (`sv_allowcslua 0`, `sv_cheats 0`). Each run went through the hidden desktop with the
  shared lock held; afterwards the loader was uninstalled and the copy's saved settings put back. Brightness is the mean
  luma (0-255) and warmth the red/blue ratio of the park's grass and of the roof below the camera, from one fixed camera
  (runs 4-7; run 3's camera, found from its spawn, was the same).
  - **The remaster from its Workshop item (after the change)**: the menu line "other packages 1"; in the game "verified
    multiplayer payload: 63 scripts loaded, 0 errors" with `gm-construct-rtx`; the remaster ran on the server
    ("applied 9 Remix settings; sky: physical atmosphere", "created: 107 lights ..., 107 on", its PAS visibility).
    With the package's defaults (run 6) the remaster owned the sky as in single player ("set by gm_construct RTX") and
    the park was sunlit: grass warmth 1.49 and 1.48 at 14 and 44 s, roof 101; a sharp shadow under the host's player,
    sun stripes in the garage.
  - **The remaster as a local package (the state before the change, the field's)**: "other packages 0 (1 left out)",
    62 scripts, `CFRTX` absent; the companion showed its own RTX sky ("reason default", the Enhanced sky, its clock
    running from the map's sun) and, with the package's defaults (run 7), the park had no direct sunlight and a grey
    haze: grass warmth 0.97 and 0.99 at 14 and 44 s, roof 87 and 83. Runs 4 and 5, with the hour set, gave 0.82-0.85.
    The image `out\mplive\server-sun-before-after.jpg` in the worktree sets runs 7 and 6 side by side.
  - **The debug commands on that server**: in each of six runs a probe file dated three hours back was refused
    ("written before this game started"); `nativeloader_debug_report` wrote its four reports (two players counted,
    none named); 44 probes ran, 0.1-577 ms each, each announced on the console. No Lua error in any run's console.
- **What the change does not need**: no loader file changed; the RTX package keeps every file it had in a server's
  client realm (63 = 62 + the remaster's autorun); nothing of another package reaches the menu realm.

## 4. The missing sun: what the runs show

> **Found and fixed on 2026-12-22** ([noon-sun-report.md](noon-sun-report.md),
> [ADR 0457](../decisions/0457-the-3d-skyboxs-room-stays-out-of-the-whole-map-drawing.md)). The 3D skybox's room itself
> kept the sun off the park: with the whole map drawn it is a roof over all of gm_construct, for any Sun more than 38
> degrees high. The PAS set by hand did not help, because Remix keeps an object the game no longer draws while it is out
> of view, and the camera of these runs had not looked up since.

The user's report was sunlight that did not reach the ground on a server. With the change, the remaster's Lua runs on
servers and gm_construct RTX looks as in single player (run 6 above). Without it, the companion's Enhanced sky is what
a player sees there, and on gm_construct it lit the park with no direct sun in every run (4, 5, 7). What the runs found
about that sky, for a later round:

- **Its measured ground is gm_construct's 3D skybox room.** With the whole map drawn, which is what a server leaves
  (its `sv_cheats 0` undoes `r_novis 1`, and the RTX fixes' `rtx_patch_forcenovis` draws everything), the Enhanced
  sky's ground probes land on the skybox room, whose `sky_camera` is at z 10,991: the trace
  (`RTX_NUMOS_TRACE_PLACEMENT=1`) measured the ground at 11,131-11,181 units and put the camera 204-214 m below it.
  It stayed there 20 s after PAS was set by hand (run 5).
- **That is not all of it.** Setting the ground by hand (`groundLevelAuto False`, `-143`, the trace saying
  `configured` and the camera 11 m above it) did not bring the sun back, with the whole map or with PAS (run 5:
  grass warmth 0.85 and 0.82 against 0.85 before). The field test of the same kind (`-10000`) changed nothing either.
  The remaster's own sky does not use the Enhanced sky, so it is not affected.
- **Run 3** chose the RTX sky for the map while the remaster ran (`nativeloader_sky_follow_map 0`, which the hour
  setting also writes): its first shot was still sunlit, the next four were not. The remaster undoes in the same frame
  any change of its visibility convars by another script; `cfrtx_vis` is its switch.

## Published

After the rebase onto `main` the full Release gate passed in the worktree (conventions, CTest 63/63, Python 29 + 29 + 2,632
tests, "All checks passed"). Pushed to `main` as `09acf8f6` and published as `0.0.0-dev.20261204023041+2c75aa6b`,
content digest `83b0499afab1abe5…`. Its entries equal those of the package the live runs used
(`0.0.0-dev.20261204012638`) but for the manifest's version and `nativeloader_debug.lua`'s line endings (CRLF from the
checkout, as its neighbours; the same text). Both test copies verify against their builds' depot manifests afterwards
(2,878 and 2,901 files, nothing missing or changed, no extra file in `bin/win64` or `garrysmod/addons`).

## 5. Not done or not verified

- **The user's own game on a community server**: the change reaches it with the next package; nothing was run there
  after the field investigation.
- **The public build**: the live runs used a copy of the x86-64 build (client and host). The module and the Lua are the
  same on both engine lines, and ADR 0335's run in a copy of the public build 27124575 loaded this module's predecessor
  there.
- **A dedicated server**: `srcds` stops at its text console on the hidden desktop; the host was a listen server
  (without the package's Lua, so the client's view is a dedicated server's).
- **The Enhanced sky on gm_construct**: section 4's finding is left for a later round; nothing in the runtime changed.
  (Done on 2026-12-22, see there.)
