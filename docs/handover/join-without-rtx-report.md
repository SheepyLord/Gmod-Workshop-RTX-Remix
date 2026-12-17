# A player without RTX who joins a game hosted with RTX (2026-12-17)

The brief, from the GMod MCP session: its two-copy check of 2026-12-16 (branch `claude/recursing-banach-a83809`) had a
copy of the game without the RTX package join the PoC's listen server, and that client showed the Model Hotloader's
install notice as the raw key `mmdhl.install.notice_binary`. The PoC's package was then the one of 2026-12-07. Does the
current package still do it, and if so, fix it in the package.

## The answer

- **The Hotloader's notice: not any more.** Since [ADR 0395](../decisions/0395-without-rtx-the-whole-package-stands-down.md)
  (2026-12-13) every autorun of the package returns at its first line when `NativeLoaderRTXStart()` says this machine's
  loader did not start RTX. The host's server sends the companion's `!!!!nativeloader_engine_guard.lua` with the rest of
  the package's client Lua, it sorts before every other autorun of the package that has the gate, and on a client
  without the loader it answers false (no `native-loader/status.json` in that client's data folder). The Hotloader's
  `autorun/mmdhl.lua` therefore returns before it includes anything. The package of 2026-12-07 predates the gate: there
  the Hotloader ran on the joining client, found no module and raised its notice, and its phrases are a resource file
  read from the client's own disk (`resource/localization/<language>/mmdhl.properties`), which that client does not
  have, so `mmdhl.L` returned the key.
- **But the same player still got a notice: Garry's Mod's "The addon "nativeloader" is creating errors, check the
  Problems menu for details"**, at the top left as the map came in. The companion's window for RTX left without its
  loader ([ADR 0235](../decisions/0235-a-window-when-rtx-is-left-without-its-loader.md)) runs without RTX by design,
  and it included its translations (`nativeloader/i18n_data.lua`, 1.2 MB) as soon as it loaded. The host sends that
  file without its content ("This should never happen - datapack file entry has no data!"), the include failed, and
  Garry's Mod reported it to the player although it ran inside `pcall`. Fixed: the window reads its translations once,
  when it is about to show, and it never shows on another machine's server.

No design choice, so no decision record: a read moved to where it is used.

## How it was checked

Two copies of the x86-64 game on this machine: the PoC (build of 2026-11-12) hosting a listen server with RTX
(`+maxplayers 2 +sv_lan 1 -port 27037`), and a second test copy of the same build without a loader (`-nonativeloader -noworkshop`) joining
it on the machine's LAN address. Both games ran on a hidden desktop, driven by the GMod MCP server of
`claude/recursing-banach-a83809` (not merged), the last two runs through a scratch driver that took screenshots of the
joined client 0, 4, 9 and 15 s after it was in (the Hotloader's notice comes 1 s after `InitPostEntity` and goes after
20 s) and then, with the host's `sv_allowcslua 1` for the moment, a client Lua probe.

| Run | The host's package | What the joining client showed |
|---|---|---|
| The MCP session's check 9 (2026-12-16) | 2026-12-07 | `mmdhl.install.notice_binary` at the top right; `[Model Hotloader / client] mmdhl.install.error.file_missing` five times in the console; four "datapack file entry has no data" files |
| The MCP session's check 10 (2026-12-17) | 2026-12-16 (`0.0.0-dev.20261217040340+6828d275`) | no Hotloader notice and no Hotloader line; the window's include error in the console |
| Run 1 (this session) | 2026-12-16 | no Hotloader notice in any shot; "The addon "nativeloader" is creating errors" at 0 s; the probe: `NativeLoaderRTXStart()` false, `mmdhl`, `AdvMat`, `BBS` and `RTXWater` nil, no `mmdhl_ragdoll`, `mmdhl_prop` or `weapon_mmdhl` class, no `mmdhl.properties` on the client |
| Run 2 (this session) | 2026-12-16, with this branch's window served by the host | nothing: no notice or toast in any shot, no line of the package in the console; the probe as in run 1, and the changed window had run to its end |

The host had `sv_allowcslua 1` from the PoC's saved settings in both of this session's runs; the result does not depend
on it (the gate reads the client's own data folder). Run 2 served the changed file from a temporary add-on on the host
whose client autorun sorts before the deployed one, so the deployed copy returned at its once-guard; the add-on was
removed afterwards. Evidence: this branch's worktree, `out/joinkey/` (the scratch driver, both runs' answers and
screenshots), and the main checkout's `out/gmod_mcp/sessions/` (each game's console log).

## The change

- `companion/nativeloader/lua/autorun/client/nativeloader_leftovers_popup.lua`: the translations are read by
  `loadPhrases()` on the first `L()`, which only the window's text calls, after the checks for a local game, Don't
  show this again and the server's removal.
- [`leftovers_popup_harness.lua`](../../tools/tests/leftovers_popup_harness.lua.md) records every `include`. A new
  scenario, `joined` (a player without the loader on another machine's listen server: no state, no journal, and an
  include of the translations fails as there); every scenario without a window includes nothing, every one with a
  window reads the translations once. The file as it was fails the new checks ("files included before the map:
  expected 0, got 1"); [`test_leftovers_popup.py`](../../tools/tests/test_leftovers_popup.py.md) runs `joined`.
- The window's own documentation said the companion's client autoruns do not run on another machine's server: they do
  when that server hosts with the RTX package.

## Left open

- **The window itself was not shown in a game** for this change (a local game without the loader, with the package's
  files left behind); the harness's window scenarios cover that path, translations included.
- **Files a host does not send to anyone.** The joiner's console named the package's four largest client Lua files
  (the companion's translations, the material editor's `cl_05_i18n.lua`, the motion importer's `sh_core.lua`, the
  bullet-break simulator's `cl_40_damage.lua`; 62-208 KB compressed, while files of 56 KB arrived:
  [RESEARCH.md](../RESEARCH.md#a-player-without-rtx-who-joins-a-game-hosted-with-rtx-2026-12-17-claude-report)). A
  player without the loader no longer runs them. Whether a player WITH RTX who joins a listen server hosted with RTX
  runs the host's copies (and loses those four) or their own through the RTX client module's verified catalog
  ([ADR 0336](../decisions/0336-rtx-packages-lua-and-debugging-in-multiplayer.md)) was not checked: it needs two RTX
  games at once and a second copy with the loader.
- **A player with the stand-alone Model Hotloader** who joins such a game: the host's copy of the Hotloader is the one
  that client runs, and it stands down without RTX, so that player may have no Hotloader there. Not checked.
- **If the Hotloader is ever let run without RTX again**, a player without the add-on's files who joins would get its
  notice as a raw key again: its phrases come from that client's own disk. Such a change should keep the notice off
  on a client that has no catalogue (`mmdhl/i18n.lua` finds `resource/localization/en/mmdhl.properties` missing).
- **The user's report of 2026-12-17** (relayed by the GMod MCP session): players should be able to use the Model
  Hotloader without the loader, and a player who subscribed to it found it gone with RTX off. What stands in the way
  today, read from the code and the decisions, not yet reproduced:
  - in a loader start without RTX the loader hides every add-on folder of the RTX package, the Hotloader's included:
    one part that needs Remix marks the whole combined package (`tools/package_workshop.py`, ADR 0013), and an archive
    holds one package (ADR 0391);
  - in a start without the loader every file of the package stands down (ADR 0395), and such a start loads none of
    the package's native code (ADR 0206);
  - the Hotloader's runtime (`mmdhl_runtime_win64.dll`) is deployed in `garrysmod/lua/bin`, and its module finds it
    only through the loader's `load_first` (in every start the loader runs, RTX or not); a package cannot place files
    in `bin/` ([PACKAGE_FORMAT.md](../PACKAGE_FORMAT.md)). Before ADR 0395 a start without the loader therefore said
    "its binary module is not installed, broken or modified";
  - the package's natives replace a player's own copies of the stand-alone Hotloader's natives in `garrysmod/lua/bin`
    while it is installed (the player's are kept in the loader's backup), and its `mmd_hotloader` folder has the same
    Lua paths as the stand-alone Workshop item (ADR 0026).
  Proposed as a session of its own: reproduce the report with and without the stand-alone item, then the user chooses
  how far the Hotloader goes without RTX (with the loader only, a loader change; or also without it, a change to its
  natives and to ADR 0206's rule).
- The PoC holds another session's test add-on, `garrysmod/addons/nl_local_origin` (2026-12-05), which prints
  `NL_LOCAL_ORIGIN_TOKEN` on every client; left as it is.
