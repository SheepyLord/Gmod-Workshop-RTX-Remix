# hidden_desktop.py

Runs a command on a Windows desktop that is never shown, so no window or console the command or anything it
starts opens can appear on the screen or take the keyboard focus. Test programs here open real windows (the
loader's loading window, crash window, update consent window) and consoles; run many times a second they kept a
person at the machine from typing. The gate runs every test program through this launcher:
[`build.ps1`](../build.ps1.md) runs CTest through it, [`test.ps1`](../test.ps1.md) every Python test folder, and
a build tree configured by `build.ps1` puts it before every registered test's command, so `ctest` started by hand is hidden too
([docs/TESTING.md](../../docs/TESTING.md#tests-on-a-hidden-desktop)).

Console programs need it as much as windowed ones: a shell without a console (an agent's shell, a CI step) that
starts a console program the ordinary way gives that process a new console window on the screen, one per process,
so a harness that starts a test executable hundreds of times opens hundreds of windows. Run every test command
through the launcher, the gate or `ctest`, never a test executable or driver straight from such a shell.

Standard library and `ctypes` only (it runs on CI's plain Python and with `python -I`).

The root `CMakeLists.txt` is not changed for this: [`build.ps1`](../build.ps1.md) configures with
`-DCMAKE_PROJECT_native_loader_INCLUDE=tools/lib/hidden_desktop_tests.cmake`, which CMake reads at the end of the
root `project()` call (the root `CMakeLists.txt` and `CMakePresets.json` are sources of the packaged modules' build
records in `tools/ci/pins.json`, so editing them would make those records stale). That file sets
`CMAKE_TEST_LAUNCHER` (CMake's `TEST_LAUNCHER`, 3.29 or newer, for tests whose command is a target) and wraps
`add_test` so a command given as an absolute path or a generator expression gets the launcher too. The setting is
kept in the build tree's cache, so a later `cmake --preset` or `ctest` in that tree keeps it; a tree configured
only by hand without it, or with `-DNL_TESTS_HIDDEN_DESKTOP=OFF`, runs its tests as written.

## Usage

```powershell
python tools\lib\hidden_desktop.py [--desktop NAME] [--require] -- <program> [arguments...]
python tools\lib\hidden_desktop.py -- out\build\win64-release\loader\proxy\tests\nl_proxy_tests.exe
python tools\lib\hidden_desktop.py -- python loader\proxy\tests\session_integration.py
python tools\lib\hidden_desktop.py -- powershell -NoProfile -File loader\proxy\tests\install_tests.ps1
$env:NL_TESTS_VISIBLE_DESKTOP = '1'   # look at the windows: every launcher runs its command directly
```

| Option | Meaning |
|---|---|
| `--desktop NAME` | The desktop's name, default `nl-hidden-tests`. Every launcher with the same name shares one desktop (made by the first, open while any of them runs). |
| `--require` | When the hidden desktop cannot be used, fail with exit code 125 instead of running the command on the visible desktop. The tests use it. |
| `--` | Ends the options; the rest is the command, run as `CreateProcessW` runs a command line (the program is looked up as Windows does: the launcher's folder, the system folders, `PATH`, `.exe` added). |

## What it does

1. `NL_TESTS_VISIBLE_DESKTOP=1`: runs the command directly (`subprocess.call` with no creation flags: it inherits whatever console the caller
   has), with no line of its own. This is
   the opt-out for a person who wants to watch a window; `test.ps1 -VisibleDesktop` and `build.ps1
   -VisibleDesktop` set it for their run.
2. `NL_HIDDEN_DESKTOP` names the desktop this thread is on: a launcher inside a launcher runs the command directly
   on that desktop (the variable alone is not trusted: the thread's desktop name must match it).
3. Otherwise it creates (or opens) the desktop `NAME` in the process's own window station
   (`GetProcessWindowStation`, its `UOI_NAME`: `WinSta0` in a person's session, another name in a service or on a
   CI runner), creates a job object with `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`, and starts the command suspended on
   `<window station>\NAME` with `CREATE_NO_WINDOW` (a console without a window, which the command's console
   children share), puts it in the job (nested jobs work: the launcher may itself be in a job, as under a CI
   runner), and resumes it. The command gets `NL_HIDDEN_DESKTOP=NAME` in its environment. Everything it starts
   inherits the desktop.
4. It waits in short steps, so Ctrl+C reaches it; then it closes the job, which ends every process the command
   left running, and exits with the command's exit code.

If the desktop, the job or the process on that desktop cannot be made (no right, an odd session, not Windows), the
command runs directly and one line on stderr says so (`hidden_desktop: running on the visible desktop: <reason>`);
with `--require` that is exit code 125 and the command does not run.

## Standard streams

| The launcher's stream is | The command gets |
|---|---|
| a pipe or a file (CTest, `subprocess` with `capture_output`, a redirect to a file) | the same handle, duplicated (inheritable) |
| a console, output or error | a pipe; a thread copies it to the launcher's handle as bytes (`WriteFile`), so the console shows them in its output code page. When both are the console they share one pipe and keep their order |
| a console, input | the null device (a program on the hidden desktop could not read the person's console) |
| missing | the null device |

## Exit codes

| Code | Meaning |
|---|---|
| the command's | passed through unchanged, crash codes such as `0xC0000005` included: the launcher ends with `ExitProcess(code)` after flushing, because `sys.exit` cannot carry codes of `0x80000000` and above. PowerShell's `$LASTEXITCODE` shows such a code as a negative number, non-zero, and CTest as a failure |
| 2 | usage: no `--` or no command |
| 125 | `--require` and the hidden desktop could not be used; the command did not run |
| 126 | the program is not a Windows program (`ERROR_BAD_EXE_FORMAT`) |
| 127 | the program or its folder was not found |
| `0xC000013A` | Ctrl+C reached the launcher; the command and everything it started were ended |

## Side effects

- A desktop object in the session while any launcher with its name runs; it goes with the last handle. Its windows
  use that desktop's heap.
- Sets `NL_HIDDEN_DESKTOP` for the command (in its own process environment only while starting it).
- Ending the launcher in any way (Ctrl+C, `TerminateProcess` by CTest's timeout, a closed console) ends the
  command and every process it started.

## Limits

- A test that looks at the screen's state sees the hidden desktop's: `GetForegroundWindow` is null there, and no
  `SendInput` reaches it. [docs/TESTING.md](../../docs/TESTING.md#tests-on-a-hidden-desktop) lists what was seen.
- **Never give the command "a console of its own".** Measured on 2026-12-02 (Windows 11, Windows Terminal as the
  default terminal application): a process started on the hidden desktop with `CREATE_NEW_CONSOLE` does not get its
  console window on that desktop. Windows hands the new console to Windows Terminal, which opens a visible window on
  the screen's desktop (class `CASCADIA_HOSTING_WINDOW_CLASS`), and the process gets a `PseudoConsoleWindow` that is
  listed on the screen's desktop too; the hidden desktop holds nothing. The stop-gap launcher used before this one did
  that, and every call put a Terminal window on the screen for as long as its command ran. `CREATE_NO_WINDOW` gives a
  console with no window anywhere, shared by the console programs the command starts. The same handing over
  happens to any process further down that asks for a new console, and to a console program started by a GUI
  process (which has no console to pass on): the launcher cannot prevent those, so test code starts its children
  with `CREATE_NO_WINDOW` or from a console process.
- A process started outside the launcher (by a service, a scheduled task) is not covered.

Tests: [`tools/tests/test_hidden_desktop.py`](../tests/test_hidden_desktop.py.md).
