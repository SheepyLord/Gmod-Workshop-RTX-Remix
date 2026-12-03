# branch_notice.lua

[ADR 0322](../../../../../docs/decisions/0322-a-notice-for-players-on-the-x86-64-branch.md): the notice for players on
Garry's Mod's x86-64 beta. Garry's Mod is retiring that branch; RTX Remix for Garry's Mod runs on the Default Public
Version's 64-bit game from the loader release named by `FIRST_DEFAULT_BRANCH_LOADER` (1.0.4,
[ADR 0308](../../../../../docs/decisions/0308-the-loader-on-the-main-branches.md)). Loader 0.16.0 cannot update itself,
so its players must install that release by hand, once.

## What the player sees

On the main menu (the home page, not over a game), in the menu's right-hand column, directly under the game's own
warning about the x86-64 beta: a pale blue box with a blue frame, as wide as the game's warning and in its font size,
always open. Its title names RTX Remix for Garry's Mod, so it cannot be taken for the game's own text:

- **RTX Remix for Garry's Mod: moving to the Default Public Version**
- what is happening (the x86-64 beta is being retired; RTX Remix runs on the Default Public Version's 64-bit game with
  the new loader);
- right after it, so they are in view on a short window too: **Download the new loader (GitHub)**, which opens the
  project's latest release (`LATEST_URL`, `.../releases/latest`), and **Download in China (Baidu)** only when
  `MIRROR_CN` holds a `https://pan.baidu.com/` link; then **Hide until the next start**, a small link. There is no
  "don't show again": the step is needed before the branch goes, and the box comes back at every start until the
  player has switched;
- three numbered steps: download the new loader and put its files into `bin\win64`; in Steam, set Garry's Mod's Beta
  Participation to None; start the 64-bit game;
- that the installed loader keeps working on the x86-64 beta until Garry's Mod removes that beta, and that settings,
  add-ons and saves stay.

When the start's own loader is already that release or newer (`status.json`'s `loader_version`) and its second file,
`bin\win64\wsock32.dll`, is in place, the download step and buttons are left out and one line says there is nothing to
download. Windows Defender removed loader 1.0.4's `wsock32.dll` from many games; without it that loader runs on the
x86-64 beta only, so the box shows it the download step ([ADR 0324](../../../../../docs/decisions/0324-wsock32-forwards-and-winmm-starts-the-loader.md)).

Where the game's warning is not there (another build, a news list that did not load) the box goes to the end of the
game's news column (`.news`), and where that column is not shown either, to a fixed place at the top right where the
column would be (`right: 50px; top: 75px`, below the game's version bar). It never changes or covers the game's own
elements. When the box would meet the loader's diagnostics panel (`#native-loader-diagnostics`, bottom right), that
panel moves to the left of the box, and back when the box goes; where there is no room, the box stays above it. On a
window too short for the box it scrolls inside its own frame.

## When

All of these, decided once when the script runs:

- **The x86-64 beta's own game.** `BRANCH` is `"x86-64"` and the game's layout is the x86-64 beta's: the Lua engine in
  `bin/win64/lua_shared.dll`, none in `garrysmod/bin/win64/lua_shared.dll` (`file.Exists(..., "BASE_PATH")`, the test
  the RTX fixes' `cl_rtx.lua` uses to pick its binary). `BRANCH` alone is not enough: it says `"x86-64"` in the Default
  Public Version's 64-bit game too ([RESEARCH.md](../../../../../docs/RESEARCH.md)). Any other value, a missing global, a
  layout with both files or neither, or a check that raises: no notice.
- **The record names the first loader for the default version or a newer one.** The package's record of the latest
  release, `garrysmod/addons/nativeloader/resource/loader-release.json`, read from its deployed file (`BASE_PATH`, never
  a mounted add-on's alias, at most 1024 bytes) and checked as the update reminder checks it: exactly the two fields
  `version` and `url`, a semantic version without build metadata, and the URL of that very release. A missing,
  unreadable or invalid record, or a version before `FIRST_DEFAULT_BRANCH_LOADER` (a prerelease of it included): no
  notice. The record names the latest release once it is out (1.0.4 from 2026-12-03, then 1.0.5); before, it named
0.16.0 and nothing showed.
- **An RTX start's menu.** The RTX client module (`gmsv_nlrtxclient`) runs the companion's menu scripts once in the
  menu realm of an RTX start ([ADR 0133](../../../../../docs/decisions/0133-the-multiplayer-notice-in-the-companion.md)),
  with any installed loader, the released 0.16.0 included. Nothing here needs a newer loader's `status.json` fields.

Without all three the script registers no timer and calls nothing on the page; only its two console commands exist.

## Loader 1.0.4's reminder of 1.0.5 (ADR 0324)

Loader 1.0.5 changed only how `wsock32.dll` starts the loader, after Windows Defender took 1.0.4's for a trojan: the
user decided that a player of 1.0.4 need not take it. Loader 1.0.4's own main-menu reminder (its `mainmenu.js`, which
the package cannot change) shows whenever the package's record names a newer release. This script runs in every RTX
start's menu realm, on every branch, before that reminder reads its state (the RTX client module runs the menu scripts
while it loads, and the page asks for the module before it asks for the reminder's state). `NOT_NEEDED` names, for a
running loader, the releases it need not take: for `FIRST_DEFAULT_BRANCH_LOADER` (1.0.4), 1.0.5. When the record
names one of them for the running loader and `bin\win64\wsock32.dll` is in place, the script makes the choice the
reminder's **Don't remind me about 1.0.5** makes: it sets that reminder's cookie `nativeloader.loader-update-ignored`
to the record's version. A 1.0.4 without its `wsock32.dll` is reminded, as is loader 0.16.0; **Check for a loader
update** still offers 1.0.5 to whoever asks. The status command's last field says what the script did (`reminder ...`).

## How it runs

The page's half (`PAGE`, plain ES5 for both menu engines) is installed into the game's main-menu page through
`pnlMainMenu:Call`, as [`multiplayer_notice.lua`](multiplayer_notice.lua.md) does it: once at the start and every two
seconds after (a page that reloaded gets it again; a language chosen meanwhile shows), never while the page loads and
never while a game runs (`IsInGame()`); the script handed to the page is built again only when the language changed.
A missing `pnlMainMenu`, or one without `Call`, is waited for. On the page it keeps one box, checked every half
second: placed, moved under the warning of a column Angular built again, moved under the game's warning once it shows,
removed on any other page or over a game. The box is built with `textContent` only. Its buttons ask the menu Lua by
name (`NativeLoaderBranchNotice.Open("release")`, `"mirror"`, `"hide"`); the addresses are the script's own, never the
page's, each checked to be exactly `LATEST_URL` or the accepted Baidu link before `gui.OpenURL` (Steam's overlay, or
GMod's prompt before it opens the system browser). A failure on the page removes the box and raises nothing.

Hide is kept on both sides at the click: the page will not show the box again whatever text arrives, and the menu Lua,
once it hears of the click, stops its timer and tells the page once more. A translation that `string.format` refuses (a
stray `%`) shows that line in English, and the console says so once.

The text is in `TEXT` at the top, marked `N"..."`; its translations are in `companion/i18n/<language>.po`
(`tools/companion_i18n.py update`). The language follows the companion's saved `nativeloader_language`, else
`gmod_language`, as the other menu notices read them.

## At the release

The GitHub release is published first; then two edits, both in the package (every push of `main` publishes it, and
the record drives loader 0.16.0's own update window and this box, so a record bumped first would send both to a page
that does not exist yet):

- `companion/nativeloader/resource/loader-release.json`: `version` to the release (1.0.4 or later) and `url` to
  `https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/tag/v<version>`. The same record drives the update
  reminder; it must keep exactly these two fields, since loader 0.16.0 and the client reminder accept no third.
- `MIRROR_CN` in this file: the Baidu link, `https://pan.baidu.com/...`, or left empty for no second button.

## Console

- `nativeloader_branch_notice_status` prints whether the notice is shown (or hidden, or a preview) and why not (the
  branch or layout, the record's version), the first loader for the default version, the installed loader and whether
  a Baidu link is set.
- `nativeloader_branch_notice_preview` shows the notice in this start whatever the record says, for screenshots and
  tests before the release; still only in the x86-64 beta's own game, with the same buttons.

## Tests

[`tools/tests/test_branch_notice.py`](../../../../../tools/tests/test_branch_notice.py.md) runs this file in a mocked
menu realm ([`branch_notice_harness.lua`](../../../../../tools/tests/branch_notice_harness.lua.md)) and its page's half
against a mocked menu page ([`branch_notice_page.js`](../../../../../tools/tests/branch_notice_page.js.md)), and checks
the seven languages and the record.
