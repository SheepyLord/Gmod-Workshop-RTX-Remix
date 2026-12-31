# Testing

## Which checks, and when, 30 December 2026

| When | What | Time here |
|---|---|---|
| A pull request | [`tools\check.ps1`](../tools/check.py.md): the conventions, the test files that read a changed file, the changed package part, the native tests its sources reach. A pass is remembered by content for all worktrees | a repeat 1 to 3 s |
| Trying a change in the game | [`tools\steam\overlay.py <copy> --branch`](../tools/steam/overlay.py.md): the changed files over the deployed package | 1 to 3 s |
| A package of a commit | [`tools\build_package.py`](../tools/build_package.py.md), once: the publisher uploads that file | 34 s, again 5 s |
| An upload or a release | [`tools\test.ps1 -Config Release`](../tools/test.ps1.md), once, and the steps below | |

Paste what `check.ps1` prints into the pull request, the line "not run" too. Everything takes idle priority and few jobs while somebody
is at the computer ([`courtesy.py`](../tools/lib/courtesy.py.md)): the user could not debug beside our builds on that day.

A new way for a test to read files (another interpreter, a program of its own) needs a look at
[`suite_worker.py`](../tools/lib/suite_worker.py.md): what is not traced is taken from the names in the program's command and scripts.

Packed shaders and textures ([ADR 0750](decisions/0750-the-package-carries-its-shaders-and-textures-packed.md)):
`test_runtime_packed_shaders.py`, `test_runtime_packed_textures.py` and `test_pack_textures.py`. After a renderer build,
`<tree>\_CompRelease_x64\tools\spirv-pack\spirv-pack.exe check <d3d9.dll>` unpacks every shader in the DLL and compares it.

Shaders taken over from another renderer tree: `test_seed_shaders.py`; with `NL_RUNTIME_TREE=<built tree>` it also asks the fork's own script.

## RTX flashlight shadows

On the isolated RTX copy, load `gm_construct` in single-player with `-noworkshop`. At 1280 by 720
place the player at (1536, -320, -143), eye angles (8, 0, 0). Face a stationary male_07 citizen
at (1656, -316, -143.95) toward the player and freeze an oil drum at (1690, -370, -120).
Use one light at a time. Use player radius 20, cone 60, forward -20, brightness 1000 and auto gain,
then MMD radius 30, FOV 100, forward -30, brightness 0.38 and uniform lighting. Set both side and height
offsets to zero. Leave two seconds after changing **Cast RTX shadows** before capturing the
same view. Expect head, arm and drum silhouettes to the left and a steady unblocked wall.
See the [measurements](RESEARCH.md#rtx-flashlight-shadows). Repeat with manual offsets, character
aim and the Source renderer in the Lua harnesses in `test_flashlight.py` and `test_lights.py`.
Remove both models. At zero angles face along positive X from player positions (1712, -320, -143),
(1532, -320, -143) and (1292, -320, -143). Check that the wall hit by a trace from the eye
stays on the beam axis as the distance changes.
Check positive yaw for right and negative pitch for down with each light, then reset to zero.
Try a forward offset of 60 while facing a prop closer than that. The focused emitter should
leave the whole emitting sphere on the visible side. Check the face of a wooden crate head on
and at 30 degrees yaw. There should be no dark circle in the light. With `rtx_flashlight_debug 1`, compare the yellow beam with the
position and direction passed to Remix. Switch to Source and check that the beam disappears.

## A map pack on a server with Nova Defender, 29 December 2026

[ADR 0660](decisions/0660-a-map-packs-reload-command-stays-off-servers.md).

- **Offline:** [`test_map_reload.py`](../tools/tests/test_map_reload.py.md). For a new pack, or after a change of
  `loader/client/bootstrap.lua`, also run the packs' own Lua through the bootstrap: unpack each pack's `lua` folder, make
  it plain Lua (`glua_to_lua` in `tools/tests/test_glass_map.py`), let every name of the game that the harness lacks
  answer with an object that can be called and indexed, and note each name that `concommand.Add` gets.
- **On a server:** a dedicated server (`srcds_win64.exe`, in a console window of its own) with the public checkout of Nova
  Defender, `sv_allowcslua 0`, on this computer's network address: a game does not reach a server on 127.0.0.1. The pack
  of gm_flatgrass (3839342538) is the smallest whose map every install has: `poc_session.py ... install --allow-local
  <package> --allow-workshop 3839342538`, then `run --addons --map= --extra=+connect --extra=<address>:<port>`.
- **What makes the answer sure.** An add-on of the server's own registers `control_x_reload` on the client after half a
  minute: Nova Defender has to report that one, else its look came too early. It draws the time between two looks once
  per start, from 20 to 300 seconds; the test add-on's `math.random` answers 20 for that pair. The same add-on wraps
  `concommand.Add` before the package's Lua runs and sends the server each name it hears.
- **Run it on the x86-64 branch too.** The filter of what a server's Lua sees
  ([ADR 0364](decisions/0364-the-server-view-is-a-live-window-on-the-game.md)) works on the public build only, and hides
  what this test looks for.
- **On this computer alone:** in single-player and as the host of a game for four, the command table, the entry, two clicks
  in a row (one restart), and a click in Vanilla (nothing).

## Regressions from the independent PR 64 review, 29 December 2026 UTC

Use a fresh isolated single-player Construct session. Take the shared game lock and run on
the hidden desktop. Keep one baseline capture before changing each feature.

- Run [the switch probe](../tools/qa/renderer_switch_probe.lua.md). A new successful write
  report must follow each family change, including after clearing an integer flag. The
  [material tests](../tools/tests/test_material_writes.py.md) exercise 120 unrelated tints.
- Turn Source upscaling and frame generation off, manually select 4x MSAA and run the
  [water impulse](../tools/qa/renderer_water_probe.lua.md) at the same camera as the
  single-sample control. Check the reflected building, the local pixel count and the
  sampled heights. Starting from manual 4x each time, choose FSR alone, then DLSS-G alone
  on supporting hardware, then Follow RTX with DLSS. Check zero samples and quality, actual
  input dimensions and the interpolation confirmation. Turning features off must not
  restore MSAA automatically.
- With model decals enabled, hit a crate with a bullet and apply decals to a citizen and
  a ragdoll. Change renderers without creating more impacts. Inspect the same areas in
  both directions and after several returns. Remove the decals, switch again and confirm
  the surface stays clear. Repeat with the renderer interface missing in the native tests.
- In a private two-client session with the updated host and guest, check mirror transmission
  separately for both players. Change the guest to Source while the host traces. Request
  RTX again during the cooldown. It must wait without losing the guest's mirror. Change the
  host's renderer and verify that only its own mirror changes.
- Compare the full field configuration before and after a private listen test. GMod can
  omit default cvars. Check `sv_allowcslua` specifically when the host had it enabled for
  test observation. See [0656](decisions/0656-restore-the-private-listen-test-setting.md).

## Several copies of the game at once, 29 December 2026

With a package from before [ADR 0647](decisions/0647-copies-of-the-game-leave-each-other-alone.md), or without one, a
game that starts makes every other copy on the same desktop release its textures and read them again. A test that runs
beside it then shows what is not its own fault:

- a freeze of one to two seconds at any moment, and over a minute when it happens during a switch of the renderer;
- render targets that Lua painted are black;
- a crash, while a map loads at `shaderapidx9.dll+0xd871`, after a switch at `+0xba1f`. The
  [crash report](handover/crash-0xc0000005-report.md) has older addresses (cluster B).

Before you look for a cause, compare the time with the first line of `rtx-remix\logs\remix-dxvk.log` in the other
copies, and repeat the check alone. A copy whose package has 0647 is left alone once its menu is open, whatever starts
beside it. For its package the old test of patch 0092 below, a second game during an RTX session, passed three times,
once during a map load.

## Options and probes of the renderer switch, 28 December 2026

For tests and comparisons only. Players need none of them. Options that begin with `rtx.` go into a file of their own,
named after the game's (`DXVK_RTX_CONFIG_FILE=<the game's rtx.conf>,<extra.conf>`), those that begin with `dxvk.` into
the game root's `dxvk.conf`.

| Option | Where | What it does |
|---|---|---|
| `-nl_reload_textures` | launch option | A switch reads every texture twice, as the engine does by itself, and render targets that Lua painted come back black. Compares times ([ADR 0634](decisions/0634-textures-stay-through-a-switch.md)) |
| `-nl_no_read_ahead` | launch option | A switch unpacks the files of a packed map one after the other, as the engine does by itself. Compares times on such a map, gm_frutiger_aero for one ([ADR 0740](decisions/0740-a-packed-maps-files-are-unpacked-ahead-of-a-switch.md)) |
| `fs_monitor_read_from_pack 1` | the game's own variable | One console line for every read of a map's archive, with the file's name: what a switch or a map's start reads, and how often |
| `-nl_queue_check_no_flush` | launch option | The queue check flushes nothing. Since [ADR 0640](decisions/0640-rtx-does-not-depend-on-the-switch.md) this costs the live switch only: the start has to be path traced |
| `rtx.reflexSecondFrame` (True) | Remix option | False: one frame may wait while Reflex is on, as before ([ADR 0639](decisions/0639-two-frames-may-wait-while-reflex-is-on.md)) |
| `rtx.gmod.releaseMemoryInSource` (True) | Remix option | False: the path tracer keeps its memory while Source draws ([ADR 0637](decisions/0637-source-gives-back-the-path-tracers-memory.md)) |
| `rtx.tlasPreferFastTrace` (True) | Remix option | False: the scene's top structure is made for a fast build instead of fast rays |
| `rtx.atmosphere.cloudRenderVisibleOnly` (True), `rtx.atmosphere.cloudVoxelGridBakeInterval` (1/30) | Remix options | False and 0: all clouds of the Standard sky in every frame ([ADR 0636](decisions/0636-the-standard-skys-clouds-are-marched-where-the-sky-is-seen.md)) |
| `dxvk.holdRasterPipelines` (True for Garry's Mod) | `dxvk.conf` | False: the game's cached raster pipelines are compiled at the start ([ADR 0635](decisions/0635-what-a-path-traced-session-does-not-hold.md)) |
| `dxvk.fewCompilersWhenFast` (True for Garry's Mod) | `dxvk.conf` | False: all threads load shaders from the beginning ([ADR 0638](decisions/0638-system-memory-in-small-blocks.md)) |
| `DXVK_NAME_DESCRIPTOR_SETS=1` | environment | Descriptor sets have their names again, for a capture |

**What to look for.** On the console: `[NativeLoader] Source renderer: switchable (fixed and SM3 materials)` once a
start, and `Fixed-function RTX materials ready in N ms` or `Source DX9 materials ready in N ms` once a switch and
direction. None of these: `reads every texture again`, `do not rest while materials are made again`,
`Projected lights with shadows cost time`, `fog can be darker`. In `remix-dxvk.log`: `[Source shaders] Put back the
game's comparison of shader constants, before the first frame.`, `[Source raster] world draw with VS 3.0 and PS
3.0`, `[Source raster] released ...` after a visit with an upscaler that RTX does not use, `DXVK: The game is rasterized
now, compiling the cached pipelines of N sets of shaders` at the first Source frame, and `DXVK: The driver compiles
shaders, all compiler threads join` after an update of the driver only.

**Probes** (single-player, `gm_construct`, [`poc_session.py`](../tools/poc_session.py.md) with `--addons`):

- [The switch probe](../tools/qa/renderer_switch_probe.lua.md) needs `--lua-shots 240` now, and `--hide-hud`. It also
  writes a colour on a wall material and fails when one value that Lua wrote does not come back. With
  `--extra=+mat_antialias --extra=4` it checks that the menu turns MSAA off, with `--extra=+r_worldlights --extra=2` the
  number of lights (2 with RTX, 4 in Source, 2 again).
- [The reversal probe](../tools/qa/renderer_reversal_probe.lua.md), also with `--lua-shots 240`. It could not pass since
  the water stays alive in Source, and has been repaired.
- [The water probe](../tools/qa/renderer_water_probe.lua.md), once more with `rtx_water_interaction_quality` 3 and 4.
- An exit with code 1 can be a crash: look for new files in the copy's `crashes` folder after every run. The session
  tool does not collect them.

## Game tests of the pull request 64 review, 28 December 2026

The corrections of the review were tested without the game, each in stand-ins of the game's own modules. This is the
list of what only the game can show, by session. "Published" is the Workshop package of `9735c8ef3`. The commands are
for the console, and `cl:` stands for `lua_run_cl`. Import both guard modules, both modules of the RTX fixes, the glass
module, the Model Hotloader's natives and the runtime first: they belong together.

Three things have had one run each, on 29 December, and passed: glass that breaks and lies still in Source (sessions 3
and 8), the switch as a guest on a server without the package, both games on one computer (session 7), and two round
trips by script on the development and the x86-64 branch (session 9). The
[report](handover/pr64-review-report.md#in-the-game) has the results.

Then five testers went through sessions 1 to 5 on copies of the public build. The report has what they found. These
checks caught faults that no test without the game had seen, so repeat them after a change to the guard, the switch or
the runtime:

- **The interface of an RTX start.** Open the spawn menu before the first switch. Its windows are not black.
- **Maps left in Source.** Choose Source on gm_construct, then `map gm_flatgrass`, `map gm_construct` and so on, four
  maps, each left in Source. The fourth still has its textures, and the console never says "bad reference count".
- **Decals in Source:** the map's graffiti and posters, and a spray made in RTX before the switch, are lit like the wall.
- **Lights that Lua made before the switch.** In gm_construct's dark room, `cl: NLA = ProjectedTexture()
  NLA:SetTexture("effects/flashlight001") NLA:SetPos(LocalPlayer():EyePos()) NLA:SetAngles(Angle(20,0,0))
  NLA:SetFarZ(3000) NLA:SetFOV(60) NLA:SetBrightness(20) NLA:Update()`, then the switch. The cone is on the floor a
  second after Source's picture. `NLA:Remove()` at the end.
- **Meshes that Lua made.** One made with `Mesh(material)` in RTX is there in Source, one made in Source is there in RTX,
  for `UnlitGeneric` and `VertexLitGeneric` with and without a normal map. An imported prop without a normal map, and one
  spawned in Source, stay through two round trips.
- **The picture between the pictures.** Look at the window from outside, some 50 times a second (`PrintWindow`, as
  [`poc_session.py`](../tools/poc_session.py.md) takes its pictures), through both changes and through a map that starts
  in Source, on a map with HDR light. No picture is black or nearly black, no lake is a white sheet, and at such a start
  the loading picture stays until Source's first.
- **Fog that Lua sets, as many game modes do.** `cl: hook.Add("SetupWorldFog", "nl", function() render.FogMode(1)
  render.FogStart(200) render.FogEnd(2500) render.FogMaxDensity(.9) render.FogColor(255, 40, 40) return true end)` with
  `rtx.volumetrics.enable` off: far walls are red in RTX, in Source and in RTX again.
- **Glows ask how much of them is in view.** Look at the map's own sun on gm_construct from (-1500, -1500, 700) with pitch
  -41 and yaw 117, by night too (`nativeloader_sky_follow_map 0`, `nativeloader_sky_hour 23.5`). `cl:
  hook.Add("PostRender", "nl", function() print(util.GetSunInfo().obstruction) end)` gives 0 in every frame of RTX,
  where nothing glows there, and 1 in every frame of Source, where the sun does. Before the correction it was 1 or jumped
  in RTX, and in Source it jumped too. `util.PixelVisible` of a point behind a building is 0 in both. Once more with a
  second view in each frame, such as the tool gun's screen with the background `camera`: still 0 in RTX.
- **A return where RTX shows the map's own 3D sky.** `nativeloader_sky_here map` on gm_construct, the sky in view at the
  start, two round trips. After "returned to RTX" `remix-dxvk.log` has no "Camera cut detected" and no new start of the
  radiance cache, and no picture shows the sky's small model.
- **Imported props that one sees through,** in Source: one with the colour tool at half opacity, one with the render
  effect Hologram, both under a lamp with shadows, then with a halo. They stay whole. In RTX they are not drawn, as in the
  published package.
- **The ground beside a character after a return.** An imported character on gm_construct's lawn by day, two round trips:
  for a minute after each no warm light flickers on the grass near its feet, and bounced light is right at once.
- **A second copy of the game** that starts while the first loads a map, and one that has only just started itself.

### 1. RTX without a switch, beside the published package

Same maps, same views, both packages. Nothing may look or cost different, except where a line says so.

- **Start.** Menu and HUD complete, the start-up picture visible and not black. `remix-dxvk.log` says "[Source shaders]
  Put back the game's comparison of shader constants, before the first frame.". `cl: print(render.GetDXLevel(),
  render.SupportsPixelShaders_1_4(), render.SupportsPixelShaders_2_0(), render.SupportsVertexShaders_2_0(),
  render.GetHDREnabled())` gives 80 and four times false.
- **Settings:** `r_worldlights` 2, `r_fastzreject` 0, `r_dynamiclighting` 0 (in a start with `+map`), `cl_detaildist`
  2048, `r_flashlightdepthtexture` 1.
- **Faces.** `npc_kleiner` and a ragdoll of `models/player/group01/male_07` with `jaw_drop` at 1: teeth and tongue
  follow the jaw. With `r_forcehwskin 1` typed in the console the whole face moves. Set it back to 0.
- **Glow.** Combine soldier, elite, prison guard and the citizens' turret have their glowing eyes and lamps. Compare the
  first-person sleeve of a citizen too.
- **Surfaces** that need the old names: `glass/reflectiveglass001`, a `SolidEnergy` material, `Refract_DX90` on
  gm_gmall_2, and a prop whose file is `"screenspace_general_8tex" { "$basetexture" "models/props_c17/oil_drum001a"
  "$model" "1" }`. All visible.
- **Colour and fog.** gm_poolrooms and gm_concretecity without a tint over the traced picture; an HDR map with fog and
  volumetrics off has the fog's colour of before. A menu that blurs with `pp/blurscreen` is blurred, not white.
- **Props with a texture that is made not to repeat,** several of one kind side by side: every copy looks the same. They
  may differ from the published package only where the texture coordinates leave the picture. Props with scrolling or
  scaled textures look as before. The eyes of `npc_kleiner`, `npc_alyx`, `male_07` and a model with refracting eyes too:
  both irises.
- **`npc_antlionguard` and `models/props_c17/bench01a.mdl`** as before. A Half-Life 2 coast map with RTX Water off: the
  water seen from below is not the error texture.
- **Glass.** Break an annealed, a tempered and a wired pane: the same look and cost; all `source_` numbers of
  `cl: PrintTable(NLGlassDebris.Stats())` stay 0. One splash and one dive with RTX Water.
- **640 x 480 in a window,** weapon in hand: hands, weapon and glass are traced as at 800 x 600.

### 2. The switch by script

The switch probe, the reversal probe and the water probe, plain and with the extra arguments above. Then the race that
crashed the old build, as client Lua: twenty round trips, each with the fixes' list of materials filled anew just before
the reload. Run it once with `mat_queue_mode` 2, and once on each of the three branches' copies.

```lua
local n, phase, at = 0, 'arm', SysTime() + 2
hook.Add('Think', 'nl_race', function()
  if SysTime() < at then return end
  local active, requested = nlengineguard.RasterV1()
  local source = nlengineguard.SourceShadersV1()
  if phase == 'arm' then
    if active or requested or source then return end
    RunConsoleCommand('nativeloader_rtx', '0') phase = 'fill'
  elseif phase == 'fill' then
    if not requested then return end
    RTXMaterialPipeline.ClearCache() phase, at = 'source', SysTime() + 1
  elseif phase == 'source' then
    if not (source and NativeLoaderDX9Active) then return end
    n = n + 1 print('NL_RACE', n) phase, at = 'back', SysTime() + 3
  else
    RunConsoleCommand('nativeloader_rtx', '1') phase, at = 'arm', SysTime() + 4
    if n >= 20 then hook.Remove('Think', 'nl_race') print('NL_RACE_DONE') end
  end
end)
```

Expected: `NL_RACE_DONE`, a normal quit, no new file in `crashes`. The old build ends with code 1. Then ten quick round
trips on gm_csgoagency and the choice pressed twice during one freeze: the picture settles in the last choice. After a
round trip set `rtx_texture_bind_cache_check 1` in RTX: `rtx_texture_bind_cache_stats` names 0 mismatches.

### 3. One round trip on gm_construct, by hand

Prepare in RTX, go to Source, look, come back, look again. Everything in RTX afterwards is as before the visit.

- **What add-ons wrote:** a scope with a picture, a text screen, a tinted prop, an edited wall (Advanced Material
  Editor), another blood colour (`bloodoverhaul_scheme blue`, `bloodoverhaul_test` before and after). All as before in
  both. `cl: PrintTable(NativeLoaderRenderGuard.materialWrites)` has `failed` 0. The same once more on a map started in
  Source.
- **Painted once:** hide a part with the Advanced Bodygroup Tool and shoot a part off a compiled character. Holes and
  hidden parts stay, nothing turns black. The render target of the script below prints 10 200 30 in Source and in RTX
  again, with `-nl_reload_textures` 0 0 0.
- **Light in Source:** walls of a map loaded with RTX have their HDR light, not flat and not too dark, and a projected
  light still casts shadows. **Particles,** explosions, smoke, decals, PBR maps and the interface's solid boxes in RTX
  afterwards, also when the switch came while the maps of a new character were still being made.
- **Water, facing the lake, recorded at 60 frames a second or more.** The lake stays until the first traced frame. Then
  it is RTX Water's, without a grey or purple sheet and without a black bed. In Source a shot makes one splash, near and
  from over 3,000 units away, a heavy crate one, a ragdoll RTX Water's white one. `cl:
  print(bit.band(Material('effects/splash2'):GetInt('$flags'), 4), #RTXWater.Clouds.list)` prints `0 0` after a shot.
  The Sandbox emitter's "Water splash" shows. Splashes in Source, 20 seconds, then RTX with its first two seconds
  recorded: no white sheet, no old rings. Is there more than one dark frame?
- **Under and over water:** `noclip`, `setpos -512 3459 -118; setang 24 90 0`, Source:
  `cl: print(RTXWater.Native.inWater, RTXWaterNative.Stats().cameraInWater)` prints `false false`, and true only in a
  real dive.
- **Light of the spray:** ragdolls into water in the sun, in the shade and at night: white, darker, never glowing.
- **Wet things and the older solver:** a crate lifted out of the water is still wet after a visit. With
  `rtx_water_native 0` a shot leaves one ring in Source, a ragdoll one ring, and the surface is back in RTX.
- **Glass in the dark room:** a tempered, an annealed and a `nlglass/frost` pane, whole, cracked, falling and on the
  floor, with and without the flashlight, with a lamp switched on and off. About as dark as the wall, brighter in the
  light, following the lamp within about a second, no board or black glass in any picture at either end of the switch. A
  window between a bright yard and a dark room, broken inwards over a table: after ten seconds the glass on the table is
  as dark as the room.
- **Glass that moves,** above 60 frames a second, recorded: a tempered 128 x 128 pane, a second one ten seconds later,
  one from 30 m away, a walk, a car and a grenade through dice, dice on a lift that rises and stops. They are seen to
  fall from the first moment, none goes on and off, none on the floor vanishes, no doubles are left, and on the lift
  they lie on its floor. Look at the lift in RTX too: there they stay up to 2 units above it, as in the published
  package. Powder of a bottle shot in RTX after a visit looks as in a session that never switched.
- **Weapons:** an ARC9 weapon with sticker, scope, holosight and camo, an MW Base weapon with an optic, and one weapon
  drawn for the first time in Source. In Source sights, reticles and camos work and no lens is black. In RTX nothing is
  black or flickers.
- **Lamps and lights:** one of each tool, colour, texture, off and on, removed. In Source a cone with shadows and a
  glow, after the return nothing left. No error about including `gmod_lamp.lua` or `gmod_light.lua`.
- **Two linked Seamless Portals** (script below): in Source both openings show the other side and line up at their
  edges, one that was moved is in its new place in RTX, one that was removed is gone. In RTX nothing is drawn twice. The
  second script prints true, in Source false, true again.
- **MMD flashlight and rim** on a character in a dark room: a cone with shadows and a rim in Source, dark when off, one
  light of each after the return. Is 0.28 bright enough in Source?
- **Imported character and prop:** solid hair without holes from the first traced frame, the same expression, eye whites
  and sheer cloth; a prop keeps its colour, picture and normal map (`cl:` over `mmdhl.props.RenderCache`: no texture is
  nil), also when it is removed before the switch and spawned after it. Bullet holes with the flashlight on: no missing
  or doubled patches. A prop that had nine colours in turn keeps its last one. A library preview left open stays right.
- **Compiled models in Source:** have `npc_kleiner`, `npc_alyx` and `models/player/group01/male_07` in view with RTX on,
  your own body too (third person or a mirror), then switch. From about 60 units and 30 to 40 degrees to the side each
  eye has one iris, also after a second round trip. A model with a group of 32,768 vertices or more, such as the fish of
  gm_frutiger_aero, keeps its shape. `r_forcehwskin 1` and `r_forcehwlight 1`, typed in the console in Source, change
  nothing (set both back to 0). With `r_hwskin_debug 1` the console says "KEEPING legacy HW VTX" on the way to Source.
- **Local player shadow and weapon copy on:** no second body round the first-person camera.
- **A held prop** has its outline in Source and none in RTX. **Mirror:** the reflection in Source, a complete room in
  RTX. **Sky:** painted, with stars, in Source. **Chrome** (`debug/env_cubemap_model` on a prop): white in RTX, the
  map's reflection in Source. **First spawn point:** no green box. **Toolgun screen** keeps moving.
- **`poster 2`** in RTX, and in Source the game's own.
- **Problems window** in an RTX start: six of GMod's warnings are missing. Then quit the game while Source is shown.

```lua
-- Two linked portals before the player (lua_run)
local p = Entity(1) local t = p:GetEyeTrace() local s = p:GetAimVector():Angle():Right() * 120
local a, b = ents.Create('seamless_portal'), ents.Create('seamless_portal')
a:SetPos(t.HitPos + t.HitNormal * 60 - s) b:SetPos(t.HitPos + t.HitNormal * 60 + s)
for _, e in ipairs({a, b}) do e:SetCreator(p) e:SetAngles(Angle(0, (p:GetPos() - t.HitPos):Angle().y, 0)) e:Spawn() end
a:LinkPortal(b)
-- Whether Remix draws them, asked within a frame (lua_run_cl)
hook.Add('PostRender', 'nlp', function() hook.Remove('PostRender', 'nlp')
  for _, p in ipairs(SeamlessPortals.Portals) do print(p, SeamlessPortals.IsRemixPortalClaimed(p)) end end)
-- A render target painted once: the first part before the switch, the second after it (lua_run_cl)
local rt = GetRenderTarget('nl_wipe', 64, 64) hook.Add('PostRender', 'w', function() hook.Remove('PostRender', 'w')
  render.PushRenderTarget(rt) render.Clear(10, 200, 30, 255) render.PopRenderTarget() end)
hook.Add('PostRender', 'r', function() hook.Remove('PostRender', 'r')
  render.PushRenderTarget(GetRenderTarget('nl_wipe', 64, 64)) render.CapturePixels() print(render.ReadPixel(5, 5))
  render.PopRenderTarget() end)
```

### 4. Other maps

- **Started in Source** from the main menu, first six seconds recorded: gm_construct (the lake is there from the first
  frame, no dark panes), then RTX: the remaster looks as after an RTX start. A map with its own 3D sky, such as
  gm_omv_dijiang: the sky is there after the return, and the next map has normal visibility.
- **Performance Mode on:** a round trip, a change of the setting while in Source, and a start in Source. Source shows
  props, terrain and grass once, with light and without the progress box.
- **A map with a painted sky** other than gm_construct and gm_flatgrass: a drawn sky in RTX, the painted one within a
  second in Source, the drawn one again after the return.
- **A map with many plain colours:** no hitches in the first seconds after a return, and the colours are right.
- **Remasters,** RTX, Source, RTX: gm_gmall_2, gm_brmovie_complete, gm_vacationpool, gm_csgoagency and gm_omv_dijiang.
  In Source no grey boards and the map's glow sprites; back in RTX no wrong plain colour for longer than a moment, no
  dark plane before the windows of gm_omv_dijiang.
- **gm_poolrooms:** at the curved walls (`setpos 3377 0 -62; setang 0 90 0`), the light shafts
  (`setpos 2389 100 380; setang -30 90 0`) and the north hall (`setpos 492 6382 20; setang -60 0 0`). In Source small
  lit tiles, light shafts, no white ceiling panels, and no large tiles during the freeze. With `rtx_water_waves ripple`
  moving caustics in RTX and no speckles in Source. With
  `nativeloader_sky_enhanced 1; nativeloader_sky_style_volumetrics 1` no thick fog after 70 seconds (the published
  package fills the halls).
- **Automatic categories:** a map started in Source, RTX, a few seconds: decals and posters sit on their walls.
- **A level change and a disconnect in Source,** then RTX on the next map: no hang at the end of the map, normal PBR
  work.

### 5. The renderer in Source

- **ARC9, the most important one:** gm_construct, DLSS at full resolution, then at Performance. A gun held from the hip
  has edges as smooth as those of a stock weapon. Aim through a reflex sight: gun, hands and sight stay smooth. The same
  with DLSS-G while you turn: the gun does not judder against the world.
- **ARC9's scopes:** with a collimator or `arc9_cheapscopes 1` the picture in the lens stands still. A picture scope
  with a frame limit (the Escape from Tarkov pack has such) on gm_csgoagency: no flicker while aiming.
- **FSR 3 frame generation under a colour correction** (gm_csgoagency), `mat_colorcorrection` 1 and 0: motion is clearly
  smoother than without it, crosshair and HUD stay in place. The same with DLSS-G.
- **Still pictures there,** DLSS at full resolution and at Performance: two screenshots a few frames apart with
  `mat_colorcorrection` 1, then 0. All are sharp, none is shifted.
- **Under water,** standing still: apart from the water's own movement the picture does not shake.
- **A prop held with the physics gun** on gm_construct and modern_house, DLSS and FSR: the picture stays sharp, the
  outline is complete and steady, nothing shows through walls.
- **Screen effects,** one after the other: `pp_colormod`, `pp_sharpen`, `pp_bloom`, `pp_motionblur`. The picture stays
  sharp and still.
- **V-Sync:** RTX without frame generation and with V-Sync ticked in Alt+X. Visit Source with its own DLSS-G, then with
  its own FSR generation. After each return V-Sync is still ticked and works.
- **Video memory** at 3840 x 2160: note it in RTX, visit Source with DLSS and DLSS-G, return and note it again. Then
  change from DLSS to FSR inside Source and wait 15 seconds: it falls again, and the log says
  `[Source raster] released DLSS`.
- **A map started in Source with DLSS-G:** Reflex is active from the first frames.
- **DLSS-G in RTX with `mat_antialias 4`** from the console: about twice the frames are shown, and the log says "frame
  generation gets each frame before its UI".

### 6. Starts, notes and the main menu

- `-nochromium +map gm_construct`, `+connect` to a server right at the start, `patch_sets.allow_rtx_render_patches`
  false with `-insecure`, and `-nl_queue_check_no_flush`: path traced each time, HUD complete. The first two can switch.
- **The note:** put a `source-shaders.json` with the real sizes and time stamps of both DLLs into
  `garrysmod/data/native-loader`. In the public build 27128702 they are 34832384 and 1796324040 for materialsystem.dll,
  913408 and 1796323961 for shaderapidx9.dll. The first start is path traced without a switch, Remix's log has a
  warning, and the file is gone when the menu is open. The second can switch. The same with `-dxlevel 95` typed by hand.
- **Home page** at 1280 x 720, 1920 x 1080 and 3840 x 2160 with the loader's update notice: the Map renderer panel
  covers no notice.
- **MSAA:** 4x in the video options with RTX: off within a second, one line on the console.
- **Idle:** with RTX settled `hook.GetTable().Think.nativeloader_renderer` and
  `hook.GetTable().PreRender.nativeloader_renderer` are nil.
- **A New Game** with `sv_cheats` 0: both directions work and all settings come back.

### 7. With a second computer or client

- **A guest with the package** on an RTX host with it, `sv_allowcslua` 0, gm_construct: no mirror and no lost walls for
  the guest while tracing. With [0654](decisions/0654-mirrors-follow-each-viewer.md), verify the guest
  gets the mirror in Source. One switch at once, the second waits with the text about 20 seconds; a map change meanwhile, and the next
  map starts with that choice; no doubled panels on gm_poolrooms. Let the guest push against the mirror: does it jitter?
- **A guest on a host with the published package:** the panel says "Source lighting" and never stays at "Switching
  renderer...".
- **A server without the package,** in Source: other players' shots into water splash at once, one's own make one splash
  each.
- **A second player's lamp** in Source.

### 8. Time and memory, on a quiet machine

- RTX frame time on gm_construct and gm_gmall_2 (projected lights) against the published package, without a switch: no
  slower.
- A switch with many add-ons, with and without `-nl_reload_textures`, and what the first switch of a session costs. Once
  more while a second copy of the game starts: it takes no longer, and neither game stands still, turns painted pictures
  black or ends. The same with a second copy that starts while the first one loads a map.
- Ten round trips on one view: private memory, video memory and `variants` of `RemixMaterial.GetMaterialHashStats()`
  stay level.
- Glass in Source: a tempered and an annealed pane beside a table, then ten seconds of rest: `source_meshes` does not
  change and `think_ms` is near 0. The frame rate with the dice in view and out of view gives the cost of about 150
  draws (five panes: about 350). `source_sum_ms` divided by `source_meshes` is what a mesh costs: up to 0.03 ms is
  comfortable, from 0.08 on watch several panes at once (0.06 to 0.10 on a busy computer). A rocket into five tall
  panes: the nearest is complete first, `source_peak_ms` is 2 to 5.
- Ten or more imported characters, quick switches: `mmdhl.Decode(mmdhl.native.RenderStats())` has as many
  `streams.instances` as characters right after the return.
- `rtx_water_status` during a large splash in Source; a crowd of `npc_combine_s` in Source against the game without the
  package.

### 9. Virtual reality, other builds and cards

- VR (both locks of rule 11): the hands, the held weapon and the lake in both eyes, as with the published package. No VR
  session has run on this device yet. Then VR started from Source, and the switch during and after VR.
- Session 1 on the dev and the x86-64 copies, and a round trip looked at by eye.
- An AMD card: an outline in Source below full resolution, and a look straight down on moving water.

## Visible impacts during a renderer switch, 28 December 2026 UTC

In single-player, record the same camera before a hit, after the hit, after
switching and after clearing it. Keep the following controls separate.

- With an imported test model, hold the pose fixed and use the stock pistol.
  Put a contrasting card just behind the hit in a private fixture. Change its
  colour and check the centre of the opening. Clear damage with the card still
  behind the surface. The repaired fabric should hide it. Next, remove the
  card and check the usual layer or skin-coloured lining. Repeat with two
  controlled hits on either side of a switch. Check that the live masks are
  released on clear. Counts alone cannot reveal an extra uncut draw.
- Shoot a tempered pane and capture the falling plates, then look down at
  the pieces. `NLGlassDebris.Stats()` has `source_faces` (quads in meshes now),
  `source_told`, `source_meshes`, `source_ms`, `source_sum_ms`, `source_peak_ms` and
  `source_most`. Compare with the native moving and resting counts. Walk away, return to
  the same camera and check the floor again. Allow for normal ageing.
- Shoot the lake in Construct and sample native heights until the disturbance
  fades. Repeat with the [direct water probe](../tools/qa/renderer_water_probe.lua.md)
  and its [pixel check](../tools/qa/renderer_water_pixels.py.md). This separates
  the solver's visible effect from the splash. Compare the same part of the
  lake and the same viewing angle on return. See the [field observations](handover/sm3-review-64.md).

## Renderer profiles and effects, 28 December 2026 UTC

Start at the home page, select Vanilla (Source) and close each panel. Start a map.
Check the first settled frame for the chosen renderer. Disconnect and confirm
that closed panels stay closed. Start the game again. Both panels should be
visible with RTX selected.

Use [the switch probe](../tools/qa/renderer_switch_probe.lua.md) on a fresh RTX
map. Verify a single-sample depth and colour path, native-resolution DLSS or FSR
with the default Source quality, and the same generator as RTX. Compare an explicit
Source override against the live RTX settings and the input dimensions in the log.
Test both generators only on supporting hardware. The confirmation comes from
interpolated frames. A selected option alone does not prove interpolation.

Place impacts on a pane and concrete in each renderer. Check the same marks on
both returns. On a water map, locate an actual surface polygon, observe a shot
and its wake, and compare the plane and contact table identities before and
after. For imported clothing check the per-instance drawing counters, mask
bindings and hardware skinning before a hit, after a hit and after a clear.
See the [review report](handover/sm3-review-64.md).

## Renderer field checks, 28 December 2026 UTC

Check the startup menu with the console hidden. Then open the console over the
scene as well as over Q. Its letters can survive a missing background.
Use [the pixel checks](../tools/qa/renderer_menu_pixels.py.md) for both. Move
the player to the Construct mirror for a native reflection check. Moving just
the camera does not put the mirror in the player's visibility set. Check the
remaster bindings and timer after the first and second returns, including
after the timer expires. The [field report](handover/sm3-field-28-report.md)
includes the separate launch, switch and presentation evidence.

Before the first map, hide the console and check that the main menu has
visible navigation links, the GMod logo and the bottom toolbar. The rotating
background and a loaded Chromium document can appear even if none of the
controls reach the screen. See [the startup failure](handover/main-menu-sm3-report.md).

## Life and Feelings recovery, 28 December 2026 UTC

See the [isolated evaluation](handover/alive-reevaluation.md#results-from-the-isolated-evaluation)
for the actual scope. The trial ran the two packages in separate single-player
and loopback sessions. Preserve the distinction between archive checks,
simulated API calls, emitted sounds and a recorded game mix. Report whether
another process was active. A functional result does not qualify a timing
or change the project's crash-evidence rule.

For reciprocal gaze keep the original `pair` timing and direction checks.
The `motion_return_glance` case places the return and the hand gesture on
one turn and verifies the target that clients can actually receive. It also
checks an explicitly aimed look and removal of the other character.

Use `motion_observers` and `motion_direct_view` for the damage callback,
blocked witnesses, late turns, contested motion and a change of target.
The `priority` voice scenario uses the bank's distance function and actual
issuance in the simulated listener, then checks the same gain with and
without a full budget. See [decision 0619](decisions/0619-life-crowd-priority.md).

The `versions` and `partial` cases in [the face recovery tests](../tools/tests/hotloader_face_recovery.lua.md)
separate bridge version, body motion, model profiles and mouth editing.
An unavailable getter must leave the stage intact. Installing a compatible
getter late enables the corresponding body motion on the next transition.

Use the [local handover](handover/alive-reevaluation.md) to distinguish the
evaluation package from the release. Test the currently mounted archive, its
native identity and the exact standalone EEER version. Keep the two add-ons
in separate repositories. Use a private test installation and restore its
configuration and databases between runs.

1. Run the [Life harness](../tools/tests/test_hotloader_life.py.md), the
   [motion](../tools/tests/test_hotloader_motion_recovery.py.md),
   [face](../tools/tests/test_hotloader_face_recovery.py.md) and
   [preferences](../tools/tests/test_hotloader_settings_recovery.py.md)
   suites. Check all previous defaults, save at 1 percent and reload. Exercise
   permission failures and a partial write. Run all native tests including
   mapped and missing teeth, overlapping cries and a rapid loss of awareness.
2. Compare the [production voice adapter](../tools/tests/test_voice_recovery.py.md)
   and [recording index](../tools/tests/test_sound_speech.py.md) to the
   extracted archives. Verify every path, digest, frame count and packed duration.
   In the game record a weak cry, heavy cry, fear and strain at three distances.
   Compare the actual release of air to the last scheduled lip sample.
3. Try both the ordinary and the imported actor with each standalone version.
   Exercise a real hit, a stand-in body, death and respawn. Toggle each group
   and the display. A guest missing the whole or part of the recording set
   needs the original effect. Repeated spawns must draw on both clients.
   Test a snapshot under delayed slider updates, Resume, the animation player's
   keep-expressions setting both ways, an early stop and a Sandbox save.
4. Keep timing separate from inspection, captures and multiplayer. Use the
   same four assets, camera, sky, seed, renderer settings and 120 Hz simulation
   on both sides. Check 0, 1, 4, 10 and 20 actors, repeated contacts, four active
   and eight passive bodies, then remove them. Retain the raw frame intervals,
   GPU pass windows, CPU and memory measurements. Reject contested runs and
   compare repeat-to-repeat spread before interpreting any change.

## Renderer switch, 27 December 2026 UTC

Run the [LuaJIT cases](../tools/tests/test_renderer_switch.py.md) and the
[real panel probe](../tools/qa/renderer_switch_probe.lua.md) with `--lua-shots 240` on a fresh Sandbox map.
A passing session includes `NL_RASTER_PASS`, all eight shots, no Lua errors, restored settings and
normal exit. Inspect the checkbox in both panels. It must agree with the submitted mode.

Run [the menu pixel check](../tools/qa/renderer_menu_pixels.py.md) on the same
captures. On a 4K Agency test, look down the west office corridor through the
windows and across the yellow helipad. Check these views on first load, in
Source and on return. The skyline must remain behind the glass, walls and
roof. A 720p run exercises only the smaller refraction target. See the
[field report](handover/agency-sm3-report.md).

Repeat with a fixed camera, a moving prop, a view of the lake, a map change and a fresh launch.
Keep foreground HUD text at display size. Check `[Source raster]` in `rtx-remix/logs/remix-dxvk.log`
and the corresponding `RasterV1` sample. A selected upscaler in the options is insufficient.
In separate tests turn frame generation on with DLSS, with FSR and without an upscaler.
Require matching successful interpolation callbacks. Mixed modes should retain the selected
generator. Confirm the re-enabled traced frame before quitting.
[Evidence](handover/renderer-switch-report.md).

## RTX remote-server trace round (2026-12-05)

Use the disposable client and dedicated server in the branch's `out/server-invisible/fixture`, never the field
install. `tools/lib/hidden_desktop.py` runs the client; `srcds` needs its own visible or headless console and binds
the LAN address. Repeat the same two maps and actions with the published package and the branch package: join,
run the old reload command if registered, open the RTX Remix bar and use the reload action, change map, request a
debug report and snapshot the client realm. Compare Nova detection and verification, the server's named
`Player:GetInfo` values, commands, hooks, net receivers, local files, DX answer, verified script count and errors.
Run the final candidate with `sv_allowcslua 0`; a `1` comparison is supplementary. Do not subscribe or download
anything through Workshop or steamcmd without the user's approval. A branch-only Release gate is
`tools/test.ps1 -Config Release`; the Debug `fs_accel` failure is known. The measured outcomes and limits belong in
[server-invisible-report.md](handover/server-invisible-report.md).

For the classic-defaults route, add a disposable server command listener and invoke the client reset **after**
the map/light snapshots. Keep that evidence apart from the lighting comparison: the reset deliberately changes
saved client settings, so a subsequent run must use a fresh PoC copy. The final clean `sv_allowcslua 0` comparison
is under `out/server-invisible/{before,after}` and the reset listener evidence under
`out/server-invisible/{defaults-before,defaults-after}`. The single-player and listen-host checks are under
`out/server-invisible/{sp-final,listen-final-allowlua}`.

For ADR 0345, use the named-key server probe at least six seconds after join on `sv_allowcslua 0`: compare
`mmdhl_spawn_frozen`, `mmdhl_collide_with`, `mmdhl_secondary_backend`, `mmdhl_npc_health`, the three
`mmdhl_prop_*` choices, `advmat_backend` and `seamless_portals_drawdistance`. They are present in the published
package and absent in the branch candidate; `cl_playermodel` is a separate game setting. Check the client's
`ConVar:IsFlagSet(FCVAR_USERINFO)` for each, Nova verification/detections, 63 verified scripts and both remasters'
light counts. The branch GMA is built from `packages/` and validated by `nlctl`. For hosted games, a scratch
server add-on under the disposable PoC copy asks for the client-selected Hotloader collision, freeze, NPC health
and static-prop setting and reads the material editor's HELLO. The client sends that request only in the hosted
test. Evidence is under `out/server-invisible/{after,host-sp,host-listen}`; the latter listen test allows local Lua
solely to run its scratch client probe. The final Static Prop tool host fallback has a LuaJIT click test in
`test_hotloader_server.py`; the final GMA repeated the dedicated `sv_allowcslua 0` join and map sequence and a
listen-host settings probe under `out/server-invisible/host-listen-final`.
The final Release gate log is `out/server-invisible/release-gate-final2.log`: 61/63 CTests and 2,681/2,698 Python
tests passed (3 failed, 14 skipped). The two loader-update junction failures persisted on rerun in this worktree;
the three Python cases that hit scratch-folder rename access-denied errors passed in isolation. Keep those
failures distinct from the dedicated-game acceptance result; the full gate did not pass.

For patch 0117, repeat NIGHT2's fixed-exposure midnight shots at the editor defaults, then NIGHT1's
40° solar eclipse from first contact through totality and back. Use debug view 200 to compare the
sky away from the Sun, a cloud and a sunlit wall. Check both star sources and the exposed solar limb
in a mirror. [NR2 checks](handover/sky-enhanced-NR-report.md#nr2)

For the Enhanced night, use debug view **200, Final Output (Pre Tonemap)** at fixed exposure. Compare
a clear midnight sky between the image and Real stars, then check twilight, the Moon's limb, an eclipse,
shooting stars and water or a mirror under passing cloud. [Task NR checks](handover/sky-enhanced-NR-report.md)

For the Enhanced disc fix, repeat the MR2 4K, 10° field-of-view shots of the 60° Sun and midnight
full Moon with DLSS and at native resolution. Check the crescent at dusk, the same light in a mirror,
and clouds passing in front. The offline fixture checks the pre-upscaling HDR values.
[Task S handover](handover/sky-enhanced-S-report.md)

For the Alt+X Enhanced sky menu, the offline checks cover all 221 registered library settings, the
companion and menu edit order, catalog completeness, font coverage and printf formats. In the PoC, open a
menu from the start with `RTX_GUI_DISPLAY_UI=1` (or `2`), set its language with an extra rtx.conf layer
(`DXVK_RTX_CONFIG_FILE=<the game's rtx.conf>,<extra.conf>`) and log untranslated text with
`RTX_GUI_LOG_UNTRANSLATED_TEXT=1`; Lua may not set those options (ADR 0234). Tabs and scrolling need real mouse
input: posted window messages do not reach the fork's menu. [Task M checks](handover/sky-enhanced-M-report.md),
[the round's PoC pass](handover/sky-enhanced-round2-report.md)

The [Enhanced editor harness](../tools/tests/enhanced_editor_harness.lua.md) exercises the production page
offline. Reviewer QA at 3840×2160 covers native label wrapping, dragging and typing, saved and pasted looks,
both fog modes in a room with lamps, lunar brightness, and a rainbow after rain.

The [companion sky suite](../tools/tests/test_companion_sky.py.md) covers Standard option-call parity, the
Enhanced controls and transitions between desktop, VR and map-owned skies under LuaJIT. The four scenes and
GPU timing comparisons for the [Enhanced sky round](handover/sky-enhanced-plan.md) belong to reviewer QA.

The package tests cover NUMOS in the runtime and combined manifests. The workflow collector checks
the complete tagged file set against the package index, including the night-sky credits.
[Collector tests](../tools/tests/test_ci_tools.py.md), [local package verification](handover/sky-enhanced-P-report.md)

Current VR round5 uses rebuilt PoC261112 and installed field manifests: do not pass
old261104 --depot-manifest pins. The preceding round's frozen package/commands and
measurements below are historical261104 instructions, superseded by the current
[V4 report](handover/VR-V4-report.md). The33-case limited medium helper exercises
5degree ladder input and noclip idle/throttle on land/in water before full acceptance.
Only the driver may call the guarded field-quit helper; exit5 is fatal.

Q second-review limited medium proof uses permanent gm_construct ladder803/water330,
with both shared locks even in simulation. It creates/removes no world target, leaves
normal weapon/Exit cleanup intact, and observes unfrozen Source physics. Ordinary V2
physical crouch clears the short ladder's lip. Head pitch/yaw steers ladder and water;
the rendered gun's +/-45 pose is measured separately from converged eye-command pitch.
`out/vr/v4q/review2/medium-sim-16` passes all15 cases. Keep failed attempts01..15.

The limited check, written while the full sequence was blocked (choose a fresh
evidence directory; package is not rebuilt implicitly):

```powershell
python -B companion/tests/vr_medium_poc.py --package out/dist/gmod-rtx-remix-0.0.0-v4q.review4.gma --evidence out/vr/v4q/review2/medium-sim-FRESH --depot-manifest "C:/Program Files (x86)/Steam/depotcache/4001_8532700529041238050.manifest" --depot-manifest "C:/Program Files (x86)/Steam/depotcache/4002_4618021864461761722.manifest"
```

Explicit manifests must match the actual stock PoC revision. Snapshot records them and
rollback performs full depot hashing against them; this is not a verification bypass.
Do not overlap a pending transaction or foreign lock. The medium helper always passes
`--both-locks`; the full combined helper still refuses without reviewed-fix authorization.
The fixture generator's complete raw-export regeneration command is in
`../companion/tests/vr_mesh_fixture.py.md`; it reads no product grip/module data.
The final20-run matrix evidence is `out/vr/v4q/review2/repeats-accepted/summary.json`.

History: the fixes module was repaired ([ADR 0192](decisions/0192-the-fixes-never-read-a-queued-draws-renderable.md))
and V2-V4 were merged on 2026-11-12. The full sequence runs with `--fixes-reviewed`; what its last runs covered and what
stayed open is in the [V4 report](handover/VR-V4-report.md). "Blocked" and "pending" below are the state before that.

Q4 independent review supersedes the historical acceptance summaries below. Do not use
entity-removal or lighting/cvar avoidance in the full fixtures. The exact-PID WER source
is read/copy-only; retain every failed run and follow the one-known-crash retry rule in
[the crash review](handover/VR-V4-crash-review.md).

Permitted limited review commands (fresh evidence directories, frozen candidate GMA):

```powershell
python companion/tests/vr_review_safe.py --simulate --package <candidate.gma> --evidence out/vr/v4q/safe-sim-fresh
python companion/tests/vr_review_safe.py --package <candidate.gma> --evidence out/vr/v4q/safe-index-fresh
python tools/vr_measure.py --weapon weapon_pistol --package <candidate.gma> --evidence out/vr/v4q/armed-index-fresh
python tools/vr_flat_parity.py --package <candidate.gma> --evidence out/vr/v4q/flat-fresh
```

The limited check exercises real competing hooks, movement, both hand draws, a controller
menu action and 21 diagnostic overlay roles across two Starts/Exits, with no destructible
world targets. It is not the complete feature sequence. Index sessions hold both locks,
leave SteamVR settings unchanged, use scripted poses/recorded components with controllers
off and nobody wearing the headset. The measurement accepts pistol, SMG1 or physgun,
requires actual sampled weapon model/draw activity, and records the package SHA. Covered
GPU work, GPU elapsed span and CPU time are separate fields. Flat parity runs five plus
five alternating launches against the hash-verified published artifact; no VR is started.

The complete entry points are:

```powershell
python companion/tests/vr_combined_session.py --case full --fixes-reviewed --simulate --package <FIXED.gma> --evidence out/vr/v4q/full-sim-fresh
python companion/tests/vr_combined_session.py --case full --fixes-reviewed --package <FIXED.gma> --evidence out/vr/v4q/full-index-fresh
```

`vr_full_sequence.py` runs every semantic reducer, both handed settings, independent
geometry, W/K/T chapters and V2/V3 integration; generated-source compile tests are not
runtime acceptance. A full call without --fixes-reviewed fails before preparation. The
normal Release gate imports stock/ULib core, shared-dispatch module and mutation suites.

The full command also requires the read-only clock helper built by
`tools/vr_measure_build.ps1` (default out/vr/v2q/inspect/gmcl_nlvrqinspect_win64.dll,
overridable with --inspect-dll). Missing observer refuses before evidence/preparation;
the combined chapter always includes CPU/network acceptance. A retained bridge regression
requires the entire ULib core suite in tools discovery, including movement/settings and
two-cycle add-on callbacks, not just view-ownership cases.

The gated full plan also runs the separate allmotion, temporal wall-time movement and
armed +/-45-degree noclip chapters and requires their reducers. These additions have
offline coverage; no full sequence was executed during the current crash-related hold.

The current frozen payload's six static armed Index controls cover pistol/SMG/physgun
and both desktop sizes in construct/Modern House. House720 mean eye warp1.00924ms misses
the unchanged1.0ms reference budget; do not turn a measurement receipt into a performance
acceptance. Full near-depth/feature verification remains pending the repaired package.

Q4 flat review `out/vr/v4q/review/flat-01` passes ten alternating launches, unchanged numeric
and screenshot bounds, all client/server inventory controls and normal restoration.
Median frame intervals published/candidate7.8606/7.8469ms; launch-to-map24.2/24.3s.
Detailed current payload and benchmark identities are in [Q's report](handover/VR-V4-report.md).

Q3's resumed simulation passes are `out/vr/v2q-review/combined-sim-07` (16 aggregate, 21 review
checks), `temporal-sim-01` (5 checks), and `cachecpu-sim-02` (5 scoped control checks). All use
`v2q.review7`, with zero SDK submissions and clean restoration. The stationary control runs two
six-second blocks per mode in balanced order and excludes 250 ms edges; it requires >=200 whole
frame intervals per mode. The combined run, unlike stationary control, requires changed server
state traffic. Natural controller frames and Index acceptance remain pending C.

Q's independent V2/V3 review uses the retained `review_*` LuaJIT cases plus the production combined
session's 42-second appended review sequence (171 active seconds total). It requires
`review-acceptance.json`, including 21 overlays together, actual native mass/impulse responses,
world-velocity walking release, safe proxies and both held teleport modes, paused room recovery,
stale FOLLOW and wrist/menu teardown. A controlled 2,000-triangle input isolates the server Lua
mesh cost. Paired final quiet frames measure cached versus forced-uncached resolution with whole
game-thread CPU/cycles. C's natural controller frames and the Index remain a separate required gate.
See [ADR 0183](decisions/0183-vr-review-resource-and-physics-corrections.md).

## Tests on a hidden desktop

Test programs here open real windows (the loader's loading window, crash window and update consent window, the
proxy tests' stand-in game windows) and consoles. Run over and over by agents on 2026-12-02 they appeared on the
screen many times a second and kept taking the keyboard focus, so the person at the machine could not type. Every
test program therefore runs on a Windows desktop that is never shown, through
[`tools/lib/hidden_desktop.py`](../tools/lib/hidden_desktop.py.md):

- `tools\check.ps1` and `tools\test.ps1` run everything through it, and `tools\build.ps1` runs CTest through it.
- A build tree configured by `tools\build.ps1` puts it before every registered test's command, so `ctest
  --test-dir out\build\<preset> -R <name>` started by hand is hidden as well. `build.ps1` configures with
  `-DCMAKE_PROJECT_native_loader_INCLUDE=tools/lib/hidden_desktop_tests.cmake`, read at the end of the root
  `project()` call; the root `CMakeLists.txt` and `CMakePresets.json` stay as they are, because they are sources of
  the packaged modules' build records (`tools/ci/pins.json`, ADR 0126) and an edit would make all seven stale. A
  test whose command is a target gets the launcher from CMake's `TEST_LAUNCHER` (CMake 3.29 or newer; the Build
  Tools bring 3.31), set for every target through `CMAKE_TEST_LAUNCHER`; a test whose command is an absolute path or
  a generator expression (the Python, PowerShell and LuaJIT drivers) gets it from a wrapper of `add_test` in that
  file. Test names, properties, `WORKING_DIRECTORY` and `CONFIGURATIONS` are unchanged; `ctest -N` lists the same
  57 tests. Not covered: a tree configured by hand without the setting (the cache keeps it once `build.ps1` has
  configured the tree), one configured with `-DNL_TESTS_HIDDEN_DESKTOP=OFF`, and a test whose command is a bare
  program name that is not a target (none is registered so).
- A test program run completely by hand (the test executable or a Python driver itself) is not covered by
  anything the repository can force: put the launcher in front of it.

```powershell
python tools\lib\hidden_desktop.py -- out\build\win64-release\loader\proxy\tests\nl_proxy_tests.exe "loading window:"
python tools\lib\hidden_desktop.py -- python loader\proxy\tests\session_integration.py
cd tools; python lib\hidden_desktop.py -- python -m unittest discover -s tests -p test_package_fixes.py
```

To watch a window, opt out for the run: `tools\test.ps1 -VisibleDesktop`, `tools\build.ps1 -VisibleDesktop` or
`tools\workflow.ps1 -VisibleDesktop`, or `$env:NL_TESTS_VISIBLE_DESKTOP = '1'` before `ctest` or the launcher. Where
no hidden desktop can be made (no right, an odd session), each launcher prints one line,
`hidden_desktop: running on the visible desktop: <reason>`, and runs its command directly, as before.

What differs on the hidden desktop: `GetForegroundWindow` returns no window there, so `nl_proxy_tests`' check that
the loading window does not take the foreground (`test_loading.cpp`) passes without proving it; nothing in the
tests sends input or depends on focus. Every test passed hidden in the gate of 2026-12-02 (the next-loader round,
task H).

"It is only a console program" is not safe either. An agent's shell, a CI step and anything else started without
a console have no console of their own, so every console program a script or a Python driver starts from there the
ordinary way gets a new console window on the screen, one per process: a fault harness that starts `nl_tests.exe`
a few hundred times puts a few hundred console windows on the screen. The launcher is therefore needed for every
test command, not only for tests that open real windows. On the hidden desktop the command gets a console without a
window (`CREATE_NO_WINDOW`) that its console children share. On the direct paths (the opt-out and the fallback)
the launcher starts the command the ordinary way, so it inherits whatever console its caller has.

Do not change that to "a console of its own" (`CREATE_NEW_CONSOLE`). Measured on 2026-12-02 with Windows Terminal as
the default terminal application: a new console asked for by a process on the hidden desktop is handed to Windows
Terminal, whose window (`CASCADIA_HOSTING_WINDOW_CLASS`) opens on the screen's desktop, with a
`PseudoConsoleWindow` there too; the hidden desktop holds nothing. The stop-gap launcher used before this one did this, and
each call put a Terminal window on the screen while its command ran. The same happens to a test child further down that
asks for a new console and to a console program started by a GUI process, so test code starts children with
`CREATE_NO_WINDOW` (or from a console process). `test_hidden_desktop.py` checks that a console command and its
console child open no console window of any of those classes on the test's desktop.

Game sessions run there too. The session driver (`tools/poc_session.py`) is started through the launcher, and the game it
starts inherits the hidden desktop: in the next loader's round (2026-12-02) the PoC's first start with the final
package ran that way, path traced, and its screenshots hold a real picture, and so did every later session of that
round ([report](handover/loader-next-report.md#the-game-sessions)). What is not known: whether frame times and load
times on a hidden desktop match those of a game on the screen; nothing was measured to compare them, so a timing from a
session there is compared only with another from the same desktop. One limit was found the same evening: a game that
does not render through the Remix runtime (`remix.enabled` false) gives the session tool's `PrintWindow` no picture
there, and there is no screen to grab instead, so the run is counted as failed at its screenshot and ended. Run such a
session with `--screenshots 0`, or on the visible desktop when its picture matters; without the screenshot step the
same session loaded its map and quit normally.

## A crash counts only on a quiet machine

The user's rule of 2026-12-23 ([ADR 0465](decisions/0465-a-crash-counts-only-on-a-quiet-machine.md)): whoever logs a crash
confirms that the machine was not busy. A second game, a build or full
memory can bring a test game or the graphics card down as well, and a crash logged without that says nothing about our code.

- **[`poc_session.py`](../tools/poc_session.py.md) checks it in every run**: [`machine_load.py`](../tools/lib/machine_load.py.md)
  watches the other programs from before the start to the end. A run without a normal quit has `crash_evidence` in its record,
  either `the machine was quiet` or `inconclusive: ...` with the reason.
- **An inconclusive crash is no finding.** Write "inconclusive" and the reason wherever it is mentioned, name no cause and no
  culprit, and do not build a fix or a warning on it. Repeat the run on a quiet machine first.
- **Before a run meant to reproduce a crash**, wait for quiet: `python tools\lib\machine_load.py --wait 900`. The user's own
  game and our own other test games count as busy; never end the user's programs for it.
- A crash reported by a player, or found in a log without such a record, is inconclusive in the same sense until it is
  reproduced: ask what else was running.

## Tests on a busy computer and in a checkout with a long path

The gate runs beside other checkouts' builds and games, so nothing in a test may depend on how soon Windows gives it a
processor, on what other programs do meanwhile, or on how long the checkout's path is. On 2026-12-21 the tests that failed
at random for such a reason were changed so (their documents say what each one does instead), and these rules hold for new
ones:

- **A time limit ends a hang and measures nothing.** CTest's limits for the start-up tests are about ten usual runs, and
  their scripts share one, 120 s. What has a cost of its own is judged by that: processor time in the glass benchmark, a
  plain notification's latency for the worker pool. A call that must not wait is tested with the thing held until it has
  returned (`test_vr.cpp`), not with a stopwatch.
- **What must run promptly runs at normal priority.** Under load a startup once took 28 seconds and
  an observer needed 87 seconds ([measurements](RESEARCH.md#what-windows-does-to-tests-beside-other-builds-2026-12-21-claude)).
  The [test helper](../loader/proxy/tests/busy_computer.py.md) keeps the test processes at normal priority.
  The loader keeps its startup evidence work, exit observer, first memory sample and waits at normal priority.
  Later memory samples use background mode. The observer test checks the game and its observer after the first
  sample, allowing a later sample time to finish. A failed thread query cannot count as a pass.
- **A test compares only what is its own**: a repository made for it (`test_publish_workshop.py`), a drive size it gives
  (`test_poc_parity.py`), a process list it gives (`test_leftovers.cpp`).
- **A virus scanner or the search indexer opens any new file for some milliseconds** and shares everything. Delete scratch
  with `nl::test::remove_scratch` in C++ (it waits ten seconds, then fails the case) and in Python with a few tries; the
  kill test of the deployer starts such a trial again ([deploy_faults.py](../loader/tests/deploy_faults.py.md)).
- **Scratch stays under `out\tmp` whatever `TEMP` says**: `dir=` in every `tempfile` call, or `tempfile.tempdir` at the top
  of the file. [`tools/check_repo.py`](../tools/check_repo.py.md) refuses a test without it.
- **Keep the checkout's path short** under `out\worktrees\<short name>` in the main checkout.
  One `nl_tests` archive reaches the Windows path limit when the program folder exceeds 116 characters.
  The updater has a separate [long-path test](../loader/proxy/tests/loader_update.py.md) on both game layouts.
  It stages the DLLs and starts the saved helper at paths beyond 260 characters.

To see how a test behaves on a busy computer without loading all of it, pin the test and a few busy threads to the same few
logical processors (`SetProcessAffinityMask`; a child process inherits it).

## The loader update delivered with the RTX package ([ADR 0323](decisions/0323-the-loader-update-delivered-with-the-rtx-package.md))

`nl_loader_update_bin` and `nl_loader_update_main` (`loader/proxy/tests/loader_update.py`) build an RTX package with
`tools/package_runtime.py` and the fixture runtime, put a release's record, signature and DLLs under
`native/payload/loader/`, check it with `nlctl manifest` and `nlctl plan`, and deploy it from an allowlisted
development folder. Cases: `pkg` (the start reports the offer in `status.json`; Review update installs it through the
whole flow with nothing on "GitHub"; the journal says `package`), `pkg-both` (the explicit check finds the same
record in both sources: the package wins the tie), `pkg-tampered-record`, `pkg-untrusted` (signed by a key no build
enrolls), `pkg-older` (a newer record accepted before) and
`pkg-expired`: no offer and exactly one log line each; `pkg-current` (the steady state: no log line, no full check,
through the test build's trace seam) and `pkg-withheld`; `pkg-github-newer`, `-disabled`, `-revoked` (the governing
record decides, and the window says why); `pkg-withdrawn`, `-renewed`, `-rolled-back` (the package changes between
consent and swap; `hold-final` pauses the helper); `pkg-changed-file`; `pkg-tampered-file` (offered, then refused
by its SHA-256 before anything is staged). `tools/tests/test_loader_update_release.py` imports releases into a
temporary `packages/` and refuses tampered, extra, unsigned and prerelease folders; `test_package_fixes.py` checks
the payload in a schema-1 manifest; `menu_diagnostics_harness.js` the reminder with Review update from
`loader_update` and the panel's explicit check; `nl_release_policy_tests` (the release-tier key table with the fixture
key) that a release build refuses an update record signed only by a development key, with a one-line reason; the
`review-only` case that Review update does not ask GitHub.

## The forwarding wsock32.dll and the local antivirus check ([ADR 0324](decisions/0324-wsock32-forwards-and-winmm-starts-the-loader.md))

From loader 1.0.5 `wsock32.dll` holds none of the loader: it forwards Winsock and hands the launcher route to the
`winmm.dll` beside it. Every main-layout test therefore puts **both** files in `bin\win64` (the harnesses copy the
`winmm.dll` that sits beside the `--proxy` they are given; `TempGame(kMainLayout)` does the same), and the main layout's
`loader.log` says `proxy=wsock32.dll` with `system_winmm=` lines and the forwarder's own
`forwarder.exports.resolved=75`. `test_proxy.cpp` checks that the forwarder exports none of the loader's functions and
stays small, and that a `winmm.dll` without the route (another program's, a loader up to 1.0.4, none) starts nothing
on the main layout while Winsock still works. The fallback host checks that `winmm.dll`, not the forwarder, stays
pinned when the forwarder is freed.

Before a release is announced, Windows Defender on a test computer checks its files with
[`tools/av_check.py`](../tools/av_check.py.md): the candidate before the tag, the published files (marked as a browser
download, after a wait) before the release is marked latest and packaged ([docs/releases/README.md](releases/README.md)).
## Before an upload or a loader release: the dev branch and Windows Defender (2026-12-14)

The user, 2026-12-14: "In the future, we should also test our package in dev branch, and report if it breaks in the dev
branch. The virus scan should be done to the .gma, and the unpacked gma for a workshop release. If for loader update,
the .zip and unzipped zip should also be scanned." ([ADR 0399](decisions/0399-releases-checked-on-the-dev-branch-and-scanned-whole.md))

**A Workshop upload** (a merge into `main` that changes the RTX package's inputs, which the push publishes at once; a
content pack's upload too). Before the push, with the package built from the branch (`tools\build_package.py
--require-nlctl --out <folder>`, the same content the publisher builds):

1. The gate, and the package in the PoC as the [Release QA protocol](#release-qa-protocol-field-install-r4) says.
2. **The dev branch.** The same `.gma` in the dev branch's test copy (its place and depot manifests:
   [docs/ENVIRONMENT.md](ENVIRONMENT.md)), holding `out\r10\poc.lock`: `python tools\poc_session.py --root <dev copy>
   --evidence <folder> install --allow-local <the .gma> --remix on --replace-config`, a run to gm_construct with
   `--addons` and whatever the change needs, then `uninstall` with the copy's `--manifest` files. It passes when the map
   loads, the game quits normally, RTX is active, there is no Lua error and the engine guard's and the fixes' logs show
   nothing new. **A break on the dev branch is reported to the user** with its evidence before the push, and the
   default branch's copy is checked too: the dev branch shows what the default branch gets next. The copy is refreshed
   every day with steamcmd by a scheduled task (`tools\steam\update_branch_copy.py`, [ADR 0417](decisions/0417-the-dev-branchs-test-copy-refreshed-every-day.md)):
   its record, `<copy>\steamapps\branch-copy.json`, names the build, its date and the depot manifests kept in
   `<copy>\steamapps\manifests`, which `uninstall --manifest` takes. Name that build in the report, and say so when
   the record is more than a day old or `<copy>\steamapps\branch-copy.log` ends in a failed refresh (exit 4: steamcmd's
   login expired, and the user logs it in again).
3. **Windows Defender on the `.gma` and its unpacked files**: `python tools\av_check.py --copy --wait 300
   --remove-copies <the .gma>` scans the archive and, in one run of the scanner, every file unpacked from it the way
   the loader deploys and the game mounts it (the RTX package of 2026-12-14, 2,408 files: 5 min 42 s, 5 min of it the
   wait). A detection stops the upload: hold the item (`python tools\publish_workshop.py --hold "<reason>"`) and
   tell the user.

**A content pack** (an enhancement package: a map remaster, a character pack; the user, 2026-12-29, "for enhancement
packages you only test on the default gmod branch",
[ADR 0657](decisions/0657-content-packs-upload-through-the-reviewed-publisher-and-test-on-the-default-branch.md)): its
game run is on the default branch only (the PoC or a default-branch test copy) with the RTX package players get, and no
session on the dev branch's copy. Step 3, Windows Defender, stays. It uploads through the skill's `pack_publish.py`,
which needs no Steam registry value.

**A loader release**: [docs/releases/README.md](releases/README.md): the bundle `.zip` with its unzipped files before the
tag and after the release, and the published files started on the x86-64, default and dev branches' copies, a dev
break reported the same way.

## The loader on the main branches: both layouts, both files ([ADR 0308](decisions/0308-the-loader-on-the-main-branches.md))

What proves the two-file bootstrap, from the cheapest check to a game session.

- **Synthetic games (CTest, no game needed).** `nl_proxy_tests` builds a temporary game folder for each case: the
  x86-64 layout (`bin\win64\gmod.exe` with `winmm.dll` beside it) and the main layout (`gmod_win64.exe` in the root,
  a stand-in `bin\win64\launcher.dll` that imports `WSOCK32.dll` and exports `LauncherMain`, `wsock32.dll` beside
  it). The cases cover the two hooks, the off switches on both routes, a renamed and a moved executable, a
  launcher that loads after `wsock32.dll`, one start with both files in either layout, an older loader's
  `winmm.dll` beside the new `wsock32.dll`, a `LauncherMain` behind an `E9` or `FF 25` jump, and the refusals (no
  export, a function too short for the patch, a jump out of the launcher), each of which must leave the game
  vanilla with a `refusal=` line in the log. `nl_activation_integration_main`, `nl_session_integration_main` and
  `nl_exit_observer_integration_main` run the deployment, session and observer scenarios through the launcher
  route, beside their x86-64 twins. `nl_proxy_installer` installs, upgrades (from a one-file receipt) and removes
  both files in both layouts.
- **Without starting a game:** `python tools\qa\loader_route_audit.py --game <game root>` says whether an install
  still has what each route relies on ([what it checks](../tools/qa/loader_route_audit.py.md)). Run it on a
  branch's new build before anything else.
- **The smoke test on a main-branch copy:** `tools\smoke_test.ps1 -GameRoot <main copy> -Config Release` starts the
  game five times (baseline, enabled, the three off switches) and compares the console logs; the enabled start's
  log must say `phase=launcher_main` and `proxy=wsock32.dll`. Hold the shared game lock for it
  (`<main checkout>\out\r10\poc.lock`).
- **Sessions:** `python tools\poc_session.py --root <copy> --evidence <folder> install --allow-local <package.gma>
  --remix on`, then `run --name <step> --addons`. The tool takes the copy's 64-bit executable by its layout.
- **The x86-64 branch must not change.** Three sessions on the x86-64 branch's copy
  (`<overflow>\nl\gmod\GarrysMod_X64`) with the package under test: the new
  bundle (both files), the released loader alone (`winmm.dll` of the newest release, from its GitHub release
  bundle), and the released `winmm.dll` with the new `wsock32.dll` beside it. Each must start RTX, apply the seven
  render recipes and path-trace the map; the first one's log says `proxy=winmm.dll` and `phase=exe_entry_point`,
  and the module list shows `bin\win64\WSOCK32.dll` loaded as a plain proxy in the first and the third.
- **Steam's files stay Steam's:** `python tools\steam\verify_install.py --manifest <4001 manifest> --manifest <4002
  manifest> <copy>` after the sessions, with the manifests of the build the copy was made from (the copies are in
  [ENVIRONMENT.md](ENVIRONMENT.md); a main-branch copy checked against the x86-64 branch's cached manifests reports
  every changed file of the other build).

## The package's native modules on both engine lines ([ADR 0309](decisions/0309-the-packages-native-modules-on-both-engine-lines.md))

The default, prerelease and dev branches run another engine build than the x86-64 branch. What proves a module is
right on both, from the cheapest check to a game session.

- **The engine guard's render recipes (CTest).** `nl_engine_guard_tests`
  ([`test_render_recipes.cpp`](../engine_guard/tests/test_render_recipes.cpp),
  [`test_render_recipe_write.cpp`](../engine_guard/tests/test_render_recipe_write.cpp),
  [`test_game_root.cpp`](../engine_guard/tests/test_game_root.cpp)): each classic form on the instruction bytes of
  the public and dev builds, and on the x86-64 build's, which must not match; the exact bytes written; a second
  open; two matches; section boundaries; missing padding; the write while other threads run, one of them parked
  inside the bytes; the game's root from a module's path in both layouts. `nl_engine_guard_colour_tests` installs the
  recipes end to end in a stand-in `shaderapidx9.dll`: nothing without an engine to ask, nothing where a stand-in
  `vstdlib.dll` registers `VEngineCvar007`, the repair where it registers `VEngineCvar004`. With
  `NL_RENDER_RECIPE_X`, `NL_RENDER_RECIPE_P` and `NL_RENDER_RECIPE_D` naming game folders, the first suite also runs
  on private copies of those builds' DLLs.
- **The load accelerator (CTest):** `nl_fs_accel_tests` finds the file system through the factory where
  `lua_shared.dll` exports no `g_pFullFileSystem` ([`fake_filesystem.cpp`](../fs_accel/tests/fake_filesystem.cpp)).
- **The RTX fixes' two builds, without a game (Python):**
  [test_engine_lines.py](../tools/tests/test_engine_lines.py.md) (the twenty-first patch against its recorded trees,
  the SDK-free C++ regressions of the per-line tables and of the open check; with `NL_FIXES_BUILT` naming a build's
  output, each built DLL's own `gmod13_open` against stand-in providers: a table with an entry replaced by code in
  another image or in private memory is accepted, one replaced by data, a copied table, the other line's
  console-variable interface and a shorter or longer table are refused),
  [test_fixes_selection.py](../tools/tests/test_fixes_selection.py.md) (the shipped autorun in LuaJIT: the layout
  picks the first module whatever `BRANCH` says, a mismatch asks for the other, two mismatches name both, any other
  error is passed on; Water's and the debug module's natives are chosen the same way),
  [test_classic_exports.py](../tools/tests/test_classic_exports.py.md) (the export lists the classic import
  libraries are generated from), [test_package_fixes.py](../tools/tests/test_package_fixes.py.md) (the part carries
  both binaries) and [test_ci_tools.py](../tools/tests/test_ci_tools.py.md) (both sets of pins and their cache keys).
- **Against a game folder, without starting it:**
  `python tools\qa\hook_signature_audit.py --source <patched fixes source> --game <game root> --line X` (or
  `--line classic`): every signature of that line resolves once and every detour starts at a function's entry (23
  sites on the x86-64 build, 28 on the public and dev builds). Run it after a game update, on each line.
- **Sessions on a copy of each line** with the package under test (`tools\poc_session.py ... run --addons --lua
  <probe>`), holding the shared game lock. A copy needs `steam_appid.txt` (`4000`) in its root to start outside
  Steam: the game writes that file at every start, but reads it first, and a copy without it stops at a Steamworks
  error window on the screen. `poc_session.py` and `smoke_test.ps1` write the file before a launch when it is
  missing, and `make_vanilla_copy.py` writes it into every copy it makes. What the console and a probe must show:

  | | Classic line (public, dev) | x86-64 branch |
  |---|---|---|
  | The loader's log | `phase=launcher_main`, `proxy=wsock32.dll` | `phase=exe_entry_point` |
  | Render recipes | 7 of 7 by the loader (`source` `signed-file` in `session.json`); the guard's four `already` in `nlengineguard.Status().render_recipes`, and no line of the guard in the console | 7 of 7 by the loader; the guard's four `absent` |
  | The fixes | `[gmRTX - Binary Module] Module initialization completed successfully!`, `Remix API: ready`, `RTXFixesXNativeReady == false` | the same lines, `RTXFixesXNativeReady == true` |
  | The other line's module | `pcall(require, "RTXFixesBinary")` fails with "RTXFixesBinary: engine line mismatch" and changes nothing | the same for `"RTXFixesBinaryMain"` |
  | Folders | ToPBR's is `<root>\rtx-remix\mods\~gmod_topbr`; nothing is made above the root | as before |

  Then, on both: every `rtx_patch_*` variable flipped and put back, props and an NPC spawned, a change of map, a
  second start (RTX Water reads back what the first one saved), `disconnect` before `quit`, a normal exit and no
  Lua error.

## R22: the loading window and the hint's top-right notice

`nl_proxy_tests` covers the loading window's decisions and text (`test_loading.cpp`) and runs the real
window on its own thread: it opens without taking activation, uses little CPU while open, closes when a
window of the process appears or after its wait, and never opens for a quick start. A test that stands
in for the game's window must pump its own messages and show it with `SetWindowPos`: a runner that
starts the test hidden makes the first `ShowWindow` of an ordinary window hide it.

`NATIVE_LOADER_LOADING_WINDOW=always` opens it at once for screenshots; `0` turns it off. A first start
in the PoC needs nothing deployed: R22's QA ([report](handover/R22-report.md)) moved the PoC's
`native-loader`, `garrysmod/addons`, `garrysmod/data`, `garrysmod/lua/bin` and `rtx-remix` aside, started
from empty ones (the game's settings and the guide's marker copied), installed the branch's loader and
package with `poc_session.py`, watched the window from outside (class `NativeLoaderLoadingWindow`,
captured with `PrintWindow`) and the game's own window by its class, `Valve001`: `poc_session.game_window`
matches any title with "Garry's Mod", so the loading window is titled "RTX Remix". Afterwards it moved
the originals back and checked every file's size and time, and `field_snapshot.py rollback` the depot.

The hint's notice is covered by `test_companion_qol.py` (`notice` at 1080p, 4K and 720p, with sandbox
hints off and with the RTX checkbox off). In a live session the hint waits while any menu is open,
Remix's own included: a probe that wants it closes them (`gui.HideGameUI()`, `rtx.showUI False`) and sets
the case (`rtx.upscalerType`, `rtx.frameGenerationType`) before the decision, 12 s after the first frame.
`cl_showhints` is archived in `garrysmod/cfg/client.vdf`, which the PoC keeps (the user's game and the
PoC both had `0`): with it off only the notice shows.

## R20-T: the screen must be the first HUD draw too

[R20-T's report](handover/R20-T-report.md) records the nearly black toolgun's cause and fix.
The production-Lua harness now exercises both HUD orders; the old opaque material fails when
the screen draws first, although capture/draw counts and its projection pass. Live acceptance
also calls the production screen before the other HUD hooks, then after a known UI draw, at
3840x2160 with real ready DLSS/DLSS-G 1/1, at fixed noon/night. Both loaders 0.14.0 and 0.15.0 pass.
The white panel remains RGB 255 by day/night and RGB 128 with the add-on's half backlight.

Do not use a HUD corner mirror as the only way to inspect this failure: that preview can trigger
Remix's UI injection before the faulty draw and conceal it. Read the render target after the
frame instead. The task's `out/r20t/acceptance.json` indexes eight selected cases and 53 captures;
`final-restoration.json` and `depot-final.json` separately prove file/registry restoration and stock
depot bytes. The report explicitly excludes three defective diagnostic runs and distinguishes the
exact old runtime from two unavailable old CI module builds. Field acceptance remains a follow-up.
The final `tools/test.ps1 -Config Release` gate passes 27 CTests and 710 Python tests (two existing
environment skips), exit 0; `out/r20t/release-final.log` retains the complete output.

## R20-Q after the corrected readback

The full matrix and real English/zh-CN menu, restart, wall/screen and 4K checks are recorded in
[the follow-up report](handover/R20-Q-report.md#after-the-readiness-fix), with receipts under
`out/r20q/afterfix/`. Q found/refreshed a stale packaged client-bootstrap DLL: source tests alone
had not proved that the stored binary accepted the current config. Check its actual menu message
and lifecycle before importing the final build once. No native trust rule or runtime changed in Q.

Four old/current-runtime 3840x2160 loads pass, including a bordered menu-to-map repeat. The colour
comparison still has a darker ragdoll cloud and differing lighting; no pixel/intensity equivalence
or full field/model parity is claimed. The report distinguishes those limits from execution,
guard, readback, shutdown and restoration results. Large binary copies may be removed only after
the retained restoration receipt passes; keep the text, logs, JSON and native-size captures.

The final corrected-package gate passes **27 CTests and 710 Python tests** (two existing skips),
`out/r20q/afterfix/release-final.log`, exit 0. The independent audit checks 4,200 original files
and registry values with no differences/additions/missing files; current-build depot verification
passes 2,877 files. These are separate from the explicitly retained visual/field limits.

## R20-Q: merged round and the native stop boundary

The idle mandatory Release gate passes **27 CTests and 710 Python tests** (655 tools, 29 gmapack,
26 Steam, two existing optional-environment skips), ending `All checks passed.`

[R20-Q-report.md](handover/R20-Q-report.md) separates accepted 1600x900 PoC checks from open
menu/4K/screen/suppression checks. `out/r20q/acceptance.json` indexes owned session records,
measurements and screenshot hashes. The refreshed PoC must verify against the current field
manifests; Q's old-byte depot archive precedes its QA snapshots, whose rollback keeps the refresh.

Keep the sky/effect option writers active in live readback acceptance. Patch 0040's current
global dirty-option invalidation races Lua timer reads; a clean startup snapshot or a passing
publisher unit test does not cover it. Q's native getter was never stubbed: deferring unrelated
writes changed ready reads from 14/79 to 140/140, then resumption returned them to 10/120.
The brief requires stopping if a runtime change is needed; no runtime fix was attempted in Q.

Use the installed Python 3.12/Pillow for live captures and preflight it before taking the lock.
Do not accept `normal_quit` or `lua_shots_done` alone: the controlled toolgun probe quit cleanly
after printing `R20Q_TOOLGUN_FAIL`, without completing any intended screen capture. Consume
only the session owner's copied console logs, so a restoration cannot race a direct log poll.
The mandatory idle Release gate receipt is `out/r20q/release-final.log`; live sign-off remains
open regardless of its result until the runtime and remaining cases are verified.

## R20-A: loader release reminders and multiplayer entry

Local completion: **27 Release CTests and 682 Python tests pass** (two existing skips). Real menu
captures pass in English/Simplified Chinese at 1600x900 and 3840x2160; the client fallback and map
change pass in RTX at 900, with its 4K layout isolated under vanilla rendering. The 4K RTX map
device losses and depot-manifest verification differences are documented with restoration evidence
in [R20-A-report.md](handover/R20-A-report.md).

`test_presentation_ui.py` runs the actual menu JS and the Lua choice/companion reminder harnesses:
strict release URLs, release/prerelease ordering, equal/newer loaders, Later, per-version ignore,
once-per-start across map/page reloads, all seven menu languages, 900/2160 companion scaling,
server-route interception in main/pause menus, Continue/Back, saved dismissal and fail-open paths.
`loader/proxy/tests/test_loader_release.cpp` tests bounded strict JSON and journal/native-owner,
source-allowlist and unchanged-byte boundaries. Run `tools\test.ps1 -Config Release`.

Live acceptance uses the shared PoC lock and snapshots the bootstrap/config/package state first.
Use an allowlisted local runtime package with a synthetic 0.16.0 release record; the repository's
record stays at the actual published 0.14.0. Capture English/Simplified Chinese at 1600x900 and
3840x2160 windowed, the home update notice and both multiplayer choices, saved dismissal after a
restart, and the companion with simulated older-loader status. Restore the PoC and settings before
releasing the lock. Evidence belongs under the R20-A worktree's `out/r20a/`.

**Release step:** CMake's version is the build version, not the announcement. Only after GitHub's
`v<version>` release exists, edit `companion/nativeloader/resource/loader-release.json` to its version
and exact `https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/tag/v<version>` URL, run
the Release checks and open a pull request. The Workshop build after its merge carries the new reminder. Do not
derive the record from CMake or bump it before publication; do not raise `requires_loader` for it.
See [ADR 0115](decisions/0115-released-loader-record-and-reminders.md) and
[ADR 0116](decisions/0116-multiplayer-entry-warning.md).
R20-E after R20-Q: runtime `test_upscaling_options` adds 20,100 continuous unrelated writes through
the real option reader/resolver, selector/preset transitions and failed convergence. In the merged
advancing-sky PoC, all 3,512 steady reads are ready (100%); including genuine 0/0 and 1/1 changes,
3,514/3,515 reads are ready (99.97%). There are 3,517 sun writes and zero unrelated invalidations.
The refreshed stock build, 4,200 original files and registry are preserved. Receipts and limits are
in the [R20-E follow-up report](handover/R20-E-report.md), `out/r20e-followup`.

R20-E PoC acceptance passes on RTX 5090, all three capability flags true. The actual getter returns
unready then effective state across off, TAAU, DLSS, DLSS-G, FSR 3 FG and restoration; a second run
with the old runtime returns nil. Both normal exits are 0 with no Lua/device errors; `user.conf`
stays absent. Exact restoration checks 4,022 files and timestamps, plus 2,877 stock files against the
PoC's original depot manifests (the field has newer revisions). Evidence and limits:
[R20-E report](handover/R20-E-report.md), worktree `out/r20e/poc`.

R20-E: `tools/tests/test_upscaling_readback.py` compiles the production runtime game-value store
and its unit test from patch 0040, and the GPL bounded reader test, with optimized MSVC x64 and
warnings as errors. It covers startup/pending readiness, failed callback convergence, read-only
namespace, all enum/capability combinations, device lifetime, 100,000 concurrent publications and
malformed, missing, oversized, failed and unterminated reads. `test_pending_runtime_patches.py`
proves only declared hash-pinned new suffix patches may await import; shipped input checks remain.
Both run in `tools/test.ps1 -Config Release`. Build/PoC receipts live in this worktree's `out/r20e`
(ADR 0123); the runtime DLL is tested locally without a package import.
## R20-B: startup hints and the running sky defaults

`python -I -m unittest discover -s tools/tests -p test_companion_qol.py -v` runs the real hint and
defaults autoruns under LuaJIT: every upscaler/frame-generation combination, RTX 20/30/40/50 and
unsupported/mixed/unknown adapters, per-backend capability flags, unreadable/malformed state,
`cl_showhints 0`, the opt-out, bounded retries, delayed first drawing, two maps and another game
start, and waiting for the first-run guide, pause/spawn menus or Alt+X to close before a fresh
decision. It traps use of the file-only getter and settings writes. The migration checks old/fresh/
changed pairs, missing ConVars and marker persistence after a skipped or successful migration.
`test_companion_sky.py` exercises the actual defaults/sky startup together: 20 real minutes per
day, migration before startup and Modern House ownership preserved. Existing fixed-sky tests
explicitly stop time rather than depending on the old default.

PoC acceptance under the shared lock: capture fresh and migrated Sky and weather panels and the
hint checkbox. Verify native API absence gives no hint; injected off/on snapshots may exercise
notification layout and consumer lifetime but must be labeled as simulated. **Full live off/on
acceptance is open** until the runtime/native module supplies the effective post-preset snapshot
in [ADR 0117](decisions/0117-startup-upscaling-hint-and-sky-defaults.md). Never use the old file-only
getter as live evidence or save Remix settings. Evidence belongs in this worktree's `out/r20b`.

R20-B acceptance: four normal RTX processes, seven map loads, fifteen 1600x900 captures; fresh and
migrated profiles show `1`/`20`. Simulated off gives one hint after the guide closes and no repeat at
the next map; simulated on gives none on either map. `out/r20b/acceptance.json` labels the simulated
states explicitly. The final clean visibility run and SHA-256 restoration of 1,471 retained files are
in `out/r20b/poc`; the preceding profile/on cases are in `poc-before-ui-fix`. All 27 native and 688
Python tests pass (two optional-environment skips). Details: [R20-B report](handover/R20-B-report.md).
## R20-D: ordinary Source effects and camera aliases

`tools/tests/test_render_guard.py` includes the stock icon pattern (257 sequential camera pairs),
all ordinary camera closers, nesting, virtual scopes, composite mismatches and cleanup. It also
loads the production effect observer above the guard and verifies that an untrusted shader remains
blocked with its original caller location. `test_companion_effect_categories.py` discovers the ten
companion LuaJIT scenarios for metadata/API classification, native forwarding, no cold library
loads, hash changes/readiness, shared texture exclusion, bounded names/hashes, retry backoff and
inert RTX-off/server starts. Tests run from the normal tools/test.ps1 gate.

Runtime patch 0034 adds test_gmod_effects for NoSave/derived-layer lifetime, translation invalidation
and category snapshot add/remove behavior. The dedicated runtime suite passes 36/36; generated
RtxOptions.md includes all three new options. The two-pass Release wrapper verifies the exact
source/patch/dependency tree before the build. Game evidence is collected under the shared PoC lock
in this worktree's `out/r20d`, with settings/config/data/add-on/native-loader trees restored after
each session; the final handover records the accepted runs and their measured limitations.
## R20-C: screen, owned blood PBR and client impacts

Final evidence: `out/r20c/final-release.log` (27 CTests and 689 Python tests; two existing skips),
`final-checks.json` (all exit codes 0), `acceptance.json` (82 accepted combat screenshots and hard
budget/panel assertions), plus the [R20-C report](handover/R20-C-report.md). Corrected multiplayer
runs verify the PoC against its own October 26 depot manifests, rather than the newer field build.

`tools/tests/test_r20_blood.py` runs fourteen production-Lua scenarios through LuaJIT: rolling budgets,
screen startup idempotence, standalone/packaged precedence, server-preloaded legacy cleanup, absent
parts, moved panels, stock forwarding/colours/LOD, sustained particle/stain saturation and the blood
panel. It also checks the final owned-only VTF/DDS inventory/72 hashes, original procedural texture
coverage, isolated packager startup and source-filter refusals. New screen/blood callers deliberately
stay out of the legacy guard exemptions; `test_render_guard_addons.py` enforces that boundary.

`tools/tests/r20_blood_poc.lua` is a **test-only** local add-on for locked PoC sessions, never shipped.
It fires actual stock pistol, shotgun and AR2 shots at citizens, Combine, zombies, antlions and
ragdolls, plus a bot player in listen multiplayer. Frames compare stock and enhanced spray and
custom schemes, and show both RTX panels. A remote NPC's `FireBullets` verifies observer dispatch;
a dense synthetic-impact run reports median/p99 frame time and hard-budget counts. Cinematic shots
temporarily slow simulation to capture the short-lived spray, then resume normal time. Performance
measurement uses normal time. Run with `poc_session.py --addons --extra=-insecure --lua-shots 420`,
Workshop disabled, a local package only, and the fixture's documented cheat controls.

The worktree-local `out/r20c/poc_driver.py` waits on the shared lock, snapshots generated PoC roots,
settings/bootstrap and Source's video registry, moves the old console log unread, and restores and
hash-checks the snapshot after each session. It never writes the field or any `user.conf`. Test RTX
on/off, no Crunchy/standalone copies, Crunchy's base alone and both legacy copies; restore the PoC
and field/cloud settings before releasing each lock. Evidence belongs under `out/r20c/`; the final
R20-C handover records exact sessions, image paths, measurements and remaining integration limits.

R12-A: `tools/tests/test_mmd_reimport.py` executes production Lua for delete/reimport of a retained
mounted carrier whose metadata was removed, changed fits, NPC/ragdoll/player/arms readiness,
model-only NPC conversion, failed writes/mounts and live entities across cache withdrawal.
`tools/qa/mmd_reimport_session.py` runs the isolated PoC sequence under the shared lock, ending a
running field game first (the field game is a test session; R12-A itself ran under an activity gate
that R12's integration dropped); see [its usage and restoration contract](../tools/qa/mmd_reimport_session.py.md).
The [R12-A report](handover/R12-A-report.md) records the exact baseline error on Endministrator,
two successful corrected delete/reimport cycles, changed carriers, positive client instances and
stock-file verification; evidence is in the R12-A worktree's `out/r12-a/`.

## R19: the pre-release review's fixes

New tests, each failing against the code before its fix:
- **Loader (CTest):**
  - `test_discovery.cpp`: subscribed, unsubscribed, `"0"` and record-less content items;
  - `test_deploy.cpp`: the left-over original and NLCORE-01 to 05;
  - `test_status.cpp`: the RTX session marker;
  - `nl_guard_session_marker`: the guard's decision, run under LuaJIT, registered only with LuaJIT.
- **Runtime:** `test_dds_reader` in the fork's unit tests runs 34 crafted DDS files through both readers,
  with nothing written outside the reader.
- **Glass:** `glass/native/tests/test_r19.cpp`, six cases: budgets, `sprp`, the leaf walk and cancellation.
  The Lua harness cases `sync_pacing` and `bullets_visibility`, and the extended `initial_sync` and
  `cache_cap`.
- **Editors:**
  - [test_editors.py](../tools/tests/test_editors.py.md) runs the material editor, bodygroup tool and
    destruction Lua under LuaJIT;
  - the bridge's writer and Lua-binding tests (`build_modules.ps1 -Only advmat`) cover crafted DDS
    headers and network, device and drive-relative sources.
- **Hotloader and motion:** [test_motion_server.py](../tools/tests/test_motion_server.py.md),
  [test_hotloader_server.py](../tools/tests/test_hotloader_server.py.md) and
  [test_hotloader_bootstrap.py](../tools/tests/test_hotloader_bootstrap.py.md).
- **RTX fixes:**
  - [test_fixes_native_inputs.py](../tools/tests/test_fixes_native_inputs.py.md) (MSVC);
  - [test_flashlight.py](../tools/tests/test_flashlight.py.md) (LuaJIT);
  - `test_ci_tools.py`'s tree replay, which needs a local fixes clone and is skipped otherwise;
  - [test_fixes_optimised_build.py](../tools/tests/test_fixes_optimised_build.py.md): the client module's build
    recipe, and that the packaged module is an optimised build that names no build folder (ADR 0291);
  - [test_hook_entry.py](../tools/tests/test_hook_entry.py.md) (MSVC): the nineteenth patch, its entry check and
    its scan sites;
  - [test_hook_signature_audit.py](../tools/tests/test_hook_signature_audit.py.md): the signature audit tool, on a
    PE file it builds itself. Against a real game: `tools\qa\hook_signature_audit.py`, by hand after a game update.
  - Any of the fixes' native regressions can be compiled with the module's switches by setting
    `CL=/Ox /Ob2 /Oi /GL /Gy /GF` before the test run.
- **Tooling:** the release guard in both directions in
  [test_publish_workshop.py](../tools/tests/test_publish_workshop.py.md), the path aliases in
  `test_inputs.py`, the LZMA cap in `test_gmapack.py`, unhashed depot files in `test_install_tools.py`.

The in-game checks and their results are in [the R19 report](handover/R19-report.md).

## R13-F: material preloads at their first draw

- **Unit:** `test_texture_budget_pressure` (runtime, meson, `_CompRelease_x64`) checks
  `preloadWaitsForFirstDraw`: only a USD material's preload waits, and not with the option off, for a
  texture too large to stream or with `neverDowngradeTextures`. `test_documentation` holds
  RtxOptions.md to the new option.
- **PoC A/B:** R13-P's lab with the runtime as the variant (`out/r13-f/lab.py <hold> --runtime A|F` in
  the R13-F worktree, three sessions each, the same preloading character packs). A session passes when
  it quits normally without Lua errors and restores the PoC exactly. The A/B passes when F's frames of
  each first appearance, at full resolution and aligned on the hotloader's crossfade, show the whole
  maps as A's do (`zoom.py`, `detail_curve.py`; R13-P's streamed `b3` is the positive control), and the
  settled views differ across the runtimes no more than within one (`pairs_stats.py --align`).
  `hitch.py` reports the frame times at each first draw, the idle memory and the seconds to the map.
- Results and evidence paths are in the [R13-F report](handover/R13-F-report.md).

## R13-D: option locking

`test_rtx_option_threads` (runtime unit test, meson, `_CompRelease_x64`) runs the game's side against
a stand-in render thread that resolves options in a loop: the Remix API's writes (`readOption`, as
`remixapi_SetConfigVariable` makes them), an option layer acquired and released by the render thread
(a graph's layer action) while the game's thread writes and asks `getBlockingLayer`, and the menu's
actions (migrate, Discard Changes, Unblock) while the render thread edits options. After each round of
writes it waits for two whole resolves, and every write must have resolved. The runtime before patch
0029 crashes in it within two seconds (R13's crash: the same instruction and registers) or loses a
write.

In the game: `out/r13-d/lab.py` (the shared PoC lock, an exact snapshot and restore of the PoC's
mutable trees) runs a package with R13's crashed settings (memory profile recommended, tier medium),
optionally with `r13d_stress.lua`, which calls `RemixConfig.SetConfigVariable` 250 times a frame for
the sky's values and opens the user menu (which asks `user.conf`'s unsaved state every frame). With
`--render --fps-max 0` it also writes from two render hooks with the frame rate uncapped, and the
runtime before 0029 crashes within seconds with R13's signature. The
[R13-D report](handover/R13-D-report.md) has the results.

## R13-M: compact imported game maps and reuse across versions

`python -m unittest discover -s tools/tests -p "test_topbr*.py" -v` builds the packaged GPL
`tests/game_dds_test.cpp` twice (the second build with `/DTOPBR_GAME_GENERATOR_VERSION=999`) and runs
it on generated fixtures: the shipped uncompressed DDS bytes, DX10 BC4/BC5 layouts and refusals,
exact two-value blocks, the (max - min) / 14 per-block bound on gradients, edges, noise and real
quantized roughness blocks, atomic publication, the disk/bounds/budget refusal lines, compact
conversion without AO, the recipe marker, half-family completion, a refusal mid-family, v7/v6/v5
transcoding byte-identical to fresh conversion, resized v6 and v5-MRA and manual cases converting
again, source-less registry and manual-choice migration (including a failed save), role formats,
and a build with another generator number converting and writing nothing. The panel harness checks
that a refusal reason reaches the selected material's status.

In the fixes repository, the R13-M worktree's `out/r13-m/native.ps1 [-Bulk]` runs every SDK-free
native regression (`-Bulk` adds 49 game-map publications past 1 GiB), and `out/r13-m/probe.ps1
[-Earlier <textures folder>]` runs `tests/game_dds_probe.cpp` on copies of 洛茜, 阿芙2.0 and endminf
(error bounds and sizes on real maps; with a read-only earlier-outputs folder, the shipped keys
and byte-exact uncompressed writer). See the [R13-M report](handover/R13-M-report.md).

PoC (R13-M worktree `out/r13-m/poc`, scripts `take.py`, `phase.py A|B|C`, `restore.py`, `analyze.py`,
`interior.py`): under the shared lock, the library and ToPBR cache are moved aside whole (an empty
library, so only the test's characters load) and the loader state, deployed files, bootstrap and
`config.cfg` are copied file by file. Phase A deploys the committed package (shipped DLL), imports the
three copies, spawns them frozen and records Remix VRAM and seven screenshots (final image; roughness,
shading-normal and base-reflectivity debug views 25/16/94; close-ups). Phase B deploys the candidate
DLL with endminf's source hidden; phase C again with every source back. Restoration moves the
originals back, restores every copied file with its timestamp, archives new files, moves the old
console back unread, checks `user.conf` and verifies the depot before releasing the lock.

## R12-D manual eye-white assignment

`python -m unittest discover -s tools/tests -p test_eye_whites.py -v` runs 45 LuaJIT fixtures against
the shipped controller/matcher/VTF code. They cover live mark/unmark, explicit true and false over
automatic names/exclusions, shared-atlas isolation, resetting to automatic, full asset identity,
same-session removal/re-import, a fresh controller's persisted choices, invalid/external/oversized
choice sets, and actual chooser callbacks/thumbnails/24-row pages. Unspawned library metadata,
editor previews and another asset's public path must cause no texture loading or proxy writes.
The existing option retry, brightness, byte/alpha/mip identity, cache cap, soft-copy lifecycle and
work-budget regressions remain included. Fixture JSON round-trips deep copies; actual GMod DATA
and JSON operations are checked on the PoC.

`tools/test.ps1 -Config Release` remains the delivery gate; `python tools/companion_i18n.py check`
validates the template and all six catalogs. The [R12-D report](handover/R12-D-report.md) records
the copied Baizhi fixture, its missed `bai3` surface, the activity gate/shared lock, before/after
screenshots and PoC restoration. No field session or package input is changed by this task.

## R12-B2: straight-alpha images and name-confirmed masks

The [follow-up brief](handover/R12-B2-decode-and-masks.md) and
[report](handover/R12-B-report.md#follow-up-r12-b2) record the complete rerun. The packaged GPL
SDK-free regression generates a PNG with coloured alpha-zero pixels and checks 7x7→3x3 exact
fractional straight-RGBA averaging; the previous decode fails that regression. It also exercises
ambiguous/unreadable family isolation, auxiliary name gating, broken optional images, self-vote and
explicit-family rejection, and base-before-mask decode priority. The full native game test checks
16x16 transparent packed data converted to an 8x8 normal, alongside existing channels/protection.

Run `tests/game_match_probe.cpp` on the retained 1,133-pair descriptor, comparing with the original
259 canonical references; optional `--blur` measures a single 3x3 edge pass. Final unblurred
results are 146/0/113; all 14 new names-visible acceptances have inspected contact sheets. The
report lists all 16 Alf2 bases. The real Body01_B 128x128 conversion verifies all eligible channels.

PoC evidence `out/r12-b2/poc/01-alf2`: the exact final DLL, copied Alf2, 1280x720 low profile,
`-multirun`, no Workshop, hair and two accessory materials `automatic`, screenshot, normal exit 0,
zero Lua errors/device loss. The user's standing R12-B2 instruction permitted normally ending
field validation PID 52192 (gm_flatgrass). All 3,284 snapshot files (18,895,376,101 bytes), their
timestamps and the exact journal restore; the prior console is moved back unread. User.conf is
unchanged, 2,877 depot files validate, no PoC process remains and the owned lock is released.


R12-B2 final gate: **26 CTests + 555 Python tests**, two existing skips, `All checks passed.`
Deep input verification: 11 parts, zero problems; the indexed 1,097-file package validates with
Release `nlctl`. The brief is retained unchanged and both branches are committed locally.

## R12-B: game features and texture overrides

The [report](handover/R12-B-report.md) records production corpus matching, native/Lua checks and PoC
acceptance/restoration. `test_topbr_registry.py` now also compiles the GPL production feature/override
regression with assertions and `/W4 /WX`: conservative spatial selection, ambiguity/aspect/flat/path
abstention, drawn-before-load ordering, map/none/automatic precedence and persistence, missing-source
restore with current hashes, changed DDS rejection and failed atomic-save preservation. The
[panel harness](../tools/tests/game_pbr_panel_harness.lua.md) checks the actual packaged Lua actions,
shared identities, source-less choices, menu registration and drawn-only thumbnails.


R12-B final acceptance: **26 CTests + 555 Python tests**, two existing skips, `All checks passed.`
The two distinct characters share `mmd/t/4550924997c00f56`; on/off is 3/0, none removes only their
shared clothing entry, and override/cached automatic data restore without source. The accepted
indexed editor shows its 35 material records at 720p and exits normally with zero Lua/device errors.
All snapshots, prior payload/library files, user.conf and depot checks validate after restoration.

## R13-B: one copy, idle release and the host memory account

Runtime unit tests (meson, `_CompRelease_x64`): `test_managed_texture_memory` (option parsing, the
automatic budget and host-copy rule per computer, least-recently-used selection with idle times and
per-pass caps) and `test_texture_budget_pressure` (the replacement budget limit: free, within the margin,
over the budget, small cards, the minimum; and when a material's preload is released or restored:
never with free memory, only after 10 s undrawn under pressure, restored once drawn; the limit for
streamed textures less what pinned ones hold), with the existing memory diagnostics, texture
upload/hash, MMD alpha, fallback mods, eye whites, model layers, option and documentation tests.

The [GPU probe](../tools/qa/build_managed_texture_probe.ps1.md)'s `r13` sequence runs against the
original runtime (patches 0001-0022) and the new one with the options off, CPU copies released, a 1 MiB
budget, both, and both with the host memory census. Hashes, pixels and the sampled texel must be
identical in every run, through upload, released copies, read-back locks, a rewrite, image release,
re-upload and a device reset; the memory deltas show what each option released. The R12 sequence (`game`)
must stay identical too. Since patch 0028 it also runs a second thread that reads every texture's hash
through the API from the idle passes through the re-use (no read may be wrong or empty), and writes into a
texture with `D3DLOCK_NO_DIRTY_UPDATE`: the write must survive idle passes that release CPU copies and
draw after a late `AddDirtyRect`. The runtime before 0028 fails both checks.

PoC sessions (`out/r13-b/lab.py`, the shared PoC lock, the copied field library swapped in through
hard links for its large files): gm_construct at 1920x1080 and 3840x2160, idle, two library characters
spawned and removed, the lag report's trigger (R13-A: a plain Combine soldier, whose
`item_ammo_ar2_altfire` precache makes every loaded game texture GPU-resident; AI off, removed 15 s
later), a 180 s wait for idle release, and the same characters spawned again. Each phase prints the
Remix VRAM categories and requests the census; a sampler records the game's private bytes, working set
and the system commit every five seconds. After the wait, game textures must be back at the managed
budget (the original runtime keeps the whole burst); character texture hashes from the fixes' draw
tracker must be equal before release and after re-upload, and between the original and the new
runtime. The hold restores every snapshot file, the PoC's own hotloader cache, `user.conf` and GMod's
shared video settings, and ends a running field game first.

Replacement textures under pressure: a VRAM hog in another process
([vram_pressure.exe](../tools/qa/build_vram_pressure.ps1.md)) does not lower a foreground game's
driver budget below its usage on this computer (WDDM pages the hog), so the session sets
`DXVK_TEXTURE_PRESSURE_TEST_BUDGET_MIB=22000` (patch 0026's test budget) at 3840x2160 with three
characters with preloading PBR mods in view, triggers the burst, and later spawns a fourth character
whose preloads nobody drew. The `[RTX Texture Budget]` lines must show the `over` regime, the undrawn
preloads released (and the process back under the test budget), and the fourth character's restored.
Results and evidence paths are in the [R13-B report](handover/R13-B-report.md).

## R12-C: memory attribution and managed texture backing

`tools/test.ps1 -Config Release` passes **26 CTests + 562 Python tests** (509/28/25, two
existing skips), with the imported final runtime. The separate companion MMD alpha suite passes
**21/21**. Deep input verification reports **11 parts / 0 problems** and `nlctl` accepts the final
combined package (**1,091 files**, digest `1752e36d84749042...`). Receipts:
`out/r12-vram/release-tests-final.log`, `inputs-final-verify.log`, `final-package.log`.

The [R12-C report](handover/R12-C-report.md) records current-session evidence and exact restoration
receipts. The local [Source texture probe](../tools/qa/build_vram_probe.ps1.md) is SHA/vtable-pinned;
[the parser](../tools/vram_census.py.md) rejects partial/unstable rows and whole-frame samples.
[The header-only inventory](../tools/vtf_census.py.md) keeps logical bytes separate from VRAM.
The real MMD alpha script's 4,096-material cold-library test loads nothing until a draw hash exists.

[The standalone GPU host](../tools/qa/build_managed_texture_probe.ps1.md) creates four 1024-square
managed textures: the original/new eager controls allocate **22,376,448 bytes**, deferred mode
allocates **0** across creation, metadata, CPU writes/readback and LOD changes; one explicit
`PreLoad` allocates **5,594,112**. Original, new eager and deferred produce the same first-draw,
preload and partial-write hashes (`93e625c1683421dc` / `655231f5133bd2cc`) and exact mip-1 RGB
`0x112233`. Unwritten image initialization, first draw without preload, default/system pools,
managed cubes and invalid managed/dynamic combinations also pass. The existing API-host
common-device-object teardown warning occurs in the original binary too. The host is never
installed into a game; all builds, dependencies, configs and output stay below this worktree's `out/`.

## R10-E: imported eye whites

The [R10-E report](handover/R10-E-report.md) records six-condition PoC measurements, material binding
scope, 0/100/200% controls, Robin pack preservation and a three-character workload. Runtime unit suite:
30/30. Repository Release: 26/26 CTests, 545 Python tests (two existing skips); separate companion
suite 20/20. The full `tools/test.ps1 -Config Release` exits 1 **only** for the deliberately unimported
runtime's provenance mismatch. The brief forbids changing `packages/runtime`/`runtime/base.json`;
Claude's reviewed import is required for that convention to pass. It was not bypassed.

The [Lua harness](../tools/tests/eye_whites_harness.lua.md) executes the real matcher, VTF encoder,
bounded discovery, API retries, live settings, ownership/restoration and generated soft-copy lifecycle.
The [catalogue audit](../tools/qa/eye_white_catalogue.py.md) runs that matcher on the corpus/read-only
libraries. The [probe](../tools/qa/eye_white_probe.lua.md) retains one actor/pose across settings and
logs public/soft bindings; [patch comparisons](../tools/qa/eye_white_patches.py.md) include off repeats
and an outside-eye face control. Renderer tests exercise strict aliases, NoSave options, original
category snapshots and C-16 normalization. Exact Robin/cheek brightness parity is **not accepted**:
Linlong is 0.738–1.017 at 100% across the tested conditions, with no whole-face material rebinding.

## R8-C material review corrections (offline, 2026-11-01)

`tools/test.ps1 -Config Release` passes 26 CTests and 495 Python tests (two existing skips);
receipt: `out/r8-compat/review-release.log`.

The reviewed guard suite passes 47 unittest methods: 49 LuaJIT invocations plus the exact bundled
path/index/SHA-256 check. This supersedes the earlier no-load-before-preflight assertion below.
Material/CreateMaterial must return real objects to all readers, including both fixes PBR-reader
paths and hotloader custom shaders. All 344 bundled paths keep native material bindings/mutations;
untrusted draws and reuse remain filtered. Lookalike paths fail the exemption; identical virtual
path collisions are explicitly demonstrated as a compatibility-policy limit.

The cost regression asserts no file.Read for 1,200 mixed paths, 1,200 PNG/JPG icons, trusted calls,
repeated misses or bindings. Repeated entity paths add no native Material lookup or shader/string
queries while objects remain live. Trusted entity callers add no resolution. Weak per-material
decisions are invalidated by mutations. A separate [benchmark](../tools/tests/bench_render_guard.py.md)
compares this guard with 60c2be5, three fresh-process runs per version, a native material-cache
double and a 761-mount/1 ms failed-lookup double. It records medians and exact counters, with no
flaky timing assertions. The receipt is `out/r8-compat/material-cost.json`; detailed results and
required PBR/hotloader/browser game controls are in [the report](handover/R8-C-report.md). With `--workload drawing` the
same tool compares two guards over a frame of a thousand 2D drawing calls (ADR 0511); `hot_paths` counts what the guard
asks about its callers and has no time limit.

## R8-C: non-throwing graphics compatibility (offline, 2026-11-01)

`tools/test.ps1 -Config Release` passes 26 CTests and 488 Python tests (two existing symlink-related
skips). The combined `test_render_guard*.py` suites have 40 methods/43 LuaJIT invocations, including
18 new authored API replays for the eight exact Workshop sources. They execute the real guard,
never third-party add-on Lua or the game. Native-call counters check safe fallbacks, no shader
load before preflight, no incompatible MRT/depth copies/draws, continued setup, preserved world/
caller state, private light-metatable readback and repeated projector-cache retirement, normal
NikNaks/R32F controls, memory quotas,
GLua ITexture labels, cached remote dispatch, unrelated server errors and guard-off delegation.
The existing proof, return/identity, cleanup, actual-error quarantine and off tests remain.

Local receipts are `out/r8-compat/release-test.log` and `out/r8-compat/release-final.log`. These are
CPU contracts, not GPU or native-crash reproduction. Claude's required six-map-load SP add-on
matrix, two-map listen-server/second-client matrix, transitions, early/late/vanilla-client route
checks and RTX-off controls are specified with expected outcomes in
[the report](handover/R8-C-report.md#qa-for-claude-what-each-check-must-show).

## R8-B: Backrooms native port

The candidate fixes commit `7094baf6edf6797fd5c3f0b58ca668f9307b4906` passed three
offline production-code harnesses with MSVC C++17 `/W4 /WX /UNDEBUG`: model-miss cache and
malformed-file fallback (8,000 concurrent hits), lazy transforms (nested draws, nine arguments,
failed reads and SEH restoration), and PAS bounds/ownership/lifecycle (1,000 reversible toggles,
maximum clusters, protected/freed memory and module unload). The unchanged oversized-skinning
and memory-limit tests passed too; normal/delay imports and exports match the packaged DLL.
`tools/test.ps1 -Config Release` passed: 26 CTests, 470 Python tests (two expected skips),
and repo conventions. No provenance exemption was needed; Claude's DLL import is still pending.

Run [the new harness](../packages/fixes/licenses/oversized-skinning/backrooms/tests/test_backrooms_native.py.md)
in an x64 developer shell, with outputs and TEMP/TMP below `out/`. Its packaged source copy is
sufficient for that harness. The fake engine/filesystem tests do not establish an installed
CM_Vis signature match or rendered acceptance. Claude's integration checks must cover both
Backrooms maps, PAS/PVS/all transitions across cluster boundaries, light creation and cleanup,
ordinary-map return, oversized and small model/arms draws with force-hardware off/on, and RTX off.
Exact QA steps and the aggregate Release result: [R8-B report](handover/R8-B-report.md).

## R7-B: exit observer and read-only previews

Offline acceptance passed: 26 CTests and 455 Python tests (two expected skips), recorded in
`out/r7-b/release-verified.log`. A separate Win32 window probe in `out/r7-b/dialog-probe.json`
verified one visible French message after a synthetic exit, its exception/evidence text, and
observer termination after OK. It did not launch GMod or interact with a Remix consent prompt.

`nl_exit_observer_integration` runs the real DLL export in System32 `rundll32.exe`, with a
copied synthetic host as its parent, under this worktree's `out/tmp/observer-Release`.
It waits on the actual observer handle, verifies no report before host exit, checks the JSON
after exit and checks that the quiet observer terminates. The 23 cases cover clean/zero-noise
exits, no-memory/commit-limit statuses, access violation, fail-fast, stack overflow, C++ exception,
Remix device loss (including exit 0), allocation failure, CS exception, GPU JSON, fresh dumps,
OOM dump text, recent commit inference and seven disabled/non-game cases. No game or runtime
is run; statuses are simulated with `TerminateProcess`, not actual resource exhaustion.

The formatting unit cases cover all seven catalogs and language precedence. The core evidence
cases check next-start agreement, original files unchanged, no duplicate archives, changed
markers rejected, freshness, CSV fallback, exact near-limit boundaries and edited reports kept.
The existing import test still requires **KERNEL32 only**, including delay imports.

Claude's visual PoC check, after installing this branch's built DLL by the normal reviewed
workflow (this task never changes an install):

```powershell
$dll = 'H:\SteamLibrary\steamapps\common\GarrysMod_PoC\bin\win64\winmm.dll'
# Each invocation shows one OK dialog, reads config.cfg for the game language, and writes nothing.
& "$env:SystemRoot\System32\rundll32.exe" "${dll},NativeLoaderExitPreview" out_of_memory
& "$env:SystemRoot\System32\rundll32.exe" "${dll},NativeLoaderExitPreview" likely_out_of_memory
& "$env:SystemRoot\System32\rundll32.exe" "${dll},NativeLoaderExitPreview" device_lost
& "$env:SystemRoot\System32\rundll32.exe" "${dll},NativeLoaderExitPreview" allocation_failed
& "$env:SystemRoot\System32\rundll32.exe" "${dll},NativeLoaderExitPreview" cs_exception
& "$env:SystemRoot\System32\rundll32.exe" "${dll},NativeLoaderExitPreview" crash
# Optional second argument selects any catalog: en, zh-CN, zh-TW, ja, ko, fr, ru.
& "$env:SystemRoot\System32\rundll32.exe" "${dll},NativeLoaderExitPreview" device_lost zh-CN
```

The preview uses a representative code (`0xC0000017` for OOM, `0xC0000005` for unknown
crash, `1` otherwise) and the sessions parent folder. It creates no fake report/end marker.
It is silent if `NATIVE_LOADER_EXIT_REPORT=quiet` is inherited; use a normal shell for visual QA.
For the real exit path, `loader.log` must say `exit observer ready: pid=...` before the game
entry point. A chosen OOM status `0xC0000017`, commit-limit status `0xC000012D`, or exception
status can simulate failure without exhausting memory. A device-loss fixture needs the fresh
fatal log line or GPU marker. Leave actual forced-game exits to Claude's PoC QA session.

After an abnormal exit, read `native-loader/logs/sessions/<UTC>-<pid>-<reason>/exit-report.json`.
It contains the exit code, process identity/token, start/end times, suppression flag and
`previous_session` reason/folder. `session-start.json` has matching `end` metadata; clean exits
have only that marker, no report or window. The next start's status points to the same folder.
Archives retain R6's five intact folders / 200 MiB limits, including the report receipt.
`NATIVE_LOADER_EXIT_REPORT=quiet` suppresses only our window and is forced by `poc_session.py`.
`off` skips observation for unrelated synthetic tests. Neither changes Remix consent.
Do not use Remix's consent-granting automation variable.

## R7-B: diagnostics boundaries and content count

`loader/tests/test_memory.cpp` checks exact 18 GiB free / 24 GiB total boundaries,
64.0 / 90.6 GiB, high usage with sufficient free commit, over-limit counters, zero limits
and unsigned overflow. `tools/tests/menu_diagnostics_harness.js` checks that only
`gmod-rtx-remix` retains its version/hash and other deployed packages form one localized count
in the panel and clipboard, including zero content packages and all seven languages.

## R7-A: scoped MMD alpha (2026-11-01)

Runtime patch 0017 passes all 29 fork Release unit tests, including alpha promotion at equality,
cutoff clamping/packing, unchanged untagged/replacement/forced-cutout behavior, category snapshot
lifetimes and OMM cache identity. Generated options and USD category schema checks pass. The
NoImport build and exact source verification succeed; eight representative compiled SPIR-V
binaries are verified embedded in `d3d9.dll`.

`python -m unittest discover -s companion/tests -v` passes 16 LuaJIT scenarios for real companion
registration, late resources/APIs, tracking and write retries, revisions/fallback refresh, hash
validation/deduplication, removal and a 4,096-part lookup-budget fixture. The optional category
mode in `tools/qa/alpha_probe.lua` passes LuaJIT syntax compilation.

`tools/test.ps1 -Config Release` passes all 25 CTests and 455 Python tests (two skips), but exits 1
only because `check_repo.py` requires the newly patched runtime to be imported. R7-A forbids that
import and changes outside its assigned checker scope; no packaged provenance was falsified.
The PM must resolve that gate during integration. Existing game evidence was read, and no game
session or installation change was performed. Artifacts, receipts, limits and the PM's mask/ramp,
OMM/ray-mode and unaffected-map-glass acceptance cases are in the [R7-A report](handover/R7-A-report.md).

## G1 integration: game QA on the PoC (Claude, 2026-11-01)

The QA add-on [`tools/qa/nlglass_qa`](../tools/qa/nlglass_qa/lua/autorun/nlglass_qa.lua.md) is copied
into the PoC's `garrysmod/addons` for the session and removed afterwards; the PoC's
`native-loader/config.json` allows the package under test as a local `.gma`. From the main checkout:

```powershell
python tools\poc_session.py --evidence out\qa-poc\g1 run --name 10-field --addons --map gm_construct --width 1920 --height 1080 --lua out\worktrees\g1-int\tools\qa\nlglass_qa_start.lua --lua-shots 900 --extra=-insecure
python tools\poc_session.py --evidence out\qa-poc\g1 run --name 11-map --addons --map gm_construct --mount-workshop 3495468649 --change-map modern_house --width 1920 --height 1080 --lua out\worktrees\g1-int\tools\qa\nlglass_qa_start.lua --lua-shots 600 --extra=-insecure
```

`nlglass_qa contact` runs only the walk and run steps; `nlglass_qa old` runs the 50-pane scene with
Glass-Rewrite-Remix (the package before G1, `local: []`), for the before/after frame times. Each step
prints `NL_QA` lines (server verdicts; client frame times, the manager's per-frame costs and Jolt's
counters) and one screenshot. Read the verdicts, not only the entity: the walk/run verdict counts the
impacts the glass server accepted and the share of glass left, because annealed glass keeps its frame
after a breakout. Results and the history of runs 01-12: [G1 report](handover/G1-report.md).

Check an install's `garrysmod/cfg/server.vdf` before reading contact results: values archived by
an earlier add-on under the same convar name override new defaults (the PoC had
`rtx_glass_player_break_speed` 80 from Glass-Rewrite-Remix); the glass system now resets its two
affected settings once.

## G1-A second fix pass: density, lit cracks, walking and client cost

`tools\test.ps1 -Config Release` exits 0: conventions pass, **25/25 CTests** pass (48.67 s),
and **453 Python tests** run (28 gmapack, 25 steam, 400 tools; two existing skips). All 50 glass
cases execute. The tools group takes 79.927 s. The full output is `out/g1-lua-fix2/release.log`.

All **50 glass tests** pass under the existing LuaJIT installation. New density, shader, speed
and deferred-build regressions fail against ad3ed46. The original `03-qa`/`04-map` console and
screenshots were inspected read only; no game was launched and no install/package was changed.

`nlglass_fracture_harness.lua density` checks 200 annealed / 300 tempered active-cell limits,
full-break counts and conserved area for 96x64, 256x128, 128x256, 8192x1, 1x8192 and 8192x8192,
both hit locations and piece sizes 4/8/64, including 24 prior spatial hits. The requested count
table is in [glass](../glass/README.md). The 100-hit coarsening probe peaks at 199 cells with
0.048986 units² area error on 32,768 units². The edge probe checks 36,015 edges over 180 seeds.
The typed topology snapshot probe uses 176 cells/7 groups in 5,723 bytes and matches the next break.

The same 100-hit preparation and 40 fresh-state samples measured before/after CPU times below.
Before is ad3ed46 (502 prepared cells); after includes the lower density cap (164 cells), shared
extrusion/vertices and the queue. Initial snapshot/attachment is outside timing. The updated
harness reports queued work separately and sums handler plus deferred cost for each sample.

| Mocked client work | Before mean / p99 ms | After mean / p99 ms |
|---|---:|---:|
| Hit handler | 13.3155 / 21.9141 | 1.1774 / 3.4443 |
| Hit deferred build | 0.0013 / 0.0022 | 2.0893 / 4.2278 |
| Hit combined | 13.3168 / 21.9155 | 3.2667 / 5.6801 |
| Break handler | 13.5920 / 20.7774 | 1.8676 / 2.6174 |
| Break deferred build | 0.0011 / 0.0014 | 1.0124 / 2.1511 |
| Break combined | 13.5931 / 20.7784 | 2.8800 / 4.5732 |

Server hit mean/p99 changes from 3.1823/8.9127 to 1.0998/2.8644 ms; server break from
4.9517/11.5744 to 2.8235/7.0681 ms. These use real Lua fracture/geometry but mocked engine,
transport, physics and debris; they do not establish GMod/Remix frame-time acceptance. The
earlier handover's 23.74 ms mean and this run's 13.59 ms baseline reflect different load/samples.
Evidence is under this worktree's ignored `out/g1-lua-fix2/`.

Queue tests assert no receiving-frame build, one coalesced latest revision, at most two panes
per frame, a soft elapsed-time stop, cancellation and late collision attachment. Shared geometry
tests check complete faces, winding and shared collision/render positions. Crack tests check the
lit non-emissive material, both outward faces, z=±0.515 and width ≤0.20. Body tests cover 200/249
(no contact damage), 250/400 (contact damage), movement sweeps and menu/admin reset to 250.

Claude's game checks: lit crack brightness in a dark room/night and on both faces; ordinary
walking/running plus the scripted upright contact; requested map-window piece density/appearance;
late join/two clients and partial-hole prediction while a build waits; the 50-pane falling and
settled frame times with G1-B. The 1 ms queue budget is soft because a mesh/physics API call
cannot be preempted, and a burst may delay remaining-pane collision beyond one frame. Existing
archived contact-speed choices remain; Reset to Defaults supplies 250 for the default QA case.

## G1-B second pass: rendering and manager instrumentation

`python -m unittest discover -s tools/tests -p test_glass_debris.py -q` executes the actual owned
manager/helpers under LuaJIT. Second-pass regressions cover 2,000 tinted pieces in four settled
draws, shared scratch and allocation-free warmed vertex reuse, Source rotation/normal correctness,
retained replacements/deferred retirement, material grouping and cached transforms, current-camera
frustum/distance/subpixel rejection, visibility restoration without rebuilding, shrink after a new
rotation, repeated render passes, exact injected frame costs/calls, 120-frame means and Clear reset.

`luajit tools/tests/glass_debris_harness.lua glass/addon/lua skip renderperf` compares moving,
settling, settled and mixed-visibility manager Think+draw CPU using QPC. GC is stopped for each
240-frame sample to count allocations, then restarted. It prints draw/material/matrix/userdata
counts and CPU mean/p99/max. Copies of the starting helpers under this worktree's
`out/g1-native-fix2/before` allow the identical harness to measure both versions. These mocks
exclude native physics, engine upload and GPU costs; game frame targets remain unverified.

Claude should sample `NLGlassDebris.Stats()`'s `think_ms`, `draw_ms`, `draw_calls`, peaks,
`rebuild_peak_ms`/`upload_peak_ms` and `culled_pieces` alongside total frame time in the fifty-pane
case. Check the settled delta <=1 ms, no settled >16 ms spikes, falling mean <20 ms, few draws per
area, cleanup/expiry/explosion replacement visibility, and no edge-of-view popping with wide or
third-person cameras. Package the two new `debris_*.lua` helpers with the existing ones; the owned
autorun's glob already serves them, so G1-A needs no change. Jolt/native ABI and files stay unchanged.

Final second-pass Release receipt (2026-11-01): **25 CTests and 448 Python tests** (395 tools,
28 gmapack, 25 steam; two existing skips) pass. The native glass target contains 19 cases;
the final direct LuaJIT manager/probe run passes 14,576 assertions. Evidence is in this worktree's
`out/g1-native-fix2/test-release-final.log` and `lua-final.log`. The first full run reproduced only
the previously documented guard MAX_PATH failure at `test_early.cpp:198`. The successful gate
uses the same ignored CMake output relocation to `${CMAKE_BINARY_DIR}/g`, through
`out/g1-native-fix2/short-guard-output.cmake` and `CMAKE_PROJECT_native_loader_INCLUDE`; guard/loader
source and registered tests are unchanged. All 22 guard cases run. New slow-client regressions
also verify the measured preparation limit and retention of an injected 2.5 ms upload peak.

## G1-A fix pass: final client and Release checks

Release passes **25 CTests and 448 Python tests** (two existing skips), including 45 glass tests.
The eleven fix items have before-failing probes against 3096b2e; outputs are in this worktree's
`out/g1a/`. The original main-checkout `out/qa-poc/g1/` evidence was inspected without edits.

`nlglass_engine_harness.lua ... client_timings` prepares the same 100 impacts, then restores a fresh
server/client state for each of 40 samples (493/502 cells before/after). Initial snapshot/build
is outside timing. Actual Lua mesh/convex generation runs; engine APIs/transport/debris are mocked.

| Handler | Before mean/p99 ms | After mean/p99 ms |
|---|---:|---:|
| Server hit | 14.29 / 39.55 | 5.30 / 16.47 |
| Server break | 18.93 / 37.84 | 10.36 / 25.07 |
| Client hit | 45.32 / 73.61 | 27.78 / 52.19 |
| Client break | 84.15 / 118.35 | 23.74 / 46.52 |

Final pure-fracture means (80 samples): 0.8426 ms new hit, 0.0961 ms repeat, 0.6749 ms break;
p99 2.6709/0.6155/1.9264 ms. These CPU probes do not predict live game frame times. Client
regressions also count one physics build and at most one pane/crack pair per break, no weak-hit
build, zero stationary draw allocations/transforms/class queries, distance/eye-plane culling,
one readiness push and per-pane repair. Player contact includes the QA base-velocity impulse;
blast ordering includes deferred native removals.

Claude's remaining game checks: ordinary running and the scripted 500-unit/s upright contact;
departing horizontal/distant rotated bodies; many later hits at the cell cap; pistol rounds on
large/thick panes and cumulative weak damage; small tempered spiderweb then full shatter; no border
cracks; real Hammer OnBreak targets/activator/caller/delay/count with no duplicate engine effects;
late join/two-client cracks and holes, collision prediction, moving panes and conservative culling;
Jolt after G1-B's fixes and the 40/50-pane falling/settled scene against empty/classic baselines.
Check all-four-OnUser and missing-key/hot-refresh bridge limitations documented in ADR 0074.

## G1-A fix pass: incremental fracture

The plain LuaJIT harness runs cap-location, weak-energy/floor, local tempered spiderweb, perimeter,
tiny-edge, revision-cache and coarsening regressions without a game. One hundred separated impacts
reach 512 cells (area error 0.01414/32,768 units²); a perforated-pane probe checks old holes stay
empty. A 180-seed probe checks 36,015 edges. The typed engine harness restores a 16,721-byte pane
snapshot (501 cells/47 groups) and checks its following break against the server.

`luajit tools/tests/nlglass_fracture_harness.lua glass/addon/lua timings` prepares 100 impacts,
then times 80 new hits, repeats and breaks with QueryPerformanceCounter. Before/after mean times
on this machine: 12.5675/1.1596, 13.6601/0.1359 and 14.5538/0.8603 ms (493/502 prepared cells).
This measures fracture CPU only; actual game frame-time acceptance remains with Claude.

## G1-A glass (offline)

Validation on `g1-lua` (2026-11-01): `tools\test.ps1 -Config Release` exits 0, conventions pass,
24/24 CTests pass and 425 Python tests pass with two pre-existing skips (372 tools, 28 gmapack,
25 Steam). All 23 new G1 tests execute under the existing LuaJIT installation. Both full runs pass;
the final receipt is `out/g1-a/release-final.log`. The latest focused suite also passes after the
join-hook/resynchronization assertions. Only this worktree and its `out/` were written.

[`test_nlglass.py`](../tools/tests/test_nlglass.py.md) adds 23 cases: a pure LuaJIT fracture harness
and actual server/client add-on modules under mocked GMod APIs, with only NLGlassDebris stubbed.
It covers bullets/buckshot/melee/crush, blast dedup and impulses, real prop/ragdoll PhysObj mass and
relative velocity, moving players/NPCs/vehicles, scripted break, native recorded/breaker/nominal
fallbacks, duplicate event/removal suppression and cleanup epochs. State tests check typed wire
fields (including real float32 conversion), two-client replay, late join before and after breakout,
a break with no create packet, delayed entity networking and unrelated entity-index reuse.

Fracture cases compare identical states and fresh processes with global RNG/trigonometry/sqrt
disabled, corner/centre location, near/far cell area and velocity, accumulated crack growth and
old cracks becoming final cell edges, uniform tempered shatter, bounded/merged impacts, area
conservation, supported frame cells and falling islands. Integration checks remaining server/client
collision, collision failure becoming a full break, rotated triangular brush geometry/material,
surface input bridging, property-only save/dupe and output ownership, tool limits/CPPI, companion
settings relocation, admin setting authorization/injection refusal/reset, every Lua file compiling
without GLua conversion and all six non-English MIT catalogs matching generated data.

The fixes packager adds a separate fixture-backed exclusion test: only the retired glass add-on and
its exclusive catalog phrases/references disappear; other translations and the glass VMT/Remix
replacement stay. Full original catalog validation remains enabled. No test launches Garry's Mod,
loads the native debris module or writes either game install. Claude owns package/native integration,
real map outputs, two-client visual/prediction acceptance, actual weapon/body tuning, materials under
Remix and the original/new 50-window/pile performance measurements.

G1-B final fixture refinement (2026-11-01): the benchmark uses the manager's 8192-body reserve
while dropping 4000 shards; the same 11 native cases additionally verify compressed `sprp` with
both packed/original directory lengths and displacement holes. The LuaJIT manager/probe harness
passes 523 assertions. Latest reserve-matched measurements and retained earlier figures are in
the G1-B RESEARCH entry below; none establishes game frame-time acceptance.

G1-B offline validation (2026-10-31, `g1-native`): `tools/test.ps1 -Config Release` includes
`nl_glass_tests` (11 cases in one CTest target) and `tools/tests/test_glass_debris.py` (the real
Lua manager, map-import glue and new QA probe under LuaJIT engine doubles). The native fixtures
generate a room, displacement, LZMA leaf, scaled solid prop and non-solid prop; malformed input,
degenerate hulls, bounds, actual binding calls, interpolation, sleep/wake and contact overflow are
covered. The 4,000-piece collision/settling test enforces 15 simulated seconds and 120 process CPU
seconds (its limit of 30 wall seconds went on 2026-12-21: other builds decided it); measured values are in [RESEARCH](RESEARCH.md#g1-b-dedicated-glass-world-and-offline-measurements-2026-10-31).
The gate passes 25 CTests and 402 Python tests (two expected fixture skips). No game was started.
Claude's acceptance uses [the Jolt probe](../tools/qa/glass_debris_jolt_probe.lua.md); the older
`glass_debris_probe.lua` remains unchanged for the legacy loose-glass baseline. Actual Workshop
BSP/model coverage, glass materials under Remix and frame-time parity need that game acceptance.

## C16-B adaptive eye emission (offline, 2026-10-31)

`tools/tests/test_adaptive_emission.py` adds 17 standard-library tests for the USD writer,
publish-time eye-class selection (including tiny regions rounded to zero coverage), settings and
CLI validation, exposure-1 normalisation, explicit opt-out, legacy tuple compatibility, staged
layer edits and package preservation. Edits cover insertion once, numeric updates, unchanged
non-emissive shaders, BOM/CRLF/comments, dry-run byte/timestamp equality, idempotence, malformed
layer preflight and range errors. Synthetic DDS encoding is mocked; scratch stays in `out/tmp`.

`tools\test.ps1 -Config Release` passes: conventions, 24/24 CTests and 393 Python tests
(340 tools, 28 gmapack, 25 Steam; two existing skips). No path workaround was needed. The focused
17-test suite also passes after the rounded-coverage review fix. Log: `out/c16-b/release-tests.log`.
The local pack demonstration in `out/c16-b/demonstration.json` records seven inserted inputs
across four layers in copies of Robin, Evernight/March 7th and Guinaifen, verifies all 157 source
files unchanged, and checks dry runs, repeat runs and preservation of every other copied byte.
The copied packs and per-pack command logs are under `out/c16-b/` in this worktree. No game was
launched, installed config edited or pack published. In-game brightness acceptance remains with
Claude; the [default](decisions/0068-adaptive-eye-emission-publishing.md) is provisional.

## R6 unattended harness failures

[`poc_session.py`](../tools/poc_session.py.md) now declines crash prompts on a background watchdog
throughout a run, preserves live crash dumps before answering, and aborts in-game work on a new Remix
device-loss marker or a window continuously hung for 120 s. Short load stalls may recover; captures
have a 5 s timeout. After failure Remix gets 60 s to exit before only this run's game/helpers are
stopped. Evidence records `failed`, `device_lost`/`hung_seconds`, numeric/hex/named exits and any forced
termination; release QA prints those causes and retains them in `qa-summary.json`. Focused tests are
`cd tools; python -m unittest tests.test_poc_session tests.test_release_qa -v`: fake processes/windows
and log files cover the watchdog, stale-log exclusion, hang recovery, capture races, bounded exit
and `0x60D0DEAD` / `0xCFFFFFFF` names. No game launch is needed.

Validation on `r6-harness`: all 54 focused tests pass. `tools\test.ps1 -Config Release` exits 0:
repository conventions, 24/24 CTests and 375 Python tests (322 tools, 28 gmapack and 25 steam;
two expected skips). No render-guard path workaround was needed. Receipts are this worktree's
`out/r6-harness/focused-tests.log` and `release-tests.log`. No game was launched, and neither game
install was modified; live device-loss acceptance remains with the project manager.

## R6 companion VRAM sampler

[`test_companion_vram.py`](../tools/tests/test_companion_vram.py.md) exercises the actual companion
sampler under LuaJIT, with no game or GPU. Twenty scenarios check all 14 fields and byte/count
units, 30-second timing, the default-on client switch, missing/late APIs, invalid values and errors,
hourly rotation over five sampled hours, the 240-row bound and continuity across module reloads.
Changed headers, truncated/NUL tails, CRLF, malformed/excess rows and oversized files must be
preserved byte-for-byte as `vram.previous.csv` while sampling resumes. An oversized segment may
not be read into memory. Rename failures keep the source and retry. Three consecutive nil/error
calls stop sampling; valid results reset that count and off/on permits an immediate retry.
These checks run in `tools/test.ps1`.

[`test_companion_stability.py`](../tools/tests/test_companion_stability.py.md) runs 131 UI scenarios
against the real menu, guide, i18n module and generated shipping catalogs: high/medium/low and all
selection sources, T1's real non-NVIDIA/query-failed/no-layer data, fresh status on reopening,
absent/malformed/unsupported reports, plus direct/default guide navigation in all seven languages.
Older loaders must see update/manual-log-copy advice without R6 config keys or collection promises;
R6 guide and docs examples must parse as complete JSON with the shipped allowlist intact. Six
integration cases actually parse full schema-1 JSON documents for the menu and guide using Python
as the native `util.JSONToTable` replacement. UI construction must write
no configuration or Remix options. The guide controls wrap/stretch; visual font/layout acceptance
still belongs to an authorized game session.

The nested T3 worktree makes the guard test's default cache filename 262 characters long. On this
machine its raw `std::filesystem::last_write_time` call fails despite the cache being written with
an extended-length path. T3 uses an **ignored CMake-cache-only**
`CMAKE_RUNTIME_OUTPUT_DIRECTORY=<absolute worktree>/out/build/win64-release/bin` override, then the
unchanged `tools/test.ps1 -Config Release`; the guard suite passes from that shorter executable
directory. Source, presets, test assertions and permissions remain unchanged.

The fix pass also copied the default-layout guard executable to
`out/r6-t3-fix/guard-short/nl_render_guard_tests.exe`. The **byte-identical executable** (matching
SHA-256 recorded in `out/r6-t3-fix/guard-comparison.txt`) fails its repeated-preparation case at the
long path and passes all **22 guard cases** at the shorter path.

Full-access Release receipt (2026-10-31): `tools/test.ps1 -Config Release` exits **0**, with repo
conventions, the build, all **23 CTests**, **288 tools Python tests**, **28 gmapack tests** and
**25 Steam tests** passing (one existing skip in each of the latter two groups). The **37 companion
tests**, companion/add-on i18n checks and skill validator pass separately. The earlier sandbox-only
registry/Git errors do not recur. Logs are under `out/r6-t3-fix/` (`release-test.log`,
`companion-tests.log`, `guard-long-path.log`, `guard-identical-short.log`). No native test assertions
were changed, and no game was started.

## R6 testers: reading memory

The player checklist and crash handoff are in [STABILITY.md](STABILITY.md), also available through
RTX Remix > Start here > Performance and memory guide. Record UTC/local time, map, models/mods,
the action being tested and frame rate alongside each reading. Compare the same scene and camera,
with the same settings and elapsed time after loading; change one setting per comparison.

| Reading | Where / how | What to compare |
|---|---|---|
| Immediate Remix VRAM | Console `rtx_vram_stats` (RTX fixes module) | Driver allocation/budget, DXVK allocation/use, retained pools, replacement textures/geometry, buffers, acceleration structures, micromaps, render targets and D3D9 app resources. Run before and after an expensive action or map change. |
| Loader memory history (R6 loader only) | `native-loader\logs\memory.csv` and rotated `memory.1.csv`, every 10 s | Process private bytes and working set, system commit/limit and available RAM, process GPU local/non-local usage and budgets. Only after `status.json` reports `activation.performance_tier`, `diagnostics.memory_telemetry` is `on` by default; `off` disables it. Older loaders reject this config key. |
| Remix category history | `garrysmod\data\native-loader\vram.csv` and `vram.previous.csv`, every 30 s | Same API totals/categories, at most 120 samples per segment. Archived client setting `nativeloader_vram_telemetry` defaults to 1; 0 stops it. No API means no samples. Read the previous segment first, then the current one. |
| Runtime HUD | Add `dxvk.hud = memory` to the game root's **dxvk.conf**, preserving its other lines, then restart | Watch DXVK memory during the same action. Restore the previous line after the comparison. This HUD does not account for every driver-owned allocation. |
| Broader health snapshot | Console `rtx_agent_health`, when the bundled `rtx_agent` add-on is available | Its `health.json` includes Remix VRAM, Lua memory, model/entity counts and loaded components; correlate with the CSV times. |
| Windows commit | Task Manager > Performance > Memory > **Committed** | Used versus limit for the whole system, not just GMod. Compare with the loader's system commit counters; inspect process private bytes separately. |

CSV values are bytes unless the column says otherwise. In `vram*.csv`, **only**
`forkTextureCacheCount` is an entry count; divide byte values by 1,048,576 for MiB. Timestamps are
ISO 8601 UTC. A blank cell means unavailable/invalid, not zero. Each append is local; do not infer
a crash cause from a final sample up to 10/30 seconds before the fault.

`driverAllocatedBytes` includes allocations outside DXVK's allocator (for example DLSS/NGX and
NRC CUDA); `totalAllocatedBytes` is DXVK's own allocation. Their difference is a useful overhead
estimate, not another category to add to the totals. `totalUsedBytes` and the `used*Bytes` columns
describe use within those allocations; do not sum totals and categories. The driver budget is
dynamic and can be smaller than the adapter's physical VRAM. Growing non-local use can indicate
memory pressure but does not establish why a device was lost. Working set is resident process RAM,
private bytes is process commit, and system commit covers all processes; none is interchangeable.

Telemetry is bounded by sample count; long gaps between sessions do not count as sampled time.
Copy both segments promptly after a fault. The bootstrap session folder keeps its own memory tail;
copy companion `vram*.csv` separately. Copy `garrysmod/data/native-loader/status.json` and
`session.json` **before restarting**: the next start rewrites them and the evidence collector does
not copy them. The R6 project manager must verify actual API readings, HUD
visibility and Task Manager agreement in an authorized game session; offline harnesses test the
sampler/UI contract without starting a game.

## R6 T6 performance-tier payloads

`tools\test.ps1 -Config Release` includes `tools/tests/test_package_runtime.py`: optional
medium/low tiers are hashed, copied, archived and inventoried at fixed `config/dxvk-tiers/` paths,
without changing the manifest schema/requirement or its unconditional layer lists. Invalid tier
names, repeated tiers, non-rtx keys, malformed/empty/duplicate assignments, bad UTF-8 and missing or
non-conf files are refused before output. Existing runtime packager behavior remains covered.

`tools/tests/test_runtime_tiers.py` parses every `packages/runtime/layers/*.conf`. Low/medium and
new layers must match a pinned table of real option names, C++ types and inclusive ranges/enums,
cited to declarations in the fully patched R6 T4 runtime source. Typos, wrong types and invalid
values fail, including numeric/enum boundary fixtures. Classic/compiler are pinned byte-identical.
That every key of every layer is an option the runtime declares needs a runtime source: it is
checked at each runtime build, and by hand after a layer change without one
([below](#the-packaged-layers-options-r2-adr-0447)). Refresh the table from the patched source when
updating the runtime. No external checkout is required to run the test.

`tools/tests/test_drop_top_mip.py` uses independently generated compressed DDS fixtures: legacy
DXT1/3/5, ATI1/2, BC4U/S, BC5U/S and every accepted DX10 BC1/2/3/4/5/6H/7 variant. Each checks
8/16-byte block sizes, original/result linear sizes and refusal of a wrong linear size. Covers
rectangular images, minimum block sizes, exact mip 1 and lower-mip bytes, header preservation,
single remaining mip flags, corrupt headers/lengths/shapes/formats and refused overwrites. All
scratch stays under `out/tmp`. Run these alone from the worktree root with:

```powershell
python -c "import sys,unittest; sys.path.insert(0,'tools'); unittest.main(module=None,argv=['unittest','tests.test_package_runtime','tests.test_drop_top_mip','tests.test_runtime_tiers','-v'])"
python tools/inputs.py verify --deep
python tools/build_package.py --require-nlctl --keep-work
```

Real-asset verification: regenerate the three `_4096.dds` files with
[`drop_top_mip.py`](../tools/sky/drop_top_mip.py.md), compare the output hashes to
`packages/runtime/files.json` and verify the retained bytes against source mip 1 onward. The
combined package's generated manifest/inventory must contain both tier payloads and all three
smaller skies, while its default DXVK layer list still contains only classic/compiler layers.

The PoC measurements (2026-10-31: both maps, each tier, unpinned and pinned cameras, 4K) and how
they were taken are in ADR 0064. Repeat them with `poc_session.py config --performance-tier <tier>`
and `run --fps 30 --camera <view> --width 3840 --height 2160`, checking the runtime log's
"Effective RtxOption values". Still open: a zoomed sky, an 8 GB card, and class-limited low on a
card above 8 GiB with `lowMemoryGpu` and an Automatic-preset flip. Run-specific evidence belongs in the
[handover status](handover/R6-T6-performance-tiers.md#status).

The review-fix validation passes 23 focused T6 tests, deep verification of all ten input parts,
the combined package build with `--require-nlctl` and `tools\test.ps1 -Config Release`: repo
conventions, 23/23 CTests and Python groups 28/25/291 (two expected skips). The handover status
records the run logs.

## R6 T2 local evidence and telemetry

2026-10-31: `tools/test.ps1 -Config Release` passed all 24 CTests and 334 Python tests (28 gmapack,
25 Steam, 281 tools; two expected fixture/environment skips). The final log is
`out/r6-t2-evidence/release-tests-final-verified.log`. Nine evidence cases, eight memory cases, strict
config tests, Node/LuaJIT notices and real-worker synthetic integration all passed. No GMod launch,
in-game warning/soak comparison or real device-loss reproduction was performed by T2.

On the long `r6-t2-evidence` worktree, the pre-existing guard idempotence check reaches a 261-character
cache path and plain `std::filesystem::last_write_time` fails (`loader/guard/tests/test_early.cpp:198`).
An archived rebuild of original commit `7759c43` reproduces it; that exact executable passes from a
shorter `out` path. Local validation keeps all tests and sources intact, with an ignored CMake
include at `out/r6-t2-evidence/short-guard-output.cmake`: deferred `set_target_properties` sets only
`nl_render_guard_tests`'s `RUNTIME_OUTPUT_DIRECTORY` to `${CMAKE_BINARY_DIR}/g`. It is loaded through
the local cache variable `CMAKE_PROJECT_native_loader_INCLUDE`; no tracked CMake or guard test edit,
drive mapping or system setting change. Logs and the baseline rebuild are in `out/r6-t2-evidence`.

`tools/tests/test_presentation_ui.py` runs the actual menu JavaScript in Node and the embedded local
notice reader in LuaJIT, without a game/browser: five failure classes and RAM text in all seven
languages, evidence-folder copy, stale/other-process snapshots including PID reuse, bounded reads/
retries, once-per-start acknowledgement, language changes, hidden/home/map transitions and no
automatic outbound action. The C++ presentation tests verify current-process metadata, embedding,
ASCII output for the game's decoder and unchanged stock menu sources.

`nl_tests "memory:"` checks byte/UTC CSV fields, unavailable counters, row/byte rotation,
foreign/edited/locked history preservation, interrupted receipt/rotation recovery, actual kernel
queries, latest-only commit snapshots and strict warning thresholds (below 32 GiB, above 70 percent,
unknown/zero limit and overflow boundaries). The config test rejects invalid telemetry modes/types.
`nl_telemetry_integration` uses the real DLL in generated synthetic host roots: two flushed samples
ten seconds apart, previous history saved before new sampling, `nlctl` text/JSON, history off and
loader disabled. `nl_proxy_kernel32_imports` checks static and delay import directories.

`nl_tests "evidence:"` uses only generated game roots in the worktree's build tree. It covers every
classification, optional/malformed structured GPU data, whole-log preservation before a simulated
runtime truncation, ASCII/UTF-16 OOM strings crossing streaming chunks, stale/future file filtering,
pre-R6 loader record fallback, empty/clean sessions, locked dumps, byte/file limits, five-session
retention and preservation of edited archives. It prints mean/max collection time for 30 empty starts.
`nlctl status <fixture> [--json]` reports previous-session data even without a journal.
No game launch or source dump modification is involved.

## Release QA protocol (field install, R4)

What review R4 used to test a release on the user's own install quickly and without guesswork. One
scripted session per question, each about two minutes, all with the user's own settings, so a field
problem shows up the way the user meets it.

1. **Gate.** `tools\test.ps1 -Config Release` passes on the branch.
   - **Before the publish, the package on the PoC.** A merge into `main` uploads the package the user's
     install then downloads, so the branch's own package goes through the PoC first, with no Workshop
     mount (each session about 80 s from launch to quit instead of several minutes):
     `python tools\build_package.py --require-nlctl --out out\qa-poc\package` (about 3 minutes, 1.84 GB),
     then `python tools\poc_session.py --evidence out\qa-poc\<round> install --allow-local <absolute .gma>
     --remix on --replace-config`, then `python tools\qa\release_qa.py --root <PoC> --evidence
     out\qa-poc\<round> --extra=-insecure`: the sessions of step 4 with no Workshop mount, the modern_house
     map mounted from the user's subscription alone (`--mount-workshop 3495468649 --change-map
     modern_house`) and `mat_queue_mode 2` standing in for the field's queued rendering (U1 crashed only
     with it). Put the PoC's `config.json` back from the `config.json.before-*` copy the install step kept.
2. **Back up and record.** Copy the field's `bin\win64\winmm.dll` and `wsock32.dll` with their `.pdb` files,
   `native-loader\bootstrap-install.json` and `config.json` with their SHA-256 into
   `out\field-backups\<date>-<purpose>`; record the hashes of `user.conf`, `rtx.conf` and
   `garrysmod\cfg\client.vdf`, copy `config.cfg`, and `reg export HKCU\Software\Valve\Source\garrysmod`.
   A user's game that is running is closed with a console `quit` (it saves normally), never killed.
3. **Install** with `tools\install-loader.ps1 -GameRoot <field> -AllowSteamManaged`. A bundle the user
   extracted by hand leaves a receipt that names another build: the refusal says so; move the receipt
   to the backup folder and add `-ReplaceUntracked`.
4. **Sessions**, all four in one command that also applies the pass rules of step 5 and records the
   watched files and the registry key before and after
   ([`release_qa.py`](../tools/qa/release_qa.py.md), about 10 minutes on the field):
   `python tools\qa\release_qa.py --field --root <field> --evidence out\qa-field\<run> --extra=-insecure
   --extra=-tickrate --extra=120` (the user's own launch options). One at a time, each is
   `python tools\poc_session.py --root <field> --allow-steam-managed --evidence
   out\qa-field\<run> run --name <step> --workshop --addons --no-window --extra=-insecure
   --extra=-tickrate --extra=120` plus:
   - `--menu-shot --map gm_construct --lua tools\qa\rtx_session_probe.lua --lua-shots 90`: the menu
     (diagnostics panel, add-on cards), the session state, the toolgun screen;
   - `--map modern_house --console "sv_cheats 1" --lua tools\qa\map_glass_probe.lua --lua-shots 180`;
   - `--map gm_construct --console "sv_cheats 1" --lua tools\qa\spawned_glass_probe.lua --lua-shots 120`;
   - `--map gm_construct --lua tools\qa\spawnmenu_probe.lua --lua-shots 60`: the spawn menu's External
     Models and Motion importer tabs (labels translated, the importer laid out in place).
5. **Pass** when every record has `map_loaded`, `normal_quit` and `lua_errors: 0`, the activation is
   `active` with no status errors, the probe lines show the guard installed and no guard errors, the
   toolgun crop is sharp, a map window and a spawned pane break into the glass system's pieces, which are
   drawn (G1's client debris world, counted by the glass probes since 2026-11-24, see
   [below](#release-qas-glass-sessions-measure-the-glass-system-g1)), and after the runs `user.conf`, `rtx.conf`,
   `client.vdf`, the loader files and the registry export are unchanged (`config.cfg` is rewritten by
   the game at every normal quit: diff it against the copy; the probes change nothing archived).
6. **A crash** leaves `rtx-remix\logs\.sentry-native\reports\*.dmp`, which `poc_session.py` copies into
   the session's `crash-reports\` (Remix deletes it once the next start's prompt is declined): read the faulting module and the
   module frames on the faulting thread's stack (a crash on the material system's thread with no
   project module on it points at what was drawn, not at the module that draws). The next start's
   crash-report prompts are declined by `poc_session.py` (No, then OK); never set
   `RTX_AUTOMATION_DISABLE_BLOCKING_DIALOG_BOXES`, which grants upload consent. Bisect with
   `--console "lua_run ..."` / `lua_run_cl` switches in the same scripted session rather than by editing
   deployed files.
## R4 start-up, guard and bootstrap fallbacks (loader 0.10.1)

[ADR 0056](decisions/0056-guard-and-startup-fallbacks.md) is covered without a game: 25 LuaJIT
guard scenarios (autorun install, served-initializer and RTX-off counterexamples, error reports and
three-failure quarantine, gamemode methods never quarantined, per-category report caps, leaked-scope
resynchronization at FrameNumber/PreRender boundaries, fractional sizes, MRT clears, hot paths,
owned-only multiplayer wrapping), 20 bootstrap scenarios (normal-load marker read from the actual
cl_rtx.lua, listen-host and per-add-on skips, server-delivered entities, missing APIs, the
loading-event replay order), the main-menu trigger cases in the Node harness (skipped where Node is
absent; in R4 they ran through a browser shim, see RESEARCH.md), the early-view CTests (local proof,
input-named cache, kept-aside cache file and folder, junction refusal), the render-recipe refusal
and module contract cases, and
two integration runs: the crashing opt-out stays vanilla with its reason (with `-insecure` it starts),
and a catalog-verified package whose early view cannot be prepared still activates with a note.

Not yet accepted in a game session; suggested live checks on the PoC install:

- Change only the owned `native-loader/presentation/render-guard-*.lua` cache: the next RTX start
  keeps it under `native-loader/backup/render-guard/`, writes the view again and installs early.
- `patch_sets.allow_rtx_render_patches: false` without `-insecure`: a vanilla start whose status.json
  activation reason names the key; with `-insecure`, RTX.
- A listen server from an RTX session with a vanilla client: no `NativeLoaderRenderGuard` on the
  client; the host's bootstrap status reads "normal loading already ran the RTX payload".
- A tool whose DrawToolScreen errors, held for more than 32 frames: no "tracked stack limit"; one
  failing HUD hook is reported with its stack and quarantined after three frames; hands still draw.

## C13 graphics add-ons and map loading

Release passes **22 CTests and 294 Python tests (7 skips)**, including 20 early-policy cases,
6 backend cases, 11 targeted command-line cases and 17 unittest cases running 18 actual-source
LuaJIT scenarios. CI builds pinned official LuaJIT and requires it, rather than skipping these
scenarios. CPU tests are separate from the real NVIDIA GPU sessions below.

The actual 998-file GMA reads back against every manifest SHA and matches all preview payloads.
Its construct session passes ten failure/positive controls: reserved RTs, invalid dimensions,
unsupported shader/MRT/depth work, pinned HDR writes, valid normal/R32F targets, one quarantined
HUD failure and restored RT state. Toolgun rendering and spawn-menu open controls pass. Corrupting only its owned
startup cache gives a clean vanilla map load/exit, no RTX patches or executable init redirect,
and preserves the changed cache; the fixture restores its original bytes afterward.

Secure dedicated multiplayer passes with no -insecure, sv_allowcslua 0 and cheats 0. The trusted
RTX payload, RTXDebug and guard load; unrelated local Lua remains excluded and the temporary
catalog API is absent. A normal server-delivered test verifies an unsupported-shader rejection,
one failing HUD callback, continuing healthy callbacks and restored RT state with zero cleanup
errors. It records installation="verified multiplayer bootstrap", with the early flag false.
This is a later readiness boundary, not protection before the remote server's autoruns.

Earlier controlled baselines load LifeMod defaults, CSM depth24/one controller and GShader/FXAA.
The guarded combined construct-to-flatgrass transition and explicit DX11-to-D3D9 process choice
pass. RTX-off loads/exits normally with the guard absent. Steam depot verification passes.

Loader 0.10.0 normalizes explicit shader-backend choices to stock D3D9 only for an RTX process,
preserving raw unrelated arguments and exact W/A/PEB rollback. It installs the catalog-verified V2
guard through a hash-supported stock initializer view without editing Steam files. A verified
V2 stock/cache preparation failure for the selected RTX owner disables RTX with a clear reason
and vanilla/hide-RTX fallback; foreign-runtime and legacy-V1 behavior stay scoped.

When a remote server supplies its own initializer, the existing native verified-payload path can
install the guard later. It accepts only that path's raw marker in a private chunk environment,
uses the real global hook dispatcher and reports its installation timing. It does not expand
native allowlists, local Lua permissions, debug mutation permissions or the native bridge.
The saved guard off switch remains. All guard checkouts use LF for stable package/cache hashes.

The original user crash was not reproduced with fresh defaults. Exact QuickBloom/HDR source and
sixteen collection members were unavailable; author-linked repositories are distinguished from
exact Workshop archives. Unsupported shader effects can be disabled or quarantined while the
map loads; this does not promise their original appearance or recovery from native/GPU faults.
Earlier aliases, later API replacements, unknown native state and already-completed camera/clip/
matrix pops remain explicit limits. Multiplayer installation is later than server autoruns.

Tested loader SHA-256: `95303c8648686d8f155549cf85fba42d6b06dde2f422bad680dc08c8fd18f269`.
Guard SHA-256: `0e57e92fae2dae6783c195f79d032a3f8fd79e41ee94be0637f0512d416a1040`.
Tested archive: `0.0.0-dev.20261031101734+c1874c95`, SHA-256 `c5cb4f4ec0baf6e8b9a6b8a13d7ff931932f2e34d12a77fe66bdf6c3e85f7304`.
It requires loader >=0.10.0; a Workshop update cannot replace an older bootstrap.
The Remix runtime `f9827b35b533caa38c08caa117fb264fb8d18012e3682694e1c92e1faf67a26e` and accepted native fixes `5e626e34` are unchanged.
Evidence: `out/c13-evidence`, including release-test, package-readback, final-accepted,
required-guard-fallback-final and dedicated-final-accepted. Distribution 3829070317 carries `0.0.0-dev.20261031102150+eb483442` with all 998 published payloads matched. Delivery and CI tracking are in the [QoL report](handover/QoL-report.md#c13-distribution-and-cleanup).

Keep these counterexamples in regressions: full-frame -1 sizing, raw R32F27 without a Lua enum,
two sequential stereo views, caller-owned RT/camera/matrix layers, deliberate Pre/Post balancing,
NUL strings before C-string dispatch, nested successful/failed callback cleanup, hook registry
identity/object self/first-non-nil returns, private-versus-global multiplayer markers and inactive
server/menu/vanilla contexts. Do not use mesh.End as an abort or reset unknown native state.
Follow poc_session.py, own-process/log privacy and runtime rebuild rules for future changes.
Scope/provenance: [ADR 0054](decisions/0054-rtx-rendering-startup-boundaries.md) and
[API audit](audits/C13-render-api.md).

## Oversized hardware skinning (item 24)

Current evidence includes **completed asset/engine investigation, final-policy CPU tests and a
final-DLL cold default NPC/two-skin plus arms pass, and final-GMA force1 PM/two-skin rendering pass**.
The Airi archive's MDL/VVD/VTX CRCs/checksums, mesh/group vertex ranges, bone references and weight
normalization pass. Evidence is under the main checkout's `out/oversized-skinning-evidence`.
The final DLL is built from native local commit `b23c58fa72e8ac2d9a7dfb0bcad8b03fe247edbe`, with
SHA-256 `5e626e34f412cd55e93a485cd1d777794b339a0cb7a5082935454b72fbc72db7`.

```powershell
cmake --build --preset win64-release --target rtx_oversized_skinning_policy
ctest --test-dir out/build/win64-release -R '^rtx_oversized_skinning_policy$' --output-on-failure
```

The standalone GPL policy CTest passes with /UNDEBUG confirmed after Release's default NDEBUG
in the actual compile command. It exercises threshold/hardware/flex eligibility, complete strip
slots and stale-cache rejection, borrowed palette/blend restoration, failed capture, user-forced
small-group eligibility, supported/unsupported diagnostic modes and unsafe static fallback. It
links no MIT loader code and needs no Source SDK or GPU. Final Release (`final-tests.log`) passes
20 CTests/277 Python tests (7 skips).

Acceptance must distinguish the 32,767/32,768 per-group boundary, oversized compiled hardware
groups and normal/flex-dependent/software-only groups. Check the wrapper's eligibility and original
fallback, weighted bone/palette remaps, missing or invalid data, and restoration of affected render
state on success and every refusal path. Check dynamic and direct hardware entries separately,
including same-group re-entry and unsafe config38 bit 0x08. Small normal force0 groups retain their
path; small user-forced hardware groups must share the scope only inside RenderFinal with a valid
multi-bone pose and the existing mode 1/matching-bone-count upload predicate. Rigid single-bone,
flex and eye controls remain on their original paths. Complete strip certificates apply only to
oversized groups. Do not widen the software limit or silence warnings from unsupported groups.

For live A/B, use the same camera, animation and cvars in the PoC. Capture the existing warning and
missing oversized geometry with the old module, then compare the rebuilt module with the same deployed
assets. Exercise both player/NPC variants and all four oversized groups: clothing Fuzz/Fuzz_B,
three-palette hair and both shoes. Check alternate skins/bodygroups, animation/poses and weighted
deformation, then a normal face-flex model, the Airi arms control and an unrelated model drawn
after it. Verify unchanged skinning cvars and no leaked bone/render state; include first spawn,
repeated spawn, removal and map reload. Repeat the relevant normal single-player and secure
multiplayer regressions from [ADR 0052](decisions/0052-scoped-rtx-multiplayer-bootstrap.md).

Measured progression: baseline PM without insecure at force0/softwareskin1 reproduces four size
warnings and missing hair/shoes. Dynamic-only 0d4 and static-only 034 are superseded: they missed,
respectively, the direct fallback fatal and smaller force1 body visibility. Preview 357 passes
force1 PM skins 0/8 with body, hair, boots and arms visible, no fatal and exit zero. Final 5e626e34
passes cold default NPC skins 0/8 plus arms in `complete-default`. The actual final GMA passes
force1 PM skins 0/8 with full body and arms visible, no errors and exit zero (`complete-packaged`).
Its reviewed 998-file GMA readback matches final DLL/source, 28 changes and no removals. Both the
software warning and later direct-fallback fatal are fixed in these final build checks.

Final client 18232 passes secure dedicated server 37728 with the final DLL: Airi has 233 bones,
the full model and first-person hands render, cslua/cheats stay off, unsafe commands remain denied,
and rendering config/restore succeeds without config-file changes. Model content is mounted by
the server-approved fixed probe; unrelated local Lua remains blocked. Records and the Source JPEG
are under multiplayer-5e. The hidden Workshop update completed; published readback matches all
998 tested payload files and the final DLL (published-review.json). Preserve exact source/DLL,
package and CI receipts. See
[ADR 0053](decisions/0053-oversized-hardware-skinning.md) for scope and provenance.

## Multiplayer bootstrap and RTXDebug

Loader 0.9.0's targeted offline checks require no game or GPU:

```powershell
cmake --build --preset win64-release --target nl_client_catalog_tests nl_tests
ctest --test-dir out/build/win64-release -R '^nl_client_catalog_tests$' --output-on-failure
out/build/win64-release/loader/tests/nl_tests.exe 'config:'
python -m unittest discover -s tools/tests -p test_mp_bootstrap.py -q
```

The current result is **16 catalog cases, 7 config cases and 6 Lua tests covering 14 scenarios,
all passing**. Catalog checks use generated local/dev/Workshop fixtures and enforce exact owner
and module/script hashes, safe paths, changed/missing/link rejection and excluded automation.
The independent recipe fixtures cover the seven approved rendering patches, all proper subsets,
extra/reordered patches and owner/module/name/find/offset/replace mutations. Config checks retain
the general insecure default, strict booleans and exact opt-out key. The
[Lua harness](../tools/tests/mp_bootstrap_harness.lua.md) executes the complete production
initializer, checks scoped includes/requires and cached results, engine-approved fallbacks,
unmodified global helpers, client entity ordering and replay of only its newly tracked hooks.
Cross-script absent-channel suppression, registered-channel recovery, genuine engine network
errors/returns and environment-only markers are covered. The actual cl_rtx.lua reload section
retains normal early timers/retries and performs no late verified model-cache flush. Two separate
player-body cases check source-bone snapshots, invalid destinations and non-accumulating offsets.
Single-player, wrong realms and unavailable readiness/API execute no forced owner scripts.

For live acceptance, use disposable client and genuine dedicated-server fixtures under
`out`, with the 0.9.0 loader and updated payload, no `-insecure`, server `sv_allowcslua 0` and cheats
off. Verify a completed RTX catalog, visible rendered gameplay, reconnect/map transitions and
absence of duplicate initialization. Verify an unrelated community Lua fixture remains rejected,
while server-approved Lua still works. Check runtime/loader off switches and patch-exception
opt-out. Exercise RTXDebug's local rendering queries/configuration in multiplayer, and verify
Lua evaluation, memory writes, detours and gameplay/replicated cheat mutations remain refused;
their development path requires single-player, `sv_cheats 1` and `-insecure` together.

RTXDebug 0.2.1 decides single-player from the engine (connected, loopback net channel, one player
slot, no demo), never from Lua. Its offline checks are `tests/session_policy_test.cpp` and
`tests/render_policy_test.cpp` in the module's tree (see
`packages/fixes/licenses/rtxdebug/Source.md`). Live, still to run: on the dedicated fixture with
client `-insecure` and server `sv_cheats 1`, `RTXDebug.Status()` reports `single_player` and
`can_mutate` false, also after a client script replaces `game.SinglePlayer`, and Lua.Eval,
Memory, Engine.SetConVar and Detours.Enable are refused; rendering SetConfig/restore still works.
In local single-player with `-insecure` and `sv_cheats 1`, both are true and Lua.Eval works.
0.2.1 also gates the read-only information leaks: on that multiplayer fixture, verify
`Interfaces.Resolve`, `Interfaces.FileExists` and `Engine.ListConsole` are refused,
`Engine.GetConVar` returns `mat_queue_mode` but refuses `sv_allowcslua`, and `Lua.Global`/`Lua.Hooks`
work for `client` but refuse `menu`; in single-player all of these work.

Prototype 7 **passes** the secure dedicated join, reconnect and gm_construct -> gm_flatgrass ->
gm_construct round trip in client PID 8544 against genuine 64-bit server PID 78088. The server
reported VAC secure mode active, `sv_lan 0`, `sv_allowcslua 0` and cheats off; the password-protected
loopback client had no `-insecure`. The payload completed 44 autoruns with errors empty, six absent
channels recorded, temporary API absent and the unrelated local Lua fixture blocked. RTXDebug 0.2
confirmed connected/in-game client/menu states, no server realm, successful rendering SetConfig
and restore with config-file hashes unchanged, and denial of Lua.Eval and an Engine.SetConVar
attempt to enable client Lua. Source JPEG confirms rendered world/hands. Records are under
`out/multiplayer-evidence/probe7*`, with the JPEG at
`out/mpc/garrysmod/screenshots/nl_mp_construct.jpg`; crash A/B findings are in
`out/debug-crash-analysis/findings.md`.

Do not count a listen server or mocked Lua as dedicated-server acceptance. This controlled result
does not establish a universal VAC/server-policy guarantee. Full Release checks pass: 19 CTests
and 277 Python tests (28 + 25 + 224; seven environment skips). The reviewed 970-file GMA passes
the dedicated-server debug/boundary probes in PID 80444; single-player PID 39532 loads normally
without insecure or a forced client payload. Archive readback verifies seven critical files,
44 changed payload files and no removals. Evidence is under out/multiplayer-evidence/packaged,
singleplayer and package-review.json. Both push CI workflows passed for main 64e9913. The published
archive preserves every executable payload byte from the reviewed archive; its only difference
from the final branch build is LF normalization of the MIT notice (published-review.json).
The root licence now has an explicit LF attribute so future checkouts reproduce those notice bytes.
Policy
and install requirements are in [ADR 0052](decisions/0052-scoped-rtx-multiplayer-bootstrap.md).

Requests 15 and 23 use [test_presentation_ui.py](../tools/tests/test_presentation_ui.py.md) for seven
template/catalog checks and the actual menu JavaScript in a Node DOM fixture. The proxy C++ suite
checks private-path exclusion, JSON validation, generated read redirection and unchanged stock
bytes. Runtime test_splash_message runs in the dedicated unit build and covers locale/path
allowlisting, BOM/CRLF, repeated tokens, percent signs, missing/oversized/NUL/empty files and fallback.
Hardware reads are best-effort and do not require an NVIDIA GPU. No real game or user config is
changed by these checks. Full Release tests, input verification and the package comparison still run.

Requests 17, 19/19.1 and 20 use [test_addon_workflow.py](../tools/tests/test_addon_workflow.py.md):
actual AME methods check original names, path identity, current-row handoff, canonical return and
independent working stores. Complete companion modules check late hashes/APIs, shared hashes,
overrides, props, preview/hand exclusions, toggles, removed models and API retry. The runtime's
dedicated test_model_layers checks NoSave routing and draw invalidation. No game is started, as
the user explicitly waived that validation. Full Release checks, input verification and a reviewed
package comparison remain required.

The Motion importer tab ([ADR 0060](decisions/0060-motion-tab-hosts-the-importer.md)) uses
[test_motion_tab.py](../tools/tests/test_motion_tab.py.md): under LuaJIT and mocked Derma it loads
the companion's tab and the shipped motion importer files (`sh_core.lua`'s catalogs, `cl_menu.lua`,
`cl_import_data.lua`, `cl_import_bake.lua`, `cl_importer.lua`). It checks the tab waiting for the
add-on, the importer's inputs in the desktop importer's order and its bake side, a file picked
through a mocked Model Hotloader, the library's columns and actions, Open in window, the file-access
notice, inputs shared between the tab and a window, the windows' old layout and console commands,
and the fallback for an add-on without the builders. Pixels and the light theme's colours on real
Derma need a look in the game.

Player body regression: test_player_body.py executes the real entity, category registrar and menu
using LuaJIT. It checks proxy-only offsets, white-texture isolation, legacy settings, model state,
render cleanup and shared-material rejection. test_remix_defaults.py rejects captured player hash
lists in the shipped layer. Real acceptance compares the old/new runtime with primary-space off/on,
shared-texture world models and ragdolls, shadow enable/disable and a 16-unit height change. Do not
use poc_session --hide-hud for this test, because that intentionally disables first-person arms.

Legacy migration (loader 0.8.0): generated PE fixtures cover detection, malformed bounds and links;
planner tests cover protected paths and unknown edits. The dedicated nl_tests_faults_legacy CTest
interrupts and fails every deployment filesystem operation, including interrupted recovery.
Real acceptance uses a fresh depot-verified Xenthio installation under out/legacy-game, never the
user's now-migrated RTX_c. Compare every legacy backup hash, all ten restored depot files and
preservation sentinels; run RTX on/off with poc_session.py, then verify uninstall keeps the archive.
See [ADR 0042](decisions/0042-legacy-remix-migration.md) for recovery-source limits.

## Levels

| Level | What | How | Since |
|---|---|---|---|
| Conventions | Script docs, module READMEs, links, changelog, component map; the stored runtime and this repository's own modules are what their recorded sources build (ADR 0034, ADR 0126) | `python tools\check_repo.py` | M0 |
| Python unit tests | `tools/**/tests` | `tools\test.ps1 -SkipNative` | M0 |
| C++ unit tests | `nl_tests` (CTest) | `tools\build.ps1` | M0 |
| CLI integration | `nlctl` and `uninstall-loader.ps1` against synthetic packages and scratch game folders | CTest (`nlctl_crosscheck_gmapack`, `nlctl_e2e_plan`, `nlctl_e2e_deploy`, `nlctl_uninstall_loader`) | M2 |
| Fault injection | Every file-system change of a deployment interrupted or failed, in process and by killing a real process | CTest (`nl_tests_faults_*`, `nl_deploy_faults`) | M3 |
| Real-data parse | Read-only parse of every installed Workshop archive (header and index only) | `nlctl scan`, by hand | M2 |
| PoC deployment | The deployer's whole life cycle on the PoC, without starting the game | `tools\poc_deploy_check.ps1`, by hand | M3 |
| PoC in-game | Launch `GarrysMod_PoC` with the bootstrap, check logs and behaviour | `tools\smoke_test.ps1` | M1 |
| Field test | The user's real install, with backups and a tested rollback | manual, with the user | M7 |
| CI | What `tools\test.ps1 -Config Release` runs, on a clean GitHub `windows-2022` runner | `.github/workflows/build.yml`, for a `v*` tag or when a person starts it | ADR 0017, 0114 |

`tools\test.ps1` runs the first five (the CLI and fault-injection tests are CTests) and must pass
before any change is finished. CTest runs six tests at a time (`CMakePresets.json`); the longest,
the real-process kill test, takes about 20-35 s.

CI's code page is 1252, not this machine's UTF-8 (65001). A test that reads `nlctl` or a C++ test
host must decode with `encoding='utf-8'`, and files must be opened with an explicit encoding.
Otherwise, non-ASCII text passes here and fails there (see section 17 of [RESEARCH.md](RESEARCH.md)).

### M3 deployer checks

**Unit tests.** `nl_tests` covers:

- SHA-256 (FIPS 180-4 values), `nl::fs` (long paths, atomic writes, links refused) and the journal
  (round trip; 17 invalid or out-of-bounds journals refused).
- The deployer: first deployment and the no-op re-run, upgrade, rollback with hold and the second
  rollback back, retirement of the oldest generation, foreign and adopted files, changed files,
  create-only, the fallback past a package that fails its SHA-256, junctions, dry run, the lock,
  an invalid journal, uninstall back to the original folder.
- Restoring automatically (loader 0.6.0, [ADR 0035](decisions/0035-restore-automatically.md)): a
  changed file put back with its change kept (and a rollback over that), a foreign file taken over and
  put back at uninstall, a new version over an adopted file, an original put back once no generation
  names its path, at once after an unsubscribe, or kept while another file is there; the journal's
  `originals`; `load_first` files loaded only as deployed (`test_dependencies.cpp`).

**Fault injection.** Each fault test builds the state before a command, runs the command
uninterrupted to get the state after it, then interrupts or fails it before each of its changes,
every time on a fresh copy. After the next run's recovery the folder must be exactly the before or
the after state, with nothing pending and no staging left. The tests:

| CTest | What | Where |
|---|---|---|
| `nl_tests_faults_upgrade` | an upgrade interrupted before every change; twice, recovery itself is interrupted before every one of its changes | in process; the "crash" is an exception nothing catches |
| `nl_tests_faults_other` | the same for a first deployment, a rollback (once with interrupted recovery) and an uninstall | in process |
| `nl_tests_faults_errors` | every change of those four made to fail with an error instead: the run must undo itself, or, after the commit, leave the new state | in process |
| `nl_tests_faults_unsubscribe` | the removal of two packages whose Workshop items were unsubscribed, which deletes their payload folders and rollback copies (ADR 0025): interrupted before every change (twice with interrupted recovery), then failed at every change | in process |
| `nl_deploy_faults` | [`loader/tests/deploy_faults.py`](../loader/tests/deploy_faults.py.md): `nl_fault_host` killed with `TerminateProcess` before every change of the same four and of two more updates, on the real file system (2026-10-27: 54, 59, 26 and 35 changes; 2026-12-21: 80 for the first deployment, 37 for the uninstall), and recoveries beside a program that has a file open | real processes |

The in-process tests use a file system without flushes, for speed; they test the deployer's logic.
The kill test goes through the real, durable `fs::win32()`.

**End to end.** `nlctl_e2e_deploy` ([`e2e_deploy.py`](../loader/cli/tests/e2e_deploy.py.md)) runs
`apply`, `status`, `rollback` and `uninstall` through `nlctl`:

- sources: a development folder, an LZMA-wrapped Workshop item and local archives;
- deploy, re-run, dry run, upgrade, drift found by `status`, rollback twice;
- refusals: while the lock is held, while the folder's `gmod.exe` runs (a copy of `ping.exe`
  stands in for the game), with a broken journal;
- uninstall back to the original folder.

`nlctl_uninstall_loader` ([`uninstall_tests.ps1`](../loader/cli/tests/uninstall_tests.ps1.md)) runs
`tools\uninstall-loader.ps1` in synthetic game folders, with a deployment and the bootstrap
installed:

- `-WhatIf` removes nothing;
- an edited bootstrap stops it before any deployed file is removed;
- `config.json` stays by default and goes with `-RemoveConfig`, leaving the folder exactly as before;
- a folder Steam manages needs `-AllowSteamManaged`.

**On the PoC, by hand** (writes to the PoC, never starts the game):

```powershell
tools\build.ps1 -Config Release
tools\poc_deploy_check.ps1
```

[`poc_deploy_check.ps1`](../tools/poc_deploy_check.ps1.md) runs the bootstrap install, a deployment
and a re-run, then uninstalls with `-RemoveConfig`. Every file must then be back as it was (sizes
and times) and `verify_install.py` must pass. On 2026-10-27 it passed: 58 changes deployed, 0 on
the re-run, 3,113 entries identical afterwards, 2,877 depot files OK.

### M2 core and CLI checks

CTest runs `nl_tests` (62 cases: CRC-32, GMA, LZMA, JSON, paths, manifests, packages, KeyValues,
config, discovery, planner), `nlctl_crosscheck_gmapack` (`nlctl` against `tools/gmapack/gmapack.py`
on generated archives, damaged and LZMA-wrapped ones included) and `nlctl_e2e_plan` (the whole chain
on gmapack-built packages in a fake Steam library). Fixtures are generated; no test reads a game
install.

After changing the GMA or LZMA reader, repeat the read-only real-data parse:

```powershell
out\build\win64-release\loader\cli\nlctl.exe scan "H:\SteamLibrary\steamapps\workshop\content\4000"
```

On 2026-10-27 all 753 archives parsed (672 plain, 81 LZMA-wrapped; 104,847 entries; 19 without the
optional CRC trailer, 1 with trailing bytes). `nlctl verify <archive>` decodes one archive completely
and checks every CRC and, for LZMA, GMod's footer; see [RESEARCH.md](RESEARCH.md) section 5.

### M1 bootstrap checks

`tools/build.ps1` also runs `nl_proxy_tests` (16 pure/export/forwarding/child-host cases),
`nl_proxy_generated_exports` and `nl_proxy_installer` (synthetic roots only; since ADR 0035 also a
foreign `winmm.dll` kept in `native-loader\original` and put back by `-Uninstall`). Since ADR 0036,
`nl_activation_integration` also checks that every active start hands the runtime short copies equal
to the package's layers, writes a copy changed by hand again, and falls back to the source when a copy
cannot be written. Both configurations
use static CRT. Generate/update committed exports with `python loader/proxy/generate_exports.py`.
Before installation check runtime dependencies with `py -3.12 tools/diag/pe_imports.py
out/build/win64-release/loader/proxy/winmm.dll` on this machine (the Python with `pefile`).

With Steam running and GMod closed:

```powershell
tools\build.ps1 -Config Release
tools\smoke_test.ps1 -Config Release
```

The smoke script performs baseline/enabled/three off-switch map loads and compares two console
tools. Only thumbnail allocation counters and formatting are normalised. Evidence, a machine-readable
summary and original loader/log backups go to `out/smoke/<UTC timestamp>/`; original DLL/PDB, receipt,
disable flag, loader logs and console log are restored even on failure. See
[smoke_test.ps1.md](../tools/smoke_test.ps1.md) for exact side effects and failure behavior.
The script checks actual module absence and complete export resolution in the enabled log.
Antivirus blocking a local build is a test failure requiring review; scripts do not change security
settings or suppress it.

Until the merge into `main` (2026-10-27), M1 was built and tested in its branch worktree
`H:\BACKUP_20260815\Modding\!NVIDIA-RTX-Remix\out\worktrees\m1-bootstrap`. Since then the main
checkout builds the proxy into its own `out\build\<preset>`, which is where `install-loader.ps1` (and
through it `smoke_test.ps1`) takes it from (AGENTS.md rule 9). Chromium helper roles stay inert, and
the real-game smoke check verifies the enabled log's PID against the game process it launched.

## M4 checks and PoC acceptance

`tools/test.ps1` runs 66 Python tests (one existing skip) and 15 CTest entries. Native checks include
120 core cases across the normal/fault groups, 16 proxy cases, 23 installer assertions, a separate
kernelbase W/A/PEB swap-and-restore process, and an automated KERNEL32-only PE import check.
`nl_activation_integration` packages a fake runtime with one static and one delay dependency and
checks 17 scenario groups in synthetic game roots below `out/tmp`; no real game is started by CTest.
It writes status/probe/log evidence and ten unchanged-startup timing samples under `out/m4-synthetic`.

The real PoC uses [poc_activation_check.ps1](../tools/poc_activation_check.ps1.md). Prepare builds
two runtime archives and snapshots the reference root configs without starting a game. Every run
needs its own user approval and explicit `-Launch`. Preview is read-only. The user-approved
`-Multirun` override permits another install to remain open, while a second PoC instance still blocks.
The baseline records System32 d3d9 and mat_dxlevel; subsequent stages cover A, RTX off, B and rollback.
Rendering confirmation is a user observation, separate from a successful preload/status report.

Codex's real evidence is in [M4-report.md](handover/M4-report.md): the copied classic shaderModel=0
layer failed with vanilla shaders; a test-only shaderModel=3 layer reached the map without path
tracing. The checks still open after that were run in Claude's review ([M4-review.md](handover/M4-review.md))
with [poc_session.py](../tools/poc_session.py.md), which needs nobody at the keyboard: it launches the
PoC, waits for the map, takes screenshots through `PrintWindow`, lists the loaded modules, and quits
through a local remote console (`quit` is refused from Lua). With the shaderModel=3 packages A and B:
A deployed and active, a config switch deployed and activated B, `nlctl rollback` brought A back and
the hold kept it at the next start, and RTX off (`remix.enabled: false`) used System32's `d3d9.dll` at
`mat_dxlevel 95`; every run quit normally; uninstall left 2,877 depot files OK. Evidence:
`out/poc-sessions/m4-real-20261028T041725`. Whether `-dxlevel` persists was settled separately
([RESEARCH.md](RESEARCH.md) section 11: it does not).

## Installs

| Install | Path | Use |
|---|---|---|
| PoC | `<SteamLibrary>\steamapps\common\GarrysMod_PoC` | All development and in-game tests |
| Field | `<SteamLibrary>\steamapps\common\GarrysMod` | Only with the user's explicit go-ahead (AGENTS.md rule 1) |
| RTX_c | `<SteamLibrary>\steamapps\common\GarrysMod_RTX_c` | No longer a classic baseline (the user replaced it with this project's implementation on 2026-10-30); leave it untouched |
| x86-64 branch | `<overflow>\nl\gmod\GarrysMod_X64` | Checks of the x86-64 beta; not refreshed |
| ReShade client | gone; make it again with `make_vanilla_copy.py` when a test needs it | A second vanilla copy (2026-10-29) with ReShade 6.8.0 set up for Direct3D 9 in `bin\win64` and two test effects of ours: ReShade compatibility and frame-rate runs ([ADR 0028](decisions/0028-reshade-in-rtx-sessions.md), [RESEARCH.md](RESEARCH.md) section 26) |

### Frame-rate runs

`poc_session.py run --fps 30 --camera <pinned view> --console "engine_no_focus_sleep 0" --console
"fps_max 0"` times every frame in the game. Frame rates are only comparable on a quiet machine: in
round 8 a build and `.gma` packing by another session made ReShade's layer look 35 % slower than it
is, while runs without the layer lost 3 %. So check, before and during each run, that no game of
another install runs and that the processor is idle, and alternate the cases (with, without).
Another session's runs on the PoC share the one GPU too.

### An AMD GPU on this machine

The Ryzen 9 9950X3D has an integrated Radeon. Setting `VK_DRIVER_FILES` to AMD's Vulkan driver
manifest (`C:\WINDOWS\System32\DriverStore\FileRepository\u0200157.inf_amd64_*\B025930\amd-vulkan64.json`)
for the one `poc_session.py run` makes Vulkan, and so Remix, see only that GPU; nothing on the system
changes. DXGI still lists the RTX 5090, so the loader's non-NVIDIA layer stays off. The integrated GPU
loses its device about a minute into the session and the game then hangs (RESEARCH.md section 27):
stop it with a watchdog, the session timeout does not.

### The PoC install

Built on 2026-10-27 from the field install: the 2,877 files that GMod's depots 4001 and 4002 list
for build 26229091 (x86-64 branch), each copied only after its SHA-1 matched Steam's cached manifest.
That makes it byte-identical to a fresh download. Missing on purpose: `garrysmod\cfg\autoexec.cfg`
(a user-config file the field install has customised; GMod runs without it). Added:
`steam_appid.txt` (`4000`), needed to launch a copy Steam does not manage. The copy tool writes it into every copy,
also one made from manifests given by hand, and the session tool and the smoke test write it before a launch when a
copy lacks it: the game writes the file itself only once Steam is initialised, and a copy that never had it stops
at a Steamworks error window (the dev-branch copy, 2026-12-02).

Check that it is still vanilla (everything we deploy is extra, so this stays green until a GMod update):

```powershell
python tools\steam\verify_install.py "H:\SteamLibrary\steamapps\common\GarrysMod_PoC" `
  --manifests-from "H:\SteamLibrary\steamapps\common\GarrysMod"
```

After a GMod update (Steam updates only the field install) the check lists what changed. To rebuild,
delete the PoC folder deliberately, then:

```powershell
python tools\steam\make_vanilla_copy.py "H:\SteamLibrary\steamapps\common\GarrysMod" `
  "H:\SteamLibrary\steamapps\common\GarrysMod_PoC" --report out\poc_copy.json
```

### The PoC follows the public build (2026-12-17)

The user, 2026-12-17: "like the dev catch up, make PoC catch up with the public build of gmod in the future"
([ADR 0422](decisions/0422-the-poc-follows-the-public-build-every-day.md)). Since then the PoC is the public (default) branch's build, refreshed every day at
06:30 by the scheduled task "GMod RTX public branch copy refresh" (`tools\steam\update_branch_copy.py --branch public`,
the dev copy's steamcmd login, under the shared test lock); the section above describes the x86-64 copy it replaced.
The switch: from the x86-64 build of 2026-11-12 to build 27128702 (depot 4001 manifest 5543352901394791871, depot 4002
manifest 7548564378877286248, the field game's build that day); the x86-64 build's files the public build does not
list were removed (9 by the tool against the x86-64 manifests of 2026-12-02, 22 more by hand, each checked against both
builds' lists), then all 2,902 depot files verified. The loader's two DLLs in `bin\win64`, `native-loader`, the
deployed runtime, the Remix configs and the logs stayed. Its record names the build and its manifests:

```powershell
python tools\steam\update_branch_copy.py status --root "<PoC install>"
python tools\steam\verify_install.py "<PoC install>" --manifest "<PoC install>\steamapps\manifests\<depot 4001 manifest>" `
  --manifest "<PoC install>\steamapps\manifests\<depot 4002 manifest>"
```

The game is `<PoC install>\gmod_win64.exe` now (`poc_session.py`, `smoke_test.ps1` and `install-loader.ps1` find it),
started through `wsock32.dll` at `launcher.dll`'s `LauncherMain` (ADR 0308). Checks of the x86-64 branch use its copy
on the overflow drive (`<overflow>\nl\gmod\GarrysMod_X64`, not refreshed). The first RTX start after the switch
(the published package `0.0.0-dev.20261218001514+b6db1972`, loader 1.1.0, gm_construct): the loader at
`launcher_main`, RTX active, the map lights' 137 lights, no Lua error, a normal quit, the PoC put back clean.

### Launching the PoC (Steam must be running)

```powershell
& "<PoC install>\gmod_win64.exe" -game garrysmod -console -windowed -w 1280 -h 720 -condebug
```

Start it with the working directory set to the PoC root (Remix reads its configs from there).
The PoC sees the same Workshop subscriptions as the field install; add `-noworkshop` (and
`-noaddons`) to keep GMod from mounting them during loader tests. The loader's own discovery does not
depend on GMod mounting anything.

## Field test protocol (M7, summary)

1. Snapshot `bin\win64` file list and hashes, root configs, `garrysmod\lua\bin`.
2. Install the bootstrap; launch with RTX off first: the existing DXVK `d3d9.dll` must still load.
3. Enable the runtime package; check the picture on the user's test save.
4. Roll back with `uninstall-loader.ps1`; `verify_install.py` must report the depot files unchanged.

Automated sessions pass `-windowed -w W -h H` and `-noworkshop`. A start from Steam carries only the
player's own launch options, so it differs in two ways. It runs the game's window mode, which crashed
the Remix runtime in exclusive fullscreen until [ADR 0018](decisions/0018-rtx-sessions-in-a-borderless-window.md).
It also mounts the player's subscriptions: a PoC start without `-noworkshop` first extracts every
legacy Workshop item into the PoC's own `garrysmod\cache\workshop` (several GB, over several starts,
[RESEARCH.md](RESEARCH.md) section 18).

For a quick round, `tools\workflow.ps1 -SkipTests -Install <game root>` builds the Release loader,
makes the bundle CI would make, and installs the build into the game ([workflow.ps1](../tools/workflow.ps1.md)).

## Translation completeness and interface behavior

`python tools/companion_i18n.py check` checks both gettext namespaces. Shipping catalogs must contain
every extracted message, with no blank, fuzzy, duplicate, stale, or unreviewed English entries.
`package_fixes.py` uses the same strict build. `--allow-incomplete` is only for translation drafts.

`python tools/check_addon_i18n.py` exercises the native add-on catalogs under LuaJIT: required
languages, key coverage, placeholders, intended unchanged names, Traditional Chinese routing,
Korean Destruction, ambiguous material-label lookup and context-bound language changes.
`test_companion_ui_i18n.py` checks the generated table, metadata phrases, long labels and
server-to-client localized notices. These are in `tools/test.ps1`; LuaJIT tests explicitly skip on
a machine without LuaJIT. The catalog validator's synthetic regression needs only Python.

The runtime's patched `i18n/tools/embed.py` rejects incomplete release catalogs, checks printf
conversions and font coverage, and has `i18n/tools/test_embed.py` regressions. Run its extractor
with `--check` after a source change. Use the PoC for final menu, font and layout checks.

For UI tours, use the project Python 3.12 environment with Pillow and absolute `--allow-local` paths. Protected commands such as `gmod_language` must go through the test console transport, not `RunConsoleCommand` from Lua. Inspect Remix with its window in the foreground; background captures can retain old overlay pixels. A native crash-report prompt may block startup indefinitely; follow the applicable user-consent flow and never enable the automation flag that grants upload permission.

### Native package presentation (loader 0.7.0)

`nl_proxy_tests` includes display-archive CRC/index/metadata and cache/source identity tests. Its
real `filesystem_stdio.dll` fixture exercises A/W open and attribute imports, read-only restrictions,
unrelated files, edited caches, uninstall and traversal refusal. The game-facing acceptance test
uses the PoC at the main menu with Workshop enabled and RTX disabled: confirm no native manifest or
mount warnings, normal mount totals, blue native-package cards and the actual Workshop description.
Inspect `session.json.package_presentation` to prove both archive and menu reads reached the hooks.
A missing expected source marker must leave the ordinary menu untouched and report a note.

The publisher tests mock upload processes. They verify that only the exact reviewed early Steam
presence failure can retry, real API initialization is required, unknown hashes/bytes fail closed,
and a successful ordinary publish does not use the fallback. Tests never upload to Workshop.

### Native map glass

Tests of the retired add-on, Glass-Rewrite-Remix (not shipped since G1: the package's glass is `nlglass`,
[ADR 0070](decisions/0070-glass-overhaul.md)).

`tools/tests/test_glass_map.py` runs that add-on's geometry, map-break controller and packet
writer under LuaJIT using generated physics fixtures. It checks fracture count and volume for thin,
horizontal and rotated panes, invalid shapes, native event ordering and return values, duplicate
breaks, unrelated entities, ordinary removal, cleanup cancellation, the debris budget, and bounded
late-join packets. It never launches a game or needs a GPU.

PoC acceptance uses the installed Modern House map: compare the baseline, damage a native pane,
check valid independent fragments and client meshes, wait for settled persistent debris, exercise
scripted breaks, resync a full pile, and clean up/rebreak. Read only that session's console log.
The RTX run uses a fresh process-only DXVK_LOG_PATH under repository out/ for its logs and crash
cache; it does not set the flag that grants automatic upload consent or edit Remix user.conf.

### Loose broken glass (R5, ADR 0061)

Tests of the retired add-on (not shipped since G1).

`test_glass_map.py` also runs the real `procedural_shard.lua` (converted from GLua by the runner's
`glua_to_lua`, with `world_functions.lua`), the debris registry `glass_debris.lua` and the map
controller over a mocked entity system whose VPhysics builds each convex hull from the points the
entity passes, with timers on a mocked clock. Eight scenarios, each reported on its own: map debris
and the add-on's fragments are moving `COLLISION_GROUP_WEAPON` physics (`DEBRIS` with
`rtx_glass_expensive_shards 0`) that bullets push; map debris breaks again for two or more generations
until only dust is left and no placeholder remains; fragments count in the 256-piece budget, oldest
first; 450 units/s and another loose piece leave a piece whole, 700 units/s breaks it;
`rtx_glass_debris_lifetime` (archived, replicated, default 120) fades pieces within a second of their
time, younger fragments keep theirs, 0 keeps pieces for an hour; and the client's `Draw` shrinks an
expired piece by its transform without building or freeing a mesh. Against the add-on before ADR 0061
the map section's new collision-group check fails, and with it skipped all eight scenarios fail. In
game: [`tools/qa/glass_debris_probe.lua`](../tools/qa/glass_debris_probe.lua.md) breaks a modern_house
window, reads the pieces' collision group, shoots the pile (pieces move or break) and waits out a 6 s
lifetime (no piece left). Not scripted: punting and picking up debris, players and NPCs passing
through while props collide, an explosion in a full pile, a second player on a listen server.

### The night sky on a map whose add-on sets the sky (R5)

[`tools/qa/night_sky_probe.lua`](../tools/qa/night_sky_probe.lua.md) on modern_house in the field
install, in the map's first minute (Modern House RTX re-applies its settings at 23, 43 and 63 s): a
clear midnight, ten views of the sky from a place under open sky. Pass: every view a night sky, no
daylight, no haze with a straight edge. `test_companion_sky.py` checks that the player's sky comes
back in the same tick when Modern House RTX's `ApplySettings` runs.

### Hotloader shader-family routing

`tools/tests/test_hotloader_depth.py` runs the actual shipped builders and DrawCarrier under LuaJIT,
with no game/GPU. The Remix fixture rejects DepthWrite creation and Source depth submissions; the
Source fixture checks delayed texture recovery and the unchanged alpha/cull/depth behavior.
Both verify native initialization before cached backend detection and preserved draw state.

The PoC acceptance probe loads the specific reported asset from the existing cache, records shader
requests and actual draws, checks both depth-view flags from a render hook, and inspects its own
console and screenshots. No user model is copied into the repository or release. Use a fresh
process-only DXVK_LOG_PATH for the RTX test, leaving upload permissions and user.conf unchanged.

### Remix settings persistence

`tools/tests/test_remix_settings.py` runs seven Lua lifecycle scenarios: fresh controls, archived
legacy zeros, explicit startup replay, deliberate zero edits, native Save followed by restart,
invalid values, and clearing overrides. Repeated panel construction and programmatic synchronization
must send no values. The existing sky tests cover actually applied fog ownership.

Runtime patch 0008 extends test_option_layer_export in its dedicated _CompUnitTest_x64 build. It
locks the destination against replacement, verifies failed Save leaves the original and unsaved
state intact, unlocks and retries, checks zero and unknown-key round trips, denies reads during
Reload, and proves live edits survive that failure. Missing directories fail cleanly and no staging
files remain. Do not run runtime unit tests from the game build directory.

PoC acceptance builds the real DForm/DNumSlider controls with the existing archived zeros, captures
Remix API writes while opening and reopening them, exercises an explicit zero and startup replay,
and checks another launch without replay. Snapshot client.vdf/server.vdf along with the usual
bootstrap/config/video settings. Hash user.conf without editing it. Keep only own-session logs.

### Welcome privacy and toolgun screen

The dedicated runtime option-layer export suite also tests explicit diagnostic policy migration,
unique archival of legacy SDK state, saved opt-in/opt-out across restart, failed-write rollback,
stale SDK consent and the twelve-second timer including interaction and reopening. Use disposable
LOCALAPPDATA and DXVK_LOG_PATH directories for live acceptance. Do not grant reporting consent or
use the automation environment switch that does so implicitly. Confirm unattended timeout, an
interaction lasting beyond twelve seconds, permanent dismissal and a restart with both grants off.

`tools/tests/test_toolgun_screen.py` runs the shipped module under LuaJIT. It covers live texture
replacement, inverse-bind skinning including bone zero, viewmodel FOV, third-person/auxiliary view
exclusion, stale frames, render-target allocation and retry, resize and exception cleanup. Live
comparison uses native resolution, DLSS, and DLSS with frame generation, with the redraw off/on.
Record the resolved backend enable flag rather than inferring activation from the dropdown alone.

### Layered model materials and outline shells

`tools/tests/test_model_layers.py` runs the shipped outline module under LuaJIT. Cases cover
late hashes without revision changes, ordinary-image collisions, source suffixes, skin/submaterial
changes, clientside entities, native-registry and proxy bindings, toggles and retries. The native
test_model_layers suite verifies owned controls are NoSave/derived and invalidate cached draws.

Native shader builds compile and validate every ray-query and any-hit variant. Live acceptance
uses the three user-specified cached model archives in separate fresh processes: capture the
first spawn, two seconds and fourteen seconds with micromaps off, then test normal micromaps and
GBuffer ray modes. Sequential actors at one position can retain old cached meshes briefly and
are not a valid cold-spawn comparison. Raw albedo and interaction views distinguish geometry
selection from lighting. Ganyu has two skins; Lynette and March 7th expose one in the current cache.
Exercise Ganyu's outline skin, suppression off/on and return to the transparent skin. A separate
stock-model fixture verifies front-culled outline suppression and retained body/ground shadows.

### R4 companion review: outline work per frame, player shadow, glass resync

`test_model_layers.py` also runs the separate opt-in shell rule (`nativeloader_ignore_outline_shells`,
[ADR 0059](decisions/0059-outline-shell-rule-opt-in.md)), map textures named `*_outline` (never
hidden; the cached-material registry is not scanned), 2001 entities with bounded engine and hash
calls per frame, a missing or changed hash revision, removed entities and the growing delay after a
refused write. `test_remix_settings.py` loads the menu with the RTX fixes' real `rtx_pseudoplayer`
default (1) and checks that map start never writes the player shadow unless startup replay is on.
`test_glass_map.py` paces a 256-shard late join at one batch of at most 16,000 bytes per tick and
checks the resync rate limit and the single-shard cap; `test_player_body.py` covers a slot without a
private copy, draw-time reuse and the shared-material backoff. In game (not run in R4): after a
late join on a map with many broken windows, every pane's debris is visible within a few seconds
and the console shows no reliable-buffer overflow.

## R6 T1 loader layers

`loader/tests/test_activate.cpp` checks that the non-NVIDIA Remix layer precedes the package's
short DXVK copies, including long payload paths and packages with no DXVK layers. The synthetic
proxy activation integration checks the same order without starting Garry's Mod.

### R6 T1 tier and diagnostic checks

- `test_performance.cpp`: all 15 required GPU/no-NVIDIA examples plus class/laptop/name-boundary
  cases, inclusive byte-exact 8.5/12.5 GiB thresholds, multi-adapter maximum, config overrides and I2.
- `test_activate.cpp`: all high/medium/low/auto x off/next_start/always x NVIDIA/non-NVIDIA lists,
  package tier records, old-package low fallback and medium omission, config notes and diagnostics
  disable behavior. Default combined lists stay below the runtime's 259-character budget.
- `test_gpu_diagnostics.cpp`: read-only probe, unchanged preparation, next_start once and explicit
  re-arm, empty interrupted marker, concurrent claims, blocked paths and byte-identical config.
- `test_config.cpp`, `test_status.cpp`: new config schema keys, recoverable invalid tier values,
  strict dump modes, I2 and notes in JSON/bootstrap log.
- Proxy presentation tests check tier data/localized-row embedding; the existing seven-language
  catalog and Node menu checks cover label completeness and text-only rendering.
- `nl_activation_integration`: a generated fake runtime/package checks diagnostic layer contents
  and order, the absolute created dump folder/environment at host entry, next_start once, re-arm,
  read-only preview, always/off, config preservation, tier fallback and generated package tiers.
  It launches only the synthetic host under this worktree's out, never Garry's Mod.

Run `tools/test.ps1 -Config Release`. On machines where PowerShell's script policy blocks direct
invocation, a process-only `powershell -NoProfile -ExecutionPolicy Bypass -File tools/test.ps1
-Config Release` runs the same suite without changing the machine's policy.

Integration still needs a real session by the project manager: force low/medium, confirm the
selected tier file precedes classic defaults in remix-dxvk.log and that its effective RtxOption
values (lowMemoryGpu, OMM cap, skyProbeSide, froxel scale, terrain resolution) match. Compare high
against the existing classic look. On a non-NVIDIA GPU check Auto (graphicsPreset 5). With
next_start, check `Aftermath enabled` and the requested crash-state option in startup config;
confirm the following start omits diagnostics. A real GPU fault/dump was not induced by T1.

### R6 T1 validation result (2026-10-31)

Final `tools/test.ps1 -Config Release` run: native build and all 23 CTests passed, including
26 synthetic activation scenario groups, the tier/config/state unit cases and KERNEL32 imports.
The Python gmapack group passed (28 tests, one skipped) and steam group passed (25 tests, one
skipped). The tools group ran 280 tests: its only failures were the 21 existing
`test_field_snapshot.FieldSnapshotTests` cases, all in setUp at `tools/tests/test_field_snapshot.py:136`:
`reg add HKCU\Software\NativeLoaderTest_<random> ...` returned 1, `ERROR: Access is denied.`
A single-case diagnostic rerun captured that exact stderr. No tests were skipped or weakened to
hide this sandbox restriction; the project manager must run the complete gate with fixture-key
access before integration. The two documented skips belong to the existing Python suite.

Direct script invocation needed a process-only PowerShell ExecutionPolicy Bypass. Git-reading
Python tests used GIT_CONFIG_GLOBAL pointing to this worktree's `out/r6-t1/test.gitconfig`, with
only this worktree in safe.directory; no user/global Git file or permissions were changed.
The shipped config remains its original minimal allowlist: the optional new values default to
auto/off in nl_core, so existing installs need no config rewrite. No tools script changed.

Evidence: `out/r6-t1/release-tests-final.log`, `registry-blocker.log`, CTest's
`out/build/win64-release/Testing/Temporary/LastTest.log`, and `out/m4-synthetic/release-*`.
The Node harness variant under `out/r6-t1/menu-tier-harness.js` also passed, explicitly rendering
the low/fallback line in all seven languages with the real menu script/catalog. No real Garry's
Mod launch, field-install write, runtime payload import, software install or public action occurred.

### R6 T4: runtime memory diagnostics

Patch 0015 registers `test_memory_diagnostics` in the runtime's `unit_tests` target. Use its
dedicated `_CompUnitTest_x64` build, as described by the fork's `.agents/skills/run-unit-tests`.
The test needs no GPU: it checks first/one-minute warning timing, independent and pending suppressed counts,
cut/present deduplication, a five-minute deadline unaffected by cuts, all heap/category fields,
64-bit byte precision, heap locality and device-local driver totals, nonzero free-VRAM/previous-budget/
use/hard-limit/soft-limit warning values, identical marker/log timestamps and escaped reasons,
per-process temporary files, replacement of an earlier crash marker, bounded sharing retries,
temporary-file cleanup and preservation on write/replacement failure. It clears a stale
`memory-fixture` at startup, including files left by an interrupted test.
Patch 0015 also records the five previously omitted unit sources (GPU profile, GPU overrides,
hot reload, dynamic options and particle schema) and the medium API app from the user's staged fork
index. All six build without source guards; the five unit tests are registered in the 27-test suite.
The medium API app is a separate GPU rendering executable, not a registered CPU unit test.

For the runtime build, apply all fifteen patches and run
`runtime\build_runtime.ps1 -Fork <own clone> -Worktree <verified tree>`. `-Verify` checks the tree
and SDK/submodule identities without building. T4 uses only preinstalled SDKs; APIC downloads are
disabled and an offline resolver validates local Packman package/link identities before every
dependency step. Run `python tools\inputs.py verify --part runtime --deep`,
`python tools\build_package.py --require-nlctl` and `tools\test.ps1 -Config Release` after import.
The build wrapper rejects a missing/empty build directory (no `meson-private/coredata.dat`) and
saved configurations with Debug build type, Debug DLL CRT or APIC downloads enabled, before any
setup/compile/import. The review exercised all five rejection cases and verified unchanged hashes
for `base.json`, `packages/runtime/files.json` and the packaged DLL. First-time source setup is
configure-only through `python -m mesonbuild.mesonmain setup` after `Enter-VsDevEnv`, without the
fork helper's separate vswhere/PATH lookup; the two shader passes run once through the common build path.

The project manager's later authorized PoC acceptance (not performed by T4):

1. At a map/camera cut, find one `[RTX Memory]` JSON line with `event:"camera_cut"`, the current
   frame, every driver heap's budget/use and `device_local` flag, device-local `driver` budget/use,
   and DXVK's device-local totals/eight categories. Cut samples describe the outgoing scene before
   its delayed teardown. Compare
   nearby values with `rtx_vram_stats`; they are sampled at different instants. Stay on the map for
   five minutes after device creation and find `event:"periodic"` even if intervening cuts occurred.
2. Under repeated OMM pressure, each warning kind logs immediately and then at most once every
   sixty seconds, including `suppressed repeats: N`. A cut that recreates OMM must not reset its
   limit. Counts are emitted with the next eligible occurrence, not on an idle timer. A budget-drop
   line includes free VRAM, the previous budget, OMM use and the hard/soft free-VRAM thresholds in
   bytes; those values are captured before free VRAM is invalidated. A loss snapshot includes pending
   `omm_suppressed` counts.
3. In a development build only, arm the crash hotkeys with process-local
   `RTX_ENABLE_CRASH_HOTKEY=1` (or the Development tab), then Ctrl+Shift+Alt+G invokes the runtime's
   GPU-crash shader. This ends the process. Check for `[RTX Memory]` with `event:"device_lost"`
   before the GPU crash-state recorder, either Aftermath wait and Sentry handling, and a complete
   schema-1 `last_gpu_crash.json` beside the runtime log, with identical UTC time, memory fields and
   optional escaped queue `reason`. The bridge is notified before diagnostics; the log is attempted
   before the marker write and its short file-replacement retries.
   The default folder is `rtx-remix/logs`; a process-local
   `DXVK_LOG_PATH` relocates both. Repeat with an unwritable marker path: the original exit behavior
   must remain. No Remix `user.conf` edit is needed.

These diagnostics do not determine the cause of a GPU fault. Aftermath tests and real device-loss
handling still need a game session; the CPU test covers serialization and best-effort file writes.

T4's initial dedicated unit build passed 22/22 tests; the review build passes 27/27 after restoring
the five omitted unit tests. Its unit install helper mishandles `!` in paths;
stage `d3d9.dll` and the two compiled USD plugins/resources into the unit test directory using
literal-path PowerShell copies instead of the affected batch helpers. The runtime rebuild and
`-Verify` pass, input verification reports zero problems, and the 1,008-file combined GMA passes
the worktree's `nlctl` checks. Build identities and exact import commands are in
[runtime/README.md](../runtime/README.md#r6-t4-rebuild-2026-10-31).

Before this review fix, `tools\test.ps1 -Config Release` was run both at the unchanged `7759c43`
checkout and after T4.
Both runs pass repository conventions, 333 Python tests (two skips), and 22 of 23 CTests, with the
same sole failure: `nl_render_guard_tests`, `test_early.cpp:198`, calls `last_write_time` on its
260-character generated cache path without an extended-length path. Copying the unchanged guard
test executable to `out/tmp/nl_render_guard_tests.exe` passes all 22 guard cases. T4 leaves
`loader/` unchanged. Receipts: `out/tmp/release-baseline.log`, `release-final.log` and
`guard-short-path.log`.

### R6 T5 fixes memory-limit compatibility

The GPL source bundle's
[`test_memory_limits.py`](../packages/fixes/licenses/oversized-skinning/memory-limits/tests/test_memory_limits.py.md)
compiles the actual production method and Lua wrapper bodies in a fake SDK harness. Run from a
VS 2022 x64 developer shell, with TEMP/TMP below this worktree's `out/tmp`:

```powershell
python packages/fixes/licenses/oversized-skinning/memory-limits/tests/test_memory_limits.py --out out/tmp/memory-limits-test
```

It checks 8,000 concurrent calls, an absent runtime, the retained Lua `true` result, both invalid
argument cases, a single explanatory log and zero configuration writes. It rejects a module-open
call or unsupported key strings in the resource source. The native branch's existing
`oversized_skinning_test.cpp` also passes C++17 `/W4 /WX`, with assertions enabled. Build both
the base and changed module using the recorded projects and dependencies; compare PE architecture,
imports/exports and unsupported-option strings, then `inputs.py verify --part fixes --deep`.
See [source and rebuild pins](../packages/fixes/licenses/oversized-skinning/memory-limits/Source.md).

Integration acceptance (not run by T5): enter maps repeatedly and confirm no
`rtx.resourceLimits` rejection in `remix-dxvk.log`. Explicitly call
`RemixResource.SetMemoryLimits(256, 1024)` twice: both return `true`, one compatibility notice
appears per loaded module lifetime, and no limit-setting API writes occur. No game is launched by
the offline checks.

### R6 T5 ToPBR compression

The [conversion record](../packages/fixes/licenses/topbr-bc7/conversion.json) pins the encoder,
its arguments and every original/converted DDS hash. The offline audit checks all 83 files:
DXGI 98 (BC7_UNORM, linear), single 2D image, unchanged name/dimensions/mip count, exact block
payload size, and successful independent Pillow decoding of all 816 mip levels. Compare the
decoded raw channels against the pre-conversion aggregate commit in that record; RGB errors
are measured in 8-bit units, and alpha must match. All 113 USD references resolve to the same
83 raw normal/roughness files. The [package notes](../packages/fixes/licenses/topbr-bc7/README.md)
record measured errors and the before/after sizes; local evidence is in `out/topbr-bc7`.

```powershell
python tools/inputs.py verify --part fixes --deep
tools/test.ps1 -Config Release
python tools/build_package.py --require-nlctl
```

Integration acceptance (not run by T5): compare Construct brick/concrete/water, arms and
weapons, and Kleiner in matched lighting and camera positions, near and distant. Their normal
direction, seams and roughness should retain the preceding look. BC7 is lossy; matching metadata
and low decoded-channel error do not replace this renderer check.

T5's 2026-10-31 package build with `--require-nlctl --json` passes: the combined GMA is
1,730,986,849 bytes with 1,017 payload files. A separate archive read matches all 83 texture
hashes to the conversion record, the native DLL hash to its build pins, and `materials.usda`
byte-for-byte to the unchanged input. Receipt and logs are under this task's `out/dist` and
`out/tmp/t5-package-build.log`; nothing was uploaded or installed.

`tools/test.ps1 -Config Release` also passes on 2026-10-31: 23 CTests and 333 Python tests
(2 skips), plus repo conventions. The native compatibility harness and unchanged oversized-
skinning test pass separately; `inputs.py verify --part fixes --deep` reports zero problems.
The full Release log is `out/tmp/t5-release-tests.log` in this task's worktree.

### R6 T1 review regressions (2026-10-31)

The independent-review fix pass adds these checks, superseding the initial pass's strict dump-mode
and manual-only rearm descriptions above:

- `loader/proxy/tests/test_runtime.cpp` links the real activation implementation and loads the
  existing fake runtime. A directory and a read-only stale file at tier.conf both preserve active
  RTX, omit the tier from the effective list/environment, clear I2's layer, report the failure and
  generate a menu with no tier. A blocked marker reset preserves RTX and the blocker with a note.
  These tests supply no GPU reader, so unknown-GPU overrides and write failures run on every host.
- `test_config.cpp` accepts invalid dump strings/types as off with a note. `test_activate.cpp`
  checks empty/missing GPU readers, source config for overrides, stale-tier removal including a
  user duplicate, malformed UTF-16 descriptions retaining vendor/VRAM, and combined package/tier/
  diagnostic/user DXVK lists at exactly 259 and 260 characters. The new loader layers add 67.
- `test_performance.cpp` includes RTX 5090 D, GTX 1080 Ti and RTX A2000 Laptop GPU; the professional
  laptop case proves an unrecognized class does not get the consumer Laptop adjustment.
- `test_gpu_diagnostics.cpp` exercises marker reset and re-consumption without config writes,
  no writes for an absent marker, and preservation of a directory at the marker path.
- `test_presentation.cpp` checks listed layers, empty/classic layers, inactive plans and the ADR
  0056 recipe refusal, including the -insecure exception. The real Node menu harness checks all
  seven languages with a tier, without its layer and without its adapter description.
- Synthetic `nl_activation_integration` verifies off-mode rearm followed by a single new capture,
  invalid diagnostics preserving activation, and a leftover low/medium tier.conf omitted from
  both layers.dxvk and DXVK_CONFIG_FILE on the following high run.

Fix-pass validation: `powershell -NoProfile -ExecutionPolicy Bypass -File tools/test.ps1 -Config
Release` exited 0, with repository conventions, 23/23 CTests and all three Python groups passing:
gmapack 28 tests (one skip), steam 25 (one skip), tools 280 (no skips). Native cases include 223
non-fault core cases, 34 proxy cases, 22 guard cases and 26 synthetic activation scenario groups.
The initial pass's HKCU fixture restriction did not recur with this run's full user access.

The reported long-path guard failure did not reproduce: the pre-rebuild baseline guard executable
and the final Release CTest each passed 22/22 cases in the original build path. The identical final
executable (SHA-256 compared) also passed 22/22 after copying it to `out/g/nl_render_guard_tests.exe`;
its fixture root stays under this worktree's out and the executable path is 37 characters shorter.
No guard code, fixtures or test exclusions were changed. The shorter-path check is:

```powershell
New-Item -ItemType Directory -Force out/g | Out-Null
Copy-Item out/build/win64-release/loader/guard/tests/nl_render_guard_tests.exe out/g/
& out/g/nl_render_guard_tests.exe
```

Evidence is `out/r6-t1-fix/release-tests.log`, `guard-baseline-long.log`, `guard-short.log` and
`guard-paths.json`, plus CTest's `out/build/win64-release/Testing/Temporary/LastTest.log` and
`out/m4-synthetic/release-68168-20261031T160751`. Only synthetic hosts/fake DLLs ran. Real Remix
effective options, actual GPU fault capture/upload and in-game behavior remain for the project
manager; this pass never launched Garry's Mod or touched the field/PoC installs, Steam files or
any player's user.conf, and performed no push, merge, tag or publication.

The review fix passes all 27 runtime unit tests and all six recovered sources compile without
guards. Five rejected build configurations leave the runtime inputs unchanged; the verified
Release rebuild imports only `d3d9.dll` (the two USD plugin hashes are unchanged), and the 1,008-file
GMA passes `--require-nlctl`. The user's fork index hash and staged/working status remain unchanged.

`tools\test.ps1 -Config Release` now passes repository conventions, all 23 CTests and 333 Python
tests (two skips) using a session-local `ctest` wrapper for the known guard-path limitation. It
copies the unchanged guard executable to `out/tmp/nl_render_guard_tests.exe`, verifies identical
SHA-256, temporarily points that one generated CTest command at the copy, executes every registered
test, and restores the generated command in `finally`. No loader or test source is changed. The
plain long-path guard defect remains outside T4's allowed paths. A whole-worktree `subst` alias
was unsuitable: `QueryFullProcessImageNameW` returns the real `H:` image path, so the deployment
test's running-process comparison fails against an `R:` target. The alias was removed and the
final suite ran under the real path. Receipts and the local wrapper are in `out/tmp`, prefixed
`runtime-review-`: `release-tests.log`, `release-tests-drive-alias.log`, `test-short-guard.ps1`,
`build-guards.log`, `unit-tests.log`, `inputs-verify.log`, `package-build.log` and `fork-unchanged.log`.
The standalone medium API GPU app and an actual game/device-loss trigger were not launched.

The second review configured `out/tmp/runtime-review2-setup` offline with the wrapper's direct
Python/Meson setup command, without compiling runtime targets. All 95 saved build options match
`_CompRelease_x64`; the scratch folder was then removed. The comparison receipt retains the
Release/Ninja/optimization/CRT/Tracy/shim/APIC values and Meson's three compiler-probe objects
(`out/tmp/runtime-review2-setup-comparison.json`). The focused diagnostics test also exercises a
locked destination: two 10 ms replacement retries preserve the old marker, remove this process's
temporary file and leave a foreign process's temporary file intact.

The second-review rebuild uses `remix-main+024a9866` and passes all 27 runtime unit tests, including
the stale-fixture rerun. The existing config-save test's symbolic-link subcase is skipped by Windows
error 1314 (the process lacks that privilege); the other subcases pass. Runtime source verification,
deep input verification (zero problems), and the 1,008-file package's `--require-nlctl` check pass.
Only `d3d9.dll` was imported; the two USD plugin hashes and the six recorded test-source blobs are
unchanged. Second-review receipts use the `out/tmp/runtime-review2-` prefix; `unit-summary.json`
retains only names, results, exit codes and timings.

Second-review repository validation also passes `tools\test.ps1 -Config Release`: conventions,
all 23 CTests and 333 Python tests (two skips). It uses the same session-local CTest wrapper for
the known guard-cache path limitation; the copy's hash matches and the generated CTest command
is restored afterward. No loader/test source changed. `runtime-review2-release-summary.json`
records those checks beside `runtime-review2-release-tests.log` and the local wrapper.

## C-16: scene-adaptive emission

Task C16-A implements [ADR 0067](decisions/0067-scene-adaptive-emission.md) as runtime patch 0016.
The isolated source is `8a5df5d8ef2e4529f20f7c07c195cb6dc3588afe`; its Release DLL is
`remix-main+8a5df5d8`, 396,802,048 bytes, SHA-256
`9906eec639b8768baf468daebb2f281c45f04754eaaf6cd60c0c5f7c883cc543`.
The build and exact import commands are in [runtime/README.md](../runtime/README.md#c-16-rebuild-2026-10-31).

The dedicated `_CompUnitTest_x64` build passes **28/28 runtime unit tests**, including the new
`test_adaptive_emission`. It tests absent/authored USD inputs, default zero and 0..65504 clamping,
CPU material identities, 64-byte GPU record size, half-float round trips with emission on/off,
four subsurface indices including the invalid sentinel, unchanged preceding fields and restored
DLSS RGB/alpha. Formula coverage includes feature off, input zero, fixed intensity zero, scale
zero, both clamps, fallback and fallback clamping, inverted clamp bounds, approximate settled
display brightness below the exposure cap and fading at the cap. The option documentation test
passes after regenerating its five new option rows. Final receipts are
`out/tmp/c16-unit-final-build.log` and `out/tmp/c16-unit-tests-final.log`.
The existing config-save test's symbolic-link subcase is skipped by Windows error 1314; its other
subcases pass. `out/tmp/c16-validation-summary.json` keeps test names/results/timings without
Meson's inherited environment dump.

The configured Release/Ninja build retains optimization 3 and the release DLL CRT, Tracy/shim off
and `download_apics=false`; the wrapper performs both passes and imports one changed runtime file.
No SDK or source downloads were needed. The prepared R6 tree was copied, including its configured
builds, and only the local copy was changed. Relocating its Meson state was insufficient alone:
694 shader dependency files per configuration also pointed at the old tree. The stale attempt was
stopped before import. The real shader compile then exposed an unnecessary compatibility-header
include/name collision; the final shared helper needs no such include. Failed attempts imported
nothing. Final receipts use `c16-runtime-build.log`, `c16-verify-final.log` and
`c16-shader-relocation.json` under `out/tmp`.

Disassembled auto-exposure SPIR-V exposes the new output at binding 4 with stride 8; an opaque
G-buffer variant exposes both new raytracing constants. Both newly compiled binaries appear
byte-for-byte in the final DLL (`out/tmp/c16-embedded-shaders.json`), guarding against stale shader
embedding. The fixes part's one MDL declaration was reimported as plain text, preserving its
existing CRLF bytes outside the nine added lines. No other fixes asset changed.

### Project manager GPU acceptance (not run by C16-A)

- With Robin's opted-in pack, use fixed eye-white/cheek patches in the bright outdoor, dim interior
  and night scenes from the [C-16 plan](handover/C16-plan.md): ratio about 0.85..1.05 after settling;
  dark eye white must not exceed the cheek. Compare captures with identical cameras/settings.
- Correlate `[RTX Adaptive Emission]` with those captures: source/sample frame and age, raw
  `adapted_yf`, paired `exposure`, effective `luminance`, `scale` and `enabled`. A camera-cut record
  intentionally describes the delayed sample used for that frame; allow exposure to settle too.
  Check a five-minute interval record and disabled-auto-exposure fallback.
- A material with no input or input zero retains fixed emission; feature off restores the fixed
  fallback even with a positive input. Check zero fixed intensity plus positive adaptive input,
  `enable_emission=false`, an emissive-blend material, Source eyes, decals and an SSS material with
  adaptive emission. DLSS control masks must retain their prior RGB and alpha 1.
- With auto exposure off, confirm fallback 0.18 by default and both clamp overrides. At the exposure
  cap confirm emission fades with the logged scene Yf. Tune the default scale/clamps using that
  evidence; the raw geometric mean is distinct from temporally smoothed exposure during cuts.

C16-A never launches Garry's Mod, changes the user's fork, an install, Steam files/settings or a
user configuration, or publishes anything. Actual GPU readback timing, cut/interval log sampling
and visual brightness acceptance remain with Claude.

### Project manager GPU acceptance (2026-10-31, Claude, PoC)

The integration branch `c16-int` (C16-A and C16-B merged) built into the PoC: runtime
`remix-main+8a5df5d8`, Robin's pack copied as the test mod `c16_robin` (it sorts before `pbr_robin`,
so its materials win). [`eye_white_probe.lua`](../tools/qa/eye_white_probe.lua.md) on gm_construct,
the player placed on one spawn point so every run frames Robin in the same pose and light,
1920x1080, then [`eye_white_patches.py`](../tools/qa/eye_white_patches.py.md) (the eye white's linear
luminance over the cheek's). "Fixed" is the same runtime with `rtx.adaptiveEmission.enable = False`
in a temporary root `rtx.conf`, removed after each run.

| run | noon | golden hour | dusk | night |
|---|---|---|---|---|
| `A-fixed-r1` (fixed 0.6) | 0.69 | 0.52 | 0.88 | 46.4 |
| `B-adaptive-r1` (input 3.33, the provisional `1/0.18`) | 0.62 | 0.61 | 0.48 | 0.31 |
| `B-adaptive-p4` (input 3.33, `rtx.adaptiveEmission.scale = 4`) | 0.94 | 1.28 | 0.73 | 0.64 |
| `B-adaptive-v15` (input 15, ratio 25: the shipped default) | 0.98 | 1.38 | 0.77 | 0.70 |

The interior, a lamp-lit room of the building east of the spawn (the player placed on
(1227, -1669, -144) at angles (50, 45, 0), `NL_EYE_CONDITIONS` noon and night, boxes for that pose:
`--patch sclera_ur=822,490,834,500 --patch sclera_lo=745,588,775,597 --patch skin=850,600,875,618`):
fixed 0.79 by day and 0.84 at night (`A-fixed-room`), input 15 1.04 and 1.04 (`B-adaptive-room`). The
lamps make day and night alike, and the room is not dark enough for the fixed glow.

- Result against the plan's acceptance: the night glow is gone and the eye white stays below the
  cheek in the dark (0.70; fixed 46); the interior is inside the band (1.04). Outdoors by day the
  band is 0.77-1.38, not 0.85-1.05: the emission
  follows the frame's average light while the cheek follows its own, so shade on the face (golden
  hour) lifts the ratio and a low sun on the cheek (dusk) lowers it. Why one ratio cannot close that,
  and why 25: [ADR 0069](decisions/0069-tuned-adaptive-eye-emission.md).
- The runtime log's `[RTX Adaptive Emission]` lines: an `interval` record at start-up with
  `source=fallback` (no readback yet), then `camera_cut` records with `source=auto_exposure`,
  `age_frames=2`, `adapted_yf` 0.00046-0.00069 and `exposure` 16 (night, the cap), `enabled=0` in
  the fixed runs and `enabled=1` in the others. The sky changes inside a run are not cuts, so the log
  has no record per condition.
- Placement matters: runs that started on other spawn points (`B-adaptive-s3`, `B-adaptive-s6`)
  framed Robin differently and lit her differently (half the cheek luminance at night), so they are
  not compared. The probe's `--console` placement reproduced the head position to 0.01 units.
- Not covered: Source eyes, decals, an emissive-blend and an SSS material with the input (no such
  asset on the PoC); auto exposure off. C16-A's unit tests cover the formula, fallback and packing for
  those paths.

Evidence: `out/qa-poc/c16/` (each run's shots, `console.log` and `remix-dxvk.log`; contact sheets
`sheet-fixed-vs-v15.png`, `crops-r1-p4.png`).

### Final offline gates

- `runtime/build_runtime.ps1 -Fork <own source> -Worktree <own source> -Verify` matches all sixteen
  patches, tree `1a6009a44590fe673282b7ceecf759548df646b8`, both submodule settings and both clones;
  the built DLL hash matches the packaged record.
- `python tools/inputs.py verify --part runtime --part fixes --deep` reports zero problems. Input
  index comparison against the branch base confirms only `files/d3d9.dll` and the one MDL changed.
  The DLL adds one 58,495,348-byte xz LFS object; no dependency/plugin binary was reimported.
- `python tools/build_package.py --require-nlctl --json` passes this worktree's validator:
  **1,023 files**, content digest
  `b136a9d079ac48a76b3a9f9a8abbdedd07fda458e9530d9ec29a6766ccfccbce`.
- Plain `tools/test.ps1 -Config Release` passes repository conventions, **24/24 CTests** and
  **376 Python tests (two skips)**. The guard test passes at this worktree's actual path; the R6
  relocation wrapper is unnecessary and was not used. No loader or loader-test source changed.

Receipts: `out/tmp/c16-verify-final.log`, `c16-inputs-verify.log`, `c16-package-build.log`,
`c16-release-tests-plain.log` and `c16-validation-summary.json`.

## G1-B fix pass: offline map probe

`out/build/win64-release/glass/native/nl_glass_import_probe.exe <map.bsp>` opens only the named
file for reading, validates the same 256 MiB bound, and prints considered/clipped/skipped/refused
brushes, displacement triangles, prop metadata, static bodies and parse/build timings. It does not
extract client model collision, write fixtures or start a game. Exit 0 means a usable finished world;
1 means refusal/read failure; 2 means missing argument. CTest never reads an installed map.
Generated regressions cover 62-sided clipping, Jolt-refused brush/prop convexes, ordinary triangle
tags without SURFACE, explicit REMOVE holes and asymmetric displacement indexing.

### G1-B fix-pass checks

Generated native cases now also cover asymmetric displacements with ordinary tags 0/2/6,
Jolt-refused brush and prop convexes, active-only pose queues, safe contact saturation, background
import/finish/step polling and joining at teardown. A separate 4,000-body async probe prints dispatch,
poll and worker timings and measured catch-up limiting. The import probe also prints asynchronous
copy/enqueue, poll and total cooking time without extracting client model collision.

The Lua harness checks changed-ID consumption (including poisoned unused rows), zero worker
requests for an unchanged sleeping world, refused model isolation, bounded queued spawning and
safe deferred removal/impulse, retained old pile chunks through multi-frame rebuilds, failed mesh
build retention/retry, per-frame work limits, affected-chunk wakes and in-flight cleanup. Its optional
`skip perf` arguments run the original/corrected manager against identical mocked physics.
Claude still owns real-map terrain/prop contacts, late-frame behavior during import, pile wake /
expiry / cleanup visibility, and empty/falling/settled Remix frame-time acceptance with thousands
of pieces. No game is started by any of these tests.

### G1-B final import receipt and local gate environment

After moving the owned BSP buffer's release onto the import worker, the final read-only probe
reports the same geometry counts, standalone parse 14.50 ms, Init 1.13 ms, parse/cook/finish
46.60 ms. Async enqueue/copy is 3.79 ms, maximum poll .0069 ms, total preparation 76.12 ms;
Init scratch remains zero. Evidence: `out/g1-native-fix/import-delivery.log`. These timings exclude
Lua's engine VFS read and client prop collision extraction.

The full Release gate's sole initial failure was the existing guard fixture's MAX_PATH limit:
`loader/guard/tests/test_early.cpp:198` uses `std::filesystem::last_write_time` on a long generated
cache path. This worktree uses the already documented local-only CMake output relocation:
`out/g1-native-fix/short-guard-output.cmake`, loaded by the ignored build cache's
`CMAKE_PROJECT_native_loader_INCLUDE`, defers only the guard test output to `${CMAKE_BINARY_DIR}/g`.
No loader/guard source, assertion, registered test, tracked build setting, drive mapping or system
setting changed. With that local setup, `tools/test.ps1 -Config Release` passes 25 CTests and 426
Python tests (373 tools, 28 gmapack, 25 steam; two expected skips). The glass native target has 19
cases and the actual Lua manager/probe harness passes 3,264 assertions. Receipt:
`out/g1-native-fix/test-release-final.log`.

## R7-C: one-way broken-glass interaction (2026-11-01)

`tools/test.ps1 -Config Release` passes 25/25 CTests and 468 Python tests (415 tools, 28 gmapack,
25 steam; two existing skips). The native glass target has 29 cases, ten added to G1's 19, covering
one-way/sleeping/floor contacts, both piece collision layers, contact/blast/bullet/fall damage,
convex area/thickness/minimum size/capacity, snapshot validation, nearest regions, raw binding
tables and offline bounds. There are 68 glass Python cases, including 12 new scene/bullet/manager/
QA harness cases and a real pane-to-bullet-interest regression. Existing deterministic pane tests
remain in the full gate. Receipts: `out/r7-c/test-release-final.log`, CTest `LastTest.log`.

The unmodified baseline reproduces the known guard MAX_PATH fixture failure. This worktree uses
the existing local workaround, `out/r7-c/short-guard-output.cmake`, through the ignored build cache's
`CMAKE_PROJECT_native_loader_INCLUDE`, moving only the guard test executable to the build's `g/`.
Loader sources/tests, registered tests and tracked build settings remain unchanged.

Three interleaved engine-double comparisons retain 2000 moving draws, four settled batches and
500 visible moving draws. Starting/off/on moving means are 0.1857/0.1744/0.1826 ms; settled means
0.0153/0.0127/0.0129 ms. These are CPU doubles, not RTX results. Native 2000-leaf steps measure
0.3126/0.3195 ms off/on; warm 96-mirror/region sync 0.108 ms; ray 0.00102 ms; native can-split plus
replacement 0.0197 ms mean/0.0344 p99. Two maximum-input shapes cost 2.644 ms before engine capture.
Detailed samples, allocations, native baseline checks and limits are in the [report](handover/R7-C-report.md).

Claude runs [the QA add-on](../tools/qa/nlglass_qa/lua/autorun/nlglass_qa.lua.md)'s 19-step `interact`
sequence and on/off, NPC/ragdoll, budget/expiry, fallback and two-client checks. The unchanged field
scene must retain G1 run 10's 25.31/113.22 ms falling and 9.74/16.39 ms settled mean/p99; repeat a
noisy measurement and reject a repeatable slowdown. modern_house map glass must retain its G1
behaviour. No game was launched and no install/package input was changed by R7-C.

## R7-C: fast-body fix pass (2026-11-01)

`r7-glass-fix` passes all 31 native glass cases and 70 glass Python cases. The new regression
feeds actual Lua snapshots into a generated sleeping nine-piece Jolt pile: 650-unit/s crowded
and 3600-unit/s between-discovery crossings, at 60/30 Hz, must move/damage pieces while mirror
targets stay exact. Both fail on the starting implementation; all disabled controls stay inert.
Native cases cover both collision layers, 16-cast/64-transfer caps, leaf movement, teleports and off.

The Release run passes 26/26 CTests and 470 Python tests (417 tools, 28 gmapack, 25 steam; two
existing skips). Its conventions step fails only on three existing links to absent
`docs/handover/R7-A-mmd-alpha.md`. A minimal redirect is prepared under ignored `out` pending
scope clarification; no checks or tracked build settings were relaxed. No guard-path workaround
is needed here. Receipts: `out/r7-glass-fix/test-release.log`, `glass-final.log`, `native-final.log`.
Measured costs, evidence, bounds and Claude's unchanged field/drum QA are in the
[fix report](handover/R7-C-report.md#r7-c-fast-body-fix-pass-r7-glass-fix).

R8-G (2026-11-01) adds native collision-mask/group/melee boundaries and LuaJIT construction/GPU
retirement, exact area/near-camera, 50-pane replay, 60/130-second interest, stock/fist/SWEP and
QA-setting restoration coverage. Release passes 26 CTests (35 native glass cases) and 479 Python
tests, including 79 glass cases; two existing skips remain. Final receipt is
`out/r8-g/test-release-frozen.log`. The repeatable offline command is documented in
[measure_nlglass.py](../tools/qa/measure_nlglass.py.md); real-weapon, default/player-enabled walk and
unchanged field/map acceptance are in [the QA sidecar](../tools/qa/nlglass_qa/lua/autorun/nlglass_qa.lua.md).
The game targets remain unverified on this branch: falling excess ?8.5 ms, p99 ?67 ms, settled
unchanged. See [the report](handover/R8-G-report.md) for measurements and limitations.


## R9-G: shards, immediate drawing and environment

`tools/test.ps1 -Config Release` passes 26 CTests (43 native glass cases) and 515 Python tests
(two existing skips), including 88 glass cases. New coverage checks deterministic seeds/area,
non-axis cuts and one-unit descendants, six-child budgets/original expiry, bounded contacts and
sound rate/distance/switches, water sinking/drag and compound bodies, spawn/sweep/teleport velocity,
worker-safe moving diagnostics, empty/native blast signals, wrapper refresh and local/everyone
clear permissions including remote listen admins. Exact bundled Lua source inventory remains.

Use `tools/qa/measure_nlglass_r9.py` for paired pane/handler/split and feature-on/off environment
costs, and `tools/qa/measure_nlglass.py` for the existing 50-break/warm-render/native guard costs.
Saved baseline Lua/executable are required; outputs/TEMP/TMP stay in this worktree's out. The
replay's added immediate visibility costs about 0.24 ms mean; native buoyancy on 1000 active pieces
costs about 0.129 ms/step. CPU doubles do not prove RTX performance.

The development nlglass_qa add-on supplies r9-latency, r9-velocity, r9-water, r9 and r9-perf modes;
its sidecar describes expected counters and actual menu clicking. Keep native windows engine-owned.
The performance gate remains falling mean <= settled+8.5 ms, p99 <=67 ms, with an actually sleeping
settled baseline, repeated off/on and on two clients. See [the report](handover/R9-G-report.md).

## R10-H: original PMX expressions and NPC map changes

[The regression suite](../tools/tests/test_mmd_morphs.py.md) executes the packaged
Lua matcher, VMD merge, PMX geometry reader and actor gate under LuaJIT. It covers
width/case/truncation and CP932 dangling leads, duplicate original names,
overflow IDs above 32767, preserved manual overrides, reversed suffixes, missing
opposite eye halves, ordinary Source models, generated/malformed PMX, new cache
keys, failed mounts and map precache resets. Only aggregate corpus statistics
and named relations are committed; no model fixtures.

Use [mmd_morph_corpus.py](../tools/mmd_morph_corpus.py.md) against the read-only
corpus for measured standard sides, group/offset synonym evidence and coverage.
Keep generated data under `out/` and import reviewed package inputs through
`tools/inputs.py`. Exact name binding never uses the NFKC audit normalization.

PoC acceptance uses [the session driver](../tools/qa/mmd_hotloader_session.py.md)
and its adjacent server/client Lua probes. Acquire the main checkout's shared
`out/r10/poc.lock` exclusively as R10-H before deploying or launching. If owned
by R10-E, retry once per minute; only an older-than-90-minute lock with no PoC
game can be taken over. Every session uses `-multirun` via `poc_session.py`.

- On gm_construct, spawn an imported ragdoll then an NPC; use the stock NPC tab
  entry and the hotloader factory. Switch to gm_flatgrass and back, repeating
  both paths; repeat a fresh launch directly on gm_flatgrass and on a listen
  server (`--players 2`). Check the spawned model, attachment, server precache
  and exact console errors, rather than just whether a command was sent.
- Build/play the generated 笑い, ウィンク and まばたき motions on Guinaifen and
  Robin through the actual motion builder/sampler. The server probe records
  every tick and pauses at frame 30; the client probe frames the face. Confirm
  exact PMX targets/weights plus both/left/both visual closures. Capture the
  manual mapping window too: original PMX names must identify every target.
- Copy evidence into this worktree's `out/r10`, quit normally, restore the
  Workshop-only loader configuration and release the lock. Leave field/Steam
  files, user.conf and R10-E's worktree untouched. Distinguish an unreproduced
  field symptom from a guarded readiness defect or a runtime crash.

Current outcomes and evidence paths are in [R10-H-report.md](handover/R10-H-report.md).

## R11-A automatic PBR

Run the Release gate and the packaged ToPBR Lua harness (`tools/tests/test_topbr.py`). Native
production-code regressions, fixture generation, dependency pins and source reconstruction are in
`packages/fixes/licenses/oversized-skinning/autopbr/Source.md`; build only the recorded x64 fixes
project, with scratch under out. Do not regenerate the whole fixes input part.

For PoC acceptance, acquire `out/r10/poc.lock` exclusively, preserve its loader config, and use
`poc_session.py` with `-multirun`. Source views: Construct, Flatgrass and a non-intro HL2 map. Record
wall-clock PostRender intervals during conversion as well as settled off/on/off windows. The
trainstation introduction and out-of-map cameras are not useful performance acceptance views.
Verify the USD snapshot empties on disable and deployment/update/rollback still work after writes.

Import known local PMXs from the three supported games. Use a single frozen character per view,
frame its actual render bounds, and wait for `nl_shot_taken` before changing the view or setting.
Capture repeated off/on full-body images and close views; Robin's authored pack is the control.
Keep faces/skin and named eye-white aliases intact. Channel tests must distinguish Endfield P blue
AO from HDRP green AO, rebuild RG normals, and apply the measured green convention. Do not invent
WuWa metallic/emission semantics from toon masks.

Create an owned temporary authored mod whose Unicode folder sorts after `~gmod_topbr`; start it
empty, add an overlapping material after automatic conversion, and record exclusion delay plus
the rendered authored result. This tests settled suppression, **not absolute asynchronous priority**;
that needs the runtime fallback-resolution change in ADR 0091. Remove only the fixture's unchanged
owned files, restore Workshop-only configuration and release the lock. Evidence is under this
worktree's `out/r11-autopbr`; see `docs/handover/R11-A-report.md` for measured outcomes and limits.

R11-A final evidence: 26 CTests + 553 Python tests pass (two existing skips). Construct/Flatgrass/
Canals snapshot maxima are .830/.069/.644 ms. A valid Unicode-later authored layer renders after
.805 s conflict retraction; this delay leaves the absolute runtime requirement unresolved. Targeted
UGC MWB inspection/rendering succeeds, while full Workshop startup hangs at the menu. Rollback and
indexed-package reinstall succeed after generated writes; final depot verification has zero depot
mismatches. See the report for discarded trials and unverified real-format coverage.


## R11-B cached imported game maps

`tools/test.ps1 -Config Release` includes the packaged GPL production registry/selector regression
(`tools/tests/test_topbr_registry.py`, MSVC C++17 with assertions and `/W4 /WX`) and the Lua driver
harness. Registry cases cover atomic roundtrip and failed replacement, preserved edits, actual texture
identity/current hashes, unknown identity, missing/truncated/same-size-edited DDS, malformed/oversized
input, retired record and retained generator provenance, source refresh/rejection, independent switches
and authored-hash exclusion. Lua cases include absent source/base metadata, retry, deduplication and
clear/requeue while disabled/enabled. The production Source/VTF/USD and game-channel harnesses
also run from the recorded fixes source (commands in its GPL implementation notes).

For rendered QA, exclusively create `out/r10/poc.lock` in the main checkout, preserve the PoC config
and hotloader metadata under this worktree's `out`, and copy a game character folder there from the
read-only user library. Build a local candidate package without importing the DLL into Git LFS yet.
Run the PoC with `-multirun`, local package/add-ons, no Workshop mounting and a fixed frozen character
view. Record current-run-tagged USD/registry snapshots alongside acknowledged on/off screenshots.
Quit normally; rename only the checked copy inside `out`, leaving the hotloader source path unchanged.
Start again: identical published hashes/material values and matching views must return without source
reads; disable must publish zero. Also clear/requeue and remove source metadata in memory to exercise
those paths. Never focus, send input to, or end an independently running field process.

Keep failed runs and describe them separately. Restore the Workshop-only config and preserved metadata,
run a restored smoke session and depot verification, and release the lock only after restoration.
Registry/DDS may remain as useful generated QA cache, with no active temporary material registrations.
Evidence and final outcomes: `out/r11-b` in `r11-cache`; [R11-B report](handover/R11-B-report.md).

R11-B final evidence: Release gate passes 26 CTests + 554 Python tests (two existing skips). The
pinned low-profile source/missing pair exits normally with zero Lua errors, byte-identical USD/registry
and 7/0/7 materials on/off/restored in each session. Missing source logs zero conversions and seven
cache restores. Earlier high/medium device-loss runs remain diagnostic evidence. The final indexed
package and restored-Workshop smoke sessions also quit normally; 185 original snapshot files match,
no generated materials remain active, and depot verification reports 2,877 OK files and zero depot
mismatches (one permitted user-config difference).

R11-B review regressions additionally load empty files, garbage headers, duplicate identities and
excess rows as empty/writable, save exact damaged bytes to `.before-r11b-<hash>.bak`, then reload a
valid registry and verify new recording/restoration. Malformed/signed/same-version padded headers
recover too; other decimal versions (including huge values) and oversized input stay byte-identical
and read-only. A real Windows sharing violation checks failed replacement and staging cleanup.
Before review PoC runs, check field `gmod.exe` ownership of the foreground and `GetLastInputInfo`:
while a field process exists and either owns the foreground or input is newer than 10 minutes, wait
and recheck every five minutes, for at most three hours. Skip rendered QA if still busy; never focus,
send input to, or end the field game. Reuse the low profile, hidden Alf copy and fixed camera only
after the gate clears. Evidence is under `out/r11-b/review` and in the report's review section.

Review evidence: the Release gate again passes 26 CTests + 554 Python tests (two existing skips).
The activity gate and immediate preflight find no field game. Shipped-DLL `08-review-missing` passes
with seven cached restores, zero conversions, 7/0/7 on/off/restored and zero after cleanup; normal exit
0, no Lua errors/device loss, matching prior camera bounds/USD/registry. All 189 snapshot files are
restored, and offline `nlctl apply` restores the original Workshop deployment without another game
launch. The only payload-verifier drift is the generated USD, matching its original snapshot with
zero registrations. Depot verification passes 2,877 files; the lock is released.

## R13-A: saved characters load on first use

[test_mmd_lazy_load.py](../tools/tests/test_mmd_lazy_load.py.md) runs the packaged readiness,
registration, persistence and sharing Lua under LuaJIT (part of `tools\test.ps1`): no memory
profile, a profile's count and MiB cap, the ConVar override, first use through `SetModel`,
`util.PrecacheModel` and `util.IsValidModel`, the use record and its fallback, a map change,
deletion, host clients that mount nothing at registration, menu icons that never load a character's
model, and a remote client that still mounts at registration.

PoC sessions use [mmd_lazy_session.py](../tools/qa/mmd_lazy_session.py.md) with a working copy of
the main session's read-only field library (`out\r13\field-cache`, 57 characters) inside this
worktree's `out`, plus the 546 `textures\<sha256>.png` its manifests name (the field cache has none;
the native module reads them to load a character; copied read-only from the field library and
checked by name). The driver takes the shared `out\r10\poc.lock`, ends a running field game, swaps
the copy in as the PoC's cache, samples RAM, and restores everything after a normal quit.

- `--sequence reproduce` on the current package (the PoC's Workshop item): each candidate action of
  the lag report with a phase after it (catalog broadcast, the hotloader window with a preview, the
  NPC tab, the Player Model window, an NPC-tab spawn, a player model, a manhack left to attack, an
  archive mount, an unregistered ragdoll, a new fit, a map change and a reload of that map). The probe
  reports any rise of game textures above 256 MB with the last action.
- `--sequence trigger` splits the trigger that `reproduce` found (a Combine soldier) and traces it
  per frame on `SysTime()`, with screenshots of the NPC tab and the Player Model window first;
  `--sequence combine` spawns the stock parts of a Combine soldier one at a time.
- `--sequence measure`, on the current package and with `--candidate` and each memory profile
  (`--status-memory profile=minimum,warm_characters=0,warm_mib=0`, the recommended
  `profile=recommended,warm_characters=5,warm_mib=3260`, and this computer's
  `profile=high,warm_characters=10,warm_mib=6311`): idle RAM and game textures,
  then timed first spawns (a ready and a cold character from the NPC tab, the hotloader's NPC and
  ragdoll, a player model), a dupe, a save and its load, removal, and a map change with an NPC-tab
  spawn. Screenshots show each first spawn.
- `--players 2` repeats the routes on a listen server. A second player on another computer still
  mounts at registration (unchanged code, covered by the LuaJIT `client_remote` case).
- GMod keeps `cfg/config.cfg` in Steam Cloud: a PoC session's last settings reach the field game's
  next start. The driver executes the field game's own `config.cfg` before the quit and records the
  field and cloud hashes (`settings.json`); other drivers that quit the PoC do not yet.

Results, evidence paths and the PIDs of field games a run ended are in the
[R13-A report](handover/R13-A-report.md).

## R15: painted shadows and solid hair

[test_imported_parts.py](../tools/tests/test_imported_parts.py.md) runs the companion's painted-shadow
and solid-hair rules, their client controller and the Model Hotloader's shipped visibility hook under
LuaJIT (part of `tools\test.ps1`): 24 real field-library parts that must be hidden with the expected
kind and rule and 18 that must not, hair names and eligibility, VTF sampling (synthetic textures for
the user's case, card hair, binary alpha, see-through hair), the controller's flags, restores, bounds
and status, and `mmdhl.SyncMaterialState` leaving hidden slots out.

The rules were also run over the field library's 6,684 parts (read only, `out/r15/scratch` in the
`r15` worktree): they hide 92 parts, all of them shadows. PoC sessions use the branch's own package
(`tools\build_package.py`, then `allow.local`), with characters copied from the read-only field cache
and removed afterwards; see [the R15 report](handover/R15-report.md).

## R20-D accepted PoC and final gate receipts

The R20-D worktree's out/r20d/12-final holds matched before/after/RTX-off effect captures and
own console logs; 11-filter reaches 420 droplets and confirms canvas alpha 205 (baseline 255).
21-preview holds the readable colored dupe JPEG from the production guard and its restored
snapshot/stock verification. The guard harness also checks late model-helper definitions,
transient material wrappers across 300 draws, preview caller overrides and error cleanup.
The runtime's rebuilt 35 ordinary unit cases pass; its existing threading stress test needed
360 seconds and passed at 293.28 seconds. Repository CTests run serially in the final local gate
(same 27 tests, unchanged assertions) to avoid concurrent fixture startup timeouts. Full evidence
and remaining rendering limits are in [R20-D-report.md](handover/R20-D-report.md).

## R23: the engine guard, the watchdog, imported game PBR, the editor's tabs (2026-11-08)

- **Native:** `nl_engine_guard_tests` (CTest; [`engine_guard/tests/test_guard.cpp`](../engine_guard/tests/test_guard.cpp)):
  the call-site pattern on the real bytes and, when a game is installed (`NL_MATERIALSYSTEM_DLL` or the PoC
  path), once in its `materialsystem.dll` with the key string behind the `lea`; name normalisation; the cycle
  rules; the filter with fake materials (`GetName` as first virtual) and key values; the stub's bytes; the
  watchdog's stack scan and its JSON report. `nl_engine_guard_detour_tests`, in a process of its own, loads a
  stand-in `materialsystem.dll` whose code holds the call site (exact bytes in MASM, `engine_guard/tests`), runs
  the real `install()` and calls the stand-in: `""` for a fallback to itself, the fallback for another, the
  counts and names, idempotent installation.
- **Lua under LuaJIT:** [`test_engine_guard_lua.py`](../tools/tests/test_engine_guard_lua.py.md) (the autorun:
  only in this machine's RTX start, the translated message kept for the other realms, the end of the watch,
  the next start's notice naming the add-on); `render_guard_harness.lua` scenario `engine_guard` (the early
  view loads the module; the late multiplayer route never does); [`test_pbr_progress.py`](../tools/tests/test_pbr_progress.py.md)
  (the progress notice) and `topbr_harness.lua`'s count of converting materials;
  [`test_ame_tabs.py`](../tools/tests/test_ame_tabs.py.md) (the editor's real panel switched in Derma's
  order; it fails on the file shipped before R23).
- **Offline, real files:** the fixes' production matcher and converter (`game_match_probe.cpp`, and a probe
  calling `GamePBR::Discover`/`Convert`) on Shorekeeper and Chisa: pairings before and after, the converted
  maps viewed (R23 report).
- **PoC** (`out/r23/poc_qa.py` in the `r23` worktree; the PoC's loader, deployed package and data are moved
  aside and back, with a snapshot and a clean rollback each time): `guard` (a server-realm Lua loop: the
  watchdog's message at 98.5 s and its report; the next start's notice naming the add-on), `arc9` (the ARC9
  base and Gunsmith Reloaded as folders: the map loads, 6 cuts), `baseline` (the same with the published
  package: hung 300 s at Lua), `tfa` (TFA Base fetched by the game's Workshop download, with this build and
  with the published package).

## R24: the notice in the menu realm, ARC9 view models, the load overlay (2026-11-08)

- **Native:** `nl_engine_guard_tests` gains [`engine_guard/tests/test_overlay.cpp`](../engine_guard/tests/test_overlay.cpp)
  (game file paths and Lua chunk names as the overlay shows them, the elapsed time, the bounded tally behind the
  summary); `nl_client_catalog_tests`' module contract (`loader/client/tests/test_module.cpp`) checks the menu scripts:
  the read API answers only in the menu realm and only for the companion's entries, only direct children of
  `nativeloader/menu/` run, the API is removed after them, and they run once after the pin, never from the poll.
- **Lua under LuaJIT and the page under Node:** [`test_multiplayer_notice.py`](../tools/tests/test_multiplayer_notice.py.md)
  (the card, its three choices, the carried-over choice, the loader's notice turned off with its own token, only the
  server browser's routes, a card that cannot be built never keeps the browser closed, the console commands; the
  page's half against a mocked Angular page); [`test_loading_status.py`](../tools/tests/test_loading_status.py.md)
  (the panel is never made early; a load from activation to the console summary; joining a server; a game started
  here stays "Loading <map>"; translated; the off switch; nothing without the module).
- **The PoC driver:** [`test_poc_session.py`](../tools/tests/test_poc_session.py.md) checks that a window Windows calls
  hung but that answers a `WM_NULL` is not hung, and that nothing is sent while Windows does not call it hung.
- **After the review:** [`test_arc9_patch.py`](../tools/tests/test_arc9_patch.py.md) (the RTX fixes' ARC9 patch under
  LuaJIT: parts drawn only where ARC9 draws them, errors and results passed on, the off switch, the screen provider
  whichever loads first); [`test_toolgun_screen.py`](../tools/tests/test_toolgun_screen.py.md) gains `provider` and
  `provider_failure`; the notice's harness checks its fonts, the route, no swallowed click and no JavaScript queued
  while the page loads (`loading-page`), and the page test `never-swallowed`; `nl_engine_guard_tests` checks UTF-8
  clipping, `start()`/`finish()` without a game window and `module.cpp`'s realm contract; `nl_client_catalog_tests`
  checks that the RTX client module takes the menu's part only in the engine's own menu state. The menu scripts'
  harnesses gain `menu-compile` (the translations through `RunString`, the menu realm having no `CompileString`) and
  `saved-language` (the companion's language from its copy in `data/`); `test_companion_i18n.py` checks that copy is
  written. The PoC plan `notice` shows the card in another language (`notice ja`).
- **PoC** (`out/r24/poc_r24.py` in the `r24` worktree; snapshot, move-aside and clean rollback each time): `vm`, `vm3`
  and `vm4` (ARC9 base and Gunsmith Arms: Source as folders: the warning, the view model's shaders and materials,
  stickers and the Kill Counter charm with Remix on and off, the ARC9 patch injected), `profile` (four runs) and
  `profileoff`/`profilefocus` (every subscription mounted: the main thread sampled every 10 ms, screenshots every 15 s,
  all threads twice), `verify` (this branch's package: the overlay during a load, the notice opened from the console
  over the pause menu, the packaged ARC9 patch), `hold` (the game's windows, Windows' verdict and a `WM_NULL` at 30,
  75, 120 and 200 s: the 340 s wait was the driver's), `files` (Lua's file and material calls timed per calling
  script at start, RTX and Remix off, every subscription mounted).

## R25: a stuck spawn-menu drag, ARC9's path-traced scopes and gun (2026-11-09)

- **Lua under LuaJIT:** [`test_stuck_drag.py`](../tools/tests/test_stuck_drag.py.md) (the companion's end to a drag GMod
  never ends: ten scenarios, a hidden cursor, a hidden panel for two frames, a drop onto a spawn list, a right-drag's
  menu, another add-on's failing callback) and [`test_arc9_scope.py`](../tools/tests/test_arc9_scope.py.md) (20 scenarios
  of the RTX fixes' ARC9 patch: the scope's view, targets, hash, lens copy and reticle, cheap sights, the skipped 2D
  draws and screen reads before the view model and in the translucent pass, the read in `PreDrawEffects` and before
  ARC9's own scope picture, holosights and view-model flares drawn after the view models, the gun's front from the
  view model's attachment points, parts ARC9 has not placed, the integrated-scope path, the off switch, no runtime, a
  failing camera draw, the hash override). The harness defines no `IMAGE_FORMAT_BGRX8888`, as GMod defines none: a
  patch that used the name would pass nil.
- **PoC** (`out/r25/poc_r25.py` in the `r25` worktree; snapshot, move-aside and clean rollback each time; ARC9 base and
  Gunsmith Arms: Source as folders, the FA:S M249 with the ELCAN): `vm`, `vm -b` and `vm -c` with the patch injected
  (the drag with and without the fix, the gun and the scope in Remix's debug views 23, 820 and 821, candidate target
  sizes and hashes, a frame's render hooks, 2D draws and screen reads in order), then `verify -d` and `verify -e` with
  the package built here (ARC9's own scope picture first, then the patch's, a turn, the hip, the customization view,
  frame times, the view model's attachment points measured while it is drawn). Each run found something the
  previous one did not (the R25 report).

## After R25: rpai's offline hash prediction (2026-11-09)

- **Python:** [`test_remix_hash_prediction.py`](../tools/tests/test_remix_hash_prediction.py.md), 15 tests: the conf reader
  against the runtime's parser, which file decides `rtx.useObsoleteHashOnTextureUpload` in fake game roots (the field's
  layout, list order, empty values, sections, `user.conf`, the loader's journal, no loader, the 260-character limit, a base
  game mod), and, with numpy and xxhash, two recorded live hashes reproduced from VTFs the test writes in Model
  Hotloader's layout, one candidate per hash function, BGRA/BGR0 and DXT5 blocks, and `rpai hashes` (`cli.cmd_hashes`
  without the game: its log line, `hashes.json`, earlier live hashes reused only under the same decision). GitHub's
  runner installs only Pillow, so the four hash tests skip there.
- **Field cross-check** (read only, scratch scripts in the worktree's `out/rpai-hash`): the shipped `predict` with the
  option resolved from the field install reproduces 251 of rpai's 264 recorded live hashes; the code before the fix
  decided XXH3 there and predicted `0x2CFFA54B8D957648` / `0x61E339C534AD021B` for the sheet whose live hash is
  `0x84168AFC8CF54915`. No game was started.

## After R25: Endfield NPC, weapon and item maps (2026-11-09)

- **Release gate:** [`test_endfield_maps.py`](../tools/tests/test_endfield_maps.py.md) compiles the fixes' matching
  regression (`packages/fixes/licenses/oversized-skinning/endfield-maps/tests/game_matching_test.cpp`) with `/W4 /WX`
  and assertions on the ToPBR headers the module is built from, assembled from the patches' complete files (autopbr,
  wuwa-maps, endfield-maps), and checks those files are the patch applied. The new case fails on the matcher before
  the patch, at its first assertion.
- **Offline, real files:** the production matcher (`game_match_probe.cpp`) built before and after the patch, over the
  AKEF pack's 41 Endfield models, R12's retained corpus of every game and R23's WuWa corpus: only Endfield NPC,
  weapon and item sheets change, each to an exact-stem pairing. The AKEF pack's SDK-free converter on the patched
  headers converts its 17 sheets automatically to the content keys and DDS bytes of its manual pass. No game was
  started: matching and conversion are the production code, and nothing else in the module changed.
- **Game emission (the ninth patch):** the fixes' native `to_pbr_test.cpp` (the production format handlers, VTF code
  and USD writer; the VTF stubs first on the include path, then `source`, `public/include` and garrysmod_common's
  `include`; MSVC C++17 `/EHsc /UNDEBUG`) passes with the patch and fails without it at the game emission check (a
  game material with an emission map writes `enable_emission = 1`; world conversion and a game material without a
  map do not). It needs the fixes' own headers, so the Release gate runs
  [`test_game_emission.py`](../tools/tests/test_game_emission.py.md) instead: the folder's files are the patch
  applied, and the shipped writer sets the flag only there. No game was started; the runtime's handling of the
  input is read from its source (RESEARCH, after R25), and the package's Poolrooms mod already uses it.

## R26: the sky without a horizon (2026-11-09)

- **Harness:** [`test_companion_sky.py`](../tools/tests/test_companion_sky.py.md) (LuaJIT, in the Release gate):
  No horizon is sent with the companion's sky at a map's start (`False`, or `True` saved ticked); ticking it sends
  the runtime's option alone and the sky keeps following the map's sun; the status names it; the reset unticks it.
  On a map whose add-on owns the sky, unticked sends nothing at all, ticked sends that option alone and the add-on
  keeps its sky; without the Remix API nothing is sent. The guide's picture spec has a badge per legend entry
  ([`test_companion_guide.py`](../tools/tests/test_companion_guide.py.md)).
- **Runtime:** patch 0041 built through `runtime\build_runtime.ps1` (the tree checked against the base and the
  patches, both compile passes); the six catalogs checked by `i18n/tools/embed.py` (glyphs included);
  `RtxOptions.md` regenerated by `test_documentation`.
- **PoC** (`gm_flatgrass`, the camera 26,800 units above the floor near its +x edge, looking out and down past it
  into the void; `out/r26` in the `r26-sky` worktree, `horizon_probe.lua` driven by `sky_session.py`, the PoC lock
  taken and `client.vdf` and the loader's config put back byte for byte in every session):
  - `s1`, a mirror of everything: the lake look, a bare line at the horizon, a glow below where a mirrored sun
    would be (RESEARCH, "R26");
  - `s2`, the final design (development DLL `c1896976...`): the views out, 15 and 50 degrees down, off and on, at
    noon (partly cloudy, overcast), the golden hour and night, and the moon 17.6 degrees below the horizon: a
    continuous sky with clouds below, no reflection axis, no line, no second sun glow; stars, galaxy and nebulae
    below the horizon; a lit moon where off draws a black disc;
  - `s3`, the packaged runtime with the option off, every view shot twice: off is unchanged within the noise
    (RESEARCH, "R26");
  - `s4`, the imported runtime (`35ce5008...`, its hash checked in the PoC's deployment) in the package built
    from the branch (0.0.0-dev.20261109123434+cf1c97f6), at 3840x2160 with frame timing: off and on at noon
    (partly cloudy, overcast), the golden hour, night and the moon below the horizon; the look of `s2`, normal
    quit, frame times in RESEARCH ("R26"). Side-by-side previews: `out/r26/final-*-off-on.jpg`.
- **Guide picture:** `sky_weather.jpg` captured again at 1920x1080 with `tools/qa/guide_shots.lua`
  (`NL_GUIDE_SET = "tab"`) and drawn by `tools/guide_annotate.py --only sky_weather`.

## R26: the load accelerator (2026-11-09)

- **C++ (CTest):** `nl_fs_accel_tests` ([fs_accel](../fs_accel/README.md)): the path rules and wildcards; the cache's
  verdicts against Windows' own answers on generated trees (files, folders, missing parents, a file where a folder is
  expected); a folder with names Windows could fold differently left uncached; the hook bodies (misses answered
  without the next function, existing files, directory opens and outside paths passed on, a create that drops the
  folder, the off switch); the watcher (a new file in a cached folder is seen, read, the folder dropped and the others
  answered again); the start-up marker (its own, a running process's, a gone one's, a reused id, text that is no
  marker); the index on a table laid out as GMod's (built with the same C++ library), a shared title giving each name
  once, a folder wildcard left to GMod, a rebuild after a change but not twice within 2 s, a remount that leaves every
  size the same, a table that does not hold together, a tree link pointing back at its own node (refused, not
  followed: without the step budget the test would never end).
- **Lua under LuaJIT:** [`test_load_accel.py`](../tools/tests/test_load_accel.py.md) (20 scenarios of the add-on's
  `file.Find` replacement, its self-test, the off file, `Settled()`, and the menu script).
- **PoC** (`out/r26/poc_r26.py` in the `r26` worktree; snapshot, move-aside and clean rollback each time; the user's
  774 subscriptions mounted, gm_construct): `check -b` with the package built here and the checks on (every answer
  also asked of Windows and GMod), an RTX start, a start without RTX with a planted marker, an RTX start that must
  leave the hooks out once; then, with the review's fixes and the sky merged, `timing`: the published package against
  the one built here, RTX starts, alternating, twice each, every session ending only once the module had taken its
  marker off (RESEARCH, R26).

## R27: HUD add-ons and render targets (2026-11-09)

- **Lua under LuaJIT:** the render guard's `hud_composite` scenario
  ([`test_render_guard.py`](../tools/tests/test_render_guard.py.md)): HUD Mk.2's request becomes a colour target with
  its own depth buffer and its composite draws; a depth-only request in an unreviewed format still gets the inert
  target; a created material whose base texture is refused draws nothing through `surface` and `render` until a binding
  goes through; naming a refused target is refused; a loaded material keeps drawing.
- **PoC** (`out/r27/poc_r27.py` in the `r27` worktree; snapshot, move-aside and clean rollback each time; HUD Mk.2 and
  SYNTHETIK targets health bars as loose folders, `-noworkshop`, gm_construct, a probe that spawns an NPC, aims at it and
  hurts it and the player): `repro` with the published package (RTX: white; without RTX: the HUD), `verify` with the
  package built here (RTX: the HUD with its effects, no white), `bisect` (HUD Mk.2's effects turned on one by one under
  RTX), `hudonly`, `rtprobe`, `stencil` and `blend` (render-target probes; RESEARCH, R27).

## R28: issue 2's fixes and the cost safeguards (2026-11-10)

- **Lua under LuaJIT:** the render guard's `cost_safeguards` scenario
  ([`test_render_guard.py`](../tools/tests/test_render_guard.py.md)): the read-back allowance (a periodic reader
  refused and answered from the last picture of the same call, the quiet time, readers of about one a second, a
  batch, bursts, two targets through one helper, callers through `pcall`, fractional coordinates, an image scan,
  bundled callers and the switch); one font definition made once, its name without case, made again after ten
  seconds; slow render callbacks recorded once by their hook's name, the frame-and-time window, the cap,
  `PreDrawViewModels` protected, and a timer entered in `NativeLoaderRenderGuard.timed`. The effect categories'
  `quiet` scenario ([`test_effect_categories.py`](../companion/tests/test_effect_categories.py.md)): no rebuild
  while nothing changes. The lag report's harness
  ([`test_lag_report.py`](../companion/tests/test_lag_report.py.md)): hooks and gamemode functions timed and put
  back, return values and errors kept, the add-on named (also for its files under folders the game has too), both
  realms, ULib's hook table, a hook library it does not know, a report that cannot be written. **The light
  updater's harness** ([`test_light_updater.py`](../tools/tests/test_light_updater.py.md)), new: the packaged
  `cl_rtx_light_updater.lua` under a fake GMod API with a map of forty lights: which helpers a frame draws, with a
  texture light or the sun nearby, a spot light and a switched light that their own helpers set, a light only
  its neighbours' helpers set, the map's visibility data, a lamp and a Lua dynamic light (the lights near them
  never stop), the hold after a light leaves the view, the list by map size, the runtime's options in `rtx.conf`,
  unusable world lights, and a lamp spawned later.
- **C++:** `engine_guard/tests/test_crash_report.cpp` in `nl_engine_guard_tests`: the flag values, the test process
  as the game (the flags read back with `WerGetFlags`), the module's contract.
- **The game** (`out/r28/lab.py` in the `r28` worktree): this round's own vanilla copy (`out/r28/game` in the main
  checkout, made with `make_vanilla_copy.py`; another session held the PoC), a `field_snapshot.py` snapshot and a
  clean rollback around every lab, the registry key of the game compared before and after, `-noworkshop`, a Workshop
  map mounted read-only from the user's subscription where one was needed. Plans: `cost` (what render calls cost
  under RTX), `hrx` and `suite` (the HyperReal-like test add-on with the published package and with this round's,
  the Windows Error Reporting flags of the running game read from outside, the light updater's cost and screenshots
  with every helper against the bounded list), `report` (`nativeloader_lag_report` in both realms), `lights` (the
  light updater on gm_backrooms_classic, 1,126 point lights, and on modern_house, which has 1,800 texture lights:
  costs, and pairs of screenshots, also with a light behind the camera, and with a white Lua dynamic light
  going round the eye and held still for each screenshot (`light_probe9.lua`: the light with a model of its own
  and the exposure held; the share of blue in a picture tells the white light from the map's yellow ones; run on
  the build before the fix, on the final build, and as a control with every helper in both pictures of a pair,
  `--bounded 1`, because such a light leaves copies of its own in some poses), a Lua light that stands still
  (`light_probe8.lua`), and what the updater sees of a Lua light (`light_probe7.lua`); `--gma` runs an earlier build of the package for a comparison, `--bounded`
  gives the probes the `rtx_lightupdater_all` value that asks for the list, `--console` a fixed clear sky:
  `nativeloader_weather clear`, `nativeloader_sky_time_passes 0`, without which the sun and the clouds move
  between two screenshots), `preload` (the runtime's texture counts after a load with and without the preload),
  `final` (the test add-on with the lag report, then the lights on gm_construct, with the package as published).
  Numbers in [handover/R28-report.md](handover/R28-report.md) and RESEARCH (R28). `out/r28/world_lights.py` lists a
  map's world lights by kind without the game.
- **Test installs** ([`poc_session.py`](../tools/poc_session.py.md)) now write `allow.subscribed_content` false
  unless `--subscribed-content on`: the PoC's loader had deployed ten of the user's subscribed content packages (map
  and character packs, about 25 GB in all) at every fresh deployment, as every lab that moves `native-loader\`
  aside makes. A test of those packages says `--subscribed-content on`. The PoC's own `config.json` got the switch
  (`out/r28/poc_check.py`, under the PoC lock): its next start removed the ten packages (8,698 file changes, 84.7 s,
  once), and the start after that deployed nothing (0.4 s; the loader's start-up 0.5 s, the whole session to
  gm_construct and back out 23 s).

## VR V1: offline checks and the real Index (2026-11-10)

V1 is tested on `vr` before the user's approval to reach `main`. The main gate is still
`tools\test.ps1 -Config Release`. It does not initialize OpenVR or require a connected headset.
The test layers answer different questions:

- The module's [native tests](../vr/native/README.md) use stand-in SDK/runtime DLLs to exercise Start/Stop,
  held initialization, shutdown and restart, failures, input, pose/timeline maths, overlay ownership and
  visibility, the C ABI and the Lua path policy. The final implementation has 16 native cases, including
  5000 acquisitions against a stalled fake renderer with zero module waits, native quit acknowledgement,
  invalid tracking and refusal of DLL/manifest keys, path escapes and links. These test behaviour, not just
  the presence of a source string.
  The event test collects both events up to a five-second deadline and checks their exact count, order and
  drain. The shared-document gate exposed the old fixed 30 ms sleep twice during parallel CTest; an isolated
  run passed. The stand-in queue is now locked across threads and the test waits for actual delivery.
  This changes no packaged code; the original failure logs remain in `out/vr/docs/gate-release.log` and
  `gate-release-r2.log` in the `vr-q` worktree.
- The [page/add-on harness](../companion/tests/test_vr.py.md) and
  [companion checks](../tools/tests/test_companion_vr.py.md) run under LuaJIT with a controlled GMod API.
  They check camera conversion and engine-supplied origin, once-per-frame acquisition in either callback
  order, camera authority and restoration, last-camera reuse on a nil result, changed-message logging,
  failure thresholds, checked overlay setup, paused-capable polling, Stopping/off/restart and recenter.
  The final page/add-on/catalog group has 55 cases; the six translation catalogs are checked too.
- The [integration check](../tools/tests/test_vr_integration.py.md) reconstructs the wire header from the
  runtime patch series and compares it with `vr/native/include/rtxvr_api.h`, without requiring the runtime
  clone. The [driver tests](../tools/tests/test_vr_session.py.md) check complete console records and reject
  stalled progress as well as error counts. Package/pin checks require the recorded module and SDK inputs.
- The runtime's `test_vr_math` target (`tests/rtx/unit/test_vr_math.cpp` in the fork) separately tests centre
  coverage, translated and rotated eyes, density, pose-ring matching and consumed-sequence exclusion,
  warp discontinuities and timing epochs. It passed 167 assertions for the final source. Run that target
  in the prepared runtime build after a runtime change; it is not a headset test or part of the root CTest
  count. C also ran five standalone GPU warp dispatches with six assertions, including near/far disparity,
  opposite 5 degree rotations and a gap that retains observed background colour. Keep those receipts when
  changing the shader; the CPU model alone does not execute it.

The [development probe](../vr/native/probe/README.md), `out/build/win64-release/vr/native/probe/vrprobe.exe`,
does read-only discovery without OpenVR for `info`. Its explicit `extensions`, `submit` and `idle` commands
use the pinned SDK and acquire the main checkout's `out/vr/vr.lock` before initialization. They measure the
required/enabled extension lists, a reference Vulkan scene and long unworn behaviour. The executable never
ships. A's 840.010121 s submitting run accepted 149526 eye calls with zero API errors, but had 292 drops and
1700 reprojected frames; that clear-colour scene is not the runtime acceptance benchmark.

### The PoC driver and what its evidence proves

[`tools/vr_session.py`](../tools/vr_session.py.md) uses the production page, add-on, module and runtime in the
PoC. Its [Lua probe](../tools/vr_session.lua.md) runs from PreRender, including during single-player pause.
The driver holds both main-checkout locks, `out/r10/poc.lock` and `out/vr/vr.lock`, from preparation through
verified restoration. It uses exclusive creation and releases only its own owner. A flat control takes
only the PoC lock. A real-session probe and a PoC driver must not run concurrently against the headset.

Before installation it snapshots the PoC, Source/Cloud settings and protected `user.conf` hashes, and keeps
existing owned trees under the new evidence folder. It uses only the named local package and explicitly
mounted test maps. At normal quit it restores shared settings, then original trees, verifies depot files
and the rollback and records the result. Steam depot bytes, the field install, SteamVR settings and Steam
launch options stay untouched. No test dismisses the Remix crash prompt by starting recovery: the common
driver answers No/OK, and removes `RTX_AUTOMATION_DISABLE_BLOCKING_DIALOG_BOXES` from its environment.

The launcher sets `NLVR_TEST_ROOT` to `evidence/native`. A supplied timeline path is copied there, and Lua
receives only its name. Capture names write below that root and are collected into `captures/` afterwards.
Before Start the probe tests the removed path options and output escapes. Long JSON is carried in ordered
1600-character base64 packets, because Source truncates console lines at 4095 bytes; incomplete, duplicate
or malformed records fail the run (`tools/vr_session.py:221`). A successful Submit count alone is not
enough: no new eye pair for more than three seconds in an active scene is a progress failure.

Judge compositor acceptance, presents, drops and reprojections from counters; pose/camera agreement from
the matched-sequence counters and logs; pacing from actual thread CPU, BeginFrame/SDK wall times and the
fine GPU profile; upright head following, stereo disparity and the left-eye mirror from saved PNGs. The
captures include both eyes, centre, logarithmic depth, wrist, mirror and `timings.json`. Log-depth PNGs are
quantized and are not a float-depth ground truth. The SDK reprojected/presents ratio is not the fraction
computed from application frame rate. Pose age and prediction error are estimates of compositor scheduling,
not an independently measured optical latency. No one wore the Index for these checks, so panel brightness,
comfort and physical tracking error remain unjudged.

### Repeating the V1 acceptance run

Run from this worktree with a locally built package, the ordinary SteamVR/Index setup and a fresh evidence
folder for every command. The accepted local package is
`out/dist/gmod-rtx-remix-0.0.0-vrq.review-final2.gma`; `python tools/build_package.py` builds a new local one
from the checked inputs if needed. It uploads nothing. The commands below use the accepted package name;
substitute the newly built path when testing a change. Do not run compilation or the Release gate during
the timed windows.

```powershell
$vrPackage = 'out/dist/gmod-rtx-remix-0.0.0-vrq.review-final2.gma'
$vrEvidence = 'H:/BACKUP_20260815/Modding/!NVIDIA-RTX-Remix/out/vr/v1-repeat'
python tools/vr_session.py --package $vrPackage --evidence "$vrEvidence/construct-render-01" --seconds 310 --render-scale 1 --pacing render
python tools/vr_session.py --package $vrPackage --evidence "$vrEvidence/house-render-01" --seconds 310 --render-scale 1 --pacing render --map modern_house --mount-workshop 3495468649 --camera '80,928,545,0,0,0'
python tools/vr_session.py --package $vrPackage --evidence "$vrEvidence/paused-quit-01" --seconds 30 --test-quit
python tools/vr_session.py --package $vrPackage --evidence "$vrEvidence/live-shutdown-01" --seconds 30 --live-poses --quit-in-vr
```

The default timeline includes the early turns, lean and capture window, then continuous small unique head
motion for unambiguous scheduling measurements. Use the same `--timeline` file for both builds of a
comparison; the accepted corrected runs retain theirs as `timeline.json`. The preset is scale 1, DLSS
Performance with Ray Reconstruction and one to four bounces, recommended Index eyes 2468 x 2740 pixels at
90 Hz, centre 3072 x 2752 pixels, with the driver's fixed clear/noon map fixture. The heavier map is mounted
read-only from the already installed Workshop item; no unrelated content packages are enabled. An optional
`--inspect-dll` takes the retained read-only helper under `out` for actual game-thread CPU and SDK geometry
receipts. The helper is not packaged and never initializes OpenVR; ordinary functional runs do not need it.

Both 310 s runs must show continued eye-pair progress, equal rendered/accepted/matched counts, zero failed
submissions and zero unmatched cameras. Retain whole and steady counters, timings and all original images,
including startup drops. Compare the same camera/mirror world regions and head turns, not just similar
screenshots. The first review's corrected reference was 89 accepted pairs/s on gm_construct, with zero whole-run drops
and 1.907% steady reprojected/presents; modern_house was 33 pairs/s with zero whole-run drops and
82.022% steady reprojected/presents, bounded by 14.448 ms GPU/SDK work and 12.795 ms game CPU per pair. These
are RTX 5090 measurements at 90 Hz, not requirements that another machine match an exact frame rate. A frame
longer than a refresh must reproject without a Submit error or frozen counter. Record pose scheduling error
and measured pipeline lead; do not substitute a guessed fixed queue depth.

The shipping module refuses `pacing=serial`. Repeating the serial comparison requires the retained comparison
package and its matching source/probe version, with `--pacing serial`; do not interpret a refusal from the
shipping module as a failed serial benchmark. The four original 310 s runs and `comparison.json` are in
`out/vr/q/review/{construct,house}-{serial,render}-r2`. Their full results and the earlier controls are in
[RESEARCH](RESEARCH.md). All actual runs stayed at 90 Hz; the 80 Hz native/half-rate budgets of 12.5/25 ms
are derived, not measured 80 Hz throughput.

The safe quit test pauses single-player through the escape menu and injects a native timeline quit event
12 s after native start. Require stopped CurTime, advancing wall time, native acknowledgement, cleanup and
the reason on the page; SteamVR itself remains running. Also repeat Start/Exit twice, Exit while no traced
scene is present (`--scene-pause --exit-paused`), a capped listen host (`--players 2 --fps-cap 60`), and the
missing-runtime refusal (`--expect-failure runtime` with the baseline package). Exit must restore all Source
variables and the live upscaler/frame-generation state, unload the SDK, remove session hooks/timers and
acknowledge off before restart. Source's cached wrist target is expected to remain until process exit.

For a person to inspect the view, use `--look --seconds 900` with a fresh folder, Start VR on the page or
`nl_vr_start`, then `nl_vr_recenter` or Recentre VR after positioning the headset. Exit returns to flat;
`nl_vr_demo_done` finishes the session through settings restoration, normal quit and rollback. If a driver
was interrupted, wait for the PoC to exit and run `python tools/vr_session.py --evidence <that-folder> --rollback`.
Do not remove another lock or discard an unverified original tree.

### The second runtime review

The runtime CPU target now has 249 assertions. It tests mirrored foreground edges, 6 mm objects at 0.6 m
and 1.5 m, layered surfaces, and single-depth-texel foreground with the Index's actual projections. A sparse
fixed search misses some of the latter; depth-pixel spacing must retain them in either eye. The same target
tests camera frame/generation eligibility, known stale versus unknown cameras, context ownership under
100000 concurrent changes, non-standard allocation exceptions, focus recovery and record bounds without an
eligible frame. The real shader is then judged from Index captures; the CPU reference alone is insufficient.

The native suite retains its 16 cases and adds assertions that the event worker does not read eyes on IPD
change before the next BeginFrame, and that a version error names the compiled API. The page/add-on/catalog
group has 58 cases: one busy camera answer holds the last accepted view, repeated queries in the same frame
do not consume the failure allowance, an unchanged wrist repaints until copied, and an acknowledged wrist
does not query Info every frame. A failed Info result is logged and bounded. The driver tests reject a flat
first-camera FOV and incomplete capture sets.

Use the final local package named in [the runtime review report](handover/VR-V1-Q-runtime-review-report.md)
for the renewed acceptance. Repeat the 310 s gm_construct run and a shorter modern_house run with the same
timeline, preset and usual captures. The runtime log records actual search intervals and depth dimensions;
normal runs use depth-pixel spacing. Compare lantern and barrel widths in centre and both eyes, using the
measured asymmetric projections to align rows. Preserve crops at their original pixel scale, the numeric
edge measurements, full PNGs and the fine warp bracket. Record known stale camera skips separately from
unmatched submissions. All normal runs require zero failed Submit calls and zero unmatched poses.

The launch-only probes exercise actual renderer control flow without exhausting memory or transferring
focus to another scene. For allocation sites 1 (eye), 2 (overlay) and 3 (capture), launch with
`RTX_VR_TEST_ALLOCATION_FAILURE` set to that number and pass
`--expect-failure native --expect-detail "Injected VR allocation failure at N"` to the driver. Require
runtime error 8, the exact page reason, normal game quit, SDK release and clean restoration. A capture
cancelled by that expected failure is not image evidence. Unset the variable afterwards. Set
`RTX_VR_TEST_FOCUS_INTERVALS=3` for the focus/paused-quit test, require three counted skips followed by
accepted frames, then unset it. These are process-local diagnostics, never Lua options or saved settings.

Repeat with `--queue-mode default` and `--queue-mode 0`, as well as 2. On this build the declared default is
-1 (automatic); both requested and declared values are in the before record. The first overlay must have a
texture while health, armour and ammunition stay unchanged. The package normally forces gmod_mcore_test 1;
a threading fixture omits that one managed variable and passes --mcore 0 on the command line. The before
record must show mode 0 for the unqueued check. On this machine automatic/default resolved to mode 2. With `--scene-pause`, a capture requested during
the absent scene must produce all its files after resumption. Finally run a temporary package without
amd_fidelityfx_vk.dll, prove the library is absent from loaded modules, and require the live extension check
and submissions to succeed. The normal package retains the optional library.

The published/final flat comparison uses three alternating pairs with 30 s timed windows, the same fixed
sky/map/camera/settings, screenshots and module inventories. Keep all startup and frame-time measurements;
do not select only the favourable pair. Build and Release checks run outside those timing windows. Every
session still owns both locks when it initializes OpenVR and restores shared settings before normal quit.

For those flat controls the probe temporarily owns CalcView's table and records its call count and
90 degree FOV. A second hook can otherwise win undefined dispatch order. Compare flat-before PNGs while
the fixture is active; flat-after commands are dispatched beside cleanup and may show the restored camera.
That distinction explained the first image-comparison discrepancy. Automated sessions pin CreateMove angles, clear input and check neutral yaw, while
--look keeps the user's input. Do not accept a different view merely because counters match.

The final local GMA is `out/dist/gmod-rtx-remix-0.0.0-vrq.runtime-review-final2.gma` in the vr-q worktree.
The second-review report identifies both DLLs, its SHA-256 and the exact tested manual-look command.
The selected Index receipts are the main checkout's `out/vr/q/review2/construct-final7` (310 s) and
`house-final7` (120 s), using runtime d29445c5 before import. They accepted 26199/3782 matched pairs
with zero failed Submit calls or unmatched poses, at 85/30 pairs/s and warp means of 0.56/0.64 ms.
GPU utilization before launch was 0%/1%. Earlier 2cbf7f0d runs, named construct-final-r2 and
house-final-r2, reached 28/17 pairs/s with the GPU already at 82%/75%; their warp means were
1.98/2.65 ms. Keep these separate from the first review's 89/33 pairs/s and from each other.

The 16 driver cases include exact UTF-8 reassembly, bounded console bursts, manual-look counter checks and rejection of a valid but
blank wrist PNG even when every file exists. The full probe travels in
acknowledged stages of at most 512 source bytes and less than 4096 bytes of serialized console commands;
a retry assigns the same numbered fragment. This avoids
overflowing Source's whole command buffer even when every individual argument is short. A successful retry
after a Lua error still fails acceptance; it must be repeated in fresh evidence.

To repeat the final Index runs from the vr-q worktree, use fresh evidence paths under the main checkout:

```powershell
$vrPackage = 'out/dist/gmod-rtx-remix-0.0.0-vrq.runtime-review-final2.gma'
$vrEvidence = 'H:/BACKUP_20260815/Modding/!NVIDIA-RTX-Remix/out/vr/q/review2/user-repeat-01'
python tools/vr_session.py --package $vrPackage --evidence "$vrEvidence/construct" --seconds 310 --render-scale 1 --pacing render
python tools/vr_session.py --package $vrPackage --evidence "$vrEvidence/house" --seconds 120 --render-scale 1 --pacing render --map modern_house --mount-workshop 3495468649 --camera '80,928,545,0,0,0'
```

The optional read-only inspector adds actual game-thread CPU and SDK geometry receipts; the ordinary
functional repeat above does not require it. Preserve raw counters, settings/protected-file restoration,
loaded modules, startup log, GPU/process context and all usual capture files. The final report gives the
manual --look command with the same GMA, including how to end it through normal rollback.

Use --first-camera-mismatch on a short diagnostic run to shift only published camera metadata for
five seconds. Require logged initial-camera skips, then matched pairs with zero unmatched submissions.
This catches startup output whose projection is VR but whose camera is still flat. The normal neutral
timeline had coincident flat/VR positions and could hide that sequence. The renderer requires its first
actual camera match before allowing the later counted fallback (ADR 0158); BeginFrame still never waits.
The Index diagnostic withheld 505 initial cameras and then accepted 2014 matched pairs. A physical
look on the earlier code had one unmatched first camera despite a correct FOV, and the manual
validator now rejects that counter too. The final canonical package's look observed 354 matched
pairs with zero failures/unmatched poses, complete captures and clean restoration. No person wore it.

### The hand-over package and Claude's check (2026-11-10)

After `main` was merged into `vr`, the package to test is built in the `vr` worktree, not in vr-q:
`python tools/build_package.py --version 0.0.0-vr.v1 --require-nlctl --json` writes
`out/dist/gmod-rtx-remix-0.0.0-vr.v1.gma` (1,775 files; a local file, nothing is uploaded). The unattended
session and the manual look with it are the commands of [VR-V1-report.md](handover/VR-V1-report.md); their
receipts are the main checkout's `out/vr/v1/smoke-01` and `out/vr/look/claude-look-01`.

What the check taught about judging a run on a machine that is in use:

- **Frame rates are for the load that was there.** With another game on the GPU the same build ran at half rate
  (45 pairs a second) where the idle GPU held 85. Record the GPU's use before the launch (`gpu.csv`) and say
  which of the two a number belongs to.
- **A flat comparison needs many alternating launches.** Single flat runs ranged from 5 to 19 ms over one evening
  with other programs' load, and one run in ten was far off its neighbours. Compare the medians of at least ten
  launches of each runtime, alternating, and report the spread beside the difference.
- **Compare first screenshots only,** and look at an outlier before trusting it: one control's first shot showed
  the Steam overlay over the test window.
- **Classify every failed launch from its minidump** before blaming a build: the exception stream names the
  module and offset. `nvoglv64.dll+0xe622f8` at start-up is the old driver crash (RESEARCH), which the published
  runtime has as well. A run's own dumps are under its `generated` folder and `poc/game/crash-reports`; its
  `originals` folder holds the PoC's earlier session records, which are not this run's.
- **A normal quit nobody asked for is not a crash.** Test windows take the keyboard; when the user is at the
  machine, input meant for another program can reach the game.
- **Test a hand-over command with the interpreter the user's terminal has.** The look passed in the agent's
  shell (Python 3.12 with Pillow) and failed twice for the user (Miniconda without it; RESEARCH, "The user's
  looks"). A look now needs no Pillow; unattended `vr_session.py` runs refuse up front, with exit code 2, when
  their Python cannot take screenshots. To repeat the user's side: `python -m venv out/vr/venv-nopil`, then run
  the look with `out/vr/venv-nopil/Scripts/python.exe`.

## VR V2/V3 integration (2026-11-11)

[Q's combined runner](../companion/tests/vr_combined_session.py.md) keeps the production
vr_session snapshot/locks/counter/image/restoration checks. Run simulation before Index; only
Index runs take both locks. All modules stay loaded during the single combined sequence. Its
129 active seconds shorten initial physical idle and explicitly scale stick/menu test clocks;
throw/flick/spin derivatives are unchanged. Missing/failed physics, movement or UI makes the
combined receipt fail even when rendering succeeded. Three near distances retain centre,
depth, both eyes, mirror and overlays for visual silhouette review.

Repeat `--case allmotion` on the same complete candidate for L's unchanged 127-second
movement/head/locomotion timeline. Require rendered CalcView rows at 0.5 and 1.5 m/s and 2 Hz
sway, same-frame errors under 0.05 units, zero command roll with tracked camera roll, and
time-normalized p95-minus-p05 step spread/mean at most 10% for stick, sprint and flight.
The time-normalized metric distinguishes tick judder from unequal real render intervals;
raw increments and intervals stay in CSV/JSON too.

Q's 47-second `--case temporal` is the focused head/motor repeat, including a two-second
sprint sample. It retains the same minimum sample counts and 10% spread limit; a clean native
renderer with an undersampled interval remains a failed complete temporal run. The accepted
Index repeat records 72 samples in each motor interval, 0.251/0.334/6.592% normalized spread,
zero holds and 70.46/70.45/72.29 ms of motor buffering. Physical head tracking stays immediate;
same-frame coordinate agreement does not measure optical tracking-to-display latency.

[vr_measure.py](../tools/vr_measure.py.md) measures 90-Hz-current Index throughput/reprojection
and covered GPU pass times on both maps/windows, plus a 0.2-m near object. Never change the
refresh setting. CPU and elapsed time are distinct, and helper accounting quantization/overhead
is retained. Network counts are engine sends and engine-reported bytes by type over named wall
intervals. [vr_flat_parity.py](../tools/vr_flat_parity.py.md) runs five plus five alternating
complete packages against main's exact publication hash; retains medians, launch-to-map, full
off inventories and screenshot differences. [vr_look_check.py](../tools/vr_look_check.py.md)
actually starts/exits the real --look path in a new no-pip/no-Pillow venv and captures native images.

Unattended screenshots still require Pillow. Native capture decoding/semantic role validation
and the manual look do not. Unknown roles, missing image copies, unexpected Lua errors,
selector/variable differences and dirty rollback remain failures. Keep failed runs unchanged.

Q's canonical matrix and no-Pillow look now pass; [the report](handover/VR-V2V3-Q-report.md)
retains all five raw quiet windows, 14 covered pass brackets, fixed geometry, verified near/far
depths and the actual package-free Python proof. CPU profiling uses distinct game FrameNumber
values at PostRender plus raw callback counts, and server ticks separately. Earlier counters
retain their PostRender-only labels. Neither denominator is native submitted eye pairs.
The final flat checker retains exact timer IDs, baseline variation and unexplained callback
failures; a name without an nlvr prefix does not bypass the inventory check.

Final Q confirmations are combined-sim-12 and combined-index-07 (15 checks each). The latter
retains native/frame/tick denominators separately and final-qa.png with the scripted-pose
limitation labelled. Natural holds must be repeated after C. The first full flat comparison
fails only its cold-start bound; keep that failure even if the fresh batch later passes.
After the late full-disk failure, recovery verifies all 2877 stock files and protected hashes.
Space refusal and the fsynced unfinished marker precede mutation; a no-launch installation
retry cannot replace a launched failed game or loosen any numeric threshold.

The final gate passes all 34 CTests and Python groups 29/26/1143 with 1/1/7 skips. The first
post-W gate's melee mismatch is retained: restoring Q's optional damage-argument compatibility
fixes it without editing W's files; actual P bare/held callers remain explicit and unchanged.
The final flat replication passes all original bounds; keep the first full batch's startup
failure and the actual per-launch ranges beside it. Build-only post-W output is not headset
acceptance and receives none of the frozen V2/V3 artifact's measurements.


### Q3b functional replay and background Derma regression

The combined simulated fixture replays its entire functional pose/action sequence on Source game
time. A synchronous GPU capture can stop physics without consuming short grip, crouch or toggle
windows. Receipts retain native wall time; deliberate GameUI pauses still advance tracking on wall
time. The separate temporal fixture always uses the original native timeline and wall clock.
`tools/tests/vr_combined_clock_cases.lua` covers a 2.54-second stall, analogue/skeleton descriptors,
throw derivatives and exact API restoration. No helper enters the package.

The background-control regressions in `companion/tests/vr_ui_test.py` cover native cursor resets
and omitted move callbacks. The production router uses the original captured control callback,
canvas coordinates and changed pixels, preserving native callback de-duplication and method
restoration. The native fixture observes stock slider Think/cursor/value state; a numeric cvar
change remains mandatory. Current acceptance and retained failures are recorded in
[Q's Q3b report](handover/VR-V2V3-Q-report.md#q3b-verification-follow-up-2026-11-12).


Q3b resumed verification additionally distinguishes predictive client CurTime from simulation
ticks for functional replay. Physical gestures and room-step baselines use the latter; the
separate temporal test retains the original native clock. Its probes now observe RenderScene
rather than changing a private CalcView table, so ULib/exclusive camera ownership remains intact.
The actual-scene observer and controller typing tests live in tools/tests. Typing requires a real
hover-armed press/release and actual field prefix for every key, without retries or direct edits.
The final package/run/gate identities are in Q's resumed verification report; failed receipts stay
failed and measurements never transfer between packages.

Current Q3b artifact is v2q.verify5. Fresh evidence under out/vr/v2q-verify: combined-sim-09
(16/16 aggregate, physical31/31, movement36/36, UI12/12, review24/24), temporal-sim-02 (5/5)
and cachecpu-sim-01 (5/5 balanced control). Focused offline suite241 passes. Native-wall temporal
and frame-acknowledged controller typing remain separate from the simulation-tick functional
clock. See the resumed report for the final Release gate and the preserved nonreproducing crash.


Q3c adds faithful ULib restart/dispatch tests, relative held/bare contact tests, scratch-source
mutation checks and idle native-hide counts. Heavy phase4 acceptance requires both peak >3 and
>=1.0 continuous actual second above3 while held, allowing no sample gap >.30 seconds. Spike,
sparse-gap and separated-burst tests must fail. Focused273 pass; verify6 combined10 passes16/16.
Temporal03 is failed/incomplete after an early startup crash, with no probe rows. Its failure and
negative event1000 lookup are preserved; no temporal or current final Release pass is claimed.


Temporal03's retained Remix minidump was subsequently classified and verified with py -3
minidump as startup nvoglv64.dll+0xe622f8,0xC0000005 reading0x300060059. Only this exact known
startup signature permits one fresh-folder retry; other crashes still stop. Temporal04 passes5/5
on unchanged verify6,3916 rendered/matched. Fresh cachecpu02 passes5/5,832/839 uncached/cached
frames,6.253756/5.438021 whole game-thread CPU ms/frame. No older-package figures transfer.


## Q4 V2--V4 suites and sessions (review draft, 2026-11-12)

History: Q's full combined simulation crashed during door Use, in the fixes module, and Q stopped under the user's
crash rule. The module was repaired
([ADR 0192](decisions/0192-the-fixes-never-read-a-queued-draws-renderable.md)) and V4 merged on 2026-11-12; the full
sequence runs with `--fixes-reviewed`, and its last results are in [the V4 report](handover/VR-V4-report.md). The rest of
this section is the draft of that day.

Focused offline suites (LuaJIT, no game/OpenVR):

```powershell
python -B -m unittest discover -s companion/tests -p '*vr*test*.py'
python -B -m unittest discover -s tools/tests -p test_vr_combined.py
```

The shared hook fixture is original test support, not vendored ULib. Its contract includes
-2..2 priorities, ignored monitor returns, Add calling Remove first and unguarded backward
registry indexing. Every module's harness uses it; production sessions install it in place
as a private test add-on. Its generated client/server sources and hashes stay with evidence.

Session recipes use a frozen package, fresh evidence directories and the shared production
driver. `vr_v4_geometry.py` with `--seconds 115 --simulate --skeleton-reference
companion/tests/fixtures/vr_index_skeletons.json` captures all 16 classes; add `--left-hand`
for the other holding hand. For an unworn Index variant, remove `--simulate` and add
`--recorded-controllers`. Live controller status remains separate; no live fingers are claimed.
See [geometry usage](../companion/tests/vr_v4_geometry.py.md).

[Armed flight](../companion/tests/vr_q4_flight.py.md) runs +/-45-degree gun aim with actual
horizontal Source travel, both dominant hands, then checks both Start/Exit hook lifecycles.
[All-module integration](../companion/tests/vr_q4_integration.py.md) scopes P, W, K and T's
existing observers into one 114-second activation, followed by Exit, second Start and Exit.
It requires their semantic reducers, native/managed health and restoration; record presence
cannot pass. It preserves the physical grip/barrel bounds while distinguishing authored
markers from the measured geometry. Tip-origin test pointing is calibrated through C frames.

[Full combined acceptance](../companion/tests/vr_combined_session.py.md) retains physical,
movement, menu, temporal/review and resource checks, now with natural poses. Its forced
worst case is 21 roles (including ammo/tool/wheel), with <=32 native objects and <=16 pending
source requests between drains. The fresh full run did not reach that chapter. CPU/GPU
measurements use [vr_measure.py](../tools/vr_measure.py.md); flat controls use
[vr_flat_parity.py](../tools/vr_flat_parity.py.md). Neither completed for Q4.

All sessions keep failed evidence. Simulated runs take the main PoC lock; Index takes both
main locks. Never remove a foreign lock or prepare over `vr-poc-pending.json`; use its matching
rollback and verify restoration. SteamVR stays running/unchanged. Only a startup dump with
nvoglv64.dll+0xe622f8 permits one fresh-folder retry; any other crash stops for review with its
Windows event1000 evidence. Never substitute older package measurements for the frozen one.

The last complete focused run was 626 cases, with later targeted regressions and 19 combined
fixture cases passing. These focused checks do not replace `tools/test.ps1 -Config Release`, which passed on the final
code ([report](handover/VR-V4-report.md)).


Q4's later [reviewed crash rule](handover/VR-V4-crash-review.md) supersedes the stop policy
above. Run `python -B -m unittest discover -s tools/tests -p test_vr_crash.py` for generated
AMD64 dump and one-retry tests. The shared driver copies the exact PID's WER dump read-only,
classifies from exception RSP and timestamped fault-thread stack return, and retries the
complete caller only once after clean rollback. Both failed and fresh evidence remain.
Never change fixture entity removal, r_forcehwlight or other cvars to avoid the known crash.

The one permitted retry now also matches the fixes crash (PID 50548). The durable parent
retry claim is consumed and the child receipt denies retry. Do not queue a third run from
these failed receipts.82 shared-driver cases and3 draft layout tests passed before the
stop. No entity-removal/lighting/cvar workaround was used.

## Queued draws: the fixes' crash on the render thread (2026-11-12)

The RTX fixes' tenth native patch ([ADR 0192](decisions/0192-the-fixes-never-read-a-queued-draws-renderable.md),
[report](handover/queued-draws-report.md)):

- **Release gate:** [`test_queued_draws.py`](../tools/tests/test_queued_draws.py.md) checks that the patch folder's files
  are the patch applied, that the shipped `R_StudioSetupSkinAndLighting` hook passes the renderable only to the
  trampoline, a debug print and `StudioDrawPolicy::BoneCount` (which compares it with null), and that
  `ResolveModelToWorld` checks the transform-chain mode before its read; it compiles and runs
  `studio_draw_policy_test.cpp` with `/W4 /WX`. That regression puts a deleted entity whose slot 9 points at code (never
  called) and a renderable in a guard page (never read) through `BoneCount`; a copy of the header that calls slot 9,
  as the old lookup did, fails it. `test_ci_tools.py`'s replay (with `NL_FIXES_CLONE` naming the fork clone) checks the
  ten patches give the recorded tree.
- **The built module:** disassembled with its PDB, the hook calls nothing through the renderable.
- **PoC:** [`tools/qa/queued_draws_session.py`](../tools/qa/queued_draws_session.py.md) runs the published package and a
  package built from the branch on gm_construct, under the PoC lock, and restores the PoC. Lighting: a still scene of
  one-bone props, a door and a ragdoll, three captures each, compared with
  [`compare_frames.py`](../tools/compare_frames.py.md). Crash: breakable props broken in view, solid props and doors
  removed after a fraction of a second, console churn and a render load of CPU-skinned ragdolls.
  What the runs taught:
  - **Client models are no stress tool.** Eight `ClientsideModel`s created and removed a frame ended both packages'
    sessions after 204-237 s, about 120,000 models in, in an engine `Error()` (`CUtlMultiList overflow! (exhausted index
    range)`, exit `0xC0000409`): an engine limit, not the fixes' crash. The driver leaves them out by default.
  - **A WER dump can land after the next run has started.** The driver takes each dump once and waits 20 s after an
    abnormal exit.
- **Results** ([report](handover/queued-draws-report.md)): prop lighting unchanged (`block_diff` 0.157-0.171 between
  the packages, the same as between two shots of one session); the published package ran 24 minutes of stress without
  its crash (the old crash needs heap contents the flat sessions do not produce, RESEARCH), and the branch's package
  ran two 10-minute runs clean, at 101-105 fps under the render load where the published one ran at 64.

## "Loading enhancements": the mod texture cache (2026-11-12)

Runtime patch 0086 ([ADR 0195](decisions/0195-the-mod-loader-keeps-its-texture-reads-between-starts.md),
[report](handover/mod-load-cache-report.md)):

- **Release gate:** [`test_mod_texture_cache.py`](../tools/tests/test_mod_texture_cache.py.md) takes
  `rtx_mod_texture_store.h` and `tests/rtx/unit/test_mod_texture_store.cpp` whole from the committed patch, compiles
  them with MSVC (`/std:c++17 /W4 /WX`) under `out\tmp` and runs the store's 71 checks with real files: a second load
  reads no file and returns the same records and bytes; any change (a same-size edit with the old write time put
  back, a replaced file, a hard-linked file) is read again; damaged or foreign cache files are ignored. It checks the
  runtime's wiring in the patch, the cache checker and the lab's log parser.
- **PoC:** [`tools/qa/mod_load_session.py`](../tools/qa/mod_load_session.py.md) runs packages in turn with the user's
  subscribed content deployed (under the PoC lock, snapshot and rollback), `--cold RUN` emptying the file cache of the
  mods first with [`purge_file_cache.py`](../tools/qa/purge_file_cache.py.md). The runtime's `[RTX Mod Load]` lines give
  each mod's phases; `[RTX Mod Texture Cache]` its hits and misses. A lab package is the published `.gma` with only
  `native/payload/runtime/d3d9.dll` and its manifest entry changed (`nlctl manifest` accepts it).
- **The cache's content:** [`check_mod_texture_cache.py`](../tools/qa/check_mod_texture_cache.py.md) compares every
  entry with its DDS file (headers, and the kept mips byte for byte); `--remap` reads the files where a PoC rollback
  moved them.
- **Results** ([report](handover/mod-load-cache-report.md)): 19 mods, 9,042 files: 11.5 s to 1.36 s at a start with an
  empty file cache, 1.83 s to 1.09 s warm; every entry matched its file; the pinned view differs as little as two
  starts of one build.

### VR V6: the quality ladder and Auto controller

`companion/tests/vr_perf_test.py` runs [`vr_perf_harness.lua`](../companion/tests/vr_perf_harness.lua.md) under LuaJIT:
the ladder's order, ceiling and start rules, and the controller's down and up steps, cool-down (with a controller
lacking one that the check must catch), bounds, window averaging and that a rate wavering around the target never
moves it. The native suite adds `V6 quality` (the module hands a step to the runtime and reports a refusal) and the
API 4 layout (`rtxvr_Quality` 24 bytes, `rtxvr_Status` 488). The runtime's `test_vr_math.cpp` checks
`vrpolicy::validQuality` and that the top step is V1's preset.

The gate reaches the companion-owned V6 and V7 tests through `tools/tests/test_companion_vr_perf.py`. Since the first
PoC runs the harness also holds Auto when frames are missed while the GPU has room (`control_cpu_bound`, with a
controller that ignores the GPU, which must fail) and settles at SteamVR's half-rate lock as the Index measures it
(`control_half_rate`, 44.1 to 45.1 of 45, which a 0.99 keep ratio never settles); the status is 496 bytes with
`gpuMsWork` and `stereoActive` (runtime patch 0088).

PoC: [`vr_quality_poc.py`](../companion/tests/vr_quality_poc.py.md) pins each step and checks the runtime applied it,
then stages the measurement through `nlvr.Info` (GMod blocks `fps_max` from Lua): a miss while the GPU has room must
hold, a GPU-bound load must walk to the floor one rung per cool-down, and the session's own readings must climb back to
the top and stay; `runtime_follows_auto` compares the runtime's applied step with Auto's choice. Simulated and on the
Index at its current 90 Hz.

### VR V7: true stereo

The runtime's `test_vr_math.cpp` checks the eye camera against the warp's own eye rays: a ray through eye pixel (u, v)
lands on (u, v) through the eye's off-centre projection in both handednesses, the eye's view rotates into the centre
view as the warp's rays do, the offset is in world units, and the aerial perspective basis spans the eye's frustum;
`vrpolicy::stereoAllowed` needs Ray Reconstruction and the physical sky. The native suite passes the step's `stereo`
flag through to the runtime; the Lua framework case checks the `stereo` setting.

PoC: [`vr_stereo_poc.py`](../companion/tests/vr_stereo_poc.py.md) runs the warp, true stereo, the warp and stereo again
at one pinned step, captures both eyes in each phase, and checks that the runtime's mode follows the switch, that each
stereo eye correlates with its own warped eye (0.80 or more at 96 x 96, better than the other eye: nothing swapped,
mirrored or misplaced), that the stereo eyes differ by their disparity but share their brightness, and that the second
eye costs GPU work. `vr_stereo_test.py` shows each of those checks failing on a synthetic record that breaks it.

## VR V8 (2026-11-13, Claude, branch `vr8`)

Offline, in the gate: the interaction harness's fourteen `v8_*` cases and `GrabMutantTests`
(`companion/tests/vr_interact_tests.py`, through `tools/tests/test_companion_vr_interact.py`), the perf scenario
`frame_generation_rates`, the VR page's `frame_generation` case, the framework's and UI harness's setting counts, the
native lifecycle test's Motion Smoothing checks (fault 27 is "off in SteamVR"), and two fixture tests:
`test_scripted_sessions_face_the_requested_yaw_and_clear_physical_mouse` (`tools/tests/test_vr_session.py`) and
`test_prepared_probe_keeps_the_room_yaw_and_clears_physical_input` (`tools/tests/test_vr_v4_fixture.py`, which fails
against V4's adapter). The harness's `settle` runs a server tick and one rigid-body physics step; it has no joints or
contacts, so ragdoll joints and bodies pressed on walls are untested offline.

In the game (the user allowed them on 2026-11-13): the full sequence's weapons, calibration, reload, button and empty
sections for both hands (`companion/tests/vr_full_sequence.py`, run here by section), simulated; the interaction
driver's phases 1, 3, 4, 5 and 14-17 with `--fg-check`, simulated and on the Index with both shared locks
(`vr_interact_poc.py`, then `vr_interact_analyse.py <evidence> --phases ...`, which writes
`interaction-checks.json`). The runs found six faults in the checks and fixtures, none in V8's code: the reload
button's two clocks and same-frame readiness, the empty hold's 3500 s floor, the guns rocket phase under physical
reload, the left-hand melee-walk step, the hands-phase can inside the hand's sphere, and phase 15's level window;
see [the V8 report](handover/VR-V8-report.md). V7's package fails the button, rocket, walk and can checks the same
way; the empty hold's floor depends on a session's length, not the version.

## Lights: the flashlight's automatic brightness and the dance light's uniform lighting (2026-11-14, Claude, branch `qol-lights`)

Offline, in the gate ([ADR 0208](decisions/0208-the-rtx-flashlights-automatic-brightness.md),
[ADR 0209](decisions/0209-the-dance-lights-uniform-lighting-and-options.md)):

- [test_flashlight.py](../tools/tests/test_flashlight.py.md)'s `test_client_automatic_brightness`
  ([flashlight_harness.lua](../tools/tests/flashlight_harness.lua.md) `auto`): the packaged `cl_remix_flashlight.lua`
  with a wall at chosen distances: on by default, the light comes on at its measured gain, dims over 90 % within
  0.2 s, brightens under a third of the way in 0.2 s up to Max Boost, the haze divided by the boost, traces in a solid
  ignored, the player's car (and the seat's parent) left out, off is the fixed radiance with no traces, seven traces a
  frame for your own light and about seven a tenth of a second for another player's, the menu's four settings and
  Reset. The R19 `server` and `client` checks are unchanged.
- [test_lights.py](../tools/tests/test_lights.py.md): the two copies of the shared maths are the same bytes and pass
  [light_gain_harness.lua](../tools/tests/light_gain_harness.lua.md); the dance light under
  [dance_light_harness.lua](../tools/tests/dance_light_harness.lua.md) in eight scenarios (the defaults as before,
  uniform lighting through cuts and a dolly-in, the subject, aim, colour temperature, the rim light, presets, the
  vanilla projected texture); every Lighting-tab key and preset label is in the add-on's English catalog and every
  setting has a control.
- `tools/check_addon_i18n.py` (the motion catalog's nineteen new keys in all nine languages) and
  `tools/companion_i18n.py check` (the flashlight's six new texts in the six catalogs), both in the gate.
- Each harness was run against deliberately broken copies (no cut snap, no hold on a miss, aiming at the feet, picking
  the nearest dancer instead of the one on the axis, no rim share, no luminance scaling, symmetric easing, remote
  lights measured every frame, solid traces counted, no initial gain, traces from the light, no vehicle filter): each
  break failed its scenario.

Not yet checked in a game (the user's call): see [the report](handover/lights-report.md) for the list.
## GitHub issue 6: ToPBR's publication and automatic categorization (2026-11-14, Claude, branch `qol-topbr`)

The RTX fixes' eleventh and twelfth native patches and three of their Lua files
([ADR 0212](decisions/0212-topbr-kept-and-publishes-past-unreadable-mods.md),
[ADR 0213](decisions/0213-automatic-categorization-hardened.md), [report](handover/issue6-topbr-report.md)):

- **Release gate:** [`test_topbr_publish.py`](../tools/tests/test_topbr_publish.py.md) checks the `topbr-publish`
  folder against its patch, that the shipped selector no longer looks at whether the scan read everything, and compiles
  and runs `fallback_guard_test.cpp` (`/W4 /WX`) on a scratch mods folder: Remix Toolkit crates, a NUL byte, an
  oversized file, the read limit, the entry bound, the per-file cache and removed mods; it runs
  [`rtx_settings_harness.lua`](../tools/tests/rtx_settings_harness.lua.md) on the packaged pages.
  [`test_player_categories.py`](../tools/tests/test_player_categories.py.md) checks the `player-categories` folder
  against its patch, that every automatic add path asks the player's `rtx.conf` first, compiles and runs
  `player_categories_test.cpp`, and runs [`category_manager_harness.lua`](../tools/tests/category_manager_harness.lua.md)
  (the scan job in steps, switches, tracker names, one VMT read, an unreadable material, idempotence, the bounded merged
  queue, manual versus automatic writes, the master switch and map changes). `topbr_harness.lua` checks that enabling
  ToPBR queues the drawn materials. `test_ci_tools.py`'s replay (with `NL_FIXES_CLONE`) checks the twelve patches give
  the recorded tree.
- **Offline evidence:** two scratch scripts (in the worktree's `out\issue6`, not kept) emulated the old scan over an install's
  `rtx-remix\mods` without writing anything; on the field install it reports 26 unread files.
- **In game:** not run; the checks the user may run are listed in the report.
## The wait after "Ready to play!" and the load's estimate (2026-11-14, Claude, branch `qol-load`)

[ADR 0214](decisions/0214-after-ready-to-play-the-overlay-stays-until-the-game-runs.md),
[ADR 0215](decisions/0215-the-loads-estimate-learned-from-the-loads-before.md); the
[report](handover/load-eta-report.md) lists the checks still to make in a game.

- **Native** (`nl_engine_guard_tests`): [`test_load_activity.cpp`](../engine_guard/tests/test_load_activity.cpp)
  (modules by name; this executable's code ranges from its PE headers, and headers that cannot be read refused under
  SEH; LuaJIT-style executable memory; one sample classed from fake ranges and stacks: Remix, files, scripts, the
  nearest known caller of a waiting thread, a caller beyond the 4 KiB scanned, game code called from Lua; the spawn
  menu's files; the two-second smoothing), [`test_load_eta.cpp`](../engine_guard/tests/test_load_eta.cpp) (a
  translation's `%s` filled or the English, how a remaining time is said, the bar toward its cap, creeping past it and
  never back, the history file written whole through a temporary file and read back, bounded), and
  [`test_overlay.cpp`](../engine_guard/tests/test_overlay.cpp) (the phase after the engine's load in a process without a
  game window, the estimate's and the activity's words, the window's picture drawn into bitmaps and checked by pixel:
  the bar, the amber overrun, Japanese through font linking; the new functions only in the menu copy).
- **Lua under LuaJIT** ([`test_loading_status.py`](../tools/tests/test_loading_status.py.md), 22 tests): the overlay
  through a freeze to two steady seconds, a load without a game waited out for a second, a game a moment late, the game
  ending or the next load while settling, the 120 s limit, slow steady frames, the Workshop's words, a demo, R24's
  module, the estimate from a history file (the machine's before the map is known, the map's after `GameDetails`, the
  engine's actual load plus the expected wait), loads of the other kind, and the estimator alone (medians, bounds, the
  file's round trip, outliers, scaling, the size fit).
- **Not run in a game:** the window over a real load, the settling phase's end against the frames the player sees, the
  activity line's words on real stacks, and the estimate over a week of real loads. See the report.
## The Moon by day (2026-11-14, Claude, ADR 0207)

- **Harness:** [`test_companion_sky.py`](../tools/tests/test_companion_sky.py.md) (LuaJIT, in the Release gate): the
  start of gm_construct sends `rtx.atmosphere.daytimeMoonBrightness 1`; the Moon by day slider sends its value held to
  0-4 and keeps the map's sun followed; the status line names it; the reset sends 1.
  [`test_moon_daylight.py`](../tools/tests/test_moon_daylight.py.md): patch 0090's phase-law unit test compiled from the
  patch and run (MSVC); the composite, option, arguments, `RtxOptions.md` row and catalogs in the patch; the estimate
  tool's numbers.
- **Runtime:** patch 0090 built through `runtime\build_runtime.ps1` (the tree checked against the base and the 86
  patches, both compile passes, every shader that evaluates the sky compiled again); `test_moon_daylight.exe` from that
  build passes 1,520 checks; the six catalogs checked by `i18n/tools/embed.py` (3,360 of 3,360 messages in each, glyphs
  included), `update_strings.py --check` current, `test_embed.py` passes. Imported `d3d9.dll` `fb0e2b21...`.
- **Offline:** [`moon_daylight.py`](../tools/sky/moon_daylight.py.md) for partly cloudy, clear and hazy summer days
  (the table in ADR 0207).
- **Not run: no game session.** The checks still to make in the game (Sky and weather panel; `nativeloader_sky_status`
  prints where the sun and the moon stand; untick Follow the map's sun to choose the time):
  1. **Noon**, summer, Moon Waxing crescent: a faint crescent 36 degrees up in the east (bearings on the map's compass,
     as the status prints them), its lit side towards the sun; Moon Full: no moon (68 degrees below the horizon) and
     nothing drawn in the ground's haze.
  2. **Afternoon first quarter**, 16:00: a pale half disc 45 degrees up in the south-east, its dark half the sky's blue
     (no dark disc, no outline), hidden behind clouds and dimmed under high cloud; also in a mirror or water.
  3. **Dusk**, 19:00 to 20:00 with Time passes on: the moon brightens smoothly as the sky darkens, no step, and from
     about 20:00 (the sun 5 degrees down) looks as before.
  4. **Night**, 23:00, full and partial phases: as before (the disc, its halo, the stars beside it, the clouds' silver
     lining, the ground's moonlight).
  5. **Lunar eclipse** (progress 0-100): as before. **Solar eclipse** (progress 0-100): the sun disc's handover, the
     dark Moon over the sun, the corona and the stars at totality; no lit disc and no outline on the sun.
  6. **No horizon** on a floating map (gm_flatgrass high above the floor, R26's spot): a moon below the horizon is drawn
     (lit through the air of its mirror), day and night. Without No horizon, a moon low in the sky is cut at the horizon
     line and none is drawn below it.
  7. **Moon by day** at 0: no moon while the sun is up, then the night's moon as before; at 4: a bright, clear disc.
     The Remix menu (Alt+X): Moons, Global Lighting, Daytime Brightness, its tooltip, in a CJK language too.

## 0xC0000005: the runtime's crash fixes (2026-11-14, Claude, ADR 0216)

- **Static:** [`test_runtime_crash_fixes.py`](../tools/tests/test_runtime_crash_fixes.py.md) (in the Release gate):
  patches 0091 and 0092 hold the handle read under the lock (graphics and compute), the recycle before the notify, the
  duplicate semaphore waits removed and the guarded peek; each check fails on a reverted shape of its fix.
- **Runtime:** 0001-0092 built by `runtime\build_runtime.ps1` (the tree checked against the base and the patches; only
  the five changed sources and their dependants compiled), imported as `d3d9.dll` `e242dfdb...` (replacing the Moon-only
  `fb0e2b21...`). The build's unit tests: 39 of 40 pass (`test_moon_daylight` and `test_documentation` among them);
  `test_remix_categories` cannot load `d3d9.dll` in its process, with the 0090 DLL alike.
- **Disassembly:** cdb with each build's PDB: the handle loaded before the unlock in both `getPipelineHandle`s, the
  queue's recycle before its wake, `latencyPing`'s `GetQueueStatus` checks and flags (RESEARCH.md, "0xC0000005").
- **Message probes** (`out\crash-probe`, this machine): `PeekMessage` dispatches a pending cross-thread or
  cross-process sent message whatever its `PM_QS_*` flags; patch 0092's logic dispatches none over 100 frames and
  still takes the posted ping.
- **Not run: no game session.** Still to do in the PoC (the investigation's proposal 1):
  1. a fault-injection build (a 2 ms sleep between the unlock and the read in the old code, the same sleep after the
     read in the new) with the field's state cache in `DXVK_STATE_CACHE_PATH`: the old crashes most starts, the new
     none;
  2. 30 or more cold starts before and after (about 2-4 crashes against 0 expected);
  3. frame generation on for 10 minutes, no device loss;
  4. an RTX session while a second `-multirun` game creates its device: no crash in engine.dll or shaderapidx9.dll
     inside Present (the message itself may still crash GMod in its own loop; see the report's "Open"). Since 29 December 2026
     the messages no longer reach a game with the package ([ADR 0647](decisions/0647-copies-of-the-game-leave-each-other-alone.md)).

## Source eyes and the PBR note (GitHub issue 1, ADR 0219, ADR 0220)

- [`tools/tests/test_eye_texgen.py`](../tools/tests/test_eye_texgen.py.md): the RTX fixes' thirteenth native patch
  (its complete files, the draw hook writing the eye's request first, its SDK-free regression with MSVC) and
  `rtx.eye.enable = True` in the shipped defaults layer; [`test_remix_defaults.py`](../tools/tests/test_remix_defaults.py.md)
  pins it whatever the inputs say.
- [`tools/tests/test_pbr_note.py`](../tools/tests/test_pbr_note.py.md): the note's thirteen scenarios, including
  hiding itself after ten seconds, the time held while the pointer is over it, and Don't show again.
- In the PoC ([report](handover/issue1-eyes-report.md)): HL2 characters and a Workshop model with `EyeRefract` eyes
  framed on their eyes (both irises; `rtx.gmod.enableInstrumentation` logs one `[GMod Eye] Handoff` origin per
  eye), the note on the main menu (`--menu-shot` with `nativeloader_pbr_note` sent while the Workshop mounts).

## The crosshair under frame generation, noclip and broken glass, the Workshop change notes (ADR 0222, ADR 0223)

- [`tools/tests/test_dlfg_hudless.py`](../tools/tests/test_dlfg_hudless.py.md): runtime patch 0094's handoff unit test compiled from the patch with MSVC (38 checks), and the patch's wiring: the copy filled after the game's target at injection, the present's blit beside each frame generation back buffer, `pHudless` only for a marked frame, the barriers.
- [`tools/tests/test_glass_interaction.py`](../tools/tests/test_glass_interaction.py.md) `scene_ghost_carries`: what a flying or spectating player carries is no body of the broken glass's scene; it fails on the code before the fix.
- [`tools/tests/test_publish_workshop.py`](../tools/tests/test_publish_workshop.py.md): the change notes' changelog (added and reworded entries since the record's commit, Steam's markup in ASCII, the split within 8000 characters, several uploads of one archive, a failed further note).
- In the PoC ([report](handover/glass-crosshair-report.md)): a settled pile flown through in noclip with the physgun out (moving pieces counted), a walking control with living players on, before and after; DLSS Frame Generation at 3840x2160 with three generated frames, the view turning 180 degrees a second, the window sampled through `PrintWindow` (ghosts of the crosshair dot, a test bar and a one-pixel cross), before and after.

## The issue forms on GitHub

- [`tools/tests/test_issue_forms.py`](../tools/tests/test_issue_forms.py.md): the bug report, the feature request and
  the chooser's `config.yml` against the rules GitHub's documentation states for issue forms (skipped without
  PyYAML), and what the bug report names against the code that makes it: the main menu's diagnostics panel and button,
  `loader.log`, the session evidence folders, Remix's log, `nativeloader_lag_report` and its files, the start-up stall
  report, the Workshop item and the repository's address. Seven deliberate breakages of the form (a duplicate id, a
  `None` option beside a default, a renamed lag report file, broken YAML, an unknown attribute, Markdown in a
  checkbox label, a renamed sessions folder) each failed it.

## The README's list for a removal by hand

- [`tools/tests/test_readme_removal_list.py`](../tools/tests/test_readme_removal_list.py.md): every file and folder the
  package puts into the game folder is in the README's list, and the list names nothing else. The package's side is
  read from `tools/workshop.json`, `package_fixes.py`'s constants and the parts' indexes; on 2026-12-21 it equalled the
  published package's 53 root files. Taking a name out of the list fails the test.

## The Advanced MMD Animation Player's clicks and its three options (2026-11-15, Claude, ADR 0224)

Offline, in the gate (each new scenario fails on the code before the change):

- [test_motion_server.py](../tools/tests/test_motion_server.py.md) under
  [motion_server_harness.lua](../tools/tests/motion_server_harness.lua.md): `keep_flexes` (off: a selection, a
  dance's start and stop zero every flex; on: the face is left, the dance drives its own flex and gives it back, the
  debug preview goes back at close), `ragdoll_collision` (18 shadow colliders by default, flagged for the Model
  Hotloader, deleted with the NPC, moved every tick, the box out of contact and given back; off, no ragdoll, a
  removed dancer; hair bodies left out), `built_flags` (one listing, the target's motions, paced) and `details_walk`
  (no file test per motion).
- [test_motion_tab.py](../tools/tests/test_motion_tab.py.md) under
  [motion_tab_harness.lua](../tools/tests/motion_tab_harness.lua.md): `quiet` (no details request after a target
  status, an assignment status or a build; the Motion Manager's Built cells change in place), `tool_list` (the tool's
  list kept through unchanged details and flags, rebuilt for a new motion; the two settings' defaults) and
  `timeline` (its place and width, one request a burst, the lists waiting while the knob is held).
- `tools/check_addon_i18n.py`: the motion catalog's six new keys in all nine languages (487 keys, 0 problems).

In the PoC with [mmd_player_session.py](../tools/qa/mmd_player_session.py.md) and a copy of the field's motion
library, before (the package built from `main`) and after, each run in a fresh deployment:

```powershell
python tools\qa\mmd_player_session.py --evidence out\mmd-player\<run> --package <gma> --label <label> --data out\mmd-player\field-data --workshop [--tab --width 3840 --height 2160] [--features] [--no-steps]
```

- The timed click-through at 1600x900 with the Workshop mounted and at 3840x2160 with the Motion importer tab: the
  longest frame and frames over 100 ms per action, and the add-on's own time in both realms (the numbers are in
  [RESEARCH.md](RESEARCH.md) and [the report](handover/mmd-player-report.md)).
- `--features`: a test dance built for the imported character; ragdoll collision on and off (colliders, traces, a
  player hull, a pushed prop, the hotloader's scene, the pose compared); keep expressions on and off (an undriven
  and a driven flex through selection, start, dance and stop); the debug timeline (one position, a held sweep, the
  lists after release). All passed in `after4-features` and `after3-ws`.
- On GitHub: after the push to `main`, each form's file page (`/blob/main/.github/ISSUE_TEMPLATE/<form>.yml`, no
  sign-in needed) shows the form's preview with its name, labels and every field, and no error; `config.yml` shows
  none either. The chooser (`/issues/new/choose`) needs a signed-in account.

## The poster under RTX (GitHub issue 3, ADR 0226)

- **Offline.** [`test_runtime_poster.py`](../tools/tests/test_runtime_poster.py.md) compiles patch 0095's
  `test_poster_math.cpp` (the tile layout and its limits, the narrowed projections against a full projection's pixels
  for left- and right-handed matrices, the direction bases, the composer reassembling a picture exactly from tiles
  cut out of it and blending flat tiles over their overlaps) and checks the patch's wiring and the engine guard's copy
  of the API header. `nl_engine_guard_tests` covers the command found in a module as `client.dll` builds it, the
  callback swapped and given back, a `CCommand`'s arguments, the engine's reading of them and its file names.
  [`test_companion_sky.py`](../tools/tests/test_companion_sky.py.md) holds the sky's clock while a poster renders.
- **In the PoC.** Hold `out\r10\poc.lock`, install a package built from the branch (`build_package.py --out
  out\dist-poster`), and run a session on gm_construct with `--addons` (without it GMod loads none of the package's
  add-ons, the RTX fixes and the companion included, and no frame is path traced: a poster then stays `starting`; the
  engine guard still loads, from the loader's early view), a pinned camera (`--camera 823,-657,-79,0,0,0`) and a
  client Lua probe that types `poster 1`, `poster 2` and `poster 3` through `LocalPlayer():ConCommand` one after the
  other and waits on `nlengineguard.PosterStatus()` (`--lua-manual`, the probe prints `NL_SHOT_DONE`). Keep the new
  `garrysmod\screenshots\poster-*.png`.
- **What to check.** The console says the poster's size and tiles and "Saved poster to ..."; `remix-dxvk.log` has
  `[Poster]` lines with the layout and "saved"; each PNG has the multiplier times the window's size. Scaled down to the
  window, `poster 2` and `poster 3` match `poster 1` (the same view at the window's size: a misplaced or swapped tile
  shows as one region far off, a wrong y direction as the rows exchanged), and the step across each overlap's middle
  is no larger than the steps beside it (no seam). Look at a magnified crop for the texture detail the poster gains.

## The About tab's secrets race (runtime patch 0098)

- [`tools/tests/test_secret_handoff.py`](../tools/tests/test_secret_handoff.py.md): patch 0098's handoff unit test
  compiled from the patch with MSVC (22 checks: a published map taken once, a load without secrets, the newest
  publish, a copy outliving the next publish, a command thread publishing while a present thread takes), and the
  patch's wiring: the map built locally and published after the selected variants' check, the About tab's accessors
  through the handoff, the old member and flag gone, meson lists the header and the test.
- In the PoC ([report](handover/secrets-race-report.md)): a level change in starts that each deploy a new build of a
  big RTX map pack, with the field's subscribed content and local add-ons (`tools/qa/level_change_session.py` on the
  branch `crash-34b9dc`); the race needs a mod that declares secret replacements to finish loading while frames are
  presented.

## The night sky editor (runtime patch 0099, ADR 0227)

- [`tools/tests/test_runtime_night_sky_editor.py`](../tools/tests/test_runtime_night_sky_editor.py.md): patch 0099's
  layers unit test compiled from the patch with MSVC (860 checks: the weights, the clamp, the ranges, the shooting
  stars' chance, the constellations' file beside the nebula's), the options and their ranges, the arguments zeroed in
  the LUT key, binding 222 and the texture beside the nebula's, the sky's per-layer weights and colours,
  `RtxOptions.md`, and the package's split layers in both tiers.
- [`tools/tests/test_companion_sky.py`](../tools/tests/test_companion_sky.py.md): the editor's settings reach Remix
  (every element at the start, a change at once without taking the map's sun, the ranges, the moon's size keeping the
  night's light and moving the eclipse geometry, the night glow, the reset), and a map whose add-on owns the sky.
- In the PoC: [`tools/qa/night_sky_editor_probe.lua`](../tools/qa/night_sky_editor_probe.lua.md) (`poc_session.py run
  --lua ... --lua-shots 420` on gm_construct): a clear midnight, each element changed on its own, three views of the
  sky after each step and the moon's own view; the Remix log names each layer loaded and freed
  ([report](handover/night-sky-editor-report.md)).

## The Remix menu's translations (runtime patch 0100)

- In the fork's tree (`out/worktrees/r17/out/runtime-src`, branch `claude/remix-menu-i18n`):
  `python i18n/tools/update_strings.py --check` (exit 0: `remix.pot` matches the sources), `i18n/tools/embed.py` with
  the arguments in the fork's `i18n/README.md` (3,452 of 3,452 messages in each language, every character checked
  against the fonts) and `python -m unittest discover -s i18n/tools -p test_embed.py` (5 tests). The runtime build runs
  `embed.py` again. After an upstream merge, run `update_strings.py --check` first: the build does not notice new menu
  text ([RESEARCH.md](RESEARCH.md), "The Remix menu's catalogs after the upstream merge").
- The built `d3d9.dll` searched for each new text: the English as a NUL-terminated string and each translation as
  its record (the message's 2-byte index, a format flag, the NUL-terminated UTF-8 text), 588 of 588 found.
- In a game: start with `RTX_GUI_LOG_UNTRANSLATED_TEXT=1` (or set `rtx.gui.logUntranslatedText` from Lua with
  `RemixConfig.SetConfigVariable`, read every frame), choose a language (`rtx.gui.language`, or the graphics settings
  window's General tab) and open the menus (`rtx.showUI` 1 or 2); `rtx-remix\logs\remix-dxvk.log` lists each text
  still shown in English as `[i18n] untranslated (<language>)`, header labels below the visible part included. In
  the PoC (2026-11-15) the published package logged "Water Simulation [Experimental]" in all six languages and patch
  0100's package nothing ([report](handover/remix-menu-i18n-report.md)).

## Back-face copies of imported characters (ADR 0228)

- The Model Hotloader's C++ test `backface_twins` (`source/mmdhl/tests/backface_twin_tests.cpp`; not part of
  `tools\test.ps1`, which does not build the Hotloader): after `tools\ci\build_hotloader.ps1`, build the target
  `mmdhl_backface_twin_tests` in its work folder (`cmake --build <work>\src\build --config Release --target ...`)
  and run it with `tests/fixtures/native-chain.pmx`. A synthetic scene checks the outside vote, a vote over a
  misleading name, names deciding an open pair, a pair left alone, the morph corrections and the same result at every
  load. With a real `model.bin` (the PMX in `data/mmd_hotloader/assets/<id>`) as a second argument it prints the
  pairs and which part follows which, checks `follower:lead` vertex pairs given after it, and checks that every weld
  holds under a random pose. Run over a whole library (read only) it is also a load test: on 2026-11-16 the user's 206
  characters all passed ([report](handover/backface-twins-report.md)).
- In a game: `mmdhl.native.GetMaterialPositions(instance, part)` for an outer part and its copy, matched by their
  rest positions (`GetMaterialMesh`), gives the largest distance between twins while the physics moves; 0 once
  welded.

## The QoL requests of 2026-11-16: ToPBR's range, the end hold, a dancer's push (Claude, ADR 0229, ADR 0230)

Offline, in the gate:

- ToPBR's range is gone (surface materials replaced it). The driver and its page:
  [`test_surface_driver.py`](../tools/tests/test_surface_driver.py.md).
- [test_motion_server.py](../tools/tests/test_motion_server.py.md): `ragdoll_collision` (each body a shadow the
  physics may push, without gravity, weighing its ragdoll body times the push strength, read again during a dance, 0.1
  kg at 0, at most five times; bodies collide with neither each other nor the map) and the new `end_hold` (three
  seconds, a pause lengthens them, a loop never ends).
- `tools/check_addon_i18n.py` (the motion catalog's two new keys in nine languages, 489 keys) and
  `tools/companion_i18n.py check` (the ten ToPBR texts and the guide line in six languages).

In the PoC with [mmd_player_session.py](../tools/qa/mmd_player_session.py.md) `--qol --no-steps` (an empty motion
library is enough: the server half writes its own test dance):

```powershell
python tools\qa\mmd_player_session.py --evidence out\qol16-poc\<run> --package <gma> --label qol --data <folder with an empty mmd_vmd_npc> --qol --no-steps
```

- `push_old`, `push_100`, `push_25`, `push_0`: the bodies' masses, how fast a paint can in the right arm's swing and a
  can inside the held hand went, whether a watermelon in the left arm's swing broke (`push_old`: the bodies as they
  were before); `endhold`: the hand during the hold and when the playback ended; `topbr_range`: each
  range's names, conversions (the console's `Processed material` lines between `NLTP_PHASE` markers) and answers.

## The mesh separator (Claude, ADR 0232)

Offline, in the gate:

- [`tools/tests/test_separator_mesh.py`](../tools/tests/test_separator_mesh.py.md) runs
  [`separator_mesh_harness.lua`](../tools/tests/separator_mesh_harness.lua.md) under LuaJIT on the selection engine
  (`mmd_hotloader/lua/mmdhl/separator/mesh.lua`): pieces across seams and back-face copies, rays through the grid, the
  brush, box and lasso through the model or only what is seen, the selection set.
- `tools/check_addon_i18n.py`: the tool's and the editor's 64 texts in the seven catalogs.

Not in the gate (the Model Hotloader's own build):

- The C++ test `mesh_prop` (`source/mmdhl/tests/mesh_prop_tests.cpp`): after `tools\ci\build_hotloader.ps1`, build the
  target `mmdhl_mesh_prop_tests` in its work folder and run it with a scratch folder. Two boxes keep their materials, an
  embedded character texture and source materials through save and load; a missing texture warns; the automatic
  collision gives a concave closed ring CoACD and an open sheet or a sheet with its back-face copy the fast hull; requests
  out of range are refused.
- The worker end to end: a `request.json` of kind `mesh` given to `mmdhl_worker.exe --request <file> <cache>` writes
  `status.json` (`complete`, the asset, the collision chosen) and the bundle in `<cache>\static\assets`: a concave ring
  gets CoACD, a block and a flat ribbon the fast hull.

In the PoC (`out/msep/poc_sep.py`, scratch; evidence in `out/qa-poc/mesh-separator`): Character A (copied from the field
library for the run) as a ragdoll, an oil drum, a citizen ragdoll and a citizen NPC; `util.GetModelMeshes`' bodygroup and
skin conventions on stock models; a piece taken off each with the tool's code, detached in the current pose (placed where
it was) and the rest pose (placed at the aim), the props' render state and source materials, a dropped piece's physics,
the editor's projection against its own rays and a box drawn around the selection's projected bounds, screenshots of the
highlight, the pieces and the editor.

ADR 0233 (the selection in the editor only): `out/msep/poc_editor.py` with `out/msep/poc/editor_probe.lua` (scratch;
evidence in `out/qa-poc/separator-editor`) checks that the world overlay's hooks are gone, that the tool's left click
opens the editor on the model (and on the model being worked on after a click on the world), that a piece selected
there detaches and is placed, that a removed model clears the target, and the frame time with the tool out and all of
a character selected; `out/msep/poc_overlay.py` with `out/msep/poc/overlay_probe.lua` timed the removed overlay. The
separator now has 57 texts in each catalog.

## The Imported game PBR page and a dance's music (Claude, 2026-11-16)

- [`game_pbr_panel_harness.lua`](../tools/tests/game_pbr_panel_harness.lua.md) (run by `test_topbr.py`) also gives
  the page fake live hashes and a fake index of `rtx-remix/mods`: each material's source line (a mod with its maps,
  game maps by family, no PBR, not drawn yet, an editor profile, the automatic layer), the rows' short lines with the
  hash, the summary's counts, pictures only for drawn materials and only once, and the characters followed while the
  page stays built (a removed one empties it and resets the status, a new one fills it).
- `motion_server_harness.lua` `dancer_gone_music` and `motion_tab_harness.lua` `dance_music` (in `test_motion_server`
  and `test_motion_tab`): a removed dancer's music stops on the server and on the client, and a later entity at the
  same index brings nothing back; both fail on the code before the fix.
- In the PoC (`out/msep/poc_probe.py` with `out/msep/poc/pbr_probe.lua` and `pbr_probe2.lua`, scratch; evidence in
  `out/qa-poc/game-pbr-panel`): the page with the Model Hotloader's own character in view, after a cleanup and after a
  respawn at the same entity index ([report](handover/pbr-page-dance-music-report.md)).

## The repository review's fixes (Claude, ADR 0234)

- [`test_lua_guards.py`](../tools/tests/test_lua_guards.py.md): the fixes' fifteenth patch `lua-guards`: the folder is
  the patch applied, `RemixConfig.SetConfigVariable` asks the option policy before the Remix API, every text, key or
  hash option the runtime patches declare in the runtime has a verdict, every option the package's Lua and data set
  (about 185) is allowed by the compiled policy (MSVC `/W4 /WX`), ToPBR's game-map actions read only the character's
  own model, the model reload's thread and per-map rule.
- [`test_runtime_mod_option_layers.py`](../tools/tests/test_runtime_mod_option_layers.py.md),
  [`test_runtime_imgui_formats.py`](../tools/tests/test_runtime_imgui_formats.py.md),
  [`test_runtime_splash.py`](../tools/tests/test_runtime_splash.py.md) (helper
  [`runtime_patch_text.py`](../tools/tests/runtime_patch_text.py.md)): runtime patches 0101-0104: no shipped Remix mod
  uses graphs, the mod layer policy's unit test compiled and run, the wiring; an empty value through the API a success
  (0104); no printf-style ImGui call with a runtime format in the code the patches add; the splash once, at most a
  minute; the startup text's folder in the runtime and the packager (`test_package_fixes.py`).
- [`test_portal_limits.py`](../tools/tests/test_portal_limits.py.md), [`test_remix_light_limits.py`](../tools/tests/test_remix_light_limits.py.md),
  `test_editors.py` (`adv_entity_owner`), `test_check_repo.py` (account folders under `packages/`).
- `test_hotloader_server.py` (`replace_burst`, `reset`, `dupe_factory`, `spawn_quantize`, `separator_place`, `rigs`),
  `test_engine_guard_lua.py` (`cheats`), `test_publish_workshop.py` and `test_package_workshop.py` (inputs covered,
  inputs changed during the build, an unvalidated package, the compact capped manifest).
- C++ in the gate: `nl_vr_tests` (the single-player gate's refusals, the engine reader against a stand-in
  `engine.dll`, the installed `engine.dll`'s slots) and `nl_engine_guard_tests` (the poster's view). The Model
  Hotloader's own tests (36 of 37; `animated_carriers_and_sharing` fails at a deletion check with a cache path over
  260 characters, on the build before the fixes too) and the runtime's unit tests (`test_mod_layer_policy`,
  `test_mod_option_layer`, `test_splash_message`) run with their builds.
- In the PoC (`out/msep/poc_review.py` with `out/msep/poc/review_probe.lua`, `review_mp_probe.lua` and the scratch
  server add-on `nl_review_qa`; evidence in `out/qa-poc/review-fixes`): single-player (`review-sp-02`, gm_construct, RTX on, 1920x1080): the session keeps `sv_cheats 1`; RemixConfig takes
  `rtx.skyBrightness` and refuses `rtx.captureHotKey`, `rtx.enableReplacementMaterials`, `rtx.waterSim.rings.texture`
  (`..\..\x.dds`), `rtx.ignoreTextures` (`zz`) and `rtx.welcomeMessage`, each with its reason in the console; a
  simulated VR start passes the native single-player gate and stops at the missing test root; `poster 1` reports
  `screenshots/poster-<date>.png`; a replace burst on a character makes one replacement ("A model is already being
  placed" for the second), two resets in a second show one notice, a Source dupe and a crafted legacy dupe both arrive;
  Imported game PBR names `mmdhl_pbr_linlong` on 11 of the character's 30 materials (the Remix mods load); the material
  editor allows the player's own NPC; the five RT light tools each make a light with its creator, cleanup and undo; the
  sky editor spawns for the host; a pair of portals given 2,147,483,647 sides reads 100 on the server and the client and
  nothing hangs; `gmod_cleanup` removes the lights, the sky editor, the portals and the characters (all but one the probe's own helper pasted without a cleanup entry); the startup text is in
  `rtx-remix\mods\nativeloader_ui`, `garrysmod\data\nativeloader_ui` is gone and Remix lists no such mod; no Lua error
  and no "Failed to set" line (the first run, `review-sp-01`, before runtime patch 0104, had 902). A two-slot listen
  game (`review-mp-02`): "Server cvar 'sv_cheats' changed to 0" from the menu script a few seconds in, cheats off at the
  start and the end; VR refused natively ("VR works in single-player games only: the game has 2 player slots"); the RT
  light tool at `sbox_maxsents 2` makes two lights and the third gets the stock limit notice. The same two-slot game again (`review-mp-03`): the sky editor spawns for the listen host (an administrator) and the cleanup takes it. The Mesh Separator's editor flow (`out/msep/poc_editor.py`, `review-editor-01`): a left click opens the editor on the ragdoll, a 224-triangle piece detaches and is placed in place (within the new 64-unit rule). A simulated VR session (`tools/vr_session.py --simulate`, `out/vr/q/review-sim-02`): its start passes the native single-player gate, 2,317 frames rendered at the simulated 90 Hz, none submitted, OpenVR never loaded, no Lua error, a normal quit.

- The follow-up of 2026-11-16, a distant RT light: `test_remix_light_limits.py`'s `distant_sun` scenario and its map-lights source check; in the PoC the saved map-light Brightness stays as it was while `Light2RTX.EnvMuted()` turns on and off with the light ([report](handover/review-fixes-report.md)).

## A window when RTX is left without its loader (Claude, ADR 0235)

- [`test_leftovers_popup.py`](../tools/tests/test_leftovers_popup.py.md) with
  [`leftovers_popup_harness.lua`](../tools/tests/leftovers_popup_harness.lua.md): the client window's gates (RTX start,
  the loader present, another machine's server, the server's removal, Don't show this again), its text, the journal's
  lists, the buttons, without a journal, and the window's limits on files and pages.
- [`test_leftovers_lua.py`](../tools/tests/test_leftovers_lua.py.md): the state the server writes in each of the
  clean-up's scenarios, and the short window it sends after a removal, run in a mocked client realm (lines of at most
  254 bytes, the window's exact source); the helpers in [`leftovers_test_lib.lua`](../tools/tests/leftovers_test_lib.lua.md).
- In the PoC: `out\msep\poc_leftovers.py` (scratch) showed both windows in gm_construct at 1920 × 1080: the long one after
  `winmm.dll` and the RTX client module were deleted (760 × 624 px, every line visible, the journal's lists), the short
  one after `winmm.dll` alone was deleted (the package removed, 1,910 files; 560 × 198 px, sent by the server to a
  client realm in which the companion never ran); in a two-slot listen game (`out\msep\poc_leftovers_listen.py`) the
  host saw both, by screenshot ([report](handover/leftovers-popup-report.md)).
- Since [ADR 0459](decisions/0459-the-leftovers-window-names-the-missing-loader-file.md) the window also shows when one of
  the loader's two files is missing and this branch's game needs it. The harness covers each branch with each file; it was
  not run in a game. To see it: on a copy of the public build, delete `bin\win64\wsock32.dll` after an RTX start and load
  a map in single-player.

## Linlong's PBR retuned (Claude, ADR 0236)

- No test in the gate: the layer is content. In the user's field game (4K, RTX), through rpai's console bridge and a
  camera framed on her bones: her live texture hashes equal the pack's predictions (9 of 9 drawn sheets); a plain red
  hair albedo removed the hair's blocks; one capture run of the shipped layer, no layer, S, SP and AI (three views,
  the shipped state again at the end) measured the change against no layer and the fine relief (band-passed
  lightness): shipped 2.6-4.7/255 and +2-5%, SP 3.7-6.0/255 and +6-10%, against 1.6-3.6/255 between two shots of the
  shipped state. Variants were swapped into the shipped mod's own layer and both of its text files put back byte for
  byte ([report](handover/linlong-pbr-tune-report.md)).
- `skills/mmd-remix-pbr/scripts/even_albedo.py` reproduces the tested hair copies byte for byte; `tools\inputs.py
  verify` checks the part's new files.

## Debug views through the debug module's developer gate (Claude, ADR 0237)

- **In the gate.** [`test_rtxdebug.py`](../tools/tests/test_rtxdebug.py.md) compiles and runs the debug module's
  `render_policy_test.cpp` and `session_policy_test.cpp` (`/W4 /WX`). The first is the regression: behind the
  developer gate a debug view goes through the Remix API, without it to `RemixConfig` (also for a remote insecure
  server with `sv_cheats 1`, a local game without `-insecure`, and one with `sv_cheats 0`); a copy of the route that
  sends every write to `RemixConfig` (the module before patch 0004) fails it, and so does one that sends every write
  to the API. The test also checks that the checkout is its four patches' result, that `provenance.json` and
  `tools/ci/pins.json` record it, that the fixes part stores the recorded build, and that the module calls only
  `SetConfigVariable` on the interface it initializes with its own headers.
- **In the PoC.** Hold `out\r10\poc.lock`, install a package built from the branch (`build_package.py --out
  out\dbgview\pkg`; the PoC's `config.json` is kept by `--replace-config` and put back afterwards), and run two
  sessions on gm_construct with `--addons`, `--camera 823,-657,-79,0,0,0`, `--hide-hud`, the sky held (`--console
  "nativeloader_sky_time_passes 0"`, `"nativeloader_sky_time noon"`, `"nativeloader_weather_seconds 0"`,
  `"nativeloader_weather clear"`; the driver writes the field's settings back before the quit) and
  `--lua tools\qa\debug_view_probe.lua --lua-shots 240 --screenshots 0`: one with `--extra=-insecure`, one without
  (a first `--lua` file that sets `NL_DBG_PREFIX` keeps the second run's JPEGs apart).
- **What to check.** With `-insecure`: `NL_DBG status` has `can_mutate` true, `NL_DBG remixconfig false`,
  `NL_DBG set true` with the override's `route` `remix_api`, `NL_DBG restore true`; the `view23` capture differs from
  `before` by tens of levels (56.7/255 per pixel on 2026-11-16) and `restored` matches `before` within capture noise
  (about 1/255). Without it: `can_mutate` false, `NL_DBG set nil | ...` naming the developer gate, and the three
  captures within noise of each other. Copy the JPEGs from the PoC's `garrysmod\screenshots` into the evidence and
  remove them there.

## The second load speed-up round (2026-11-16)

- **Lua under LuaJIT:** [`test_hotloader_library_refresh.py`](../tools/tests/test_hotloader_library_refresh.py.md)
  (a single-player catalog builds nothing, a multiplayer catalog of 93 messages builds once after the tick, manifests
  decoded once; the shipped `sharing.lua`'s receivers, `readRig` and the host-only `HostReady`);
  [`test_mmd_lazy_load.py`](../tools/tests/test_mmd_lazy_load.py.md) (the warm characters queued in a game a player
  hosts, `server_dedicated` and `server_host_ready`).
- **C++ (CTest):** `nl_fs_accel_tests`: junctions (live, to a missing folder whose parent exists, to one several
  missing folders deep) and, where the account may create one, an absolute directory symbolic link, each answer
  compared with Windows' own for opens and attribute queries; links that are not cached (a file target, too many); a change behind a link drops that link and
  only it.
- **Field** (the user's game, with their standing permission; the main checkout's `out/load-speedup-2/tools`):
  back up `native-loader/config.json`, add the branch's `.gma` under `allow.local` (it outranks the Workshop copy;
  `nlctl plan` shows it ACTIVE), run `field_run.py --name NAME --maps modern_house,gm_construct --gap 10 --end-running`
  (it takes `out\r10\poc.lock`, ends a running field game with a console quit, puts `load_times.txt` and the game's
  settings back), then `phase_table.py` and `busy_stretches.py` on the run; `--probe --extra-lua verify_on.lua` turns
  the accelerator's verify mode on for the rest of the session (every answer compared with Windows: `disagreements`
  in the `NL_ACCEL` line). Put the config back byte for byte; a control run with the Workshop package also puts the
  Workshop's version back in place.

## The third load speed-up round (2026-11-17)

- **C++ (CTest):** `nl_fs_accel_tests` ([fs_accel](../fs_accel/README.md), `tests/test_prefetch.cpp`): list names; a
  record of synchronous and overlapped reads on generated files (the blocks, first-read order, a handle opened before
  the record named by Windows, the cache folder and unread files left out, the budget); the list's round trip and what
  it refuses; a read-ahead within its budget, clipped at a file's end, passing over a file of another size and a missing
  one.
- **Lua under LuaJIT:** [`test_arc9_icons.py`](../tools/tests/test_arc9_icons.py.md) (ADR 0240: client, through the
  render guard's wrapper, server, ARC9's entity generator, off), [`test_load_callbacks.py`](../tools/tests/test_load_callbacks.py.md)
  (ADR 0241: client and server timing, naming, the file and the originals put back, off),
  [`test_loading_status.py`](../tools/tests/test_loading_status.py.md) (`callbacks`, `prefetch`, `prefetch-off`) and
  [`test_load_accel.py`](../tools/tests/test_load_accel.py.md) (`menu-prefetch`, `menu-prefetch-off`).
- **Field** (the main checkout's `out/load-speedup-2/tools/field_run.py`, as in the second round, with the branch's
  `.gma` under `allow.local`): a warm start (`modern_house,gm_construct`) checks the console's new lines (`ARC9
  attachment icons not decoded` / `left to be decoded when first drawn`, `Lua callbacks that ran longest`, `what this
  load read is listed`, `reading ahead`) and the phases (`phase_table.py`). A cold A/B for the read-ahead: `--hold-lists
  --purge-list <the lists>` (no read-ahead; the files the lists name dropped from Windows' cache under the lock with
  `out/load-speedup-3/tools/purge_list.py`) against `--purge-list <the lists>` (the lists read ahead at menu start).

## The geometry workers sleep when idle (runtime patch 0105, ADR 0243)

- **Gate:** [`test_runtime_remix_workers.py`](../tools/tests/test_runtime_remix_workers.py.md): the helper's unit test
  compiled from the patch with MSVC (`/W4 /WX`, 156 checks: the window, a sleeper's wake and stop, a pool shaped like
  the runtime's that sleeps when idle and wakes for each task, tasks at the window's edge, workers that cannot steal,
  stops); with a local clone of the fork, `src/util`'s headers rebuilt from the base commit and patches 0001-0105 and
  a harness compiled against the real `util_threadpool.h` with the runtime's flags: 20,000 tasks, the idle workers'
  CPU time below 50 ms in 500 ms (`GetThreadTimes`), 200 tasks each to two sleeping workers (median wake-up printed),
  1,500 tasks at the window's edge, stops with sleeping and polling workers; the same harness before 0105 fails only
  the idle check (about 1,000 ms of CPU in the 500 ms); the patch's wiring and the untouched high-latency mode.
- **The runtime's unit suite** (`meson test -C _CompRelease_x64 --suite dxvk` in the fork tree): `test_worker_idle`
  and upstream's `util_threadpool` (8 workers, 2,000 tasks, cancellations) pass. `test_remix_api_version` fails there
  with 0xC0000139 because the build folder has no `d3d9.dll` beside the test and Windows loads System32's first (it
  passes beside the built DLL); `test_remix_categories` cannot load `d3d9.dll` in its process, as before.
- **PoC:** [`tools/qa/remix_workers_session.py`](../tools/qa/remix_workers_session.py.md) with the package before and
  after (they differ only in `d3d9.dll`), alternating ABBA: the `geometry-processing` threads' CPU time in the main
  menu at start, in gm_construct (fixed camera, no HUD, `fps_max 0`) and back in the menu, at 1280x720; frame times
  over 60 s in the map at 1280x720 (CPU-bound) and 3840x2160 (GPU-bound). Run it on a quiet machine (no build, no
  other game; each session records the machine's busy share and such processes); it holds `out\r10\poc.lock` for one
  session at a time (exclusive create, then a gap so a waiting field run or lab goes next) and puts the PoC's
  `config.json` and GMod's video settings back before each release.
- **VR:** `tools/vr_session.py --package <A or B> --evidence <new folder> --seconds 60` on the Index, alternating:
  its `summary.json` `steady` window gives the pairs a second, reprojection, drops, GPU and render-thread CPU per pair;
  the workers' CPU over that window comes from reading the game's threads meanwhile (`GetThreadTimes`, as
  `remix_workers_session.py` does) and timing the probe's records in `console.log`.

## Hair and clothing leave out what nobody sees (ADR 0245)

- **Lua under LuaJIT:** [`test_hotloader_scene_visibility.py`](../tools/tests/test_hotloader_scene_visibility.py.md) loads
  the shipped `secondary_collision.lua` whole and runs its scene capture over stub entities: what is left out (no-draw,
  render mode none, transparent under an alpha render mode, scaled to nothing, no model, blank bodygroups read from
  generated MDL headers, hidden players and NPCs), what stays (alpha 0 under the normal render mode, the world, a bone
  follower of a visible model, characters this add-on draws, `MMDHLSceneStandIn`, a hidden ragdoll wearing drawn
  bonemerged models) and what comes back the tick after it is drawn again.
- **PoC** (`tools/poc_session.py run --addons --lua-shots`, holding `out\r10\poc.lock`, with a scratch driver attached
  that sends server and client Lua through the console, as `tools/qa/mmd_hotloader_session.py` does; the add-on as an
  extracted folder in the PoC's `garrysmod/addons`): Linlong spawned as a frozen ragdoll with every collision box ticked;
  a stock `male_07` ragdoll frozen with its spine at a skirt body at hip height, drawn, no-draw, drawn again, alpha 0
  under transalpha, render mode none and alpha 0 under normal; Enhanced Death Animations' helper made as the add-on makes
  it, at its blank bodygroup and with its mesh shown; a citizen killed beside her; Linlong killed as an NPC, its corpse
  animated by the add-on. Each step reads the character's `objectContacts`, `worldContacts` and `sourceMirrors` over
  2.5 s and the server's `mmdhl.sceneDiagnostics` (`hiddenEntities`, `excludedLivingObjects`, `objects`), and takes
  a screenshot. Run once with the published package (before) and once with the branch's (after).

## The DirectX level servers see (ADR 0246)

- **C++ (CTest `nl_client_catalog_tests`):** `test_prelude.cpp` drives the client prelude hook against a stand-in Lua
  state whose vtable lies in the test executable's data: the slots `prelude.h` names are where calls through the
  vendored `ILuaInterface` header land (IsClient 76, FindAndRunScript 97 at `0x308`, RunStringEx 111); refusals change
  nothing; the runner gets the state before the engine's `includes/init.lua`, then the engine's function gets the same
  arguments and its answer comes back; other files pass straight through; a second install keeps one hook;
  `calls_through_slot` finds client.dll's call that starts a realm in synthetic code and refuses look-alikes, and
  `confirm_engine_call` finds it in a real `client.dll` where `NL_CLIENT_DLL` names one (otherwise that case is skipped).
  `test_module.cpp` adds the module's contract (client realms of a verified start only, the verified prelude scripts
  only, the marker raw-set while they run, installed after verification and the pin from the engine's menu state).
- **Lua under LuaJIT:** [`test_multiplayer_dxlevel.py`](../tools/tests/test_multiplayer_dxlevel.py.md) runs the
  companion's `nativeloader/prelude/dxlevel.lua` in a stand-in client realm with only the engine's C functions
  (multiplayer 90, single-player and the switch 80, never lower, the same as `mat_dxlevel`, unreadable settings, once, server and menu
  realms untouched, a server's metamethods on `_G`); [`test_render_guard.py`](../tools/tests/test_render_guard.py.md)
  the guard's fallback (`dxlevel_fallback`, `dxlevel_multiplayer`, `dxlevel_present`).
- **PoC** (`tools/poc_session.py run --addons --lua <probe> --camera 823,-657,-79,0,0,0 --hide-hud`, holding
  `out\r10\poc.lock`; a scratch add-on in the PoC's `garrysmod/addons` asks each client for `render.GetDXLevel()` 2 s
  after it spawns and takes the client's report at `InitPostEntity`, refusing below 90): the published package and
  this branch's, single-player and `--players 2` (a listen server), and RTX off with and without `--extra=-dxlevel
  --extra=90`. The probe prints the level, `mat_dxlevel` by three routes, the `Supports*` answers, `NativeLoaderDXLevel`
  and, in multiplayer, switches `nativeloader_multiplayer_dxlevel` off and on with a re-check (`nldx_check`).
  `tools\compare_frames.py` compares the before and after screenshots of the same camera.
- Not covered: a remote dedicated server (C13's official one is no longer in `out`; a client that joins one needs
  `+net_usesocketsforloopback 1` for a server on the same machine).
- **Remote dedicated server** (2026-11-18, added afterwards): the official Garry's Mod Dedicated Server (app 4020,
  `x86-64`, installed anonymously with steamcmd into the main checkout's `out\dx\srcds`), started vanilla on loopback
  (`-ip 127.0.0.1 -port 27038 +sv_lan 1 +sv_allowcslua 0`, a hidden console of its own, `-condebug`) with the scratch
  check in its `garrysmod/addons`; the PoC client (RTX, the published package) started by `poc_session.py` with no map
  and `+net_usesocketsforloopback 1 +connect 127.0.0.1:27038`, holding `out\r10\poc.lock`; the switch set for a run in
  the PoC's `cfg\client.vdf` and put back. `poc_session.py --lua` cannot run there (`sv_allowcslua 0`): the check's
  client file, which the server sends, prints the realm's state. Runs: switch 1 (admitted at 90), switch 0 (kicked at
  80), RTX off (admitted at 95). Not covered: another machine, `sv_lan 0` with Steam authentication, the server browser.

## Queued render calls checked before the game leaves threaded rendering (ADR 0247)

- **C++ (CTest `nl_engine_guard_tests`):** `test_queue_check.cpp` finds the material system's layout once in an
  installed game's `materialsystem.dll` (the path in `NL_MATERIALSYSTEM_DLL`, else `GarrysMod_PoC` and then `GarrysMod`
  in the Steam libraries the registry names; it returns without checking on a machine without the game), and checks
  the judge on real memory (a live object, a freed-like block, null, a writable table, a constant table whose slot 3
  is not code, reserved memory), unlinking first, last, all and across several lists with the drop limit, broken lists
  left alone (outside the arena, a cycle, a tail that is not the last element, a tail without a head), appending, RTTI names, no install
  outside a Remix start, and the module's contract.
- **PoC** ([`tools/qa/queue_check_session.py`](../tools/qa/queue_check_session.py.md), holding `out\r10\poc.lock`):
  the package installed with `poc_session.py install --allow-local`, then a test session (`-nl_queue_check_test`:
  each check first queues one call whose object is gone and must drop it) and a plain one, each RTX on with the
  package's add-ons, `gm_construct`, `map gm_flatgrass`, `disconnect` and quit; it counts the console lines, keeps the
  PoC's `render-queue-check.log`, restores the PoC and checks `user.conf`. A pass: no crash, the test call dropped at
  the level change and at `disconnect`, nothing dropped in the plain session.
- Not covered: the field crash itself, which the PoC never reproduced (the series of 2026-11-15), and stale calls that
  the render thread or the material system's own flushes run.

## Queued render calls checked again while the game runs them (ADR 0254)

- **C++ (CTest `nl_engine_guard_tests`):** `test_run_check.cpp` runs engine-like call lists (each call's 32-byte object
  in the arena and its element after it, as GMod lays them out) through `Run::step` as `CallQueued`'s loop would:
  nothing changes when nothing is written over; the field's case (a call writes a heap block's address over a later
  element) is put back and the call runs, its record naming the calls run before it; a call whose object or the bytes
  before its element changed is skipped; a call's change of its own link is put back; a nested run and a link leading
  back never run a call twice; calls appended during the run are followed, strangers judged, links out of the arena
  ended; a list the check could not keep runs as strangers; events past the record limit are counted; another
  thread's step and an idle run only call. The rewritten dispatch is executed as machine code: the engine's loop in a
  page of its own runs a list as the engine does, then with its dispatch rewritten to a slot from `allocate_near` runs
  the field's case through `step`, and the original bytes come back. `test_queue_check.cpp`'s layout test also finds
  `CallQueued`'s dispatch in the installed game's `materialsystem.dll` with the engine's ten bytes (+0x31040).
- **PoC** (`tools/qa/queue_check_session.py`): the test session (`-nl_queue_check_test`) also queues a pair whose first
  call writes over the second's element during the run; a pass: the console's "the run check put back the test call"
  at the level change and at `disconnect`, the log's run records marked "(the test call)", no crash. The busy kind
  crowds the second map ([`queue_busy_server.lua`](../tools/qa/queue_busy_server.lua.md)) for `--busy-seconds` before
  `disconnect`; any run record it logs is a real one.
- Not covered: the field's writer itself (the busy session tries to reproduce it; the field's own sessions log it with
  the calls run before), the render thread's runs in normal frames, and an object written over with bytes that still
  look the same in its first 32.

## Which sky a map shows (ADR 0249)

- **LuaJIT** ([`test_companion_sky.py`](../tools/tests/test_companion_sky.py.md)): `nativeloader/map_sky.lua` alone
  (ids, sky names, map names, titles cut at whole UTF-8 characters, texinfo sky flags, an LZMA lump's stream, every
  refusal of a sky file, the priority order, `resolve` for each choice, single-player and not) and the companion with
  GMod mocked, the BSP built with a `sky_camera` and texinfos, sky faces, sky files, engine convars and the chat:
  the RTX sky by default and the chat line for a map with a 3D skybox, a 2D sky only, missing sky textures and no sky
  faces, and with the line turned off; the map's own sky chosen (`rtx.skyMode 0`, the map's sun back, `r_3dsky 1`
  between `rtx_show_3dsky_warning 0` and its old value, the PAS switches, the record of the old values, the choice in
  `sky_maps.txt`), the RTX sky and `auto` again (everything put back, the choice forgotten), the saved choice from the
  next map's first frame; a 2D-only map and a 3D skybox at scale 64 (no engine change; the limit said); the map's own
  sky on a map without one; a weather change on the map's own sky (the RTX sky until the next map, the engine put
  back, the choice kept) and the choice made again; sky files (a skybox by name in a single-player game, another file
  by its id, an offered file, the bad ones left out, a multiplayer game skipping the skybox); a fixed add-on sky
  (ADR 0248 kept, `rtx` replacing it, `auto` waiting for the next map); the engine values an earlier map changed put
  back at the next start, and at `ShutDown`; the panel's This map and Other maps lists and checkbox.
- **Translations**: `python tools\companion_i18n.py check` (every new text in the six catalogs); the UI harness looks
  up "Sky and weather" (the old "Sky" label is gone).
- **PoC** (holding `out\r10\poc.lock`; the PoC's package of 2026-11-18 with the branch's `nativeloader_sky.lua` and
  `map_sky.lua` over the deployed ones through a temporary `garrysmod/addons/zz_nlsky_dev`, whose path names
  `nativeloader` as the guard's exemption expects; a temporary `zz_nlsky_skyfile_test` with a sky file for
  gm_flatgrass; both removed afterwards): probes P1-P3 (the runtime's handling of the 3D skybox, the PAS, `sv_skyname`)
  and sessions P4 with `--lua out\map-sky\probes\p4_<session>.lua --lua-shots`: gm_construct (the default and its
  chat line, the map's own sky with its 3D skybox city, the saved choice at the next start, `auto`; `overcast` on the
  map's own sky showing the RTX sky until the next map, then `rtx` and `map` showing it again), gm_flatgrass (the
  sky file's skybox above the RTX sky, `rtx`, the map's own sky with its grass and hills), gm_moon_surface (Workshop
  2984537655 mounted with `--mount-workshop`: a 2D sky only), gm_stelliferous with its remaster's add-on (Workshop
  3450250071: the add-on's fixed sky and the chat line naming it, `rtx`, `auto` and its line that the add-on's sky
  returns at the next map's start). The chat line is shot from the chat box's history (`chat.Open(1)`). The guide's
  Sky and weather picture: `tools/qa/guide_shots.lua` with `NL_GUIDE_SET = "tab"` and `NL_GUIDE_TOOL_WIDTH = 800`
  (the panel fits at 1920x1080), drawn by `tools/guide_annotate.py --shots out --only sky_weather`.
- Not covered: the six languages in the game (the catalogs and the harness are), a multiplayer game's skipped sky
  file in the game, a map whose entity lump is compressed (`util.Decompress` on Source's LZMA lump).

## Hide yourself during camera motion (ADR 0250)

- **LuaJIT** ([`test_motion_camera.py`](../tools/tests/test_motion_camera.py.md)): the motion importer's
  `cl_camera.lua` with GMod mocked, each frame in GMod's order (`Think`, `CalcView`, the flashlight's question,
  `RenderScene`, the scene, `PostRender`), the camera path through the add-on's own net handlers: the option on by
  default; your body, active weapon, worn model and the RTX fixes' body and weapon copies hidden only while a camera
  frame draws, the holstered weapon left as the server keeps it, nobody else hidden, your flashlight dark and another
  player's lit, `drawviewer` kept; nothing hidden between frames; back the next frame after the server's stop, the
  camera toggle, unticking, a camera that fails (its dancer removed) and a shutdown mid-frame; a frame without
  `PostRender` undone by the next `Think`; the debug preview keeping you when it orbits you; a part someone else hid
  left hidden, a death ragdoll hidden, the dancer never; the checkbox in the Camera tab and both texts in nine
  languages. [`test_flashlight.py`](../tools/tests/test_flashlight.py.md) `hidden`: `RTXFlashlightHidden` keeps the
  light on but dark and unmeasured, others lit, back as it was, dark when switched on while hidden. Both fail on the
  code before. `test_addon_i18n.py`: the two texts in every required language.
- **PoC** (`tools/qa/mmd_player_session.py --camera --no-steps`, holding `out\r10\poc.lock`; RTX on, the package's
  add-ons, gm_construct; the branch's package): the probe's per-frame samples and five screenshots of the same still
  camera shot: hidden (`camera_hidden`), unticked (`camera_unticked`), the camera's last view drawn in third person
  after the stop (`after_stop_same_view`), and with an imported character as your player model, hidden and unticked
  (`mmd_camera_hidden`, `mmd_camera_unticked`); the RTX flashlight's radiance from `RemixLight.UpdateSphere`; the toggle,
  the dance's natural end and its dancer removed; the order of `Think`, `CalcView`, `PreRender`, `RenderScene` and
  `PostRender`. `--copies` adds the RTX fixes' body and weapon copies ("Local player shadow"); `--hide-off` is the
  control (the option off for the whole run). Results in the handover report (runs 2-4).
- Not covered: a multiplayer game (other players seeing you is by construction: nothing is sent), other add-ons'
  first-person bodies and outfits (none in the package), VR (its own view owns `CalcView`, so the camera's view and
  the hide do not run).

## Local player shadow's weapon copy and the scene capture (ADR 0251)

- **LuaJIT**: [`test_pseudoweapon.py`](../tools/tests/test_pseudoweapon.py.md) (new) runs the shipped
  `rtx_pseudoweapon.lua`'s `Think` with the tool gun as a scripted weapon in first and third person and as an engine
  weapon: no `DrawWorldModel`, no model drawn, no render call, the player's and the weapon's bones set up on every
  call; and the copy's own draw (`draw`): its private textures made at the first draw with the legacy
  `rtx_pseudoweapon_unique_hashes 0` and used, the material overrides put back, the materials registered once their
  hashes are known, new textures at the next draw after a weapon change. It fails on the file before the fixes, and
  `draw` on the file with ADR 0251 alone. [`test_hotloader_scene_visibility.py`](../tools/tests/test_hotloader_scene_visibility.py.md)
  `no_scale` (new): a sprite and a studio model without a model scale stay in at their size, a blank model and a no-draw
  sprite are left out, the capture goes on; it fails on the file before the fix with the field's
  `attempt to compare nil with number`.
- **PoC** ([`shadow_copies_session.py`](../tools/qa/shadow_copies_session.py.md), new, holding `out\r10\poc.lock`; RTX on,
  the package's add-ons, gm_construct): the copies switched on and off mid-session in first and third person
  (`--order`; `diagnose` leaves out the weapon copy's parts one by one, `verify` checks ADR 0251 and 0252), a screenshot and the frame times per step, the tool gun or the default weapon in hand (`--weapon`), the
  time of day held (`--hour`), an imported character as an NPC and as your own model (`--character`,
  `--player-model`), and the server's entities without a model scale. Runs before and after the fix in the handover
  report.
- Not covered: a multiplayer game, scripted weapons other than the tool gun, Customisable Weaponry 2.0 (its `WMEnt` no
  longer updated by the copy in first person), the weapon copy's private textures (`rtx_pseudoweapon_unique_hashes 1`),
  the field install.

## The sky's chat line off by default (ADR 0253)

- **LuaJIT** ([`test_companion_sky.py`](../tools/tests/test_companion_sky.py.md)
  `test_the_chat_line_is_off_by_default_and_a_saved_old_default_goes_off_once`): no chat line in a new player's game,
  the console's line kept; a saved `nativeloader_sky_message 1` from before goes to 0 once and the marker is written;
  with the marker a ticked line shows. The other map-sky scenarios start with the line ticked.
- Not covered in a game: the chat line's absence is the old `nativeloader_sky_message 0` path, which ADR 0249's PoC runs
  covered; the one-time switch-off ran only under LuaJIT.

## Workshop models installed several at once (ADR 0255)

- **LuaJIT**: [`test_hotloader_workshop_install.py`](../tools/tests/test_hotloader_workshop_install.py.md) (new) runs the
  shipped `workshop.lua` with the native transfer and asset check instrumented: eight models with shared textures install
  with every file moved once, four checks side by side, no file before its model's install record, a few state writes
  and library updates through `library.Add` without a rebuild per model (`parallel`, which fails on the file before
  the change: one check at a time); a failed commit of a shared texture, the model waiting for it, a check that passes
  alone and an invalid model (`failures`); a changed file replaced alone (`replace`); `library.Add` listing what a
  rebuild lists from the new models' files alone (`library_add`). Its source checks: the natives' commits and asset
  checks start with `BackgroundWork`, a spawn's load does not.
- **PoC** ([`pack_install_session.py`](../tools/qa/pack_install_session.py.md), new, holding `out\r10\poc.lock`; RTX
  on, the RTX package and a content pack as local packages, gm_construct): the pack's models installed into a fresh
  library or one the size of the user's (`--seed-library`: 220 characters' manifests and settings and 20 props), with
  the spawn menu open on the Model Hotloader's tab (`--spawnmenu`); every frame's time, each model's install, the
  install's native steps (`trace`) and what took the time in long frames. A branch's `library.lua` and `workshop.lua`
  can run over a package's (`--hotloader-lua`). Runs before and after the change in the handover report.
- Not covered: the field install, a multiplayer game (a listen server's host approving models, a dedicated server's own
  installs), a computer with few threads (one check at a time, as before), a pack whose models fail to install.

## The render guard inside DLib's hook library (ADR 0256)

- **LuaJIT** ([`test_render_guard.py`](../tools/tests/test_render_guard.py.md)
  `test_the_guard_takes_its_place_in_dlibs_hook_library`): the harness's stand-in takes the hook table over as DLib does
  (`dlibTakeover` in [`render_guard_harness.lua`](../tools/tests/render_guard_harness.lua.md)). `dlib_hooks`: the early
  guard, then DLib, then add-ons through DLib, the gamemode's loading events, frames: MineMod's line kept off, the
  effects inert, a failing render callback contained and stopped, DLib's priorities and disabled hooks kept,
  `NeedsDepthPass` false, `hook.GetTable()` unchanged, slow callbacks named, the off switch. `dlib_hooks_multiplayer`:
  DLib before the late route's install. Both fail on the guard before the fix.
- **PoC** (2026-11-21, a driver under the worktree's `out/dlib-poc`, holding `out\r10\poc.lock`, the PoC's state moved
  aside and put back): the published package and the branch's, each with and without the real DLib (Workshop
  1153306104 as a loose add-on), and a test add-on (a MineMod stand-in at `lua/mc/cl_resource_packs.lua`, an effect
  stand-in at `lua/postprocess/pp_ssr.lua`, a `NeedsDepthPass` hook, a failing `PostRender` callback), gm_construct, a
  report Lua after 45 s. Published + DLib: MineMod's line, the effect and the depth pass in all 909 frames, the
  failures uncontained, no guard record; the branch + DLib: none of them, `hook_library` `DLib`, the callback stopped
  after three failures; without DLib both packages alike. Results in the
  [report](handover/dlib-hooks-report.md).
- Not covered: the real MineMod (its stand-in only), a multiplayer game with DLib, ULib (a likely case of the same
  kind), a DLib reloaded by autorefresh in a game.

## The render guard inside ULib's hook library (ADR 0257)

- **LuaJIT** ([`test_render_guard.py`](../tools/tests/test_render_guard.py.md)
  `test_the_guard_works_inside_ulibs_hook_library`): the harness's stand-in does what ULib's hook library does
  (`ulibTakeover` in [`render_guard_harness.lua`](../tools/tests/render_guard_harness.lua.md)). `ulib_hooks`: the early
  guard, then ULib, then add-ons through ULib at its priorities, the gamemode's loading events, frames: MineMod's line
  kept off, the effects inert, failing render callbacks (before ULib and after it) contained and stopped, ULib's order,
  monitors and value rules kept, `NeedsDepthPass` false (also where only the gamemode asks), `hook.Call`, `hook.Add`,
  `hook.GetTable()` and `hook.GetULibTable()` unchanged, hooks added later (also through a kept reference to ULib's
  `Add`) protected, slow callbacks named per frame, the off switch. `ulib_hooks_multiplayer`: ULib before the late
  route's install, its dispatcher untouched. Both fail on the guard before the fix; six step-backs of the fix each fail
  one of them. [`test_lag_report.py`](../companion/tests/test_lag_report.py.md) `ulib_guard`: the lag report times a
  ULib record that holds the guard's wrapper and gives the record back; fails on the lag report before the fix.
- **PoC** (2026-11-21, a driver under the worktree's `out/ulib-poc`, holding `out\r10\poc.lock`, the PoC's state moved
  aside and put back): the published package and the branch's, each with and without the real ULib (Workshop
  557962238 as a loose add-on), then the branch's final build again; a test add-on (a MineMod stand-in at
  `lua/mc/cl_resource_packs.lua`, an effect stand-in at `lua/postprocess/pp_ssr.lua`, a `NeedsDepthPass` hook, a
  `PostRender` callback failing ten times, HUD hooks at ULib's five priorities, a 5 ms HUD hook, a lag report run),
  gm_construct, 1600x900, a report Lua after 45 s. Published + ULib: MineMod's line, the effect and the depth pass hook
  in all 1,517 frames, all ten failures uncontained, no guard record (screenshot: the line in the middle of the
  screen); the branch + ULib: none of them, `hook_library` `ULib`, the callback stopped after three failures, ULib's
  order kept, the 5 ms hook named by the guard and timed by the lag report through the guard's wrapper (screenshot:
  nothing in the middle); without ULib both packages alike. The branch's final build again, with and without ULib:
  the same (1,678 and 1,642 frames). Results in the [report](handover/ulib-hooks-report.md).
- Not covered: the real MineMod (its stand-in only), ULX itself (ULib alone), a multiplayer game with ULib from a
  server, ULib and DLib in one game (by the source, DLib's library is kept and ULib's does not take over).

## The library window's rows added alone (ADR 0258)

- **LuaJIT**: [`test_hotloader_library_rows.py`](../tools/tests/test_hotloader_library_rows.py.md) (new) runs the
  shipped `library.lua` and `ui.lua` with Derma instrumented (a stand-in `DListView` with GMod's `Lines` and `Sorted`):
  after characters reach the library through `library.Add`, new ones or ones a package takes over, the open window
  brings their rows up to date without clearing its list and shows exactly what a window built afresh in the same view
  shows (every row in order with its columns, tooltip, badge, fonts and GUI Scaler's mark; the selection, count,
  details and folder tree), in every folder, Workshop view and search, an empty view, with several rows selected, and
  over 150 random libraries and batches (234 updates as rows, 33 that had to rebuild); a row that has to go, a rename,
  a favourite, a move, a full rebuild, translated names, more updates than the record keeps, a column sort, a changed
  folder, the deleted view and the props and scene tabs still build the list again; a package's count alone relabels
  its node in the folder tree, a new package builds the tree again. The incremental scenarios fail on the window
  before the change (it built the list again). While it was written, 22 deliberately broken copies of the two files
  each failed a scenario.
- **PoC** ([`pack_install_session.py`](../tools/qa/pack_install_session.py.md), `--seed-library` with the user's 220
  characters, `--spawnmenu`): the RTX package of ADR 0255 with each branch's `library.lua`, `workshop.lua` and `ui.lua`
  (`--hotloader-lua`, now with `ui.lua`), before and after, back to back; the probe lists each update of the window with
  its frame (`library_updates`), each library revision and when the window was shown or hidden, and keeps the spawn
  menu open while it runs. Runs in the handover report.
- Not covered: the field install, GUI Scaler in a game (its mark checked under LuaJIT only), a multiplayer game's
  server-approved models (they reach the library by full rebuilds, unchanged).

## Built animations shared across an imported character's carriers (ADR 0259)

- **LuaJIT**: [`test_motion_skeletons.py`](../tools/tests/test_motion_skeletons.py.md) (new, 7 tests) runs the shipped
  `sh_core.lua`, `sv_cache.lua` and `sv_skeletons.lua` over an in-memory `data/` with rig manifests made as the
  Hotloader writes them: a resized carrier finds the build (the same file name, listed, accepted) and a head turned
  half a degree does not; float noise of a millionth matches, a thousandth does not; a new import, materials,
  attachments, name, donor hash and fit generator share the builds, other morphs, profile, role, bones or Reference
  offsets do not; the next session matches from the skeleton file after the build model's rig is gone; the migration
  joins two carriers of one skeleton under the one with more builds, renames the other's current-format file unless
  the name is taken, leaves an earlier-format file, another skeleton, a carrier without its rig and a Source model
  alone, merges the mappings (the kept one's win), runs through the stepped timer and never again; a lookup completes
  it at once; mappings follow the character. [`test_motion_server.py`](../tools/tests/test_motion_server.py.md)'s
  `build_model` drives `sv_commands.lua`: a build solved on one carrier is written under the build model's name with
  `built_on`, another carrier dances it, a model outside the group does not, a mapping change through any carrier
  removes the shared build and sends one replica message per carrier, Clear for one carrier removes it. The new
  scenarios fail on the code before; three broken copies of `sv_skeletons.lua` (no build model, a tolerance a hundred
  times looser, morphs left out of the family) each failed a scenario.
- **Offline, a copy of the user's data**: `sv_skeletons.lua`'s migration under LuaJIT over the field's 668 rig
  manifests, its expression mappings and empty stand-ins of its 286 built files (out\mmd-built-keys, the field only
  read): 30 rig reads, 24 skeletons kept, 5 carriers joined, 3 builds renamed, 3 left (the kept carrier had the motion);
  the 213 files of the earlier format untouched.
- **PoC** ([`mmd_player_session.py`](../tools/qa/mmd_player_session.py.md) `--carriers build`, then `--carriers find`
  in a new game with the same `--data`): the PoC library's imported character (Linlong) built the test dance in 2.3 s;
  the same character at 1.25 times its size (a new carrier, `eec7a2ea...`) and, in the second game, at 1.5 times
  (`cf161f4e...`, a carrier the PoC never made; the library is restored between runs) found the build of the first
  carrier (`53f26d7c...`) through the skeleton file and danced it with no build started, its hands raised 11-13 units
  into the held pose. One start of the second game crashed before the main menu (0xC0000005 at address 0: Chromium's
  `chrome_elf.dll` called through a null pointer inside the signature check NVIDIA NGX ran, no add-on loaded yet) and
  was run again.
- Not covered: the field install (the migration runs there at the first map start after the update), a re-import or
  Hotloader update in a game (their carriers' rigs measured offline, matching under LuaJIT), multiplayer, and a client
  replica played on another carrier (the server's pose plays, as for any build of an earlier session).

## The disk space notice (ADR 0260)

- **C++**: `loader/client/tests/test_disk_space.cpp` (new, 4 tests, in `nl_client_catalog_tests`): each package's
  payload folder and other files summed apart from a generation (a payload path in other letter case counted in, a
  sibling folder sharing the prefix not, a package the generation does not list left out, a duplicate id counted once);
  sizes saturate instead of wrapping; `drive_space` answers for the current folder and nothing for a volume that does
  not exist; `module.cpp` registers `disk_space` in the menu API only and fills the footprints at its verification.
- **LuaJIT**: [`test_disk_space_notice.py`](../tools/tests/test_disk_space_notice.py.md) (new, 10 tests) runs the
  shipped `nativeloader/menu/disk_space.lua` in a mocked menu realm
  ([`disk_space_harness.lua`](../tools/tests/disk_space_harness.lua.md), 8 scenarios): the loader's refusal (its own
  words in `status.json`) shows what was needed, kept and free and how much to free, rounded up, a size's number and unit
  joined by a no-break space; a full disk while unpacking (Windows error 112 or 39) shows its card; too little space for
  the largest package shows the warning, Don't show this again keeps it away (a cookie), the reset command brings it
  back, a failure card shows anyway; enough space shows nothing; an older client module without `disk_space` still
  explains a failure, its drive from the runtime folder; other failures and other realms show nothing; the previews show
  each card and leave the real state; the cards follow the player's language with translated units; the script
  compiles; the loader's wording the script reads is pinned to `loader/core/src/deploy.cpp` and `fs.cpp`. The no-break
  space check fails on the script without it.
- **Translations**: `tools\companion_i18n.py check` passes, 799 strings in each of the six languages; `%s GB` and
  `%s MB` may stay as they are (Chinese, Japanese, Korean).
- **PoC, a real RTX start** ([`disk_space_session.py`](../tools/qa/disk_space_session.py.md), with `poc_session.py
  --menu-console`): the RTX client module's measure at the main menu, "drive H: has 137614 MiB free of 1907729 MiB;
  largest package gmod-rtx-remix: 2216 MiB; wanted free 2792 MiB; last deployment deployed" (Python: 139846 MiB free
  before the run deployed the 2.2 GB package), no card with that much space; the previews' screenshots in English
  (need, full, low: the text wrapped inside the card, the warning's two buttons side by side) and in Japanese (the
  same cards through Tahoma's font linking, lines broken between characters).
- Not covered: a real refusal by the loader in a game (the card reads its report, tested under LuaJIT with the loader's
  own words; the refusal itself is the loader's tests'), a first installation that does not fit (nothing in the game can
  show it), the field install, a 4K screen (the card scales by the screen height, as the companion's other notices).

## The queue flush and the target check (ADR 0261)

- **C++ (CTest `nl_engine_guard_tests`):** `test_target_check.cpp` (new): the functor classes classified by RTTI name
  and call code (every material-variable setter shape `materialsystem.dll` has, the string setter's included; other
  classes, other objects, wrong orders, other bases, `xmm0` arguments, no jump and bad offsets refused); the layout found
  in an installed game's `materialsystem.dll` (skipped without a game) and refused for this test executable and for
  copies whose getters are not the expected code; the judge on fake variables and materials in test memory (live; the
  variable's or the material's first word wrong; no array or no count; not in the array; the variable, the material or
  the array unreadable; no owner; unknown classes); the class cache and the game's resolver. `test_queue_check.cpp`:
  the queued context's flush found once in a synthetic image and never in its look-alikes (a call between `CallQueued`
  and `Unlock`, the wrong `Lock` or `Unlock` slot, another call target, two material system pointers, a match away from
  the function's start, two matches), found in an installed game's `materialsystem.dll` and not in `CMaterialSystem`'s
  vtable; `module.cpp` publishing `queue_flush`, `target_check`, `RunQueuedRenderCalls` (client and server realms) and
  the two new `QueueCheck()` numbers; the flush refused outside an install. `test_run_check.cpp`: the target judge
  asked right before each call (elements the check saw and strangers), gone targets skipped, counted, recorded and told
  as they happen, a variable an earlier call of the same run destroyed caught (with a fake judge and with the real one
  on fake memory), events past the record limit still told, and the queued context's flush executed as machine code
  (`Lock`, `CallQueued`, `Unlock` through stand-ins) with its run going through the step.
- **LuaJIT** (`test_texture_cleanup_flush.py`, new; replaced by
  [`test_cleanup_drain.py`](../tools/tests/test_cleanup_drain.py.md) when the drain moved into the fixes' module, ADR
  0262): the packaged `cl_rtx.lua`'s hook `RTXTextureCleanup_MapExit` cut out and run in
  `texture_cleanup_harness.lua`: the flush before the cleanup, the
  count line when calls ran, the cleanup skipped with one line when the flush returns false or raises, and the
  behaviour without the engine guard; and the surfaces: `module.cpp`'s fields, the driver's line and log counters in the
  formats the engine guard and the hook print, its `stale` and `stale-net` plans, the stale client's hook and lines.
- **PoC** ([`queue_check_session.py`](../tools/qa/queue_check_session.py.md), each run judged PASS or FAIL; RTX on with
  the package's add-ons, gm_construct, `map gm_flatgrass`, then `disconnect`):
  - `stale`: [`queue_stale_client.lua`](../tools/qa/queue_stale_client.lua.md) sets texture and integer variables of
    file-based and `CreateMaterial` materials at `ShutDown`, in the order that crashed (its hook before the fixes'
    one). A pass: exit 0, the hook's "Ran <n> queued render calls before the purge" at the level change and at the
    disconnect, the cleanup run, nothing skipped.
  - `stale-net` (`-nl_queue_check_no_flush`: the flush runs nothing and says it succeeded): the same setters reach
    `AllowThreading(false)` after the uncache. A pass: exit 0, the console's "Skipped <n> queued render call(s) on a
    material variable that was already gone", and each skip in `render-queue-check.log`.
  - `test` and `plain` as for ADR 0247 and 0254: the test call dropped and the test pair put back; nothing dropped or
    skipped in a plain session.
  - The driver copies each run's new crash dumps and the loader's session folders to `<run>\crash\` before the restore.
- Not covered: the fixes' console command `rtx_flush_textures` in the middle of a game (the render thread then runs the
  list unwatched), the render thread's own runs in normal frames, variables of other material classes, and the field's
  own sessions with imported characters (the reproduction is a hook that sets variables as the companion does, on the
  PoC with the field's exact fault).
- **The field install, once after the publish** (`out\qflush-field`): `poc_session.py --root <field install>
  --allow-steam-managed run --workshop --addons --no-window --map gm_construct --lua tools\qa\queue_stale_client.lua
  --before-quit-console disconnect` with the published package deployed: the flush ran 288 queued calls before the
  cleanup, the cleanup ran, a normal quit with exit 0 and no new crash dump.

## The cleanup's own drain (ADR 0262)

- **C++, standalone** ([`cleanup_drain_test.cpp`](../packages/fixes/licenses/oversized-skinning/cleanup-drain/tests/cleanup_drain_test.cpp),
  the fixes' sixteenth patch, [cleanup-drain](../packages/fixes/licenses/oversized-skinning/cleanup-drain/README.md)): the decision header `cleanup_drain.h` compiled alone with MSVC (`/W4 /WX /UNDEBUG`): a
  single-threaded material system (no copy asked); the first copy answering 1 with a count; the first -1 and the second
  1; the first 0 (refused with its reason, the second not asked); both -1; none loaded; a null between; the largest
  count; an empty reason for either answer; a reason without its NUL.
- **Python** ([`test_cleanup_drain.py`](../tools/tests/test_cleanup_drain.py.md), in the Release gate; it replaces ADR
  0261's `test_texture_cleanup_flush.py` and keeps its surface checks): the patch folder's files are the patch applied
  over lua-guards' `module.cpp`, and `pins.json` builds it last; `PerformTextureCleanup` asks the drain right after its
  two early returns and before `Starting cleanup`, the VRAM report, `ClearMapState` and `UncacheAllMaterials`, prints
  the refusal and count lines, and returns false on a refusal; the console command and the Lua global reach the uncache
  only through it; the drain asks `gmcl_` then `gmsv_nlengineguard_win64.dll` for the export, whose name and parameter
  types match `engine_guard/queue_check.cpp`'s; `cl_rtx.lua`'s hook calls `pcall(RTX_CleanupMapTextures)` alone; the
  regression above compiled and run on the header as the sixteen patches leave it; the QA driver's plans, line counts
  and verdicts for the stale and midgame kinds.
- **PoC** ([`queue_check_session.py`](../tools/qa/queue_check_session.py.md), each run judged PASS or FAIL;
  [`queue_midgame_client.lua`](../tools/qa/queue_midgame_client.lua.md) sets `$basetexture` and `$flags` of five
  file-based materials in the middle of a game):
  - `midgame`: the Lua global `RTX_CleanupMapTextures()` called in the same chunk as the setters. A pass: no crash, the
    cleanup's "Ran <n> queued render calls before the purge" and "Source material cache fully uncached" after the
    setters' line and before the global's `returned` line, `<n>` at least the setter calls the client printed and the
    "Ran" line before the uncache, nothing dropped, put back, skipped or purge skipped.
  - `midgame-console`: `nlqueue_touch;rtx_flush_textures` sent as one console line (the setters and the command in one
    pass of the command buffer), then a marker. A pass: the same lines after the setters and before the marker.
  - `stale` (ADR 0261's kind, now through the module) is judged the same way on the cleanup right after its restores:
    its "Ran <n>" line, at least two calls for each material restored, before its uncache line. A "Ran" line elsewhere
    in the console (the level change's cleanup prints one) does not pass it. `stale-net` must also show that cleanup's
    uncache line, the restores still queued.
  - Before ADR 0262 both mid-game kinds closed the game with exit 0xC0000005 (the Lua global 3 of 3, the console
    command 2 of 2, on the package of ADR 0261).
  - Results on the package built from the branch (evidence `out/cdrain-poc` of the main checkout), 15 of 15 PASS, every
    run exit 0 with no new dump: `midgame` 3 ("Ran 27" after 10 setter calls, the uncache, `returned true true`, then
    220 calls run before the disconnect's cleanup), `midgame-console` 3 ("Ran 25", "Starting cleanup (manual console
    command)", the uncache), `stale` 3 (29 materials, "Ran 274", the uncache), `stale-net` 3 (the uncache with the
    restores queued, 10 calls skipped and logged at `AllowThreading(false)`), `test` 1 (4 drops, 4 put back), `plain`
    1, `busy` 1 (two minutes crowded: nothing dropped, put back or skipped). The second series (one run of each kind)
    ran with the stricter verdicts above.
- **Field** (2026-11-23, the published package `0.0.0-dev.20261123212444+ec7d0621` deployed, gm_construct, each run
  ending with `disconnect` and a normal quit; scratch driver `out/qflush-field/field_run.py` of the main checkout, which
  runs `poc_session.py --root <field install> --allow-steam-managed run --workshop --addons --no-window` under the PoC
  lock): the Lua global in mid-game ("Ran 27", the uncache, `returned true true`), the console command in one console
  line ("Ran 25", "Starting cleanup (manual console command)", the uncache) and the map exit with setters queued right
  before it ("Ran 288", the uncache): each exit 0, no new crash dump, one flush line each in the field's
  `render-queue-check.log` and no event.
- Not covered: other code that keeps material variables across an uncache in the middle of a game; the render
  thread's own runs in normal frames (no longer needed for this cleanup); a refusal in the real game (it needs the
  engine guard absent or its flush off while queued rendering is on, covered only by the regression).

## Hiding the debug windows (ADR 0264)

- **LuaJIT** ([`test_motion_tab.py`](../tools/tests/test_motion_tab.py.md), scenario `debug_windows` of
  [`motion_tab_harness.lua`](../tools/tests/motion_tab_harness.lua.md)): the debug window's Hide windows button (in the
  button strip at the right, beside Next) hides it and the camera debug panel without closing them or sending
  `mmdvmd_debug_close`, with a notice naming the key that shows them again (the context menu's as bound, or the
  player's own); a preview step (`OpenDebugMenu`) leaves them hidden; `OnContextMenuOpen` shows both and gives the debug
  window `MakePopup` again (once; a second open takes nothing); `mmdvmd_debug_panels` with `0`, `1` and nothing; the
  player's key (`mmd_vmd_npc_debug_panels_key`) toggles once a press, not while held, not with a text field focused,
  not at all when unset; `mmdvmd_debug` shows them; with no window nothing counts as hidden; the five new texts in the
  nine catalogs, each `_fmt` text with one `%s`.
- **PoC** ([`mmd_player_session.py`](../tools/qa/mmd_player_session.py.md) `--debug-windows --no-steps`, the probe's
  `debug_windows` check; evidence `out/dbgwin` of the main checkout): debug mode on the test dance's first NPC at frame
  60, the camera panel ticked. Shown: both windows visible, the cursor on, the keyboard in the window. After Hide
  windows: both hidden, the cursor off (the game has the mouse), the keyboard out of the window, and the server still at
  debug frame 60 with the NPC's right hand where the frame puts it (the pose held); the same seven seconds later. Held
  context menu (`+menu_context`): both back, cursor and keyboard in the window; let go (`-menu_context`): they stay, the
  window keeps the mouse. `mmdvmd_debug_panels 0` and `1`, and `ShowDebugMenu` on hidden windows: as expected. Closed:
  debug mode ends as before (the server's debug frame cleared, the NPC back in its reference pose). Screenshots: the
  windows with the button, the notice, the posed NPC alone, the windows back.
- Not covered: a real key press for the player's own key (`input.IsKeyDown` is mocked in the harness; the game test
  sends console commands).

## A re-import looks at the model's folder again (ADR 0263)

- **C++, standalone** ([`game_rescan_test.cpp`](../packages/fixes/licenses/oversized-skinning/game-rescan/tests/game_rescan_test.cpp),
  the fixes' seventeenth patch, [game-rescan](../packages/fixes/licenses/oversized-skinning/game-rescan/README.md)):
  `game_rescan.h` compiled alone with MSVC (`/W4 /WX /UNDEBUG`): prefixes (hex case, length, a NUL, a texture
  identity's folder), names, sources (any case of `.pmx`, a NUL, a control character, 2048 and 2049 bytes), one file's
  names (separators, case, dot segments, a folder outside ASCII, another drive, a name that is not UTF-8), the
  identities a rescan lets go (by prefix, by the same model under another asset id, none without an identity),
  forgotten submissions, waiting views, the console line's name, one rescan a second.
- **Python** ([`test_game_rescan.py`](../tools/tests/test_game_rescan.py.md), in the Release gate): the folder's files are
  the patch applied and `pins.json` builds it last; the binding is registered and refuses what it does not take; the
  worker handles a `rescan` job before the identity logic; the regression above compiled and run; the driver's hook.
  `test_cleanup_drain.py` and `test_lua_guards.py` now check their patches by their place in `pins.json`, not as the
  last.
- **LuaJIT** ([`topbr_harness.lua`](../tools/tests/topbr_harness.lua.md) through `test_topbr.py`): the hook on
  `MMDHL.Imported` asks `RescanGameSource(source, "mmd/<first 16>/")` for a 64-digit id, forgets the asset's
  submissions and the progress batch's entries, and the next pass submits them again; a refused or failing rescan and a
  bad id (16, 63 or 65 digits, upper case, not hex) change nothing; a module without the function still resubmits.
- **PoC, before the fix** ([`game_rescan_session.py`](../tools/qa/game_rescan_session.py.md) `--expect-none` with the
  published package `0.0.0-dev.20261123212444+ec7d0621`; evidence `out/game-rescan/old1` of the main checkout): a
  game-rip character ("Character A", a Silver Palace rip whose `_N` and `_MRA` maps sit in a subfolder) imported without
  its maps, spawned: of its 28 materials 9 answered `none` (the parts the maps are for: face, skin, body, hair, its
  weapon, a pupil) and 19 stayed `waiting` (never drawn, so never asked). The maps copied in and the PMX imported again:
  the same asset id, the same 9 `none`, no "Imported game maps" line: the user's report, reproduced.
- **PoC, with the fix** (the package built from the branch; `out/game-rescan/fix2`, `fix3` and `fix4`, three runs, the
  same numbers each time): the same 9 `none` before;
  maps copied in and imported again: the same asset id, one `Game maps looked at again: <PMX> (8 textures)` line, five
  `Imported game maps` conversions and 6 materials `automatic` (both body sheets, the weapon, both hair sheets); the face,
  the skin and a pupil stay `none`, as the converter keeps face, eye and skin materials as Remix draws them. PASS.
- Not covered: maps copied into the folder without a re-import (taken at the next import or game, as before).

## An authored Remix mod in the Toolkit's format under the package (GitHub issue 14)

- **PoC, the published package** (`0.0.0-dev.20261124082855+6b799cdf`, runtime patches 0001-0105, the runtime of the
  issue's package; the probe that became [`authored_mod_session.py`](../tools/qa/authored_mod_session.py.md), evidence
  `out/issue14/run2` and `run3` of the main checkout): the Remix texture hashes of the crowbar's view model
  (`40E1336635659BEE`, `B82E3786629E13FC`) and of an oil drum (`80160066B663ED4E`) went into a mod in the issue's format
  (`over "mat_<hash>"`, an untyped `over "Shader"` with only metallic, normal and roughness `*.a.rtex.dds` maps), and a
  crate's (`BEEC6B226AF7AE99`) into a control mod in rpai's format. The Remix log: `[RTX Mod Load] mod=issue14_toolkit
  ... materials=3 ... textures=9`, `mod=issue14_control ... materials=1 ... textures=2`, no `USD mod worker failed`.
  Screenshots: the drum rusty without the mods, dark mirror metal with them, the same after 90 s of ToPBR at scope 2;
  ToPBR's `materials.usda` names none of the four hashes. The issue is not reproduced: the format applies, and ToPBR does
  not take an authored hash.

## The runtime merges upstream dxvk-remix main of 2026-11-23 (ADR 0265)

- **The runtime's unit suite** (`meson test -C _CompRelease_x64 --suite dxvk --no-rebuild` in the fork tree after the
  build, 80 tests): 77 pass under meson. `test_remix_api_version` fails in the build folder with 0xC0000139 (Windows
  loads System32's `d3d9.dll` first) and passes beside the built DLL with meson's library path: a 0.1000.0 or 0.1000.1
  client gets 328 bytes, 0.1000.2 344, 0.1000.3 376, the bytes behind each keep their canary, stock 0.6.x and other
  minors are refused. `test_remix_categories` cannot load `d3d9.dll` in its process, as before. `test_documentation`
  failed until `RtxOptions.md` was regenerated from the build (upstream's new options: the GPU-resident scene, the
  dissolve patterns, memory fault injection, particle birth masks), then passed. Upstream's new tests (spawn masks,
  memory diagnostics, the particle schema) and the fork's (`test_memory_stats_data`, `test_worker_idle`, the MMD alpha
  and option layer tests) pass.
- **PoC, the first build** (`d3d9.dll` `804b7da0`, package `0.0.0-dev.20261124093853+5dabbe61`): every session crashed
  at its first draws. `authored_mod_session.py` (evidence `out/authored-mod/final1`), release QA's first session
  (`out/qa-poc/up1123`) and the character test (`out/game-rescan/up1123`) left three minidumps with one stack:
  `std::system_error` (EDEADLK, 36) thrown under `D3D9DeviceEx::DrawIndexedPrimitive`, symbolized with the build's PDB.
  The cause and the fix are in the [report](handover/upstream-1123-report.md) ("Found in the PoC").
- **The unit suite again after the fix** (`d3d9.dll` `74115025`): 78 of 80 pass under meson; `test_remix_api_version`
  passes beside the built DLL; `test_remix_categories` as before.
- **PoC, the fixed build** (`d3d9.dll` `74115025`, package `0.0.0-dev.20261124095718+5dabbe61`):
  - [`authored_mod_session.py`](../tools/qa/authored_mod_session.py.md) (`out/authored-mod/final2`): PASS. The issue 14
    format loads (`materials=3`, `textures=9`; the control mod 1 and 2) and ToPBR takes none of the four hashes.
  - `release_qa.py` (`out/qa-poc/up1123-2`): `session` and `spawnmenu` PASS. `map-glass` (the pane breaks, no shards)
    and `spawned-glass` (no `procedural_shard_4`) fail as the published package does today (`out/qa-poc/glass-published`)
    and as both runtimes did on 2026-11-14 (open: the field run below rules out the module not loading as the whole
    cause). The settings check
    reported `nativeloader_sky_hour` `18.64` -> `18.639999`; the published package does the same in its `spawnmenu`
    session (`out/qa-poc/spawnmenu-published`, the PoC's saved hour first put back to `18.64`): the spawn menu's Time of
    day slider writes the convar's single-precision value back in the engine's `%f` form. Release QA's settings check
    now compares numbers at that precision too ([`release_qa.py`](../tools/qa/release_qa.py.md), a unit test for it).
  - `game_rescan_session.py` (`out/game-rescan/up1123-2`): PASS. Before the re-import 9 `none` and 19 `waiting`, after
    it 3 `none`, 19 `waiting` and 6 `automatic`, as for ADR 0263.
  - The seven sessions' Remix logs hold only the two error kinds the published package's logs hold, at the same rate
    (`GetShaderModule: Out of range of supported shader model`; device objects not disposed of at exit).
- **Performance, A against B** ([`remix_workers_session.py`](../tools/qa/remix_workers_session.py.md), evidence
  `out/remix-workers/up1123-ab`; A the published package, B this one; gm_construct at the queued-draws lab's view,
  frames timed for 60 s after 60 s; the machine 3-12 % busy before each session; every session ran its own `d3d9.dll`
  and put the settings back):
  - 4K map sessions in the order A B B A: frames A 12.26 / 12.19 / 15.13 ms and 12.04 / 12.00 / 14.71 (mean / median /
    p99), B 12.36 / 12.35 / 14.74 and 12.04 / 12.00 / 14.61: the same within the A runs' own spread (the GPU sets the
    pace). The game process used 226.7 % and 222.8 % of one core with A, 183.1 % and 197.4 % with B: about 15 % less CPU
    for the same frames.
  - 1280x720, the map part of one menu session each (A first, then B): A 152 frames a second (median 6.04 ms, p99 23.4,
    189 frames over twice the median), B 178 (5.45 ms, p99 9.8, 20). One pair only, in that order.
  - The geometry workers stay idle in the main menu with both (0.0 %), as since patch 0105.
- **Field, the published package** (`0.0.0-dev.20261124104734+42e4e1f8`; `release_qa.py --field`, one session per hold
  of the PoC lock, evidence `out/qa-field/up1123`): a first start deployed the previous package and downloaded the new
  one; then `session` and `spawnmenu` PASS, `map-glass` and `spawned-glass` fail as on the PoC (in `map-glass` the glass
  module loaded and no `procedural_shard` appeared: open), no crash dump. The Remix logs hold the previous package's
  error kinds in the field at the same rate (a texture too large for the staging memory, a non-invertible matrix, and
  the two of the PoC). `DXLevel_V1` 95 -> 90 was flagged with the previous package too (the level of an RTX start).

## Release QA's glass sessions measure the glass system (G1)

Release QA's `map-glass` and `spawned-glass` sessions failed on the PoC and in the field with every package retained
since 2026-11-14 (and, by their code, since G1 replaced Glass-Rewrite-Remix on 2026-11-01), while the glass broke: the
probes counted the old add-on's `procedural_shard` entities and spawned its `procedural_shard_4`, and G1 keeps no
entity for a broken piece, only pieces in each client's debris world ([report](handover/release-qa-glass-report.md)).
The 2026-11-14 reading (the glass module not loading) came from a baseline session that ended with 0xC0000409
before its probe ran.

- **The probes** ([`map_glass_probe.lua`](../tools/qa/map_glass_probe.lua.md),
  [`spawned_glass_probe.lua`](../tools/qa/spawned_glass_probe.lua.md)) count what the player sees of G1: the window G1
  tracks (`NLGlass.Client`) or the pane it spawned, tracks and draws (`gm_spawnsent nlglass_annealed_96x64`), the
  debris world's backend, the opening (the window's entity gone, or the glass left in the pane), the pieces created by
  one 357 round (`NLGlassDebris.Count()`), the frames that draw them (`NLGlassDebris.Stats()`, sampled every frame in
  `PostRender`) and, for the map, how many lie within 512 units of the window (`NLGlassDebris.Diagnostics`). They print
  `NL_QA_GLASS` JSON lines.
- **The rules** ([`release_qa.py`](../tools/qa/release_qa.py.md)): G1 running, a tracked window (or a spawned pane
  tracked, built and drawn), the debris world on Jolt before and after the shot, an opening, pieces, pieces drawn, and
  for the map some within 512 units. The map probe's follow-up rounds (through the hole, at a piece on the floor) are
  reported, not judged. Unit tests: [`test_release_qa.py`](../tools/tests/test_release_qa.py.md).
- **PoC, the published package** (`0.0.0-dev.20261124104734+42e4e1f8`, the main checkout's `out/qa-poc/glass-g1-1`):
  both PASS. `map-glass`: 29 glass windows, 44 tracked by G1 (all native); one round opened the nearest window, 518
  pieces, drawn in all 160 sampled frames (at most 458 draw calls in a frame while they fell; settled pieces merge into
  2 batch draws), 140 of the 256 positions read within 512 units, the nearest 77 units from the window's centre;
  through the hole 0 ray hits, at a piece on the floor 1 ray hit and 6 splits. `spawned-glass`: the pane tracked, its
  mesh built, 285 draws before the shot; one round left 65 % of its glass and 117 pieces, drawn in all 398 frames.
  Again (`glass-g1-2`): both PASS; 482 pieces of the same window drawn in all 165 frames, 123 within 512 units, on the
  floor 2 ray hits and 9 splits; the pane 65 % left, 114 pieces drawn in all 382 frames. Both summaries passed with no
  watched file, registry value or setting changed.
- **Negative control** (`glass-g1-negative`): `map-glass` with `lua_run_cl NLGlassDebris.Shutdown()` sent before the
  probe (the client's broken-glass manager stops; nothing archived). The window still broke, but the debris world
  stayed `none`, no piece was created and none drawn in 198 frames: FAIL ("broken glass has no Jolt world before the
  shot", "the window broke into no pieces", "... after the shot"). The old probe printed `pane_valid false shards 0`
  for this case and for working glass alike.
- **Field** (`release_qa.py --field --only map-glass,spawned-glass --extra=-insecure --extra=-tickrate --extra=120`, the
  user's Workshop add-ons, 3840x2160, the main checkout's `out/qa-field/glass-g1`): both PASS. `map-glass`: 50 glass
  windows, 44 tracked, the same window; 560 pieces drawn in all 110 frames, 176 of 256 within 512 units, on the floor
  2 ray hits and 5 splits. `spawned-glass`: 65 % of the pane left, 114 pieces drawn in all 141 frames. No watched file,
  registry value or setting changed.

## Bodies without a bone start with the character (ADR 0266)

- The Model Hotloader's C++ test `secondary_boneless_bodies` (`source/mmdhl/tests/boneless_body_tests.cpp`, with
  `tests/fixtures/native-boneless.pmx`, which `scripts/fixtures.py` writes byte for byte; not part of `tools\test.ps1`,
  which does not build the Hotloader): after `tools\ci\build_hotloader.ps1`, build the target
  `mmdhl_boneless_body_tests` in its work folder (`cmake --build <work>\src\build --config Release --target ...`) and
  run it through CTest there (`ctest -C Release -R secondary_boneless_bodies`). With both CPU backends, a character
  lying 3,000 units from the origin must start every body where the same start at the origin puts it, moved with the
  character, and every joint within its limits, at the first pose, at Reset physics and after a teleport; its
  follow-bone body without a bone must ride on its head. It fails on the code before ADR 0266 (bodies without a bone
  2,941 units from their place) and passes after (0.061 units).
- The whole CTest suite in that work folder: 38 of 39 pass; `character_import_worker` cannot run from this
  repository's copy of the source, which has never held its `scripts/test-character-import.py`.
- On a real character: a scratch harness like the test that loads any `.pmx` or the Hotloader's `model.bin`, places
  it 1,750 units from the origin, then resets and teleports it, and prints per frame the bodies without a bone's
  distance from the pelvis, the dynamic bodies with a bone and the farthest drawn vertex
  ([report](handover/boneless-bodies-report.md)).
- In a game: `mmdhl.native.GetDiagnostics(instance, true)` lists every body with its `bone` (-1 for none),
  `follower` and `worldPosition` (Source units); after `sourceTimestamp` is 0 or more (a first pose) their distance
  from the character's pelvis is where the physics started. `mmdhl.ResetPhysics(ent)` on the client resets it, and
  `mmdhl.native.SetSecondaryQuality(instance, 1, true|false)` pauses and resumes it as the physics LOD does.
- **PoC, 2026-11-25** (Character A, the user's imported test character, copied from the field library with its
  textures; gm_construct, 1920x1080, RTX on): with the published package its 68 bodies without a bone started 600 to
  840 units from the pelvis at a ragdoll's spawn, Reset physics, a 300-unit move, a pause-move-resume, an NPC's spawn
  and an NPC's Reset physics; with this change 7 units on average (10 at most) at every one of them, in three
  sessions. A fourth session crashed in the Hotloader's drawing (`mmd::executeItem`, `shaderapidx9.dll+0x94fe`), in
  code the change does not touch ([report](handover/boneless-bodies-report.md)).

## Enhanced sky Task R (2026-11-26)

The Release wrapper verified the tree for patches 0001–0108 and the pinned clones, built twice with
`-NoImport -Install` and staged the DLL plus 55 NUMOS files. All 81 runtime unit tests passed after staging
the `unit` tag. The shader and install checks cover binding isolation and the bytes of the installed shaders,
data and notices. In-game comparisons and frame times await the reviewer.
[Commands, DLL hash and results](handover/sky-enhanced-R-report.md#verification)

## Enhanced sky round 2 runtime (2026-11-26)

All four parts passed the 81-test Release runtime suite. The final `-NoImport -Install` build replayed
the recorded patches and passed the same suite. Individual Slang compiles checked the ray pass, composites,
G-buffer and volume integrator. The base composite's SPIR-V matched 0108 byte for byte. A standalone
device creation/release probe drew no frames and confirmed one fewer live object at exit.
[Build hash, commands, diagnostics and remaining PoC checks](handover/sky-enhanced-R2-report.md)

## Enhanced ray follow-up, patch 0113 (2026-11-26)

The Release build and all 81 runtime tests passed. A compute-only comparison of the old and new ray shaders
measured the diagonal residual with a still camera and an 8°/s turn. A strength-2 horizon fixture confirmed
zero ray subtraction on the virtual-ground strip. The base composite SPIR-V matched 0108 byte for byte.
[Measurements, build hash and PoC checks](handover/sky-enhanced-R2-report.md#r3)

### Enhanced horizon

The headless checks for 0118 and 0119 compare the planetary limb against double precision, the
host atmosphere against the pinned Vulkan bake, and the opposite camera, cloud depth and night
sources against their reference cases. Whole-frame timing and the view over gm_flatgrass's edge
are the reviewer's PoC tests. [Measurements and camera positions](handover/sky-enhanced-HR-report.md)

The HR2 check compares the floor and 510 m ground with aligned and displaced cloud datums.
The PSR fixture compares the finite reflected segment against its separate transport terms
and repeats it before the library's post-depth work. [Floor rows, memory and Release verification](handover/sky-enhanced-HR-report.md#hr2)

## The Hotloader's frames without a character (ADR 0273)

- **LuaJIT**: [`test_hotloader_idle_frames.py`](../tools/tests/test_hotloader_idle_frames.py.md) (new) loads the shipped
  `client.lua` and `carrier.lua` (with `native_render.lua`) whole under LuaJIT, GMod's `continue` turned into `goto`,
  and runs frames of the hooks that run on every map: on a map of 661 candidates and no character a frame reads at most
  two assets, never searches for legacy entities and never calls the natives' frame step or cache sweep; a new
  character is listed at once, an announced model in the next frame (also when its asset was read for the frame
  before), an unannounced one within a turn, an entity back in view in the next frame; removal, order, the client
  ragdoll and copy registries, a noted preview, a full update, legacy entities and the natives' rest and grace. Its
  `measure` scenario also runs against the files before the change (661 asset reads, three searches and both native
  calls a frame, with no character).
- **PoC** (probes in the worktree's `out/hlidle`, not tracked; runs in the [report](handover/hotloader-idle-report.md)):
  timing launches A B A B on gm_construct as it is and with 600 more props, with no character and with three, the
  shipped and the branch's `client.lua`, `carrier.lua`, `native_render.lua` and `instances.lua` compiled in turn under
  their shipped chunk names, every hook and the render boundary's calls timed, the server's hooks per tick; one
  launch with the branch's package deployed; behaviour launches with the published and the branch's package (a
  ragdoll, an NPC, a clean up, a ragdoll again and the player's model on gm_flatgrass after a map change, each
  listed, its world, physics, draws and bounds, screenshots).
- Not covered: the field install, multiplayer, the legacy backend (`mmdhl_native_carrier 0`).

## Lower sky and post-effect output (2026-11-27)

Compare the published and candidate local packages with the [renderer frame probe](../tools/qa/renderer_frame_probe.lua.md). Match resolution, sky, camera and effects. Check the native GPU regression in the fork, the per-pass Vulkan trace, the eight effect combinations, the partly exposed lower sky and the return to Standard. The [handover](handover/renderer-frame-output-report.md) records the executed checks.

## Repeated mesh geometry (ADR 0276)

The native `test_repeated_mesh_blas` exercises the promotion and retention thresholds, frame gaps, two views, stale and incompatible inputs. The [PoC game probe](../tools/qa/repeated_mesh_probe.lua.md) measures the two Modern House routes. The [prop lifecycle probe](../tools/qa/repeated_mesh_lifecycle.lua.md) exercises 88 moving placements, partial visibility, manual routing and removal at a fixed camera. The [handoff](handover/repeated-mesh-frame-report.md) records the comparisons against runtime 0123.

## Model Hotloader carrier bone capture

Run `python -I -m unittest discover -s tools/tests -p test_hotloader_idle_frames.py`
for the switch, copy repairs, physics LOD, water and unchanged-state cases.
The Hotloader's Release CTest checks the shared matrix conversion. In a game
session the [one-frame pose probe](../tools/qa/hotloader_pose_probe.lua.md)
compares the entire live palette and the native frame and timestamp.
The [H1 handover](handover/perf-r2-hotloader-report.md) gives the timings to
collect with the probe removed.

## Realistic ragdoll joints, the Dynamic Ragdoll Collision Joint (ADR 0295, ADR 0296, ADR 0298; on by default since ADR 0530)

- **LuaJIT**: [`test_hotloader_anatomy.py`](../tools/tests/test_hotloader_anatomy.py.md) (new) runs sixteen scenarios of
  [`hotloader_anatomy_harness.lua`](../tools/tests/hotloader_anatomy_harness.lua.md) on a synthetic ValveBiped rig built in
  memory: Source's angle convention, swing and twist, the character's frame and palms, known poses read back on both
  sides, the moments' shape, Riener & Edrich's published values and couplings, internal impulses, a spread leg pulled
  back, the light pelvis, the fingers' rest, tenodesis, sag and contact, and `anatomy.lua`'s switch in both realms with
  the game's API stubbed (nothing hooked or pushed while off; a mass changed in place planned again), and rest (a still
  ragdoll put to sleep, woken and pushed again; a turning or held one never put to sleep).
- **PoC** (driver and probes in the worktree's `out/rag`, not tracked; runs in the
  [report](handover/realistic-ragdoll-report.md#measured)): Linlong as a ragdoll on gm_construct, each case with
  `mmdhl_realistic_ragdoll` 0 and then 1 in one launch: a drop, a straight leg raised to 95 on the back, legs spread
  to 55 on the floor, hanging by the chest, lying on the back; the server's joint angles at fixed times, the fingers'
  angles and fingertip heights on the client, the hooks and timers off and on, a screenshot per run. Launches of the
  branch's package: the ragdoll editor's Feel tab with the switch clicked off and on (the probe must remove
  `poc_session.py --hide-hud`'s `nl_session_close` timer, which closes every Derma frame), and rest: the server's settle
  state each half second (`nl_rag_state`) after drops of one and of four ragdolls, a shove that wakes one, the server's
  and the fingers' cost.
- Round two (ADR 0296; runs 12-15 of the branch's package): the user's edge scene, a 48-unit cube with its edge under
  the upper thighs and with it just past the hip joints, switched off and on at limpness 0, 50 and 100, a ragdoll held
  still (`MMDHLPhysgunHeld`, bodies frozen) and let go, two drops, the leg angles at fixed times, rest states and side
  views; the library's Realistic Ragdoll tab (its rows, the limpness slider moving its console variable) and the
  Utilities page's rows built on a form of their own. The QA add-on's `nl_rag_edge`, `nl_rag_hold`, `nl_rag_state` and
  the probes are in the worktree's `out/rag`.
- Round three (ADR 0298): the harness's twenty-eight scenarios add heels (`heel`: flat with the toe bone at the tip
  or the ball, a 25-degree heel either way, the dead band, the cap, misplaced toe bones, no hulls, one foot or two), body
  weights (`weights`), rest while hanging (`rest_hanging`), the report command (`report`), the limpness migration
  (`defaults_migration`) and the relaxed fingers' means (`fingers_rest`). Offline, `out/rag/heel_crosscheck.py` ran the
  Lua heel reading over the field's 742 rigs against a Python prototype (agreement within 0.1 degree). PoC runs 16-19 of
  the branch's package, with the new joint code as a scratch add-on where named in the report: the edge at the knees
  (thighs flat) and under the thighs, drops, hanging by the chest with the hand's finger angles and a close-up, body
  weights' stability variants (inertia factor, damping) and the legs' drift with rest off, the report command, the
  limpness migration from a stored 50, the library's tabs and sub-tab. The driver now also backs up and restores the
  PoC's `cfg/server.vdf`, where the game keeps every archived server setting.
- Anatomical joint ranges (ADR 0299): the harness's `hard_limits` and `spawn_physics`; offline,
  `out/rag/axis_map.py` read each constraint axis's motion from the rig frames of 750 rigs; PoC run 21 drove every joint
  of a standard build into its stops (the QA add-on's `nl_rag_stops`), run 22 the anatomical build's, with what the
  ragdoll editor sees (`nl_rag_profile`), the knee edge and a drop, run 23 three drops with each build.
- Ragdolls that move by themselves (ADR 0301): the harness's `step_reactions` (it replaced `step_light_pelvis`) and
  `light_joints` (it fails on the model before the decision), `weights`' light bodies and `hard_limits`' new inversion;
  PoC runs 24-29 of the branch's code as a scratch add-on over ADR 0299's package, with test switches set by the QA
  add-on's `nl_rag_set`: a ragdoll on its back and dropped with rest off and the joints' parts switched off one by one
  (`nl_rag_drift`, run 24), the shared reaction against the parent alone at the knee edge (run 25), with rest on the
  shipped build against candidates (runs 26, 27), the step's large pushes on the light joints logged by a hook
  (`nl_rag_kicks`, run 28, with five times their damping), and the committed code (run 29): drops with body weights
  off, on, and on with the anatomical ranges from 60 and 75 units, lying with body weights, the edge with body weights
  off and on. A LuaJIT model of one wrist (scratch) tried three changes to the step against a steady load.
- Passive joints (ADR 0304): the harness's `passive` (the left leg driven round closed loops: the moments do no work;
  each angle's gradient is its axis at the neutral pose) and `step_in_turn` (a spinning pelvis pushed back no harder
  than it takes to stop it), both failing on the model before the decision; offline, `out/rag/loopwork.py` measured
  the loops' work before and after, and `out/rag/fit_coupling.py` and `fit_muscles.py` the coupled elements against
  Riener & Edrich's published moments. PoC runs 30-37 with "Freeze ragdolls that have stopped" off: on its back,
  dropped, two stacked, with body weights, the knee edge, floating in zero gravity with random spins (the QA add-on's
  `nl_rag_float`, the joints' relative spin `nl_rag_relspin`), the angular velocities against each body's turn
  between ticks (`nl_rag_frames`), what makes a lying ragdoll slide (`nl_rag_wake`, `nl_rag_noise`), and the published
  package against the final code in the same probe, the root's net move in the last 10 s (`nl_rag_drift`'s
  `net_2nd_half`; its path also counts jitter).
- The joints inside the physics step (ADR 0306): the harness's `driver` (the game's `scripted_ents`, `ents.Create`
  and motion controller stubbed: a hidden driver per ragdoll taking its 18 bodies, one step per physics step, each
  body's acceleration equal to the impulse a game without entities gives before the tick, nothing for frozen or
  sleeping bodies, a failing step dropped with one message, the driver replaced after a cleanup and removed with the
  switch, an orphaned driver removed), failing on the module before the decision. PoC runs 39-43 (the QA add-on's `nl_rag_blocks`: two crates
  under a steady internal twist, before each tick against inside the step; `nl_rag_cal`: the same speed change through
  `ApplyTorqueCenter` and a controller's `SIM_LOCAL_ACCELERATION`; `nl_rag_ctl`: the packaged step through a scratch
  driver against the published package, on its back, dropped and stacked with the freeze off; `nl_rag_drv`: the
  branch's own driver, with the freeze off and on, the knee edge with body weights off and on, the switch off with a
  ragdoll in the map; `nl_rag_nodriver`: the module's impulses before each tick for one ragdoll, five drops and two
  stacks each way in one launch, run 43).
- **Who is here, and what rests** (ADR 0529): `test_hotloader_idle_frames.py` (the server's half),
  `test_hotloader_absence.py` (the client's half: every event has to fit the native instances made and destroyed),
  `nobody_here` in `test_hotloader_anatomy.py`, `off` in `test_hotloader_damage.py`. In a game: list the hooks and
  timers whose names hold `Anatomy` or `MMDHL.Damage` in an empty map, beside an NPC, beside a ragdoll and after both
  are gone.
- **The defaults and their one move** (ADR 0530): `defaults_migration`; in a game three starts: nothing saved, the
  settings a version-2 game saved (switch 0, limpness `100.000000`, weights 0, ranges 0, defaults 2), and what that
  game saves after its host has turned both features off.
- **Ragdolls for numbers**: several at once, each body's place and speed written down every tick; measure the time to
  rest from the release, how far a body creeps after it, and the legs' opening **sideways** (knees against hips along
  the pelvis). The plain angle between the thighs counts crossed legs as spread ones. Give each ragdoll its own box or
  ground.
- Not covered: the field install, multiplayer (the switch's net message is covered by the harness only), characters
  other than Linlong (heels only offline: no heeled character in the PoC), a ragdoll held with the real physgun
  (simulated by freezing it and setting the Hotloader's held flag).

## The Enhanced ground through window glass (runtime patch 0135, ADR 0300)

- [`tools/tests/test_runtime_ground_clouds.py`](../tools/tests/test_runtime_ground_clouds.py.md): the fork's
  `test_numos_ground_clouds.cpp` compiled from the patch with MSVC (an eye under the deck, under a ground level
  measured on a roof with and without a sheet round it, above the deck and at its base, in a ground fog sheet, over a
  sheet below the ground), the patch removing the line that laid the reflection cloud dome over the ground whole, and
  `numos_psr_sky.slangh` as the series leaves it: the dome sampled only where the share counts, with the origin's
  cloud-frame height, its height above the sky's ground and both layers.
- In the PoC ([report](handover/sky-glass-report.md)): Atmospheric House RTX with the field's package, the remaster's
  `.gma` and the map as a folder add-on, the Enhanced sky's capture harness from the ground floor's corridor at
  (1160, 560, 132) looking at its window, each scene through the glass and open (`ahrtx_window_glass`), with the
  library's ground level and one fixed under the floor, No horizon and Standard. The lower pane's mean colour and its
  5th-95th percentile spread tell the blotches from the even ground.
- Not covered: a camera above a cloud deck looking down through glass (the rule's other side, covered by the unit
  test only), the field install.

## The Enhanced ground's colour (runtime patch 0136, ADR 0302)

- [`tools/tests/test_runtime_ground_colour.py`](../tools/tests/test_runtime_ground_colour.py.md): the option
  `rtx.atmosphere.numos.groundColor` and its near-sky default in the patch, `RtxOptions.md` and `docs/RemixNumosAPI.md`,
  `NumosNightArgs::groundAlbedo` and the host filling it, and `numosBareGround` taking the colour from both callers
  in the shaders the series leaves.
- [`tools/tests/test_companion_sky.py`](../tools/tests/test_companion_sky.py.md)
  `test_ground_colour_is_a_saved_style_sent_to_the_runtime`: the editor's **Ground colour** default reaches the runtime,
  a player's colour replaces it and survives a weather change, an invalid one falls back.
- In the fork: `test_enhanced_sky` (the block's layout, the default, the clamp) and `test_documentation` (the options
  table) in `_CompRelease_x64`.
- In the PoC ([report](handover/sky-glass-report.md#the-grounds-colour)): the candidates set live through
  `rtx.atmosphere.numos.groundColor` over gm_flatgrass from 510 m above its edge and through Atmospheric House's
  window; with the final package, the setting set to a red and back.

## The next loader's features (ADRs 0311-0320, released in loader 1.0.4)

These tests run on synthetic hosts and fixtures under `out`; the game sessions are in the
[report](handover/loader-next-report.md#the-game-sessions).

Faster starts and updates ([ADR 0312](decisions/0312-faster-unchanged-starts-and-package-updates.md)): the
`nl_tests_faults_*` suites and [`deploy_faults.py`](../loader/tests/deploy_faults.py.md) stop the deployer at every
operation (408 points over a first install, a linked and a refused-link upgrade, a rollback, an uninstall and
whole-folder reuse); `nl_tests_faults_power_cut` models a volume that loses unflushed renames in any order and checks
that every recovery ends in the old or the new state; `nlctl_shared_payload`
([`shared_payload.py`](../loader/cli/tests/shared_payload.py.md)) restores a released 0.16.0 writer's journal and
private folders from the checked-in text in `loader/cli/tests/fixtures/v0.16.0/` and rolls back across both.

Small fixes ([ADR 0314](decisions/0314-small-fixes-of-the-next-loader.md)): `nlctl_relocated_packages`
([`relocated_packages.py`](../loader/cli/tests/relocated_packages.py.md)) puts junctions at a Workshop item, its
content folders, the Workshop folder, the whole library and a local archive's folder and expects what the released tag
does; `nl_exit_observer_integration` ([`observer_integration.py`](../loader/proxy/tests/observer_integration.py.md))
covers the stop location from a live dump and a fast restart with two processes; `nl_proxy_tests` covers the disk
notice's texts and waits for the loading window's visible state.

A known running game, the processor set and the accelerator without RTX
([ADR 0315](decisions/0315-a-running-game-that-is-known-does-not-block-deployment.md),
[ADR 0316](decisions/0316-an-optional-processor-set-for-the-game.md),
[ADR 0318](decisions/0318-the-load-accelerator-without-rtx-as-an-opt-in.md)): `nl_running_game_claims`
([`running_game_claims.py`](../loader/proxy/tests/running_game_claims.py.md)) denies process opens, starts the game and
the deployment through a real junction and a `subst` drive of one install beside a second install, and forges a
claim; `nl_tests` "game claim:" and "processor set:" cover the identity rule, a file-backed locator, the cache ranking,
processor groups and Windows builds; `nl_accelerator_grant_bin`/`_main` and `nl_accelerator_grant_lua_bin`/`_main`
([`accelerator_grant.py`](../loader/proxy/tests/accelerator_grant.py.md)) run the grant on both routes with the shipping
proxies and the real autorun under LuaJIT.

The loader updates itself ([ADR 0317](decisions/0317-the-loader-updates-itself.md)): `nl_loader_update_bin` and
`nl_loader_update_main` ([`loader_update.py`](../loader/proxy/tests/loader_update.py.md)) run 21 cases on each route
with a local release source, among them a start during the swap (`mid-swap`), a DLL mapped after the last check, an
interrupted swap, two failed trials and the rollback, a withdrawal, an offline helper, the repair command and a loader
installed by hand afterwards; `nl_tests` "loader update:" covers the record, the consent and the journal.

RTX Water and the debug module on both engine lines
([ADR 0319](decisions/0319-rtx-water-and-the-debug-module-on-both-engine-lines.md)):
[`test_optional_engine_lines.py`](../tools/tests/test_optional_engine_lines.py.md) opens the four DLLs in synthetic
engines of both lines (the linked cases with `NL_FIXES_BUILT`); with `NL_ENGINE_GAME_PATHS`, `NL_GMOD_PUBLIC` and
`NL_GMOD_DEV` it audits read-only game copies.

Project signing is covered by the core suite, `nl_release_key_policy`, `nlctl_signatures` and `nl_signed_recipes_bin` / `nl_signed_recipes_main`. The latter use only synthetic installations and dedicated test proxies. The Python packager tests check that these proxies cannot be bundled and that signed and unsigned recipe archives retain the released manifest. [CLI scenarios](../loader/cli/tests/signatures.py.md) · [Synthetic sessions](../loader/proxy/tests/signed_recipes.py.md)

The signed-file review adds `nlctl_key_lifecycle`, `nl_all_enrolled_keys`, `nl_enrolled_project_keys`, `nl_unusable_keys` and `nl_recipe_watcher`. The watcher test detects C++ allocations during notification and pauses the only report writer. Core tests check pinned directories and private mapped pages. After the verification review: the reader follows a game root that is a junction and a junction above it, refuses a junction below the root and at the leaf (and a file symbolic link where Windows lets the account make one), and reads while another handle writes the file or holds a parent for deletion (`nl_tests`, and the engine guard's switch in `nl_engine_guard_tests`); `nl_unusable_keys` makes Windows refuse a candidate with other statuses at the import and at the check and expects the next signature to verify; `nl_recipe_watcher` loads a signed target in upper case, with a long-path prefix and by its 8.3 name (patched) and through a junction to the game folder (a `not-recognised` row), and reads `session.json` once after `flush_session_json`; `test_companion.py` reads both shapes of `session.json`'s rows. Both bootstrap hosts observe the reviewed replacements at attach and exercise a runtime that imports the engine before commit. `test_recipe_inputs.py` checks both package ingestion boundaries. [Input tests](../tools/tests/test_recipe_inputs.py.md)

Run `ctest --test-dir out/build/win64-release -R nl_account_subscriptions --output-on-failure` for per-account Workshop deployment on both synthetic startup routes. It runs the three `workshop.account` values, Steam closed, a list rewritten during the read, values a later Steam adds, a junction above the list and the capability in each case. The harness can also compare a locally built v0.16.0 loader against the same archives; every run also checks ADR 0313's three withdrawal cases (a withdrawal at once with a downloading package carried forward, a pruned rollback copy after an unsubscribe, a withdrawal under a rollback hold that removes only the withdrawn item and keeps the hold). The deployer side of those cases is `nl_tests` (`(ADR 0313)` cases) and `nl_tests_faults_withdrawals`, which interrupts, fails and cuts the power at every change of each. [Fixture and commands](../loader/proxy/tests/account_subscriptions.py.md)

The notice for players on the x86-64 beta ([ADR 0322](decisions/0322-a-notice-for-players-on-the-x86-64-branch.md)):
[`test_branch_notice.py`](../tools/tests/test_branch_notice.py.md) runs the menu script under LuaJIT (shown only in the
x86-64 beta's own game, by `BRANCH` and the game's layout, and only with the record at 1.0.4 or newer; never with the
shipped record, another branch, an unexpected value, the default version's layout or a bad record; the Baidu button
only with a Baidu link) and its page's half under Node against the x86-64 build's right-hand column (below the game's
warning, the news column and the fixed place as fallbacks, the loader's diagnostics panel moved aside), and checks the
seven languages and that the record keeps its two fields.

## The release-trust gate

A `v*` tag's GitHub build (`build.yml`) configures the loader with release signing trust: `winmm.dll`, `wsock32.dll` and `nlctl.exe` trust only the release keys of `loader/core/src/project_keys.inc`, and then the whole gate runs on that build before anything is bundled. Run the same gate locally before pushing a tag:

```powershell
tools\test.ps1 -Config Release -ReleaseTrust   # the tag's gate, rehearsed
tools\test.ps1 -Config Release                 # afterwards: the development tier again
```

`-ReleaseTrust` does what GitHub's four variables do for `tools\build.ps1` (`NL_RELEASE_BUILD=1`, `GITHUB_ACTIONS`, `GITHUB_EVENT_NAME=push`, `GITHUB_REF=refs/tags/v...`) without setting them, and marks the build folder as a rehearsal, which `tools\package_loader.py` refuses to bundle; the next ordinary build removes the mark. It is safer than setting the variables by hand: nothing else in the shell believes it runs on GitHub, and no local bundle ever says `"build": "release"`. The rehearsal of 2026-12-03 found the bundle tests checking development fixtures against the release-tier `nlctl` (three errors, "no matching nlctl"); they now run on fixtures of both tiers and do not depend on the tier the checkout was built with ([test_package_loader.py](../tools/tests/test_package_loader.py.md)). The last rehearsal, on the release commit itself, found one more test of that kind, which took the checkout's own `nlctl` for a development build ([test_loader_update_release.py](../tools/tests/test_loader_update_release.py.md)): a test that names "this checkout's build" must hold for both tiers. What the rehearsal cannot show: the release job itself (the protected environment's signing secret, `gh release download` of the published record, `gh release create`), and a GitHub runner's toolchain. The workflow's own script lines that only a tag reaches are a third thing it does not run: [test_build_workflow.py](../tools/tests/test_build_workflow.py.md) runs them as they are written in `build.yml`, with stand-ins for `python` and `gh` (the first `v1.0.4` tag's build stopped at one of them, the bundle step, after its gate had passed).

## The minimum specification and GMod's warnings under RTX (ADR 0335)

- **C++**: `loader/client/tests/test_system_facts.cpp` (5 tests, in `nl_client_catalog_tests`): CPUID's family and
  model decoded (5600X family 25, 3600 family 23, 10600K family 6 model 0xA5, a family-5 chip), the brand string
  trimmed, physical cores counted from a `GetLogicalProcessorInformationEx` buffer (a record of size 0 or one past the
  buffer ends the count), this computer read, and `module.cpp`'s `system` answering in the menu realm only, offered
  with the other menu helpers.
- **LuaJIT**: [`test_requirements_notice.py`](../tools/tests/test_requirements_notice.py.md) (13 tests) runs the
  shipped `nativeloader/menu/requirements.lua` in a mocked menu realm with GMod's problem functions and Problems window
  ([`requirements_harness.lua`](../tools/tests/requirements_harness.lua.md), 9 scenarios): the eight RTX warnings leave
  the list and the count and stay out (Quick fix included), others stay, GMod's menu reloaded is wrapped again; the RTX
  Remix tab with the computer against the minimum and the left-out warnings in GMod's words, about twice as tall at 4K;
  nothing added above the minimum; below it the warning in the tab with Dismiss, counted on the warning sign at
  severity 1, the warning sign opening the tab (Lua errors first), Dismiss and Show the warning again both ways, kept
  with the parts that fall short (an upgrade brings it back), no card; 43 graphics adapters, Intel generations and whole
  computers against the rules; an older module's report-only check; the sample preview counted and keeping nothing; the
  player's language; nothing outside the menu realm; README's minimum and the RTX session's settings pinned to the
  script. Mutations of the warning sign's +1, of the window's switch to the tab and of Dismiss's recount each fail it.
- **Translations**: `tools\companion_i18n.py check` passes, 1015 strings in each of the six languages (32 new, the
  guide's two changed).
- **A real RTX start**: on 2026-11-29 in the PoC (the x86-64 build of 2026-11-12, with
  [`disk_space_session.py`](../tools/qa/disk_space_session.py.md) `--command`, in English and Japanese), and on
  2026-12-03 in a copy of the public branch's build 27124575 (`poc_session.py --root <copy> run --addons --workshop
  --menu-shot --menu-console ...` on a hidden desktop). Send `hideconsole` first: with the developer console open the
  runtime draws a large 2D frame wrong (buttons without their fill, console text sheared), which is not the tab's.
  [The report](handover/requirements-report.md) has the screenshots and what they show.
- Not covered: a real computer below the minimum (the facts come from the module; the rules are the harness's), a 4K
  screen in the game (the harness's layout scales; the sessions ran at 1920x1080), the field install.

## Texture detail raised for an RTX session (ADR 0425)

- **LuaJIT**: the scenario `texture_detail` of [`requirements_harness.lua`](../tools/tests/requirements_harness.lua.md)
  ([`test_requirements_notice.py`](../tools/tests/test_requirements_notice.py.md), 14 tests) mocks `GetConVarNumber`,
  the menu realm's `RunConsoleCommand` (run at once, held for a frame, or absent) and `SysTime`: at -1 and 0 nothing is
  sent or shown; at 1, 2 and 3 one `mat_picmip 0`, the one raised line first in the RTX Remix tab and nothing counted;
  a raise held for a frame, then taken; one never run, which fails after 3 s into the counted warning with Dismiss; no
  `RunConsoleCommand`; the player's own lower level after the raise, kept for the next start and forgotten by the reset
  command; Very High, Medium and High again after the raise (the kept level follows the player's latest choice); both
  warnings at once; the translations. Ten mutations each fail it
  ([the report](handover/texture-detail-warning-report.md#tests)).
- **In a test install**: hold `out\r10\poc.lock`, point the install's loader at a package built from the branch (for a
  vanilla copy, `poc_session.py --root <copy> install --allow-local <gma> --remix on`, then `uninstall --manifest ...`),
  and start `poc_session.py run --addons --workshop --map gm_construct --menu-shot --extra=+mat_picmip --extra=1 --lua
  <probe>` on a hidden desktop with the menu commands `hideconsole`, `nativeloader_requirements`,
  `nativeloader_requirements_open` and `nativeloader_requirements_open problems`. The probe compares each of the map's
  `$basetexture`s' `ITexture:Width()` with `GetMappingWidth()`, the map's material names read from its BSP (lump 43;
  the world's `GetMaterials()` lists nothing). A control start with a package without the raise shows the half sizes.
  Start without the companion's `data/nativeloader_companion/language.txt` when it is empty: on the public build every
  menu script's read of it is a menu Lua error (a separate bug), and Lua errors take the warning sign first.
- **What to check**: the start line's `texture detail mat_picmip 0 (High), raised from 1 (Medium) for this session, no
  warning`; the raised line in the tab, nothing more on the warning sign, which opens GMod's Problems tab; every map
  texture at full size (all 204 of gm_construct's), against half size in the control; the registry value
  `HKCU\Software\Valve\Source\garrysmod\Settings` `mat_picmip` the same before and after (only `mat_savechanges`
  writes it). Lua cannot set `mat_picmip` from a map, so a session that needs another level sets it on the command line.
- **Engine builds**: the raise is Lua in the menu realm; it was checked in the copies of the x86-64, public and dev
  builds, whose `menusystem.dll` all leave `mat_picmip` out of the commands they refuse.

## RTX packages' Lua and the debug commands on servers (ADR 0336)

- **C++** (`nl_client_catalog_tests`): `loader/client/tests/test_catalog.cpp` has four cases for other packages: an
  RTX package from a subscribed Workshop item joins with every add-on Lua file (one over 2 MiB); local, development,
  non-RTX, outside `workshop/content/4000`, a relative location and an item id with letters stay out, each reported;
  a package with a changed file, a file in an RTX package's add-on folder, an unsafe path or a file over 8 MiB is left
  out whole while a good one joins; a package without add-on Lua is not reported. `test_module.cpp` checks that the
  menu's file reader, the menu scripts and the client prelude take the RTX package's files alone and that the client
  realm's API table lists the packages.
- **LuaJIT**: [`test_mp_bootstrap.py`](../tools/tests/test_mp_bootstrap.py.md)'s `other_package` runs the real
  `bootstrap.lua` with a package of the gm_construct remaster's shape (an autorun that includes its own file, which
  reads its data on the `LUA` path); every other scenario asserts that no package joined.
  [`test_debug_commands.py`](../tools/tests/test_debug_commands.py.md) runs `nativeloader_debug.lua` in
  [`debug_commands_harness.lua`](../tools/tests/debug_commands_harness.lua.md): a probe written while the game runs,
  one kept from before its start (refused), names that would leave the probes folder (refused before any read),
  errors, a probe over 1 MiB or with a NUL byte, one probe inside another, the reports (no player named), no
  commands without RTX.
- **A real server** (no dedicated server here: `srcds` on the hidden desktop stops at its text console, see
  [RESEARCH.md](RESEARCH.md)): one test copy is both the client and the host. Install the loader with the package to
  test and the remaster (`poc_session.py --root <copy> install --allow-local <package> --allow-workshop 3837739056`),
  start the client with `-multirun -condebug`, then the host from the same copy with `-multirun -noaddons -noworkshop
  -nonativeloader -port 27037 +sv_lan 1 +sv_allowcslua 0 +sv_cheats 0 +map gm_construct`, and connect to the
  machine's LAN address: the host does not answer on 127.0.0.1. The host serves none of the package's Lua, so what runs
  on the client is the RTX client module's. The remaster as a local package (`--allow-local <its .gma>`, no
  `--allow-workshop`) gives the state before ADR 0336: the same files, its Lua left out.
- **Probing a client on a server** is the debug commands' job: `nativeloader_debug_report` for what the session,
  the sky, the lights and Remix are doing; a probe written to `garrysmod/data/nativeloader_debug/probes/<name>.txt`
  after the game started, then `nativeloader_debug_run <name>` through the console (`poc_session.console`), and its
  output in `.../out/<name>.txt`. The remaster re-applies its visibility settings every frame (`PreRender`): switch it
  with its own `cfrtx_vis all|pas`, not the fixes' convars.
- **The Enhanced sky's ground level**: start the client with `RTX_NUMOS_TRACE_PLACEMENT=1` in its environment and read
  the `[Numos placement]` lines in `rtx-remix/logs/remix-dxvk.log` (every 120 frames: the ground in world units,
  measured or configured, the camera's altitude above it). Setting the companion's hour hands a map's sky from its RTX
  version to the companion (`nativeloader_sky_follow_map 0`): leave the sky settings alone to see what a player sees
  by default.

## Nova Defender on a dedicated server (ADR 0360)

On Windows GMod build 10253 with `sv_allowcslua 0`, Nova Defender 1.12.0 verified plain GMod, published RTX
and the branch's RTX candidate. Stock Nova reported `poolrtx_reload` and `cfrtx_reload` for both RTX clients.
With the Nova server patch, the same candidate completed verification with neither alert. Its ordinary and RTX
commands were visible, it ran 63 scripts with zero Lua errors, and gm_construct RTX created 107 lights.
Both candidate sessions wrote the read-only reports and refused a fresh unsigned probe. All four clients
quit normally. The 18 focused Lua tests and package validation passed. See the
[test report](handover/nova-defender-compatibility-report.md) for the versions, evidence and native test failures.

## Remaster reload menu with stock Nova (ADR 0361)

The main RTX package and the standalone gm_construct RTX candidate ran against stock Nova 1.12.0 on a
dedicated server with `sv_allowcslua 0`. On each map the client selected its RTX Remix menu action twice.
One pending start remained and the reload rebuilt 107 lights on gm_construct and 116 on gm_poolrooms.
Nova verified both clients without detections. The ordinary test command remained visible and neither
legacy reload command was registered. Both archives passed validation. [Report](handover/rtx-map-reload-menu-report.md).

## Server-invisible RTX (ADR 0343)

`tools/tests/test_server_invisible.py` checks every shipped `concommand.Add` name against Nova Defender 1.12.0's shared
signature table when its public checkout is present under `out/server-invisible/nova-defender`, and always against the
one signature that matched (`x_reload`), that neither reload command remains and that the remaster registers its reload
on the spawn menu's RTX Remix bar, and that the companion, the glass, VR and load-accelerator add-ons and the fixes'
own remasters add no userinfo or replicated convar. The extended `debug_commands_harness.lua` cases (`remote`,
`multiplayer`, `single`, `left_host`) prove that the debug commands are not registered on another player's server,
exist in single-player and on a listen host, and refuse before a file access once a realm outlives its host state.

The live check uses a disposable dedicated server and a separate client copy, stock Nova Defender 1.12.0 with
`sv_allowcslua 0`, a server add-on that snapshots the client realm (commands, globals, hooks, net receivers,
`file.Find`, the DX level and the verified payload) and runs the same actions before and after: join,
`poolrtx_reload`, a map change to gm_construct, the RTX Remix menu and `nativeloader_debug_report`. The server console
runs in its own minimised console window (a redirected stdin makes Source's text console raise
"CTextConsoleWin32::GetLine: !GetNumberOfConsoleInputEvents" and stop the server); the client runs on the hidden
desktop through `tools/lib/hidden_desktop.py`. The before package is the published main build and the user's original
gm_construct item; the after package is this branch's build and the patched item. Evidence:
`out/server-invisible/{before,after}`; [report](handover/server-invisible-report.md).

## The NikNaks note on the main menu

[ADR 0388](decisions/0388-the-rtx-fixes-read-the-map-without-niknaks.md).

- [`tools/tests/test_niknaks_note.py`](../tools/tests/test_niknaks_note.py.md): the note's nineteen scenarios in a mocked
  menu realm with GMod's timers on the mocked clock: decided only from a list of subscriptions that is not empty and
  kept its size for four seconds (nothing with `-noworkshop`, a list still growing or two looks a second apart, and the
  looks ending after two minutes), never for a subscribed account (`engine.GetAddons` or `steamworks.IsSubscribed`),
  never over a game, a load or the PBR note, ten seconds on screen, Hide, Don't show again kept at the next start, the
  console commands, `gui.OpenURL`, and a later subscription closing it. Eleven copies of the script, each with one of these behaviours taken out (the wait for the
  PBR note, the list's stability and its four seconds, the end of the looks after two minutes and once subscribed, the
  hooks, Open's looks, `IsSubscribed`, the cookie, the game check, the pointer), were each caught by the scenarios that
  cover it.
- Not run: no game session. The panel is the PBR note's and the subscription check the unsubscribed notice's, both seen
  in the PoC before.

## The map read without NikNaks

[ADR 0388](decisions/0388-the-rtx-fixes-read-the-map-without-niknaks.md): the RTX fixes' own map reader in NikNaks'
place.

- **Offline:** [`tools/tests/test_niknaks_fallback.py`](../tools/tests/test_niknaks_fallback.py.md) checks the twenty-third
  native patch (its order, trees and complete files) and compiles its SDK-free C++ regression (a map built in memory,
  read back and queried; malformed input refused). Until ADR 0390 it also ran `remixlua/niknaks_fallback.lua` in LuaJIT
  and checked that `cl_rtx.lua`, `sv_rtx.lua` and four client files no longer stop without NikNaks; those checks are
  now [`test_rtx_map.py`](../tools/tests/test_rtx_map.py.md)'s (below).
  `test_ci_tools.py` replays the patches and checks the tree before the twenty-third; `fixes_selection_harness.lua`
  now stops at the fallback's include instead of at NikNaks' require.
- **Real maps without a game:** compiled against the reader, a scratch driver parsed gm_construct, gm_flatgrass,
  gm_bank, gm_subway, Cathedral of Mercury and xuanzhou_luofu from the field install (read only) without an error.
- **In a game:** see the next section. ADR 0388's switch (`rtx_niknaks_fallback`) and its two tools went with ADR 0390;
  `rtx_map_source reader` is the switch now.

## The RTX fixes' own map interface

[ADR 0390](decisions/0390-the-rtx-fixes-own-map-interface.md): the fixes ask the map through `remixlua/rtx_map.lua`,
from NikNaks' public methods or from their own reader.

- **Offline:** [`tools/tests/test_rtx_map.py`](../tools/tests/test_rtx_map.py.md) runs
  [`rtx_map_harness.lua`](../tools/tests/rtx_map_harness.lua.md) in LuaJIT (both sources over stand-ins describing the
  same small map: every answer's shape and value, how the source is chosen), checks that `cl_rtx.lua` starts the
  interface and `sv_rtx.lua` sends it, and that no Lua file of the fixes part stands in for NikNaks or names the global
  `NikNaks` outside the four files that call or report it. The harnesses of the light updater, the categoriser and the
  fixes' selection stub `RTXMap`.
- **In a game:** with NikNaks loaded (its Workshop item's files as a local add-on in the test install, or a
  subscription with `--workshop`), run `--addons --map <map> --lua tools\qa\rtx_map_probe.lua --lua-shots 900
  --screenshots 0`: the probe asks the interface from NikNaks and then from the reader and writes both answers under
  the game's `data/rtx_map_probe/`; [`tools/qa/rtx_map_compare.py`](../tools/qa/rtx_map_compare.py.md) lists where they
  differ. Without NikNaks the console shows `Reading the map with the RTX fixes' own reader: NikNaks did not load`, and
  the debug agent's health report says `MapSource` `reader`. `rtx_map_source reader` (archived: put the install's
  `cfg\client.vdf` back afterwards) makes the next start use the reader with NikNaks loaded.

## Maps with edges no face uses (the fixes' patch `leftover-edges`, ADR 0512)

- **Offline:** [`tools/tests/test_leftover_edges.py`](../tools/tests/test_leftover_edges.py.md) (the reader's regression),
  [`test_lua_safety.py`](../tools/tests/test_lua_safety.py.md) (the Lua table's) and
  [`test_rtx_map.py`](../tools/tests/test_rtx_map.py.md) (the interface's).
- **In a game without NikNaks** (a test copy has none), on gm_brmovie_complete (Workshop 3761466972) or another map of the
  [list](RESEARCH.md#what-the-rtx-fixes-map-reader-refuses-and-which-real-maps-that-hits): the console has "Reading the map
  with the RTX fixes' own reader", no "could not read", and "[Light2RTX] All batches complete. 3308 lights created." (the
  number is revision 3206's; 0 when the reader refuses the map); `RTXMap.Ready()` is true, `RTXMap.Source()` "reader". Then a
  map that could be read before, gm_construct, for the same (137 lights). `RTXMapReader.TraceFaces` along rays from the
  player's eye must meet the world where `util.TraceLine` with `MASK_SOLID_BRUSHONLY` does. The two modules laid over a
  deployed package ([`overlay.py`](../tools/steam/overlay.py.md)) are enough; no package has to be built.
- **After a change of the reader's checks,** read all maps of the disk with the reader before and after, and compare what they
  answer. A program of 150 lines that includes `map_reader.cpp` did it in 4 seconds for 597 files.

## Account switches and re-checks (ADR 0392)

- **Unit tests:** `test_deploy.cpp`'s cases marked ADR 0392 switch between two allowlisted sets of root-files packages,
  as an account switch withdraws one account's packages and wants the other's: the switch moves files aside and back
  with `verified_bytes == 0` and `unpacked_bytes == 0` (the report's new counters), a changed rollback copy is
  unpacked instead, a kept file with a new time is read once and then trusted by its new time, an update moves the
  files it replaces aside unread, an edited withdrawn file stays in place, and a switch back taken from the rollback
  copy is interrupted and failed at every change (`interrupt_everywhere`, `fail_everywhere`). Two cases cover an edit
  through another name while an update stages: detected when a writer already held the file, refused when the
  deployer holds it.
- **Measurement:** [`tools/qa/account_switch_bench.py`](../tools/qa/account_switch_bench.py.md) builds a replica with two
  accounts' content packs on the volume given and runs `nlctl apply` builds through install, switches and two starts
  after the files' times changed, recording time and the bytes each process read and wrote.

## The runtime merges upstream dxvk-remix main of 2026-12-17 (ADR 0420)

Evidence folders are under `out\up1217` of the main checkout; the [report](handover/upstream-1217-report.md#tests) has
the reasoning.

- **The runtime's unit suite** (`meson test --suite dxvk`, 117 tests, on the hidden desktop): 108 pass and 2 fail as
  expected (`test_ngx_memory_rr`, `test_ngx_memory_nr`) in the first run. Six failures came from copies of an older
  runtime left beside the tests in `_CompRelease_x64\tests\rtx\unit` (moved to `out\up1217\stale-test-dlls`); only
  the new `d3d9.dll` and `libxess.dll` stay there now (the clear-pixel tests' PATH has no XeSS folder). Then
  `test_remix_api_version`, `test_documentation` (after `RtxOptions.md` was regenerated) and `test_config_layer_api`
  (after its portal check followed the fork's four slots) pass. `test_remix_api_scene_lights`,
  `test_remix_api_texture_gpu` and `test_d3d9_clear_pixels_eager`/`_deferred` pass every check and then end with an
  access violation in NVIDIA's driver while the process exits, after the device was destroyed (open; the published
  runtime never destroyed it and exits cleanly from the same clear-pixel test).
- **PoC round 1** (package `0.0.0-dev.20261217221826+375c6f5c`, `out\up1217\poc1`): release QA's `session`,
  `spawnmenu`, `map-glass` and `spawned-glass` PASS; every session quit normally and the Remix logs show the published
  package's warning kinds only (`[SecretReplacement] Could not find stage`, `GetShaderModule: Out of range of supported
  shader model`, "usd plugins were not loaded" per mod after the first), without "common device objects were not
  disposed of". The sky session (`probe\sky_dome_probe.lua`: clear noon, the Enhanced and the Standard sky, each with a
  blue `RemixLight.CreateDome` without a texture and without it again) left the sky as it was with the dome; its first
  two shots were black while the new runtime compiled its shaders.
- **PoC round 2** (package `0.0.0-dev.20261217223655+28554c97` with a runtime that drew a dome without a texture,
  `out\up1217\poc2`): that dome filled the sky in both skies and the sky came back when it was removed;
  gm_construct's water (RTX Water's native core, "Lake, calm") draws. The same session on the published package
  (`poc2a`) showed the dome drawing nothing there either, so that change was taken out again (see the report).
- **Performance, A against B** ([`remix_workers_session.py`](../tools/qa/remix_workers_session.py.md), `out\up1217\ab` and
  `ab2`; A the published package `0.0.0-dev.20261217220901+379a638b` (runtime 0139), B this one; gm_construct at 4K at
  the queued-draws lab's view, frames timed 60 s after 60 s; the whole GPU's memory sampled every second with
  `nvidia-smi`). Order: warm-up A, then A B, then B A (the tool's round is one session per package). Frame medians: A
  16.18 (warm-up), 16.62 and 16.50 ms; B 16.78 and 13.61 ms; p99 A 20.0, 95.5 (a session with the machine 61 % busy)
  and 21.2 ms, B 22.3 and 17.8 ms. The frame times give no clear difference; three of the five sessions sat at about
  60 frames a second. The game process used A 186, 168 and 192 % of one core, B 221 and 224 %: the D3D9 command
  stream 23-25 % against 28-29 %, each geometry worker 16-21 % against 21-24 %, DLSS frame generation's pacer the same
  (46-61 %). The machine was 18-61 % busy with other work during the sessions. The GPU's memory in the measured part:
  A 9.1-9.5 GB, B 9.4-10.0 GB, no difference beyond the spread on this map.
- **Windows Defender** on the package `0.0.0-dev.20261217223655+28554c97` and its 2,426 unpacked files
  ([`av_check.py`](../tools/av_check.py.md) `--copy --wait 300 --remove-copies`, run from a copy of the tool on the
  overflow drive so its 7 GB of copies stayed off the full system drive): every file clean.
- [`authored_mod_session.py`](../tools/qa/authored_mod_session.py.md) (`out\up1217\authored`): the Toolkit-format mod
  loads 3 materials with 9 textures and the control mod 1 with 2, and ToPBR takes none of the four authored hashes, as
  at the 0106 merge. [`game_rescan_session.py`](../tools/qa/game_rescan_session.py.md) (`out\up1217\rescan`): both
  imports give the same asset id, "Game maps looked at again" is logged, and the counts go from 9 `none` and 19
  `waiting` to 3 `none`, 19 `waiting` and 6 `automatic`, as for ADR 0263. Both sessions ended with exit code 1: after
  they put the PoC back, their rollback compares it with the depot manifests of the field install, which is on the
  public branch now (build 27128702, `gmod_win64.exe`) while the PoC is the x86-64 build, so 86 files read as missing
  and 200 as of another size. Their own checks were evaluated again from the evidence with the sessions' functions
  (`mod_loads`, the states and lines `judge` reads); the PoC's files were restored without errors.
- **The dev branch's copy** (dev build 27327625, refreshed that day by ADR 0417's task; `out\up1217\dev`, `dev2`,
  `final\dev`): the map loads, the game quits normally, no Lua error is counted, the Remix log holds only the
  shader-model lines, and the uninstall verifies the copy against its manifests (2,861 files). One run of three logged
  the portals add-on's `sh_detours.lua:34: attempt to index local 'tr' (a nil value)` (its `util.TraceLine` detour,
  under the RTX fixes' map lights at map start, when the dev build answered nil); the published package's run did not,
  and both packages' Lua is byte-identical: the dev build's nil traces, not this change.
- **The final package** `0.0.0-dev.20261217231907+49cb920f` (runtime `23a1f20e`, patches 0001-0141; `out\up1217\final`):
  release QA's `session` PASS; the sky session's dome without a texture leaves both skies as they are, as the
  published runtime does; the dev copy as above; Windows Defender clean on the `.gma` (SHA-256 `80b6a541...`) and its
  2,426 unpacked files.
- **The gate** (`tools\test.ps1 -Config Release`): passes after the option policy's table gained upstream's
  `rtx.crashReporting.sentryTags` (refused to Lua): the conventions, CTest 64 of 64, 2,929 Python tests (15 skipped).
  The first run had failed `test_lua_guards` on that option.

## The runtime on an AMD GPU, and its shaders' bindings (ADR 0428)

GitHub issue 45: a Radeon card showed one flat colour where NVIDIA's drew the game, because AMD's driver refused a
pipeline NVIDIA's accepted. Two checks cover it:

- **Every runtime build** runs [`tools/runtime_shader_bindings.py`](../tools/runtime_shader_bindings.py.md) after
  compiling (`runtime/build_runtime.ps1`, also on GitHub): each managed shader's SPIR-V bindings against its C++
  descriptor list. A mismatch stops the build before anything is imported. By hand:
  `python -I tools\runtime_shader_bindings.py --tree <built runtime tree>`. Its tests and the gate test of patch 0142
  run in `tools\test.ps1` ([test_runtime_shader_bindings.py](../tools/tests/test_runtime_shader_bindings.py.md),
  [test_runtime_rcas_bindings.py](../tools/tests/test_runtime_rcas_bindings.py.md)).
- **A game on this machine's integrated Radeon.** Start the test copy with `VK_LOADER_DRIVERS_DISABLE=nv*` in the
  game's environment (`poc_session.py` passes its own environment on): the Vulkan loader then leaves NVIDIA's driver
  out and the runtime renders on the Ryzen's Radeon, as on a player's AMD card (TAA-U and NRD, no DLSS or NRC, no shader
  prewarming). `DXVK_FILTER_DEVICE_NAME` alone does not work: with a discrete GPU present the runtime skips integrated
  ones. Check the Remix log ("Vendor ID: 0x1002", and "Failed to compile pipeline" lines). The chip has two compute
  units: allow minutes for the first shader compilation (the driver caches pipelines for the next start), and keep the
  load small (gm_flatgrass, about 960x540, `rtx.resolutionScale = 0.5`, one bounce, importance-sampled indirect light,
  no volumetrics, through `DXVK_RTX_CONFIG_FILE`): on gm_construct with the package's settings the device was lost at
  the third traced frame. It renders on its own GPU, so a game on the NVIDIA card can run beside it.

## The reflection cloud dome near the zenith (runtime patch 0144, ADR 0441)

- [`tools/tests/test_runtime_dome_zenith.py`](../tools/tests/test_runtime_dome_zenith.py.md): the fork's
  `test_numos_dome_zenith.cpp` compiled from the patches with MSVC (the rows the filter acts on, its width, its response
  to the azimuthal harmonics, rings around the zenith read as the shader reads them, rings below 43 degrees the same to
  the bit), the patch moving both dome bindings to the copy, `rtx_numos.cpp` as the series leaves it (the pass after
  NUMOS's frame bake, the option, Fast Cloud Reflections, the mips, the release), the pass and the option's default.
- In the PoC ([report](handover/zenith-starburst-report.md)): gm_construct's lake with the Enhanced sky set by the probe
  (the PoC copy keeps the Standard sky saved), straight down at calm RTX Water and straight up from under it, the filter
  switched inside the launch with `RTXDebug.Remix.SetConfig("rtx.atmosphere.numos.cloudDomeZenithFilter", ...)` behind
  the developer gate; the roughness between neighbouring samples on rings 1-25 degrees from the image's centre.

## The lens flare (runtime patch 0145, ADR 0442)

- [`tools/tests/test_runtime_lens_flare.py`](../tools/tests/test_runtime_lens_flare.py.md): the fork's
  `test_lens_flare.cpp` compiled from the patches with MSVC (the keep-out zone against every pixel the pass reads, the
  aperture, the dispersion, six spikes, the strength rule, a bound on the flare), the hook between motion blur and
  tonemapping, the pass gathering before it writes and never inside the keep-out, the hook's gates, the options' rows
  and the menu texts in six languages, and the RTX Remix tab's Lens flare row.
- In the PoC: the sun aimed by `NATIVELOADER_SKY.sky()` (bearing = 90 - yaw), the switch toggled with
  `RTXDebug.Remix.SetConfig("rtx.postfx.enableLensFlare", "False", "True")`, clear and overcast weather.

## The Enhanced sky's ice halos (runtime patch 0148, ADR 0446)

- [`tools/tests/test_runtime_ice_halos.py`](../tools/tests/test_runtime_ice_halos.py.md): the fork's
  `test_numos_ice_halos.cpp` compiled from the patches with MSVC (the 22 and 46 degree radii from ice's index, red
  inside, the darker sky inside the ring, the sun dogs at Bravais' minimum deviation and none above 61 degrees, the
  circumzenithal and circumhorizontal arcs at their elevations and limits and never on the far side, the parhelic
  circle, the tangent arc touching the 22 degree halo, the prism's inversion); NUMOS's ring off and the halo block in
  `rtx_numos.cpp`, the cirrus map's tracking and bindings; the halos only where the screen clouds or the reflection dome
  draw the cirrus; the camera's halos in the clouds' colour before the haze, a reflection's read with the dome's
  footprint; one halo copy per shader (Slang inlines them at every call: one call in the composite, one in the reflected
  sky, none in `numosVisibleSky`, intrinsics instead of `?:`); the options'
  rows. [`test_companion_sky.py`](../tools/tests/test_companion_sky.py.md)'s
  `test_ice_halos_are_a_saved_style_sent_to_the_runtime`: the editor's Halos and sun dogs row, saved, sent and kept
  across weathers.
- In the PoC ([report](handover/ice-halos-report.md)): gm_construct with the Enhanced sky set by the probe (the PoC
  copy keeps the Standard sky saved), the camera just under the map's sky, a still cirrus veil set with
  `RTXDebug.Remix.SetConfig` behind the developer gate (the game's weather off), pairs of captures with the RTX Remix
  tab's row at 1 and 0 at several light heights, at night and in Partly cloudy; each halo's position in the difference
  image against the probe's `ToScreen` of the predicted directions; frame times with the halos on and off in turns.
- **The look inside the ring needs a picture.** On the brightest 30 % of the streaks 17 to 21.4 degrees from the sun, take
  the ratio of the linear values with and without the halos: red must fall most and blue least (0.62 / 0.69 / 0.81 at the
  row's 2 with a 22 degree sun), so that a streak thins out over the blue sky. Red falling least is the clamp that turned
  streaks purple, and no unit test sees it. Look at the lake too: soft streaks, no hard dark strokes.

## The packaged layers' options (R2, ADR 0447)

- [`tools/tests/test_remix_layer_options.py`](../tools/tests/test_remix_layer_options.py.md): a made-up runtime tree
  with each form of option declaration (plain, flag, env and args macros, the Moon's `"..." #N` family, a category
  given by a named constant, the NUMOS settings file, the weather presets' pasted names, a dynamic namespace,
  `getOption` settings); undeclared keys named with their line and exit 1, unchecked families exit 0; declarations in
  comments and under `#if 0` (with conditions inside) that do not count, and comments and strings that hide no live
  one; the NUMOS library's table with a deprecated, an invented and a misspelt key; a linked folder left out; `--list`
  printing names only; and `runtime\build_runtime.ps1` calling the check before it compiles and before `-Verify`
  returns.
- [`tools/tests/test_remix_defaults.py`](../tools/tests/test_remix_defaults.py.md)'s
  `test_options_no_runtime_declares_are_left_out`: the 15 inert classic keys are dropped by a merge, the keys beside
  them kept, and no packaged layer holds one; `test_runtime_tiers.py` pins the regenerated classic layer.
- On a runtime source tree: `python -I tools\remix_layer_options.py --tree <tree>` passes for every packaged layer
  (232 keys on 0001-0145); on the classic layer before ADR 0447 it names the 15. **Run it by hand after any layer change
  without a runtime build**: no test above has a runtime source.
- In the PoC ([report](handover/r2-parity-report.md#in-the-poc)): the published package and one built from the branch,
  gm_construct at `--camera 823,-657,-79,0,0,0` with the sky held, a third launch with the 15 keys at extreme values in
  a `DXVK_RTX_CONFIG_FILE` copy of the PoC's `rtx.conf`; compare the runtime log's "Effective RtxOption values" (only
  non-default values are listed), not its "Effective Combined Config for DXVK Options", which prints undeclared keys
  too. The captures of one launch each cannot tell a small difference from chance: launch each package more than once.

## The damage mask (runtime patch 0152, ADR 0443)

- [`tools/tests/test_runtime_damage_mask.py`](../tools/tests/test_runtime_damage_mask.py.md): the patch's text: the six
  exports declared, listed and forwarded, the mask attached where a draw is committed to ray tracing and bound before
  `submitDrawState`, the surface record's slot and flag on both sides, the order of the shader's steps, the alpha rule
  and the dissolve-like flags, opacity micromaps left out, a destroyed mask's slot freed after the instance check, and
  the fork's records. The fork's own `test_damage_mask.cpp` (the exports' argument checks without a device, the alpha
  rule, the surface record) runs in the runtime's build: `meson test -C <tree>\_CompRelease_x64 test_damage_mask`.
- In the PoC ([report](handover/issue41-phase1-report.md)): a client module built for the test with
  `tools/gmod_mcp/mcp_modules.py`'s `compile_module`, put into `garrysmod/lua/bin` for the launch and removed after it,
  calls the exports from Lua; clientside models draw through `RenderOverride` with the mask set around `DrawModel`
  under `mat_queue_mode 0` (under queued rendering the draws run on the render thread, which a mask set from Lua does
  not reach). Captures in pairs for a noise floor; `rtxmask_GetStats`' counters after each step.

## Bullet holes in imported characters (the Model Hotloader's natives, ADR 0444)

- On by default since [ADR 0530](decisions/0530-the-ragdoll-joints-and-the-bullet-holes-are-on-by-default.md): every scenario of the
  Lua harness but `settings` starts in a game whose host has turned them off.
- The natives' C++ test `mmdhl_damage_tests` (CTest `damage`, `packages/model-hotloader/source/mmdhl/tests/damage_tests.cpp`)
  runs in the Hotloader's build: made-up meshes only (a plane with stretched UVs, a sleeve over an arm, a bare arm in
  front of a shirt, two patches of one part on mirrored UVs, a cape a bone has turned and moved, a UV seam and an
  island's gutter; for [ADR 0451](decisions/0451-a-hit-painted-later-is-traced-in-the-pose-it-was-made-in.md) a body
  skinned by hand, shot in one pose and painted in another, texel for texel, and the test model `native-chain.pmx` on a
  moving carrier) and a stand-in for the runtime's `rtxmask_*` exports. Compare ragged holes only: a round hole (`fray` 0)
  looks the same whichever way its edge is turned, and hid an edge laid out from the world's axes. Shoot at the rim of the
  cloth too: a hole there is lost by a slip that changes nothing elsewhere. Build the stage as
  [packages/model-hotloader/README.md](../packages/model-hotloader/README.md) says, then
  `cmake --build <work>\src\build --config Release --target mmdhl_damage_tests` and run
  `<work>\src\build\bin\Release\mmdhl_damage_tests.exe <work>\src\tests\fixtures\native-chain.pmx` through
  `tools\lib\hidden_desktop.py` (without the model it prints its usage and exits 1); the full suite is
  `ctest -C Release` there (`character_import_worker` fails in this repository's copy: its script is not kept).
- **What a hole costs has to be measured on many characters.** The add-on's own showed 1-9 ms and hid that a part whose
  texture repeats took 200 ms to more than a second for one bullet ([ADR 0453](decisions/0453-bullet-holes-before-anyone-turns-them-on.md)). A program linked
  with the natives' library, a stand-in for the runtime's masks and a list of model files (read only) shoots each at
  random places of its cloth and keeps the slowest; compare the paint before and after a change texel by texel in the
  same run. Count the time the thread itself was on a processor (`QueryThreadCycleTime`), not the clock: beside another
  build a hole of 37 ms took 8 s by the clock. Give both versions the same shots: a list of parts from one of them, or a
  change of the rule for what tears moves the shots and the comparison says nothing. Names of parts too: run the default
  rule over a whole library and read what changes.
- [`tools/tests/test_hotloader_damage.py`](../tools/tests/test_hotloader_damage.py.md) reads the bindings, the
  renderer's split draw, the files both realms load, every phrase in the seven catalogs, the standalone bullet damage
  add-on leaving carriers alone and that nothing announces the feature, and runs
  [`hotloader_damage_harness.lua`](../tools/tests/hotloader_damage_harness.lua.md) under LuaJIT (phase 3,
  [ADR 0448](decisions/0448-bullet-holes-from-the-games-hits.md): the settings' defaults and what is kept of them, that
  nothing runs while the switch is off, the server's hits, rate
  limit and messages, the client's options, rays, hole limit, waiting hits and clears);
  [`test_runtime_damage_mask.py`](../tools/tests/test_runtime_damage_mask.py.md) checks the natives' copy of the
  runtime's C types against patch 0152.
- In the PoC ([report](handover/issue41-phase2-report.md)): a test package from the branch, a temporary server add-on
  that spawns the character the add-on comes with as a frozen ragdoll, and a client probe that shoots it through
  `DamageHit` from a fixed camera with the game's own queued rendering, captures before and after, the albedo and
  roughness debug views, the test command `mmdhl_damage_shoot`, the character falling with its holes, a clear, the
  frame times and `rtxmask_GetStats`' counters; `cfg/client.vdf` and `cfg/server.vdf` are put back after the run. For
  phase 3 the helper also fires real bullets from the player (`FireBullets`) and an explosion (`util.BlastDamage`) at
  the character, and the probe turns the switch on, sets the hole limit, opens the parts window and the settings tab
  (captured with the HUD drawn: `--hide-hud` hides the windows too) and clears through the right-click entry. For
  phase 4 ([ADR 0450](decisions/0450-bullet-holes-for-later-players-corpses-and-copies.md)) the helper also aims at an
  entity, spawns citizens carrying the character, kills them with a real bullet (`SetShouldServerRagdoll(true)` for a
  kept corpse: `ai_serverragdolls` set from Lua just before did not take), keeps an entity from the player's game
  (`SetPreventTransmit`: a spawned ragdoll goes dormant and the Hotloader releases its instance; a corpse the game made
  did not), copies with the duplicator (`SetLocalPos`, `Copy`, `Paste`) and round-trips the map through `gmsave`; the
  probe wraps `D.Replay` to record every log and what it queued. For ADR 0451 the helper also poses the frozen ragdoll
  (each physics object set for eight ticks, then held: bent, laid down, turned) and fires single bullets at places apart
  from each other, so each hole's newly cut texels can be compared; the probe wraps `D.Apply` and compares each hit
  painted live with the same hit, by its seed, painted again after holes went off and on, in another pose and from a
  save. A comparison needs the paint of the moment of the shot: a crumpled skirt goes on moving, and one painted seconds
  later is another hole. Clear and shoot again at once as well: that is how the renderer's stale buffers showed. A
  character lying on its back shows what its skirt hides: take its numbers, and pictures of it upright.

## The 3D skybox's room (the fixes' patch `skybox-room`, ADR 0457)

- **Offline:** [`tools/tests/test_skybox_room.py`](../tools/tests/test_skybox_room.py.md), with `NL_GAME_ROOT` naming an
  install for the game's own gm_construct and gm_flatgrass. After a game update
  [`hook_signature_audit.py`](../tools/qa/hook_signature_audit.py.md) must find `CullNodeAreas` and `DrawLeaf` once each.
- **In the game,** the Enhanced sky, clear, 12:00 in summer (`nativeloader_sky_time 12`,
  `nativeloader_sky_time_passes 0`), on gm_construct's plaza: a hard shadow under a lamp post, no city straight overhead,
  and one console line at the map's start, "3D skybox camera at -1428 1645 10991 (area 1): its room stays out ...".
- **Compare only from a map's start.** Set `rtx_patch_hide_skybox_room` and load the map again: Remix keeps the room's
  parts that are out of view when the switch goes to 1 in the middle of a map, or after a visit into the room, until the
  view has passed over them.
- **Also:** a level change there and back, `nativeloader_sky_here map` and `auto` (the city around the map with the first),
  noclip into the room, a map whose room stands over it, and one where it does not: the pictures with the switch at 1 and 0
  must differ in light only.
- `RTX_NUMOS_TRACE_PLACEMENT=1` in the game's environment: `groundUnits` near the map's ground (-144 on the plaza), never
  climbing toward 11,000.

## The feet on the ground in dances (ADR 0463)

- **Offline:** [`tools/tests/test_mmd_ground.py`](../tools/tests/test_mmd_ground.py.md). Its harness measures the soles
  with whole matrices, and runs the server's and the client's own code side by side through a dance.
- **In the game,** with one of Garry's Mod's own characters (Kleiner's player model, Alyx) and an imported one, on level
  ground: "Keep the feet on the ground" on and off while the dance plays, at a knee bend, a jump and a pose on the floor.
  In the countdown the soles of the reference pose are on the floor. The Height offset moves the dancer at once.
- **For numbers,** the server's `GetBoneMatrix` with the points of `MMDVMDNPC.Ground.Shapes[model]` gives the soles as the
  engine poses them. The client's `ManipulateBonePosition` of the pelvis must be the server's at the same frame.
- **Start a dance over while its dancer dances.** The server's bones are then up to a tenth of a second old. The second
  look in the countdown has to correct them.
- Also: a group, yourself with the wheel, a resized character (`SetModelScale`), a dance with scene cuts, one with a stage.

## Characters, water and glass that are alive (2026-12-24, ADRs 0529 to 0585)

The round's films and numbers come from a bench of its own (`out/lab` of its worktree, not tracked): it puts changed
files into the published package, starts a copy of the public build on a hidden desktop, runs a client probe, films it
with sound and writes numbers down. For every part:

- **A film runs on exact game time**, so it cannot show a long frame. Look for stalls in a session without one.
- **Judge with two sets of settings**: a new player's after the first start, and the user's own saved ones.
- **What the natives draw is not in the flex weights.** `mmdhl.native.LifeInfo(instance)` has a character's face,
  lids, mouth, eyes and hands as they are shown.
- **A tape of `EntityEmitSound` hears what a later hook silences.** The engine's own mix does not:
  `startmovie <name> wav`, `endmovie` ([RESEARCH.md](RESEARCH.md)).
- **Read the hook and timer tables** before a character, some water or a pane is there and after the last has gone:
  they have to be the same.

### The Model Hotloader's natives (ADR 0536, ADR 0537, ADR 0566)

- **Offline**, in the Hotloader's build: the CTests `life`, `wet`, `skin_stream` and `damage` on the fixtures, and
  `mmdhl_skin_stream_tests` on any PMX files named to it (buffers written in part against whole ones, byte for byte).
  `mmdhl_life_film` draws the life layer without the game, for whoever tunes a curve, and `--survey` measures the
  faces of a library.
- **Order matters.** A character that got its life beyond 3,500 units and was then walked up to read an empty list,
  which would have ended the game (found by a reviewer's program): the tests begin 1 to 17 frames far away. Let a
  layer fail, go and come back; let a corpse be the ninth who lies still.
- **A model that asks for too much**: group expressions 128 wide and 6 deep have to be measured in milliseconds.
- **In the game**: bytes uploaded a frame while a character stands, blinks by a server's flex, and has eight holes;
  one who lies still, awake and posed; what happens when somebody looks at a thing that is no character.
- **Never test at the map's origin.** In the first picture of every new life the chest was flung 17 to 250 units away,
  the farther from the origin the more. The test stands at (3000, -2000, 100) and (-15500, 15000, -2000) and compares
  every vertex of forty pictures with a twin without a life.
- **Take each repair out again** and see that a test fails. Twelve were; two had no test and one passed all the same.

### Life and feelings, the last moments, water, and a ragdoll's muscles (ADR 0531, ADR 0532, ADR 0564, ADR 0565, ADR 0576, ADR 0577)

- **Offline**: [`test_hotloader_life.py`](../tools/tests/test_hotloader_life.py.md) (the mind over whole evenings, the
  net with every bit counted, one mind through a stand-in body, death and corpse, the page, the peace with EEER,
  nothing at all while it is off) and the muscles in
  [`test_hotloader_anatomy.py`](../tools/tests/test_hotloader_anatomy.py.md). EEER's whole real server file on a
  made-up server, today's and the new one, is the test that found the most beside it.
- **In the game**, filmed from before the face: a shot in the arm, a wave, the camera, twenty seconds in which nobody
  does anything, two who stand together, picked up from the front and by one hand, sat against a wall, asleep and
  touched, a gun pointed and taken away, a friend hurt, a shot past the head, a soldier shot down. Most of an evening
  has to be calm.
- **What must be left alone**: a dance, a face or eyes posed with the game's tools, a ragdoll frozen in part or all
  over, a statue, one welded on its feet. Put a player back to life with the imported character, with EEER installed
  and without.
- **Rest**: a dozen ragdolls round a player for minutes; count those whose bodies are awake.
- The layer keeps settings in files of its own (`data/mmd_hotloader/life_*.json`): delete them after a test, or the
  next one runs with them.
- **Deaths and drownings** are scenes of the same harness (one death by each cause, many at once, copies and saves of
  the dead, a second hit, a pool's edge). **In the game**: a deadly hit from near and far, one who runs, a head shot,
  a hit into somebody who lies dead, a step on them; a face held under water, dropped into deep water, face down in
  the shallows, taken out and brought back with the use key.
- **Shoot at the surface of a body, not at its joints.** Every film of the round had been shot exactly at the joints,
  where the nearest joint is always right; a critic who aimed like a player found in one session that a hit in the
  chest was taken for an arm.

### Sounds (ADR 0538, ADR 0539, ADR 0569, ADR 0574)

- **Offline**: [`test_sounds.py`](../tools/tests/test_sounds.py.md) (tables, choice, limits, the handing over, the
  encoder, the packager, and that no recording lies in the repository),
  [`test_hotloader_body_sound.py`](../tools/tests/test_hotloader_body_sound.py.md) (both halves of the bodies' sounds,
  joined by a wire that checks every bit).
- **The archives are not in git**: `python tools/sound/build_sounds.py --check` compares those under
  `out/inputs-alive/sounds` with `clips.json`.
- **In the game**, recorded in the engine's own mix: a fall on each ground, a corpse of the player's game alone (an
  NPC shot dead with the default settings), a soldier's pain and death (sentences, `invalid.wav`), a fall into water
  with RTX Water on and off, a dragged body, heels and bare feet. Search the mix for the game's own clips: none may be
  left where ours sounds.
- **First plays** have to be timed with files that Windows does not hold in memory.
- **How loud a breath is** cannot be told from a list: find it in the engine's own mix by its likeness, at 35 cm, 75
  cm and 2 m, at ease and after an effort. A footstep is the measure.
- **Beside a sound muffler**: the same fall and the same death with `nlsounds_muffler_last` 0 and 1.

### Water (ADR 0540 to ADR 0543, ADR 0570, ADR 0571)

- **Offline**: [`test_rtx_water_contacts.py`](../tools/tests/test_rtx_water_contacts.py.md) runs the shipped Lua with
  bodies made of boxes (falls, throws at up to 5,000 units a second, a floor beside a raised pool, two ponds of nearly
  one height, riding, standing, sounds, the drops on the view);
  [`test_rtx_water_alive.py`](../tools/tests/test_rtx_water_alive.py.md) compiles the native core's copies and runs
  `coretest` and `cardtest`; [`test_water_textures.py`](../tools/tests/test_water_textures.py.md) and
  [`test_rtx_water_look.py`](../tools/tests/test_rtx_water_look.py.md) check pictures, tags and materials.
- **Three states of the core**: Version 6, an older one, none (`rtx_water_native 0`). White water flies in each; clear
  drops only in the first, and the page says why.
- **In the game**: a body and a crate falling in, a body lifted out by the physics gun, somebody wading and dragging,
  a grenade, bullets, one's own jump and dive, a character standing and dancing on the water, at noon, dusk and night.
  After it all nothing of RTX Water may run (`RTXWaterNative.Rest()`). What a wave costs a frame: calm water, waves,
  calm again, in one launch.
- Every moving vertex says where it was in the picture before: look at fast drops with ray reconstruction and with
  frame generation.
- **Water at another height than 0**: gm_construct's lake lies at -160. For a day bubbles rose out of it through the
  air.
- **First person**: wade in slowly and running, come up again, with a weapon in the hand. Foam at 4K by day and by
  torchlight, one film at the game's speed.

### Glass (ADR 0550 to ADR 0553, ADR 0567, ADR 0568)

- **Offline**: from `tools`, `python -m unittest discover -s tests -p "test_*glass*.py"`: fracture, server and wire,
  the look on 120 real fractures ([`test_glass_look.py`](../tools/tests/test_glass_look.py.md)), crumbs and drifts,
  bullets that go on, and that the package holds what `tools/glass` makes.
- **A hook in a test gets exactly the fields the engine gives it.** One that was handed a `Callback` by the test's own
  table passed, while no real weapon's callback was ever seen.
- **In the game**: a body, a crate, a player and bullets through window, tempered and wired glass; a blast in a street
  and one in a house whose windows belong to the engine (`func_breakable`); the same pane from both sides, in front of
  a dark room and against the light, by day, at dusk and by flashlight; rain; the floor afterwards. Walk through the
  hole in a wall that stands at 45 degrees to the map's axes.
- **Cost**: five panes struck one after the other, the add-on's own clock round its tick and its draw hook, while the
  glass falls and when it lies.
- **The module's own test** (`glass/native/tests/test_grains.cpp`): heaps, soles, blasts, a plate that holds; both
  orders with RTX Water, whose meshes go through the same interface.
- **What stands in a frame**: count the shards on the server and on the client after each weapon, a crate, a body and
  a walk through; they have to be the same.

### The Dynamic Active Ragdoll (ADR 0533 to ADR 0535, ADR 0562, ADR 0563, ADR 0578)

- **Offline**: [`test_hotloader_active.py`](../tools/tests/test_hotloader_active.py.md) (from this round `muscles`,
  `carried_struggle`, `small_floor_writhe`, `dying_muscles`, `neck_bears`, `loosed`, `refused` and their neighbours)
  and the crate's own tests. A bench of its own runs the real Lua and the real module against a made-up physics with
  joints and contacts: compare two versions with the same dice there, at 66 and 120 ticks, and trust no absolute
  number of it. In the tests' harness `math.Rand` answers the middle unless `options.dice` is given, and
  `PhysObj:LocalToWorld` does not rotate.
- **Every way out of a hold**: the gun let go, a tie loosed, a tool's freeze taken off, exhaustion, "Put down", a
  death, the switch. Afterwards gravity is on, the engine has the body or nobody does, and the NPC stands and is seen.
- **Touched without any force** a character has to keep its place; a look at somebody must not push.
- **In the game**: shot in the arm and the chest, a blow, a crate on the head, held by the back and by a hand, thrown,
  down and up again on a stair, dying; from low before the face.
- **Offline** too: [`test_hotloader_handover.py`](../tools/tests/test_hotloader_handover.py.md) (who shows a character
  while NPC and body change places, for a client that hears late or not at all) and
  [`test_hotloader_seen.py`](../tools/tests/test_hotloader_seen.py.md) (the watch, the wait at a spawn, the hiding
  add-on).
- **Everybody alive is drawn**: a soak of hits, hand-backs, deaths and removals, a look in every picture at whoever is
  alive; go round a corner after a hit and come back; spawn on slopes and stairs.
- **An enemy left alone** for a minute, on open ground and behind a house; a player who stands on somebody; a thing
  frozen on them.

### The renderer (ADR 0544 to ADR 0549, ADR 0554 to ADR 0559)

- **Offline**: the fork's unit tests `test_particle_light`, `test_solid_glass`, `test_glass_light`,
  `test_glass_glint`, `test_lamp_glints`, `test_wet_slots`, `test_wet_look`, `test_lamp_eye`, `test_damage_mask`,
  `test_water_optics`, `test_water_foam`, `test_water_surface`; a small scene without the game for each part (dust
  beside a lamp that goes out, a pane before a dark room, a pool in a hall with closed shutters, a cellar under a
  pool, water that is laid out anew).
- **What the shaders cost nobody**: ask NVIDIA's driver for registers, spill and code of the large shaders with the
  options compiled in, without any glass, water, sprite or wet thing about, and compare with the runtime before.
- **Build the shipped `d3d9.dll` from the commits alone**: the round's test builds held private parts.
- **Black pictures**: look first whether a shader was being compiled (`rtx_context.cpp` traces nothing then).
- **In the game**: smoke at noon, against a low sun, beside a lamp, in the flashlight and in the shade; glass by day,
  in rain, at night and in snow, a dozen breaks with every picture looked at; a character dry, waded, soaked and damp,
  also behind the pause menu; a dive in clear and in murky water, by day and by night; an indoor pool; rings and foam
  after something fell in. Slowed films need `--conf rtx.timeDeltaBetweenFrames=8.3333333`.

### Every effect has a switch (ADR 0572)

- **Offline**: [`test_effect_settings.py`](../tools/tests/test_effect_settings.py.md) lets the shipped pages build
  themselves, touches every control and presses every reset button: a new setting without a control, a text in seven
  languages, a default in its range or a way back fails, and so does a page whose 100 percent is not the renderer's
  default. [`test_effects_rest.py`](../tools/tests/test_effects_rest.py.md) finds what hangs on every frame, tick or
  sound and is never taken down. [`test_rtx_water_options.py`](../tools/tests/test_rtx_water_options.py.md) finds a
  switch that nobody asks. [`test_panel_rows.py`](../tools/tests/test_panel_rows.py.md): the pages in the menu's
  narrow column.
- **In the game**: **RTX Remix > New effects**, untick each switch with the mouse and see the effect go at once;
  "Everything back to how it came"; at 4K beside an add-on that enlarges the menu, in the width the menu has.
- **Off means off**: with bodies falling into water, glass lying about and somebody shot, untick all;
  `hook.GetTable()` and the timers of both realms have nothing left of the round's parts.

### Beside other add-ons

- A test copy has none. Copies of the Lua of 134 of the user's add-ons, with their settings, found a sound muffler
  that kept every other hook from being asked, pages that could not be used in their enlarged menu, and an add-on that
  hides ragdolls. Three Lua errors of theirs come from missing models and data.
- **A probe can make the fault it finds.** One had put the player into the vehicles' collision group, and enemies
  vanished; in ordinary play none did.

### The guide

- **Offline**: [`test_companion_guide_labels.py`](../tools/tests/test_companion_guide_labels.py.md): every page, menu,
  switch and value the new texts name stands in the add-ons' own texts, in all six languages. After a switch is
  renamed run `tools/companion_i18n.py update`, then this test: it names the sentence.
- **In the game**: do what the page **Things to try** says, with a new player's settings.

### Two players on one computer

Two test copies with `-multirun`, one as a host that listens on the computer's own network address, the other as a
guest that types `connect`, with a relay between them that holds every message back for 20 ms. The same moment is
asked for and photographed on both screens, and both consoles are read for Lua errors. It holds both copies' locks, so
no other session runs beside it.

Worth its price before a release: in its first evening it found that a guest fetched every character the host had
saved, that the host's game stood still for each, and that a guest's computer started a second, deaf copy of the
glass, the sounds and the water ([ADR 0584](decisions/0584-a-guest-fetches-the-characters-that-stand-there.md)). A
harness that runs one side's Lua cannot see any of these. Play it once with `sv_allowcslua 0`, the game's default, and
once with 1.

## Repeating the Alive 5 native checks

Use an extracted Model Hotloader source tree with the pinned dependencies, configured as in
[the source guide](../packages/model-hotloader/source/Source.md). Build the tested targets in Release and keep the
runtime DLL from that exact build. The skin stream executable lives in `build/Release` and finds this DLL via
the process PATH. Run CTest on a hidden desktop from the configured source tree.

```powershell
$env:PATH = (Resolve-Path build/bin/Release).Path + ';' + $env:PATH
python "<repo>/tools/lib/hidden_desktop.py" --require -- ctest --test-dir build -C Release --output-on-failure -R '^(life|wet|pinned_bones|bone_scale|flashlight_overlaps|skin_stream|native_runtime|character_loading|damage|hands_solver|hands_model|hands_map|gpu_skinning.*)$'
```

The life fixture measures motion on the rig. [Field observations and test coverage](handover/alive5-field-report.md)
include the two-player check using real secondary fire. Calling a tool's handlers directly misses the prediction replay.
