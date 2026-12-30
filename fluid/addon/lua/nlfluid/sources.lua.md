# sources.lua

Client. `RTXFluid.Sources`: the places that matter comes from, as the renderer is told of them.

- `New(kind, engine)` -> a source, or nil when there are 80 (the renderer keeps 96 names). `kind` is `FIRE`, `SMOKE`, `STEAM` or `DUST`; `engine`: the game draws it with its own code and not as a particle system. The maker fills in `from`, `to`, `radius` and `options`
  (`strength`, `flags`, `velocity`, `color`, `opacity`, `hide`).
- `Tell(s, now)`: tells it, at most twenty times a second while its place, size or strength changes, else once a second: the renderer forgets a source that it has not heard of for two seconds. `now` is
  `RealTime()`, because the renderer's picture goes on while the game is paused. One that the renderer refused is told again after a quarter of a second: right after the large switch its own option is still on its way.
- `End(s)`: it ends, and what it made drifts on.
- `Puff(kind, at, radius, options)`: one that ends by itself (`options.seconds`).
- `Pictures(now)`: tells the renderer which of the game's pictures sources and blasts take the place of ([`sprites.lua`](sprites.lua.md)), whenever that changes.
- `Forget()`: the renderer has forgotten all of them.

`count`, `told` and `refused` are for `rtx_fluid_status` and tests.
