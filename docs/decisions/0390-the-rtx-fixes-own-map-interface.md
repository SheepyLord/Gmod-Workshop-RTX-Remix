# 0390. The RTX fixes' own map interface

- **Status** Accepted 2026-12-11: the user's choice "Own map interface" for players without NikNaks, after ADR 0389,
  and their notes of the same day: players who do not subscribe to NikNaks, a server without it and a test setup must
  still have "a fully functional Remix experience" while the package follows NikNaks' licence; "NikNak might have
  version updates, the method name within it should not change but the version number might adjust".
- **Scope** The fixes' Lua (`packages/fixes`, GPL-2.0): a new `remixlua/rtx_map.lua`, the thirteen files that read the
  map, the autoruns, the debug agent; ADR 0388's `remixlua/niknaks_fallback.lua` removed. The fixes' binary module and
  its reader (`RTXMapReader`, ADR 0388) unchanged. No loader or runtime change.
- **Supersedes** [ADR 0388](0388-the-rtx-fixes-read-the-map-without-niknaks.md)'s fallback in NikNaks' place.

## Context

After [ADR 0389](0389-the-rtx-package-carries-no-niknaks.md) the package carries no NikNaks, and players without it
ran on ADR 0388's fallback. That fallback copies no NikNaks code, but it stands in for NikNaks: it sets the global
`NikNaks`, answers with NikNaks' method and field names (`GetSkyboxSize`, `PointInLeafCache`, `PropType`, `__bmodel`)
and gives NikNaks 0.73's answers on purpose (a class found by substring, the map's first material name left out). The
user decided that nothing shaped after NikNaks ships in the Workshop item, and that players without NikNaks still get
every map feature: map lights, the world mesh, displacements, the 3D sky box's boundary, static props, material
categories, ToPBR's material lists, spawn markers.

The fixes' Lua, from the fixes fork, called NikNaks in thirteen files: the map object with 24 methods and the leaf,
face, static prop, world light, entity and visibility objects they return, some of them by NikNaks' internal fields.

## Decision

- **An interface of the fixes' own.** `remixlua/rtx_map.lua`, the global `RTXMap`, answers what the fixes ask of the
  current map as plain tables of its own making: entities by exact class with their keys as text and `origin` and
  `angles` parsed; the 3D sky box; the map's bounds; material names; static props and their models; the compiled
  world lights with the field names of Valve's format; contents, clusters, leaf numbers, visibility sets, clusters in
  a box, boxes outside the map; the map's surfaces once each with their corners and triangles; every displacement with
  its vertices and painted alphas; a model's material names. [`rtx_map.lua.md`](../../packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/remixlua/rtx_map.lua.md)
  lists every call and its answer.
- **Two sources, the same answers.** With NikNaks loaded (a subscription in a game the player hosts, a server that
  sends it), the interface calls NikNaks' public methods and turns their answers into its own tables. Otherwise the
  fixes' binary module reads the map (ADR 0388's reader, unchanged). The interface sets no `NikNaks` global and never
  replaces or changes NikNaks.
- **NikNaks by its methods, never its version.** The NikNaks source is used when `NikNaks.CurrentMap` has every method
  the interface calls (`NIKNAKS_METHODS`), checked by name; a NikNaks without one of them is not used, and the console
  says which. NikNaks' version number is never read.
- **The fixes call the interface.** The thirteen files ask `RTXMap` instead of NikNaks. Where NikNaks' answers had
  quirks the interface does not copy, the callers ask for what they mean: the light updater takes, in one pass over
  the map's entities, every class whose name contains "light", which is what NikNaks' search for "light" found (its
  further searches for `light_spot`, `light_environment` and `light_dynamic` only listed some of those again and made
  no further light); callers turn entity values into numbers where they use numbers (a light's style, pitch, cone).
- **`autorun/cl_rtx.lua`** tries `require("niknaks")` in a protected call, includes `remixlua/rtx_map.lua` and calls
  `RTXMap.Start()`; `sv_rtx.lua` sends the file to clients. `rtx_map_source reader` (archived) takes the reader even
  with NikNaks loaded, for tests; ADR 0388's `rtx_niknaks_fallback` is gone. The debug agent's health report names the
  source (`MapSource`).

## Consequences

- Players with and without NikNaks get the same map features; with NikNaks the answers are NikNaks', reshaped.
- The two sources differ only where NikNaks departs from the map's own data or the engine's rules: NikNaks adds three
  keys to every entity and leaves the first entry of the map's texture name table out of its list; a point within
  0.1 unit of a split plane, or a box within 0.01 unit of one, is placed by NikNaks 0.98's own test of both sides and
  by the reader as the engine does. Positions are the engine's from both: a brush entity's faces are placed by their entity.
  A probe in the game compares the two sources on the same map (`tools/qa/rtx_map_probe.lua`,
  `tools/qa/rtx_map_compare.py`); the [report](../handover/niknaks-unbundle-report.md) lists what it found on four
  maps.
- Add-ons that look for the global `NikNaks` find it only when NikNaks is really loaded.
- A NikNaks that renames or drops a method the interface calls is not used until the interface follows it; the
  fixes keep working on their reader meanwhile.

## Alternatives

- **ADR 0388's fallback with its own name**, the fixes unchanged: still NikNaks' interface in other clothes.
- **The reader always, NikNaks never**: simpler, but the user wants NikNaks used when the player has it.
