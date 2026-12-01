# 0288. The outline scan looks at followed entities again within a quarter second

Accepted 2026-11-30, the user's "After the 4K run" (to merge once the 3840x2160 run was in). Performance round 2, candidate 8 of [round 1's baseline](../handover/perf-round-1-baseline.md), picked by the user on
2026-11-30. Written by Claude. Measured in the [report](../handover/perf-round-2-report.md).

## Context

The companion's outline suppression ([ADR 0047](0047-ignore-incompatible-model-outlines.md),
`nativeloader_model_layers.lua`) follows every entity with a loaded model, so that the outline materials of a model,
its skin, its sub-materials and the local body's proxy materials reach `rtx.gmod.ignoredOutlineTextures`. Each frame
it read up to 256 material slots: new entities first, then the others in turn. With few entities that meant every
entity again every frame or two. Measured in round 1's baseline: 0.25-0.39 ms of main-thread Lua a frame in the PoC,
and 0.37-0.39 ms in the user's own game, where it was the largest hook. Silencing it changed no frame time in the PoC:
the main thread did not limit those scenes.

## Decision

- New entities are looked at in the next frame, with the same 256 slots as before.
- Entities already followed are looked at again in turn, each within `nativeloader_model_layers_revisit` seconds
  (default 0.25): a frame reads the share of their slots that the time since the last frame stands for, never more
  than 256 and never more than one round. A settled scene costs a few slots a frame instead of 256.
- A changed model, skin, sub-material or proxy on an entity already followed is therefore seen within 0.25 s and a
  frame, where it was seen in the next frame on small maps and within 0.1-0.2 s on large ones (whose 256 slots a frame
  went round all their entities in that time).
- `nativeloader_model_layers_revisit 0` is the earlier rule exactly. The variable is not saved: it is a switch to
  compare the two in one session. `nativeloader_model_layers_status` prints the slots followed and the period.

## Consequences

- Main-thread time back on every map; most on small ones.
- The one thing a player could see: when an entity already in the map changes to a model with outline materials (a
  player model change, a skin or a tool's sub-material), its outlines can show up to a quarter second longer than
  before. A new entity's are hidden as fast as before. The pipeline after the look already takes 0.25 s or more for a
  name whose texture has not been drawn yet.
- The harness runs every scenario in both modes, and a new one checks the revisit rate, how soon a change and a new
  entity are seen, and a removal ([test](../../tools/tests/test_model_layers.py.md)).
