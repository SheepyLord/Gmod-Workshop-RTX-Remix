# The RTX package on stock Nova Defender: server-invisible

**2026-12-05 follow-up:** the original title describes the stock Nova command check, not invisibility to arbitrary
server-sent client Lua. The [Codex follow-up below](#codex-follow-up-host-lifecycle-and-server-traces) measures
userinfo and client-probe traces the first round did not capture. The later
[join-time settings round](#join-time-settings-round) removes the nine measured package-specific userinfo values
while preserving the tested hosted settings.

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

## Codex follow-up: host lifecycle and server traces

Branch `codex/rtx-server-trace` builds on DeepSeek's committed `8baea316` in an independent worktree; DeepSeek's
folder was read but not changed. [ADR 0344](../decisions/0344-debug-commands-follow-the-host-and-server-resets-stay-local.md)
records the follow-up. The user chose to keep RTX and the enhancement packages active while reducing avoidable
server-visible signals. No change to Nova Defender, the field install, the remote server or any Workshop item was
made.

### What changed

- The companion now registers its two debug commands when a listen host's local player becomes available, and
  removes the registrations when the host state is lost or the map exits. A remote client also gets no debug
  lifecycle hooks. A saved callback still refuses before reading or writing a file after host status is lost.
- `nativeloader_rtx_defaults` still resets local settings on any RTX client. It asks for the server half only in
  single-player or on the listen host; a remote player's command no longer reaches another server.
- The earlier two reload-menu changes and every enhancement package remain in the candidate.

The locally built candidate is `0.0.0-dev.20261205110035+f5928ca4`, 2,430 payload files and
3,508,047,561 bytes, SHA-256 `27d9de5e791fd50a15afeb7a6e209d2c27271f13b54aea8b488ada44577516bf`,
content digest `032f154cdbffc69c`. `tools/build_package.py` validated it with this worktree's Release `nlctl`.
The GMA and its build record are in `out/server-invisible/releases/`.

### Dedicated server, `sv_allowcslua 0`

The published main package and this candidate each joined the same disposable LAN-bound dedicated-server copy
with stock Nova Defender 1.12.0, the same gm_poolrooms and gm_construct maps, the same remaster action sequence,
and a server-provided client Lua probe. The server ran in its own console window; the client ran through
`tools/lib/hidden_desktop.py`. No Workshop subscription or steamcmd download was made. The final clean comparison
is in `out/server-invisible/{before,after}`; a focused reset-command comparison with otherwise identical actions
is preserved in `out/server-invisible/{defaults-before,defaults-after}`.

| Check | Published main | Branch candidate |
| --- | ---: | ---: |
| Nova verification completed | yes | yes |
| Nova detection log lines | 6 (`poolrtx_reload`, `cfrtx_reload`) | **0** |
| RTX verified scripts / recorded payload errors | 63 / 0 | 63 / 0 |
| Package-prefixed client commands, Poolrooms / gm_construct | 229 / 235 | 226 / 231 |
| Remote debug commands in `concommand.GetTable()` | 2 | **0** |
| Additional debug lifecycle hooks on remote client | 0 | **0** |
| Client net receiver names in the probe | 60 | 60 |
| Poolrooms / gm_construct lights before action | 116 / 107 | 116 / 107 |
| `render.GetDXLevel()` | 90 | 90 |
| Named server-side userinfo values | 10 | **10** |

The after client's new hook IDs were the Poolrooms and gm_construct reload-menu callbacks only. Both menu actions
were found and clicked, and their maps held 116 and 107 lights afterward. The focused test added a disposable server
listener for `nativeloader_rtx_defaults_server` and invoked the client's classic-settings reset at the end of the
construct sequence: **one** server invocation before, **zero** after. That reset intentionally changed the client's
saved settings, so its light counts are not used for the clean comparison.

The first round's missing userinfo check is now measured. The server's named-key probe saw nine package-specific
`FCVAR_USERINFO` values in **both** versions: `mmdhl_spawn_frozen`, `mmdhl_collide_with`,
`mmdhl_secondary_backend`, `mmdhl_npc_health`, `mmdhl_prop_collide`, `mmdhl_prop_gravity`,
`mmdhl_prop_physprop`, `advmat_backend`, and `seamless_portals_drawdistance`. `cl_playermodel` was the tenth,
the game's player-model choice. These settings support server-backed enhancement tools. This branch does not
remove them and cannot claim the server sees no RTX-related state.

The server-sent client probe also found `native-loader/status.json` and `session.json` in `DATA`, the deployed
companion add-on and a client native module in `GAME`, the verified payload record, RTX globals and the render
guard. The test used a **local package source**, so `engine.GetAddons()` did not list the RTX Workshop item; a
subscribed field client's result remains untested. A server with arbitrary client Lua can still identify active
RTX through these paths and the renderer. [The revised plan](server-invisible-plan.md) lists those residual routes.

### Hosted game and other tests

The candidate ran single-player on the hidden desktop: RTX active, zero Lua errors, sky status "physical; Remix
API ready", 116 Poolrooms lights before and after **Reload Poolrooms RTX**, companion menu present and both debug
commands registered for the host. The captured menu and after-action images are in `out/server-invisible/sp-final/sp/`.
A listen-host game with two player slots also ran RTX with zero Lua errors; with local client Lua enabled for the
test probe, both host debug commands, the sky, 116 lights and reload action were verified. Its evidence is under
`out/server-invisible/listen-final-allowlua/`. A listen-host run with client Lua disabled loaded and exited normally,
but its scratch probe could not execute, so the feature check uses the enabled local host run.

Supplementary dedicated sessions with `sv_allowcslua 1` also completed Nova verification and went from six
detection lines to zero; they are in `out/server-invisible/{before-lua1,after-lua1}`. The user's final requested
acceptance setting is `sv_allowcslua 0`, tested above.

The focused LuaJIT tests passed: 11 debug-command tests and the remote/listen/single classic-defaults command
test. `tools/test.ps1 -Config Release` passed repository conventions, then **60/63 CTests** and **2,675 Python tests
passed, 4 failed, 14 skipped** out of 2,693. The failing native cases were the unrelated deployment power-cut test and two loader-update
junction tests. On serial rerun, the power-cut case passed; both loader-update junction cases again timed out waiting
for their helper to install. Four package Python tests hit intermittent Windows access-denied errors renaming scratch
folders under this worktree's `out/tmp`; all four passed individually, one on its second isolated run. Logs:
`out/server-invisible/release-gate-final.log` and `out/server-invisible/ctest-failed-rerun.log`. No loader code was
changed for these failures.

### Limits and next step

The branch resolves the reproduced Nova false positive and one unnecessary remote server-command route, while
preserving the tested RTX sky, lights and menus. It **does not make an active RTX client invisible to arbitrary
server-provided Lua**. Nine project-specific userinfo values still reach a server, and local files, callbacks,
convars and rendering answers remain probeable. Removing the userinfo keys would require changing the server-side
protocol of the Hotloader, material editor and portal tools or losing those features on cooperating servers; the
user's instruction was to keep the enhancement packages. No claim is made about a different anti-cheat's rules,
a real remote join, native server convar queries, or a subscribed field client's add-on list.

At the user's request, the investigation of their 01:10 field session and its packed `gluapack` Lua was deferred.
The field game was read only and the packed file was copied only to this worktree's ignored `out/`; it was not
extracted or tested. The next step is the user's review of this branch and its residual visibility. No main commit,
push, merge or Workshop publication has been made.

## Join-time settings round

[ADR 0345](../decisions/0345-enhancement-settings-travel-with-actions.md) addresses the nine userinfo keys the
preceding round measured. The Model Hotloader's saved collision, freeze, secondary, NPC-health and prop choices
are now client-local. Its character spawn request carries NPC health, and Mesh Separator placement appends an
optional collision/gravity/surface tail; old clients remain accepted by a new server and old servers can ignore
the tail. The Advanced Material Editor uses its existing HELLO to select RTX rather than `advmat_backend`
userinfo. Seamless Portals' draw distance is local rendering. The package inputs were refreshed through
`tools/inputs.py import` and verified; no loader or external server code changed.

The final local GMA is `0.0.0-dev.20261205122848+ed10bdfb`, 2,430 payload files, 3,508,049,201 bytes,
SHA-256 `a0e333e83f55ec4296459a9cb73e7cae29e1990582aec120d4ca070f376490f3`, content digest
`c1b17b441eac694e`. `nlctl` validated it. The same disposable dedicated server, stock Nova Defender 1.12.0,
maps, remaster actions and named-key probe ran with **`sv_allowcslua 0`**. The baseline is the published main
package from the prior clean run; the new candidate is `out/server-invisible/after`.

| Measured surface | Published main | New candidate |
| --- | ---: | ---: |
| Nova verification | complete | complete |
| Nova detection log lines | 6 | **0** |
| Package-specific server userinfo keys, six seconds after join | **9** | **0** |
| Ordinary `cl_playermodel` key | present | present |
| Verified scripts / payload errors | 63 / 0 | 63 / 0 |
| Poolrooms / gm_construct remaster lights | 116 / 107 | 116 / 107 |
| Multiplayer `render.GetDXLevel()` | 90 | 90 |

The client probe found all nine formerly transmitted ConVars still present locally, with their `FCVAR_USERINFO`
flag **false**. On the server, named `Player:GetInfo` returned only `cl_playermodel` from the probe's list.
This is an idle join and menu/map-change test on a server without the enhancement tool's server half; a server
that intentionally installs such a tool can still receive its action message when the player uses it.

The hosted-feature fixture under `out/server-invisible/{host-sp,host-listen}` sent a local client probe to its own
server. Both a single-player game and a two-slot listen host read collision flags **7**, frozen **true**, NPC
health **125** and prop collision **all** from the client's selected local settings while the corresponding
`Player:GetInfo` value was empty. The material editor's positive HELLO had protocol **3** and selected its RTX
tool route while `advmat_backend` userinfo was empty. Both games exited normally with no Lua errors. The listen
fixture used `sv_allowcslua 1` only to run this scratch probe; the remote dedicated acceptance test above used
`0`. The Hotloader's explicit action and optional separator tail, and the editor's HELLO route, passed focused
LuaJIT tests. A later adjustment made the Static Prop tool's server click read the local host's collision, gravity
and surface choices as well; its real click path passed a LuaJIT test. The final GMA repeated the dedicated
`sv_allowcslua 0` result and the listen-host settings probe in `out/server-invisible/host-listen-final`. A
dedicated server with an **older** Hotloader has not been tested for every tool choice.

The final `out/server-invisible/after` again showed **zero** package-specific
userinfo keys, zero Nova detections, 63 scripts/0 payload errors, DX 90 and 116/107 lights. The only named
userinfo key in the server probe was the game's `cl_playermodel`. `nlctl` validated the GMA after the Static
Prop tool update.

After that final update, repo conventions and all 17 package indexes passed; **49 focused tests** across the
Hotloader, editors, server-visibility and companion suites passed. The full `tools/test.ps1 -Config Release` run
on the final source state completed **61/63 CTests**: both loader-update junction cases timed out waiting for an
unrelated helper, as in the previous run. Python ran **2,698 tests: 2,681 passed, 3 failed, 14 skipped**. The
three failed package-fixes/runtime cases each encountered intermittent `WinError 5` while renaming scratch
folders in this worktree's `out/tmp`; all three passed on isolated rerun, one on its second attempt. Log:
`out/server-invisible/release-gate-final2.log`. No loader code was changed, and the full gate did **not** pass.

This removes the measured join-time userinfo leak. It does **not** hide the active renderer, the game's chosen
player model, deployed files, client Lua callbacks, or native modules from arbitrary server-provided client Lua.
Sandbox `TOOL.ClientConVar` can create userinfo when a player uses a server-backed tool; that separate action
surface is not claimed invisible. No native server convar query or field-server anti-cheat run was made.

## Full-goal audit after the final candidate

This audit uses the user's full goal: keep RTX and the enhancement packages running while making the package
invisible both to the remote server and to Lua that server runs on the client. The local test server's client
probe ran with `sv_allowcslua 0`; its after snapshot is `out/server-invisible/after/nl_surface_gm_poolrooms_before.json`.

| Requirement | Current evidence | Verdict |
| --- | --- | --- |
| No package-specific userinfo at join | Named `Player:GetInfo` probe: nine keys before, zero after; only the game's `cl_playermodel` remained | Achieved for the measured keys and this idle join |
| No reproduced Nova false positive | Stock Nova 1.12.0: six detection log lines before, zero after, verification completed | Achieved for this version and action sequence |
| RTX and known enhancements remain active | 63 verified scripts/zero payload errors, DX answer 90, Poolrooms 116 lights, gm_construct 107 lights; hosted probes kept local Hotloader choices and the editor's RTX HELLO | Achieved in the tested maps and host modes |
| Invisible to arbitrary server-provided client Lua | The same server-provided probe listed 18 RTX-related globals, 226 package-prefixed client commands, 159 RTX-related hook IDs and 60 add-on net receivers, and found the deployed add-on and client module through `GAME` plus loader status/session files through `DATA` | **Contradicted** |
| All server traffic and native queries absent | The verified bootstrap dropped six unpooled package channels in this fixture; server-backed tool traffic and native named-ConVar queries were not measured | Unproven beyond this fixture |
| Full Release gate green | Final worktree: 61/63 CTests, 2,681 Python passes, 3 intermittent failures and 14 skips; the Python cases passed alone, the two loader-update junction cases persisted | Not achieved |

The Lua that a server runs on the client shares the client realm in which the RTX scripts install their hooks and
commands. It can also inspect the package's mounted files and the rendered output. Moving one diagnostic marker
would reduce one observation but not make that Lua unable to identify active RTX. Concealing every result while
retaining those features would require changing general API answers for that probe, and the rendered picture would
still differ. The branch therefore does **not** satisfy the full invisibility goal and must not be described as
such. A next compatibility change needs the specific field anti-cheat's detection evidence, which the user deferred
until tomorrow, or a revised acceptance boundary. No further package edit can be justified as proof of universal
invisibility from the available evidence.

The [native Lua injector feasibility review](server-invisible-injector-feasibility.md) checks the
specific request to filter what arbitrary server-provided Lua sees. It identifies the entry-point,
shared-state, file and rendered-picture limits; no injector or game code was changed for that review.

## Native origin and private-globals candidate (2026-12-05)

The user's later instruction authorizes native package code and requires server-provided Lua to receive a
different view. [ADR 0346](../decisions/0346-verified-client-lua-keeps-its-own-global-table.md) records the
first candidate: the packaged client DLL labels verified catalog execution separately from other top-level
client `RunStringEx` calls, and the verified bootstrap keeps owned global assignments in a shared private
table. This work is on `codex/rtx-server-trace`, not DeepSeek's worktree. No loader, field install, server code,
main commit, push, merge or Workshop publication was changed.

The branch GMA `0.0.0-dev.20261205202815+originprivate` is under
`out/server-invisible/releases/` (3,508,052,790 bytes; SHA-256
`bc2074f86fcf92448a4fc807e729f5a62fcc73686cf26ff0ac8e3263908d8d22`). The package builder's
`nlctl` validated its manifest. Its 72 native catalog cases and 10 bootstrap cases passed.

| Same dedicated server probe, `gm_poolrooms` at join | Previous candidate | Private-globals candidate |
| --- | ---: | ---: |
| RTX-related names in the real `_G` | 18 | **3** |
| Package-prefixed client commands | 226 | 226 |
| RTX-related hook IDs | 159 | 155 |
| Add-on net receiver names | 60 | 60 |
| Deployed add-on and module files visible | yes | yes |
| Stock Nova 1.12.0 detections | 0 | 0 |
| Poolrooms lights in client log | 116 | 116 |

The three remaining globals are `NativeLoaderDXLevel`, `RTXDebug` and `RemixConfig`, all native or prelude
exports outside the verified bootstrap's private table. On gm_construct the server probe could no longer
read `CFRTX` to count lights; the client log reported 107 lights after its action. Thus the visible-table
reduction is measured, while the known remaster behavior is supported by its own log, not by the now-hidden
table. Evidence: `out/server-invisible/origin-boundary/` (the first native-hook candidate with only the
completion record hidden) and `out/server-invisible/origin-private/` (private globals). The server console ran
minimised on the visible desktop; the client used `tools/lib/hidden_desktop.py` on the same LAN address. No
Workshop subscription or download occurred.

The same GMA ran in single-player: `NativeLoaderRTXStart()` true, the physical sky ready, the RTX Remix menu
present, **Reload Poolrooms RTX** available, and 116 lights before and after the action. The host debug report
command remained registered. The first screenshot run failed because the test Python lacked Pillow, so the
second run used a Lua-only probe without screenshots and quit normally. Its record is
`out/server-invisible/fixture-fresh/steamapps/common/client/garrysmod/data/nl_sp_privacy.json` and its session
evidence is `out/server-invisible/origin-private-sp2/`.

This candidate **does not meet the full goal**. A server-provided client probe still sees commands, hooks,
receivers, files and the three globals; the native label has not been propagated to callbacks or used to
answer those APIs differently. Its two counts prove top-level classification in the unit fixture, not
deliberate-probe resistance in a game. Outgoing net messages, Lua errors, named convar queries and other
server-visible traffic have not been exhaustively measured for this candidate. A listen-host regression
remains to run before any release decision.

The full `tools/test.ps1 -Config Release` gate ran from this worktree and returned failure. It passed 61/63
CTests; the two loader-update `junction` tests timed out waiting for their installation helper, the same
case as the previous branch candidate. Python ran 2,698 cases: 3 package-fixes scratch-folder renames hit
`WinError 5`, 3 VR image tests lacked Pillow in the gate's Python, and 56 were skipped. The three rename
cases passed together on an isolated rerun, and the three image cases passed with the already installed
Python 3.12/Pillow environment. The complete log is
`out/server-invisible/injector-feasibility/release-gate.log`. These isolated passes do not make the full gate green.

A two-slot listen-host session on the same GMA exited normally. Its own server read the saved Hotloader
collision flags 7, frozen true, NPC health 125 and prop collision `all`, plus the material editor's RTX
protocol 3 and active tool mode. Both named project userinfo fields were empty. Evidence:
`out/server-invisible/origin-private-listen/` and the fixture's `data/nl_host_probe.json`.

The stronger `AddCSLuaFile` probe under `out/server-invisible/injector-feasibility/deliberate/` demonstrates
why the private table is not a server-code isolation boundary. From `hook.GetTable()` it took the
`InitPostEntity/nativeloader_sky` and `PoolRTX_Boot` functions, called `getfenv` and followed each
environment's `__index` table. Both yielded the same private table with **44** RTX-related names,
including the hidden completion record and the sky. `file.Read("native-loader/status.json", "DATA")`
contained the package id; the probe also found the deployed add-on and module files, the DX prelude's
Lua source, shader support false, **174** command names by its own narrower prefix matcher, **287**
hook IDs and **59** net receivers. Those counts use a different predicate from the earlier surface
probe and are not a before/after reduction. This live result contradicts the user's deliberate-probe
acceptance criterion. The candidate remains isolated on its branch and is not ready for release.

### Same deliberate probe against a vanilla PoC client

The disposable client copy was returned to a vanilla state for a control run: `nlctl uninstall` removed the
journaled 2,874 package files, left one changed `materials.usda` in place as its safety rule requires, and the
two bootstrap DLLs, `native-loader` folder, changed material file and scratch listen-host add-on were moved
intact to `out/server-invisible/vanilla-baseline-backup/`. `nlctl status` then reported no deployment; the
bootstrap DLLs, RTX add-on and client module were absent from the game root. The same dedicated server copy,
Nova 1.12.0 and `AddCSLuaFile` probe were used; the vanilla client ran through the hidden desktop and quit
normally. The short deliberate-probe runs ended before Nova's verification completed, so their zero
detection lines are **not** a completed Nova comparison. The earlier longer Nova run above remains the
verification evidence.

| Deliberate client probe | RTX candidate | Vanilla control |
| --- | ---: | ---: |
| RTX-matching command names | 174 | 0 |
| RTX-matching hook IDs | 287 | 0 |
| RTX-matching net receivers | 59 | 0 |
| RTX-matching names in registry `_G` | 8 | 0 |
| RTX names reachable through an owned callback's environment | 44 | no owned callback |
| Package add-on / module / loader status file exists | yes / yes / yes | no / no / no |
| Loader status file contains the package id | yes | no status file |
| `render.GetDXLevel()` | 90 | 95 |
| `render.GetDXLevel` source kind | Lua, RTX prelude | native C |
| `render.SupportsPixelShaders_2_0()` | false | true |

The probe's `hook.Call` source was the game's hook library in both runs; `hook.Add` pointed to Nova's
shared initializer in both. The 14 differing result fields are recorded exactly in
`out/server-invisible/injector-feasibility/vanilla-vs-rtx.json`, with raw results under its `deliberate/`
and `vanilla/` folders. This control shows that the candidate's remaining positives are attributable to
the RTX setup in this fixture, while two hook-function provenance checks were common to both.

## Experimental private commands (2026-12-05)

The next package-only candidate retains the native origin hook and verified private globals, then keeps
the verified Lua scripts' `concommand.Add` callbacks in their shared environment instead of the engine's
public command table on another player's server. Owned `RunConsoleCommand` and `concommand.GetTable` calls
can still reach them; unrelated calls delegate to the engine. The test GMA
`0.0.0-dev.20261205210102+privatecommands` is under `out/server-invisible/releases/`, 3,508,054,840 bytes,
SHA-256 `e75129a1163fd71bbc9d2442356f6558365b02705a59466e9be783e760364316`. Its manifest validated;
10 focused bootstrap tests passed. This candidate remains on `codex/rtx-server-trace` and was not published.

| Same long dedicated run and public client probe | Private globals | Private commands |
| --- | ---: | ---: |
| Package-prefixed public commands, Poolrooms / gm_construct | 226 / 231 | **0 / 0** |
| RTX-related public globals | 3 | 3 |
| Related public hook IDs, Poolrooms / gm_construct | 155 / 160 | 155 / 160 |
| Add-on net receiver names | 60 | 60 |
| Deployed add-on and module files | visible | visible |
| Stock Nova 1.12.0 verification / detections | finished / 0 | finished / 0 |
| Remaster lights reported in the client log | 116 / 107 created | 116 / 107 created |

The RTX menu reload option was present on both maps; the Poolrooms client log reported 116 lights on both
sides of its click, and gm_construct reported 107 created lights. A single-player test of this GMA kept
`NativeLoaderRTXStart()` true, the physical sky, the menu, **Reload Poolrooms RTX**, 116 lights before and
after and the host debug report command. The two-slot listen host still read collision flags 7, frozen
true, NPC health 125, prop collision `all` and RTX material-editor protocol 3, while its project userinfo
fields were empty. Raw evidence: `out/server-invisible/{privatecommands,privatecommands-sp,privatecommands-listen}`.

The deliberate probe under `out/server-invisible/injector-feasibility/command-escape/` found **zero**
public command names but recovered **174** private names through each owned callback's `getfenv` table;
`debug.getupvalue` on the scoped `concommand.Add` function reached the same table. Its predicate is
narrower than the 226-name public inventory, so those numbers must not be compared as counts of the same
set. It also saw 44 private RTX globals, 287 related hook IDs, 59 net receivers, package files and the
DX prelude. In that run `hook.Add`'s Lua source was the RTX render guard; earlier runs saw Nova's wrapper.
This order-dependent observation is another reason not to claim an integrity-safe detour.

The private-command candidate **fails** the user's deliberate-probe requirement: it removes actual public
registrations, but the server script can still enumerate the private callbacks and identify RTX by many
independent routes. No complete outgoing-traffic audit was run after this change. The exact-source
`tools/test.ps1 -Config Release` gate returned failure: 61/63 CTests, the two earlier loader-update
`junction` installation timeouts; Python 2,698 cases with four `WinError 5` scratch-folder rename
failures, three missing-Pillow errors and 56 skips. All four rename cases passed together under the
gate's Python on isolated rerun; all three image cases passed with the installed Python 3.12/Pillow
environment. The full gate is still **not green**. Log:
`out/server-invisible/injector-feasibility/release-gate-privatecommands.log`. The candidate GMA passed
`nlctl verify` (2,431 archive files). A later candidate must test
normal package controls beyond the two remaster actions before treating this command adapter as safe.

## Verified remote net silence candidate (2026-12-05)

The user's zero-traffic requirement exposed a gap in the verified bootstrap: its scoped `net` used to
forward an owned message when the remote server pooled its channel. [ADR 0347](../decisions/0347-verified-remote-lua-sends-no-project-net-messages.md)
changes the packaged client module's embedded bootstrap to suppress every owned client-to-server
message on this forced remote path, whether or not pooled. It leaves the global `net` used by
server-delivered Lua alone and keeps normal single-player/listen-host loading.

The candidate GMA `0.0.0-dev.20261205214644+silentsends` is under `out/server-invisible/releases/`,
3,508,055,348 bytes, SHA-256 `b10c68bfc31998a265739f443a540c00607f263ee47f3ee129241202d006a98b`.
The package builder validated its manifest and `nlctl verify` checked 2,431 archive files. Ten
bootstrap tests pass, including registered and late-registered channels and unchanged global net.

The disposable dedicated server pooled four project names on both maps and logged each received
GMod Lua net header and the four matching receivers. The client ran on the hidden desktop, the
server in a minimised visible-desktop console on the LAN address, with stock Nova 1.12.0,
`sv_allowcslua 0` and the same join, RTX menu action and map-change sequence.

| Received project net message | Prior candidate, Poolrooms / gm_construct | Silent-send candidate |
| --- | ---: | ---: |
| `mmdhl_install_status` | 5 / 5 | 0 / 0 |
| `AdvMat.Request` | 2 / 2 | 0 / 0 |
| `AdvMat.RTX.Hello` | 1 / 2 | 0 / 0 |
| `nlglass_sync` | 1 / 1 | 0 / 0 |
| **Total project messages** | **9 / 10** | **0 / 0** |

Both long runs completed Nova verification with zero detections. The after client's log reported
Poolrooms 116 and gm_construct 107 created lights. The named userinfo probe saw only stock
`cl_playermodel`; no client Lua error reached the server recorder. It logged no package-origin
command name in the fixed actions. The deliberate server-sent client probe from the earlier section
would still identify RTX through hooks, callback environments, receivers, files and rendering; net
silence does not establish full invisibility. Raw before/after evidence:
`out/server-invisible/{traffic-pooled-before,traffic-pooled-after}/`.

A second long run with `sv_allowcslua 1` also showed 0/0 project receives on these pooled channels
and completed Nova verification, but its client surface still showed the verified bootstrap's
private globals and commands. That fixture did not exercise a distinct normal-loading route.
Evidence: `out/server-invisible/traffic-pooled-after-lua1/`. Single-player on the after GMA kept RTX,
the physical sky, the RTX menu, 116 Poolrooms lights before and after reload, and its host debug
command (`out/server-invisible/silentsends-sp/`). A two-slot listen host kept its tested Hotloader
and material-editor settings, with project userinfo empty (`out/server-invisible/silentsends-listen/`).

The server recorder covers GMod Lua net headers, not all engine packets, native server convar queries,
or every feature action. Remote server-backed tools that require the suppressed channels will not
work through this verified path. The user's universal zero-traffic and arbitrary-probe goals remain
open. The exact-source `tools/test.ps1 -Config Release` gate returned failure: 61/63 CTests,
the same two loader-update `junction` timeouts; Python ran 2,700 cases with three missing-Pillow
errors, 56 skips and no other failure. The three image cases passed with Python 3.12/Pillow on
isolated rerun. Log: `out/server-invisible/injector-feasibility/release-gate-silentsends.log`.
The full gate is not green.

The first candidate packaging attempts failed with transient Windows `WinError 5` while renaming
completed partial runtime/fixes folders, including at a fresh output path. The packaging helper
`package_runtime.replace_folder`, shared with the fixes packager, now retries this specific denial
and restores an earlier folder after a persistent failure. Two focused durability tests passed;
the GMA above was built using previously validated unchanged parts plus the new fixes part, entirely
under this worktree's `out/`. The full Python gate then had no scratch-rename failures. No loader,
field install, main commit, push, merge or Workshop item changed.

### Short-worktree Release gate follow-up

The same source commit `8ef31d36` was checked out on `codex/rtx-server-si` under
`out/worktrees/si`, the short in-repository worktree requested for this task. Local Git LFS objects
populated the package inputs without a network fetch. Both loader-update junction CTests passed
individually through `tools/lib/hidden_desktop.py` in about 53 seconds each. Then the full
`tools/test.ps1 -Config Release` gate ran there with the already installed Python 3.12/Pillow:
**63/63 CTests passed**, and **2,700 Python tests passed with 15 skips**; the log ended
`All checks passed.` Evidence: `out/server-invisible/release-gate-short.log`.

This is a green Release gate for the candidate source in the short worktree. The earlier long
worktree's two junction timeouts and missing-Pillow errors remain real results for that environment;
the short location and Python interpreter changed, so this comparison does not isolate which
environment detail caused each timeout. The current candidate GMA was copied into this worktree's
`out/server-invisible/releases/` and its SHA-256 matched the value above. Selected raw game and
server traffic evidence was copied into this worktree's `out/server-invisible/` as well. No package
or server probe was rerun solely because the checkout path changed. The green gate does **not**
change the full-goal verdict: deliberate server-provided client Lua can still recover private RTX
tables and inspect callbacks, hooks, receivers, files and renderer answers.

An exact-candidate deliberate-probe run was made against the silent-send GMA after the gate. The
server's `AddCSLuaFile` script still recovered **44** private RTX names and **174** private command
names through `getfenv` and `debug.getupvalue` on owned hook callbacks. It listed **287** related
hook IDs and **59** net receivers, found the add-on/module/status files, and identified the DX
prelude as Lua with shader support false. GMod's public command table remained empty for the
package names. The client exited normally; evidence was copied into this short worktree at
`out/server-invisible/injector-feasibility/deliberate-silentsends/`. This is direct contradictory
evidence for the requested “server-sent probe finds nothing” result on the current candidate.

### Full-goal audit of the silent-send candidate

| User requirement | Current evidence | Verdict |
| --- | --- | --- |
| DLL distinguishes server code from local RTX | The packaged module labels verified catalog `RunStringEx` calls; later hook, timer, net and dynamically compiled callbacks do not carry an authenticated origin | Partial |
| Server-sent probe finds no RTX contents, commands or globals | Exact-candidate probe recovered 44 private RTX names and 174 private commands, and found deployed add-on/module/status files | **Contradicted** |
| Native/API integrity and rendering probes look vanilla | `hook.Add` was the RTX guard's Lua wrapper in the exact probe; `render.GetDXLevel` was a Lua prelude at 90 with shader support false, against a native function at 95 and shader support true in the vanilla control | **Contradicted** |
| Hooks, receivers, timers and dynamic code leave no trace | Exact probe listed 287 related hooks and 59 net receivers; its `CompileString` check and timer inventory do not cover every execution path | **Contradicted** for hooks/receivers; incomplete for the rest |
| Server receives no package userinfo, net, commands, errors or file requests | Four deliberately pooled project channels fell from 9/10 receives to 0/0 on the tested `sv_allowcslua 0` maps. Named project userinfo and client Lua errors were absent. Nova's command log contained only stock and test-probe actions; raw engine packets, native convar queries, other actions and another normal-loading route remain unmeasured | Partial |
| Local RTX and enhancements retain every feature | Single-player sky/menu/reload and 116 lights, both remasters' dedicated lights, and listen-host Hotloader/material-editor settings passed; other enhancement actions were not exercised | Partial |
| Build and game/dedicated tests | Short worktree Release gate 63/63 CTests and 2,700 Python tests with 15 skips; PoC single-player/listen and disposable dedicated runs recorded | Achieved for the named tests |

The full invisibility objective is **not achieved**. A future candidate must make the deliberately
probing server's observations match the vanilla control across these independent surfaces while
preserving the tested client behavior, then broaden the feature and traffic checks. A green build
gate or a zero count on four pooled channels cannot substitute for that result.

## Verified remote client receivers candidate (2026-12-05)

The next package candidate keeps valid `net.Receive` callbacks from verified RTX scripts out of
GMod's shared client receiver table on another player's server. The global receiver API used by
server-delivered Lua is unchanged; invalid owned registrations still use its original error path.
Single-player and listen hosts retain normal add-on loading and their server-backed receivers.
[ADR 0348](../decisions/0348-verified-remote-lua-registers-no-client-net-receivers.md) records the
trade-off: matching remote server responses no longer reach these enhancement callbacks.

The GMA `0.0.0-dev.20261205223933+noreceivers` under `out/server-invisible/releases/` is
3,508,055,348 bytes, SHA-256 `acbdd4e979c70c56279d53f6ffefd9309f65ab84baef4616dd48e1fae6ba7269`.
`nlctl verify` checked 2,431 archive files. All ten bootstrap LuaJIT cases passed, including
owned receiver suppression and unchanged global receiver behavior.

| Same dedicated server and actions | Silent sends | No owned receivers |
| --- | ---: | ---: |
| Package-related names in public `net.Receivers`, Poolrooms / gm_construct | 60 / 60 | **0 / 0** |
| Package-prefixed public commands | 0 / 0 | 0 / 0 |
| RTX-related public globals | 3 / 3 | 3 / 3 |
| Four pooled project channels received | 0 / 0 | 0 / 0 |
| Stock Nova verification / detections | finished / 0 | finished / 0 |
| Remaster lights in client log | 116 / 107 created | 116 / 107 created |

The client ran on the hidden desktop and the LAN-bound disposable server in a minimised visible
console. Raw after evidence: `out/server-invisible/netreceivers-after/`; before evidence is
`out/server-invisible/traffic-pooled-after/`. A single-player run kept RTX started, the physical
sky, the companion menu, the Poolrooms reload and 116 lights before and after. A two-slot listen
host kept the tested Hotloader and material-editor settings with project userinfo empty. Evidence:
`out/server-invisible/{netreceivers-sp,netreceivers-listen}`.

The exact-candidate deliberate `AddCSLuaFile` probe found **zero** package net receiver names, but
still recovered 44 private RTX names and 174 private command names through owned hook callbacks,
listed 288 related hook IDs, and found deployed package files and the Lua DX prelude. Evidence:
`out/server-invisible/injector-feasibility/deliberate-noreceivers/`. This candidate still
**fails** the user's arbitrary-probe acceptance test. The exact-source
`tools/test.ps1 -Config Release` gate passed in the short worktree with Python 3.12/Pillow:
**63/63 CTests** and **2,700 Python tests with 15 skips**, `All checks passed`
(`out/server-invisible/release-gate-noreceivers.log`). Other remote enhancement actions remain
untested. No main commit, push, merge, Workshop publication, field install
or DeepSeek worktree was changed.

## Optional RTX debug transport candidate (2026-12-05)

The next package candidate excludes the `rtx_debug` add-on Lua from the verified remote catalog.
That optional autorun loads the native RTXDebug API and creates request/result folders; local
single-player and listen-host games still load it through GMod's normal add-on path.
[ADR 0349](../decisions/0349-optional-rtx-debug-transport-stays-off-other-servers.md) records the
scope and trade-off. The GMA `0.0.0-dev.20261205230332+nodebug` under
`out/server-invisible/releases/` is 3,508,055,344 bytes, SHA-256
`bcb567ba9a799dfa57c1aadbc1197fabac99f72440be4cc9eb600d527a4c73fd`;
`nlctl verify` checked 2,431 archive files. The native catalog's 72 focused cases passed.

| Same dedicated server/client probe | No owned receivers | No remote debug transport |
| --- | ---: | ---: |
| RTX-related public globals, Poolrooms / gm_construct | 3 / 3 | **2 / 2** |
| `RTXDebug` public global | present | absent |
| Related public hooks, Poolrooms / gm_construct | 155 / 161 | 154 / 160 |
| Package-prefixed public commands | 0 / 0 | 0 / 0 |
| Package net receivers | 0 / 0 | 0 / 0 |
| Four pooled project channels received | 0 / 0 | 0 / 0 |
| Stock Nova verification / detections | finished / 0 | finished / 0 |
| Remaster lights in client log | 116 / 107 created | 116 / 107 created |

The client ran through the hidden desktop against the same LAN-bound disposable server, with its
console minimised on the visible desktop. Raw after evidence is `out/server-invisible/nodebug-after/`;
before is `out/server-invisible/netreceivers-after/`. Single-player kept `RTXDebug.Status()` and its
rendering API, RTX started, physical sky, companion menu, Poolrooms reload and 116 lights before
and after. A two-slot listen host also kept RTXDebug and read its saved Hotloader/material-editor
settings, with project userinfo fields empty. Evidence:
`out/server-invisible/{nodebug-sp,nodebug-listen}/`.

The exact-candidate deliberate server-sent Lua probe found the real registry's RTX-name count
down by one, to seven; it still recovered 44 private RTX names and 174 private commands through
owned hook callbacks, listed 286 related hook IDs, and found the deployed package files and Lua
DX prelude. Evidence: `out/server-invisible/injector-feasibility/deliberate-nodebug/`. The debug
add-on's files remain deployed, so this is **not** full server invisibility. The exact-source
`tools/test.ps1 -Config Release` gate passed in the short worktree
with Python 3.12/Pillow: **63/63 CTests**, **2,700 Python tests with 15 skips**, `All checks passed`
(`out/server-invisible/release-gate-nodebug.log`). Broader enhancement actions and a separate
normal-loading remote route remain to test.
No main, push, merge, Workshop, field install or DeepSeek worktree change was made.

### Full-goal audit after the optional-debug candidate

The current source and exact candidate GMA pass the Release gate and the tested game sessions, but
they do not meet the user's stated end state. The comparison is against the same deliberate
`AddCSLuaFile` probe on a vanilla PoC client, which found zero RTX-matching commands, hooks,
receivers, registry names and files and a native `render.GetDXLevel`.

| Requirement | Current evidence | Verdict |
| --- | --- | --- |
| Server-sent Lua sees no RTX contents, commands or globals | Public package commands and receivers are zero; `getfenv`/`debug.getupvalue` on owned hooks still recover 44 private RTX names and 174 private commands, and the real registry has seven RTX names | **Contradicted** |
| Hook, detour and integrity probes look vanilla | The current probe lists 286 related hook IDs. `hook.Add`'s source varies with the guard/Nova wrapper order; a server can inspect the actual callback functions | **Contradicted** |
| Rendering and native API probes look vanilla | `render.GetDXLevel` is a Lua prelude, shader support is false under RTX, and `RemixConfig` is a needed native API; the vanilla control had a native DX function and shader support true. The 90/95 DX values were taken with different launch settings and are not a matched numeric comparison | **Contradicted** |
| File and Workshop probes find no package | The candidate still deploys the RTX add-on/module/status files, and a server-sent script read the package id from the status file | **Contradicted** |
| Server receives no package traffic | Four deliberately pooled project net channels received 0/0 messages in the fixed `sv_allowcslua 0` sequence, named project userinfo was empty and no client Lua error reached the server; other feature actions, all engine packets and native named-convar queries were not exhausted | Partial |
| RTX and every enhancement remain available locally | The tested sky, remaster lights, menus, RTXDebug and listen-host settings passed; the rest of the enhancement feature matrix was not exercised | Partial |
| Full Release and coordinated PoC/dedicated tests | 63/63 CTests, 2,700 Python tests with 15 skips, and the named game/server sessions passed | Achieved for the named checks |

The native `RunStringEx` hook identifies verified package execution only while that call is on
the stack. It does not authenticate later server-provided hook/timer/net callbacks or dynamically
compiled code. The supported `CreateLuaInterface(CLIENT, …)` API was checked in the PoC
`lua_shared.dll` and writes the same client-state slot the engine reads; a second call would replace
the real state rather than create a safe shadow. Moving individual names into private Lua tables
did not isolate them because the server's code can reach owned callbacks and their environments.
Even after removing those names, the active renderer, deployed files and actual hook behavior
remain separate observations. Further finite masking of known probe names can reduce false
positives but cannot verify the requested universal “probe functions normally and finds nothing”
claim while the same client keeps these RTX features active. A bounded detector/acceptance scope or
server cooperation is needed before a complete result can be specified and proved.

## Second CLIENT interface feasibility gate (2026-12-05)

The user chose an experimental second CLIENT interface for server-delivered Lua, with a disconnect
on unsupported paths and a hard stop if source attribution or safe coexistence could not be proved.
This was a **PoC-only package-binary experiment** on `codex/rtx-server-si`. It did not change the
loader, Steam depot files, the field install, `main`, Workshop or the other agent's worktree. The
test source patch was saved under `out/server-invisible/shadow-spike/spike.patch` and then removed
from the branch; the package's normal candidate remains unchanged.
The first test GMA had been refreshed from the recorded binary rather than the changed build;
that launch is excluded. The subsequent GMAs used an explicit native overlay and were hash-matched
to their deployed PoC DLLs.

The test module used the menu realm to retain an early `CreateLuaInterface(CLIENT, false)` result.
The engine then created its real client and replaced the manager slot. The retained state was
initialized and closed while the real one stayed in that slot. These runs used
`tools/lib/hidden_desktop.py` and the local PoC install, with all evidence under
`out/server-invisible/shadow-spike/`:

| PoC run | Result |
| --- | --- |
| `session2` | The early state and later real-pointer replacement were logged; `Init(nullptr, false)` crashed before returning (`0xC0000409`). |
| `session3` | With the real game callback, the retained state ran a script; its marker was absent from real `_G`, closing it kept the real pointer, and the game quit normally with **0 Lua errors**. |
| `session4` | The same basic coexistence passed with **0 Lua errors**, but `CLIENT`, `hook`, `render`, `file`, `net`, `LocalPlayer` and `GAMEMODE` were all nil in the retained state. |
| `session5` | The PoC `client.dll` library registrar returned after receiving the retained state, but those APIs remained nil and the real client logged **68 Lua errors**. The otherwise matched `session4` logged zero. |
| `restore-run` | Reinstalled the previous `0.0.0-dev.20261205230332+nodebug` GMA; map loaded, normal exit `0x00000000`, **0 Lua errors**. |

The 68 errors included 51 missing `file.Read` calls, two missing `util.StringToType`, three
missing `cam.Start2D`, and one missing `cookie.Begin`; the remaining errors are in `session5`'s
client log. Static `client.dll` analysis explains the risk: one Lua-library entry point accepts an
interface, while the metatable/class initializer uses a process-wide real CLIENT pointer.
[ADR 0350](../decisions/0350-second-client-interface-fails-the-poc-isolation-gate.md) records the
native evidence and the stop decision. A second bare Lua interface is possible, but the tested
package-binary route did not make it a safe, functioning GMod client realm.

The temporary top-level trace recorded **819** `external_client` `RunStringEx` calls in the
single-player `session4`, including stock and local add-on Lua, and two verified-package calls.
That label is not proof of server origin; the trace neither authenticated downloaded bytes nor
followed later hook, timer or net callbacks. Because the safe-state gate failed, no server Lua was
rerouted and the proposed dedicated Nova, deliberate client-Lua and protocol after-tests were not
run. The earlier `nodebug` candidate's green Release gate and Nova results still apply only to
that unchanged candidate, not to this rejected isolation design.

## Same-state result-filter provenance gate (2026-12-05)

The user chose filtering **only proven server Lua** in the real CLIENT interface. Unknown origin
would disconnect; local Lua must keep its real view. Before altering any answer, a test-only
`gmsv_nlrtxclient` DLL logged `ILuaShared::LoadFile` flags, path and content SHA-256, plus
`RunStringEx` chunk hashes and immediate native callers. The source diff is saved as
`out/server-invisible/provenance/origin-probe.patch`; the candidate GMAs are in
`out/server-invisible/releases/`. No filtering or disconnect logic was installed.

| Controlled PoC evidence | Observation |
| --- | --- |
| Single-player `sp/` | Map loaded, normal exit, **0 Lua errors**. Of 3,340 `LoadFile` calls, **1,274** used its datatable branch without a remote server. The flag alone is not an origin tag. |
| Dedicated `sv_allowcslua 0`, `mp/` | The server add-on's client file hash matched its executed chunk. The `SendLua` text matched a `LuaCmd` chunk hash; its net payload printed after `CompileString`, with **no** matching `RunStringEx` record. Normal exit, **0 Lua errors**. |
| Dedicated `sv_allowcslua 1`, `mp-root/` and `mp-lua1c-query/` | Server add-on and root files appeared as `!addons/...` and `!lua/...`; a local file explicitly included through client Lua appeared as `addons/...` without `!`. The local file did not autorun. Client `sv_allowcslua` was 1 and `include` succeeded even though `file.Exists(..., "LUA")` returned false, so that API was not a reliable local-file inventory. |
| Caller check `mp-caller/` | The server's `SendLua` and local `lua_run_cl` console chunks both reached the observed `lua_shared.dll` caller of `LuaCmd`. A locally invoked `RunString(..., "LuaCmd")` used a different caller, proving the chunk name alone says nothing about authorship. Normal exit, **0 Lua errors**. |

The shipped PoC `client.dll` has one `LuaCmd` handler whose own failure text names
`SendLua/BroadcastLua/lua_run_cl`; its network dispatcher calls that handler for one message
case. Static evidence is REA `ev_1d4a756abfbb2227cc941580cdb9451deed639521101268b53de30a3d95170c6`
and `ev_8eca4f60e497471a12419ca92f7299c567a4fc61ef170b6a8942c09f715a2e1e`.
The `lua_shared.dll` datatable-return branch prepends `!` to a path (REA
`ev_8ec9ed76b53e978415f70042eb0d320fd0879c2652b893fc3e326493cf57e522`).
That supports the controlled downloaded-file distinction, but neither `LuaCmd` nor the
current `RunStringEx` hook authenticates all code the server can cause to run, and delayed
callback lineage was not measured. The provenance gate therefore **failed**. Per the plan,
the result-filter phase and its deliberate-probe/Nova protocol after-tests were not run.

The diagnostic source was restored, `out/inputs/fixes` was unpacked from tracked inputs,
and the earlier `0.0.0-dev.20261205230332+nodebug` GMA was reinstalled in the shared PoC.
Its final hidden-desktop `restore-shared-run/` loaded `gm_construct`, exited `0x00000000`, and
had **0 Lua errors**. A separate copied-client fixture timed out at 180 seconds without a map
and is not counted as baseline game evidence. A one-line local control add-on remains under
`<PoC install>/garrysmod/addons/nl_local_origin/`: automatic approval review rejected both
recursive and single-file removal as “blocked by policy.” It printed once in the restored
single-player run and raised no Lua error; no alternate deletion route was used. The field
install, `main`, Workshop and DeepSeek worktree were untouched. [ADR 0351](../decisions/0351-server-lua-result-filter-fails-origin-gate.md)
records the stop decision.

## Same-state filter live-hook gate (2026-12-05)

After the user chose to filter all inbound `LuaCmd`, a new **test-only** candidate used the
existing CLIENT interface. It matched checked `LoadFile` content/path records to
`RunStringEx`, marked server datatable files and inbound `LuaCmd`, and ran server add-on files
through a package-supplied environment. Its wrappers carried that environment through the
fixture's delayed timer, net callback and net-compiled code. The source lived only in the branch
during the PoC: the final patch and embedded Lua are preserved in
`out/server-invisible/provenance/{filter-progress.patch,filter-source/}` and then removed from
tracked source.

| Gate | Observed result |
| --- | --- |
| Native/package | The focused client suite passed **74/74** cases; the diagnostic GMA passed `nlctl` verification. |
| Origin control | Single-player: **819** local-file and zero server-file/`LuaCmd` runs. Dedicated Nova fixture: **392** server-file, one inbound-`LuaCmd`, zero local-file runs; the fixture's timer, net callback and compiled net payload kept the server environment. |
| Direct server Lua probe | Related hook IDs **233 → 0**; tested add-on/module/status files and registry RTX names became absent, with a C-shaped DX answer and shader-support answer. The game exited normally with zero Lua errors. |
| Escape probes | The first filter leaked real hooks/globals through metatables and files through `file.Open`/`Size`/`IsDir`; LuaJIT exposed its wrapper. Later test builds closed those **named** routes. |
| Function integrity | Native clones of stock `hook.GetTable` and `debug.getregistry` had identical dump bytes and source metadata and used filtered backing tables. |
| Live-table behavior | On the same GMA, server, map and probe, `hook_capture_live` and `hook_view_live` were **true without filtering, false with filtering** after the script called `hook.Add`. Both views returned the same table reference, but the filtered one did not gain the new hook. |

The live-table result contradicts the required “server Lua runs normally and sees a vanilla-like
view.” It is independent of RTX names: a server script can detect the altered semantics with
its own hook. The test view was a snapshot with heuristic ownership words, so the earlier clean
fields did not prove full invisibility either. [ADR 0352](../decisions/0352-same-state-filter-fails-live-hook-semantics.md)
records the stop decision. No result filter or disconnect rule shipped; the full Release gate,
matched vanilla probe round, listen-host matrix and broad protocol after-test were not run for
the rejected experiment.

The source and `out/inputs/fixes` were restored from the branch's tracked inputs. The prior
`0.0.0-dev.20261205230332+nodebug` GMA was reinstalled in the shared PoC and passed a hidden-desktop
`gm_construct` run: map loaded, normal exit `0x00000000`, **zero Lua errors**. The inert local
control under `<PoC install>/garrysmod/addons/nl_local_origin/` still awaits manual removal after
automatic approval review blocked both deletion attempts as “blocked by policy” (ADR 0351).
The field install, DeepSeek worktree, `main` and Workshop were untouched.

## Filtered hook view guard-source gate (2026-12-05)

A further PoC-only same-state view used a native journal-owned path index, a shared environment for server-delivered Lua and all inbound `LuaCmd`, and a private hook table for verified RTX callbacks. It kept the public `hook.GetTable()` live. The focused native suite passed **75/75** and the diagnostic package passed `nlctl` verification. The remote client joined the LAN-bound Nova fixture, exited normally with **zero Lua errors**, and Nova authenticated. Earlier controlled single-player and listen-host runs retained the tested sky, menu and debug tables, and the matched remote light count was 137; those checks did not establish continuing hook dispatch.

| Server-delivered probe | Filter off | Filter on |
| --- | --- | --- |
| Tested RTX files, registry names, related public hook IDs | Present | Absent; related IDs **0** |
| `package.loaded == debug.getregistry()._LOADED` | True | Initially false, then true after a test-only alias fix |
| Bounded graph walk | RTX guard and prelude sources found | After the alias fix, **1** guard callback source found among 1,000 visited values |
| `debug.getinfo(hook.Add).source` | Package guard source | Package guard source |
| Synthetic private hook at startup / after server load | `private-ok` / `private-ok` | `private-ok` / **nil** |

The final walk reached the guard's `NeedsDepthPass_Bokeh` wrapper through `hook.Call`'s `Hooks` upvalue. The direct `hook.Add` source was also package-identifying. The filtered view cloned stock `hook.Call` before the verified bootstrap installed its private router, so its later **nil** answer shows the private event was absent from that server-facing view. In the matched unfiltered run the late call returned `private-ok`, confirming the real router was still active there. The filtered result alone does not establish whether the engine's router remained active in that run. The bounded walk's earlier zero-hit run was not evidence of invisibility, and the diagnostic origin marker was visible as well. The filter remains rejected: no fail-closed disconnect, matched vanilla control, DLib/ULib matrix, full Release gate or broad protocol comparison was attempted on a candidate that already failed this visibility gate. [ADR 0353](../decisions/0353-filtered-hook-view-leaks-guard-source.md) records the decision.

The evidence is `out/server-invisible/provenance/{walk-mp,walk-unfiltered,loaded-mp,loadedalias-mp,late-mp,late-control-mp}/`, the corresponding dedicated server logs, and the archived source under `private-late-source/`. The GMAs are under `out/server-invisible/releases/`. Tracked experimental edits were restored. Automatic approval review rejected removing eight untracked experimental source files from `loader/client/`; they remain unbuilt because the restored CMake list does not include them. `tools/check_repo.py` reports five problems while they remain. The shared PoC was put back on `0.0.0-dev.20261205230332+nodebug`; the final hidden-desktop `gm_construct` restore run loaded the map, exited `0x00000000`, and reported **zero Lua errors**. The field install, `main`, Workshop and DeepSeek worktree were untouched.

## Same-state DLib and ULib compatibility gate (2026-12-05)

The next PoC-only package DLL expanded the existing CLIENT-interface view. It used the journal to answer owned file and binary-module queries, tracked exact convars created by verified Lua, kept separate live hook and cvar callback tables for server Lua, and registered 100 real carrier hooks for verified RTX callbacks. It captured stock render APIs before the verified guard installed its detours, repaired module-table self-references, and made `package.seeall` and `module()` stay inside the server view. The direct probe found zero related public hook IDs or command names, five tested package convars were absent while `cl_playermodel` remained readable, four owned module names behaved like a missing control, and a bounded after-map walk found no RTX names in its 1,718 visited values on the stock Nova fixture. These are **selected tests**, not proof of arbitrary invisibility; a diagnostic origin marker remained visible and no unsupported-path disconnect was implemented.

A controlled include then returned four Lua values, including a nil second value and the server-origin marker. The native observer preserved those values when `RunStringEx` requested returns. This brought DLib and ULib's server-sent included files into the view, exposing its compatibility limit. The client and server used the same LAN address, map, probe and PoC install. The server ran headless outside the hidden desktop; the client and game test windows ran through `tools/lib/hidden_desktop.py`. The extra libraries were unchanged source copies under `out/server-invisible/fixtures/`: [DLib](https://github.com/DBotThePony/DLib) at `4e3d9871` (MIT) and [ULib](https://github.com/TeamUlysses/ulib) at `147657e3` (CC BY-NC-SA 3.0). No Workshop subscription or steamcmd download was made.

| Dedicated server add-on | Loader-off control: public `Think` calls | Filtered RTX: public `Think` calls | Filtered included-file errors trapped by the view | Game-reported Lua errors, both |
| --- | ---: | ---: | ---: | ---: |
| DLib only | **3,728** | **0** | **7** | **0** |
| ULib only | **3,828** | **0** | **1** | **0** |

In both filtered sessions the server probe could still find its `InitPostEntity` callback in the view, but it did not run. The engine's carrier kept some verified RTX callbacks running while DLib/ULib registered client callbacks in their own server-view hook lists. DLib's trapped includes lacked `split`, `trim` and `formatname` extensions; ULib's error was “cannot change a protected metatable”. The corresponding loader-off runs executed `InitPostEntity` and had no Lua errors. The filter's protected call swallowed the included-file errors, so the zero game Lua-error count was misleading. Nova authenticated and logged no player warning in the inspected sessions; that did not detect the lost callback behavior. [ADR 0354](../decisions/0354-same-state-view-breaks-server-hook-libraries.md) rejects this experiment.

Other controls and limits: single-player and a two-slot listen host retained RTX start, sky, Remix configuration and debug tables with zero Lua errors; the listen-host console probe ran only after `sv_allowcslua 1` was set **after** map load. A `sv_allowcslua 1` dedicated join passed the selected probes in this fixture, but a server distributing its own RTX add-on was not tested. The loader-off control used the system D3D9 DLL but retained deployed package files, so it is not a true vanilla file-system baseline. The no-loader PoC exited `0x00000000` before a console or map; the user chose to keep field-game windows open and use the labeled loader-off control. One diagnostic remote run ended with `0xC0000409` before its after-map probe; a retry with markers passed, so its cause is unproved. Broad server protocol traffic, raw engine packets, pixels, timing, every enhancement, DLib/ULib recovery, and fail-closed behavior were not verified. The exact-source full Release gate was not run after this failed compatibility gate. The last candidate GMA passed `nlctl`, and the focused native client suite passed **75/75** through the hidden desktop.

Evidence is under `out/server-invisible/provenance/`: `includes2-mp/`, `dlib-loaderoff/`, `ulib-mp/`, `ulib-loaderoff/`, their dedicated-server logs and origin traces, the source snapshot `hook-libs-source/tracked.patch`, and the PoC-only fixture scripts beside their `.md` files. Candidate GMAs are under `out/server-invisible/releases/`. Tracked experimental source was restored. Automatic approval review had rejected removal of eight untracked experimental source files as “blocked by policy”; the restored CMake list does not build them, but `tools/check_repo.py` still cannot pass with them present. The shared PoC was restored to the previous `0.0.0-dev.20261205230332+nodebug` GMA and loaded `gm_construct` with exit `0x00000000` and zero Lua errors. The field install, DeepSeek worktree, `main` and Workshop were untouched.

## Field-build same-interface filter gate (2026-12-06)

The next diagnostic module built on the earlier private hook carrier and DLib/ULib bridge. This round used a byte-verified copy of the **field game's depot build** under `out/server-invisible/field-build-copy/`: **2,901 files copied, zero unverified**, one user-config file skipped. After the test runs, manifest verification still found **zero missing, size-mismatched, hash-mismatched or reparse-point depot files**; the skipped user-config file differed. Its `lua_shared.dll` SHA-256 is `4c7f9eb43a3a83b5594410816492f8b6d94e92a6f1f548da6ca7ef78630a12de`; the PoC's is `56fa0a521a4691d72d842e95d34c67db861df22ce34d46b1e6bb02735fbb8062`. The exact-hash observer found the field build's file-execution caller at RVA **39118** and inbound `LuaCmd` caller at RVA **65402**, instead of the PoC's 40478 and 67146. The copied client joined the disposable LAN-bound dedicated server despite the differing game builds. The server ran headless because `srcds` fails on the hidden desktop; every client window used `tools/lib/hidden_desktop.py`.

The server fixture retained stock Nova Defender 1.12.0 and the actual DLib Workshop GMA, downloaded earlier with the user's approval into `out/`. No third-party source, subscribed Workshop item, field file or loader bootstrap was changed. `out/server-invisible/provenance/field-copy-bridge13/origin.tsv` records matching `!` datatable file path and content SHA-256 for the controlled server file, plus two inbound `LuaCmd` chunks. Later runs show the file, its included four return slots, the delayed timer, net callback and compiled net payload using the server view. Nova authenticated and the game exited normally with zero Lua errors in the final selected runs.

| Gate on the copied field build | Observed result |
| --- | --- |
| DLib and Sandbox compatibility | The first field filter run had **2** reported Lua errors: a Sandbox hint lost `GM:AddNotify`, and DLib's player method stayed in a detached metatable. A first repair caused **2,366** recursive Sandbox errors (`field-copy-filtered14`). The corrected `field-copy-filtered15` exited normally with **0** Lua errors and no DLib friend-status error. This is one server and map, not general compatibility. |
| Server-origin root include | A delayed `SendLua` callback loaded `!lua/includes/modules/nl_root_view_probe.lua`. Native tracing labeled it `server_file`, but the earlier path gate let it run in the real view: `env=nil rtx=true` (`field-copy-rootinclude15`). The next diagnostic module routed non-stock server files through the view; the same file printed `env=server_file rtx=false`, with **0** Lua errors (`field-copy-rootinclude16`). All **101** server files before the first add-on matched the copied game's local stock bytes in this fixture. The PoC currently trusts a matching local file at runtime; it has no signed stock-file allowlist. |
| Renderer answers | The selected direct probe hid RTX globals, named hooks, owned files and registry entries, but `render.SupportsPixelShaders_1_4()` and `render.SupportsVertexShaders_2_0()` still returned **false**, while the already wrapped `SupportsPixelShaders_2_0()` returned true (`field-copy-caps16`). `bridge17` answered **true/true/true** and reported **0** Lua errors; the matched loader-off copy also answered true/true/true. Server add-ons that choose shader paths from these answers may behave differently under the actual RTX renderer. |
| Loader-off comparison | The same copied game and server with `remix.enabled=false` used system D3D9, exited normally and had **0** Lua errors (`field-copy-loaderoff17`). Package-deployed files remained on disk, so this is a renderer and Lua control, **not** a vanilla file-system control. |
| Repository gate | The focused `nl_client_catalog_tests` CTest target passed through the hidden desktop. `tools/check_repo.py` reported **5** problems: four missing README mentions for experimental files and a packaged-binary source mismatch. The full `tools/test.ps1 -Config Release` gate was not run on this diagnostic source. |

The `bridge17` filter still requires test-only environment flags, emits `NL_ORIGIN_TAG` and other diagnostic markers, and has **no disconnect** when attribution, view initialization or an API path is unsupported. A local-file byte match is not an authenticated stock manifest. The named Lua probes do not cover arbitrary GMod APIs, subscribed Workshop callbacks, pixels, timing, all enhancements or all server-delivered code. The requested join/reload/map-change/menu/debug-report sequence was **not** repeated for this diagnostic field-build package. Earlier PoC ULib tests and the field DLib run are separate evidence; ULib was not mounted on the copied field build. These gaps prevent the requested claim that server Lua can obtain no RTX values or references. **Do not deploy the diagnostic GMA** to the field game. The field install, DeepSeek's worktree, `main` and Workshop were not changed.

Evidence is under `out/server-invisible/provenance/field-copy-{bridge13,filtered13,filtered14,filtered15,rootinclude15,rootinclude16,caps16,caps17,loaderoff17}/`; build summaries are under `out/server-invisible/releases/`. The experimental source snapshot is `out/server-invisible/provenance/bridge17-source/`. The shared PoC was restored to the prior `nodebug` package; `gm_construct` loaded, exited `0x00000000` and reported zero Lua errors (`shared-poc-restore17/`). The disposable dedicated server was stopped. [ADR 0355](../decisions/0355-field-build-server-view-remains-diagnostic.md) records the deployment stop. Next: remove diagnostic markers and flags, authenticate the stock-file exception, implement and test fail-closed disconnects, extend renderer and callback coverage, run the full Release and host gates, then repeat the multiplayer comparison before any field install.

### Forced disconnect mechanism probe

A subsequent test-only `bridge18` DLL added a one-shot local disconnect request when its server-view bootstrap, runner or script fails. `NL_SERVER_FAILCLOSED_PROBE=1` deliberately forced that route on the first non-stock server file. In `out/server-invisible/provenance/field-copy-failclosed18/`, the native trace records `fail closed` before any of the fixture's RTX probes printed; the dedicated server recorded a client-initiated disconnect. The client logged **2** gamemode-init load errors from suppressing that early file, then exited normally. Without the forced flag, the same DLL joined the same server, hid the selected root include and RTX names, answered the three shader probes as in the loader-off control, and exited with **0** Lua errors (`field-copy-bridge18-normal/`). Its source snapshot is `out/server-invisible/provenance/bridge18-source/`. The forced flag proves the command path, **not** complete detection of unsupported origins or APIs. The candidate remains diagnostic and was not deployed to the field game.

## Field candidate and gamemode exception (2026-12-06)

This continued round made the existing-CLIENT filter active in a checked remote RTX start without test environment flags. `tools/qa/stock_lua_hashes.py` generated **276** pinned relative stock Lua paths. The field copy's entries matched its cached depot manifest; **39** PoC Lua files differed from the field copy. A first per-client digest rule failed on the older PoC when the server sent a newer official `util.lua`: **121** client Lua errors (`poc-stock19/`). Allowing either pinned official server-file digest at the same path restored both builds to **zero** Lua errors (`poc-stock20/`, `field-copy-stock20/`). The module no longer reads a local game file to decide whether server Lua runs unfiltered.

The native observer now treats an unmatched checked `lua_shared.dll` caller as unattributed and requests a disconnect before running its source. A controlled **2,097,184-byte** server file crossed the 2 MiB hash cap; `field-copy-oversize21/origin.tsv` labels it `unattributed` and then `fail closed`, its `NL_OVERSIZE_EXECUTED` marker never appeared, the server recorded a client-initiated disconnect, and the client reported **zero** Lua errors. This proves that tested path on the two exact binary profiles, not every future transport or game build. The normal no-trace remote join still hid the direct named probes with zero errors (`poc-local22-no-trace/`, `field-copy-default24/`). The visible `NL_ORIGIN_TAG` marker and normal-start synthetic private-hook timers were removed; local traces remain optional.

The deliberate graph walk was raised from 1,000 to at most **20,000** values at depth six, with gamemode, VGUI, Steam, cvar, timer and net roots. In a matched copied-field run it visited 11,009 values and found **nine** project references; loader-off visited 14,222 and found **zero** (`field-copy-deepwalk24/`, `field-copy-deepoff24/`). A stock timer view removed two guard detours; sanitizing DLib's `PanelDefinitions` removed four Model Hotloader references. The subsequent filtered walk found only the guard's three gamemode skybox callbacks, with **zero** game Lua errors (`field-copy-deepwalk26/`).

A trial clone made the direct walk's hit count zero but failed a matched semantic probe: `GAMEMODE == gmod.GetGamemode()` became false, `gmod.GetGamemode().PostDrawSkyBox` still named the guard, and overwriting an existing gamemode method did not reach the real table. Loader-off answered true, stock source, and successful overwrite (`field-copy-gmsemantics27/`, `field-copy-gmsemantics-off27/`). The clone was removed. The user explicitly chose **not to hide `gmod.GetGamemode()`**. The latest probe therefore preserves gamemode identity, raw global access and method writes, while leaving the **three guard callback sources observable** (`field-copy-gmreal30/`). This is a known exception to the broad invisibility goal, not a zero-hit claim.

The actual DLib Workshop GMA and an unchanged ULib source copy were mounted together on the disposable server beside stock Nova. The filtered copied-field client exited normally with **zero Lua errors**, kept the high/normal/low hook order with zero duplicate frames, and Nova authenticated; the matched loader-off control also exited with zero errors (`field-copy-ulib28/`, `field-copy-ulib-off28/`). The four pooled project channels each received **zero** messages in the inspected protocol summaries. The filtered run's 23 completed priority frames versus loader-off's 100 reflect different frame progress during the bounded walk, so they are not a performance comparison.

Single-player and a two-slot listen host on the copied field build both loaded `gm_construct`, exited normally with **zero Lua errors**, and exposed RemixConfig, RemixLight and `NATIVELOADER_SKY` to their local Lua (`field-copy-sp28/`, `field-copy-listen28/`). The single-player screenshot shows the RTX sky, and the listen-host debug report counted **108** map lights, **28** spotlights and **1** environment light. On the remote server, `poolrtx_reload` and `nativeloader_debug_report sky` were unknown commands; the pre-existing local sky report stayed byte-identical, and Nova recorded no command alert (`field-copy-actions30/`). The remote spawn menu initially lacked the RTX Remix tab even though the private hook was registered. The final menu bridge carries the verified tab data across the server view's late table reset and recreates its ToolMenu panel. A trace-free screenshot shows the RTX Remix tab; the server-view probe reported `tab=true, panel=true` (`field-copy-menudiag39/`, `field-copy-remotemenu39/`).

A coordinated `gm_construct` to `gm_flatgrass` server change created two client realms with **zero** game Lua errors. The selected direct probe hid its tested RTX globals, files, hooks, registry entries and shader differences on both maps; the menu probe found its tab and panel on both; Nova authenticated and the four pooled project channels remained at zero (`field-copy-mapchange39/` and the dedicated server log). The disposable dedicated server ran headless; every client game window ran through `tools/lib/hidden_desktop.py`. The field install, DeepSeek's worktree, `main` and Workshop remained untouched during these tests.

**Limits:** These are named probes on one disposable server and two known client binaries. The gamemode guard callbacks remain visible by the user's choice. The synchronized menu is also accessible to server Lua UI inspection. Renderer pixels, timing, every native/Steam API and arbitrary later callbacks were not exhaustively mediated; a future `lua_shared.dll` build has no proven attribution profile. The loader-off copy retained deployed package files and is not a true vanilla file-system baseline. The user's own remote field server was not tested. [ADR 0356](../decisions/0356-filtered-server-lua-view-with-gamemode-exception.md) records the resulting field-only decision. The full Release gate, binary-pin refresh, branch commit and backed-up field installation follow this report; none is claimed complete here.

### Release gate and pinned field artifact

The first `tools/test.ps1 -Config Release` run passed 62 of 63 native tests; the exit-observer integration's assertions passed but Windows denied deletion of a still-mapped test executable during cleanup. That test passed in isolation on retry. The first Python run also lacked Pillow in its default interpreter and had only 14 GiB free where a parity fixture keeps 20 GiB spare. After switching the process PATH to the existing Python 3.12 with Pillow and removing only obsolete generated GMAs from this worktree's `out/`, the **complete Release gate passed**: **63/63 native tests**, **2,700 Python tests** (15 skipped), and repository conventions. The field install was not involved.

`tools/ci/repo_builds.py refresh` imported the exact Release client DLL through the package input route; its SHA-256 is `6fb4cb17617576cb68d01be35fbeeaf2900c2d2e26acf5c3c74cfacecc16999b`. `tools/inputs.py verify` checked **17 parts with zero problems**. The final GMA built from tracked inputs alone, `out/server-invisible/releases/gmod-rtx-remix-0.0.0-dev.20261206_si1.gma`, passed `nlctl` verification: **2,430 files**, **3,508,206,887 bytes**, SHA-256 `1ccfa20ad6c48e08d9f470a8ce307251e735be11b8051d4107295c2d21aca917`. Its content digest `02473dd755fbeaae83ef23b51c50e77a4fa2f21b1cc08b5bb4d369a0a2cc8ab4` equals the tested `bridge39` GMA's content digest; only the package version/header differs. A field snapshot, branch commit and field install remain to be done.

## Field installation and first-map menu follow-up (2026-12-06)

The pre-install `field_snapshot.py` snapshot under `out/server-invisible/field-backup-20261206-si1/` verified Steam's depot manifests and copied **99** kept files (**220,447,350** bytes) plus the GMod registry state. Additional copies of the current loader state, config, client DLL and **272** runtime payload files were hash-matched (**275/275**); every file in `nlctl apply --dry-run`'s **19** planned replacements was separately copied and hash-matched. No game process from the field install was running. The pinned `si1` GMA was copied into the field loader's local package folder and verified against SHA-256 `1ccfa20ad6c48e08d9f470a8ce307251e735be11b8051d4107295c2d21aca917`. The existing Workshop allowlist stayed; one relative `allow.local` path was added. `nlctl plan` selected the local RTX runtime, shadowed the Workshop copy, and kept **34** active packages. It planned 19 replacements, including three files from a subscribed RTX map package.

`nlctl apply` deployed generation **146**: those 19 replacements plus one cleanup of the loader's own earlier backup entry. `nlctl status --verify` reported **34 packages**, **zero drift** and no pending transaction. A post-apply depot check verified **2,901** stock files with zero missing, changed, resized or linked entries. `user.conf`, `rtx.conf`, `config.cfg` and `client.vdf` still matched their snapshots before launching the game. The field single-player hidden-desktop run loaded `si1`, rendered the RTX sky, exposed RemixConfig, RemixLight and the local sky table, wrote a local sky debug report, and exited normally with **zero Lua errors** (`out/server-invisible/field-qa-si1/field-sp/`). GMod reformatted a few unchanged numeric settings in `client.vdf` on exit; the exact original is in the snapshot for restoration after QA.

The field client then joined the disposable LAN-bound dedicated server with Nova Defender, the Workshop DLib GMA and ULib. The server changed `gm_construct` to `gm_flatgrass`. Both client realms started, the selected direct probe found no related hooks, RTX globals, owned module or status files, and the game exited normally with **zero Lua errors**. `poolrtx_reload` and `nativeloader_debug_report sky` were unknown remote commands; Nova authenticated without a command alert, and four pooled project net channels each remained at zero in the inspected summaries (`out/server-invisible/field-qa-si1/field-nova-mapchange/` and the disposable server log). The first-map RTX spawn-menu probe at 12 seconds found only two stock tabs and **no** RTX panel; the second-map probe found the tab and panel. This is a real field-specific feature failure in `si1`, despite the copied-field PoC's earlier two-map pass.

The package-only follow-up retains its private menu entries and checks the server-owned ToolMenu every half-second for at most 30 seconds after the late bootstrap. Its `bridge40` GMA passed `nlctl`; the copied-field client joined the same fixture with **zero Lua errors**, and the first-map probe at 12 seconds found `tab=true, panel=true` (`out/server-invisible/provenance/field-copy-menusync40/`). [ADR 0357](../decisions/0357-remote-spawn-menu-survives-late-addon-resets.md) records the bounded client-side retry. Re-pin that changed client DLL, rerun the Release gate, stage a new local GMA after backing up generation 146, and repeat the field first-map probe before declaring the hotfix deployed. The user's own remote server, arbitrary anti-cheat probes, renderer pixels/timing and future engine builds remain outside this evidence. No push, merge or Workshop publication occurred.

## Field hotfix deployment and final QA (2026-12-06)

The changed Release client DLL was imported through the package input route and pinned at SHA-256 `1b88623ac44277c11b495b992d6fd55d4fb5e0726b5209fb8b34b05ce0a27400`. `tools/inputs.py verify` found **17 parts, zero problems**. The complete post-hotfix `tools/test.ps1 -Config Release` gate passed **63/63 native CTests**, **2,700 Python tests** (15 skipped) and repository conventions. The tracked-input `si2` GMA passed `nlctl` validation with **2,430 files**, **3,508,206,887 bytes** and SHA-256 `d6ba6ca0020729fcafa904985a73fea132f152c81e30d75c098687a58a76290e`. Its content digest `a78895a9b5182dc6349d02d78abd0e6e367ed19ae6aec9100112e130b42a681c` matched the copied-client `bridge40` test package. The source and pin were committed on `codex/rtx-server-si` as `4db6f2b5` after the earlier filter commit `ed0666d7`; no `main` commit or publication occurred.

Before replacing generation 146, `field_snapshot.py` saved a second depot-verified field snapshot at `out/server-invisible/field-backup-20261206-si2/`: **99** kept files (**222,571,910** bytes) and the GMod registry. Separate copies of state, config, the client DLL and **272** runtime payload files matched **275/275** SHA-256 checks. The `si2` GMA was copied into `<field install>/native-loader/local/`; its hash matched the pinned artifact. The existing Workshop allowlist stayed, and the relative `allow.local` entry changed from `si1` to `si2`. `nlctl plan` selected the local runtime and shadowed its Workshop copy. The dry run planned one client DLL replacement; apply completed as generation **147** with **34** active packages and **20** recorded changes (one replacement and 19 loader backup-generation cleanups). `nlctl status --verify` reported **zero drift** and no pending work before and after field QA. The earlier `si1` GMA remains in the local folder as a rollback artifact; only `si2` is selected.

The hotfix's copied-field PoC first-map probe passed at 12 seconds with zero Lua errors (`out/server-invisible/provenance/field-copy-menusync40/`). The actual field client's first-map dedicated join still saw `tab=false, panel=false` at 12 seconds after its larger local add-on set reset the server-owned menu (`out/server-invisible/field-qa-si2/field-first-map/`). A diagnostic field replay recorded `NL_MENU_SYNC changed=14 tabs=4 panels=2` immediately after that reset, and its late probe saw `tab=true, panel=true` at about 25 seconds (`field-qa-si2/menu-trace/field-menu-trace/console.log`). A separate trace-free field run also saw both at its late probe, exited normally with **zero Lua errors**, and captured the visible RTX Remix tab on the first remote map (`field-qa-si2/field-remote-menu/screenshot-1.png`). Nova authenticated; the four pooled project channels remained at zero in the inspected summaries. The server ran headless on the LAN address and the client windows ran through `tools/lib/hidden_desktop.py`.

The `si1` field single-player run had already shown the RTX sky and local tables with zero Lua errors; the `si1` two-map Nova join had zero Lua errors, selected server probes hidden on both maps, no command alert, and no project messages on the four pooled channels. The `si2` field retest targeted the first-map menu regression; **single-player and the map change were not rerun on `si2`**. The menu timing is a material limit: it was absent at 12 seconds and present by the 25-second probe, with no evidence that a reset after the bounded 30-second repair window would recover. The user's own remote server and its anti-cheat Lua were not tested. The user chose not to hide `gmod.GetGamemode()`; a deliberate bounded graph walk still reaches three render-guard callbacks, and the repaired RTX menu is inspectable by server client Lua. No universal server invisibility or anti-cheat immunity is claimed.

The final depot report `out/server-invisible/field-depot-si2-final.json` verified **2,901** stock files (**7,330,508,760** bytes), with zero missing, size mismatches, hash mismatches, reparse points or unverified entries. Its one differing user-config file was the pre-existing `autoexec.cfg`. After field QA, `client.vdf` was restored from the pre-`si1` snapshot; it, `config.cfg`, `user.conf`, `rtx.conf` and the exported GMod registry all matched their pre-`si1` bytes. The disposable dedicated server and field game were stopped. No loader bootstrap, DeepSeek worktree, `main`, Steam settings, launch options or Workshop item was changed. Evidence is in `out/server-invisible/field-qa-si1/`, `field-qa-si2/`, `field-backup-20261206-si1/`, `field-backup-20261206-si2/`, `field-apply-si2.json`, `field-status-si2-final.json` and `field-depot-si2-final.json`.
## Packed Lua server startup follow-up (2026-12-06)

The user's `scp_plus+` error was reproduced in a byte-verified copy of the field client on a supplied RXBreach server. Its first server datatable file was a GluaPack replacement for `lua/includes/init.lua`, SHA-256 `777a03812849da2f1172bac1813dfaf591d0c6660f20bca1010b8cc471d248eb`. That file ran before GMod created `hook`; the deployed `si2` module tried to build the filtered view there, logged **193** client Lua errors in the copied-client run and disconnected. The matched Remix-off copy joined the same server, loaded **2,718** packed files and exited normally with **zero Lua errors**. The captured early Lua and downloaded GluaPack archive remain only in ignored `out/server-invisible/scp-startup/` evidence. No server or third-party source was changed.

The package-only bridge runs only that exact reviewed early transport in the real CLIENT state. Its captured compiler checks actual unpacked bytes against the package's pinned stock Lua digests; the exact reviewed Srlion hook replacement (SHA-256 `d01e887d673b873009eeabe64311b18242b4f2761b35164dc233b57da592a595`) is allowed **once** during startup. Other early source requests a disconnect before execution. The real global compiler is restored after initialization, while the transport's captured compiler binds later unpacked server code to the filtered CLIENT environment. The first reviewed run compiled **42** early chunks as stock or the reviewed hook, then initialized the view; a live trace classified more than **2,500** later packed chunks as server code. The Srlion hook view filters table-returning APIs instead of cloning its non-stock `events` closure with the stock `Hooks` rule.

The `scp_plus+` gamemode lacks Sandbox's `cl_weaponcolor`. The first live bridge still raised that RTX fixes error repeatedly; a longer diagnostic session logged **181** copies and the server disconnected it for its Lua-error limit. The fixes now use their existing default physgun colour if the convar is absent. The next copied-client live run loaded the map and exited normally with **zero Lua errors** (`bridge44-live/`). This is client-log and connection evidence, not access to the public server's private anti-cheat logs.

The first backed-up field replacement, `si3`, followed a complete Release gate and a fresh snapshot (`field-backup-20261206-si3/`: **99** kept files, **224,250,842** bytes, registry export). Dry run planned the client DLL and physgun script; apply deployed those two files as generation **150** with **36** active packages. Field single-player loaded with zero Lua errors and a later screenshot visibly showed the RTX sky. The field Nova/DLib/ULib dedicated join exited normally with zero Lua errors, Nova verification succeeded, the two retired RTX commands were unknown, and four pooled project net channels each remained at **zero**.

That `si3` Nova test exposed another server-visible trace: four missing-file diagnostics in the disposable server log named `@nativeloader/server-view-bootstrap` through the view's `CompileFile` wrappers, despite **zero** client Lua errors. Calling the real `CompileFile` with `showError=false` removed that source from the next copied-client server log. A separate deliberate missing `include` then showed why include needed its own path. The final package uses a native include callback to retain GMod's relative resolution and return values while letting its ordinary missing-file error name a C frame and the server caller. The `bridge47` disposable-server probe returned nil for the absent include, logged **one** ordinary missing-file line, logged **zero** package bootstrap paths, and the client exited normally with **zero Lua errors**. [ADR 0358](../decisions/0358-reviewed-packed-lua-startup.md) records the exact trust and compatibility decision.

| Final `si4` gate | Observed result |
| --- | --- |
| Tracked package | **2,430** files; **3,508,220,781** GMA bytes; SHA-256 `268e1da1eec4e83d9b03e6be64e2b7c2de55973c8e1bd98230a1e117a58c5de4`. Content digest `f743f0baf829e3b3d6dc59fd507e217944145409d92bf27998f6d0c6513723c7` exactly matched the tested `bridge47` GMA. `nlctl` and all **17** input parts verified. |
| Exact-source Release gate | `tools/test.ps1 -Config Release`: **63/63** native CTests, **2,700** Python tests with **15** skips, repository conventions passed. Evidence: `out/server-invisible/scp-startup/release-gate-include.log`. |
| Field backup and apply | `field-backup-20261206-si4/` saved **99** kept files (**225,227,512** bytes) and the registry. Config, state, current DLL and physgun Lua were separately copied and hash-matched; the **272** active runtime payload files matched an earlier saved copy by path and SHA-256. The `si4` GMA was staged in the field loader's local folder with its exact hash; the relative `allow.local` entry changed from `si3` to `si4`, with the Workshop allowlist intact. Dry run planned **one** client DLL replacement. Apply made that replacement and two loader backup-generation cleanups as generation **151**, retaining **36** active packages. |
| Field game | A LAN-bound headless dedicated server held Nova Defender, DLib, ULib and both missing-file probes. The hidden-desktop field client loaded `si4`, exited normally with **zero Lua errors**; Nova authenticated and completed anti-cheat verification. Its server log had **zero** package bootstrap-source lines, the absent include returned nil, and four pooled project channels each stayed at **zero**. The retired `poolrtx_reload` and `nativeloader_debug_report` commands were unknown remotely. A field single-player run also loaded and exited normally with zero Lua errors. |
| Final install | `nlctl status --verify` after QA: **zero drift**, no pending work, generation **151**. Steam depot verification: **2,901** unchanged stock files (**7,330,508,760** bytes), zero missing, size/hash mismatches, reparse points or unverified files. The one differing user-config name was the pre-existing `autoexec.cfg`. Test-generated `client.vdf` bytes were restored from the fresh snapshot; `config.cfg`, Remix `user.conf`, `rtx.conf` and the GMod registry matched their pre-test bytes. |

The copied client passed single-player and a two-slot listen host with zero Lua errors before the final native include change; the `si3` field screenshot shows the RTX sky, and `si4` field single-player loaded without error. The native include change runs only in the remote server view. The older `poolrtx_reload` command is intentionally retired in every realm under the map-remaster menu decision (ADR 0342); its menu action was tested in that earlier round and was **not** repeated here. On the `si4` field Nova join, the RTX tab was absent at the 25-second probe and the bounded sync restored 14 entries immediately afterward; there was no later menu screenshot in that run.

**Limits:** All listed public RXBreach servers were full, at reserved-slot capacity or unavailable during the final native include gate, so `si4` was **not** directly joined to that backend. The successful public GluaPack join was on the earlier `bridge44` compiler bridge before the native include callback. The bounded live hook-table probe was not delivered: its first multi-command attempt was dropped during the map's long log stream, and later attempts met reserved slots. The disposable server proves the named file-query and Nova checks; it does not provide the public servers' private anti-cheat logs. The user chose to leave `gmod.GetGamemode()` real, so three render-guard callbacks remain inspectable, and the synchronized RTX menu is also visible to server client Lua. Other arbitrary probes, pixels, timing and future GMod or GluaPack builds remain outside this evidence. No universal invisibility or ban-immunity claim follows.

The source is on `codex/rtx-server-si`. The field loader bootstrap, Steam depot files, DeepSeek's worktree, `main`, subscriptions and Workshop items were not changed. Evidence, snapshots, package summaries, origin traces, copied-client sessions and dedicated-server logs are under `out/server-invisible/scp-startup/`.

## Public server priority and model follow-up (2026-12-06)

With a slot open on a supplied `scp_plus+` backend, the `si4` package joined in a copied field-build client and executed more than 2,500 GluaPack chunks. An internal test-only view probe counted **127** RTX or enhancement entries in the real Srlion hook table and **zero** in the filtered table and ULib-shaped answer. Its tested DX answer was 90; the checked prelude global and owned file were absent. The diagnostic code was then removed from the production package. This bounded probe does not establish that every server Lua search is invisible.

The join also revealed **four** LeyHitreg priority errors. Srlion compares five table-valued priority constants by identity, and the filtered view had copied them. The package now shares only those reviewed, one-number server-owned sentinels. On the same backend the next copied-client run had **zero** priority errors and **zero** package bootstrap-source lines in those stacks. It then reached a model material scan that the prior run had not completed: one incomplete static-prop model made `ReadLong` return nil and raised **one** Lua error. The fixes part now bounds the model header, texture tables and string reads and skips incomplete entries. The final copied-client run loaded LeyHitreg, started fixers for **3,463** materials, executed more than **2,500** packed chunks and exited normally with **zero Lua errors**, **zero** priority errors, **zero** package bootstrap-source lines and no fail-closed disconnect. Evidence: `out/server-invisible/scp-startup/{priority48-live,priority49-live}/`.

The field game's first full-add-on RTX join on the public backend timed out before client Lua at 240 seconds and logged no Lua errors or ban. A no-add-on RTX control reached Lua in 34 seconds; a reversible loader-off full-add-on control in 86 seconds; and a warmed full-add-on `si4` retry reached Lua in 40 seconds, reached steady play in 134 seconds and exited normally. That retry had the four priority errors but no other client Lua error. The timing does not identify the cause of the cold timeout. The field `remix.enabled` config was restored exactly after the loader-off control. The initial field state and the fresh `si5` deployment were snapshotted under `out/server-invisible/scp-startup/field-public-backup-20261206/` and `field-backup-20261206-si5/`.

The final tracked-input `0.0.0-dev.20261206+si5` GMA has **2,430** files and **3,508,222,693** bytes; SHA-256 `a74a806d72afab0328e8e3e025791a3c2ceb55933e7f0d883052063fa48749b6`. Its content digest `a32c59fe45456ea50295c4c268802d4e101871861e9c0195939aa9b71142d50f` matches the copied-client `priority49` candidate. `nlctl` verification and all **17** package input parts passed. The exact-source Release gate passed **63/63** native CTests, **2,700** Python tests with **15** skips and repository conventions; log: `out/server-invisible/scp-startup/release-gate-priority49.log`.

Before deployment, the fresh field backup captured **99** kept files (**226,316,572** bytes) and the GMod registry; config, state and the two planned replacement files were copied and hash-matched separately. The si5 GMA was staged by exact hash. The relative loader allowlist was changed from si4 to si5 while its Workshop entry stayed intact. The dry run planned exactly the client DLL and material reader; apply replaced them, cleaned one earlier backup entry and activated generation **152** with **36** packages. The loader bootstrap, Steam depot files, subscriptions, other worktrees, `main` and Workshop were not changed.

The actual field client then joined the same supplied public backend with its local add-ons and the deployed `si5` package. It reached the server's Breach menu in **52.2** seconds, loaded LeyHitreg, started batched fixers on **3,456** materials and quit normally after the settle period. The isolated run log contains **zero** Srlion priority errors, **zero** package bootstrap-source lines, **zero** `[ERROR]` blocks and **zero** disconnect lines; the session recorder counted **zero Lua errors** and exit code 0. Its screenshot shows the server's own menu, so this was a connected menu session rather than evidence of a completed Breach match. Evidence: `out/server-invisible/scp-startup/field-qa-si5/remote/`.

A separate hidden-desktop single-player `gm_construct` run loaded in **31.2** seconds, quit normally with **zero Lua errors**, and its screenshot visibly shows the RTX sky and physgun. It did not repeat the menu reload or every enhancement's interaction. The two runs used the release runtime; the deployment journal reported generation 152 with no startup change. The test wrote only two formatting changes to saved sky values in `client.vdf`; the exact pre-test file bytes were restored after a separate after-test copy. `config.cfg`, Remix `user.conf`, `rtx.conf` and the GMod settings registry matched the pre-test snapshot; the versioned loader `allow.local` entry intentionally remained at si5.

Final `nlctl status --verify` reported generation **152**, **36** active packages, **zero drift** and no pending deployment. Steam depot verification found **2,901** unchanged stock files (**7,330,508,760** bytes), zero missing, size/hash mismatches, reparse points or unverified files. The one differing user-config file was the pre-existing `autoexec.cfg`. These reports are `field-backup-20261206-si5/{status-si5-final.json,steam-depot-final.json}` under the evidence folder. The fixes part's historical provenance source fields were normalized to relative placeholders to satisfy the no-local-path rule; this changed no payload bytes, and all 17 parts and repository conventions verified afterward.

An after-commit package rebuild from the sanitized tracked metadata again verified all **17** input parts and reproduced the same **2,430-file content digest** and **3,508,222,693-byte** GMA size. The rebuilt archive's SHA-256 is `1e6031ad953f2525fcb64f3221f790324d33fa60835a1e642a037d5abfd45822`; the field archive remains `a74a806d72afab0328e8e3e025791a3c2ceb55933e7f0d883052063fa48749b6`. A full byte comparison found exactly **six** differing bytes: two GMA header timestamp bytes and four trailing CRC bytes. The 2,430 payload files are unchanged. Rebuild evidence is under `out/server-invisible/scp-startup/rebuilt-si5/`.

The public server's private anti-cheat detections and logs remain inaccessible. The user's real `gmod.GetGamemode()` and visible RTX menu exceptions still expose selected package state to deliberate server Lua; pixels, timings, arbitrary probe graphs and future server code were not exhaustively tested. This is a tested reduction in the named traces, not a guarantee of universal invisibility or ban immunity. [ADR 0359](../decisions/0359-keep-reviewed-hook-priorities-and-bound-model-textures.md) records the decision.

## Physgun colour console-spam follow-up (2026-12-06)

The field report pasted by the user contained **244** lines: **3** `Initializing` notices, **79** `Think hook timeout` notices, **161** `Reached max periodic checks` notices, and one unrelated `looting_point` creation error. The RTX fixes' physgun sync can legitimately remain at **6/7** material hashes on this remote map. Its `Think` callback printed on every later dispatch if a replacement hook library continued calling it after `hook.Remove`; multiple first-frame and startup paths also created periodic timer chains sharing one counter. A console error count alone did not capture this log flood.

The package now marks each early `Think` and first-frame callback inert before removing its hook, with a generation to reject callbacks left from an earlier map setup. Periodic checks have one active timer chain and a generation to discard stale timers; the count is refreshed after a newly found hash. A manual refresh restarts the bounded chain. The existing six material colours remain usable if the seventh is never tracked. The script and its adjacent `.md` are in the separately licensed fixes part.

A copied field-build client with the candidate package joined the same public backend. It reached **6/7**, passed the periodic limit, and its isolated console logged **one** `Reached max periodic checks`, **zero** repeated copies, **zero** Lua errors and a normal exit. It did not reach 300 `Think` callbacks before the test quit, so this run did not directly exercise that timeout guard. Evidence: `out/server-invisible/physgun-spam/copied-client/`. The user's server log was read as evidence only; no third-party server or anti-cheat file was changed.

The exact `si6` tracked-input GMA is **3,508,223,939** bytes, SHA-256 `e9c12e2026063184a7e22e95a2f3bbe904a6ff80d65dc3caea4c744f362b16ef`. The final `tools/test.ps1 -Config Release` gate passed **63/63** native tests and **2,700** Python tests (**15** skipped); all **17** package parts and repository conventions passed. The first gate used a Python without Pillow and had a loader-update timing failure; the second had one transient texture-cache test failure that passed alone; the third full gate was green. These failures were outside the changed script and are kept in `out/server-invisible/physgun-spam/release-gate*.log`.

The user approved the field loader's current subscription reconciliation after its dry run showed the one physgun script replacement plus thousands of content add/remove operations. A fresh depot-checked snapshot saved **99** kept files (**226,721,018** bytes), the registry, and separate hash-matched config, state and physgun-script backups. The final dry run planned **5,777** content adds, **5,942** content removals and **one** script replacement; the journaled apply activated generation **153**, **35** packages, with two backup cleanups. The deployed physgun Lua SHA-256 matched the candidate source.

The actual field client joined the same supplied public backend with `si6`, stayed at **6/7** material hashes and quit normally. Its isolated log contains **zero** `Think hook timeout` and **zero** `Reached max periodic checks` lines during this bounded run, and the session recorder counted **zero Lua errors** and exit code 0. The copied-client run did reach the periodic limit and logged it once; neither run reached 300 `Think` callbacks, so that guard is supported by source inspection rather than a live timeout observation. Field evidence is under `out/server-invisible/physgun-spam/field-qa/`. The game test rewrote `config.cfg` with server values; its after-test copy was saved under `out/` and exact pre-test bytes restored. `client.vdf`, Remix `user.conf`, `rtx.conf` and the GMod registry already matched the pre-test snapshot. Steam depot verification found **2,901** unchanged stock files (**7,330,508,760** bytes), zero missing or mismatched, with only the pre-existing `autoexec.cfg` user-config difference. The public server's private anti-cheat logs remain unavailable.

Final `nlctl status --verify` reported **zero drift**, generation **153** and **35** active packages; its evidence is `out/server-invisible/physgun-spam/field-status-final.json`. No field game process was left running. The loader bootstrap, Steam depot files, third-party add-ons, other worktrees and Workshop items were not edited by this fix. The current subscription adds/removals were performed by the loader only after the user's explicit approval, using its journal and the pre-apply snapshot.
