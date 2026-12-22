# 0346: Verified client Lua keeps its own global table

- **Status:** Accepted, merged into `main` on 2026-12-06 with `codex/rtx-server-si` (`a8c4f92c`); proposed 2026-12-05 on `codex/rtx-server-trace`. The user authorized a package DLL approach and asked that server-sent Lua see no RTX traces while local RTX keeps working. The full request is **not yet met**.
- **Amends:** [ADR 0052](0052-scoped-rtx-multiplayer-bootstrap.md)'s owned script environment, [ADR 0246](0246-the-directx-level-servers-see.md)'s native prelude hook, and [ADR 0336](0336-rtx-packages-lua-and-debugging-in-multiplayer.md)'s public `NATIVELOADER_CLIENT_PAYLOAD` record in a remote realm. Their accepted text is unchanged.
- **Scope:** The packaged RTX client module built from `loader/client`, its embedded `bootstrap.lua`, and adjacent tests. No `winmm.dll`, field install or server code changes.

## Context

The earlier PoC dedicated server's `AddCSLuaFile` probe found 18 RTX-related client globals despite the branch's removal of package-specific userinfo and Nova's two command detections. The verified bootstrap's environment forwarded every ordinary global assignment to GMod's real `_G`, and it published package names, errors and missing channels as `NATIVELOADER_CLIENT_PAYLOAD`. A server-sent script shares that client state. The [injector feasibility review](../handover/server-invisible-injector-feasibility.md) records the environment and registry escape tests and the unsupported second-client-interface route.

## Candidate decision

The module's existing checked prelude hook still runs the companion's verified prelude before the engine's `includes/init.lua`. A second checked hook observes `ILuaInterface::RunStringEx` (slot 111). A native `VerifiedScope` labels calls from the catalog's prelude and bootstrap; other top-level calls on the known client state are labeled `external_client`. All source and return values pass through unchanged. The label is not yet used to change server code's API answers. It does not follow a later hook, timer or net callback; `external_client` is not proof of server ownership.

The verified bootstrap copies the client realm's current globals into a private table, uses it as `_G` for every owned catalog script, and sends their ordinary global assignments there. Owned scripts and callbacks share that table, including subscribed RTX enhancement packages. Reads of existing engine or server globals still fall back to the real table. The completion record goes into the private table and is passed to the native `finish` callback instead of being published in the real `_G`. Single-player and listen hosts finish before this forced bootstrap and retain normal add-on loading.

The next experimental pass gives the owned scripts a scoped `concommand` table. Their `concommand.Add`
callbacks stay in an owned table and are callable from their own `RunConsoleCommand` and `concommand.GetTable`
routes; unrelated calls delegate to GMod. The engine's public table does not register those Lua callbacks
on a remote client. This does not change native module command registration. A server script that can
inspect an owned callback's environment can retrieve the scoped table and its upvalues, so this is not a
deliberate-probe isolation design.

This changes no general GMod API answer. It does not hide native globals, shared hook or command registries, net receivers, deployed files, the Workshop subscription, the renderer, or gameplay state. The candidate is a reduction of one measured class of probes, not an assertion of complete invisibility.

## Evidence and remaining work

- Focused native catalog suite: 72 cases, zero failures, including the origin hook's checked install, passthrough, verified/external labels and state reset. The Lua bootstrap suite: 10 tests, zero failures, including owned global sharing and public-table absence.
- The candidate GMA `0.0.0-dev.20261205202815+originprivate` validated under `out/server-invisible/releases/`. Stock Nova Defender 1.12.0 on the disposable LAN dedicated server with `sv_allowcslua 0` completed verification with zero detections. Its server-sent client probe found **3** RTX-related globals rather than 18: `NativeLoaderDXLevel`, `RTXDebug`, `RemixConfig`. It still found 226 package-prefixed commands, 155 related hooks, 60 net receivers and both an add-on and module file. The Poolrooms and gm_construct remasters reported 116 and 107 lights in the client log; their public `PoolRTX`/`CFRTX` tables were absent from that probe. Raw evidence: `out/server-invisible/origin-private/`.
- A PoC single-player session on the same candidate had RTX started, the physical sky ready, 116 Poolrooms lights before and after **Reload Poolrooms RTX**, the companion menu present and the host debug command still registered. The first screenshot attempt failed because that Python environment lacked Pillow; a second no-screenshot run completed normally and wrote `out/server-invisible/fixture-fresh/steamapps/common/client/garrysmod/data/nl_sp_privacy.json`. No field install was touched.
- A two-slot listen-host run on the same candidate exited normally. The host server read the saved Hotloader collision flags 7, frozen true, NPC health 125, prop collision `all` and material editor RTX protocol 3; the corresponding project userinfo fields were empty. Evidence: `out/server-invisible/origin-private-listen/` and the fixture's `data/nl_host_probe.json`.
- A deliberate server-sent Lua probe recovered the private table from `getfenv` on registered RTX hook callbacks. It found 44 RTX-related names there, including `NATIVELOADER_CLIENT_PAYLOAD`, and read the package id from `DATA/native-loader/status.json`. It also found 174 commands by its narrower prefix rule, 287 related hook IDs, 59 net receivers, both a deployed add-on and client module, the DX prelude's Lua source, and shader support false. These are not comparable counts to the earlier broader command/hook matcher; they are independent visible routes. Evidence: `out/server-invisible/injector-feasibility/deliberate/`. This **contradicts** the user's deliberate-probe requirement.
- The same probe on a vanilla client copy of the PoC, after journaled package uninstall and preservation of its remaining project files under `out/server-invisible/vanilla-baseline-backup/`, found zero RTX-matching commands, hooks, receivers and registry names, no package files, a native `render.GetDXLevel` at 95 and shader support true. The RTX candidate differed on 14 recorded fields (`out/server-invisible/injector-feasibility/vanilla-vs-rtx.json`). Both short runs ended before Nova verification; they do not replace the longer Nova acceptance run.
- The full `tools/test.ps1 -Config Release` gate ran from this worktree and did **not** pass: 61/63 CTests (both loader-update `junction` cases timed out waiting for installation) and 2,698 Python cases (3 scratch-folder rename failures, 3 missing-Pillow errors, 56 skips). The three rename cases passed together on isolated rerun; the three image cases passed with the already installed Python 3.12/Pillow environment. Log: `out/server-invisible/injector-feasibility/release-gate.log`. A listen-host regression has not yet run.
- The native origin label does not yet prove a trustworthy server-code boundary, and the server probe still has many independent RTX traces. The user's full invisibility acceptance test remains open.

## Experimental private-command follow-up

The follow-up GMA `0.0.0-dev.20261205210102+privatecommands` was built under this worktree's `out/`
(3,508,054,840 bytes; SHA-256 `e75129a1163fd71bbc9d2442356f6558365b02705a59466e9be783e760364316`).
Ten bootstrap tests passed. With the same disposable dedicated server and fixed actions, the public
`concommand.GetTable()` probe found **zero** package-prefixed client names on Poolrooms and gm_construct,
from 226/231 in the earlier candidate. Stock Nova 1.12.0 completed verification without a detection;
the client log reported Poolrooms 116 lights and gm_construct 107 created lights. The RTX menu reload actions
were present. Single-player kept RTX, the physical sky, the menu, the reload action, 116 Poolrooms lights and
the host debug command. A two-slot listen host kept saved Hotloader and material-editor settings with their
project userinfo fields empty. Evidence: `out/server-invisible/{privatecommands,privatecommands-sp,privatecommands-listen}`.

The deliberate server-sent probe also saw zero names in the *public* command table, but it obtained the
owned table from a registered sky or Poolrooms hook callback's environment and found **174** names by its
narrower predicate; `debug.getupvalue` reached the same table. It still found 287 related hooks, 59 net
receivers, 44 owned private globals, the package files and the DX prelude. In one run `hook.Add` pointed
to the RTX render guard rather than Nova's wrapper, an additional observable integrity difference.
Evidence: `out/server-invisible/injector-feasibility/command-escape/`. The candidate GMA passed `nlctl verify`
(2,431 archive files). The exact-source Release gate returned failure: 61/63 CTests, with the two known
loader-update junction timeouts; Python ran 2,698 tests with four scratch-folder `WinError 5` failures,
three missing-Pillow errors and 56 skips. All four rename cases passed together under the gate's Python
on isolated rerun, and the three image cases passed with the installed Python 3.12/Pillow environment.
Log: `out/server-invisible/injector-feasibility/release-gate-privatecommands.log`. The full gate is not green.
The user's full deliberate-probe and zero-traffic objective remains unmet.
