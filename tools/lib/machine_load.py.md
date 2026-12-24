# machine_load.py

What other programs do with this computer while a test game runs: their use of the graphics card and of the processor, how
much memory is left, and whether a second game is open. **A crash of a test game says something about our code only when the
machine was quiet** (the user, 2026-12-23; [the rule](../../docs/TESTING.md#a-crash-counts-only-on-a-quiet-machine)): another
game, a build or full memory can bring a game or the graphics card down as well.

[`poc_session.py`](../poc_session.py.md) keeps a `Watch` beside every run: a thread that takes a sample a second after it was
started, before the game is up, and then every five seconds. What it saw is the run's record `machine`, and a run that did not
end normally also gets `crash_evidence`. A script that starts a game by other means does the same:

```python
watch = machine_load.Watch().start()   # before the game
...
watch.failed()                         # as soon as something went wrong; only the first call counts
record["machine"] = watch.close()
record["crash_evidence"] = machine_load.crash_evidence(record["machine"])
```

## Usage

```powershell
python tools\lib\machine_load.py                 # looks for three seconds: "quiet", or "busy: ..." with the reasons
python tools\lib\machine_load.py --json          # the numbers and the programs
python tools\lib\machine_load.py --wait 900      # waits up to 15 minutes until three looks in a row are quiet
```

| Option | Meaning |
|---|---|
| `--seconds N` | how long one look takes, default 3 |
| `--wait LIMIT` | look again and again, at most LIMIT seconds, and name each new reason once |
| `--json` | print the sample with `quiet` and `why` |

Exit codes: 0 quiet, 1 busy, 2 not on Windows, or the graphics card's use could not be measured.

## What counts as busy

| Reason | From |
|---|---|
| another `gmod.exe`, `gmod_win64.exe` or `hl2.exe` is open, whatever it does | always |
| one other program's use of an engine of the graphics card (3D, compute, copy, video) | 10 % |
| that of all other programs together | 20 % |
| the processor time of all other programs together | 30 % of the whole processor |
| free memory, and memory that can still be promised | under 4096 MiB, under 8192 MiB |

The test's own processes and whatever they started do not count, nor does the desktop (`dwm.exe`, `csrss.exe`), which draws the
test game's window too. After a failure the minute before it decides: a program that was busy at the start and had gone by then
does not spoil the evidence, and what came after the failure says nothing about it. A minimised game of another make uses next
to nothing and is no reason by itself; it is listed under `programs`, so look there too.

The record: `samples`, `quiet` (null: nothing was measured), `why`, `busy_samples`, `gpu_measured`, `programs` (the eight
busiest, each with its highest shares) and, after a failure, `at_failure`, the last sample before it. It names programs of the
person at the machine, so it stays in the session's evidence under `out` and never goes into a tracked file.

Inputs: Windows' performance counter `GPU Engine` (the one behind the Task Manager, for any maker's card), process and system
times, memory status. A sample takes about 20 ms. Nothing is written, no other process is changed. Standard library and `ctypes`
only. Tests: [`test_machine_load.py`](../tests/test_machine_load.py.md).
