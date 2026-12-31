# RTX fixes package inputs

## An edge no face uses does not cost the map (2026-12-31)

The thirty-fourth patch, `leftover-edges`, follows `water-kinds`
([ADR 0512](../../docs/decisions/0512-an-edge-no-face-uses-does-not-cost-the-map.md)). The module's map reader, which the
fixes use where NikNaks is not loaded, refused a whole map for an edge that names no vertex. The compiler VBSP++ can leave
such edges in a map; no face uses them. The reader now checks an edge where a face uses it. The part ships:

- `modules/gmcl_RTXFixesBinary_win64.dll`, for the x86-64 branch: 2,310,656 bytes, SHA-256
  `7e3b1faca4ca822cd65b5b9f7dba1a0137023f7ec66788eaa5c658025bae19e8`
- `modules/gmcl_RTXFixesBinaryMain_win64.dll`, for the others: 2,302,464 bytes, SHA-256
  `68d17ff7b5bfce0507347cb84edb06223974cf9d69dc7ea980608d6e0d128383`

[Patch, tests and build record](licenses/oversized-skinning/leftover-edges/README.md)

## Separate profiles and water on 28 December 2026

Both fixes clients include the [FSR quality change](licenses/oversized-skinning/fsr-quality/README.md)
after raster lighting. The [renderer change](licenses/oversized-skinning/renderer-change/README.md) follows it: while the
engine makes its materials again the module's worker rests and its textures are let go, and the skinning hooks leave the
draws of Source's own shaders alone. The [water client](garrysmod/garrysmod/addons/rtx_water/lua/rtx_water/cl_core.lua.md)
keeps the simulation and releases only the traced material bindings when Source takes over.
The Source copies of the spray, bubble and wet mark atlases come from the
[project textures](../../tools/glass/source_textures.py.md).

## Source lighting during a live renderer switch

The [studio hook](licenses/oversized-skinning/raster-lighting/README.md) keeps the engine lighting
decision on rigid models during Source rendering. Both client lines use the patch. The companion's
[controller](../../companion/nativeloader/lua/autorun/client/nativeloader_renderer.lua.md) tells the
client when to release the traced water materials and skip shadow helpers, lighting overrides and
unnecessary light updates. The return uses the current water setting and the saved visibility
controls. The packaged copy keeps the compatibility shaders and geometry checks.

While Source draws the map ([ADR 0646](../../docs/decisions/0646-what-rtx-and-source-share.md)):

- The custom renderers of Performance Mode and the scans for categories rest. A map that starts in
  Source is scanned at its first return.
- A lit lamp projects its own light, and lamps and lights have Sandbox's glow.
- The patches of ARC9 and MW Base stand back, so sights, scopes and camos are the weapon bases' own.
- Under Seamless Portals no pair is given to Remix, and the picture in the opening is a quad of the
  3D view instead of a rectangle on the screen.
- Mirrors are sent to the host alone, never to another player.

The game makes every material anew at a switch. What the fixes' Lua had written on them is
written again by the companion's
[recorder](../../companion/nativeloader/lua/autorun/_nativeloader_material_writes.lua.md), for path
tracing only. Nothing here keeps a second list. The solid colours are painted and bound again by the
material pipeline.

The GPL-2.0 fixes are imported from the user's fork; [LICENSE](LICENSE) applies. Binary payload
changes go through [`inputs.py import`](../../tools/inputs.py.md). Part notes and corresponding
source under `licenses/` are reserved documentation, excluded from the payload index. The package
builder includes the existing `licenses/oversized-skinning/` tree in the remixbinary add-on as its
native source bundle, including the R6 change below.

## The loader update the package delivers (ADR 0323)

`loader/` holds the latest released loader's record (`loader-update.json`), its signature and its two DLLs under
their release asset names, as the release published them. Only `tools/loader_update_release.py import` writes it,
after checking the signature with a release build's `nlctl` and each DLL against the record; it replaces the
previous release's files. The package carries them under `native/payload/loader/`
([ADR 0323](../../docs/decisions/0323-the-loader-update-delivered-with-the-rtx-package.md)). Empty until the first
release that can update itself.

## The 3D skybox's room stays out of the whole-map drawing (2026-12-22)

The twenty-seventh patch, `skybox-room`, follows `lua-safety`
([ADR 0457](../../docs/decisions/0457-the-3d-skyboxs-room-stays-out-of-the-whole-map-drawing.md)). The whole-map drawing
took the sealed room of a map's 3D skybox with it. Over gm_construct that room kept the sun off the ground while the Sun
was high, and its miniature city hung in the sky. The module finds the room in the map's file at the map's start and
leaves its leafs out of what a view draws, unless the view stands in the room. `rtx_patch_hide_skybox_room` 0 draws it
again. The builds it shipped (replaced since):

- `modules/gmcl_RTXFixesBinary_win64.dll`, for the x86-64 branch: 1,978,368 bytes, SHA-256
  `7e926e10e98e4a9b626cde4a2a277a86f4cf1bb8ccda7438d421479411a4d436`
- `modules/gmcl_RTXFixesBinaryMain_win64.dll`, for the others: 1,969,664 bytes, SHA-256
  `f95eac2548b2af8edcba66db9a90ca42ee18b315337e35000ca913e08668a45e`

[Patch, tests and build record](licenses/oversized-skinning/skybox-room/README.md)

## Nothing held while Lua may run, and text only in its option's form (2026-12-21)

The twenty-sixth patch, `lua-safety`, follows `rigid-hardware`
([ADR 0454](../../docs/decisions/0454-nothing-of-a-modules-state-held-while-lua-runs.md)). A Remix option takes text
from Lua only as one plain line in the form that option's reader knows. The map reader, the texture tracker and the
categoriser hold nothing of the module's state that Lua, running in the middle of one of their answers, could free. The
debug module has the same change as its second patch, version 0.2.3. The debug modules are the part's; the two builds of
the fixes' module are replaced by the twenty-seventh patch's above:

- `modules/gmcl_RTXFixesBinary_win64.dll`, for the x86-64 branch: 1,966,080 bytes, SHA-256
  `5b519aadf6029d057bb4da4c71615c5ce6f16a288a1cd52d99cfe6ccfecd46e1`
- `modules/gmcl_RTXFixesBinaryMain_win64.dll`, for the others: 1,958,400 bytes, SHA-256
  `0ecfcda000abcb7ff7b91a9f7eb01cb45340cd70f54b32a943e132ff247b3aea`
- `modules/gmcl_rtxdebug_win64.dll`, for the x86-64 branch: 449,024 bytes, SHA-256
  `f99e34e17bdf5f2528d9f614fac5cdf87e3bd6cb4f735a4d0dc1566f926fcd36`
- `modules/gmcl_rtxdebugMain_win64.dll`, for the others: 421,376 bytes, SHA-256
  `7d100993d8cdba4017ab2ff62578edb72758f2e8de58ad8809b5bdb086e8696b`

[Patch, tests and build record](licenses/oversized-skinning/lua-safety/README.md) ·
[the debug module's](licenses/rtxdebug/lua-safety/README.md)

## Rigid models on the hardware path (2026-12-16)

The twenty-fifth patch, `rigid-hardware`, follows `rigid-groups`
([ADR 0401](../../docs/decisions/0401-props-cost-less-cpu-under-rtx.md)). With the session settings' `mat_softwareskin 1`
(a start with cheats on: a map from the console or the command line) studiorender skinned every model on the CPU each
frame, static props included, where a start from the main menu draws them on the hardware path. A model of one bone
now draws on the hardware path in every start (`r_hwskin_rigid`, on by default and not archived); models of several
bones keep the software path. On gm_frutiger_aero's 3,738 static props this took most of the render thread's frame.

The builds it shipped (replaced by the twenty-sixth patch's above):

- `modules/gmcl_RTXFixesBinary_win64.dll`, for the x86-64 branch: 1,946,112 bytes, SHA-256
  `33468ac9d93f23f974f2df90afe2a5f10566a858a75073640b5448d108908087`
- `modules/gmcl_RTXFixesBinaryMain_win64.dll`, for the others: 1,937,920 bytes, SHA-256
  `a211db8704a751de5be5de948383da2901bb703493788f2d4514d20488e643a2`

[Patch, tests and build record](licenses/oversized-skinning/rigid-hardware/README.md)

## Rigid model groups of 32,768 vertices or more (2026-12-16)

The twenty-fourth patch, `rigid-groups`, follows `niknaks-fallback`
([ADR 0400](../../docs/decisions/0400-rigid-model-groups-of-32768-vertices-or-more-drawn-on-the-hardware-path.md)).
Source's software draw refuses a model group of 32,768 vertices or more, and ADR 0053's hardware draw for such groups
wanted a certificate that refused every vertex naming no bone, which is how studiomdl writes a one-bone model (a
`$staticprop`). So a rigid model's big group never reached Remix: gm_frutiger_aero's globe, escalators and sculpture.
A model of one bone has no palette to certify; its oversized groups now take the hardware draw without one.

The builds it shipped (replaced by the twenty-fifth patch's above):

- `modules/gmcl_RTXFixesBinary_win64.dll`, for the x86-64 branch: 1,945,088 bytes, SHA-256
  `6765253996fa474f6626f6f94f8ee2817c6017bd40a90a77e377b2e618b856a4`
- `modules/gmcl_RTXFixesBinaryMain_win64.dll`, for the others: 1,937,408 bytes, SHA-256
  `782aca237d7f9864e65b3fa9ee72e55eb8e0249ddcdf65f8f12bc4b38e3a1cd6`

[Patch, tests and build record](licenses/oversized-skinning/rigid-groups/README.md)

## NikNaks no longer carried (2026-12-11)

[ADR 0389](../../docs/decisions/0389-the-rtx-package-carries-no-niknaks.md): NikNaks' licence (BSD-3-Clause with a
fourth clause) does not allow redistribution in the Steam Workshop without its author's written permission, so this
part no longer holds `garrysmod/garrysmod/addons/niknaks`, and `tools/package_fixes.py` leaves out an add-on of that
name should a later import of the fixes fork, where it is a submodule, bring it back (`RETIRED_ADDONS`). Players get
NikNaks from its own Workshop item, which the RTX item lists under Required Items; without it the fixes read the map
with the reader below.

## The map read without NikNaks (2026-12-11)

The twenty-third patch, `niknaks-fallback`, follows `render-thread-vars`
([ADR 0388](../../docs/decisions/0388-the-rtx-fixes-read-the-map-without-niknaks.md)). The fixes' Lua reads the map
with NikNaks, Nak2's Lua library, which this part carried until ADR 0389 (`garrysmod/garrysmod/addons/niknaks`,
unchanged from its upstream commit `3ff7b4d`). Where NikNaks did not load, `autorun/cl_rtx.lua` stopped at its `require("niknaks")` and
none of the fixes' client Lua ran. The module now has a reader of Source maps, the global table `RTXMapReader`, written
from Valve's format. Since [ADR 0390](../../docs/decisions/0390-the-rtx-fixes-own-map-interface.md) the fixes' Lua
asks the map through their own interface, `remixlua/rtx_map.lua` (`RTXMap`): NikNaks' public methods when NikNaks is
loaded, that reader otherwise, the answers in the interface's own shapes; `cl_rtx.lua` tries NikNaks in a protected
call and starts the interface; `rtx_map_source reader` uses the reader anyway, for tests. (Under ADR 0388
`remixlua/niknaks_fallback.lua` stood in NikNaks' place instead.) The part ships both builds:

- `modules/gmcl_RTXFixesBinary_win64.dll`, for the x86-64 branch: 1,945,088 bytes, SHA-256
  `9e027071a156c3be816000fe92973987bb2caaaaccf044e23f21120f179a0980`
- `modules/gmcl_RTXFixesBinaryMain_win64.dll`, for the others: 1,936,896 bytes, SHA-256
  `db34b9eda8352b21842d859a911d5fbc4b6f5e089051d07dc59f40d93f0ca2f9`

[Patch, tests and build record](licenses/oversized-skinning/niknaks-fallback/README.md)

## Material variables off the main thread (2026-12-03)

The twenty-second patch, `render-thread-vars`, follows `engine-lines`
([ADR 0331](../../docs/decisions/0331-the-rtx-fixes-find-material-variables-off-the-main-thread-without-the-symbol-search.md)).
The texture tracker looked material variables up by name (`IMaterial::FindVar`) on the render thread, and the
engine's name search is not safe beside another thread's: under queued rendering the game's own lookups missed now
and then, and Lua's `IMaterial:GetTexture` returned nil for a frame (GMod's Derma skin then raised
`lua/derma/derma_gwen.lua:14: attempt to index local 'tex' (a nil value)`). Off the main thread the module now finds a
variable in the material's own parameter list, leaves out a material not precached yet, and asks for a material by
name only when it is loaded; on the main thread nothing changes. A rarer remainder stays; `autorun/cl_rtx.lua` asks
a nil from the client's `IMaterial:GetTexture` again, at most twice, once the module has opened
([ADR 0332](../../docs/decisions/0332-a-transient-gettexture-nil-is-asked-again.md)). The part ships both builds of it:

- `modules/gmcl_RTXFixesBinary_win64.dll`, for the x86-64 branch: 1,850,368 bytes, SHA-256
  `4139f9565b1ac4850f9c77f9dec743475fdb224571bdb65e095efb5e96b118cf`
- `modules/gmcl_RTXFixesBinaryMain_win64.dll`, for the others: 1,834,496 bytes, SHA-256
  `14835eb3fdb14e7bf3d5034dc72426d957799af06d3617d66c6e1857fcc10e98`

[Patch, tests and build record](licenses/oversized-skinning/render-thread-vars/README.md)

## Both engine lines (2026-12-02)

Garry's Mod's default, prerelease and dev branches run another engine build than the x86-64 branch
([ADR 0309](../../docs/decisions/0309-the-packages-native-modules-on-both-engine-lines.md)). The twenty-first patch,
`engine-lines`, follows `bind-pins`: the client module's source builds against either line's headers, keeps what it
knows about the engine privately (signatures, byte patches, table positions, offsets) per line, takes the game's root
from the module's own place, and checks at open that it is in the engine it was built for. The part ships two builds
of it:

- `modules/gmcl_RTXFixesBinary_win64.dll`, for the x86-64 branch: 1,845,248 bytes, SHA-256
  `ab88b7710300be57e660637152b4c1ec29c35fbd349190a0ca5edc70c701d0ff`
- `modules/gmcl_RTXFixesBinaryMain_win64.dll`, for the others: 1,828,864 bytes, SHA-256
  `8d34b3b08c135bf8b9b62c666c246b1f5d8665092ce853e8f2413a319aa69132`

The add-on's Lua asks for the one of the layout it finds (`garrysmod/bin/win64/lua_shared.dll` exists on the
default, prerelease and dev branches; GMod's `BRANCH` says "x86-64" on both) and, when that one answers "engine line
mismatch", for the other. The optional Water and debug modules now use the same selector after either fixes client opens. [Optional module build record](licenses/rtxdebug/engine-lines/README.md) RTX Water's Lua (`rtx_water/cl_core.lua`) reads a material's flags as none where the game
gives nil for them, as the default branch's game does for a material nothing has drawn yet: its start failed there
on reading back what an earlier start had saved.
[Patch, tests and build record](licenses/oversized-skinning/engine-lines/README.md)

## The bind cache pins scene materials only (2026-12-01)

The texture tracker's bind cache no longer holds a reference on the menu's, the HUD's or web panels' generated
materials (the VGUI texture group and the non-scene names): their owners delete them while the game runs, and the
held reference had kept them and their textures in memory past that delete. Their facts now come from a per-thread
table keyed by the object and its name's text, with no reference. The twentieth patch follows `hook-entry` and gives
`source` tree `69a0c30e59c7a63c74e427d931b6d8ccff17e6bc`; it also ends a debug line with a newline.

`modules/gmcl_RTXFixesBinary_win64.dll` is 1,845,760 bytes, SHA-256
`04c1e4204e84a92e4409ab42b257addcc59e3b7593350c105cc86941e058af93`, built as the optimised module is.
[Patch, tests and build record](licenses/oversized-skinning/bind-pins/README.md)

## Studio lighting detour at the function entry (F3)

The optimised client module now hooks `R_StudioSetupSkinAndLighting` at its first instruction.
On PatchVersion 2026.04.29 the previous match skipped the engine's RBX save. The trampoline now
includes that save, which the detour relies on when passing the studio renderer to the bone-count check.
The module checks x64 unwind records for all signature-based detours. The nineteenth patch follows
`bind-cache` and gives `source` tree `aacbae120bdb5207050bad7e4214f91b38ae8394`.

`modules/gmcl_RTXFixesBinary_win64.dll` is 1,843,712 bytes, SHA-256
`b29fe79b293d60f40ddec19cf83205ecc255eca7aeee70fd0dec3dbe58a2dee6`.
[Patch, symbols and disassembly](licenses/oversized-skinning/hook-entry/README.md) ·
[Optimised build settings](licenses/oversized-skinning/optimised-build/README.md)

## The client module built with optimisation (2026-12-01)

The first optimised build of `modules/gmcl_RTXFixesBinary_win64.dll` was 1,842,688 bytes, SHA-256
`2adab77f68c1e4392b9c96d214c96087a5efb822952524e055e35c9b69b207f7`. It compiled the public base and the
first eighteen patches in the `Release` configuration with a property sheet that adds a full PDB.
F3 uses the same settings. Both builds used `tools/ci/build_modules.ps1 -Only fixes` and `inputs.py import fixes --file`.
[Build record and property sheet](licenses/oversized-skinning/optimised-build/README.md) ·
[ADR 0291](../../docs/decisions/0291-the-fixes-client-module-is-built-with-optimisation.md)

## One-triangle light updater helper (F2)

`rtx_lightupdater_fast` defaults to 1. The model uses the stock cone's vertex-lit material,
lighting point and bounds. A value of 0 selects the original helper and Lua draw loop. The model
and its editable source ship together inside the remixbinary add-on. [Model source](garrysmod/garrysmod/addons/remixbinary/src/light-helper/sample.qc) · [Build and checks](../../docs/handover/perf-r2-lights.md)

## Texture tracker bind cache (F1)

The [eighteenth native patch](licenses/oversized-skinning/bind-cache/README.md) remembers the scene filter
and confirmed sampler associations on repeated material binds. The imported `modules/gmcl_RTXFixesBinary_win64.dll`
is 5,865,984 bytes, SHA-256 `789dbddb47ae598d16a596df063ae1cdd2ce55e18c2a817b386b50dc124ab12b`.
`rtx_texture_bind_cache` selects the cached path, `rtx_texture_bind_cache_check` compares it with the original
decisions, and `rtx_texture_bind_cache_stats` prints the counters. F1c registers both switches through GMod's
managed console-variable factory for the console and client Lua. They are session-only.

## A character imported again has its game maps looked for again (2026-11-24)

The user's report of 2026-11-24 (maps copied beside a PMX after its first import were not applied when it was imported
again in the same game), the native loader's ADR 0263. Imported with `inputs.py --file`; every other indexed input is
unchanged.

- `modules/gmcl_RTXFixesBinary_win64.dll` (5,682,176 bytes, SHA-256 `fc850271...dacc75d9`): the public base with the
  seventeen patches of `tools/ci/pins.json`, built with `tools/ci/build_modules.ps1 -Only fixes`. The seventeenth,
  [game-rescan.patch](licenses/oversized-skinning/game-rescan/game-rescan.patch)
  ([source, tests](licenses/oversized-skinning/game-rescan/README.md)): `ToPBR.RescanGameSource(source, prefix)`. An
  unchanged PMX keeps its asset id, so its material names, which were submitted once a session, while the worker kept
  each model folder's scan and each texture's resolution ("no maps" too). The function forgets the character's
  submissions (`mmd/<16 hex digits>/`), sets their views to waiting and queues a worker job that drops the folder
  scans and lets go of the resolutions of the character's textures and of any texture drawn from the same PMX file;
  the next resolution of each replaces the registered maps or, finding none, takes them back, and a manual choice
  stays. Any server's Lua reaches it: only with the player's game maps on, one character's prefix, a `.pmx` on a local
  drive, at most once a second; it opens no file. The console says
  `[MaterialPipeline::ToPBR] Game maps looked at again: <PMX file name> (<n> textures)`.
- `garrysmod/garrysmod/addons/remixbinary/lua/remixlua/cl/cl_rtx_topbr_conversion.lua`: the hook
  `RTXToPBR_GameRescan` on the Model Hotloader's `MMDHL.Imported` (after each character import and Reload, with the
  full asset id): it asks `RescanGameSource` with the library entry's source and the id's prefix, then forgets the
  character's submitted and pending materials and starts a pass at once, which submits them again. With a module
  without the function only the submissions start again; a refused rescan changes nothing.

## The texture cleanup runs the queued render calls first, whoever calls it (2026-11-23)

The native loader's ADR 0262. Imported with `inputs.py --file`; every other indexed input is unchanged.

- `modules/gmcl_RTXFixesBinary_win64.dll` (5,658,112 bytes, SHA-256 `b0391bf2...696eee48`): the public base with the
  sixteen patches of `tools/ci/pins.json`, built with `tools/ci/build_modules.ps1 -Only fixes`. The sixteenth,
  [cleanup-drain.patch](licenses/oversized-skinning/cleanup-drain/cleanup-drain.patch)
  ([source, tests](licenses/oversized-skinning/cleanup-drain/README.md)): `PerformTextureCleanup`, behind the map-exit
  hook, the Lua global `RTX_CleanupMapTextures` and the console command `rtx_flush_textures`, has the engine guard run
  the render calls the main thread has queued (its export `nl_engine_guard_queue_flush_v1`, asked in both copies)
  before it uncaches every material, and skips the purge with one line when nobody can make sure. In the middle of a
  game the render thread otherwise ran setters queued before the cleanup on destroyed material variables (exit
  0xC0000005 on the PoC).
- `garrysmod/garrysmod/addons/remixbinary/lua/autorun/cl_rtx.lua` and its `.md`: the hook `RTXTextureCleanup_MapExit`
  calls `RTX_CleanupMapTextures` alone again, as before ADR 0261 (the module now runs the queued calls itself).

## The weapon copy draws nothing before the frame (2026-11-21)

The follow-up of 2026-11-21 ("Local player shadow: lost path tracing"),
[ADR 0251](../../docs/decisions/0251-the-weapon-copy-draws-nothing-before-the-frame.md). Imported with
`inputs.py --file`; every other indexed input is unchanged.

- `lua/entities/rtx_pseudoweapon.lua`: `ENT:Think` sets up the player's and the held weapon's bones
  (`SetupBones`) where it called the weapon's `DrawWorldModel()`. That draw ran before the frame was rendered;
  with a scripted weapon in hand (the tool gun) it reached Remix with no camera of the frame, and third-person
  views lost their path tracing.
- The same file, the follow-up "Weapon copy shows both copies in first person"
  ([ADR 0252](../../docs/decisions/0252-the-weapon-copy-draws-only-with-its-private-textures.md)): the copy draws only with its private textures, whatever
  `rtx_pseudoweapon_unique_hashes` says, made at its first draw after a weapon change (`PseudoweaponRender` calls
  `MaterialSet`; `Think` no longer does); it puts the material overrides back after its draw and registers its
  materials as the player model's at draw time.

## Another add-on may keep the flashlight dark (2026-11-21)

The user's request of 2026-11-21 for the character motion importer ("hide the player in the world" while a camera
motion plays, [ADR 0250](../../docs/decisions/0250-hide-yourself-during-camera-motion.md)). Imported with
`inputs.py --file`; every other indexed input is unchanged.

- `remixlua/cl/remixapi/cl_remix_flashlight.lua`: a hook, `RTXFlashlightHidden(ply)`. While a listener answers true
  for a player, that player's light stays on but dark: radiance and haze 0 when it is created and at each update, and
  no automatic-brightness traces (its gain is kept). The frame no listener answers, the light is lit as before. The
  motion importer answers for the local player while its camera motion leaves them out of the shot.

## What any server's Lua may ask of the fixes' module (2026-11-16)

The repository review of 2026-11-16, findings 2, 7 and 24 (the user approved fixing every finding). Imported with
`inputs.py --file`; every other indexed input is unchanged.

- `modules/gmcl_RTXFixesBinary_win64.dll` (5,655,040 bytes, SHA-256 `bbee8323...c5d6f214`): the public base with the
  fifteen patches of `tools/ci/pins.json`, built with `tools/ci/build_modules.ps1 -Only fixes`. The fifteenth,
  [lua-guards.patch](licenses/oversized-skinning/lua-guards/lua-guards.patch) ([source, tests](licenses/oversized-skinning/lua-guards/README.md)):
  - `RemixConfig.SetConfigVariable` takes only the Remix options the RTX package's own Lua and data set (the sky, the
    weather and the fog, the tone curve, the game's lights, the session's texture lists, the RTX Remix tab's settings,
    the default map config's light settings, RTX Water, ARC9, the bullet break simulator, VR), with values that name no
    drive, root, network path or parent folder and hash lists that hold hashes only. Captures, the replacement
    switches, the sky probe's size, key bindings and crash hotkeys, the profiler, the splash and every path option
    (now with `rtx.waterSim.rings.texture`) stay with `rtx.conf` and the Remix menu; a map config or add-on asking for
    another option gets `false` and a console line.
  - ToPBR's game-map actions ("options", "maps") and its automatic resolution read only the character's own model: an
    existing `.pmx` file the module's reader takes, one of whose materials draws the base texture. Every refusal gives
    Lua the same text, the reason goes to the console, and a manual choice takes only images its folder lists.
  - `RTX_ReloadModelsAfterHardwareSkinningSettings` flushes only while the material system is single-threaded, at most
    twice for one map, and returns whether it ran.

## The Imported game PBR page says what Remix draws (2026-11-16)

The user's report ([report](../../docs/handover/pbr-page-dance-music-report.md)): the page did not work and said nothing useful about a
character whose PBR comes from a Remix mod. Imported with `inputs.py --file`; every other indexed input is unchanged.

- `garrysmod/garrysmod/addons/remixbinary/lua/remixlua/cl/cl_rtx_topbr_conversion.lua`, its R12 section: each
  material's row names the PBR Remix draws for it: the Remix mod that supplies its live texture hash
  (`RemixMaterial.GetTextureHash`, looked up in the Advanced Material Editor's index of `rtx-remix/mods`,
  `AdvMat.RTX.Enhance.Lookup`) with its maps, an editor profile, game maps by family, no PBR or not drawn yet; then its
  hash; a drawn material's picture (an `UnlitGeneric` of its base texture, made once); a count per source for the
  character; the selected material's status (what is in effect, the hash, the game maps). The character list follows
  the game while the page stays built (the spawn menu builds it once); "List looked-at character" keeps the shown
  character when the eyes are on none; the status resets when its character goes. Seventeen new texts in the page's
  own six translations.

## Surface materials (PBR) replace ToPBR's range (2026-12-30)

The converter makes normal, roughness and metal maps from the game's own textures, on by default
(`rtx_pbr`, where with `rtx_pbr_map` to `rtx_pbr_other`, how with `rtx_pbr_relief`, `_shine`, `_metal`, `_detail`,
`_disk`). `cl_rtx_topbr_conversion.lua` names the entities' models and materials to it; `cl_rtx_settings.lua` has the
page **Surface materials (PBR)**. `rtx_topbr_enabled` and `rtx_topbr_scope` are gone; the two 2026-11 sections about
them below are history.

## ToPBR takes the map's own surfaces unless the player widens it (2026-11-16)

The user's request ([ADR 0229](../../docs/decisions/0229-topbr-takes-the-maps-own-surfaces-unless-the-player-widens-it.md)):
ToPBR is marked experimental in the menu, and what it converts is a choice that starts at the map's own surfaces.
Imported with `inputs.py --file`; every other indexed input is unchanged.

- `modules/gmcl_RTXFixesBinary_win64.dll` (5,607,424 bytes, SHA-256 `93823af4...d623aa`): the public base with the
  fourteen patches of `tools/ci/pins.json`, built with `tools/ci/build_modules.ps1 -Only fixes`. The fourteenth,
  [topbr-scope.patch](licenses/oversized-skinning/topbr-scope/topbr-scope.patch): every queue of world conversion asks
  the player's range (`rtx_topbr_scope`, read natively), and a restricted range takes only the material names the
  driver gave it ([source, tests](licenses/oversized-skinning/topbr-scope/README.md)).
- `garrysmod/garrysmod/addons/remixbinary/lua/remixlua/cl/cl_rtx_topbr_conversion.lua`: `rtx_topbr_scope` (0 the map's
  own surfaces, the default; 1 also the map's static props and its physics, dynamic and door props; 2 everything, as
  before); at a map's start (and once more ten seconds later, for NikNaks' texture list) it names the BHP's materials,
  with props also the props' model materials, every two seconds for new props; a narrower range clears the cache;
  `rtx_topbr_stats` shows the range.
- `.../cl/cl_rtx_settings.lua`: the page is **Map and prop PBR (ToPBR, experimental)**, opens with "Experimental
  feature.", its switch is **Enable ToPBR (experimental)**, and **Apply to** chooses the range, with help naming what
  the map's own surfaces are.
- `.../cl/cl_material_pipeline.lua`: its model reader (the `.mdl` header's texture names) is
  `RTXMaterialPipeline.ModelMaterialNames`, for the props' names.
- The ten new menu texts are in the six [add-on catalogs](../../companion/i18n/addons/README.md).

## The flashlight's automatic brightness (2026-11-14)

The user's request ([ADR 0208](../../docs/decisions/0208-the-rtx-flashlights-automatic-brightness.md)): the
flashlight adjusts its brightness to what it lights, on by default. Imported with `inputs.py --file`; every other
indexed input is unchanged.

- `remixlua/cl/remixapi/cl_remix_flashlight.lua`: seven traces across the beam each frame make one distance; the light
  eases to (distance / `rtx_flashlight_auto_distance`)^(2 x `rtx_flashlight_auto_strength`), within 1/64 and
  `rtx_flashlight_auto_max`, down fast and up gently; the haze is not boosted; `rtx_flashlight_auto 0` is the light as
  before. The menu's Automatic Brightness section and Reset.
- `remixlua/cl/remixapi/cl_remix_light_gain.lua` (new): the distance maths, this project's own code (MIT), byte for byte
  the character motion importer's `mmd_vmd_npc/cl_light_gain.lua`, which its dance light uses
  ([ADR 0209](../../docs/decisions/0209-the-dance-lights-uniform-lighting-and-options.md)).
## ToPBR's materials show again; automatic categories keep the player's choices (GitHub issue 6, 2026-11-14)

ToPBR wrote its textures but published no material whenever its scan could not read every other mod
([ADR 0212](../../docs/decisions/0212-topbr-kept-and-publishes-past-unreadable-mods.md)); automatic categorization
ignored its World Geometry switch, scanned a map in one frame and put back categories the player took out in `rtx.conf`
([ADR 0213](../../docs/decisions/0213-automatic-categorization-hardened.md)). Imported 2026-11-14 on branch
`qol-topbr` with `inputs.py --file`; every other indexed input is unchanged.

- `modules/gmcl_RTXFixesBinary_win64.dll` (5,598,208 bytes, SHA-256 `172e0dd6...926ba34c`, imported 2026-11-14 on
  `issue1-pbr-note`): the public base with the thirteen patches of `tools/ci/pins.json`, built with
  `tools/ci/build_modules.ps1 -Only fixes`. The thirteenth,
  [eye-texgen.patch](licenses/oversized-skinning/eye-texgen/eye-texgen.patch): the eye shaders' camera-space TexGen
  is written again at the eye's draw, so every Source eye reaches Remix as an eye
  ([source, tests](licenses/oversized-skinning/eye-texgen/README.md), [ADR 0220](../../docs/decisions/0220-source-eyes-show-their-irises.md)).
  The eleventh,
  [topbr-publish.patch](licenses/oversized-skinning/topbr-publish/topbr-publish.patch): a partial scan publishes every
  generated material no readable mod names (runtime patch 0020 ranks the generated mod last), at most every 30 s with a
  per-file cache ([source, tests](licenses/oversized-skinning/topbr-publish/README.md)). The twelfth,
  [player-categories.patch](licenses/oversized-skinning/player-categories/player-categories.patch): no automatic path
  adds a texture to a list the player's `rtx.conf` takes it out of
  ([source, tests](licenses/oversized-skinning/player-categories/README.md)).
- `garrysmod/garrysmod/addons/remixbinary/lua/remixlua/cl/cl_rtx_settings.lua`: "ToPBR" is **Map and prop PBR
  (ToPBR)**, saying what it builds, that it is off by default, that a real PBR mod wins and that imported characters
  use Imported game PBR; the metallic switch that does nothing since R11 is gone; the Auto-Categorization page names
  what World Geometry covers and the `rtx.conf` rule. Local changes (GPL-2.0, as the part is).
- `.../cl/cl_rtx_topbr_conversion.lua`: turning ToPBR on queues the materials already drawn (no map reload); the
  Imported game PBR panel points maps and props to ToPBR (its six translations in the panel's table).
- `.../cl/remixapi/cl_remix_category_0_manager.lua`: the map scan is a job of 2 ms a frame that obeys World
  Geometry, Overlay Decals and Legacy Emissive, names blended displacements as the tracker does, reads each VMT once
  and goes on past an unreadable material; one queue entry per material, 64 checked a frame; switches and map
  changes drop automatic work; automatic writes pass `automatic = true` to `RemixMaterial.SetHashCategory`.
- The seven new menu texts are in the six [add-on catalogs](../../companion/i18n/addons/README.md).

## The fixes never read a queued draw's renderable (2026-11-12)

The VR work's crash triage found a crash in the fixes, not in VR
([ADR 0192](../../docs/decisions/0192-the-fixes-never-read-a-queued-draws-renderable.md)): on the queued render thread
the prop lighting hook called `GetModel()` through an entity the main thread had already deleted, and the game ended
at instruction pointer 0. Imported 2026-11-12 with `inputs.py --file`; every other indexed input is unchanged.

- `modules/gmcl_RTXFixesBinary_win64.dll` (5,518,848 bytes, SHA-256 `a2f091ab...743ab`): the public base with the ten
  patches of `tools/ci/pins.json`, built with `tools/ci/build_modules.ps1 -Only fixes`. The tenth,
  [queued-draws.patch](licenses/oversized-skinning/queued-draws/queued-draws.patch): the lighting hook takes the
  model's bone count from studiorender's own state and never reads the renderable; the lighting rule is unchanged;
  the skinning hooks read an entity's model-to-world matrix only in the two diagnostic transform-chain modes that use
  it ([source, tests](licenses/oversized-skinning/queued-draws/README.md)).

## Material colours above 1 capped for Remix (2026-11-11)

The user's rule ([ADR 0190](../../docs/decisions/0190-material-colours-above-1-capped-for-remix.md)): "in Remix,
`$color` should be capped at 1 wherever it exists". `modules/gmcl_nlengineguard_win64.dll` and
`modules/gmsv_nlengineguard_win64.dll` were rebuilt from this repository's `engine_guard/` (MIT, not part of the
GPL-2.0 fixes) and imported with `repo_builds.py refresh`; every other indexed input is unchanged. The engine guard now
wraps `shaderapidx9.dll`'s four float colour functions in Remix starts and clamps each component to [0, 1] before the
engine turns it into the 8-bit texture factor (which wrapped: 1.5 became 0.49). See
[engine_guard/README.md](../../engine_guard/README.md).

## gm_construct_in_flatgrass_rtx removed (2026-11-10)

The user's answer "Remove it too" ([ADR 0155](../../docs/decisions/0155-gm-construct-in-flatgrass-rtx-leaves-the-rtx-package.md)):
the fixes' other map left the index and the part, its four files under `garrysmod/garrysmod/addons/remixbinary/maps/`
(`gm_construct_in_flatgrass_rtx.bsp`, `.prt`, `.vmf`, `.vmx`; it had no thumbnail or Remix layer). The folder is gone;
every other indexed input is unchanged. [`test_removed_content.py`](../../tools/tests/test_removed_content.py.md)
keeps it out of a later import from the fixes repository.

Published 2026-11-11 UTC: `main` was pushed at `a50fc0b` after `tools	est.ps1 -Config Release` passed (in a
short-path worktree) and a package built from that commit differed from the published one only by the four files
and the manifest. The merge's hook uploaded it to item 3829070317 as **0.0.0-dev.20261111002201+f3f533a6**
(2,083,860,807 bytes, SHA-256 `e17d4d0e2d54bb4fe6c5570fc4f9ecc517eea0a46548835832a76a4f5f514901`); Steam's public
record shows that size, updated 00:22:55 UTC. The push's hook found the same inputs and uploaded nothing. No
GitHub Action was started; the loader is unchanged.

## gm_construct_rtx removed (2026-11-10)

The user's request ([ADR 0154](../../docs/decisions/0154-gm-construct-rtx-leaves-the-rtx-package.md)): the map
gm_construct_rtx confused players beside the gm_construct RTX remaster of GMod's own map. Its five files under
`garrysmod/garrysmod/addons/remixbinary/maps/` (`gm_construct_rtx.bsp`, `.png`, `.prt`, `.vmf`, `.vmx`) and
`garrysmod/rtx-remix/mods/base_mod/maps/gm_construct_rtx.usda` left the index and the part. `base_mod/mod.usda`
was imported with `inputs.py import --file` without that sublayer (514 bytes, SHA-256 `d037f80f...7eb682`); every
other indexed input is unchanged. The fixes repository still has the map: a part imported from it again must
leave it out, which [`test_removed_content.py`](../../tools/tests/test_removed_content.py.md) checks.

Published 2026-11-10 UTC: `main` was pushed at `e2978c0` after `tools\test.ps1 -Config Release` passed (in a
short-path worktree) and a package built from that commit differed from the published one only by the six files
and the two edited ones (`base_mod/mod.usda`, the manifest). The merge's hook built the package here and uploaded
it to item 3829070317 as **0.0.0-dev.20261110235744+da03eba6** (2,119,614,344 bytes, SHA-256
`b70226a752a62aa40786a51ec1a1a58546bcc358060aca610b5e3d3c41ad989b`); Steam's public record shows that size, updated
23:58:30 UTC. The push's hook found the same inputs and uploaded nothing. No GitHub Action was started; the loader
is unchanged.

## Seamless Portals off the GetRenderMesh path (2026-11-10)

Imported 2026-11-10 with `inputs.py --file`; every other indexed input is unchanged
([ADR 0153](../../docs/decisions/0153-no-entity-hands-gmod-a-lua-mesh-to-draw.md)).

- `garrysmod/garrysmod/addons/GMod-Seamless-Portals-Remix/lua/entities/seamless_portal/cl_init.lua`: a local change
  (GPL-2.0, as the part is). A portal drew its frame (backface) with `self:DrawModel()` from `ENT:DrawStenciled`,
  through an `ENT:GetRenderMesh` that returned the portal's cylinder mesh scaled by its size, re-entering `ENT:Draw`
  through a `draw_model` flag. That is the path that crashes the material system's render thread under queued
  rendering (`mat_queue_mode 2`; `studiorender.dll+0x6603b`, ADR 0152, reproduced in the PoC with the Model
  Hotloader's static props). The entity has no `GetRenderMesh` now: the frame is the same mesh drawn by
  `ENT:DrawModelMesh` (the portal's world matrix scaled by its size) with the portal's material bound, before the flat
  face and the stencilled inside; `ENT:Draw` no longer re-enters itself. Checked without a game by
  [`tools/tests/seamless_portal_draw_harness.lua`](../../tools/tests/seamless_portal_draw_harness.lua.md), and
  `tools/tests/test_render_mesh_entities.py` fails on any Lua in the package whose `GetRenderMesh` returns something.

## R28: the light updater's draw list, no texture preload, the engine guard's crash switch

Imported 2026-11-10 (`inputs.py --file` for the two text files, `repo_builds.py refresh` for the modules); every
other indexed input is unchanged.

- `garrysmod/garrysmod/addons/remixbinary/lua/remixlua/cl/cl_rtx_light_updater.lua`: a local change (GPL-2.0, as
  the part is). `RenderLightUpdaters` drew every light's helper every frame (6.5-10.7 us a light: 1.1 ms of every
  frame on gm_construct, about 49 ms on a map with 4,606 lights). A helper's draw makes the engine set its four
  strongest lights there, and the Remix runtime drops a light the frame it is not set, except a point light out of
  view, which it keeps for 1000 frames. On a map with 256 lights or more the updater now works out once, from
  the map's world lights (NikNaks), which helpers can set steady point lights alone, and draws those only while
  such a light is in view, within 450 units of the eye or of a known dynamic light (a lamp, a `DynamicLight` from
  Lua, noted through a wrapper of that function and of the light object's `__newindex`, since the object cannot be
  read), and in turns, once in 120 frames; every other helper (a spot light's, a named or styled light's, a lamp's, and
  any that may set a light no helper of its own sets, such as a texture light, or the sun) every frame as before. It
  reads the runtime's options it relies on from `rtx.conf`. `rtx_lightupdater_all 1` (not saved) draws all of them as before, `-1` uses the list on every map;
  `rtx_lightupdater_status` prints the counts
  ([ADR 0144](../../docs/decisions/0144-the-light-updater-draws-what-the-runtime-needs.md); checked without a game by
  [`tools/tests/light_updater_harness.lua`](../../tools/tests/light_updater_harness.lua.md)).
- `garrysmod/garrysmod/cfg/autoexec.cfg`: `mat_forcemanagedtextureintohardware 0` in the RTX section, so it is one
  of the package's session convars: Source no longer draws every loaded texture once at the end of a load, which
  made the runtime create a GPU image for each
  ([ADR 0154](../../docs/decisions/0142-no-crash-snapshot-of-the-game.md)).
- `modules/gmcl_nlengineguard_win64.dll`, `modules/gmsv_nlengineguard_win64.dll`: rebuilt from
  [engine_guard](../../engine_guard/README.md) with `crash_report.cpp`: each realm's load switches Windows Error
  Reporting's crash and hang snapshots off for the game (ADR 0142). `tools/ci/pins.json` records the builds.

## Endfield NPC, weapon and item maps; game emission maps glow (after R25)

Imported 2026-11-09 with `inputs.py --file`; every other indexed input is unchanged
([ADR 0137](../../docs/decisions/0137-endfield-npc-weapon-and-item-maps.md),
[ADR 0138](../../docs/decisions/0138-imported-game-emission-glows.md)).

- `modules/gmcl_RTXFixesBinary_win64.dll` (5,519,360 bytes, SHA-256 `477c2266...859545`): the public base with
  the nine patches of `tools/ci/pins.json`, built with `tools/ci/build_modules.ps1 -Only fixes`. The eighth,
  [endfield-maps.patch](licenses/oversized-skinning/endfield-maps/endfield-maps.patch): ToPBR's imported game maps
  recognise Arknights: Endfield's NPC, weapon and item families (`T_npc_major_*`, `T_wpn_misc_*`,
  `T_item_widget_*`) by a `_P` under their `t_<word>_` prefix and pair them by exact name; UV matching and the
  conversion are unchanged ([source, measurements](licenses/oversized-skinning/endfield-maps/README.md)). The ninth,
  [game-emission.patch](licenses/oversized-skinning/game-emission/game-emission.patch): imported game materials
  with an emission map are written with `enable_emission = 1`, so their `_E` maps glow
  ([source, measurements](licenses/oversized-skinning/game-emission/README.md)). The seventh patch, R23's
  [wuwa-maps](licenses/oversized-skinning/wuwa-maps/README.md), gave Wuthering Waves characters their game's
  roughness and metalness.

Published 2026-11-09 UTC: `main` was pushed at `bb9d5ad`, rebased on the skills commits that had landed meanwhile.
The merge's hook built the package here and uploaded it to item 3829070317 as
**0.0.0-dev.20261109091040+1d2e5aab** (2,182,488,545 bytes, SHA-256
`85d98b215c6d5ad35983f55ae5cd8b679f1a10a27341d9ea23acd5004a00579d`); Steam's public record shows that size, updated
09:11:11 UTC. The push's hook found the same inputs and uploaded nothing. No GitHub Action was started; the loader
is unchanged (0.16.0).

## R20-Q client-bootstrap refresh

The stored `modules/gmsv_nlrtxclient_win64.dll` is rebuilt from the current
[loader/client](../../loader/client/README.md) and `nl_core`, replacing the R4 build that rejected
the current `remix.performance_tier` configuration key in the menu realm. The Release native
checks and real menu/client lifecycle checks pass before its single final `inputs.py import`.
The new input is 460,800 bytes, SHA-256
`f23c711c4e6b3678661cbed45cf34d034d064b0444cd45c77a3e8b66851c508b`.
Native source allowlisting and immutable catalog policy are unchanged. Rebuild/import this module
when its linked config/catalog code changes; a local package build otherwise uses the stored input.

After R20 its entry in `tools/ci/pins.json` `repository_builds` records what it was built from
([ADR 0126](../../docs/decisions/0126-a-record-of-what-this-repositorys-modules-were-built-from.md)):
`tools\check_repo.py` fails while `loader/client`, `loader/core`, LZMA, the GMod headers or the root
CMake files differ from the record, and `python tools\ci\repo_builds.py refresh` rebuilds it, imports
it if it is another image, and records it. A build of commit `a5a3ff1` in a folder of the same path
length is the same image as this one, so the first record kept it.

## R19 Lua inputs, ToPBR switches and the flashlight

Imported 2026-11-05 with `inputs.py --file`; every other indexed input is unchanged
([ADR 0112](../../docs/decisions/0112-fixes-lua-apis-stay-in-the-game-and-follow-the-player.md)).

- `modules/gmcl_RTXFixesBinary_win64.dll` (5,512,192 bytes, SHA-256 `ba3fb505...4a0da`): the public
  base with the five patches, the fifth being [lua-paths.patch](licenses/oversized-skinning/autopbr/lua-paths.patch).
  Paths the module's Lua functions take stay inside the game (no network share, drive or `..`):
  ToPBR's output folder, game-map sources, VMT and VTF reads, Remix material and dome-light textures,
  and Remix options that name files. ToPBR turns on only while the player's `rtx_topbr_enabled` (world
  conversion) or `rtx_topbr_game_maps` (imported game maps) is on.
  [Source and rebuild](licenses/oversized-skinning/autopbr/Source.md).
- `modules/gmcl_rtxwater_win64.dll` (281,088 bytes, SHA-256 `970f9dbd...fe5a9`): Version 4 with
  [rtxwater-lua-input.patch](licenses/oversized-skinning/rtxwater/rtxwater-lua-input.patch): surface
  polygons of an even length of at least six, texture paths below the game folder.
  [Source and rebuild](licenses/oversized-skinning/rtxwater/Source.md). Since 2026-12-07 both engine lines'
  builds also carry [rtxwater-fine-detail.patch](licenses/oversized-skinning/rtxwater/rtxwater-fine-detail.patch)
  (32 drawn nodes a tile side, a settable simulation step, `MaxDetail` 32; GitHub issue 32, ADR 0374).
- `remixlua/sv/sv_remix_flashlight.lua`: a 0.3 s cooldown per player on switches, colours coalesced to
  one broadcast per 0.1 s, and no flashlight where the gamemode or `CanUseFlashlight()` refuses one
  (the dead, spectators). `remixlua/cl/remixapi/cl_remix_flashlight.lua`: a repeated "on" replaces the
  player's light instead of leaking it.

## R8-B Backrooms native candidate (pending import)

The local source commit `7094baf6edf6797fd5c3f0b58ca668f9307b4906` ports the Backrooms
model-miss cache, lazy model-transform read and optional PAS visibility onto the packaged R6
source, preserving its oversized-skinning and memory-limit protections. It adds validation,
owned visibility restoration at module close and offline production-code regressions. The
existing remixbinary Lua already provides the add-on's lighting API and patch synchronization.
The DLL/PDB are built under `out/`; Claude imports the DLL after review. The package index and
binary inputs are unchanged by R8-B. See [source, pins, hashes and rebuild notes](licenses/oversized-skinning/backrooms/Source.md).
This layer is inside the already bundled `licenses/oversized-skinning/` source tree.

## R6 T5 memory-limit compatibility

The current module uses fixes source commit `a2c8dbc5e00e3effe49a8de9609dd1b8af34d552`, a single
commit on the preceding packaged source `b23c58fa72e8ac2d9a7dfb0bcad8b03fe247edbe`. The module
no longer submits unsupported resource-limit options at map load. The old Lua method is a
documented no-op that logs once when explicitly called, preserves the two numeric arguments and
`true` result, and never writes configuration. See the [source, pins and rebuild notes](licenses/oversized-skinning/memory-limits/Source.md).

## R6 T5 ToPBR compression

All 83 DDS files in `garrysmod/rtx-remix/mods/~gmod_topbr/textures` are now BC7_UNORM (linear):
33 normal maps and 50 roughness maps, all referenced as `colorSpace = "raw"`. Their names,
dimensions and 816 mip levels remain; the material files are unchanged. DDS size falls from
142,869,484 to 35,729,420 bytes (75%); xz input size falls from 16,454,204 to 15,000,576 bytes.
See [encoder, measurements and import instructions](licenses/topbr-bc7/README.md) and the
[per-file conversion record](licenses/topbr-bc7/conversion.json). Rendering acceptance belongs
to R6 integration; offline decoding alone does not prove the rendered look.

## R11 automatic PBR

The R11-B DLL is built from fixes `633fd5e000aca862a8ae58b5c722d678ac4fa053` on the shipped
R8/R11-A base, preserving the oversized/model/PAS and memory-limit fixes. It is 5,167,104 bytes,
SHA-256 `526a6584d4ab68e657b7f1cead25db88beb6cbfa568ad31f92028ddc3345f792`.
Only the rebuilt DLL and ToPBR client driver were imported, each with `inputs.py --file`; every
other indexed fixes input is retained. [Corresponding source and rebuild tests](licenses/oversized-skinning/autopbr/Source.md)
are nested in the existing bundled source tree. Vanilla ToPBR stays opt-in; imported game maps
have an independent default-on setting. R11-B retains successful game materials by live hotloader
texture identity when their source is unavailable, with complete DDS validation and persistent
record-version policy ([ADR 0093](../../docs/decisions/0093-cached-imported-game-materials.md)).
The second review restores once-per-worker texture resolution and keeps USD publication ownership
across restarts, retaining backups for foreign/edited files and missing/damaged ownership records.
Runtime patch 0020 supplies absolute authored-pack precedence
([ADR 0092](../../docs/decisions/0092-generated-fallback-mods-rank-last.md)).
