# RTX Water's grey noise over the water: a guard (GitHub issue 46, 2026-12-19); calm water by default

Claude, on the branch `issue46-water-guard`. Decisions:
[ADR 0429](../decisions/0429-rtx-water-keeps-the-maps-water-faces-undrawn.md) and, for the user's request during the work,
[ADR 0430](../decisions/0430-rtx-water-is-calm-by-default.md).

## The brief

GitHub issue 46 (an RTX 5070 Ti): RTX Water grey and noisy on every map. The investigation (earlier the same day) did
not reproduce it: on the same package (`0.0.0-dev.20261219104744+e0561b44`) and the Medium tier the player's card gets,
gm_poolrooms' water is clear in the PoC. The player's screenshot shows the map's own water faces drawn over RTX Water's
surface as the hide tag's grey noise, RTX Water's waves poking through, as at Texture Detail Medium before
[ADR 0426](../decisions/0426-tag-textures-keep-their-hash-at-every-texture-detail.md). A reply asking for their
settings and logs is on the issue. The user then asked: "Could we ship some changes to better guard or avoid this
issue?"

## The answer

- **Why the faces could show at all.** RTX Water kept the map's water faces away only through Remix: it bound the hide
  tag `rtx_water/hidden` to their materials and asked the runtime to hide that tag's hash. Whatever stops Remix from
  hiding that one hash shows them, and RTX Water could not tell: the API writes the hash into the runtime's user layer
  (the one `user.conf` loads into), so a reset of that layer drops it; the call can be refused, and RTX Water ignored
  the answer and never asked again; and a hide tag the game loads from another copy of RTX Water has another hash.
  Lua cannot read back the runtime's resolved hidden list (`RemixConfig.GetConfigVariable` reads `rtx.conf` from
  disk).
- **The guard** (ADR 0429): while RTX Water draws the water, the map's water materials it redraws also get Source's
  `MATERIAL_VAR_NO_DRAW`, so the engine does not draw those faces at all. Remix never sees them, whatever happens to the
  hash. The materials stay translucent, which is what makes Source draw the world below the water in the main view.
- **Two more guards and a way to see**: categories Remix refused are tried again every 5 seconds; a self-check reads
  each of the 19 tag files as the game loads it against its CRC-32 (recorded in `cl_data.lua`) and names other copies
  of RTX Water's files; `rtx_water_status` reports all of it with `mat_picmip`, `r_waterforceexpensive` and
  `mat_dxlevel`, and the settings panel shows a translated warning.
- **Measured in the PoC**: with the hidden category removed (g1), and with an old copy of the hide tag loaded and the
  category intact (g3), the published RTX Water shows the issue's picture and this one stays clear; the self-check
  named the old copy's folder.
- **Calm water by default** (ADR 0430, the user's request during the work: "Please change the default water look to
  calm without waves"): the Waves setting's Auto is now Calm (mirror flat) unless a map's profile asks for waves, and
  gm_construct's built-in profile no longer asks for ripples. A player's own choice stays; waves and splashes from
  bodies and bullets are unchanged.

## How it was found

Code read for the mechanism (all in this repository's runtime tree and the fixes' sources):

- `RemixMaterial.SetHashCategory` (the fixes' `material_lua_bindings.cpp`): throws when the Remix API is not
  initialised; otherwise calls `AddTextureHash` for each category option and returns false if one failed.
- The runtime's `remixapi_AddTextureHash` (`rtx_fork_api_entry.cpp`, `mutateTextureHashOption`): `addHash` on
  `RtxOptionLayer::getUserLayer()`, the layer of `user.conf` (priority `0xFFFFFFFE`, only the quality presets above it);
  a removal is a negative entry in that layer (`util_hash_set_layer.h`).
- Nothing else in the fixes removes the hidden category: the automatic categorisation's reconciliation touches only the
  emissive category.

PoC launches (public build 27128702, loader 1.1.0, RTX 5090, 1920x1080, this branch's package
`0.0.0-dev.20261220021906+ac59e071`, each holding the PoC lock and run on a hidden desktop through a scratch driver,
`out/tmp/issue46_water.py`, which moves the copy's deployed folders aside first and puts them back after):

**g1, gm_poolrooms, Medium tier** (the remaster's map, mounted from Workshop 2849511871; 33 water materials, shader
`Water_DX60` at DX level 90, all with `$forceexpensive 1`; the native core with 7,102 tiles). One launch, five states,
three views each (the spawn, the second-largest pool from its side and from above):

| State | The map's faces | Hidden category | Picture |
|---|---|---|---|
| new | no-draw flag and hide tag (33 of 33) | set | clear water, the pool floor through it |
| new, category removed | no-draw flag and hide tag | removed | clear, the same |
| old, category removed (the published RTX Water) | hide tag only | removed | **the issue: grey-beige noise, an opaque plane from above, no floor** |
| old, category set again | hide tag only | set | clear |
| new again | no-draw flag and hide tag | set | clear |

The self-check in g1: the 19 tag files are the package's (2.6 ms); `util.CRC` and RTX Water's own CRC-32 agree on
binary data (2868071361 for the hide tag); `file.Exists(path, "MOD")` is false for a file in a loose add-on folder and
true for `addons/rtx_water/<path>`, as the search for copies assumes.

**g2, gm_construct**: the lake drawn by RTX Water with the flag and without it (the category set): clear in both. Its
stale copy did not reach the game: the driver moved `garrysmod/addons` aside after placing it (fixed for g3).

**g3, gm_construct then gm_poolrooms with a stale copy of the hide tag** (a loose add-on `aaa_rtxwater_stale`, placed
after the driver moved the copy's add-ons aside, whose `hidden.vtf` has no NOLOD and other pixels; the hidden category
set throughout):

- The game loaded the stale copy, not the package's: a loose folder that sorts before `rtx_water` wins the lookup
  (CRC-32 1829802552 read through `GAME`, the package's 2868071361).
- The self-check said so on both maps, three seconds after each start: "1 of RTX Water's tag textures are not the RTX
  package's files (materials/rtx_water/hidden.vtf: CRC-32 1829802552, the package's 2868071361, loaded at 16x16)" and
  "other copies: garrysmod/addons/aaa_rtxwater_stale; remove them and restart the game" (2.4 ms, the search 0.6 ms);
  `rtx_water_status` and the panel's warning had it too.
- Pictures: this RTX Water clear; the published RTX Water (the flag taken off) the issue's picture again, grey-beige
  noise and an opaque plane from above, **with the category intact**. An old copy of RTX Water's files is enough to
  cause issue 46, which is what the reply's question about RTXLauncher and manual installs was after.

The driver's first attempt (g2) placed the copy before the copy's add-ons were moved aside, so it never reached the
game, and its cleanup then failed before the copy was put back; the copy was restored by hand under the PoC lock
(`vr_session.restore`, clean) and the driver fixed for g3.

**Calm by default** (ADR 0430, the user's request during this work): the `calm` scenario of the test; the final
package's checks below show gm_construct calm.

## Tests

- `tools/tests/test_rtx_water_health.py` with `rtx_water_health_harness.lua`: the shipped `cl_data.lua` and
  `cl_core.lua` under LuaJIT with GMod stood in. Seven scenarios: the CRC-32, the package's tags, an old copy named
  with where copies are, the faces undrawn and drawn again, categories tried again after a refusal and after an error,
  an earlier map's hidden water put back with RTX Water off. `faces`, `categories` and `recover` fail on the published
  RTX Water (the published Lua copied from `origin/main`).
- `tools/tests/test_remix_tag_textures.py`: each `crc` in `cl_data.lua` is the CRC-32 of its stored VTF.
- RTX Water's other tests (`test_rtx_water_quality.py`, `_large`, `_look`) pass with the change.

## Before the upload

The package built from this branch with `tools/build_package.py --require-nlctl`:
`0.0.0-dev.20261220023427+ac59e071`, content digest `59f54a8ce7461e43...`, `.gma` 3,553,630,167 bytes, SHA-256
`a2fb0d04d44bf809...`.

- **The PoC (public build 27128702), g4:** gm_construct with RTX Water's settings reset to their defaults: "type lake,
  waves calm", the lake a smooth mirror where g2's had ripples; the map's 2 water materials not drawn, categories set at
  the first try, the tags the package's files; `rtx_water_status` printing the new lines; the game quit normally and
  the copy was restored clean.
- **The dev branch's copy (build 27327625, refreshed 2026-12-19):** the same `.gma` and probe on gm_construct: deployed
  with loader 1.1.0, RTX active, the map loaded, the same RTX Water lines as in the PoC (calm, 2 of 2 materials not
  drawn, the package's tags), no Lua error, a normal quit, restored clean. The only console error in both runs was the
  probe's own `r_waterforceexpensive`, which client Lua may not set.
- **Windows Defender** (`tools/av_check.py --copy --wait 300`): the `.gma` and its 2,461 unpacked files clean.

## Published

Pushed to `main` as `780b4ab2` on 2026-12-19 (the gate in Release: conventions, CTest 64 of 64, 2,993 of 2,994 Python
tests; the one error was `test_poc_parity`'s check for 20 GiB free on H:, 12 GiB that day, and its six tests passed with
their scratch on K:). The hook uploaded `0.0.0-dev.20261220031212+904542b9`, content digest
`59f54a8ce7461e4387c39146488f7cc6d4ca2e0a9198e696679fd6dc02758e44`, the package checked above; Steam reported item
3829070317 at 3,553,630,167 bytes, updated 2026-12-20T03:13:15Z.

The reply on issue 46 was posted on the user's word after the upload
([comment](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/46#issuecomment-7880578574),
2026-12-20T04:37Z): the update should fix the picture; the settings panel's warning and `rtx_water_status` name other
copies of RTX Water to remove; water is calm by default; if the water still looks wrong, the player is asked for
`rtx_water_status`'s output and the two logs the first reply asked for.

## What was not tested

- **The player's own game.** Which of the ways above broke it there is not known; the guard covers each of them for
  the map's faces. Their answers on the issue (Texture Detail, `rtx_water_status`, the two logs) will say.
- **Cheap water.** Water Detail "Simple reflections" (`r_waterforceexpensive 0`) could not be tried: client Lua may
  not set it ("Command is blocked!"), and gm_poolrooms' water is `$forceexpensive` anyway. The flag leaves the faces
  out in either mode.
- **A Workshop add-on as the copy.** `engine.GetAddons()` lists no `.gma` the PoC mounts itself (0 entries in g1), so
  the search by add-on title was checked in the harness only.
- Multiplayer, and RTX Water without its native core in a game (the harness covers the Lua path's flags).

## Follow-ups

- **The main menu's diagnostics** could carry RTX Water's findings, so a report's Copy diagnostics answers them; the
  panel is the loader's (a loader change, the user's approval).
- **The resolved hidden list** could be read from Lua if the RTX fixes' module exposed the runtime's
  `GetConfigVariableResolved`; not needed for the faces now.
