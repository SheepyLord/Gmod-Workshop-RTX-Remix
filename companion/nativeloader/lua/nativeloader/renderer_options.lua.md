# renderer_options.lua

Client Lua module: carries settings from a page of the game over to options of the RTX Remix runtime (`rtx.gmod.*`). RTX
Water's page, the Glass settings and the RTX Remix tab's **New effects** use it, so that a player finds them there and not only
in Remix's developer menu.

`include("nativeloader/renderer_options.lua")` returns the module (also the global `NATIVELOADER_RENDERER`; a second include
returns the same one).

- `Add(id, convars, options)`: one effect. `convars` is a list of `ConVar` objects it depends on, `options` a function that
  returns what the renderer is to have now: `{["rtx.gmod.water.foam"] = "False"}`. Adding an id again replaces it.
- `Known(id, option)`: `true` or `false` once the renderer took or refused the option, `nil` before it was asked. A page greys
  out what an older renderer does not have.

## What is written, and when

- **Never what no page changed.** Remix's own menu (Alt+X) shows the same options, and what somebody saved there stays theirs. A large
  switch over several effects (RTX Water's "Water effects") is a change of all of them: from then on the page's numbers count. What stood in
  Remix's menu cannot be given back, because Lua reads none of its options (`RemixConfig.GetConfigVariable` reads `rtx.conf` on the disk).
- **What a page did change once is written at each map's start from then on**, at its default too. Remix's Save Settings keeps
  everything that was set by then, also by Lua: without this rule, foam that was off on our page while somebody saved a DLSS
  setting there would be off in every later game, with our page saying that it is on.
- A change is written within a tenth of a second, at most ten times a second while a slider is dragged, and only the options
  whose text has changed.
- An option that the runtime refuses is asked once a map: each refusal prints a line.
- At a map's start it waits two seconds, and up to half a minute for Remix. No hook or timer is left after that.

Reads and writes `data/nativeloader_companion/renderer_options.txt` (the ids that a page has changed, one a line; written when
one is changed for the first time). Lua may write the whole `rtx.gmod.` group ([ADR 0234](../../../../docs/decisions/0234-what-a-server-a-workshop-item-and-lua-may-reach.md)).

Tested with RTX Water's settings by [`test_rtx_water_options.py`](../../../../tools/tests/test_rtx_water_options.py.md), and with the
light on smoke by [`test_companion_effects.py`](../../../../tools/tests/test_companion_effects.py.md).
