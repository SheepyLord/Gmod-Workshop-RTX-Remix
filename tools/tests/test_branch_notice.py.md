# test_branch_notice.py

[ADR 0322](../../docs/decisions/0322-a-notice-for-players-on-the-x86-64-branch.md): unit tests of the companion's notice
for players on the x86-64 beta, `companion/nativeloader/lua/nativeloader/menu/branch_notice.lua`.

- `BranchNoticeMenuTests` runs [`branch_notice_harness.lua`](branch_notice_harness.lua.md) under LuaJIT, one scenario
  per test (skipped without LuaJIT):
  - shown with the record at 1.0.4 on the x86-64 beta's layout, and with a newer record (1.2.0, 1.0.10, 10.0.0);
  - shown with the record this repository ships (it names 1.0.4 since that loader's release on 2026-12-03; while it
    named 0.16.0 the notice stayed off);
  - never with an older record, on another branch or an unexpected `BRANCH` value, in the
    default version's 64-bit game (its `BRANCH` also says "x86-64"), with a missing or invalid record, or outside the
    menu realm;
  - the main button opens the latest release, and the Baidu button shows only with a Baidu link;
  - no download step for a loader that already runs there, with its `wsock32.dll` in place (without it, the step);
  - a whole loader 1.0.4 is not reminded of 1.0.5: its reminder's own cookie is set (ADR 0324);
  - hidden until the next start, with the timer stopped;
  - nothing while a game runs, and a menu panel that comes later or has no `Call`;
  - a translation that `string.format` refuses falls back to English and is said once;
  - the preview command shows it with an older record too, only in the x86-64 beta's game;
  - nothing queued while the page loads, and translated.
- `BranchNoticePageTests` runs [`branch_notice_page.js`](branch_notice_page.js.md) under Node (skipped without Node).
  It checks structure, not measured sizes: placed below the game's warning with the buttons before the steps, at the
  end of the news column or at the fixed place, home page only, hide that stays, one box per page, the buttons, a
  rebuilt column and a late warning, the diagnostics panel moved aside, scrolling on a short window, nothing raised.
- `BranchNoticeFilesTests` checks:
  - each of the notice's ten texts is translated in the six catalogs, with the same printf conversions and no stray
    percent sign;
  - `loader-release.json` keeps exactly its two fields (loader 0.16.0 and the client reminder accept no third);
  - the threshold `1.0.4` is written once;
  - `MIRROR_CN` is empty or a link the script's own rule accepts, so filling it in at the release keeps the gate green;
  - the main button's address is the latest release;
  - the render guard lists the file among the bundled ones;
  - the page's half is ES5, uses no `innerHTML` and opens no address itself.

Usage: from `tools`, `python lib\hidden_desktop.py -- python -m unittest discover -s tests -p test_branch_notice.py`
(or the whole suite through `tools\test.ps1`). No side effects; exit status is unittest's.
