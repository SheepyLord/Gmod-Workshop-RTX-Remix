# 0465. A crash counts only on a quiet machine

- **Status** Accepted 2026-12-23, on the user's words: "the crash report is inconclusive, when logging crash, you should
  confirm that the machine is not busy from now on."
- **Scope** Test sessions and what is written about their crashes: `tools/lib/machine_load.py` (new), `tools/poc_session.py`.
  Nothing of the RTX package or the loader.

## Context

The graphics card was lost twice at a first start of the user's game, on 2026-12-22 and 2026-12-23. The second time was logged
as a fault of the published renderer. But another game had been open for hours, test games of our own had run beside the first
one, and neither record said so: it could only be found out afterwards, and in part. A second game, a build or full memory can
bring a game or the graphics card down as well.

## Decision

1. **A crash is evidence about our code only when the session's record shows that the machine was quiet.** Any other crash is
   logged as inconclusive, with the reason, without a cause and without a culprit, and nothing is built on it.
2. **The session tool confirms it, not the person or agent.** `poc_session.py` samples what other programs do with the graphics
   card, the processor and the memory from before the start to the end, and a run without a normal quit gets `crash_evidence`:
   `the machine was quiet`, or `inconclusive: ...`. Nothing measured is inconclusive too.
3. **The minute before the failure decides.** What was busy at the start and gone by then does no harm, and what comes after the
   failure says nothing about it.
4. **Busy** is another Garry's Mod whatever it does, another program with 10 % of an engine of the graphics card, all others
   together with 20 % of one or with 30 % of the processor, or less than 4 GiB of free memory or 8 GiB left to promise. The
   test's own processes and the desktop do not count.
5. **The user's programs are never ended for it.** A run meant to reproduce a crash waits (`machine_load.py --wait`).

## Consequences

- The two losses of the graphics card are inconclusive; the handover index says so.
- A crash found in a player's log is inconclusive as well until it is reproduced on a quiet machine.
- A minimised game of another make uses next to nothing and passes as quiet. The record lists the programs it saw, for a
  person to judge.
- Sessions of tools that start games without `poc_session.py` have no such record yet, so their crashes are inconclusive.

## Alternatives considered

- **To look once, after the crash**: the program that mattered may be gone by then, and the crashed game's own load with it.
- **To refuse a start while the machine is busy**: most sessions check pictures and behaviour, which load does not change, and
  the user may play beside them.
