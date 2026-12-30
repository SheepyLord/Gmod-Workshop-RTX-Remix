# core.lua

Client. When all of it runs.

- `Start()`: when the map is ready, something is switched on, Source does not draw the map and is not asked to, the module loads and the renderer can. Has the engine's explosions noticed and looks at the entities. Otherwise `RTXFluid.why` says why not: `"off"`, `"source"`, `"module"`, `"renderer"` (`RTXFluid.reason`: the module's words).
- `Stop()`: no hook, no timer, the engine's classes are the game's own again, and the renderer has forgotten every source and all matter.
- `Changed()`: a switch was changed. What is off now ends in the same moment, the rest goes on.
- **RTX and Vanilla (Source):** `NativeLoaderRendererChanged` stops it before Source's first picture that counts. On the way back it comes a fifth of a second before path tracing draws, so the start is tried again four times a second until Source has gone ([ADR 0630](../../../../docs/decisions/0630-keep-live-map-effects.md)). A map that was
  chosen to start in Source is known by the switch's own state before that event.
- **A map:** starts half a second after `InitPostEntity`, when the add-ons' effects are loaded; a clean-up of the map ends all matter and begins anew; `ShutDown` leaves nothing for the next map.
- `Status()`: for the page: a key (`off`, `source`, `module`, `renderer`, `nothing`, `running`, `lowered`) and sources, volumes, milliseconds, MB.
- `Open()`: loads the module, once.

`rtx_fluid_status` in the console says all of that in words, with counts. No files, no network.
