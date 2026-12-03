# 0316. An optional processor set for the game

- **Status** Accepted 2026-12-02. The user approved the design with “With Codex, please built all items recorded in the loader-next-designs.md”.
- **Scope** Schema-1 loader settings, early game scheduling and startup diagnostics.

## Context

On one many-core CPU, keeping the game on one chiplet made the four-character scene 20% faster and gm_csgoagency 4% slower. The effect depends on the scene. [Design 4 and measurement](../handover/loader-next-designs.md)

## Decision

`performance.processor_set` accepts `"off"` and `"one-cache"`. Omitting it selects `"off"`. In that mode startup records Windows scheduling and makes no CPU-set API calls. With `"one-cache"`, after the exit observer starts and before control reaches the engine, the loader resolves the topology, CPU-set and process-default APIs from KERNEL32.

The loader joins the reported data or unified cache masks to logical CPU-set IDs by processor group and logical index. For each processor it takes its outermost cache. Siblings count as one physical core. At least two last-level caches must exist. The choice maximizes cache bytes per physical core, then the highest core efficiency class present in the group, then the number of cores. An exact tie takes the lowest group and logical index, independent of enumeration order.

The chosen group needs at least four physical cores. This gives eight logical processors on a two-way SMT machine and also accommodates four independent cores on machines with SMT disabled. A selection uses the actual Windows CPU-set IDs and works across 64-bit mask boundaries. It is applied once with `SetProcessDefaultCpuSets`. Windows can override the preference. The loader leaves a pre-existing process CPU set in place and never reapplies its choice. [Selector and API boundary](../../loader/core/src/processor_set.cpp)

## Consequences

Every start with enabled configuration records its choice or fallback in the session notes. A selection names the selected and total logical processor counts and the number of selected cores. The capability is `processor-set`. Missing APIs, a malformed or changing record, an ambiguous cache, processors reserved by another process, a single cache, too few cores or a rejected setting keep Windows scheduling. Each start reads the current topology. No hardware identity or topology is persisted.

The package has no menu setting for this round. Tests cover the ranking, non-SMT cores, processor groups, bounds, absent APIs, existing defaults, and the IDs passed through the Windows call boundary. [Tests](../../loader/tests/test_processor_set.cpp)

## Alternatives considered

A hard affinity mask would constrain the scheduler and complicate systems with multiple processor groups. Remembering a processor list on disk would require validating it again after a hardware change. The measurements support leaving the choice to the player.
