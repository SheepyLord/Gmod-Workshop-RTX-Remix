# _nativeloader_guard.lua

The bundled script list covers shared landing calculations and server modules for
character state, foot support, body contact, joint posture and flotation.
Their presence here identifies the source of a callback. The Hotloader controls which realm loads them.

## Draw omissions in RTX sessions (issue 18)

The guard records a refused binding in the active protected callback. On return or error, its records expire. A nested callback can replace a slot with a real accepted bind. Untouched outer refusals resume on return. Outside protected callbacks the frame boundary remains a backstop. Cached public draw aliases still read the current gate, and a bundled requester bypasses another source’s material refusal.

- The current render material governs IMesh draws, immediate meshes, beams, filled boxes and spheres, quads, sprites and screen quads.
- Studio overrides govern manual studio draws and the model preview. Brush overrides apply to explicit BSP brush-model draws. World-leaf overrides are refused at binding. Complete views, panels, emitters, particle effects, HUD/flashlight rendering, lines and wireframes have only the sky omission. Surface material refusals affect textured surface draws. Plain surface shapes and text remain usable.
- Retained mesh builds and vertex/beam emitters stay native. A refused immediate batch closes with colour/alpha/depth writes off and stencil disabled, then restores the observed Lua write state. The normal retained-mesh and model draw paths do no policy lookup beyond the eligibility branch.
- The one procedural exception is a retained draw from `lua/dynsnow/cl_snowmesh.lua` in r55 with the named `dsnow10_fallback_mat` bound. The reversed flat snow blocks lighting. The material itself remains usable elsewhere.

The engine dispatches `PostDraw2DSkyBox`, `PreDrawSkyBox` and `PostDrawSkyBox` according to the active sky. While the companion owns the physical sky, registered foreign sky callbacks run with their drawing suppressed. The scope preserves return values, unwinds on error and respects exact bundled callbacks. Map/add-on-owned skies pass through.

`NativeLoaderRenderGuard.QueryCapability("custom-shader-programs")` returns false for the supported RTX renderer. `QueryCapability("material-bind", material)` reports reviewed bind eligibility. An unknown query returns nil. File presence, native material getters, native shader flags and multiplayer DX-level reporting keep their own contracts.

Bind refusals retain their bounded per-site `[nativeloader] RTX guard:` console diagnostics. The first omitted draw per add-on and kind also produces a compatibility notice. `NativeLoaderRenderGuard.omissions` holds up to 128 records (`addon`, `kind`, `source`, `message`) for the client lag report. [ADR 0279](../../../../docs/decisions/0279-omit-unsupported-draws-and-protect-the-rtx-sky.md)

The round 2 Enhanced sky editor, its Derma page and the four built-in looks are named in the bundled
Lua path list. The guard's rendering checks otherwise follow the existing policy.

[ADR 0387](../../../../docs/decisions/0387-arc9-camos-detail-kept-off-under-rtx.md) adds the RTX fixes'
`lua/patcher/addons/cl_arc9_camos.lua` (ARC9's camos kept off in RTX sessions) to the bundled Lua path list. No guard
function, wildcard or render policy changes.

R24 adds the round's four new shipped Lua paths to the exact bundled-source inventory, as the repository's
completeness check requires: the RTX fixes' `lua/patcher/addons/cl_arc9.lua` and
`lua/remixlua/cl/cl_viewmodel_materials.lua` ([ADR 0135](../../../../docs/decisions/0135-view-model-materials-and-arc9.md)),
and the companion's menu scripts `lua/nativeloader/menu/loading_status.lua` and
`lua/nativeloader/menu/multiplayer_notice.lua` (they run only in the menu realm, never under this guard). No guard
function, wildcard or render policy changes.

R23 ([ADR 0130](../../../../docs/decisions/0130-an-engine-guard-for-lua-start-up.md)) adds three companion
paths to the bundled-source inventory (`lua/autorun/!!!!nativeloader_engine_guard.lua`,
`lua/nativeloader/notice.lua`, `lua/nativeloader/engine_guard_words.lua`) and one step after the
installation decision, outside the late multiplayer route: `pcall(require, "nlengineguard")`, the engine
guard (a material fallback that leads back into its own chain stops the game at "Starting Lua" under RTX)
and the start-up watchdog. On a remote server this early view is the only companion code the client realm
runs, so it loads the module here before any add-on's autorun. It makes the module's one `SetMessage` call,
with the words from [`nativeloader/engine_guard_words.lua`](../nativeloader/engine_guard_words.lua.md) where
this game can include it (a local game; a remote start keeps the module's English), and removes the function
from the table, so no server's Lua sets the text of a native message. `OnGamemodeLoaded`/`PostGamemodeLoaded`
bound the watch (`StartupDone(150)`), `Initialize` and the first tick end it (removing
`native-loader/startup-stall.json` when the start was reported and went on). The statement below that no
require is needed holds for the render guard itself: without the module, nothing else changes. In a local
game [`!!!!nativeloader_engine_guard.lua`](!!!!nativeloader_engine_guard.lua.md) does the same.

R20-B registers the new shipped `lua/autorun/client/nativeloader_upscaling_hint.lua` in the exact
bundled-source inventory. This single inventory line is required by the repository's completeness
check whenever a companion file is added; no guard function, wildcard or render policy changes.

R10-E adds the three shipped eye-white controller/matcher/VTF virtual paths to the existing exact
bundled-source set, permitting its tiny offscreen proxy-hash warmup through the same policy as other
companion rendering code. It adds no wildcard or permission for other add-ons.

Self-contained client RTX guard, identified by NATIVELOADER_RENDER_GUARD_V2. The loader embeds
this exact catalog-SHA-verified file after the supported stock initializer, before autoruns.
No include/require or additional runtime module is needed. The new content hash selects a new
generated cache automatically. NativeLoaderRenderGuard.version=2 makes installation idempotent.
R8 policy: [ADR 0086](../../../../docs/decisions/0086-inert-shader-effects-and-safe-guard-fallbacks.md);
[source audit](../../../../docs/audits/R8-C-addon-compat.md).

## Inputs and installation

- The generated initializer's __NATIVELOADER_RTX_GUARD_EARLY flag and local cache existence proof
  give installation="early". The local loader's DATA native-loader/status.json must report active
  RTX, preventing a listen host's served initializer/autorun from enabling the guard on vanilla clients.
- R19 (proxy F-02): that report must be this start's. status.json stays after the game exits, and a
  start through an off switch (-nonativeloader, NATIVE_LOADER_DISABLE=1, native-loader/disable) never
  runs the loader, so its old "active" used to install the guard in a vanilla session. A report from
  loader 0.14.0 or later (its `loader_version`) therefore also needs the RTX session marker DATA
  native-loader/rtx-session.txt, which the bootstrap holds with delete-on-close for the life of an RTX
  start: Windows deletes it when the game exits, however it exits. It is looked for with file.Exists,
  then with a file.Find listing (which never opens the file). A report from an older loader decides
  alone, as before; with no readable report, the marker alone shows this start's RTX. The decision is
  tested by [loader/guard/tests/guard_session_marker.lua](../../../../loader/guard/tests/guard_session_marker.lua.md).
  Why not a timestamp: GMod's lua_shared.dll links the C runtime statically, so os.clock() counts from
  when that DLL loaded, after the loader's whole start (a deployment can take minutes), and
  os.time() - os.clock() is not the process's start (Windows SDK UCRT `time/clock.cpp`, and
  lua_shared.dll's import table, which names no C runtime DLL).
- An active local start without the early view installs at ordinary autorun, installation="autorun".
- The verified native multiplayer bootstrap's raw marker in a private environment gives
  installation="verified multiplayer bootstrap". It can run after remote server autoruns. Global
  or inherited markers do not authorize installation. This route uses the real _G hook table.
- SERVER/MENU_DLL and RTX-off starts return without mutation or AddCSLuaFile. No native catalog API
  is exposed/consulted by this file. Status-file proof is an accident check, not a security boundary.

Read cfg/nativeloader_session.cfg for declared session pins. The saved nativeloader_guard convar
(default 1) delegates future calls/callbacks to originals at zero. A fresh RTX-off session restores
normal add-on setup; toggling the guard cannot recreate resources skipped earlier in that Lua state.

## Non-throwing capability policy

A deliberate refusal reports one bounded console note and returns safely. It never calls error,
ErrorNoHaltWithStack or callback quarantine. Actual add-on/native API Lua errors are separate.

| Request | Fallback under RTX |
|---|---|
| Invalid, oversized, unreviewed-format, cubemap, effect-owned or reserved shadow RT creation | Shared lazily created 1x1 RGBA8, depth-none engine ITexture; callers can use Width/Height/GetName normally |
| Exact reserved _rt_resolvedfullframedepth name (case/extension normalized) | Source's own getter texture; no recreation/reconfiguration |
| Allocator Lua error while creating the inert target | Reuse an engine screen-effect texture if available; not recovery from OOM/native/GPU failure |
| Loading/creating/reading any material, including DepthWrite, screenspace_general, LUX and custom programs | Original native material, arguments and returns; embedded NUL still receives the safe fallback |
| Untrusted render/surface binding of those shader families/programs | Shared transparent UnlitGeneric engine IMaterial; its mutators are ignored and associated draws stay inert |
| Unsupported copy, MRT bind, material mutation, renderer reload, recursive/invalid view | No values, no native dispatch |
| `r_flushlod` from client Lua (`RunConsoleCommand`, `Player:ConCommand`, an alias or bind) while this process hosts the game (`game.SinglePlayer()`, a `loopback` server address or the listen server's host): a model reload frees the collision data of the server's live physics objects, and the next physics step ends the game ([ADR 0338](../../../../docs/decisions/0338-no-model-reload-from-lua-while-a-hosted-map-runs.md); wOS DynaBase on gm_gmall_2). On another machine's server it passes | Not run; one console note names the add-on |
| Audited rendering/reconstruction/world-building callbacks | Inert; Initialize and API-definition hooks can finish |
| NeedsDepthPass | False, including filtered registrations reached by cached dispatchers |

Supported color IDs are -1,0,1,2,3,4,11,12,16,24,25,27; raw R32F27 is an explicit MMDHL control.
The stock size modes 0-9 and depth modes 0-3 are numeric policy constants, independent of later
add-on enum exports. Depth-only mode 3 is refused, except in a supported color format: R27 allocates that
as a color target with its own depth buffer (mode 1; ADR 0141). Fractional dimensions follow native truncation;
full-frame/HDR modes preserve -1/-1. Rounded-up frame buffers are budgeted at rounded-up dimensions.
Bounds: 16,384 per axis, 64 Mi pixels, estimated 128 MiB color bytes per new target, 128 names and
512 MiB per virtual source file, 1 GiB total tracked Lua allocations. Canonical cache-name reuse
counts once. These estimates omit depth buffers/driver overhead/native allocations; they are not
measured VRAM availability. Exhaustion gets the same shared fallback, never another named target.

Material and CreateMaterial remain native for all callers, including known effect sources. There
is no evidence that loading/reading alone caused the tester's crash. PBR conversion needs the real
ExoPBR/GPBR shader and texture parameters; MMDHL's immediate path creates its own custom programs.
The guard never reads VMT text: plain/trusted/image/repeat loads add zero file.Read calls, and do
not inspect shader metadata or caller paths. Only the existing status/session startup reads remain,
plus (R19) the session marker's existence check at installation.

Untrusted render/surface bindings inspect native GetShader and, if necessary, GetString for custom
pixel/vertex programs or reserved base textures. Decisions and creation hints use weak material
keys; material mutations invalidate cached decisions even while the switch is off. Custom creation
hints survive native fallback shaders and later cached-name reuse with different parameters.
Entity setters resolve their material path through native Material, including !CreateMaterial
references, at the binding boundary. Weak-valued path entries avoid repeat native resolutions
while the material is live. Normal native cold loading, missing-material errors and VMT/Patch
parsing remain the engine's responsibility; Lua does not claim native load-time fault prevention.

The guard embeds 344 exact package Lua virtual paths. A test verifies the table against indexed
package paths/SHA-256 values plus companion/glass Lua, excludes the retired glass add-on and checks
internal collisions. Bindings and material mutations from these paths bypass the new material
policy; target/cvar/scope protections remain. Tests replay every path, including both fixes PBR
readers, the hotloader, companion, nlglass, advanced material editor, bodygroup tools and motion
importer. Untrusted reuse of a material made by one of these callers still encounters the filter.
There are no prefix/wildcard exemptions. Source labels omit the add-on directory, so a different
add-on at an identical virtual path, or code forging that chunk label, can bypass material filters.
Catalog hashes verify shipped bytes, not the runtime source label. This is a compatibility rule,
not authentication or a native permission; details and collision consequences are in ADR 0086.
R14-H adds the companion's new `lua/nativeloader/guide_pages.lua` (the guide's pages; data only) to
the table, which now has 345 paths; nothing else in the guard changes.
R15 adds the companion's `lua/autorun/client/nativeloader_imported_parts.lua` and the two rule modules
it includes, `lua/nativeloader/painted_shadows.lua` and `lua/nativeloader/solid_hair.lua`. With the
files other rounds added since R14-H, the table has 354 paths; nothing else in the guard changes.

Depth/inert textures cannot be bound or copied. Non-nil MRT slots 1-3 are refused, so mismatched MRT
attachments never reach native. Valid slot zero, nil MRT clears, normal color copies and fresh
color targets pass. Suppress incompatible render/surface draws rather than drawing a black overlay
or accidentally drawing with the previously bound material. Unsupported world/brush/entity
material overrides/mutations are ignored; normal material setters and UI drawing remain usable.

The audited GShader, FXAA, SSDO and SSR virtual source paths identify effect callbacks. Life Mod
module-origin APIs are also filtered because its own dispatcher invokes methods directly. GShader's
world/mesh builds and Real CSM's raster shadow Update/enable work are inert. Normal NikNaks color
atlases and ordinary projected lights pass. The two GShader lighting wrappers receive private
FindMetaTable/debug metatable copies with per-object readback, preventing shared native __index
nesting and cached-light resets from editing native tables. Native Remove retires the public
GShader projector-cache entries and rebuilds their indices, avoiding retained removed lamps. Source labels are compatibility policy,
not trusted identity; renamed code needs fresh evidence.

## Session pins and stock helpers

RunConsoleCommand, Player:ConCommand, game.ConsoleCommand and typed ConVar setters enforce pins.
DX/HDR, r_flashlightdepthres and mat_disable_d3d9ex keep the declared session value or captured native value;
mat_antialias and mat_aaquality are always pinned to 0. The critical pins have no source-name exemption.
`r_forcehwlight` is a critical pin at 0: set to 1, it sends every model Source skins on the GPU
through fixed-function hardware skinning, which gives Remix no bones, so player models and other
vanilla characters draw in bind pose around the pelvis (R3-016: Modern House RTX; R8: the
Backrooms map add-on). A player can still type it into the console. RTX map remasters
(`lua/autorun/<name>_rtx.lua`, `lua/<name>_rtx/`) may set the session's `r_novis` pin only: the Backrooms
remaster scopes `r_novis 0` and the fixes' PAS patch to its maps (about 13 ms a frame; 9 FPS with the
session's `r_novis 1` in the R8 field check). A setter called through `pcall` is attributed to the first
Lua caller, not to the native frame.
Quick Bloom's two raster bloom writes and Real CSM's competing raster-world lighting writes are
ignored. Existing noncritical source exemptions and motion-blur read compatibility remain.

Quoted command chains, newlines, toggle/incrementvar/multvar/cycle, alias/bind payloads (four levels)
and embedded NUL are checked before native dispatch. Renderer/video reloads require a fresh RTX
session. Interactive native console writes, existing native aliases and exec-file bodies are outside
this interception. Existing stock DrawBloom/ColorModify/Sharpen/MotionBlur/ToyTown/MaterialOverlay/
Sobel/Sunbeams/Texturize/BokehDOF and halo.Render remain suppressed; Initialize catches late definitions.
Ordinary drawing is not globally disabled.

## Callback and scope behavior

Early/autorun routes contain selected loading/render/UI callbacks through hook.Call. Unrelated hooks
keep registry identity, object self, arguments and first non-nil/six hook returns. The late multiplayer
route contains only callbacks from owned private environments; unrelated server callbacks retain
identity and vanilla errors. The separate capability filter wraps only known effects and depth
registrations (and, since ADR 0210, the known notices described at the end of this file), including
existing entries/new hook.Add, timers and cvar callbacks. Thus a cached
original hook.Call still invokes those policy refusals. This is the narrow ADR 0086 exception to
ADR 0056's server-callback identity rule; it adds no general server-error containment.

Actual failures print original errors/stacks at most once per callback every ten seconds with a
suppressed count. Three consecutive failures within ten seconds quarantine hooks/timers/cvar
callbacks; success resets the streak. Gamemode methods never quarantine. Re-registering a different
function recovers the callback. Per-category records cap at 128; refusal flooding cannot hide errors.

Only observed Lua RT/camera/clip/model pushes are tracked. Ignored pushes create virtual scopes;
their matching pops do not consume caller-owned native scopes. While such a scope is ignored,
primary-target resets and secondary views are ignored too, preserving the caller's target. Repeated virtual pushes share a
counter. A callback cannot pop an active ancestor's/unowned caller's state. Completed Pre/Post
balancing remains legal. Real-error cleanup unwinds only extra known owned scopes and restores
known direct target changes; successful children contribute their chronological actions. Never call
mesh.End as an abort, guess depth zero, or restore arbitrary camera/clip/matrix state. FrameNumber
(or top-level PreRender) forgets stale unowned bookkeeping without native pops. Only live callback
chains count toward the 32-native-scope limit. Sequential stereo RenderView calls pass; nested views
stop at four, and effect-origin views are inert.

## Outputs, side effects and verification

NativeLoaderRenderGuard reports policy, installation, enabled state, blocked/errors/cleanup_errors,
allocations_by_source, allocation_bytes_by_source and allocation_bytes. Notes contain virtual source
locations, one per API/call site, capped at 128 per category; no private paths or exception bodies
enter guard records. Real exception text goes only to the engine error output. APIs/convars/hooks
change in this Lua state. There are no file/config writes, network operations or Steam changes.
This autorun has no process exit code.

`NativeLoaderRenderGuard.WouldRefuse(level)` (ADR 0385) answers whether the guard refuses a screen read or a
screen-space draw made by the Lua function `level` frames above the caller of `WouldRefuse` (a suppressed target scope,
or an add-on whose screen-space effects it keeps inert). The companion's
[nativeloader_view_model_pass.lua](client/nativeloader_view_model_pass.lua.md) moves or leaves out only calls the guard
lets through and passes the rest on to it by a tail call, so the guard still names the add-on. Its dispatcher also runs
`NativeLoaderRenderGuard.BeforeEvent[<event>]` (if set, in `pcall`, with the event's arguments) before every callback of
a guarded event; that file sets `PreRender`, `PreDrawViewModels`, `PreDrawEffects`, `RenderScreenspaceEffects`,
`PreDrawHUD`, `PostRender` and the four renderables events there, which tell the 3D skybox pass by their third argument
([ADR 0431](../../../../docs/decisions/0431-ui-drawn-in-the-3d-scene-keeps-path-tracing.md)).

[The LuaJIT harness](../../../../tools/tests/render_guard_harness.lua.md) executes this complete
production file with fake engine functions. [R8 call replays](../../../../tools/tests/render_guard_addon_replays.lua.md)
use original minimal snippets reproducing eight add-ons' calls, never third-party add-on code.
Forty-seven unittest methods cover 49 LuaJIT scenario invocations and the static path-inventory
check (24 replay scenarios for R8). The [offline cost harness](../../../../tools/tests/bench_render_guard.py.md)
measures 1,200 distinct and repeated paths against a modeled slow 761-mount lookup.
These checks prove CPU policy/contract behavior,
not a GPU/native-fault fix. Foreign remote initializers, earlier native aliases, later API overrides,
direct registry mutations, unknown shaders, native modules, infinite loops and driver failures
remain explicit limits. See Claude's QA procedure in the R8-C report after integration.

R20-D: ordinary camera closers End/End2D/End3D share tracked scopes; Start3D2D requires
End3D2D. Regression scenario `camera_aliases` checks 257 icon-style pairs, every ordinary
start/closer combination, nested calls, cross-family refusal, virtual pushes and error cleanup.

R20-D adds the exact effect-observer autorun path to the bundled-source inventory. No new shader,
format, MRT, depth or allocation exemption is added. Camera closers are installed once per API;
all ordinary starts can be closed by End, End2D or End3D. Composite Start3D2D scopes keep their
own family so a mismatched closer cannot consume a caller's matrix.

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

R27 ([ADR 0141](../../../../docs/decisions/0141-depth-only-colour-targets-and-refused-base-textures.md)): a
"depth-only" request in a supported color format (HUD Mk.2 draws its whole HUD into one and that target over the
screen; stock GMod gives it a color target) becomes a color target with its own depth buffer, with one note in the
new `adapted` records; only the 8-bit color formats (0-4, 11, 12, 16), since default, float, 16-bit and R32F formats
are what real depth passes use. A material Lua created (`CreateMaterial`; `policy.created`, at most 8,192 names) whose
`$basetexture` binding the guard refuses because of the texture itself (not an effect-source caller) is marked by its
name (`policy.setLost`, `policy.lost`): untrusted surface and render bindings of it bind the transparent material and
the draws after them are skipped, rather than drawing its placeholder (HUD Mk.2's `models/debug/debugwhite` covered the
screen); a binding of `$basetexture` that goes through, or `SetShaderAndParams`, clears the mark, and `surface.SetTexture`
ends the refusal of the material bound before it. Loaded materials are shared and keep drawing with their own texture;
bundled callers keep native behaviour. The exact names of targets the guard refused and the engine never allocated
(`policy.refuseName`, cleared by `policy.allowName` on a later allocation, never an `_rt_` name, at most 1,024) are
refused as a `$basetexture` like the inert target, at a material's first creation and in `SetTexture`/`SetString`. The `hud_composite` scenario of
[`render_guard_harness.lua`](../../../../tools/tests/render_guard_harness.lua.md) covers each.

R28 ([ADR 0143](../../../../docs/decisions/0143-read-backs-font-definitions-and-slow-render-hooks.md)), three cost
safeguards. **Read-backs:** `render.CapturePixels` waits for everything the GPU has queued, one to two frames under
the path tracer (20-29 ms a call at 82 frames a second; HyperReal FX's two reads a second were 67 ms of every frame at
7). Each reader (the calling Lua file together with the file that called it, so two add-ons reading through one
shared library are two readers; through `pcall`, the first Lua caller outside the guard) has an allowance of eight
read-backs at once, refilled at 1.25 a second: a batch of eight and a reader that asks about once a second are never
limited. A reader that uses it up (two a second do after nineteen, a pair every half second after eleven) is
refused. Every request counts, made or not: a reader that keeps coming stays refused, and it is let in again when
its requests have fallen back under half the allowance or it has asked nothing for five seconds.
`render.ReadPixel` after a refused read-back answers, without a native read, from the last picture really read by
the same call: the calling line and the render target read, so two targets read through one helper keep a picture
each (eight a reader, further ones share one), kept until the next read-back's first pixel is read. Coordinates are
truncated as the engine does; a pixel the picture does not hold gets the picture's last pixel; while it holds none
the engine's own last picture is read and remembered; a call never made yet is made; a refused picture stops
answering after five seconds without a read-back. A file that reads more than 1,024 pixels of its own picture scans
an image and is never limited (it could not be answered from memory). `render.Capture`, bundled callers and
`nativeloader_guard_readbacks 1` (a saved client convar, default 0) are never limited; 256 readers at most;
`NativeLoaderRenderGuard.readbacks` counts `allowed` and `refused`. A tail call (`return render.CapturePixels()`) is
counted for the function's own caller: the frame is gone. **Fonts:** `surface.CreateFont(name, data)` with the definition the name (without case) already has, made less
than ten seconds ago, is not made again (the engine rebuilds every font's glyph pages on each call: 20 a frame took
a 12 ms frame to 29 ms); a changed definition, other arguments or a table with a metatable go to the engine; 4,096
names at most; `NativeLoaderRenderGuard.fonts.calls` counts the calls left out. **Slow render callbacks:** every
protected callback is timed (two clock reads a call), `PreDrawViewModels` is a protected event now, and one that
takes 4 ms or more of every frame over a window of at least five seconds and thirty frames gets one console line and
a record in `NativeLoaderRenderGuard.slow` (`api`, the hook's `id`, `source`, `ms`, `worst_ms`; 32 at most). A hook
added under a name is counted by its event and name (2,048 names at most), so another function under the same name
continues the count; a hook of an object and a gamemode's function by the function. Nothing is stopped.
**Timers:** `NativeLoaderRenderGuard.timed[wrapper] = fn` (weak keys) tells the guard that one function times
another: its records then name `fn`, a callback the guard leaves out stays left out under its timer, and a hook the
guard stopped after repeated errors stays stopped under it and after it. An entry can only add to what is left out. The `cost_safeguards` scenario of
[`render_guard_harness.lua`](../../../../tools/tests/render_guard_harness.lua.md) covers each;
[`nativeloader_lag_report.lua`](nativeloader_lag_report.lua.md) uses the table and prints the records.

GitHub issue 5 ([ADR 0210](../../../../docs/decisions/0210-an-add-ons-notice-of-the-guards-refusal-stays-off-the-screen.md)),
**notices that only report the guard's refusal.** A known add-on whose own on-screen failure has no other cause than
this guard keeping its shaders inert has that line kept off the screen, matched by the exact virtual path of the
callback that draws it, its event and the add-on's own failure code (`notices` and `policy.notice` in the file). One
entry: MineMod's `HUDPaint` hook in `lua/mc/cl_resource_packs.lua`. MineMod bakes its default texture pack only after
a probe (`lua/mc/resources/cl_sampling.lua`) draws its own shader (`screenspace_general_8tex` with `$vertexshader` and
`$pixshader`) into a 16x16 target and reads six pixels back. The guard refuses that binding as before (ADR 0086); the
samples are the target's clear colour, the bake fails with `resource_sampling_unsupported:[[0,0,0],...]`, and the hook
wrote "Default texture pack is not ready: ..." in the middle of the screen on every map. While `MC.TexturePackPending`
is set and MineMod's last apply job (`MC.ResourcePacks.jobs[MC.ResourcePacks.lastId]`) has failed with an error that
starts with `resource_sampling_unsupported`, the callback is skipped, through the guard's dispatcher and through the
registration filter (so a cached original `hook.Call` and the late multiplayer route skip it too), with one `adapted`
record and one console line. The add-on's state is read in `pcall`: anything unexpected shows the line as before.
MineMod's other failures, its other hooks and messages, other add-ons and `nativeloader_guard 0` are unchanged.
`skipCallback` reads and normalizes a callback's source once for the effect and notice checks. The scenarios
`minemod_notice` and `minemod_notice_multiplayer` of the harness cover each.

ADR 0246 ([the DirectX level servers see](../../../../docs/decisions/0246-the-directx-level-servers-see.md)): after the
installation decision and the engine guard's step, in every route, the guard includes
[`nativeloader/prelude/dxlevel.lua`](../nativeloader/prelude/dxlevel.lua.md) when `NativeLoaderDXLevel` is absent (in a
protected call): the RTX client module normally runs that file in each client realm before `includes/init.lua`, and
this covers a start where it could not hook the engine, early in a local game and after the server's autoruns on a
remote one. The file joins the exact bundled-source inventory. No guard policy changes.

ADR 0256 ([the guard inside DLib's hook library](../../../../docs/decisions/0256-the-guard-inside-dlibs-hook-library.md)),
a Workshop report of 2026-11-21: MineMod's "Default texture pack is not ready" line was back for players with **DLib**
(Workshop 1153306104, gitlab.com/DBotThePony/DLib). DLib brings its own hook library and, when its autorun runs (after
this guard's early install), takes the game's over: `GetTable`, `Add`, `Remove`, `Run` and `Call` leave the hook table,
which then reads DLib's in their place, so the dispatcher and the registration filter are never called again and every
hook added after DLib runs from DLib's own lists. Every protection of the hook layer was gone in those games: the
effects' and notices' skips, the depth pass's refusal, the protected calls and the slow callbacks' records. DLib calls
`hook.Call2` at each call and rebuilds an event's list through `hook.Reconstruct` at each change, both looked up anew
each time; the guard takes its place there (`adopt` in the file) once `DLib.ghook` is the hook table and `hook.Call` is
no longer in it: at its install where DLib came first (the late multiplayer route, the autorun route), else at the first
of `PreGamemodeLoaded`, `OnGamemodeLoaded`, `PostGamemodeLoaded`, `Initialize`, `InitPostEntity` or `OnReloaded`, before
anything draws. Its `Reconstruct` wrapper wraps the records' callbacks before DLib builds a list: a callback of an event
the dispatcher protects runs through `protectedCall` with its hook's name (in the late route only an owned callback of a
late event), `NeedsDepthPass` and every other event's through the filter. Each event's list is rebuilt once at that
moment. Its `Call2` wrapper (not in the late route, which leaves the remote server's dispatcher as it is) answers
`NeedsDepthPass` with false and counts the frame at `PreRender`, as the dispatcher does. DLib's order, priorities,
disabled hooks, post modifiers and object hooks stay its own; `hook.GetTable()` still gives the add-ons' own functions,
since only DLib's records hold the wrappers. The gamemode's own methods run as DLib runs them, without the dispatcher's
containment. Wrappers the guard made (`guardWrappers`: the filter's, `callback`'s, its own) are never wrapped twice; a
DLib reloaded by autorefresh is found again at `OnReloaded`. One `adapted` record and one console line:
`[nativeloader] RTX guard: hook library: DLib runs the game's hooks from its own lists: the guard's protections run
inside them (lua/dlib/modules/hook.lua)`; `NativeLoaderRenderGuard.hook_library` is `"DLib"`. The scenarios `dlib_hooks`
and `dlib_hooks_multiplayer` of the harness, with a stand-in that takes the hook library over as DLib does, cover each.

ADR 0257 ([the guard inside ULib's hook library](../../../../docs/decisions/0257-the-guard-inside-ulibs-hook-library.md)),
the follow-up of the DLib check: **ULib** (ULX's library, Workshop 557962238, github.com/TeamUlysses/ulib) takes the
hook library over from its client autorun as well, its own way. `lua/ulib/shared/hook.lua` reads `hook.GetTable()`,
runs `module("hook")`, whose environment is the hook table itself, and so writes its `GetTable`, `GetULibTable`, `Add`,
`Remove`, `Run` and `Call` over this guard's dispatcher and filter; it adds the hooks registered so far again at the
default priority. The engine keeps the dispatcher it finds after the autoruns, ULib's, so every protection of the hook
layer was gone in games with ULib, as with DLib. ULib's `Call` runs `hook.GetULibTable()`'s records,
`[event][priority][name] = {fn = ..., isstring = ...}`, priority by priority from -2 to 2, reading each record's `fn`
when it comes to it, and ignores the values of -2 and 2 (the monitors). The guard works inside those records
(`adoptULib` in the file) once `GetULibTable` is a field of the hook table itself (DLib's alias is read through
`__index` and does not count) and `hook.Call` is still there: at its install where ULib came first (the late
multiplayer route), else at the first loading event, as for DLib. Each record's `fn` is wrapped by the same rule as
DLib's callbacks (`wrap`: through `protectedCall` with its hook's name, in the late route only an owned callback of a
late event, or through the filter). Every record ULib makes later is wrapped as it is put in place: ULib's `Add`
removes the name at every priority first, so a new record is a new key in a priority list, which the guard watches
(`watchNames`, a metatable on each list whose `__newindex` stores the record and wraps its `fn`; `watchEvents` on the
registry for a new event's lists). That covers ULib's `Add` however it is reached, also a reference an add-on kept; a
list that already has someone else's metatable is left to the next loading event's walk. Outside the late route, and
where this guard's own dispatcher (`dispatcher`) does not still stand first, two hooks of its own at ULib's priorities
do the dispatcher's other jobs: `NeedsDepthPass` `nativeloader_guard_depth` at -1 answers false while the guard is on
(before the add-ons' answers and the gamemode's), `PreRender` `nativeloader_guard_frame` at -2 counts the frame
(`frameBegins`). ULib's priorities, monitors and removal of gone objects' hooks stay its own, its functions stay in the
hook table, `hook.GetTable()` and `hook.GetULibTable()` give the same tables, the plain one still with the add-ons'
own functions; the gamemode's own methods run as ULib runs them. One `adapted` record and one console line: `[nativeloader] RTX guard: hook library: ULib runs the
game's hooks from its own lists: the guard's protections run inside them (lua/ulib/shared/hook.lua)`;
`NativeLoaderRenderGuard.hook_library` is `"ULib"`. The companion's lag report times what a ULib record holds and puts
it back. The scenarios `ulib_hooks` and `ulib_hooks_multiplayer` of the harness, with a stand-in that does what ULib's
hook library does, cover each.

**The guard's wrappers, recorded for reports (the code validation of 2026-12-01).** `NativeLoaderRenderGuard.originals`
(weak keys) maps each wrapper the callback filter makes, every sky hook and the gamemode's sky methods among them, to
the function it stands for. Only the lag report reads it: a report line names that function instead of the guard, and
a gamemode sky method the guard wrapped again around the report's timer is put back as the report found it. Nothing
the guard allows or leaves out follows from this table.

**A drawing call's caller, looked up once.** `surface.SetMaterial`, the textured `surface` draws, the `render` material
bindings, screen quads and state changes ask two things about their caller: whether its file belongs to an effect add-on
and whether the package ships it. Both belong to the file, and a function never changes its file, so `policy.caller`
remembers the answer for a function (weak keys) and, for functions made anew every frame, for a file. Only a refusal
still builds the file and line name (`caller`), which every one of these calls did before (ADR 0511). The scenario
`hot_paths` of the harness counts the lookups; it fails with the guard as it was.

The function itself is found with `setfenv(level, getfenv(level))`, which gives the function at a stack level its own
environment again and answers with it. `debug.getinfo` makes a table for that, 448 bytes for each drawing call. A native
caller has no environment to set; then, and only then, `debug.getinfo` is asked as before.

**What the common path of a drawing call does.** The switch `nativeloader_guard` is read when it changes (`guardOn`), not
at every call. A material no rule stands against is remembered (`plain`, weak keys) until a setter, a creation hint or a
lost base texture concerns it. Records of callbacks (`protectedCall`) are used again unless they hold scopes, but never one from before a
callback ended out of order (one that waited in a coroutine: `late_finish`), and no walk along the callers goes farther
than 64 steps; and
`cam.Start3D`'s arguments are looked at without a view table. None of it changes an answer: 600 random programs, a million
native calls, answers and records, came out the same with the guard before and after.

**For other files of the package.** `NativeLoaderRenderGuard.MaterialChanged(material)`, when set, is called after a
setter of a material changed its shader, its flags or its base texture (`SetShader`, `Recompute`, `SetDynamicImage` and
the parameters that make a material an effect), with the guard switched off too, never for a change it refused. `_nativeloader_effect_categories.lua` sets it.

**Render callbacks and material changes.** The guard remembers which effect or notice rule
matches each hook function. It still checks the event and the notice's current state on every
call. A replacement function gets its own check, including one put directly into the hook table.
Material setters and indexed overrides remember the calling function's source classification.
They still check each material and its arguments, and report the actual line of a refusal.
Both caches use weak keys so a removed function can be collected. Clearing a material override
still reaches the engine and clears the corresponding refusal without looking up a caller.

**Balanced render scopes.** A matrix, camera, clipping or render target pair forwards native
results directly on the Lua stack. If a pop closes the last action in its own callback's undo log,
the next push in that callback can reuse its record. A virtual push, a push owned by another
callback or one followed by other logged work keeps the original cleanup and restoration rules.

The Model Hotloader server controller is listed separately in the package file inventory.

## Live material refresh

A shader change invalidates cached names and bind checks. Creation hints, allocation limits,
rejected textures and command guards remain. Accepted local material overrides on a client-only
model are readable by slot for its studio draw, since its networked name can be empty. The built-in
postprocessing and halo entry points run in the active Source view. The fixed preview workaround
applies only on the traced side. There is no new general shader or native command API.

The stock DX9 family enables screen effects and previews at the player's selected
level. The version indicator is independent of these capabilities.

Direct Sobel bindings in HUDs use the same RTX refusal as other unsupported draws, including new materials with
the Sobel shader. Only the current binding is skipped. A plain material draws immediately afterwards. Switching
to Source allows the effect, including on materials created while RTX was on. Each Sobel binding reads the
current shader mode because a HUD can draw before the next Think announces a change.

Every `IMaterial` write that passes the checks is also reported, with the file of its caller, to
[`_nativeloader_material_writes.lua`](_nativeloader_material_writes.lua.md), whether the guard is on or off:
a renderer switch makes the materials anew, and that file writes the values again. The refused ones are not
reported. `NativeLoaderRenderGuard.MaterialWriters` holds the setters below the checks for it.

The packaged paths include the opt-in Life diagnostics and the recording index parts. Existing
rendering rules and the exact-path checks are unchanged.

The Lua guard pins `mat_antialias` and `mat_aaquality` to zero even after a nonzero previous setting. Only the player's direct controls can request MSAA in an unscaled Source view. [The menu script](../nativeloader/menu/renderer.lua.md) turns it off where it does not fit; the game itself refuses both names to client Lua.
