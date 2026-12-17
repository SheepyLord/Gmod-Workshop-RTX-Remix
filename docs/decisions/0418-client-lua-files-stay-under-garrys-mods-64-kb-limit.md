# 0418. Client Lua files stay under Garry's Mod's 64 KB limit

- **Status** Proposed 2026-12-17, from the coordinating session's brief to check whether a player with RTX who joins a
  listen server hosted with RTX loses the package's four largest client Lua files ("if real, a package-only fix").
  Not merged or published: for the coordinating session and the user to decide.
- **Scope** The RTX package only: the companion's translations (`tools/companion_i18n.py`, `tools/package_fixes.py`,
  `nativeloader/i18n_parts.lua`, `nativeloader/i18n.lua`, `nativeloader/engine_guard_words.lua`,
  `autorun/nativeloader_i18n.lua`), three add-ons in `packages/` (the Advanced Material Editor, the Character Motion
  Importer, Procedural Bodygroup Destruction) and a test. No loader, runtime or native module changes.
- **Number** 0418: first written as 0417, which `main` gave to the dev branch's test copy on 2026-12-17; 0400-0415 are
  also the unmerged character kits branch's.

## Context

A server sends its client Lua LZMA-compressed, and a client asks only for the files it does not already have with the
same bytes, among its own add-ons and its Lua cache. The server refuses a file over 64 KB compressed: in the PoC
host's console, "Refusing to send file 'addons/gm_boreas_rtx/lua/gm_boreas_rtx/skybox.lua', its too large! (227.0 KB,
64KB max)" (the size is the compressed one; the wiki of `AddCSLuaFile` says the same). The client then holds an entry
without data, and an `include` of it fails: "This should never happen - datapack file entry has no data!", then
"Couldn't include file ... - File not found or is empty", which GMod counts as the add-on's error.

Four client files of the RTX package are over the limit by GMod's own compressor (`util.Compress` on the host, which a
64 KiB-dictionary LZMA reproduces within 3.4 %): the companion's `nativeloader/i18n_data.lua` (324,330 bytes), the
material editor's `advmat/cl_05_i18n.lua` (134,089), the motion importer's `mmd_vmd_npc/sh_core.lua` (106,756) and the
bullet-break simulator's `bullet_break_simulator/cl_40_damage.lua` (67,055). The next largest, the importer's
`cl_menu.lua`, is 59,862.

In two games on this machine (2026-12-17, [the report](../handover/join-with-rtx-report.md)):

- **Same package version on both sides: nothing lost.** The joiner asked for 2 Lua files (the PoC's own remaster
  add-ons) and ran the package's files from its own add-on folders, the four included, with the host's `sv_allowcslua`
  0 and 1 alike.
- **Different versions (the host on the published package, the joiner on the package of 2026-12-07), host
  `sv_allowcslua 0` (GMod's default):** the joiner asked for 4 files and got two without data, `i18n_data.lua` and
  `sh_core.lua`, the two of the four that differ between those versions. Both includes failed; the Character Motion
  Importer broke with Lua errors (`MMDVMDNPC.DataRoot`, `RegisterI18N` nil) and the companion showed English. With
  `sv_allowcslua 1` GMod fell back to the joiner's own, older copies.

Players start their games on different sides of a Workshop update all the time, and the companion's translations
change with almost every update.

## Decision

1. **Every Lua file the package's add-ons may send to a client stays under the limit with a margin**: at most 61,440
   bytes of LZMA1 with a 64 KiB dictionary (GMod's 64 KB less the 3.4 % its compressor may add). The test
   `tools/tests/test_client_lua_size.py` checks every non-server Lua file of `packages/` and of the repository's
   add-on folders, and the translations' parts; a file that grows over it fails the gate and is split.
2. **Translations are split by language**, data the same: the motion importer's nine language tables move to
   `mmd_vmd_npc/i18n/<language>.lua`, which `sh_core.lua` includes in their place with an `AddCSLuaFile` beside each
   include; the material editor's phrase rows and Traditional Chinese table move to `advmat/i18n/rows_<n>.lua` and
   `advmat/i18n/zh-tw.lua`, which `cl_05_i18n.lua` includes in their place (its row function handed over as
   `AdvMat.I18N.Row` while they run), sent by `advmat_loader.lua`.
3. **Code is cut where the tail needs only to read the head's file-level locals.** `cl_40_damage.lua` is cut at
   `QueueMaterialDamage`: the second half, `cl_40_damage_b.lua`, which the add-on's loader includes right after it,
   receives the 31 locals it reads through `BBS.DamageLocals`; LuaJIT's bytecode listing showed that neither half
   assigns any of them after the cut, and the two files read and write exactly the globals the one did.
4. **The companion's translations keep the whole table for the menu and the server**, which read it from their own
   disk (nine menu scripts through the client module's verified reader, the leftovers and Edit Bones scripts), and
   **add parts for the client realm**: the package build writes `nativeloader/i18n_data/<language>_<n>.lua` and
   `addons_<language>_<n>.lua` in lower case, each naming its language inside (the package's archive keeps file names
   in lower case), at most 100,000 bytes of entries each (about 25-34 KB compressed); the server sends
   them and `nativeloader/i18n_parts.lua` instead of the whole table, and `i18n.lua` and `engine_guard_words.lua` read
   the table through `i18n_parts.lua`. The leftovers window keeps reading the whole table, which it does only in a
   local game.

## Consequences

- A player whose package differs from the host's gets the host's versions of these files, as of every other changed
  file, instead of failed includes: in the run with the host on the fixed package and the joiner on the published one,
  the joiner received all 43 changed files it lacked and had the companion's translations, the importer, the material
  editor's languages and both halves of the damage code, with no Lua error. A host whose package predates this still
  cannot send its large files.
- The package carries the companion's translations twice (the whole table and its parts, about 1.2 MB each); the
  build writes both from the same catalogs.
- Authors of the package's add-ons split a client file before it reaches the limit; the test names it.
- The three add-ons' copies in `packages/` now differ from their own repositories in these files.
- Not changed, and not caused by the limit: with different package versions the joiner also runs the host's Lua
  against its own native modules (the Model Hotloader's "needs attention" notice in that run); with the host's
  `sv_allowcslua 0` the RTX client module runs most of the package a second time after GMod's normal loading ran it
  from the joiner's own files; the fixes' `patcher/cl_init.lua` is never sent. Each is in the report as a follow-up.
- The map remasters' generated `skybox.lua` files (up to 12 MB) have the same limit; they belong to the remaster tools
  and items, not to this package.

## Alternatives

- **Read the data from the client's own disk** (JSON under `data_static`, or the add-on's Lua text through the `GAME`
  path): the joiner would read its own version's translations; but code (`sh_core.lua`, `cl_40_damage.lua`) cannot
  travel that way without running local Lua the server did not send, and every reader of the companion's table, nine
  menu scripts included, would change format.
- **Split the whole companion table and drop it**: the menu scripts read it through the client module's verified
  reader as one file; nine scripts and their harnesses would change for no player-visible gain.
- **Have the RTX client module serve the joiner's own copy of a package file the server cannot send**: a native change
  that would mix two versions of one add-on's files; left for the decision about version mismatches in the report.
