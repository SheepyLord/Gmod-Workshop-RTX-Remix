# branch_notice_harness.lua

Runs the companion's real
[`nativeloader/menu/branch_notice.lua`](../../companion/nativeloader/lua/nativeloader/menu/branch_notice.lua.md)
([ADR 0322](../../docs/decisions/0322-a-notice-for-players-on-the-x86-64-branch.md)) under LuaJIT in a mocked menu
realm: `MENU_DLL`, `BRANCH`, the game's files on disk (`file.Exists` and `file.Open` on `BASE_PATH`: the two
`lua_shared.dll` layouts and the deployed `loader-release.json`), the loader's `status.json` (`DATA`), convars, the RTX
client module's read API (a catalog with a Japanese title and a Japanese ready line with a stray `%`), timers with
`timer.Remove`, `IsInGame`, console commands, `pnlMainMenu:Call` with its page's loading state (made again by each
scenario's reset, so one can take it away), `util.TableToJSON` (which keeps each table handed to the page) and
`gui.OpenURL`. The scenario `mirror` loads the script with `MIRROR_CN` replaced in memory; the file is never written.

```text
luajit tools\tests\branch_notice_harness.lua <repo> <scenario>
```

Scenarios: `shown`, `newer-record`, `old-record`, `shipped-record`, `other-branches`, `layouts`, `bad-record`, `mirror`, `ready`, `not-needed`, `hide`,
`in-game`, `panel-late`, `format`, `preview`, `loading-page`, `translation`, `not-menu` (what each checks: [test_branch_notice.py](test_branch_notice.py.md)).
Prints `PASS <scenario>`; a failed check raises, which exits non-zero with its message. Reads the script and the
shipped record; writes nothing.

Run by [`test_branch_notice.py`](test_branch_notice.py.md).

`ready` also checks that a loader of 1.0.4 whose `bin/win64/wsock32.dll` is missing (Windows Defender removed it) gets the download step; `not-needed` (ADR 0324) checks that a whole 1.0.4 with the record at 1.0.5 has its reminder's "Don't remind me about 1.0.5" cookie set, on either branch, while a 1.0.4 without `wsock32.dll`, loader 0.16.0, another release or no record leave it alone, and that a missing cookie library changes nothing. The mocked menu realm has `cookie.GetString` and `cookie.Set`.
