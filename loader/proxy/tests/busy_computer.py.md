# busy_computer.py

The startup test scripts import this module. It sets a 120-second hang limit (`PATIENCE`) and
provides `keep_normal_priority()` and `low_threads(pid)`. It takes no command-line arguments.

On a busy machine Windows can leave a lower-priority thread waiting for seconds or minutes.
On 21 December 2026 a parallel test run lowered other builds to idle priority, which their children
inherited. [The measurements](../../../docs/RESEARCH.md#what-windows-does-to-tests-beside-other-builds-2026-12-21-claude)
show the effect on a game starting or shutting down.

`keep_normal_priority()` gives the test process its own job object and starts a daemon thread.
Twenty times a second it raises any process in that job below normal priority to normal. It leaves
the priorities of individual game and observer threads alone. Windows refusing the job raises
`OSError`. The checks stop when the test exits.

`observer_integration.py` calls `low_threads(pid)` on a running game and its observer after the first
memory sample. The function returns a dictionary of thread IDs and their priorities relative to the
process, including only values below zero. A clean check requires at least one observed thread and
the end-of-list status from Windows. An empty or incomplete enumeration raises an assertion.
An inaccessible process, thread priority or thread ID raises `OSError`, which the observer test's
bounded wait can retry. Each call closes its process and thread handles even on a failed query.
