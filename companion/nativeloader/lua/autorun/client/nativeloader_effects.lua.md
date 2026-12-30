# nativeloader_effects.lua

The page **New effects** of the spawn menu's RTX Remix tab (group **Start here**): the large switches of what the package draws,
plays and brings to life, for a player who has never seen a console. Each has one line that says what it does and a button to the
page with the rest of its settings.

| Switch | Setting | Whose | Its page | Costs while it happens |
|---|---|---|---|---|
| Windows break like glass | `rtx_glass_windows` (`game`: the map's own windows) | the host's | Glass settings | 3 to 6 ms a frame while windows fall, about 1 ms while the pieces lie there |
| Simulated fire and smoke | `rtx_fluid_enable` | your own | Fire, smoke and blood | made for 2 ms on the graphics card while something burns or smokes near you (RTX 5090, 4K, high quality), not measured in the game yet; nothing otherwise |
| Use active ragdolls | `mmdhl_active_ragdoll` | the host's | Dynamic Active Ragdoll | nothing until somebody is hit (0.05 ms a server tick with ten who stand); about 1 ms a tick for one who staggers, 5.8 with six at once (the most there are; fewer while the computer cannot keep up) |
| Water effects | `rtx_water_effects` | your own | RTX Water | 0.4 to 1 ms on the graphics card near water, up to 0.2 ms in the game |
| Things and characters get wet | `rtx_water_wet` (percent; ticked again it is what it was) | your own | RTX Water, Wet things | in the line above |
| Light on smoke, dust and spray | `nativeloader_lit_smoke`, `_brightness` (50 to 150 %), `_glow` (0 to 200 %) | your own | here | not measured on a quiet computer yet |
| Use dynamic ragdoll joints | `mmdhl_realistic_ragdoll` | the host's | Dynamic Ragdoll Collision Joint | 0.25 ms a frame with twelve ragdolls that move |
| Bring characters to life | `mmdhl_life` | the host's | Life and Feelings | 0.2 ms a frame with twelve characters |
| Their own sounds for falls and steps | `mmdhl_life_body_sounds` | the host's | Life and Feelings | 0.15 ms a frame with eight ragdolls that fall |
| Let shots tear holes in imported characters | `mmdhl_damage` | the host's | Bullet holes | nothing that could be measured |

The switches stand in this order on the page, the dearest first, and the page says so to whoever has a small computer. The numbers are
those of the parts' own measurements (RTX 5090, not always a quiet computer).

- The labels and explanations of water, glass, fire and characters come from their own catalogs, so that both pages always use the same
  words. An effect whose setting does not exist has no row.
- What the host decides is grey for everybody else in a multiplayer game; wetness is grey while the water's effects are off.
- The light on see-through sprites is the renderer's (`rtx.gmod.particleLight`, `particleLightStrength`, `particleLightGlow`),
  written through [`renderer_options.lua`](../../nativeloader/renderer_options.lua.md): only after somebody changed it here.
  Without it smoke and dust are dark under the default sky, so its page has no 0 for the brightness.
- **Everything back to how it came** asks, and then puts every setting of water, glass, fire and smoke, lit smoke, active ragdolls, life and
  feelings, ragdoll joints and bullet holes back to its default, on every page (`nativeloader_effects_reset` in the console does it
  without asking), and the two of other parts that those pages show (`mmdhl_keep_drawn`, `nlsounds_muffler_last`). In somebody else's
  game it leaves alone what the host decides.

- `nativeloader_effects` in the console, and the guide's button **Open the large switches**, show the same page in a window.

Nothing runs while the page is closed. Tested by
[`test_companion_effects.py`](../../../../../tools/tests/test_companion_effects.py.md).
