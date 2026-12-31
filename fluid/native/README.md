# The module of fire and smoke (`nlfluid`)

C++20 x64 client module, MIT: `gmcl_nlfluid_win64.dll`, target `nl_fluid_client`, built by `tools/build.ps1`. It hands what Lua says to the renderer and tells Lua two
things of the game's client that Lua cannot see: the engine's explosions, and the variables that a server sends for an entity. It keeps no state of its own but what is
named here and writes no file. Liquid blood lives in the same module ([BLOOD.md](BLOOD.md)); it alone has a thread of its own, from the first blood on.

| Source | Purpose |
|---|---|
| `rtx_fluid_api.h` | The renderer's `rtxfluid_*` functions; a byte-identical copy of the runtime's `src/dxvk/rtx_render/rtx_fluid_api.h` |
| `renderer.h`, `renderer.cpp` | Looks for those functions in the loaded `d3d9.dll`, and says what is missing |
| `net_tables.h`, `net_tables.cpp` | What `client.dll` says of the classes that a server sends (`ClientClass`, `RecvTable`): finds a class by its name, checks all that hangs on it, lists its variables, reads them from an object |
| `net_events.h`, `net_events.cpp` | Independent listeners for the engine's explosions and world blood decals, with the same class validation |
| `entity_vars.h`, `entity_vars.cpp` | An entity's variables, particle names and the engine's stock blood decal names |
| `module.cpp` | The Lua functions |
| `blood.h`, `blood.cpp` | The simulation of liquid blood, including threads, drops, splashes, runs, drips and the live colour mask. No engine, Lua or renderer |
| `blood_mesh.h`, `blood_mesh.cpp` | Its surface: one closed skin for each drop and thread, domes and films on surfaces, and where each corner was in the picture before |
| `blood_view.h`, `blood_view.cpp` | Hands that surface to the path tracer through its own interface ([`third_party/remix`](../../third_party/remix/README.md)) |
| `blood_flow.h`, `blood_flow.cpp` | Runs the simulation and selective colour retirement on a thread of its own, beside the game |
| `blood_lua.h`, `blood_lua.cpp` | The functions `Blood...` in the module's Lua table |
| `blood.cmake` | The library `nl_fluid_blood` that the module links, and its tests |
| `tests/test_blood.cpp`, `tests/blood_room.h` | Tests with a small map of boxes that answers as the add-on's Lua does, and of the Lua functions |
| `tests/test_fluid.cpp` | The module as Lua calls it, against the stand-ins. Where `NL_CLIENT_DLL` names a real `client.dll`, that is mapped as an image, never run, and its four classes of explosions and puffs have to be found |
| `tests/fakes.h`, `tests/fake_client.cpp`, `tests/fake_engine.cpp`, `tests/fake_d3d9.cpp`, `tests/fake_remix.cpp` | Stand-ins of the game's two DLLs and of the renderer (its `rtxfluid_*`, and its Remix API for blood), each a DLL of that name in a folder of its own; variants that look different |
| `tests/fake_lua.h` | A strict stand-in for `ILuaBase` that can run Lua at every push, as the game's collector does |

## Lua

`require("nlfluid")` sets the global `RTXFluidNative`. No function raises a Lua error: one that does not get what it needs answers `false` and why.

| Function | Arguments and answer |
|---|---|
| `State` | `()` -> whether the renderer can, why not; whether the engine's explosions are noticed, why not; whether entities can be asked, why not |
| `SetSource` | `(id, kind, from, to, radius[, options])` -> `true`. `id` 1 to 2^32 - 1, `kind` 0 fire, 1 smoke, 2 steam, 3 dust; `options`: `flags`, `velocity`, `strength` (1), `color` (1, 1, 1), `opacity` (1), `seconds` (0: until told no longer), `hide` (0) |
| `EndSource` | `(id)` -> `true` |
| `SourceState` | `(id)` -> 0 not known, 1 waits for a picture, 2 simulated, 3 no room |
| `Explode` | `(position[, options])` -> `true`; `options`: `flags`, `normal`, `radius` (130), `strength` (1), `dust`, `hide` |
| `SetBodies` | `(numbers, count)` -> `true`; ten numbers a body in one flat table: its two ends, radius, velocity; at most 48 |
| `SetSprites` | `({"0x...", ...})` -> `true`; at most 256 |
| `Clear` | `()` -> `true`; all sources and matter |
| `TimeScale` | `(speed)` -> `true`; how fast the matter's time goes, 1 as the game's, 0 while it stands still. The renderer forgets it after a second |
| `Stats` | `()` -> `running`, `volumes`, `cells`, `sources`, `lights`, `hidden`, `lowered`, `memory` (bytes), `ms`, `matter`, `refused`, `dropped` (explosions for which there was no room) |
| `OnEvent` | `(function)` -> `true`; from now on it is called when something blew up. `()`: the game's classes are left alone again |
| `OnBloodDecal` | Private single listener for the fluid blood adapter. `(function)` receives a stock world blood subrect by position, family (0 red, 1 yellow) and pattern number. A true result confirms an owned replacement. No argument removes this listener. Other add-ons can claim impacts through `NativeLoaderBloodImpact`. |
| `Events` | `()` -> nothing, or what blew up since the last time: `{kind, position, normal, scale, magnitude, radius, flags, material}`, `kind` `explosion`, `concussion`, `smoke` or `dust`; at most 32 wait |
| `EntityVars` | `(index)` -> a table by the variables' names, `.class`, `.effect` |

A vector may be a `Vector` or three numbers in a table. Places lie within 131,072 units, speeds within 20,000, radii within 8,192.

**Nothing is held while Lua runs** ([ADR 0454](../../docs/decisions/0454-nothing-of-a-modules-state-held-while-lua-runs.md)). Any push of a value may run some. What goes back is copied into plain numbers on
the stack first; no lock exists, and nothing that a Lua error on its way out would leave behind is alive at a push.

## The engine's explosions

The client keeps one `ClientClass` for each class of the network, all in one list. Those of temporary entities have a function that gives an object; the engine has it filled from the network and
then calls its `PostDataUpdate`, where the game makes its effect. `net_events.cpp` finds the class, puts its own function there, and hands out an object with the same thirteen functions
(`IClientNetworkable`) that passes every call on. In `PostDataUpdate` it reads the filled variables by the places that the class's own table gives, lets the game do its work, and then calls Lua.

It happens only when all of this holds, and only while Lua asked for it (`OnEvent`):

- the class's name stands in `client.dll`'s constants exactly once, and exactly one aligned pointer among its data leads there;
- around that pointer lies a `ClientClass`: its functions lead into the DLL's code, its table and the next class into its data, its table has the expected name;
- every class after it in the list is one, too, and the list ends;
- the table names a place, and the object that the class gives has a table of thirteen functions of the DLL's own.

Otherwise the game is left as it is and `State()` says why. The pointer goes back when Lua lets go or the map ends, if it is still ours. If somebody else has put his own function there after ours, the module
stays loaded and only hands on.

`CTEExplosion` has to be recognised; `CTEConcussiveExplosion`, `CTESmoke` and `CTEDust` are taken along if they are. An explosion that a client makes by itself, without the network, does not come this way.

## World blood

The module fixture also installs another world decal handler after the
fluid listener. The later handler keeps its mark. Explosions stay queued
through detachment and reattachment of the blood listener.

`CTEWorldDecal` is requested separately. The same checks cover its class and fields.
Discovery checks every requested class before installing any relay. To check the original
list on a later subscription, temporarily restore only the exact callbacks of this module,
putting them back with a compare and exchange even if discovery fails. A callback owned
by somebody else remains theirs. No changes to the engine's list validation.

Only exact numbered red and yellow blood subrects in the engine's `decalprecache` table
reach the listener. A failed callback, any other result, a different material or another
owner keeps the original draw. This never handles prop decals or impact sounds.
See [ADR 0769](../../docs/decisions/0769-match-the-world-blood-decal.md).

## Variables

`EntityVars` asks the client's list of entities (`VClientEntityList003`) for the entity and the entity for its class, checks both as above, and lists the variables of the class, its base classes and nested
tables; a class's own has the last word over one of the same name in its base class. At most 192.

A number's table does not say how many bytes it has. The client's function that writes it does, and `net_tables.cpp` knows five of them by their code: four, two and one byte, a colour, and an entity.
Whatever another function writes is left out, as are texts, lists and times of eight bytes. Fractions and vectors are read whoever writes them, and left out when they are no number.

The names behind `CParticleSystem`'s `m_iEffectIndex` are in the engine's list `ParticleEffectNames` (`VEngineClientStringTable001`).

All of this was read from the `client.dll` and `engine.dll` of the public, dev and x86-64 builds of December 2026, which are alike in it
([RESEARCH.md](../../docs/RESEARCH.md#what-the-client-knows-of-fire-smoke-and-explosions-30-december-2026-utc)).
