# check.py

The check for daily work: it does what [AGENTS.md](../AGENTS.md) ("Build and test") asks for an ordinary pull request
([ADR 0720](../docs/decisions/0720-one-command-runs-what-a-branch-can-break.md)). From the files a branch changed it picks what they can
break, runs that side by side and remembers every pass by content.

```powershell
tools\check.ps1                                  # what this branch changed since origin/main, uncommitted edits included
tools\check.ps1 --plan                           # what would run, and which changed file is the reason
tools\check.ps1 --only test_lights "test_vr_*"   # these test files, whatever changed
python -I -B <repo>\tools\check.py --root <checkout>   # another worktree, also one without this script
```

| Changed | What runs |
|---|---|
| Anything | [`check_repo.py`](check_repo.py.md): the conventions, links and records |
| A file some Python test read in its last run, a new file in a folder it listed, or the test itself | That test file. One that has never run is judged by the paths and modules it names |
| A file of `packages\<part>` | `inputs.py verify --part <part>` |
| A C++ source, header, `CMakeLists.txt` or script of a registered test | The programs of the tests it reaches are built in `out\build\win64-release` (configured first when there is none), and those tests run |

**Remembered:** a pass counts again, in every worktree of the clone, while everything the test read has the same bytes: its files (found by
[`suite_worker.py`](lib/suite_worker.py.md)), the scripts of the programs it started, and the tools (Python and its packages, LuaJIT, the
compiler, git, `NL_*` variables). A failure is never remembered. What changes while a test runs is not either. Passes are in
`out\cache\checks.sqlite` of the main checkout ([`remembered.py`](lib/remembered.py.md)); deleting that file costs time only.

**Side by side:** a test file that takes long is cut into parts of about 15 seconds by the times of its last run. The last part takes every
test that no other part names, and a test that never started is reported, so none is lost. The number of jobs and the idle priority come
from [`courtesy.py`](lib/courtesy.py.md): 4 while somebody is at the computer or the game runs, 12 otherwise. Everything runs on the hidden
desktop ([`hidden_desktop.py`](lib/hidden_desktop.py.md)).

| Option | Meaning |
|---|---|
| `--root` | The checkout to check (default: the one this script is in) |
| `--base` | What the branch is compared with (default `origin/main`; its merge base with `HEAD` counts) |
| `--only` | Test files by name or pattern. Nothing else runs |
| `--plan` | Say what would run and stop |
| `--fresh` | Run what is remembered too |
| `--jobs` | How many at once, instead of what `courtesy.py` says |
| `--cache` | Where passes are kept. `NL_CHECK_CACHE` does the same |

**Prints** one line per check, the last lines of what failed, one line for what is remembered and one line "not run", ready for a pull
request. **Exit:** 0 when all passed or nothing changed, 1 when something failed, 2 for a name after `--only` that no test has. **Writes** `out\tmp` (removed when all passed),
`out\build\win64-release` for native changes, and the file of passes.

It can miss what no test read and what no test names, such as a file only the game reads. Uploads and releases still need the complete
[`test.ps1`](test.ps1.md). Tests: [`tests/test_check.py`](tests/test_check.py.md).
