# Making the RTX package invisible to servers

Status: investigation and plan, 2026-12-05. This is the Phase 1 record the task asked for. It reads Nova
Defender for behaviour only and copies none of its code; Nova Defender is GPL-3.0 and every quotation here is a
link or a description, not a copied implementation. The implementation that follows it is
[ADR 0343](../decisions/0343-the-rtx-package-is-server-invisible.md) and the live evidence is
[server-invisible-report.md](server-invisible-report.md).

## The report and the decision

Server owners report that our project can raise false positives in server anti-cheat. In some cases the console
command `poolrtx_reload` led to an automatic ban. Nova Defender 1.12.0 is a known source of such detections. The
user's decision (this task, 2026-12-05): make the RTX package, the related scripts in the enhancement packages and
the debug probe runners invisible to the server and to server-side Lua probes. The goals are less server load and
less confusion for server admins.

Earlier work on the local branch `codex/rtx-nova-compatibility` (two commits, `76779f7f` and `520a90fd`) is
reused. It reproduced the two alerts against stock Nova 1.12.0 on a dedicated server, moved both remasters' reload
actions into the spawn menu's RTX Remix bar, limited unsigned probes to single-player, and recorded a one-line
Nova server patch for operators. This branch carries those commits and adds the wider audit below.

## 1. What Nova Defender 1.12.0 inspects

Source read: `out/server-invisible/nova-defender` at tag `1.12.0` (commit `d5d94a86`), GPL-3.0. Behaviour only.

Nova is a server add-on whose client payload is downloaded and run in the client realm with `RunString`. Its
checks, and the ones that matter to us, are:

| Signal | What Nova does | Default | Our exposure |
| --- | --- | --- | --- |
| Client console commands | Wraps `concommand.Add` and `concommand.Run`; at start and every 20-300 s enumerates `concommand.GetTable()`, lower-cases each name and searches it for each of **255** signatures (`NOVA_SHARED.ac_cc`), plain-substring style | on | **`cfrtx_reload` and `poolrtx_reload` matched `x_reload`.** No other name did. |
| Client convars | `ConVarExists` on a list of known cheat cvar names; no enumeration of our convars | on | none: our names are `rtx_*`, `nativeloader_*`, `mmdhl_*`, `nlglass_*`, `nlvr_*`, `dts_*`, `bbs_*`, `bloodoverhaul_*` |
| Globals | `_G` lookups of known cheat globals (`aimbot`, `antiaim`, ...), not an enumeration | on | none |
| Modules | Wraps `require` and matches the requested module name | on | none |
| Files / functions / call stack | Inspects `debug.getinfo.short_src` of `hook.Add`, `concommand.Add`, `timer.Create`, `net.Start`, `vgui.Create`, `RunString`, `debug.getinfo` callers against cheat file/function names (`external` source too) | on | none: our sources are add-on paths; no file or function name on the list |
| Hook manipulation | Keeps its own hooks in `hook.GetTable()` and reports removed/replaced ones; a heartbeat checks the payload's integrity | on | our render guard does not touch Nova's hooks |
| Detoured functions | A setting exists; the 1.12.0 payload declares `_check_detoured_functions` but never uses it | on | not used by 1.12.0; noted for future versions |
| Net scanning | Flags a client that calls `util.NetworkStringToID` 40 times | on | our code does not scan net strings |
| RunString / external code | Blocks known cheat strings in `RunString`; reports a caller whose `short_src` is `external` | on | the verified catalog's chunks are `@lua/...`, never `external` |
| Auto-click | `CreateMove` button timing, mean deviation and CPS | on | none; our features do not synthesize clicks |
| Server side | `net.Incoming` records received channel names and sizes; signed send-Lua sessions; a concommand backup for detections | on | no channel reaches a server that did not register it (see §3) |

Nova does **not** read userinfo convars, and it does not enumerate our globals, hooks, files or net receivers. Its
one false positive against us was the command-name substring: a lower-cased name containing `x_reload` is reported
when the command is registered, whether or not it was ever run.

We checked all **299** `concommand.Add` names in the shipped runtime code (companion, fixes add-ons, glass, VR,
load accelerator, Model Hotloader, MMD player, Advanced Material Editor, Advanced Bodygroup Tool, Bullet Break
Simulator, Blood Overhaul, Toolgun Screen, Remove Halo) against all 255 signatures with Nova's own matcher,
including Lua pattern behaviour. **Two matched**: `poolrtx_reload` (client, in the main package) and
`advmat_rtx_reload` (server-only file `advmat/sv_31_rtx_store.lua`). `cfrtx_reload` is in the separate gm_construct
item and matched there. No pattern raised an error.

## 2. What our package exposes to a server or to server-side Lua

Audited: `companion/nativeloader/lua`, `packages/fixes/garrysmod/garrysmod/addons`, `glass/addon`,
`vr/addon`, `fs_accel/addon`, `packages/model-hotloader`, `packages/character-motion-importer`,
`packages/advanced-material-editor`, `packages/advanced-bodygroup-tool`,
`packages/procedural-bodygroup-destruction`, `packages/blood-overhaul-rtx`, `packages/toolgun-screen`,
`packages/remove-halo`, plus the C++ client module (`loader/client`) and the native modules `packages/fixes/modules`
and `engine_guard/`, `fs_accel/`.

Three different audiences must be kept apart:

- **A. An ordinary server's Lua.** It never sees the client's Lua. It sees userinfo convars (`player:GetInfo*`),
  net messages on channels it registered, and Lua errors the engine prints into its console.
- **B. A server add-on that runs Lua on the client** (Nova, or any anti-cheat payload). It sees the client realm:
  commands, convars, globals, hooks, files, timing.
- **C. A server that runs named commands on the client** (`ply:ConCommand`). It can invoke anything in B's command
  table.

### 2.1 Console commands

| Surface | Where | Seen by A / B / C | Server needs it? | Decision |
| --- | --- | --- | --- | --- |
| `poolrtx_reload` | Poolrooms remaster, client autorun | – / nova: **flagged** / runnable | no | **Removed**; its action is **Reload Poolrooms RTX** in the RTX Remix menu (branch, ADR 0342) |
| `cfrtx_reload` | gm_construct remaster, separate Workshop item | – / nova: **flagged** / runnable | no | **Removed** in the item; **Reload gm_construct RTX** menu action (branch patch, ADR 0342) |
| `advmat_rtx_reload` | Advanced Material Editor, `sv_31_rtx_store.lua` (server realm) | server's own table only / no (never registered on the client) / no | server tooling | **Keep**, with a note: Nova scans the client's command table, not the server's; renaming would break admin scripts. |
| `nativeloader_debug_run` | Companion, client autorun | – / registered / **runnable** | no (it runs arbitrary local Lua) | **Not registered on a remote server**; single-player and listen host keep it (this branch; ADR 0343) |
| `nativeloader_debug_report` | Companion, client autorun | – / registered / runnable (writes local files) | no | **Not registered on a remote server**; single-player and listen host keep it (this branch) |
| `nativeloader_*` status/menu commands (~40) | Companion | – / registered / runnable | no | Keep: client-only console output and panels; no name matches; no server state |
| `rtx_*` (~150) | fixes add-ons (remixbinary, water, glass, mount-hl2rtx) | – / registered / runnable | no | Keep: client rendering only; names clean |
| `mmdhl_*`, `mmdvmd_*`, `nlglass_*`, `nl_vr_*`, `dts_*`, `bbs_*`, `bloodoverhaul_*`, `advmat_*`, `abt_*` | the other parts | – / registered when their add-on runs / runnable | no (client tools) | Keep; their names are clean and they only change client state or send their own add-on's channels |
| `get_vmt`, `print_vmt_path`, `remix_*` debug helpers | fixes add-ons | – / registered / runnable | no | Keep: read-only console output |
| `rtx_agent_*` | fixes add-ons | excluded from the verified catalog | no | Keep excluded: the module's catalog already refuses them in multiplayer (`excluded()` in `loader/client/catalog.cpp`) |
| `mmdhl_debug_capture`, `mmdhl_file_access` | Model Hotloader | registered when its add-on runs | no | Keep; the catalog excludes `mmdhl/debug.lua`; the file-access panel is local UI |

`concommand.Run`-driven commands that the server can trigger are all client-side. The only two that execute
arbitrary code or file output are the companion's debug pair; they are the ones this branch removes from a remote
client's table.

### 2.2 Convars

| Kind | Names | Seen by | Server needs it? | Decision |
| --- | --- | --- | --- | --- |
| Companion and fixes client settings | `nativeloader_*`, `rtx_*` (`CreateClientConVar`, not userinfo, not replicated) | – (A cannot see client convars; B can) | no | Keep: client rendering and menu settings |
| Third-party userinfo convars shipped in the package | `seamless_portals_*` (GMod Seamless Portals Remix), `mmdhl_npc_health`, `mmdhl_prop_collide`, `mmdhl_prop_gravity`, `mmdhl_prop_physprop`, `advmat_backend` | **A** (`player:GetInfo()`), B | the server add-on reads them when it is installed (spawn settings, portal tool size) | **Keep**, documented: they are the add-ons' own server cooperation; hiding them would break features on servers that install those add-ons. No name matches an anti-cheat list. |
| Replicated convars | `niknaks_datapackage_*`, `mmdhl_active_ragdoll`, `mmdhl_realistic_ragdoll`, `mmdhl_physics_editor*`, `advmat_serverside` | **A** (server convar list and mirrored values) | yes, where the add-on runs a server component | **Keep**: legitimate server settings; they exist because the server's copy of the add-on created them, not because the client pushed them |

No convar of the companion, the G1 glass add-on (`glass/addon`), VR, the load accelerator or the fixes' own remaster
add-ons (remixbinary, rtx_water, gm_poolrooms_rtx) is FCVAR_REPLICATED or FCVAR_USERINFO. The fixes part's own
Glass-Rewrite-Remix add-on brings one replicated server setting (`rtx_glass_expensive_shards`), and its two other
third-party add-ons bring their own (GMod Seamless Portals Remix's tool userinfo and niknaks' data-package limits);
a server sees the Model Hotloader's and the other parts' shared settings only when it also runs those add-ons, and
otherwise the userinfo strings are inert.

### 2.3 Net messages

- The verified multiplayer path wraps `net` for the package-owned environments: `net.Start` on a channel the
  server has not registered is dropped locally, `BytesWritten` reports 0 and nothing is sent (`bootstrap.lua`,
  ADR 0052). `NATIVELOADER_CLIENT_PAYLOAD.missing_server_channels` records what was dropped, locally.
- An ordinary add-on that calls `net.Start` for an unregistered channel is refused by the engine; no bytes reach
  the server and no server-side hook sees them.
- Channels that do reach a server (Model Hotloader sharing, MMD, VR, glass) are ones its own copy registered, and
  they carry gameplay the server asked for. Nova's `net.Incoming` records their names and sizes; none is
  suspicious and none is our project control channel.
- **Decision: keep.** No client→server traffic exists for a server that does not run the add-on.

### 2.4 Client Lua in a server's realm (ADR 0052 and ADR 0336)

On a server that blocks local client Lua, the `gmsv_nlrtxclient_win64.dll` catalog runs the RTX package's own
add-on Lua (and, since ADR 0336, another subscribed RTX package's add-on Lua) in the **client** realm, hash-checked
from the committed journal. On the dedicated fixture in the branch evidence: 63 scripts, 0 load errors.

- Seen by A: nothing directly, except (i) a runtime Lua error, which GMod may print in the server's console, and
  (ii) userinfo/net items those scripts create.
- Seen by B: everything those scripts register, which §2.1-2.3 lists.
- **Decision: keep the catalog.** It is what makes the remaster's sky, sun, lights and visibility work on servers
  (ADR 0336, the user's decision of 2026-12-03). Removing it would lose RTX on servers and is not needed for the
  false positives. The scripts must instead keep their registers clean, which this branch enforces.
- The menu scripts (R24) run in the engine's **menu** realm only; a server's client-realm Lua cannot reach them.
- `NATIVELOADER_CLIENT_PAYLOAD` is a read-only status table in the client realm (identity, count, errors,
  packages, dropped channels). It is readable by B. **Decision: keep**; dropping it would require rebuilding the
  embedded `bootstrap.lua` inside `gmsv_nlrtxclient_win64.dll` for no anti-cheat benefit, and it names no cheat.

### 2.5 The prelude and the DirectX level (ADR 0246)

- In a multiplayer client realm the companion's `dxlevel.lua` runs before the engine runs that realm's
  `includes/init.lua`, so before any server Lua; `render.GetDXLevel()` answers `mat_dxlevel` (90) instead of
  RTX's 80. This is the feature: servers that refuse DirectX 8 players used to reject every RTX player.
- Seen by A/B: the answer itself (by design); `NativeLoaderDXLevel` (a table with the engine's real answer and the
  switch) is readable by B; `debug.getinfo(render.GetDXLevel)` names the file.
- **Decision: keep the answer and the table.** Hiding the answer would defeat ADR 0246; the table is the
  documented transparency that lets a server owner tell an override from a lie, and Nova has no rule about it.
  ADR 0246's own trade-off stays: a server that checks `render.Supports*` or `mat_info` can still see the real
  state.
- `__NATIVELOADER_CLIENT_PRELUDE` is a raw global only while the prelude runs; it is removed before the realm's
  `includes/init.lua`.

### 2.6 The render guard's hook detours (ADR 0052, ADR 0256, ADR 0257)

- The guard replaces `hook.Call` and wraps `hook.Add` in each client realm, and works inside DLib's and ULib's
  own hook libraries. That is what keeps incompatible add-on render callbacks from breaking the RTX session.
- Seen by B: `hook.Call` is a Lua function whose source is our add-on; `NativeLoaderRenderGuard` is a global;
  a probe can see the wrapper. Nova wraps `hook.Add` itself and checks its own hooks, but our guard neither
  removes nor replaces them; it does not touch Nova's records. No Nova rule fires.
- Seen by A: nothing.
- **Decision: keep.** No server needs it, but removing it would bring back the crashes and visual breakage it was
  written for. The audit records it as visible only to code that already runs in the client realm.

### 2.7 Native modules in the server realm (engine guard, load accelerator)

- `gmsv_nlengineguard_win64.dll` and `gmsv_nlfsaccel_win64.dll` load in a **server realm**, which exists only in a
  game the player hosts (single-player or a listen server). A remote dedicated server never loads them. On a
  listen host they are the host's own server and its owner can see them; that is not "another player's server".
- `gmsv_nlrtxclient_win64.dll` is the menu-realm client bootstrap described above; it is not a server module.
- **Decision: keep.** Nothing to hide from a remote server; a loader change would be needed to make the
  deployment differ, and none is warranted.

### 2.8 The companion's menu realm

The menu scripts run only in the engine's MENU state, in the player's own game. A remote server has no Lua state
there and its client-realm payload cannot reach it. The menu's `__NATIVELOADER_MENU_API` is removed after the
scripts run. **Keep; no change.**

### 2.9 The enhancement packages and the other parts

- **Poolrooms and gm_construct remasters:** the reload commands are gone (branch). Everything else they do is
  client rendering, sky and lights.
- **RTX Water, Glass-Rewrite-Remix, Mount HL2RTX, GMod Seamless Portals Remix, niknaks:** client commands and
  client rendering; the only server-visible items are the third-party userinfo/replicated convars in §2.2. Keep.
- **Model Hotloader:** client rendering and physics; its server modules exist only where the server installs the
  add-on. Its client net messages use channels the server must have registered. Keep.
- **MMD player:** `mmdvmd_play`/`mmdvmd_stop` are server commands of its own server Lua; client commands and net
  messages are its own. Keep.
- **VR:** single-player only by decision (V5 skipped); the `nlvr` channel only reaches its own server module. Keep.
- **Glass:** `nlglass_*` client commands and its own channels; keep.
- A future subscribed RTX package's Lua can still run on servers through ADR 0336. The rule this branch sets (no
  anti-cheat command names, no remote debug runners) applies to the packages this repository builds; another
  author's package is their responsibility, and the item cannot be signed today.

### 2.10 Files, errors and timing

- `data/nativeloader_debug/{probes,out,reports}` were written by the debug runners. After this branch they exist
  only in single-player and on a listen host. Earlier files stay on the player's disk; they are local and not sent.
- `file.Find("addons/*", "LUA")` from B lists our add-on folders (`nativeloader`, `remixbinary`, `nlglass`, ...).
  Renaming them would be a loader and package-format change for no detection benefit; Nova's bad-file list does
  not contain any of these names.
- Loaded modules: `lua/bin` holds `gmcl_*`/`gmsv_*` names; none is on Nova's module list.
- Lua errors: the bootstrap catches per-script load errors and prints them client-side; a runtime callback error
  can still reach the server's console through the engine. The branch evidence measured 0 errors in 63 scripts;
  the residual is documented rather than suppressed (suppressing the engine's error channel would hide real
  faults from players and admins).
- Timing: the RTX work runs at map load and on render hooks; nothing toggles buttons or spams commands, so Nova's
  auto-click detector has no signal.

## 3. What changes

1. **Reused from `codex/rtx-nova-compatibility`:** the reproduction and the two menu actions (ADR 0342), the
   single-player probe gate (ADR 0341), the Nova 1.12.0 operator patch, and the dedicated-server evidence. The
   commits are `76779f7f` and `520a90fd`, cherry-picked onto `main` at `295c5495`.
2. **New (ADR 0343):** the companion's two debug commands are **not registered at all** on a remote server; they
   exist in single-player and on the listen host. The in-command single-player check stays as defence in depth
   (a listen host that later loses its host state still refuses).
3. **New:** a signature audit test over every shipped `concommand.Add` name and Nova's shared signature table
   (kept outside the repository, used as test data from `out/`), so a future command name cannot reintroduce the
   false positive silently.
4. **New:** this plan, the ADR, the report, the handover entry, the changelog line and the roadmap entry; the
   debug script's `.md` and the test harnesses are updated with it.
5. **Not changed, deliberately:** the verified catalog (ADR 0336), the DX level answer and its table (ADR 0246),
   the render guard's hooks, the native modules, the third-party userinfo/replicated convars, and
   `NATIVELOADER_CLIENT_PAYLOAD`. Each has a reason in §2.

## 4. Trade-offs

- **Debugging on a remote server is gone.** After this branch an agent can debug a client only in single-player or
  on a listen host, where the commands still exist. ADR 0336's "reports need no file, any agent can debug on any
  server" is withdrawn for the reports and the probes alike, because the report command is itself a registered
  client command a server can invoke and a probe can see. The user chose invisibility for the debug runners.
- **Console reloads are gone.** Key binds, scripts and server commands that called `poolrtx_reload` or
  `cfrtx_reload` stop working. The action is on the spawn menu's RTX Remix bar, on the map it belongs to.
- **A server can still identify RTX** through `render.GetDXLevel()` (by design), `render.Supports*`, `mat_info`, a
  client Lua probe's `_G` scan, the add-on folders and the userinfo convars of third-party add-ons. None of these
  is an anti-cheat rule in Nova 1.12.0. Complete invisibility from arbitrary client Lua is not achievable while
  the code runs in that realm; the plan and ADR 0343 say so instead of claiming it.
- **The Nova server patch is no longer needed for the two reload names**, but operators on 1.12.0 may still apply
  it; it is kept in the handover folder and is not part of the package.
- **Server features that need the server to run our add-ons** (Model Hotloader physics editor, MMD playback over
  the network, glass tools, VR's server half) still work where the server installs those add-ons; their convars
  stay visible there. Hiding them would break those features on cooperating servers.

## 5. Test plan

Unit:

- `tools/tests/test_server_invisible.py` (new): every `concommand.Add` name in the shipped code is checked against
  Nova 1.12.0's shared signature table when `out/server-invisible/nova-defender` is present (the test skips without
  it and always checks the structural rules); the companion's debug pair is absent for a remote client and present
  for single-player and a listen host; no companion/fixes/glass/VR/load-accelerator client convar is userinfo or
  replicated.
- `debug_commands_harness.lua` gains a `remote` scenario (no commands registered) and registers the commands for
  the `listen` and single-player scenarios; the existing `probe`, `stale`, `names`, `errors`, `reports` cases run
  as a listen host.
- The existing 18 focused Lua tests, `test_render_guard.py`, `test_multiplayer_dxlevel.py` and the C++ tests stay
  green.

Release gate:

- `tools\test.ps1 -Config Release` from the worktree (the Debug gate has the known `fs_accel` failure).

Live, coordinated:

- The dedicated fixture and client copy from the earlier round (`out/nova-compatibility` and the branch's
  `out/nr`), with stock Nova Defender 1.12.0 and `sv_allowcslua 0`.
- Before: the published main package (`0.0.0-dev.20261205080948+4b1302bf`) and the original gm_construct item.
  After: this branch's package and the patched gm_construct item.
- A server add-on runs a client-side probe in the client realm and writes a JSON snapshot: the command table, the
  global names, hook names, net receiver names, `file.Find("addons/*", "LUA")`, `render.GetDXLevel()`,
  `NativeLoaderDXLevel`, `NATIVELOADER_CLIENT_PAYLOAD`, `player:GetInfo()` from the server's side, and the Lua
  error count. The same actions in both runs: join, run `poolrtx_reload` (it exists only before), a map change,
  open the RTX menu, run `nativeloader_debug_report`.
- Record Nova verification and every `Anticheat detection` line before and after; record the server console for Lua
  errors; confirm single-player: sky, lights, the companion menu and the reload action.
- Evidence: `out/server-invisible/`; report: [server-invisible-report.md](server-invisible-report.md). Not tested
  and why is listed there.

## 6. Sources

- [Nova Defender 1.12.0](https://github.com/Freilichtbuehne/nova-defender/tree/1.12.0): licence, signature table
  (`lua/autorun/nova_sh_init.lua`), command and payload checks (`lua/nova/modules/anticheat/anticheatpayload.lua`),
  settings defaults (`lua/nova/modules/config/defaultsettings.lua`).
- [ADR 0052](../decisions/0052-scoped-rtx-multiplayer-bootstrap.md) (the verified multiplayer bootstrap),
  [ADR 0246](../decisions/0246-the-directx-level-servers-see.md) (the DX level),
  [ADR 0336](../decisions/0336-rtx-packages-lua-and-debugging-in-multiplayer.md) (other RTX packages' Lua and the
  debug runners), [ADR 0341](../decisions/0341-rtx-debug-probes-are-single-player-only.md) (the earlier probe
  gate), [ADR 0342](../decisions/0342-reload-map-remasters-from-the-menu-bar.md) (the menu actions).
- The branch's dedicated-server evidence: [nova-defender-compatibility-report.md](nova-defender-compatibility-report.md)
  and [rtx-map-reload-menu-report.md](rtx-map-reload-menu-report.md).
