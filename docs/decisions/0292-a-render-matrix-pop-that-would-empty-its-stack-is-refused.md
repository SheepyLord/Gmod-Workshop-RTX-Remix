# 0292. A render matrix pop that would empty its stack is refused

Accepted 2026-12-01, the user's request of 2026-12-01 ("address the most recent crash when opening the player model
selector in the field game"). Claude analysed the crash, built and tested the fix.
[Report](../handover/perf-round-3-report.md).

## Context

- A field game of 2026-12-01 ended with GMod's "Engine Error" window, `CUtlStack::EnsureCapacity ran out of memory!`,
  when the player opened Sandbox's player model selector. It was the first field session with the optimised RTX
  fixes' module (ADR 0291); of about 170 crash dumps in the field install it is the only one with that text.
- The dump: the main thread in `CMatQueuedRenderContext::BeginQueue` (materialsystem.dll +0x30bc0), whose
  `CMatRenderContextBase::InitializeFrom` (+0x3a190) copies the hardware context's eleven matrix stacks into the
  queued context at the start of each frame. The copy of the first, the view stack (`MATERIAL_VIEW`), found a count of
  0, purged its target and called `Error` because `EnsureCapacity(0)` left it without memory (+0x374f0). The
  hardware context's view stack was empty: something had popped it once too many in the frame before.
- GMod's `PopMatrix` (+0x3b750 in `CMatRenderContext`, the base class's pop at +0x3b810 that
  `CMatQueuedRenderContext`'s +0x343d0 calls before it queues the call) pops while the stack holds one entry or more
  and warns ("CMatRenderContextBase::PopMatrix: Underflow!") only below that, so the pop that takes the base entry is
  silent and the crash comes one frame later, far from its cause.
- GMod refuses unmatched Lua closers itself: `cam.End3D`, `cam.End2D`, `cam.End`, `cam.End3D2D`,
  `cam.PopModelMatrix` and the rest print "underflow" and pop nothing (client.dll's texts; the PoC confirmed three).
  The package's render guard pairs them too. The extra pop came from native code.
- Not reproduced in the PoC: the selector with an imported character as player model, opened three times (round 3,
  `sel-a1-l1080`), with the published optimised package. The culprit is not known; none of this repository's native
  code or the fixes' patches pops the view stack.

## Decision

- The engine guard wraps `PopMatrix` in `CMatRenderContext`'s and `CMatQueuedRenderContext`'s vtables and refuses a
  pop when the current stack holds one entry or fewer. The stack keeps its base entry, as the engine already does below
  one, and the queued context queues nothing for the render thread. Every other pop runs the engine's code unchanged.
- Found by machine code, never by address, only where sure: both vtables by RTTI; the hardware slot's function holds,
  within its first 16 bytes, `mov r8,rcx; movsxd rcx,[rcx+mode]; shl rcx,shift; mov eax,[rcx+r8+count]; cmp eax,1;
  jge; lea rcx,[the underflow text]`; the queued slot's function calls a function with the same code for its own
  stacks; both are the same slot (20) and read the same layout (the mode at +0x88, counts at +0xa8, stacks of 32
  bytes in the build of 2026-11). Anything else leaves the game as it was and says why. Remix starts only, every
  realm's load, once per process across the module's two copies (the colour cap's pattern, ADR 0190).
- The first eight refusals of a process are written to `garrysmod/data/native-loader/matrix-stack-guard.log`: the
  stack, the context, the thread, the caller as module+offset (the module's name from its export directory, no
  loader lock) and on the main thread the client's and the menu's running Lua. The refused pop is often the stack
  owner's own last pop, not the extra one, so after a refusal the main thread's pops of that stack made while Lua runs
  are kept (the last 32, repeats counted) for two minutes and listed with the next refusal. The console names each
  new caller once. Lua: `nlengineguard.matrix_guard`, `nlengineguard.MatrixGuard() -> refused, queued`.
- Launch options for tests: `-nl_matrix_guard_off`, `-nl_matrix_guard_test` (`nlengineguard.MatrixGuardTest(n)`
  makes the main thread's next n view pops happen twice, as a native caller with one pop too many would) and
  `-nl_matrix_guard_passive` (installed, refuses nothing).

## Consequences

- One pop too many no longer ends the game. Measured in the PoC (gm_construct, the selector open, two view pops
  doubled three times): passive, the game showed the field's `CUtlStack::EnsureCapacity ran out of memory!` with the
  first doubled pops and ended with 0xC0000409 after its OK, as the field's game did; active, the guard refused the six pops that would have emptied the view stack, the game went on and quit
  normally, and the log named the caller.
- What the extra pop's owner draws after it, until the end of its pass, uses the base entry's matrix instead of the
  one it expected: at most a wrongly placed panel or overlay for that pass, where the game ended before.
- The cost is one comparison per pop (two reads of the context, which the engine's own pop makes too). Nothing is read
  or written for a pop that is not refused, before the first refusal.
- The next field occurrence names its caller in the log; the culprit is fixed then, if it is ours.
- Rejected: tolerating an empty stack in `InitializeFrom` (the next push would read before the stack's memory), a
  Lua-level check (GMod has one; the pop is native), fixing the culprit first (not known).
