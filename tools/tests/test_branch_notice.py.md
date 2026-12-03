# test_branch_notice.py

[ADR 0322](../../docs/decisions/0322-a-notice-for-players-on-the-x86-64-branch.md): unit tests of the companion's notice
for players on the x86-64 beta, `companion/nativeloader/lua/nativeloader/menu/branch_notice.lua`.

- `BranchNoticeMenuTests` runs [`branch_notice_harness.lua`](branch_notice_harness.lua.md) under LuaJIT, one scenario
  per test (skipped without LuaJIT): shown with the record at 1.0.4 on the x86-64 beta's layout, and with a newer
  record; never with an older record (the shipped one included), on another branch or an unexpected `BRANCH` value, in
  the default version's 64-bit game (its `BRANCH` also says "x86-64"), with a missing or invalid record, outside the
  menu realm; the Baidu button only with a Baidu link; no download step for a loader that already runs there; hidden
  until the next start; nothing queued while the page loads; translated.
- `BranchNoticePageTests` runs [`branch_notice_page.js`](branch_notice_page.js.md) under Node (skipped without Node):
  placed below the game's warning, at the end of the news column or at the fixed place, home page only, hide, one box
  per page, the buttons, the diagnostics panel moved aside, scrolling on a short window, nothing raised.
- `BranchNoticeFilesTests` checks that each of the notice's ten texts is translated in the six catalogs with the same
  printf conversions, that `loader-release.json` keeps exactly its two fields (loader 0.16.0 and the client reminder
  accept no third), that the threshold `1.0.4` is written once and `MIRROR_CN` ships empty, that the render guard lists
  the file among the bundled ones, and that the page's half is ES5, uses no `innerHTML` and opens no address itself.

Usage: from `tools`, `python lib\hidden_desktop.py -- python -m unittest discover -s tests -p test_branch_notice.py`
(or the whole suite through `tools\test.ps1`). No side effects; exit status is unittest's.
