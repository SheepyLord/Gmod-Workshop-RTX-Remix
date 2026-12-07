# 0365. No Model Hotloader on servers that block client Lua

- Status: Accepted 2026-12-06, the user's request after testing the server view on their own server: "With a server
  with allowcslua 0, skip the model hotloader related content to save loading time."
- Narrows what the RTX client module runs on such a server ([ADR 0052](0052-scoped-rtx-multiplayer-bootstrap.md),
  [ADR 0336](0336-rtx-packages-lua-and-debugging-in-multiplayer.md)). Single-player, a listen host and servers that
  allow client Lua are unchanged.

## Context

On a server with `sv_allowcslua 0` the game runs no client Lua of the player's own add-ons, so the RTX client module
runs the RTX package's add-on Lua itself, each file checked against what the loader deployed (ADR 0052). That
payload held the Model Hotloader (`mmd_hotloader`, 86 files) and the Character Motion Importer (`mmd_vmd_npc`, 14
files). Their client side does nothing useful there unless the server runs them too, and a server that runs them
sends its own client files, which run as the server's like any other add-on's. At the join they still loaded the
Hotloader's library, scanned its Workshop characters and loaded its natives: load time on every such server. The
user's join of their own server spent 96 s of the main thread in Lua.

## Decision

1. The module leaves the add-on folders `mmd_hotloader` and `mmd_vmd_npc` out of what it runs on such a server
   (`catalog.cpp`), as it already left out the agent bridge, the RTX debug transport and the Hotloader's debug file.
   It reads none of their files at the join.
2. Their folders stay the RTX package's: no other package's script runs from them there either.
3. The companion's Motion importer creation tab, which only hosts the Character Motion Importer, is not added there
   (`NATIVELOADER_VERIFIED_MULTIPLAYER`).

## Consequences

- A join of a server that blocks client Lua skips the Hotloader's start: its library, Workshop scan and natives.
- On such a server, an RTX player has the Model Hotloader only if the server runs it and sends its client files, as
  for any player. Its spawn-menu tabs and the Motion importer tab are not there otherwise.
- Character content packages carry no Lua, so nothing else changes for them.

## Verification

`nl_client_catalog_tests` (the Hotloader's and the importer's scripts are not in the payload, another package's
script in their folders does not run there, its own folder's does), and the live checks of the
[merge report](../handover/server-view-merge-report.md#after-the-users-test-on-their-server).
