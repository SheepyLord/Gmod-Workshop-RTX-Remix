# Can a client Lua injector make RTX invisible to arbitrary server probes?

2026-12-05. Branch: `codex/rtx-server-trace`. This review concerns an RTX client on another player's dedicated server. It uses the package source and the already recorded dedicated-server/client probe; it changes no game code or installation.

## Result

There is no credible package or DLL change that can guarantee that **arbitrary server-provided Lua** sees a vanilla client while RTX and the enhancement packages continue to run. A native module can intercept an early Lua entry point, but that is only one of several execution routes. Hiding selected API answers would make selected probes pass; it would not establish the requested universal invisibility. The existing branch achieves the narrower, measured result: no package-specific userinfo at idle join and no detections from stock Nova Defender 1.12.0 in the tested sequence.

The test server's own client probe, sent with `sv_allowcslua 0`, still found 18 RTX-related globals, 226 package-prefixed commands, 159 related hook IDs and 60 add-on net receivers on `gm_poolrooms`. It also found the deployed add-on and a client module through `GAME`, plus loader status and session files through `DATA`. These are actual client-realm observations in `out/server-invisible/after/nl_surface_gm_poolrooms_before.json`, not extrapolations from source. `docs/handover/server-invisible-report.md` records how that run was made. The PoC package was deployed locally, so its empty `engine.GetAddons()` subscription result does not test a player's real Workshop subscription.

## Why the injector does not create a private view

1. The package module already hooks the shared Lua interface before `includes/init.lua` and runs its DX prelude before server code (`loader/client/prelude.cpp` and `module.cpp`). That proves an early hook is possible. It does **not** mark every later execution as “server Lua.” The engine runs delivered files, `Player:SendLua` can execute strings, and a server's script can install net, hook and timer callbacks that run much later. A custom packer can deliver more code through those callbacks. Hooking `FindAndRunScript` or `RunStringEx` alone misses those descendants; tracing their provenance across all Lua and native calls would require changing the semantics of the shared VM.
2. A Lua environment around a detected script only changes ordinary global lookup. The current RTX bootstrap uses `setfenv` for verified package scripts, but its environment writes globals to `_G` and registers callbacks in GMod's shared hook, command and net tables (`loader/client/bootstrap.lua`). A server script in the same client state can inspect those registries, obtain references before a wrapper is installed, call the engine's other APIs, or inspect file search paths. Replacing `_G`, `file.Find`, `concommand.GetTable` and similar functions for one script is an incomplete, observable detour.
3. A separate private Lua state would need bridges for the engine's client rendering, entities, prediction, materials, tools, VGUI, hooks and net functions to retain the current enhancements. The menu state is already separate, but cannot run the client rendering features. Even a complete private-state port would leave the Workshop subscription or deployed files visible through the real client state. A server-sent script can request a render-target capture or inspect actual gameplay effects; whether GMod's capture contains Remix's final path-traced frame is untested here. Running all server add-ons in a fake second client would break their interaction with the real game and still leave indirect timing differences.
4. Rewriting outbound probe replies is not a general solution. Servers define their own net messages, payload formats and challenges; legitimate server add-ons use those same channels. A response filter cannot know which arbitrary future result to change without understanding and effectively reimplementing each server's code. It would also change gameplay messages unrelated to the RTX package.

An ignored LuaJIT harness at `out/server-invisible/injector-feasibility/probe.lua` tested the tempting `setfenv` route. A server chunk given a vanilla-looking `_G` and `hook.GetTable()` saw neither the RTX global nor the RTX hook, while an ordinary local chunk still saw both. The server chunk then called a local callback, whose own environment read the real `_G` and returned that RTX was present. The four assertions passed (`direct_global=false`, `direct_hook=false`, `callback_leak=true`, `local_global=true`). This is a Lua 5.1 environment test, not an in-game result. It shows why a wrapper on the server's initial chunk alone does not carry the filtered view through functions it calls.

A follow-up **in-game dedicated-server test** used the existing PoC package on a disposable LAN-bound server with stock Nova Defender 1.12.0 and `sv_allowcslua 0`; the client ran on the hidden desktop. An `AddCSLuaFile` script created a filtered environment for a compiled probe. Its direct `NativeLoaderRTXStart` and `hook` reads returned absent, while its call to `debug.getregistry()._LOADED._G` still found `NativeLoaderRTXStart`. A local read in the same client state found it too. The probe's source was the server add-on's client file, and Nova verification completed without a detection. Evidence is `out/server-invisible/injector-feasibility/live/{nl_origin_probe.json,dedicated.log,client.out.log,session.json}`. This tests the environment design; it is not a DLL injector and does not test every GMod API. The server ran in a minimised visible-desktop console because `srcds` fails on the hidden desktop; no Workshop subscription or download was made.

The supported *second client Lua interface* route also fails on this engine build. The PoC `bin/win64/lua_shared.dll` has SHA-256 `56fa0a521a4691d72d842e95d34c67db861df22ce34d46b1e6bb02735fbb8062`. Static analysis of its `ILuaShared` vtable found `CreateLuaInterface` at RVA `0x135a0`: it allocates an interface and stores its pointer at `this + 0x78 + (realm & 0xff) * 8`. `GetLuaInterface` at RVA `0x14110` reads `this + 0x78 + realm * 8`. Thus a second `CreateLuaInterface(CLIENT, …)` would replace the pointer the engine uses for its real client realm; the API is not a separate, non-invasive shadow state. This is decompiled shipped-binary evidence, **not** a runtime experiment, and does not rule out a raw LuaJIT state with a separately built GMod bridge. REA evidence: `ev_252e338f55343d753f17c30d0df184756335f5da55019729f5eeec742986a620` and `ev_dc63755748947458c51e2c4c2f3670650b191ab4fe7188ef9961dff52209be0c`.

These are independent counterexamples to a simple injector or API filter. A proposal that filters only a known list of signatures can be evaluated as compatibility work for that list, but cannot be called “invisible to servers and server-side Lua.” No design in this repository has established how to make every observable client behavior match a vanilla client while RTX and the enhancements remain active.

## Work that can still reduce false positives

- Keep project-origin client-to-server traffic, userinfo, server command calls and client Lua errors at zero in an unrelated remote session. Measure tool actions separately because they intentionally cooperate with a server and may expose model/entity state.
- For a reported anti-cheat, obtain its exact detection result or a reproducible server-side probe, then remove the particular accidental signal without spoofing unrelated GMod APIs. Compare RTX and vanilla PoC clients on the same server, map and action sequence.
- Preserve the existing DX-level compatibility answer while testing its known limitation: `render.GetDXLevel()` returns the start setting in multiplayer, whereas shader support and the RTX-specific `NativeLoaderDXLevel` table remain observable. Removing or disguising one does not prove a clean client.
- Consider reducing diagnostic globals and redundant commands only where they are not public interfaces for the package or other add-ons. Test each change in single-player, listen-host and dedicated-server sessions; record any residuals.

No DLL injector was implemented in this review. The LuaJIT and dedicated-server tests ruled out a per-chunk environment as a complete boundary; the earlier dedicated-server run exercised a broader server-provided client probe against the final branch candidate. A later bounded compatibility change should have its own before/after live run.

## Follow-up: early retained CLIENT state (2026-12-05)

The earlier manager-slot finding remains correct, but it did not rule out retaining an interface
created **before** the engine installs its own CLIENT pointer. A PoC-only package DLL did that.
With the real game's callback, the second interface ran an independent simple script, and its
close left the engine's pointer intact. That refines the earlier claim of impossibility.

It did not provide an isolated *GMod client*: `CLIENT`, `hook`, `render`, `file`, `net`,
`LocalPlayer` and `GAMEMODE` were nil. Calling the game's interface-taking library registrar
from the package DLL still left those APIs nil and caused 68 Lua errors in the real client,
versus zero without that call. The game's class initializer uses a process-wide real-client
pointer. This route failed the user's safe-coexistence gate; the previous package candidate was
restored and exited normally with zero Lua errors. See [ADR 0350](../decisions/0350-second-client-interface-fails-the-poc-isolation-gate.md)
and `out/server-invisible/shadow-spike/`. Server-origin classification and descendant callbacks
were not proved, so no remote server Lua was routed into the second interface.

## Follow-up: same-state result filtering (2026-12-05)

An origin-aware result filter was tested only as a **non-filtering provenance trace**. A
dedicated server's downloaded files were distinguishable in the controlled PoC by an engine
`!` path prefix, but `client.dll` routes `SendLua`, `BroadcastLua` and local `lua_run_cl` through
one `LuaCmd` handler. A net receiver's `CompileString` path also bypassed the observed
`RunStringEx` entry. The chosen rule was to filter proven server code only; these observations
cannot authenticate every such execution or its later callbacks. [ADR 0351](../decisions/0351-server-lua-result-filter-fails-origin-gate.md)
and `out/server-invisible/provenance/` record the gate failure. No result rewriting shipped.

## Follow-up: stock-function clones still need live state (2026-12-05)

The user later accepted treating every inbound `LuaCmd` as server-delivered. A package DLL
prototype carried one environment through controlled server files, delayed callbacks and
dynamic compiled code. It also cloned the game's stock `hook.GetTable` and
`debug.getregistry` with the same dumped bytecode/source and new filtered upvalues. That fixed
the first function-integrity probe, but the cloned hook function returned a snapshot: an old or
fresh result missed a hook the same server script had just added. Without filtering both
results were live. The [ADR 0352](../decisions/0352-same-state-filter-fails-live-hook-semantics.md)
and [gate report](server-invisible-report.md#same-state-filter-live-hook-gate-2026-12-05)
record why this view was not shipped. It does not prove that a new private hook dispatcher or a
fully synchronized table cannot be built; neither was established here.
