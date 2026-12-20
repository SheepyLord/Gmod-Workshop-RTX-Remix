# 0436. The experimental finger settings on a hidden tab, off by default

- **Status** Accepted 2026-12-20 (package only), the user's request of 2026-12-20: "The physical finger function and
  the finger touch surface function is buggy, please move them to a hidden tab and make default off."
- **Scope** The Model Hotloader's `anatomy.lua` (the settings, a one-time move of a client default, the tab's rule),
  `anatomy_ui.lua` (the rows), `ui.lua` (the library's sub-tab and the Utilities section), the seven catalogs, tests.
- **Related** [ADR 0295](0295-realistic-ragdoll-joints.md), [ADR 0298](0298-dynamic-ragdoll-collision-joints.md)
  (relaxed fingers and fingers resting on surfaces), [ADR 0419](0419-physical-fingers-for-hotloader-ragdolls.md)
  (physical fingers), [ADR 0437](0437-relaxed-fingers-survive-server-side-bone-changes.md) (relaxed fingers on
  ragdolls, the same request).

## Context

The Dynamic Ragdoll Collision Joint's sub-tab (the library's Physics & Performance tab) and its section on the
Utilities menu's Character Models page showed, under "Fingers (your setting)", **Relaxed fingers**, **Finger curl** and
**Fingers touch surfaces** (`mmdhl_realistic_ragdoll_finger_contact`, each player's own, **on** by default since ADR
0295), then the **Physical fingers** section: the host's switch `mmdhl_realistic_ragdoll_physical_fingers` (off by
default) and each player's `mmdhl_physical_fingers_quality`, `_range`, `_count` and `_view`. The user found the
finger contact and the physical fingers buggy and asked for them out of sight and off.

Garry's Mod keeps every archived console variable of a player in `cfg/client.vdf`, changed or not, so a new default
never reaches a player who ran the old one (the server's limpness had the same problem, ADR 0298).

## Decision

1. **A tab of their own.** Fingers touch surfaces and the whole Physical fingers section move to an **Experimental
   fingers** sub-tab of Physics & Performance (`mmdhl.BuildExperimentalFingerSettings`) and a section of that name on
   the Utilities page (`mmdhl.BuildExperimentalFingerSettingsForm`). Relaxed fingers and Finger curl stay where they
   were. The tab opens with a line saying the features are still being fixed and are off by default.
2. **Hidden.** The tab and the section show only while this player's `mmdhl_experimental_fingers` is 1 (archived, 0 by
   default; its help text names the tab), **or** while one of its settings is on: this player's finger contact or the
   host's physical fingers (`A.ExperimentalShown`). Nobody keeps a buggy setting on without seeing where to turn it
   off. The library checks twice a second; a tab hidden while open goes back to the Dynamic Ragdoll Collision Joint.
3. **Off by default.** Fingers touch surfaces defaults to 0. Once per player
   (`mmdhl_realistic_ragdoll_client_defaults`, archived, 0 to 1), a saved value still at the old default 1 moves to 0,
   as ADR 0298 moved the server's limpness; a value set after that stays. Physical fingers were already off by default;
   a host who turned them on keeps them, and sees the tab while they are on.
4. **Restore Defaults** on each tab restores that tab's settings (`A.EXPERIMENTAL` names the experimental ones): the
   Dynamic Ragdoll Collision Joint's no longer turns the experimental ones back, and the experimental tab's turns them
   all off (the host's physical fingers only for the host).

## Consequences

- Players see only the working finger settings. To test the others, `mmdhl_experimental_fingers 1` in the console.
- A player who had finger contact on because it was the default has it off after the update; a player who turned it
  on again after this release keeps it.
- Physical fingers stay unannounced (no changelog line, ADR 0419); the changelog names only Fingers touch surfaces.
- Tests: `tools/tests/test_hotloader_anatomy.py`'s `client_defaults` (the move, a value set after it, the tab's rule,
  the defaults); it fails on the code before this decision.
