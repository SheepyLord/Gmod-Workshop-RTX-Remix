# 0297: The code validation of 2026-12-01, fixed

- Status: Accepted 2026-12-01. The user asked for a round of independent code validation of the changes since the
  repository review of 2026-11-16 ("find potential crash-causing and bug-causing code"), then for every finding to be
  fixed ("All of them").
- Package only: the engine guard, the RTX fixes (their twentieth native patch `bind-pins` and the ToPBR driver), the
  Model Hotloader (Lua and natives), the runtime (patch 0134), the load accelerator (module and add-on), the companion's
  render guard and lag report. No loader (`winmm.dll`) change.
- Report: [validation-fixes-report.md](../handover/validation-fixes-report.md).

## Context

Eight reviewers, each given only the code of one area changed since `e8455e32` (180 commits), reported their findings;
each was checked against the code before it was listed (and E1 against the game's machine code). Five could hang or
crash the game (E1, F1, H1, R1, R2), four were wrong behaviour (H2, H3, A1, F2), seven minor (H4, E2, C1, C2, C3, F3,
R0). The matrix stack guard, the target check, runtime patches 0105, 0121 and 0123-0133, the whole Enhanced sky, the
fixes' cleanup-drain and hook-entry patches, the glass module's BSP reader and the RTX client module had none.

## Decision

1. **E1, the run check accepts a call appended before the run.** Inside a render block the engine's flush appends the
   block's EndRender (the material system mutex's release) to the list after the run check saw it and before running
   it. The check put every element's links back as it saw them, so that call was cut off and the game froze: a link
   from the list's last call to a new element further on in its arena, not one the check saw, is an append, as one
   during the run is; the appended call runs as a judged stranger. Any other changed link is still put back.
2. **E2:** the engine guard reads a module's section headers under SEH (`section_characteristics`).
3. **F1, the bind cache pins scene materials only** (the fixes' twentieth native patch). Materials of the VGUI texture
   group or with a non-scene name (`__*`, `vgui/`, `gui/`, `engine/`, `spawnicons/`, `console/`) are never pinned: their
   facts come from a per-thread table keyed by the object, the exact name text and the group's answer, which holds no
   reference, and their `$basetexture2` is checked without pinning the texture. Their owners delete them while the game
   runs; a pin had kept them and their textures past that delete. **F3:** a debug line ends in a newline.
4. **F2, a refused rescan is asked again** each second, one character at a time, at most 30 times; a newer import of
   the same character replaces its waiting retry, and a failing call drops it.
5. **H1, a hand without a palm refuses the realistic ragdoll plan** with its reason (said once and kept) instead of
   raising an error every frame. The feature stays experimental and off by default.
6. **H2, a server that still offers only the older version keeps it usable.** On another player's server whose
   catalog has the older version of a replaced character and not its replacement, the client treats it as not
   replaced (`W.ServerKeepsOld`): listed, registered and chosen. Elsewhere the replacement applies as before.
7. **H3, the cleanup queue has one writer at a time, and only the model's own files make it invalid.** `cleanup.json`
   is read, changed and written under a lock shared by the game's threads and the worker process (a named mutex; flock
   elsewhere). An asset check that failed for a locked, full or failing disk, a file Windows would not open, memory
   or the module closing is `busy`, which keeps the manifest and is tried again by a later scan; a refused load budget
   is an import error coded `memory`.
8. **H4:** the SHA-256 of a model and of each texture goes in 16 MB steps that end once the module closes, so a map
   change waits for one step.
9. **R1, holds released when a geometry job is not scheduled** (runtime patch 0134): a full worker queue schedules
   nothing, so the holds the hash, bounds and skinning jobs took on their buffers are released where they were taken.
   **R2:** the geometry pool's task slots cover every future the draw queue can hold (`3 * (kMaxConcurrentDraws + 2)`,
   32,768 slots after rounding; 16,384 with the default two workers before). **R0:** the crash marker's test counts
   attempts instead of timing them.
10. **A1, each link is followed again every half second.** The load accelerator's watcher compares the folder a link
    leads to (its volume and 128-bit file id) with the one its watch holds, and drops a link that now leads elsewhere or
    nowhere, or whose missing target appeared; a target whose identity cannot be read is not cached.
11. **C1, C2, C3.** The render guard records which function each of its wrappers stands for
    (`NativeLoaderRenderGuard.originals`), read only by reports: the lag report names that function, not the guard,
    and puts a gamemode sky method back where the guard wrapped the report's timer. The load accelerator does not time
    the sky's draw hooks, so the guard still sees the function itself.

## Alternatives

- E1: telling the flush not to run inside a render block. The package's own callers never do; the freeze needed a
  caller in a render hook, which any server's Lua can be, and the run check is where the links are judged.
- F1: keeping the pins and releasing them when VGUI deletes a material. Nothing tells the fixes when that happens.
- H1: a fallback palm from the frame. The neutral pose comes from each model's bind pose, so a guessed palm can be a
  quarter turn off; no plan is the safe answer for an experimental feature.
- H3: a process-wide mutex only. The import worker is another process and writes the same queue.
- A1: a second watch on each target's parent. It sees a rename of the target itself but not of a folder above it or a
  link re-pointed in place, and doubles the handles against WaitForMultipleObjects' 64.
- C2: having the guard leave a timer of its own wrapper alone. The guard's timing table may only add to what it leaves
  out ([ADR 0143](0143-read-backs-font-definitions-and-slow-render-hooks.md)); trusting it to skip a wrapper would let
  any Lua remove one.

## Consequences

- Every fix has a test that fails without it (E1, F1, F2, H1, H2, H3, H4, R2, R0, A1, C1, C2, C3) or a reading of the
  code where none can run (E2, R1). The full gate, the C++ suites of the Hotloader and the runtime's unit tests pass.
- The geometry pool holds about 10 MB more task slots with two workers. The load accelerator's watcher wakes twice a
  second while a link is cached and opens each link once there.
- A rig without usable finger bones gets no realistic ragdoll joints (before: an error every frame).
