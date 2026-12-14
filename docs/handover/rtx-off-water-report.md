# A start without RTX, RTX Water on a map of sea, and water that looks like water (report)

Claude, 2026-12-13, a side session of the coordinating session, on the branch `rtx-off-water` (worktree
`out\worktrees\wtr`, from `origin/main` `5390abca`). The user's report of 2026-12-13, three issues in the RTX package,
relayed by the coordinating session. Package only: no loader change. Decisions:
[ADR 0395](../decisions/0395-without-rtx-the-whole-package-stands-down.md),
[ADR 0396](../decisions/0396-rtx-water-takes-a-maps-whole-sea.md),
[ADR 0397](../decisions/0397-rtx-water-looks-like-water.md) (accepted by the user's "Keep the look" after the
screenshots).

## 1. `-nonativeloader` and what still ran

The user's console in a start with `-nonativeloader`, on a map:

```
[AdvMat] Synced 16 persistent rule(s) from the server.
[RTXWater] RTX Remix API not available; RTX Water stays off.
[THRRTX] r_3dsky 1 -> 0
```

They asked for a fast way to turn every RTX-derived feature off without deleting or moving the add-ons. The loader's
off switches (`-nonativeloader`, `NATIVE_LOADER_DISABLE=1`, `native-loader\disable`, `"enabled": false`) skip the
loader for the start, so nothing hides the package's add-on folders: Garry's Mod mounts and runs all of them. ADR 0206
had gated the companion's and `remixbinary`'s autoruns with `NativeLoaderRTXStart()`; everything else ran.

**The audit.** An Explore subagent read every add-on folder the seventeen parts deploy; I checked each finding in the
code. What ran without RTX is in ADR 0395's context and in [RESEARCH](../RESEARCH.md), "A start without RTX, and RTX
Water on a map of sea": the Model Hotloader's native module at load in both realms, the glass's Jolt module on maps
with breakable glass, Seamless Portals' `util.TraceLine`, the toolgun screen, Remove halo, the material editor's sync
and its rules, the motion importer's "RTX Remix" tool tab and `sv_rpe_*` restores, the bullet-break simulator's data
file, and about thirty tools, entities and weapons, two of them (`gmod_lamp`, `gmod_light`) in place of Sandbox's.

**The fix** (ADR 0395):

- 19 autoruns return at their first line of code: 11 of the RTX fixes' add-ons with `remixbinary`'s gate (which the
  verified multiplayer initializer passes), 8 of the other parts with the companion's.
- 33 entity, weapon and tool files mark their table (`ENT.NativeLoaderStandDown = true` with a type and base,
  `SWEP.`, `TOOL.`) and return; the companion's first autorun, in a start without RTX, adds `PreRegisterSENT`,
  `PreRegisterSWEP` and `PreRegisterTOOL` hooks that refuse a table carrying the mark as its own field. Garry's Mod
  registers a stool whatever its file returned (`stool.lua:146-167`), which is why the mark is needed.
- The RTX fixes' `gmod_lamp.lua` and `gmod_light.lua` shadow Sandbox's files of the same class, so without RTX they run
  Sandbox's own (`include("sandbox/entities/entities/gmod_lamp.lua")`) instead of standing down.
- The gates were inserted by a script byte-exactly as each file's first lines (the file's own line endings), and every
  edited file in `packages/` was imported again (`inputs.py verify`: 17 parts, 0 problems).
- `test_leftovers_lua.py` now finds every add-on folder the package deploys (the fixes' add-ons, the debug add-on,
  each part's `--addon` and `--addon-as` in `workshop.json`) and runs the first lines of all 88 Lua entry files in
  LuaJIT with RTX on and off: without RTX each returns before its next line, each class file marks its table, an
  entity's with a type and base, and the lamp and light run Sandbox's file. `engine_guard_harness.lua` checks the three
  hooks: present only without RTX, refusing a marked table and nothing else (an inherited mark, an unmarked table, a
  non-table).
- **Map packs.** `[THRRTX]` is Thermae RTX's add-on, made by the `remix-map-pbr` skill, which this repository does not
  ship. The skill's pipeline now gives every pack's add-on the gate (server and client), with a check in its done
  criteria. The ten packs on this machine have none yet; the published ones (Site 19, Vacation Pool, Garry's Mall 2,
  Atmospheric House, Modern House) take it at their next upload. The exact two lines for Thermae RTX's
  `gm_thermae_rtx.lua` are in the coordinating session's notes folder (`thermae-rtx-gate.md`): my message to the map
  session was held by its permission mode and expired undelivered, so I did not touch that session's files.
- **What stays.** Lua cannot unmount a folder: the textures `remixbinary` and Blood Overhaul RTX carry over the game's
  own stay mounted (listed in ADR 0395). `"remix": { "enabled": false }` hides the package completely (ADR 0013); the
  README and the player README say so.

**In game without RTX.** The PoC, gm_construct, `-nonativeloader`, after an RTX start had deployed the branch's
package; a probe (`out\wtr\probe_off.lua`) read what the game had registered and changed.

- The first start (package `wtr2`) showed two things the LuaJIT tests could not: the game refuses an entity table with
  neither `Type` nor `Base` before Lua's registration, with a console line ("Refusing to load ... because it is
  missing Type and Base keys!", 19 lines); and with the RTX fixes' lamp and light refused there was no `gmod_lamp` or
  `gmod_light` class at all, since their files are loaded instead of Sandbox's.
- The second start (package `wtr3`, the fix above): `NativeLoaderRTXStart()` false; none of the package's 16 tools, 2
  weapons and 9 other entities registered; `gmod_lamp` and `gmod_light` registered with Sandbox's code
  (`gamemodes/sandbox/entities/entities/*.lua`, base `base_gmodentity`); no "Refusing to load" line, no Lua error, no
  line of RTX Water, the material editor or any other part; the package's globals and settings absent but
  `NativeLoaderRTXStart`; `halo.Add` and `util.TraceLine` the game's own; no RTX Remix tool tab; `r_3dsky 1`; the only
  hooks the companion's three. The RTX start before it, same package: the RTX fixes' lamp, RTX Water running ("native
  core, 5342 tiles"), no error.

## 2. RTX Water on gm_thermae (Workshop 3855408641)

Measured in the PoC with the user's map, before and after (details in ADR 0396 and RESEARCH):

| | before (the package of 2026-12-07, whose RTX Water is `main`'s) | after |
|---|---|---|
| who draws the water | Lua's meshes ("native water tile limit") | the native core, 379,624 tiles |
| waves from bodies and bullets | Lua's ring ripples on 21-23 tiles | the simulation, 54-805 tiles simulated |
| start of RTX Water | 1.2 s | 0.30-0.33 s |
| Lua memory | 360-525 MB | 68-98 MB |
| static meshes | (Lua: one quad a tile) | 1,614 (open water merged per block) |

- The native core's fourth patch, `rtxwater-large-water.patch`, both engine lines' modules (`gmcl_rtxwater_win64.dll`,
  `gmcl_rtxwaterMain_win64.dll`), built from the recorded tree `35dc0421` with `tools/ci`'s recipe; `builds.json`,
  `pins.json` and the part's `Source.md` record them.
- `wavetest check` passes (a full tile is simulated bit-identically to a masked one beside a wall or a pillar; a
  600 x 600-tile sea sets up in 113 ms and 65.8 MB); the wake, Kelvin, drop, walk, float, plank and bullet dumps are
  byte-identical to the old core's.
- `test_rtx_water_large.py` (8) runs the Lua's discovery, grid and adapter with an old and a new core; five scenarios
  fail on the released Lua. `test_rtx_water_quality.py` (9), `test_fixes_native_inputs.py` (7) and
  `test_optional_engine_lines.py` (12) pass, the last with the built modules and the real-game checks against the PoC
  (x86-64), a copy of the public build and a copy of the dev build.

## What was not tested

- A multiplayer game with the package and an off switch on one side only (a listen host without RTX and a client with
  it, or the reverse): each realm decides by its own machine, as ADR 0395 says.
- The off switches other than `-nonativeloader` (`NATIVE_LOADER_DISABLE=1`, `native-loader\disable`,
  `"enabled": false`): all four skip the loader the same way (`off()` in `loader/proxy/update.cpp`), and the gates read
  only whether the loader started RTX.
- The default and dev branches' game with the new RTX Water modules in a session: the real-game import, layout and
  queue checks of `test_optional_engine_lines.py` passed against copies of both.

## Left for the coordinating session and the user

- Merged into `main` on 2026-12-13 by the coordinating session, the look change (ADR 0397) with the rest after the
  user's "Keep the look". Its `-nonativeloader` start again with the merged package before the release: the 19 add-on
  folders mounted, no line from the package's add-ons and no Lua error, the system's `d3d9.dll`, a normal quit
  ([loader-update-report.md](loader-update-report.md#in-a-game-before-the-release-2026-12-13)).
- Thermae RTX's two gate lines (notes folder, `thermae-rtx-gate.md`) for the map session or the user; the other packs
  at their next build.

## 3. "Looks like oil"

The question was what makes RTX Water read as oil, and which of the material's levers change it. Six PoC sessions on
gm_thermae: two with the published package (before), four with this branch's; the light pinned (15:30, clear, time
stopped) from the third on; variants set live through `RTXWaterNative.SetMaterial` and the animated-water options;
every variant shot from the same views; every shot taken from the game window (`PrintWindow`).

What I found (ADR 0397; numbers in RESEARCH, "RTX Water's look against water's physics"):

- **The ink-like rings were the oiliest thing in any shot.** On gm_thermae the published package fell back to Lua's
  ring ripples (issue 2 above): a drop left a dark, smeared ring. With the native core the same drops make waves that
  catch the sky and the sunlit columns. The shaded sea in the tower's shadow and the band of water along a walkway were
  dark navy before and are turquoise after, at the same light.
- **The wave layers moved slower than water can.** Ripples' and Waves' normal layers scrolled at 0.19-0.21 m/s, below
  the slowest wave water has (0.231 m/s): slow, smooth motion is a thick liquid's. Their speeds now follow the
  dispersion relation at the wavelength that carries the median of each map's slope (Ripples 1.47 times, Waves 2.3
  times faster).
- **Clear spring was glass.** It absorbed 14 times less red than pure water. It now absorbs as pure water does: the
  floor below it a little more cyan (sRGB red 38 to 31 in the pool's tiles), the same in session C's variant and in
  the shipped data.
- **Measured and not taken:** the diffuse layer (a scattering stand-in) darkened sunlit water by 8-15 %; a faint
  drifting ripple on Calm softened its mirror but is not "mirror flat"; the runtime's
  `rtx.enableTransmissionApproximationInIndirectRays` (indirect rays straight through water) changed shaded water by
  under 1 %, in a launch whose runtime log shows it on. Water in shade or over deep floors stays dark: the translucent
  material has no scattering of its own.

**The screenshots** the user saw before answering "Keep the look", before (the published package) and after (this branch), same light and
camera, in `out\wtr\sheets\ba\` of the worktree (sent to the user on 2026-12-13): `1-drops-pool.jpg` (five drops),
`2-default-halo10.jpg` and `4-default-halo11.jpg` (Thermae's default water, pool with ripples, in sun and shade),
`3-clear-spring.jpg` (Clear spring, calm). The new speeds do not show in a still: the user sees them in game. The
look commit adds `test_rtx_water_look.py`: the Lua data and the mod layer agree for all 18 tags, no type is clearer
than pure water, no layer scrolls slower than water's slowest wave; it fails on the published data.

**Left with the look:** the fixes' own `presets.json` (`source/rtx_water/tools` in the fixes' repository) still has the
older colour and speeds; `build_water.py` run from it would put them back. The package's copies say so in a comment.
