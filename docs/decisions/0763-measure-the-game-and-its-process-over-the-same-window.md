# 0763. Measure the game and its process over the same window

Proposed 31 December 2026 UTC

## Context

A busy single-player game can run several server ticks between two pictures. A missed
render callback, a late tick that the next frame catches up and a gap in tick numbers
mean different things. A high graphics memory reading can belong to another application.

## Decision

Use a [temporary probe](../../tools/qa/character_perf.lua.md) in each realm of a single-player
test copy. Start both at the same future instant and measure wall time between unique rendered
frames and server ticks. Record missing identifiers separately. Time the existing Active
Ragdoll tick function only when present. Report frame generation and the actual sample counts.

Take [Windows counters](../../tools/qa/character_perf.py.md) for the game PID, including dedicated
memory per adapter. Keep measurements inside both windows. Preserve missing counters as missing.
An elapsed draw callback span can include waits. Obtaining GPU execution time requires a separate
trace. Keep detailed trace counting and image capture outside the frame comparisons.

The [courtyard scene](../../tools/qa/character_perf_scene.lua.md) uses the ordinary spawn path
and a fixed camera. Count confirmed holds separately from attack commands. A controller that
refuses a grab may have done less work. Compare the same scenes in alternating order with the
same actors, settings, warm-up and engine build. Check that the last scene returns to idle
after the existing [sleep interval](0578-the-dynamic-active-ragdoll-is-on-by-default.md).

## Consequences

The probe adds no hooks to the shipped package. In a test it uses memory to buffer timing
samples, so changes in Lua heap size also reflect the probe. Repeated warm cycles and
post-removal actor, hook, timer and resource counts distinguish retained work from the first
load of a model. The [fixtures](../../tools/tests/test_character_performance.py.md) exercise
the arithmetic and cleanup without requiring a game.
