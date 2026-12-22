# busy_computer.py

What the start-up tests of this folder share so that they pass beside other checkouts' builds: `PATIENCE`, the seconds until a
stand-in game counts as hung (120), and `keep_normal_priority()`. Imported by the nine scripts that start stand-in games; not
run by itself.

While every processor has normal work, Windows gives a thread of lower priority one only for a moment now and then: every few
seconds, or minutes when many threads wait like that. Two things put these tests there:

- **The loader lowers three of its threads**: its evidence worker and its exit observer to below normal, its memory worker to
  Windows' background mode. A start waits for the first, the end of the game for the last, and the game's DLLs stay in use
  until the observer is done.
- **A whole test run may have been lowered.** On 2026-12-21 a coordinating session gave its release checks room by putting the
  other checkouts' processes at idle priority; what those started afterwards had it too.

`keep_normal_priority()` puts the test's own process into a job object, which every process started from then on joins by
itself, and starts a thread that looks at the job's processes twenty times a second. A process below normal priority gets
normal, and a thread below its process's own gets that; Windows' background mode ends with it. Nothing else changes, and no
test here is about priorities. One that is must not call it.

Measured on 2026-12-22 with four scenarios of `loader_update.py` on one processor beside one busy thread: before, the second
one met its limit of 35 s; now all four take 26 to 32 s, and 82 to 120 s when the run was started at idle priority
([docs/RESEARCH.md](../../../docs/RESEARCH.md#what-windows-does-to-tests-beside-other-builds-2026-12-21-claude)).

Raises `OSError` if Windows refuses the job object. Only the test and processes that it started are touched. A handle is held
for less than a millisecond: one on a game that has ended would keep it in the process list, where the loader looks for running
games. The work stops with the test.
