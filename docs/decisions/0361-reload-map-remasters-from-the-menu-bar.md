# 0361. Reload map remasters from the menu bar

- Status: Accepted, merged into `main` on 2026-12-06 with `codex/rtx-server-si` (`a8c4f92c`); proposed 2026-12-05 on
  `codex/rtx-nova-compatibility`.
- Follows [ADR 0360](0360-rtx-debug-probes-are-single-player-only.md).

## Context

Nova Defender 1.12.0 flagged the Poolrooms and gm_construct RTX console commands `poolrtx_reload` and
`cfrtx_reload`. The owner asked to resolve both false positives in the RTX add-ons so servers can use
stock Nova. Players still need a way to reload the remaster while they are in its map.

## Decision

Each remaster drops its legacy console command. On its own map, the spawn menu's **RTX Remix** menu bar
provides **Reload Poolrooms RTX** or **Reload gm_construct RTX**. The action runs the remaster's existing
shutdown and boot sequence. The named startup timer replaces any pending start when the user reloads again
and is canceled on shutdown. The menu item is added to an existing menu bar if multiplayer initialization
occurs after the bar was created, and the next build of a menu bar gets its own item.

Poolrooms ships in the main RTX package. The gm_construct remaster ships as its own Workshop package. The
[patch to the published gm_construct add-on](../handover/gm-construct-rtx-menu-reload.patch) records that
second source change. Both packages use the normal GMod menu bar and command registry.

## Verification

Compare both archives with their previous versions and validate them with `nlctl`. Load each map on a
dedicated server with stock Nova 1.12.0. On the separate client, check Nova verification, the ordinary
test command, and both retired command names. Click the map's real menu option twice, then check that one
pending start rebuilt its lights.

Both maps passed with stock Nova. Clicks rebuilt 107 lights on gm_construct and 116 on gm_poolrooms.
[Dedicated-server test report](../handover/rtx-map-reload-menu-report.md).
