# nativeloader_renderer.lua

Client autorun: switches a running map between RTX path tracing, the default, and Vanilla (Source). It needs an RTX start of
this computer's loader and an [engine guard](../../../../../engine_guard/README.md) and runtime that have the switch. In an
older package it registers nothing.

- **The choice** is `nativeloader_rtx` (1 path tracing, 0 Source), the checkbox **RTX path tracing** in the RTX Remix tab
  ([the menu script](nativeloader_menu.lua.md)); `nativeloader_rtx_toggle` changes it. It holds for this game process, over
  every map, and is never saved: a new start is always RTX. The [home page](../../nativeloader/menu/renderer.lua.md) sets it
  before a map starts.
- **A switch stops the game for a few seconds, longer with many add-ons**: the engine reads every material again
  ([ADR 0599](../../../../../docs/decisions/0599-source-materials-on-the-live-device.md)).

## The two checkboxes

With the [renderer intent bridge](../../../../../engine_guard/README.md#renderer-intent),
**Raytracing Enabled** under **Alt+X > Rendering > General** changes the same choice as **RTX
path tracing** in the spawn menu. Opening either panel leaves the renderer alone. A selection from
either panel replaces the previous selection. Both show the desired mode while it waits. The overlay
also shows which view last completed. Neither checkbox writes a Remix option or saves a file.

The runtime accepts an absolute selection with a new request number. The client reads it on the
same timer and active polls as the renderer flags. Reflecting the selection to the cvar produces no
second request. The client confirms only that number after a matching world scene, the material
replay and the shader event. In Source it also waits for the shadow delay. A second click during a
return still waits for the return to finish. Leaving the map retains the latest selection, including
a click that Lua has yet to read.

A refused switch, failed replay or a missing shader family or world frame sends both controls back
to the last confirmed choice. The console names the cause. A new choice retries. A stalled handoff
cannot be confirmed by a frame from the opposite renderer. Replay failure follows the installed
material family until a reload. A reversal to the last good view before the next `Think` restores
it immediately on a guest too. Its next switch observes the usual pause. A timeout
needs six seconds and at least eight frames without progress. Loading, a covering menu, a poster
and the guest cooldown have separate waits. Slow shader compilation during a normal RTX start
can delay the first view without a timeout. Only the one-second timer checks that wait.
See [ADR 0762](../../../../../docs/decisions/0762-one-renderer-choice.md).

Without the bridge the spawn menu keeps the older behaviour. In the new GMod runtime the Remix
checkbox stays disabled until a client with the bridge takes charge. Fixed-only and VR starts keep
their respective restrictions.

## Cost with RTX on

Nothing runs from frame to frame. A change of a setting wakes the poll (`Think`, ten looks a second), and it goes away again
once the traced picture has settled. A timer looks once a second and takes back a Source view that no choice here asked for.

## The way to Source and back

The runtime reports what it submitted last, apart from what was asked of it, and each step waits for that report.

1. **To Source.** Ask the runtime for the rasterised view. From the first such frame `NativeLoaderRasterActive` is true, the
   settings below hold and `NativeLoaderRendererChanged(false)` runs. One frame later ask the guard for Source's shaders:
   this is the freeze. After it `NativeLoaderDX9Active` is true and `NativeLoaderShaderChanged(true)` runs.
   `NativeLoaderSM3Active` also needs a world draw with both 3.0 programs in this visit. Shadows come at least 0.55 seconds
   and four frames after the visibility or the materials changed: together with either they can end the game.
2. **Back.** Clear `NativeLoaderDX9Active`, take the shadows off and ask for the fixed shaders (the second freeze);
   `NativeLoaderShaderChanged(false)`. Put the settings back, clear `NativeLoaderRasterActive`,
   `NativeLoaderRendererChanged(true)`. A fifth of a second later, when the console has run those commands, ask for path
   tracing and wait for a traced frame. A return that has begun is finished before a new switch starts.

**No picture without Lua's values.** The engine makes the materials anew at the start of a picture, after `Think`, and what
Lua had written on them is gone then. While a change is pending, and only then, this file looks at each `PreRender`, the first
thing to run after that, and has [the render guard](../_nativeloader_material_writes.lua.md) write the values again. The event
follows in the next `Think`, because a script may add hooks when it hears it. Both happen for every reload, also when the
player has clicked again while the game stood still.

**No picture with the wrong materials.** Path tracing's materials are not made to be seen rasterised: where a map has HDR
light the world is nearly black with them. The game draws a few such frames before each freeze and at the end of a return.
The runtime does not show them, and the last good picture stays, for ten seconds of a visit at most
([ADR 0649](../../../../../docs/decisions/0649-a-switch-shows-no-half-made-picture.md)). So this file must not let them
last. At the start of a map in Source the loading picture stays that long, and the box with the
[loading status](../../nativeloader/menu/loading_status.lua.md) too.

A map started in Source shows its first frame rasterised, so `NativeLoaderRasterActive` is true from the moment this file
loads. The rest waits until the map is ready (2.75 seconds of game time after `InitPostEntity`) and a project remaster has
had its own start. Choosing RTX before that runs `NativeLoaderRendererChanged(true)` alone. A reload of a
remaster from the spawn menu ([`!nativeloader_map_reload.lua`](../!nativeloader_map_reload.lua.md)) is such a start too: until
`NativeLoaderRenderer.mapReloadEnds` at most, five seconds after the click, a visit waits for it.
The active controller shares that deadline with the menu even when the two came from different copies of the
package. If the map's identifying hook disappears during a reload, the controller keeps waiting until the hook
returns with a started pack or the deadline expires.

**For another script.** `NativeLoaderShaderChanged` runs after each time the engine has read the materials. What Lua had
written on one with the `IMaterial` functions is back by then; what native code wrote is not. `NativeLoaderRendererChanged(true)`
runs before the first traced frame. Work that only a traced picture needs should stop while `NativeLoaderRasterActive` is true.

**Settings.** The engine's sky, visibility and lighting settings and the RTX fixes' patches get Source's values, and with
Source's shaders also the water cameras, model decals, bloom, skinning and lightmaps that follow moving lights
(`r_dynamiclighting`). The return puts back exactly what was there. Settings whose change makes the game read all its
materials once more (`mat_specular`, `mat_bumpmap`, `mat_reducefillrate`, `mat_softwarelighting`,
`r_flashlightdepthtexture`) are the same in both renderers and not touched here. On an NVIDIA card (by the loader's report)
Source also draws the map's depth first (`r_fastzreject`), as the game's own hardware file has it; a traced frame drops that
work, so the session has it off. The game refuses some names to client Lua. So Source uses the player's own Water detail
(`r_waterforceexpensive`), and the sample count (MSAA) and the number of lights on a model (`r_worldlights`) belong to
[the menu script](../../nativeloader/menu/renderer.lua.md): no switch waits for them. How far grass is drawn is a matter of the
RTX fixes (`cl_rtx.lua`).

A switch to Source waits until a tiled poster is finished, and VR always uses path tracing. Leaving a map restores
everything but the choice. One that still waits then holds for the next map.

## Another player's server

On a server providing `nl_mirror_view_v1`, the guest reports a single boolean at map start and on each confirmed
shader family change. It asks to withhold the extra mirror view only while this client traces. Waiting for the
cooldown sends nothing. Single-player, the host, a server without this channel and the private multiplayer loader
do not send the message. The corresponding server script updates only the reporting player.

The controller reports failed material writes after each reload. A controller without the bridge
continues the handoff on a replay error.

A server can run console commands on a player's computer, and each switch stops the game for seconds. On another player's
server a further switch waits until the last one has been complete for 20 seconds. One that does not come to an end holds the
next one back for 20 seconds from its beginning, so the way back to path tracing stays open. The first is never held back, a
switch that waits can be taken back, and in single-player and on one's own listen server there is no such pause.

A guest of a host with this package runs the host's copy of this file first and this computer's own after it
([ADR 0584](../../../../../docs/decisions/0584-a-guest-fetches-the-characters-that-stand-there.md)). The first copy
alone controls the renderer and publishes the flags. The second listens for renderer changes so that it can
pause and resume a map whose current PreRender hook is private to the guest. A map already paused by the
first copy is left alone ([ADR 0666](../../../../../docs/decisions/0666-pause-the-guests-map-pack.md)).

## Source's own upscaler and frame generation

With the guard's `SourceProfileV1` three saved client settings apply to Source alone. They go to the runtime together, and
nothing here writes the RTX choices. `nativeloader_source_reset` sets all three to zero.

| Setting | Values from zero |
|---|---|
| `nativeloader_source_upscaler` | Follow RTX (DLSS or FSR if RTX uses it, otherwise none), off, DLSS, FSR |
| `nativeloader_source_quality` | Full resolution (DLAA or FSR Native AA), quality, balanced, performance, ultra performance |
| `nativeloader_source_frame_generation` | Follow RTX, off, DLSS-G, FSR 3 |

## Map remasters

A project remaster is a `PreRender` hook named `<NAME>RTX_EngineSettings` whose owner is the global `<NAME>RTX`
([ADR 0600](../../../../../docs/decisions/0600-agency-renderer-handoff.md),
[ADR 0628](../../../../../docs/decisions/0628-source-switch-recovery.md)).

- **For the visit** it goes into its stock mode, the timers with which it applies its settings and hides the map's glow sprites
  again (`<NAME>RTX_Settings`, `<NAME>RTX_Sprites`) pause, the sprites show, and what it draws itself
  (`PreDrawTranslucentRenderables` hooks named `<NAME>RTX_...`) is taken out: its mirrors are made for Remix and are grey
  boards in Source.
- **After the return** all of that is put back, and this file calls what the remaster has of `HideSprites`, `ApplySettings`,
  `UpdateCity`, `StripDetails`, `OpaqueMaterials` and `SyncTagCategories`, each with `true`: the functions of its own start,
  in that order. One that fails is named on the console and does not stop the others. The textures it bound and the faces it
  hid come back with the render guard's writes. A flag that somebody else changed meanwhile stays.
- **For ten seconds after that** `KeepMapTextures` runs ten times a second at the end of a frame, where a remaster has it. The
  RTX fixes go through all materials again after a return and give each solid colour a texture of their own; the remaster's own
  timer would put its better one back half a minute later.

Nothing is written on a material while a map closes.

## Interface

The initial read and later acknowledgements share one reply table.
This keeps callback writes safe while the module is loading in LuaJIT.

`NativeLoaderRenderer` has `toggle()`, `status()` (the guard's `RasterV1`: drawn, asked for, the input's width and height,
upscaler, generator), `profiles` (whether Source has its own choices), `waiting()` (`"server"` and the seconds left,
`"poster"`, `"switch"`, or nothing), `failure()` (`"frame"`, `"shaders"`, `"replay"`, or nil)
and `msaa()` (whether MSAA keeps the upscaler or the generator chosen for Source from working).

It writes no file and has no exit code. Checks: [offline](../../../../../tools/tests/test_renderer_switch.py.md), in the game
[the switch](../../../../../tools/qa/renderer_switch_probe.lua.md),
[quick reversals](../../../../../tools/qa/renderer_reversal_probe.lua.md) and
[the water](../../../../../tools/qa/renderer_water_probe.lua.md).
