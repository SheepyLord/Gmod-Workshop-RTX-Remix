# branch_notice_page.js

Runs the page's half of the companion's notice for the x86-64 beta (the `PAGE` string of
`companion/nativeloader/lua/nativeloader/menu/branch_notice.lua`,
[ADR 0322](../../docs/decisions/0322-a-notice-for-players-on-the-x86-64-branch.md)) under Node against a small mocked
DOM of the game's main menu: the right-hand column as the x86-64 build of 2026-12-02 makes it (`.news` with the news
card `.news_item`, `.news_buttons` and the warning `.news_disclaimer`, `ng-hide` as `display: none` on an ancestor),
positions as the game's CSS gives them at 1920x1080, the loader's diagnostics panel, `location.hash`, `gScope.InGame`
and the menu's `lua.Run` bridge. The mocked elements refuse `innerHTML`.

Usage: `node branch_notice_page.js <path to branch_notice.lua>`. Checks that the box is placed directly below the
game's warning, as wide and in its font size, with the game's elements unchanged and in place; at the end of the news
column without the warning (hidden or absent); at the fixed place without the column; only on the home page and not
over a game; that Hide removes it and tells the menu Lua, and the menu Lua's off removes it; one box and one timer per
page, rebuilt with new text; the buttons in order and asking by name; the diagnostics panel moved left of the box and
back; scrolling on a short window; and that a failing page or a missing bridge raises nothing. Prints
`PASS below-warning`, `PASS news-column`, `PASS fixed-fallback`, `PASS home-only`, `PASS hide`, `PASS reinstall`,
`PASS buttons`, `PASS diagnostics`, `PASS short-window`, `PASS robust`; exits 1 on the first failure. Reads only the
Lua file. Run by [`test_branch_notice.py`](test_branch_notice.py.md).
