# Glass

The glass of the RTX package: the windows of maps, glass a player makes, and everything that is left when it breaks. An
original MIT add-on (Lua) with a client module for the physics of broken glass (Jolt, [native/](native/README.md)). It took
the place of the Workshop's Glass-Rewrite-Remix; nothing of that add-on's code or materials is in it.

**The server decides, every client draws.** A pane is one frozen entity. The server turns whatever hits it into one small
message; server and clients cut the pane with the same integer code and the same seed, so everybody has the same cracks, hole
and pieces. Broken pieces live on each player's computer only and never push anything in the game.

## Files

| File under `addon/lua/` | What it does |
|---|---|
| `autorun/nlglass.lua` | start: which file runs where, spawn presets, downloads for clients |
| `entities/nlglass_pane/` | the pane: collision, damage and touch callbacks, save and duplicate |
| `nlglass/fracture.lua` | cuts a pane, says what still holds and how pieces leave. Pure Lua, deterministic |
| `nlglass/config.lua` | the server's settings, their ranges and choices |
| `nlglass/geometry.lua` | a pane's frame and outline from a brush or a prop; collision; which glass a map's material looks like |
| `nlglass/damage.lua` | bullets, blows, bodies and blasts as one kind of impact; the shape of what comes through |
| `nlglass/protocol.lua` | what goes over the wire |
| `nlglass/server.lua` | the register of panes, map windows, outputs, blasts, late joiners, settings |
| `nlglass/guests.lua` | plates of the game's own glass for whoever joins without this package, who would run into panes they cannot see |
| `nlglass/client.lua` | the panes of a client: messages, building, prediction, drawing |
| `nlglass/shape.lua` | the look as numbers: bent cracks, rims, shards |
| `nlglass/look.lua` | materials and a pane's meshes |
| `nlglass/sounds.lua` | every sound of glass |
| `nlglass/shine.lua` | how glass shines: the renderer's four settings that a player has on the settings page |
| `nlglass/optics_shapes.lua` | the bodies of "Glass & Optics" as numbers: prisms, lenses, a gem and others. Pure Lua, deterministic |
| `nlglass/optics.lua` | its materials with nature's numbers, the text that keeps them, the slots that the renderer is told of |
| `nlglass/optics_server.lua`, `optics_client.lua`, `optics_panel.lua` | who is what and telling everybody; drawing; the tool's page |
| `nlglass/caustics.lua` | "Light through glass" on the settings page: the light that such things throw |
| `entities/nlglass_optic/` | a prism, a lens or another body: one class for all shapes |
| `nlglass/debris.lua`, `debris_*.lua` | broken pieces: queue, bodies, piles, crumbs, bullets and blows that meet them |
| `nlglass/world.lua` | reads a map's collision for the client's physics |
| `nlglass/menu.lua`, `i18n.lua`, `i18n_data.lua` | the settings page in seven languages ([i18n/](i18n/README.md)) |
| `weapons/gmod_tool/stools/procedural_glass_tool.lua` | the tool: a pane, or a prop turned into one |
| `weapons/gmod_tool/stools/nlglass_optics.lua` | the tool "Glass & Optics" |

Each has a page beside it. The materials come from [`tools/glass`](../tools/glass/materials.py.md) and ship with the module in
[`packages/glass`](../packages/glass/README.md).

## Kinds

| Kind | Where | What it does |
|---|---|---|
| **Annealed** (window glass) | most windows | long daggers from the hit, few cross cracks. A bullet leaves a hole and a star; the third or so opens it. What a body meets goes with it, the rest hangs in the frame as long as it holds together, and a shard or two come down seconds later |
| **Tempered** | shop fronts, doors, glass walls: 84 units or taller and 28 or wider | takes 3.5 times the blow of a body, and nothing pointed. Turns white at once, stands for up to a third of a second, comes down as a curtain that bulges after the blow, tears, folds over the sill, and is dice where it meets something |
| **Wired** | over people's heads, or where the material's name says so | cracks and stays: only what is struck comes out, a net holds the rest |

Map windows get their kind by name, place and size (`rtx_glass_windows` = `auto`) or all the same. Names also choose between
clear, green, bronze, grey, blue and frosted glass.

**Strength.** Impacts are energies: `0.5 * mass * speed^2` for things and people, damage times 12,000 (bullets, at least
150,000 a round), 16,000 (blows) or 20,000 (blasts). A pane of 96 x 64 units, one thick, cracks from 36,000 and breaks at
450,000; the threshold grows with thickness squared, `strength` and the root of the area (0.35 to 2 times). A window brush
counts as one unit thick however deep the mapper made it. Weak hits add up. People break glass from 250 units a second on: a
walk does not, a run does; in noclip or spectating nobody does.

**What broke a pane goes on** with less speed: ten times the energy it needed costs two hundredths, just enough costs four
tenths. A bullet flies on behind the pane with 85 % of its damage, unless its weapon has a callback of its own. A blast
breaks or cracks the nearest forty windows, farther out than it hurts people, one a tick, and never those that a map's logic
knows by name or by their outputs.

## Hook

```lua
hook.Add("NLGlassBreak", "my_addon", function(info) end)   -- server, once for each pane and tick, a moment after the break
-- info: pane, origin (of the hit), normal (away from the blow), area, kind, attacker, hitter, energy, whole
```

## What one sees

A pane is drawn 7 mm thick, as window glass is, although its physics is a unit thick. Cracks are laid on both faces as decals
that glint; near an impact a star and a heart of white grains. Every crack is bent by one field of the pane, so rims and
shards fit. A shard is glass with a broken edge. Settled shards merge into piles, one thin sheet each. Glass that was half broken creaks and
its cracks run on. When the package's weather rains, drops run down the windows under the open sky.

**Loose glass gives way** (ADR 0568). Below two square units a piece is a grain, and so are splinters, powder and the dice of tempered glass: thousands of
them, stepped and drawn by the module ([native/](native/README.md)). They bounce, roll, stand on one another; feet plough lanes, a crate
pushes a wave, a body leaves its shape, a bullet throws up a small fountain, a blast sweeps the floor; they lie where they came to rest, until the lifetime is
over, and cost next to nothing there: ten times a second somebody looks whether something moves near them. With an older renderer or module they are the crumbs of before: a mesh that
never changes, and drifts of a few shapes that every break shares.

**They lie on what stands there** (ADR 0579): on a table, a crate, the seat of a chair, a car, a lift, and on what one sees of it: the boards of a lid, the curve of a roof, the seat behind an open
window, not the simpler shape that the game's physics know. A brush of the map bears by what one sees of it from above. What lies on a thing is one mesh in that thing's own frame: it rides along with what moves slowly and costs no more than telling where that
is; it slides off what tilts by more than thirty degrees, is left behind by a jerk, and falls when the thing is pulled away or blown up. Under a table the floor gets what falls beside it and rolls under.
On stairs every die comes to rest on a tread, two floors 16 units over one another know nothing of one another's heaps, and one that comes to rest does not change its look.

What they do not do: a model of more than some two thousand triangles, or one that a script has scaled, bears by its collision shape, whose top is not everywhere where one sees it, and of that the sixteen
largest parts; so does a prop that is part of the map, such as a car in a street: dice may stand a few units over its roof; nobody's body is a floor; a thing that only turns, without its place changing, is
noticed within a tenth of a second.
No more than 48 sheets of tempered glass come down at once; the others are worked out as before.

**What a bullet leaves on a pane is ours alone**: the pane's entity answers the engine's `ENT:ImpactTrace`, so the engine adds nothing of its own. The bullet goes on, and where a wall stands
close behind, as at every shard in a frame, that wall's dust and chips rise beside the glass, in the wall's colour: those are the game's and stay. To the engine and to other add-ons a
pane is glass (`MAT_GLASS`), as its stand-in model is (`S.MODEL`); until 2026-12-24 that was a tile.

Panes and pieces are drawn with textures of ours whose hash the package's Remix mod `nlglass_rtx` knows. A client without
those files sees the game's own glass and thin white cracks.

## Glass & Optics

A second tool, for glass that does not break but bends light. **Left click** turns a thing into clear glass, lead crystal, heavy flint, diamond, acrylic, ice, water, coloured or frosted glass, a
mirror, gold or copper; **right click** puts down a prism, a lens (bulging, hollow, one side flat), a ball, a block, a pyramid, a cone, a cylinder, a cut gem or a magnifying glass; **reload** makes a
thing what it was. Sliders begin at the real thing's numbers: refraction, rainbow, tint, its depth, roughness, hollow or solid. The page says where the light of a lens meets, and while the tool is in
the hand the shape stands where it would be put, with its light.

- The renderer gathers the light that these things bend or mirror and throws it on what is near (caustics, `rtx.gmod.caustics.*`). It is told what each look is made of by the texture that a thing is
  drawn with: 96 tag textures are slots that the client gives to the looks in sight. No Remix mod file is behind them.
- **Everything is made in code**: closed meshes with the normals of the true surface, collision from convex parts, weight from volume and density (a glass ball a metre wide weighs 1.3 tons; metal
  counts as a shell).
- Whoever plays without the package's files gets the add-on's Lua from the server and sees the same shapes in the game's own glass; a prop has one of the game's glass or metal materials for everybody.
- Saved, duplicated, undone and cleaned up as props are. In Source the same things have the game's reflections and the look's colour, and no caustics.
- A prop whose model is not closed, as most are not, has only faces of glass: its light may be wrong. The shapes of the tool are closed.

## State, network and maps

- A pane goes out once as a record; then one message a hit (about 30 bytes, up to 90 with the shape of a body). A hit that
  breaks carries the record before it, so nobody needs to have seen the pane. A client that misses one asks for that pane
  alone, at most 16 in two seconds; a late joiner gets everything once, paced at 16,000 bytes a tick.
- At most 200 cells a pane, 512 in a message, eight impacts. Complete groups of cells far from a
  hit are drawn together again when the budget runs out; a hole never fills. Collision is rebuilt only when a piece is gone,
  from as few polygons as the cuts allow, because the engine takes a tenth of a millisecond for each.
- `func_breakable_surf`: our pane stands in its place, the brush stays hidden with its name and outputs. Its `OnBreak` outputs
  fire once through a free `OnUser` channel, because the engine would add its own shards and sound; with all four channels in
  use a line in the console says so. `func_breakable` made of glass keeps the engine's health, collision and outputs: we show
  its cracks, and its pieces when the engine breaks it. A blast treats those that the map leaves to anybody like ours: it
  cracks them, and has the engine break them where ours would break.
- Save and duplicate keep outline, thickness, kind and strength, not the damage.

## Settings

RTX Remix tab, Water and glass, Glass settings; or `glass_open_panel`. The first nine are the server's (an administrator's),
the rest each player's own.

| Setting | Default | Meaning |
|---|---|---|
| `rtx_glass_windows` | `auto` | map windows: `auto`, `annealed`, `tempered`, `wired`, or `game`: left to the game as they are. Works at once on every window that nothing has hit yet, as do strength and shard size; broken ones wait for a clean-up of the map |
| `rtx_glass_spawn_kind` | `annealed` | glass from the spawn menu without a kind of its own |
| `rtx_glass_strength` | 1 | 0.1 to 10 |
| `rtx_glass_show_cracks` | 1 | cracks are drawn |
| `rtx_glass_shard_size` | 8 | 4 to 32: small gives splinters, large gives daggers |
| `rtx_glass_velocity_transfer` | 1 | 0 to 3: how much of a blow's speed the pieces take |
| `rtx_glass_player_break_speed` | 250 | from which speed people break glass |
| `rtx_glass_player_mass` | 85 | kilograms of a person |
| `rtx_glass_blast_windows` | 1 | blasts break windows farther away |
| `rtx_glass_leftovers` | 100 | percent of the shards made to stay in the frame of a window that breaks whole; 0: none stays, none comes down later |
| `rtx_glass_touch` | 1 | players and characters take loose glass with them that they touch |
| `rtx_glass_debris_lifetime` | 120 | seconds broken glass lies about; 0 until cleanup |
| `rtx_glass_debris_budget` | 2000 | pieces at most |
| `rtx_glass_crumbs` | 1 | crumbs and glitter: 0 none, 2 twice as many |
| `rtx_glass_debris_interact` | 1 | bodies, bullets and blasts move and break pieces |
| `rtx_glass_debris_collide_with` | 3 | 1 things, 2 ragdolls, 4 players, 8 living NPCs |
| `rtx_glass_sounds` | 100 | sounds of glass, percent; 0: silent |
| `rtx_glass_rain` | 1 | rain runs down windows |
| `rtx_glass_give` | 100 | how readily broken glass on the floor gives way, percent: 0 it lies still, up to 200 |
| `rtx_glass_edges` | 100 | how bright edges and cracks of broken glass are, percent, up to 125 (`rtx.gmod.glassEdgeGlints`) |
| `rtx_glass_light` | 1 | light falls through broken glass (`rtx.gmod.glassLight`); 0: it throws no shadow |
| `rtx_glass_light_bands` | 100 | the bands of light the sun draws through glass, percent (`rtx.gmod.glassLightPattern`) |
| `rtx_glass_lamps` | 100 | lamps in the mirror of glass and water, and as glints on shards, percent (`rtx.gmod.lampGlints`) |
| `rtx_glass_caustics` | 2 | the light that glass, lenses and mirrors gather: 0 off, 1 low, 2 medium, 3 high (`rtx.gmod.caustics.quality`) |
| `rtx_glass_caustics_strength` | 100 | how bright it is, percent (`rtx.gmod.caustics.strength`) |
| `rtx_glass_caustics_colours` | 150 | how far it fans out into the rainbow, percent, up to 300 (100: as real glass does; the default is a little more, which looks better) (`rtx.gmod.caustics.dispersion`) |
| `rtx_glass_caustics_lamps` | 1 | lamps and flashlights do it, too (`rtx.gmod.caustics.lamps`) |

`rtx_glass_settings_version` counts one-time repairs of saved settings (`S.MigrateSettings`): the numbers of the earlier
add-on go back to ours, and a chosen kind of map windows moves to its new name.

## The client's interface

`NLGlassDebris`: `Spawn(frame, pieces, point, id)`, `Impulse(origin, radius, speed)`, `Ray(from, to, damage, radius)`,
`Prepare()`, `Clear()`, `Count()`, `Backend()` (`jolt`, `vphysics`, `none`), `Stats()`. A frame has `origin`, `angles`,
`material` and `color`; a piece is a convex counter-clockwise `poly` in the frame's plane with `thickness`, world `velocity`
and `spin`, and optionally `delay`, `area`, `near`, `field`, `drawn`, `craze`, `brittle`. Without the module at most 64 pieces
fall with the game's own physics.

## Tests

From `tools/`: `python -m unittest discover -s tests -p "test_*glass*.py"`. They run the add-on's own files under LuaJIT:
[fracture](../tools/tests/nlglass_fracture_harness.lua.md), [server, wire and client](../tools/tests/nlglass_engine_harness.lua.md),
[broken pieces](../tools/tests/glass_debris_harness.lua.md), [bodies and bullets that meet them](../tools/tests/glass_interaction_harness.lua.md),
[the look](../tools/tests/glass_look_harness.lua.md), [Glass & Optics](../tools/tests/nlglass_optics_harness.lua.md) and [the reading of maps](../tools/tests/glass_map_harness.lua.md). The
module has its own ([native/](native/README.md)). How it got here: ADRs
[0070](../docs/decisions/0070-glass-overhaul.md), [0075](../docs/decisions/0075-incremental-glass-topology.md),
[0077](../docs/decisions/0077-glass-client-build-queue.md), [0084](../docs/decisions/0084-glass-one-way-interaction.md),
[0085](../docs/decisions/0085-glass-load-collision-and-hits.md), [0087](../docs/decisions/0087-glass-shards-and-environment.md), and
since 2026-12-24 [0550](../docs/decisions/0550-broken-glass-has-a-look-of-its-own.md) to
[0553](../docs/decisions/0553-the-finest-glass-is-no-body.md).
