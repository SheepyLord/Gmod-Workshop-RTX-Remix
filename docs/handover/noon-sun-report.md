# gm_construct's midday sun, and the 3D skybox's room

2026-12-22 · Claude · branch `noon-sun`, in the review round that began the day before · the RTX fixes' twenty-seventh
native patch, `skybox-room` ·
[ADR 0457](../decisions/0457-the-3d-skyboxs-room-stays-out-of-the-whole-map-drawing.md)

**In short.** With the Sun higher than 38 degrees no direct sunlight reached the ground of gm_construct, and a miniature
city hung in its sky. The whole-map drawing of an RTX session took the sealed room of the map's 3D skybox with it, and that
room's floor lies over the whole map. The fixes' module now finds the room in the map's file and leaves it out, on every map
that has one and on both engine lines. `rtx_patch_hide_skybox_room` 0 draws it again.

## The cause, and how it was proven

- **In the map's file:** the room is an area of its own (area 1 of gm_construct) with the `sky_camera` at -1428, 1645,
  10991. No area portal leads out of it. Its floor is nine displacements in a 3 by 3 grid, 30,000 units a side, 11,000
  units over the plaza. From the plaza they cover the sky down to 38 degrees.
- **In the game:** direct sun at 16:30 and later, none from 9:00 to 15:30, when the Sun is still 43 degrees high. With the
  room left out and nothing else changed the sun is there at 9:00, 12:00, 15:00 and 18:30. With the switch at 0 the shadow
  and the city are back in the same game.
- **It was known in one place.** The map skill's [lessons](../../skills/remix-map-pbr/references/lessons.md) name this room
  as the reason for the missing sun since 2026-11-10, found while gm_construct was remastered. That stayed in the skill, and
  the package's own maps kept the fault.
- **Why two later looks missed it** ([mp-lua-report.md](mp-lua-report.md#4-the-missing-sun-what-the-runs-show),
  [map-sky-report.md](map-sky-report.md)): both drew the map by the PAS by hand, in the middle of a game. Remix keeps an
  object the game no longer draws while it is out of view, so the roof stayed.

## The change

[The patch's page](../../packages/fixes/licenses/oversized-skinning/skybox-room/README.md) has the details.

- `autorun/cl_rtx.lua` has the module read the map at its start, before the first frame. A room is the area of a
  `sky_camera` that no area portal leads out of and no player starts in; otherwise nothing is left out. The console says
  which.
- A detour of the engine's `R_DrawLeaf` leaves the room's leafs out of what a view draws, unless the engine's own area bits
  say that the view can see the room. So the sky camera's pass and a player who flies there see it as before.
- The first version sat in `R_CullNode`, where the engine asks about areas itself. It said "Applied" and changed nothing: the
  session's `r_frustumcullworld 0` keeps the public build from calling that function for the world.
- The switch is on the fixes' settings page too (Performance > Advanced: Engine Patches), in the six languages.

## In the game

1920 x 1080, the Enhanced sky, clear weather, summer. Pictures and logs are in the worktree, `out/worktrees/noon/out/game`;
`noon-before-after.jpg` puts the main ones side by side. "Light" is the scene luminance the auto exposure settled on.

| gm_construct | Light before | Light now |
|---|---|---|
| 12:00, plaza | 0.050 | 0.607 (x86-64 copy: 0.608) |
| 12:00, plaza floor | 0.051 | 0.978 |
| 12:00, over the map | 0.147 | 0.632 |
| 12:00, grass | 0.028 | 0.467 |
| 15:00, plaza | 0.049 | 0.653 |
| 18:30, plaza floor | 0.098 | 0.098 |

| Session | Build, module | What it did | End |
|---|---|---|---|
| s1 | public, first version | the pictures of the state before | ended by me |
| s2 | public, `R_DrawLeaf` version | five views at four hours, the switch at a map's start and in the middle | exit 0 |
| s3 | public (PoC), a later version | rain and snow, gm_flatgrass, d1_trainstation_02 | stopped, see below |
| x1 | x86-64 of 2026-11-12, as shipped | switch, visit, noclip, own sky, two level changes | exit 0 |
| p1 | public, as shipped | the same | exit 0 |
| s4 | public (PoC), as shipped | gm_construct_renovation, rp_countryestatev1, the second also with `sv_cheats 0` | exit 0 |
| p2 | public, as shipped | gm_construct loaded with `sv_cheats 0`, `r_3dsky 1` by hand | exit 0 |

- **The switch in the middle of a game.** 0 draws the room again, and the plaza goes dark. Back to 1 it stayed dark for the
  3.5 s watched, and was lit after one look straight up. On the x86-64 copy the picture 3 s after 0 was still lit, the next
  one dark.
- **A visit into the room** and back: the plaza is lit, but parts of the map farther off lie in the room's shadow until the
  view has passed over the sky. After a jump out of the room (`setpos`) nothing is left. **There is no remedy for this**;
  the ADR says why.
- **Inside the room** by noclip everything is there: hills, city, masts.
- **The map's own sky** (`nativeloader_sky_here map`, which sets `r_3dsky 1`): its city and hills stand around the map as
  before, and the RTX sky afterwards has the sun again.
- **As on a server** (`sv_cheats 0` at the map's start, so `r_novis` is 0 and only the fixes' patch draws the whole map):
  0.608 on the plaza with the room out; with it drawn 0.049 and the city overhead.
- **`r_3dsky 1` by hand** under the RTX sky and the whole-map drawing: the city and the hills stand around the map at their
  true size, the plaza keeps its sun (0.607), nothing hangs overhead.
- **Level changes** gm_construct, gm_flatgrass, gm_construct: the room of each map is found, the sun is there.
- **Rain with the runtime's own cover test** falls on gm_construct with the room left out, and stops with it drawn. The
  companion does not use that test yet. Snow was not decided: its flakes came down too late for the pictures.
- **The Enhanced sky's ground** is measured at -105 to -187 units on the plaza, the view 0.5 to 2 m over it. It was measured
  at the room's floor, 11,131 units and more, before.

## Other maps

| Map | Where its room is | With the room out against drawn, same views |
|---|---|---|
| gm_flatgrass | below the map | the same pictures on both engine lines |
| d1_trainstation_02 (a Half-Life 2 map, from Workshop item 2817072898) | beside the map | nothing missing |
| gm_construct_renovation (item 3560386231) | over the map, 4,200 by 4,800 units, scale 32 | the same pictures |
| rp_countryestatev1 (item 3394600058) | above the map, to one side | the same pictures |

"The same" is measured too: the middle brightness of each pair differs by 1 % at most, and the edges in the pictures agree
(correlation 0.91 to 0.99). For d1_trainstation_02, indoors and noisier, it is up to 8 % and 0.73 to 0.92; there I compared
by eye.

**Which maps had the fault:** rays from every spawn point toward a sun 73 and 45 degrees high, in eight directions, against
the faces and displacements of the room (`out/sky/shade.py` in the worktree, 43 maps). gm_construct: blocked at every one.
gm_construct_renovation: 24 % of the high ones. gm_brmovie_complete: 22 % of the high, 12 % of the low ones. The other 40
maps: none. So most players will see the change on gm_construct only.

Of 111 maps on this machine 46 have a 3D skybox. The module's rule finds a sealed room in all 46, and no player starts in
any. gm_bigcity is not on this machine.

## A Lua reader that raises an error

The reader of the map's bytes is Lua, called from C++ that holds a half-read map. It runs in a protected call of its own.
Its error becomes a C++ exception that unwinds through the reading, every buffer is released, and `RTX_FindSkyboxRoom`
answers `false` and "The 3D skybox's room was not looked for: reading the map failed: ...". Nothing is left out then. The
regression has a reader that raises, returns something else or calls back into the module, ten ways at each of its six
calls: 60 answers, no memory left over.

## Both engine builds

[The signature audit](../../tools/qa/hook_signature_audit.py.md) finds both places once, at a function's entry, in the
public build, the dev build and the x86-64 copy, with no finding. The game ran on the public build and the x86-64 copy, not
on the dev build.

## A session that stopped

s3 stopped at its fifth map start, while the module opened. For almost three minutes, until the session's tool ended the
game, the main thread was in `NtGetContextThread`: MinHook suspends every other thread before it enables a detour, and one
of them did not stop. It was at the detours of hardware skinning, which are older than this patch; this patch's own comes
later. Four games and several builds ran, and the computer had less than 1 GB of its commit limit left. The next session
loaded the same map without trouble. No dump was written, so which thread it was is not known. Since this patch the start
of a map with such a room stops the threads once more than before.

## What a player may notice that is worse

- After flying into the room, or switching the room off in the middle of a map, shadows without a visible cause until one
  look up at the sky.
- Somebody who liked the dim midday of gm_construct gets a bright one.
- A map whose maker wanted that room to be seen from the map without area portals would lose it. None of the 46 is one.

## Not tested

- A game on a real server; `sv_cheats 0` in a local game stands for it (p2).
- The dev build in the game, VR, Performance Mode (which draws the world itself).
- Frame times: not measured, by the coordinator's wish.

## For the next agent

- Patch, sources, tests: `packages/fixes/licenses/oversized-skinning/skybox-room/`. The scratch clone with the 27 patches is
  the worktree's `out/fx/fixes`.
- Offline: [test_skybox_room.py](../../tools/tests/test_skybox_room.py.md); set `NL_GAME_ROOT` for the game's own two maps.
- A remedy for the visit was tried and taken out again on the coordinator's word: turning `rtx.antiCulling.object.enable` off
  for half a second makes Remix drop what is not drawn. It works (s3: lit without a look up), but it writes a setting that a
  player may have set.
- The picture of p2 with `r_3dsky 1` suggests a choice for players that does not exist yet: the RTX sky with the map's own
  town and hills around it. The sky camera's pass draws the whole map too then, 16 times as large and mostly under the
  ground ([facts](../RESEARCH.md), "`r_3dsky 1` under the whole-map drawing"); a player would need the PAS or a cut there.
- `rtx.weather.precipitation.occludeUnderCover` could replace the companion's own test for cover now: it knows each drop's
  place, the companion's asks only over the view.
