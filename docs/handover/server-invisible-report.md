# The RTX package on stock Nova Defender: server-invisible

2026-12-05, branch `codex/rtx-server-invisible` (worktree `out/worktrees/nvi`), from `main` at `295c5495`.
[ADR 0343](../decisions/0343-the-rtx-package-is-server-invisible.md) ·
[plan](server-invisible-plan.md) · [earlier branch report](nova-defender-compatibility-report.md).

The user's task: make the RTX package, the related scripts in the enhancement packages and the debug probe runners
invisible to the server and to server-side Lua probes, after server owners reported false positives from Nova
Defender 1.12.0 - in some cases an automatic ban after the console command `poolrtx_reload`. The goals are less
server load and less confusion for server admins.

## What was reused and what is new

Reused from `codex/rtx-nova-compatibility` (commits `76779f7f` and `520a90fd`, cherry-picked):

- the reproduction against stock Nova 1.12.0 on a dedicated server: both `poolrtx_reload` and `cfrtx_reload` were
  reported as **Cheat console command** without being run, because Nova's `x_reload` signature matches their suffix;
- the removal of both commands in favour of **Reload Poolrooms RTX** and **Reload gm_construct RTX** on the spawn
  menu's RTX Remix bar, with the source patch for the separate gm_construct item (ADR 0342);
- the single-player gate on unsigned probes (ADR 0341), which this branch extends;
- the operator patch for Nova 1.12.0's `x_reload` signature, still in the handover folder for servers that want it.

New on this branch:

- the full surface audit in the [plan](server-invisible-plan.md): Nova's checks, the package's commands, convars, net
  messages, verified Lua catalog, prelude, render guard, native server modules, menu realm and every part's networking;
- `nativeloader_debug_report` and `nativeloader_debug_run` are **not registered at all** on another player's server,
  only in single-player and on a listen host (ADR 0343); the in-command host check stays as defence in depth;
- `tools/tests/test_server_invisible.py` (command names against Nova's full table and the observed signature; the
  convar boundary; the two reload commands gone) and four new `debug_commands_harness.lua` scenarios (`remote`,
  `multiplayer`, `single`, `left_host`);
- this report, ADR 0343, the plan and the documentation updates.

## Packages under test

| | Version | Archive | Digest |
| --- | --- | --- | --- |
| Before (main) | `0.0.0-dev.20261205080948+4b1302bf` | `out/workshop/gmod-rtx-remix-0.0.0-dev.20261205080948_4b1302bf.gma`, 3,508,044,406 bytes, sha256 `de15211f…` | `5c9d94e2…` |
| After (branch) | `0.0.0-dev.20261205103030+b8b8db3f` | `out/worktrees/nvi/out/server-invisible/releases/gmod-rtx-remix-0.0.0-dev.20261205103030_b8b8db3f.gma`, 3,508,046,145 bytes, sha256 `0fa3805f…` | `8c09d107…` |

The gm_construct remaster: before, the user's original Workshop item (`3837739056`, 3,750,361,901 bytes, copied from
the local Steam library read-only); after, the branch's `gm-construct-rtx-menu.gma` (ADR 0342). The dedicated-only
`advmat_rtx_reload` (`sv_` realm, never registered on a client) was left alone.

## Live coordinated test

Fixture: the disposable dedicated-server and client copies prepared by the earlier round under the branch's `out/nr`
(a real Steam library layout: server with stock Nova Defender 1.12.0 in `garrysmod/addons`, client with the branch's
loader). Server: `srcds_win64.exe -console -game garrysmod -ip <LAN address> -port 27188 +sv_lan 0 +sv_allowcslua 0
+sv_cheats 0 +map gm_poolrooms`, with its text console in its own **minimised console window on the visible desktop**;
the client ran on the **hidden desktop** through `tools/lib/hidden_desktop.py`. The server bound the machine's LAN
address and the client connected to it (not `127.0.0.1`). Nova 1.12.0 is GPL-3.0 and was used as shipped.

For each run the server add-on `nl_surface_probe` sends its client half to the client, which snapshots the client
realm and runs the same actions on both maps:

1. join `gm_poolrooms`, wait for `InitPostEntity` and the remaster;
2. snapshot the command table, `_G` names, `hook.GetTable()` IDs, net receivers, `file.Find`, `render.GetDXLevel()`,
   `NativeLoaderDXLevel`, `NATIVELOADER_CLIENT_PAYLOAD`, the remaster's light count;
3. run `nativeloader_debug_report` and `poolrtx_reload` (the commands, on the before build), open the spawn menu,
   look for and click the RTX Remix **Reload** option, wait, snapshot again;
4. signal the server, which changes to `gm_construct` 15 s later (Nova's verification has time to finish); the probe
   runs again on the construct remaster, where `cfrtx_reload` and its menu option are the subject.

The before run completed Nova's verification and logged **6 detection lines for two reasons**: `poolrtx_reload` (three
times: WARNING, INFO "no action was taken", WARNING again on the construct map's earlier queue) and `cfrtx_reload`
(three times). The configured action in the fixture is notification, so no ban was applied. The after run completed
verification with **zero detections**.

| Measured in the client realm | Before (main) | After (branch) |
| --- | --- | --- |
| `poolrtx_reload` registered, gm_poolrooms | **yes** | **no** |
| `cfrtx_reload` registered, gm_construct | **yes** | **no** |
| `nativeloader_debug_run` / `_report` registered | **yes / yes** | **no / no** |
| commands matching our prefixes, gm_poolrooms / gm_construct | 268 / 274 | 265 / 270 |
| Nova detections | `poolrtx_reload`, `cfrtx_reload` | none |
| Nova verification finished | yes | yes |
| verified payload, scripts / errors | 63 / 0 | 63 / 0 |
| `render.GetDXLevel()` in multiplayer | 90 | 90 |
| RTX Remix menu option (Poolrooms / construct) | none / none | **Reload Poolrooms RTX** / **Reload gm_construct RTX** |
| remaster lights before → after the action | 116 → 116 (Poolrooms), 107 → 107 (construct) | 116 → 116 (Poolrooms), 107 → 107 (construct) |
| debug report files after the action | written under `data/nativeloader_debug/reports` | none; the command does not exist |
| Lua errors in the client console | 0 | 0 |

The three/four command difference is exactly the removed commands (`poolrtx_reload` and the two debug commands;
`cfrtx_reload` additionally on construct). The client snapshots also show what this decision deliberately keeps: the
`NATIVELOADER_*`/`NativeLoader*` globals (18 of them), `NativeLoaderDXLevel` (a table), the render guard's hooks
(159 IDs on Poolrooms, 164 on construct), the add-ons' net receivers (60) and the verified payload record. None is a
Nova rule and none changes server state; the plan and ADR 0343 record them as accepted residual visibility.

Evidence: `out/server-invisible/before` and `out/server-invisible/after` (`dedicated.log`, `client-console.log`,
`session.json`, `summary.json`, `nl_surface_*.json`, `nl_surface_*_menu.json`); the server's Nova log line count and
the JSON snapshots are the numbers above. The probe and driver are scratch scripts in `out/server-invisible/`
(`run_surface_probe.py`, `sp_probe.lua`), not part of the repository. Single-player evidence:
`out/server-invisible/sp2`.

## Single-player after the change

A single-player session on `gm_poolrooms` with the after package (`poc_session.py run --players 1 --addons`), on the
hidden desktop, 1280×720, `-dxlevel` from the package:

- the RTX runtime started (runtime `0.0.0-dev.20261205103030+b8b8db3f`), 0 Lua errors, normal quit;
- `NativeLoaderRTXStart()` true; the companion's sky reported "physical; Remix API ready", the RTX sky showing, the
  night sky image and the map's own sun muted for it;
- the Poolrooms remaster started with **116 lights**; the menu action **Reload Poolrooms RTX** was found by that name,
  clicked, and the remaster rebuilt **116** lights;
- `nativeloader_debug_run` and `nativeloader_debug_report` **exist** in single-player (the commands a game the player
  hosts keeps), and `poolrtx_reload` does not;
- the companion's spawn-menu tab **RTX Remix** is visible in `sp2/sp/shot-01-menu.png` (the screenshot also shows the
  map's night sky behind it); `sp2/sp/shot-02-after_reload.png` is after the reload.

## Unit and gate checks

- `python -m unittest test_server_invisible` (from `tools/tests`): 4 tests pass, including the full 255-signature
  Nova table when its public checkout is present under `out/server-invisible/nova-defender`; 299 shipped command names,
  zero matches; no userinfo/replicated convar in our own client code; both reload commands gone.
- `python -m unittest test_debug_commands`: 10 tests pass, including the new `remote`/`multiplayer` (no command at
  all), `single`, `left_host` and the existing probe/stale/names/errors/reports cases.
- `tools\test.ps1 -Config Release` from the worktree: repo conventions OK; the Release build and **63 of 63 CTests**
  passed; **2,691 Python tests** passed (14 skipped). The Debug gate has the known `fs_accel` failure and was not
  used. Log: `out/server-invisible/release-gate.log`.

## What was not tested, and why

- **A second physical machine.** The dedicated server and the client ran on one computer; the server bound the LAN
  address and the client connected to it, but the network path is still the same host. A real remote join, NAT and
  the server browser were not exercised.
- **A server that bans.** Nova's action in the fixture is notify (the stock default for an unknown detection in this
  configuration); the ban path was not reproduced, only the detection lines the branch had already reproduced.
- **Another anti-cheat.** Only Nova Defender 1.12.0 was read and run. Other systems' rules (e.g. file or module
  name lists beyond Nova's) were not tested.
- **A real Workshop subscription or steamcmd.** The user's existing local Workshop copy of the gm_construct item was
  read; nothing was subscribed, downloaded or published.
- **A public server, the field install, or the loader's install paths.** The test used disposable copies under
  `out`; the field install and the Workshop item were not touched.
- **The server's userinfo capture.** The fixture's `PlayerInitialSpawn` snapshot printed no `[NLSP] userinfo` line
  (the player's info string was empty when it ran); the third-party userinfo convars in the audit are source facts,
  not live observations.
- **Long sessions, map cycles, many players, VAC-secured joins.** One client, one map change and a short session.

## Limits

Complete invisibility from arbitrary client Lua is not achievable while the package's Lua runs in that realm, and
this change does not claim it. A server that runs Lua on the client can still see the `NATIVELOADER_*` globals, the
render guard's wrappers, the add-on folders, `render.GetDXLevel()` (by design), `NativeLoaderDXLevel` and a third-party
add-on's userinfo convars. What the change removes is what an anti-cheat rule can act on (command names, remote debug
runners, our own userinfo/replicated convars, cheat-signature names) and what a server needs (net traffic on channels
it lacks, server state changed from the client). The plan's §2.10 and §4 list every residual item with its reason.
