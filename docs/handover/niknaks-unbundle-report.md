# NikNaks out of the RTX package

The user's request of 2026-12-11, relayed from a side chat: "remove NikNak code from our addon's package. If user
subscribed to NikNak, the addon should still work by calling NikNak methods, if not subscribed, the addon should also
still work by falling back to binary module functions." They amended it the same day: "If user have NikNak subscribed,
it is fine. If not, we have to follow the rule that we can not ship any derivation of NikNak in our workshop addon.
Please research about a reconciliation on this since we want to follow the license." Their answers to the questions
that followed: players without NikNaks, on a server without it and in a test setup must still have a fully working
Remix; the bundled copy leaves the package now; the fixes get their own map interface; NikNaks is already listed under
the RTX item's Required Items.

Two stages. Stage one ([ADR 0389](../decisions/0389-the-rtx-package-carries-no-niknaks.md)), branch
`niknaks-unbundle` from `main` `3c7dfe05` in `out/worktrees/i11`, took NikNaks out of the package and was published
the same day as `0.0.0-dev.20261211225005+b6a8f91f` (`main` `3498c097`). Stage two
([ADR 0390](../decisions/0390-the-rtx-fixes-own-map-interface.md)), branch `rtx-map-interface` from `3498c097` in
`out/worktrees/s2`, gives the fixes their own map interface, so nothing shaped after NikNaks ships.

## What the licence allows

NikNaks' `LICENSE` is BSD-3-Clause with a fourth clause: redistribution in the Steam Workshop, with or without
modification, needs the author's specific prior written permission. Its README asks add-ons that need it to list the
official item, 2861839844, under Required Items, and its loader's header says it may not be re-uploaded. The RTX item
had carried NikNaks 0.73 since it started, inherited from the fixes fork, where NikNaks is a submodule.

ADR 0388's fallback copies no NikNaks code: in runs of 8 tokens, 73 of its 4,280 also occur in NikNaks 0.73's Lua and
none of 16 do; the longest shared run is 14 tokens of a contents test. But it stands in for NikNaks by name (the global
`NikNaks`, NikNaks' method and field names, 0.73's answers on purpose), which a strict reading of "derivation" counts.
Hence stage two. The numbers and the method are in [RESEARCH.md](../RESEARCH.md) ("NikNaks' licence, the Workshop's
NikNaks and how much of it the fallback shares").

## Stage one: what changed

- `packages/fixes`: the 42 files of `garrysmod/garrysmod/addons/niknaks` and their index entries are gone.
- `tools/package_fixes.py`: `RETIRED_ADDONS` names `niknaks`, so a later import of the fixes fork cannot bring it back
  (`tests/test_package_fixes.py`: the fixture's generic add-on is now `maplib`, and a `NikNaks` add-on in the source is
  left out).
- `remixlua/niknaks_fallback.lua`: the table it installs as `NikNaks` has `VERSION` and `Version` 0. NikNaks' loader
  (0.73 and 0.98 alike) compares `NikNaks.VERSION > version` when a `NikNaks` global exists; without the field a real
  NikNaks loaded later stopped there with a Lua error.
- The render guard's list of the package's own Lua (`companion/.../_nativeloader_guard.lua`) drops NikNaks' 39 files.
- Docs: the main-menu note's comment and README, the fixes part's README, the packager's and the tests' READMEs.

## Stage one: the sessions

A copy of the public build (`GarrysMod_Main`), gm_construct, one start each, the shared lock held; driver
`out/nnr/run_stage1.py` (scratch), evidence `out/nnr/sess1`.

| Start | Package | NikNaks | What the console and the game showed |
|---|---|---|---|
| 00 | published `0.0.0-dev.20261211212330+f9ceb15b` | the package's 0.73 | `[NN] NikNaks 0.73 loaded.`; the loader deployed `garrysmod/addons/niknaks` |
| 01 | this branch | none | the loader deleted the whole `addons/niknaks` folder; `[gmRTX-cl] Reading the map with the RTX fixes' own reader: NikNaks did not load (... Module not found!)`; the probe answered with 0 errors |
| 02 | this branch | the Workshop item's 0.98 as a local add-on | `[NN] NikNaks 0.98 loaded.`; the fixes used it; the probe answered for both with 0 errors |
| 03 | this branch | 0.98, the reader forced (`rtx_niknaks_fallback 1`) | a later `require("niknaks")` let 0.98 take over: `before_fallback=true require_ok=true version=0.98 fallback_after=nil` |

No Lua error in any of the four consoles. On gm_construct NikNaks 0.98 and the reader differ in 180 places: 162 are
fields only 0.98 returns (displacement vertices' lightmap coordinates, colour and user data, more displacement info),
which the fixes did not read, except the displacement renderer, which passed NikNaks' lightmap coordinates on as a
second texture coordinate (stage two drops them: Remix does not use them, and the reader never gave them); 14 are `GetTextures`, which in 0.98 still leaves out the map's first material name; one is
a displacement's `minTess` (0.98 reads it as 16 bits); one of the 26 traces meets another face. The leaf and
displacement pairs, 12 of 1,916 apart against 0.73, are equal against 0.98.

Not tested in stage one: Workshop maps and maps in VPKs, multiplayer (a server that blocks client Lua, a listen
server), the x86-64 build in a game. They are stage two's tests, since stage two replaces the reader's Lua.

## Stage two: the fixes' own map interface

The user's choice "Own map interface", and their note that NikNaks' version changes while its method names do not.

- **`remixlua/rtx_map.lua`** (`RTXMap`, spec in its `.md`): what the fixes ask of the map, as plain tables of its own.
  Two sources give the same answers: NikNaks' public methods when NikNaks is loaded (checked by name in
  `NIKNAKS_METHODS`, never by version; a NikNaks without one of them is not used, and the console says which), the
  fixes' reader otherwise. It sets no `NikNaks` global.
- **The thirteen files that read the map** call `RTXMap`, converted by three subagents in parallel (surfaces;
  lights, props and visibility; materials), each comparing old and new behaviour against stand-ins, and reviewed here.
- **`cl_rtx.lua`** tries `require("niknaks")` and starts the interface; `sv_rtx.lua` sends it; ADR 0388's
  NikNaks-shaped fallback, its harness and the old probe are gone; `rtx_map_source reader` forces the reader for tests;
  the debug agent reports `MapSource`.

What the reviews and the game probe changed on the way:

- **The light updater** keeps every class whose name contains "light", once each: NikNaks' `FindByClass("light")` is
  a pattern match that already found them all, and the further searches only listed some twice (no extra helper was
  made). Values the fixes use as numbers are converted where they are used; as text a switchable light's style "32"
  would have held it at half brightness.
- **Nothing is culled while the eye is outside the map** (NikNaks' set there culled every static prop).
- **Costs:** static props' boxes and displacements' vertices are read when first asked for (the categoriser only
  needs names); the interface keeps the last 128 clusters' visibility sets.
- **The two sources aligned:** `drawn` leaves out nodraw and skip faces, as NikNaks' `ShouldRender` does; model
  material names are the engine's; `Contents(pos)` is the leaf's contents from both (the reader had also counted the
  brushes at the point, so a light in a detail brush counted as in solid there alone); a brush entity's corners and
  triangles are placed in the world by the entity that names its model, as the engine draws it (the reader had left
  them in the model's own space).
- **Kept as it was found:** `render_core.lua`'s clip helper never splits a triangle (`minSide and (x < limit) or
  (x > limit)`); it is older than this work and recorded in RESEARCH.md.

### The game sessions

Copies of the public build and of the x86-64 build, the shared lock held; drivers `out/s2/run_stage2.py` and
`run_mp.py` (scratch), evidence under `out/s2`. Each map ran `tools/qa/rtx_map_probe.lua`, which asks the interface
from NikNaks and then from the reader in the same game; `tools/qa/rtx_map_compare.py` compares the answers.

| Run | Build | NikNaks | Map | Result |
|---|---|---|---|---|
| r1 | public | none | gm_construct | `Reading the map with the RTX fixes' own reader: NikNaks did not load`; 1,227 entities, 9,456 surfaces, 182 props, 138 world lights |
| r2 | public | 0.98, local | gm_construct | both sources alike but for the differences below |
| r3 | public | 0.98, local | gm_flatgrass | 217 entities, 2,922 surfaces, 1 prop, 3 world lights from both; only the entity extras and the material name below differ (on the branch's first build, before the two corrections) |
| r4 | public | 0.98, local | ph_motel_blacke_v6 (a server download, loose) | 495 entities, 1,755 surfaces, 56 props, 186 world lights from both |
| r6 | public | 0.98 from the account's subscription | gm_bigcity from its Workshop archive, 819 of 862 subscriptions mounted | 2,193 entities, 29,569 surfaces, 8 props, 208 world lights from both; surfaces, displacements, props, world lights, sky box and bounds identical |
| x1, x2 | x86-64 | none, then 0.98 | gm_construct | the same answers as the public build's reader (the player's position aside) |
| mp | public | none | gm_construct on a listen server with `sv_allowcslua 0` | the RTX client module ran the package's Lua; the reader line; the categoriser sent 223 of the map's materials and found its 4 displacement materials |

No Lua error in any of them. What still differs between the sources, each checked against the map files offline
(`out/tmp/bsp_ties.py`, scratch):

- **Entities:** NikNaks adds `index`, `hammerId` and `mapCreationId` to every entity, and gives `HDRColorScale` as the
  number 1 where the reader keeps the map's text "1.0" (no caller reads it).
- **Material names:** NikNaks leaves out the first entry of the map's texture name table
  (`building_template/roof_template001a` on gm_construct, `props/tarpaperroof002a` on the motel map,
  `tools/toolsnodraw` on gm_bigcity) and lists the names in another order.
- **Points on a split plane:** 14 of 146 places on the motel map and 1 of 128 on gm_bigcity (none on gm_construct) lie
  on a plane of the map's tree. The reader takes the engine's side (`d >= 0` goes to the front) in every one; NikNaks
  0.98 takes a point within 0.1 unit of a plane to the front when the leaf there is in a cluster and to the back
  otherwise, and its contents, cluster and visibility follow. Three are lights that seem to lie
  on x = 0 and are at x = -0.0000134 and -0.0000153 in the map's text, just behind that plane: the reader gives the
  cluster behind it, NikNaks the one in front, both open. Eleven on the motel map and the one on gm_bigcity are static
  props' origins, eleven of them solid for the reader and open for NikNaks (nine on the plane z = 224); the static prop
  renderer takes a prop's clusters from its box, alike from both sources, and adds the origin's only when it is in one.
- **A box on a plane:** one prop box of 56 on the motel map (a dryer's) rests on the floor's plane within float
  rounding. NikNaks 0.98 walks both sides of a plane a box comes within 0.01 unit of, so the box touches solid
  outside the map for NikNaks and not for the reader; that rule reproduces all 64 of NikNaks' box answers on the motel
  map and gm_bigcity. The light updater's 4-unit box around a light is the only caller.
- **Displacement sums** differ in their last printed digit (sums over thousands of vertices).

Two of the first attempts went wrong in the setup, not the code: `poc_session.py install` needs the loader built in
its own worktree (the drivers now run it from `out/worktrees/i11`), and a `.gma` placed in `garrysmod/addons` is not
mounted by the game (the Workshop map ran from a real subscription instead). The listen-server client deploys alone
first: the loader does not deploy while another game of the same install runs.

### The gate and the publication

The Release gate passed on the branch before its last two commits (documents and the index's provenance only).
On the last commit its C++ suite had one failure, `nl_loader_update_bin`'s case `race` ("Windows could not lock the
update file"), a timing test of the loader's self-update with another session's work on the machine; the branch
changes no loader code, and the test passed three times alone. `main` went from `3498c097` to `c015ae92` as a fast
forward; the push's publish met a stale Steam process id, went on with ADR 0058's publisher copy and uploaded
`0.0.0-dev.20261212015059+4ae98331` to item 3829070317. Its package digest, `aa71cc0c`, is the one the game sessions
ran.

Not tested: a map inside a mounted game's VPK (no Source game is installed on this machine); a dedicated server; DLSS
frame generation; the field install.
