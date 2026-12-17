# nativeloader_spawnicons.lua

Client realm, RTX starts only ([ADR 0403](../../../../../docs/decisions/0403-spawn-icons-over-several-frames.md)).
A spawn list, inventory or other panel that opens with hundreds of `SpawnIcon`s used to load every model image in one
frame: with 500 icons under RTX the worst frame took 152-178 ms. This file wraps `SpawnIcon.SetModel` once (at load and
at `Initialize`): the icon's own `SetModel` (GMod's, or any add-on's wrapper of it) still runs at once and sets the
model name, skin, body groups and tooltip, but past the first 12 calls of a frame the one costly call it makes, the
model image's `SetModel` (the C++ `ModelImage`), is kept and applied by a `Think` hook (`nativeloader_spawnicons`) at 16
a frame (measured worst frame 48-64 ms). A second `SetModel` on the same icon before the drain replaces what waits;
`RebuildSpawnIcon` and `RebuildSpawnIconEx` apply a waiting image first; a removed icon is skipped. An error in the
icon's own `SetModel` reaches its caller as before, and the model image keeps no stand-in method.

Setting: `nativeloader_spawnicon_pacing` (client, archived, default 1); 0 sends every call through at once (what waits
is still applied). Tests: [`speedups_harness.lua`](../../../../tests/speedups_harness.lua.md).
