# 0322. A notice for players on the x86-64 branch

- **Status** Accepted 2026-12-02: the user's request, with its placement ("our warning goes below it, [...]", quoted
  below), their "Looks right" on the English text and step 3, and their "Yes, go ahead" to the release in the lead's
  session.
- **Scope** The RTX package's companion: one menu script, its seven languages and the record of the latest loader
  release it reads. No loader change.

## Context

The user, 2026-12-02: "2. The workshop package, create a similar notification for users if they are in x86-64 branch,
like the official one's x86-64 deprecation, ask user to download the new loader, switch to the main branch and launch
64 bit gmod. (In addition to the existing update notification) Update package's record on the most recent loader
version. (Note the old 0.16 loader must still work on x86-64 branch)"

And, with a screenshot of the x86-64 build's main menu: "Additional context, here is the current warning displayed in
the main menu in x86-64 branch, our warning goes below it, and with continent button for user to open page to download
the new loader. (Both GitHub latest release link (as the main one) and Baidu link (for China), I will manually upload
the file hosted in the Baidu link)" ("continent" for "convenient").

Garry's Mod's x86-64 build of 2026-12-02 shows, under its news card in the main menu's right-hand column, a box saying
the x86-64 beta "is obsolete for Windows users" and "will eventually be removed" (`garrysmod/html/template/main.html`,
`.news_disclaimer`, shown when `UpdateNewsList`'s third argument, `system.IsWindows()`, is true). The loader runs on
the Default Public Version's 64-bit game from the next release, 1.0.4
([ADR 0308](0308-the-loader-on-the-main-branches.md)). The released loader, 0.16.0, runs only on the x86-64 beta and
cannot update itself: its players must install the new release by hand, once. The package already shows a loader
update reminder from its record of the latest release, `companion/nativeloader/resource/loader-release.json`
([ADR 0115](0115-released-loader-record-and-reminders.md)).

## Decision

1. **Where.** A box in the main menu's right-hand column, directly under the game's warning, always open, as wide as
   the warning and in its font size: a pale blue box with a blue frame and a title naming RTX Remix for Garry's Mod, so
   that it reads as ours. It is drawn by the game's own menu page, from a script the companion installs through
   `pnlMainMenu:Call`, as the multiplayer notice does ([ADR 0133](0133-the-multiplayer-notice-in-the-companion.md)); so
   it scrolls, scales and lays out with the game's column at any resolution. Without the game's warning it goes to the
   end of the news column; without the column, to the fixed place where the column would be. It never changes or
   covers the game's own elements; when it would meet the loader's diagnostics panel, that panel moves to its left.
   Only on the home page, not over a game; the menu Lua does nothing while a game runs.
2. **What.** The x86-64 beta is being retired; RTX Remix runs on the Default Public Version's 64-bit game with the new
   loader. Then, so they are in view on a short window too, the buttons and Hide: the main button opens the project's
   latest release on GitHub (`.../releases/latest`, as the user asked: "GitHub latest release link (as the main
   one)"); a second one opens a Baidu link for players in China, only when the script's `MIRROR_CN` holds a
   `https://pan.baidu.com/` link. Then three steps (download the loader and put its files into `bin\win64`; in Steam,
   set Beta Participation to None; start the 64-bit game), and that the installed loader keeps working on the x86-64
   beta until Garry's Mod removes that beta, and settings, add-ons and saves stay. No date. A start whose own loader is
   already that release or newer gets no download step and no buttons. Seven languages. The user confirmed the
   English text, step 3's wording included ("Looks right", 2026-12-02).
3. **Who.** Only in the x86-64 beta's own game: `BRANCH` is "x86-64" and the game's layout is that beta's
   (`bin/win64/lua_shared.dll` and no `garrysmod/bin/win64/lua_shared.dll`, the test the RTX fixes' Lua uses to pick its
   binary). `BRANCH` alone says "x86-64" in the Default Public Version's 64-bit game too. Anything unexpected shows
   nothing and raises nothing. The notice does not depend on the game's own warning being there.
4. **When.** Only when the package's record names the first loader for the default version (`FIRST_DEFAULT_BRANCH_LOADER`,
   1.0.4) or a newer one. The record stays at 0.16.0 until that release exists, so a package published before it shows
   nothing new; the notice ships with the record's change at the release.
5. **The record keeps its two fields.** Loader 0.16.0's reader (`loader/proxy/loader_release.cpp`) and the client
   reminder (`autorun/client/nativeloader.lua`) accept the record only with exactly `version` and `url`; a third field
   would switch their update reminder off. The Baidu link is therefore a constant of the notice's script, not a field
   of the record.
6. **Hide.** "Hide until the next start" only, kept on both sides at the click; the periodic work then stops. No "don't
   show again": the step is needed before the branch goes, and a player who has switched no longer sees it.
7. **Any loader.** The notice is menu Lua and page script of the package, run by the RTX client module in an RTX start
   with any installed loader; nothing native, nothing from a newer loader's `status.json`. The existing update reminder
   stays as it is and shows beside it.

## Consequences

- At the release the GitHub release is published first, and the record (version and URL) is bumped after it, with
  `MIRROR_CN` when the user has the Baidu link. The record drives loader 0.16.0's own update window and this box, and
  every push of `main` publishes the package ([ADR 0019](0019-agents-push-main-and-update-workshop.md)): a record
  bumped first would send both to a page that does not exist yet.
- Loader 0.16.0's own update window has its text in the 0.16.0 binary and still says to replace `bin\win64\winmm.dll`
  only. That keeps working on the x86-64 beta, so the release page must cover both cases: the new `winmm.dll` alone on
  the x86-64 beta, and the files the Default Public Version's game needs ([ADR 0308](0308-the-loader-on-the-main-branches.md)).
- The main button opens `releases/latest`, which is the newest release GitHub marks as latest, not necessarily the
  record's version; the record only decides whether the box shows.
- Before the release the box can be seen with the console command `nativeloader_branch_notice_preview` in the main
  menu of an RTX start in the x86-64 beta's game, with the record unchanged.
- On the x86-64 beta with loader 0.16.0 a player then sees the loader's own update reminder (a window, once per start
  until "Don't remind me about 1.0.4") and this box (at every start); with 1.0.4 on the x86-64 beta, the box without the
  download step. On the Default Public Version's 64-bit game: loader 0.16.0 does not start there (no RTX, no package
  menu scripts), and 1.0.4 shows no box.
- The steps' Steam wording ("Properties, then Betas", "Beta Participation", "None") follows Steam's English client;
  the six translations' Steam labels are best effort; the text is one place to change.
- Not seen in a game: the placement is built against the x86-64 build's menu files and checked under Node.
- [Script](../../companion/nativeloader/lua/nativeloader/menu/branch_notice.lua.md) ·
  [Tests](../../tools/tests/test_branch_notice.py.md)

## Alternatives considered

- **A small bar at the top right that opens a box on a click**, like the game's own version bar: the user asked for the
  box under the game's warning, always open.
- **Derma panels over the page** (the PBR note's way): they do not follow the game's column, which the page lays out
  from its own content, and would need guessing its height.
- **A `mirror_cn` field in `loader-release.json`**: it turns off loader 0.16.0's update reminder (point 5).
- **Deciding by `BRANCH`**: it nags players who have already switched (point 3).
