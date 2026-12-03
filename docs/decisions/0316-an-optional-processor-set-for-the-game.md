# 0316. An optional processor set for the game

- **Status** Accepted 2026-12-02. The user approved the design with “With Codex, please built all items recorded in the loader-next-designs.md”.
- **Scope** Schema-1 loader settings, early game scheduling and startup diagnostics.

## Context

On one many-core CPU, keeping the game on one chiplet made the four-character scene 20% faster and gm_csgoagency 4% slower. The effect depends on the scene. [Design 4 and measurement](../handover/loader-next-designs.md)

## Decision

`performance.processor_set` accepts `"off"` and `"one-cache"`. Omitting it selects `"off"`. In that mode startup records Windows scheduling and makes no CPU-set API calls. With `"one-cache"`, after the exit observer starts and before control reaches the engine, the loader resolves the topology, CPU-set and process-default APIs from KERNEL32.

The loader joins the reported data or unified cache masks to logical CPU-set IDs by processor group and logical index. For each processor it takes its outermost cache. Siblings count as one physical core. At least two last-level caches must exist. The choice maximizes cache bytes per physical core, then the highest core efficiency class present in the group, then the number of cores. An exact tie takes the lowest group and logical index, independent of enumeration order.

The chosen group needs at least four physical cores. This gives eight logical processors on a two-way SMT machine and also accommodates four independent cores on machines with SMT disabled. A selection uses the actual Windows CPU-set IDs and works across 64-bit mask boundaries. It is applied once with `SetProcessDefaultCpuSets`. Windows can override the preference.

Where the request cannot take effect it is not made (review finding M-2). Before build 20348 (Windows 11 and Windows Server 2022), Windows keeps a process’s threads in one processor group. On such a Windows, on a machine with more than one group, a chosen cache outside the process’s single group, or with groups that cannot be read or a build that cannot be read (`RtlGetVersion`), keeps Windows scheduling, and the note names the group. In a virtual machine the loader sees the processors and caches the hypervisor presents, which need not match the host’s chiplets; it does not try to detect one (the processor’s hypervisor bit is also set on hosts that run virtualization-based security) and applies the same rule. The result there is a preference among virtual processors, which Windows may still override, so the cost of a wrong choice is the same as on any machine where the option does not help: the player turns it off. The loader leaves a pre-existing process CPU set in place and never reapplies its choice. [Selector and API boundary](../../loader/core/src/processor_set.cpp)

## Consequences

Every start with enabled configuration records its choice or fallback in the session notes. A selection says what was asked of Windows (“asked Windows to prefer N of M logical processors (K cores)”) and that Windows may not follow it. The capability is `processor-set`. Missing APIs, a malformed or changing record, an ambiguous cache, processors reserved by another process, a single cache, too few cores or a rejected setting keep Windows scheduling. Each start reads the current topology. No hardware identity or topology is persisted.

The package has no menu setting for this round. Tests cover the ranking, non-SMT cores, processor groups, bounds, absent APIs, existing defaults, the IDs passed through the Windows call boundary, and no request for a cache in another processor group on a Windows before build 20348. [Tests](../../loader/tests/test_processor_set.cpp)

## Alternatives considered

A hard affinity mask would constrain the scheduler and complicate systems with multiple processor groups. Remembering a processor list on disk would require validating it again after a hardware change. The measurements support leaving the choice to the player.
