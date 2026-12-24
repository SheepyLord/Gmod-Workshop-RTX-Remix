# render_guard_harness.lua

Round 4 passes the verified-environment function fixture to the DLib/ULib callback-lifetime cases. The draw fixture includes separate model, surface, panel and particle entry points.

The `i18_*` cases load [render_guard_draws.lua](render_guard_draws.lua.md) before installing the guard. They exercise actual callback wrappers against native draw and builder doubles, including early and late DLib/ULib takeovers. `i18_bench` compares an ordinary cached IMesh draw with the original method using the same native clock workload.

Runs the actual self-contained early guard with mocked native interfaces. Arguments are guard
source and scenario; test_render_guard.py invokes it through LuaJIT. Checks no mutation without
verified early/native-client RTX proof, idempotence, immediate
off switch, legacy PostFX/motion-blur behavior, typed/multi-command pins, reviewed numeric enums,
reserved/invalid allocations, normal texture UI and importer copies, unsupported shaders/depth/MRT,
a "depth-only" color target given its own depth buffer and materials whose refused base texture draws
nothing (`hud_composite`, R27),
sequential and nested views, hook registry/function identity, object self and return values,
quarantine, timer/cvar callback arguments and private diagnostics. Embedded-NUL console names,
command bodies, material names/shaders and material paths must be refused before native mocks.

The local proof is a mocked `native-loader/status.json` (DATA) in the loader's own format: an
active outcome for local RTX starts, another outcome for an RTX-off start, none for a remote
client. `AddCSLuaFile` is counted and must never be called. `ErrorNoHaltWithStack`, `SysTime` and
`FrameNumber` are mocks, so error reports, the quarantine window and frame boundaries are
deterministic.

The multiplayer fixture executes the actual source in a non-global environment with the native
bootstrap's raw verified marker and a scoped hook proxy with its own Add forwarding function.
It requires the real global dispatcher to stay unchanged in the late route, protects only functions whose
environment is that private one (server callbacks, timers and their errors keep vanilla
behaviour), retains loading-hook identity, does not consult the temporary catalog API or
status.json, and reports its later installation provenance. Early-mode registry identity stays
unchanged; late-mode owned render registrations deliberately contain wrappers.
Global/inherited marker counterexamples must perform no mutations; server/menu cases preserve
their existing behavior. This fixture proves neither pre-autorun timing nor pristine MP enums.

A separate multiplayer fixture captures hook.Call before guard installation. Existing and future
owned render callbacks must still quarantine a failing function after three consecutive failures,
run healthy callbacks, and unwind the failed callback's RT push through that cached dispatcher. It
checks object self/returns, same-function re-registration, replacement recovery, the off switch,
an unchanged server entry and original function identity for existing and future InitPostEntity
entries used by native bootstrap replay.

The cleanup fixture preserves a caller's RT/camera/clip/model stacks and viewmodel depth range,
and asserts mesh.End is never used as an abort. No game, GPU, native fault, filesystem/network
write or user configuration is involved. Exit zero prints PASS; assertion failures exit nonzero.

Stack-ownership cases reject consuming unowned caller or active-ancestor layers, preserve a
successful Pre/Post cross-callback balance, and replay a completed RT push after its permitted pop
is followed by an error. A completed camera pop followed by an error instead reports the explicit
unreplayable-state limitation; the fixture does not claim to reconstruct unknown camera defaults.
Nested cases require a parent's failure to unwind a successful child's extra pushes and to undo
a successful child's completed-scope pop once, and restore a child's direct RT change to its
parent's recorded entry target. A failed child's already-cleaned restoration log
must not be propagated and replayed again when its parent fails.

The leak cases model the stock toolgun screen (RT plus 2D camera left open by a failing
DrawToolScreen) over forty frames and forty failing ENT:Draw scopes in one frame: later pushes are
never refused, scopes from earlier frames cannot satisfy a later pop, and a protected callback's
own 33rd scope is still refused and unwound. The hooks case keeps the original error message out
of the guard's records and MsgN lines while the mocked engine error output receives it.

R8 scenarios prefixed r8_ dispatch to [render_guard_addon_replays.lua](render_guard_addon_replays.lua.md)
with shared fake-engine state and counters. Fixtures include VMT text, cached native materials,
material/entity/projector metatables (including native projector removal), render/surface draws,
copies and a failing native allocator. Native bind doubles require material objects, so an invalid
fallback cannot pass silently. One r8_mp_ scenario runs
through the private late installation while invoking the pre-installation dispatcher. The harness
never loads third-party Lua or starts a game. Current combined count: 47 methods, including one
static inventory/hash check, and 49 LuaJIT invocations (24 R8 replay scenarios).
The MATERIAL_RT_DEPTH fixture uses the official shared=0, separate=1, none=2, only=3 constants.

Material review scenarios check real ExoPBR/GPBR reading, hotloader custom-program creation/draws,
all 344 exact bundled virtual paths, untrusted reuse, lookalike labels and the documented identical
source-label collision. Native shader/program metadata is cached and invalidated on mutation.
The r8_material_cost scenario asserts zero added file.Read calls across mixed paths, PNG/JPG,
trusted calls, repeated misses and bindings. Entity repeats add no native resolution or metadata
queries while objects remain live; trusted entity bindings add no resolution. An optional third
argument models minimum milliseconds per failed VMT lookup across 761 mounts. The nonasserting
r8_material_bench scenario permits comparison with an older guard; it emits BENCH JSON rows and
uses QueryPerformanceCounter through LuaJIT FFI on Windows (os.clock elsewhere). See
[bench_render_guard.py](bench_render_guard.py.md) for measurement scope and output.
The hud_bench scenario emits the same rows for a frame of a thousand 2D drawing calls: a menu's framed elements, icons
of twenty add-ons, painters made anew in every frame. It asserts only that everything was drawn. The hot_paths scenario
counts what the guard asks about its callers (`debug.getinfo` by its option string) and fails when a caller that is let
through is named with its line, or its file more than once for a function. It also checks that
replacing a hook changes its file rule immediately, removing it releases the function, a material
reset never needs a caller and a label with an extra line number cannot grant the package's
exemption. The indexed override must preserve the native result count, including trailing nils.
The matrix checks include 269 paired pushes and pops with failed native calls, nil results,
a switch to other scope types, and a final error that must leave the original state intact.
The optional `world_bench` scenario runs five workloads of hooks, resets, indexed overrides,
material setters and matrix pairs. It emits the same JSON rows with an extra `heap_kib` field
measured separately with collection paused, and checks native call counts on each run.

R20-D: ordinary camera closers End/End2D/End3D share tracked scopes; Start3D2D requires
End3D2D. Regression scenario `camera_aliases` checks 257 icon-style pairs, every ordinary
start/closer combination, nested calls, cross-family refusal, virtual pushes and error cleanup.

R20-D also loads the real effect observer on top of the real guard (`effect_observer`), rejects
an untrusted screenspace binding and draw with the original virtual caller, then permits a normal
UnlitGeneric sprite. The observer's renderer forwarding stays in tail position.

Native-mode correction (ADR 0122): End and End3D are equivalent 3D pops, while End2D, End3D2D and
EndOrthoView have separate native counters. Generic Start's type selects its family and cleanup.
The harness models independent modes, checks generic 2D cleanup and optional orthographic scopes,
and refuses wrong-mode closers without a native call. Native color-material helpers also clear
stale inert shader state; forwarding through the observer preserves caller policy.

R20-D raster preview compatibility: suppressed-lighting PostRender model previews use bounded,
cached UnlitGeneric base-texture studio overrides (256 materials, 32 slots) and restore every
owned override on success/error. Entity submaterial strings are untouched. Explicit caller
material overrides retain precedence. The wrapper catches late render.Model definitions and
startup replacements; suppression intent is retained for the protected callback because stock
helpers can reset the flag between draws. Early/late definitions, multiple parts, caller overrides,
returns and exception cleanup are exercised by preview_materials / preview_late.

Preview cache follow-up: use stable material/texture names rather than weak Lua userdata keys;
native lookups can return transient wrappers. The regression repeats 300 preview draws with new
wrappers without exhausting the material budget. The DX7 fallback uses a representative base map
through the global studio override; entity submaterials are untouched and explicit indexed/global
caller overrides retain precedence. Multi-material/custom-shader thumbnails are approximate.

R28: mocks of `render.CapturePixels`, `render.ReadPixel` (the "screen" is a value the scenario changes) and
`surface.CreateFont`, and the `cost_safeguards` scenario (ADR 0143) described in
[test_render_guard.py](test_render_guard.py.md). The guard now makes two client convars (`nativeloader_guard` and
`nativeloader_guard_readbacks`), which the install scenarios count.

GitHub issue 5 (ADR 0210): a `draw.SimpleText` mock and the scenarios `minemod_notice` (the early route, the guard's
dispatcher) and `minemod_notice_multiplayer` (the verified multiplayer route, whose remote dispatcher stays the
harness's own `hook.Call`: the registration filter alone keeps the line off). Both load small stand-ins written for
the test under MineMod's own source labels, never MineMod's code: a `HUDPaint` hook in `lua/mc/cl_resource_packs.lua`
that draws MineMod's texture pack line from `MC.TexturePackPending` and `MC.ResourcePacks`, a `Think` hook in the same
file, and the probe's `screenspace_general_8tex` material with `$vertexshader`/`$pixshader` bound from
`lua/mc/resources/cl_sampling.lua`, described in [test_render_guard.py](test_render_guard.py.md).

ADR 0246: in `dxlevel_fallback` and `dxlevel_present` a global `include` records what the guard includes (in
`dxlevel_present` a `NativeLoaderDXLevel` table, as the client module's prelude leaves it, exists before the guard
runs); in `dxlevel_multiplayer` the private environment carries the recording `include`, as the verified bootstrap's
scoped one does. The `engine_guard` scenario's `include` answers nothing for the prelude's path.

ADR 0256 (DLib's hook library): `dlibTakeover(global)` is a stand-in written for the test, from DLib's documented
behaviour, never DLib's code: hooks kept as records by event, priority and name (`GetDLibTable`), every change
rebuilding the event's list in priority order without the disabled records (`Reconstruct`, looked up at each use), a
plain `GetTable` table, `Call` passing the call to `Call2` looked up at each call; at the takeover the hooks already
registered move over, `GetTable`, `Add`, `Remove`, `Run` and `Call` leave the global table, `DLib.ghook` is set and the
global table reads DLib's (`__index`; `__newindex` writes into it). `dlib_hooks` (the early route) registers an effect
through the guard's filter before the takeover, then MineMod's stand-in, another effect, a `NeedsDepthPass` hook, a
failing render callback that pushes a target, HUDs at DLib priorities, a hook DLib disabled and an object's hook
through DLib; fires the gamemode's loading events through DLib's `hook.Call`; and runs frames, a slow callback, a second
loading event and the off switch. `dlib_hooks_multiplayer` (the late route) has DLib take over before the guard
installs, with MineMod's stand-in and an owned callback registered before it, then an owned and a server callback
after it.

ADR 0257 (ULib's hook library): `ulibTakeover(global)` is a stand-in written for the test, from ULib's documented
behaviour (ULib is CC BY-NC-SA 3.0; none of its code is here): it reads `GetTable()`, then runs a chunk named
`@lua/ulib/shared/hook.lua` with the hook table itself as its environment, as `module("hook")` does, so its
`GetTable`, `GetULibTable`, `Add`, `Remove`, `Run` and `Call` are written into the hook table's fields; the old hooks
are added again at priority 0. Records `registry[event][priority][name] = {fn, isstring}`, the five priority lists made
with an event's first hook, the add-on's own function in a plain table; `Add` checks its arguments, rounds the
priority down into -2..2 and removes the name at every priority first; `Call` runs the priorities in order, reads each
record's `fn` as it comes to it, takes a value only from -1..1, drops an invalid object's hook from both tables, then
calls the gamemode; `Add` and `Run` find `Remove` and `Call` in the hook table when they run. `ulib_hooks` (the early
route) registers an effect through the guard's filter and a failing render callback before the takeover, then through
ULib MineMod's stand-in, another effect, a `NeedsDepthPass` hook, a failing render callback that pushes a target, HUDs
at every priority (the monitors returning values), an object's hook and one of an object that goes away, keeps ULib's
`Add` in a local, fires the gamemode's loading events through ULib's `hook.Call`, and runs frames with a gamemode that
asks for the depth pass, ULib's value rules, hooks added later (through `hook.Add` and the kept `Add`), an
autorefreshed MineMod, a slow callback, a second loading event and the off switch. `ulib_hooks_multiplayer` (the late
route) has ULib take over before the guard installs, with MineMod's stand-in, an effect and an owned callback
registered through it, then an owned callback through the private hook proxy and through ULib's `Add`, and a server's
callback.

`model_reload` (ADR 0338) sets `game.SinglePlayer`, then `game.GetIPAddress`, as the case needs, and calls
`r_flushlod` from a chunk named after wOS DynaBase's file, through `Player:ConCommand` and through an alias; it
counts the commands that reached the engine's stand-in and reads the console notes.

A console variable that is set runs its change callbacks, as the engine does: the guard reads its switch when it changes.

`late_finish` and `late_finish_twice`: a protected callback starts one or two others in coroutines that wait and end after
it. No record of such a callback may be used again, or the guard would walk along its callers in a circle; the harness
ends the process when it does.

`material_changed` counts what `NativeLoaderRenderGuard.MaterialChanged` is told: each setter that can make a material
another kind once, with the guard on and off, and none for a colour, a frame or an alpha.
