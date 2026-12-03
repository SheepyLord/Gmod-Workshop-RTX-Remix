# test_hidden_desktop.py

Tests [`lib/hidden_desktop.py`](../lib/hidden_desktop.py.md), the launcher that keeps test windows and consoles off
the screen. The tests start the launcher as a separate process with a probe script they write to a temporary folder,
on a desktop named `nl-hidden-tests-unit` (not the gate's own desktop, so a gate run does not make them nested).
They are safe on the screen's desktop: the one window they make is created by the probe only after it has checked
that it is on neither the screen's desktop (`Default`) nor the test's; the opt-out and fallback cases start probes
that open no window.

```powershell
cd tools; python lib\hidden_desktop.py -- python -m unittest discover -s tests -p test_hidden_desktop.py
```

| Test | Checks |
|---|---|
| streams and exit codes pass through | stdout and stderr (pipes) reach the caller unchanged; exit codes 0, 7 and `0xC0000005` come back exactly |
| a crash code is a failure for PowerShell | `$LASTEXITCODE` after a command that ends with `0xC0000005` is non-zero |
| the command runs on another desktop and its window is not on the screen | the probe's thread is on `nl-hidden-tests-unit`, not the test's desktop; the top-level window it creates is not among the input desktop's windows (`OpenInputDesktop`, `EnumDesktopWindows`; that part is left out where the test may not see the input desktop) |
| console programs open no window on this desktop | while a console command and the console child it starts the ordinary way run through the launcher, no new top-level window of a console's class (`CASCADIA_HOSTING_WINDOW_CLASS`, Windows Terminal's; `PseudoConsoleWindow`; `ConsoleWindowClass`) appears on the test's desktop, whoever owns it, and no new window of the command's own processes. A console of its own (`CREATE_NEW_CONSOLE`) for the command would be handed to Windows Terminal on the screen (measured 2026-12-02) and fail it |
| everything it started ends with the launcher | after `TerminateProcess` of the launcher, the command and a process the command started end within 15 s (the job) |
| it works inside another job | a launcher whose parent was put in the test's job still starts the command hidden and returns its code |
| the marker names the desktop and a nested launcher reuses it | `NL_HIDDEN_DESKTOP` is the desktop's name; a launcher started inside asks for another name, still runs on the first desktop and prints nothing |
| a console is read through a pipe | a launcher whose output and error are a (windowless) console: the command's two lines arrive on that console, in order |
| the opt-out runs on this desktop | with `NL_TESTS_VISIBLE_DESKTOP=1` the command runs on the test's own desktop and the launcher writes nothing |
| without a hidden desktop | an invalid desktop name (a backslash) makes the desktop fail: the command runs on the test's desktop with one line on stderr; with `--require` it does not run and the exit code is 125 |
| usage and a missing program | no `--`: exit 2 and the usage line; a program that does not exist: exit 127 |

Where no hidden desktop can be made at all, the hidden cases are skipped with the launcher's reason and the
fallback, opt-out and usage cases still run. Skipped on systems other than Windows. Writes only its temporary
folder; exit 0 when every test passes.
