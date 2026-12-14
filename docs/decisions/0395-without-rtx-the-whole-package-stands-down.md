# 0395: Without RTX, the whole RTX package stands down, its entities, weapons and tools too

- Status: Accepted 2026-12-13 (package only; no loader change)
- Decided by: the user's report of 2026-12-13, relayed by the coordinating session: launched with `-nonativeloader`,
  their game still ran RTX features on a map, and they want "a fast way to turn all RTX-derived features off without
  deleting or moving the add-ons". Claude choosing how.
- Builds on: [0206](0206-rtx-a-removed-loader-left-removes-itself.md) (`NativeLoaderRTXStart()`, the companion's and
  `remixbinary`'s autoruns gated), [0013](0013-rtx-only-addons-hidden-without-rtx.md) (the loader hides the package's
  add-on folders in its own starts without RTX), [0336](0336-rtx-packages-lua-and-debugging-in-multiplayer.md) (the
  verified multiplayer initializer). Narrows ADR 0206's consequence that "Entities, tools and materials of add-ons that
  an off-switch start still mounts stay registered [...]: off switches are for troubleshooting, not a way to play
  without RTX": their Lua now stands down too.

## Context

The loader's off switches (`-nonativeloader`, `NATIVE_LOADER_DISABLE=1`, `native-loader\disable`, `"enabled": false`;
`off()` in `loader/proxy/update.cpp`) skip the loader for a start: nothing hides the package's add-on folders, and
Garry's Mod mounts and runs all of them. ADR 0206 gated the companion's autoruns and `remixbinary`'s. The user's
console in such a start:

```
[AdvMat] Synced 16 persistent rule(s) from the server.
[RTXWater] RTX Remix API not available; RTX Water stays off.
[THRRTX] r_3dsky 1 -> 0
```

An audit of every add-on folder the package deploys (seventeen parts) found, in a start without RTX:

- **Native code:** the Model Hotloader required its module at load in both realms (with no runtime beside the game,
  an error line in each realm and an on-screen notice; with one, both modules and its worker process); the glass
  loaded its Jolt module on every map with breakable glass.
- **The game changed:** the glass replaced every map's `func_breakable_surf` with its own pane and wrapped
  `util.BlastDamage`; Seamless Portals replaced `util.TraceLine` for every add-on; the bundled Dynamic Toolgun Screen
  replaced the tool gun's screen and wrapped `notification.AddLegacy`; Remove halo emptied `halo.Add`; the Advanced
  Material Editor synced its saved rules from the server and applied them to the game's materials; the RTX fixes'
  `gmod_lamp` and `gmod_light` replaced Sandbox's lamp and light.
- **Settings and files:** settings migrations (RTX Water, the bullet-break simulator, the glass, the toolgun screen,
  the motion importer's camera), the motion importer restoring other add-ons' `sv_rpe_*` settings, `data/bbs/filters.json`
  and `data/rtx_agent/` written at every start.
- **Menus and classes:** the motion importer's "RTX Remix" tool tab and its key prompt every session; about thirty
  tools, entities and weapons registered from the package's folders, several of which errored when used (their
  globals come from autoruns).
- **Content packs:** the remaster add-ons the map skill makes apply scoped console settings (`r_3dsky 0`,
  `r_drawbatchdecals 0`, `rtx_api_map_lights_autospawn 0`) whatever starts them. All ten on this machine do
  (`[THRRTX]` is Thermae RTX's).

## Decision

1. **Every autorun of the package returns at its first line of code** when this machine's loader did not start RTX,
   as the companion's first autorun answers (`NativeLoaderRTXStart()`): the RTX fixes' add-ons (`rtx_water`,
   `rtx_agent`, Seamless Portals, `gm_poolrooms_rtx`, `mount-hl2rtx`) with `remixbinary`'s gate, which the verified
   multiplayer initializer passes; every other part's (the Advanced Material Editor, the bodygroup tool, the
   bullet-break simulator, the motion importer, the Model Hotloader, Remove halo, the toolgun screen's bootstrap, the
   glass) with the companion's.
2. **Every entity, weapon and tool file of the package marks its own table and returns:** as its first line,
   `if NativeLoaderRTXStart and not NativeLoaderRTXStart() then SWEP.NativeLoaderStandDown = true return end` (`TOOL.`
   for tools); an entity's also names a type and base,
   `... then ENT.Type = "anim" ENT.Base = "base_anim" ENT.NativeLoaderStandDown = true return end`, because the game
   refuses an entity table with neither before Lua's registration sees it, with a console line ("Refusing to load ...
   because it is missing Type and Base keys!", 19 of them in the PoC's first start). In such a start the companion's
   first autorun adds `PreRegisterSENT`, `PreRegisterSWEP` and `PreRegisterTOOL` hooks that refuse a table carrying
   that mark as its own field (an inherited one does not count): no class of the package is registered, and every
   other class registers as before. The mark, not a list of names: a player's own subscribed copy of an add-on may
   define the same class.
   **The RTX fixes' `gmod_lamp` and `gmod_light` are the exception.** An add-on's `lua/entities/gmod_lamp.lua` is
   loaded in place of Sandbox's `gamemodes/sandbox/entities/entities/gmod_lamp.lua` (the PoC's start without RTX with
   marked copies had no lamp or light class at all), so standing down would take the classes from the game. Without
   RTX these two files run Sandbox's own file instead,
   `... then include("sandbox/entities/entities/gmod_lamp.lua") return end`, which the game resolves under
   `gamemodes/`: the lamp and light are the game's again. No other file of the package has the path or class of one of
   the game's own.
3. **Content packs:** the `remix-map-pbr` skill's add-on gets the same rule: the client realm returns before any
   setting, hook or include unless the verified multiplayer initializer runs it or `NativeLoaderRTXStart()` says RTX
   started (no companion means no RTX); the server realm, after its `AddCSLuaFile` lines, returns only when
   `NativeLoaderRTXStart()` says no (a dedicated server, where the companion does not run, keeps its parts). Packs
   already on the Workshop take it at their next upload.
4. **The player README** says it: an off switch now starts the game without RTX and without the package's Lua; the
   RTX-off setting hides the package completely.

## Consequences

- A start through an off switch (or after the loader was removed, or with files a loader left) runs no tool, entity,
  weapon, menu, hook, console change, data file or native module of the RTX package: what the loader's own start
  without RTX gives, as far as Lua goes. It works with every released loader from 0.16.0 (the session marker, ADR 0206;
  older loaders are outside the compatibility baseline).
- **What Lua cannot stand down:** content files the package's folders carry over the game's own stay mounted:
  `remixbinary`'s `materials/skybox/painted*.vmt`, `nature/water_*_beneath.vmt`, `detail/*.vmt`,
  `lights/light_recessedcool00{1,2}.vmt`, `debug/debugwhite.vmt` and `debug/env_cubemap_model.vmt`, and Blood
  Overhaul RTX's decals. `"remix": { "enabled": false }` hides them with everything else (ADR 0013).
- Server halves decide by their own machine: a listen server whose host started without RTX leaves out the RTX Water
  bullet reports, the material editor's store and the motion importer's server for joining RTX players; a dedicated
  server, which has no companion, keeps what it runs.
- Content packs published before this decision keep their behaviour until they are uploaded again.
- Tests: `tools/tests/test_leftovers_lua.py` finds every autorun and every entity, weapon and tool entry file of every
  add-on folder the package deploys (from `tools/workshop.json` and the fixes' folders), requires its gate as its
  first line of code and runs each file's head with and without RTX; `test_engine_guard_lua.py` (`stand-down`) the
  three hooks; checked in a copy of the game with `-nonativeloader` ([report](../handover/rtx-off-water-report.md)).

## Alternatives considered

- **Hide the folders in a start through an off switch from native code** (the RTX client module): an off switch must
  load none of the package's native code (AGENTS.md rule 4, ADR 0206).
- **Refuse classes by a list of names:** the RTX fixes' `gmod_lamp` and `gmod_light` share their names with Sandbox's,
  and a separately subscribed add-on can define the package's class names; the mark is on the package's own table.
- **Gate only the autoruns:** the entity, weapon and tool files would still register (with Lua errors at load in the
  Model Hotloader's, the glass's and the material editor's, whose globals come from the autoruns).
