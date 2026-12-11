# 0388. The RTX fixes read the map without NikNaks

- **Status** Accepted 2026-12-11: the user's request of 2026-12-10, relayed from a side chat: "We still keep Niknak
  shipped in our addon, but also add a small prompt users in the main menu to subscribe to NikNak if they are not
  currently doing so. Make a new fall back code in the binary to take place in the functions my addons is calling
  from Niknak in case user is not subscribed to NikNak, in a server without NikNak or in a test environment without
  workshop mount. Work in a separate branch, don't push yet."
- **Scope** The RTX fixes' client module, both builds (the twenty-third native patch,
  [niknaks-fallback](../../packages/fixes/licenses/oversized-skinning/niknaks-fallback/README.md)); the fixes' Lua
  (`autorun/cl_rtx.lua`, `autorun/sv_rtx.lua`, four client files, a new `remixlua/niknaks_fallback.lua`, the debug
  agent's health report); the companion's menu (a new `menu/niknaks_note.lua`). No loader or runtime change. The
  bundled NikNaks stays as it is.

## Context

The RTX fixes' Lua reads each map with NikNaks, a Lua library by Nak2 (Steam Workshop item 2861839844,
<https://github.com/Nak2/NikNaks>). The package carries a copy in the fixes part (`addons/niknaks`), byte for byte
upstream commit `3ff7b4d` of 2026-06-02 (42 of 42 files; upstream `main` is 61 commits further on). Its licence is
BSD-3-Clause with a fourth clause: "Redistribution in the Steam® Workshop with or without modification, is not
permitted without specific prior written permission." The user keeps shipping it; this record decides nothing about
that clause.

`cl_rtx.lua` called `require("niknaks")` with nothing around it. Where NikNaks does not load, the call raises and the
autorun ends there: none of the fixes' client Lua runs (the convars, the render presets, every `remixlua` file, the
texture cleanup). `sv_rtx.lua` did the same on the server, which also lost its net receivers; the light updater and
three custom renderers required NikNaks at their top. Fifteen files use it, for map data only: `NikNaks.CurrentMap`
with 24 methods and the leaf, face and static prop objects they return, and `NikNaks.ModelMaterials`
([RESEARCH.md](../RESEARCH.md), "NikNaks as the fixes use it").

## Decision

- **A map reader in the binary module.** The fixes' module (`gmcl_RTXFixesBinary`, both builds) gets a reader of
  Source maps, `RTXMapReader`, written from Valve's published format, not from NikNaks' code: VBSP 19 to 21 read
  through a Lua callback (GMod's file system, so maps in add-ons, VPKs and the Workshop are found as the game finds
  them), only the lumps it needs, LZMA lumps through the SDK's tier1 decoder, at most 256 MiB, every count, offset and
  index checked; a map it cannot trust is refused with a reason. It answers the node tree's questions (leaf, contents,
  leafs in a box, a box outside the map), decodes the PVS and PAS, builds displacement grids, finds the first face a
  segment meets, and reads a model's material folders, textures and boxes from its file. One map at a time.
- **The Lua that stands in for NikNaks.** `remixlua/niknaks_fallback.lua` gives the fixes what they use of NikNaks,
  backed by that table: `NikNaks.CurrentMap` with the same methods and the objects they return, and
  `NikNaks.ModelMaterials`, keyed and shaped as the fixes' callers read them (lists the callers change are new each
  call, tables they index from 0 are keyed from 0). It reads the map at the first question, once.
- **NikNaks 0.73's answers, where the fixes depend on them.** The fixes were written against the NikNaks the package
  carries, so the fallback answers as it was seen to answer on the same maps (a probe asked both the same questions),
  not as a reader of the format would choose: `FindByClass` finds class names that contain the name ("light" finds
  `light_spot`, `light_environment` and `point_spotlight` too); entity values that are numbers become numbers,
  `rendercolor` a Color, and every entity has an origin and angles; `GetBrushBounds` is worldspawn's `world_mins` and
  `world_maxs`; the sky box is the leafs of the sky camera's area in the clusters it sees; a box is outside the map
  when a leaf it touches is; `ShouldRender` is false only for nodraw faces; static props carry NikNaks' field names;
  `ModelMaterials` lists the materials of the engine's meshes of the model (first skin, default body groups);
  `GetModels` and `GetModel`, which 0.73 does not have and the fixes check for, are left out. Three answers stay the
  reader's own: `GetTextures` keeps the map's first material name, which 0.73 drops; `SurfaceTraceLine` gives the
  first face a line meets, displacements included (0.73 missed some walls, went through a floor to its underside and
  met no displacement); a face's normal is its plane's, as 0.73 gives it.
- **NikNaks first.** `cl_rtx.lua` now tries `require("niknaks")` in a protected call; only when `NikNaks` is still
  unset it includes the fallback and installs it as the global `NikNaks` (marked `RTXFallback`), then goes on as
  before. A loaded NikNaks is never replaced. `sv_rtx.lua` tries NikNaks the same way (its own Lua never used it), and
  the four files that required it at their top do so only when `NikNaks` is unset. On a server that blocks client
  Lua the RTX client module's initializer finds `includes/modules/niknaks.lua` among the package's files and refuses a
  path two files share, so the fallback has its own path.
- **A test switch.** `rtx_niknaks_fallback 1` (archived, from the next map) uses the fixes' reader even when NikNaks
  is installed, unless another add-on has loaded NikNaks already. The debug agent's health report says
  `NikNaksFallback` when the fallback is in use.
- **A note in the main menu.** When the Steam account does not subscribe to NikNaks, a small note at the top right of
  the main menu says RTX Remix reads map data with it, with Open NikNaks, Hide and Don't show again
  (`menu/niknaks_note.lua`, the PBR note's look and the unsubscribed notice's check of the subscriptions: decided only
  from a list that is not empty and kept its size for four seconds; never over a game, a load or the PBR note; ten
  seconds on screen; six languages).

## Consequences

- Without NikNaks the fixes' client features keep running on the fixes' own reader instead of none running. In a copy
  of the public build, gm_construct with the fallback forced ran the fixes' Lua without an error, with the same
  console output as with NikNaks.
- On gm_construct and gm_flatgrass the fallback's answers equal NikNaks 0.73's except for the three above, 12 of 1,916
  leaf and displacement pairs on gm_construct, and vertex fields the fixes do not read
  ([the report](../handover/niknaks-fallback-report.md)).
- The module is about 95 KB larger in each build. The reader's first question on a map reads 1-4 MiB of lumps
  (gm_construct: 80 ms for that first call in the copy).
- The bundled NikNaks, its licence and its version are unchanged. A player who subscribes to NikNaks has two copies;
  which one the game loads was not tested.
