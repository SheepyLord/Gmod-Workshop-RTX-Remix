# Texture detail raised to High for an RTX session, and a warning where it is not (2026-12-18)

Claude, a side session of the coordinating session, on the branch `claude/goofy-jang-634107` (from `origin/main` at
`7f8bc117`). Decision: [ADR 0425](../decisions/0425-texture-detail-raised-to-high-for-an-rtx-session.md).
Package only: the companion's menu script, its translations and its LuaJIT harness. Merged into `main` and
published on 2026-12-18 on the user's "Merge and publish", with RTX Water's tag fix, whose decision became
[ADR 0426](../decisions/0426-tag-textures-keep-their-hash-at-every-texture-detail.md) (not 0424, as "For the merge"
below expected: `main` took 0424 first).

## The brief

After the gm_poolrooms water report (grey, noisy, opaque RTX Water at Garry's Mod's Texture detail Medium; the tag
textures fixed with `TEXTUREFLAGS_NOLOD` on the unmerged branch `claude/practical-torvalds-c34449`), the coordinating
session asked for a warning in RTX starts when Texture detail is below High: in the RTX Remix tab of GMod's Problems
window (ADR 0335), one plain sentence on what breaks, where to change it, translated like the tab's other lines; first
check what GMod's own Problems window says and that ADR 0335's hidden warnings hide nothing relevant; harness cases for
-1, 0, 1 and 2; one PoC session at Medium with the tab captured and none at High.

Later the same day it relayed the user's answer, "Only when below High", to the question whether RTX starts should
raise Texture detail themselves: in an RTX start, `mat_picmip` above 0 is set to High (0) for the session only, Very
High and High are left alone, the saved setting stays as it was (find out whether the game saves the convar at its
quit), a change the player makes in Options during the session is their choice (not raised again, not overwritten).
It suggested native code (the engine guard through `VEngineCvar007` and `FindVar`), since client Lua's
`RunConsoleCommand` refuses `mat_picmip`. The tab says in one line that it raised the setting, in its six languages,
and keeps a warning only where it could not; in the PoC, the change must take effect without a restart (a game
texture's `ITexture:Width()` after a map loads) and the registry value must be the same before and after; checked on
the copies of the x86-64, public and dev builds.

## What GMod already says

Nothing. In the PoC's public build 27128702, `garrysmod/lua/menu/problems/problems.lua` checks every second for
`mat_hdr_level`, `mat_bumpmap`, `mat_specular`, `gmod_mcore_test`, `voice_fadeouttime`, `mat_viewportscale`, the screen
size, `cl_*speed` and the DirectX level, and once for HDR and three shader models; nothing in GMod's menu Lua or HTML
names `mat_picmip`, and its problem phrases have none about texture detail. ADR 0335 leaves out eight of those
warnings in RTX starts (the shaders, HDR, the DirectX level, specular reflections, bump mapping, multicore rendering):
none is about texture detail, and the one GMod check about the graphics settings it keeps, `mat_hdr_level`, is not
raised under RTX (`mat_hdr_level` is 2 there, RESEARCH). So nothing was hidden that mattered, and nothing told the
player.

## Who may set Texture detail, and where the game keeps it

Details and file references in [RESEARCH](../RESEARCH.md), "Texture detail in GMod's menu, and the game's words for it".

- **The menu realm may set it.** Client Lua's `RunConsoleCommand` refuses `mat_picmip` (the list in `client.dll`), but
  the menu realm, where the companion's menu scripts run, checks its own list (`menusystem.dll`, `IsConCommandBlocked`),
  which leaves it out on all three builds; GMod's own menu uses `RunConsoleCommand` for its Quick fixes.
- **Only `mat_savechanges` saves it.** Three vanilla PoC starts (`-nonativeloader`), the registry value polled four
  times a second, the key put back afterwards: `+mat_picmip 1` on the command line, `mat_picmip 0` typed in the
  console and the normal quit never wrote `HKCU\Software\Valve\Source\garrysmod\Settings` `mat_picmip`; a
  `mat_picmip 1` followed by `mat_savechanges` (what the video options run on Apply) wrote it at once, and the next
  start read 1. `config.cfg` holds no `mat_picmip`.

So a raise is a console command for the session and nothing at the quit: the game never saves a value it was not told
to save. **No native code**: the premise that Lua cannot set the convar holds for client Lua only, and a native route
would need the two engine lines' different console-variable interfaces (`VEngineCvar004` on the public and dev builds,
`VEngineCvar007` on x86-64) and a rebuild of the engine guard for both; the raise lives in the menu script that shows
the tab.

## What changes for the player

- **Saved below High** (Medium, Low): at an RTX start's main menu the companion's menu script sets `mat_picmip 0`. Every
  map of the session loads its textures at full size; the saved setting stays as it was, so a start without RTX keeps
  it and the next RTX start raises it again. The RTX Remix tab starts with a group **Texture detail** and one green
  line: "RTX Remix set Texture detail to High for this session; your saved setting is unchanged." Nothing is counted on
  the warning sign.
- **Very High or High**: nothing happens and the tab has no Texture detail group.
- **The player lowers it again during the session** (Options or the console): their choice, never undone in that
  session; their latest level below High is kept for later starts (`nativeloader.texture-detail-kept`), which then do
  not raise it while the game starts at that level (back at High or above keeps nothing). The tab warns, as when a
  raise fails.
- **The warning** (a failed raise, the player's own lower level): the main menu's warning sign counts one more, in
  GMod's yellow, and opens the Problems window on the RTX Remix tab (Lua errors still first); the tab's Texture detail
  group is a red box, "Texture detail is set to Medium" (or Low), "Below High, the game loads its textures at a smaller
  size, so RTX materials and the PBR of maps no longer match them.", "Set Options > Video > Advanced... > Texture
  detail to High or Very High, then load the map again." and a **Dismiss** of its own (kept for the level:
  `dismissed:medium` or `dismissed:low`), then a grey box with **Show the warning again**.
- **Applying the video options** during an RTX session saves what the dialog shows, High included: a save the player
  made, which the next start reads.
- **In six languages**, with the option, its values and the menu path in the game's own words (GameUI and the main
  menu's files): 材质细节 / 高 / 非常高 (zh-CN), 材質細節 / 高 / 很高 (zh-TW), テクスチャの詳細 / 高 / 最高 (ja), 텍스처 세부 사항 / 높음 /
  매우 높음 (ko), Détail de la texture / Élevée / Très élevée (fr), Детализация текстур / Высок. / Оч. высок. (ru).
- Without RTX the script never runs.

## How it works

`companion/nativeloader/lua/nativeloader/menu/requirements.lua` (ADR 0335's script; its documentation
[requirements.lua.md](../../companion/nativeloader/lua/nativeloader/menu/requirements.lua.md)):

- `raiseTextureDetail()` runs at the script's start, before the warning sign is wrapped and counted: `textureLevel()`
  (`GetConVarNumber("mat_picmip")` in a protected call, cut towards zero as the engine's whole number; unreadable counts
  as High) above 0 records `{ from, name }` and, unless that level is kept, sends `RunConsoleCommand("mat_picmip",
  "0")` once.
- `noteRaise(level)`, called by `textureState()`, moves the raise from under way to applied (the game at High or above),
  failed (not there after `RAISE_WAIT`, 3 s, or no `RunConsoleCommand`) or changed (a level other than High after it;
  below High it is kept in the cookie). `textureState()` says "ok" while the raise is under way or held, "below"
  otherwise, with the dismissal for the level's name.
- The warning sign's wrapper adds `warnings()`, the number of the tab's warnings that are on (the minimum
  specification's and this one), and `OpenProblemsPanel`'s wrapper switches to the tab while any is on.
- `layout()` draws the Texture detail group first: the green line while held, or the warning with its button below
  High; `addTab()` makes two buttons (the minimum specification's first, as before) and gives its view a `Refresh`.
- The timer `NativeLoaderTextureDetail` (1 s) compares the level and the raise's state with the last ones and, on a
  change, prints `texture detail mat_picmip <n> (<name>), <what this start did>, <warning state>` and refreshes the
  last window's view or the count.
- Console: `nativeloader_requirements` adds the Texture detail and what GMod's own Problems tab lists by id;
  `nativeloader_requirements_open gmod` opens GMod's own Problems tab; `nativeloader_requirements_reset` clears both
  dismissals and the kept level.

The six new texts are in `companion/i18n/nativeloader.pot` and the six `.po` files; `companion_i18n.py update` also
moved `requirements.lua`'s own `#:` references there. It also refreshed stale references of other files in the add-on
catalogs (`companion/i18n/addons`), which were put back as `main` has them.

## Tests

- **LuaJIT** ([test_requirements_notice.py](../../tools/tests/test_requirements_notice.py.md), 14 tests; the harness's
  scenario `texture_detail`, with mocks of `GetConVarNumber`, the menu realm's `RunConsoleCommand` and `SysTime`): -1,
  0, 1, 2 and 3, each a start; a raise held for a frame; one never run (failed after 3 s, then the warning, Dismiss,
  Show the warning again); no `RunConsoleCommand`; the player's own Low after the raise (no second command, kept, the
  open tab redrawn, no line without a change), the next start with it kept, another level, the reset command; Very
  High after the raise, then Medium (kept) and High again (nothing kept, the next start raises); both warnings at once;
  the translated warning and line; `open gmod`; a preview's sample; an unreadable value. Ten mutations each fail it:
  High raised too, raised to Very High, the kept level ignored, a raise under way counted, a failure never seen, the
  player's level not kept, a change of the raise unseen, no raise at all, the kept level never emptied, Very High not
  taken as the player's change.
  ADR 0335's nine scenarios pass unchanged.
- **Translations**: `tools\companion_i18n.py check` passes, 1043 texts in each of the six languages (6 new).
- **Gate** on `d4cc767d`: `tools\test.ps1 -Config Release -SkipNative` in this worktree (with `NL_FIXES_CLONE` set):
  repo conventions OK; Python `tools\gmapack` 29 (1 skipped), `tools\gmod_mcp` 105, `tools\steam` 40 (1 skipped),
  `tools` 2,957 (14 skipped); "All checks passed." No C++ changed on this branch; on its first commit `45491e0c` CTest
  passed 64 of 64 in a short-path checkout (`<repo>\out\worktrees\tdg`, made without the LFS files, removed
  afterwards), since this long `.claude\worktrees\...` path fails five tests' scratch paths here (`remove_all: The
  directory is not empty`, and the loader update tests timing out). That commit's full gate here also had
  `test_poc_parity` stop once on the repository drive's free space (11 GiB, 20 kept spare); it passed alone at 21.7
  GiB, and in the gate on `d4cc767d`.

## In the test installs

Each run held the shared `out\r10\poc.lock`, ran on a hidden desktop with `tools\poc_session.py run --addons
--workshop --map gm_construct --width 1920 --height 1080 --menu-shot --extra=+mat_picmip --extra=1` and menu console
commands, kept and put back the install's `native-loader\config.json`, `cfg/client.vdf`, `cfg/server.vdf` and the
companion's `language.txt`, and compared the shared registry key before and after (scratch drivers in this worktree's
`out/texdetail`). The packages were built with `tools\build_package.py` from a copy of `tools/workshop.json` with four
parts (runtime, reshade, fixes, load-accelerator). A client probe read gm_construct's material names from its BSP
(lump 43) and compared each `$basetexture`'s `ITexture:Width()` with `GetMappingWidth()`.

| Install | Package | What it showed |
|---|---|---|
| PoC, public build 27128702 (loader 1.1.0 kept) | the raise, `0.0.0-dev.20261218210335+dcd401a8` | `texture detail mat_picmip 0 (High), raised from 1 (Medium) for this session, no warning`; the tab's green line first, the monitor icon, nothing counted; the warning sign opened GMod's Problems tab; in the map `mat_picmip 0` and all 204 base textures whole (`gm_construct/construct_concrete_ground` 2048x2048 of 2048x2048) |
| PoC, public build 27128702 | control without the raise, `0.0.0-dev.20261218202046+968b2bf8` | `mat_picmip 1` in the map and 203 of 204 base textures at half size (1024x1024 of 2048x2048) |
| dev branch's copy, build 27327625 (loader installed from this worktree, uninstalled afterwards) | the raise | the same start line, all 204 whole; the uninstall verified 2,861 files against its depot manifests, none missing or changed |
| x86-64 branch's copy (made 2026-12-02) | the raise | the same start line, all 204 whole; the uninstall verified 2,878 files, none missing or changed (one user config file differs, as before) |

Every start quit normally (exit 0), logged `menu scripts 11` and no menu error; the registry value read 4294967295
(-1) before and after. The tab with the green line: `out/texdetail/raise-poc/poc/raise/menu-3.png` in this worktree.
These packages were built before the last refinement, the kept level following the player's latest choice in a
session; no run changed the level during a session, so that path is the harness's alone.

### The warning, from the first build

The first build only warned (no raise); its runs in the PoC (`out/texdetail/poc2`) show the warning as it still looks
when a raise fails or the player lowers the level: at Medium the warning sign at 3 in yellow (GMod's add-on conflict
and unused add-on files, and the warning) opening the RTX Remix tab with Texture detail first, the red box with the
level, both sentences and Dismiss; GMod's own Problems tab with only its Addons group; at High no group and the sign at
2 in grey; at Low in Japanese テクスチャの詳細が「低」になっています, both sentences with the game's menu names (「設定」>「ビデオ」>
「詳細...」>「テクスチャの詳細」, 「高」, 「最高」) and 非表示にする. The four captures side by side:
`out/texdetail/texture-detail-warning-poc.jpg` in this worktree.

### Found on the way: menu errors from an empty language file (pre-existing, not fixed here)

A first pass of the first build's runs (`out/texdetail/poc`) showed the warning sign at 19 at Medium, GMod's
"Something is creating script errors" notice and the window opening on Lua errors: 37 menu errors at Medium and 78 at
High, `[MENU ERROR] File:Read() - Invalid requested size 0` from `loading_status.lua`, `pbr_note.lua` and
`requirements.lua`.

- The PoC's `garrysmod/data/nativeloader_companion/language.txt` was 0 bytes (written 2026-12-14). The companion's
  client realm copies the player's `nativeloader_language` there for the menu when it changes
  (`nativeloader/i18n.lua`, `remember()`), and writes "" when the player goes back to Automatic.
- On the public build GMod's `file.Read` (`lua/includes/extensions/file.lua:10`, `f:Read(f:Size())`) of a 0-byte file
  logs that error and returns: each of the nine menu scripts that read the file for their language (`branch_notice`,
  `disk_space`, `loader_update`, `loading_status`, `multiplayer_notice`, `niknaks_note`, `pbr_note`, `requirements`,
  `unsubscribed_notice`) logs one at each text it translates, and each counts on the warning sign.
- In a Japanese run the client realm rewrote "ja" to "" at the map's load (the PoC's companion language is Automatic),
  and the load overlay logged 48 more during the load.
- So a player who once chose a companion language and went back to Automatic gets these errors at every RTX start on
  the public build, and a Texture detail warning's window opens on Lua errors first, as GMod orders it. A fix: read
  the file only when `file.Size` says it is not empty, and have `remember()` delete the file instead of writing "";
  proposed as its own task. The later runs started without the file, as a player who never chose a language does.
- That first pass's package also lacked the load accelerator's part (`includes\modules\nlfsaccel.lua` not found from
  `load_accel.lua`); the later packages have it.

## Not done, not tested

- The empty language file's errors above: a separate fix for the nine menu scripts and `i18n.lua`.
- In the game: a failed raise (nothing makes the menu's command fail), the player lowering it in Options during the
  session and the kept level at the next start, Dismiss and Show the warning again (the harness covers each).
- The field install, a 4K screen in the game, the languages other than English and Japanese in the game, a real
  player's game.
- `AGENTS.md`'s status and "latest is" lines are left to the coordinating session.

## For the merge

- **ADR number** 0425; 0424 is left for the Poolrooms fix's ADR, numbered 0423 on `claude/practical-torvalds-c34449`,
  which must move off 0423 at its merge. The ADR's file name changed with its title on this branch.
- **Shared docs**, additive: CHANGELOG (a section at the top of Unreleased), ROADMAP (top paragraph), the decisions
  index (row after 0423), the handover index (top entry), RESEARCH (a section at the end), TESTING (a section after
  ADR 0335's). The Poolrooms branch adds at the same places: keep both sides.
- **Catalogs**: a conflict in a `.po` file: take either side, run `python tools\companion_i18n.py update`, then check
  that the six translations of this branch are still there (`companion_i18n.py check` passes with 1043 texts).
- **Publishing**: the fixes part carries the companion, so merging into `main` uploads the Workshop item; ADR 0399 asks
  for a start on the dev branch's copy before an upload (done here on this branch's package).
- **Gate**: green on `d4cc767d` (the Tests section).
