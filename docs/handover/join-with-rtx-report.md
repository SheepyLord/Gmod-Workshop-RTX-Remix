# A player with RTX who joins a game hosted with RTX (2026-12-17)

Claude, a side session of the coordinating session, on the branch `claude/great-dubinsky-11f7fe`. Decision:
[ADR 0417](../decisions/0417-client-lua-files-stay-under-garrys-mods-64-kb-limit.md) (proposed). Not merged or
published. The companion report for a player without RTX is `docs/handover/join-without-rtx-report.md` on the branch
`claude/nervous-darwin-8ba365` (not merged when this was written).

## The brief

The coordinating session's brief: a player without RTX who joins a listen server hosted with RTX was shown "This should
never happen - datapack file entry has no data!" for the package's four largest client Lua files (the companion's
translations `nativeloader/i18n_data.lua`, the material editor's `advmat/cl_05_i18n.lua`, the Character Motion
Importer's `mmd_vmd_npc/sh_core.lua`, the bullet-break simulator's `bullet_break_simulator/cl_40_damage.lua`), which
fits a 64 KiB cap. Does a player WITH RTX (loader and package) who joins such a host lose them, and if so, a
package-only fix.

## The answer

- **With the same package version on both sides: no.** A joining client asks the server only for the files it does
  not already have with the same bytes. The joiner had all of the package's files, so it ran its own copies of the
  four, whatever the host's `sv_allowcslua`.
- **With different versions (one side updated since the other started its game): yes, the ones that differ.** The
  server refuses to send a file over 64 KB compressed ("Refusing to send file ..., its too large! (... KB, 64KB
  max)"), the joiner gets an entry without data and, on a host that refuses client Lua (`sv_allowcslua 0`, GMod's
  default), the include fails. With the joiner on the package of 2026-12-07: `i18n_data.lua` and `sh_core.lua`
  failed (the other two had not changed between those versions), the Advanced MMD Animation Player broke with Lua
  errors and the companion showed English. With `sv_allowcslua 1` GMod fell back to the joiner's own, older copies.
- **Fixed in the package** (ADR 0417): every client Lua file stays under the limit, checked by a new test; the
  translations are cut one language a file, the damage file in two; the companion's translations also come in parts
  for the client realm. The post-fix run is [below](#after-the-fix).

## How it was checked

Two copies of the x86-64 game (build 2026.11.12) on this machine, both with loader 1.1.0 and RTX on: the PoC hosting a
listen server, and the K: test copy joining it on the LAN address. The GMod MCP server (`tools/gmod_mcp`) drove both
from a scratch driver (`out/rj/rtx_join.py` in this worktree): the host's own compressed sizes (`util.Compress`),
then two joins, the first with the host's `sv_allowcslua 0`, the second with 1 and a client probe (`lua_run_cl`,
`out/rj/probe_join.lua`): what the joiner's own files gave, the stand-down hooks of the server view, the client
module's private payload record if any, and `CompileFile` of the four files. The PoC lock was held for each run; the
ragdoll and gmod-turbo sessions each left one gap at my request.

| Run | Host | Joiner | Host's `sv_allowcslua` | Files asked for | The four files |
|---|---|---|---|---|---|
| 1A | published package (`0.0.0-dev.20261217040340+6828d275`) | the same | 0 | 2 (the PoC's two remaster `skybox.lua`, refused) | all from the joiner's own disk; no "datapack" line |
| 1B | the same | the same | 1 | 2 | the same; the probe: all four compile, `MMDVMDNPC`, the Hotloader's classes, the RTX Remix tab and the Motion importer tab there |
| 2A | the same | package of 2026-12-07 (`qi3`) | 0 | 4 | `i18n_data.lua` and `sh_core.lua` "no data", both includes failed, the importer's errors, the Hotloader's "needs attention" |
| 2B | the same | the same | 1 | 4 | the same two "no data" lines, then the joiner's own copies ran; no include error |

Evidence (outside git): this worktree's `out/rj/run1/` and `out/rj/run2/` (each step's answer, screenshots, the
probes), and the main checkout's `out/gmod_mcp/sessions/20261217T1907*`, `20261217T1909*`, `20261217T191745Z-s1-poc`,
`20261217T193114Z-s2-x64`, `20261217T193245Z-s3-x64` (each game's console log). Facts:
[RESEARCH.md](../RESEARCH.md#a-player-with-rtx-who-joins-a-game-hosted-with-rtx-2026-12-17-claude-report-adr-0417).

## The fix

- **The rule** (`tools/tests/test_client_lua_size.py`): every Lua file under `lua/` of `packages/` and of the
  repository's add-on folders, server-only files aside, at most 61,440 bytes of LZMA1 with a 64 KiB dictionary, which
  reproduces Garry's Mod's sizes within 3.4 % (never larger); and every part of the companion's translations. It
  fails on the old `cl_40_damage.lua` (66,716 bytes).
- **The Advanced MMD Animation Player** (`mmd_vmd_npc/sh_core.lua`, 103,337 bytes by the test's measure): its nine
  language tables move to `mmd_vmd_npc/i18n/<language>.lua` (10-13 KB each); `sh_core.lua` (19,697) includes them in
  their place with `AddCSLuaFile` beside each include, and hands `merge_i18n` over as `MMDVMDNPC.MergeI18N` while they
  run. The reassembled non-blank lines equal the original's.
- **The material editor** (`advmat/cl_05_i18n.lua`, 133,950): its phrase rows move to `advmat/i18n/rows_1.lua` to
  `rows_3.lua` (40,027, 32,363, 43,480) and its Traditional Chinese table to `advmat/i18n/zh-tw.lua` (20,948);
  `cl_05_i18n.lua` (4,772) includes them in their place, its row function handed over as `AdvMat.I18N.Row` while they
  run; `advmat_loader.lua` sends the folder. The moved lines are byte-identical.
- **Procedural Bodygroup Destruction** (`cl_40_damage.lua`, 66,716): cut before `QueueMaterialDamage`; the second
  half, `cl_40_damage_b.lua` (14,556), which the add-on's loader includes right after the first (54,614), receives
  the 31 file-level locals it reads through `BBS.DamageLocals`. LuaJIT's bytecode listing (`luajit -bl`, every upvalue
  and global by name) showed that neither half assigns any of them after the cut, and the two files read and write
  exactly the globals the one did.
- **The companion's translations** (`i18n_data.lua`, 324,330 by GMod): nine menu scripts (through the client module's
  verified reader) and two server scripts read the whole table from their own disk, so it stays. The package build
  also writes it in parts, `nativeloader/i18n_data/<language>_<n>.lua` and `addons_<language>_<n>.lua`, at most
  100,000 bytes of entries each (19 parts today, the largest 33,601 bytes); `nativeloader_i18n.lua` sends the parts and
  the new `nativeloader/i18n_parts.lua` instead of the whole table, and `i18n.lua` and `engine_guard_words.lua` read
  the table through `i18n_parts.lua`. The leftovers window still reads the whole table, which it does only in a local
  game (and, on the branch of the side session without RTX, only when it shows).
- **Around it:** the render guard's bundled-path list names the 15 new files; the three parts' indexes were imported
  again with `inputs.py` (`<repo>` in place of local paths); the add-on catalogs' source references for the moved
  damage code follow (`companion_i18n.py update`, 16 references a catalog); `test_lights.py` reads the importer's
  English from its new file, `test_lua_guards.py` takes a split file's second half with its first,
  `test_companion_i18n.py` runs the real `i18n_parts.lua` over built parts, the guide, stability and engine guard
  harnesses serve the parts' reader, `test_package_fixes.py` expects the parts.

## After the fix

(The run with the host on this branch's package and the joiner on the published one: below, once it ran.)

## Found on the way, not fixed here

- **Two versions of the package's Lua against one set of natives.** With different package versions the joiner runs
  the host's Lua for every changed file against its own native modules: in run 2 the Model Hotloader's "needs
  attention" notice (the host's Hotloader Lua finds the joiner's natives unknown) and the fixes' "the map could not be
  read" ([RemixCategoryManager]). How an RTX joiner should treat a host's copies of the package (its own version
  throughout, through the client module's catalog; or the host's) is a design choice for the user.
- **The package runs twice on a joiner of a host that refuses client Lua.** GMod's normal loading ran the package from
  the joiner's own files (the host lists them), and then the RTX client module's bootstrap ran every add-on but the
  one holding `cl_rtx.lua` again, because its rule leaves out only that add-on when normal loading ran. Once-guarded
  files return at once; the companion's status lines and sky line printed twice.
- **The fixes' patcher never reaches a joiner from the host.** `cl_rtx.lua` includes `patcher/cl_init.lua`, which
  nothing sends; with the host's `sv_allowcslua 0` the include fails (reported to the host as the player's Lua error)
  and the patcher (the ARC9 and weapon-base patches) is missing for that player. `sv_rtx.lua` also sends its
  `remixlua/` client files only when the host's `sv_allowcslua` is 1 as it starts (from the code; the PoC host had 1).
- **The map remasters' generated `skybox.lua` files** (2.2 MB and 12 MB in the PoC's gm_boreas_rtx and gm_fork_rtx)
  are refused to every joiner who does not have the same file. They belong to the remaster tools and items.
- The PoC still holds another session's test add-on `garrysmod/addons/nl_local_origin`, which prints
  `NL_LOCAL_ORIGIN_TOKEN` on every client.

## State left

- The PoC's `native-loader/config.json`, `cfg/client.vdf` and `cfg/server.vdf` and the K: copy's cfg files are put back
  byte-exact from `out/rj/backup/` (the PoC's config names the `qi3` package again, as it did; its deployed generation
  is the published package, as before). The loader was uninstalled from the K: copy and the copy checked against its
  depot manifests (see below for the result).
