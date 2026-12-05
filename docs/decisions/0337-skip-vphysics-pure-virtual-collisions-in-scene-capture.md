# 0337. Skip VPhysics collision shapes whose mesh reader is pure virtual

- **Status** Accepted 2026-12-04 for the reported gm_gmall_2 field crash.
- **Scope** The Model Hotloader's native scene and physics capture; package only.

## Context

The field game quit shortly after loading gm_gmall_2. Its `PureClass` minidump puts the server thread in
`mmd::captureSecondaryScene` at `native/bridge.cpp`, calling VPhysics's collision query constructor.
The constructor calls virtual slot 2 of that collision shape. In the dump, the call entered VPhysics's
pure virtual handler and the engine wrote a minidump before terminating. Lua cannot catch this native
failure. Other maps had loaded normally.

The mall map on a stripped dedicated server did not contain the offending shape. It captured 9,135
objects with the original module. A guard accepting only the collision class made by `BBoxToCollide`
also survived, but excluded 111 of those otherwise valid objects, so it was too broad.

## Decision

Before either mesh reader calls VPhysics on a non-spherical collision shape, inspect that shape's
virtual slot 2 without invoking it. On Windows, locate the unique MSVC pure virtual stub in the
loaded `vphysics.dll` code and skip only shapes whose slot 2 points to it. The position is found in
the loaded image, not pinned to a game build. If the stub cannot be found uniquely, accept only the
compact-surface class of a box made by that VPhysics instance. Reset both observations when the
physics bridge changes environment. Count skipped shapes in the native diagnostics.

A pure virtual slot cannot belong to a live shape: no abstract collision class can be made. The shape had been
destroyed while its physics object lived on, and its memory still held the abstract base's table. Memory that
has been reused holds anything at all, so the review (Claude, 2026-12-04) made the check stricter: the shape's
table is read through a guarded read that returns instead of faulting on a page that is gone, and the table
and its slot 2 must both lie in VPhysics's own image before the pure-call comparison is made. A shape that
fails any of these is skipped the same way. The capture also returns the first eight skipped shapes' owner
entities and positions, and the add-on's Lua prints one console line per entity per map naming its class, index
and model, so the add-on that leaves such shapes behind can be found in the field.

This leaves GMod's map, Steam files, and the player's RTX settings untouched. It does not widen
native package trust. The conservative fallback can omit collision contacts on an unfamiliar
VPhysics build; it avoids another pure virtual termination until that build is characterized.

## Evidence and limits

The field dump and stack inspection are retained under `out/gmall-field-crash/`. In the isolated
server, the refined module captured the same 9,135 objects and 840,138 new triangles as the
original, with `unsupportedCollides=0`; the first broad guard captured 9,024. The isolated server
does not carry the field game's other add-ons, so reproducing the field's offending shape and
confirming the result in the field game remain separate checks.

A copy of the field's public build (its `vphysics.dll` byte-identical) with the map's own add-on, its scripted
entities and an imported character read 9,285 objects every tick with the published natives and with the reviewed
ones, which skipped none (`unsupportedCollides` 0) at the same capture cost; the field's shape did not appear there
either ([report](../handover/gmall-pureclass-report.md#review-claude-2026-12-04)).
