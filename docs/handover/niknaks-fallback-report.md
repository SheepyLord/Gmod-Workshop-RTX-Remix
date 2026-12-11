# The map read without NikNaks, and a note about NikNaks in the main menu (2026-12-11)

The user's request of 2026-12-10, relayed from a side chat: "We still keep Niknak shipped in our addon, but also add a
small prompt users in the main menu to subscribe to NikNak if they are not currently doing so. Make a new fall back
code in the binary to take place in the functions my addons is calling from Niknak in case user is not subscribed to
NikNak, in a server without NikNak or in a test environment without workshop mount. Work in a separate branch, don't
push yet." Branch `niknaks-fallback`, worktree `out/worktrees/nik`; merged into `main` and published on 2026-12-11
at the user's later word ("please merge everything that does not require a loader update").
[ADR 0388](../decisions/0388-the-rtx-fixes-read-the-map-without-niknaks.md).

## What NikNaks is here

- The package carries NikNaks in the fixes part, unchanged: upstream commit `3ff7b4d` (2026-06-02), version 0.73,
  42 of 42 files byte-identical. Upstream is 61 commits further on.
- Its licence adds to BSD-3-Clause: "Redistribution in the Steam® Workshop with or without modification, is not
  permitted without specific prior written permission." The user keeps shipping it; nothing here decides that.
- Fifteen of the fixes' files use it, for map data only ([RESEARCH.md](../RESEARCH.md), "NikNaks as the fixes use
  it"). Without it `cl_rtx.lua` stopped at its first line about NikNaks and none of the fixes' client Lua ran.

## What was built

- **"The binary":** the RTX fixes' own module (`gmcl_RTXFixesBinary`, both builds), which `cl_rtx.lua` loads before
  NikNaks. Its twenty-third native patch, [niknaks-fallback](../../packages/fixes/licenses/oversized-skinning/niknaks-fallback/README.md),
  adds `RTXMapReader`: a reader of Source maps written from Valve's format (not from NikNaks' code), reading through a
  Lua callback, so maps in add-ons and VPKs are found as the game finds them.
- **The Lua in NikNaks' place:** [`remixlua/niknaks_fallback.lua`](../../packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/remixlua/niknaks_fallback.lua.md).
- **The autoruns:** `cl_rtx.lua` tries NikNaks in a protected call and installs the fallback only when NikNaks is not
  loaded; `sv_rtx.lua` and four client files no longer stop without NikNaks. `rtx_niknaks_fallback 1` forces the
  fallback for tests. The debug agent's health report says `NikNaksFallback`.
- **The main-menu note** ([`menu/niknaks_note.lua`](../../companion/nativeloader/lua/nativeloader/menu/niknaks_note.lua.md)),
  written by a subagent and reviewed: shown when the Steam account's subscriptions are known and NikNaks is not among
  them; Open NikNaks, Hide, Don't show again; never over a game, a load or the PBR note; six languages (agent-written,
  not human-reviewed).

## How the fallback was matched to NikNaks

The fixes were written against NikNaks 0.73, so the fallback answers as that NikNaks does where the fixes depend on
it. `tools/qa/niknaks_probe.lua` asked NikNaks and a fresh fallback the same questions in the same session;
`tools/qa/niknaks_compare.py` listed the differences. Each difference was traced offline on the maps' files
(`out/fx/experiments.py` in the worktree) to a rule that gives NikNaks' numbers.

Rules taken from those runs:

- `FindByClass` matches substrings.
- Entity values become numbers, Vectors, Angles and Colors as NikNaks converts them, with a default origin and angles.
- `GetBrushBounds` reads worldspawn's `world_mins` and `world_maxs`.
- The sky box uses the sky camera's area within its PVS.
- `IsAABBOutsideMap` is true when any leaf the box touches is outside the map.
- A box that touches a node's plane counts on both sides.
- `ShouldRender` is false for nodraw faces only.
- Static props use NikNaks' field names.
- `ModelMaterials` uses the engine's meshes.
- Displacement vertex normals are the mean of the triangles' normals.
- `GetModels` and `GetModel` are left out, since 0.73 has neither.

The first draft also reversed the normal of faces with `side` 1. Every face's corners wind against its stored plane,
whatever its side, so that was wrong; NikNaks keeps the plane's normal.

## Results

In a copy of the public build, package built from the branch, one session each. The modules the branch stores were
built after these sessions from sources that differ from theirs only in a comment (the decision record's number, see
the end):

| Map | Where the answers differ |
|---|---|
| gm_construct | `GetTextures`: the first name (kept by the fallback, dropped by NikNaks); `SurfaceTraceLine`: 9 of 26 traces (below); 12 of 1,916 leaf and displacement pairs; vertex fields the fixes do not read |
| gm_flatgrass | `GetTextures`: the first name; `SurfaceTraceLine`: 2 of 16 traces; vertex fields |

Everything else the probe asks is equal on both maps:

- entities (1,227 and 217), `FindByClass` for nine classes, and the first entity of each with every key's type and value
- static props: fields, model bounds, `FindStaticInSphere`
- world lights, LDR and HDR
- leafs: outside, clusters, faces; faces: counts and flags
- the displacement grids, normals included; the dispverts
- the sky box, the brush bounds
- the answers at 13 and 8 points: cluster, contents, box outside the map, props within 48 units, the PVS, the leaf, leafs within 64 units
- four models' materials

The traces differ because NikNaks 0.73's `SurfaceTraceLine`:

- missed walls the line crossed (gm_construct: 5 traces)
- met nothing on two lines down that cross a floor (one per map)
- went through gm_flatgrass's floor to the slab's underside
- met no displacement

On three more of gm_construct's traces both met the same spot and the same material through another face (coplanar
faces, and an edge where two faces meet). A line that met nothing now leaves `Hit` unset in the fallback too, as
NikNaks does; the probe's run had `false` there.

It gained displacement support upstream only after 0.73. The fallback gives the first face the line meets. The fixes
use this call only for `rtx_look_hash` on a displacement, which therefore works with the fallback.

With the fallback forced (`rtx_niknaks_fallback 1`) on gm_construct:

- The console says `Reading the map with the RTX fixes' own reader`.
- The fixes' Lua ran without a Lua error.
- Its feature lines were the same as with NikNaks, apart from two `TrackMaterial: No $basetexture found` warnings. The
  categoriser tracks a material only when its hash is not yet available, which depends on when the material is first
  drawn; the first round's forced run did not have them.
- The reader's first call took 80 ms on gm_construct (2.3 MiB of lumps).
- The main menu ran the companion's ten menu scripts, the note among them, without an error. With `-noworkshop` the
  account's subscriptions are empty, so the note decided nothing, as designed.

Offline:

- The reader parsed gm_construct, gm_flatgrass, gm_bank, gm_subway, Cathedral of Mercury and xuanzhou_luofu.
- The C++ regression passes.
- The LuaJIT harness passes.
- The note's harness passes: 22 tests, 19 scenarios.

## Not done or not tested

- **The note in a game.** It was not seen on screen: a session with the Workshop mounted would mount all of the
  account's subscriptions. Its logic is the PBR note's look and the unsubscribed notice's check, both seen in games
  before, and the harness covers its scenarios.
- **Two copies of NikNaks.** Which copy the game loads when a player subscribes to NikNaks and also has the packaged
  one was not tested. The Workshop's NikNaks is newer (0.90 and on).
- **Only two maps** were compared, both GMod's own; no Workshop map, no map from a VPK.
- **The x86-64 build** of the module (`gmcl_RTXFixesBinary`) was built and its regression passes, but it ran in no
  game. Only the Main build was run in the copy of the public build.
- **Multiplayer** was not tested: neither a server that blocks client Lua nor a listen server.
- **ADR numbers:** 0388. 0379 (Proton), 0380-0385 (the QoL round), 0386 (ARC9 gun screens) and 0387 (ARC9 camos) were
  taken on other branches, merged with this one on 2026-12-11.

## Where things are

- **Scratch in the worktree (not tracked):**
  - `out/fx/` holds the fork tree with the patch applied (`fixes`), scratch tools and the offline experiments.
  - `out/fxb/` holds the module builds.
  - `out/nik/sess` and `out/nik/sess-round1` hold the sessions' evidence; `out/nik/pkg` holds the test package.
- **The probe files:** `out/nik/sess/<step>/probe/*.json`.
