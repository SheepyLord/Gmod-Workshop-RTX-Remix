# test_machine_load.py

Tests [`machine_load.py`](../lib/machine_load.py.md): the reasons a machine counts as busy (a second game, one heavy program or
many light ones, the processor, memory; not the desktop), that the test's own processes and their children never count, that the
minute before a failure decides and nothing after it, each reason once with its worst number, what a crash is worth, a watcher
that breaks without failing the test it watches, waiting for three quiet looks in a row, and the exit codes. Windows' numbers are
replaced; one test only asks whether they arrive.

```powershell
cd tools; python -m unittest tests.test_machine_load -v    # or tools\test.ps1
```

Skipped outside Windows. No files, no side effects.
