# A warning when Texture detail is below High (2026-12-18)

Claude, a side session of the coordinating session, on the branch `claude/goofy-jang-634107` (from `origin/main` at
`7f8bc117`). Decision: [ADR 0425](../decisions/0425-a-warning-when-texture-detail-is-below-high.md) (proposed).
Package only: the companion's menu script and its translations. Nothing merged, pushed or published.

## The brief

After the gm_poolrooms water report (grey, noisy, opaque RTX Water at Garry's Mod's Texture detail Medium; the tag
textures fixed with `TEXTUREFLAGS_NOLOD` on the unmerged branch `claude/practical-torvalds-c34449`), the coordinating
session asked for a warning in RTX starts when Texture detail is below High: in the RTX Remix tab of GMod's Problems
window (ADR 0335), one plain sentence on what breaks, where to change it (Lua cannot set `mat_picmip`), translated like
the tab's other lines; first check what GMod's own Problems window says and that ADR 0335's hidden warnings hide
nothing relevant; harness cases for -1, 0, 1 and 2; one PoC session at Medium with the tab captured and none at High.

## What GMod already says

Nothing. In the PoC's public build 27128702, `garrysmod/lua/menu/problems/problems.lua` checks every second for
`mat_hdr_level`, `mat_bumpmap`, `mat_specular`, `gmod_mcore_test`, `voice_fadeouttime`, `mat_viewportscale`, the screen
size, `cl_*speed` and the DirectX level, and once for HDR and three shader models; nothing in GMod's menu Lua or HTML
names `mat_picmip`, and its problem phrases have none about texture detail. ADR 0335 leaves out eight of those
warnings in RTX starts (the shaders, HDR, the DirectX level, specular reflections, bump mapping, multicore rendering):
none is about texture detail, and the one GMod check about the graphics settings it keeps, `mat_hdr_level`, is not
raised under RTX (`mat_hdr_level` is 2 there, RESEARCH). So nothing was hidden that mattered, and nothing told the
player. Details in [RESEARCH](../RESEARCH.md), "Texture detail in GMod's menu, and the game's words for it".

## What changes for the player

In an RTX start with Texture detail at Medium or Low (`mat_picmip` 1, or 2 and above):

- **The main menu's warning sign** (bottom right) counts one more, in GMod's yellow, and opens the Problems window on
  the RTX Remix tab (Lua errors still first).
- **The RTX Remix tab** starts with a group **Texture detail**: a red box, "Texture detail is set to Medium" (or Low),
  "Below High, the game loads its textures at a smaller size, so RTX materials and the PBR of maps no longer match
  them.", "Set Options > Video > Advanced... > Texture detail to High or Very High, then load the map again." and a
  **Dismiss** button of its own. The minimum specification and GMod's left-out warnings follow as before.
- **Dismiss** takes it off the count and leaves a grey box with the level, the dismissed note and **Show the warning
  again**. It is kept for the level (`dismissed:medium` or `dismissed:low` in the menu cookie
  `nativeloader.texture-detail-notice`): going lower warns again, coming back to a dismissed level does not.
- **A change applies within a second**: the script checks the setting every second, so raising it in the game's video
  options while the menu runs takes the count away and redraws an open tab; a console line says so.
- **In six languages**, with the option, its values and the menu path in the game's own words (GameUI and the main
  menu's files), so the player finds them: 材质细节 / 高 / 非常高 (zh-CN), 材質細節 / 高 / 很高 (zh-TW), テクスチャの詳細 / 高 / 最高 (ja),
  텍스처 세부 사항 / 높음 / 매우 높음 (ko), Détail de la texture / Élevée / Très élevée (fr), Детализация текстур / Высок. /
  Оч. высок. (ru).
- At High or Very High nothing changes. Without RTX the script never runs.

No button sets the option: Lua's `RunConsoleCommand` refuses `mat_picmip` in the client realm (the menu realm was not
tried), the value lives in a registry key every install shares, and a player on a small graphics card may lower it on
purpose. The warning says where it is instead.

## How it works

`companion/nativeloader/lua/nativeloader/menu/requirements.lua` (ADR 0335's script; its documentation
[requirements.lua.md](../../companion/nativeloader/lua/nativeloader/menu/requirements.lua.md)):

- `textureLevel()` reads `GetConVarNumber("mat_picmip")` (in a protected call), cut towards zero as the engine's whole
  number; unreadable counts as High. `textureState()` gives the level, the verdict and whether it is dismissed.
- The warning sign's wrapper adds `warnings()`, the number of the tab's warnings that are on (the minimum
  specification's and this one), and `OpenProblemsPanel`'s wrapper switches to the tab while any is on.
- `layout()` draws the Texture detail group first while it is below High and places its button; `addTab()` makes two
  buttons (the minimum specification's first, as before) and gives its view a `Refresh` (count, content, icon).
- The timer `NativeLoaderTextureDetail` (1 s) compares the level with the last one and, on a change, prints
  `texture detail mat_picmip <n> (<name>), <state>` and refreshes the last window's view or the count.
- Console: `nativeloader_requirements` adds the Texture detail and what GMod's own Problems tab lists by id;
  `nativeloader_requirements_open gmod` opens GMod's own Problems tab; `nativeloader_requirements_reset` clears both
  dismissals.

The five new texts are in `companion/i18n/nativeloader.pot` and the six `.po` files; `companion_i18n.py update` also
moved `requirements.lua`'s own `#:` references there. It also refreshed stale references of other files in the add-on
catalogs (`companion/i18n/addons`), which were put back as `main` has them.

## Tests

- **LuaJIT** ([test_requirements_notice.py](../../tools/tests/test_requirements_notice.py.md), now 14 tests; the
  harness's new scenario `texture_detail`): -1, 0, 1, 2 and 3, each a start (verdict, count, severity, the start line,
  GMod's own problems, the tab the warning sign opens, the icon, the group's text and order, the button); Dismiss at
  Medium and the next start; Low, High and Medium again through the one-second timer with the open tab redrawn; no
  line without a change; Show the warning again and the reset command; `open gmod`; both warnings at once with their
  buttons in order and their own Dismiss; the translation; a preview's sample beside it; an unreadable value. Six
  mutations each fail it: High counted as below, the warning not counted, no one-second check, the window not switched,
  no Show the warning again, Low shown as Medium. ADR 0335's nine scenarios pass unchanged.
- **Translations**: `tools\companion_i18n.py check` passes, 1042 texts in each of the six languages (5 new).
- **Gate** on the commit `45491e0c`: `tools\test.ps1 -Config Release` in this worktree (with `NL_FIXES_CLONE` set):
  repo conventions OK; Python `tools\gmapack` 29 (1 skipped), `tools\gmod_mcp` 105, `tools\steam` 40 (1 skipped),
  `tools` 2,957 (14 skipped) with one error, `test_poc_parity`'s round trip, which stops below 20 GiB free on the
  repository's drive ("11 GiB is free": other sessions' work had filled H: during the run); run alone again from
  `tools` at 21.7 GiB free, 6 of 6 passed. CTest here: 59 of 64, the five failures this long `.claude\worktrees\...`
  path causes (`remove_all: The directory is not empty` under the tests' scratch, and the loader update tests timing
  out); in a short-path checkout of the same commit (`<repo>\out\worktrees\tdg`, made without the LFS files, removed
  afterwards) `tools\build.ps1 -Config Release`: 64 of 64 passed.

## In the PoC

The PoC on the public build 27128702 (refreshed that morning), its loader 1.1.0 kept; `native-loader\config.json`
pointed at a package built from this branch with `tools\build_package.py` and a copy of `tools/workshop.json` with
four parts (runtime, reshade, fixes, load-accelerator: `0.0.0-dev.20261218202046+968b2bf8`, 1,169 files). A scratch
driver (`out/texdetail/texdetail_session.py` in this worktree) held the shared `out\r10\poc.lock`, kept and put back
`config.json`, `cfg/client.vdf`, `cfg/server.vdf` and the companion's `language.txt`, and ran three RTX starts on a
hidden desktop with `poc_session.py run --addons --workshop --map gm_construct --width 1920 --height 1080 --menu-shot
--extra=+mat_picmip --extra=<n> --before-quit-console "mat_picmip -1"` and menu console commands (`hideconsole` first).
Each quit normally (exit 0), logged `menu scripts 11` and no menu error before its map.

| Run | Texture detail | What it showed |
|---|---|---|
| `medium` | Medium (`+mat_picmip 1`) | The start line: `texture detail mat_picmip 1 (Medium), warning on the warning sign` and `GMod's problems: none` (later `104604709vs3653480117, menu_cleanupgmas`: an add-on conflict and unused add-on files). The warning sign at 3, yellow. `nativeloader_requirements_open problems` (as the sign opens it): the RTX Remix tab with the warning icon, Texture detail first, the red box with the level, both sentences and Dismiss. `open gmod`: GMod's Problems tab with only its Addons group, nothing about texture detail. The quit's `mat_picmip -1` was seen by the one-second check: `texture detail mat_picmip -1 (Very High), no warning` |
| `high` | High (`+mat_picmip 0`) | `texture detail mat_picmip 0 (High), no warning`; the warning sign at 2, grey (GMod's own two); `open problems`: GMod's Problems tab; the RTX Remix tab with the monitor icon and no Texture detail group |
| `low-ja` | Low (`+mat_picmip 2`), the companion's saved language `ja` | `texture detail mat_picmip 2 (Low), warning on the warning sign`; `open problems`: the RTX Remix tab in Japanese, テクスチャの詳細 first: テクスチャの詳細が「低」になっています, both sentences with the game's menu names (「設定」>「ビデオ」>「詳細...」>「テクスチャの詳細」, 「高」, 「最高」) and 非表示にする |

The menu read the command line's value at its start. The shared registry value (`mat_picmip` in
`HKCU\Software\Valve\Source\garrysmod\Settings`) read 4294967295 (-1) before the runs and after each. The four
captures side by side: `out/texdetail/texture-detail-warning-poc.jpg` in this worktree (the runs' files under
`out/texdetail/poc2/poc/<run>/`).

### Found on the way: menu errors from an empty language file (pre-existing, not fixed here)

A first pass of the same three runs (`out/texdetail/poc`) showed the warning sign at 19 at Medium, GMod's "Something
is creating script errors" notice and the window opening on Lua errors: 37 menu errors at Medium and 78 at High,
`[MENU ERROR] File:Read() - Invalid requested size 0` from `loading_status.lua`, `pbr_note.lua` and
`requirements.lua`.

- The PoC's `garrysmod/data/nativeloader_companion/language.txt` was 0 bytes (written 2026-12-14). The companion's
  client realm copies the player's `nativeloader_language` there for the menu when it changes
  (`nativeloader/i18n.lua`, `remember()`), and writes "" when the player goes back to Automatic.
- On the public build GMod's `file.Read` (`lua/includes/extensions/file.lua:10`, `f:Read(f:Size())`) of a 0-byte file
  logs that error and returns: each of the nine menu scripts that read the file for their language (`branch_notice`,
  `disk_space`, `loader_update`, `loading_status`, `multiplayer_notice`, `niknaks_note`, `pbr_note`, `requirements`,
  `unsubscribed_notice`) logs one at each text it translates, and each counts on the warning sign.
- In the Japanese run the client realm rewrote "ja" to "" at the map's load (the PoC's companion language is
  Automatic), and the load overlay logged 48 more during the load.
- So a player who once chose a companion language and went back to Automatic gets these errors at every RTX start on
  the public build, and the Texture detail warning's window opens on Lua errors first, as GMod orders it. A fix: read
  the file only when `file.Size` says it is not empty, and have `remember()` delete the file instead of writing "".
  The clean runs above started without the file, as a player who never chose a language does.
- That first pass's package also lacked the load accelerator's part (`includes\modules\nlfsaccel.lua` not found from
  `load_accel.lua`); the second package has it.

## Not done, not tested

- The empty language file's errors above: a separate fix for the nine menu scripts and `i18n.lua`.
- Dismiss and Show the warning again in the game (the harness clicks them; no console command does), and a change made
  in the game's Options dialog while the menu runs (in the game only the quit's console change was seen).
- The menu realm's `RunConsoleCommand` with `mat_picmip` (no button was wanted).
- A real player's game, the field install, the dev branch's copy (no native code changed), a 4K screen in the game,
  the languages other than English and Japanese in the game.
- `AGENTS.md`'s status and "latest is" lines are left to the coordinating session.

## For the merge

- **ADR number** 0425; 0424 is left for the Poolrooms fix's ADR, numbered 0423 on `claude/practical-torvalds-c34449`,
  which must move off 0423 at its merge.
- **Shared docs**, additive: CHANGELOG (a section at the top of Unreleased), ROADMAP (top paragraph), the decisions
  index (row after 0423), the handover index (top entry), RESEARCH (a section at the end), TESTING (a section after
  ADR 0335's). The Poolrooms branch adds at the same places: keep both sides.
- **Catalogs**: a conflict in a `.po` file: take either side, run `python tools\companion_i18n.py update`, then check
  that the five translations of this commit are still there (`companion_i18n.py check` passes with 1042 texts).
- **Publishing**: the fixes part carries the companion, so merging into `main` uploads the Workshop item.
