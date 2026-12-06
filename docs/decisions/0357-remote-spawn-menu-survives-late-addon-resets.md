# 0357: The remote RTX tab survives late spawn-menu resets

- **Status:** Accepted for the package-only field follow-up, 2026-12-06, under the user's instruction to keep the RTX and enhancement menus and finish the field deployment.
- **Amends [ADR 0356](0356-filtered-server-lua-view-with-gamemode-exception.md):** its menu bridge ran on a small fixed schedule; the actual field add-on set reset the server-owned menu after that schedule.
- **Scope:** `loader/client/bootstrap.lua` inside the package client module. No loader bootstrap or third-party add-on change.

## Context

The copied-field Nova/DLib/ULib fixture showed the RTX Remix tab on both maps. In the backed-up field game with its larger local add-on set, the first `gm_construct` join had the filtered direct probe and zero Lua errors, but the server-view menu probe at 12 seconds found only the stock two tabs. After a server change to `gm_flatgrass`, the same probe found the RTX tab and panel. This was a player-facing regression even though the private tab callback and Nova authentication succeeded.

## Decision

The verified remote bootstrap keeps a copy of its private tab/category entries and refreshes the server-owned ToolMenu twice a second for at most 30 seconds after the late bootstrap. Each refresh is client-only, checks whether entries or UI panels are missing, and otherwise leaves the menu alone. No public RTX console command, new net message or loader change is added. Single-player and listen hosts keep their normal menu path.

The synchronization necessarily makes the visible menu inspectable through server client Lua. The user already chose a real `gmod.GetGamemode()` view in ADR 0356; neither exception is called universally invisible. The bounded retry has a small client-side start-up cost and does not promise to repair a menu reset after its 30-second window.

## Validation gate

The copied-field PoC with the new schedule joined the controlled dedicated server, exited normally with zero Lua errors, and reported the RTX tab and panel present in the server-owned view at 12 seconds (`out/server-invisible/provenance/field-copy-menusync40/`). The field build's native binary is still the same checked profile. Re-pin the changed module, pass the full Release gate, install a versioned local GMA after backing up the current field generation, and repeat the first-map probe before calling the hotfix done. [Report](../handover/server-invisible-report.md#field-installation-and-first-map-menu-follow-up-2026-12-06).
