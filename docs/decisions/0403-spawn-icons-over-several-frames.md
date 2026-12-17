# 0403. Spawn icons over several frames

- **Status** Accepted 2026-12-17 (the user's choice after the [gmod-turbo validation](../handover/gmod-turbo-validation-report.md));
  built on the branch `claude/gmod-turbo-validation-4adea4` and merged into `main` on 2026-12-17 at the user's word.
- **Scope** The companion's Lua, client realm, RTX starts
  ([`nativeloader_spawnicons.lua`](../../companion/nativeloader/lua/autorun/client/nativeloader_spawnicons.lua.md)).

## Context

A panel that opens with hundreds of `SpawnIcon`s (a big spawn list, an inventory) loads every model image in one frame.
Measured under RTX with 500 icons of HL2 props: worst frame 152-178 ms, two or three frames over 50 ms. gmod-turbo
replaces `SpawnIcon.SetModel` with its own copy of GMod's body that defers the whole call past 12 a frame, and also
skips seven of eight `Think` calls of every hidden `DHTML` panel.

## Decision

The companion wraps `SpawnIcon.SetModel` once. The icon's own `SetModel` (GMod's, or any add-on's wrapper of it) still
runs at once and sets the model name, skin, body groups and tooltip; past the first 12 calls of a frame, the one costly
call it makes, the model image's `SetModel` (the C++ `ModelImage`), is caught on the image and applied by a `Think` hook
at 16 a frame. A newer call for the same icon replaces what waits; `RebuildSpawnIcon` and `RebuildSpawnIconEx` apply a
waiting image first; a removed icon is skipped; an error in the icon's own `SetModel` reaches its caller as before.
`nativeloader_spawnicon_pacing 0` turns it off. No `DHTML` throttle (a hidden page's script and its callbacks stay as
they are) and no copy of GMod's code.

## Consequences

- The prototype measured the worst frame at 48-64 ms for the same lists, with the mean frame time unchanged; the
  icons appear over about 30 frames.
- Code that reads a model image's model in the same frame as a paced `SetModel` sees the earlier one until it is
  applied (GMod's own spawn menu does not).
