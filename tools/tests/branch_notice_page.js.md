# branch_notice_page.js

Runs the page's half of the companion's notice for the x86-64 beta (the `PAGE` string of
`companion/nativeloader/lua/nativeloader/menu/branch_notice.lua`,
[ADR 0322](../../docs/decisions/0322-a-notice-for-players-on-the-x86-64-branch.md)) under Node against a small mocked
DOM of the game's main menu: the right-hand column as the x86-64 build of 2026-12-02 makes it (`.news` with the news
card `.news_item`, `.news_buttons` and the warning `.news_disclaimer`, `ng-hide` as `display: none` on an element or an
ancestor), the loader's diagnostics panel, `location.hash`, `gScope.InGame` and the menu's `lua.Run` bridge. The mocked
elements refuse `innerHTML`.

**What it does not measure.** No fonts, text layout or browser engine run here. Each element's size and position is a
number the mock assumes: the column's place follows the x86-64 build's `css/menu/Menu.css` at 1920x1080 (`.news` at
right 50px, top 75px; the news card 512x256; the warning 22px below the card), while the warning's 620px width and
244px height and the box's 340px are estimates from their lines (body 12px, "larger", 20px lines). The checks that the
box fits at 1080 and scrolls on a 900-line window are arithmetic on those numbers, not a measurement; only a
screenshot of the game's own page measures them (`nativeloader_branch_notice_preview`, in the script's `.md`). What it
does check exactly is the structure: where the box goes, the order of its parts, what it asks the menu Lua, and that
it leaves the game's elements alone.

Usage: `node branch_notice_page.js <path to branch_notice.lua>`. Checks that the box is placed directly below the
game's warning, as wide and in its font size, with the game's elements unchanged and in place, and with the title,
the introduction, the buttons and Hide before the steps; at the end of the news column without the warning (hidden or
absent); at the fixed place without the column; only on the home page and not over a game; that Hide removes it,
tells the menu Lua and is not undone by text sent before the menu Lua heard of it, and that the menu Lua's hide
removes it; one box and one timer per page, rebuilt with new text; the buttons in order and asking by name; a column
Angular built again (the box moves under the new warning) and a warning that shows after the box was placed in the
column; the diagnostics panel moved left of the box and back; scrolling on a short window; and that a failing page or
a missing bridge raises nothing. Prints `PASS below-warning`, `PASS news-column`, `PASS fixed-fallback`,
`PASS home-only`, `PASS hide`, `PASS reinstall`, `PASS buttons`, `PASS rebuilt-column`, `PASS diagnostics`,
`PASS short-window`, `PASS robust`; exits 1 on the first failure. Reads only the Lua file. Run by
[`test_branch_notice.py`](test_branch_notice.py.md).
