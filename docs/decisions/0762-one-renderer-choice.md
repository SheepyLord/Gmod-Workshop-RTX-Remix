# 0762. One renderer choice in GMod

Proposed 31 December 2026 UTC. Package only. Extends [0597](0597-in-game-renderer-switch.md),
[0643](0643-the-order-and-the-limits-of-a-switch.md) and
[0649](0649-a-switch-shows-no-half-made-picture.md).

## Problem

A click on **Raytracing Enabled** in Alt+X could leave GMod reporting RTX while the water
and lighting disappeared. The checkbox changed the Remix option directly. The client had no
reason to switch material families, give back the map's visibility settings or tell its add-ons.
The developer panel could then save the raw value in the Remix configuration. A temporary API
write during spawn-icon generation could reach the user layer too.

## Decision

On GMod's dual-shader profile the two checkboxes select an absolute renderer for this process.
The [client controller](../../companion/nativeloader/lua/autorun/client/nativeloader_renderer.lua.md)
continues to own the switch, the guest pause and the map handoff. The real switch runs between
frame batches. The [engine guard](../../engine_guard/README.md#renderer-intent) exchanges a
numbered choice with the [runtime](../../runtime/README.md) through the existing raster entry
point. A distinct reply signature keeps an old runtime's frame flags from looking like support.

Only a user edit to the Remix checkbox queues a choice in the overlay. The client picks it up
on its existing timer or while a switch is in progress. A cvar change publishes its own choice.
The same target keeps its number. A later choice supersedes a queued one, and a reply about an
older number leaves the later one alone. Closing a map remembers even the last unread choice.
The overlay cannot initiate a raw switch when the controller is absent or the engine lacks
the shader switch. An older guard or renderer retains the previous spawn menu path.

The overlay shows the requested mode and, while pending, the last confirmed view. Confirmation
requires the actual renderer, a submitted world view, the material family and replay, and the
client's normal event and shadow timing. A stalled handoff gets six seconds and at least eight
frames to progress at each stage. The game can spend longer on a blocking material reload. A
covering menu, the poster, a map load and the multiplayer pause have their own waits.
A refusal, failed replay or stalled handoff sends the controller back to the last confirmed
choice. Both panels report failure until the next selection. The console and overlay say why.

A programmable draw can belong to an overlay. Confirmation in Source requires a draw that
writes the full world depth range to a compatible depth target in this scene, plus a valid
projection, also at native resolution. The shader model and upscaler are independent.
The material replay result follows the installed family until another reload. A click
between a failed replay and the next `Think` cannot make that family ready.

After merging the device configuration, the runtime marks the raw option `NoSave` in this
profile. It ignores previous file values on load and reload and retains those entries on
an unrelated settings save. This leaves existing files alone, keeps the environment override,
and puts transient API writes into the derived layer. A new game process starts with the normal
RTX choice. Other games and profiles keep their own configuration behaviour.

## Checks

[Native tests](../../tools/tests/test_character_renderer.py.md) cover stale acknowledgements,
concurrent clicks and the submission boundary. The [client fixture](../../tools/tests/character_renderer_harness.lua.md)
separates acceptance, material changes and submitted scenes for both directions. The
[fixes tests](../../tools/tests/test_fixes_switch.py.md) cover the existing console command
and icon timer. In a game, exercise the actual Remix checkbox and the two spawn-menu panels,
checking the material replay and the submitted scene after every switch.
