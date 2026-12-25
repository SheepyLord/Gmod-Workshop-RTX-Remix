# 0586. Face Poser reads the expression rendered by the client

Accepted for the local Alive 5 build on 2026-12-25. Package only.

## Why

The host sees the stored Source flexes and extra morphs. The client adds the character's expression when rendering.
Copying only the stored flexes left the sliders at zero in the middle of a blink or a reaction. Copying expanded
PMX groups would apply a group and its children twice.

## Decision

The client module exposes `LifePose` in version 5. For the current character it returns the final input weight of
each facial morph by index before groups expand. The existing getter still returns the underlying weights.
A click samples the client view once, with the flex scale accounted for. Named copy and presets use the same
sample. Ordinary models keep the installed tool's handlers.

Sandbox runs right-click only on the server in single player. The host asks the selecting client for one reply.
The reply must match the pending ticket, current tool, entity, generation and rig and pass the edit check.
The handler checks the complete length, at most 64 indices and all values before it writes. Old replies expire.
The client sets the native sliders and the extra controls after confirmation. The tool can then keep replaying
the sliders without overwriting that frame. Its Resume live expressions button releases the selection and
restores the previous facial controls. Fingers and breath have independent owners.

We cap the combined automatic vowel and corner weights. On rigs with a strong frown, stacking a full corner
shape on the open jaw produced an angular mouth. Automatic expressions also omit tear, sweat or blush shapes
that move geometry by more than two iris heights. The author can still choose those shapes manually.

## Consequences

When the old scale cannot represent a live weight, the tool uses unit scale for the face. Unrelated controls
retain the earlier scale. A new body inherits the previous face, avoiding a frozen expression through a handoff.
The original scale returns on Resume. A prediction replay does not repeat the original slider commands.

Bone-only eye movement has no corresponding slider. The snapshot records morphs. A client with an earlier
native module retains the old controls. There is no per-frame capture or continuous network stream.
See [the native calls](../../packages/model-hotloader/source/LIFE.md) and
[the tool](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/faceposer.lua.md).
