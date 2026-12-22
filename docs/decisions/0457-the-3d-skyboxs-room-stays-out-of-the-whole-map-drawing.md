# 0457. The 3D skybox's room stays out of the whole-map drawing

- **Status** Accepted 2026-12-22, in the round the user asked for the day before ("Review and merge all items, and also
  review the repo's current state"). A reviewer of that round saw that gm_construct had no direct sun at noon.
- **Scope** Package only: the RTX fixes' client module (its twenty-seventh native patch,
  [skybox-room](../../packages/fixes/licenses/oversized-skinning/skybox-room/README.md), both builds), the fixes'
  `autorun/cl_rtx.lua` and settings page, one text in six languages. No loader, runtime or companion change.
- **Closes** what [ADR 0249](0249-which-sky-a-map-shows.md) left open (the miniature over gm_construct under the RTX sky)
  and the missing sun of [mp-lua-report.md](../handover/mp-lua-report.md#4-the-missing-sun-what-the-runs-show).
- **Report** [noon-sun-report.md](../handover/noon-sun-report.md).

## Context

- A map's 3D skybox is a miniature that the mapper builds in a sealed room of the same map. The original game draws that
  room only through the sky camera. From the map it is never visible: its leafs are an area of their own, and no area
  portal leads there.
- An RTX session draws the whole map in every view, because reflections, shadows and bounce light need more of it than the
  camera sees. That drawing asks neither the PVS nor the areas, so the room came with it.
- On gm_construct the room stands right over the playable part. Its floor is nine displacements, 30,000 units a side,
  11,000 units over the plaza. From the plaza they cover the sky down to 38 degrees. With the Sun higher than that, no
  direct sunlight reached the ground: from about 8 in the morning to 4 in the afternoon in summer, and at the hour a new
  game starts with. The city of the miniature hung in the sky as a cluster of specks.
- The room also covered the rain: the runtime's own test for cover found a roof over the whole map. The Enhanced sky
  measured its ground on the room's floor.
- Drawing by the PAS by hand did not bring the sun back. Remix keeps an object that the game no longer draws while it is
  out of the view (`rtx.antiCulling.object.enable`, on in the package's layer), and the camera had not moved.

## Decision

1. **The leafs of the 3D skybox's room stay out of a view's list of the world.** The engine's `R_DrawLeaf` is detoured.
   With a leaf go its faces, its displacements, and the static props and entities in it. Everything else of the map is
   drawn as before.
2. **The room is the area of a `sky_camera`** when no area portal leads out of it and no player starts in it. Where one of
   these does not hold, or the map does not say, nothing is left out. The console says at each map's start what was found.
3. **A view from inside the room draws it as before**: the sky camera's own pass, which shows a map's own 3D skybox (ADR
   0249), or a player who flies there. The engine's own answer for that view decides (`g_RenderAreaBits`), not ours.
4. **Before the map's first frame.** The fixes' Lua has the module read the map's file at its start.
5. **`rtx_patch_hide_skybox_room` 0** draws the room again, also on the fixes' settings page.

## Alternatives

- **The PAS as the default.** It leaves the room out, but also every part of the map beyond the camera's PAS: less in
  reflections and bounce light on all maps.
- **The nine displacements and the city by their textures.** The same grass and concrete are in the playable part, and
  every other map needs its own list.
- **`R_CullNode`**, where the engine itself asks about areas. Tried first. The session's `r_frustumcullworld 0` keeps the
  engine of the default, prerelease and dev branches from calling it for the world, so nothing changed.
- **Every area that the view cannot reach**, not only the sky camera's. Sealed rooms that a teleport leads to are part of
  the play, and what stands over them is not known. Left as it is.
- **A rule in the renderer.** It sees meshes, not the map's areas.

## Consequences

- gm_construct's plaza at 12:00 gets 12 to 19 times as much light as before, with hard shadows; at 18:30 nothing changes.
  157 of the map's 182 static props and 21 of its 110 displacements no longer go to the renderer.
- gm_flatgrass, gm_construct_renovation, rp_countryestatev1 and d1_trainstation_02 look the same with the room out and
  drawn, at the views taken. Rays from the spawn points toward a sun 45 and 73 degrees high, in eight directions, on 43 maps
  with a 3D skybox: gm_construct lies in its room's shadow at every one, gm_construct_renovation at 24 % of the high ones,
  gm_brmovie_complete at 22 % of the high and 12 % of the low ones, the other 40 at none.
- Rain falls on gm_construct with the runtime's own test for cover, which knows each drop's place. The companion still
  uses its own test (a trace up from the view); changing that is a later choice.
- Of 111 maps on the maintainer's disk 46 have a sky camera. Every one stands in a sealed area without a spawn point. The
  43 rooms read entity by entity hold scenery, lights and moving parts of scenery: no trigger, AI node or NPC.
- **After a visit into the room, or `rtx_patch_hide_skybox_room` switched to 1 in the middle of a map, Remix still holds
  the parts of the room that the view has not passed over since.** They go on shading the map until the player looks up
  at them once, jumps to another place or changes the map. Said, not remedied: before this decision the shadow was there
  all the time, and a remedy would have to change a Remix setting that is also the player's.
- A map's start has one detour more to enable, and MinHook stops the game's other threads for each.
- After a game update, [the signature audit](../../tools/qa/hook_signature_audit.py.md) shows whether both places in the
  engine are still found. Where one is not, the room is drawn as before and the console says so.
