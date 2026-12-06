# 0359: Keep reviewed hook priority identities and bound model texture reads

- **Status:** Accepted for the package-only public-server follow-up, 2026-12-06, under the user's instruction to test, fix issues and deploy to the field game.
- **Amends [ADR 0358](0358-reviewed-packed-lua-startup.md):** its reviewed Srlion hook view filtered callbacks but copied server-owned priority sentinel tables that the hook library compares by identity.
- **Scope:** The RTX package's client view and the separately licensed RTX fixes material reader. No loader bootstrap, server add-on, Steam depot or Workshop change.

## Context

The exact `si4` package joined a supplied RXBreach server with zero Lua errors and no disconnect. A diagnostic copied-client build measured **127** package-related entries in the real Srlion hook table and **zero** in its filtered table and ULib-shaped answer; the filtered view also answered DX 90 and hid the tested prelude global and owned file. The public server's LeyHitreg add-on still logged four Srlion priority errors. Its hook calls passed one of Srlion's table-valued priority constants, but the server view had copied the table. The loader-off control had no such errors. Those errors included the package bootstrap in their stack, a server-visible trace.

After the priority repair, the same map reached the RTX material fixer and revealed a separate incomplete local static-prop model. The model texture reader added the model entry offset to a nil `ReadLong` result and raised one Lua error, stopping that material collection pass. The earlier test ended before that pass, so its zero errors did not cover this case.

## Decision

Only when the exact reviewed Srlion hook library was accepted during early startup, the filtered view keeps the identity of its five table-valued priority sentinels. Each table must still contain exactly one numeric element. These are server-owned constants, not RTX callback tables; `hook.GetTable` and `GetULibTable` continue to filter package-owned IDs and functions. Unreviewed hook libraries and other tables keep the ordinary sanitized view.

The RTX fixes' `.mdl` material reader checks file size, header values, table extents and per-entry offsets before seeking or adding them. It reads bounded C strings, skips incomplete entries and retains valid material names. A missing `Material` object is skipped. The script's documentation sits beside it in the fixes part under that part's existing licence.

## Validation and limits

The first candidate with shared sentinels loaded LeyHitreg with **zero** priority errors and zero package-source stacks, but its material scan logged one Lua error. The corrected candidate on the same backend loaded the map, started batched fixers on **3,463** materials, exited normally with **zero Lua errors**, **zero** priority errors, **zero** package bootstrap-source lines and no fail-closed disconnect. Its trace classified more than **2,500** packed server chunks through the view. The public server's private anti-cheat logs were not available.

The field game's first full-add-on join timed out before Lua at 240 seconds. A no-add-on RTX run reached Lua in 34 seconds, a reversible loader-off full-add-on control in 86 seconds, and a warmed full-add-on RTX retry loaded and exited normally. That timing does not prove the priority or material fixes caused the first timeout. The final Release gate passed 63/63 native and 2,700 Python tests (15 skipped). The backed-up `si5` field deployment reached the public server's Breach menu with zero Lua and priority errors, then a separate single-player run displayed the RTX sky with zero Lua errors. Final deployment status had zero drift; all 2,901 Steam depot files matched. [The report](../handover/server-invisible-report.md#public-server-priority-and-model-follow-up-2026-12-06) records the artifact and evidence. The user's explicit `gmod.GetGamemode()` and visible-menu exceptions remain; no universal server-invisibility claim is made.
